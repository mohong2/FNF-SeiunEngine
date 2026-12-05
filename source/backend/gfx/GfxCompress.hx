package backend.gfx;

import flixel.FlxG;
import flixel.graphics.FlxGraphic;
import haxe.Timer;
import haxe.io.Bytes;
import lime.graphics.Image;
import lime.graphics.ImageBuffer;
import lime.graphics.ImageType;
import lime.graphics.PixelFormat;
import lime.graphics.opengl.GL;
import lime.utils.TexCodec;
import lime.utils.UInt8Array;
import mohong.TraceManager;
import openfl.display.BitmapData;
import openfl.display3D.Context3D;
import openfl.display3D.textures.RectangleTexture;
import sys.thread.Lock;
import sys.thread.Mutex;
import sys.thread.Thread;

private typedef CompressJob = {
	var graphic:FlxGraphic;
	var bitmap:BitmapData;
	var key:String;
	var width:Int;
	var height:Int;
	var source:UInt8Array;
	var result:Bytes;
	var format:Int;
	var failed:Bool;
	var elapsedMs:Float;
}

/**
 * Load-time GPU texture compression.
 *
 * Engine rule: heavy image work belongs to the loading screen. Every bitmap
 * that is created before the countdown is compressed to a block format on a
 * worker thread and uploaded as a compressed texture, so gameplay keeps the
 * four-times smaller VRAM footprint without paying any encode cost. Graphics
 * created after the countdown (mid-song event images) deliberately stay RGBA:
 * the stock PNG path is cheaper than a compression pass on the main thread.
 *
 * Two block formats, both 16 bytes per 4x4 block, so one payload layout covers
 * both: BC7 (desktop GPUs, best quality per byte) and ASTC 4x4 (every recent
 * Android GPU; Mali/Adreno/PowerVR have no BC7). The probe picks one and stores
 * its GL enum next to the payload.
 *
 * The compressed payload is also the restore source. A CPU drop or a context
 * loss re-uploads the same blocks; a pixel read decodes them back to BGRA
 * instead of decoding the PNG again. No file is written anywhere.
 *
 * Runtime knobs:
 *  - Options > Graphics > GPU Texture Compression: the player switch this runs
 *    on (ClientPrefs.gfxCompression, re-read on every image load). Off = the
 *    stock RGBA path, from the next load on, with no restart.
 *  - gfx.txt in the game directory (the override on Android, where there is no
 *    environment): 'compress=auto|off', 'format=auto|bc7|astc',
 *    'level=0..4', 'threads=N', 'min=pixels', 'trace=on'. 'compress=off' wins
 *    over the setting for that run, which is the escape hatch for a driver that
 *    advertises a format it cannot store.
 *  - environment, desktop: FNF_GFX_COMPRESS=0, FNF_GFX_COMPRESS_LEVEL,
 *    FNF_GFX_COMPRESS_THREADS, FNF_GFX_COMPRESS_MIN, FNF_GFX_TRACE,
 *    FNF_GFX_COMPRESS_TRACE. gfx.txt wins over the environment.
 *  - logs/gfx.txt records what the probe found and what every load installed,
 *    so a device without a console can be diagnosed after the fact.
 */
class GfxCompress
{
	/** GL_EXT_texture_compression_bptc / GL 4.2 core BC7. */
	public static inline var GL_BC7:Int = 0x8E8C;

	/** GL_KHR_texture_compression_astc_ldr / GLES 3.2 core, 4x4 blocks. */
	public static inline var GL_ASTC_4X4:Int = 0x93B0;

	/** Compressed payloads encode whole 4x4 blocks in both formats. */
	static inline var BLOCK_BYTES:Int = 16;

	/** Fallback GPU limit until the real MAX_TEXTURE_SIZE probe succeeds. */
	static inline var DEFAULT_MAX_TEXTURE:Int = 16384;

	/** Optional override file, in the game directory. */
	static inline var CONFIG_FILE:String = 'gfx.txt';

	/** Capability + result log, readable over adb on a non-rooted phone. */
	static inline var LOG_FILE:String = 'logs/gfx.txt';

	/** Format preference: 0 auto, 1 BC7 only, 2 ASTC only. */
	static inline var PREF_AUTO:Int = 0;
	static inline var PREF_BC7:Int = 1;
	static inline var PREF_ASTC:Int = 2;

	public static var enabled(default, null):Bool = true;
	public static var format(default, null):Int = 0;
	public static var formatName(default, null):String = '';
	public static var formatPreference(default, null):Int = PREF_AUTO;
	// BC7: uber1 + linear weights, visually transparent on this art (PSNR ~56 dB)
	// while the load-time pass stays close to the decode cost it replaces.
	// ASTC: level 1 maps to astcenc effort 10, which is its "fast" preset.
	public static var quality(default, null):Int = 1;
	public static var threads(default, null):Int = 1;
	public static var minPixels(default, null):Int = 128 * 128;

	/** Diagnostic totals, also folded into the per-state GfxState line. */
	public static var encodedCount:Int = 0;
	public static var encodedPixels:Float = 0;
	public static var encodedBytes:Float = 0;
	public static var encodeMsTotal:Float = 0;
	public static var flushMsTotal:Float = 0;
	public static var skippedCount:Int = 0;
	public static var failedTotal:Int = 0;

	static var initialized:Bool = false;
	static var traceEnabled:Bool = false;
	/** Per-job lines (encode/done) only; FNF_GFX_COMPRESS_TRACE=1. */
	static var verboseTrace:Bool = false;
	static var probeState:Int = 0; // 0 = not probed, 1 = a format is ready, 2 = unavailable
	static var maxTexture:Int = DEFAULT_MAX_TEXTURE;
	static var configSource:String = 'defaults';
	static var logOpened:Bool = false;
	/** gfx.txt self-test: encode, decode and measure PSNR on the first images. */
	static var selfTest:Bool = false;
	static var selfTestCount:Int = 0;

	/** Which codecs the linked lime binary actually contains. */
	static var codecBC7:Bool = false;
	static var codecASTC:Bool = false;

	/**
	 * Why the pass is off, so the options row and the heartbeat can say it:
	 * '' (running), 'config' (gfx.txt / env), 'codec' (ndll has no encoder),
	 * 'driver' (every upload failed, circuit breaker tripped).
	 */
	static var offReason:String = '';

	static var mutex:Mutex;
	static var signal:Lock;
	static var doneLock:Lock;
	static var worker:Thread;

	static var queue:Array<CompressJob> = [];
	static var doneJobs:Array<CompressJob> = [];
	static var byBitmap:Map<BitmapData, CompressJob> = new Map();
	static var outstanding:Int = 0;
	static var finished:Int = 0;

	public static function init():Void
	{
		if (initialized) return;
		initialized = true;
		mutex = new Mutex();
		signal = new Lock();
		doneLock = new Lock();

		#if sys
		enabled = Sys.getEnv('FNF_GFX_COMPRESS') != '0';
		offReason = enabled ? '' : 'config';
		traceEnabled = Sys.getEnv('FNF_GFX_TRACE') == '1' || Sys.getEnv('FNF_GFX_COMPRESS_TRACE') == '1';
		verboseTrace = Sys.getEnv('FNF_GFX_COMPRESS_TRACE') == '1';

		var rawQuality:String = Sys.getEnv('FNF_GFX_COMPRESS_LEVEL');
		if (rawQuality != null && rawQuality.length > 0)
		{
			var parsed:Null<Int> = Std.parseInt(rawQuality);
			if (parsed != null) quality = parsed;
		}

		var rawThreads:String = Sys.getEnv('FNF_GFX_COMPRESS_THREADS');
		// Haxe 4.3's Sys has no cpuCount(); NUMBER_OF_PROCESSORS is the portable
		// Windows hint, and 8 is a safe default elsewhere (env still overrides).
		var autoThreads:Int = 8;
		#if windows
		var cpuEnv:String = Sys.getEnv('NUMBER_OF_PROCESSORS');
		if (cpuEnv != null)
		{
			var cpuParsed:Null<Int> = Std.parseInt(cpuEnv);
			if (cpuParsed != null && cpuParsed > 1) autoThreads = cpuParsed - 2;
		}
		#end
		if (autoThreads < 1) autoThreads = 1;
		if (autoThreads > 16) autoThreads = 16;
		threads = autoThreads;
		if (rawThreads != null && rawThreads.length > 0)
		{
			var parsedThreads:Null<Int> = Std.parseInt(rawThreads);
			if (parsedThreads != null) threads = parsedThreads;
		}

		var rawMin:String = Sys.getEnv('FNF_GFX_COMPRESS_MIN');
		if (rawMin != null && rawMin.length > 0)
		{
			var parsedMin:Null<Int> = Std.parseInt(rawMin);
			if (parsedMin != null) minPixels = parsedMin;
		}
		#else
		enabled = false;
		#end

		// The config file is the only switch Android has: no environment, no
		// console, and no second chance at answering "is compression on?".
		if (enabled) readConfigFile();

		if (quality < 0) quality = 0;
		if (quality > TexCodec.MAX_QUALITY) quality = TexCodec.MAX_QUALITY;
		if (threads < 1) threads = 1;
		if (threads > 32) threads = 32;
		if (minPixels < 0) minPixels = 0;

		// The native codecs are a separate binary from this Haxe code. A stale
		// lime ndll (an Android build made without 'lime rebuild android') has
		// no lime_bc7_encode/lime_astc_encode symbol; fail the pass once at
		// startup instead of failing every image in the middle of a load.
		if (enabled)
		{
			codecBC7 = codecReady(true);
			codecASTC = codecReady(false);
			if (!codecBC7 && !codecASTC)
			{
				enabled = false;
				offReason = 'codec';
				TraceManager.warn('trace.gfx.compress', 'GfxCompress native codec missing; textures stay RGBA');
				log('init DISABLED (no native codec in this lime.ndll)');
			}
		}

		var line:String = 'init (enabled=' + Std.string(enabled)
			+ (offReason.length > 0 ? '/' + offReason : '')
			+ ', player=' + Std.string(userEnabled())
			+ ', pref=' + preferenceName(formatPreference)
			+ ', level=' + Std.string(quality)
			+ ', threads=' + Std.string(threads)
			+ ', min=' + Std.string(minPixels) + 'px'
			+ ', bc7=' + Std.string(codecBC7)
			+ ', astc=' + Std.string(codecASTC)
			+ ', config=' + configSource + ')';
		TraceManager.info('trace.gfx.compress', 'GfxCompress ' + line);
		log(line);
		println(line);
	}

	/** One 4x4 encode round trip: proves the linked ndll really has the codec. */
	static function codecReady(bc7:Bool):Bool
	{
		try
		{
			var source = UInt8Array.fromBytes(Bytes.alloc(4));
			var blocks = Bytes.alloc(16);
			if (bc7) return TexCodec.encodeBC7(source, blocks, 1, 1, 0, 1);
			if (!TexCodec.astcReady()) return false;
			return TexCodec.encodeASTC(source, blocks, 1, 1, 0, 1);
		}
		catch (e:Dynamic) {}
		return false;
	}

	// ============================================================
	// gfx.txt
	// ============================================================

	static function readConfigFile():Void
	{
		#if sys
		try
		{
			if (!sys.FileSystem.exists(CONFIG_FILE)) return;
			var text:String = sys.io.File.getContent(CONFIG_FILE);
			if (text == null || text.length == 0) return;

			var applied:Int = 0;
			for (raw in text.split('\n'))
			{
				var line:String = raw;
				var hash:Int = line.indexOf('#');
				if (hash >= 0) line = line.substr(0, hash);
				line = StringTools.trim(line);
				if (line.length == 0) continue;

				var eq:Int = line.indexOf('=');
				if (eq <= 0) continue;
				var key:String = StringTools.trim(line.substr(0, eq)).toLowerCase();
				var value:String = StringTools.trim(line.substr(eq + 1)).toLowerCase();
				if (value.length == 0) continue;

				var off:Bool = (value == '0' || value == 'off' || value == 'false' || value == 'no');
				if (key == 'compress' || key == 'enabled')
				{
					enabled = !off;
					offReason = enabled ? '' : 'config';
					applied++;
				}
				else if (key == 'format')
				{
					if (value == 'bc7' || value == 'bptc')
					{
						formatPreference = PREF_BC7;
						applied++;
					}
					else if (value == 'astc')
					{
						formatPreference = PREF_ASTC;
						applied++;
					}
					else if (value == 'auto' || value == 'any')
					{
						formatPreference = PREF_AUTO;
						applied++;
					}
				}
				else if (key == 'level' || key == 'quality')
				{
					var levelValue:Null<Int> = Std.parseInt(value);
					if (levelValue != null)
					{
						quality = levelValue;
						applied++;
					}
				}
				else if (key == 'threads')
				{
					var threadValue:Null<Int> = Std.parseInt(value);
					if (threadValue != null)
					{
						threads = threadValue;
						applied++;
					}
				}
				else if (key == 'min')
				{
					var minValue:Null<Int> = Std.parseInt(value);
					if (minValue != null)
					{
						minPixels = minValue;
						applied++;
					}
				}
				else if (key == 'trace')
				{
					traceEnabled = !off;
					verboseTrace = (value == '2' || value == 'verbose');
					applied++;
				}
				else if (key == 'selftest')
				{
					selfTest = !off;
					applied++;
				}
				// Unknown keys are ignored on purpose: a typo must not take the
				// whole load screen down.
			}
			if (applied > 0) configSource = CONFIG_FILE;
		}
		catch (e:Dynamic) {}
		#end
	}

	// ============================================================
	// logs/gfx.txt
	// ============================================================

	/**
	 * Append one timestamped line to logs/gfx.txt.
	 *
	 * A handful of lines per session, not per frame. On Android this file is the
	 * only way to see what the probe decided, so it is not behind a debug flag.
	 */
	static function log(line:String):Void
	{
		#if sys
		try
		{
			if (!logOpened)
			{
				logOpened = true;
				if (!sys.FileSystem.exists('logs')) sys.FileSystem.createDirectory('logs');
				// Start every session with a fresh file; the interesting lines are
				// the ones from this run.
				sys.io.File.saveContent(LOG_FILE, '');
			}
			var handle = sys.io.File.append(LOG_FILE, false);
			handle.writeString(Date.now().toString() + ' | ' + line + '\n');
			handle.close();
		}
		catch (e:Dynamic) {}
		#end
	}

	static function println(line:String):Void
	{
		#if sys
		if (traceEnabled)
		{
			try { Sys.println('[GfxCompress] ' + line); } catch (e:Dynamic) {}
		}
		#end
	}

	static function preferenceName(pref:Int):String
	{
		if (pref == PREF_BC7) return 'bc7';
		if (pref == PREF_ASTC) return 'astc';
		return 'auto';
	}

	/**
	 * True while a PlayState.create() is still running: everything loaded for the
	 * song is part of the loading screen even though the countdown has already
	 * been "started" internally by generateSong(). Covers the precache list,
	 * countdown/HUD sprites and the script prefetch pass, which would otherwise
	 * all stay RGBA.
	 */
	public static var loadPhase:Bool = false;

	/** True while a bitmap still waits for its encode result or for the apply step. */
	public static function isPending(bmp:BitmapData):Bool
	{
		return bmp != null && byBitmap.exists(bmp);
	}

	static inline function gameplayBlocked():Bool
	{
		if (loadPhase) return false;
		var play = states.PlayState.instance;
		return play != null && play.isSongStarted();
	}

	/**
	 * Probe the GL context for a supported block format. Called on the main
	 * thread from the first image load; a missing context is not fatal, the next
	 * image retries.
	 */
	static function probe():Bool
	{
		if (probeState == 1) return true;
		if (probeState == 2) return false;

		var context:Context3D = FlxG.stage != null ? FlxG.stage.context3D : null;
		if (context == null) return false;

		var hasBC7:Bool = false;
		var hasASTC:Bool = false;
		var driver:String = '';
		try
		{
			var gl = @:privateAccess context.gl;
			if (gl != null)
			{
				try
				{
					var maxSize:Dynamic = gl.getParameter(GL.MAX_TEXTURE_SIZE);
					if (maxSize != null) maxTexture = Std.int(maxSize);
				}
				catch (e:Dynamic) {}

				try
				{
					var vendor:Dynamic = gl.getParameter(GL.VENDOR);
					var renderer:Dynamic = gl.getParameter(GL.RENDERER);
					var version:Dynamic = gl.getParameter(GL.VERSION);
					driver = 'vendor=' + Std.string(vendor) + ' renderer=' + Std.string(renderer) + ' version=' + Std.string(version);
				}
				catch (e:Dynamic) {}

				var values:Dynamic = gl.getParameter(GL.COMPRESSED_TEXTURE_FORMATS);
				if (values != null)
				{
					try
					{
						var count:Int = Std.int(values.length);
						for (i in 0...count)
						{
							var value:Int = Std.int(untyped values[i]);
							if (value == GL_BC7) hasBC7 = true;
							if (value == GL_ASTC_4X4) hasASTC = true;
						}
					}
					catch (e:Dynamic) {}
				}

				var extensions:Array<String> = null;
				try { extensions = gl.getSupportedExtensions(); } catch (e:Dynamic) {}
				if (extensions != null)
				{
					for (name in extensions)
					{
						if (name == null) continue;
						var lower:String = name.toLowerCase();
						if (!hasBC7 && lower.indexOf('bptc') >= 0) hasBC7 = true;
						// KHR_texture_compression_astc_ldr / OES_texture_compression_astc
						if (!hasASTC && lower.indexOf('compression_astc') >= 0) hasASTC = true;
					}
				}
			}
		}
		catch (e:Dynamic)
		{
			hasBC7 = false;
			hasASTC = false;
		}

		if (!codecBC7) hasBC7 = false;
		if (!codecASTC) hasASTC = false;

		var chosen:Int = 0;
		if (formatPreference == PREF_BC7)
		{
			if (hasBC7) chosen = GL_BC7;
		}
		else if (formatPreference == PREF_ASTC)
		{
			if (hasASTC) chosen = GL_ASTC_4X4;
		}
		else
		{
			// BC7 first: on the desktop GPUs where both exist it is the better
			// encoder, and Android never exposes it.
			if (hasBC7) chosen = GL_BC7;
			else if (hasASTC) chosen = GL_ASTC_4X4;
		}

		var capabilities:String = 'bc7=' + Std.string(hasBC7)
			+ ' astc=' + Std.string(hasASTC)
			+ ' maxTexture=' + Std.string(maxTexture)
			+ (driver.length > 0 ? ' ' + driver : '');

		if (chosen == 0)
		{
			probeState = 2;
			format = 0;
			formatName = 'RGBA';
			var line:String = 'no block format; textures stay RGBA (' + capabilities + ')';
			TraceManager.info('trace.gfx.compress', 'GfxCompress ' + line);
			log(line);
			println(line);
			return false;
		}

		probeState = 1;
		format = chosen;
		formatName = (chosen == GL_BC7) ? 'BC7' : 'ASTC4x4';
		var line:String = formatName + ' available (' + capabilities + ')';
		TraceManager.info('trace.gfx.compress', 'GfxCompress ' + line);
		log(line);
		println(line);
		return true;
	}

	// ============================================================
	// Player switch (Options > Graphics)
	// ============================================================

	/**
	 * The player's switch. Re-read on every image load instead of being cached at
	 * boot: a toggle in the menu has to work without a restart, and the cost is one
	 * field read per texture.
	 */
	public static function userEnabled():Bool
	{
		try
		{
			var prefs = ClientPrefs.data;
			if (prefs == null) return true;
			// A save from before this field existed keeps the class default (true).
			return prefs.gfxCompression != false;
		}
		catch (e:Dynamic) {}
		return true;
	}

	/** "BC7" / "ASTC 4x4", the name a player can read in the options row. */
	static function prettyFormat():String
	{
		if (format == GL_BC7) return 'BC7';
		if (format == GL_ASTC_4X4) return 'ASTC 4x4';
		return formatName;
	}

	/**
	 * What this device is doing right now, in one line, for the options row.
	 *
	 * Deliberately answers the question a player (or a screenshot) cannot otherwise
	 * ask: which format was picked here, how much VRAM the session has saved, and
	 * why nothing is happening when something is wrong.
	 */
	public static function statusLine():String
	{
		if (offReason == 'config')
			return Language.get('option.gfxCompression.status.forced', 'gfx.txt turned it off for this run.');
		if (!enabled)
			return Language.get('option.gfxCompression.status.unavailable',
				'Not available on this device: textures stay RGBA.');
		if (!userEnabled())
			return Language.get('option.gfxCompression.status.off', 'Off: textures upload as plain RGBA.');
		if (format == 0)
		{
			if (probeState == 0)
				return Language.get('option.gfxCompression.status.waiting', 'Waiting for the first texture load...');
			return Language.get('option.gfxCompression.status.unavailable',
				'Not available on this device: textures stay RGBA.');
		}

		var line:String = Language.get('option.gfxCompression.status.on', 'In use: {fmt}')
			.replace('{fmt}', prettyFormat());
		if (encodedCount > 0)
		{
			var savedMb:Float = (encodedPixels * 4 - encodedBytes) / 1048576;
			line += ' - ' + Language.get('option.gfxCompression.status.saved', '{n} textures, {mb} MB of VRAM saved')
				.replace('{n}', Std.string(encodedCount))
				.replace('{mb}', Std.string(Math.round(savedMb * 10) / 10));
		}
		return line;
	}

	/**
	 * Queue a freshly loaded graphic for load-time compression.
	 *
	 * @return true when the bitmap is (or already was) queued, so the caller
	 *         can skip the opaque-RGB scan: compressed textures carry alpha.
	 */
	public static function maybeQueue(graphic:FlxGraphic):Bool
	{
		if (!initialized) init();
		if (!enabled) return false;
		// The player's switch is checked before the probe: a disabled row must not
		// even look at the GL context.
		if (!userEnabled()) return false;
		// The Vulkan renderer keeps its own texture table and uploads from CPU
		// pixels, so a GL compressed texture would never be sampled there; skip
		// the encode instead of decoding blocks again on every re-upload.
		if (GfxMemory.externalActive != null && GfxMemory.externalActive()) return false;
		if (graphic == null || graphic.bitmap == null) return false;

		var bmp:BitmapData = graphic.bitmap;
		if (bmp.compressedApplied) return true;
		if (byBitmap.exists(bmp)) return true;
		if (gameplayBlocked()) return false;
		if (bmp.image == null) return false;
		if (bmp.width <= 0 || bmp.height <= 0) return false;
		if (bmp.width * bmp.height < minPixels) return false;
		if (!probe()) return false;
		if (bmp.width > maxTexture || bmp.height > maxTexture)
		{
			skippedCount++;
			return false;
		}

		var source:UInt8Array = bmp.image.data;
		if (source == null) return false;

		var blocksWide:Int = (bmp.width + 3) >> 2;
		var blocksHigh:Int = (bmp.height + 3) >> 2;
		var result:Bytes = Bytes.alloc(blocksWide * blocksHigh * BLOCK_BYTES);

		var job:CompressJob = {
			graphic: graphic,
			bitmap: bmp,
			key: graphic.key != null ? graphic.key : '',
			width: bmp.width,
			height: bmp.height,
			source: source,
			result: result,
			format: format,
			failed: false,
			elapsedMs: 0
		};

		ensureWorker();
		mutex.acquire();
		byBitmap.set(bmp, job);
		queue.push(job);
		outstanding++;
		mutex.release();
		signal.release();
		return true;
	}

	static function ensureWorker():Void
	{
		if (worker != null) return;
		worker = Thread.create(workerLoop);
	}

	/** astcenc effort for this engine's 0..4 quality level. */
	static function astcEffort(level:Int):Int
	{
		if (level <= 0) return 0;
		if (level == 1) return 10;
		if (level == 2) return 40;
		if (level == 3) return 75;
		return 100;
	}

	static function encodeJob(job:CompressJob):Bool
	{
		if (job.format == GL_ASTC_4X4)
			return TexCodec.encodeASTC(job.source, job.result, job.width, job.height, astcEffort(quality), threads);
		return TexCodec.encodeBC7(job.source, job.result, job.width, job.height, quality, threads);
	}

	static function workerLoop():Void
	{
		while (true)
		{
			signal.wait();

			var job:CompressJob = null;
			mutex.acquire();
			if (queue.length > 0) job = queue.shift();
			mutex.release();
			if (job == null) continue;

			var started:Float = Timer.stamp();
			if (verboseTrace) println('encode ' + job.key + ' ' + Std.string(job.width) + 'x' + Std.string(job.height));
			try
			{
				job.failed = !encodeJob(job);
			}
			catch (e:Dynamic)
			{
				job.failed = true;
			}
			// The encoder is the last reader of these pixels. Dropping the reference
			// here is what lets the CPU copy actually die once the bitmap releases it;
			// anything that still points at the job (the restore closure, a queued
			// result) must never resurrect the full RGBA buffer.
			job.elapsedMs = (Timer.stamp() - started) * 1000.0;
			if (selfTest && !job.failed && selfTestCount < 3 && job.width * job.height >= 512 * 512)
			{
				selfTestCount++;
				try { measureJob(job); } catch (e:Dynamic) {}
			}
			job.source = null;
			if (verboseTrace) println('done ' + job.key + ' in ' + Std.string(Math.round(job.elapsedMs)) + 'ms failed=' + Std.string(job.failed));

			mutex.acquire();
			finished++;
			doneJobs.push(job);
			mutex.release();
			doneLock.release();
		}
	}

	/**
	 * Encode/decode a real texture and report the error, so the quality of the
	 * chosen format can be checked on any device without a console. Runs only
	 * when gfx.txt says selftest=on, and at most three times per session.
	 */
	static function measureJob(job:CompressJob):Void
	{
		runMeasure(job, job.format);
		// The other format too: one run then answers "what would the phone get
		// on this exact art" without needing a second device.
		runMeasure(job, job.format == GL_ASTC_4X4 ? GL_BC7 : GL_ASTC_4X4);
	}

	static function runMeasure(job:CompressJob, fmt:Int):Void
	{
		try
		{
			measureCodec(job, fmt);
		}
		catch (e:Dynamic)
		{
			// A diagnostics path must never take the load down; report and move on.
			log('selftest ' + job.key + ' ' + codecName(fmt) + ' threw ' + Std.string(e));
		}
	}

	static function measureCodec(job:CompressJob, fmt:Int):Void
	{
		var width:Int = job.width;
		var height:Int = job.height;
		var blocksWide:Int = (width + 3) >> 2;
		var blocksHigh:Int = (height + 3) >> 2;
		var blocks:Bytes = Bytes.alloc(blocksWide * blocksHigh * BLOCK_BYTES);

		var started:Float = Timer.stamp();
		var encoded:Bool = (fmt == GL_ASTC_4X4)
			? TexCodec.encodeASTC(job.source, blocks, width, height, astcEffort(quality), threads)
			: TexCodec.encodeBC7(job.source, blocks, width, height, quality, threads);
		var encodeMs:Float = (Timer.stamp() - started) * 1000.0;
		if (!encoded)
		{
			log('selftest ' + job.key + ' ' + codecName(fmt) + ' encode failed (' + capLine() + ')');
			return;
		}

		var raw:Bytes = Bytes.alloc(width * height * 4);
		var decoded:Bool = (fmt == GL_ASTC_4X4)
			? TexCodec.decodeASTC(blocks, raw, width, height, threads)
			: TexCodec.decodeBC7(blocks, raw, width, height, threads);
		if (!decoded)
		{
			log('selftest ' + job.key + ' ' + codecName(fmt) + ' decode failed (' + capLine() + ')');
			return;
		}

		var count:Int = width * height;
		var source:UInt8Array = job.source;
		var mse:Float = 0;
		var maxError:Int = 0;
		for (i in 0...count)
		{
			var o:Int = i * 4;
			for (c in 0...3)
			{
				var a:Int = Std.int(source[o + c]);
				var b:Int = raw.get(o + c);
				var d:Int = a - b;
				if (d < 0) d = -d;
				if (d > maxError) maxError = d;
				mse += d * d;
			}
		}
		var samples:Float = count * 3.0;
		mse /= samples;
		var psnr:Float = mse <= 0 ? 99.0 : 10.0 * Math.log(65025.0 / mse) / Math.log(10.0);
		var megapixels:Float = count / 1000000.0;
		var rate:Float = encodeMs > 0 ? megapixels / (encodeMs / 1000.0) : 0;
		log('selftest ' + job.key + ' ' + Std.string(width) + 'x' + Std.string(height)
			+ ' ' + codecName(fmt)
			+ ' psnr=' + Std.string(Math.round(psnr * 100) / 100) + 'dB'
			+ ' maxErr=' + Std.string(maxError)
			+ ' encodeMs=' + Std.string(Math.round(encodeMs))
			+ ' ' + Std.string(Math.round(rate * 10) / 10) + 'MP/s');
	}

	static function codecName(fmt:Int):String
	{
		return fmt == GL_ASTC_4X4 ? 'ASTC4x4' : 'BC7';
	}

	/**
	 * Wait for every queued encode and install the finished payloads. Called at
	 * load boundaries only (GfxMemory.commitAll), never per frame.
	 */
	public static function flush():Void
	{
		if (!initialized || outstanding <= 0) return;

		var waitStarted:Float = Timer.stamp();
		while (true)
		{
			mutex.acquire();
			var remaining:Int = outstanding - finished;
			mutex.release();
			if (remaining <= 0) break;
			doneLock.wait();
		}

		var done:Array<CompressJob> = null;
		mutex.acquire();
		done = doneJobs;
		doneJobs = [];
		outstanding = 0;
		finished = 0;
		mutex.release();

		var installed:Int = 0;
		var failed:Int = 0;
		var bytes:Float = 0;
		var pixels:Float = 0;
		var encodeMs:Float = 0;
		for (job in done)
		{
			byBitmap.remove(job.bitmap);
			if (job.failed || job.graphic.bitmap != job.bitmap)
			{
				failed++;
				job.graphic = null;
				job.bitmap = null;
				continue;
			}
			// Capture the payload and its dimensions only. Capturing the job itself
			// would pin the source pixels - the whole RGBA buffer - for as long as
			// the restore closure lives, i.e. for the whole bitmap lifetime.
			var payload:Bytes = job.result;
			var payloadWidth:Int = job.width;
			var payloadHeight:Int = job.height;
			var payloadFormat:Int = job.format;
			var decode = function():BitmapData return decodeToBitmap(payload, payloadWidth, payloadHeight, payloadFormat);
			if (job.bitmap.setCompressedRGBA(job.result, job.format, decode))
			{
				installed++;
				bytes += job.result.length;
				pixels += job.width * job.height;
				encodeMs += job.elapsedMs;
				encodedCount++;
				if (traceEnabled)
				{
					println(job.key + ' ' + Std.string(job.width) + 'x' + Std.string(job.height)
						+ ' -> ' + formatName + ' ' + Std.string(Math.round(job.result.length / 1024)) + 'KB'
						+ ' in ' + Std.string(Math.round(job.elapsedMs)) + 'ms');
				}
			}
			else
			{
				failed++;
			}
			job.graphic = null;
			job.bitmap = null;
		}

		encodedPixels += pixels;
		encodedBytes += bytes;
		encodeMsTotal += encodeMs;
		failedTotal += failed;
		var flushMs:Float = (Timer.stamp() - waitStarted) * 1000.0;
		flushMsTotal += flushMs;

		if (failed > 0 && installed == 0)
		{
			// Nothing has ever gone through in this load. Failing every image is
			// the signature of a driver that advertises a format it cannot store,
			// or of a broken encoder; stop paying for it instead of retrying the
			// same thing for the whole game.
			enabled = false;
			offReason = 'driver';
			probeState = 2;
			var line:String = 'disabled: all ' + Std.string(failed) + ' uploads failed in one load ('
				+ capLine() + ')';
			TraceManager.warn('trace.gfx.compress', 'GfxCompress ' + line);
			log(line);
			println(line);
		}

		if (installed > 0 || failed > 0)
		{
			var line:String = 'installed=' + Std.string(installed)
				+ ' failed=' + Std.string(failed)
				+ ' fmt=' + formatName
				+ ' pixels=' + Std.string(Math.round(pixels))
				+ ' payloadMB=' + Std.string(Math.round(bytes / 1048576 * 10) / 10)
				+ ' encodeMs=' + Std.string(Math.round(encodeMs))
				+ ' flushMs=' + Std.string(Math.round(flushMs));
			TraceManager.info('trace.gfx.compress', 'GfxCompress ' + line);
			log(line);
			println(line);
		}
	}

	static function capLine():String
	{
		return 'pref=' + preferenceName(formatPreference)
			+ ' fmt=' + formatName
			+ ' codecErr=' + Std.string(TexCodec.astcLastError());
	}

	/** Decode a compressed payload back into premultiplied BGRA BitmapData pixels. */
	public static function decodeToBitmap(bytes:Bytes, width:Int, height:Int, payloadFormat:Int = 0):BitmapData
	{
		if (bytes == null || width <= 0 || height <= 0) return null;
		var fmt:Int = payloadFormat > 0 ? payloadFormat : format;
		var raw:Bytes = Bytes.alloc(width * height * 4);
		var ok:Bool = (fmt == GL_ASTC_4X4)
			? TexCodec.decodeASTC(bytes, raw, width, height, threads)
			: TexCodec.decodeBC7(bytes, raw, width, height, threads);
		if (!ok) return null;

		var buffer:ImageBuffer = new ImageBuffer(UInt8Array.fromBytes(raw), width, height, 32, PixelFormat.BGRA32);
		// The payload stores the same premultiplied BGRA that BitmapData keeps,
		// so flag the buffer before fromImage() would multiply it a second time.
		buffer.premultiplied = true;
		var image:Image = new Image(buffer, 0, 0, width, height, null, ImageType.DATA);
		return BitmapData.fromImage(image, true);
	}

	public static function statsLine():String
	{
		return 'compressed=' + Std.string(encodedCount)
			+ ' ' + Std.string(Math.round(encodedPixels)) + 'px'
			+ ' payloadMB=' + Std.string(Math.round(encodedBytes / 1048576 * 10) / 10)
			+ ' encodeMs=' + Std.string(Math.round(encodeMsTotal))
			+ ' flushMs=' + Std.string(Math.round(flushMsTotal))
			+ ' skipped=' + Std.string(skippedCount);
	}

	/**
	 * One-line compression summary for the heartbeat file, so a phone can be
	 * diagnosed from crash/heartbeat.txt alone.
	 */
	public static function diagLine():String
	{
		if (!enabled) return 'off' + (offReason.length > 0 ? '(' + offReason + ')' : '');
		// Capable but switched off by the player: a heartbeat must not read like a
		// driver failure just because someone got more VRAM to spend.
		if (!userEnabled()) return 'off(setting)';
		if (format == 0) return 'rgba';
		var saved:Float = encodedPixels * 4 - encodedBytes;
		// Upload counters come from the renderer: they are the difference between
		// "the payload was built" and "the GPU really is sampling it".
		var uploads:String = '';
		try
		{
			var accepted:Int = RectangleTexture.compressedUploads;
			var refused:Int = RectangleTexture.compressedUploadFailures;
			if (accepted > 0 || refused > 0)
			{
				uploads = ' up=' + Std.string(accepted);
				if (refused > 0) uploads += '/' + Std.string(refused) + '(0x' + StringTools.hex(RectangleTexture.compressedUploadError) + ')';
			}
		}
		catch (e:Dynamic) {}

		return formatName
			+ ' n=' + Std.string(encodedCount)
			+ ' ' + Std.string(Math.round(encodedPixels / 100000.0) / 10) + 'Mpx'
			+ ' payload=' + Std.string(Math.round(encodedBytes / 1048576 * 10) / 10) + 'MB'
			+ ' saved=' + Std.string(Math.round(saved / 1048576 * 10) / 10) + 'MB'
			+ ' enc=' + Std.string(Math.round(encodeMsTotal)) + 'ms'
			+ ' fail=' + Std.string(failedTotal)
			+ uploads;
	}
}
