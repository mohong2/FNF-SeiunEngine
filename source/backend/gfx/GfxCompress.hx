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
	var failed:Bool;
	var elapsedMs:Float;
}

/**
 * Load-time GPU texture compression.
 *
 * Engine rule: heavy image work belongs to the loading screen. Every bitmap
 * that is created before the countdown is compressed to BC7 on a worker thread
 * and uploaded as a block-compressed texture, so gameplay keeps the four-times
 * smaller VRAM footprint without paying any encode cost. Graphics created after
 * the countdown (mid-song event images) deliberately stay RGBA: the stock PNG
 * path is cheaper than a compression pass on the main thread.
 *
 * The compressed payload is also the restore source. A CPU drop or a context
 * loss re-uploads the same blocks; a pixel read decodes them back to BGRA
 * instead of decoding the PNG again. No file is written anywhere.
 *
 * Kill switch: FNF_GFX_COMPRESS=0. Quality: FNF_GFX_COMPRESS_LEVEL=0..4.
 * Worker CPUs: FNF_GFX_COMPRESS_THREADS. Smallest compressed image:
 * FNF_GFX_COMPRESS_MIN (pixels).
 */
class GfxCompress
{
	/** GL_EXT_texture_compression_bptc / GL 4.2 core BC7. */
	public static inline var GL_BC7:Int = 0x8E8C;

	/** Compressed payloads encode whole 4x4 blocks. */
	static inline var BLOCK_BYTES:Int = 16;

	/** Fallback GPU limit until the real MAX_TEXTURE_SIZE probe succeeds. */
	static inline var DEFAULT_MAX_TEXTURE:Int = 16384;

	public static var enabled(default, null):Bool = true;
	public static var format(default, null):Int = 0;
	public static var formatName(default, null):String = '';
	// uber1 + linear weights: visually transparent on this art (PSNR ~56 dB)
	// while the load-time pass stays close to the decode cost it replaces.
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

	static var initialized:Bool = false;
	static var traceEnabled:Bool = false;
	/** Per-job lines (encode/done) only; FNF_GFX_COMPRESS_TRACE=1. */
	static var verboseTrace:Bool = false;
	static var probeState:Int = 0; // 0 = not probed, 1 = BC7 ready, 2 = unavailable
	static var maxTexture:Int = DEFAULT_MAX_TEXTURE;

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
		traceEnabled = Sys.getEnv('FNF_GFX_TRACE') == '1' || Sys.getEnv('FNF_GFX_COMPRESS_TRACE') == '1';
		verboseTrace = Sys.getEnv('FNF_GFX_COMPRESS_TRACE') == '1';

		var rawQuality:String = Sys.getEnv('FNF_GFX_COMPRESS_LEVEL');
		if (rawQuality != null && rawQuality.length > 0)
		{
			var parsed:Null<Int> = Std.parseInt(rawQuality);
			if (parsed != null) quality = parsed;
		}
		if (quality < 0) quality = 0;
		if (quality > TexCodec.MAX_QUALITY) quality = TexCodec.MAX_QUALITY;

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
		if (threads < 1) threads = 1;
		if (threads > 32) threads = 32;

		var rawMin:String = Sys.getEnv('FNF_GFX_COMPRESS_MIN');
		if (rawMin != null && rawMin.length > 0)
		{
			var parsedMin:Null<Int> = Std.parseInt(rawMin);
			if (parsedMin != null) minPixels = parsedMin;
		}
		if (minPixels < 0) minPixels = 0;
		#else
		enabled = false;
		#end

		// The native codec is a separate binary from this Haxe code. A stale lime
		// ndll (an Android build made without 'lime rebuild android') has no
		// lime_bc7_encode symbol; fail the pass once at startup instead of
		// failing every image in the middle of a load.
		if (enabled && !codecReady())
		{
			enabled = false;
			TraceManager.warn('trace.gfx.compress', 'GfxCompress native codec missing; textures stay RGBA');
		}

		TraceManager.info('trace.gfx.compress', 'GfxCompress init (enabled={}, level={}, threads={}, min={}px)',
			[Std.string(enabled), Std.string(quality), Std.string(threads), Std.string(minPixels)]);
	}

	/** One 4x4 encode/decode round trip: proves the linked ndll really has the codec. */
	static function codecReady():Bool
	{
		try
		{
			var source = UInt8Array.fromBytes(Bytes.alloc(4));
			var blocks = Bytes.alloc(16);
			return TexCodec.encodeBC7(source, blocks, 1, 1, 0, 1);
		}
		catch (e:Dynamic) {}
		return false;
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
	 * Probe the GL context for BC7 support. Called on the main thread from the
	 * first image load; a missing context is not fatal, the next image retries.
	 */
	static function probe():Bool
	{
		if (probeState == 1) return true;
		if (probeState == 2) return false;

		var context:Context3D = FlxG.stage != null ? FlxG.stage.context3D : null;
		if (context == null) return false;

		var supported:Bool = false;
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

				var values:Dynamic = gl.getParameter(GL.COMPRESSED_TEXTURE_FORMATS);
				if (values != null)
				{
					var count:Int = Std.int(values.length);
					for (i in 0...count)
					{
						if (untyped values[i] == GL_BC7)
						{
							supported = true;
							break;
						}
					}
				}

				if (!supported)
				{
					var extensions:Array<String> = gl.getSupportedExtensions();
					if (extensions != null)
					{
						for (name in extensions)
						{
							var lower:String = name.toLowerCase();
							if (lower.indexOf('bptc') >= 0)
							{
								supported = true;
								break;
							}
						}
					}
				}
			}
		}
		catch (e:Dynamic)
		{
			supported = false;
		}

		probeState = supported ? 1 : 2;
		if (supported)
		{
			format = GL_BC7;
			formatName = 'BC7';
			TraceManager.info('trace.gfx.compress', 'GfxCompress BC7 available (maxTexture={})', [Std.string(maxTexture)]);
			#if sys
			if (traceEnabled) Sys.println('[GfxCompress] BC7 available, maxTexture=' + Std.string(maxTexture));
			#end
		}
		else
		{
			TraceManager.info('trace.gfx.compress', 'GfxCompress no BC7 support; textures stay RGBA');
			#if sys
			if (traceEnabled) Sys.println('[GfxCompress] no BC7 support; textures stay RGBA');
			#end
		}
		return supported;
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
			if (verboseTrace)
			{
				#if sys
				Sys.println('[GfxCompress] encode ' + job.key + ' ' + Std.string(job.width) + 'x' + Std.string(job.height));
				#end
			}
			try
			{
				job.failed = !TexCodec.encodeBC7(job.source, job.result, job.width, job.height, quality, threads);
			}
			catch (e:Dynamic)
			{
				job.failed = true;
			}
			// The encoder is the last reader of these pixels. Dropping the reference
			// here is what lets the CPU copy actually die once the bitmap releases it;
			// anything that still points at the job (the restore closure, a queued
			// result) must never resurrect the full RGBA buffer.
			job.source = null;
			job.elapsedMs = (Timer.stamp() - started) * 1000.0;
			if (verboseTrace)
			{
				#if sys
				Sys.println('[GfxCompress] done ' + job.key + ' in ' + Std.string(Math.round(job.elapsedMs)) + 'ms failed=' + Std.string(job.failed));
				#end
			}

			mutex.acquire();
			finished++;
			doneJobs.push(job);
			mutex.release();
			doneLock.release();
		}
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
			// would pin `source` - the whole RGBA pixel buffer - for as long as the
			// restore closure lives, i.e. for the whole lifetime of the bitmap.
			var payload:Bytes = job.result;
			var payloadWidth:Int = job.width;
			var payloadHeight:Int = job.height;
			var decode = function():BitmapData return decodeToBitmap(payload, payloadWidth, payloadHeight);
			if (job.bitmap.setCompressedRGBA(job.result, format, decode))
			{
				installed++;
				bytes += job.result.length;
				pixels += job.width * job.height;
				encodeMs += job.elapsedMs;
				encodedCount++;
				if (traceEnabled)
				{
					#if sys
					Sys.println('[GfxCompress] ' + (job.key == null ? '(nokey)' : job.key)
						+ ' ' + Std.string(job.width) + 'x' + Std.string(job.height)
						+ ' -> ' + formatName + ' ' + Std.string(Math.round(job.result.length / 1024)) + 'KB'
						+ ' in ' + Std.string(Math.round(job.elapsedMs)) + 'ms');
					#end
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
		var flushMs:Float = (Timer.stamp() - waitStarted) * 1000.0;
		flushMsTotal += flushMs;

		if (installed > 0 || failed > 0)
		{
			var line:String = 'installed=' + Std.string(installed)
				+ ' failed=' + Std.string(failed)
				+ ' pixels=' + Std.string(Math.round(pixels))
				+ ' payloadMB=' + Std.string(Math.round(bytes / 1048576 * 10) / 10)
				+ ' encodeMs=' + Std.string(Math.round(encodeMs))
				+ ' flushMs=' + Std.string(Math.round(flushMs));
			TraceManager.info('trace.gfx.compress', 'GfxCompress ' + line);
			#if sys
			if (traceEnabled) Sys.println('[GfxCompress] ' + line);
			#end
		}
	}

	/** Decode a BC7 payload back into premultiplied BGRA BitmapData pixels. */
	public static function decodeToBitmap(bytes:Bytes, width:Int, height:Int):BitmapData
	{
		if (bytes == null || width <= 0 || height <= 0) return null;
		var raw:Bytes = Bytes.alloc(width * height * 4);
		if (!TexCodec.decodeBC7(bytes, raw, width, height, threads)) return null;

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
}
