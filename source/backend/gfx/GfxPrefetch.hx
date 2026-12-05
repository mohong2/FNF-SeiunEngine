package backend.gfx;

import flixel.graphics.FlxGraphic;
import mohong.TraceManager;
import Paths;
#if sys
import sys.FileSystem;
import sys.io.File;
#end

/**
 * Pre-loads the images a song's scripts and chart mention.
 *
 * The engine guarantees that anything already decoded before the countdown is
 * compressed during the load screen. Script-driven event images are normally
 * only touched when their event fires, which is exactly the mid-song PNG decode
 * this pass removes: scan the loaded Lua/HScript sources and the chart event
 * strings for image keys, resolve them with the same Paths logic the runtime
 * uses, and pre-load them (decode + BC7 encode + upload) before gameplay.
 *
 * It is a heuristic: a path assembled at runtime is missed and falls back to
 * the stock synchronous load. The scan is therefore bounded by a pixel budget
 * and a wall-clock budget, and only walks files that are already loaded for
 * this song.
 *
 * Kill switch: FNF_GFX_PREFETCH=0. Pixel budget: FNF_GFX_PREFETCH_MAX_MP
 * (megapixels, default 128). Time budget: FNF_GFX_PREFETCH_MAX_MS (default
 * 4000). Trace: FNF_GFX_TRACE=1 or FNF_GFX_PREFETCH_TRACE=1.
 */
class GfxPrefetch
{
	public static var enabled(default, null):Bool = true;
	public static var maxPixels(default, null):Float = 128 * 1024 * 1024;
	public static var maxMs(default, null):Float = 4000;

	/** Prefetched graphics whose useCount tells whether an image was really needed. */
	static var tracked:Array<FlxGraphic> = [];
	static var trackedKeys:Array<String> = [];
	/** Prefetched graphics are pinned for the song: the periodic purge runs on a
	 *  useCount that stays 0 until an event fires, and would otherwise destroy
	 *  exactly the images this pass paid to load. Cleared at state leave. */
	static var pinned:Map<FlxGraphic, Bool> = new Map();
	static var traceEnabled:Bool = false;
	/** Per-script / per-image lines only; FNF_GFX_PREFETCH_TRACE=1. */
	static var verboseTrace:Bool = false;
	static var initialized:Bool = false;

	static var prefetchedCount:Int = 0;
	static var prefetchedPixels:Float = 0;
	static var resolvedCount:Int = 0;
	static var skippedBudget:Int = 0;
	static var literalCount:Int = 0;

	public static function init():Void
	{
		if (initialized) return;
		initialized = true;
		#if sys
		enabled = Sys.getEnv('FNF_GFX_PREFETCH') != '0';
		traceEnabled = Sys.getEnv('FNF_GFX_TRACE') == '1' || Sys.getEnv('FNF_GFX_PREFETCH_TRACE') == '1';
		verboseTrace = Sys.getEnv('FNF_GFX_PREFETCH_TRACE') == '1';
		var raw:String = Sys.getEnv('FNF_GFX_PREFETCH_MAX_MP');
		if (raw != null && raw.length > 0)
		{
			var parsed:Null<Float> = Std.parseFloat(raw);
			if (parsed != null && parsed >= 0) maxPixels = parsed * 1024 * 1024;
		}
		var rawMs:String = Sys.getEnv('FNF_GFX_PREFETCH_MAX_MS');
		if (rawMs != null && rawMs.length > 0)
		{
			var parsedMs:Null<Float> = Std.parseFloat(rawMs);
			if (parsedMs != null && parsedMs > 0) maxMs = parsedMs;
		}
		#else
		enabled = false;
		#end
	}

	/**
	 * Scan the loaded scripts + chart events and pre-load every image key that
	 * resolves to a real image file, within the pixel and time budgets.
	 */
	public static function prefetchSong(scriptPaths:Array<String>, events:Array<Dynamic>):Void
	{
		if (!initialized) init();
		if (!enabled || scriptPaths == null) return;

		var started:Float = haxe.Timer.stamp();
		if (traceEnabled)
		{
			#if sys
			Sys.println('[GfxPrefetch] start scripts=' + Std.string(scriptPaths.length)
				+ ' events=' + Std.string(events == null ? 0 : events.length));
			#end
		}
		var keys:Map<String, Bool> = new Map();
		for (path in scriptPaths)
		{
			if (path == null || path.length == 0) continue;
			var text:String = null;
			try
			{
				#if sys
				if (FileSystem.exists(path)) text = File.getContent(path);
				#end
			}
			catch (e:Dynamic) {}
			if (text == null) continue;
			var scriptStarted:Float = haxe.Timer.stamp();
			collectLiterals(text, keys);
			if (verboseTrace)
			{
				#if sys
				Sys.println('[GfxPrefetch] script ' + path + ' chars=' + Std.string(text.length)
					+ ' ms=' + Std.string(Math.round((haxe.Timer.stamp() - scriptStarted) * 1000)));
				#end
			}
		}
		if (events != null)
		{
			for (event in events)
			{
				if (event == null) continue;
				for (field in ['v1', 'v2'])
				{
					var value:Dynamic = Reflect.field(event, field);
					if (!Std.isOfType(value, String)) continue;
					var key:String = acceptKey(cast value);
					if (key != null) keys.set(key, true);
				}
			}
		}
		var literalTotal:Int = 0;
		for (_ in keys.keys()) literalTotal++;
		literalCount += literalTotal;
		if (traceEnabled)
		{
			#if sys
			Sys.println('[GfxPrefetch] keys=' + Std.string(literalTotal)
				+ ' scanMs=' + Std.string(Math.round((haxe.Timer.stamp() - started) * 1000)));
			#end
		}

		var deadline:Float = maxMs > 0 ? started + maxMs / 1000.0 : 0;
		var batchPixels:Float = 0;
		var timeStopped:Int = 0;
		for (key in keys.keys())
		{
			if (deadline > 0 && haxe.Timer.stamp() > deadline)
			{
				timeStopped++;
				continue;
			}
			var path:String = Paths.imagePath(key);
			if (path == null)
			{
				skippedBudget++;
				continue;
			}
			resolvedCount++;
			var pixels:Float = pngPixels(path);
			if (maxPixels > 0 && prefetchedPixels + pixels > maxPixels)
			{
				skippedBudget++;
				continue;
			}

			if (verboseTrace)
			{
				#if sys
				Sys.println('[GfxPrefetch] load ' + key + ' <- ' + path + ' px=' + Std.string(Math.round(pixels)));
				#end
			}
			var graphic:FlxGraphic = null;
			try
			{
				graphic = Paths.tryImage(key);
			}
			catch (e:Dynamic) {}
			if (graphic == null) continue;

			// Keep the graphic in the state cache: Paths.clearUnusedMemory() runs
			// right after this pass and drops every useCount 0 entry. Without this
			// marker the whole prefetch would be purged before the first note.
			Paths.trackLocalAsset(path);

			prefetchedCount++;
			prefetchedPixels += pixels;
			batchPixels += pixels;
			tracked.push(graphic);
			trackedKeys.push(key);
			pinned.set(graphic, true);

			// Keep the CPU peak bounded: encode + drop each batch before the
			// next one decodes, exactly like the boot preloader does.
			if (batchPixels >= 16 * 1024 * 1024)
			{
				GfxCompress.flush();
				GfxMemory.commitPending('prefetch');
				batchPixels = 0;
			}
		}

		GfxCompress.flush();
		GfxMemory.commitPending('prefetch');

		var elapsed:Float = (haxe.Timer.stamp() - started) * 1000;
		var line:String = 'scripts=' + Std.string(scriptPaths.length)
			+ ' literals=' + Std.string(literalCount)
			+ ' resolved=' + Std.string(resolvedCount)
			+ ' loaded=' + Std.string(prefetchedCount)
			+ ' budget=' + Std.string(Math.round(prefetchedPixels / 1048576 * 10) / 10) + 'MP'
			+ ' skipped=' + Std.string(skippedBudget)
			+ ' late=' + Std.string(timeStopped)
			+ ' ms=' + Std.string(Math.round(elapsed));
		TraceManager.info('trace.gfx.prefetch', 'GfxPrefetch ' + line);
		#if sys
		if (traceEnabled) Sys.println('[GfxPrefetch] ' + line);
		#end
	}

	/**
	 * Collect image-looking quoted literals with a plain character scan. A
	 * regex over untrusted mod sources is both slower and a hazard (a runaway
	 * global match loop freezes the loading screen), and the accepted alphabet
	 * is ASCII anyway.
	 */
	static function collectLiterals(text:String, into:Map<String, Bool>):Void
	{
		if (text == null || text.length == 0) return;
		var length:Int = text.length;
		var i:Int = 0;
		while (i < length)
		{
			var c:Int = text.charCodeAt(i);
			if (c != 39 && c != 34)
			{
				i++;
				continue;
			}
			var quote:Int = c;
			var start:Int = i + 1;
			var j:Int = start;
			while (j < length)
			{
				var d:Int = text.charCodeAt(j);
				if (d == 92)
				{
					j += 2;
					continue;
				}
				if (d == quote || d == 10 || d == 13) break;
				j++;
			}
			var span:Int = j - start;
			if (span > 0 && span <= 200)
			{
				var key:String = acceptKey(text.substr(start, span));
				if (key != null) into.set(key, true);
			}
			i = j + 1;
		}
	}

	/** Reject obvious non-path literals before touching the file system. */
	static function acceptKey(raw:String):String
	{
		if (raw == null) return null;
		var key:String = StringTools.trim(raw);
		if (key.length < 2 || key.length > 200) return null;
		if (key.indexOf('http') == 0) return null;
		if (key.indexOf('assets/') == 0 || key.indexOf('mods/') == 0) return null;
		if (key.charAt(0) == '/' || key.charAt(0) == '\\') return null;
		if (key.endsWith('.png')) key = key.substr(0, key.length - 4);
		if (key.length < 2) return null;

		for (i in 0...key.length)
		{
			var c:Int = key.charCodeAt(i);
			var ok:Bool = (c >= 97 && c <= 122) || (c >= 65 && c <= 90) || (c >= 48 && c <= 57)
				|| c == 95 || c == 45 || c == 46 || c == 47 || c == 32;
			if (!ok) return null;
		}
		return key;
	}

	/** Width*height from the PNG IHDR, or 0 when the file is not a readable PNG. */
	static function pngPixels(path:String):Float
	{
		#if sys
		var width:Int = 0;
		var height:Int = 0;
		var handle = null;
		try
		{
			handle = File.read(path, true);
			var head = handle.read(24);
			if (head.length >= 24 && head.get(0) == 0x89 && head.get(1) == 0x50 && head.get(2) == 0x4E && head.get(3) == 0x47)
			{
				width = (head.get(16) << 24) | (head.get(17) << 16) | (head.get(18) << 8) | head.get(19);
				height = (head.get(20) << 24) | (head.get(21) << 16) | (head.get(22) << 8) | head.get(23);
			}
		}
		catch (e:Dynamic) {}
		if (handle != null)
		{
			try handle.close() catch (e:Dynamic) {}
		}
		if (width <= 0 || height <= 0) return 0;
		return width * height;
		#else
		return 0;
		#end
	}

	/** True while a prefetched graphic must survive the periodic cache purge. */
	public static function isPinned(graphic:FlxGraphic):Bool
	{
		return graphic != null && pinned.exists(graphic);
	}

	/** At state leave, report how many prefetched images were actually used. */
	public static function reportUsage():Void
	{
		if (traceEnabled && tracked.length > 0)
		{
			var used:Int = 0;
			for (graphic in tracked)
			{
				if (graphic != null && graphic.useCount > 0) used++;
			}
			#if sys
			Sys.println('[GfxPrefetch] used ' + Std.string(used) + '/' + Std.string(tracked.length)
				+ ' of ' + Std.string(prefetchedCount) + ' prefetched images');
			#end
		}
		tracked = [];
		trackedKeys = [];
		pinned = new Map();
	}
}
