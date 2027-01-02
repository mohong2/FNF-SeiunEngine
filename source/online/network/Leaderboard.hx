package online.network;

import Song.SwagSong;
import haxe.Json;
import haxe.Http;
import OnlineReplayFormat;

@:unreflective
class Leaderboard {
	public static var categories:Array<String> = [
		null,
		'week'
	];
	public static var categoryTitles:Array<String> = [
		'All Time',
		'Weekly'
	];

	public static function fetchLeaderboard(page:Int = 0, category:Null<String>, keys:Null<Int>, songID:String, callback:Array<TopScore>->Void) {
		Thread.run(() -> {
			var response = FunkinNetwork.requestAPI("/api/top/song?song=" + StringTools.urlEncode(songID) + "&strum=" + (ClientPrefs.getGameplaySetting('opponentplay') ? 1 : 2) + "&page=" + page + (category != null ? '&category=' + category : '') + (keys != null ? '&keys=' + keys : ''), false);

			if (response == null || response.isFailed()) {
				callback(null);
				return;
			}

			Waiter.put(() -> {
				callback(cast Json.parse(response.getString()));
			});
		});
	}

	public static function fetchPlayerLeaderboard(page:Int = 0, category:Null<String>, sort:Null<String>, callback:Array<Dynamic>->Void) {
		Thread.run(() -> {
			var response = FunkinNetwork.requestAPI("/api/top/players?page=" + page + (category != null ? '&category=' + category : '') + (sort != null ? '&sort=${sort}' : ''));

			if (response == null || response.isFailed()) {
				callback(null);
				return;
			}

			Waiter.put(() -> {
				callback(Json.parse(response.getString()));
			});
		});
	}

	/** Fetches the raw engine .rsd text for a server score, or null for missing/legacy rows. */
	public static function fetchReplay(scoreID:String):String {
		var response = FunkinNetwork.requestAPI("/api/score/replay?id=" + StringTools.urlEncode(scoreID));

		if (response == null || response.isFailed())
			return null;

		try {
			var data:Dynamic = Json.parse(response.getString());
			if (data == null || Std.string(Reflect.field(data, "format")) != OnlineReplayFormat.FORMAT)
				return null;
			var replay:Dynamic = Reflect.field(data, "replay");
			return replay != null ? Std.string(replay) : null;
		} catch (e:Dynamic) {
			return null;
		}
	}

	public static function reportScore(scoreID:String, desc:String) {
		var response = FunkinNetwork.requestAPI({
			path: "/api/score/report",
			headers: ["content-type" => "application/json"],
			// JsonSafe: a report reason may contain an emoji, which haxe.Json.stringify mangles on cpp.
			body: JsonSafe.stringify({content: 'Score #${scoreID}\nReason: ' + desc}),
			post: true
		});

		if (response == null || response.isFailed())
			return null;

		return response.getString();
	}

	public static function submitSong(data:NetSong) {
		var response = FunkinNetwork.requestAPI({
			path: "/api/admin/song/submit",
			headers: ["content-type" => "application/json"],
			body: JsonSafe.stringify(data),
			post: true
		});

		if (response == null || response.isFailed())
			return null;

		return response.getString();
	}
}

typedef NetSong = {
	var id:String;
	var name:String;
	var keys:Int;
	var length:Float;
	var notes:Array<Array<Dynamic>>; // [[time, noteData, sustainLength]]
	var noteTypes:Array<NetNoteType>;
	var speed:Float;
	var bpm:Float;
}

typedef NetNoteType = {
	var name:String;
	var ignoreNote:Bool;
	var blockHit:Bool;
	var hitCausesMiss:Bool;
	var lowPriority:Bool;
	var ratingDisabled:Bool;
};

typedef TopScore = {
	var score:Float;
	var accuracy:Float;
	var points:Float;
	var player:String;
	var submitted:String;
	var id:String;
	var misses:Float;
	var modURL:String;
	var sicks:Float;
	var goods:Float;
	var bads:Float;
	var shits:Float;
	var playbackRate:Float;
}
