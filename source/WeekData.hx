package;

#if MODS_ALLOWED
import sys.io.File;
import sys.FileSystem;
#end
import lime.utils.Assets;
import openfl.utils.Assets as OpenFlAssets;
import haxe.Json;
import haxe.format.JsonParser;

using StringTools;

typedef WeekCacheEntry = {size:Int, mtime:Float, data:Dynamic};

typedef WeekFile =
{
	// JSON variables
	var songs:Array<Dynamic>;
	var weekCharacters:Array<String>;
	var weekBackground:String;
	var weekBefore:String;
	var storyName:String;
	var weekName:String;
	var freeplayColor:Array<Int>;
	var startUnlocked:Bool;
	var hiddenUntilUnlocked:Bool;
	var hideStoryMode:Bool;
	var hideFreeplay:Bool;
	var difficulties:String;
}

class WeekData {
	public static var weeksLoaded:Map<String, WeekData> = new Map<String, WeekData>();
	public static var weeksList:Array<String> = [];
	public var folder:String = '';
	
	// JSON variables
	public var songs:Array<Dynamic>;
	public var weekCharacters:Array<String>;
	public var weekBackground:String;
	public var weekBefore:String;
	public var storyName:String;
	public var weekName:String;
	public var freeplayColor:Array<Int>;
	public var startUnlocked:Bool;
	public var hiddenUntilUnlocked:Bool;
	public var hideStoryMode:Bool;
	public var hideFreeplay:Bool;
	public var difficulties:String;

	public var fileName:String;

	public static function createWeekFile():WeekFile {
		var weekFile:WeekFile = {
			songs: [["Bopeebo", "dad", [146, 113, 253]], ["Fresh", "dad", [146, 113, 253]], ["Dad Battle", "dad", [146, 113, 253]]],
			weekCharacters: ['dad', 'bf', 'gf'],
			weekBackground: 'stage',
			weekBefore: 'tutorial',
			storyName: 'Your New Week',
			weekName: 'Custom Week',
			freeplayColor: [146, 113, 253],
			startUnlocked: true,
			hiddenUntilUnlocked: false,
			hideStoryMode: false,
			hideFreeplay: false,
			difficulties: ''
		};
		return weekFile;
	}

	// HELP: Is there any way to convert a WeekFile to WeekData without having to put all variables there manually? I'm kind of a noob in haxe lmao
	public function new(weekFile:WeekFile, fileName:String) {
		songs = weekFile.songs;
		weekCharacters = weekFile.weekCharacters;
		weekBackground = weekFile.weekBackground;
		weekBefore = weekFile.weekBefore;
		storyName = weekFile.storyName;
		weekName = weekFile.weekName;
		freeplayColor = weekFile.freeplayColor;
		startUnlocked = weekFile.startUnlocked;
		hiddenUntilUnlocked = weekFile.hiddenUntilUnlocked;
		hideStoryMode = weekFile.hideStoryMode;
		hideFreeplay = weekFile.hideFreeplay;
		difficulties = weekFile.difficulties;

		this.fileName = fileName;
	}

	public static function reloadWeekFiles(isStoryMode:Null<Bool> = false)
	{
		weeksList = [];
		weeksLoaded.clear();
		#if MODS_ALLOWED
		var disabledMods:Array<String> = [];
		var modsListPath:String = 'modsList.txt';

		// Scan order decides which copy of a week wins:
		//   1. the game's own mods/ folder, 2. the base assets/, 3. every extra mod root
		//      (their root-level weeks/), 4. the actively selected mod, 5. modsList.txt
		//      order, 6. every remaining mod folder.
		var directories:Array<String> = [Paths.mods(), Paths.getPreloadPath()];
		for (i in 1...backend.ModRoots.rootCount())
			directories.push(backend.ModRoots.rootPath(i));

		// ── Insert the actively selected mod's folder right after vanilla ──
		// so its weeks are found before other mods' weeks.
		// This prevents the top mod in modsList.txt from bleeding its
		// resources into a different active mod.
		if (Paths.currentModDirectory != null && Paths.currentModDirectory.length > 0)
		{
			var activeModPath:String = Paths.mods(Paths.currentModDirectory + '/');
			if (!directories.contains(activeModPath))
				directories.push(activeModPath);
		}

		if(FileSystem.exists(modsListPath))
		{
			var stuff:Array<String> = CoolUtil.coolTextFile(modsListPath);
			for (i in 0...stuff.length)
			{
				var splitName:Array<String> = stuff[i].trim().split('|');
				if(splitName.length < 2) continue;
				if(splitName[1] == '0') // Disable mod
				{
					disabledMods.push(splitName[0]);
				}
				else // Sort mod loading order based on modsList.txt file
				{
					var path:String = backend.ModRoots.pathForFolder(splitName[0]);
					//trace('trying to push: ' + splitName[0]);
					if (sys.FileSystem.isDirectory(path) && !Paths.ignoreModFolders.contains(splitName[0]) && !disabledMods.contains(splitName[0]) && !directories.contains(path))
					{
						directories.push(path);
						//trace('pushed Directory: ' + splitName[0]);
					}
				}
			}
		}

		var modsDirectories:Array<String> = Paths.getModDirectories();
		for (folder in modsDirectories)
		{
			var pathThing:String = backend.ModRoots.pathForFolder(folder);
			if (!disabledMods.contains(folder) && !directories.contains(pathThing))
			{
				directories.push(pathThing);
				//trace('pushed Directory: ' + folder);
			}
		}
		#else
		var directories:Array<String> = [Paths.getPreloadPath()];
		#end

		#if MODS_ALLOWED
		#if sys
		// Reset the per-scan bookkeeping so the cache file only lists the weeks that
		// still exist after this scan (a deleted mod folder must not linger there).
		ensureWeekCache();
		weekCacheTouched = new Map();
		weekCacheDirty = false;
		#end

		// ── One directory listing per week folder, reused by both passes ──
		// The old shape asked FileSystem.exists() for every preload week in every
		// directory (hundreds of syscalls with many mods) and then listed the same
		// folders again. Listing once and indexing the names is equivalent: the first
		// pass only looks for `<name>.json`, which a listing already answers.
		var weekFiles:Array<Array<String>> = [];
		var weekFileIndex:Array<Map<String, String>> = [];
		var weekDirExists:Array<Bool> = [];
		for (i in 0...directories.length)
		{
			var files:Array<String> = [];
			var index:Map<String, String> = new Map();
			var directory:String = directories[i] + 'weeks/';
			var exists:Bool = FileSystem.exists(directory);
			if (exists)
			{
				try
				{
					for (file in FileSystem.readDirectory(directory))
					{
						var path:String = haxe.io.Path.join([directory, file]);
						if (sys.FileSystem.isDirectory(path) || !file.endsWith('.json')) continue;
						files.push(file);
						var key:String = file.substr(0, file.length - 5);
						if (!index.exists(key)) index.set(key, path);
					}
				}
				catch (e:Dynamic) {}
			}
			weekFiles.push(files);
			weekFileIndex.push(index);
			weekDirExists.push(exists);
		}

		var sexList:Array<String> = CoolUtil.coolTextFile(Paths.getPreloadPath('weeks/weekList.txt'));
		for (i in 0...sexList.length) {
			for (j in 0...directories.length) {
				if (weeksLoaded.exists(sexList[i])) break;
				if (!weekFileIndex[j].exists(sexList[i])) continue;

				var week:WeekFile = getWeekFile(weekFileIndex[j].get(sexList[i]));
				if(week != null) {
					var weekFile:WeekData = new WeekData(week, sexList[i]);
					weekFile.folder = folderOfDirectory(directories[j]);

					if(weekFile != null && (isStoryMode == null || (isStoryMode && !weekFile.hideStoryMode) || (!isStoryMode && !weekFile.hideFreeplay))) {
						weeksLoaded.set(sexList[i], weekFile);
						weeksList.push(sexList[i]);
					}
				}
			}
		}

		for (i in 0...directories.length) {
			if (!weekDirExists[i]) continue;

			var directory:String = directories[i] + 'weeks/';
			var folder:String = folderOfDirectory(directories[i]);
			var listOfWeeks:Array<String> = CoolUtil.coolTextFile(directory + 'weekList.txt');
			for (daWeek in listOfWeeks)
			{
				if (weekFileIndex[i].exists(daWeek))
				{
					addWeek(daWeek, weekFileIndex[i].get(daWeek), folder);
				}
			}

			for (file in weekFiles[i])
			{
				addWeek(file.substr(0, file.length - 5), haxe.io.Path.join([directory, file]), folder);
			}
		}

		#if sys
		if (weekCacheDirty) saveWeekCache();
		#end
		#else
		var sexList:Array<String> = CoolUtil.coolTextFile(Paths.getPreloadPath('weeks/weekList.txt'));
		for (i in 0...sexList.length) {
			for (j in 0...directories.length) {
				var fileToCheck:String = directories[j] + 'weeks/' + sexList[i] + '.json';
				if(!weeksLoaded.exists(sexList[i])) {
					var week:WeekFile = getWeekFile(fileToCheck);
					if(week != null) {
						var weekFile:WeekData = new WeekData(week, sexList[i]);
						if(weekFile != null && (isStoryMode == null || (isStoryMode && !weekFile.hideStoryMode) || (!isStoryMode && !weekFile.hideFreeplay))) {
							weeksLoaded.set(sexList[i], weekFile);
							weeksList.push(sexList[i]);
						}
					}
				}
			}
		}
		#end
	}

	/**
	 * Which mod folder the weeks inside `directory` belong to. Empty for the base game
	 * (local mods/ and assets/), a plain folder name for a mod folder in any root, and a
	 * root marker (see backend.ModRoots) for weeks that sit directly in an extra root.
	 */
	private static function folderOfDirectory(directory:String):String
	{
		#if MODS_ALLOWED
		// Returns the mod *key*, not just the folder name: two roots may both contain
		// "Foo", and the key ("Foo", "Foo [2]") is what modsList.txt / Paths understand.
		return backend.ModRoots.keyForPath(directory);
		#else
		return '';
		#end
	}

	static function sameDirectory(a:String, b:String):Bool
	{
		if (a == null || b == null) return false;
		return normalizeDirectory(a) == normalizeDirectory(b);
	}

	static function startsWithDirectory(path:String, prefix:String):Bool
	{
		return normalizeDirectory(path).startsWith(normalizeDirectory(prefix));
	}

	static function normalizeDirectory(p:String):String
	{
		p = p.split('\\').join('/');
		while (p.indexOf('//') >= 0) p = p.split('//').join('/');
		if (!p.endsWith('/')) p += '/';
		return p.toLowerCase();
	}

	private static function addWeek(weekToCheck:String, path:String, folder:String)
	{
		if(!weeksLoaded.exists(weekToCheck))
		{
			var week:WeekFile = getWeekFile(path);
			if(week != null)
			{
				var weekFile:WeekData = new WeekData(week, weekToCheck);
				#if MODS_ALLOWED
				weekFile.folder = folder;
				#end
				if((PlayState.isStoryMode && !weekFile.hideStoryMode) || (!PlayState.isStoryMode && !weekFile.hideFreeplay))
				{
					weeksLoaded.set(weekToCheck, weekFile);
					weeksList.push(weekToCheck);
				}
			}
		}
	}

	// ── Parsed-week cache ────────────────────────────────────────────────────────────
	// Freeplay / Story re-read every mod's week JSON on each entry. With many mods that
	// is the difference between a snappy menu and a visible pause. The cache stores the
	// *parsed* WeekFile keyed by path + size + mtime, so an unchanged week costs one stat
	// instead of a file read plus a tolerant-JSON parse. It is written only when a week
	// file actually changed, and the file is a plain JSON document under cache/.
	#if sys
	static var weekCacheLoaded:Bool = false;
	static var weekCache:Map<String, WeekCacheEntry> = new Map();
	static var weekCacheTouched:Map<String, Bool> = new Map();
	static var weekCacheDirty:Bool = false;
	/** Diagnostics for the Freeplay probe. */
	public static var weekCacheHits:Int = 0;
	public static var weekCacheMisses:Int = 0;
	#end

	private static function getWeekFile(path:String):WeekFile {
		#if (MODS_ALLOWED && sys)
		ensureWeekCache();

		var stat:sys.FileStat = null;
		try
		{
			if (FileSystem.exists(path)) stat = FileSystem.stat(path);
		}
		catch (e:Dynamic) {}

		if (stat == null) return null;

		var key:String = weekCacheKey(path);
		var mtime:Float = stat.mtime.getTime();
		var cached:WeekCacheEntry = weekCache.get(key);
		if (cached != null && cached.size == stat.size && cached.mtime == mtime)
		{
			weekCacheTouched.set(key, true);
			weekCacheHits++;
			return cast cached.data;
		}

		var rawJson:String = null;
		try { rawJson = File.getContent(path); } catch (e:Dynamic) { rawJson = null; }
		var parsed:WeekFile = parseWeekJson(rawJson, path);
		if (parsed != null)
		{
			weekCache.set(key, {size: stat.size, mtime: mtime, data: parsed});
			weekCacheTouched.set(key, true);
			weekCacheDirty = true;
			weekCacheMisses++;
		}
		return parsed;
		#elseif MODS_ALLOWED
		return null;
		#else
		var rawJson:String = null;
		if(OpenFlAssets.exists(path)) {
			rawJson = Assets.getText(path);
		}
		return parseWeekJson(rawJson, path);
		#end
	}

	private static function parseWeekJson(rawJson:String, path:String):WeekFile
	{
		if(rawJson == null || rawJson.length == 0) return null;

		// tolerant parser (same as 0.7.3), so slightly broken JSON (missing commas etc.) still loads
		try {
			return cast tjson.TJSON.parse(rawJson);
		}
		catch(e:Dynamic) {
			// strict fallback; if that also fails, skip the week instead of crashing the game
			try {
				return cast Json.parse(rawJson);
			}
			catch(e2:Dynamic) {
				trace('WARNING: Could not parse week file "' + path + '", skipping it. Error: ' + e2);
			}
		}
		return null;
	}

	static function weekCacheKey(path:String):String
	{
		return path.split('\\').join('/');
	}

	static function weekCachePath():String
	{
		return 'cache/weeks_cache.json';
	}

	#if (sys && MODS_ALLOWED)
	static function ensureWeekCache():Void
	{
		if (weekCacheLoaded) return;
		weekCacheLoaded = true;
		weekCache = new Map();
		weekCacheTouched = new Map();
		weekCacheHits = 0;
		weekCacheMisses = 0;

		try
		{
			var path:String = weekCachePath();
			if (!FileSystem.exists(path)) return;
			var raw:String = File.getContent(path);
			if (raw == null || raw.length == 0) return;
			var parsed:Dynamic = Json.parse(raw);
			if (parsed == null || parsed.version != 1 || parsed.files == null) return;

			for (key in Reflect.fields(parsed.files))
			{
				var entry:Dynamic = Reflect.field(parsed.files, key);
				if (entry == null) continue;
				var size:Dynamic = Reflect.field(entry, 'size');
				var mtime:Dynamic = Reflect.field(entry, 'mtime');
				var data:Dynamic = Reflect.field(entry, 'week');
				if (size == null || mtime == null || data == null) continue;
				weekCache.set(key, {size: cast size, mtime: cast mtime, data: data});
			}
		}
		catch (e:Dynamic)
		{
			weekCache = new Map();
			weekCacheTouched = new Map();
		}
	}

	static function saveWeekCache():Void
	{
		weekCacheDirty = false;
		try
		{
			var files:Dynamic = {};
			for (key in weekCacheTouched.keys())
			{
				var entry:WeekCacheEntry = weekCache.get(key);
				if (entry == null) continue;
				Reflect.setField(files, key, {size: entry.size, mtime: entry.mtime, week: entry.data});
			}

			var text:String = Json.stringify({version: 1, files: files});
			var path:String = weekCachePath();
			var folder:String = haxe.io.Path.directory(path);
			if (folder != null && folder.length > 0 && !FileSystem.exists(folder))
				FileSystem.createDirectory(folder);
			File.saveContent(path, text);

			// Keep only what was written: a week folder that disappeared must not stay
			// in memory (or in the file) forever.
			var kept:Map<String, WeekCacheEntry> = new Map();
			for (key in weekCacheTouched.keys())
			{
				var entry:WeekCacheEntry = weekCache.get(key);
				if (entry != null) kept.set(key, entry);
			}
			weekCache = kept;
		}
		catch (e:Dynamic) {}
	}
	#end

	//   FUNCTIONS YOU WILL PROBABLY NEVER NEED TO USE

	//To use on PlayState.hx or Highscore stuff
	public static function getWeekFileName():String {
		return weeksList[PlayState.storyWeek];
	}

	//Used on LoadingState, nothing really too relevant
	public static function getCurrentWeek():WeekData {
		return weeksLoaded.get(weeksList[PlayState.storyWeek]);
	}

	public static function setDirectoryFromWeek(?data:WeekData = null) {
		Paths.currentModDirectory = '';
		if(data != null && data.folder != null && data.folder.length > 0) {
			Paths.currentModDirectory = data.folder;
		}
	}

	public static function loadTheFirstEnabledMod()
	{
		Paths.currentModDirectory = '';
		
		#if MODS_ALLOWED
		if (FileSystem.exists("modsList.txt"))
		{
			var list:Array<String> = CoolUtil.listFromString(File.getContent("modsList.txt"));
			var foundTheTop = false;
			for (i in list)
			{
				var dat = i.split("|");
				if (dat[1] == "1" && !foundTheTop)
				{
					foundTheTop = true;
					Paths.currentModDirectory = dat[0];
				}
			}
		}
		#end
	}

	// === NEW: Mod folder grouping helpers ===

	/**
	 * Get a sorted list of all unique mod folders from loaded weeks.
	 * Empty string ("") represents the vanilla/base game.
	 */
	public static function getModFolders():Array<String>
	{
		var folders:Array<String> = [];
		for (week in weeksLoaded)
		{
			var modFolder:String = (week.folder != null && week.folder.length > 0) ? week.folder : '';
			if (!folders.contains(modFolder))
				folders.push(modFolder);
		}
		folders.sort(function(a, b) {
			if (a == '') return -1;  // Vanilla first
			if (b == '') return 1;
			return (a < b) ? -1 : ((a > b) ? 1 : 0);
		});
		return folders;
	}

	/**
	 * Get a user-friendly display name for a mod folder.
	 * Empty folder = "Vanilla" (localized).
	 */
	public static function getModFolderDisplayName(modFolder:String):String
	{
		#if MODS_ALLOWED
		return backend.ModRoots.displayName(modFolder);
		#else
		if (modFolder == null || modFolder.length == 0)
			return Language.get("WeekData.vanilla", "Vanilla");
		if (modFolder == '__ALL__')
			return Language.get("WeekData.allMods", "All Mods");
		return modFolder;
		#end
	}

	/**
	 * Get all weeks that belong to a specific mod folder.
	 * @param modFolder Empty string for vanilla weeks.
	 * @return Array of week file names.
	 */
	public static function getWeeksForModFolder(modFolder:String):Array<String>
	{
		var result:Array<String> = [];
		for (weekName in weeksList)
		{
			var week = weeksLoaded.get(weekName);
			if (week != null)
			{
				var weekModFolder:String = (week.folder != null && week.folder.length > 0) ? week.folder : '';
				if (weekModFolder == modFolder)
					result.push(weekName);
			}
		}
		return result;
	}

	/**
	 * Get the mod folder for a given week name.
	 */
	public static function getModFolderForWeek(weekName:String):String
	{
		var week = weeksLoaded.get(weekName);
		if (week == null) return '';
		return (week.folder != null && week.folder.length > 0) ? week.folder : '';
	}
}