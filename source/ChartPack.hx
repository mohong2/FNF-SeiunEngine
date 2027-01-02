package;

import haxe.Int64;
import haxe.Json;
import haxe.io.Bytes;
import sys.FileSystem;
import sys.io.File;

/**
 * Packed chart container ("SEIUNPK1").
 *
 * A chart JSON is stored as:
 *   - a skeleton: every byte except the contents of each sectionNotes array, with a NUL byte
 *     where the array belongs (deflated).  Section objects, unknown fields, events and all
 *     formatting survive byte for byte;
 *   - a group stream: one record per distinct (time, lane, sustain, type) inside a section,
 *     plus a repeat count.  A 1.4 GB spam chart collapses from 64 M note entries to ~200 k
 *     groups.
 *
 * readNotes() expands a section's groups into ChartRawNote values carrying repeat, so the
 * existing generateSong loop can feed the same notes to the GhostCollapser without allocating
 * a DTO per duplicate.
 *
 * The file format is produced by tools/chartpack/chartpack.mjs.  All integers are little
 * endian; compressed streams use the zlib wrapper (haxe.zip.Uncompress).
 */
class ChartPack
{
	public static inline final EXT:String = '.chartpack';
	public static inline final MAGIC:String = 'SEIUNPK1';

	static var cache:Map<String, ChartPackData> = new Map();

	public static function isPack(path:String):Bool
	{
		return path != null && path.toLowerCase().endsWith(EXT);
	}

	/** Loaded pack for `path`, or null when it is not a pack. Cached per path for the session. */
	public static function load(path:String):ChartPackData
	{
		if (!isPack(path)) return null;
		var data:ChartPackData = cache.get(path);
		if (data == null)
		{
			data = new ChartPackData(path);
			cache.set(path, data);
		}
		return data;
	}

	public static function clearCache():Void
	{
		cache = new Map();
	}

	/** Drop one pack's inflated group stream without discarding its (small) metadata. */
	public static function releaseGroups(path:String):Void
	{
		var data:ChartPackData = cache.get(path);
		if (data != null) data.releaseGroups();
	}

	/**
	 * Scan result for a pack part: the skeleton chart and one range per section.  `range.start`
	 * is the section index (not a byte offset); ChartSectionReader passes it to Data.readNotes().
	 */
	public static function scan(path:String, part:Int):ChartStream.ChartScanResult
	{
		var data:ChartPackData = load(path);
		if (data == null) throw 'ChartPack: not a pack: ' + path;
		var chart:Dynamic = Json.parse(data.ensureSkeleton());
		// The parsed skeleton is the live chart; the JSON string is just another copy of it.
		data.releaseSkeleton();
		var ranges:Array<ChartStream.ChartSectionRange> = [];
		var count:Int = data.sectionGroups.length;
		for (i in 0...count)
			ranges.push({start: i * 1.0, len: 0, part: part});
		return {
			chart: chart,
			ranges: ranges,
			noteCount: data.noteCount,
			sawNegativeNote: false
		};
	}

	/** Whether any path in the list is a pack (used to skip native JSON scanning). */
	public static function anyPack(paths:Array<String>):Bool
	{
		if (paths == null) return false;
		for (path in paths)
			if (isPack(path)) return true;
		return false;
	}
}

/** One decoded pack file. */
class ChartPackData
{
	public var path:String;
	public var header:Dynamic;
	public var skeletonJson:String;
	public var groupRaw:Bytes;
	public var sectionOffsets:Array<Int> = [];
	public var sectionGroups:Array<Int> = [];
	public var noteCount:Int64 = Int64.ofInt(0);
	public var base:Float = 0;
	public var timeMode:String = 'tick';
	public var sustains:Array<String> = [];
	public var types:Array<Dynamic> = [];
	var hasHeaderNoteCount:Bool = false;

	public function new(path:String)
	{
		this.path = path;
		var b:Bytes = File.getBytes(path);
		if (b.length < 12 || b.getString(0, 8) != ChartPack.MAGIC)
			throw 'ChartPack: bad magic in ' + path;
		var p:Int = 8;
		var headerLen:Int = b.getInt32(p); p += 4;
		if (headerLen <= 0 || p + headerLen > b.length)
			throw 'ChartPack: bad header length in ' + path;
		header = Json.parse(b.getString(p, headerLen)); p += headerLen;
		base = header.base;
		timeMode = (header.timeMode == 'float') ? 'float' : 'tick';
		sustains = cast header.sustains;
		types = cast header.types;
		var groups:Array<Dynamic> = cast header.sectionGroups;
		for (g in groups) sectionGroups.push(Std.int(g));

		var skelCompLen:Int = b.getInt32(p); p += 4;
		var skelRawLen:Int = b.getInt32(p); p += 4;
		if (skelCompLen <= 0 || skelRawLen <= 0 || p + skelCompLen > b.length)
			throw 'ChartPack: bad skeleton lengths in ' + path;
		skelCompStart = p;
		skelCompLenSaved = skelCompLen;
		skelRawLenSaved = skelRawLen;
		p += skelCompLen;
		var groupCompLen:Int = b.getInt32(p); p += 4;
		var groupRawLen:Int = b.getInt32(p); p += 4;
		if (groupCompLen <= 0 || groupRawLen <= 0 || p + groupCompLen > b.length)
			throw 'ChartPack: bad group lengths in ' + path;
		groupCompStart = p;
		this.groupCompLen = groupCompLen;
		this.groupRawLen = groupRawLen;

		// The header's notes counter is the expanded note count (Int64: a real giant pack has 12B notes).
		// Fall back to counting the stream only for an older pack that omitted it.
		if (Reflect.hasField(header, 'notes'))
		{
			noteCount = Int64.fromFloat(Std.parseFloat(Std.string(header.notes)));
			hasHeaderNoteCount = true;
		}

		// Do not inflate the group stream here. A many-part pack's streams inflate to tens of GB;
		// scanning needs only the skeleton and section counts. ensureGroups() inflates a single pack on
		// demand, and releaseGroups() drops it again when the reader moves to the next part.
		header = null;
	}

	public var skelCompStart:Int = 0;
	public var skelCompLenSaved:Int = 0;
	public var skelRawLenSaved:Int = 0;
	public var groupCompStart:Int = 0;
	public var groupCompLen:Int = 0;
	public var groupRawLen:Int = 0;

	/** Inflate the skeleton string. scan() calls this, parses it, then drops it again. */
	public function ensureSkeleton():String
	{
		if (skeletonJson != null) return skeletonJson;
		var b:Bytes = File.getBytes(path);
		var skelComp:Bytes = b.sub(skelCompStart, skelCompLenSaved);
		var skelBytes:Bytes = haxe.zip.Uncompress.run(skelComp);
		if (skelBytes.length != skelRawLenSaved)
			throw 'ChartPack: skeleton length mismatch in ' + path;
		// NUL marks where a sectionNotes array used to be.
		skeletonJson = skelBytes.toString().split(String.fromCharCode(0)).join('[]');
		return skeletonJson;
	}

	/** Drop the inflated skeleton once scan() parsed it (it can be remade from disk). */
	public function releaseSkeleton():Void
	{
		skeletonJson = null;
	}

	/** Inflate the group stream and index its per-section offsets. Only one pack should be held. */
	public function ensureGroups():Void
	{
		if (groupRaw != null) return;
		var b:Bytes = File.getBytes(path);
		var groupComp:Bytes = b.sub(groupCompStart, groupCompLen);
		var raw:Bytes = haxe.zip.Uncompress.run(groupComp);
		if (raw.length != groupRawLen)
			throw 'ChartPack: group stream length mismatch in ' + path;
		groupRaw = raw;

		// Group ticks are relative to the previous group *inside the section*, so a section can
		// be decoded on its own once its offset is known.
		sectionOffsets = [];
		var cursor:PackCursor = new PackCursor(groupRaw, 0);
		var total:Int64 = Int64.ofInt(0);
		for (i in 0...sectionGroups.length)
		{
			sectionOffsets.push(cursor.pos);
			var n:Int = sectionGroups[i];
			for (j in 0...n)
			{
				if (timeMode == 'float') cursor.skip(8); // double time
				else cursor.varint(); // tick delta
				cursor.varint(); // lane
				cursor.varint(); // sustain index
				cursor.varint(); // type index
				var repeat:Int = cursor.varint();
				total = total + repeat;
			}
		}
		if (!hasHeaderNoteCount) noteCount = total;
	}

	/** Release the large inflated stream; sectionOffsets stays valid and metadata remains cached. */
	public function releaseGroups():Void
	{
		groupRaw = null;
	}

	/** Groups of section `section`, expanded to one ChartRawNote per distinct key with repeat set. */
	public function readNotes(section:Int):Array<ChartStream.ChartRawNote>
	{
		var out:Array<ChartStream.ChartRawNote> = [];
		if (section < 0 || section >= sectionGroups.length) return out;
		ensureGroups();
		var cursor:PackCursor = new PackCursor(groupRaw, sectionOffsets[section]);
		var n:Int = sectionGroups[section];
		var prevTick:Int = 0;
		for (i in 0...n)
		{
			var time:Float;
			if (timeMode == 'float')
				time = cursor.double();
			else
			{
				var tick:Int = prevTick + zigzag(cursor.varint());
				prevTick = tick;
				// Do NOT scale by 1e6 before Math.round: Haxe's Math.round returns a 32-bit Int, and
				// tick * base * 1e6 is ~3.5e11 for a 6-minute chart, so it wraps and every note lands
				// near the start.  tick * base is already in milliseconds (Float).
				time = tick * base;
			}
			var lane:Int = zigzag(cursor.varint());
			var si:Int = cursor.varint();
			var ti:Int = cursor.varint();
			var repeat:Int = cursor.varint();
			var note:ChartStream.ChartRawNote = new ChartStream.ChartRawNote();
			note.strumTime = time;
			note.data = lane;
			note.sustain = (si >= 0 && si < sustains.length) ? Std.parseFloat(sustains[si]) : 0;
			var ty:Dynamic = (ti >= 0 && ti < types.length) ? types[ti] : null;
			if (ty == null || ty.kind == 0)
			{
				note.type = null;
				note.count = 3;
			}
			else
			{
				note.type = ty.value;
				note.count = 4;
			}
			note.repeat = repeat;
			out.push(note);
		}
		return out;
	}

	static inline function zigzag(n:Int):Int
	{
		return (n >>> 1) ^ -(n & 1);
	}
}

/** Little cursor over the inflated group stream. */
private class PackCursor
{
	public var b:Bytes;
	public var pos:Int;

	public function new(b:Bytes, pos:Int)
	{
		this.b = b;
		this.pos = pos;
	}

	public function skip(n:Int):Void
	{
		pos += n;
	}

	public function double():Float
	{
		var v:Float = b.getDouble(pos);
		pos += 8;
		return v;
	}

	public function varint():Int
	{
		var result:Int = 0;
		var shift:Int = 0;
		var c:Int;
		do
		{
			c = b.get(pos++);
			result |= (c & 0x7F) << shift;
			shift += 7;
		}
		while ((c & 0x80) != 0);
		return result;
	}
}
