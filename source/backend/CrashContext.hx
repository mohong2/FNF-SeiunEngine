package backend;

/**
 * Original exception captured before a rethrow (used by the crash report).
 *
 * Haxe/hxcpp's `throw e` rewrites the exception stack to the rethrow site. The
 * PlayState.create() catch rethrows after logging diagnostics, which left the crash
 * report's Stack Trace with only `states.PlayState.create() (states/PlayState.hx:2393)`;
 * the frames that actually failed (eventPushed / generateSong ...) only survived in
 * logs/script_log.txt.
 *
 * recordRethrow() saves the original error and stack before the rethrow;
 * Main.reportCrash() reads it and puts it at the top of the crash report's Stack Trace so
 * the report itself shows the real cause.
 */
class CrashContext
{
	public static var originalError:String = null;
	public static var originalStack:String = null;
	public static var origin:String = null;

	/** Call from a catch block before `throw e`: save the original error text and exception stack. */
	public static function recordRethrow(error:Dynamic, stack:String, ?origin:String):Void
	{
		try
		{
			originalError = Std.string(error);
			originalStack = stack;
			CrashContext.origin = origin;
		}
		catch (e:Dynamic) {}
	}

	/** Take and clear the record (consumed once per crash so later unrelated crashes are unaffected). */
	public static function take():{error:String, stack:String, origin:String}
	{
		var result = {error: originalError, stack: originalStack, origin: origin};
		clear();
		return result;
	}

	public static function clear():Void
	{
		originalError = null;
		originalStack = null;
		origin = null;
	}
}