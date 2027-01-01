package;

#if MODS_ALLOWED
import sys.io.File;
import sys.FileSystem;
#else
import openfl.utils.Assets;
#end
import haxe.Json;
import haxe.format.JsonParser;
import Song;

using StringTools;
import mohong.TraceManager;

typedef StageFile = {
	var directory:String;
	var defaultZoom:Float;
	var isPixelStage:Bool;
	@:optional var stageUI:Null<String>;

	var boyfriend:Array<Dynamic>;
	var girlfriend:Array<Dynamic>;
	var opponent:Array<Dynamic>;
	var hide_girlfriend:Bool;

	var camera_boyfriend:Array<Float>;
	var camera_opponent:Array<Float>;
	var camera_girlfriend:Array<Float>;
	var camera_speed:Null<Float>;
}

class StageData {
	public static var forceNextDirectory:String = null;
	/**
	 * 未在谱面里写 stage 时按歌曲名推断默认场景（与 PlayState.create 的回退一致）。
	 * week6 的 Senpai/Roses/Thorns 谱面都不带 stage 字段，编辑器进入时必须先补全，
	 * 否则场景下拉为空、isPixelStage 也不会切到像素 Note。
	 */
	public static function defaultStageForSong(song:String):String
	{
		var songName:String = Paths.formatToSongPath(song == null ? '' : song);
		switch (songName)
		{
			case 'spookeez' | 'south' | 'monster': return 'spooky';
			case 'pico' | 'blammed' | 'philly' | 'philly-nice': return 'philly';
			case 'milf' | 'satin-panties' | 'high': return 'limo';
			case 'cocoa' | 'eggnog': return 'mall';
			case 'winter-horrorland': return 'mallEvil';
			case 'senpai' | 'roses': return 'school';
			case 'thorns': return 'schoolEvil';
			case 'ugh' | 'guns' | 'stress': return 'tank';
			default: return 'stage';
		}
	}
	public static function loadDirectory(SONG:SwagSong) {
		var stage:String = '';
		if(SONG.stage != null) {
			stage = SONG.stage;
		} else if(SONG.song != null) {
			switch (SONG.song.toLowerCase().replace(' ', '-'))
			{
				case 'spookeez' | 'south' | 'monster':
					stage = 'spooky';
				case 'pico' | 'blammed' | 'philly' | 'philly-nice':
					stage = 'philly';
				case 'milf' | 'satin-panties' | 'high':
					stage = 'limo';
				case 'cocoa' | 'eggnog':
					stage = 'mall';
				case 'winter-horrorland':
					stage = 'mallEvil';
				case 'senpai' | 'roses':
					stage = 'school';
				case 'thorns':
					stage = 'schoolEvil';
				case 'ugh' | 'guns' | 'stress':
					stage = 'tank';
				default:
					stage = 'stage';
			}
		} else {
			stage = 'stage';
		}

		var stageFile:StageFile = getStageFile(stage);
		if(stageFile == null) { //preventing crashes
			forceNextDirectory = '';
		} else {
			forceNextDirectory = stageFile.directory;
		}
	}

	public static function getStageFile(stage:String):StageFile {
		var rawJson:String = null;
		try{
			var path:String = Paths.getPreloadPath('stages/' + stage + '.json');

		#if MODS_ALLOWED
		var modPath:String = Paths.modFolders('stages/' + stage + '.json');
		if(FileSystem.exists(modPath)) {
			rawJson = File.getContent(modPath);
		} else if(FileSystem.exists(path)) {
			rawJson = File.getContent(path);
		}
		#else
		if(Assets.exists(path)) {
			rawJson = Assets.getText(path);
		}
		#end
		else
		{
			return null;
		}
		// Psych 1.0.4 用 tjson 解析 stage JSON（容忍尾随逗号与注释）。
		return cast backend.JsonUtil.parseTolerant(rawJson);
	}catch(e){
		TraceManager.error('trace.error', 'Exception: {}', [e]);
		return null;
	}
}
}
