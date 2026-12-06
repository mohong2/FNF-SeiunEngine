package mohong.trace;

#if sys
import sys.io.File;
import sys.io.FileOutput;
import sys.FileSystem;
#end

/**
 * Opt-in session log on disk: logs/trace.txt, rewritten at the start of each run.
 *
 * One purpose per file, matching the rest of logs/ (script_log.txt, gfx.txt,
 * renderer.txt). Rewritten rather than appended because a trace log is only
 * useful for the run that produced it, and an append-only file is how a debug
 * switch turns into a gigabyte on a player's disk.
 *
 * Writes are buffered by FileOutput and flushed by the worker (200 ms / 64 KB),
 * so a hard crash can lose at most the tail of the buffer - the crash report
 * still carries the in-memory ring, which is the part that explains the crash.
 */
class TraceFileSink implements TraceSink
{
	public var name(get, never):String;

	inline function get_name():String
	{
		return 'file';
	}

	#if sys
	var out:FileOutput;
	#end

	public var path(default, null):String;

	public function new(path:String)
	{
		this.path = path;
		#if sys
		try
		{
			var slash:Int = path.lastIndexOf('/');
			if (slash > 0)
			{
				var dir:String = path.substr(0, slash);
				if (!FileSystem.exists(dir))
					FileSystem.createDirectory(dir);
			}
			out = File.write(path, false);
			out.writeString('# SeiunEngine trace log - ' + Date.now().toString() + '\n');
			out.writeString('# one line per trace; level/time/module are fixed-width-ish\n');
			out.flush();
		}
		catch (e:Dynamic)
		{
			out = null;
		}
		#end
	}

	/** False when the file could not be opened; the worker then retires the sink. */
	public function isOpen():Bool
	{
		#if sys
		return out != null;
		#else
		return false;
		#end
	}

	public function write(line:String):Void
	{
		#if sys
		if (out == null)
			return;
		out.writeString(line);
		out.writeString('\n');
		#end
	}

	public function flush():Void
	{
		#if sys
		if (out == null)
			return;
		try
		{
			out.flush();
		}
		catch (e:Dynamic) {}
		#end
	}

	public function close():Void
	{
		#if sys
		if (out == null)
			return;
		var o:FileOutput = out;
		out = null;
		try
		{
			o.flush();
			o.close();
		}
		catch (e:Dynamic) {}
		#end
	}
}
