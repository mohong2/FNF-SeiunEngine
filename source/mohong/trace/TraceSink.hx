package mohong.trace;

/**
 * One output target behind the writer thread.
 *
 * A sink is allowed to be slow - it is called on the worker thread - but it is
 * never allowed to be slow twice: TraceSinkWorker watches every write and
 * retires a sink that blocks the thread for longer than its budget, so a dead
 * disk or a paused console degrades the log instead of the game.
 */
interface TraceSink
{
	public var name(get, never):String;

	/** Append one already-formatted line (no trailing newline). */
	public function write(line:String):Void;

	/** Push buffered bytes to the OS. */
	public function flush():Void;

	/** Flush and release. Called at most once. */
	public function close():Void;
}
