package;

import haxe.Json;
import haxe.io.Bytes;
import Replay;
import ReplayIntegrity.ReplayValidation;
#if sys
import sys.io.File;
import sys.FileSystem;
#end
import flixel.FlxG;
import flixel.util.FlxSave;
import mohong.TraceManager;
import SUtil;

using StringTools;

class Allscore
{
	public static var entries:Map<String, Array<ScoreEntry>> = new Map();

	private static inline var SCORE_DIR:String = "./.scores/";
	/** 旧扁平目录是否已完成迁移 (一次会话只做一次) */
	private static var legacyMigrated:Bool = false;
	/** Old replay_temp files are only swept once per session. */
	private static var legacyReplayTempCleaned:Bool = false;

	/** 难度名转目录安全名 (小写、空格转-, 与歌曲名同一套规则) */
	private static function difficultyFolder(diffName:String):String
	{
		if (diffName == null || diffName.length == 0)
			return 'unknown';
		return Paths.formatToSongPath(diffName);
	}

	/** 根据难度索引取当前会话的难度名 (模组自定义难度同样生效) */
	public static function getDifficultyName(difficulty:Int):String
	{
		return difficultyNameFor(difficulty);
	}

	private static function difficultyNameFor(difficulty:Int):String
	{
		if (CoolUtil.difficulties == null || CoolUtil.difficulties.length == 0)
			return CoolUtil.defaultDifficulty;
		if (difficulty < 0 || difficulty >= CoolUtil.difficulties.length)
			return CoolUtil.defaultDifficulty;
		return CoolUtil.difficulties[difficulty];
	}

	/** 歌曲/难度名对应的子目录 (如 ./.scores/songname/normal/) */
	private static function entryDir(songName:String, diffName:String):String
	{
		return SCORE_DIR + Paths.formatToSongPath(songName) + '/' + difficultyFolder(diffName) + '/';
	}

	/** Directory part of a stored path, including the trailing separator. */
	private static function dirOfPath(path:String):String
	{
		if (path == null) return '';
		var slash:Int = path.lastIndexOf('/');
		var backslash:Int = path.lastIndexOf('\\');
		if (backslash > slash) slash = backslash;
		return slash >= 0 ? path.substr(0, slash + 1) : '';
	}

	private static function fileNameOfPath(path:String):String
	{
		if (path == null) return '';
		var slash:Int = path.lastIndexOf('/');
		var backslash:Int = path.lastIndexOf('\\');
		if (backslash > slash) slash = backslash;
		return path.substr(slash + 1);
	}

	/** Replays live next to their score file and differ only in the extension. */
	private static function replayPathForScore(scorePath:String):String
	{
		var name:String = fileNameOfPath(scorePath);
		if (name.endsWith('.json')) name = name.substr(0, name.length - 5);
		return dirOfPath(scorePath) + name + '.rsd';
	}

	/** Resolved replay path for an entry, or null when it still uses the old embedded layout. */
	public static function getReplayPath(entry:ScoreEntry):String
	{
		if (entry == null) return null;
		if (entry.replayPath != null && entry.replayPath.length > 0) return entry.replayPath;
		if (entry.replayFile != null && entry.replayFile.length > 0 && entry.filePath != null)
		{
			entry.replayPath = dirOfPath(entry.filePath) + entry.replayFile;
			return entry.replayPath;
		}
		return null;
	}

	/** Builds the StateRecord that the standalone RSD stores; shared by save and migration. */
	public static function stateRecordFromEntry(entry:ScoreEntry):StateRecord
	{
		var details:Array<Dynamic> = entry != null ? entry.details : null;
		return {
			songName: entry != null && entry.songName != null ? Paths.formatToSongPath(entry.songName) : '',
			difficulty: entry != null ? entry.difficulty : 0,
			playDate: entry != null ? entry.date : '',
			songLength: details != null && details.length > 2 ? details[2] : 0,
			songSpeed: entry != null ? entry.songSpeed : 1,
			playbackRate: entry != null ? entry.playbackRate : 1,
			healthGain: details != null && details.length > 13 ? details[13] : 1,
			healthLoss: details != null && details.length > 14 ? details[14] : 1,
			cpuControlled: details != null && details.length > 15 ? details[15] : false,
			practiceMode: details != null && details.length > 16 ? details[16] : false,
			instakillOnMiss: details != null && details.length > 17 ? details[17] : false,
			songScore: entry != null ? entry.score : 0,
			ratingPercent: entry != null ? entry.ratingPercent : 0,
			ratingFC: entry != null ? entry.ratingFC : '',
			songHits: details != null && details.length > 3 ? Int64Util.fromJson(details[3]) : 0,
			highestCombo: entry != null ? entry.maxCombo : 0,
			songMisses: entry != null ? entry.misses : 0,
			sicks: entry != null ? entry.sicks : 0,
			goods: entry != null ? entry.goods : 0,
			bads: entry != null ? entry.bads : 0,
			shits: entry != null ? entry.shits : 0,
			noteTime: details != null && details.length > 9 ? details[9] : [],
			noteMs: details != null && details.length > 10 ? details[10] : [],
			songSpeedType: entry != null ? entry.songSpeedType : 'multiplicative',
			sickWindow: details != null && details.length > 20 ? details[20] : 45,
			goodWindow: details != null && details.length > 21 ? details[21] : 90,
			badWindow: details != null && details.length > 22 ? details[22] : 135,
			safeFrames: details != null && details.length > 23 ? details[23] : 10,
			judgementTimings: details != null && details.length > 24 && details[24] != null ? details[24] : null,
			judgementPreset: details != null && details.length > 26 && details[26] != null ? details[26] : null,
			marvelousRatings: details != null && details.length > 25 && details[25] != null ? details[25] : null,
			marvelousWindow: details != null && details.length > 30 && details[30] != null ? details[30] : null,
			ratingOffset: details != null && details.length > 28 && details[28] != null ? details[28] : null,
			guitarHeroSustains: details != null && details.length > 29 && details[29] != null ? details[29] : null,
			asyncJudge: details != null && details.length > 31 && details[31] != null ? details[31] : null,
			replayVersion: Replay.CURRENT_REPLAY_VERSION,
			opponentMode: entry != null && entry.opponentMode == true
		};
	}

	/** Writes frames + state to the RSD next to the given score path; updates the entry's link. */
	private static function writeReplayFile(entry:ScoreEntry, frames:Array<FrameSave>, scorePath:String):Bool
	{
		#if sys
		if (entry == null || frames == null || frames.length == 0 || scorePath == null) return false;
		var replayPath:String = replayPathForScore(scorePath);
		try
		{
			Replay.saveToFile(frames, stateRecordFromEntry(entry), replayPath, true);
		}
		catch (e:Dynamic)
		{
			CoolUtil.traceMsg('trace.errReplayWrite', 'Failed to write replay {}: {}', [replayPath, e]);
			return false;
		}
		entry.replayFile = fileNameOfPath(replayPath);
		entry.replayPath = replayPath;
		return true;
		#else
		return false;
		#end
	}

	/** Moves a legacy embedded replay into its own RSD and rewrites the score without the payload. */
	private static function migrateLegacyEntry(entry:ScoreEntry):Bool
	{
		#if sys
		if (entry == null || entry.replayData == null || entry.filePath == null) return false;
		var frames:Array<FrameSave> = Replay.dynamicToFrames(entry.replayData);
		if (frames.length == 0) return false;
		if (!writeReplayFile(entry, frames, entry.filePath)) return false;
		try
		{
			writeEntryToJson(entry, entry.filePath);
		}
		catch (e:Dynamic)
		{
			CoolUtil.traceMsg('trace.errScoreMigrate', 'Failed to migrate replay of {}: {}', [entry.filePath, e]);
			return false;
		}
		entry.replayData = null;
		return true;
		#else
		return false;
		#end
	}

	/**
	 * Returns a readable RSD path for playback, converting a legacy embedded replay once if needed.
	 * Nothing is copied to a temp file and no Dynamic<->FrameSave round-trip is needed for new saves.
	 */
	public static function prepareReplayFile(entry:ScoreEntry):String
	{
		#if sys
		if (entry == null) return null;
		var path:String = getReplayPath(entry);
		if (path != null && FileSystem.exists(path))
		{
			var validation:ReplayValidation = ReplayIntegrity.validateFile(path);
			if (!validation.ok)
			{
				CoolUtil.traceMsg('trace.errReplayLoad', 'Failed to load replay {}: {}', [path, validation.reason]);
				// A half-finished migration can leave both an embedded copy and a damaged
				// sidecar. Continue to the embedded copy so it can be re-written safely.
				if (entry.replayData == null) return null;
			}
			else return path;
		}
		if (entry.replayFile != null && entry.filePath != null)
		{
			path = dirOfPath(entry.filePath) + entry.replayFile;
			if (FileSystem.exists(path))
			{
				entry.replayPath = path;
				var validation:ReplayValidation = ReplayIntegrity.validateFile(path);
				if (validation.ok) return path;
				CoolUtil.traceMsg('trace.errReplayLoad', 'Failed to load replay {}: {}', [path, validation.reason]);
				if (entry.replayData == null) return null;
			}
		}
		if (entry.replayData != null && entry.filePath != null)
		{
			var frames:Array<FrameSave> = Replay.dynamicToFrames(entry.replayData);
			if (frames.length == 0) return null;
			if (!writeReplayFile(entry, frames, entry.filePath)) return null;
			var embedded:Array<Dynamic> = entry.replayData;
			entry.replayData = null;
			try
			{
				writeEntryToJson(entry, entry.filePath);
			}
			catch (e:Dynamic)
			{
				entry.replayData = embedded;
				CoolUtil.traceMsg('trace.errScoreMigrate', 'Failed to migrate replay of {}: {}', [entry.filePath, e]);
			}
			if (entry.replayData == null)
			{
				var validation:ReplayValidation = ReplayIntegrity.validateFile(entry.replayPath);
				if (validation.ok) return entry.replayPath;
				CoolUtil.traceMsg('trace.errReplayLoad', 'Failed to load replay {}: {}', [entry.replayPath, validation.reason]);
			}
		}
		return null;
		#else
		return null;
		#end
	}

	/** Directory the score history lives in, relative to the process working directory. */
	public static function scoreDirectory():String
	{
		return SCORE_DIR;
	}

	/**
	 * Every score file currently on disk, as paths relative to scoreDirectory().
	 * Used by the backup exporter; the restore rewrites exactly this set.
	 */
	public static function listScoreFiles():Array<String>
	{
		#if sys
		var files:Array<String> = [];
		collectJsonFiles(SCORE_DIR, files, true);
		var out:Array<String> = [];
		for (file in files)
			out.push(file.substr(SCORE_DIR.length));
		return out;
		#else
		return [];
		#end
	}

	/** Recursively collects score JSON files, optionally including standalone replay files for backups. */
	private static function collectJsonFiles(dir:String, into:Array<String>, includeReplays:Bool = false):Void
	{
		#if sys
		if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return;
		var items:Array<String> = FileSystem.readDirectory(dir);
		for (item in items)
		{
			if (item == '.' || item == '..') continue;
			var path:String = dir + item;
			try
			{
				if (FileSystem.isDirectory(path))
					collectJsonFiles(path + '/', into);
				else if (item.endsWith('.json') || (includeReplays && item.endsWith('.rsd')))
					into.push(path);
			}
			catch (e:Dynamic) {}
		}
		#end
	}

		/**
	 * The old history player wrote .scores/replay_temp/replay_temp.rsd before every playback.
	 * Nothing reads or writes that directory now. Remove only app-generated .rsd/.tmp files
	 * from that exact directory (never user scores), then remove the directory if empty.
	 */
	private static function cleanupLegacyReplayTemp():Void
	{
		if (legacyReplayTempCleaned) return;
		legacyReplayTempCleaned = true;
		#if sys
		try
		{
			var dirs:Array<String> = [SCORE_DIR + "replay_temp/", SUtil.getStorageDirectory() + ".scores/replay_temp/"];
			var seen:Array<String> = [];
			for (dir in dirs)
			{
				if (dir == null || seen.indexOf(dir) >= 0) continue;
				seen.push(dir);
				if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) continue;
				for (item in FileSystem.readDirectory(dir))
				{
					if (!item.endsWith(".rsd") && !item.endsWith(".tmp")) continue;
					try FileSystem.deleteFile(dir + item) catch (e:Dynamic) {}
				}
				if (FileSystem.readDirectory(dir).length == 0) FileSystem.deleteDirectory(dir);
			}
		}
		catch (e:Dynamic) {}
		#end
	}

	/** Legacy records had no stable mod folder, so expose that uncertainty to the UI. */
	public static function hasUnknownFolder(entry:ScoreEntry):Bool
	{
		return entry != null && ScoreQueryRules.hasUnknownFolder(entry.folder);
	}

/**
	 * 把旧扁平目录 (./.scores/*.json) 的成绩/回放迁移到
	 * ./.scores/<歌曲>/<难度>/ 子目录, 迁移成功才删除旧文件。
	 */
	private static function migrateLegacyFiles():Void
	{
		if (legacyMigrated) return;
		legacyMigrated = true;

		#if sys
		if (!FileSystem.exists(SCORE_DIR)) return;
		var items:Array<String> = FileSystem.readDirectory(SCORE_DIR);
		for (item in items)
		{
			if (!item.endsWith('.json')) continue;
			var src:String = SCORE_DIR + item;
			try
			{
				var entry:ScoreEntry = readEntryFromJson(src);
				if (entry == null || entry.songName == null) continue;

				var storedDiffName:String = (entry.difficultyName != null && entry.difficultyName.trim().length > 0)
					? entry.difficultyName : difficultyNameFor(entry.difficulty);
				var dir:String = entryDir(entry.songName, storedDiffName);
				SUtil.mkDirs(dir);
				var dest:String = dir + item;
				if (FileSystem.exists(dest)) continue; // 目标已存在则跳过, 不覆盖
				if (entry.replayData != null)
				{
					var frames:Array<FrameSave> = Replay.dynamicToFrames(entry.replayData);
					if (frames.length > 0)
					{
						if (!writeReplayFile(entry, frames, dest)) continue;
						entry.replayData = null;
					}
				}
				writeEntryToJson(entry, dest);
				FileSystem.deleteFile(src); // 新文件写成功后才删旧文件
			}
			catch (e:Dynamic)
			{
				CoolUtil.traceMsg('trace.errScoreMigrate', 'Failed to migrate score file {}: {}', [src, e]);
			}
		}
		#end
	}

	public static function load():Void
	{
		entries = new Map();

		#if sys
		cleanupLegacyReplayTemp();
		if (!FileSystem.exists(SCORE_DIR))
		{
			FileSystem.createDirectory(SCORE_DIR);
		}
		else
		{
			migrateLegacyFiles();
			var files:Array<String> = [];
			collectJsonFiles(SCORE_DIR, files);
			for (file in files)
			{
				var filePath:String = file;
				try
				{
					var entry = readEntryFromJson(filePath);
					if (entry != null)
					{
						if (entry.replayData != null) migrateLegacyEntry(entry);
						var key = Highscore.formatSong(entry.songName, entry.difficulty);
						if (!entries.exists(key)) entries.set(key, []);
						entries.get(key).push(entry);
					}
				}
				catch (e:Dynamic)
				{
					CoolUtil.traceMsg('trace.errScoreRead', 'Error reading score file {}: {}', [filePath, e]);
				}
			}
		}
		#end

		for (key => list in entries)
		{
			list.sort((a, b) -> Reflect.compare(b.date, a.date));
		}
	}

	public static function addEntry(songName:String, difficulty:Int,
		rating:Float = -1, ratingFC:String = "", ratingName:String = "", score:haxe.Int64 = 0,
		marvelouses:haxe.Int64 = -1, sicks:haxe.Int64 = -1, goods:haxe.Int64 = -1, bads:haxe.Int64 = -1, shits:haxe.Int64 = -1,
		misses:haxe.Int64 = -1, maxCombo:haxe.Int64 = -1,
		replayFrames:Array<FrameSave> = null,
		details:Array<Dynamic> = null,
		?date:String,
		?songSpeed:Float = 1, ?playbackRate:Float = 1, ?songSpeedType:String = "multiplicative",
		?opponentMode:Bool = false):ScoreEntry
	{
		#if sys
		details = normalizeDetails(details);
		var key:String = Highscore.formatSong(songName, difficulty);

		var safeName = Paths.formatToSongPath(songName);
		var timestamp = Date.now().getTime();
		var random = Std.random(10000);

		// 统一文件名：歌曲_难度_时间戳_随机数.json
		var fileName = '${safeName}_${difficulty}_${timestamp}_${random}.json';
		// 按 歌曲/难度名 子目录存放 (模组自定义难度用名字归档, 避免数字索引错位)
		var diffName:String = difficultyNameFor(difficulty);
		var dir:String = entryDir(songName, diffName);
		SUtil.mkDirs(dir);
		var filePath = dir + fileName;

		var entry:ScoreEntry = {
			songName: songName,
			difficulty: difficulty,
			difficultyName: diffName,
			folder: Paths.currentModDirectory != null ? Paths.currentModDirectory : '',
			date: date != null ? date : Date.now().toString(),
			ratingPercent: rating,
			ratingFC: ratingFC,
			ratingName: ratingName,
			score: score,
			marvelouses: marvelouses,
			sicks: sicks,
			goods: goods,
			bads: bads,
			shits: shits,
			misses: misses,
			maxCombo: maxCombo,
			replayData: null,
			details: details,
			songSpeed: songSpeed,
			playbackRate: playbackRate,
			songSpeedType: songSpeedType,
			opponentMode: opponentMode,
			filePath: filePath
		};

		// Keep the replay in its own file; the score JSON stays small enough to build history quickly.
		if (replayFrames != null && replayFrames.length > 0)
		{
			if (!writeReplayFile(entry, replayFrames, filePath))
				CoolUtil.traceMsg('trace.errReplayWrite', 'Failed to save replay for score {}', [filePath]);
		}
		writeEntryToJson(entry, filePath);

		if (!entries.exists(key)) entries.set(key, []);
		var list:Array<ScoreEntry> = entries.get(key);
		list.unshift(entry);

		CoolUtil.traceMsg('trace.addedEntry', 'Added entry for {} [{}] -> {}', [songName, difficulty, filePath]);
		return entry;
		#else
		return null;
		#end
	}

	/**
	 * History for one song/difficulty. When `difficultyName` is supplied it is the stable
	 * key: the name directory is authoritative and entries are matched by their stored
	 * difficulty name, not by the index that happened to be used when they were saved.
	 * The old numeric directory is still merged (not only used when the name directory
	 * is empty), so scores from both layouts remain visible after repeated upgrades.
	 */
	public static function getHistory(songName:String, difficulty:Int, ?modFolder:String, ?difficultyName:String):Array<ScoreEntry>
	{
		var list:Array<ScoreEntry> = [];
		#if sys
		cleanupLegacyReplayTemp();
		migrateLegacyFiles();
		if (!FileSystem.exists(SCORE_DIR))
			FileSystem.createDirectory(SCORE_DIR);

		var wantedDiffName:String = (difficultyName != null && difficultyName.trim().length > 0)
			? difficultyName : difficultyNameFor(difficulty);
		var dir:String = entryDir(songName, wantedDiffName);
		var legacyDir:String = SCORE_DIR + Paths.formatToSongPath(songName) + '/' + difficulty + '/';
		var seen:Array<String> = [];

		function readDirectory(scanDir:String, fromNameDirectory:Bool):Void
		{
			if (!FileSystem.exists(scanDir) || !FileSystem.isDirectory(scanDir)) return;
			var files:Array<String> = FileSystem.readDirectory(scanDir);
			for (file in files)
			{
				if (!file.endsWith('.json')) continue;
				var filePath:String = scanDir + file;
				if (seen.indexOf(filePath) >= 0) continue;
				seen.push(filePath);
				try
				{
					var entry:ScoreEntry = readEntryFromJson(filePath);
					if (entry == null) continue;
					if (modFolder != null && !ScoreQueryRules.folderMatches(entry.folder, modFolder)) continue;
					if (!ScoreQueryRules.matchesEntryDifficulty(entry.difficultyName, entry.difficulty,
						wantedDiffName, difficulty, fromNameDirectory)) continue;
					if (entry.replayData != null) migrateLegacyEntry(entry);
					list.push(entry);
				}
				catch (e:Dynamic)
				{
					CoolUtil.traceMsg('trace.errScoreRead', 'Error reading score file {}{}: {}', [scanDir, file, e]);
				}
			}
		}

		readDirectory(dir, true);
		if (legacyDir != dir) readDirectory(legacyDir, false);
		list.sort((a, b) -> Reflect.compare(b.date, a.date));
		#end
		return list;
	}

	/**
	 * Deletes one score/replay file and evicts any copies from the optional in-memory cache.
	 *
	 * History is read from disk, while `entries` is only filled by Allscore.load()/addEntry().
	 * Deleting by an index into that cache could therefore do nothing in a fresh session, or
	 * remove a different file after entries were added during the session. The selected entry's
	 * real file path is the stable identity.
	 */
	public static function deleteEntryByFilePath(filePath:String):Bool
	{
		#if sys
		if (filePath == null || filePath.length == 0 || !FileSystem.exists(filePath))
			return false;
		try
		{
			FileSystem.deleteFile(filePath);
			CoolUtil.traceMsg('trace.deletedScore', 'Deleted score file: {}', [filePath]);
		}
		catch (e:Dynamic)
		{
			CoolUtil.traceMsg('trace.failDeleteScore', 'Failed to delete file: {}', [e]);
			return false;
		}
		// The standalone replay is part of the same history entry.
		var replayPath:String = replayPathForScore(filePath);
		if (replayPath != filePath && FileSystem.exists(replayPath))
		{
			try
			{
				FileSystem.deleteFile(replayPath);
			}
			catch (e:Dynamic)
			{
				CoolUtil.traceMsg('trace.failDeleteScore', 'Failed to delete replay file: {}', [e]);
			}
		}

		var emptyKeys:Array<String> = [];
		for (key in entries.keys())
		{
			var list:Array<ScoreEntry> = entries.get(key);
			if (list == null) continue;
			var i:Int = list.length - 1;
			while (i >= 0)
			{
				if (list[i] != null && list[i].filePath == filePath)
					list.splice(i, 1);
				i--;
			}
			if (list.length == 0) emptyKeys.push(key);
		}
		for (key in emptyKeys)
			entries.remove(key);
		return true;
		#else
		return false;
		#end
	}

	public static function deleteEntry(songName:String, difficulty:Int, index:Int, ?modFolder:String, ?difficultyName:String):Void
	{
		#if sys
		// Keep the old API working against the same sorted, disk-backed list the history UI uses.
		var list:Array<ScoreEntry> = getHistory(songName, difficulty, modFolder, difficultyName);
		if (index < 0 || index >= list.length) return;
		var entry:ScoreEntry = list[index];
		if (entry != null && entry.filePath != null)
			deleteEntryByFilePath(entry.filePath);
		#end
	}

	// ---- 简单 XOR 加密(非密码学安全,防随手查看) ----
	// 使用 Bytes 读写避免 null byte 截断问题
	private static inline var XOR_KEY:Int = 0x7A;

	private static function xorBytes(input:Bytes):Bytes
	{
		var out = Bytes.alloc(input.length);
		for (i in 0...input.length)
		{
			out.set(i, input.get(i) ^ ((XOR_KEY + i) & 0xFF));
		}
		return out;
	}

	private static function writeEntryToJson(entry:ScoreEntry, filePath:String):Void
	{
		#if sys
		if (!FileSystem.exists(SCORE_DIR))
			FileSystem.createDirectory(SCORE_DIR);

		var jsonObj:Dynamic = {
			songName: entry.songName,
			difficulty: entry.difficulty,
			difficultyName: entry.difficultyName,
			folder: entry.folder,
			date: entry.date,
			score: Int64Util.toSaveString(entry.score),
			ratingPercent: entry.ratingPercent,
			ratingName: entry.ratingName,
			ratingFC: entry.ratingFC,
			marvelouses: entry.marvelouses != null ? Int64Util.toSaveString(entry.marvelouses) : null,
			sicks: Int64Util.toSaveString(entry.sicks),
			goods: Int64Util.toSaveString(entry.goods),
			bads: Int64Util.toSaveString(entry.bads),
			shits: Int64Util.toSaveString(entry.shits),
			misses: Int64Util.toSaveString(entry.misses),
			maxCombo: Int64Util.toSaveString(entry.maxCombo),
			songSpeed: entry.songSpeed,
			playbackRate: entry.playbackRate,
			songSpeedType: entry.songSpeedType,
			opponentMode: entry.opponentMode == true,
			// Int64 must not reach haxe.Json: cpp.Int64 is a native class, JsonPrinter reflects
			// it as an object with no fields and throws "Null Object Reference". details still
			// carries the Int64 gameplay counters (score/hits/misses/maxCombo), so copy them as
			// numbers - the exact shape older score files already have (see Int64Util.jsonSafe).
			details: Int64Util.jsonSafeArray(entry.details),
			replayFile: entry.replayFile,
			// Legacy records keep their payload until the one-time split succeeds; split records omit it.
			replayData: (entry.replayFile == null || entry.replayFile.length == 0) ? entry.replayData : null
		};

		var json:String;
		try
		{
			json = Json.stringify(jsonObj, "\t");
		}
		catch (e:Dynamic)
		{
			// A value haxe.Json cannot reflect (cpp.Int64 and other native classes) used to
			// abort the whole end-of-song path before the file was written. Details are already
			// sanitised above, so this is the slow path for a future field: retry with a fully
			// sanitised copy instead of losing the run. If it still fails, the exception now
			// surfaces through the guarded update()/CRASH_HANDLER instead of hxcpp's MessageBox.
			TraceManager.error('trace.errScoreWrite', 'Score JSON failed, retrying sanitised: {}', [e]);
			json = Json.stringify(Int64Util.jsonSafe(jsonObj), "\t");
		}
		var srcBytes:Bytes = Bytes.ofString(json, UTF8);
		var encBytes:Bytes = xorBytes(srcBytes);
		File.saveBytes(filePath, encBytes);
		#end
	}

	/**
	 * 归一化成绩详情数组。
	 * osu! 尾判被注释掉后曾产生过 30 项的 details（少了索引 27 的占位），
	 * 导致 ratingOffset/guitarHeroSustains/marvelousWindow 整体前移一位，
	 * 回放还原时会把 marvelousWindow 误读成 “Sustains as One Note” 开启。
	 * 这里统一在索引 27 补 null 占位，恢复 27-30 的原始布局。
	 */
	private static function normalizeDetails(details:Array<Dynamic>):Array<Dynamic>
	{
		if (details != null && details.length == 30)
			details.insert(27, null);
		return details;
	}

	private static function readEntryFromJson(filePath:String):ScoreEntry
	{
		#if sys
		var encBytes:Bytes = File.getBytes(filePath);
		var content:String = null;

		// 先按 XOR 加密格式解; 失败再按明文 JSON 兜底 (兼容其他工具/旧版本导出的成绩文件)
		try
		{
			var decBytes:Bytes = xorBytes(encBytes);
			content = decBytes.getString(0, decBytes.length, UTF8);
		}
		catch (e:Dynamic) { content = null; }

		var data:Dynamic = null;
		if (content != null)
		{
			if (content.length > 0 && content.charCodeAt(0) == 0xFEFF) content = content.substr(1);
			try { data = Json.parse(content); } catch (e:Dynamic) { data = null; }
		}
		if (data == null)
		{
			// 明文兜底 (去 BOM)
			try
			{
				content = encBytes.getString(0, encBytes.length, UTF8);
				if (content != null && content.length > 0 && content.charCodeAt(0) == 0xFEFF) content = content.substr(1);
				data = Json.parse(content);
			}
			catch (e:Dynamic) { data = null; }
		}
		if (data == null) return null;

		// 字段容错: 类型/缺失一律兜底, 单个坏文件不阻塞整个成绩列表
		var difficulty:Int = 1; // Normal
		if (data.difficulty != null)
		{
			var d:Float = Std.parseFloat(Std.string(data.difficulty));
			if (!Math.isNaN(d)) difficulty = Std.int(d);
		}
		var ratingPercent:Float = 0;
		if (data.ratingPercent != null)
		{
			ratingPercent = Std.parseFloat(Std.string(data.ratingPercent));
			if (Math.isNaN(ratingPercent)) ratingPercent = 0;
		}
		var songSpeed:Float = 1;
		if (data.songSpeed != null)
		{
			songSpeed = Std.parseFloat(Std.string(data.songSpeed));
			if (Math.isNaN(songSpeed) || songSpeed <= 0) songSpeed = 1;
		}
		var playbackRate:Float = 1;
		if (data.playbackRate != null)
		{
			playbackRate = Std.parseFloat(Std.string(data.playbackRate));
			if (Math.isNaN(playbackRate) || playbackRate <= 0) playbackRate = 1;
		}

		var details:Array<Dynamic> = null;
		if (Std.isOfType(data.details, Array))
			details = cast data.details;
		details = normalizeDetails(details);

		var replayFile:String = data.replayFile != null ? Std.string(data.replayFile) : null;

		var entry:ScoreEntry = {
			songName: data.songName != null ? Std.string(data.songName) : null,
			difficulty: difficulty,
			difficultyName: data.difficultyName != null ? Std.string(data.difficultyName) : null,
			folder: data.folder != null ? Std.string(data.folder) : null,
			date: data.date != null ? Std.string(data.date) : '',
			ratingPercent: ratingPercent,
			ratingFC: data.ratingFC != null ? Std.string(data.ratingFC) : '',
			ratingName: data.ratingName != null ? Std.string(data.ratingName) : '',
			score: Int64Util.fromJson(data.score),
			marvelouses: data.marvelouses != null ? Int64Util.fromJson(data.marvelouses) : null,
			sicks: Int64Util.fromJson(data.sicks),
			goods: Int64Util.fromJson(data.goods),
			bads: Int64Util.fromJson(data.bads),
			shits: Int64Util.fromJson(data.shits),
			misses: Int64Util.fromJson(data.misses),
			maxCombo: Int64Util.fromJson(data.maxCombo),
			replayData: data.replayData,
			replayFile: replayFile,
			replayPath: (replayFile != null && replayFile.length > 0) ? dirOfPath(filePath) + replayFile : null,
			details: details,
			songSpeed: songSpeed,
			playbackRate: playbackRate,
			songSpeedType: data.songSpeedType != null ? Std.string(data.songSpeedType) : 'multiplicative',
			opponentMode: (data.opponentMode == true || Std.string(data.opponentMode).toLowerCase() == 'true'),
			filePath: filePath
		};
		// 没有歌名无法路由/展示, 直接跳过该文件 (不阻塞列表)
		if (entry.songName == null || entry.songName.length == 0) return null;

		return entry;
		#else
		return null;
		#end
	}

	/**
	 * Cheap availability check for list rows: existence + size only. It deliberately does
	 * not parse every replay while building a history list; getReplayStatus() is the full
	 * check used for the selected row and before playback.
	 */
	public static function hasReplayData(entry:ScoreEntry):Bool
	{
		if (entry == null) return false;
		if (entry.replayFile != null && entry.replayFile.length > 0)
		{
			#if sys
			var path:String = getReplayPath(entry);
			if (path == null || !FileSystem.exists(path) || FileSystem.isDirectory(path)) return false;
			try
			{
				// Any non-empty file counts as present; full health (including the playback
				// size limit) is checked for the selected row by getReplayStatus().
				return FileSystem.stat(path).size > 0;
			}
			catch (e:Dynamic) return false;
			#else
			return true;
			#end
		}
		if (entry.replayData == null) return false;
		if (Std.isOfType(entry.replayData, Array))
			return ((cast entry.replayData:Array<Dynamic>).length > 0);
		return (Type.typeof(entry.replayData) == TObject);
	}

	/** Full replay health used by details and before playback; reason codes are stable. */
	public static function getReplayStatus(entry:ScoreEntry):ReplayAvailability
	{
		if (entry == null) return {ok: false, reason: 'missing'};
		if (entry.replayFile != null && entry.replayFile.length > 0)
		{
			#if sys
			var path:String = getReplayPath(entry);
			if (path != null && FileSystem.exists(path) && !FileSystem.isDirectory(path))
			{
				var validation:ReplayValidation = ReplayIntegrity.validateFile(path);
				if (validation.ok) return {ok: true, reason: ''};
				if (entry.replayData == null) return {ok: false, reason: validation.reason};
			}
			else if (entry.replayData == null)
			{
				return {ok: false, reason: 'missing'};
			}
			#else
			return {ok: true, reason: ''};
			#end
		}
		if (entry.replayData == null) return {ok: false, reason: 'missing'};
		var frames:Array<FrameSave> = Replay.dynamicToFrames(entry.replayData);
		if (frames.length == 0) return {ok: false, reason: 'invalid_frame'};
		if (frames.length > ReplayIntegrity.MAX_FRAMES) return {ok: false, reason: 'too_many_frames'};
		return {ok: true, reason: ''};
	}

	/** A copy for pause/results display: no replay payload and no per-note graph arrays. */
	public static function lightEntryForPlayback(entry:ScoreEntry):ScoreEntry
	{
		if (entry == null) return null;
		var copy:ScoreEntry = cast Reflect.copy(entry);
		copy.replayData = null;
		if (copy.details != null)
		{
			copy.details = copy.details.copy();
			if (copy.details.length > 9) copy.details[9] = null;
			if (copy.details.length > 10) copy.details[10] = null;
		}
		return copy;
	}
}

typedef ReplayAvailability = {
	var ok:Bool;
	/** "" when ok; otherwise missing / io_error / too_large / invalid_* / bad_checksum / ... */
	var reason:String;
};

/** 统一 ScoreEntry typedef，移除废弃字段，新增 filePath */
typedef ScoreEntry = {
	var songName:String;
	var difficulty:Int;
	@:optional var difficultyName:String;
	@:optional var folder:String;
	var date:String;
	var score:haxe.Int64;
	var ratingPercent:Float;
	var ratingName:String;
	var ratingFC:String;
	@:optional var marvelouses:haxe.Int64;
	var sicks:haxe.Int64;
	var goods:haxe.Int64;
	var bads:haxe.Int64;
	var shits:haxe.Int64;
	var misses:haxe.Int64;
	var maxCombo:haxe.Int64;
	@:optional var replayData:Array<Dynamic>;
	/** Standalone replay file name stored next to the score JSON. */
	@:optional var replayFile:String;
	/** Runtime-resolved replay path; not persisted. */
	@:optional var replayPath:String;
	/** Local player was on the dad side for this run (online rooms can assign either side). */
	@:optional var opponentMode:Bool;
	@:optional var details:Array<Dynamic>;
	var songSpeed:Float;
	var playbackRate:Float;
	var songSpeedType:String;
	@:optional var filePath:String;
}
