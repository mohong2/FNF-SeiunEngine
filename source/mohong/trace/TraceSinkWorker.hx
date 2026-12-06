package mohong.trace;

import mohong.TraceEntry;
import mohong.TraceLevel;
#if target.threaded
import sys.thread.Thread;
import sys.thread.Mutex;
#end

/** Snapshot for the panel status bar. */
typedef TraceWorkerStatus = {
	active:Bool,
	sinks:Int,
	queue:Int,
	capacity:Int,
	dropped:Int,
	writes:Int,
	lastWriteMs:Float,
	/** Seconds since the thread last proved it was alive; grows when a sink blocks. */
	silence:Float,
	pendingBytes:Int,
	disabledReason:String
}

/**
 * The only place in the engine that performs trace I/O.
 *
 * One thread, one bounded queue, N sinks. Producers hand over an entry reference
 * and return; they never touch a file, a terminal, a mutex they could block on,
 * or a string builder. That split is the whole fix for "the game freezes when
 * states change": state transitions are exactly when the log burst happens, and
 * the burst now lands on this thread instead of the frame loop.
 *
 * Guarantees, in order of importance:
 *  1. The game never waits for a sink. The queue is fixed-size and overwrites its
 *     oldest entry, so a stalled writer costs dropped log lines and nothing else.
 *  2. A sink that blocks for longer than WRITE_BUDGET is retired for the session
 *     and the reason is surfaced in the panel. If it blocks forever (a console
 *     paused by QuickEdit), the thread is lost but the game is not: producers keep
 *     running, the queue keeps overwriting, and the panel shows the thread as
 *     silent.
 *  3. Nothing here calls back into TraceManager, so there is no lock order to get
 *     wrong between the ring and the worker.
 */
class TraceSinkWorker
{
	/** Queue slots. 2048 x entry reference; the entries are owned by the ring. */
	public static inline var QUEUE_CAPACITY:Int = 2048;

	/** Entries formatted per tick; keeps a 10k lines/s burst from starving flush. */
	static inline var DRAIN_PER_TICK:Int = 256;

	/** Flush cadence and size cap. A crash loses at most this much of the file. */
	static inline var FLUSH_INTERVAL:Float = 0.25;
	static inline var FLUSH_BYTES:Int = 64 * 1024;

	/** A single write longer than this retires the sink. */
	static inline var WRITE_BUDGET:Float = 0.25;

	/** Poll intervals. Fast while there is work, slow when idle (the thread stops
	 *  being visible in a profiler at all). */
	static inline var ACTIVE_POLL:Float = 0.008;
	static inline var IDLE_POLL:Float = 0.05;

	var queue:Array<TraceEntry>;
	var qHead:Int = 0;
	var qCount:Int = 0;
	var dropped:Int = 0;

	var sinks:Array<TraceSink> = [];

	/** Minimum level written to sinks, TraceLevel order. Set from the option. */
	public var minLevel:Int = 0;

	public var disabledReason(default, null):String = null;

	public var writes(default, null):Int = 0;
	public var lastWriteMs(default, null):Float = 0;
	public var lastBeat(default, null):Float = 0;
	public var pendingBytes(default, null):Int = 0;

	var running:Bool = false;
	var finished:Bool = true;
	var flushRequest:Bool = false;
	var lastFlush:Float = 0;
	var flushBytes:Int = 0;

	#if target.threaded
	var thread:Thread = null;
	var lock:Mutex = new Mutex();
	#end

	public function new()
	{
		queue = [];
		for (i in 0...QUEUE_CAPACITY)
			queue.push(null);
	}

	public function isActive():Bool
	{
		return running;
	}

	public function getDropped():Int
	{
		return dropped;
	}

	// -------- wiring --------

	/**
	 * Add a sink and make sure the thread exists. Called from the main thread only.
	 * A sink that cannot open is not added, so an unavailable target costs nothing.
	 */
	public function attach(sink:TraceSink):Void
	{
		if (sink == null)
			return;
		for (existing in sinks)
			if (existing.name == sink.name)
				return;
		sinks.push(sink);
		disabledReason = null;
		start();
	}

	public function detach(name:String):Void
	{
		var keep:Array<TraceSink> = [];
		for (sink in sinks)
		{
			if (sink.name == name)
				safeClose(sink);
			else
				keep.push(sink);
		}
		sinks = keep;
		if (sinks.length == 0)
			stop();
	}

	public function detachAll():Void
	{
		for (sink in sinks)
			safeClose(sink);
		sinks = [];
		stop();
	}

	public function hasSink(name:String):Bool
	{
		for (sink in sinks)
			if (sink.name == name)
				return true;
		return false;
	}

	// -------- produce --------

	/** Hand one entry over. Never blocks the caller for longer than one mutex. */
	public function offer(entry:TraceEntry):Void
	{
		if (!running || entry == null)
			return;

		#if target.threaded
		lock.acquire();
		#end
		if (qCount >= QUEUE_CAPACITY)
		{
			// Overwrite the oldest: the newest lines are the ones that explain the
			// problem, and blocking the caller is the one thing we cannot do.
			queue[qHead] = null;
			qHead = (qHead + 1) % QUEUE_CAPACITY;
			qCount--;
			dropped++;
		}
		queue[(qHead + qCount) % QUEUE_CAPACITY] = entry;
		qCount++;
		#if target.threaded
		lock.release();
		#end
	}

	/** Drop what is queued (panel clear). Does not touch the ring. */
	public function clearQueue():Void
	{
		#if target.threaded
		lock.acquire();
		#end
		var i:Int = 0;
		while (i < qCount)
		{
			queue[(qHead + i) % QUEUE_CAPACITY] = null;
			i++;
		}
		qHead = 0;
		qCount = 0;
		#if target.threaded
		lock.release();
		#end
	}

	// -------- thread --------

	function start():Void
	{
		if (running)
			return;
		#if target.threaded
		running = true;
		finished = false;
		lastBeat = haxe.Timer.stamp();
		lastFlush = lastBeat;
		thread = Thread.create(loop);
		#else
		// No threading on this target: the panel still works, the sinks do not.
		disabledReason = 'threading unavailable on this target';
		#end
	}

	/**
	 * Stop the thread and let it flush. Waits at most timeoutMs.
	 *
	 * The wait is a plain poll of the finished flag rather than a condition
	 * variable: shutdown must not be able to deadlock, and it runs at most twice
	 * per process.
	 */
	public function stop(timeoutMs:Int = 2000):Void
	{
		if (!running)
			return;
		running = false;
		#if target.threaded
		var deadline:Float = haxe.Timer.stamp() + timeoutMs / 1000;
		while (!finished && haxe.Timer.stamp() < deadline)
			Sys.sleep(0.005);
		if (!finished)
			disabledReason = 'writer did not stop in ' + timeoutMs + 'ms';
		#else
		finished = true;
		#end
	}

	/** Ask the thread to flush and wait for it, bounded. Crash path only. */
	public function flushNow(timeoutMs:Int = 1500):Void
	{
		if (!running || sinks.length == 0)
			return;
		flushRequest = true;
		#if target.threaded
		var deadline:Float = haxe.Timer.stamp() + timeoutMs / 1000;
		while (flushRequest && haxe.Timer.stamp() < deadline)
			Sys.sleep(0.005);
		#else
		flushRequest = false;
		#end
	}

	#if target.threaded
	function loop():Void
	{
		while (running)
		{
			lastBeat = haxe.Timer.stamp();
			var did:Int = drain(DRAIN_PER_TICK);
			pump(did);
			Sys.sleep(did > 0 ? ACTIVE_POLL : IDLE_POLL);
		}

		// Final drain, bounded: an exit must not hang on a backlog nobody will read.
		var guard:Int = 0;
		while (guard++ < 40 && drain(DRAIN_PER_TICK) > 0) {}
		flushAll();
		finished = true;
	}
	#end

	/** Move up to max entries out of the queue; returns how many reached a sink. */
	function drain(max:Int):Int
	{
		var moved:Int = 0;
		var i:Int = 0;
		while (i < max)
		{
			var entry:TraceEntry = null;

			#if target.threaded
			lock.acquire();
			#end
			if (qCount > 0)
			{
				entry = queue[qHead];
				queue[qHead] = null;
				qHead = (qHead + 1) % QUEUE_CAPACITY;
				qCount--;
			}
			#if target.threaded
			lock.release();
			#end

			if (entry == null)
				break;

			if (TraceRing.levelOrder(entry.level) < minLevel)
				continue;

			emit(entry);
			moved++;
			i++;
		}
		return moved;
	}

	/** Format once, hand the same two strings to every live sink. */
	function emit(entry:TraceEntry):Void
	{
		var plain:String = formatLine(entry, false);
		var ansi:String = formatLine(entry, true);

		var i:Int = 0;
		while (i < sinks.length)
		{
			var sink:TraceSink = sinks[i];
			var started:Float = haxe.Timer.stamp();
			try
			{
				sink.write(sink.name == 'terminal' ? ansi : plain);
			}
			catch (e:Dynamic)
			{
				retire(sink, sink.name + ' failed: ' + Std.string(e));
				continue;
			}
			var spent:Float = haxe.Timer.stamp() - started;
			lastWriteMs = spent * 1000;
			if (spent > WRITE_BUDGET)
			{
				retire(sink, sink.name + ' blocked ' + Math.round(spent * 1000) + 'ms - disabled');
				continue;
			}
			writes++;
			pendingBytes += plain.length + 1;
			i++;
		}
	}

	/** Remove a sink from the live list, close it best-effort, remember why. */
	function retire(sink:TraceSink, reason:String):Void
	{
		sinks.remove(sink);
		disabledReason = reason;
		safeClose(sink);
	}

	function safeClose(sink:TraceSink):Void
	{
		try
		{
			sink.close();
		}
		catch (e:Dynamic) {}
	}

	/**
	 * Flush bookkeeping, called by the loop after every drain.
	 * Public because the loop is only compiled on threaded targets.
	 */
	public function pump(justMoved:Int):Void
	{
		var now:Float = haxe.Timer.stamp();
		if (sinks.length == 0)
		{
			pendingBytes = 0;
			return;
		}
		if (justMoved > 0)
			flushBytes += pendingBytes;
		if (flushRequest || (now - lastFlush >= FLUSH_INTERVAL) || flushBytes >= FLUSH_BYTES)
		{
			flushAll();
			flushRequest = false;
		}
	}

	function flushAll():Void
	{
		for (sink in sinks)
		{
			var started:Float = haxe.Timer.stamp();
			try
			{
				sink.flush();
			}
			catch (e:Dynamic)
			{
				retire(sink, sink.name + ' flush failed');
				continue;
			}
			var spent:Float = haxe.Timer.stamp() - started;
			if (spent > WRITE_BUDGET)
				retire(sink, sink.name + ' flush blocked ' + Math.round(spent * 1000) + 'ms - disabled');
		}
		lastFlush = haxe.Timer.stamp();
		flushBytes = 0;
		pendingBytes = 0;
	}

	// -------- formatting --------

	static inline var RESET:String = '\x1b[0m';

	public static function levelName(level:TraceLevel):String
	{
		return switch (level)
		{
			case DEBUG: 'DEBUG';
			case INFO: 'INFO';
			case WARN: 'WARN';
			case ERROR: 'ERROR';
		}
	}

	static function levelColor(level:TraceLevel):String
	{
		return switch (level)
		{
			case DEBUG: '\x1b[90m';
			case INFO: '\x1b[37m';
			case WARN: '\x1b[33m';
			case ERROR: '\x1b[31m';
		}
	}

	/**
	 * [HH:MM:SS.mmm] LEVEL module:line message (xN)
	 *
	 * Sink formatting happens here and only here - the ring stores no strings that
	 * were built for output, so a log line costs the producer one truncation check
	 * and nothing else.
	 */
	public static function formatLine(entry:TraceEntry, ansi:Bool):String
	{
		var time:String = formatTime(entry.timestamp);
		var module:String = (entry.moduleName != null && entry.moduleName != 'unknown')
			? entry.moduleName + ':' + entry.lineNumber
			: '';
		var message:String = entry.message != null ? entry.message : '';
		var tail:String = (entry.repeatCount > 1) ? ' (x' + entry.repeatCount + ')' : '';

		if (!ansi)
		{
			return time + ' ' + levelName(entry.level) + ' ' + (module != '' ? module + ' ' : '') + message + tail;
		}

		var color:String = levelColor(entry.level);
		return '\x1b[90m' + time + RESET + ' ' + color + '[' + levelName(entry.level) + ']' + RESET + ' '
			+ (module != '' ? '\x1b[36m' + module + RESET + ' ' : '')
			+ '\x1b[90m>' + RESET + ' ' + message + tail;
	}

	public static function formatTime(timestamp:Float):String
	{
		var date:Date = Date.fromTime(timestamp * 1000);
		var ms:Int = Std.int((timestamp - Math.floor(timestamp)) * 1000);
		return pad(date.getHours(), 2) + ':' + pad(date.getMinutes(), 2) + ':' + pad(date.getSeconds(), 2) + '.' + pad(ms, 3);
	}

	/** Short clock for the panel, which shows thousands of rows. */
	public static function formatClock(timestamp:Float):String
	{
		var date:Date = Date.fromTime(timestamp * 1000);
		return pad(date.getHours(), 2) + ':' + pad(date.getMinutes(), 2) + ':' + pad(date.getSeconds(), 2);
	}

	static function pad(value:Int, digits:Int):String
	{
		var s:String = Std.string(value);
		while (s.length < digits)
			s = '0' + s;
		return s;
	}

	public function status():TraceWorkerStatus
	{
		return {
			active: running && !finished,
			sinks: sinks.length,
			queue: qCount,
			capacity: QUEUE_CAPACITY,
			dropped: dropped,
			writes: writes,
			lastWriteMs: lastWriteMs,
			silence: haxe.Timer.stamp() - lastBeat,
			pendingBytes: pendingBytes,
			disabledReason: disabledReason
		};
	}
}
