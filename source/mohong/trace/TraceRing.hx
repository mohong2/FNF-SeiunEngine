package mohong.trace;

import mohong.TraceEntry;
import mohong.TraceLevel;
#if cpp
import sys.thread.Mutex;
#end

/**
 * Capture core: the bounded ring of entries plus the budgets that make logging
 * affordable on the calling thread.
 *
 * Why this exists (the old TraceManager did all of it inline with no limits):
 *
 *  - Memory: a session that logs a stack trace per frame used to grow the buffer
 *    without bound. Here the ring has a hard entry ceiling and a hard character
 *    ceiling, so a 40 KB message cannot push 40 KB of older history out of the way
 *    and a 10000 lines/s burst cannot turn into 10000 live objects.
 *  - Cost: every live entry costs a truncate check (cheap short-circuit on the
 *    common short message), one hash probe for the module name, and one slot
 *    write. No formatting, no I/O, no boxing - that all happens on consumers.
 *  - Surviving a storm: above the token bucket the ring stops storing lines and
 *    counts what it swallowed instead, then writes one 'suppressed N' line when
 *    the storm ends. A runaway logger therefore degrades the log, never the
 *    producer.
 *
 * Threading: systems threads log too (online, ffmpeg, zip). Everything that
 * mutates the ring runs under one mutex on cpp; consumers only ever copy
 * references out of it, so a consumer can hold an entry after the lock drops.
 * Entry objects are immutable once pushed with exactly one exception - the fold
 * counter and fold timestamp - which is why folds are taken under the same lock.
 */
class TraceRing
{
	/** Hard entry ceiling. */
	public static inline var CAPACITY:Int = 4096;

	/** Hard character ceiling across all stored entries (message + module). */
	public static inline var CHAR_BUDGET:Int = 4 * 1024 * 1024;

	/**
	 * Per-message ceiling. Anything longer is cut and marked with the number of
	 * dropped characters, so a reader can tell a truncated line from a short one
	 * instead of silently losing the tail.
	 */
	public static inline var MAX_MESSAGE_CHARS:Int = 2048;

	/** Lines per BURST_WINDOW a producer may store before suppression starts. */
	public static inline var BURST:Int = 3000;
	public static inline var BURST_WINDOW:Float = 0.25;

	/** Two identical lines closer than this collapse into one row with a repeat count. */
	public static inline var FOLD_WINDOW:Float = 2.0;

	/** Module names are a handful of strings; stop growing the table past this. */
	static inline var MODULE_CACHE_MAX:Int = 256;

	var slots:Array<TraceEntry>;

	/** Index of the oldest entry; the newest is head+count-1 (mod CAPACITY). */
	var head:Int = 0;

	/** Live entry count. */
	var count:Int = 0;

	/** Approximate characters held, for CHAR_BUDGET. */
	var chars:Int = 0;

	/** Monotonic; never reset, not even by clear(), so consumers can diff ids. */
	var nextId:Int = 1;

	/** Bumped on every stored line (folds included) so consumers can poll cheaply. */
	public var revision(default, null):Int = 0;

	/** Lines swallowed by the token bucket, cumulative. */
	public var suppressed(default, null):Int = 0;

	/** Entries pushed out by the entry/character ceiling, cumulative. */
	public var overwritten(default, null):Int = 0;

	/** Accepted lines per level, in TraceLevel order. */
	var perLevel:Array<Int>;

	/** Lines refused since the last stored line; turned into one note when the storm ends. */
	var pendingSuppressed:Int = 0;

	/** Interned module names: extractModuleName allocates a fresh substring per call. */
	var moduleCache:Map<String, String>;
	/** haxe.ds.Map has no size, and calling keys() to count would allocate. */
	var moduleCacheCount:Int = 0;

	var tokens:Float = BURST;
	var tokenTime:Float = 0;

	#if cpp
	var lock:Mutex = new Mutex();
	#end

	public function new()
	{
		slots = [];
		for (i in 0...CAPACITY)
			slots.push(null);
		perLevel = [0, 0, 0, 0];
		moduleCache = new Map<String, String>();
	}

	// -------- produce --------

	/**
	 * Store one entry and report every entry that actually landed in the ring
	 * through onStored (a suppression note is its own line, so one push can deliver
	 * two).
	 *
	 * onStored runs while the ring lock is held, which fixes the lock order as
	 * ring -> worker; the worker never takes the ring lock, so the pair cannot
	 * deadlock. Callers that pass one must not call back into the ring.
	 *
	 * Returns the stored entry, or null when the budget refused this line.
	 */
	public function push(entry:TraceEntry, ?onStored:TraceEntry -> Void):TraceEntry
	{
		beginEdit();

		normalize(entry);

		var now:Float = entry.timestamp;
		if (!takeToken(now))
		{
			pendingSuppressed++;
			revision++;
			endEdit();
			return null;
		}

		// A storm just ended: record how much of it the reader never saw as its own
		// line, before the next real one. Without this a truncated burst looks like a
		// normal gap in the log.
		if (pendingSuppressed > 0)
		{
			var note:TraceEntry = {
				id: nextId++,
				timestamp: now,
				level: WARN,
				message: '<suppressed ' + pendingSuppressed + ' lines>',
				rawMessage: null,
				fileName: 'trace',
				lineNumber: 0,
				moduleName: 'trace',
				repeatCount: 1
			};
			pendingSuppressed = 0;
			store(note);
			if (onStored != null)
				onStored(note);
		}

		entry.id = nextId++;

		var stored:TraceEntry = null;
		if (tryFold(entry))
		{
			// Folded lines are deliberately not announced: the point of the fold is
			// that a repeating line costs one row / one written line, not N.
			revision++;
			endEdit();
			return null;
		}

		store(entry);
		stored = entry;
		if (onStored != null)
			onStored(entry);

		revision++;
		endEdit();
		return stored;
	}

	inline function beginEdit():Void
	{
		#if cpp
		lock.acquire();
		#end
	}

	inline function endEdit():Void
	{
		#if cpp
		lock.release();
		#end
	}

	/** Truncate + intern once, before anything else looks at the entry. */
	function normalize(entry:TraceEntry):Void
	{
		var msg:String = entry.message;
		if (msg != null && msg.length > MAX_MESSAGE_CHARS)
		{
			var lost:Int = msg.length - MAX_MESSAGE_CHARS;
			entry.message = msg.substr(0, MAX_MESSAGE_CHARS) + '...(+' + lost + ' chars)';
		}
		// rawMessage exists only so a reader can see the untranslated key. When it is
		// the same string it adds nothing: drop it so the search has one obvious field.
		if (entry.rawMessage == entry.message)
			entry.rawMessage = null;

		entry.moduleName = internModule(entry.moduleName);
	}

	function internModule(name:String):String
	{
		if (name == null)
			return 'unknown';
		var hit:String = moduleCache.get(name);
		if (hit != null)
			return hit;
		if (moduleCacheCount >= MODULE_CACHE_MAX)
			return name;
		moduleCache.set(name, name);
		moduleCacheCount++;
		return name;
	}

	function takeToken(now:Float):Bool
	{
		if (tokenTime <= 0)
		{
			tokenTime = now;
			tokens = BURST;
		}
		var elapsed:Float = now - tokenTime;
		if (elapsed > 0)
		{
			tokenTime = now;
			tokens += elapsed * (BURST / BURST_WINDOW);
			if (tokens > BURST)
				tokens = BURST;
		}
		if (tokens >= 1)
		{
			tokens -= 1;
			return true;
		}
		suppressed++;
		return false;
	}

	/** Fold into the newest slot when it is the same line again, within the window. */
	function tryFold(entry:TraceEntry):Bool
	{
		if (count <= 0)
			return false;
		var last:TraceEntry = newest();
		if (last == null)
			return false;
		if (last.level != entry.level || last.lineNumber != entry.lineNumber)
			return false;
		if (last.moduleName != entry.moduleName || last.message != entry.message)
			return false;
		// Measured from the first occurrence: a line that repeats every 1.9 s forever
		// stays one row, which is the point of folding.
		if (entry.timestamp - last.timestamp > FOLD_WINDOW)
			return false;

		last.repeatCount++;
		perLevel[levelOrder(entry.level)]++;
		return true;
	}

	function store(entry:TraceEntry):Void
	{
		if (count >= CAPACITY)
			dropOldest();

		slots[(head + count) % CAPACITY] = entry;
		count++;
		chars += cost(entry);
		perLevel[levelOrder(entry.level)] += entry.repeatCount;

		// Character budget second, entry budget first: one giant entry must not be
		// able to evict the whole ring, and a ring of short lines must not grow past
		// the ceiling just because it never filled up.
		while (chars > CHAR_BUDGET && count > 1)
			dropOldest();
	}

	function dropOldest():Void
	{
		var old:TraceEntry = slots[head];
		if (old != null)
		{
			chars -= cost(old);
			perLevel[levelOrder(old.level)] -= old.repeatCount;
			overwritten++;
		}
		slots[head] = null;
		head = (head + 1) % CAPACITY;
		count--;
	}

	inline function cost(entry:TraceEntry):Int
	{
		var n:Int = 64; // object header + fields
		if (entry.message != null)
			n += entry.message.length;
		if (entry.rawMessage != null)
			n += entry.rawMessage.length;
		if (entry.moduleName != null)
			n += entry.moduleName.length;
		return n;
	}

	public static inline function levelOrder(level:TraceLevel):Int
	{
		return switch (level)
		{
			case DEBUG: 0;
			case INFO: 1;
			case WARN: 2;
			case ERROR: 3;
		}
	}

	// -------- consume --------

	public function getCount():Int
	{
		return count;
	}

	public function getCharCount():Int
	{
		return chars;
	}

	/** Oldest-first snapshot. Allocates; crash/export paths only. */
	public function getAll():Array<TraceEntry>
	{
		var result:Array<TraceEntry> = [];
		beginEdit();
		for (i in 0...count)
		{
			var e:TraceEntry = slots[(head + i) % CAPACITY];
			if (e != null)
				result.push(e);
		}
		endEdit();
		return result;
	}

	/** Newest entry, or null when the ring is empty. */
	public function newest():TraceEntry
	{
		if (count <= 0)
			return null;
		return slots[(head + count - 1) % CAPACITY];
	}

	/**
	 * Entries with id > sinceId, oldest first, at most limit.
	 *
	 * Walks backwards from the newest slot instead of forwards from the head: a
	 * panel following live output asks this every frame and the answer is almost
	 * always a handful of lines, so the cost has to scale with the answer rather
	 * than with the ring size.
	 */
	public function getSince(sinceId:Int, limit:Int):Array<TraceEntry>
	{
		var result:Array<TraceEntry> = [];
		beginEdit();
		var i:Int = 0;
		while (i < count && result.length < limit)
		{
			var idx:Int = head + count - 1 - i;
			if (idx < 0)
				idx += CAPACITY;
			var e:TraceEntry = slots[idx % CAPACITY];
			i++;
			if (e == null || e.id <= sinceId)
				break;
			result.push(e);
		}
		endEdit();
		result.reverse();
		return result;
	}

	/** Per-level counts, TraceLevel order. */
	public function getPerLevel():Array<Int>
	{
		return perLevel.copy();
	}

	/**
	 * Filtered view. search is matched case-insensitively against message, raw key
	 * and module name; an empty/null module list means every module.
	 */
	public function filter(levels:Array<TraceLevel>, modules:Array<String>, search:String, limit:Int):Array<TraceEntry>
	{
		var result:Array<TraceEntry> = [];
		var needle:String = (search != null && search != '') ? search.toLowerCase() : null;
		var anyLevel:Bool = (levels == null || levels.length == 0);
		var anyModule:Bool = (modules == null || modules.length == 0);

		beginEdit();
		for (i in 0...count)
		{
			var e:TraceEntry = slots[(head + i) % CAPACITY];
			if (e == null)
				continue;
			if (!anyLevel && !levels.contains(e.level))
				continue;
			if (!anyModule && !modules.contains(e.moduleName))
				continue;
			if (needle != null && !matches(e, needle))
				continue;

			result.push(e);
			if (limit > 0 && result.length >= limit)
				break;
		}
		endEdit();
		return result;
	}

	/** Lower-cased needle against message, raw key and module. */
	static function matches(e:TraceEntry, needle:String):Bool
	{
		if (e.message != null && e.message.toLowerCase().indexOf(needle) >= 0)
			return true;
		if (e.rawMessage != null && e.rawMessage.toLowerCase().indexOf(needle) >= 0)
			return true;
		return e.moduleName != null && e.moduleName.toLowerCase().indexOf(needle) >= 0;
	}

	public function clear():Void
	{
		beginEdit();
		for (i in 0...CAPACITY)
			slots[i] = null;
		head = 0;
		count = 0;
		chars = 0;
		overwritten = 0;
		suppressed = 0;
		pendingSuppressed = 0;
		perLevel = [0, 0, 0, 0];
		revision++;
		endEdit();
	}
}
