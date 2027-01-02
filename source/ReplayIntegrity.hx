package;

import haxe.Json;
import haxe.crypto.Sha256;
import haxe.io.Bytes;
import StringTools;
#if sys
import sys.FileSystem;
import sys.io.File;
#end

/** Result of checking a local .rsd file. `reason` is a stable machine-readable code. */
typedef ReplayValidation = {
	var ok:Bool;
	var reason:String;
	var legacy:Bool;
	var checksumVerified:Bool;
	var formatVersion:Int;
	var frames:Int;
}

/**
 * Versioned envelope and integrity checks for standalone replays (.rsd).
 *
 * New files are JSON with `format`, `formatVersion`, `checksum`, `stateRecord` and
 * `frameRecord`. The checksum is SHA-256 over the complete file text with the checksum
 * field replaced by zeros, so it covers whitespace, key order, numbers and every frame.
 * This detects accidental damage and casual edits; it is not a signature (a player can
 * recompute it) and is not an anti-cheat mechanism. Replays written before this envelope
 * remain readable as `legacy` and are subject to the same structural limits.
 */
class ReplayIntegrity {
	public static inline var FORMAT_NAME:String = "seiun-rsd";
	public static inline var FORMAT_VERSION:Int = 3;
	/**
	 * Whole-file load limit: a replay larger than this is not read into memory for built-in
	 * playback. Saving is deliberately not limited by it; rejecting a real recording at save
	 * time would silently lose data. Oversize files remain on disk and are reported as
	 * "too_large" instead of being discarded.
	 */
	public static inline var MAX_PLAYBACK_BYTES:Int = 64 * 1024 * 1024;
	/** Hard cap on frames (roughly 13 hours at 30 event frames/sec). */
	public static inline var MAX_FRAMES:Int = 1500000;
	/** Maximum lane count accepted in a frame (charts use at most 32 lanes). */
	public static inline var MAX_LANES:Int = 64;

	static inline var CHECKSUM_PLACEHOLDER:String = "0000000000000000000000000000000000000000000000000000000000000000";
	static var CHECKSUM_FIELD:EReg = ~/"checksum"(\s*:\s*)"([0-9a-fA-F]{64})"/;

	#if sys
	private static var fileCache:Map<String, {size:Int, mtime:Float, result:ReplayValidation}> = new Map();
	private static var cacheKeys:Array<String> = [];
	private static inline var MAX_CACHE_ENTRIES:Int = 64;
	#end

	static function fail(reason:String, legacy:Bool = false, formatVersion:Int = 0, frames:Int = 0):ReplayValidation
	{
		return {ok: false, reason: reason, legacy: legacy, checksumVerified: false, formatVersion: formatVersion, frames: frames};
	}

	static function isObject(v:Dynamic):Bool
	{
		return v != null && !Std.isOfType(v, Array) && Type.typeof(v) == TObject;
	}

	static function isFiniteNumber(v:Dynamic):Bool
	{
		if (!(Std.isOfType(v, Int) || Std.isOfType(v, Float))) return false;
		var f:Float = cast v;
		return !Math.isNaN(f) && f != Math.POSITIVE_INFINITY && f != Math.NEGATIVE_INFINITY;
	}

	static function isInteger(v:Dynamic):Bool
	{
		if (Std.isOfType(v, Int)) return true;
		if (!Std.isOfType(v, Float) || !isFiniteNumber(v)) return false;
		var f:Float = cast v;
		return f == Std.int(f);
	}

	static function checksumText(content:String):String
	{
		if (content == null) return "";
		return Sha256.make(Bytes.ofString(content, UTF8)).toHex().toLowerCase();
	}

	/** Replaces only the top-level checksum value, preserving every other byte. */
	static function writeChecksum(content:String, checksum:String):String
	{
		if (content == null || !CHECKSUM_FIELD.match(content)) return null;
		var pos = CHECKSUM_FIELD.matchedPos();
		var separator:String = CHECKSUM_FIELD.matched(1);
		return content.substr(0, pos.pos) + '"checksum"' + separator + '"' + checksum + '"' + content.substr(pos.pos + pos.len);
	}

	/** Hash input: the file with its own checksum blanked, so the hash is reproducible. */
	static function blankChecksum(content:String):String
	{
		return writeChecksum(content, CHECKSUM_PLACEHOLDER);
	}

	/**
	 * Serialises state + frames into a new envelope. Throws when the result would fail
	 * validation, so a malformed replay is rejected instead of being written and only
	 * discovered when the player later tries to watch it.
	 */
	public static function encode(stateRecord:Dynamic, frames:Dynamic, compact:Bool = false):String
	{
		if (stateRecord == null || frames == null) throw "ReplayIntegrity: missing state or frames";
		var envelope:Dynamic = {
			format: FORMAT_NAME,
			formatVersion: FORMAT_VERSION,
			checksum: CHECKSUM_PLACEHOLDER,
			stateRecord: stateRecord,
			frameRecord: frames
		};
		var content:String = Json.stringify(envelope, compact ? null : "\t");
		var sealed:String = writeChecksum(content, checksumText(content));
		if (sealed.length > MAX_PLAYBACK_BYTES)
		{
			// Oversize recordings are still saved. Validate the envelope and every frame directly
			// from memory (without re-parsing the whole string) so they are not corrupt by construction.
			var structural:ReplayValidation = validateJson(envelope, content, false);
			if (!structural.ok) throw "ReplayIntegrity: " + structural.reason;
		}
		else
		{
			var check:ReplayValidation = validateContent(sealed);
			if (!check.ok) throw "ReplayIntegrity: " + check.reason;
		}
		return sealed;
	}

	/** Validates an in-memory .rsd text. `fileSize` should be the on-disk size when available. */
	public static function validateContent(content:String, fileSize:Int = -1):ReplayValidation
	{
		if (content == null) return fail("missing");
		if (content.length > 0 && content.charCodeAt(0) == 0xFEFF) content = content.substr(1);
		var size:Int = fileSize >= 0 ? fileSize : content.length;
		if (size > MAX_PLAYBACK_BYTES || content.length > MAX_PLAYBACK_BYTES) return fail("too_large");
		if (StringTools.trim(content).length == 0) return fail("invalid_json");
		var json:Dynamic = null;
		try json = Json.parse(content) catch (e:Dynamic) json = null;
		if (json == null) return fail("invalid_json");
		return validateJson(json, content);
	}

	static function validateJson(json:Dynamic, content:String, verifyChecksum:Bool = true):ReplayValidation
	{
		var isArray:Bool = Std.isOfType(json, Array);
		if (!isArray && !isObject(json)) return fail("invalid_root");

		var legacy:Bool = isArray;
		var formatVersion:Int = 0;
		if (!isArray)
		{
			var format:Dynamic = Reflect.field(json, "format");
			var versionRaw:Dynamic = Reflect.field(json, "formatVersion");
			var checksum:Dynamic = Reflect.field(json, "checksum");
			legacy = (format == null && versionRaw == null && checksum == null);
			if (!legacy)
			{
				if (format == null || Std.string(format) != FORMAT_NAME) return fail("unsupported_format");
				if (!isInteger(versionRaw)) return fail("unsupported_version", false, 0);
				formatVersion = Std.int(Std.parseFloat(Std.string(versionRaw)));
				if (formatVersion < 1 || formatVersion > FORMAT_VERSION) return fail("unsupported_version", false, formatVersion);
				if (checksum == null) return fail("missing_checksum", false, formatVersion);
				if (verifyChecksum)
				{
					if (!CHECKSUM_FIELD.match(content)) return fail("missing_checksum", false, formatVersion);
					var actual:String = Std.string(checksum).toLowerCase();
					var blanked:String = blankChecksum(content);
					if (blanked == null || actual != checksumText(blanked)) return fail("bad_checksum", false, formatVersion);
				}
			}
		}

		var rawState:Dynamic = null;
		var rawFrames:Dynamic = null;
		if (isArray)
		{
			rawFrames = json;
		}
		else
		{
			if (Reflect.hasField(json, "stateRecord")) rawState = Reflect.field(json, "stateRecord");
			if (Reflect.hasField(json, "frameRecord")) rawFrames = Reflect.field(json, "frameRecord");
			else if (Reflect.hasField(json, "frames")) rawFrames = Reflect.field(json, "frames");
			else if (Reflect.hasField(json, "frameData")) rawFrames = Reflect.field(json, "frameData");
		}
		if (!legacy && rawState == null) return fail("missing_state", false, formatVersion);
		if (rawState != null && !isObject(rawState)) return fail("invalid_state", legacy, formatVersion);
		if (rawFrames == null || !Std.isOfType(rawFrames, Array)) return fail("missing_frames", legacy, formatVersion);
		var frames:Array<Dynamic> = cast rawFrames;
		if (frames.length == 0) return fail("empty_frames", legacy, formatVersion);
		if (frames.length > MAX_FRAMES) return fail("too_many_frames", legacy, formatVersion);
		for (frame in frames)
		{
			var frameError:String = validateFrame(frame, legacy);
			if (frameError != null) return fail(frameError, legacy, formatVersion);
		}
		return {
			ok: true,
			reason: "",
			legacy: legacy,
			checksumVerified: !legacy,
			formatVersion: legacy ? 0 : formatVersion,
			frames: frames.length
		};
	}

	static function validateNumberArray(v:Dynamic, maxLength:Int, minValue:Float, maxValue:Float, integerOnly:Bool):String
	{
		if (v == null) return null;
		if (!Std.isOfType(v, Array)) return "invalid_input";
		var arr:Array<Dynamic> = cast v;
		if (arr.length > maxLength) return "invalid_input";
		for (item in arr)
		{
			if (item == null) continue;
			if (!isFiniteNumber(item)) return "invalid_input";
			var n:Float = cast item;
			if (n < minValue || n > maxValue) return "invalid_input";
			if (integerOnly && !isInteger(item)) return "invalid_input";
		}
		return null;
	}

	static function validateFrame(frame:Dynamic, legacy:Bool):String
	{
		if (!isObject(frame)) return "invalid_frame";
		var time:Dynamic = Reflect.field(frame, "time");
		if (time == null)
		{
			if (!legacy) return "invalid_frame_time";
		}
		else if (!isFiniteNumber(time)) return "invalid_frame_time";

		var speed:Dynamic = Reflect.field(frame, "songSpeed");
		if (speed != null && (!isFiniteNumber(speed) || (cast speed : Float) <= 0)) return "invalid_frame";
		var rate:Dynamic = Reflect.field(frame, "playbackRate");
		if (rate != null && (!isFiniteNumber(rate) || (cast rate : Float) <= 0)) return "invalid_frame";

		var keys:Dynamic = Reflect.field(frame, "pressKey");
		var releases:Dynamic = Reflect.field(frame, "releaseKey");
		if ((!legacy && (keys == null || releases == null))
			|| (keys != null && !Std.isOfType(keys, Array)) || (releases != null && !Std.isOfType(releases, Array)))
			return "invalid_frame_input";
		if (keys != null) for (k in (cast keys : Array<Dynamic>)) if (k != null && !Std.isOfType(k, String)) return "invalid_frame_input";
		if (releases != null) for (k in (cast releases : Array<Dynamic>)) if (k != null && !Std.isOfType(k, String)) return "invalid_frame_input";

		var pressLanes:Dynamic = Reflect.field(frame, "pressLane");
		var releaseLanes:Dynamic = Reflect.field(frame, "releaseLane");
		var lanesError:String = validateNumberArray(pressLanes, MAX_LANES, 0, MAX_LANES - 1, true);
		if (lanesError != null) return lanesError;
		lanesError = validateNumberArray(releaseLanes, MAX_LANES, 0, MAX_LANES - 1, true);
		if (lanesError != null) return lanesError;

		var held:Dynamic = Reflect.field(frame, "heldLanes");
		if (held != null)
		{
			if (!Std.isOfType(held, Array)) return "invalid_input";
			var heldArr:Array<Dynamic> = cast held;
			if (heldArr.length > MAX_LANES) return "invalid_input";
			for (item in heldArr) if (item != null && !Std.isOfType(item, Bool)) return "invalid_input";
		}

		var times:Dynamic = Reflect.field(frame, "pressTimes");
		if (times != null)
		{
			if (!Std.isOfType(times, Array)) return "invalid_input";
			var timeArr:Array<Dynamic> = cast times;
			if (timeArr.length > MAX_LANES) return "invalid_input";
			for (item in timeArr) if (item != null && !isFiniteNumber(item)) return "invalid_input";
		}

		var judgments:Dynamic = Reflect.field(frame, "noteJudgments");
		if (judgments != null)
		{
			if (!Std.isOfType(judgments, Array)) return "invalid_input";
			for (j in (cast judgments : Array<Dynamic>))
			{
				if (!isObject(j)) return "invalid_input";
				if (!legacy && (!isFiniteNumber(Reflect.field(j, "strumTime")) || !isInteger(Reflect.field(j, "noteData"))
					|| !isFiniteNumber(Reflect.field(j, "hitDiff")) || !Std.isOfType(Reflect.field(j, "rating"), String)
					|| !Std.isOfType(Reflect.field(j, "isSustain"), Bool)))
					return "invalid_input";
			}
		}
		return null;
	}

	#if sys
	/** Clears a cached result after this file is rewritten. */
	public static function invalidateFile(path:String):Void
	{
		if (path == null) return;
		fileCache.remove(path);
		var i:Int = cacheKeys.length - 1;
		while (i >= 0)
		{
			if (cacheKeys[i] == path) cacheKeys.splice(i, 1);
			i--;
		}
	}

	static function cacheResult(path:String, size:Int, mtime:Float, result:ReplayValidation):Void
	{
		if (!fileCache.exists(path)) cacheKeys.push(path);
		fileCache.set(path, {size: size, mtime: mtime, result: result});
		while (cacheKeys.length > MAX_CACHE_ENTRIES)
		{
			var oldest:String = cacheKeys.shift();
			if (oldest != null) fileCache.remove(oldest);
		}
	}

	/** Validates a file, caching by size + mtime so selecting the same history row stays cheap. */
	public static function validateFile(path:String):ReplayValidation
	{
		if (path == null || path.length == 0) return fail("missing");
		try
		{
			if (!FileSystem.exists(path) || FileSystem.isDirectory(path)) return fail("missing");
			var stat = FileSystem.stat(path);
			if (stat.size > MAX_PLAYBACK_BYTES) return fail("too_large");
			var cached = fileCache.get(path);
			if (cached != null && cached.size == stat.size && cached.mtime == stat.mtime.getTime()) return cached.result;
			var content:String = File.getContent(path);
			var result:ReplayValidation = validateContent(content, stat.size);
			cacheResult(path, stat.size, stat.mtime.getTime(), result);
			return result;
		}
		catch (e:Dynamic)
		{
			return fail("io_error");
		}
	}

	/** Reads and validates a file once; callers that need the JSON text use this to avoid a second read. */
	public static function readFileVerified(path:String):{content:String, result:ReplayValidation}
	{
		if (path == null || path.length == 0) return {content: null, result: fail("missing")};
		try
		{
			if (!FileSystem.exists(path) || FileSystem.isDirectory(path)) return {content: null, result: fail("missing")};
			var stat = FileSystem.stat(path);
			if (stat.size > MAX_PLAYBACK_BYTES) return {content: null, result: fail("too_large")};
			var content:String = File.getContent(path);
			var result:ReplayValidation = validateContent(content, stat.size);
			cacheResult(path, stat.size, stat.mtime.getTime(), result);
			return {content: result.ok ? content : null, result: result};
		}
		catch (e:Dynamic)
		{
			return {content: null, result: fail("io_error")};
		}
	}
	#end
}
