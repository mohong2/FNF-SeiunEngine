package mohong;

import haxe.PosInfos;
import Language;

import mohong.TraceLevel;
import mohong.TraceEntry;
import mohong.trace.TraceRing;
import mohong.trace.TraceSink;
import mohong.trace.TraceFileSink;
import mohong.trace.TraceTerminalSink;
import mohong.trace.TraceSinkWorker;

/**
 * Trace listener callback.
 */
typedef TraceListener = TraceEntry -> Void;

/**
 * Still the front door for the whole project (~340 call sites, plus every raw
 * trace() through the haxe.Log hook), but it no longer does any work:
 *
 *   producer  ->  TraceRing (bounded, no I/O)  ->  TraceSinkWorker (one thread)
 *                                                ->  panel reads the ring
 *
 * The signatures below are the ones callers already use and they are unchanged on
 * purpose: this rewrite is about where the work happens, not about making 340
 * files change. What did disappear is the machinery that made the old console
 * hang state transitions - the cached "is a console attached" flag, the direct
 * WriteConsoleW on the calling thread, and the per-line rate limiter that shared
 * state with the producer.
 *
 * Logging never throws and never blocks the caller: everything that can fail
 * (sinks, listeners, disk) is either on the writer thread or wrapped.
 */
class TraceManager
{
	/** Ring ceiling. Kept public because it documents the memory bound, not because
	 *  the value can be tuned at runtime - the ring allocates its slots once. */
	public static var MAX_ENTRIES:Int = TraceRing.CAPACITY;

	/** Intercept + record; off = forward to haxe.Log.trace. */
	public static var enabled:Bool = true;

	/** Terminal sink on/off. Both sinks default off: a shipped game must not write
	 *  a console or a file unless the player asked for it. */
	public static var consoleOutput:Bool = false;

	/** Min level written to the sinks (the panel has its own live filter). */
	public static var consoleLevel:TraceLevel = DEBUG;

	/**
	 * Kept for API compatibility. The burst limiter now lives inside the ring as a
	 * token bucket, and it can no longer be shared between the producer and a
	 * consumer, which is what made the old values racy.
	 */
	public static var consoleRateLimit:Int = TraceRing.BURST;
	public static var consoleRateWindow:Float = TraceRing.BURST_WINDOW;

	/** Saved haxe.Log.trace. */
	private static var originalTrace:Dynamic = null;

	/** Capture core. */
	private static var ring:TraceRing = new TraceRing();

	/** Writer thread + sinks. Idle (no thread) until a sink is attached. */
	private static var sinks:TraceSinkWorker = new TraceSinkWorker();

	/** Listeners (added by embedders; the panel polls the ring instead). */
	private static var listeners:Array<TraceListener> = [];

	/** Init flag. */
	private static var initialized:Bool = false;

	/** fileName -> module name, so the hot path never splits a path again. */
	private static var moduleByFile:Map<String, String> = new Map<String, String>();
	private static var moduleByFileCount:Int = 0;

	/** fileName -> "this is Language.hx talking" verdict, same reason. */
	private static var languageFile:Map<String, Bool> = new Map<String, Bool>();
	private static var languageFileCount:Int = 0;

	/** Static so the producer allocates no closure per line. */
	private static var onStored:TraceEntry -> Void = function(entry:TraceEntry) {
		sinks.offer(entry);
	};

	/**
	 * Hook haxe.Log.trace. Does not open a console, a file or a thread: the sinks
	 * are wired by syncWithPrefs() once the preferences are readable, which is why
	 * startup can no longer allocate a console behind the player's back.
	 */
	public static function init():Void
	{
		if (initialized)
			return;
		initialized = true;

		#if (windows && cpp && !android)
		try
		{
			Windows.enableAnsiColors();
		}
		catch (e:Dynamic) {}
		#end

		originalTrace = haxe.Log.trace;
		haxe.Log.trace = captureTrace;
	}

	// -------- sinks --------

	/**
	 * Apply every saved output preference.
	 *
	 * allowConsoleAlloc is true only for the settings row: opening a console window
	 * is a deliberate act. Startup reuses a console that is already attached (the
	 * game was launched from a shell) and never creates one.
	 */
	public static function syncWithPrefs(allowConsoleAlloc:Bool = false):Void
	{
		#if (desktop || android)
		if (ClientPrefs.data == null)
			return;

		var wantTerminal:Bool = (ClientPrefs.data.traceTerminal == true);

		#if (cpp && windows && !android)
		if (wantTerminal)
		{
			if (allowConsoleAlloc && !Windows.hasConsole() && Windows.allocConsole())
			{
				Windows.enableAnsiColors();
				// QuickEdit is the reason a console write can block for minutes: with a
				// selection active, WriteConsoleW waits for the selection to be released.
				// Disabling it removes the only easy way to freeze the writer.
				Windows.disableQuickEdit();
			}
		}
		else if (Windows.consoleOwned)
		{
			Windows.freeConsole();
		}
		#end

		setTerminalOutput(wantTerminal);
		setFileOutput(ClientPrefs.data.traceLogFile == true);
		applyConsoleLevel(ClientPrefs.data.traceConsoleLevel);
		#end
	}

	/** Terminal sink on/off. Attaching an unavailable target is a no-op. */
	public static function setTerminalOutput(on:Bool):Void
	{
		if (on == consoleOutput && sinks.hasSink('terminal') == on)
			return;
		consoleOutput = on;

		if (on)
		{
			var terminal:TraceTerminalSink = new TraceTerminalSink();
			if (!terminal.isOpen())
			{
				consoleOutput = false;
				return;
			}
			sinks.attach(terminal);
		}
		else
		{
			sinks.detach('terminal');
		}
	}

	/** Session log on/off (logs/trace.txt, rewritten per run). */
	public static function setFileOutput(on:Bool):Void
	{
		if (on)
		{
			if (sinks.hasSink('file'))
				return;
			var file:TraceFileSink = new TraceFileSink('logs/trace.txt');
			if (!file.isOpen())
				return;
			sinks.attach(file);
		}
		else
		{
			sinks.detach('file');
		}
	}

	/** Flush both sinks and wait, bounded. Crash path and exit only. */
	public static function flushSinks(timeoutMs:Int = 1500):Void
	{
		sinks.flushNow(timeoutMs);
	}

	/** Stop the writer thread (idempotent). Exit path. */
	public static function shutdown():Void
	{
		sinks.detachAll();
	}

	/**
	 * Old toggle helper. Kept because options and mods call it.
	 */
	public static function enableConsoleOutput(on:Bool):Void
	{
		setTerminalOutput(on);
		if (on)
			info('trace.consoleEnabled', 'Trace console output enabled.');
		else
			info('trace.consoleDisabled', 'Trace console output disabled.');
	}

	/**
	 * Set the minimum level written to the sinks, by name (case-insensitive).
	 */
	public static function applyConsoleLevel(levelName:String):Void
	{
		if (levelName == null || levelName.length == 0)
			return;
		consoleLevel = switch (levelName.toUpperCase())
		{
			case 'DEBUG': DEBUG;
			case 'INFO': INFO;
			case 'WARN', 'WARNING': WARN;
			case 'ERROR': ERROR;
			default: DEBUG;
		}
		sinks.minLevel = TraceRing.levelOrder(consoleLevel);
	}

	/**
	 * Whether a line at this level would reach the terminal sink right now.
	 * The panel does not use this any more - it reads the ring directly - but the
	 * predicate is still the honest answer to "would this be printed?".
	 */
	public static function shouldEmitConsole(level:TraceLevel):Bool
	{
		return consoleOutput
			&& sinks.hasSink('terminal')
			&& TraceRing.levelOrder(level) >= TraceRing.levelOrder(consoleLevel);
	}

	// -------- capture --------

	/**
	 * Handler for raw trace() calls.
	 * Translate only when the message looks like a lang key; freeform logs skip
	 * the lookup.
	 */
	private static function captureTrace(v:Dynamic, ?infos:haxe.PosInfos):Void
	{
		if (!enabled)
		{
			if (originalTrace != null)
				originalTrace(v, infos);
			return;
		}

		var rawMsg:String = Std.string(v);
		var fileName:String = (infos != null && infos.fileName != null) ? infos.fileName : 'unknown';
		var lineNumber:Int = (infos != null) ? infos.lineNumber : 0;

		var displayMsg:String = rawMsg;
		if (!isLanguageSelfTrace(fileName) && isLangKeyLike(rawMsg) && Language.has(rawMsg))
			displayMsg = Language.get(rawMsg, rawMsg);

		record({
			id: 0,
			timestamp: haxe.Timer.stamp(),
			level: INFO,
			message: displayMsg,
			rawMessage: rawMsg,
			fileName: fileName,
			lineNumber: lineNumber,
			moduleName: extractModuleName(fileName),
			repeatCount: 1
		});
	}

	/** Lang-key shaped? dots, no spaces/odd chars. */
	private static function isLangKeyLike(msg:String):Bool
	{
		if (msg == null || msg.length == 0 || msg.indexOf('.') < 0)
			return false;
		for (i in 0...msg.length)
		{
			var c:Int = msg.charCodeAt(i);
			var ok:Bool = (c >= 97 && c <= 122)   // a-z
				|| (c >= 65 && c <= 90)           // A-Z
				|| (c >= 48 && c <= 57)           // 0-9
				|| c == 46 || c == 95 || c == 45; // . _ -
			if (!ok)
				return false;
		}
		return true;
	}

	/** Skip translation for Language's own traces. Cached: it runs on every trace. */
	private static function isLanguageSelfTrace(fileName:String):Bool
	{
		if (fileName == null)
			return false;
		// Nullable on purpose: on static targets a missing key has to be distinguishable
		// from a cached false, and a plain Bool cannot hold that distinction.
		var hit:Null<Bool> = languageFile.get(fileName);
		if (hit != null)
			return hit;
		var lower:String = fileName.toLowerCase();
		var verdict:Bool = lower.indexOf("language") >= 0
			&& (lower.endsWith(".hx") || lower.indexOf("language.hx") >= 0);
		if (languageFileCount < 512)
		{
			languageFile.set(fileName, verdict);
			languageFileCount++;
		}
		return verdict;
	}

	// -------- info/warn/error/debug (signatures unchanged) --------

	public static function info(key:String, defaultText:String, ?args:Array<Dynamic>, ?pos:haxe.PosInfos):TraceEntry
	{
		return log(INFO, key, defaultText, args, pos);
	}

	public static function warn(key:String, defaultText:String, ?args:Array<Dynamic>, ?pos:haxe.PosInfos):TraceEntry
	{
		return log(WARN, key, defaultText, args, pos);
	}

	public static function error(key:String, defaultText:String, ?args:Array<Dynamic>, ?pos:haxe.PosInfos):TraceEntry
	{
		return log(ERROR, key, defaultText, args, pos);
	}

	public static function debug(key:String, defaultText:String, ?args:Array<Dynamic>, ?pos:haxe.PosInfos):TraceEntry
	{
		return log(DEBUG, key, defaultText, args, pos);
	}

	/**
	 * Translate -> interpolate {} -> ring. That is the whole producer path.
	 */
	private static function log(level:TraceLevel, key:String, defaultText:String, ?args:Array<Dynamic>, ?pos:haxe.PosInfos):TraceEntry
	{
		var translated:String = Language.get(key, defaultText);

		if (args != null && args.length > 0)
		{
			for (i in 0...args.length)
			{
				var idx:Int = translated.indexOf('{}');
				if (idx < 0)
					break;
				translated = translated.substr(0, idx) + Std.string(args[i]) + translated.substr(idx + 2);
			}
		}

		var fileName:String = (pos != null && pos.fileName != null) ? pos.fileName : 'unknown';
		var lineNumber:Int = (pos != null) ? pos.lineNumber : 0;

		return record({
			id: 0,
			timestamp: haxe.Timer.stamp(),
			level: level,
			message: translated,
			rawMessage: defaultText,
			fileName: fileName,
			lineNumber: lineNumber,
			moduleName: extractModuleName(fileName),
			repeatCount: 1
		});
	}

	/**
	 * Ring + sinks + listeners. Called once per captured line from any thread.
	 *
	 * The ring hands each *stored* entry to the worker while it still holds its
	 * lock (lock order: ring -> worker; the worker never takes the ring lock, so
	 * there is no cycle). Folded and suppressed lines never reach a sink - that is
	 * what makes folding worth doing.
	 */
	private static function record(entry:TraceEntry):TraceEntry
	{
		var stored:TraceEntry = ring.push(entry, onStored);

		if (listeners.length > 0)
			notifyListeners(stored != null ? stored : entry);

		return stored != null ? stored : entry;
	}

	private static function extractModuleName(fileName:String):String
	{
		if (fileName == null || fileName == 'unknown')
			return 'unknown';
		var hit:String = moduleByFile.get(fileName);
		if (hit != null)
			return hit;

		var parts:Array<String> = fileName.split('/');
		var last:String = parts[parts.length - 1];
		if (last.endsWith('.hx'))
			last = last.substr(0, last.length - 3);
		if (moduleByFileCount < 512)
		{
			moduleByFile.set(fileName, last);
			moduleByFileCount++;
		}
		return last;
	}

	// -------- listeners --------

	public static function addListener(listener:TraceListener):Void
	{
		if (!listeners.contains(listener))
			listeners.push(listener);
	}

	public static function removeListener(listener:TraceListener):Void
	{
		listeners.remove(listener);
	}

	private static function notifyListeners(entry:TraceEntry):Void
	{
		for (listener in listeners)
		{
			try
			{
				listener(entry);
			}
			catch (e:Dynamic)
			{
				// a listener crash must not break logging
			}
		}
	}

	// -------- query / export --------

	public static function getRing():TraceRing
	{
		return ring;
	}

	public static function getWorker():TraceSinkWorker
	{
		return sinks;
	}

	/** Snapshot of all entries, oldest first. */
	public static function getAll():Array<TraceEntry>
	{
		return ring.getAll();
	}

	/** Entry count. */
	public static function getCount():Int
	{
		return ring.getCount();
	}

	/**
	 * Plain-text tail of the ring for the native crash handler.
	 * The C side keeps it in a fixed buffer, so it is capped on both entry count
	 * and total characters.
	 */
	public static function getRecentCrashText(?maxEntries:Int = 150, ?maxChars:Int = 28000):String
	{
		var all:Array<TraceEntry> = ring.getAll();
		var start:Int = all.length - maxEntries;
		if (start < 0)
			start = 0;

		var lines:Array<String> = [];
		for (i in start...all.length)
		{
			var e:TraceEntry = all[i];
			var msg:String = e.message != null ? e.message : '';
			if (msg.length > 200)
				msg = msg.substr(0, 200) + '...';
			var file:String = e.fileName != null ? e.fileName : '?';
			lines.push(levelName(e.level) + ' | ' + file + ':' + e.lineNumber + ' | ' + msg);
		}
		var text:String = lines.join('\n');
		if (text.length > maxChars)
			text = '... ' + text.substr(text.length - maxChars);
		return text;
	}

	/** Filter by level/module/text; limit 0 = all. */
	public static function getFiltered(?levels:Array<TraceLevel>, ?moduleName:String, ?search:String, ?limit:Int = 0):Array<TraceEntry>
	{
		var modules:Array<String> = (moduleName != null && moduleName != '') ? [moduleName] : null;
		return ring.filter(levels, modules, search, limit);
	}

	/** Per-level counts. */
	public static function getStats():Map<TraceLevel, Int>
	{
		var counts:Array<Int> = ring.getPerLevel();
		return [
			DEBUG => counts[0],
			INFO  => counts[1],
			WARN  => counts[2],
			ERROR => counts[3]
		];
	}

	/** Clear the ring (and anything the sinks have not written yet). */
	public static function clear():Void
	{
		ring.clear();
		sinks.clearQueue();
	}

	/** Export as JSON. */
	public static function exportToJson(?levels:Array<TraceLevel>, ?limit:Int = 100):String
	{
		var data:Array<Dynamic> = [];
		var filtered:Array<TraceEntry> = getFiltered(levels, null, null, limit);

		for (entry in filtered)
		{
			data.push({
				timestamp: entry.timestamp,
				level: levelName(entry.level),
				message: entry.message,
				file: entry.fileName,
				line: entry.lineNumber,
				module: entry.moduleName,
				repeat: entry.repeatCount
			});
		}

		return haxe.Json.stringify(data, '  ');
	}

	/** Save to file (sys only). */
	public static function saveToFile(path:String, ?levels:Array<TraceLevel>):Void
	{
		#if sys
		var json:String = exportToJson(levels, 0);
		sys.io.File.saveContent(path, json);
		info('trace.exportSaved', 'Trace data saved to: {}', [path]);
		#end
	}

	static function levelName(level:TraceLevel):String
	{
		return TraceSinkWorker.levelName(level);
	}
}
