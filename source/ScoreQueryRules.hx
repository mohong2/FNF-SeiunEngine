package;

import StringTools;

/**
 * Pure matching rules shared by score-history queries and replay loading.
 * Keeping these out of Allscore/UI makes the reordered-difficulty and mod-folder
 * decisions directly testable without Flixel.
 */
class ScoreQueryRules {
	public static function normalizeName(name:String):String
	{
		return name == null ? "" : name.trim().toLowerCase();
	}

	/**
	 * Whether an entry belongs to the queried difficulty.
	 *
	 * A stored difficulty name is the stable identity. The numeric index is only a fallback
	 * for records written before that name was stored. In the name-addressed directory the
	 * directory itself is evidence of the difficulty, so a nameless legacy record is kept.
	 * In the old numeric directory a nameless record can only be matched by index.
	 */
	public static function matchesEntryDifficulty(storedName:String, storedDifficulty:Int,
		wantedName:String, wantedDifficulty:Int, fromNameDirectory:Bool):Bool
	{
		var wanted:String = normalizeName(wantedName);
		if (wanted.length == 0) return true;
		var stored:String = normalizeName(storedName);
		if (stored.length > 0) return stored == wanted;
		return fromNameDirectory || storedDifficulty == wantedDifficulty;
	}

	/** Current index of a stored difficulty name, falling back to the recorded index. */
	public static function resolveDifficultyIndex(names:Array<String>, storedName:String, fallbackIndex:Int):Int
	{
		var wanted:String = normalizeName(storedName);
		if (names != null && wanted.length > 0)
		{
			for (i in 0...names.length)
				if (normalizeName(names[i]) == wanted) return i;
		}
		if (names != null && names.length > 0)
		{
			if (fallbackIndex < 0) return 0;
			if (fallbackIndex >= names.length) return names.length - 1;
		}
		return fallbackIndex < 0 ? 0 : fallbackIndex;
	}

	/**
	 * Mod ownership. Null requestedFolder means "no filter" for legacy callers.
	 * Known folders (including vanilla "") must match exactly. A null stored folder is
	 * an old record whose owner was never recorded; it stays visible rather than being
	 * silently assigned to a mod, and the history UI marks it as legacy.
	 */
	public static function folderMatches(storedFolder:String, requestedFolder:String):Bool
	{
		if (requestedFolder == null) return true;
		if (storedFolder == null) return true;
		return storedFolder.trim().toLowerCase() == requestedFolder.trim().toLowerCase();
	}

	/** True for scores written before mod ownership was stored. */
	public static function hasUnknownFolder(storedFolder:String):Bool
	{
		return storedFolder == null;
	}
}
