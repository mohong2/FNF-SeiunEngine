package mohong;

/** One log entry, stored in the ring buffer. */
typedef TraceEntry = {
	/** Monotonic id; consumers diff it to find entries they have not read yet. */
	id:Int,
	timestamp:Float,
	level:TraceLevel,
	/** Translated, interpolated text shown to the player. */
	message:String,
	/** Untranslated key, or null when it adds nothing over message. */
	rawMessage:String,
	fileName:String,
	lineNumber:Int,
	moduleName:String,
	/** How many identical lines folded into this row (1 = not folded). */
	repeatCount:Int
}
