package mohong.trace;

/**
 * The terminal window sink: the debug console this engine never managed to fill.
 *
 * On Windows that is a console allocated by the option (AllocConsole) and written
 * through WriteConsoleW, because `Sys.println` on a windowed build goes to a
 * stdout nobody can see. Everywhere else it is plain stdout, which is where a
 * desktop build started from a shell already writes.
 *
 * The blocking write is the reason this runs on the worker thread and nowhere
 * else: WriteConsoleW can stall for minutes while the player has text selected
 * (QuickEdit), and that stall must land on the writer, not on the frame loop.
 * Windows.disableQuickEdit() is applied when the console is allocated, so the
 * common way to trigger that stall is removed as well.
 */
class TraceTerminalSink implements TraceSink
{
	public var name(get, never):String;

	inline function get_name():String
	{
		return 'terminal';
	}

	public function new() {}

	/** False when there is nothing to write to. */
	public function isOpen():Bool
	{
		#if (cpp && windows && !android)
		try
		{
			return mohong.Windows.hasConsole();
		}
		catch (e:Dynamic)
		{
			return false;
		}
		#elseif sys
		return true;
		#else
		return false;
		#end
	}

	public function write(line:String):Void
	{
		#if (cpp && windows && !android)
		try
		{
			mohong.Windows.writeConsole(line + '\n');
		}
		catch (e:Dynamic) {}
		#elseif sys
		try
		{
			Sys.println(line);
		}
		catch (e:Dynamic) {}
		#end
	}

	public function flush():Void {}

	public function close():Void
	{
		#if sys
		try
		{
			Sys.stdout().flush();
		}
		catch (e:Dynamic) {}
		#end
	}
}
