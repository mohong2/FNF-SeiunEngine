package;

/** Metadata for submitting a SeiunEngine replay to a self-hosted online score endpoint.
 *  The replay itself is the same versioned .rsd document used by local history, not the
 *  legacy Funkin-Psych-Online v4 input record. */
class OnlineReplayFormat {
	/** Request/response discriminator for engine-native online scores. */
	public static inline var FORMAT:String = "seiun-rsd-online";
	/** Version of the surrounding upload envelope (the .rsd inside has its own version). */
	public static inline var VERSION:Int = 1;
	/** Same ranked key-count range as the original online leaderboard. */
	public static inline var MIN_RANKED_KEYS:Int = 4;
	public static inline var MAX_RANKED_KEYS:Int = 9;

	public static inline function isRankedKeyCount(keys:Int):Bool {
		return keys >= MIN_RANKED_KEYS && keys <= MAX_RANKED_KEYS;
	}
}
