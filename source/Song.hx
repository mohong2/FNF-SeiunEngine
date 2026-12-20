package;

import haxe.Json;
import openfl.utils.Assets;
import Section;
import Note;

typedef SwagSong =
{
	var song:String;
	var notes:Array<SwagSection>;
	var events:Array<Dynamic>;
	var bpm:Float;
	var needsVoices:Bool;
	var speed:Float;
	var offset:Float;

	var player1:String;
	var player2:String;
	var gfVersion:String;
	var stage:String;
	var format:String;

	@:optional var gameOverChar:String;
	@:optional var gameOverSound:String;
	@:optional var gameOverLoop:String;
	@:optional var gameOverEnd:String;

	@:optional var disableNoteRGB:Bool;

	/** Multi-key: chart key count (0-based: 3 = 4K, 8 = 9K). Old 4K charts lack the field and default to 3. */
	@:optional var mania:Null<Int>;

	@:optional var arrowSkin:String;
	@:optional var splashSkin:String;
	@:optional var difficultyName:String; // original chart difficulty (osu Version / Malody meta.version)

	/** Original chart creator/mapper carried over on osu!/Malody import. */
	@:optional var chartCreator:String;
	/** Original music artist carried over on osu!/Malody import. */
	@:optional var chartArtist:String;
	/** Original source string carried over on osu!/Malody import. */
	@:optional var chartSource:String;
	/** Original tags string carried over on osu!/Malody import. */
	@:optional var chartTags:String;

	public var validScore:Null<Bool>;
}


class Song
{
	public var song:String = null;
	public var notes:Array<SwagSection>;
	public var events:Array<Dynamic>;
	public var bpm:Float;
	public var needsVoices:Bool = true;
	public var arrowSkin:String;

	public var splashSkin:String;
	public var gameOverChar:String;
	public var gameOverSound:String;
	public var gameOverLoop:String;
	public var gameOverEnd:String;
	public var disableNoteRGB:Bool = false;
	public var mania:Null<Int> = 3;
	public var speed:Float = 1;
	public var stage:String;
	public var player1:String = 'bf';
	public var player2:String = 'dad';
	public var gfVersion:String = 'gf';

	public var mapper:String = 'N/A';
	public var musican:String = 'N/A';

	static public var isNewVersion:Bool = false;

	/**
	 * Identity of a cached chart skeleton: the chart bytes are covered by the source signature.
	 * v2: the scanner can be the C++ one (ChartNative) and the skeleton carries the flat range view;
	 * a v1 file must never be replayed as if it had been produced by this code.
	 */
	static inline final SKELETON_CACHE_CONFIG:String = 'chartstream-scan-v2';

	private static function onLoadJson(songJson:Dynamic) // Convert old charts to newest format
	{
		if (songJson.mania == null)
			songJson.mania = Note.defaultMania;

		if (songJson.gfVersion == null)
		{
			songJson.gfVersion = songJson.player3;
			songJson.player3 = null;
		}

		if (songJson.events == null)
		{
			songJson.events = [];
			for (secNum in 0...songJson.notes.length)
			{
				var sec:SwagSection = songJson.notes[secNum];

				var i:Int = 0;
				var notes:Array<Dynamic> = sec.sectionNotes;
				var len:Int = notes.length;
				while (i < len)
				{
					var note:Array<Dynamic> = notes[i];
					if (note[1] < 0)
					{
						songJson.events.push([note[0], [[note[2], note[3], note[4]]]]);
						notes.remove(note);
						len = notes.length;
					}
					else
						i++;
				}
			}
		}
	}

	public function new(song, notes, bpm)
	{
		this.song = song;
		this.notes = notes;
		this.bpm = bpm;
	}

	public static var chartPath:String;
	public static var loadedSongName:String;

	// ── Turbo chart DOM release guard ──
	// Remembers the reload arguments and identity token of the last real (non-events) chart
	// loadFromJson. Before dropping per-note data under Turbo, PlayState checks the token so a
	// restart can always reload the same chart from disk. SONG assigned by editors or scripts has no token and is skipped.
	public static var lastChartReloadJson:String;
	public static var lastChartReloadFolder:String;
	public static var lastChartToken:Int = 0;

	/** Trims exactly like StringTools.trim, but returns the original string when there is nothing to trim.
	 *  A multi-hundred-MB chart JSON would otherwise be copied twice, doubling the load peak. */
	static function trimChartJson(s:String):String
	{
		if (s == null) return null;
		var len:Int = s.length;
		var start:Int = 0;
		while (start < len && isJsonSpace(s, start)) start++;
		var end:Int = len;
		while (end > start && isJsonSpace(s, end - 1)) end--;
		if (start == 0 && end == len) return s;
		if (start >= end) return '';
		return s.substr(start, end - start);
	}

	/** Same whitespace test as StringTools.isSpace (tab/LF/VT/FF/CR/space). */
	inline static function isJsonSpace(s:String, pos:Int):Bool
	{
		var c:Int = s.charCodeAt(pos);
		return (c > 8 && c < 14) || c == 32;
	}

	/**
	 * Reads the chart text for hashing, using the same lookup order as the online GameClient.
	 * `online/GameClient.hx` calls it to hash the host's chart
	 * (`Md5.encode(Song.loadRawSong(...))` -> `verifyChart`) and `online/states/RoomState.hx`
	 * uses it for the local chart preview. This engine's `Song` had no raw-text accessor:
	 * `loadFromJson()` parses straight away and `getChart()` swallows a missing file by
	 * returning `null`, so neither can be reused here (the hash must be of the same bytes the host read).
	 *
	 * Guarded by ONLINE_ALLOWED because its only caller is the online slice.
	 */
	#if ONLINE_ALLOWED
	public static function loadRawSong(jsonInput:String, ?folder:String):String
	{
		var rawJson = null;

		var formattedFolder:String = Paths.formatToSongPath(folder);
		var formattedSong:String = Paths.formatToSongPath(jsonInput);
		#if MODS_ALLOWED
		var moddyFile:String = Paths.modsJson(formattedFolder + '/' + formattedSong);
		if (FileSystem.exists(moddyFile)) {
			rawJson = File.getContent(moddyFile).trim();
		}
		#end

		if (rawJson == null) {
			// The function is guarded as `#if sys / #else`; the `#else` branch is written as
			// `#elseif (ONLINE_ALLOWED)` so that every line of this function sits inside an
			// ONLINE_ALLOWED guard. The function itself is only compiled when ONLINE_ALLOWED is
			// set, so the branch selection is unchanged.
			#if (sys && ONLINE_ALLOWED)
			if (FileSystem.exists(Paths.json(formattedFolder + '/' + formattedSong)))
				rawJson = File.getContent(Paths.json(formattedFolder + '/' + formattedSong));
			#elseif (ONLINE_ALLOWED)
			rawJson = Assets.getText(Paths.json(formattedFolder + '/' + formattedSong));
			#end

			if (rawJson == null) {
				throw new haxe.Exception("Missing file: " + Paths.json(formattedFolder + '/' + formattedSong));
			}

			rawJson = trimChartJson(rawJson);
		}

		while (!rawJson.endsWith("}")) {
			rawJson = rawJson.substr(0, rawJson.length - 1);
			// LOL GOING THROUGH THE BULLSHIT TO CLEAN IDK WHATS STRANGE
		}

		return rawJson;
	}

	/**
	 * Streaming variant of loadRawSong() that only returns the MD5 of the same bytes.
	 *
	 * Md5.encode(Song.loadRawSong(...)) reads the whole file into one string first, which
	 * doubles peak memory; this reads in chunks and hashes incrementally, so the peak is a
	 * single read buffer. It is used only for large files and matches the old hash exactly.
	 * (verified on real charts).
	 */
	public static function hashRawSong(jsonInput:String, ?folder:String):String
	{
		var path:String = rawSongPath(jsonInput, folder);
		if (path != null && ChartStream.isLargeChart(path))
			return Md5Stream.hashChartFile(path);
		return haxe.crypto.Md5.encode(loadRawSong(jsonInput, folder));
	}

	/** Same lookup order as loadRawSong(): mod directory first, then the base directory. */
	static function rawSongPath(jsonInput:String, ?folder:String):String
	{
		#if sys
		var formattedFolder:String = Paths.formatToSongPath(folder);
		var formattedSong:String = Paths.formatToSongPath(jsonInput);
		#if MODS_ALLOWED
		var moddyFile:String = Paths.modsJson(formattedFolder + '/' + formattedSong);
		if (FileSystem.exists(moddyFile)) return moddyFile;
		#end
		var plainFile:String = Paths.json(formattedFolder + '/' + formattedSong);
		if (FileSystem.exists(plainFile)) return plainFile;
		#end
		return null;
	}
	#end

	#if sys
	/**
	 * Part files of a segmented chart, or null for an ordinary one-file chart (ChartParts).
	 *
	 * `chartFile` is the one-file chart that resolved, when one did: its directory is
	 * authoritative, so parts are only looked for next to it. ChartParts.detect() itself refuses
	 * to auto-detect while `<song>.json` exists, which is what keeps the numeric difficulties of
	 * a normal song from being merged into one chart.
	 *
	 * When no chart file exists at all -- the shape every segmented chart has -- the engine's
	 * normal lookup order is walked instead, because there is no file to derive the directory
	 * from.
	 *
	 * Parts are named after the SONG folder, not after the difficulty-suffixed chart key: Freeplay
	 * asks for "miragist-0" inside "miragist", and the parts are miragist-0.json .. miragist-28.json.
	 */
	static function resolveChartParts(formattedFolder:String, formattedSong:String, chartFile:String):Array<String>
	{
		// The player decides how much to trust the layout (Options > Advanced, see ChartParts.MODE_*).
		// MODE_OFF short-circuits to the stock one-chart-per-file behavior before anything is probed,
		// so a player who wants the old per-difficulty layout pays nothing for this feature.
		// A choice made at song select (the multi-file hotkey in Freeplay) wins over the saved option.
		var mode:String = ChartParts.effectiveSongMode(formattedFolder, ClientPrefs.segmentedChartMode());
		if (ChartParts.normalizeMode(mode) == ChartParts.MODE_OFF) return null;

		// formattedFolder is the song and formattedSong is the requested chart key ("miragist" vs
		// "miragist-0"); ChartParts.resolveForChart() tries both, song first.
		if (chartFile != null)
			return ChartParts.resolveForChart(dirOf(chartFile), formattedFolder, formattedSong, mode);

		for (dir in splitChartDirs(formattedFolder))
		{
			var parts:Array<String> = ChartParts.resolveForChart(dir, formattedFolder, formattedSong, mode);
			if (parts != null && parts.length > 0) return parts;
		}
		return null;
	}

	/** Directories a chart could live in, in the order Paths resolves them, for the file-less case above. */
	static function splitChartDirs(formattedFolder:String):Array<String>
	{
		var dirs:Array<String> = [];
		#if MODS_ALLOWED
		if (Paths.currentModDirectory != null && Paths.currentModDirectory.length > 0)
			dirs.push(Paths.mods(Paths.currentModDirectory + '/data/' + formattedFolder));
		dirs.push(Paths.mods('data/' + formattedFolder));
		#end
		dirs.push(Paths.getPreloadPath('data/' + formattedFolder));
		return dirs;
	}

	/** Directory part of a path, separator included; null when `path` is null. */
	static function dirOf(path:String):String
	{
		if (path == null) return null;
		var cut:Int = path.lastIndexOf('/');
		var backslash:Int = path.lastIndexOf('\\');
		if (backslash > cut) cut = backslash;
		return cut < 0 ? '' : path.substr(0, cut + 1);
	}
	#end

	/**
	 * Byte-streaming load for large charts (ChartStream).
	 *
	 * Enabled only when all of the following hold (otherwise the caller falls back to a full parse):
	 *   - sys target and the chart file on disk is >= ChartStream.MIN_STREAM_BYTES;
	 *   - not events.json;
	 *   - convertTo is psych_v1;
	 *   - the events array is readable from the top level;
	 *   - not CNE format.
	 *
	 * A segmented chart (several part files, no `<song>.json`) is loaded through the same route
	 * whatever the part sizes are, because merging it needs the byte ranges only a scan produces.
	 *
	 * The returned SwagSong has empty notes[].sectionNotes: the real notes are read per section
	 * in PlayState.generateSong from the byte ranges recorded in __seiunStream, then dropped.
	 * Note re-encoding cannot happen at skeleton stage, so the data needed for it is recorded
	 * here and applied by the reader through ChartStream.rewriteSectionNotes().
	 */
	static function tryLoadStreaming(jsonInput:String, ?folder:String, convertTo:String):SwagSong
	{
		#if sys
		try
		{
			return tryLoadStreamingInner(jsonInput, folder, convertTo);
		}
		catch (e:Dynamic)
		{
			// Any scan / normalisation / re-encode problem falls back to a full parse.
			// The skeleton data itself must be correct: a missing sectionNotes crashes on the
			// convert() iteration in native code, which no Haxe try/catch can stop.
			return null;
		}
		#else
		return null;
		#end
	}

	static function tryLoadStreamingInner(jsonInput:String, ?folder:String, convertTo:String):SwagSong
	{
		#if sys
		// Scan/convert timers: generateSong's trace only starts once PlayState builds the note list,
		// so everything before it (scan + convert + events) is measured here.
		var __tSong0:Float = haxe.Timer.stamp();
		var __tScan:Float = __tSong0;
		var __tConvert:Float = __tSong0;
		if (jsonInput == 'events') return null;
		if (convertTo != null && convertTo.length > 0 && convertTo != 'psych_v1') return null;

		var formattedFolder:String = Paths.formatToSongPath(folder);
		var formattedSong:String = Paths.formatToSongPath(jsonInput);

		// One-file chart, if the song has one. Kept separate from the size test below because a
		// segmented chart has no such file at all and this is what tells the two apart.
		var chartFile:String = null;

		// Packed chart (tools/chartpack): a one-file <song>.chartpack wins over JSON.  It is always
		// streamed, however small the container is, because its notes are not JSON text.
		#if MODS_ALLOWED
		if (Paths.currentModDirectory != null && Paths.currentModDirectory.length > 0)
		{
			var modPack:String = Paths.mods(Paths.currentModDirectory + '/data/' + formattedFolder + '/' + formattedSong + ChartPack.EXT);
			if (FileSystem.exists(modPack)) chartFile = modPack;
		}
		if (chartFile == null)
		{
			var modPack:String = Paths.mods('data/' + formattedFolder + '/' + formattedSong + ChartPack.EXT);
			if (FileSystem.exists(modPack)) chartFile = modPack;
		}
		#end
		if (chartFile == null)
		{
			var plainPack:String = Paths.getPreloadPath('data/' + formattedFolder + '/' + formattedSong + ChartPack.EXT);
			if (FileSystem.exists(plainPack)) chartFile = plainPack;
		}

		if (chartFile == null)
		{
			#if MODS_ALLOWED
			var moddyFile:String = Paths.modsJson(formattedFolder + '/' + formattedSong);
			if (FileSystem.exists(moddyFile))
				chartFile = moddyFile;
			#end

			if (chartFile == null)
			{
				var plainFile:String = Paths.json(formattedFolder + '/' + formattedSong);
				if (FileSystem.exists(plainFile))
					chartFile = plainFile;
			}
		}

		var isPack:Bool = ChartPack.isPack(chartFile);
		var path:String = (chartFile != null && (isPack || ChartStream.isLargeChart(chartFile))) ? chartFile : null;

		// ── Segmented chart ──
		// A chart whose sections live in several files (see ChartParts) is ONE chart, not one
		// chart per file: the whole set is scanned into a single skeleton and PlayState reads
		// every section from the part that owns it. This is also the only route for such a song,
		// since it has no <song>.json for the resolution above to find.
		var parts:Array<String> = resolveChartParts(formattedFolder, formattedSong, chartFile);
		var scanningParts:Bool = (parts != null && parts.length > 0);
		if (scanningParts)
			path = parts[0];
		else if (path == null)
			return null;
		else if (!isPack)
			parts = [path];
		// A numbered pack set is resolved by ChartParts; only a standalone pack is a one-file chart.
		var packedChart:Bool = ChartPack.anyPack(parts);


		// Skeleton cache (ChartCache): a scan reads every byte of the chart, so an unchanged chart
		// reuses its skeleton, section ranges and note count instead of scanning again. Only the
		// scanned value is stored, so everything below runs exactly as it does after a fresh scan.
		var cacheEnabled:Bool = ClientPrefs.data.chartCache;
		var scanFromCache:Bool = false;
		var scan:ChartStream.ChartScanResult = null;
		// Raw events arrays a native scan returns for the parts after part 0 (see mergeNativeEvents).
		var nativeEvents:Array<String> = null;
		var nativeScanMs:Float = -1;
		if (cacheEnabled)
		{
			scan = cast ChartCache.loadSkeleton(parts, SKELETON_CACHE_CONFIG);
			scanFromCache = (scan != null);
		}
		if (scan == null)
		{
			#if cpp
			// Native scanner (C++): the Haxe cursor walks every byte of every part on one thread; on a
			// 45 GB chart that walk is a large share of the load. ChartNative does the same walk on all
			// cores and returns the same skeleton/ranges/note count. Every failure falls through to the
			// Haxe path below, which stays the reference implementation.
			if (ClientPrefs.data.nativeChartParse && !packedChart && parts != null && parts.length > 0)
			{
				try
				{
					var nativeScan:ChartNative.NativeScanResult = ChartNative.scanParts(parts, 0);
					if (nativeScan != null && nativeScan.skeletonJson != null)
					{
						scan = nativeScanToScan(nativeScan);
						nativeEvents = nativeScan.eventsJson;
						nativeScanMs = nativeScan.scanMs;
					}
				}
				catch (e:Dynamic)
				{
					scan = null;
				}
			}
			#end
			if (scan == null)
			{
				try
				{
					scan = scanningParts ? ChartStream.scanParts(parts) : ChartStream.scan(path);
				}
				catch (e:Dynamic)
				{
					return null;
				}
				if (scan == null || scan.chart == null) return null;
			}
		}
		if (scan.chart == null) return null;
		// Cache a freshly produced skeleton here, once, for both scan routes (native and Haxe); a
		// skeleton that already came from the cache is not written back.
		if (cacheEnabled && !scanFromCache) ChartCache.saveSkeleton(parts, SKELETON_CACHE_CONFIG, scan);
		__tScan = haxe.Timer.stamp();

		// Flat view of the section byte ranges: ChartNative.foldParts() reads these directly, so the
		// per-section range objects never have to be unwrapped one by one in Haxe. Built here for
		// every streamed chart (cache hit included), so PlayState can use it without caring where the
		// skeleton came from.
		var flatStart:Array<Float> = null;
		var flatLen:Array<Int> = null;
		var flatPart:Array<Int> = null;
		#if cpp
		if (ClientPrefs.data.nativeChartParse && scan.ranges != null)
		{
			var rangeCount:Int = scan.ranges.length;
			flatStart = []; flatStart.resize(rangeCount);
			flatLen = []; flatLen.resize(rangeCount);
			flatPart = []; flatPart.resize(rangeCount);
			for (i in 0...rangeCount)
			{
				var range:ChartStream.ChartSectionRange = scan.ranges[i];
				if (range == null) continue;
				flatStart[i] = range.start;
				flatLen[i] = range.len;
				flatPart[i] = range.part;
			}
		}
		#end


		var chart:Dynamic = scan.chart;
		if (Reflect.hasField(chart, 'codenameChart')) return null;


		// psych 1.0 keeps the chart body in a song sub-object
		isNewVersion = true;
		if (Reflect.hasField(chart, 'song'))
		{
			var subSong:Dynamic = Reflect.field(chart, 'song');
			if (subSong != null && Type.typeof(subSong) == TObject)
			{
				chart = subSong;
				if (Reflect.field(chart, 'format') == null) isNewVersion = false;
			}
		}


		#if cpp
		// Native scan: parts after part 0 contribute their chart-level events as raw JSON (part 0's
		// own events already travelled inside the skeleton). Merge exactly like ChartStream.scanParts().
		if (nativeEvents != null && nativeEvents.length > 0)
			mergeNativeEvents(chart, nativeEvents);
		#end

		var ev:Dynamic = Reflect.field(chart, 'events');
		if (ev == null || !Std.isOfType(ev, Array))
		{
			// An absent events field is normal data, not a reason to give up on streaming -- onLoadJson()
			// fills it in anyway. Refusing here sent a multi-GB chart through the full Json.parse below,
			// which is what froze song select on charts that simply omit the field.
			// ChartStream.maySynthesizeEvents() names the one case that still needs the materialised
			// chart: a legacy chart whose events are negative-data notes inside sectionNotes.
			if (!ChartStream.maySynthesizeEvents(scan, scanningParts))
			{
				trace('Chart ' + jsonInput + ': has negative note data (legacy events) and no events array;'
					+ ' not streaming, falling back to a full parse');
				return null;
			}
			ev = [];
			Reflect.setField(chart, 'events', ev);
		}


		// Format normalisation: run the same convert() on the skeleton. Its sectionNotes are
		// empty, so only section-level scalars are touched; note re-encoding stays with the reader.
		// note re-encoding is left to the reader.
		var fmt:String = Reflect.field(chart, 'format');
		if (fmt == null) fmt = 'unknown';
		// 引擎兼容层要的是文件原本写的 format: 下面的归一化会把老谱面改写成
		// psych_v1_convert, 之后就分不清 "1.0.4 原生谱面" 和 "被本引擎升级过的老谱面"。
		Reflect.setField(chart, '__seiunOrigFormat', fmt);
		var needRewrite:Bool = !fmt.startsWith('psych_v1');
		if (needRewrite)
		{
			Reflect.setField(chart, 'format', 'psych_v1_convert');
			convert(chart);
			isNewVersion = true;
		}


		// A whitespace-only difficulty name is not written back out
		if (Reflect.field(chart, 'difficultyName') != null)
		{
			var dn:String = Std.string(Reflect.field(chart, 'difficultyName'));
			if (StringTools.trim(dn).length == 0) Reflect.deleteField(chart, 'difficultyName');
		}


		if (scanningParts)
			trace('Segmented chart: ' + parts.length + ' part file(s) -> ' + scan.ranges.length + ' sections');

		if (jsonInput != 'events') StageData.loadDirectory(chart);
		onLoadJson(chart);


		lastChartReloadJson = jsonInput;
		lastChartReloadFolder = folder;
		++lastChartToken;
		Reflect.setField(chart, '__seiunToken', lastChartToken);
		setReloadRecipe(chart, jsonInput, folder);


		// convert()'s re-encoding rule is the chart-level mania (not the per-note Change Mania);
		// onLoadJson already filled a missing mania with Note.defaultMania, so this matches what
		// convert() would compute.
		var rawMania:Dynamic = Reflect.field(chart, 'mania');
		var mania:Int = (rawMania != null && Std.int(rawMania) >= 0 && Std.int(rawMania) < Note.ammo.length)
			? Std.int(rawMania) : Note.defaultMania;
		var ammo:Int = Note.ammo[mania];


		Reflect.setField(chart, '__seiunStream', {
			path: path,
			paths: parts,
			packed: packedChart,
			ranges: scan.ranges,
			// Flat range view for ChartNative.foldParts(); null when the native switch is off.
			nativeRanges: (flatStart != null) ? { start: flatStart, len: flatLen, part: flatPart } : null,
			// Note entries counted while scanning; PlayState uses it as its materialisation budget.
			// noteCount crosses a Dynamic boundary and is read back through Reflect, so it is stored
			// as a Float: an Int64 field would come back as a boxed cpp.Int64. scan.noteCount is a
			// real Int64 on both paths (a fresh scan and a skeleton-cache hit, see
			// ChartStream.loadSkeleton), and i64ToFloat converts it exactly up to 2^53.
			noteCount: ChartStream.i64ToFloat(scan.noteCount),
			ammo: ammo,
			rewrite: needRewrite
		});
		__tConvert = haxe.Timer.stamp();
		trace('Chart load phases (Song): scan=' + Std.int((__tScan - __tSong0) * 1000) + 'ms'
			+ ' convert+events=' + Std.int((__tConvert - __tScan) * 1000) + 'ms'
			+ ' total=' + Std.int((__tConvert - __tSong0) * 1000) + 'ms'
			+ ' parts=' + ((parts != null) ? parts.length : 1)
			+ ' sections=' + scan.ranges.length + ' notes=' + haxe.Int64.toStr(scan.noteCount)
			+ ' cache=' + (scanFromCache ? 'hit' : (cacheEnabled ? 'miss' : 'off'))
			+ ((nativeScanMs >= 0) ? ' nativeScan=' + Std.int(nativeScanMs) + 'ms' : ''));
		return cast chart;
		#else
		return null;
		#end
	}

	public static function loadFromJson(jsonInput:String, ?folder:String, ?convertTo:String = 'psych_v1'):SwagSong
	{
		// Large charts stream from disk; null means the conditions were not met, so fall through
		// to the full parse below.
		var streamed:SwagSong = tryLoadStreaming(jsonInput, folder, convertTo);
		if (streamed != null) return streamed;

		var rawJson = null;
		
		var formattedFolder:String = Paths.formatToSongPath(folder);
		var formattedSong:String = Paths.formatToSongPath(jsonInput);
		#if MODS_ALLOWED
		var moddyFile:String = Paths.modsJson(formattedFolder + '/' + formattedSong);
		if(FileSystem.exists(moddyFile)) {
			rawJson = trimChartJson(File.getContent(moddyFile));
		}
		#end

		if(rawJson == null) {
			#if sys
			rawJson = trimChartJson(File.getContent(Paths.json(formattedFolder + '/' + formattedSong)));
			#else
			rawJson = trimChartJson(Assets.getText(Paths.json(formattedFolder + '/' + formattedSong)));
			#end
		}

		while (!rawJson.endsWith("}"))
		{
			rawJson = rawJson.substr(0, rawJson.length - 1);
			// LOL GOING THROUGH THE BULLSHIT TO CLEAN IDK WHATS STRANGE
		}

		// FIX THE CASTING ON WINDOWS/NATIVE
		// Windows???
		// trace(songData);

		// trace('LOADED FROM JSON: ' + songData.notes);
		/* 
			for (i in 0...songData.notes.length)
			{
				trace('LOADED FROM JSON: ' + songData.notes[i].sectionNotes);
				// songData.notes[i].sectionNotes = songData.notes[i].sectionNotes
			}

				daNotes = songData.notes;
				daSong = songData.song;
				daBpm = songData.bpm; */

		// convertTo defaults to 'psych_v1' (old charts are upgraded); pass '' to skip normalisation
		// and keep the on-disk format field (used online to tell re-encoded charts from original ones).
		var songJson:Dynamic = parseJSON(rawJson, jsonInput, convertTo);
		if(jsonInput != 'events') StageData.loadDirectory(songJson);
		onLoadJson(songJson);

		// Records the reload arguments and identity token (events.json excluded; used by the Turbo DOM release guard and restarts)
		if (jsonInput != 'events')
		{
			lastChartReloadJson = jsonInput;
			lastChartReloadFolder = folder;
			++lastChartToken;
			Reflect.setField(songJson, '__seiunToken', lastChartToken);
			setReloadRecipe(songJson, jsonInput, folder);
		}
		return songJson;
	}

	/**
	 * Loads the legacy sidecar `events.json` (0.6.3 layout) for a song and returns its event
	 * array. Returns null when the file is missing or unreadable, so callers can just ignore it.
	 */
	public static function loadEventsJson(songName:String):Array<Dynamic>
	{
		var formattedSong:String = Paths.formatToSongPath(songName);
		var file:String = Paths.json(formattedSong + '/events');
		#if MODS_ALLOWED
		if (!FileSystem.exists(Paths.modsJson(formattedSong + '/events')) && !FileSystem.exists(file)) return null;
		#else
		if (!Assets.exists(file)) return null;
		#end

		try
		{
			var loaded:SwagSong = loadFromJson('events', formattedSong);
			return (loaded != null) ? loaded.events : null;
		}
		catch (e:Dynamic)
		{
			trace('Failed to load events.json for $formattedSong: $e');
			return null;
		}
	}

	/**
	 * Stable identity of one sub-event (time + name + value1 + value2) used to merge the same
	 * event coming from both the chart and its events.json without creating duplicates.
	 */
	public static function eventSubKey(time:Dynamic, sub:Dynamic):String
	{
		if (sub == null) return null;
		var name:String = (sub.length > 0) ? Std.string(sub[0]) : '';
		var value1:String = (sub.length > 1 && sub[1] != null) ? Std.string(sub[1]) : '';
		var value2:String = (sub.length > 2 && sub[2] != null) ? Std.string(sub[2]) : '';
		return Std.string(time) + '|' + name + '|' + value1 + '|' + value2;
	}

	static var _lastPath:String;

	public static function getChart(jsonInput:String, ?folder:String):SwagSong
	{
		if (folder == null)
			folder = jsonInput;
		var rawData:String = null;

		var formattedFolder:String = Paths.formatToSongPath(folder);
		var formattedSong:String = Paths.formatToSongPath(jsonInput);

		#if MODS_ALLOWED
		var moddyFile:String = Paths.modsJson(formattedFolder + '/' + formattedSong);
		if(FileSystem.exists(moddyFile))
			rawData = File.getContent(moddyFile);
		#end

		if(rawData == null)
		{
			_lastPath = Paths.json('$formattedFolder/$formattedSong');
			rawData = Assets.getText(_lastPath);
		}

		return rawData != null ? parseJSON(rawData, jsonInput) : null;
	}

	public static function parseJSON(rawData:String, ?nameForError:String = null, ?convertTo:String = 'psych_v1'):SwagSong
	{
		// Strip UTF-8 BOM: haxe.format.JsonParser rejects U+FEFF at position 0,
		// which crashes chart loading for files saved by Notepad/PowerShell etc.
		if (rawData != null && rawData.length > 0 && rawData.charCodeAt(0) == 0xFEFF)
			rawData = rawData.substr(1);

		// Detect CNE (Codename Engine) format
		if (rawData.indexOf('"codenameChart"') != -1)
		{
			try
			{
				var testData:Dynamic = Json.parse(rawData);
				if ((testData.codenameChart == true || testData.codenameChart == "true") && testData.strumLines != null)
				{
					CoolUtil.traceMsg('trace.convertingChart', 'converting CNE chart {} to psych_v1 format...', [nameForError]);
					var cneChart:Dynamic = editors.content.CneExport.cneToPsych(rawData);
					// 这个 psych_v1 是本引擎转出来的, 不是 1.0.4 写的原生谱面。
					if (cneChart != null) Reflect.setField(cneChart, '__seiunOrigFormat', 'cne');
					return cneChart;
				}
			}
			catch(e:Dynamic) {}
		}

		var songJson:SwagSong = cast Json.parse(rawData);
		isNewVersion = true;
		if (Reflect.hasField(songJson, 'song'))
		{
			var subSong:SwagSong = Reflect.field(songJson, 'song');
			if (subSong != null && Type.typeof(subSong) == TObject)
			{
				songJson = subSong;
				if (songJson.format == null)
					isNewVersion = false; // it build with old
			}
		}

		if (convertTo != null && convertTo.length > 0)
		{
			var fmt:String = songJson.format;
			if (fmt == null) fmt = songJson.format = 'unknown';
			Reflect.setField(songJson, '__seiunOrigFormat', fmt);

			switch (convertTo)
			{
				case 'psych_v1':
					if (!fmt.startsWith('psych_v1'))
					{
						// Old-format chart -> convert to psych_v1
						// (convert() is safe and side-effect free for empty sectionNotes)
						trace('converting chart $nameForError with format $fmt to psych_v1 format...');
						songJson.format = 'psych_v1_convert';
						convert(songJson);
						isNewVersion = true; // data has been converted
					}
			}
		}

		normalizeNoteTypes(songJson);

		if (songJson.mania == null)
			songJson.mania = Note.defaultMania;

		// Normalize a whitespace-only difficulty name (e.g. imported charts
		// with an empty Version / meta.version) so it never leaks into exports.
		if (songJson.difficultyName != null)
		{
			var dn:String = Std.string(songJson.difficultyName);
			if (StringTools.trim(dn).length == 0)
				Reflect.deleteField(songJson, 'difficultyName');
		}

		return songJson;
	}

	/**
	 * Canonicalises numeric noteType fields to their registered type names, in place.
	 *
	 * Runs on every full parse (parseJSON), regardless of convertTo, so the "after load,
	 * note[3] is a string" invariant holds for every consumer: the runtime type-script lookup
	 * (custom_notetypes/<name>.lua|.hx), the editors' type dropdowns, and re-saves of the chart.
	 * Numeric custom types (index >= defaultNoteTypes.length) resolve against the
	 * custom_notetypes registry instead of being erased to ''.
	 *
	 * Legacy event notes (note[1] < 0, where note[3] is an event argument) are skipped, same
	 * rule convert() uses. Idempotent: string types pass through untouched.
	 */
	public static function normalizeNoteTypes(songJson:Dynamic):Void
	{
		if (songJson == null) return;
		var notes:Dynamic = Reflect.field(songJson, 'notes');
		if (notes == null || !Std.isOfType(notes, Array)) return;
		for (section in (cast notes : Array<Dynamic>))
		{
			if (section == null) continue;
			var secNotes:Dynamic = Reflect.field(section, 'sectionNotes');
			if (secNotes == null || !Std.isOfType(secNotes, Array)) continue;
			for (note in (cast secNotes : Array<Dynamic>))
			{
				if (note == null || !Std.isOfType(note, Array)) continue;
				var arr:Array<Dynamic> = cast note;
				if (arr.length < 4 || arr[3] == null || Std.isOfType(arr[3], String)) continue;
				if (Std.int(arr[1]) < 0) continue; // legacy event data
				arr[3] = NoteTypeRegistry.fromIndex(Std.int(arr[3]));
			}
		}
	}

	/**
	 * Strips engine-internal runtime fields (__seiunToken / __seiunStream) from a song object,
	 * in place. Editors call this before serialising, so no internal bookkeeping ever leaks into
	 * a saved chart file: PE 0.6.3/0.7.3/1.0.4 would ignore unknown fields, but the token is
	 * per-load state and must not travel with the file.
	 */
	#if cpp
	/** Converts a native scan result into the ChartScanResult every streaming path already consumes. */
	static function nativeScanToScan(nr:ChartNative.NativeScanResult):ChartStream.ChartScanResult
	{
		var chart:Dynamic = Json.parse(nr.skeletonJson);
		var rangeCount:Int = (nr.sectionCount > 0) ? nr.sectionCount
			: ((nr.rangesStart != null) ? nr.rangesStart.length : 0);
		var ranges:Array<ChartStream.ChartSectionRange> = [];
		ranges.resize(rangeCount);
		for (i in 0...rangeCount)
			ranges[i] = { start: nr.rangesStart[i], len: nr.rangesLen[i], part: nr.rangesPart[i] };
		return {
			chart: chart,
			ranges: ranges,
			// The scan counts note entries across every part; a part can hold more than an Int32.
			noteCount: haxe.Int64.fromFloat(nr.noteCount),
			sawNegativeNote: nr.sawNegativeNote
		};
	}

	/**
	 * Merges the raw chart-level event arrays of a native scan (parts after part 0) into the skeleton,
	 * with the same exact-duplicate rule ChartStream.scanParts() uses.
	 */
	static function mergeNativeEvents(chart:Dynamic, rawEvents:Array<String>):Void
	{
		if (chart == null || rawEvents == null) return;
		var events:Array<Dynamic> = null;
		var existing:Dynamic = Reflect.field(chart, 'events');
		if (Std.isOfType(existing, Array)) events = cast existing;

		var seen:Map<String, Bool> = new Map<String, Bool>();
		if (events != null)
			for (event in events) seen.set(Json.stringify(event), true);
		var any:Bool = (events != null);

		for (raw in rawEvents)
		{
			if (raw == null || raw.length < 2) continue;
			var parsed:Dynamic = null;
			try parsed = Json.parse(raw) catch (e:Dynamic) { continue; }
			if (!Std.isOfType(parsed, Array)) continue;
			for (event in (cast parsed : Array<Dynamic>))
			{
				var key:String = Json.stringify(event);
				if (seen.exists(key)) continue;
				seen.set(key, true);
				if (events == null) events = [];
				events.push(event);
				any = true;
			}
		}
		if (any && events != null) Reflect.setField(chart, 'events', events);
	}
	#end

	/**
	 * 谱面文件里原本写的 format (`psych_v1` = 1.0.4 写的, 老谱面是 `unknown`)。
	 *
	 * 加载时 parseJSON() / tryLoadStreamingInner() 会把老谱面归一化成 `psych_v1_convert`,
	 * 所以事后读 `format` 已经分不清 "1.0.4 原生" 和 "被本引擎升级过"。引擎兼容检测要的
	 * 是前者, 因此归一化之前先把原值另存一份。
	 */
	public static function originalChartFormat(songObj:Dynamic):String
	{
		if (songObj == null) return null;
		var v:Dynamic = Reflect.field(songObj, '__seiunOrigFormat');
		if (v == null) v = Reflect.field(songObj, 'format');
		return (v == null) ? null : Std.string(v);
	}

	public static function stripRuntimeFields(songObj:Dynamic):Void
	{
		if (songObj == null) return;
		for (field in ['__seiunToken', '__seiunStream', '__seiunReload', '__seiunDomReleased', '__seiunOrigFormat', '__seiunEventsMerged'])
			if (Reflect.hasField(songObj, field)) Reflect.deleteField(songObj, field);
	}


	/**
	 * Streamed charts: after generateSong() consumed every section range, the range index is dead
	 * for the rest of the play. Drop it now; __seiunDomReleased makes the next generateSong() reload
	 * the chart through __seiunReload (retry / options round-trip).
	 */
	public static function releaseStreamInfo(songObj:Dynamic):Void
	{
		if (songObj == null || !Reflect.hasField(songObj, '__seiunStream')) return;
		Reflect.deleteField(songObj, '__seiunStream');
		if (Reflect.hasField(songObj, '__seiunReload')) Reflect.setField(songObj, '__seiunDomReleased', true);
	}

	/**
	 * Last PlayState is gone: drop the per-note section skeleton (notes[]) and any stream index.
	 * Called only for a disk-loaded chart marked as DOM-released and no longer owned by a reader,
	 * with the chart editor excluded. __seiunReload stays so the next generateSong() (retry or
	 * OptionsState -> Back) can read the chart back.
	 */
	public static function releaseAfterPlay(songObj:Dynamic):Void
	{
		if (songObj == null) return;
		if (Reflect.hasField(songObj, '__seiunStream')) Reflect.deleteField(songObj, '__seiunStream');
		Reflect.setField(songObj, 'notes', []);
	}

	// ── 大谱面 per-note DOM 释放 / 重载 ─────────────────────────────────────
	// generateSong() 建完 Note 列表后, notes[].sectionNotes 这份 JSON DOM 对引擎就没用了
	// (运行时只读 section 级的 bpm / mustHitSection / altAnim / gfSection 等标量)。
	// 但非流式路径一直把它留到整首歌结束: 百万 note 的谱面就是几百万个 Array<Dynamic> +
	// 装箱数字常驻堆里, 每一次 GC 标记都要走一遍这堆小对象 —— 那是"一次长卡顿"的主要来源,
	// 同时多占上百 MB RSS。流式路径 ([PlayState] 的 section.sectionNotes = []) 早就这样做。
	// 释放必须可逆: 重开一局会复用内存里的同一个 SONG, 所以在对象上留下一份"从哪读回来"的配方。

	public static function setReloadRecipe(songObj:Dynamic, jsonInput:String, folder:String):Void
	{
		if (songObj == null) return;
		Reflect.setField(songObj, '__seiunReload', {json: jsonInput, folder: folder});
	}

	/** 这份谱面的 per-note DOM 是否已被 generateSong() 释放。 */
	public static function isDomReleased(songObj:Dynamic):Bool
		return songObj != null && Reflect.field(songObj, '__seiunDomReleased') == true;

	public static function markDomReleased(songObj:Dynamic):Void
	{
		if (songObj == null) return;
		Reflect.setField(songObj, '__seiunDomReleased', true);
	}

	/** 按配方把谱面重新读盘 (重开一局用)。没有配方或读失败返回 null, 调用方保留原对象。 */
	public static function reloadReleasedDom(songObj:Dynamic):SwagSong
	{
		if (songObj == null) return null;
		var recipe:Dynamic = Reflect.field(songObj, '__seiunReload');
		if (recipe == null) return null;
		var json:String = Reflect.field(recipe, 'json');
		if (json == null || json == 'events') return null;
		return loadFromJson(json, Reflect.field(recipe, 'folder'));
	}

	public static function castVersion(songJson:SwagSong):SwagSong // Convert psych_v1 format to old format
	{
		// Multi-key: the key count comes from the chart's mania so 9K/18K charts are not flipped as 4K.
		var mania:Int = (songJson != null && songJson.mania != null && songJson.mania >= 0 && songJson.mania < Note.ammo.length) ? Std.int(songJson.mania) : Note.defaultMania;
		var ammo:Int = Note.ammo[mania];

		for (i in 0...songJson.notes.length)
		{
			for (ii in 0...songJson.notes[i].sectionNotes.length)
			{
				var gottaHitNote:Bool = songJson.notes[i].mustHitSection;
				var noteData:Int = Std.int(songJson.notes[i].sectionNotes[ii][1]);
				if (noteData < 0) continue;
				if (!gottaHitNote)
				{
					if (noteData >= ammo)
					{
						noteData -= ammo;
					}
					else
					{
						noteData += ammo;
					}
					songJson.notes[i].sectionNotes[ii][1] = noteData;
				}
			}
		}
		isNewVersion = false;
		return songJson;
	}

	public static function convert(songJson:Dynamic):Void
	{
		if(songJson.gfVersion == null)
		{
			songJson.gfVersion = songJson.player3;
			if(Reflect.hasField(songJson, 'player3')) Reflect.deleteField(songJson, 'player3');
		}

		if(songJson.events == null)
		{
			songJson.events = [];
			for (secNum in 0...songJson.notes.length)
			{
				var sec:SwagSection = songJson.notes[secNum];

				var i:Int = 0;
				var notes:Array<Dynamic> = sec.sectionNotes;
				var len:Int = notes.length;
				while(i < len)
				{
					var note:Array<Dynamic> = notes[i];
					if(note[1] < 0)
					{
						songJson.events.push([note[0], [[note[2], note[3], note[4]]]]);
						notes.remove(note);
						len = notes.length;
					}
					else i++;
				}
			}
		}

		var sectionsData:Array<SwagSection> = songJson.notes;
		if(sectionsData == null) return;

		// Multi-key: use the chart's own key count (mania, 0-based) instead of a hardcoded 4.
		// Old charts without a mania field are treated as the default 4K.
		var mania:Int = (songJson.mania != null && songJson.mania >= 0 && songJson.mania < Note.ammo.length) ? Std.int(songJson.mania) : Note.defaultMania;
		var ammo:Int = Note.ammo[mania];

		for (section in sectionsData)
		{
			var beats:Null<Float> = cast section.sectionBeats;
			if (beats == null || Math.isNaN(beats))
			{
				section.sectionBeats = 4;
				if(Reflect.hasField(section, 'lengthInSteps')) Reflect.deleteField(section, 'lengthInSteps');
			}

			for (note in section.sectionNotes)
			{
				var rawData:Int = Std.int(note[1]);
				if (rawData < 0) continue;
				var gottaHitNote:Bool = (rawData < ammo) ? section.mustHitSection : !section.mustHitSection;
				note[1] = (rawData % ammo) + (gottaHitNote ? 0 : ammo);

				// Old format (0.1 - 0.3.2) numeric noteType converted to a string.
				// Uses the full registry (defaults + custom_notetypes scripts): erasing an
				// unknown numeric custom type to '' would stop its type script from ever loading.
				if(note.length > 3 && !Std.isOfType(note[3], String) && note[3] != null)
				{
					note[3] = NoteTypeRegistry.fromIndex(Std.int(note[3]));
				}
				else if(note.length <= 3)
				{
					// Very old charts without a noteType field at all
					note.push('');
				}
			}
		}
	}


}
