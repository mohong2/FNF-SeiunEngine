package online.network;

import Allscore;
import ReplayIntegrity;
import OnlineReplayFormat;
import haxe.Json;
import haxe.crypto.Md5;
import Song;
import states.PlayState;
#if sys
import sys.FileSystem;
import sys.io.File;
#end

/**
 * Submits a finished online run using the engine replay. The .rsd file is the same one the
 * local history plays; only a small metadata envelope is added around it. The legacy v4
 * input-array upload is intentionally not supported.
 */
class EngineReplayUpload {
	public static function submit(entry:Allscore.ScoreEntry, points:Float, opponentMode:Bool):Void {
		#if sys
		if (entry == null || !FunkinNetwork.loggedIn) return;
		var keys:Int = PlayState.mania + 1;
		if (!OnlineReplayFormat.isRankedKeyCount(keys)) return;

		// Capture values that belong to this run before the state can be replaced. All I/O
		// (replay validation, hashing, chart read, upload) stays off the results-screen thread.
		var song:String = entry.songName;
		var difficulty:String = entry.difficultyName != null ? entry.difficultyName : Allscore.getDifficultyName(entry.difficulty);
		var folder:String = entry.folder != null ? entry.folder : Paths.currentModDirectory;
		var rawSong:String = states.PlayState.RAW_SONG;
		var savedPoints:Float = points;
		var uploadedOpponentMode:Bool = opponentMode;
		// The path was set by the local save that just succeeded. Do not revalidate through
		// ReplayIntegrity's shared cache on a worker thread; the server validates the uploaded
		// bytes again with the same checks anyway.
		var replayPath:String = Allscore.getReplayPath(entry);
		if (replayPath == null) return;
		Thread.run(() -> {
			try {
				if (!FileSystem.exists(replayPath)) return;
				if (FileSystem.stat(replayPath).size > ReplayIntegrity.MAX_PLAYBACK_BYTES) {
					trace("Online replay upload skipped: replay exceeds the server/playback limit");
					return;
				}
				var replayText:String = File.getContent(replayPath);
				if (replayText == null || replayText.length == 0) return;

				var chartHash:String = "";
				try {
					chartHash = (rawSong != null && rawSong.length > 0)
						? Md5.encode(rawSong)
						: Song.hashRawSong(Paths.formatToSongPath(song), folder);
				} catch (e:Dynamic) {}

				var modURL:String = "";
				try {
					var resolved = online.mods.OnlineMods.getModURL(folder);
					if (resolved != null) modURL = resolved;
				} catch (e:Dynamic) {}

				var payload:Dynamic = {
					format: OnlineReplayFormat.FORMAT,
					version: OnlineReplayFormat.VERSION,
					song: song,
					difficulty: difficulty,
					folder: folder,
					keys: keys,
					points: savedPoints,
					chart_hash: chartHash,
					mod_url: modURL,
					opponent_mode: uploadedOpponentMode,
					category: "",
					replay: replayText
				};
				var body:String = JsonSafe.stringify(payload);
				var response = FunkinNetwork.requestAPI({
					path: "/api/score/submit",
					headers: ["content-type" => "application/json"],
					body: body,
					post: true
				}, false);
				try if (response != null) response.getString() catch (e:Dynamic) {}
			} catch (e:Dynamic) {
				trace("Online replay upload failed: " + Std.string(e));
			}
		});
		#end
	}
}
