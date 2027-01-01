package script.lua;

import backend.ModConfig;
import backend.MusicBeatState;
import backend.CompatEngine;
import Achievements;
import backend.Difficulty;
import haxe.Constraints.Function;
import script.hscript.HScript;
import script.ScriptErrorGuard;
import substates.PauseSubState;
import states.FreeplayState;
import states.StoryMenuState;
import substates.GameOverSubstate;
import states.MainMenuState;
import states.ModState;
import substates.ModSubState;
import openfl.display.BitmapData;
import backend.MusicBeatSubstate;
import animateatlas.AtlasFrameMaker;
import flixel.addons.effects.FlxTrail;
import flixel.input.keyboard.FlxKey;
import flixel.system.FlxSound;
import flixel.FlxBasic;
import flixel.FlxObject;
import openfl.Lib;
import openfl.display.BlendMode;
import openfl.filters.BitmapFilter;
import openfl.utils.Assets;
import flixel.util.FlxSave;
import flixel.util.FlxTimer;
import flixel.tweens.FlxTween;
import flixel.tweens.FlxTween.FlxTweenType;
import flixel.tweens.FlxEase.EaseFunction;
import flixel.addons.transition.FlxTransitionableState;
import flixel.system.FlxAssets.FlxShader;
import WiggleEffect.WiggleEffectType;
import haxe.io.Path;

#if flxanimate
import flxanimate.FlxAnimate;
#end
 
#if (!flash && sys)
import flixel.addons.display.FlxRuntimeShader;
#end

#if sys
import sys.FileSystem;
import sys.io.File;
#end

import Type.ValueType;
import Controls;
import DialogueBoxPsych;

#if HSCRIPT_ALLOWED
import hscript.Parser;
import hscript.Interp;
import hscript.Expr;
#end

#if cpp
import Discord;
#end

using StringTools;
import mohong.TraceManager;

@:allow(HScript)
class FunkinLua {
	var classPathMap:Map<String, String> = [
		"backend.ClientPrefs" => "ClientPrefs",
		"GameOverSubstate" => "substates.GameOverSubstate",
		"GameplayChangersSubstate" => "substates.GameplayChangersSubstate",
		"PauseSubState" => "substates.PauseSubState",
		"ResetScoreSubState" => "substates.ResetScoreSubState",
		"ScoreHistorySubstate" => "substates.ScoreHistorySubstate",
		"PlayState" => "states.PlayState"
	];
	var replaceMap:Map<String, String> = [
	];

	var extraMap:Map<String, Array<{target: String, val: Dynamic}>> = [
	"timeBar.visible" => [{target: "timeBarBG.visible", val: null}]
	];

	public static var luaversion:String = "0.64.1";
	public var callbacks:Map<String, Dynamic> = new Map<String, Dynamic>();
	public static var Function_Stop:Dynamic = "##PSYCHLUA_FUNCTIONSTOP";
	public static var Function_Continue:Dynamic = "##PSYCHLUA_FUNCTIONCONTINUE";
	public static var Function_StopLua:Dynamic = "##PSYCHLUA_FUNCTIONSTOPLUA";
	public static var Function_StopHScript:Dynamic = "##PSYCHLUA_FUNCTIONSTOPHSCRIPT";
    public static var Function_StopAll:Dynamic = "##PSYCHLUA_FUNCTIONSTOPALL";
	static final instanceStr:Dynamic = "##PSYCHLUA_STRINGTOOBJ";

	/**
	 * 属性路径分段缓存。
	 *
	 * 模组脚本每帧都会用同一批字符串调用 getProperty/setProperty（例如 Maxwell 的
	 * zCameraFix.lua 每帧 3 台相机 × 约 30 次）。以前每次调用都 variable.split('.')，
	 * 每个分段再 split('[')，一帧就是几百个短命数组和字符串 —— hxcpp GC 的压力
	 * 直接表现为内存起伏和帧数抖动。分段结果只取决于路径字符串，缓存后同样的
	 * 路径只切一次；返回值是共享只读的，调用方绝对不要修改它。
	 */
	static var pathSplitCache:Map<String, Array<String>> = new Map();
	static var pathSplitCacheCount:Int = 0;
	static final PATH_SPLIT_CACHE_LIMIT:Int = 2048;

	/**
	 * 与 variable.split('.') 等价；相同路径复用同一数组（只读）。
	 * inline + mapGet: 命中时只剩一次 ::__string_hash_get（原来还要一次 Map.get 的 Haxe 调用/栈帧）；
	 * 缓存未命中才走 split / set / 清表。
	 */
	public static inline function splitPropertyPath(variable:String):Array<String>
	{
		if (variable == null) return null;
		var cached:Array<String> = mapGet(pathSplitCache, variable);
		if (cached != null) return cached;
		var split:Array<String> = variable.split('.');
		if (pathSplitCacheCount >= PATH_SPLIT_CACHE_LIMIT)
		{
			pathSplitCache.clear();
			pathSplitCacheCount = 0;
		}
		pathSplitCache.set(variable, split);
		pathSplitCacheCount++;
		return split;
	}

	/**
	 * 脚本类名解析缓存。classVar 先经 classPathMap 别名展开，再由调用方传入这里。
	 * Haxe 的类一旦注册就不会卸载，所以按类名缓存结果不会过期。
	 */
	static var classResolveCache:Map<String, Dynamic> = new Map();

	static inline function resolveScriptClass(classVar:String):Dynamic
	{
		if (classVar == null) return null;
		// mapGet 内联的是同一个 StringMap.get（::__string_hash_get），省掉每次 getPropertyFromClass
		// / setPropertyFromClass / callMethodFromClass 的一次 Haxe 调用+栈帧。只缓存非 null 结果。
		var cached:Dynamic = mapGet(classResolveCache, classVar);
		if (cached != null) return cached;
		var resolved:Dynamic = Type.resolveClass(classVar);
		if (resolved != null) classResolveCache.set(classVar, resolved);
		return resolved;
	}

	// ------------------------------------------------------------------
	// 热路径小工具：把 Haxe 标准库包装层内联掉，语义与对应标准函数逐条相同。
	//   mapGet/mapExists  : StringMap.get/exists 的 Haxe 调用 + HX_STACKFRAME 换成它们内部
	//                       直接调用的同一个 hxcpp C 函数 __string_hash_get / __string_hash_exists
	//                       (std/cpp/_std/haxe/ds/StringMap.hx 的实现就是这两行)。未命中返回
	//                       null / false，与 Map 一致。
	//   reflectGet/Set    : cpp/_std/Reflect.hx 的 getProperty/setProperty 原样展开
	//                       (o->__Field(field, ::hx::paccAlways) / __SetField(...))，省掉 Reflect
	//                       的 Haxe 调用/栈帧；null 行为不变（get 返回 null，set 是 no-op）。
	//   isOfTypeFast      : Std.isOfType 在 cpp 上就是 __instanceof(v, t)；null 返回 false。
	//   isScriptInt       : Type.typeof(v) == TInt 在 cpp 上就是 v.__GetType() == 0xFF。
	//   isGroupMap        : 原先 switch(Type.typeof(v)) 的四个 Map 类判定；见 getGroupStuff。
	// 非 cpp 平台一律回落到原标准函数/原写法，保证多平台语义不变。先用局部变量接住参数，
	// 避免 __cpp__ 宏里对同一表达式求值两次。
	// ------------------------------------------------------------------
	#if cpp
	static inline function mapGet<V>(t:Map<String, V>, key:String):Null<V>
	{
		return untyped __cpp__("::__string_hash_get(({0})->h, {1})", t, key);
	}
	static inline function mapExists<V>(t:Map<String, V>, key:String):Bool
	{
		return untyped __cpp__("::__string_hash_exists(({0})->h, {1})", t, key);
	}
	static inline function reflectGet(o:Dynamic, field:String):Dynamic
	{
		if (o == null) return null;
		var __o:Dynamic = o;
		return untyped __cpp__("(({0}).mPtr->__Field({1}, ::hx::paccAlways))", __o, field);
	}
	static inline function reflectSet(o:Dynamic, field:String, value:Dynamic):Void
	{
		if (o == null) return;
		var __o:Dynamic = o;
		untyped __cpp__("({0}).mPtr->__SetField({1}, {2}, ::hx::paccAlways)", __o, field, value);
	}
	static inline function isOfTypeFast(v:Dynamic, t:Dynamic):Bool
	{
		return v != null && untyped __global__.__instanceof(v, t);
	}
	static inline function isScriptInt(v:Dynamic):Bool
	{
		if (v == null) return false;
		var __v:Dynamic = v;
		return untyped __cpp__("(({0}).mPtr->__GetType() == 0xFF)", __v);
	}
	/**
	 * getGroupStuff 原实现用 switch(Type.typeof(v)) 匹配 StringMap/ObjectMap/IntMap/EnumValueMap：
	 * 每次调用都是一次 Type.typeof Haxe 调用，而且对普通类实例（如 scale 的 FlxPoint、animation）
	 * Type.typeof 会 new 一个 ValueType.TClass 枚举。四个 Map 都是普通 Haxe 类，__GetType() 为
	 * vtClass(8)；其余标签（String/Array/Int64/abstract/object/...）的 Type.typeof 不可能是这四个
	 * TClass 分支。所以先看 vt 值，再直接比较 __GetClass() 与四个 Map 类（与 switch 的 TClass(...)
	 * 模式是同一个类指针相等比较，不匹配子类，语义完全一致）。
	 */
	static inline function isGroupMap(v:Dynamic):Bool
	{
		if (v == null) return false;
		var __v:Dynamic = v;
		var vt:Int = untyped __cpp__("(({0}).mPtr ? ({0}).mPtr->__GetType() : 0)", __v);
		if (vt != 8) return false; // vtClass
		var cls:Dynamic = untyped __cpp__("::Dynamic(({0}).mPtr->__GetClass())", __v);
		return cls == haxe.ds.StringMap || cls == haxe.ds.ObjectMap || cls == haxe.ds.IntMap || cls == haxe.ds.EnumValueMap;
	}
	#else
	static inline function mapGet<V>(t:Map<String, V>, key:String):Null<V>
		return t.get(key);
	static inline function mapExists<V>(t:Map<String, V>, key:String):Bool
		return t.exists(key);
	static inline function reflectGet(o:Dynamic, field:String):Dynamic
		return Reflect.getProperty(o, field);
	static inline function reflectSet(o:Dynamic, field:String, value:Dynamic):Void
		Reflect.setProperty(o, field, value);
	static inline function isOfTypeFast(v:Dynamic, t:Dynamic):Bool
		return Std.isOfType(v, t);
	static inline function isScriptInt(v:Dynamic):Bool
		return Type.typeof(v) == ValueType.TInt;
	static inline function isGroupMap(v:Dynamic):Bool
	{
		return switch (Type.typeof(v))
		{
			case TClass(haxe.ds.StringMap) | TClass(haxe.ds.ObjectMap) | TClass(haxe.ds.IntMap) | TClass(haxe.ds.EnumValueMap): true;
			default: false;
		};
	}
	#end

	#if LUA_ALLOWED
	/**
	 * Convert.toLua 的等价内联版：只把 null/bool/int/float/string 这五种基本类型直接 push
	 * （与 Convert.toLua 的 Type.typeof 分支一一对应：TNull/TBool/TInt/TFloat/TClass(String)），
	 * 其余类型（Array/StringMap/ObjectMap/TObject/枚举/函数/类实例/Int64/未知类型及其
	 * enableUnsupportedTraces 行为）原样交给 Convert.toLua。用于 callInner 给脚本回调传参
	 * （每个回调 1~2 个参数；Convert.toLua 的 Haxe 调用 + Type.typeof 内联掉）。
	 */
	static inline function pushLuaArg(l:State, val:Dynamic):Void {
		#if cpp
		if (val == null) { Lua.pushnil(l); return; }
		var __v:Dynamic = val;
		var vt:Int = untyped __cpp__("(({0}).mPtr ? ({0}).mPtr->__GetType() : 0)", __v);
		switch (vt) {
			case 0xFF: Lua.pushinteger(l, cast(__v, Int));
			case 1: Lua.pushnumber(l, cast(__v, Float));
			case 2: Lua.pushboolean(l, cast(__v, Bool));
			case 3: Lua.pushstring(l, cast(__v, String));
			default: Convert.toLua(l, __v);
		}
		#else
		Convert.toLua(l, val);
		#end
	}
	/**
	 * Convert.fromLua 的等价内联版：nil/bool/number/string 直接读（与 Convert.fromLua 的
	 * 相同分支），table/function/不支持的类型的转换与 trace 行为原样交给 Convert.fromLua。
	 * 用于 callInner 读取脚本回调的返回值（栈顶 -1）。
	 */
	static inline function fromLuaFast(l:State, v:Int):Dynamic {
		switch (Lua.type(l, v)) {
			case Lua.LUA_TNIL: return null;
			case Lua.LUA_TBOOLEAN: return Lua.toboolean(l, v);
			case Lua.LUA_TNUMBER: return Lua.tonumber(l, v);
			case Lua.LUA_TSTRING: return Lua.tostring(l, v);
			default: return Convert.fromLua(l, v);
		}
	}
	#end

	//public var errorHandler:String->Void;
	#if LUA_ALLOWED
	public var lua:State = null;
	public var modFolder:String = null;
	#end
	public var camTarget:FlxCamera;
	public var scriptName:String = '';
	public var closed:Bool = false;

	/** 连续报错计数：脚本的每帧/每步回调（见 ScriptErrorGuard）连续报错达到上限时会被静默忽略。 */
	public var errorLoopCount:Int = 0;

	/**
	 * 当前正在执行回调的脚本实例。
	 *
	 * 为什么需要它: `Lua_helper.callbacks` 是 linc_luajit 里的一个 **静态** name→function 表,
	 * 每个 Lua state 都往同一张表里注册同名回调, 于是**最后创建的那个实例赢** ——
	 * `Lua_helper.add_callback(lua, "close", ...)` 里闭包捕获的 `this` 并不一定是
	 * 调用 `close()` 的那个脚本。
	 *
	 * Psych 1.0.4 的 `addLocalCallback` 把实例函数存在自己的 `callbacks` 表里、只往全局表
	 * 塞 null, 所以没有这个问题; 本引擎为了兼容旧的 linc_luajit 行为往全局表塞了真实闭包,
	 * 这才暴露出来。实测后果: 一个脚本里调用 `close()` 会把**最后加载的那个脚本**关掉 ——
	 * 例如 SonicTheFunkChinese 的 `scripts/MetalJet.lua` 在 onCreatePost 里 `close()`,
	 * 结果关掉了最后加载的 `data/menu/menu.lua`, 自定义菜单因此永远不构建。
	 *
	 * 这里记录"谁在跑", 让 `close()` 这类**实例作用域**的回调作用于正确的脚本。
	 * English: the script whose callback is currently executing, so instance-scoped
	 * callbacks (close / getModSetting) act on the caller instead of on whichever
	 * instance happened to register last in linc_luajit's static callback map.
	 */
	public static var executing:FunkinLua = null;

	#if HSCRIPT_ALLOWED
	public static var hscript:HScript = null;
	#end

	/**
	 * require 支持：本实例注册的解析回调名 / chunk 表名。
	 * English: require support — unique resolver callback name & chunk table name
	 * for this instance (cleaned up on stop() to avoid leaking the global callback map).
	 */
	var __requireResolveName:String = null;
	var __requireChunksName:String = null;
	static var __requireUid:Int = 0;
	static var __requireChunkRef:Int = 0;

	/** import 支持：本实例注册的解析回调名（stop 时清理）。 English: import support — unique resolver callback name (cleaned up on stop()). */
	var __importResolveName:String = null;
	static var __importUid:Int = 0;

	/**
	 * 从多个文件夹收集所有 .lua 文件并加载，filesPushed 用于跨批次去重。
	 */
	public static function collectFromFolders(folders:Array<String>, filesPushed:Array<String>):Array<FunkinLua>
	{
		var result:Array<FunkinLua> = [];
		#if LUA_ALLOWED
		for (folder in folders)
		{
			if (!FileSystem.exists(folder)) continue;
			for (file in FileSystem.readDirectory(folder))
			{
				if (!file.endsWith('.lua') || filesPushed.contains(file)) continue;
				try {
					result.push(new FunkinLua(folder + file));
					filesPushed.push(file);
				} catch (e:Dynamic) {
					TraceManager.error('trace.funkinLua.collectFailed', 'Failed: {} - {}', [file, e]);
				}
			}
		}
		#end
		return result;
	}

	/**
	 * 加载指定路径列表中的单个 .lua 文件。
	 */
	public static function collectStandalone(paths:Array<String>, filesPushed:Array<String>):Array<FunkinLua>
	{
		var result:Array<FunkinLua> = [];
		#if LUA_ALLOWED
		for (path in paths)
		{
			if (!FileSystem.exists(path) || filesPushed.contains(path)) continue;
			try {
				result.push(new FunkinLua(path));
				filesPushed.push(path);
			} catch (e:Dynamic) {
				TraceManager.error('trace.funkinLua.collectFailed', 'Failed: {} - {}', [path, e]);
			}
		}
		#end
		return result;
	}

	public function new(script:String) {
		#if LUA_ALLOWED
		lua = LuaL.newstate();
		LuaL.openlibs(lua);
		Lua.init_callbacks(lua);

		//trace('Lua version: ' + Lua.version());
		//trace("LuaJIT version: " + Lua.versionJIT());

		//LuaL.dostring(lua, CLENSE);

		// In compatibility mode, suppress unsupported type traces (old behavior)
		Convert.enableUnsupportedTraces = CompatEngine.compatMode();

		initHaxeModule();
		scriptName = script;
	
		CoolUtil.traceMsg('trace.luaLoaded', 'Lua file loaded successfully: {}', [script]);

		var myFolder:Array<String> = this.scriptName.split('/');
		#if MODS_ALLOWED
		if(myFolder[0] + '/' == Paths.mods() && (Paths.currentModDirectory == myFolder[1] || Paths.getGlobalMods().contains(myFolder[1]))) //is inside mods folder
			this.modFolder = myFolder[1];
		// Absolute script paths (the normal case, and the only one that also works for mods
		// loaded from an extra mod root): recover the mod *key* from the root-relative path.
		// keyForPath returns e.g. "Foo [2]" when two roots both have a "Foo", so a script
		// always carries the identity of the copy it was loaded from.
		var folderKey:String = backend.ModRoots.keyForPath(this.scriptName);
		if (folderKey.length > 0 && !backend.ModRoots.isMarker(folderKey))
		{
			if (Paths.currentModDirectory == folderKey || Paths.getGlobalMods().contains(folderKey)
				|| Paths.getModDirectories().contains(folderKey))
				this.modFolder = folderKey;
		}
		#end

		// Lua shit
        set('Function_StopHScript', Function_StopHScript);
        set('Function_StopAll', Function_StopAll);
        set('Function_StopLua', Function_StopLua);
        set('Function_Stop', Function_Stop);
        set('Function_Continue', Function_Continue);

		set('luaDebugMode', false);
		set('luaDeprecatedWarnings', true);
		set('inChartEditor', false);

		set('luaVersion', luaversion);
		set('hscriptVersion', HScript.hscriptVersion);

		set('language', ClientPrefs.data.language);

		// Lua require() 支持：把脚本目录 / 模组 lua 目录接入模块搜索链
		setupRequireSupport();
		// Lua import() 支持：加载并立即执行目标 Lua 文件（include 语义）
		setupImportSupport();

		// PlayState-specific variables (only set when PlayState is active)
		if (PlayState.instance != null && PlayState.SONG != null)
		{
			// Song/Week shit
			set('curBpm', Conductor.bpm);
			set('bpm', PlayState.SONG.bpm);
			set('scrollSpeed', PlayState.SONG.speed);
			set('crochet', Conductor.crochet);
			set('stepCrochet', Conductor.stepCrochet);
			set('songLength', FlxG.sound.music.length);
			set('songName', PlayState.SONG.song);
			set('songPath', Paths.formatToSongPath(PlayState.SONG.song));
			set('startedCountdown', false);
			set('curStage', PlayState.SONG.stage);
			set('compatibility_mode', CompatEngine.compatMode());
			set('compatEngine', CompatEngine.current());
			set('isStoryMode', PlayState.isStoryMode);
			set('difficulty', PlayState.storyDifficulty);

			var difficultyName:String = CoolUtil.difficulties[PlayState.storyDifficulty];
			set('difficultyName', difficultyName);
			set('difficultyPath', Paths.formatToSongPath(difficultyName));
			set('weekRaw', PlayState.storyWeek);
			set('week', WeekData.weeksList[PlayState.storyWeek]);
			set('seenCutscene', PlayState.seenCutscene);

			// PlayState gameplay variables
			set('score', 0);
			set('misses', 0);
			set('hits', 0);
			set('rating', 0);
			set('ratingName', '');
			set('ratingFC', '');
			set('inGameOver', false);
			set('mustHitSection', false);
			set('altAnim', false);
			set('gfSection', false);

			set('healthGainMult', PlayState.instance.healthGain);
			set('healthLossMult', PlayState.instance.healthLoss);
			set('playbackRate', PlayState.instance.playbackRate);
			set('instakillOnMiss', PlayState.instance.instakillOnMiss);
			set('botPlay', PlayState.instance.cpuControlled);
			set('practice', PlayState.instance.practiceMode);

			// Default character positions woooo
			set('defaultBoyfriendX', PlayState.instance.BF_X);
			set('defaultBoyfriendY', PlayState.instance.BF_Y);
			set('defaultOpponentX', PlayState.instance.DAD_X);
			set('defaultOpponentY', PlayState.instance.DAD_Y);
			set('defaultGirlfriendX', PlayState.instance.GF_X);
			set('defaultGirlfriendY', PlayState.instance.GF_Y);

			// Character shit
			set('boyfriendName', PlayState.SONG.player1);
			set('dadName', PlayState.SONG.player2);
			set('gfName', PlayState.SONG.gfVersion);

			set('hasVocals', PlayState.SONG.needsVoices);
			set('curSection', 0);
			set('combo', 0);

			// 0.7.3+/1.0.4 新增的全局变量（兼容旧模组）
			// Globals added in 0.7.3+/1.0.4 (kept for mod compatibility)
			set('deaths', PlayState.deathCounter);
			set('totalPlayed', PlayState.instance.totalPlayed);
			set('totalNotesHit', PlayState.instance.totalNotesHit);
			set('controls', PlayState.instance.controls);
			set('loadedSongName', Song.loadedSongName);
			set('loadedSongPath', Paths.formatToSongPath(Song.loadedSongName));
			set('chartPath', Song.chartPath);
			set('difficultyNameTranslation', Difficulty.getString(true));
		}

		// Camera poo
		set('cameraX', 0);
		set('cameraY', 0);

		// Screen stuff
		set('screenWidth', FlxG.width);
		set('screenHeight', FlxG.height);

		// PlayState cringe ass nae nae bullcrap (common)
		set('curBeat', 0);
		set('curStep', 0);
		set('curDecBeat', 0);
		set('curDecStep', 0);

		set('version', CompatEngine.current());

		// Some settings, no jokes
		set('downscroll', ClientPrefs.data.downScroll);
		set('middlescroll', ClientPrefs.data.middleScroll);
		set('framerate', ClientPrefs.data.framerate);
		set('ghostTapping', ClientPrefs.data.ghostTapping);
		set('hideHud', ClientPrefs.data.hideHud);
		set('timeBarType', ClientPrefs.data.timeBarType);
		set('scoreZoom', ClientPrefs.data.scoreZoom);
		set('cameraZoomOnBeat', ClientPrefs.data.camZooms);
		set('flashingLights', ClientPrefs.data.flashing);
		set('noteOffset', ClientPrefs.data.noteOffset);
		set('healthBarAlpha', ClientPrefs.data.healthBarAlpha);
		set('noResetButton', ClientPrefs.data.noReset);
		set('lowQuality', ClientPrefs.data.lowQuality);
		set('shadersEnabled', ClientPrefs.data.shaders);
		set('scriptName', scriptName);
		set('currentModDirectory', Paths.currentModDirectory);
		set('modFolder', modFolder);

		set('guitarHeroSustains', ClientPrefs.data.guitarHeroSustains);
		set('noteSkin', ClientPrefs.data.noteSkin);
		set('splashSkin', ClientPrefs.data.splashSkin);
		set('splashAlpha', ClientPrefs.data.splashAlpha);
		set('noteSkinPostfix', Note.getNoteSkinPostfix());
		set('splashSkinPostfix', NoteSplash.getSplashSkinPostfix());

		set('luattf', ClientPrefs.data.luattf);
		for (i in 0...4) {
			set('defaultPlayerStrumX' + i, 0);
			set('defaultPlayerStrumY' + i, 0);
			set('defaultOpponentStrumX' + i, 0);
			set('defaultOpponentStrumY' + i, 0);
		}

		#if windows
		set('buildTarget', 'windows');
		#elseif linux
		set('buildTarget', 'linux');
		#elseif mac
		set('buildTarget', 'mac');
		#elseif html5
		set('buildTarget', 'browser');
		#elseif android
		set('buildTarget', 'android');
		#else
		set('buildTarget', 'unknown');
		#end

		// ── 自定义 substate（CustomSubstate，脚本通过 onCustomSubstate* 事件控制内容）
		// ── Custom substate: content is driven by the onCustomSubstate* script events
		Lua_helper.add_callback(lua, "openCustomSubstate", function(name:String, pauseGame:Bool = false) {
			if (PlayState.instance == null) {
				luaTrace("openCustomSubstate: only available during gameplay!", false, false, FlxColor.RED);
				return false;
			}
			if(pauseGame)
			{
				PlayState.instance.persistentUpdate = false;
				PlayState.instance.persistentDraw = true;
				PlayState.instance.paused = true;
				if(FlxG.sound.music != null) {
					FlxG.sound.music.pause();
					if (PlayState.instance.vocals != null) PlayState.instance.vocals.pause();
				}
			}
			PlayState.instance.openSubState(new CustomSubstate(name));
			return true;
		});

		Lua_helper.add_callback(lua, "closeCustomSubstate", function() {
			if(CustomSubstate.instance != null)
			{
				var target:Dynamic = (PlayState.instance != null) ? PlayState.instance : FlxG.state;
				if (target != null) target.closeSubState();
				CustomSubstate.instance = null;
				return true;
			}
			return false;
		});

		// 把已创建的 Lua 对象（makeLuaSprite 等）插入 CustomSubstate
		// Insert an already-created Lua object (e.g. makeLuaSprite) into the CustomSubstate
		Lua_helper.add_callback(lua, "insertToCustomSubstate", function(tag:String, ?pos:Int = -1) {
			if(CustomSubstate.instance == null || PlayState.instance == null)
				return false;
			var tagObject:Dynamic = PlayState.instance.getLuaObject(tag, true);
			if(tagObject != null && Std.isOfType(tagObject, FlxObject))
			{
				if(pos < 0) CustomSubstate.instance.add(cast tagObject);
				else CustomSubstate.instance.insert(pos, cast tagObject);
				return true;
			}
			return false;
		});

		// ── 自定义完整 state（ModState，从 data/states/<name> 加载 Lua/hscript）
		// ── Custom full state (ModState): loads Lua/hscript from data/states/<name>
		Lua_helper.add_callback(lua, "switchToModState", function(stateName:String, ?data:Dynamic = null) {
			if (stateName == null || stateName.length == 0) return false;
			MusicBeatState.switchState(new ModState(stateName, data));
			return true;
		});

		// ── 自定义 substate（ModSubState，从 data/states/<name> 加载 Lua/hscript）
		// ── Custom substate (ModSubState): loads Lua/hscript from data/states/<name>
		Lua_helper.add_callback(lua, "openModSubState", function(stateName:String, ?data:Dynamic = null) {
			if (stateName == null || stateName.length == 0) return false;
			if (FlxG.state == null) return false;
			FlxG.state.openSubState(new ModSubState(stateName, data));
			return true;
		});

		Lua_helper.add_callback(lua, "closeModSubState", function() {
			if (FlxG.state == null || FlxG.state.subState == null) return false;
			if (Std.isOfType(FlxG.state.subState, ModSubState)) {
				FlxG.state.closeSubState();
				return true;
			}
			return false;
		});

		// ── state 信息 / 导航工具 ── State info & navigation helpers
		Lua_helper.add_callback(lua, "getStateName", function():String {
			if (FlxG.state == null) return '';
			var cls:String = Type.getClassName(Type.getClass(FlxG.state));
			return (cls == null) ? '' : cls.substr(cls.lastIndexOf('.') + 1);
		});

		Lua_helper.add_callback(lua, "getSubStateName", function():String {
			if (FlxG.state == null || FlxG.state.subState == null) return '';
			var cls:String = Type.getClassName(Type.getClass(FlxG.state.subState));
			return (cls == null) ? '' : cls.substr(cls.lastIndexOf('.') + 1);
		});

		Lua_helper.add_callback(lua, "switchToState", function(stateName:String) {
			if (stateName == null || stateName.length == 0) return false;
			var cls:Class<Dynamic> = Type.resolveClass('states.' + stateName);
			if (cls == null) cls = Type.resolveClass(stateName);
			if (cls == null) return false;
			try {
				var st:Dynamic = Type.createInstance(cls, []);
				if (st == null) return false;
				MusicBeatState.switchState(cast st);
				return true;
			} catch (e:Dynamic) {
				luaTrace("switchToState: failed to create '" + stateName + "': " + e, false, false, FlxColor.RED);
				return false;
			}
		});

		// shader shit
		Lua_helper.add_callback(lua, "initLuaShader", function(name:String, glslVersion:Int = 120) {
			if(!ClientPrefs.data.shaders) return false;

			#if (!flash && MODS_ALLOWED && sys)
			return initLuaShader(name, glslVersion);
			#else
			luaTrace("initLuaShader: Platform unsupported for Runtime Shaders!", false, false, FlxColor.RED);
			#end
			return false;
		});
		
		Lua_helper.add_callback(lua, "setSpriteShader", function(obj:String, shader:String) {
			if(!ClientPrefs.data.shaders) return false;

			#if (!flash && MODS_ALLOWED && sys)
			if((PlayState.instance != null && !PlayState.instance.runtimeShaders.exists(shader)) && !initLuaShader(shader))
			{
				luaTrace('setSpriteShader: Shader $shader is missing!', false, false, FlxColor.RED);
				return false;
			}

			// 目标必须是精灵。以前这里是 Dynamic -> FlxSprite 的免检赋值：脚本写
			// setSpriteShader('camGame', ...) 时 getObjectDirectly 会返回 PlayState.camGame
			// (一个 PsychCamera)，而后续的 `leObj.shader = ...` 按 FlxSprite 的字段偏移
			// 直接写进相机对象 —— hxcpp 下就是内存被污染，轻则相机不画（黑屏）重则崩溃。
			// resolveSpriteByTag() 做同一套解析，但会类型检查。
			var leObj:FlxSprite = resolveSpriteByTag(obj);

			if(leObj != null) {
				var arr:Array<String> = (PlayState.instance != null) ? PlayState.instance.runtimeShaders.get(shader) : null;
				if(arr == null || arr[0] == null) {
					luaTrace('setSpriteShader: shader "$shader" has no source (initLuaShader failed?)', false, false, FlxColor.RED);
					return false;
				}
				ensureSpriteFrame(leObj);
				leObj.shader = new FlxRuntimeShader(arr[0], arr[1]);
				return true;
			}
			luaTrace('setSpriteShader: "$obj" is not a sprite (a camera/state cannot take a sprite shader)', false, false, FlxColor.RED);
			#else
			luaTrace("setSpriteShader: Platform unsupported for Runtime Shaders!", false, false, FlxColor.RED);
			#end
			return false;
		});
		// Wiggle effect (source/WiggleEffect.hx): the engine has shipped the shader since 0.6.3 but
		// had no way in from Lua, so a stage script asking for a wiggling background died on
		// "attempt to call global 'addWiggleEffect' (a nil value)" -- and every line after that one
		// in the same onCreate (the sprites and the background shader) never ran.
		// Signature and behaviour are the PE fork H-Slice's: speed, frequency, amplitude, then the
		// effect type by name ('FLAG' default), the effect registered in PlayState.wiggleMap so its
		// uTime advances once per frame.
		Lua_helper.add_callback(lua, "addWiggleEffect", function(tag:String, ?spd:Float = 2.25, ?freq:Float = 5, ?amp:Float = 0.1, ?type:String = 'FLAG') {
			var shit:FlxSprite = resolveSpriteByTag(tag);
			if(shit == null) {
				luaTrace('addWiggleEffect: no sprite named "$tag"', false, false, FlxColor.RED);
				return false;
			}
			var neoWiggle:WiggleEffect = new WiggleEffect();
			neoWiggle.effectType = wiggleTypeFromName(type);
			neoWiggle.waveSpeed = spd;
			neoWiggle.waveFrequency = freq;
			neoWiggle.waveAmplitude = amp;
			shit.shader = neoWiggle.shader;
			if(PlayState.instance != null) PlayState.instance.wiggleMap.set(tag, neoWiggle);
			return true;
		});
		Lua_helper.add_callback(lua, "removeWiggleEffect", function(tag:String) {
			if(PlayState.instance == null) return false;
			var shit:FlxSprite = resolveSpriteByTag(tag);
			if(shit != null) shit.shader = null;
			return PlayState.instance.wiggleMap.remove(tag);
		});
		Lua_helper.add_callback(lua, "removeSpriteShader", function(obj:String) {
			var killMe:Array<String> = splitPropertyPath(obj);
			var leObj:FlxSprite = getObjectDirectly(killMe[0]);
			if(killMe.length > 1) {
				leObj = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
			}

			if(leObj != null) {
				leObj.shader = null;
				return true;
			}
			return false;
		});


		Lua_helper.add_callback(lua, "getShaderBool", function(obj:String, prop:String) {
			#if (!flash && MODS_ALLOWED && sys)
			var shader:FlxRuntimeShader = getShader(obj);
			if (shader == null)
			{
				Lua.pushnil(lua);
				return null;
			}
			return shader.getBool(prop);
			#else
			luaTrace("getShaderBool: Platform unsupported for Runtime Shaders!", false, false, FlxColor.RED);
			Lua.pushnil(lua);
			return null;
			#end
		});
		Lua_helper.add_callback(lua, "getShaderBoolArray", function(obj:String, prop:String) {
			#if (!flash && MODS_ALLOWED && sys)
			var shader:FlxRuntimeShader = getShader(obj);
			if (shader == null)
			{
				Lua.pushnil(lua);
				return null;
			}
			return shader.getBoolArray(prop);
			#else
			luaTrace("getShaderBoolArray: Platform unsupported for Runtime Shaders!", false, false, FlxColor.RED);
			Lua.pushnil(lua);
			return null;
			#end
		});
		Lua_helper.add_callback(lua, "getShaderInt", function(obj:String, prop:String) {
			#if (!flash && MODS_ALLOWED && sys)
			var shader:FlxRuntimeShader = getShader(obj);
			if (shader == null)
			{
				Lua.pushnil(lua);
				return null;
			}
			return shader.getInt(prop);
			#else
			luaTrace("getShaderInt: Platform unsupported for Runtime Shaders!", false, false, FlxColor.RED);
			Lua.pushnil(lua);
			return null;
			#end
		});
		Lua_helper.add_callback(lua, "getShaderIntArray", function(obj:String, prop:String) {
			#if (!flash && MODS_ALLOWED && sys)
			var shader:FlxRuntimeShader = getShader(obj);
			if (shader == null)
			{
				Lua.pushnil(lua);
				return null;
			}
			return shader.getIntArray(prop);
			#else
			luaTrace("getShaderIntArray: Platform unsupported for Runtime Shaders!", false, false, FlxColor.RED);
			Lua.pushnil(lua);
			return null;
			#end
		});
		Lua_helper.add_callback(lua, "getShaderFloat", function(obj:String, prop:String) {
			#if (!flash && MODS_ALLOWED && sys)
			var shader:FlxRuntimeShader = getShader(obj);
			if (shader == null)
			{
				Lua.pushnil(lua);
				return null;
			}
			return shader.getFloat(prop);
			#else
			luaTrace("getShaderFloat: Platform unsupported for Runtime Shaders!", false, false, FlxColor.RED);
			Lua.pushnil(lua);
			return null;
			#end
		});
		Lua_helper.add_callback(lua, "getShaderFloatArray", function(obj:String, prop:String) {
			#if (!flash && MODS_ALLOWED && sys)
			var shader:FlxRuntimeShader = getShader(obj);
			if (shader == null)
			{
				Lua.pushnil(lua);
				return null;
			}
			return shader.getFloatArray(prop);
			#else
			luaTrace("getShaderFloatArray: Platform unsupported for Runtime Shaders!", false, false, FlxColor.RED);
			Lua.pushnil(lua);
			return null;
			#end
		});


		Lua_helper.add_callback(lua, "setShaderBool", function(obj:String, prop:String, value:Bool) {
			#if (!flash && MODS_ALLOWED && sys)
			var shader:FlxRuntimeShader = getShader(obj);
			if(shader == null) return;

			shader.setBool(prop, value);
			#else
			luaTrace("setShaderBool: Platform unsupported for Runtime Shaders!", false, false, FlxColor.RED);
			#end
		});
		Lua_helper.add_callback(lua, "setShaderBoolArray", function(obj:String, prop:String, values:Dynamic) {
			#if (!flash && MODS_ALLOWED && sys)
			var shader:FlxRuntimeShader = getShader(obj);
			if(shader == null) return;

			shader.setBoolArray(prop, values);
			#else
			luaTrace("setShaderBoolArray: Platform unsupported for Runtime Shaders!", false, false, FlxColor.RED);
			#end
		});
		Lua_helper.add_callback(lua, "setShaderInt", function(obj:String, prop:String, value:Int) {
			#if (!flash && MODS_ALLOWED && sys)
			var shader:FlxRuntimeShader = getShader(obj);
			if(shader == null) return;

			shader.setInt(prop, value);
			#else
			luaTrace("setShaderInt: Platform unsupported for Runtime Shaders!", false, false, FlxColor.RED);
			#end
		});
		Lua_helper.add_callback(lua, "setShaderIntArray", function(obj:String, prop:String, values:Dynamic) {
			#if (!flash && MODS_ALLOWED && sys)
			var shader:FlxRuntimeShader = getShader(obj);
			if(shader == null) return;

			shader.setIntArray(prop, values);
			#else
			luaTrace("setShaderIntArray: Platform unsupported for Runtime Shaders!", false, false, FlxColor.RED);
			#end
		});
		Lua_helper.add_callback(lua, "setShaderFloat", function(obj:String, prop:String, value:Float) {
			#if (!flash && MODS_ALLOWED && sys)
			var shader:FlxRuntimeShader = getShader(obj);
			if(shader == null) return;

			shader.setFloat(prop, value);
			#else
			luaTrace("setShaderFloat: Platform unsupported for Runtime Shaders!", false, false, FlxColor.RED);
			#end
		});
		Lua_helper.add_callback(lua, "setShaderFloatArray", function(obj:String, prop:String, values:Dynamic) {
			#if (!flash && MODS_ALLOWED && sys)
			var shader:FlxRuntimeShader = getShader(obj);
			if(shader == null) return;

			shader.setFloatArray(prop, values);
			#else
			luaTrace("setShaderFloatArray: Platform unsupported for Runtime Shaders!", false, false, FlxColor.RED);
			#end
		});
		
		Lua_helper.add_callback(lua, "setShaderSampler2D", function(obj:String, prop:String, bitmapdataPath:String) {
			#if (!flash && MODS_ALLOWED && sys)
			var shader:FlxRuntimeShader = getShader(obj);
			if(shader == null) return;

			// trace('bitmapdatapath: $bitmapdataPath');
			var value = Paths.image(bitmapdataPath);
			if(value != null && value.bitmap != null)
			{
				// trace('Found bitmapdata. Width: ${value.bitmap.width} Height: ${value.bitmap.height}');
				shader.setSampler2D(prop, value.bitmap);
			}
			#else
			luaTrace("setShaderSampler2D: Platform unsupported for Runtime Shaders!", false, false, FlxColor.RED);
			#end
		});


		//
		Lua_helper.add_callback(lua, "getRunningScripts", function(){
			var luaArr = getStateLuaArray();
			if (luaArr == null) return [];
			var runningScripts:Array<String> = [];
			for (idx in 0...luaArr.length)
				runningScripts.push(luaArr[idx].scriptName);
			return runningScripts;
		});

		// ============ 多k API ============
		Lua_helper.add_callback(lua, "getMania", function():Int {
			if (PlayState.instance == null) return -1;
			return PlayState.mania + 1;
		});

		Lua_helper.add_callback(lua, "setNoteTexture", function(noteIndex:Int, texture:String):Bool {
			if (PlayState.instance == null || texture == null) return false;
			var notes:FlxTypedGroup<Note> = PlayState.instance.notes;
			if (noteIndex < 0 || noteIndex >= notes.length) return false;
			var note:Note = notes.members[noteIndex];
			if (note == null || !note.exists || note.noteData < 0) return false;
			// 自定义纹理不应用多k 调色 (默认/空纹理恢复轨道色)
			note.applyLaneColorShader = (texture.length < 1 || texture == 'NOTE_assets');
			note.texture = texture;
			note.reloadNote('', texture);
			if (note.applyLaneColorShader) note.applyLaneColor();
			return true;
		});

		Lua_helper.add_callback(lua, "setNoteCharAnim", function(noteIndex:Int, anim:String):Bool {
			if (PlayState.instance == null) return false;
			var notes:FlxTypedGroup<Note> = PlayState.instance.notes;
			if (noteIndex < 0 || noteIndex >= notes.length) return false;
			var note:Note = notes.members[noteIndex];
			if (note == null || !note.exists) return false;
			note.customCharAnim = (anim == null || anim.length < 1) ? null : anim;
			return true;
		});

		Lua_helper.add_callback(lua, "setNoteColor", function(noteIndex:Int, hue:Float, sat:Float, brt:Float):Bool {
			if (PlayState.instance == null) return false;
			var notes:FlxTypedGroup<Note> = PlayState.instance.notes;
			if (noteIndex < 0 || noteIndex >= notes.length) return false;
			var note:Note = notes.members[noteIndex];
			if (note == null || !note.exists || note.colorSwap == null) return false;
			note.noteColorOverride = [hue / 360, sat / 100, brt / 100];
			note.applyLaneColor();
			return true;
		});

		Lua_helper.add_callback(lua, "setMania", function(k:Int, skipTween:Dynamic = false, ?animStyle:Dynamic = null):Bool {
			if (PlayState.instance == null || k < 1) return false;
			var skip:Bool = (skipTween == true);
			var style:String = (animStyle != null) ? Std.string(animStyle) : null;
			PlayState.instance.changeMania(k - 1, skip, style);
			return true;
		});

		// 兼容命名: changeMania 与 setMania 相同
		Lua_helper.add_callback(lua, "changeMania", function(k:Int, skipTween:Dynamic = false, ?animStyle:Dynamic = null):Bool {
			if (PlayState.instance == null || k < 1) return false;
			var skip:Bool = (skipTween == true);
			var style:String = (animStyle != null) ? Std.string(animStyle) : null;
			PlayState.instance.changeMania(k - 1, skip, style);
			return true;
		});
		// ============ 多k API 结束 ============

		Lua_helper.add_callback(lua, "callOnScripts", function(?funcName:String, ?args:Array<Dynamic>, ignoreStops=false, ignoreSelf=true, ?exclusions:Array<String>){
			if(funcName==null){
				#if (linc_luajit >= "0.0.6")
				LuaL.error(lua, "bad argument #1 to 'callOnScripts' (string expected, got nil)");
				#end
				return;
			}
			if(args==null)args = [];

			if(exclusions==null)exclusions=[];

			Lua.getglobal(lua, 'scriptName');
			var daScriptName = Lua.tostring(lua, -1);
			Lua.pop(lua, 1);
			if(ignoreSelf && !exclusions.contains(daScriptName))exclusions.push(daScriptName);
			callOnStateScripts(funcName, args, ignoreStops, exclusions);
		});

		Lua_helper.add_callback(lua, "callScript", function(?luaFile:String, ?funcName:String, ?args:Array<Dynamic>){
			if (PlayState.instance == null) return;
			if(luaFile==null){
				#if (linc_luajit >= "0.0.6")
				LuaL.error(lua, "bad argument #1 to 'callScript' (string expected, got nil)");
				#end
				return;
			}
			if(funcName==null){
				#if (linc_luajit >= "0.0.6")
				LuaL.error(lua, "bad argument #2 to 'callScript' (string expected, got nil)");
				#end
				return;
			}
			if(args==null){
				args = [];
			}
			var cervix = luaFile + ".lua";
			if(luaFile.endsWith(".lua"))cervix=luaFile;
			var doPush = false;
			#if MODS_ALLOWED
			if(FileSystem.exists(Paths.modFolders(cervix)))
			{
				cervix = Paths.modFolders(cervix);
				doPush = true;
			}
			else if(FileSystem.exists(cervix))
			{
				doPush = true;
			}
			else {
				cervix = Paths.getPreloadPath(cervix);
				if(FileSystem.exists(cervix)) {
					doPush = true;
				}
			}
			#else
			cervix = Paths.getPreloadPath(cervix);
			if(Assets.exists(cervix)) {
				doPush = true;
			}
			#end
			if(doPush)
			{
				for (luaInstance in PlayState.instance.luaArray)
				{
					if(luaInstance.scriptName == cervix)
					{
						luaInstance.call(funcName, args);

						return;
					}

				}
			}
			Lua.pushnil(lua);

		});

		Lua_helper.add_callback(lua, "getGlobalFromScript", function(?luaFile:String, ?global:String){ // returns the global from a script
			if(luaFile==null){
				#if (linc_luajit >= "0.0.6")
				LuaL.error(lua, "bad argument #1 to 'getGlobalFromScript' (string expected, got nil)");
				#end
				return;
			}
			if(global==null){
				#if (linc_luajit >= "0.0.6")
				LuaL.error(lua, "bad argument #2 to 'getGlobalFromScript' (string expected, got nil)");
				#end
				return;
			}
			var cervix = luaFile + ".lua";
			if(luaFile.endsWith(".lua"))cervix=luaFile;
			var doPush = false;
			#if MODS_ALLOWED
			if(FileSystem.exists(Paths.modFolders(cervix)))
			{
				cervix = Paths.modFolders(cervix);
				doPush = true;
			}
			else if(FileSystem.exists(cervix))
			{
				doPush = true;
			}
			else {
				cervix = Paths.getPreloadPath(cervix);
				if(FileSystem.exists(cervix)) {
					doPush = true;
				}
			}
			#else
			cervix = Paths.getPreloadPath(cervix);
			if(Assets.exists(cervix)) {
				doPush = true;
			}
			#end
			if(doPush)
			{
				for (luaInstance in PlayState.instance.luaArray)
				{
					if(luaInstance.scriptName == cervix)
					{
						Lua.getglobal(luaInstance.lua, global);
						if(Lua.isnumber(luaInstance.lua,-1)){
							Lua.pushnumber(lua, Lua.tonumber(luaInstance.lua, -1));
						}else if(Lua.isstring(luaInstance.lua,-1)){
							Lua.pushstring(lua, Lua.tostring(luaInstance.lua, -1));
						}else if(Lua.isboolean(luaInstance.lua,-1)){
							Lua.pushboolean(lua, Lua.toboolean(luaInstance.lua, -1));
						}else{
							Lua.pushnil(lua);
						}
						// TODO: table

						Lua.pop(luaInstance.lua,1); // remove the global

						return;
					}

				}
			}
			Lua.pushnil(lua);
		});
		Lua_helper.add_callback(lua, "setGlobalFromScript", function(luaFile:String, global:String, val:Dynamic){ // returns the global from a script
			var cervix = luaFile + ".lua";
			if(luaFile.endsWith(".lua"))cervix=luaFile;
			var doPush = false;
			#if MODS_ALLOWED
			if(FileSystem.exists(Paths.modFolders(cervix)))
			{
				cervix = Paths.modFolders(cervix);
				doPush = true;
			}
			else if(FileSystem.exists(cervix))
			{
				doPush = true;
			}
			else {
				cervix = Paths.getPreloadPath(cervix);
				if(FileSystem.exists(cervix)) {
					doPush = true;
				}
			}
			#else
			cervix = Paths.getPreloadPath(cervix);
			if(Assets.exists(cervix)) {
				doPush = true;
			}
			#end
			if(doPush)
			{
				for (luaInstance in PlayState.instance.luaArray)
				{
					if(luaInstance.scriptName == cervix)
					{
						luaInstance.set(global, val);
					}

				}
			}
			Lua.pushnil(lua);
		});
		/*Lua_helper.add_callback(lua, "getGlobals", function(luaFile:String){ // returns a copy of the specified file's globals
			var cervix = luaFile + ".lua";
			if(luaFile.endsWith(".lua"))cervix=luaFile;
			var doPush = false;
			#if MODS_ALLOWED
			if(FileSystem.exists(Paths.modFolders(cervix)))
			{
				cervix = Paths.modFolders(cervix);
				doPush = true;
			}
			else if(FileSystem.exists(cervix))
			{
				doPush = true;
			}
			else {
				cervix = Paths.getPreloadPath(cervix);
				if(FileSystem.exists(cervix)) {
					doPush = true;
				}
			}
			#else
			cervix = Paths.getPreloadPath(cervix);
			if(Assets.exists(cervix)) {
				doPush = true;
			}
			#end
			if(doPush)
			{
				for (luaInstance in PlayState.instance.luaArray)
				{
					if(luaInstance.scriptName == cervix)
					{
						Lua.newtable(lua);
						var tableIdx = Lua.gettop(lua);

						Lua.pushvalue(luaInstance.lua, Lua.LUA_GLOBALSINDEX);
						Lua.pushnil(luaInstance.lua);
						while(Lua.next(luaInstance.lua, -2) != 0) {
							// key = -2
							// value = -1

							var pop:Int = 0;

							// Manual conversion
							// first we convert the key
							if(Lua.isnumber(luaInstance.lua,-2)){
								Lua.pushnumber(lua, Lua.tonumber(luaInstance.lua, -2));
								pop++;
							}else if(Lua.isstring(luaInstance.lua,-2)){
								Lua.pushstring(lua, Lua.tostring(luaInstance.lua, -2));
								pop++;
							}else if(Lua.isboolean(luaInstance.lua,-2)){
								Lua.pushboolean(lua, Lua.toboolean(luaInstance.lua, -2));
								pop++;
							}
							// TODO: table


							// then the value
							if(Lua.isnumber(luaInstance.lua,-1)){
								Lua.pushnumber(lua, Lua.tonumber(luaInstance.lua, -1));
								pop++;
							}else if(Lua.isstring(luaInstance.lua,-1)){
								Lua.pushstring(lua, Lua.tostring(luaInstance.lua, -1));
								pop++;
							}else if(Lua.isboolean(luaInstance.lua,-1)){
								Lua.pushboolean(lua, Lua.toboolean(luaInstance.lua, -1));
								pop++;
							}
							// TODO: table

							if(pop==2)Lua.rawset(lua, tableIdx); // then set it
							Lua.pop(luaInstance.lua, 1); // for the loop
						}
						Lua.pop(luaInstance.lua,1); // end the loop entirely
						Lua.pushvalue(lua, tableIdx); // push the table onto the stack so it gets returned

						return;
					}

				}
			}
			Lua.pushnil(lua);
		});*/
		Lua_helper.add_callback(lua, "isRunning", function(luaFile:String){
			var cervix = luaFile + ".lua";
			if(luaFile.endsWith(".lua"))cervix=luaFile;
			var doPush = false;
			#if MODS_ALLOWED
			if(FileSystem.exists(Paths.modFolders(cervix)))
			{
				cervix = Paths.modFolders(cervix);
				doPush = true;
			}
			else if(FileSystem.exists(cervix))
			{
				doPush = true;
			}
			else {
				cervix = Paths.getPreloadPath(cervix);
				if(FileSystem.exists(cervix)) {
					doPush = true;
				}
			}
			#else
			cervix = Paths.getPreloadPath(cervix);
			if(Assets.exists(cervix)) {
				doPush = true;
			}
			#end

			if(doPush)
			{
				for (luaInstance in PlayState.instance.luaArray)
				{
					if(luaInstance.scriptName == cervix)
						return true;

				}
			}
			return false;
		});


		Lua_helper.add_callback(lua, "addLuaScript", function(luaFile:String, ?ignoreAlreadyRunning:Bool = false) { //would be dope asf.
			var cervix = luaFile + ".lua";
			if(luaFile.endsWith(".lua"))cervix=luaFile;
			var doPush = false;
			#if MODS_ALLOWED
			if(FileSystem.exists(Paths.modFolders(cervix)))
			{
				cervix = Paths.modFolders(cervix);
				doPush = true;
			}
			else if(FileSystem.exists(cervix))
			{
				doPush = true;
			}
			else {
				cervix = Paths.getPreloadPath(cervix);
				if(FileSystem.exists(cervix)) {
					doPush = true;
				}
			}
			#else
			cervix = Paths.getPreloadPath(cervix);
			if(Assets.exists(cervix)) {
				doPush = true;
			}
			#end

			if(doPush)
			{
				var luaArr = getStateLuaArray();
				if(luaArr != null)
				{
					if(!ignoreAlreadyRunning)
					{
						for (luaInstance in luaArr)
						{
							if(luaInstance.scriptName == cervix)
							{
								luaTrace('addLuaScript: The script "' + cervix + '" is already running!');
								return;
							}
						}
					}
					addLuaToState(new FunkinLua(cervix));
				}
				return;
			}
			luaTrace("addLuaScript: Script doesn't exist!", false, false, FlxColor.RED);
		});
		Lua_helper.add_callback(lua, "removeLuaScript", function(luaFile:String, ?ignoreAlreadyRunning:Bool = false) { //would be dope asf.
			var cervix = luaFile + ".lua";
			if(luaFile.endsWith(".lua"))cervix=luaFile;
			var doPush = false;
			#if MODS_ALLOWED
			if(FileSystem.exists(Paths.modFolders(cervix)))
			{
				cervix = Paths.modFolders(cervix);
				doPush = true;
			}
			else if(FileSystem.exists(cervix))
			{
				doPush = true;
			}
			else {
				cervix = Paths.getPreloadPath(cervix);
				if(FileSystem.exists(cervix)) {
					doPush = true;
				}
			}
			#else
			cervix = Paths.getPreloadPath(cervix);
			if(Assets.exists(cervix)) {
				doPush = true;
			}
			#end

			if(doPush)
			{
				var luaArr = getStateLuaArray();
				if(luaArr != null)
				{
					if(!ignoreAlreadyRunning)
					{
						for (luaInstance in luaArr)
						{
							if(luaInstance.scriptName == cervix)
							{
								luaArr.remove(luaInstance);
								return;
							}
						}
					}
				}
				return;
			}
			luaTrace("removeLuaScript: Script doesn't exist!", false, false, FlxColor.RED);
		});

		// 0.7.3+/1.0.4: addHScript / removeHScript
		Lua_helper.add_callback(lua, "addHScript", function(scriptFile:String, ?ignoreAlreadyRunning:Bool = false) {
			#if HSCRIPT_ALLOWED
			var scriptPath:String = scriptFile + ".hx";
			if(scriptFile.endsWith(".hx")) scriptPath = scriptFile;
			var doPush:Bool = false;
			#if MODS_ALLOWED
			if(FileSystem.exists(Paths.modFolders(scriptPath)))
			{
				scriptPath = Paths.modFolders(scriptPath);
				doPush = true;
			}
			else if(FileSystem.exists(scriptPath))
			{
				doPush = true;
			}
			else {
				scriptPath = Paths.getPreloadPath(scriptPath);
				if(FileSystem.exists(scriptPath)) doPush = true;
			}
			#else
			scriptPath = Paths.getPreloadPath(scriptPath);
			if(Assets.exists(scriptPath)) doPush = true;
			#end

			if(doPush && PlayState.instance != null)
			{
				if(!ignoreAlreadyRunning)
				{
					for (script in PlayState.instance.hscriptArray)
					{
						if(script != null && script.scriptName == scriptPath)
						{
							luaTrace('addHScript: The script "' + scriptPath + '" is already running!');
							return;
						}
					}
				}
				PlayState.instance.initHScript(scriptPath);
				return;
			}
			luaTrace("addHScript: Script doesn't exist!", false, false, FlxColor.RED);
			#else
			luaTrace("addHScript: HScript is not supported on this platform!", false, false, FlxColor.RED);
			#end
		});
		Lua_helper.add_callback(lua, "removeHScript", function(scriptFile:String) {
			#if HSCRIPT_ALLOWED
			var scriptPath:String = scriptFile + ".hx";
			if(scriptFile.endsWith(".hx")) scriptPath = scriptFile;
			var doPush:Bool = false;
			#if MODS_ALLOWED
			if(FileSystem.exists(Paths.modFolders(scriptPath)))
			{
				scriptPath = Paths.modFolders(scriptPath);
				doPush = true;
			}
			else if(FileSystem.exists(scriptPath))
			{
				doPush = true;
			}
			else {
				scriptPath = Paths.getPreloadPath(scriptPath);
				if(FileSystem.exists(scriptPath)) doPush = true;
			}
			#else
			scriptPath = Paths.getPreloadPath(scriptPath);
			if(Assets.exists(scriptPath)) doPush = true;
			#end

			if(doPush && PlayState.instance != null)
			{
				var foundAny:Bool = false;
				for (script in PlayState.instance.hscriptArray)
				{
					if(script != null && script.scriptName == scriptPath)
					{
						script.stop();
						foundAny = true;
					}
				}
				if(foundAny) return true;
			}

			luaTrace('removeHScript: Script ' + scriptFile + ' isn\'t running!', false, false, FlxColor.RED);
			return false;
			#else
			luaTrace("removeHScript: HScript is not supported on this platform!", false, false, FlxColor.RED);
			return false;
			#end
		});

		Lua_helper.add_callback(lua, "runHaxeCode", function(codeToRun:String) {
			var retVal:Dynamic = null;

			#if HSCRIPT_ALLOWED
			initHaxeModule();
			try {
				retVal = hscript.execute(codeToRun);
			}
			catch (e:Dynamic) {
				luaTrace(scriptName + ":" + lastCalledFunction + " - " + e, false, false, FlxColor.RED);
			}
			#else
			luaTrace("runHaxeCode: HScript isn't supported on this platform!", false, false, FlxColor.RED);
			#end

			// 返回值支持 Map/表（此前只有 Bool/Int/Float/String/Array）。
			// English: return values now also support Map/table (previously only Bool/Int/Float/String/Array).
			if(retVal != null && !isOfTypes(retVal, [Bool, Int, Float, String, Array]) && !isMap(retVal)) retVal = null;
			if(retVal == null) Lua.pushnil(lua);
			return retVal;
		});

		// 0.7.3+/1.0.4: runHaxeFunction — call a function defined by a previous runHaxeCode
		Lua_helper.add_callback(lua, "runHaxeFunction", function(funcToRun:String, ?funcArgs:Array<Dynamic> = null) {
			var retVal:Dynamic = null;

			#if HSCRIPT_ALLOWED
			initHaxeModule();
			try {
				retVal = hscript.call(funcToRun, funcArgs);
			}
			catch (e:Dynamic) {
				luaTrace(scriptName + ":" + lastCalledFunction + " - " + e, false, false, FlxColor.RED);
			}

			if(retVal != null && !isOfTypes(retVal, [Bool, Int, Float, String, Array]) && !isMap(retVal)) retVal = null;
			if(retVal == null) Lua.pushnil(lua);
			return retVal;
			#else
			luaTrace("runHaxeFunction: HScript isn't supported on this platform!", false, false, FlxColor.RED);
			Lua.pushnil(lua);
			return null;
			#end
		});

		// 写入共享 hscript 环境变量。English: write a variable into the shared hscript environment.
		Lua_helper.add_callback(lua, "setHaxeVar", function(varName:String, value:Dynamic) {
			#if HSCRIPT_ALLOWED
			initHaxeModule();
			try {
				hscript.set(varName, value);
			}
			catch (e:Dynamic) {
				luaTrace(scriptName + ":" + lastCalledFunction + " - " + e, false, false, FlxColor.RED);
			}
			#end
		});

		// 读取共享 hscript 环境变量。English: read a variable from the shared hscript environment.
		Lua_helper.add_callback(lua, "getHaxeVar", function(varName:String):Dynamic {
			#if HSCRIPT_ALLOWED
			initHaxeModule();
			try {
				return hscript.get(varName);
			}
			catch (e:Dynamic) {
				luaTrace(scriptName + ":" + lastCalledFunction + " - " + e, false, false, FlxColor.RED);
			}
			#end
			return null;
		});

		Lua_helper.add_callback(lua, "addHaxeLibrary", function(libName:String, ?libPackage:String = '') {
			#if HSCRIPT_ALLOWED
			initHaxeModule();
			try {
				var str:String = '';
				if(libPackage.length > 0)
					str = libPackage + '.';

				var resolvedClass:Dynamic = Type.resolveClass(str + libName);
				if(resolvedClass != null) {
					hscript.variables.set(libName, resolvedClass);
				}
			}
			catch (e:Dynamic) {
				luaTrace(scriptName + ":" + lastCalledFunction + " - " + e, false, false, FlxColor.RED);
			}
			#end
		});

		Lua_helper.add_callback(lua, "loadSong", function(?name:String = null, ?difficultyNum:Int = -1) {
			if(name == null || name.length < 1)
				name = PlayState.SONG.song;
			if (difficultyNum == -1)
				difficultyNum = PlayState.storyDifficulty;

			var poop = Highscore.formatSong(name, difficultyNum);
			PlayState.SONG = Song.loadFromJson(poop, name);
			PlayState.storyDifficulty = difficultyNum;
			PlayState.instance.persistentUpdate = false;
			LoadingState.loadAndSwitchState(new PlayState());

			FlxG.sound.music.pause();
			FlxG.sound.music.volume = 0;
			if(PlayState.instance.vocals != null)
			{
				PlayState.instance.vocals.pause();
				PlayState.instance.vocals.volume = 0;
			}
		});
		Lua_helper.add_callback(lua, "loadLanguage", function(?lang:String){
			Language.load(lang);
		});
		
		Lua_helper.add_callback(lua, "getLanguage", function(key:String, ?defaultText:String){
			if (defaultText != null)
			return Language.get(key, defaultText);
			else
			return Language.get(key);
		});

		// ---- Psych Engine 1.0.4 翻译 API ----
		// 1.0.4 的 `.lang` 文本词组 + 带 {1}/{2} 占位符的 getTranslationPhrase。
		Lua_helper.add_callback(lua, "getFileTranslation", function(key:String) {
			return Language.getFileTranslation(key);
		});

		Lua_helper.add_callback(lua, "getTranslationPhrase", function(key:String, ?defaultPhrase:String = null, ?values:Array<Dynamic> = null) {
			return Language.getTranslationPhrase(key, defaultPhrase, values);
		});
			

		Lua_helper.add_callback(lua, "loadGraphic", function(variable:String, image:String, ?gridX:Int = 0, ?gridY:Int = 0) {
			var killMe:Array<String> = splitPropertyPath(variable);
			var spr:FlxSprite = getObjectDirectly(killMe[0]);
			var animated = gridX != 0 || gridY != 0;

			if(killMe.length > 1) {
				spr = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
			}

			if(spr != null && image != null && image.length > 0)
			{
				spr.loadGraphic(Paths.image(image), animated, gridX, gridY);
			}
		});
		Lua_helper.add_callback(lua, "loadFrames", function(variable:String, image:String, ?spriteType:String = null) {
			if(spriteType == null || spriteType.length == 0) spriteType = CompatEngine.defaultSpriteType();
			var killMe:Array<String> = splitPropertyPath(variable);
			var spr:FlxSprite = getObjectDirectly(killMe[0]);
			if(killMe.length > 1) {
				spr = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
			}

			if(spr != null && image != null && image.length > 0)
			{
				loadFrames(spr, image, spriteType);
			}
		});

		// 1.0.4: loadMultipleFrames — 多图集拼接
		// 1.0.4-only: loadMultipleFrames — merge multiple sparrow atlases into one
		Lua_helper.add_callback(lua, "loadMultipleFrames", function(variable:String, images:Array<String>) {
			var killMe:Array<String> = splitPropertyPath(variable);
			var spr:FlxSprite = getObjectDirectly(killMe[0]);
			if(killMe.length > 1) {
				spr = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
			}

			if(spr != null && images != null && images.length > 0)
			{
				spr.frames = Paths.getMultiAtlas(images);
			}
		});

		// 0.7.3+/1.0.4: FlxAnimate 精灵（需要 flxanimate 库）
		// FlxAnimate sprites (0.7.3+) — requires the flxanimate library
		#if (LUA_ALLOWED && flxanimate)
		Lua_helper.add_callback(lua, "makeFlxAnimateSprite", function(tag:String, ?x:Float = 0, ?y:Float = 0, ?loadFolder:String = null) {
			// 少传 tag 时安全跳过，而不是在 cpp 上触发空指针崩溃。
			if(tag == null) return;
			tag = tag.replace('.', '');
			var stateVars = getStateVars();
			if(stateVars == null) return;

			var lastSprite:Dynamic = stateVars.get(tag);
			if(lastSprite != null)
			{
				lastSprite.kill();
				if(getInstance() != null) getInstance().remove(lastSprite);
				lastSprite.destroy();
			}

			var mySprite:ModchartAnimateSprite = new ModchartAnimateSprite(x, y);
			if(loadFolder != null) Paths.loadAnimateAtlas(mySprite, loadFolder);
			stateVars.set(tag, mySprite);
			mySprite.active = true;
		});

		Lua_helper.add_callback(lua, "loadAnimateAtlas", function(tag:String, folderOrImg:String, ?spriteJson:String = null, ?animationJson:String = null) {
			var stateVars = getStateVars();
			if(stateVars == null) return;
			var spr:flxanimate.PsychFlxAnimate = cast stateVars.get(tag);
			if(spr != null) Paths.loadAnimateAtlas(spr, folderOrImg, spriteJson, animationJson);
		});

		Lua_helper.add_callback(lua, "addAnimationBySymbol", function(tag:String, name:String, symbol:String, ?framerate:Float = 24, ?loop:Bool = false, ?matX:Float = 0, ?matY:Float = 0) {
			var stateVars = getStateVars();
			if(stateVars == null) return false;
			var obj:FlxAnimate = cast stateVars.get(tag);
			if(obj == null) return false;

			obj.anim.addBySymbol(name, symbol, framerate, loop, matX, matY);
			if(obj.anim.curSymbol == null)
			{
				var obj2:ModchartAnimateSprite = cast (obj, ModchartAnimateSprite);
				if(obj2 != null) obj2.playAnim(name, true);
				else obj.anim.play(name, true);
			}
			return true;
		});

		Lua_helper.add_callback(lua, "addAnimationBySymbolIndices", function(tag:String, name:String, symbol:String, ?indices:Any = null, ?framerate:Float = 24, ?loop:Bool = false, ?matX:Float = 0, ?matY:Float = 0) {
			var stateVars = getStateVars();
			if(stateVars == null) return false;
			var obj:FlxAnimate = cast stateVars.get(tag);
			if(obj == null) return false;

			if(indices == null)
				indices = [0];
			else if(Std.isOfType(indices, String))
			{
				var strIndices:Array<String> = cast (indices, String).trim().split(',');
				var myIndices:Array<Int> = [];
				for (i in 0...strIndices.length) myIndices.push(Std.parseInt(strIndices[i]));
				indices = myIndices;
			}

			obj.anim.addBySymbolIndices(name, symbol, indices, framerate, loop, matX, matY);
			if(obj.anim.curSymbol == null)
			{
				var obj2:ModchartAnimateSprite = cast (obj, ModchartAnimateSprite);
				if(obj2 != null) obj2.playAnim(name, true);
				else obj.anim.play(name, true);
			}
			return true;
		});
		#end


		Lua_helper.add_callback(lua, "getProperty", function(variable:String, ?allowMaps:Bool = false) {
			if (CompatEngine.compatMode()) {
				var replaced:String = mapGet(replaceMap, variable);
				if (replaced != null) variable = replaced;
			}

			var split:Array<String> = null;
			var result:Dynamic = null;
			if(variable.indexOf('.') > -1)
			{
				split = splitPropertyPath(variable);
				result = getVarInArray(getPropertyLoop(split, true, true, allowMaps), split[split.length-1], allowMaps);
			}
			else
				result = getVarInArray(getTargetInstance(), variable, allowMaps);

			// 1.0.4 兼容：Bar/FlxBar 的 scale 在某些路径下读成 null，Lua 里 `<0` 会直接崩。
			// 这里对 healthBar.scale.x/y 给一个安全默认值 1，和 104 行为一致。
			if(result == null && (variable == 'healthBar.scale.x' || variable == 'healthBar.scale.y'))
				result = 1;

			// 0.6.3/0.7.3 旧加载顺序下，全局脚本可能在角色/谱面创建前访问
			// dad/boyfriend/notes/strums 等对象。此时返回安全默认值而不是 nil，
			// 避免脚本顶层 string.format / 算术直接报错，保证脚本能正常加载。
			// 1.0.4 模式保持原有 nil 语义，避免影响已正常的 104 脚本。
			if(result == null && !CompatEngine.is104())
			{
				var lastProp:String = split != null ? split[split.length - 1] : variable;
				if(lastProp == 'name' || lastProp == 'curCharacter' || lastProp == 'text' || lastProp.indexOf('Name') != -1)
					result = '';
				else
					result = 0;
			}
			return Int64Util.toScript(result);
		});
		Lua_helper.add_callback(lua, "setProperty", function(variable:String, value:Dynamic, allowMaps:Bool = false, ?allowInstances:Bool = false) {
			// 1.0.4: allowInstances —— 允许把 instanceArg() 生成的字符串还原成对象。
			if (allowInstances) value = parseInstanceValue(value);
			if (CompatEngine.compatMode()) {
				var extras:Array<{target: String, val: Dynamic}> = mapGet(extraMap, variable);
				if (extras != null) {
					for (item in extras) {
						var extraVal = (item.val != null) ? item.val : value;
						var splitExtra:Array<String> = splitPropertyPath(item.target);
						if (splitExtra.length > 1) {
							setVarInArray(getPropertyLoop(splitExtra, true, true, allowMaps), splitExtra[splitExtra.length-1], extraVal, allowMaps);
						} else {
							setVarInArray(getTargetInstance(), item.target, extraVal, allowMaps);
						}
					}
				}

				var replaced:String = mapGet(replaceMap, variable);
				if (replaced != null) variable = replaced;
			}

			if (variable.indexOf('.') > -1) {
				var split:Array<String> = splitPropertyPath(variable);
				setVarInArray(getPropertyLoop(split, true, true, allowMaps), split[split.length-1], value, allowMaps);
				return true;
			}
			setVarInArray(getTargetInstance(), variable, value, allowMaps);
			return true;
		});
		/*}else{
		Lua_helper.add_callback(lua, "getProperty", function(variable:String, ?allowMaps:Bool = false) {
			var split:Array<String> = variable.split('.');
			if(split.length > 1)
				return new_setVarInArray(getPropertyLoop(split, true, true, allowMaps), split[split.length-1], allowMaps);
			return new_setVarInArray(getTargetInstance(), variable, allowMaps);
		});
		Lua_helper.add_callback(lua, "setProperty", function(variable:String, value:Dynamic, allowMaps:Bool = false) {
			var split:Array<String> = variable.split('.');
			if(split.length > 1) {
				new_setVarInArray(getPropertyLoop(split, true, true, allowMaps), split[split.length-1], value, allowMaps);
				return true;
			}
			new_setVarInArray(getTargetInstance(), variable, value, allowMaps);
			return true;
			});
		}*/
		Lua_helper.add_callback(lua, "getPropertyFromGroup", function(obj:String, index:Int, variable:Dynamic, ?allowMaps:Bool = false):Dynamic {
			var shitMyPants:Array<String> = splitPropertyPath(obj);
			// 多段 obj 只走 getPropertyLoopThingWhatever；旧代码先 Reflect.getProperty(getInstance(), obj)
			// 再覆盖，那次读取的结果永远被丢弃（obj 含 '.' 时不可能是真实字段名，无副作用）。
			var realObject:Dynamic;
			if(shitMyPants.length>1)
				realObject = getPropertyLoopThingWhatever(shitMyPants, true, false);
			else
				realObject = reflectGet(getInstance(), obj);

			// 1.0.4 保持原行为，不改变 nil 语义
			if (CompatEngine.is104())
			{
				// unspawnNotes 现在是 ChartNotes (列式存储): 每一行 get() 出来都是一次性 DTO,
				// 必须从 store 取行 —— 模组 custom_notetypes 脚本正是靠
				// getPropertyFromGroup('unspawnNotes', i, 'noteType') 认出自己的音符的。
				if(isOfTypeFast(realObject, ChartNotes.ChartNotesData))
				{
					var store:ChartNotes.ChartNotesData = cast realObject;
					var row:Dynamic = store.get(index);
					if(row == null)
					{
						luaTrace("getPropertyFromGroup: Object #" + index + " from group: " + obj + " doesn't exist!", false, false, FlxColor.RED);
						Lua.pushnil(lua);
						return null;
					}
					var rowResult:Dynamic = (isScriptInt(variable))
						? reflectGet(row, Std.string(variable))
						: getGroupStuff(row, variable);
					if(rowResult == null) Lua.pushnil(lua);
					return Int64Util.toScript(rowResult);
				}
				if(isOfTypeFast(realObject, FlxTypedGroup))
				{
					var result104:Dynamic = getGroupStuff(realObject.members[index], variable);
					if(result104 == null) Lua.pushnil(lua);
					return Int64Util.toScript(result104);
				}

				var leArray104:Dynamic = realObject[index];
				if(leArray104 != null) {
					var result104:Dynamic = null;
					if(isScriptInt(variable))
						result104 = leArray104[variable];
					else
						result104 = getGroupStuff(leArray104, variable);

					if(result104 == null) Lua.pushnil(lua);
					return Int64Util.toScript(result104);
				}
				luaTrace("getPropertyFromGroup: Object #" + index + " from group: " + obj + " doesn't exist!", false, false, FlxColor.RED);
				Lua.pushnil(lua);
				return null;
			}

			// 0.6.3/0.7.3 旧加载顺序下组可能还没创建，返回安全默认值避免脚本顶层崩溃。
			if(realObject == null) return 0;

			// 同上: ChartNotes 列式存储要走 store.get() 取行。
			if(isOfTypeFast(realObject, ChartNotes.ChartNotesData))
			{
				var store:ChartNotes.ChartNotesData = cast realObject;
				var row:Dynamic = store.get(index);
				if(row == null)
				{
					luaTrace("getPropertyFromGroup: Object #" + index + " from group: " + obj + " doesn't exist!", false, false, FlxColor.RED);
					return 0;
				}
				var rowResult:Dynamic = (isScriptInt(variable))
					? reflectGet(row, Std.string(variable))
					: getGroupStuff(row, variable);
				if(rowResult == null) return 0;
				return Int64Util.toScript(rowResult);
			}

			if(isOfTypeFast(realObject, FlxTypedGroup))
			{
				if(realObject.members == null || index < 0 || index >= realObject.members.length)
					return 0;
				var result:Dynamic = getGroupStuff(realObject.members[index], variable);
				if(result == null) return 0;
				return Int64Util.toScript(result);
			}

			var leArray:Dynamic = realObject[index];
			if(leArray != null) {
				var result:Dynamic = null;
				if(isScriptInt(variable))
					result = leArray[variable];
				else
					result = getGroupStuff(leArray, variable);

				if(result == null) return 0;
				return Int64Util.toScript(result);
			}
			luaTrace("getPropertyFromGroup: Object #" + index + " from group: " + obj + " doesn't exist!", false, false, FlxColor.RED);
			return 0;
		});
		Lua_helper.add_callback(lua, "setPropertyFromGroup", function(obj:String, index:Int, variable:Dynamic, value:Dynamic, ?allowMaps:Bool = false, ?allowInstances:Bool = false) {
			if (allowInstances) value = parseInstanceValue(value);
			if(obj == null || variable == null) return;
			var shitMyPants:Array<String> = splitPropertyPath(obj);
			// 同 getPropertyFromGroup：多段 obj 时那次 Reflect.getProperty 结果会被覆盖，直接跳过。
			var realObject:Dynamic;
			if(shitMyPants.length>1)
				realObject = getPropertyLoopThingWhatever(shitMyPants, true, false);
			else
				realObject = reflectGet(getInstance(), obj);

			if(realObject == null)
			{
				luaTrace("setPropertyFromGroup: Group: " + obj + " doesn't exist!", false, false, FlxColor.RED);
				return;
			}

			// unspawnNotes 是 ChartNotes (列式存储): 直接写 get() 出来的一次性 DTO 会丢,
			// 表现就是"custom_notetypes 的贴图/属性全部变回原版"。liveAt() 把这一行钉住,
			// 之后读取、出谱拿到的都是同一个对象 —— 与旧版 Array<Note> 行为一致。
			if(isOfTypeFast(realObject, ChartNotes.ChartNotesData))
			{
				var store:ChartNotes.ChartNotesData = cast realObject;
				var row:Dynamic = store.liveAt(index);
				if(row != null) setGroupStuff(row, variable, value);
				return;
			}

			if(isOfTypeFast(realObject, FlxTypedGroup)) {
				if(realObject.members == null || index < 0 || index >= realObject.members.length)
				{
					luaTrace("setPropertyFromGroup: Object #" + index + " from group: " + obj + " doesn't exist!", false, false, FlxColor.RED);
					return;
				}
				var member:Dynamic = realObject.members[index];
				if(member == null) return;
				setGroupStuff(member, variable, value);
				return;
			}

			var leArray:Dynamic = realObject[index];
			if(leArray != null) {
				if(isScriptInt(variable)) {
					leArray[variable] = value;
					return;
				}
				setGroupStuff(leArray, variable, value);
			}
		});
		// removeFromGroup —— 同时支持两套签名:
		//   0.6.3/0.7.3: removeFromGroup(group, index, dontDestroy:Bool)
		//   1.0.4      : removeFromGroup(group, ?index = -1, ?tag = null, ?destroy:Bool = true)
		// 第三个参数是 Bool 时按旧签名处理(旧模组不受影响), 否则按 1.0.4 处理。
		Lua_helper.add_callback(lua, "removeFromGroup", function(obj:String, ?index:Any = null, ?tagOrDontDestroy:Any = null, ?destroy:Bool = true) {
			var groupOrArray:Dynamic = Reflect.getProperty(getInstance(), obj);
			if(groupOrArray == null)
			{
				luaTrace('removeFromGroup: Group/Array ' + obj + ' is not valid!', false, false, FlxColor.RED);
				return;
			}

			// 一律用 Dynamic 取 members/下标: hxcpp 上 Array<T> 的元素布局随 T 变化,
			// 把 x.members 硬 cast 成 Array<Dynamic> 会读到错误内存。Lua 的 table 与
			// FlxTypedGroup 都能通过 Dynamic 访问正确处理。
			if(Std.isOfType(tagOrDontDestroy, Bool))
			{
				// ---- 旧签名 (0.6.3 / 0.7.3): (group, index, dontDestroy) ----
				var dontDestroy:Bool = cast tagOrDontDestroy;
				var idx:Int = anyToInt(index, 0);
				var members:Dynamic = Reflect.field(groupOrArray, "members");
				if(members != null)
				{
					if(idx < 0 || idx >= members.length) return;
					var sex:Dynamic = members[idx];
					if(sex == null) return;
					if(!dontDestroy && Reflect.hasField(sex, "kill")) sex.kill();
					Reflect.callMethod(groupOrArray, Reflect.field(groupOrArray, "remove"), [sex, true]);
					if(!dontDestroy && Reflect.hasField(sex, "destroy")) sex.destroy();
					return;
				}
				if(idx >= 0 && idx < groupOrArray.length)
					Reflect.callMethod(groupOrArray, Reflect.field(groupOrArray, "remove"), [groupOrArray[idx]]);
				return;
			}

			// ---- 1.0.4 签名: (group, ?index = -1, ?tag = null, ?destroy = true) ----
			var target:Dynamic = null;
			if(tagOrDontDestroy != null)
			{
				var tag:String = Std.string(tagOrDontDestroy);
				target = getObjectDirectly(tag);
				if(target == null || !Reflect.hasField(target, "destroy"))
				{
					luaTrace('removeFromGroup: Object ' + tag + ' is not valid!', false, false, FlxColor.RED);
					return;
				}
			}

			var idx104:Int = anyToInt(index, -1);
			var members104:Dynamic = Reflect.field(groupOrArray, "members");
			if(members104 != null)
			{
				if(target == null)
				{
					if(idx104 < 0 || idx104 >= members104.length) return;
					target = members104[idx104];
				}
				if(target == null) return;
				Reflect.callMethod(groupOrArray, Reflect.field(groupOrArray, "remove"), [target, true]);
				if(destroy && Reflect.hasField(target, "destroy")) target.destroy();
				return;
			}

			if(target != null)
			{
				Reflect.callMethod(groupOrArray, Reflect.field(groupOrArray, "remove"), [target]);
				if(destroy && Reflect.hasField(target, "destroy")) target.destroy();
			}
			else if(idx104 >= 0 && idx104 < groupOrArray.length)
			{
				Reflect.callMethod(groupOrArray, Reflect.field(groupOrArray, "remove"), [groupOrArray[idx104]]);
			}
		});

		// 1.0.4: addToGroup（把已创建的 Lua 对象塞进任意 Group/Array）
		// 1.0.4-only: addToGroup — insert a created Lua object into any group/array
		Lua_helper.add_callback(lua, "addToGroup", function(group:String, tag:String, ?index:Int = -1) {
			var obj:Dynamic = getObjectDirectly(tag);
			if(obj == null || obj.destroy == null)
			{
				luaTrace('addToGroup: Object ' + tag + ' is not valid!', false, false, FlxColor.RED);
				return;
			}

			var groupOrArray:Dynamic = Reflect.getProperty(getInstance(), group);
			if(groupOrArray == null)
			{
				luaTrace('addToGroup: Group/Array ' + group + ' is not valid!', false, false, FlxColor.RED);
				return;
			}

			if(index < 0)
			{
				switch(Type.typeof(groupOrArray))
				{
					case TClass(Array): //Is Array
						groupOrArray.push(obj);
					default: //Is Group
						groupOrArray.add(obj);
				}
			}
			else groupOrArray.insert(index, obj);
		});

		Lua_helper.add_callback(lua, "callMethod", function(funcToRun:String, ?args:Array<Dynamic> = null) {
			// 传原始 args: callMethodFromObject 需要知道哪个参数是 instanceArg, 才能判断它是否解析成功。
			return callMethodFromObject(PlayState.instance, funcToRun, args);
			
		});
		Lua_helper.add_callback(lua, "callMethodFromClass", function(className:String, funcToRun:String, ?args:Array<Dynamic> = null) {
			// 原解析顺序不变（先用原名，再 backend. 前缀，再 objects. 前缀），只是把 Type.resolveClass
			// 换成只缓存非 null 结果的 resolveScriptClass（Haxe 类注册后不会卸载，缓存不会过期）。
			var resolvedClass:Dynamic = resolveScriptClass(className);
			if(resolvedClass == null && StringTools.startsWith(className, 'backend.'))
				resolvedClass = resolveScriptClass(className.substr(8));
			else if(resolvedClass == null && StringTools.startsWith(className, 'objects.'))
				resolvedClass = resolveScriptClass(className.substr(8));
			return callMethodFromObject(resolvedClass, funcToRun, args);
		});
		Lua_helper.add_callback(lua, "createInstance", function(variableToSave:String, className:String, ?args:Array<Dynamic> = null) {
			if(variableToSave == null || className == null) return false;
			variableToSave = variableToSave.trim().replace('.', '');
			if(!PlayState.instance.variables.exists(variableToSave))
			{
				if(args == null) args = [];
				var resolvedName:String = className;
				if(className == 'objects.Character' || className == 'Character')
				{
					resolvedName = 'Character';
				}
				// 与 Type.resolveClass 相同，只是缓存非 null 结果（createInstance 常按同一个类名反复建对象）。
				var myType:Dynamic = resolveScriptClass(resolvedName);
				if(myType == null)
				{
					luaTrace('createInstance: Class "' + className + '" not found!', false, false, FlxColor.RED);
					return false;
				}
				var obj:Dynamic = Type.createInstance(myType, args);
				if(obj != null)
					PlayState.instance.variables.set(variableToSave, obj);
				else
					luaTrace('createInstance: Failed to create "' + variableToSave + '", arguments are possibly wrong.', false, false, FlxColor.RED);
				return (obj != null);
			}
			luaTrace('createInstance: Variable "' + variableToSave + '" is already being used and cannot be replaced!', false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "addInstance", function(objectName:String, ?inFront:Bool = false) {
			if(PlayState.instance.variables.exists(objectName))
			{
				var obj:Dynamic = PlayState.instance.variables.get(objectName);
				if (inFront)
					getTargetInstance().add(obj);
				else
				{
					if(!PlayState.instance.isDead)
						PlayState.instance.insert(PlayState.instance.members.indexOf(getLowestCharacterGroup()), obj);
					else
						GameOverSubstate.instance.insert(GameOverSubstate.instance.members.indexOf(GameOverSubstate.instance.boyfriend), obj);
				}
			}
			else luaTrace('addInstance: Can\'t add what doesn\'t exist~ ($objectName)', false, false, FlxColor.RED);
		});

		Lua_helper.add_callback(lua, "instanceArg", function(instanceName:String, ?className:String = null) {
			var retStr:String ='$instanceStr::$instanceName';
			if(className != null) retStr += '::$className';
			return retStr;
		});



		Lua_helper.add_callback(lua, "getPropertyFromClass", function(classVar:String, variable:String, ?allowMaps:Bool = false) {
			if (classVar != null) {
				var aliased:String = mapGet(classPathMap, classVar);
				if (aliased != null) classVar = aliased;
			}
			// 类解析结果缓存：模组常把 getPropertyFromClass('flixel.FlxG', ...) 放在逐帧路径里。
			var myClass:Dynamic = resolveScriptClass(classVar);
			if(myClass == null)
			{
				luaTrace('getPropertyFromClass: Class $classVar not found', false, false, FlxColor.RED);
				return null;
			}

			if(variable.indexOf('.') > -1) {
				var split:Array<String> = splitPropertyPath(variable);
				var obj:Dynamic = getVarInArray(myClass, split[0], allowMaps);
				for (i in 1...split.length-1)
					obj = getVarInArray(obj, split[i], allowMaps);

				return getVarInArray(obj, split[split.length-1], allowMaps);
			}
			return getVarInArray(myClass, variable, allowMaps);
		});
		Lua_helper.add_callback(lua, "setPropertyFromClass", function(classVar:String, variable:String, value:Dynamic, ?allowMaps:Bool = false, ?allowInstances:Bool = false) {
			if (allowInstances) value = parseInstanceValue(value);
			if (classVar != null) {
				var aliased:String = mapGet(classPathMap, classVar);
				if (aliased != null) classVar = aliased;
			}
			var myClass:Dynamic = resolveScriptClass(classVar);
			if(myClass == null)
			{
				luaTrace('setPropertyFromClass: Class $classVar not found', false, false, FlxColor.RED);
				return null;
			}

			if(variable.indexOf('.') > -1) {
				var split:Array<String> = splitPropertyPath(variable);
				var obj:Dynamic = getVarInArray(myClass, split[0], allowMaps);
				for (i in 1...split.length-1)
					obj = getVarInArray(obj, split[i], allowMaps);

				setVarInArray(obj, split[split.length-1], value, allowMaps);
				return value;
			}
			setVarInArray(myClass, variable, value, allowMaps);
			return value;
		});

		//shitass stuff for epic coders like me B)  *image of obama giving himself a medal*
		Lua_helper.add_callback(lua, "getObjectOrder", function(obj:String, ?group:String = null) {
			var killMe:Array<String> = splitPropertyPath(obj);
			var leObj:FlxBasic = getObjectDirectly(killMe[0]);
			if(killMe.length > 1) {
				leObj = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
			}

			if(leObj != null)
			{
				// 1.0.4: 可选 group 参数 —— 指定时在该 group 内取顺序，否则用 state 本身。
				// 用 Dynamic 取 members (不做 Array<Dynamic> 硬 cast, 见 removeFromGroup 的说明)。
				var container:Dynamic = (group != null && group.length > 0) ? Reflect.getProperty(getInstance(), group) : null;
				if(container == null) container = getInstance();
				var members:Dynamic = Reflect.field(container, "members");
				if(members == null) members = container;
				if(members == null) return -1;
				for(i in 0...members.length) if(members[i] == leObj) return i;
				return -1;
			}
			luaTrace("getObjectOrder: Object " + obj + " doesn't exist!", false, false, FlxColor.RED);
			return -1;
		});
		Lua_helper.add_callback(lua, "setObjectOrder", function(obj:String, position:Int, ?group:String = null) {
			var killMe:Array<String> = splitPropertyPath(obj);
			var leObj:FlxBasic = getObjectDirectly(killMe[0]);
			if(killMe.length > 1) {
				leObj = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
			}

			if(leObj != null) {
				// 1.0.4: 可选 group 参数 —— 指定时在 group/array 内部重排。
				var container:Dynamic = (group != null && group.length > 0) ? Reflect.getProperty(getInstance(), group) : null;
				if(container != null) {
					Reflect.callMethod(container, Reflect.field(container, "remove"), [leObj, true]);
					Reflect.callMethod(container, Reflect.field(container, "insert"), [position, leObj]);
					return;
				}
				getInstance().remove(leObj, true);
				getInstance().insert(position, leObj);
				return;
			}
			luaTrace("setObjectOrder: Object " + obj + " doesn't exist!", false, false, FlxColor.RED);
		});

		// gay ass tweens
		Lua_helper.add_callback(lua, "doTweenX", function(tag:String, vars:String, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			var penisExam:Dynamic = tweenShit(tag, vars);
			if(penisExam != null && canTweenProperty(penisExam, 'x')) {
				var tweens = getStateModchartTweens();
				if(tweens != null) tweens.set(tag, FlxTween.tween(penisExam, {x: value}, duration, {ease: getFlxEaseByString(ease),
					onComplete: function(twn:FlxTween) {
						callOnStateLuas('onTweenCompleted', [tag, vars]);
						if(tweens != null) tweens.remove(tag);
					}
				}));
			} else {
				luaTrace('doTweenX: Couldnt find object: ' + vars, false, false, FlxColor.RED);
			}
		});
		Lua_helper.add_callback(lua, "doTweenY", function(tag:String, vars:String, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			var penisExam:Dynamic = tweenShit(tag, vars);
			if(penisExam != null && canTweenProperty(penisExam, 'y')) {
				var tweens = getStateModchartTweens();
				if(tweens != null) tweens.set(tag, FlxTween.tween(penisExam, {y: value}, duration, {ease: getFlxEaseByString(ease),
					onComplete: function(twn:FlxTween) {
						callOnStateScripts('onTweenCompleted', [tag, vars]);
						if(tweens != null) tweens.remove(tag);
					}
				}));
			} else {
				luaTrace('doTweenY: Couldnt find object: ' + vars, false, false, FlxColor.RED);
			}
		});
		Lua_helper.add_callback(lua, "doTweenAngle", function(tag:String, vars:String, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			var penisExam:Dynamic = tweenShit(tag, vars);
			if(penisExam != null && canTweenProperty(penisExam, 'angle')) {
				var tweens = getStateModchartTweens();
				if(tweens != null) tweens.set(tag, FlxTween.tween(penisExam, {angle: value}, duration, {ease: getFlxEaseByString(ease),
					onComplete: function(twn:FlxTween) {
						callOnStateLuas('onTweenCompleted', [tag, vars]);
						if(tweens != null) tweens.remove(tag);
					}
				}));
			} else {
				luaTrace('doTweenAngle: Couldnt find object: ' + vars, false, false, FlxColor.RED);
			}
		});
		Lua_helper.add_callback(lua, "doTweenAlpha", function(tag:String, vars:String, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			var penisExam:Dynamic = tweenShit(tag, vars);
			if(penisExam != null && canTweenProperty(penisExam, 'alpha')) {
				var tweens = getStateModchartTweens();
				if(tweens != null) tweens.set(tag, FlxTween.tween(penisExam, {alpha: value}, duration, {ease: getFlxEaseByString(ease),
					onComplete: function(twn:FlxTween) {
						callOnStateScripts('onTweenCompleted', [tag, vars]);
						if(tweens != null) tweens.remove(tag);
					}
				}));
			} else {
				luaTrace('doTweenAlpha: Couldnt find object: ' + vars, false, false, FlxColor.RED);
			}
		});
		Lua_helper.add_callback(lua, "doTweenZoom", function(tag:String, vars:String, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			var penisExam:Dynamic = tweenShit(tag, vars);
			if(penisExam != null && canTweenProperty(penisExam, 'zoom')) {
				var tweens = getStateModchartTweens();
				if(tweens != null) tweens.set(tag, FlxTween.tween(penisExam, {zoom: value}, duration, {ease: getFlxEaseByString(ease),
					onComplete: function(twn:FlxTween) {
						callOnStateLuas('onTweenCompleted', [tag, vars]);
						if(tweens != null) tweens.remove(tag);
					}
				}));
			} else {
				luaTrace('doTweenZoom: Couldnt find object: ' + vars, false, false, FlxColor.RED);
			}
		});
		Lua_helper.add_callback(lua, "doTweenColor", function(tag:String, vars:String, targetColor:String, duration:Float, ?ease:String = 'linear') {
			var penisExam:Dynamic = tweenShit(tag, vars);
			if(penisExam != null && canTweenProperty(penisExam, 'color')) {
				var color:Int = safeColor(targetColor);

				var curColor:FlxColor = penisExam.color;
				curColor.alphaFloat = penisExam.alpha;
				var tweens = getStateModchartTweens();
				if(tweens != null) tweens.set(tag, FlxTween.color(penisExam, duration, curColor, color, {ease: getFlxEaseByString(ease),
					onComplete: function(twn:FlxTween) {
						if(tweens != null) tweens.remove(tag);
						callOnStateScripts('onTweenCompleted', [tag, vars]);
					}
				}));
			} else {
				luaTrace('doTweenColor: Couldnt find object: ' + vars, false, false, FlxColor.RED);
			}
		});

		// 0.7.3+/1.0.4: startTween（带 options 表的高级 tween）
		// startTween (0.7.3+) — advanced tween with an options table
		Lua_helper.add_callback(lua, "startTween", function(tag:String, vars:String, values:Dynamic = null, duration:Float, ?options:Dynamic = null) {
			var penisExam:Dynamic = tweenShit(tag, vars);
			if(penisExam != null)
			{
				if(values != null)
				{
					var type:FlxTweenType = FlxTweenType.ONESHOT;
					var ease:EaseFunction = FlxEase.linear;
					var startDelay:Float = 0;
					var loopDelay:Float = 0;
					var onUpdate:String = null;
					var onStart:String = null;
					var onComplete:String = null;

					if(options != null)
					{
						type = getTweenTypeByString(Reflect.field(options, 'type'));
						ease = getFlxEaseByString(Reflect.field(options, 'ease'));
						if(Reflect.field(options, 'startDelay') != null) startDelay = Reflect.field(options, 'startDelay');
						if(Reflect.field(options, 'loopDelay') != null) loopDelay = Reflect.field(options, 'loopDelay');
						if(Reflect.field(options, 'onUpdate') != null) onUpdate = Reflect.field(options, 'onUpdate');
						if(Reflect.field(options, 'onStart') != null) onStart = Reflect.field(options, 'onStart');
						if(Reflect.field(options, 'onComplete') != null) onComplete = Reflect.field(options, 'onComplete');
					}

					var stateVars = getStateVars();
					// 0.7.3 回调收原始 tag; 1.0.4 收 'tween_'+规范化 tag。
					// (0.6.3 没有 startTween, 走 raw 分支无影响。)
					var originalTag:String = CompatEngine.is104() ? 'tween_' + formatVariable(tag) : tag;
					var myTween:FlxTween = FlxTween.tween(penisExam, values, duration, {
						type: type,
						ease: ease,
						startDelay: startDelay,
						loopDelay: loopDelay,
						onUpdate: function(twn:FlxTween) {
							if(onUpdate != null) callOnStateLuas(onUpdate, [originalTag, vars]);
						},
						onStart: function(twn:FlxTween) {
							if(onStart != null) callOnStateLuas(onStart, [originalTag, vars]);
						},
						onComplete: function(twn:FlxTween) {
							if(twn.type == FlxTweenType.ONESHOT || twn.type == FlxTweenType.BACKWARD)
							{
								if(stateVars != null) stateVars.remove(tag);
							}
							if(onComplete != null) callOnStateLuas(onComplete, [originalTag, vars]);
						}
					});
					if(stateVars != null) stateVars.set(tag, myTween);
					return tag;
				}
				else luaTrace('startTween: No values on 2nd argument!', false, false, FlxColor.RED);
			}
			else luaTrace('startTween: Couldnt find object: ' + vars, false, false, FlxColor.RED);
			return null;
		});

		//Tween shit, but for strums
		Lua_helper.add_callback(lua, "noteTweenX", function(tag:String, note:Int, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			cancelTween(tag);
			if(note < 0) note = 0;
			var testicle:StrumNote = PlayState.instance.strumLineNotes.members[note % PlayState.instance.strumLineNotes.length];

			if(testicle != null) {
				PlayState.instance.modchartTweens.set(tag, FlxTween.tween(testicle, {x: value}, duration, {ease: getFlxEaseByString(ease),
					onComplete: function(twn:FlxTween) {
						PlayState.instance.callOnLuas('onTweenCompleted', [tag]);
						PlayState.instance.modchartTweens.remove(tag);
					}
				}));
			}
		});
		Lua_helper.add_callback(lua, "noteTweenY", function(tag:String, note:Int, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			cancelTween(tag);
			if(note < 0) note = 0;
			var testicle:StrumNote = PlayState.instance.strumLineNotes.members[note % PlayState.instance.strumLineNotes.length];

			if(testicle != null) {
				PlayState.instance.modchartTweens.set(tag, FlxTween.tween(testicle, {y: value}, duration, {ease: getFlxEaseByString(ease),
					onComplete: function(twn:FlxTween) {
						PlayState.instance.callOnLuas('onTweenCompleted', [tag]);
						PlayState.instance.modchartTweens.remove(tag);
					}
				}));
			}
		});
		Lua_helper.add_callback(lua, "noteTweenAngle", function(tag:String, note:Int, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			cancelTween(tag);
			if(note < 0) note = 0;
			var testicle:StrumNote = PlayState.instance.strumLineNotes.members[note % PlayState.instance.strumLineNotes.length];

			if(testicle != null) {
				PlayState.instance.modchartTweens.set(tag, FlxTween.tween(testicle, {angle: value}, duration, {ease: getFlxEaseByString(ease),
					onComplete: function(twn:FlxTween) {
						PlayState.instance.callOnLuas('onTweenCompleted', [tag]);
						PlayState.instance.modchartTweens.remove(tag);
					}
				}));
			}
		});
		Lua_helper.add_callback(lua, "noteTweenDirection", function(tag:String, note:Int, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			cancelTween(tag);
			if(note < 0) note = 0;
			var testicle:StrumNote = PlayState.instance.strumLineNotes.members[note % PlayState.instance.strumLineNotes.length];

			if(testicle != null) {
				PlayState.instance.modchartTweens.set(tag, FlxTween.tween(testicle, {direction: value}, duration, {ease: getFlxEaseByString(ease),
					onComplete: function(twn:FlxTween) {
						PlayState.instance.callOnLuas('onTweenCompleted', [tag]);
						PlayState.instance.modchartTweens.remove(tag);
					}
				}));
			}
		});
		Lua_helper.add_callback(lua, "mouseClicked", function(?button:String = null) {
			if(button == null) button = CompatEngine.defaultMouseButton();
			var boobs = FlxG.mouse.justPressed;
			switch(button){
				case 'middle':
					boobs = FlxG.mouse.justPressedMiddle;
				case 'right':
					boobs = FlxG.mouse.justPressedRight;
			}


			return boobs;
		});
		Lua_helper.add_callback(lua, "mousePressed", function(?button:String = null) {
			if(button == null) button = CompatEngine.defaultMouseButton();
			var boobs = FlxG.mouse.pressed;
			switch(button){
				case 'middle':
					boobs = FlxG.mouse.pressedMiddle;
				case 'right':
					boobs = FlxG.mouse.pressedRight;
			}
			return boobs;
		});
		Lua_helper.add_callback(lua, "mouseReleased", function(?button:String = null) {
			if(button == null) button = CompatEngine.defaultMouseButton();
			var boobs = FlxG.mouse.justReleased;
			switch(button){
				case 'middle':
					boobs = FlxG.mouse.justReleasedMiddle;
				case 'right':
					boobs = FlxG.mouse.justReleasedRight;
			}
			return boobs;
		});
		Lua_helper.add_callback(lua, "noteTweenAngle", function(tag:String, note:Int, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			cancelTween(tag);
			if(note < 0) note = 0;
			var testicle:StrumNote = PlayState.instance.strumLineNotes.members[note % PlayState.instance.strumLineNotes.length];

			if(testicle != null) {
				PlayState.instance.modchartTweens.set(tag, FlxTween.tween(testicle, {angle: value}, duration, {ease: getFlxEaseByString(ease),
					onComplete: function(twn:FlxTween) {
						PlayState.instance.callOnLuas('onTweenCompleted', [tag]);
						PlayState.instance.modchartTweens.remove(tag);
					}
				}));
			}
		});
		Lua_helper.add_callback(lua, "noteTweenAlpha", function(tag:String, note:Int, value:Dynamic, duration:Float, ?ease:String = 'linear') {
			cancelTween(tag);
			if(note < 0) note = 0;
			var testicle:StrumNote = PlayState.instance.strumLineNotes.members[note % PlayState.instance.strumLineNotes.length];

			if(testicle != null) {
				PlayState.instance.modchartTweens.set(tag, FlxTween.tween(testicle, {alpha: value}, duration, {ease: getFlxEaseByString(ease),
					onComplete: function(twn:FlxTween) {
						PlayState.instance.callOnLuas('onTweenCompleted', [tag]);
						PlayState.instance.modchartTweens.remove(tag);
					}
				}));
			}
		});

		Lua_helper.add_callback(lua, "cancelTween", function(tag:String) {
			cancelTween(tag);
		});

		Lua_helper.add_callback(lua, "runTimer", function(tag:String, time:Float = 1, loops:Int = 1) {
			cancelTimer(tag);
			var timers = getStateModchartTimers();
			if(timers != null) {
				timers.set(tag, new FlxTimer().start(time, function(tmr:FlxTimer) {
					if(tmr.finished) {
						timers.remove(tag);
					}
					callOnStateLuas('onTimerCompleted', [tag, tmr.loops, tmr.loopsLeft]);
				}, loops));
			}
		});
		Lua_helper.add_callback(lua, "cancelTimer", function(tag:String) {
			cancelTimer(tag);
		});

		/*Lua_helper.add_callback(lua, "getPropertyAdvanced", function(varsStr:String) {
			var variables:Array<String> = varsStr.replace(' ', '').split(',');
			var leClass:Class<Dynamic> = Type.resolveClass(variables[0]);
			if(variables.length > 2) {
				var curProp:Dynamic = Reflect.getProperty(leClass, variables[1]);
				if(variables.length > 3) {
					for (i in 2...variables.length-1) {
						curProp = Reflect.getProperty(curProp, variables[i]);
					}
				}
				return Reflect.getProperty(curProp, variables[variables.length-1]);
			} else if(variables.length == 2) {
				return Reflect.getProperty(leClass, variables[variables.length-1]);
			}
			return null;
		});
		Lua_helper.add_callback(lua, "setPropertyAdvanced", function(varsStr:String, value:Dynamic) {
			var variables:Array<String> = varsStr.replace(' ', '').split(',');
			var leClass:Class<Dynamic> = Type.resolveClass(variables[0]);
			if(variables.length > 2) {
				var curProp:Dynamic = Reflect.getProperty(leClass, variables[1]);
				if(variables.length > 3) {
					for (i in 2...variables.length-1) {
						curProp = Reflect.getProperty(curProp, variables[i]);
					}
				}
				return Reflect.setProperty(curProp, variables[variables.length-1], value);
			} else if(variables.length == 2) {
				return Reflect.setProperty(leClass, variables[variables.length-1], value);
			}
		});*/

		//stupid bietch ass functions
		Lua_helper.add_callback(lua, "addScore", function(value:Float = 0) {
			if (PlayState.instance == null) return;
			PlayState.instance.songScore += Int64Util.fromDynamic(value);
			PlayState.instance.RecalculateRating();
		});
		Lua_helper.add_callback(lua, "addMisses", function(value:Float = 0) {
			if (PlayState.instance == null) return;
			PlayState.instance.songMisses += Int64Util.fromDynamic(value);
			PlayState.instance.RecalculateRating();
		});
		Lua_helper.add_callback(lua, "addHits", function(value:Float = 0) {
			if (PlayState.instance == null) return;
			PlayState.instance.songHits += Int64Util.fromDynamic(value);
			PlayState.instance.RecalculateRating();
		});
		Lua_helper.add_callback(lua, "setScore", function(value:Float = 0) {
			if (PlayState.instance == null) return;
			PlayState.instance.songScore = Int64Util.fromDynamic(value);
			PlayState.instance.RecalculateRating();
		});
		Lua_helper.add_callback(lua, "setMisses", function(value:Float = 0) {
			if (PlayState.instance == null) return;
			PlayState.instance.songMisses = Int64Util.fromDynamic(value);
			PlayState.instance.RecalculateRating();
		});
		Lua_helper.add_callback(lua, "setHits", function(value:Float = 0) {
			if (PlayState.instance == null) return;
			PlayState.instance.songHits = Int64Util.fromDynamic(value);
			PlayState.instance.RecalculateRating();
		});
		Lua_helper.add_callback(lua, "getScore", function() {
			return (PlayState.instance != null) ? Int64Util.toFloat(PlayState.instance.songScore) : 0;
		});
		Lua_helper.add_callback(lua, "getMisses", function() {
			return (PlayState.instance != null) ? Int64Util.toFloat(PlayState.instance.songMisses) : 0;
		});
		Lua_helper.add_callback(lua, "getHits", function() {
			return (PlayState.instance != null) ? Int64Util.toFloat(PlayState.instance.songHits) : 0;
		});

		Lua_helper.add_callback(lua, "setHealth", function(?value:Null<Float> = null) {
			if(value == null) value = CompatEngine.defaultHealth();
			if (PlayState.instance == null) return;
			PlayState.instance.health = value;
		});
		Lua_helper.add_callback(lua, "addHealth", function(value:Float = 0) {
			if (PlayState.instance == null) return;
			PlayState.instance.health += value;
		});
		Lua_helper.add_callback(lua, "getHealth", function() {
			return (PlayState.instance != null) ? PlayState.instance.health : 0;
		});

		Lua_helper.add_callback(lua, "getColorFromHex", function(color:String) {
			return safeColor(color);
		});
		Lua_helper.add_callback(lua, "FlxColor", function(color:String) return FlxColor.fromString(color == null ? '' : color));
		Lua_helper.add_callback(lua, "getColorFromName", function(color:String) return FlxColor.fromString(color == null ? '' : color));
		Lua_helper.add_callback(lua, "getColorFromString", function(color:String) return FlxColor.fromString(color == null ? '' : color));

		Lua_helper.add_callback(lua, "keyboardJustPressed", function(name:String)
		{
			// 回放时: 录制中出现过的键以模拟状态为准 (还原 mod 自定义机制键)
			if (PlayState.replayMode && PlayState.instance != null && PlayState.instance.replayExam != null
				&& PlayState.instance.replayExam.keyExists(name))
				return PlayState.instance.replayExam.keyJustPressed(name);

			var keyDown:Bool = Reflect.getProperty(FlxG.keys.justPressed, name) == true;
			if (keyDown) return true;
			if (PlayState.instance == null) return false;

			// 0.7.3/1.0.4 兼容：很多模组只检查 keyboardJustPressed('ENTER')，
			// 这里在键盘没按时回退到 Controls 的 ACCEPT/BACK/UI_*，让手柄也能操作菜单。
			switch(name.toUpperCase())
			{
				case 'ENTER' | 'SPACE' | 'Z':
					return PlayState.instance.getControl('ACCEPT');
				case 'ESCAPE' | 'BACKSPACE':
					return PlayState.instance.getControl('BACK');
				case 'W' | 'UP':
					return PlayState.instance.getControl('UI_UP_P');
				case 'S' | 'DOWN':
					return PlayState.instance.getControl('UI_DOWN_P');
				case 'A' | 'LEFT':
					return PlayState.instance.getControl('UI_LEFT_P');
				case 'D' | 'RIGHT':
					return PlayState.instance.getControl('UI_RIGHT_P');
			}
			return false;
		});
		Lua_helper.add_callback(lua, "keyboardPressed", function(name:String)
		{
			if (PlayState.replayMode && PlayState.instance != null && PlayState.instance.replayExam != null
				&& PlayState.instance.replayExam.keyExists(name))
				return PlayState.instance.replayExam.keyPressed(name);

			var keyDown:Bool = Reflect.getProperty(FlxG.keys.pressed, name) == true;
			if (keyDown) return true;
			if (PlayState.instance == null) return false;

			switch(name.toUpperCase())
			{
				case 'W' | 'UP':
					return PlayState.instance.getControl('UI_UP');
				case 'S' | 'DOWN':
					return PlayState.instance.getControl('UI_DOWN');
				case 'A' | 'LEFT':
					return PlayState.instance.getControl('UI_LEFT');
				case 'D' | 'RIGHT':
					return PlayState.instance.getControl('UI_RIGHT');
			}
			return false;
		});
		Lua_helper.add_callback(lua, "keyboardReleased", function(name:String)
		{
			if (PlayState.replayMode && PlayState.instance != null && PlayState.instance.replayExam != null
				&& PlayState.instance.replayExam.keyExists(name))
				return PlayState.instance.replayExam.keyJustReleased(name);

			var keyUp:Bool = Reflect.getProperty(FlxG.keys.justReleased, name) == true;
			if (keyUp) return true;
			if (PlayState.instance == null) return false;

			switch(name.toUpperCase())
			{
				case 'W' | 'UP':
					return PlayState.instance.getControl('UI_UP_R');
				case 'S' | 'DOWN':
					return PlayState.instance.getControl('UI_DOWN_R');
				case 'A' | 'LEFT':
					return PlayState.instance.getControl('UI_LEFT_R');
				case 'D' | 'RIGHT':
					return PlayState.instance.getControl('UI_RIGHT_R');
			}
			return false;
		});

		Lua_helper.add_callback(lua, "anyGamepadJustPressed", function(name:String)
		{
			return FlxG.gamepads.anyJustPressed(name);
		});
		Lua_helper.add_callback(lua, "anyGamepadPressed", function(name:String)
		{
			return FlxG.gamepads.anyPressed(name);
		});
		Lua_helper.add_callback(lua, "anyGamepadReleased", function(name:String)
		{
			return FlxG.gamepads.anyJustReleased(name);
		});

		Lua_helper.add_callback(lua, "gamepadAnalogX", function(id:Int, ?leftStick:Bool = true)
		{
			var controller = FlxG.gamepads.getByID(id);
			if (controller == null)
			{
				return 0.0;
			}
			return controller.getXAxis(leftStick ? LEFT_ANALOG_STICK : RIGHT_ANALOG_STICK);
		});
		Lua_helper.add_callback(lua, "gamepadAnalogY", function(id:Int, ?leftStick:Bool = true)
		{
			var controller = FlxG.gamepads.getByID(id);
			if (controller == null)
			{
				return 0.0;
			}
			return controller.getYAxis(leftStick ? LEFT_ANALOG_STICK : RIGHT_ANALOG_STICK);
		});
		Lua_helper.add_callback(lua, "gamepadJustPressed", function(id:Int, name:String)
		{
			var controller = FlxG.gamepads.getByID(id);
			if (controller == null)
			{
				return false;
			}
			return Reflect.getProperty(controller.justPressed, name) == true;
		});
		Lua_helper.add_callback(lua, "gamepadPressed", function(id:Int, name:String)
		{
			var controller = FlxG.gamepads.getByID(id);
			if (controller == null)
			{
				return false;
			}
			return Reflect.getProperty(controller.pressed, name) == true;
		});
		Lua_helper.add_callback(lua, "gamepadReleased", function(id:Int, name:String)
		{
			var controller = FlxG.gamepads.getByID(id);
			if (controller == null)
			{
				return false;
			}
			return Reflect.getProperty(controller.justReleased, name) == true;
		});

		Lua_helper.add_callback(lua, "keyJustPressed", function(?name:String = null) {
			if (PlayState.instance == null) return false;
			// 1.0.4: name 可省略；空名走 "未绑定按键" 分支并安全返回 false。
			if (name == null) name = '';
			// 0.7.3/1.0.4 先 toLowerCase, 0.6.3 不转换 —— 按当前模拟版本走, 保证 063 无差异。
			if (!CompatEngine.is063()) name = name.toLowerCase().trim();
			if (name.length == 0) return false;
			// 回放时: 录制中出现过的键以模拟状态为准 (还原 mod 自定义机制键, 如空格闪避)
			if (PlayState.replayMode && PlayState.instance.replayExam != null && PlayState.instance.replayExam.keyExists(name))
				return PlayState.instance.replayExam.keyJustPressed(name);
			var key:Bool = false;
			switch(name) {
				case 'left': key = PlayState.instance.getControl('NOTE_LEFT_P');
				case 'down': key = PlayState.instance.getControl('NOTE_DOWN_P');
				case 'up': key = PlayState.instance.getControl('NOTE_UP_P');
				case 'right': key = PlayState.instance.getControl('NOTE_RIGHT_P');
				case 'accept': key = PlayState.instance.getControl('ACCEPT');
				case 'back': key = PlayState.instance.getControl('BACK');
				case 'pause': key = PlayState.instance.getControl('PAUSE');
				case 'reset': key = PlayState.instance.getControl('RESET');
				case 'space': key = FlxG.keys.justPressed.SPACE;//an extra key for convinience
				default: key = PlayState.instance.controls.justPressed(name);
			}
			return key;
		});
		Lua_helper.add_callback(lua, "keyPressed", function(?name:String = null) {
			if (PlayState.instance == null) return false;
			if (name == null) name = '';
			if (!CompatEngine.is063()) name = name.toLowerCase().trim();
			if (name.length == 0) return false;
			if (PlayState.replayMode && PlayState.instance.replayExam != null && PlayState.instance.replayExam.keyExists(name))
				return PlayState.instance.replayExam.keyPressed(name);
			var key:Bool = false;
			switch(name) {
				case 'left': key = PlayState.instance.getControl('NOTE_LEFT');
				case 'down': key = PlayState.instance.getControl('NOTE_DOWN');
				case 'up': key = PlayState.instance.getControl('NOTE_UP');
				case 'right': key = PlayState.instance.getControl('NOTE_RIGHT');
				case 'space': key = FlxG.keys.pressed.SPACE;//an extra key for convinience
				default: key = PlayState.instance.controls.pressed(name);
			}
			return key;
		});
		Lua_helper.add_callback(lua, "keyReleased", function(?name:String = null) {
			if (PlayState.instance == null) return false;
			if (name == null) name = '';
			if (!CompatEngine.is063()) name = name.toLowerCase().trim();
			if (name.length == 0) return false;
			if (PlayState.replayMode && PlayState.instance.replayExam != null && PlayState.instance.replayExam.keyExists(name))
				return PlayState.instance.replayExam.keyJustReleased(name);
			var key:Bool = false;
			switch(name) {
				case 'left': key = PlayState.instance.getControl('NOTE_LEFT_R');
				case 'down': key = PlayState.instance.getControl('NOTE_DOWN_R');
				case 'up': key = PlayState.instance.getControl('NOTE_UP_R');
				case 'right': key = PlayState.instance.getControl('NOTE_RIGHT_R');
				case 'space': key = FlxG.keys.justReleased.SPACE;//an extra key for convinience
				default: key = PlayState.instance.controls.justReleased(name);
			}
			return key;
		});
		#if MODS_ALLOWED
		addLocalCallback("getModSetting", function(saveTag:String, ?modName:String = null) {
			// 同样按调用者取 modFolder: 全局模组并存时, '最后注册的实例' 可能属于别的模组。
			var self:FunkinLua = executing != null ? executing : this;
			if(modName == null)
			{
				if(self.modFolder == null)
				{
					luaTrace('getModSetting: Argument #2 is null and script is not inside a packed Mod folder!', false, false, FlxColor.RED);
					return null;
				}
				modName = self.modFolder;
			}
			return getModSetting(saveTag, modName);
		});
		#end
		addLocalCallback("setOnScripts", function(varName:String, arg:Dynamic, ?ignoreSelf:Bool = false, ?exclusions:Array<String> = null) {
			if(exclusions == null) exclusions = [];
			if(ignoreSelf && !exclusions.contains(scriptName)) exclusions.push(scriptName);
			var state = FlxG.state;
			if (PlayState.instance != null) PlayState.instance.setOnScripts(varName, arg, exclusions);
			else if (Std.isOfType(state, MusicBeatState)) {
				var mState:MusicBeatState = cast state;
				mState.setOnHscript(varName, arg);
				mState.setOnLuas(varName, arg, exclusions);
			} else if (Std.isOfType(state, MusicBeatSubstate)) {
				var mSub:MusicBeatSubstate = cast state;
				mSub.setOnHscript(varName, arg);
				mSub.setOnLuas(varName, arg, exclusions);
			}
		});
		addLocalCallback("setOnHScript", function(varName:String, arg:Dynamic, ?ignoreSelf:Bool = false, ?exclusions:Array<String> = null) {
			if(exclusions == null) exclusions = [];
			if(ignoreSelf && !exclusions.contains(scriptName)) exclusions.push(scriptName);
			var state = FlxG.state;
			if (PlayState.instance != null) PlayState.instance.setOnHScript(varName, arg, exclusions);
			else if (Std.isOfType(state, MusicBeatState)) cast(state, MusicBeatState).setOnHscript(varName, arg);
			else if (Std.isOfType(state, MusicBeatSubstate)) cast(state, MusicBeatSubstate).setOnHscript(varName, arg);
		});
		addLocalCallback("setOnLuas", function(varName:String, arg:Dynamic, ?ignoreSelf:Bool = false, ?exclusions:Array<String> = null) {
			if(exclusions == null) exclusions = [];
			if(ignoreSelf && !exclusions.contains(scriptName)) exclusions.push(scriptName);
			var state = FlxG.state;
			if (PlayState.instance != null) PlayState.instance.setOnLuas(varName, arg, exclusions);
			else if (Std.isOfType(state, MusicBeatState)) cast(state, MusicBeatState).setOnLuas(varName, arg, exclusions);
			else if (Std.isOfType(state, MusicBeatSubstate)) cast(state, MusicBeatSubstate).setOnLuas(varName, arg, exclusions);
		});

		addLocalCallback("callOnScripts", function(funcName:String, ?args:Array<Dynamic> = null, ?ignoreStops=false, ?ignoreSelf:Bool = true, ?excludeScripts:Array<String> = null, ?excludeValues:Array<Dynamic> = null) {
			if(excludeScripts == null) excludeScripts = [];
			if(ignoreSelf && !excludeScripts.contains(scriptName)) excludeScripts.push(scriptName);
			callOnStateScripts(funcName, args, ignoreStops, excludeScripts, excludeValues);
			return true;
		});
		addLocalCallback("callOnLuas", function(funcName:String, ?args:Array<Dynamic> = null, ?ignoreStops=false, ?ignoreSelf:Bool = true, ?excludeScripts:Array<String> = null, ?excludeValues:Array<Dynamic> = null) {
			if(excludeScripts == null) excludeScripts = [];
			if(ignoreSelf && !excludeScripts.contains(scriptName)) excludeScripts.push(scriptName);
			callOnStateLuas(funcName, args, ignoreStops, excludeScripts, excludeValues);
			return true;
		});
		addLocalCallback("callOnHScript", function(funcName:String, ?args:Array<Dynamic> = null, ?ignoreStops=false, ?ignoreSelf:Bool = true, ?excludeScripts:Array<String> = null, ?excludeValues:Array<Dynamic> = null) {
			if(excludeScripts == null) excludeScripts = [];
			if(ignoreSelf && !excludeScripts.contains(scriptName)) excludeScripts.push(scriptName);
			// callOnHScript should only call hscript, not lua
			var state = FlxG.state;
			if (PlayState.instance != null) PlayState.instance.callOnHScript(funcName, args, ignoreStops, excludeScripts, excludeValues);
			else if (Std.isOfType(state, MusicBeatState)) cast(state, MusicBeatState).callOnHscript(funcName, args, ignoreStops, excludeScripts);
			else if (Std.isOfType(state, MusicBeatSubstate)) cast(state, MusicBeatSubstate).callOnHscript(funcName, args, ignoreStops, excludeScripts);
			return true;
		});

		// 0.7.3+/1.0.4: setVar / getVar / removeVar（操作 MusicBeatState.variables）
		// setVar/getVar/removeVar (0.7.3+) — operate on MusicBeatState.variables
		Lua_helper.add_callback(lua, "setVar", function(varName:String, value:Dynamic) {
			var vars = getStateVars();
			if (vars != null) vars.set(varName, value);
			return value;
		});
		Lua_helper.add_callback(lua, "getVar", function(varName:String) {
			var vars = getStateVars();
			return Int64Util.toScript((vars != null) ? vars.get(varName) : null);
		});
		Lua_helper.add_callback(lua, "removeVar", function(varName:String) {
			var vars = getStateVars();
			if (vars != null && vars.exists(varName)) {
				vars.remove(varName);
				return true;
			}
			return false;
		});


		Lua_helper.add_callback(lua, "addCharacterToList", function(name:String, type:String) {
			var charType:Int = 0;
			switch(type.toLowerCase()) {
				case 'dad': charType = 1;
				case 'gf' | 'girlfriend': charType = 2;
			}
			PlayState.instance.addCharacterToList(name, charType);
		});
		Lua_helper.add_callback(lua, "precacheImage", function(name:String, ?allowGPU:Bool = true) {
			Paths.returnGraphic(name);
		});
		Lua_helper.add_callback(lua, "precacheSound", function(name:String) {
			CoolUtil.precacheSound(name);
		});
		Lua_helper.add_callback(lua, "precacheMusic", function(name:String) {
			CoolUtil.precacheMusic(name);
		});
		Lua_helper.add_callback(lua, "triggerEvent", function(name:String, ?arg1:Dynamic = null, ?arg2:Dynamic = null) {
			// 1.0.4: 三个参数都可省略，缺省视为空串。
			var value1:String = (arg1 == null) ? '' : Std.string(arg1);
			var value2:String = (arg2 == null) ? '' : Std.string(arg2);
			PlayState.instance.triggerEventNote(name, value1, value2);
			//trace('Triggered event: ' + name + ', ' + value1 + ', ' + value2);
			return true;
		});

		Lua_helper.add_callback(lua, "startCountdown", function() {
			PlayState.instance.startCountdown();
			return true;
		});
		Lua_helper.add_callback(lua, "endSong", function() {
			PlayState.instance.KillNotes();
			PlayState.instance.endSong();
			return true;
		});
		Lua_helper.add_callback(lua, "restartSong", function(?skipTransition:Bool = false) {
			PlayState.instance.persistentUpdate = false;
			PauseSubState.restartSong(skipTransition);
			return true;
		});
		Lua_helper.add_callback(lua, "exitSong", function(?skipTransition:Bool = false) {
			if(skipTransition)
			{
				FlxTransitionableState.skipNextTransIn = true;
				FlxTransitionableState.skipNextTransOut = true;
			}

			PlayState.cancelMusicFadeTween();
			CustomFadeTransition.nextCamera = PlayState.instance.camOther;
			if(FlxTransitionableState.skipNextTransIn)
				CustomFadeTransition.nextCamera = null;

			if(PlayState.isStoryMode)
				MusicBeatState.switchState(new StoryMenuState());
			else
				MusicBeatState.switchState(new FreeplayState());

			FlxG.sound.playMusic(Paths.music('freakyMenu'));
			PlayState.changedDifficulty = false;
			PlayState.chartingMode = false;
			PlayState.instance.transitioning = true;
			WeekData.loadTheFirstEnabledMod();
			return true;
		});
		Lua_helper.add_callback(lua, "getSongPosition", function() {
			return Conductor.songPosition;
		});

		Lua_helper.add_callback(lua, "getCharacterX", function(type:String) {
			switch(type.toLowerCase()) {
				case 'dad' | 'opponent':
					return PlayState.instance.dadGroup.x;
				case 'gf' | 'girlfriend':
					return PlayState.instance.gfGroup.x;
				default:
					return PlayState.instance.boyfriendGroup.x;
			}
		});
		Lua_helper.add_callback(lua, "setCharacterX", function(type:String, value:Float) {
			switch(type.toLowerCase()) {
				case 'dad' | 'opponent':
					PlayState.instance.dadGroup.x = value;
				case 'gf' | 'girlfriend':
					PlayState.instance.gfGroup.x = value;
				default:
					PlayState.instance.boyfriendGroup.x = value;
			}
		});
		Lua_helper.add_callback(lua, "getCharacterY", function(type:String) {
			switch(type.toLowerCase()) {
				case 'dad' | 'opponent':
					return PlayState.instance.dadGroup.y;
				case 'gf' | 'girlfriend':
					return PlayState.instance.gfGroup.y;
				default:
					return PlayState.instance.boyfriendGroup.y;
			}
		});
		Lua_helper.add_callback(lua, "setCharacterY", function(type:String, value:Float) {
			switch(type.toLowerCase()) {
				case 'dad' | 'opponent':
					PlayState.instance.dadGroup.y = value;
				case 'gf' | 'girlfriend':
					PlayState.instance.gfGroup.y = value;
				default:
					PlayState.instance.boyfriendGroup.y = value;
			}
		});
		Lua_helper.add_callback(lua, "cameraSetTarget", function(target:String) {
			var isDad:Bool = false;
			if(target == 'dad') {
				isDad = true;
			}
			PlayState.instance.moveCamera(isDad);
			return isDad;
		});

		// 1.0.4 相机滚动/跟随点函数（0.6.3/0.7.3 没有，属于 1.0.4 新增）
		// 1.0.4-only camera scroll/follow-point functions
		Lua_helper.add_callback(lua, "setCameraScroll", function(x:Float, y:Float) FlxG.camera.scroll.set(x - FlxG.width / 2, y - FlxG.height / 2));
		Lua_helper.add_callback(lua, "setCameraFollowPoint", function(x:Float, y:Float) {
			if (PlayState.instance != null && PlayState.instance.camFollow != null)
				PlayState.instance.camFollow.set(x, y);
		});
		Lua_helper.add_callback(lua, "addCameraScroll", function(?x:Float = 0, ?y:Float = 0) FlxG.camera.scroll.add(x, y));
		Lua_helper.add_callback(lua, "addCameraFollowPoint", function(?x:Float = 0, ?y:Float = 0) {
			if (PlayState.instance != null && PlayState.instance.camFollow != null)
			{
				PlayState.instance.camFollow.x += x;
				PlayState.instance.camFollow.y += y;
			}
		});
		Lua_helper.add_callback(lua, "getCameraScrollX", function() return FlxG.camera.scroll.x + FlxG.width / 2);
		Lua_helper.add_callback(lua, "getCameraScrollY", function() return FlxG.camera.scroll.y + FlxG.height / 2);
		Lua_helper.add_callback(lua, "getCameraFollowX", function() {
			return (PlayState.instance != null && PlayState.instance.camFollow != null) ? PlayState.instance.camFollow.x : 0;
		});
		Lua_helper.add_callback(lua, "getCameraFollowY", function() {
			return (PlayState.instance != null && PlayState.instance.camFollow != null) ? PlayState.instance.camFollow.y : 0;
		});

		Lua_helper.add_callback(lua, "cameraShake", function(camera:String, intensity:Float, duration:Float) {
			cameraFromString(camera).shake(intensity, duration);
		});

		Lua_helper.add_callback(lua, "cameraFlash", function(camera:String, color:String, duration:Float,forced:Bool) {
			var colorNum:Int = safeColor(color);
			cameraFromString(camera).flash(colorNum, duration,null,forced);
		});
		// The 5th argument is Psych 1.0.4's (?fadeOut, H-Slice has the same): it is handed straight to
		// FlxCamera.fade() as its FadeIn flag, so true means "the colour is already covering the
		// screen and fades away over duration" while the default false means "fade out to it".
		// 0.6.3/0.7.3 only ever had 4 arguments and were hardcoded to false, which inverted every
		// 5-argument script: ampho.lua's cameraFade('hud','000000', 20, true, true) is meant to be a
		// 20s reveal from the black frame its onCreate sets up, and instead darkened the screen to
		// black over 20s. Default false keeps 4-argument scripts byte-for-byte unchanged.
		// (Upstream names it fadeOut even though it is passed as FadeIn -- kept for compatibility.)
		Lua_helper.add_callback(lua, "cameraFade", function(camera:String, color:String, duration:Float,forced:Bool, ?fadeOut:Bool = false) {
			var colorNum:Int = safeColor(color);
			cameraFromString(camera).fade(colorNum, duration,fadeOut,null,forced);
		});
		Lua_helper.add_callback(lua, "setRatingPercent", function(value:Float) {
			PlayState.instance.ratingPercent = value;
		});
		Lua_helper.add_callback(lua, "setRatingName", function(value:String) {
			PlayState.instance.ratingName = value;
		});
		Lua_helper.add_callback(lua, "setRatingFC", function(value:String) {
			PlayState.instance.ratingFC = value;
		});
		Lua_helper.add_callback(lua, "updateScoreText", function() {
			if (PlayState.instance != null)
				PlayState.instance.updateScore();
		});
		Lua_helper.add_callback(lua, "getMouseX", function(?camera:String = null) {
			if(camera == null || camera.length == 0) camera = CompatEngine.defaultMouseCamera();
			var cam:FlxCamera = cameraFromString(camera);
			return FlxG.mouse.getScreenPosition(cam).x;
		});
		Lua_helper.add_callback(lua, "getMouseY", function(?camera:String = null) {
			if(camera == null || camera.length == 0) camera = CompatEngine.defaultMouseCamera();
			var cam:FlxCamera = cameraFromString(camera);
			return FlxG.mouse.getScreenPosition(cam).y;
		});

		Lua_helper.add_callback(lua, "getMidpointX", function(variable:String) {
			var killMe:Array<String> = splitPropertyPath(variable);
			var obj:FlxSprite = getObjectDirectly(killMe[0]);
			if(killMe.length > 1) {
				obj = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
			}
			if(obj != null) return obj.getMidpoint().x;

			return 0;
		});
		Lua_helper.add_callback(lua, "getMidpointY", function(variable:String) {
			var killMe:Array<String> = splitPropertyPath(variable);
			var obj:FlxSprite = getObjectDirectly(killMe[0]);
			if(killMe.length > 1) {
				obj = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
			}
			if(obj != null) return obj.getMidpoint().y;

			return 0;
		});
		Lua_helper.add_callback(lua, "getGraphicMidpointX", function(variable:String) {
			var killMe:Array<String> = splitPropertyPath(variable);
			var obj:FlxSprite = getObjectDirectly(killMe[0]);
			if(killMe.length > 1) {
				obj = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
			}
			if(obj != null) return obj.getGraphicMidpoint().x;

			return 0;
		});
		Lua_helper.add_callback(lua, "getGraphicMidpointY", function(variable:String) {
			var killMe:Array<String> = splitPropertyPath(variable);
			var obj:FlxSprite = getObjectDirectly(killMe[0]);
			if(killMe.length > 1) {
				obj = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
			}
			if(obj != null) return obj.getGraphicMidpoint().y;

			return 0;
		});
		Lua_helper.add_callback(lua, "getScreenPositionX", function(variable:String, ?camera:String = null) {
			var killMe:Array<String> = splitPropertyPath(variable);
			var obj:FlxSprite = getObjectDirectly(killMe[0]);
			if(killMe.length > 1) {
				obj = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
			}
			if(obj != null) return obj.getScreenPosition(cameraFromString(camera)).x;

			return 0;
		});
		Lua_helper.add_callback(lua, "getScreenPositionY", function(variable:String, ?camera:String = null) {
			var killMe:Array<String> = splitPropertyPath(variable);
			var obj:FlxSprite = getObjectDirectly(killMe[0]);
			if(killMe.length > 1) {
				obj = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
			}
			if(obj != null) return obj.getScreenPosition(cameraFromString(camera)).y;

			return 0;
		});
		Lua_helper.add_callback(lua, "characterDance", function(character:String) {
			switch(character.toLowerCase()) {
				case 'dad': PlayState.instance.dad.dance();
				case 'gf' | 'girlfriend': if(PlayState.instance.gf != null) PlayState.instance.gf.dance();
				default: PlayState.instance.boyfriend.dance();
			}
		});

		Lua_helper.add_callback(lua, "makeLuaSprite", function(tag:String, ?image:String = null, ?x:Float = 0, ?y:Float = 0) {
			if(tag == null) return;
			tag = tag.replace('.', '');
			resetSpriteTag(tag);
			var leSprite:ModchartSprite = new ModchartSprite(x, y);
			if(image != null && image.length > 0)
			{
				// 单个贴图缺失不应中断整个脚本，保留空白 sprite 继续执行。
				try { leSprite.loadGraphic(Paths.image(image)); } catch(e:Dynamic) {}
			}
			var sprites = getStateModchartSprites();
			if(sprites != null) sprites.set(tag, leSprite);
			leSprite.active = true;
		});
		Lua_helper.add_callback(lua, "makeAnimatedLuaSprite", function(tag:String, ?image:String = null, ?x:Float = 0, ?y:Float = 0, ?spriteType:String = null) {
			// 1.0.4: spriteType 默认 'auto'(自动判定图集格式); 0.6.3/0.7.3 仍为 'sparrow'。
			if(spriteType == null || spriteType.length == 0) spriteType = CompatEngine.defaultSpriteType();
			if(tag == null) return;
			tag = tag.replace('.', '');
			resetSpriteTag(tag);
			var leSprite:ModchartSprite = new ModchartSprite(x, y);

			// 单个图集/贴图缺失不应中断整个脚本，保留空白 sprite 继续执行。
			try { loadFrames(leSprite, image, spriteType); } catch(e:Dynamic) {}
			var sprites = getStateModchartSprites();
			if(sprites != null) sprites.set(tag, leSprite);
		});

		Lua_helper.add_callback(lua, "makeGraphic", function(obj:String, width:Int = 256, height:Int = 256, color:String = 'FFFFFF') {
			var colorNum:Int = safeColor(color);

			var spr:FlxSprite = PlayState.instance.getLuaObject(obj,false);
			if(spr!=null) {
				PlayState.instance.getLuaObject(obj,false).makeGraphic(width, height, colorNum);
				return;
			}

			var object:FlxSprite = Reflect.getProperty(getInstance(), obj);
			if(object != null) {
				object.makeGraphic(width, height, colorNum);
			}
		});
		Lua_helper.add_callback(lua, "addAnimationByPrefix", function(obj:String, name:String, prefix:String, framerate:Float = 24, loop:Bool = true) {
			if(PlayState.instance.getLuaObject(obj,false)!=null) {
				var cock:FlxSprite = PlayState.instance.getLuaObject(obj,false);
				cock.animation.addByPrefix(name, prefix, safeInt(framerate), loop);
				if(cock.animation.curAnim == null) {
					cock.animation.play(name, true);
				}
				return;
			}

			var cock:FlxSprite = Reflect.getProperty(getInstance(), obj);
			if(cock != null) {
				cock.animation.addByPrefix(name, prefix, safeInt(framerate), loop);
				if(cock.animation.curAnim == null) {
					cock.animation.play(name, true);
				}
			}
		});

		// 1.0.4: frames 参数放宽为 Any —— 既接受 {0,1,2} 这样的索引数组，也接受
		// '0,1,2' 逗号字符串；帧率放宽为 Float。旧行为（数组）完全保留。
		Lua_helper.add_callback(lua, "addAnimation", function(obj:String, name:String, frames:Any, framerate:Float = 24, loop:Bool = true) {
			var indices:Array<Int> = normalizeFrameIndices(frames);
			if(PlayState.instance.getLuaObject(obj,false)!=null) {
				var cock:FlxSprite = PlayState.instance.getLuaObject(obj,false);
				cock.animation.add(name, indices, framerate, loop);
				if(cock.animation.curAnim == null) {
					cock.animation.play(name, true);
				}
				return;
			}

			var cock:FlxSprite = Reflect.getProperty(getInstance(), obj);
			if(cock != null) {
				cock.animation.add(name, indices, framerate, loop);
				if(cock.animation.curAnim == null) {
					cock.animation.play(name, true);
				}
			}
		});

		Lua_helper.add_callback(lua, "addAnimationByIndices", function(obj:String, name:String, prefix:String, indices:Any, framerate:Float = 24, loop:Bool = false) {
			// 注意: Lua 数字经过 Convert.fromLua 是 Float, 所以不能把 Lua 数组硬 cast 成
			// Array<Int>(cpp 上是不同的运行时类型)。addAnimByIndices 内部统一走
			// normalizeFrameIndices 安全转换。
			return addAnimByIndices(obj, name, prefix, indices, framerate, loop);
		});
		Lua_helper.add_callback(lua, "addAnimationByIndicesLoop", function(obj:String, name:String, prefix:String, indices:String, framerate:Float = 24) {
			luaTrace("addAnimationByIndicesLoop is deprecated! Use addAnimationByIndices instead", false, true);
			return addAnimByIndices(obj, name, prefix, indices, framerate, true);
		});
		

		Lua_helper.add_callback(lua, "playAnim", function(obj:String, name:String, forced:Bool = false, ?reverse:Bool = false, ?startFrame:Int = 0)
		{
			var luaObj:FlxSprite = PlayState.instance.getLuaObject(obj, false);
			if(luaObj != null)
			{
				if(Std.isOfType(luaObj, Character))
				{
					var char:Character = cast luaObj;
					if(char.hasAnimation(name)) char.playAnim(name, forced, reverse, startFrame);
				}
				else if(Std.isOfType(luaObj, ModchartAnimateSprite))
				{
					var animSpr:ModchartAnimateSprite = cast luaObj;
					animSpr.playAnim(name, forced, reverse, startFrame);
				}
				else if(luaObj.animation.getByName(name) != null)
				{
					luaObj.animation.play(name, forced, reverse, startFrame);
					if(Std.isOfType(luaObj, ModchartSprite))
					{
						var modSpr:ModchartSprite = cast luaObj;
						var daOffset = modSpr.animOffsets.get(name);
						if (modSpr.animOffsets.exists(name))
						{
							modSpr.offset.set(daOffset[0], daOffset[1]);
						}
					}
				}
				return true;
			}

			var spr:FlxSprite = Reflect.getProperty(getInstance(), obj);
			if(spr != null)
			{
				if(Std.isOfType(spr, Character))
				{
					var char:Character = cast spr;
					if(char.hasAnimation(name)) char.playAnim(name, forced, reverse, startFrame);
				}
				else if(Std.isOfType(spr, ModchartAnimateSprite))
				{
					var animSpr:ModchartAnimateSprite = cast spr;
					animSpr.playAnim(name, forced, reverse, startFrame);
				}
				else if(spr.animation.getByName(name) != null)
				{
					spr.animation.play(name, forced, reverse, startFrame);
				}
				return true;
			}
			return false;
		});
		Lua_helper.add_callback(lua, "addOffset", function(obj:String, anim:String, x:Float, y:Float) {
			var sprites = getStateModchartSprites();
			if(sprites != null && sprites.exists(obj)) {
				sprites.get(obj).animOffsets.set(anim, [x, y]);
				return true;
			}

			// 0.7.3/1.0.4: FlxAnimate 精灵也带 animOffsets (存在 variables 里)。
			var vars = getStateVars();
			if(vars != null && vars.exists(obj)) {
				var luaObj:Dynamic = vars.get(obj);
				if(Std.isOfType(luaObj, ModchartSprite)) {
					(cast luaObj:ModchartSprite).animOffsets.set(anim, [x, y]);
					return true;
				}
				#if flxanimate
				if(Std.isOfType(luaObj, ModchartAnimateSprite)) {
					(cast luaObj:ModchartAnimateSprite).animOffsets.set(anim, [x, y]);
					return true;
				}
				#end
			}

			var char:Character = Reflect.getProperty(getInstance(), obj);
			if(char != null) {
				char.addOffset(anim, x, y);
				return true;
			}
			return false;
		});

		Lua_helper.add_callback(lua, "setScrollFactor", function(obj:String, scrollX:Float, scrollY:Float) {
			if(PlayState.instance.getLuaObject(obj,false)!=null) {
				PlayState.instance.getLuaObject(obj,false).scrollFactor.set(scrollX, scrollY);
				return;
			}

			var object:FlxObject = Reflect.getProperty(getInstance(), obj);
			if(object != null) {
				object.scrollFactor.set(scrollX, scrollY);
			}
		});
		Lua_helper.add_callback(lua, "addLuaSprite", function(tag:String, front:Bool = false) {
			// 0.7.3: modchartSprites 或 variables; 1.0.4: variables (其中就有 FlxAnimate 精灵)。
			// SE 的 makeFlxAnimateSprite 把精灵存在 stateVars, 所以专用 map 找不到时必须回退。
			var shit:FlxSprite = null;
			var sprites = getStateModchartSprites();
			if(sprites != null && sprites.exists(tag))
				shit = sprites.get(tag);
			else
			{
				var vars = getStateVars();
				if(vars != null && vars.exists(tag))
				{
					var maybeSprite:Dynamic = vars.get(tag);
					if(Std.isOfType(maybeSprite, FlxSprite)) shit = cast maybeSprite;
				}
			}
			if(shit == null) return;

			var wasAdded:Bool = false;
			if(Std.isOfType(shit, ModchartSprite))
				wasAdded = (cast shit:ModchartSprite).wasAdded;
			#if flxanimate
			else if(Std.isOfType(shit, ModchartAnimateSprite))
				wasAdded = (cast shit:ModchartAnimateSprite).wasAdded;
			#end
			else
				wasAdded = getTargetInstance().members.indexOf(shit) >= 0;

			// Same reason as setSpriteShader: an added sprite with no frame at all is never drawn
			// (and flixel's own safety net, checkEmptyFrame()'s flixel logo, is not in this build).
			ensureSpriteFrame(shit);
			if(!wasAdded) {
				if(front) {
					getTargetInstance().add(shit);
				} else {
					// PlayState-specific: insert among character groups
					if(PlayState.instance != null && !PlayState.instance.isDead) {
						var position:Int = PlayState.instance.members.indexOf(PlayState.instance.gfGroup);
						if(PlayState.instance.members.indexOf(PlayState.instance.boyfriendGroup) < position) {
							position = PlayState.instance.members.indexOf(PlayState.instance.boyfriendGroup);
						} else if(PlayState.instance.members.indexOf(PlayState.instance.dadGroup) < position) {
							position = PlayState.instance.members.indexOf(PlayState.instance.dadGroup);
						}
						PlayState.instance.insert(position, shit);
					} else if(PlayState.instance != null && PlayState.instance.isDead) {
						GameOverSubstate.instance.insert(GameOverSubstate.instance.members.indexOf(GameOverSubstate.instance.boyfriend), shit);
					} else {
						getTargetInstance().add(shit);
					}
				}
				if(Std.isOfType(shit, ModchartSprite))
					(cast shit:ModchartSprite).wasAdded = true;
				#if flxanimate
				else if(Std.isOfType(shit, ModchartAnimateSprite))
					(cast shit:ModchartAnimateSprite).wasAdded = true;
				#end
			}
		});
		Lua_helper.add_callback(lua, "setGraphicSize", function(obj:String, x:Float, y:Float = 0, updateHitbox:Bool = true) {
			if(PlayState.instance.getLuaObject(obj)!=null) {
				var shit:FlxSprite = PlayState.instance.getLuaObject(obj);
				shit.setGraphicSize(safeInt(x), safeInt(y));
				if(updateHitbox) shit.updateHitbox();
				return;
			}

			var killMe:Array<String> = splitPropertyPath(obj);
			var poop:FlxSprite = getObjectDirectly(killMe[0]);
			if(killMe.length > 1) {
				poop = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
			}

			if(poop != null) {
				poop.setGraphicSize(safeInt(x), safeInt(y));
				if(updateHitbox) poop.updateHitbox();
				return;
			}
			luaTrace('setGraphicSize: Couldnt find object: ' + obj, false, false, FlxColor.RED);
		});
		Lua_helper.add_callback(lua, "scaleObject", function(obj:String, x:Float, y:Float, updateHitbox:Bool = true) {
			if(PlayState.instance.getLuaObject(obj)!=null) {
				var shit:FlxSprite = PlayState.instance.getLuaObject(obj);
				shit.scale.set(x, y);
				if(updateHitbox) shit.updateHitbox();
				return;
			}

			var killMe:Array<String> = splitPropertyPath(obj);
			var poop:FlxSprite = getObjectDirectly(killMe[0]);
			if(killMe.length > 1) {
				poop = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
			}

			if(poop != null) {
				poop.scale.set(x, y);
				if(updateHitbox) poop.updateHitbox();
				return;
			}
			luaTrace('scaleObject: Couldnt find object: ' + obj, false, false, FlxColor.RED);
		});
		Lua_helper.add_callback(lua, "updateHitbox", function(obj:String) {
			if(PlayState.instance.getLuaObject(obj)!=null) {
				var shit:FlxSprite = PlayState.instance.getLuaObject(obj);
				shit.updateHitbox();
				return;
			}

			var poop:FlxSprite = Reflect.getProperty(getInstance(), obj);
			if(poop != null) {
				poop.updateHitbox();
				return;
			}
			luaTrace('updateHitbox: Couldnt find object: ' + obj, false, false, FlxColor.RED);
		});
		Lua_helper.add_callback(lua, "updateHitboxFromGroup", function(group:String, index:Int) {
			if(Std.isOfType(Reflect.getProperty(getInstance(), group), FlxTypedGroup)) {
				Reflect.getProperty(getInstance(), group).members[index].updateHitbox();
				return;
			}
			Reflect.getProperty(getInstance(), group)[index].updateHitbox();
		});

		Lua_helper.add_callback(lua, "removeLuaSprite", function(tag:String, destroy:Bool = true, ?group:String = null) {
			// 与 addLuaSprite 对称: 0.7.3/1.0.4 的 variables 里也可能是 FlxAnimate 精灵。
			var sprites = getStateModchartSprites();
			var pee:FlxSprite = null;
			var fromVars:Bool = false;
			if(sprites != null && sprites.exists(tag)) {
				pee = sprites.get(tag);
			} else {
				var vars = getStateVars();
				if(vars != null && vars.exists(tag)) {
					var maybeSprite:Dynamic = vars.get(tag);
					if(Std.isOfType(maybeSprite, FlxSprite)) {
						pee = cast maybeSprite;
						fromVars = true;
					}
				}
			}
			if(pee == null) return;

			if(destroy) {
				pee.kill();
			}

			var wasAdded:Bool = false;
			if(Std.isOfType(pee, ModchartSprite))
				wasAdded = (cast pee:ModchartSprite).wasAdded;
			#if flxanimate
			else if(Std.isOfType(pee, ModchartAnimateSprite))
				wasAdded = (cast pee:ModchartAnimateSprite).wasAdded;
			#end
			else
				wasAdded = getTargetInstance().members.indexOf(pee) >= 0;

			if(wasAdded) {
				getTargetInstance().remove(pee, true);
				if(Std.isOfType(pee, ModchartSprite))
					(cast pee:ModchartSprite).wasAdded = false;
				#if flxanimate
				else if(Std.isOfType(pee, ModchartAnimateSprite))
					(cast pee:ModchartAnimateSprite).wasAdded = false;
				#end
			}

			if(destroy) {
				pee.destroy();
				if(!fromVars && sprites != null) sprites.remove(tag);
				if(fromVars) {
					var vars2 = getStateVars();
					if(vars2 != null) vars2.remove(tag);
				}
				if(PlayState.instance != null) PlayState.instance.wiggleMap.remove(tag);
			}
		});

		Lua_helper.add_callback(lua, "luaSpriteExists", function(tag:String) {
			return luaSpriteExists(tag);
		});
		// 容错别名: 少数模组写成 doesLuaSpriteExist(...)。0.6.3/0.7.3/1.0.4 都没有这个名字,
		// 所以只在引擎这边补一个别名 —— 少传/写错名字的脚本以前会一直报
		// "attempt to call global 'doesLuaSpriteExist' (a nil value)" 并让整段逻辑失效。
		Lua_helper.add_callback(lua, "doesLuaSpriteExist", function(tag:String) {
			return luaSpriteExists(tag);
		});
		Lua_helper.add_callback(lua, "doesLuaTextExist", function(tag:String) {
			var texts = getStateModchartTexts();
			return texts != null && texts.exists(tag);
		});
		Lua_helper.add_callback(lua, "luaTextExists", function(tag:String) {
			var texts = getStateModchartTexts();
			return texts != null && texts.exists(tag);
		});
		Lua_helper.add_callback(lua, "luaSoundExists", function(tag:String) {
			var sounds = getStateModchartSounds();
			return sounds != null && sounds.exists(tag);
		});

		Lua_helper.add_callback(lua, "setHealthBarColors", function(leftHex:String, rightHex:String) {
			var left:FlxColor = safeColor(leftHex);
			var right:FlxColor = safeColor(rightHex);

			if (CompatEngine.compatMode()) {
				PlayState.instance.healthBar.setColors(left, right);
			} else {
				PlayState.instance.healthBar.createFilledBar(left, right);
				PlayState.instance.healthBar.updateBar();
			}
		});

		Lua_helper.add_callback(lua, "setTimeBarColors", function(leftHex:String, rightHex:String) {
			var left:FlxColor = safeColor(leftHex);
			var right:FlxColor = safeColor(rightHex);

			if (CompatEngine.compatMode()) {
				PlayState.instance.timeBar.setColors(left, right);
			} else {
				PlayState.instance.timeBar.createFilledBar(right, left);
				PlayState.instance.timeBar.updateBar();
			}
		});

		Lua_helper.add_callback(lua, "setObjectCamera", function(obj:String, ?camera:String = null) {
			if(camera == null || camera.length == 0) camera = CompatEngine.defaultCamera();
			/*if(PlayState.instance.modchartSprites.exists(obj)) {
				PlayState.instance.modchartSprites.get(obj).cameras = [cameraFromString(camera)];
				return true;
			}
			else if(PlayState.instance.modchartTexts.exists(obj)) {
				PlayState.instance.modchartTexts.get(obj).cameras = [cameraFromString(camera)];
				return true;
			}*/
			var real = PlayState.instance.getLuaObject(obj);
			if(real!=null){
				real.cameras = [cameraFromString(camera)];
				return true;
			}

			var killMe:Array<String> = splitPropertyPath(obj);
			var object:FlxSprite = getObjectDirectly(killMe[0]);
			if(killMe.length > 1) {
				object = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
			}

			if(object != null) {
				object.cameras = [cameraFromString(camera)];
				return true;
			}
			luaTrace("setObjectCamera: Object " + obj + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "setBlendMode", function(obj:String, blend:String = '') {
			var real = PlayState.instance.getLuaObject(obj);
			if(real!=null) {
				real.blend = blendModeFromString(blend);
				return true;
			}

			var killMe:Array<String> = splitPropertyPath(obj);
			var spr:FlxSprite = getObjectDirectly(killMe[0]);
			if(killMe.length > 1) {
				spr = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
			}

			if(spr != null) {
				spr.blend = blendModeFromString(blend);
				return true;
			}
			luaTrace("setBlendMode: Object " + obj + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "screenCenter", function(obj:String, pos:String = 'xy') {
			var spr:FlxSprite = PlayState.instance.getLuaObject(obj);

			if(spr==null){
				var killMe:Array<String> = splitPropertyPath(obj);
				spr = getObjectDirectly(killMe[0]);
				if(killMe.length > 1) {
					spr = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
				}
			}

			if(spr != null)
			{
				switch(pos.trim().toLowerCase())
				{
					case 'x':
						spr.screenCenter(X);
						return;
					case 'y':
						spr.screenCenter(Y);
						return;
					default:
						spr.screenCenter(XY);
						return;
				}
			}
			luaTrace("screenCenter: Object " + obj + " doesn't exist!", false, false, FlxColor.RED);
		});
		Lua_helper.add_callback(lua, "objectsOverlap", function(obj1:String, obj2:String) {
			var namesArray:Array<String> = [obj1, obj2];
			var objectsArray:Array<FlxSprite> = [];
			for (i in 0...namesArray.length)
			{
				var real = PlayState.instance.getLuaObject(namesArray[i]);
				if(real!=null) {
					objectsArray.push(real);
				} else {
					objectsArray.push(Reflect.getProperty(getInstance(), namesArray[i]));
				}
			}

			if(!objectsArray.contains(null) && FlxG.overlap(objectsArray[0], objectsArray[1]))
			{
				return true;
			}
			return false;
		});
		Lua_helper.add_callback(lua, "getPixelColor", function(obj:String, x:Int, y:Int) {
			var killMe:Array<String> = splitPropertyPath(obj);
			var spr:FlxSprite = getObjectDirectly(killMe[0]);
			if(killMe.length > 1) {
				spr = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
			}

			if(spr != null)
			{
				if(spr.framePixels != null) spr.framePixels.getPixel32(x, y);
				return spr.pixels.getPixel32(x, y);
			}
			return 0;
		});
		Lua_helper.add_callback(lua, "getRandomInt", function(min:Int, max:Int = FlxMath.MAX_VALUE_INT, exclude:String = '') {
			var excludeArray:Array<String> = exclude.split(',');
			var toExclude:Array<Int> = [];
			for (i in 0...excludeArray.length)
			{
				if (exclude == '' && CompatEngine.compatMode()) break;
				toExclude.push(Std.parseInt(excludeArray[i].trim()));
			}
			return FlxG.random.int(min, max, toExclude);
		});
		Lua_helper.add_callback(lua, "getRandomFloat", function(min:Float, max:Float = 1, exclude:String = '') {
			var excludeArray:Array<String> = exclude.split(',');
			var toExclude:Array<Float> = [];
			for (i in 0...excludeArray.length)
			{
				if (exclude == '' && CompatEngine.compatMode()) break;
				toExclude.push(Std.parseFloat(excludeArray[i].trim()));
			}
			return FlxG.random.float(min, max, toExclude);
		});
		Lua_helper.add_callback(lua, "getRandomBool", function(chance:Float = 50) {
			return FlxG.random.bool(chance);
		});
		Lua_helper.add_callback(lua, "startDialogue", function(dialogueFile:String, music:String = null) {
			var path:String;
			#if MODS_ALLOWED
			path = Paths.modsJson(Paths.formatToSongPath(PlayState.SONG.song) + '/' + dialogueFile);
			if(!FileSystem.exists(path))
			#end
				path = Paths.json(Paths.formatToSongPath(PlayState.SONG.song) + '/' + dialogueFile);

			luaTrace('startDialogue: Trying to load dialogue: ' + path);

			#if MODS_ALLOWED
			if(FileSystem.exists(path))
			#else
			if(Assets.exists(path))
			#end
			{
				var shit:DialogueFile = DialogueBoxPsych.parseDialogue(path);
				if(shit.dialogue.length > 0) {
					PlayState.instance.startDialogue(shit, music);
					luaTrace('startDialogue: Successfully loaded dialogue', false, false, FlxColor.GREEN);
					return true;
				} else {
					luaTrace('startDialogue: Your dialogue file is badly formatted!', false, false, FlxColor.RED);
				}
			} else {
				luaTrace('startDialogue: Dialogue file not found', false, false, FlxColor.RED);
				if(PlayState.instance.endingSong) {
					PlayState.instance.endSong();
				} else {
					PlayState.instance.startCountdown();
				}
			}
			return false;
		});
		// 1.0.4: startVideo 支持完整参数 (canSkip / forMidSong / shouldLoop / playOnLoad)。
		Lua_helper.add_callback(lua, "startVideo", function(videoFile:String, ?canSkip:Bool = true, ?forMidSong:Bool = false, ?shouldLoop:Bool = false, ?playOnLoad:Bool = true) {
			#if VIDEOS_ALLOWED
			if(FileSystem.exists(Paths.video(videoFile))) {
				// 1.0.4: 新调用先清掉旧 videoCutscene，并保存 startVideo 的返回值。
				// 0.6.3 / 0.7.3 保持原来只调用的写法。
				if (CompatEngine.is104())
				{
					if (PlayState.instance.videoCutscene != null)
					{
						PlayState.instance.remove(PlayState.instance.videoCutscene);
						PlayState.instance.videoCutscene.destroy();
					}
					PlayState.instance.videoCutscene = PlayState.instance.startVideo(videoFile, forMidSong, canSkip, shouldLoop, playOnLoad);
				}
				else
					PlayState.instance.startVideo(videoFile, forMidSong, canSkip, shouldLoop, playOnLoad);
				return true;
			} else {
				luaTrace('startVideo: Video file not found: ' + videoFile, false, false, FlxColor.RED);
			}
			return false;

			#else
			if(PlayState.instance.endingSong) {
				PlayState.instance.endSong();
			} else {
				PlayState.instance.startCountdown();
			}
			return true;
			#end
		});

		Lua_helper.add_callback(lua, "playMusic", function(sound:String, ?volume:Float = 1, ?loop:Bool = false) {
			if(sound == null || sound.length == 0) return;
			FlxG.sound.playMusic(Paths.music(sound), volume, loop);
		});
		Lua_helper.add_callback(lua, "playSound", function(sound:String, ?volume:Float = 1, ?tag:String = null, ?loop:Bool = false) {
			if(sound == null || sound.length == 0) return;
			if(tag != null && tag.length > 0) {
				tag = tag.replace('.', '');
				if(PlayState.instance.modchartSounds.exists(tag)) {
					PlayState.instance.modchartSounds.get(tag).stop();
				}
				// FlxG.sound.play(asset, volume, looped, ?group, autoDestroy, ?onComplete)
				var theTag:String = tag;
				var snd:FlxSound = FlxG.sound.play(Paths.sound(sound), volume, loop, null, !loop, function() {
					if(!loop) {
						PlayState.instance.modchartSounds.remove(theTag);
						var vars = getStateVars();
						if(vars != null) vars.remove('sound_' + theTag);
					}
					PlayState.instance.callOnScripts('onSoundFinished', [theTag]);
				});
				PlayState.instance.modchartSounds.set(tag, snd);
				// Psych 1.0.4 把带 tag 的音效同时存进 state 变量表, 名字是 sound_<tag> ——
				// 模组用 getProperty('sound_pausemus.time' / '.length' / '.playing') 读它。
				// 本引擎以前只存 modchartSounds, 那些 getProperty 全是 nil, 于是模组的
				// 暂停菜单/GameOver 音乐逻辑在第一行就报错 (pauseMenu.lua:401)。
				var vars = getStateVars();
				// 音效没建出来时不能写一个 null 进去: Map 里存在 key、值是 null 的话,
				// getProperty('sound_x.time') 会一路走到 nil 而不是"这个 tag 不存在"。
				if(vars != null) {
					if(snd != null) vars.set('sound_' + tag, snd);
					else vars.remove('sound_' + tag);
				}
				logSoundDiag('play    ' + tag + '  snd=' + (snd != null ? 'ok' : 'NULL')
					+ '  vars=' + (vars != null ? Std.string(Lambda.count(vars)) : 'null')
					+ '  state=' + stateNameForDiag());
				return;
			}
			FlxG.sound.play(Paths.sound(sound), volume, loop);
		});
		// 1.0.4: 不带 tag 的 stopSound / pauseSound / resumeSound 作用于当前背景音乐。
		// 本引擎以前对 tag == null 直接什么都不做, 所以模组里 `stopSound()` 是空操作
		// (SonicTheFunkChinese 的假歌曲菜单靠它停掉上一首音乐)。
		Lua_helper.add_callback(lua, "stopSound", function(tag:String) {
			if(tag == null || tag.length < 1) {
				if(FlxG.sound.music != null) FlxG.sound.music.stop();
				return;
			}
			if(PlayState.instance.modchartSounds.exists(tag)) {
				PlayState.instance.modchartSounds.get(tag).stop();
				PlayState.instance.modchartSounds.remove(tag);
			}
			var vars = getStateVars();
			if(vars != null) vars.remove('sound_' + tag);
			logSoundDiag('stop    ' + tag + '  vars=' + (vars != null ? Std.string(Lambda.count(vars)) : 'null'));
		});
		Lua_helper.add_callback(lua, "pauseSound", function(tag:String) {
			if(tag == null || tag.length < 1) {
				if(FlxG.sound.music != null) FlxG.sound.music.pause();
				return;
			}
			if(PlayState.instance.modchartSounds.exists(tag)) {
				PlayState.instance.modchartSounds.get(tag).pause();
			}
		});
		Lua_helper.add_callback(lua, "resumeSound", function(tag:String) {
			if(tag == null || tag.length < 1) {
				if(FlxG.sound.music != null) FlxG.sound.music.play();
				return;
			}
			if(PlayState.instance.modchartSounds.exists(tag)) {
				PlayState.instance.modchartSounds.get(tag).play();
			}
		});
		Lua_helper.add_callback(lua, "soundFadeIn", function(tag:String, duration:Float, fromValue:Float = 0, toValue:Float = 1) {
			if(tag == null || tag.length < 1) {
				FlxG.sound.music.fadeIn(duration, fromValue, toValue);
			} else if(PlayState.instance.modchartSounds.exists(tag)) {
				PlayState.instance.modchartSounds.get(tag).fadeIn(duration, fromValue, toValue);
			}

		});
		Lua_helper.add_callback(lua, "soundFadeOut", function(tag:String, duration:Float, toValue:Float = 0) {
			if(tag == null || tag.length < 1) {
				FlxG.sound.music.fadeOut(duration, toValue);
			} else if(PlayState.instance.modchartSounds.exists(tag)) {
				PlayState.instance.modchartSounds.get(tag).fadeOut(duration, toValue);
			}
		});
		Lua_helper.add_callback(lua, "soundFadeCancel", function(tag:String) {
			if(tag == null || tag.length < 1) {
				if(FlxG.sound.music.fadeTween != null) {
					FlxG.sound.music.fadeTween.cancel();
				}
			} else if(PlayState.instance.modchartSounds.exists(tag)) {
				var theSound:FlxSound = PlayState.instance.modchartSounds.get(tag);
				if(theSound.fadeTween != null) {
					theSound.fadeTween.cancel();
					PlayState.instance.modchartSounds.remove(tag);
				}
			}
		});
		Lua_helper.add_callback(lua, "getSoundVolume", function(tag:String) {
			if(tag == null || tag.length < 1) {
				if(FlxG.sound.music != null) {
					return FlxG.sound.music.volume;
				}
			} else if(PlayState.instance.modchartSounds.exists(tag)) {
				return PlayState.instance.modchartSounds.get(tag).volume;
			}
			return 0;
		});
		Lua_helper.add_callback(lua, "setSoundVolume", function(tag:String, value:Float) {
			if(tag == null || tag.length < 1) {
				if(FlxG.sound.music != null) {
					FlxG.sound.music.volume = value;
				}
			} else if(PlayState.instance.modchartSounds.exists(tag)) {
				PlayState.instance.modchartSounds.get(tag).volume = value;
			}
		});
		Lua_helper.add_callback(lua, "getSoundTime", function(tag:String) {
			// 1.0.4: 不带 tag 读的是当前背景音乐的时间。
			if(tag == null || tag.length < 1) {
				return FlxG.sound.music != null ? FlxG.sound.music.time : 0;
			}
			if(PlayState.instance.modchartSounds.exists(tag)) {
				return PlayState.instance.modchartSounds.get(tag).time;
			}
			return 0;
		});
		Lua_helper.add_callback(lua, "setSoundTime", function(tag:String, value:Float) {
			if(tag == null || tag.length < 1) {
				if(FlxG.sound.music != null) FlxG.sound.music.time = value;
				return;
			}
			if(PlayState.instance.modchartSounds.exists(tag)) {
				var theSound:FlxSound = PlayState.instance.modchartSounds.get(tag);
				if(theSound != null) {
					var wasResumed:Bool = theSound.playing;
					theSound.pause();
					theSound.time = value;
					if(wasResumed) theSound.play();
				}
			}
		});

		Lua_helper.add_callback(lua, "getSoundPitch", function(tag:String) {
			if(tag != null && tag.length > 0 && PlayState.instance.modchartSounds.exists(tag)) {
				#if FLX_PITCH
				return PlayState.instance.modchartSounds.get(tag).pitch;
				#else
				return 1.0;
				#end
			}
			return 1;
		});
		Lua_helper.add_callback(lua, "setSoundPitch", function(tag:String, value:Float, ?doPause:Bool = false) {
			if(tag != null && tag.length > 0 && PlayState.instance.modchartSounds.exists(tag)) {
				var theSound:FlxSound = PlayState.instance.modchartSounds.get(tag);
				#if FLX_PITCH
				theSound.pitch = value;
				#end
				return true;
			}
			return false;
		});

		Lua_helper.add_callback(lua, "debugPrint", function(text:Dynamic = '', ?color:String = 'WHITE') {
			PlayState.instance.addTextToDebug('$text', FlxColor.fromString(color));
		});
		
		Lua_helper.add_callback(lua, "close", function() {
			// 必须作用于**调用者**, 不能作用于最后注册 close 的实例 (见 executing)。
			var target:FunkinLua = executing;
			if (target == null) target = this;
			target.closed = true;
			backend.ScriptLog.write('load', 'CLOSE() ' + target.scriptName);
			return target.closed;
		});

		Lua_helper.add_callback(lua, "changePresence", function(details:String, state:Null<String>, ?smallImageKey:String, ?hasStartTimestamp:Bool, ?endTimestamp:Float) {
			#if desktop
			DiscordClient.changePresence(details, state, smallImageKey, hasStartTimestamp, endTimestamp);
			#end
		});
		Lua_helper.add_callback(lua, "changeDiscordPresence", function(details:String, state:Null<String>, ?smallImageKey:String, ?hasStartTimestamp:Bool, ?endTimestamp:Float) {
			#if desktop
			DiscordClient.changePresence(details, state, smallImageKey, hasStartTimestamp, endTimestamp);
			#end
		});
		Lua_helper.add_callback(lua, "changeDiscordClientID", function(?newID:String = null) {
			if (newID == null) newID = DiscordClient._defaultID;
			DiscordClient.clientID = newID;
		});
		Achievements.addLuaCallbacks(lua);


		// LUA TEXTS
		Lua_helper.add_callback(lua, "makeLuaText", function(tag:String, ?text:String = '', ?width:Int = 0, ?x:Float = 0, ?y:Float = 0) {
			if(tag == null) return;
			tag = tag.replace('.', '');
			resetTextTag(tag);
			var leText:ModchartText = new ModchartText(x, y, text, width);
			var texts = getStateModchartTexts();
			if(texts != null) texts.set(tag, leText);
		});

		Lua_helper.add_callback(lua, "setTextString", function(tag:String, text:String) {
			var obj:FlxText = getTextObject(tag);
			if(obj != null)
			{
				obj.text = text;
				return true;
			}
			luaTrace("setTextString: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "setTextSize", function(tag:String, size:Int) {
			var obj:FlxText = getTextObject(tag);
			if(obj != null)
			{
				obj.size = size;
				return true;
			}
			luaTrace("setTextSize: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "setTextWidth", function(tag:String, width:Float) {
			var obj:FlxText = getTextObject(tag);
			if(obj != null)
			{
				obj.fieldWidth = width;
				return true;
			}
			luaTrace("setTextWidth: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		// 0.7.3+/1.0.4: setTextHeight
		Lua_helper.add_callback(lua, "setTextHeight", function(tag:String, height:Float) {
			var obj:FlxText = getTextObject(tag);
			if(obj != null)
			{
				// 此 flixel 分支没有 fieldHeight；尽量设置底层 TextField 高度。
				// English: this flixel fork has no fieldHeight — best-effort on the TextField height.
				if (obj.textField != null)
				{
					obj.textField.autoSize = openfl.text.TextFieldAutoSize.NONE;
					obj.textField.height = height;
				}
				return true;
			}
			luaTrace("setTextHeight: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "setTextBorder", function(tag:String, size:Float, color:String, ?style:String = 'outline') {
			var obj:FlxText = getTextObject(tag);
			if(obj != null)
			{
				// 1.0.4 里 color 也是必填，但缺省时崩游戏不如安全回落。
				var colorNum:Int = safeColor(color);

				obj.borderSize = size;
				obj.borderColor = colorNum;
				obj.borderStyle = switch(style == null ? 'outline' : style.trim().toLowerCase()) {
					case 'outline': OUTLINE;
					case 'fast': OUTLINE_FAST;
					case 'shadow': SHADOW;
					default: OUTLINE;
				}
				return true;
			}
			luaTrace("setTextBorder: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "setTextColor", function(tag:String, color:String) {
			var obj:FlxText = getTextObject(tag);
			if(obj != null)
			{
				var colorNum:Int = safeColor(color);

				obj.color = colorNum;
				return true;
			}
			luaTrace("setTextColor: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "setTextFont", function(tag:String, newFont:String) {
			var obj:FlxText = getTextObject(tag);
			if(obj != null)
			{
				obj.font = Paths.font(newFont);
				return true;
			}
			luaTrace("setTextFont: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "setTextItalic", function(tag:String, italic:Bool) {
			var obj:FlxText = getTextObject(tag);
			if(obj != null)
			{
				obj.italic = italic;
				return true;
			}
			luaTrace("setTextItalic: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});
		Lua_helper.add_callback(lua, "setTextAlignment", function(tag:String, alignment:String = 'left') {
			var obj:FlxText = getTextObject(tag);
			if(obj != null)
			{
				obj.alignment = LEFT;
				switch(alignment.trim().toLowerCase())
				{
					case 'right':
						obj.alignment = RIGHT;
					case 'center':
						obj.alignment = CENTER;
				}
				return true;
			}
			luaTrace("setTextAlignment: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});

		Lua_helper.add_callback(lua, "setTextAutoSize", function(tag:String, value:Bool) {
			var obj:FlxText = getTextObject(tag);
			if(obj != null)
			{
				obj.autoSize = value;
				return true;
			}
			luaTrace("setTextAutoSize: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return false;
		});

		Lua_helper.add_callback(lua, "getTextString", function(tag:String) {
			var obj:FlxText = getTextObject(tag);
			if(obj != null && obj.text != null)
			{
				return obj.text;
			}
			luaTrace("getTextString: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			Lua.pushnil(lua);
			return null;
		});
		Lua_helper.add_callback(lua, "getTextSize", function(tag:String) {
			var obj:FlxText = getTextObject(tag);
			if(obj != null)
			{
				return obj.size;
			}
			luaTrace("getTextSize: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return -1;
		});
		Lua_helper.add_callback(lua, "getTextFont", function(tag:String) {
			var obj:FlxText = getTextObject(tag);
			if(obj != null)
			{
				return obj.font;
			}
			luaTrace("getTextFont: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			Lua.pushnil(lua);
			return null;
		});
		Lua_helper.add_callback(lua, "getTextWidth", function(tag:String) {
			var obj:FlxText = getTextObject(tag);
			if(obj != null)
			{
				return obj.fieldWidth;
			}
			luaTrace("getTextWidth: Object " + tag + " doesn't exist!", false, false, FlxColor.RED);
			return 0;
		});

		Lua_helper.add_callback(lua, "addLuaText", function(tag:String) {
			var texts = getStateModchartTexts();
			if(texts != null && texts.exists(tag)) {
				var shit:ModchartText = texts.get(tag);
				if(!shit.wasAdded) {
					getTargetInstance().add(shit);
					shit.wasAdded = true;
				}
			}
		});
		Lua_helper.add_callback(lua, "removeLuaText", function(tag:String, destroy:Bool = true) {
			var texts = getStateModchartTexts();
			if(texts == null || !texts.exists(tag)) {
				return;
			}

			var pee:ModchartText = texts.get(tag);
			if(destroy) {
				pee.kill();
			}

			if(pee.wasAdded) {
				getTargetInstance().remove(pee, true);
				pee.wasAdded = false;
			}

			if(destroy) {
				pee.destroy();
				texts.remove(tag);
			}
		});

		Lua_helper.add_callback(lua, "initSaveData", function(name:String, ?folder:String = 'psychenginemods') {
			var saves = getStateModchartSaves();
			if(saves != null && !saves.exists(name))
			{
				var save:FlxSave = new FlxSave();
				save.bind(name, folder);
				saves.set(name, save);
				return;
			}
			luaTrace('initSaveData: Save file already initialized: ' + name);
		});
		Lua_helper.add_callback(lua, "flushSaveData", function(name:String) {
			var saves = getStateModchartSaves();
			if(saves != null && saves.exists(name))
			{
				saves.get(name).flush();
				return;
			}
			luaTrace('flushSaveData: Save file not initialized: ' + name, false, false, FlxColor.RED);
		});
		Lua_helper.add_callback(lua, "getDataFromSave", function(name:String, field:String, ?defaultValue:Dynamic = null) {
			var saves = getStateModchartSaves();
			if(saves != null && saves.exists(name))
			{
				var saveData:Dynamic = saves.get(name).data;
				// 0.7.3/1.0.4: 存档里没有这个字段时回退到 defaultValue。
				// 0.6.3 原版直接返回 Reflect.field(...) (字段缺失即 null), 兼容模式保持原样。
				// 少了这个回退, 1.0.4 模组在"别的脚本已经 initSaveData 过、但存档里还没有该字段"时
				// 会拿到 nil, 顶层 `x = getDataFromSave(..., 默认值)` 就变成 nil, 后续算术/比较全部报错。
				if(CompatEngine.is063())
					return Reflect.field(saveData, field);
				if(Reflect.hasField(saveData, field))
					return Reflect.field(saveData, field);
				logSaveDiag('missing:' + name + '.' + field, 'missing-field    name=' + name + '  field=' + field + '  default=' + Std.string(defaultValue));
				return defaultValue;
			}
			luaTrace('getDataFromSave: Save file not initialized: ' + name, false, false, FlxColor.RED);
			logSaveDiag('noinit:' + name, 'not-initialized  name=' + name + '  field=' + field + '  default=' + Std.string(defaultValue));
			return defaultValue;
		});
		Lua_helper.add_callback(lua, "setDataFromSave", function(name:String, field:String, value:Dynamic) {
			var saves = getStateModchartSaves();
			if(saves != null && saves.exists(name))
			{
				Reflect.setField(saves.get(name).data, field, value);
				return;
			}
			luaTrace('setDataFromSave: Save file not initialized: ' + name, false, false, FlxColor.RED);
		});

		// 0.7.3+/1.0.4: eraseSaveData
		Lua_helper.add_callback(lua, "eraseSaveData", function(name:String) {
			var saves = getStateModchartSaves();
			if(saves != null && saves.exists(name))
			{
				var save:FlxSave = saves.get(name);
				if (save != null) save.erase();
				return;
			}
			luaTrace('eraseSaveData: Save file not initialized: ' + name, false, false, FlxColor.RED);
		});

		Lua_helper.add_callback(lua, "checkFileExists", function(filename:String, ?absolute:Bool = false) {
			#if MODS_ALLOWED
			if(absolute)
			{
				return FileSystem.exists(filename);
			}

			var path:String = Paths.modFolders(filename);
			if(FileSystem.exists(path))
			{
				return true;
			}
			return FileSystem.exists(Paths.getPath('assets/$filename', TEXT));
			#else
			if(absolute)
			{
				return Assets.exists(filename);
			}
			return Assets.exists(Paths.getPath('assets/$filename', TEXT));
			#end
		});
		Lua_helper.add_callback(lua, "saveFile", function(path:String, content:String, ?absolute:Bool = false)
		{
			try {
				if(!absolute)
					File.saveContent(Paths.mods(path), content);
				else
					File.saveContent(path, content);

				return true;
			} catch (e:Dynamic) {
				luaTrace("saveFile: Error trying to save " + path + ": " + e, false, false, FlxColor.RED);
			}
			return false;
		});
		Lua_helper.add_callback(lua, "deleteFile", function(path:String, ?ignoreModFolders:Bool = false, ?absolute:Bool = false)
		{
			try {
				// 1.0.4 语义: absolute=true 时把 path 当作原样路径, 否则走 Paths.getPath。
				// 0.6.3/0.7.3 的实现不同(先查 modFolders), 所以按版本分支 —— 旧模式逐字节不变。
				if (CompatEngine.is104())
				{
					var lePath104:String = path;
					if(!absolute)
					{
						// 本引擎的 getPath 第三个参数是 library:String(不是 1.0.4 的 ignoreModFolders:Bool),
						// 所以这里用 modFolders + getPath 组合出 1.0.4 的解析顺序。
						#if MODS_ALLOWED
						var modPath104:String = Paths.modFolders(path);
						if(!ignoreModFolders && FileSystem.exists(modPath104)) lePath104 = modPath104;
						else lePath104 = Paths.getPath(path, TEXT);
						#else
						lePath104 = Paths.getPath(path, TEXT);
						#end
					}
					if(FileSystem.exists(lePath104))
					{
						FileSystem.deleteFile(lePath104);
						return true;
					}
					return false;
				}

				#if MODS_ALLOWED
				if(!ignoreModFolders)
				{
					var lePath:String = Paths.modFolders(path);
					if(FileSystem.exists(lePath))
					{
						FileSystem.deleteFile(lePath);
						return true;
					}
				}
				#end

				var lePath:String = Paths.getPath(path, TEXT);
				if(Assets.exists(lePath))
				{
					FileSystem.deleteFile(lePath);
					return true;
				}
			} catch (e:Dynamic) {
				luaTrace("deleteFile: Error trying to delete " + path + ": " + e, false, false, FlxColor.RED);
			}
			return false;
		});
		Lua_helper.add_callback(lua, "getTextFromFile", function(path:String, ?ignoreModFolders:Bool = false) {
			return Paths.getTextFromFile(path, ignoreModFolders);
		});

		// DEPRECATED, DONT MESS WITH THESE SHITS, ITS JUST THERE FOR BACKWARD COMPATIBILITY
		Lua_helper.add_callback(lua, "objectPlayAnimation", function(obj:String, name:String, forced:Bool = false, ?startFrame:Int = 0) {
			luaTrace("objectPlayAnimation is deprecated! Use playAnim instead", false, true);
			if(PlayState.instance.getLuaObject(obj,false) != null) {
				PlayState.instance.getLuaObject(obj,false).animation.play(name, forced, false, startFrame);
				return true;
			}

			var spr:FlxSprite = Reflect.getProperty(getInstance(), obj);
			if(spr != null) {
				spr.animation.play(name, forced, false, startFrame);
				return true;
			}
			return false;
		});
		Lua_helper.add_callback(lua, "characterPlayAnim", function(character:String, anim:String, ?forced:Bool = false) {
			luaTrace("characterPlayAnim is deprecated! Use playAnim instead", false, true);
			switch(character.toLowerCase()) {
				case 'dad':
					if(PlayState.instance.dad.animOffsets.exists(anim))
						PlayState.instance.dad.playAnim(anim, forced);
				case 'gf' | 'girlfriend':
					if(PlayState.instance.gf != null && PlayState.instance.gf.animOffsets.exists(anim))
						PlayState.instance.gf.playAnim(anim, forced);
				default:
					if(PlayState.instance.boyfriend.animOffsets.exists(anim))
						PlayState.instance.boyfriend.playAnim(anim, forced);
			}
		});
		Lua_helper.add_callback(lua, "luaSpriteMakeGraphic", function(tag:String, width:Int, height:Int, color:String) {
			luaTrace("luaSpriteMakeGraphic is deprecated! Use makeGraphic instead", false, true);
			if(PlayState.instance.modchartSprites.exists(tag)) {
				var colorNum:Int = safeColor(color);

				PlayState.instance.modchartSprites.get(tag).makeGraphic(width, height, colorNum);
			}
		});
		Lua_helper.add_callback(lua, "luaSpriteAddAnimationByPrefix", function(tag:String, name:String, prefix:String, framerate:Int = 24, loop:Bool = true) {
			luaTrace("luaSpriteAddAnimationByPrefix is deprecated! Use addAnimationByPrefix instead", false, true);
			if(PlayState.instance.modchartSprites.exists(tag)) {
				var cock:ModchartSprite = PlayState.instance.modchartSprites.get(tag);
				cock.animation.addByPrefix(name, prefix, framerate, loop);
				if(cock.animation.curAnim == null) {
					cock.animation.play(name, true);
				}
			}
		});
		Lua_helper.add_callback(lua, "luaSpriteAddAnimationByIndices", function(tag:String, name:String, prefix:String, indices:String, framerate:Int = 24) {
			luaTrace("luaSpriteAddAnimationByIndices is deprecated! Use addAnimationByIndices instead", false, true);
			if(PlayState.instance.modchartSprites.exists(tag)) {
				var strIndices:Array<String> = indices.trim().split(',');
				var die:Array<Int> = [];
				for (i in 0...strIndices.length) {
					die.push(Std.parseInt(strIndices[i]));
				}
				var pussy:ModchartSprite = PlayState.instance.modchartSprites.get(tag);
				pussy.animation.addByIndices(name, prefix, die, '', framerate, false);
				if(pussy.animation.curAnim == null) {
					pussy.animation.play(name, true);
				}
			}
		});
		Lua_helper.add_callback(lua, "luaSpritePlayAnimation", function(tag:String, name:String, forced:Bool = false) {
			luaTrace("luaSpritePlayAnimation is deprecated! Use playAnim instead", false, true);
			if(PlayState.instance.modchartSprites.exists(tag)) {
				PlayState.instance.modchartSprites.get(tag).animation.play(name, forced);
			}
		});
		Lua_helper.add_callback(lua, "setLuaSpriteCamera", function(tag:String, camera:String = '') {
			luaTrace("setLuaSpriteCamera is deprecated! Use setObjectCamera instead", false, true);
			if(PlayState.instance.modchartSprites.exists(tag)) {
				PlayState.instance.modchartSprites.get(tag).cameras = [cameraFromString(camera)];
				return true;
			}
			luaTrace("Lua sprite with tag: " + tag + " doesn't exist!");
			return false;
		});
		Lua_helper.add_callback(lua, "setLuaSpriteScrollFactor", function(tag:String, scrollX:Float, scrollY:Float) {
			luaTrace("setLuaSpriteScrollFactor is deprecated! Use setScrollFactor instead", false, true);
			if(PlayState.instance.modchartSprites.exists(tag)) {
				PlayState.instance.modchartSprites.get(tag).scrollFactor.set(scrollX, scrollY);
				return true;
			}
			return false;
		});
		Lua_helper.add_callback(lua, "scaleLuaSprite", function(tag:String, x:Float, y:Float) {
			luaTrace("scaleLuaSprite is deprecated! Use scaleObject instead", false, true);
			if(PlayState.instance.modchartSprites.exists(tag)) {
				var shit:ModchartSprite = PlayState.instance.modchartSprites.get(tag);
				shit.scale.set(x, y);
				shit.updateHitbox();
				return true;
			}
			return false;
		});
		Lua_helper.add_callback(lua, "getPropertyLuaSprite", function(tag:String, variable:String) {
			luaTrace("getPropertyLuaSprite is deprecated! Use getProperty instead", false, true);
			if(PlayState.instance.modchartSprites.exists(tag)) {
				var killMe:Array<String> = splitPropertyPath(variable);
				if(killMe.length > 1) {
					var coverMeInPiss:Dynamic = Reflect.getProperty(PlayState.instance.modchartSprites.get(tag), killMe[0]);
					for (i in 1...killMe.length-1) {
						coverMeInPiss = Reflect.getProperty(coverMeInPiss, killMe[i]);
					}
					return Reflect.getProperty(coverMeInPiss, killMe[killMe.length-1]);
				}
				return Reflect.getProperty(PlayState.instance.modchartSprites.get(tag), variable);
			}
			return null;
		});
		Lua_helper.add_callback(lua, "setPropertyLuaSprite", function(tag:String, variable:String, value:Dynamic) {
			luaTrace("setPropertyLuaSprite is deprecated! Use setProperty instead", false, true);
			if(PlayState.instance.modchartSprites.exists(tag)) {
				var killMe:Array<String> = splitPropertyPath(variable);
				if(killMe.length > 1) {
					var coverMeInPiss:Dynamic = Reflect.getProperty(PlayState.instance.modchartSprites.get(tag), killMe[0]);
					for (i in 1...killMe.length-1) {
						coverMeInPiss = Reflect.getProperty(coverMeInPiss, killMe[i]);
					}
					Reflect.setProperty(coverMeInPiss, killMe[killMe.length-1], value);
					return true;
				}
				Reflect.setProperty(PlayState.instance.modchartSprites.get(tag), variable, value);
				return true;
			}
			luaTrace("setPropertyLuaSprite: Lua sprite with tag: " + tag + " doesn't exist!");
			return false;
		});
		Lua_helper.add_callback(lua, "musicFadeIn", function(duration:Float, fromValue:Float = 0, toValue:Float = 1) {
			FlxG.sound.music.fadeIn(duration, fromValue, toValue);
			luaTrace('musicFadeIn is deprecated! Use soundFadeIn instead.', false, true);

		});
		Lua_helper.add_callback(lua, "musicFadeOut", function(duration:Float, toValue:Float = 0) {
			FlxG.sound.music.fadeOut(duration, toValue);
			luaTrace('musicFadeOut is deprecated! Use soundFadeOut instead.', false, true);
		});

		// Other stuff
		Lua_helper.add_callback(lua, "stringStartsWith", function(str:String, start:String) {
			return str.startsWith(start);
		});
		Lua_helper.add_callback(lua, "stringEndsWith", function(str:String, end:String) {
			return str.endsWith(end);
		});
		Lua_helper.add_callback(lua, "stringSplit", function(str:String, split:String) {
			return str.split(split);
		});
		Lua_helper.add_callback(lua, "stringTrim", function(str:String) {
			return str.trim();
		});
		
		Lua_helper.add_callback(lua, "directoryFileList", function(folder:String) {
			var list:Array<String> = [];
			#if sys
			if(FileSystem.exists(folder)) {
				for (folder in FileSystem.readDirectory(folder)) {
					if (!list.contains(folder)) {
						list.push(folder);
					}
				}
			}
			#end
			return list;
		});

		// ── Runtime window icon ──
		Lua_helper.add_callback(lua, "setModWindowIcon", function(?modFolder:String) {
			#if (desktop && MODS_ALLOWED)
			backend.ModConfig.setWindowIcon(modFolder);
			#end
		});

		// ── Online Lua API ──
		// `online.backend.OnlineScriptFunctions.implement(this);` registers 18 online Lua callbacks
		// plus the `online` / `localPlay` / `leftSide` globals. FunkinLua has no `*Functions`
		// classes, so the call site below is placed after the last callback registration and
		// before the script's dofile: top-level script code may read those globals or call the
		// online API directly, so a later call site would mean they were never wired up.
		// Keeping it here also means the globals exist for the whole script body.
		// The call itself is compiled only when ONLINE_ALLOWED is defined.
		#if ONLINE_ALLOWED
		online.backend.OnlineScriptFunctions.implement(this);
		#end

		try{
			var result:Dynamic = LuaL.dofile(lua, script);
			var resultStr:String = Lua.tostring(lua, result);
			if(resultStr != null && result != 0) {
				backend.ScriptLog.write('load', 'LUA FAILED  ' + script + '  ::  ' + resultStr);
				TraceManager.error('trace.lua.scriptError', 'Error on lua script! {}', [resultStr]);
				backend.Dialog.show(Language.get('script_lua_error', 'Error on lua script!'), resultStr, 'Error');
				//luaTrace('Error loading lua script: "$script"\n' + resultStr, true, false, FlxColor.RED);
				lua = null;
				return;
			}
		} catch(e:Dynamic) {
			backend.ScriptLog.write('load', 'LUA FAILED  ' + script + '  ::  ' + Std.string(e));
			TraceManager.error('trace.lua.loadException', '{}', [e]);
			return;
		}
		backend.ScriptLog.write('load', 'lua ok      ' + script);

		// 0.7.3 兼容：onCreate 执行期间必须已经位于 PlayState.luaArray，
		// 这样 HScript 的 createGlobalCallback 才能把 parseJson 等回调注册到当前 Lua 脚本。
		// 这里临时加入，onCreate 结束后移除，由外部调用方负责正式入列，避免重复添加。
		var __tempLuaPush:Bool = false;
		if (PlayState.instance != null && !PlayState.instance.luaArray.contains(this))
		{
			PlayState.instance.luaArray.push(this);
			__tempLuaPush = true;
		}
		call('onCreate', []);
		if (__tempLuaPush && PlayState.instance != null && PlayState.instance.luaArray.contains(this))
			PlayState.instance.luaArray.remove(this);
		#end
	}

	#if LUA_ALLOWED
	/**
	 * 初始化 Lua require() 支持。
	 * English: Initialize Lua require() support.
	 *
	 * 原理：在 package.loaders / package.searchers 最前面插入一个自定义 searcher。
	 * How it works: installs a custom searcher at the front of
	 * package.loaders / package.searchers.
	 * 搜索根目录按优先级为：当前脚本所在目录 → 当前模组的 lua/ 与 scripts/ →
	 * 全局模组的 lua/ 与 scripts/ → mods/lua/ 与 mods/scripts/ → assets 内置 lua/ 与 scripts/。
	 * Search roots, in priority order: the requiring script's folder → the active
	 * mod's lua/ & scripts/ → global mods' lua/ & scripts/ → mods/lua/ & mods/scripts/
	 * → built-in assets lua/ & scripts/.
	 * 模块名按 Lua 惯例把 "." 转成 "/" 再查找 `?.lua` 与 `?/init.lua`。
	 * Module names follow Lua conventions: "." becomes "/", then `?.lua` and
	 * `?/init.lua` are tried.
	 * 模块 chunk 由 Haxe 侧用 FileSystem 读取并 loadbuffer 编译，缓存由标准
	 * package.loaded 负责（require 同一个模块只执行一次）。
	 * Chunks are read via FileSystem and compiled with loadbuffer on the Haxe side;
	 * standard package.loaded caching means a module executes only once.
	 */
	function setupRequireSupport():Void {
		if (lua == null) return;
		try {
			__requireUid++;
			var uid:Int = __requireUid;
			var resolveName:String = '__psychLuaRequireResolve_' + uid;
			var chunksName:String = '__psychLuaRequireChunks_' + uid;
			__requireResolveName = resolveName;
			__requireChunksName = chunksName;

			// 1) 收集模块搜索根目录（require 与 import 共用，只保留存在的目录）
			//    English: collect module search roots (shared by require & import; keep existing dirs only)
			var existing:Array<String> = collectLuaSearchRoots();
			if (existing.length == 0) return;

			// 2) 创建存放编译后模块 chunk 的 Lua 表
			//    English: create the Lua table that stores compiled module chunks
			Lua.createtable(lua, 0, 0);
			Lua.setglobal(lua, chunksName);

			// 3) 注册解析回调。名字按实例唯一，避免 Lua_helper 全局静态 map 串台。
			//    English: register the resolver callback with a unique per-instance
			//    name so instances never collide in Lua_helper's global static map.
			Lua_helper.add_callback(lua, resolveName, function(modName:String):Dynamic
			{
				return resolveRequireModule(modName, existing, chunksName);
			});

			// 4) 安装 searcher：Lua 侧包装调用 Haxe 解析回调，再取出 chunk 返回给 require。
			//    兼容 LuaJIT 5.1（package.loaders）与 Lua 5.2+（package.searchers）。
			//    English: install the searcher — a Lua wrapper calls the Haxe resolver
			//    and hands the chunk back to require. Supports LuaJIT 5.1
			//    (package.loaders) and Lua 5.2+ (package.searchers).
			var searcherCode:String =
				'if package == nil then package = {} end;' +
				'package.searchers = package.searchers or package.loaders;' +
				'package.loaders = package.loaders or package.searchers;' +
				'local l = package.loaders;' +
				'if l ~= nil then ' +
					'__psychLuaRequire' + uid + ' = function(modname) ' +
						'local ref = ' + resolveName + '(modname); ' +
						'if ref == nil then return nil end; ' +
						'local loader = ' + chunksName + '[ref]; ' +
						'if loader == nil then return nil end; ' +
						'return loader; ' +
					'end; ' +
					'table.insert(l, 1, __psychLuaRequire' + uid + '); ' +
				'end;';
			var status:Int = LuaL.dostring(lua, searcherCode);
			if (status != 0)
			{
				var err:String = Lua.tostring(lua, -1);
				Lua.pop(lua, 1);
				TraceManager.warn('trace.lua.requireSetupFailed', 'Failed to install require searcher: {}', [err]);
				return;
			}

			// 5) 把搜索根追加进 package.path，作为标准 loader / loadfile 的兜底
			//    English: append search roots to package.path as a fallback for
			//    the standard loaders / loadfile.
			var pathParts:Array<String> = [];
			for (r in existing)
			{
				var norm:String = StringTools.replace(r, '\\', '/');
				pathParts.push(norm + '/?.lua');
				pathParts.push(norm + '/?/init.lua');
			}
			Lua.getglobal(lua, 'package');
			if (Lua.type(lua, -1) == Lua.LUA_TTABLE)
			{
				Lua.getfield(lua, -1, 'path');
				var oldPath:String = (Lua.type(lua, -1) == Lua.LUA_TSTRING) ? Lua.tostring(lua, -1) : '';
				Lua.pop(lua, 1);
				var newPath:String = pathParts.join(';');
				if (oldPath != null && oldPath.length > 0) newPath += ';' + oldPath;
				Lua.pushstring(lua, newPath);
				Lua.setfield(lua, -2, 'path');
			}
			Lua.pop(lua, 1);

			TraceManager.info('trace.lua.requireReady', 'require support ready for {} ({} roots)', [scriptName, existing.length]);
		}
		catch (e:Dynamic)
		{
			TraceManager.error('trace.lua.requireSetupError', 'Failed to setup require: {}', [e]);
		}
	}

	/**
	 * 解析 require 的模块名：在搜索根里找 `?.lua` / `?/init.lua`，
	 * 找到后编译成 Lua chunk 存入 chunks 表，返回该 chunk 在表中的引用 key。
	 * 找不到返回 null（require 会继续尝试后面的 searcher）。
	 * English: Resolve a require module name — look for `?.lua` / `?/init.lua`
	 * under the search roots, compile it into a Lua chunk stored in the chunks
	 * table, and return the chunk's key. Returns null when not found (require
	 * then falls through to the next searcher).
	 */
	function resolveRequireModule(modName:String, roots:Array<String>, chunksName:String):Dynamic {
		if (modName == null || modName.length == 0) return null;
		// 路径穿越保护：Lua 标准 require 也不允许 ".."，这里直接拦截
		// English: path-traversal guard — standard require also rejects ".."
		if (modName.indexOf('..') != -1)
		{
			luaTrace("require: module name '" + modName + "' contains '..' and was blocked", false, false, FlxColor.RED);
			return null;
		}
		var relPath:String = StringTools.replace(modName, '.', '/');
		for (root in roots)
		{
			for (candidate in [root + '/' + relPath + '.lua', root + '/' + relPath + '/init.lua'])
			{
				#if sys
				if (!FileSystem.exists(candidate)) continue;
				var content:String = File.getContent(candidate);
				#else
				if (!Assets.exists(candidate)) continue;
				var content:String = Assets.getText(candidate);
				#end
				var status:Int = LuaL.loadbuffer(lua, content, haxe.io.Bytes.ofString(content).length, candidate);
				if (status != 0)
				{
					var err:String = Lua.tostring(lua, -1);
					Lua.pop(lua, 1);
					luaTrace("require: failed to compile '" + modName + "': " + err, false, false, FlxColor.RED);
					return null;
				}
				__requireChunkRef++;
				var ref:Int = __requireChunkRef;
				// [chunk] → [chunk, table, key, chunkcopy] → settable → [chunk, table] → pop → []
				// English: stack flow — getglobal pushes the table, then key + chunk copy,
				// settable stores it, then we pop the table & chunk back off.
				Lua.getglobal(lua, chunksName);
				Lua.pushnumber(lua, ref);
				Lua.pushvalue(lua, -3);
				Lua.settable(lua, -3);
				Lua.pop(lua, 2);
				return ref;
			}
		}
		return null;
	}

	/**
	 * 收集 Lua 文件搜索根目录（require 与 import 共用）。
	 * 按优先级：当前脚本所在目录 → 当前模组的 lua/ 与 scripts/ →
	 * 全局模组的 lua/ 与 scripts/ → mods/lua/ 与 mods/scripts/ →
	 * assets 内置 lua/ 与 scripts/。只保留真实存在的目录。
	 * English: Collect Lua file search roots (shared by require & import).
	 * Priority: requiring script's folder → active mod's lua/ & scripts/ →
	 * global mods' lua/ & scripts/ → mods/lua/ & mods/scripts/ →
	 * built-in assets lua/ & scripts/. Only existing directories are kept.
	 */
	function collectLuaSearchRoots():Array<String> {
		var roots:Array<String> = [];
		var scriptFolder:String = Path.directory(scriptName);
		if (scriptFolder != null && scriptFolder.length > 0)
			roots.push(scriptFolder);

		#if MODS_ALLOWED
		if (Paths.currentModDirectory != null && Paths.currentModDirectory.length > 0)
		{
			roots.push(Paths.mods(Paths.currentModDirectory + '/lua/'));
			roots.push(Paths.mods(Paths.currentModDirectory + '/scripts/'));
		}
		for (mod in Paths.getGlobalMods())
		{
			roots.push(Paths.mods(mod + '/lua/'));
			roots.push(Paths.mods(mod + '/scripts/'));
		}
		roots.push(Paths.mods('lua/'));
		roots.push(Paths.mods('scripts/'));
		#end
		roots.push(Paths.getPreloadPath('lua/'));
		roots.push(Paths.getPreloadPath('scripts/'));

		var existing:Array<String> = [];
		for (r in roots)
		{
			if (r != null && r.length > 0 && !existing.contains(r) && FileSystem.exists(r))
				existing.push(r);
		}
		return existing;
	}

	/**
	 * 初始化 Lua import() 支持。
	 * English: Initialize Lua import() support.
	 *
	 * import 语义 = include：加载目标文件并立即执行（每次调用都会重新执行，
	 * 不会像 require 那样走 package.loaded 缓存），并返回文件的返回值
	 * （Lua 多返回值也会原样保留）。路径解析规则：
	 * - 绝对路径或带分隔符的路径（"lib/utils.lua"、"../shared/util.lua"）
	 *   按文件路径解析，允许相对脚本目录的 "../"；
	 * - 纯模块名（"lib.utils"）按 require 的规则补 ".lua" / "/init.lua"。
	 * 搜索根与 require 相同（脚本目录 → 模组 lua/scripts → assets）。
	 * English: import semantics = include — load the target file and run it
	 * immediately (re-executed on every call, no package.loaded caching),
	 * returning the file's return values (multiple returns are preserved).
	 * Path rules:
	 * - Absolute paths or paths with separators ("lib/utils.lua",
	 *   "../shared/util.lua") are resolved as file paths; "../" relative to the
	 *   script folder is allowed;
	 * - Bare module names ("lib.utils") resolve like require, trying
	 *   ".lua" then "/init.lua".
	 * Search roots match require (script folder → mod lua/scripts → assets).
	 */
	function setupImportSupport():Void {
		if (lua == null) return;
		try {
			__importUid++;
			var uid:Int = __importUid;
			var resolveName:String = '__psychLuaImportResolve_' + uid;
			__importResolveName = resolveName;
			var roots:Array<String> = collectLuaSearchRoots();
			if (roots.length == 0) return;

			// 解析回调按实例唯一命名，避免 Lua_helper 全局静态 map 串台
			// English: unique per-instance resolver name avoids Lua_helper map collisions
			Lua_helper.add_callback(lua, resolveName, function(path:String):Dynamic
			{
				return resolveImportFile(path, roots);
			});

			// import 是纯 Lua 包装：解析出完整路径后交给标准 dofile 加载执行。
			// dofile 会返回 chunk 的全部返回值，错误也会正常向上抛出。
			// English: import is a pure-Lua wrapper — resolve the full path, then
			// let standard dofile load & run it. dofile returns all chunk return
			// values and propagates errors normally.
			var importCode:String =
				'import = function(path) ' +
					'local full = ' + resolveName + '(path); ' +
					'if full == nil then ' +
						"error('import: file not found: ' .. tostring(path)); " +
					'end; ' +
					'return dofile(full); ' +
				'end;';
			var status:Int = LuaL.dostring(lua, importCode);
			if (status != 0)
			{
				var err:String = Lua.tostring(lua, -1);
				Lua.pop(lua, 1);
				TraceManager.warn('trace.lua.importSetupFailed', 'Failed to install import: {}', [err]);
				return;
			}
			TraceManager.info('trace.lua.importReady', 'import support ready for {}', [scriptName]);
		}
		catch (e:Dynamic)
		{
			TraceManager.error('trace.lua.importSetupError', 'Failed to setup import: {}', [e]);
		}
	}

	/**
	 * 解析 import 的目标文件，返回完整路径；找不到返回 null。
	 * English: Resolve an import target file to its full path; null when not found.
	 */
	function resolveImportFile(path:String, roots:Array<String>):String {
		if (path == null || path.length == 0) return null;
		#if sys
		// 以 .lua 结尾 / 绝对路径 / 带分隔符的路径 → 按文件路径解析；
		// 否则（如 "lib.utils"）按模块名补 ".lua" 与 "/init.lua"。
		// English: paths ending in .lua, absolute paths, or paths with separators
		// are resolved as files; otherwise ("lib.utils") treat as a module name
		// and try ".lua" / "/init.lua".
		var isPath:Bool = path.endsWith('.lua') || Path.isAbsolute(path) || path.indexOf('/') != -1 || path.indexOf('\\') != -1;
		if (isPath)
		{
			var candidates:Array<String> = [path];
			if (!path.endsWith('.lua'))
				candidates.push(path + '.lua');
			for (c in candidates)
			{
				if (FileSystem.exists(c)) return c;
				for (root in roots)
				{
					var full:String = root + '/' + c;
					if (FileSystem.exists(full)) return full;
				}
			}
		}
		else
		{
			var relPath:String = StringTools.replace(path, '.', '/');
			for (root in roots)
			{
				for (candidate in [root + '/' + relPath + '.lua', root + '/' + relPath + '/init.lua'])
				{
					if (FileSystem.exists(candidate)) return candidate;
				}
			}
		}
		#end
		return null;
	}
	#end

	public static function isOfTypes(value:Any, types:Array<Dynamic>)
	{
		for (type in types)
		{
			if(Std.isOfType(value, type)) return true;
		}
		return false;
	}

	#if HSCRIPT_ALLOWED
	public function initHaxeModule()
	{
		if(hscript == null)
		{
			TraceManager.info('trace.lua.haxeInterpInit', 'initializing haxe interp for: {}', [scriptName]);
			hscript = new HScript(); //TO DO: Fix issue with 2 scripts not being able to use the same variable names
			hscript.parentLua = this; // 0.7.3+/1.0.4: parentLua 全局
		}
	}
	#end
	public function addLocalCallback(name:String, myFunction:Dynamic) {
    callbacks.set(name, myFunction);
    #if LUA_ALLOWED
    if (nilCallbacks != null) nilCallbacks.remove(name); // see nilCallbacks
    Lua_helper.add_callback(lua, name, myFunction); 
    #end
}
	public static function new_setVarInArray(instance:Dynamic, variable:String, value:Dynamic, allowMaps:Bool = false):Any
	{
		var stateVars = getStateVars();
		// 绝大多数路径没有数组下标：先用 indexOf 判断，避免每次调用都为 split('[') 分配数组。
		if(variable.indexOf('[') > -1)
		{
			var splitProps:Array<String> = variable.split('[');
			var target:Dynamic = null;
			if(stateVars != null && stateVars.exists(splitProps[0]))
			{
				var retVal:Dynamic = stateVars.get(splitProps[0]);
				if(retVal != null)
					target = retVal;
			}
			else target = Reflect.getProperty(instance, splitProps[0]);

			for (i in 1...splitProps.length)
			{
				var j:Dynamic = splitProps[i].substr(0, splitProps[i].length - 1);
				if(i >= splitProps.length-1) //Last array
					target[j] = value;
				else //Anything else
					target = target[j];
			}
			return target;
		}

		if(allowMaps && isMap(instance))
		{
			//trace(instance);
			instance.set(variable, value);
			return value;
		}

		if(stateVars != null && stateVars.exists(variable))
		{
			stateVars.set(variable, value);
			return value;
		}
		Reflect.setProperty(instance, variable, value);
		return value;
		}
	public static function isMap(variable:Dynamic)
	{
		/*switch(Type.typeof(variable)){
			case ValueType.TClass(haxe.ds.StringMap) | ValueType.TClass(haxe.ds.ObjectMap) | ValueType.TClass(haxe.ds.IntMap) | ValueType.TClass(haxe.ds.EnumValueMap):
				return true;
			default:
				return false;
		}*/

		//trace(variable);
		if(variable.exists != null && variable.keyValueIterator != null) return true;
		return false;
	}

	/**
	 * inline: getProperty/setProperty 每次调用都会经过它（只有 3 个真实调用点），内联后省掉一次
	 * Haxe 调用+栈帧；内部 getObjectDirectly / getVarInArray 仍是独立函数调用。
	 */
	public static inline function getPropertyLoop(split:Array<String>, ?checkForTextsToo:Bool = true, ?getProperty:Bool=true, ?allowMaps:Bool = false):Dynamic
	{
		var obj:Dynamic = getObjectDirectly(split[0], checkForTextsToo);
		var end = split.length;
		if(getProperty) end = split.length-1;

		for (i in 1...end) obj = getVarInArray(obj, split[i], allowMaps);
		return obj;
	}

/**
 * 每个模组只提示一次"没有 data/settings.json"。
 * getModSetting() 以前每次调用都 warn —— 模组把 getModSetting 放在逐帧路径上时
 * （Untold Loneliness 的 boxFunkin_UI.lua 就是这样）整条日志会被刷爆。
 */
static var _missingSettingsWarned:Map<String, Bool> = [];

public static function getModSetting(saveTag:String, ?modName:String = null):Dynamic {
	#if MODS_ALLOWED
    if(FlxG.save.data.modSettings == null)
        FlxG.save.data.modSettings = new Map<String, Map<String, Dynamic>>();
    var settings:Map<String, Dynamic> = FlxG.save.data.modSettings.get(modName);
    var path:String = Paths.mods('$modName/data/settings.json');
    
    if(FileSystem.exists(path)) {
        if(settings == null || !settings.exists(saveTag)) {
            if(settings == null) settings = new Map<String, Dynamic>();
            try {
                var rawJson:String = File.getContent(path);
                // 1.0.4 的 LuaUtils.getModSetting 用 tjson：容忍尾随逗号与注释。
                var parsedJson:Array<Dynamic> = backend.JsonUtil.parseTolerant(rawJson); 
                
                for(item in parsedJson) {
                    if(item.save == saveTag) {
                        if(item.type == 'keybind' || item.type == 'key') {
                            // 0.7.3/1.0.4: 默认值不是空表, 而是 {keyboard, gamepad}。
                            settings.set(item.save, {
                                keyboard: (item.keyboard != null ? item.keyboard : 'NONE'),
                                gamepad: (item.gamepad != null ? item.gamepad : 'NONE')
                            });
                        } else {
                            settings.set(item.save, item.value);
                        }
                        break; 
                    }
                }
                // Map 是 modName -> (saveTag -> value), 不是反过来。
                FlxG.save.data.modSettings.set(modName, settings);
                FlxG.save.flush(); 
            } catch(e:Dynamic) {
                TraceManager.error('trace.lua.modSettingsLoadFailed', 'Failed to load mod settings: {}', [e.message]);
            }
        }
        return settings.get(saveTag);
    } else {
        if (_missingSettingsWarned == null) _missingSettingsWarned = [];
        if (!_missingSettingsWarned.exists(path)) {
            _missingSettingsWarned.set(path, true);
            TraceManager.warn('trace.lua.modSettingsNotFound', 'Mod settings not found: {}', [path]);
        }

        return null;
    }
	#else
	return null;
	#end
}
	/**
	 * Get the variables map from whichever MusicBeatState is currently active.
	 * inline: 每个 getProperty 深路径会经 getObjectDirectly / 每段 getVarInArray / setVarInArray 调它
	 * 4~5 次，内联后只是一次 PlayState.instance 判空 + 字段读（非 PlayState 才走 isOfTypeFast 回退）。
	 */
	static inline function getStateVars():Map<String, Dynamic> {
		if (PlayState.instance != null)
			return PlayState.instance.variables;
		var state = FlxG.state;
		if (isOfTypeFast(state, MusicBeatState))
			return cast(state, MusicBeatState).variables;
		if (isOfTypeFast(state, MusicBeatSubstate))
			return cast(state, MusicBeatSubstate).variables;
		return null;
	}

public static function setVarInArray(instance:Dynamic, variable:String, value:Dynamic, allowMaps:Bool = false):Any
	{
		var stateVars = getStateVars();
		// 绝大多数路径没有数组下标：先用 indexOf 判断，避免每次调用都为 split('[') 分配数组。
		if(variable.indexOf('[') > -1)
		{
			var splitProps:Array<String> = variable.split('[');
			var target:Dynamic = null;
			if(stateVars != null && mapExists(stateVars, splitProps[0]))
			{
				var retVal:Dynamic = mapGet(stateVars, splitProps[0]);
				if(retVal != null)
					target = retVal;
			}
			else target = reflectGet(instance, splitProps[0]);

			for (i in 1...splitProps.length)
			{
				var j:Dynamic = splitProps[i].substr(0, splitProps[i].length - 1);
				if (target == null) return null; // 对象不存在时安全跳过，避免空指针中断脚本
				if(i >= splitProps.length-1) //Last array
					target[j] = value;
				else //Anything else
					target = target[j];
			}
			return target;
		}

		if(allowMaps && isMap(instance))
		{
			//trace(instance);
			instance.set(variable, value);
			return value;
		}

		if(stateVars != null && mapExists(stateVars, variable))
		{
			stateVars.set(variable, value);
			return value;
		}

		// 模组常把窗口标题写进逐帧脚本（Maxwell 的 titlestuff.lua 每帧都会
		// setPropertyFromClass('lime.app.Application', 'current.window.title', ...)）。
		// 标题与当前值相同就跳过，避免每帧一次原生 SetWindowTitle 调用与系统窗口重绘。
		// 只处理 title 这个纯字符串属性，且只在新值与当前值完全一致时跳过，语义不变。
		#if sys
		if (instance != null && variable == 'title' && isOfTypeFast(instance, lime.ui.Window))
		{
			var window:lime.ui.Window = cast instance;
			if (Std.isOfType(value, String) && window.title == (cast value : String))
				return value;
		}
		#end

		// Symmetric with getProperty's compatibility fallback: a script may prime counters this
		// engine simply does not have (Amphotercity-Reformed's InitState.lua sets opCombo / npsMod /
		// opNpsAdd / ... for the fork it was written for). Reflect.setProperty throws
		// "Invalid field:x" for an unknown field of a class instance, the throw escapes the Lua
		// callback and aborts it, so everything after the first such line is lost. Under the old
		// compatibility modes the value is kept as a script variable instead -- where getProperty()
		// and getVar() read it back, which is what a HUD script does anyway -- and reported once.
		// Only when the target is the state itself: a dotted path, a group element or another class
		// still gets the original error, because there a missing field is a mistake worth stopping on.
		// 1.0.4 mode keeps the strict behaviour, exactly like the getProperty branch above.
		//
		// The fallback must fire ONLY when the property really does not exist, and that cannot be
		// decided up front on this target: hxcpp's Reflect.hasField() returns false even for a plain
		// `public var` (probe: hasField(obj, "defaultCamZoom") == false), so putting an existence
		// test in the condition below diverts every real state field into `variables` and the engine
		// never sees the write -- 0.6.3/0.7.3 stopped honouring `setProperty('defaultCamZoom', v)`,
		// which silently killed scripted camera zooms. Write first and treat the throw as the
		// signal instead: Reflect.setProperty coerces a numeric String into a Float field exactly
		// like 0.6.3 / 0.7.3 / 1.0.4 do (probe: Reflect.setProperty(obj, "defaultCamZoom", "0.9")
		// -> 0.9), and only a genuinely unknown name throws "Invalid field:".
		if(!CompatEngine.is104() && stateVars != null && instance == getTargetInstance())
		{
			try
			{
				reflectSet(instance, variable, value);
				return value;
			}
			catch(e:Dynamic)
			{
				trace('FunkinLua: setProperty: "' + variable + '" is not a field, kept as a script variable');
				stateVars.set(variable, value);
				return value;
			}
		}
		// ChartNotes: 整行赋值写不回列式存储(也没有意义), 直接忽略 —— 同时避免
		// Reflect.setProperty 抛 Invalid field:<下标> 把整个脚本回调打断。
		if(instance != null && isOfTypeFast(instance, ChartNotes.ChartNotesData) && Std.parseInt(variable) != null)
			return value;

		reflectSet(instance, variable, value);
		return value;
	}

	public static function getVarInArray(instance:Dynamic, variable:String, allowMaps:Bool = false):Any
	{
		var stateVars = getStateVars();
		// 绝大多数路径没有数组下标：先用 indexOf 判断，避免每次调用都为 split('[') 分配数组。
		if(variable.indexOf('[') > -1)
		{
			var splitProps:Array<String> = variable.split('[');
			var target:Dynamic = null;
			if(stateVars != null && mapExists(stateVars, splitProps[0]))
			{
				var retVal:Dynamic = mapGet(stateVars, splitProps[0]);
				if(retVal != null)
					target = retVal;
			}
			else
				target = reflectGet(instance, splitProps[0]);

			for (i in 1...splitProps.length)
			{
				var j:Dynamic = splitProps[i].substr(0, splitProps[i].length - 1);
				if (target == null) return null; // 对象不存在时安全返回，避免空指针中断脚本
				target = target[j];
			}
			return Int64Util.toScript(target);
		}
		// 1.0.4 / 0.7.3 / 0.6.3 的 getVarInArray 都有这一段: allowMaps = true 时把 Map 当成
		// 字典查一个 key。本引擎移植时漏掉了它, 于是
		//   getPropertyFromClass('backend.ClientPrefs', 'keyBinds.note_left', true)
		// 会拿 ClientPrefs.keyBinds 这个 Map 去 Reflect.getProperty, 永远得到 null ——
		// SonicTheFunkChinese 的键位设置页因此整页显示 "- - -"。
		// Int64 counters are boxed once they pass 2^31 (or go negative); Lua's Convert.toLua
		// would push nil for those, so hand Lua a number everywhere a value leaves the engine.
		if(allowMaps && isMap(instance))
			return Int64Util.toScript(instance.get(variable));

		if(stateVars != null)
		{
			// exists+get 两次查表合并成一次 get：key 存在但值为 null 时旧代码也继续往下走，语义相同。
			var retVal:Dynamic = mapGet(stateVars, variable);
			if(retVal != null)
				return Int64Util.toScript(retVal);
		}

		// unspawnNotes 等 ChartNotes 列式存储: 数字段是行下标, Reflect 取不到, 要走 store。
		if(instance != null && isOfTypeFast(instance, ChartNotes.ChartNotesData))
		{
			var rowIdx:Null<Int> = Std.parseInt(variable);
			if(rowIdx != null) return (cast instance : ChartNotes.ChartNotesData).get(rowIdx);
		}

		return Int64Util.toScript(reflectGet(instance, variable));
	}
	static function parseInstances(args:Array<Dynamic>)
	{
		for (i in 0...args.length)
		{
			// 安全: Lua 传进来的数字是 Float, 直接 cast 成 String 再取 .length 在 cpp 上会
			// 读非法内存。只有真正的字符串才需要走 instanceArg 还原。
			if(!Std.isOfType(args[i], String)) continue;
			var myArg:String = cast args[i];
			if(myArg != null && myArg.length > instanceStr.length)
			{
				var index:Int = myArg.indexOf('::');
				if(index > -1)
				{
					myArg = myArg.substring(index+2);
					//trace('Op1: $myArg');
					var lastIndex:Int = myArg.lastIndexOf('::');

					var split:Array<String> = myArg.split('.');
					var rootedAtState:Bool = (lastIndex <= -1);
					var root:Dynamic = rootedAtState ? PlayState.instance : Type.resolveClass(myArg.substring(0, lastIndex));
					var first:String = split[0].trim();
					var resolved:Dynamic = null;

					// 关键: 第一段必须先按"模组对象"查。
					// Psych 把 modchart sprite / text 和脚本变量放在**同一个** variables 表里,
					// 所以 instanceArg('某个sprite') 天然能解析; 本引擎分成
					// modchartSprites / modchartTexts / variables 三张表, 只查 getVarInArray 会
					// 永远得到 null —— 于是 callMethodFromClass('flixel.FlxG','mouse.overlaps',
					// {instanceArg('button')}) 会把 null 送进 flixel, 直接 ACCESS_VIOLATION。
					if(rootedAtState && PlayState.instance != null)
						resolved = PlayState.instance.getLuaObject(first, true);
					if(resolved == null)
						resolved = getVarInArray(root, first);

					for (j in 1...split.length)
					{
						resolved = getVarInArray(resolved, split[j].trim());
					}
					args[i] = resolved;
				}
			}
		}
		return args;
	}

	static function callMethodFromObject(classObj:Dynamic, funcStr:String, args:Array<Dynamic> = null)
	{
		if(args == null) args = [];

		// splitPropertyPath 与 funcStr.split('.') 等价，但相同方法路径复用同一只读数组（不修改它）。
		var split:Array<String> = splitPropertyPath(funcStr);
		var funcToRun:Function = null;
		var obj:Dynamic = classObj;
		//trace('start: ' + obj);
		if(obj == null)
		{
			return null;
		}

		for (i in 0...split.length)
		{
			obj = getVarInArray(obj, split[i].trim());
			//trace(obj, split[i]);
		}

		funcToRun = cast obj;
		if (funcToRun == null) return null;

		// instanceArg('tag') 传进来的是 "##PSYCHLUA_STRINGTOOBJ::tag"；如果那个对象当时并不存在,
		// 解析结果就是 null。把 null 直接送进 flixel 方法会触发原生空指针 ——
		// 实测崩溃: callMethodFromClass('flixel.FlxG','mouse.overlaps',{instanceArg('x'),...})
		//          -> FlxPointer.overlaps(null) -> ACCESS_VIOLATION read at 0x0。
		// 这里保持 Psych 的参数解析语义, 但在"引用的对象不存在"时跳过调用并提示, 而不是崩游戏。
		var raw:Array<Dynamic> = args.copy();
		var parsed:Array<Dynamic> = parseInstances(raw);
		for (i in 0...raw.length)
		{
			if (parsed[i] == null && isInstanceArg(raw[i]))
			{
				// callMethodFromObject 是 static, 不能调用实例方法 luaTrace —— 走静态日志。
				TraceManager.error('trace.lua.callMethodMissingInstance', 'callMethod: instanceArg target does not exist, skipped {}()', [funcStr]);
				return null;
			}
		}

		//trace('end: $obj');
		return Int64Util.toScript(Reflect.callMethod(obj, funcToRun, parsed));
	}

	/** 是否是 instanceArg() 生成的引用字符串（'##PSYCHLUA_STRINGTOOBJ::...'）。 */
	static function isInstanceArg(value:Dynamic):Bool
	{
		return Std.isOfType(value, String) && (cast(value, String)).startsWith(instanceStr);
	}

	static function getTextObject(name:String):FlxText
	{
		var state = getInstance();
		// Check modchart texts from current state
		// isOfTypeFast / mapExists / mapGet / reflectGet：与原 Std.isOfType / Map.exists+get /
		// Reflect.getProperty 是同一批底层调用，只去掉包装层的 Haxe 调用+栈帧（setTextString
		// 每帧都会经过这里）。保留 exists 语义：key 存在但值为 null 时旧代码直接 return null。
		if (isOfTypeFast(state, MusicBeatState)) {
			var mState:MusicBeatState = cast state;
			if (mapExists(mState.modchartTexts, name))
				return mapGet(mState.modchartTexts, name);
		} else if (isOfTypeFast(state, MusicBeatSubstate)) {
			var mSub:MusicBeatSubstate = cast state;
			if (mapExists(mSub.modchartTexts, name))
				return mapGet(mSub.modchartTexts, name);
		}
		if (PlayState.instance != null)
		{
			// 存下结果，避免同一个字段反射读两次（原代码判空和返回各读一次）。
			var direct:FlxText = reflectGet(PlayState.instance, name);
			if (direct != null) return direct;
		}
		return reflectGet(FlxG.state, name);
	}
	public static inline function getTargetInstance()
	{
		if (PlayState.instance == null)
			return FlxG.state;
		return PlayState.instance.isDead ? GameOverSubstate.instance : PlayState.instance;
	}

	// ==================== STATE-AGNOSTIC MODCHART HELPERS ====================

	/** Get the current MusicBeatState (or PlayState) modchart maps, or null */
	static function getStateModchartSprites():Map<String, ModchartSprite> {
		var state = FlxG.state;
		if (PlayState.instance != null) return PlayState.instance.modchartSprites;
		if (Std.isOfType(state, MusicBeatState)) return cast(state, MusicBeatState).modchartSprites;
		if (Std.isOfType(state, MusicBeatSubstate)) return cast(state, MusicBeatSubstate).modchartSprites;
		return null;
	}

	/** 变量表里的值是不是脚本精灵 (ModchartSprite / 0.7.3+ 的 FlxAnimate 精灵)。 */
	static function isLuaSpriteObject(obj:Dynamic):Bool {
		if (obj == null) return false;
		if (Std.isOfType(obj, ModchartSprite)) return true;
		#if flxanimate
		if (Std.isOfType(obj, ModchartAnimateSprite)) return true;
		#end
		return false;
	}

	/**
	 * 0.7.3/1.0.4 的 luaSpriteExists 语义: modchartSprites 或 variables 里存在且确实是
	 * 脚本精灵 (1.0.4 明确只认 ModchartSprite / ModchartAnimateSprite)。
	 */
	static function luaSpriteExists(tag:String):Bool {
		var sprites = getStateModchartSprites();
		if (sprites != null && sprites.exists(tag)) return true;
		var vars = getStateVars();
		return vars != null && vars.exists(tag) && isLuaSpriteObject(vars.get(tag));
	}
	static function getStateModchartTexts():Map<String, ModchartText> {
		var state = FlxG.state;
		if (PlayState.instance != null) return PlayState.instance.modchartTexts;
		if (Std.isOfType(state, MusicBeatState)) return cast(state, MusicBeatState).modchartTexts;
		if (Std.isOfType(state, MusicBeatSubstate)) return cast(state, MusicBeatSubstate).modchartTexts;
		return null;
	}
	static function getStateModchartTweens():Map<String, FlxTween> {
		var state = FlxG.state;
		if (PlayState.instance != null) return PlayState.instance.modchartTweens;
		if (Std.isOfType(state, MusicBeatState)) return cast(state, MusicBeatState).modchartTweens;
		if (Std.isOfType(state, MusicBeatSubstate)) return cast(state, MusicBeatSubstate).modchartTweens;
		return null;
	}
	static function getStateModchartTimers():Map<String, FlxTimer> {
		var state = FlxG.state;
		if (PlayState.instance != null) return PlayState.instance.modchartTimers;
		if (Std.isOfType(state, MusicBeatState)) return cast(state, MusicBeatState).modchartTimers;
		if (Std.isOfType(state, MusicBeatSubstate)) return cast(state, MusicBeatSubstate).modchartTimers;
		return null;
	}
	/**
	 * 诊断: `getDataFromSave` 命中"字段缺失/存档未初始化"这两条分支时, 只把最前面的
	 * 若干条写进 logs/script_log.txt, 用来定位 1.0.4 模组把 nil 当默认值用的场景。
	 * 超出上限后直接返回, 不会因为模组每帧读取存档而刷日志。
	 */
	/** `sound_<tag>` 诊断只记一次、最多 30 条 —— 模组每帧读它也不会把日志刷满。 */
	static var __sndDiagSeen:Map<String, Bool> = new Map();
	static function logSoundDiag(msg:String):Void {
		if (__sndDiagSeen.exists(msg)) return;
		if (Lambda.count(__sndDiagSeen) >= 30) return;
		__sndDiagSeen.set(msg, true);
		backend.ScriptLog.write('snd', msg);
	}
	static function stateNameForDiag():String {
		try { return FlxG.state != null ? Type.getClassName(Type.getClass(FlxG.state)) : 'null'; } catch (e:Dynamic) { return '?'; }
	}

	static var __saveDiagSeen:Map<String, Bool> = new Map();
	static final SAVE_DIAG_LIMIT:Int = 60;
	static function logSaveDiag(key:String, msg:String):Void {
		// 同一个 (存档, 字段) 只记一次: 模组每帧读存档时不会把日志刷满。
		if(__saveDiagSeen.exists(key)) return;
		if(Lambda.count(__saveDiagSeen) >= SAVE_DIAG_LIMIT) return;
		__saveDiagSeen.set(key, true);
		backend.ScriptLog.write('save', msg);
	}

	static function getStateModchartSounds():Map<String, FlxSound> {
		var state = FlxG.state;
		if (PlayState.instance != null) return PlayState.instance.modchartSounds;
		if (Std.isOfType(state, MusicBeatState)) return cast(state, MusicBeatState).modchartSounds;
		if (Std.isOfType(state, MusicBeatSubstate)) return cast(state, MusicBeatSubstate).modchartSounds;
		return null;
	}
	static function getStateModchartSaves():Map<String, FlxSave> {
		var state = FlxG.state;
		if (PlayState.instance != null) return PlayState.instance.modchartSaves;
		if (Std.isOfType(state, MusicBeatState)) return cast(state, MusicBeatState).modchartSaves;
		if (Std.isOfType(state, MusicBeatSubstate)) return cast(state, MusicBeatSubstate).modchartSaves;
		return null;
	}
	#if (!flash && sys)
	static function getStateRuntimeShaders():Map<String, Array<String>> {
		var state = FlxG.state;
		if (PlayState.instance != null) return PlayState.instance.runtimeShaders;
		if (Std.isOfType(state, MusicBeatState)) return cast(state, MusicBeatState).runtimeShaders;
		if (Std.isOfType(state, MusicBeatSubstate)) return cast(state, MusicBeatSubstate).runtimeShaders;
		return null;
	}
	#end
	static function getStateLuaArray():Array<FunkinLua> {
		var state = FlxG.state;
		if (PlayState.instance != null) return PlayState.instance.luaArray;
		if (Std.isOfType(state, MusicBeatState)) return cast(state, MusicBeatState).luaArray;
		if (Std.isOfType(state, MusicBeatSubstate)) return cast(state, MusicBeatSubstate).luaArray;
		return null;
	}

	/** Call onLuas / callOnScripts on whichever MusicBeatState/Substate is active */
	static function callOnStateLuas(event:String, args:Array<Dynamic> = null, ignoreStops:Bool = false, exclusions:Array<String> = null, excludeValues:Array<Dynamic> = null):Dynamic {
		if (args == null) args = [];
		if (exclusions == null) exclusions = [];
		if (excludeValues == null) excludeValues = [];
		var state = FlxG.state;
		if (PlayState.instance != null) return PlayState.instance.callOnLuas(event, args, ignoreStops, exclusions, excludeValues);
		if (Std.isOfType(state, MusicBeatState)) return cast(state, MusicBeatState).callOnLuas(event, args, ignoreStops, exclusions, excludeValues);
		if (Std.isOfType(state, MusicBeatSubstate)) return cast(state, MusicBeatSubstate).callOnLuas(event, args, ignoreStops, exclusions, excludeValues);
		return FunkinLua.Function_Continue;
	}
	static function callOnStateScripts(event:String, args:Array<Dynamic> = null, ignoreStops:Bool = false, exclusions:Array<String> = null, excludeValues:Array<Dynamic> = null):Dynamic {
		if (args == null) args = [];
		if (exclusions == null) exclusions = [];
		if (excludeValues == null) excludeValues = [];
		var state = FlxG.state;
		if (PlayState.instance != null) return PlayState.instance.callOnScripts(event, args, ignoreStops, exclusions, excludeValues);
		if (Std.isOfType(state, MusicBeatState)) {
			var mState:MusicBeatState = cast state;
			mState.callOnHscript(event, args, ignoreStops, exclusions);
			return mState.callOnLuas(event, args, ignoreStops, exclusions, excludeValues);
		}
		if (Std.isOfType(state, MusicBeatSubstate)) {
			var mSub:MusicBeatSubstate = cast state;
			mSub.callOnHscript(event, args, ignoreStops, exclusions);
			return mSub.callOnLuas(event, args, ignoreStops, exclusions, excludeValues);
		}
		return FunkinLua.Function_Continue;
	}

	/** Add a lua script to whichever state is active */
	static function addLuaToState(lua:FunkinLua):Void {
		var arr = getStateLuaArray();
		if (arr != null) arr.push(lua);
	}
	/** Remove a lua script from whichever state is active */
	static function removeLuaFromState(lua:FunkinLua):Void {
		var arr = getStateLuaArray();
		if (arr != null) arr.remove(lua);
	}

	public static function getLowestCharacterGroup():FlxSpriteGroup
	{
		if (PlayState.instance == null) return null;
		var group:FlxSpriteGroup = PlayState.instance.gfGroup;
		var pos:Int = PlayState.instance.members.indexOf(group);

		var newPos:Int = PlayState.instance.members.indexOf(PlayState.instance.boyfriendGroup);
		if(newPos < pos)
		{
			group = PlayState.instance.boyfriendGroup;
			pos = newPos;
		}
		
		newPos = PlayState.instance.members.indexOf(PlayState.instance.dadGroup);
		if(newPos < pos)
		{
			group = PlayState.instance.dadGroup;
			pos = newPos;
		}
		return group;
	}


	#if (!flash && sys)
	public function getShader(obj:String):FlxRuntimeShader
	{
		var killMe:Array<String> = splitPropertyPath(obj);
		var leObj:FlxSprite = getObjectDirectly(killMe[0]);
		if(killMe.length > 1) {
			leObj = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
		}

		if(leObj != null) {
			var shader:Dynamic = leObj.shader;
			var shader:FlxRuntimeShader = shader;
			return shader;
		}
		return null;
	}
	#end
	
	function initLuaShader(name:String, ?glslVersion:Int = 120)
	{
		if(!ClientPrefs.data.shaders) return false;

		#if (!flash && sys)
		if (PlayState.instance != null && PlayState.instance.runtimeShaders.exists(name))
		{
			luaTrace('Shader $name was already initialized!');
			return true;
		}

		// 唯一链（backend.ModAssets）：当前模组 → 全局模组 → mods/shaders/。
		// 全局模组以前被插到链首，同名 rain/adjustColor 之类会被顶掉；
		// uniform 契约不同的 shader 会让整条 camGame 滤镜链输出黑（见 docs/mod-isolation-scheme.md）。
		var folder:String = backend.ModAssets.shaderLayer(name);
		if (folder != null)
		{
			var frag:String = folder + name + '.frag';
			var vert:String = folder + name + '.vert';
			if(FileSystem.exists(frag)) frag = File.getContent(frag);
			else frag = null;
			if(FileSystem.exists(vert)) vert = File.getContent(vert);
			else vert = null;
			if (PlayState.instance != null)
				PlayState.instance.runtimeShaders.set(name, [frag, vert]);
			return true;
		}
		luaTrace('Missing shader $name .frag AND .vert files!', false, false, FlxColor.RED);
		#else
		luaTrace('This platform doesn\'t support Runtime Shaders!', false, false, FlxColor.RED);
		#end
		return false;
	}

	function getGroupStuff(leArray:Dynamic, variable:String):Dynamic {
		var value:Dynamic;
		if(variable.indexOf('.') > -1) {
			var killMe:Array<String> = splitPropertyPath(variable);
			var coverMeInPiss:Dynamic = reflectGet(leArray, killMe[0]);
			for (i in 1...killMe.length-1) {
				coverMeInPiss = reflectGet(coverMeInPiss, killMe[i]);
			}
			// isGroupMap: 与原来的 switch(Type.typeof(...)) 完全相同的四个 Map 类判定，但不分配
			// ValueType.TClass 枚举；非 Map（scale 的 FlxPoint、animation 等类实例）直接走 reflectGet。
			if(isGroupMap(coverMeInPiss))
				value = coverMeInPiss.get(killMe[killMe.length-1]);
			else
				value = reflectGet(coverMeInPiss, killMe[killMe.length-1]);
		} else {
			if(isGroupMap(leArray))
				value = leArray.get(variable);
			else
				value = reflectGet(leArray, variable);
		}
		// Int64 计数 (sicks/goods/...) 给 Lua 前转成脚本能直接算术的类型。
		return Int64Util.toScript(value);
	}

	function loadFrames(spr:FlxSprite, image:String, spriteType:String)
	{
		if (spriteType == null) spriteType = CompatEngine.defaultSpriteType();
		switch(spriteType.toLowerCase().trim())
		{
			case "texture" | "textureatlas" | "tex":
				spr.frames = AtlasFrameMaker.construct(image);

			case "texture_noaa" | "textureatlas_noaa" | "tex_noaa":
				spr.frames = AtlasFrameMaker.construct(image, null, true);

			// 1.0.4: aseprite / texture-packer JSON 图集。
			case 'aseprite' | 'ase' | 'json' | 'jsoni8':
				spr.frames = Paths.getAsepriteAtlas(image);

			case "packer" | "packeratlas" | "pac":
				spr.frames = Paths.getPackerAtlas(image);

			// 1.0.4: 'auto' = 自动判定格式 (sparrow XML → packer/aseprite JSON → TXT)。
			case "auto":
				spr.frames = Paths.getAtlas(image);

			default:
				spr.frames = Paths.getSparrowAtlas(image);
		}
	}

	function setGroupStuff(leArray:Dynamic, variable:String, value:Dynamic) {
		// 注: 原实现只有 Reflect.get/setProperty（没有 Map 分支），这里只把 Reflect 包装内联，语义不变。
		if(variable.indexOf('.') > -1) {
			var killMe:Array<String> = splitPropertyPath(variable);
			var coverMeInPiss:Dynamic = reflectGet(leArray, killMe[0]);
			for (i in 1...killMe.length-1) {
				coverMeInPiss = reflectGet(coverMeInPiss, killMe[i]);
			}
			reflectSet(coverMeInPiss, killMe[killMe.length-1], value);
			return;
		}
		reflectSet(leArray, variable, value);
	}

	function resetTextTag(tag:String) {
		var texts = getStateModchartTexts();
		if(texts == null || !texts.exists(tag)) {
			return;
		}

		var pee:ModchartText = texts.get(tag);
		pee.kill();
		if(pee.wasAdded) {
			getTargetInstance().remove(pee, true);
		}
		pee.destroy();
		texts.remove(tag);
	}

	function resetSpriteTag(tag:String) {
		var sprites = getStateModchartSprites();
		if(sprites == null || !sprites.exists(tag)) {
			return;
		}

		var pee:ModchartSprite = sprites.get(tag);
		pee.kill();
		if(pee.wasAdded) {
			getTargetInstance().remove(pee, true);
		}
		pee.destroy();
		sprites.remove(tag);
	}

	function cancelTween(tag:String) {
		var tweens = getStateModchartTweens();
		if(tweens != null && tweens.exists(tag)) {
			tweens.get(tag).cancel();
			tweens.get(tag).destroy();
			tweens.remove(tag);
		}

		// 0.7.3+: startTween 把 tween 存在 stateVars (见 startTween), 不在
		// modchartTweens 里。只取消真正的 FlxTween —— 变量表里同名的可能是精灵。
		var vars = getStateVars();
		if(vars != null && vars.exists(tag)) {
			var obj:Dynamic = vars.get(tag);
			if(Std.isOfType(obj, FlxTween)) {
				var tween:FlxTween = cast obj;
				tween.cancel();
				tween.destroy();
				vars.remove(tag);
			}
		}
	}

	/**
	 * Whether FlxTween can start on this target/property pair.
	 *
	 * VarTween.setStartValues() throws "The object does not have the property X" when the
	 * target lacks the field, and that throw used to kill the whole frame (and, inside
	 * PlayState.create(), get flattened to a single stack frame by the catch/rethrow).
	 * Mods do call doTweenZoom(tag, 'someSprite') even though only a camera has zoom,
	 * so probe first and report instead of crashing.
	 */
	static function canTweenProperty(obj:Dynamic, field:String):Bool
	{
		if (obj == null) return false;
		try
		{
			return Reflect.getProperty(obj, field) != null;
		}
		catch (e:Dynamic)
		{
			return false;
		}
	}

	function tweenShit(tag:String, vars:String) {
		cancelTween(tag);
		var variables:Array<String> = vars.split('.');
		var sexyProp:Dynamic = getObjectDirectly(variables[0]);
		if(variables.length > 1) {
			sexyProp = getVarInArray(getPropertyLoopThingWhatever(variables), variables[variables.length-1]);
		}
		return sexyProp;
	}

	function cancelTimer(tag:String) {
		var timers = getStateModchartTimers();
		if(timers != null && timers.exists(tag)) {
			var theTimer:FlxTimer = timers.get(tag);
			theTimer.cancel();
			theTimer.destroy();
			timers.remove(tag);
		}
	}

	//Better optimized than using some getProperty shit or idk
	function getFlxEaseByString(?ease:String = '') {
		switch(ease.toLowerCase().trim()) {
			case 'backin': return FlxEase.backIn;
			case 'backinout': return FlxEase.backInOut;
			case 'backout': return FlxEase.backOut;
			case 'bouncein': return FlxEase.bounceIn;
			case 'bounceinout': return FlxEase.bounceInOut;
			case 'bounceout': return FlxEase.bounceOut;
			case 'circin': return FlxEase.circIn;
			case 'circinout': return FlxEase.circInOut;
			case 'circout': return FlxEase.circOut;
			case 'cubein': return FlxEase.cubeIn;
			case 'cubeinout': return FlxEase.cubeInOut;
			case 'cubeout': return FlxEase.cubeOut;
			case 'elasticin': return FlxEase.elasticIn;
			case 'elasticinout': return FlxEase.elasticInOut;
			case 'elasticout': return FlxEase.elasticOut;
			case 'expoin': return FlxEase.expoIn;
			case 'expoinout': return FlxEase.expoInOut;
			case 'expoout': return FlxEase.expoOut;
			case 'quadin': return FlxEase.quadIn;
			case 'quadinout': return FlxEase.quadInOut;
			case 'quadout': return FlxEase.quadOut;
			case 'quartin': return FlxEase.quartIn;
			case 'quartinout': return FlxEase.quartInOut;
			case 'quartout': return FlxEase.quartOut;
			case 'quintin': return FlxEase.quintIn;
			case 'quintinout': return FlxEase.quintInOut;
			case 'quintout': return FlxEase.quintOut;
			case 'sinein': return FlxEase.sineIn;
			case 'sineinout': return FlxEase.sineInOut;
			case 'sineout': return FlxEase.sineOut;
			case 'smoothstepin': return FlxEase.smoothStepIn;
			case 'smoothstepinout': return FlxEase.smoothStepInOut;
			case 'smoothstepout': return FlxEase.smoothStepInOut;
			case 'smootherstepin': return FlxEase.smootherStepIn;
			case 'smootherstepinout': return FlxEase.smootherStepInOut;
			case 'smootherstepout': return FlxEase.smootherStepOut;
		}
		return FlxEase.linear;
	}

	// 0.7.3+/1.0.4 startTween 用：把 options.type 字符串转成 FlxTweenType
	// Used by startTween (0.7.3+): converts the options.type string to FlxTweenType
	function getTweenTypeByString(?type:String = ''):FlxTweenType {
		switch(type.toLowerCase().trim())
		{
			case 'backward': return FlxTweenType.BACKWARD;
			case 'looping' | 'loop': return FlxTweenType.LOOPING;
			case 'persist': return FlxTweenType.PERSIST;
			case 'pingpong': return FlxTweenType.PINGPONG;
		}
		return FlxTweenType.ONESHOT;
	}

	// startTween 的 tween_ 标签规范化（与 0.7.3/1.0.4 一致）
	// startTween tag normalisation (matches 0.7.3/1.0.4)
	function formatVariable(tag:String):String {
		if (tag == null) return '';
		return tag.trim().replace(' ', '_').replace('.', '');
	}

	function blendModeFromString(blend:String):BlendMode {
		switch(blend.toLowerCase().trim()) {
			case 'add': return ADD;
			case 'alpha': return ALPHA;
			case 'darken': return DARKEN;
			case 'difference': return DIFFERENCE;
			case 'erase': return ERASE;
			case 'hardlight': return HARDLIGHT;
			case 'invert': return INVERT;
			case 'layer': return LAYER;
			case 'lighten': return LIGHTEN;
			case 'multiply': return MULTIPLY;
			case 'overlay': return OVERLAY;
			case 'screen': return SCREEN;
			case 'shader': return SHADER;
			case 'subtract': return SUBTRACT;
		}
		return NORMAL;
	}

	function cameraFromString(cam:String):FlxCamera {
		if (PlayState.instance != null) {
			// cam 缺省(null)时按 'game' 走，不要在 null 上调 toLowerCase。
			switch(cam == null ? '' : cam.toLowerCase()) {
				case 'camhud' | 'hud': return PlayState.instance.camHUD;
				case 'camother' | 'other': return PlayState.instance.camOther;
			}
			return PlayState.instance.camGame;
		}
		// Fallback for non-PlayState contexts
		return FlxG.camera;
	}

	public function luaTrace(text:String, ignoreCheck:Bool = false, deprecated:Bool = false, color:FlxColor = FlxColor.WHITE) {
		/*#if LUA_ALLOWED
		if(ignoreCheck || getBool('luaDebugMode')) {
			if(deprecated && !getBool('luaDeprecatedWarnings')) {
				return;
			}
			// Try current state first (MusicBeatState or MusicBeatSubstate)
			var curState = FlxG.state;
			if (PlayState.instance != null)
				PlayState.instance.addTextToDebug(text, color);
			else if (Std.isOfType(curState, MusicBeatState))
				cast(curState, MusicBeatState).addTextToDebug(text, color);
			else if (Std.isOfType(curState, MusicBeatSubstate))
				cast(curState, MusicBeatSubstate).addTextToDebug(text, color);
			TraceManager.info('trace.lua.luaTrace', '{}', [text]);
		}
		#end*/
	}

	function getErrorMessage(status:Int):String {
		#if LUA_ALLOWED
		var v:String = Lua.tostring(lua, -1);
		Lua.pop(lua, 1);

		if (v != null) v = v.trim();
		if (v == null || v == "") {
			switch(status) {
				case Lua.LUA_ERRRUN: return Language.get('trace.lua.errRuntime', 'Runtime Error');
				case Lua.LUA_ERRMEM: return Language.get('trace.lua.errMemory', 'Memory Allocation Error');
				case Lua.LUA_ERRERR: return Language.get('trace.lua.errCritical', 'Critical Error');
			}
			return Language.get('trace.lua.errUnknown', 'Unknown Error');
		}

		return v;
		#end
		return null;
	}

	/**
	 * Format a string by replacing `{}` placeholders with args (same as TraceManager format)
	 */
	static function formatLuaString(pattern:String, args:Array<Dynamic>):String {
		if (args == null || args.length == 0) return pattern;
		for (i in 0...args.length) {
			var pos = pattern.indexOf('{}');
			if (pos < 0) break;
			pattern = pattern.substr(0, pos) + Std.string(args[i]) + pattern.substr(pos + 2);
		}
		return pattern;
	}

	/**
	 * Negative callback cache for call(). A global name is remembered as "nil at stamp S" and
	 * the getglobal/type/pop probe is skipped while the stamp is still S. The stamp survives
	 * only as long as nothing could have defined that global:
	 *   - globalsEpoch advances after every pcall (this Lua state ran script code),
	 *   - HScript.codeEpoch advances whenever any HScript runs or has a variable written
	 *     (HScript code is the only route into LuaApi, which writes Lua globals directly and is
	 *     deliberately untouched this round),
	 *   - probeStamp() refuses to hand out a stamp while this state (or any HScript) is
	 *     executing, so a re-entrant dispatch from inside a chunk can never read a stale entry,
	 *   - set() / addLocalCallback() drop the entry for the exact name they write.
	 * Only nil is cached on purpose: a non-nil, non-function global must keep running the
	 * "attempt to call a X value" error path on every call, or the visible script error
	 * text/loop protection would change.
	 */
	var nilCallbacks:Map<String, Int> = null;
	/**
	 * ScriptLog.isLifecycle() 的结果缓存。LIFECYCLE 是 ScriptLog 里的 static final 表，不会变；
	 * 但 callInner 每次回调都要问一次（再叠加一次 StringMap.exists 的 Haxe 调用）。这里按回调名
	 * 缓存 Bool（存 Dynamic，false 也是非 null 的 vtBool），命中只剩一次内联 __string_hash_get。
	 */
	static var lifecycleCache:Map<String, Dynamic> = new Map();
	static inline function isLifecycleCallback(func:String):Bool
	{
		if (func == null) return false;
		var cached:Dynamic = mapGet(lifecycleCache, func);
		if (cached != null) return cast cached;
		var res:Bool = backend.ScriptLog.isLifecycle(func);
		lifecycleCache.set(func, res);
		return res;
	}
	/** Bumped whenever script code ran in this state (its globals may have changed). */
	var globalsEpoch:Int = 0;
	/** Depth of Lua.pcall frames of this state (see probeStamp()); a counter, not a flag,
	 * because a Haxe callback invoked from a chunk can re-enter call() on the same state. */
	var luaExecDepth:Int = 0;
	var foldedGlobals:Int = -1;
	var foldedHScript:Int = -1;
	var nilStamp:Int = 0;

	/**
	 * Stamp to compare against nilCallbacks entries, or -1 when nothing may be cached/read.
	 * A changed stamp means every cached "this callback is nil" observation may be stale.
	 */
	inline function probeStamp():Int
	{
		#if HSCRIPT_ALLOWED
		var bridgeEpoch:Int = script.hscript.HScript.codeEpoch;
		var bridgeBusy:Bool = script.hscript.HScript.execDepth > 0;
		#else
		var bridgeEpoch:Int = 0;
		var bridgeBusy:Bool = false;
		#end
		if (luaExecDepth > 0 || bridgeBusy) return -1;
		if (foldedGlobals != globalsEpoch || foldedHScript != bridgeEpoch)
		{
			foldedGlobals = globalsEpoch;
			foldedHScript = bridgeEpoch;
			nilStamp++;
		}
		// Long-session guard: the stamp only has to differ from every stored value. Resetting it
		// together with the map keeps that true without any overflow reasoning.
		if (nilStamp >= 0x20000000)
		{
			nilStamp = 0;
			if (nilCallbacks != null) nilCallbacks.clear();
		}
		return nilStamp;
	}

	var lastCalledFunction:String = '';

	/**
	 * 记录一次脚本报错：连续报错达到 scriptErrorLimit 后只静默重复的报告（脚本继续运行），
	 * 防止在 update 循环里因同一个错误每帧刷屏、白白占用性能。
	 * scriptErrorLimit <= 0 表示永不静默 —— 无论报错多少，每条都照常打印（默认值即 0）。
	 * 只有每帧/每步回调参与计数（见 ScriptErrorGuard）：一次性回调（onEvent、onKeyPress…）
	 * 报错照常打印，且不会把整个脚本关掉 —— 否则它在别的回调里本该正常工作的功能会一起失效。
	 * @param callback 触发报错的回调名，缺省取最近一次 call() 的函数名
	 * @return true = 这次报错应当安静下来（不再打印 / 不再写日志），脚本**继续运行**
	 */
	function registerError(callback:String = null):Bool {
		if (!ClientPrefs.data.ignoreErrorLoopScripts) return false;
		var limit:Int = ClientPrefs.data.scriptErrorLimit;
		if (limit <= 0) return false;
		if (callback == null) callback = lastCalledFunction;
		if (!ScriptErrorGuard.isLoopCallback(callback)) return false;
		errorLoopCount++;
		if (errorLoopCount >= limit) {
			// 1.0.4 不会因为脚本报错就停掉整个脚本: 一个每帧报错的回调本来就每次都中断在同一行,
			// 而 onEndSong / onEvent / onTimerCompleted 这些回调必须照常工作。以前这里 closed = true
			// 会把整个脚本封死 —— 实测 SonicTheFunkChinese 的 results.lua 在第一秒就被打死,
			// onEndSong 永不执行, 结算界面永远不出现。现在只安静下来。
			// 为了日志不被刷爆, 只在刚触发时和之后每 600 次留一条汇总。
			if (errorLoopCount == limit || errorLoopCount % 600 == 0)
				TraceManager.warn('trace.script.errorLoopSilenced', 'Repeated errors silenced ({} times, script still running): {} :: {}', [errorLoopCount, scriptName, callback]);
			return true;
		}
		return false;
	}
	/** 每帧/每步回调成功执行后重置连续报错计数（只有"持续报错"才算循环）。 */
	inline function resetErrors():Void {
		errorLoopCount = 0;
	}

	public function call(func:String, args:Array<Dynamic>):Dynamic {
		// 记录当前执行的脚本 (见 executing 的说明), 返回时恢复, 支持嵌套调用。
		var __prevExec:FunkinLua = executing;
		executing = this;
		// 脚本执行期间, 复用参数槽会串台 (脚本可能再次触发引擎回调), 见 backend.Scripts。
		backend.Scripts.enterExec();
		var __ret:Dynamic = callInner(func, args);
		backend.Scripts.exitExec();
		executing = __prevExec;
		return __ret;
	}

	function callInner(func:String, args:Array<Dynamic>):Dynamic {
		#if LUA_ALLOWED
		if(closed) return Function_Continue;

		lastCalledFunction = func;
		// 只记录生命周期回调（见 ScriptLog.isLifecycle）：这里是唯一的分发汇聚点，
		// 所以 PlayState 覆盖 callOnLuas 也拦不住它；高频回调不记，避免每次回调写文件。
		if(isLifecycleCallback(func))
			backend.ScriptLog.write('cb', scriptName + ' <- ' + func);
		try {
			if(lua == null) return Function_Continue;

			// Negative callback cache (see nilCallbacks): skip the whole probe when this exact
			// global was already observed to be nil and nothing could have defined it since.
			var stamp:Int = probeStamp();
			if (stamp >= 0 && nilCallbacks != null)
			{
				var seen:Null<Int> = mapGet(nilCallbacks, func);
				if (seen != null && seen == stamp) return Function_Continue;
			}

			Lua.getglobal(lua, func);
			var type:Int = Lua.type(lua, -1);

			if (type != Lua.LUA_TFUNCTION) {
				if (type > Lua.LUA_TNIL) {
					if (!registerError(func)) {
						if (CompatEngine.compatMode()) {
							// Old-style error message (PsychEngine 0.6.3 format)
							luaTrace("ERROR (" + func + "): attempt to call a " + typeToString(type) + " value", false, false, FlxColor.RED);
						} else {
							var typeName:String = typeToString(type);
							var pattern = Language.get('trace.lua.callNotFunction', 'ERROR ({}): attempt to call a {} value');
							var errMsg = formatLuaString(pattern, [func, typeName]);
							luaTrace(errMsg, false, false, FlxColor.RED);
							TraceManager.error('trace.lua.callNotFunction', 'ERROR ({}): attempt to call a {} value', [func, typeName]);
						}
					}
				}

				// Only "absent" is cached; a non-nil, non-function value must keep hitting the
				// error path above on every call.
				if (type <= Lua.LUA_TNIL && stamp >= 0)
				{
					if (nilCallbacks == null) nilCallbacks = new Map();
					nilCallbacks.set(func, stamp);
				}

				Lua.pop(lua, 1);
				return Function_Continue;
			}

			for (arg in args) pushLuaArg(lua, arg);
			// While the chunk runs, engine callbacks it triggers can re-enter this same state,
			// so probeStamp() reports -1 for that window.
			luaExecDepth++;
			var status:Int;
			try {
				status = Lua.pcall(lua, args.length, 1, 0);
				luaExecDepth--;
			} catch (e:Dynamic) {
				luaExecDepth--;
				throw e;
			}
			globalsEpoch++; // script code ran: it may have defined any global

			// Checks if it's not successful, then show a error.
			if (status != Lua.LUA_OK) {
				var error:String = getErrorMessage(status);
				// 先问 error-loop 保护要不要安静这次报错; 但脚本本身不会被关掉(见 registerError)。
				if (!registerError(func)) {
					backend.ScriptLog.write('error', 'lua ' + scriptName + ' :: ' + func + ' :: ' + error);
					if (!CompatEngine.compatMode()) {
						// Old-style error message (PsychEngine 0.6.3 format)
						luaTrace("ERROR (" + func + "): " + error, false, false, FlxColor.RED);
					} else {
						var pattern = Language.get('trace.lua.callRuntimeError', 'ERROR ({}): {}');
						var errMsg = formatLuaString(pattern, [func, error]);
						luaTrace(errMsg, false, false, FlxColor.RED);
						TraceManager.error('trace.lua.callRuntimeError', 'ERROR ({}): {}', [func, error]);
					}
				}
				return Function_Continue;
			}

			// If successful, pass and then return the result.
			var result:Dynamic = fromLuaFast(lua, -1);
			if (result == null) result = Function_Continue;

			Lua.pop(lua, 1);
			if (ScriptErrorGuard.isLoopCallback(func)) resetErrors();
			return result;
		}
		catch (e:Dynamic) {
			globalsEpoch++; // an error path may still have written globals
			backend.ScriptLog.write('error', 'lua-exception ' + scriptName + ' :: ' + lastCalledFunction + ' :: ' + Std.string(e));
			if (!CompatEngine.compatMode()) {
				trace(e);
			} else {
				TraceManager.error('trace.lua.callError', '{}', [e]);
			}
			registerError(lastCalledFunction);
		}
		#end
		return Function_Continue;
	}

	/**
	 * 1.0.4 风格: indices 可以是 '0,1,2' 字符串或索引数组; prefix 为 null 时走
	 * `animation.add`(直接按帧索引建动画), 否则走 `animation.addByIndices`。
	 * 帧率放宽为 Float。
	 */
	static function addAnimByIndices(obj:String, name:String, prefix:String, indices:Any, framerate:Float = 24, loop:Bool = false)
	{
		var die:Array<Int> = normalizeFrameIndices(indices);

		if(PlayState.instance.getLuaObject(obj, false)!=null) {
			var pussy:FlxSprite = PlayState.instance.getLuaObject(obj, false);
			if(prefix != null) pussy.animation.addByIndices(name, prefix, die, '', safeInt(framerate), loop);
			else pussy.animation.add(name, die, framerate, loop);
			if(pussy.animation.curAnim == null) {
				pussy.animation.play(name, true);
			}
			return true;
		}

		var pussy:FlxSprite = Reflect.getProperty(getInstance(), obj);
		if(pussy != null) {
			if(prefix != null) pussy.animation.addByIndices(name, prefix, die, '', safeInt(framerate), loop);
			else pussy.animation.add(name, die, framerate, loop);
			if(pussy.animation.curAnim == null) {
				pussy.animation.play(name, true);
			}
			return true;
		}
		return false;
	}

	/**
	 * Lua 数字 -> Int 的安全转换: 兼容用 Float 传参的 1.0.4 模组
	 * (本引擎固定的 flixel 版本里 setGraphicSize / addByPrefix 仍是 Int)。
	 * NaN / null 一律回落为 0, 绝不抛异常。
	 */
	/**
	 * Lua 数字 -> Int 的安全转换。
	 *
	 * 关键点: linc_luajit 的 Convert.fromLua 对 LUA_TNUMBER 返回的是
	 * **Float**(lua_Number 是 double), 所以任何声明为 `Any`/`Dynamic` 的数字参数
	 * 在运行时都是 Float 而不是 Int —— 直接 `Std.isOfType(v, Int)` 会永远为假。
	 */
	public static function anyToInt(value:Dynamic, fallback:Int = 0):Int
	{
		if (value == null) return fallback;
		if (Std.isOfType(value, Int)) return cast value;
		if (Std.isOfType(value, Float))
		{
			var f:Float = cast(value, Float);
			return Math.isNaN(f) ? fallback : Std.int(f);
		}
		var parsed:Null<Int> = Std.parseInt(Std.string(value));
		return parsed == null ? fallback : parsed;
	}

	/**
	 * 把 Lua 传来的颜色字符串安全地转成 ARGB 整数。
	 * null / 空 / 非法值一律返回不透明白色，绝不抛异常 —— 颜色是脚本里最常缺省
	 * 的参数之一（例如 setTextBorder('x', 4) 少传颜色），在 cpp 上对 null 调
	 * startsWith 会直接崩游戏。
	 */
	public static function safeColor(color:String):Int
	{
		var c:String = (color == null) ? '' : color.trim();
		if (c.length == 0) return 0xFFFFFFFF;

		// 0.6.3/0.7.3 保持原有的宽松行为（前缀 0xff 后交给 Std.parseInt，它会部分解析，
		// 例如 '0xffzzz' → 255）—— 只有 1.0.4 追加严格校验，这样 063/073 逐字节等价。
		if (!CompatEngine.is104())
		{
			var lenient:String = c;
			if (!lenient.startsWith('0x')) lenient = '0xff' + lenient;
			var lenientParsed:Null<Int> = Std.parseInt(lenient);
			return lenientParsed == null ? 0xFFFFFFFF : lenientParsed;
		}

		var hadPrefix:Bool = c.startsWith('0x') || c.startsWith('0X');
		var digits:String = hadPrefix ? c.substr(2) : c;

		// Std.parseInt 会"部分解析"—— '0xffzzz' 会安静地返回 255 而不是失败, 所以这里
		// 必须自己校验: 只接受全是十六进制数字的 6 位(RGB / AARRGGBB 前缀形式)或 8 位。
		// 非法输入一律回落为不透明白色, 而不是悄悄变成某个随机颜色。
		if (digits.length != 6 && digits.length != 8) return 0xFFFFFFFF;
		for (i in 0...digits.length)
		{
			var code:Int = digits.charCodeAt(i);
			var isHex:Bool = (code >= 48 && code <= 57)   // 0-9
				|| (code >= 97 && code <= 102)            // a-f
				|| (code >= 65 && code <= 70);            // A-F
			if (!isHex) return 0xFFFFFFFF;
		}

		// Psych 约定: 不带前缀的 6 位是 RGB(alpha 强制 FF); 带前缀则原样使用。
		var full:String = hadPrefix ? ('0x' + digits)
			: ((digits.length == 6) ? ('0xff' + digits) : ('0x' + digits));
		var parsed:Null<Int> = Std.parseInt(full);
		return parsed == null ? 0xFFFFFFFF : parsed;
	}

	public static inline function safeInt(value:Null<Float>):Int
	{
		if (value == null) return 0;
		if (Math.isNaN(value)) return 0;
		return Std.int(value);
	}

	/**
	 * 把 Lua 传来的帧索引统一成 Array<Int>:
	 *   null            -> [0]           (1.0.4 默认)
	 *   '0,1,2' / '0' -> [0,1,2]
	 *   {0, 1.0, '2'}   -> [0,1,2]
	 * 任何无法解析的元素按 0 处理，绝不抛异常(脚本不应因参数类型崩游戏)。
	 */
	public static function normalizeFrameIndices(indices:Any):Array<Int>
	{
		var out:Array<Int> = [];
		if(indices == null)
		{
			out.push(0);
			return out;
		}

		if(Std.isOfType(indices, String))
		{
			var str:String = cast(indices, String);
			for(part in str.split(','))
			{
				var p:String = part.trim();
				if(p.length == 0) continue;
				var v:Null<Int> = Std.parseInt(p);
				out.push(v == null ? 0 : v);
			}
			if(out.length == 0) out.push(0);
			return out;
		}

		if(Std.isOfType(indices, Array))
		{
			var arr:Array<Dynamic> = cast indices;
			for(v in arr)
			{
				if(v == null) { out.push(0); continue; }
				if(Std.isOfType(v, Int)) out.push(cast v);
				else if(Std.isOfType(v, String))
				{
					var parsed:Null<Int> = Std.parseInt(cast(v, String).trim());
					out.push(parsed == null ? 0 : parsed);
				}
				else if(Std.isOfType(v, Float)) out.push(Std.int(cast(v, Float)));
				else
				{
					var parsed:Null<Int> = Std.parseInt(Std.string(v));
					out.push(parsed == null ? 0 : parsed);
				}
			}
			if(out.length == 0) out.push(0);
			return out;
		}

		// 单个数字 / 其它标量
		if(Std.isOfType(indices, Int)) { out.push(cast indices); return out; }
		if(Std.isOfType(indices, Float)) { out.push(Std.int(cast(indices, Float))); return out; }
		var single:Null<Int> = Std.parseInt(Std.string(indices));
		out.push(single == null ? 0 : single);
		return out;
	}

	/**
	 * 1.0.4 `allowInstances` 用: 把 instanceArg() 产生的
	 * `##PSYCHLUA_STRINGTOOBJ::obj[::Class]` 字符串还原成对象。
	 * 非字符串/数组原样返回。
	 */
	public static function parseInstanceValue(value:Dynamic):Dynamic
	{
		if(value == null) return null;
		if(Std.isOfType(value, Array))
		{
			var arr:Array<Dynamic> = cast value;
			if(arr.length > 0) parseInstances(arr);
			return arr;
		}
		if(!Std.isOfType(value, String)) return value;
		var arr:Array<Dynamic> = [value];
		parseInstances(arr);
		return arr[0];
	}

	public static function getPropertyLoopThingWhatever(killMe:Array<String>, ?checkForTextsToo:Bool = true, ?getProperty:Bool=true):Dynamic
	{
		var coverMeInPiss:Dynamic = getObjectDirectly(killMe[0], checkForTextsToo);
		var end = killMe.length;
		if(getProperty)end=killMe.length-1;

		for (i in 1...end) {
			coverMeInPiss = getVarInArray(coverMeInPiss, killMe[i]);
		}
		return coverMeInPiss;
	}

	public static function getObjectDirectly(objectName:String, ?checkForTextsToo:Bool = true):Dynamic
	{
		// 0.7.3/1.0.4: 'game' / 'this' / 'instance' 是 PlayState 本身的首段关键字,
		// 必须在所有查找之前处理 (upstream LuaUtils.getObjectDirectly)。
		// 0.6.3 脚本没有 'game.x' 写法, 无条件启用无副作用。
		if (objectName == 'game' || objectName == 'this' || objectName == 'instance')
			return PlayState.instance;

		// 1.0.4 的顺序: 先查 state 的共享变量表, 再查 modchart sprite / text。
		// 变量表里不止有精灵 —— 带 tag 的音效 (sound_xxx)、Map、数字都在这儿, 而
		// getLuaObject() 的返回类型是 FlxSprite, 先走它就会把 FlxSound 当成精灵返回。
		var coverMeInPiss:Dynamic = null;
		var vars = getStateVars();
		// exists+get 合并成一次 mapGet：key 存在但值为 null 时旧代码的 coverMeInPiss 也是 null，后续分支相同。
		if (vars != null) coverMeInPiss = mapGet(vars, objectName);
		if (coverMeInPiss == null && PlayState.instance != null)
		{
			// 等价于 PlayState.instance.getLuaObject(objectName, checkForTextsToo)，但 variables
			// 表在上面已经查过了（PlayState.instance != null 时 getStateVars() 就是它），
			// 这里只补查 modchartSprites / modchartTexts，省掉每个属性路径一次重复的 Map.exists。
			var playState = PlayState.instance;
			// 保留 exists 语义（key 存在但值为 null 时旧代码不会继续查 modchartTexts），只是把
			// StringMap.exists/get 的 Haxe 调用换成内联的同一个 C 函数。
			if (mapExists(playState.modchartSprites, objectName))
				coverMeInPiss = mapGet(playState.modchartSprites, objectName);
			else if (checkForTextsToo && mapExists(playState.modchartTexts, objectName))
				coverMeInPiss = mapGet(playState.modchartTexts, objectName);
		}
		if(coverMeInPiss==null)
		{
			// 原 getVarInArrayOutsideStateVars(getInstance(), objectName) 就地展开（只此一个调用点）：
			// 省一次 Haxe 调用，并且调用方已查过 variables / modchartSprites / modchartTexts，不再重复查。
			var fallbackInstance:Dynamic = getInstance();
			if (objectName.indexOf('[') > -1)
				coverMeInPiss = getVarInArray(fallbackInstance, objectName, false);
			else if (fallbackInstance != null && isOfTypeFast(fallbackInstance, ChartNotes.ChartNotesData) && Std.parseInt(objectName) != null)
				coverMeInPiss = (cast fallbackInstance : ChartNotes.ChartNotesData).get(Std.parseInt(objectName));
			else
				coverMeInPiss = Int64Util.toScript(reflectGet(fallbackInstance, objectName));
		}

		// 诊断: 脚本读 sound_<tag> 却什么都没找到时记一条(去重, 最多 30 条),
		// 用来定位"带 tag 的音效到底进没进变量表 / 在哪个 state 里"。
		if (coverMeInPiss == null && objectName != null && StringTools.startsWith(objectName, 'sound_'))
		{
			var vars2 = getStateVars();
			logSoundDiag('miss    ' + objectName + '  vars=' + (vars2 != null ? Std.string(Lambda.count(vars2)) : 'null')
				+ '  state=' + stateNameForDiag() + '  playState=' + (PlayState.instance != null));
		}

		return coverMeInPiss;
	}


	/**
	 * Gives a frame to a sprite a script built without an image: called when it is added to the state
	 * (addLuaSprite) and when a shader is put on it (setSpriteShader), the two moments such a sprite
	 * has to work.
	 *
	 * `makeLuaSprite(tag, '')` (what the "shader background" stages write) leaves the sprite with no
	 * frame at all, and `FlxSprite.draw()` returns on `_frame.type == EMPTY` before it ever runs a
	 * shader -- so such a sprite is invisible and the whole phase it was meant to fill is black, no
	 * matter how correct the shader is. The shader also cannot work without a texture: the
	 * Shadertoy-converted ones (`neruneru`, `void`, ...) read `openfl_TextureSize` for their
	 * coordinates and take the output alpha from `texture(bitmap, uv).a`.
	 *
	 * A 1x1 opaque white frame is the minimum that satisfies both and stays out of the way: the
	 * shader's own maths normalises by the texture size, so a square 1x1 gives the plain [-1,1]
	 * domain, the alpha comes out 1 (opaque), and the on-screen size is still whatever the script's
	 * setGraphicSize/scaleObject asks for. Mods that get this right make the frame themselves
	 * (`makeGraphic(tag, screenWidth, screenHeight)`) and are untouched: this only runs when the
	 * sprite has no graphic.
	 */
	public static function ensureSpriteFrame(sprite:FlxSprite):Void
	{
		if(sprite == null || sprite.graphic != null) return;
		#if flxanimate
		// FlxAnimate 精灵没有传统的 frames/graphic: 给它们塞 1x1 白图会顶掉图集,
		// 而且 PsychFlxAnimate.draw() 在没有 atlas 时本来就直接 return。
		if(Std.isOfType(sprite, ModchartAnimateSprite)) return;
		#end
		sprite.makeGraphic(1, 1, FlxColor.WHITE);
	}

	/** Sprite named by a Lua tag or object path, resolved exactly like setSpriteShader(). */
	public static function resolveSpriteByTag(obj:String):FlxSprite
	{
		if(obj == null || obj.length == 0) return null;
		var killMe:Array<String> = splitPropertyPath(obj);
		var leObj:Dynamic = getObjectDirectly(killMe[0]);
		if(killMe.length > 1)
			leObj = getVarInArray(getPropertyLoopThingWhatever(killMe), killMe[killMe.length-1]);
		return (leObj != null && Std.isOfType(leObj, FlxSprite)) ? cast leObj : null;
	}

	/**
	 * Effect name -> WiggleEffectType, following H-Slice's addWiggleEffect mapping: the PE fork
	 * names the heat waves HORIZONTAL/VERTICAL and has no GLITCH, so everything that is not one of
	 * the four named looks is the flag look (which is also H-Slice's default).
	 */
	public static function wiggleTypeFromName(type:String):WiggleEffectType
	{
		if(type != null) switch(type.toUpperCase()) {
			case 'WAVY' | 'WAVE': return WiggleEffectType.WAVY;
			case 'DREAMY': return WiggleEffectType.DREAMY;
			case 'HORIZONTAL' | 'HEAT_WAVE_HORIZONTAL': return WiggleEffectType.HEAT_WAVE_HORIZONTAL;
			case 'VERTICAL' | 'HEAT_WAVE_VERTICAL': return WiggleEffectType.HEAT_WAVE_VERTICAL;
		}
		return WiggleEffectType.FLAG;
	}

	function typeToString(type:Int):String {
		#if LUA_ALLOWED
		switch(type) {
			case Lua.LUA_TBOOLEAN: return "boolean";
			case Lua.LUA_TNUMBER: return "number";
			case Lua.LUA_TSTRING: return "string";
			case Lua.LUA_TTABLE: return "table";
			case Lua.LUA_TFUNCTION: return "function";
		}
		if (type <= Lua.LUA_TNIL) return "nil";
		#end
		return "unknown";
	}

	public function set(variable:String, data:Dynamic) {
		#if LUA_ALLOWED
		if(lua == null) {
			return;
		}

		// Writing a global can turn a cached "absent" into a real callback.
		if (nilCallbacks != null) nilCallbacks.remove(variable);

		var oldEnableUnsupportedTraces:Bool = Convert.enableUnsupportedTraces;
		Convert.enableUnsupportedTraces = false;
		Convert.toLua(lua, data);
		Convert.enableUnsupportedTraces = oldEnableUnsupportedTraces;
		Lua.setglobal(lua, variable);
		#end
	}

	#if LUA_ALLOWED
	public function getBool(variable:String) {
		var result:String = null;
		Lua.getglobal(lua, variable);
		result = Convert.fromLua(lua, -1);
		Lua.pop(lua, 1);

		if(result == null) {
			return false;
		}
		return (result == 'true');
	}
	#end

	public function stop() {
		#if LUA_ALLOWED
		if(lua == null) {
			return;
		}
		backend.ScriptLog.write('load', 'STOP ' + scriptName);

		// 清理 require 专用回调，避免 Lua_helper 全局静态 map 越积越多
		// English: clean up the require-only callback so the global static map doesn't grow
		if (__requireResolveName != null)
		{
			try { Lua_helper.remove_callback(lua, __requireResolveName); }
			catch (e:Dynamic) {}
			__requireResolveName = null;
			__requireChunksName = null;
		}

		// 清理 import 专用回调（同上）。English: clean up the import-only callback (same reason).
		if (__importResolveName != null)
		{
			try { Lua_helper.remove_callback(lua, __importResolveName); }
			catch (e:Dynamic) {}
			__importResolveName = null;
		}

		try { Lua_helper.forget_state(lua); } catch (e:Dynamic) {}

		Lua.close(lua);
		lua = null;
		#end
	}

	public static inline function getInstance()
	{
		if (PlayState.instance == null)
			return FlxG.state;
		return PlayState.instance.isDead ? GameOverSubstate.instance : PlayState.instance;
	}
}

/**
 * 自定义子状态：内容由脚本的 onCustomSubstate* 事件驱动。
 * English: Custom substate — its content is driven by the onCustomSubstate*
 * script events (open via openCustomSubstate, close via closeCustomSubstate).
 */
class CustomSubstate extends MusicBeatSubstate
{
	public static var name:String = 'unnamed';
	public static var instance:CustomSubstate;

	override function create()
	{
		instance = this;
		if (PlayState.instance != null) {
			// Lua 侧不能直接转换 CustomSubstate 实例，给一个安全的字符串名；
			// HScript 侧仍按 0.7.3 暴露真实实例。
			PlayState.instance.setOnLuas('customSubstate', name);
			PlayState.instance.setOnHscript('customSubstate', this);
		}

		PlayState.instance.callOnScripts('onCustomSubstateCreate', [name]);
		super.create();
		PlayState.instance.callOnScripts('onCustomSubstateCreatePost', [name]);
	}
	
	public function new(name:String)
	{
		CustomSubstate.name = name;
		if (PlayState.instance != null) {
			PlayState.instance.setOnLuas('customSubstateName', name);
			PlayState.instance.setOnHscript('customSubstateName', name);
		}
		super();
		cameras = [FlxG.cameras.list[FlxG.cameras.list.length - 1]];
	}
	
	override function update(elapsed:Float)
	{
		PlayState.instance.callOnScripts('onCustomSubstateUpdate', [name, elapsed]);
		super.update(elapsed);
		PlayState.instance.callOnScripts('onCustomSubstateUpdatePost', [name, elapsed]);
	}

	override function destroy()
	{
		if (PlayState.instance != null) {
			PlayState.instance.callOnScripts('onCustomSubstateDestroy', [name]);
			PlayState.instance.setOnLuas('customSubstate', null);
			PlayState.instance.setOnLuas('customSubstateName', 'unnamed');
			PlayState.instance.setOnHscript('customSubstate', null);
			PlayState.instance.setOnHscript('customSubstateName', 'unnamed');
		}
		instance = null;
		name = 'unnamed';
		super.destroy();
	}
}
