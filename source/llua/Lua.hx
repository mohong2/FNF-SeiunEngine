package llua;

import llua.State;
import llua.Convert;

@:buildXml('<include name="${haxelib:linc_luajit}/project/Build.xml" />')
@:unreflective
@:include('linc_lua.h')
extern class Lua {
	public static inline var LUA_MULTRET:Int = (-1);
	public static inline var LUA_REGISTRYINDEX:Int = (-10000);
	public static inline var LUA_ENVIRONINDEX:Int = (-10001);
	public static inline var LUA_GLOBALSINDEX:Int = (-10002);

	public static inline var LUA_OK:Int = 0;
	public static inline var LUA_YIELD:Int = 1;
	public static inline var LUA_ERRRUN:Int = 2;
	public static inline var LUA_ERRSYNTAX:Int = 3;
	public static inline var LUA_ERRMEM:Int = 4;
	public static inline var LUA_ERRERR:Int = 5;
	public static inline var LUA_TNONE:Int = (-1);
	public static inline var LUA_TNIL:Int = 0;
	public static inline var LUA_TBOOLEAN:Int = 1;
	public static inline var LUA_TLIGHTUSERDATA:Int = 2;
	public static inline var LUA_TNUMBER:Int = 3;
	public static inline var LUA_TSTRING:Int = 4;
	public static inline var LUA_TTABLE:Int = 5;
	public static inline var LUA_TFUNCTION:Int = 6;
	public static inline var LUA_TUSERDATA:Int = 7;
	public static inline var LUA_TTHREAD:Int = 8;
	public static inline var LUA_MINSTACK:Int = 20;

	public static inline var LUA_GCSTOP:Int = 0;
	public static inline var LUA_GCRESTART:Int = 1;
	public static inline var LUA_GCCOLLECT:Int = 2;
	public static inline var LUA_GCCOUNT:Int = 3;
	public static inline var LUA_GCCOUNTB:Int = 4;
	public static inline var LUA_GCSTEP:Int = 5;
	public static inline var LUA_GCSETPAUSE:Int = 6;
	public static inline var LUA_GCSETSTEPMUL:Int = 7;

	public static inline var LUA_HOOKCALL:Int = 0;
	public static inline var LUA_HOOKRET:Int = 1;
	public static inline var LUA_HOOKLINE:Int = 2;
	public static inline var LUA_HOOKCOUNT:Int = 3;
	public static inline var LUA_HOOKTAILRET:Int = 4;
	public static inline var LUA_MASKCALL:Int = (1 << LUA_HOOKCALL);
	public static inline var LUA_MASKRET:Int = (1 << LUA_HOOKRET);
	public static inline var LUA_MASKLINE:Int = (1 << LUA_HOOKLINE);
	public static inline var LUA_MASKCOUNT:Int = (1 << LUA_HOOKCOUNT);

	@:native('lua_upvalueindex')
	static function upvalueindex(i:Int):Int;

	@:native('lua_close')
	static function close(l:State):Void;

	@:native('lua_newthread')
	static function newthread(l:State):State;

	@:native('lua_gettop')
	static function gettop(l:State):Int;

	@:native('lua_settop')
	static function settop(l:State, idx:Int):Void;

	@:native('lua_pushvalue')
	static function pushvalue(l:State, idx:Int):Void;

	@:native('lua_remove')
	static function remove(l:State, idx:Int):Void;

	@:native('lua_insert')
	static function insert(l:State, idx:Int):Void;

	@:native('lua_replace')
	static function replace(l:State, idx:Int):Void;

	@:native('lua_checkstack')
	static function checkstack(l:State, sz:Int):Int;

	@:native('lua_xmove')
	static function xmove(from:State, to:State, n:Int):Void;

	@:noCompletion
	@:native('lua_isnumber')
	static function _isnumber(l:State, idx:Int):Int;

	static inline function isnumber(l:State, idx:Int):Bool
		return _isnumber(l, idx) != 0;

	@:noCompletion
	@:native('lua_isfunction')
	static function _isfunction(l:State, idx:Int):Int;

	static inline function isfunction(l:State, idx:Int):Bool
		return _isfunction(l, idx) != 0;

	@:noCompletion
	@:native('lua_isstring')
	static function _isstring(l:State, idx:Int):Int;

	static inline function isstring(l:State, idx:Int):Bool
		return _isstring(l, idx) != 0;

	@:noCompletion
	@:native('lua_iscfunction')
	static function _iscfunction(l:State, idx:Int):Int;

	static inline function iscfunction(l:State, idx:Int):Bool
		return _iscfunction(l, idx) != 0;

	@:noCompletion
	@:native('lua_isuserdata')
	static function _isuserdata(l:State, idx:Int):Int;

	static inline function isuserdata(l:State, idx:Int):Bool
		return _isuserdata(l, idx) != 0;

	@:noCompletion
	@:native('lua_isboolean')
	static function _isboolean(l:State, idx:Int):Int;

	static inline function isboolean(l:State, idx:Int):Bool
		return _isboolean(l, idx) != 0;

	@:native('lua_type')
	static function type(l:State, idx:Int):Int;

	@:native('linc::lua::_typename')
	static function typename(l:State, tp:Int):String;

	@:native('lua_equal')
	static function equal(l:State, idx1:Int, idx2:Int):Int;

	@:native('lua_rawequal')
	static function rawequal(l:State, idx1:Int, idx2:Int):Int;

	@:native('lua_lessthan')
	static function lessthan(l:State, idx1:Int, idx2:Int):Int;

	@:native('lua_tonumber')
	static function tonumber(l:State, idx:Int):Float;

	@:native('lua_tointeger')
	static function tointeger(l:State, idx:Int):Int;

	@:noCompletion
	@:native('lua_toboolean')
	static function _toboolean(l:State, idx:Int):Int;

	static inline function toboolean(l:State, idx:Int):Bool
		return _toboolean(l, idx) != 0;

	@:native('linc::lua::tolstring')
	static function tolstring(l:State, idx:Int, len:UInt):String;

	@:native('lua_objlen')
	static function objlen(l:State, idx:Int):Int;

	@:native('linc::lua::tocfunction')
	static function tocfunction(l:State, idx:Int):cpp.Callable<StatePointer->Int>;

	@:native('lua_touserdata')
	static function touserdata(l:State, idx:Int):Void;

	@:native('lua_tothread')
	static function tothread(l:State, idx:Int):State;

	@:native('lua_topointer')
	static function topointer(l:State, idx:Int):Void;

	@:native('lua_pushnil')
	static function pushnil(l:State):Void;

	@:native('lua_pushnumber')
	static function pushnumber(l:State, n:Float):Void;

	@:native('lua_pushinteger')
	static function pushinteger(l:State, n:Int):Void;

	@:native('lua_pushlstring')
	static function pushlstring(l:State, s:String, len:Int):Void;

	@:native('lua_pushstring')
	static function pushstring(l:State, s:String):Void;

	@:native('linc::lua::pushcclosure')
	static function pushcclosure(l:State, fn:cpp.Callable<StatePointer>, n:Int):Void;

	@:noCompletion
	@:native('lua_pushboolean')
	static function _pushboolean(l:State, b:Int):Void;

	static inline function pushboolean(l:State, b:Bool):Void
		_pushboolean(l, b == true ? 1 : 0);

	@:native('lua_pushthread')
	static function pushthread(l:State):Int;

	@:native('lua_gettable')
	static function gettable(l:State, idx:Int):Void;

	@:native('lua_getfield')
	static function getfield(l:State, idx:Int, k:String):Void;

	@:native('lua_rawget')
	static function rawget(l:State, idx:Int):Void;

	@:native('lua_rawgeti')
	static function rawgeti(l:State, idx:Int, n:Int):Void;

	@:native('lua_createtable')
	static function createtable(l:State, narr:Int, nrec:Int):Void;

	@:native('lua_newuserdata')
	static function newuserdata(l:State, size:Int):Void;

	@:native('lua_getmetatable')
	static function getmetatable(l:State, objindex:Int):Int;

	@:native('lua_getfenv')
	static function getfenv(l:State, int:Int):Void;

	@:native('lua_settable')
	static function settable(l:State, idx:Int):Void;

	@:native('lua_setfield')
	static function setfield(l:State, idx:Int, s:String):Void;

	@:native('lua_rawset')
	static function rawset(l:State, idx:Int):Void;

	@:native('lua_rawseti')
	static function rawseti(l:State, idx:Int, n:Int):Void;

	@:native('lua_setmetatable')
	static function setmetatable(l:State, objindex:Int):Int;

	@:native('lua_setfenv')
	static function lua_setfenv(l:State, idx:Int):Int;

	@:native('lua_call')
	static function call(l:State, nargs:Int, nresults:Int):Void;

	@:native('lua_pcall')
	static function pcall(l:State, nargs:Int, nresults:Int, errfunc:Int):Int;

	@:native('lua_yield')
	static function yield(l:State, n:Int):Int;

	@:native('lua_resume')
	static function resume(l:State, narg:Int):Int;

	@:native('lua_status')
	static function status(l:State):Int;

	@:native('lua_gc')
	static function gc(l:State, what:Int, data:Int):Int;

	@:native('lua_error')
	static function error(l:State):Int;

	@:native('lua_next')
	static function next(l:State, idx:Int):Int;

	@:native('lua_concat')
	static function concat(l:State, n:Int):Void;

	@:native('lua_pop')
	static function pop(l:State, n:Int):Void;

	@:native('lua_copy')
	static function copy(l:State, fromidx:Int, toidx:Int):Void;

	@:native('lua_newtable')
	static function newtable(l:State):Void;

	static inline function register(l:State, name:String, f:Dynamic):Void
		if (Type.typeof(f) == Type.ValueType.TFunction && !Lua_helper.has_callback(l, name))
			Lua_helper.add_callback(l, name, f);

	@:native('linc::lua::pushcfunction')
	static function pushcfunction(l:State, f:cpp.Callable<StatePointer->Int>):Void;

	@:native('lua_strlen')
	static function strlen(l:State, idx:Int):Int;

	@:native('lua_istable')
	static function istable(l:State, idx:Int):Int;

	@:native('lua_islightuserdata')
	static function islightuserdata(l:State, idx:Int):Int;

	@:native('lua_isnil')
	static function isnil(l:State, idx:Int):Int;

	@:native('lua_isthread')
	static function isthread(l:State, idx:Int):Int;

	@:native('lua_isnone')
	static function isnone(l:State, idx:Int):Int;

	@:native('lua_isnoneornil')
	static function isnoneornil(l:State, idx:Int):Int;

	@:native('lua_pushliteral')
	static function pushliteral(l:State, s:String):Void;

	@:native('lua_setglobal')
	static function setglobal(l:State, name:String):Void;

	@:native('lua_getglobal')
	static function getglobal(l:State, name:String):Void;

	@:native('linc::lua::tostring')
	static function tostring(l:State, idx:Int):String;

	@:native('lua_setlevel')
	static function setlevel(from:State, to:State):Void;

	@:native('linc::lua::getstack')
	static function getstack(l:State, level:Int, ar:Lua_Debug):Int;

	@:native('linc::lua::getinfo')
	static function getinfo(l:State, what:String, ar:Lua_Debug):Int;

	@:native('lua_getupvalue')
	static function getupvalue(l:State, funcindex:Int, n:Int):String;

	@:native('lua_setupvalue')
	static function setupvalue(l:State, funcindex:Int, n:Int):String;

	@:native('lua_gethookmask')
	static function gethookmask(l:State):Int;

	@:native('lua_gethookcount')
	static function gethookcount(l:State):Int;

	@:native('lua_upvalueid')
	static function upvalueid(l:State, idx:Int, n:Int):Void;

	@:native('lua_upvaluejoin')
	static function upvaluejoin(l:State, idx1:Int, n1:Int, idx2:Int, n2:Int):Void;

	@:native('lua_ref')
	static function ref(l:State, lock:Bool):Int;

	@:native('lua_unref')
	static function unref(l:State, ref:Int):Void;

	@:native('lua_getref')
	static function getref(l:State, ref:Int):Void;

	@:native('linc::lua::version')
	static function version():String;

	@:native('linc::lua::versionJIT')
	static function versionJIT():String;

	static inline function init_callbacks(l:State):Void
		Lua.set_callbacks_function(cpp.Callable.fromStaticFunction(Lua_helper.callback_handler));

	@:native('linc::callbacks::set_callbacks_function')
	static function set_callbacks_function(f:cpp.Callable<State->String->Int>):Void;

	@:native('linc::callbacks::add_callback_function')
	static function add_callback_function(l:State, name:String):Void;

	@:native('linc::callbacks::remove_callback_function')
	static function remove_callback_function(l:State, name:String):Void;
}

class Lua_helper {
	/**
	 * Legacy global name -> function table.
	 *
	 * It used to be the ONE dispatch table, so with several Lua states alive (this
	 * engine runs one state per mod script) the last state that registered a name won:
	 * script A calling `close()` ran script B's closure, and `remove_callback` on one
	 * state silently killed the name for every other state.
	 *
	 * Dispatch is now per state (see `byState`); this map is still kept in sync and is
	 * still consulted as a fallback, because code outside this class (e.g. the engine's
	 * hscript LuaApi) reads/writes it directly.
	 */
	public static var callbacks:Map<String, Dynamic> = new Map();

	/**
	 * 上面那张 legacy 表里，每个名字当前是被哪个 state 写进去的。
	 *
	 * 不记这个就没法在 state 关闭时精确回收：callbacks 是静态的，add_callback 每次都
	 * 往里塞闭包，脚本关了它也不会放手 —— 于是已关闭脚本的闭包（以及它捕获的整个
	 * FunkinLua）被永久钉住。
	 *
	 * English: which state wrote each name into the legacy `callbacks` map, so a
	 * closing state can take back exactly its own entries instead of pinning the
	 * closed script's closures forever.
	 */
	static var callbackOwner:Map<String, Int> = new Map();

	public static var sendErrorsToLua:Bool = true;

	/** Registry key under which each state stores its own dispatch id. */
	static inline var STATE_ID_KEY:String = '__linc_luajit_state_id__';

	/** state id -> (callback name -> Haxe function) */
	static var byState:Map<Int, Map<String, Dynamic>> = new Map();
	static var nextStateId:Int = 1;

	// -----------------------------------------------------------------------------------
	// Shadow-file optimizations (source/llua/Lua.hx overrides the haxelib module).
	// 影子文件优化；正确性论证与收益估算见 temp/script-perf/lua-bridge-notes.md
	// -----------------------------------------------------------------------------------

	/**
	 * 最近用过的 state 的派发表。直接比较 lua_State 指针，命中时省掉每次调用在 Lua
	 * registry 里查 state id 的 4 次 C API 往返（getfield/isnumber/tointeger/pop）以及
	 * byState.get。state 关闭时整个清空（见 forget_state），所以不会出现已关闭 state
	 * 的表串到复用了同一地址的新 state 上。
	 * English: dispatch-table cache keyed by the raw lua_State pointer; cleared on
	 * forget_state so a reused address can never hit a closed state's table.
	 */
	static var cachedState0:State = null;
	static var cachedTable0:Map<String, Dynamic> = null;
	static var cachedState1:State = null;
	static var cachedTable1:Map<String, Dynamic> = null;
	static var cachedState2:State = null;
	static var cachedTable2:Map<String, Dynamic> = null;
	static var cachedState3:State = null;
	static var cachedTable3:Map<String, Dynamic> = null;
	static var cacheNext:Int = 0;

	/**
	 * Map<String, Dynamic>（cpp 上是 haxe.ds.StringMap）的 get 内联版：StringMap.get 是
	 * 一个带 HX_STACKFRAME 的 Haxe 方法，只包了一层 __string_hash_get(this->h, key)。
	 * 回调派发每次都要按 fname 查表，这里直接调同一个 C 函数（h 是生成的 StringMap 类里
	 * 的公开字段，名字来自 std 4.3.7 的 private var h:Dynamic），省掉每调用一次 Haxe
	 * 调用/栈帧。不存在时返回 null，与原 get 一致。
	 * English: inline wrapper around the same __string_hash_get() StringMap.get calls.
	 */
	static inline function mapGet(t:Map<String, Dynamic>, key:String):Dynamic {
		#if cpp
		return untyped __cpp__("::__string_hash_get(({0})->h, {1})", t, key);
		#else
		return t.get(key);
		#end
	}

	/** 参数多于 5 个时才用到的回退路径参数数组池（回调本身只接触数组里的元素）。 */
	static var argPool:Array<Array<Dynamic>> = [];
	static inline var ARG_POOL_MAX:Int = 8;

	/**
	 * `State` 是 `::cpp::Reference<lua_State>`。Haxe 里的 `a == b` / `a == null` 会走
	 * `hx::IsInstanceEq`/`CompareTraits<Reference<T>>`，把指针装箱成 `Dynamic`
	 * （`CreateDynamicPointer` 每次 `new hx::PointerData`）。这里直接比较内层指针：
	 * 语义相同（就是指针相等），但零分配。
	 * English: compare the wrapped lua_State* directly; Haxe's `==` on
	 * cpp::Reference boxes both sides into PointerData.
	 */
	static inline function sameState(a:State, b:State):Bool {
		#if cpp
		return untyped __cpp__("(({0}).ptr == ({1}).ptr)", a, b);
		#else
		return a == b;
		#end
	}

	static inline function isNullState(l:State):Bool {
		#if cpp
		return untyped __cpp__("(({0}).ptr == 0)", l);
		#else
		return l == null;
		#end
	}

	static inline function clearStateCache():Void {
		cachedState0 = null;
		cachedTable0 = null;
		cachedState1 = null;
		cachedTable1 = null;
		cachedState2 = null;
		cachedTable2 = null;
		cachedState3 = null;
		cachedTable3 = null;
		cacheNext = 0;
	}

	/** 缓存命中路径；未命中才回落到原来的 registry 查 id + byState.get。 */
	static inline function lookupTable(l:State):Map<String, Dynamic> {
		if (sameState(l, cachedState0))
			return cachedTable0;
		if (sameState(l, cachedState1))
			return cachedTable1;
		if (sameState(l, cachedState2))
			return cachedTable2;
		if (sameState(l, cachedState3))
			return cachedTable3;
		return lookupTableSlow(l);
	}

	static function lookupTableSlow(l:State):Map<String, Dynamic> {
		var t = byState.get(stateId(l, false));
		if (t != null) {
			var slot = cacheNext;
			switch (slot) {
				case 0:
					cachedState0 = l;
					cachedTable0 = t;
				case 1:
					cachedState1 = l;
					cachedTable1 = t;
				case 2:
					cachedState2 = l;
					cachedTable2 = t;
				default:
					cachedState3 = l;
					cachedTable3 = t;
			}
			cacheNext = (slot + 1) & 3;
		}
		return t;
	}

	/**
	 * 与 Convert.fromLua 的原始分支逐条相同，只是把 nil/bool/number/string 内联进调用点
	 * （省掉每个参数一次 Haxe 函数调用 + HX_STACKFRAME）。table/function/不支持的
	 * 类型（含 enableUnsupportedTraces 的 trace 行为）原样交给 Convert.fromLua。
	 */
	static inline function argFromLua(l:State, v:Int):Dynamic {
		switch (Lua.type(l, v)) {
			case Lua.LUA_TNIL:
				return null;
			case Lua.LUA_TBOOLEAN:
				return Lua.toboolean(l, v);
			case Lua.LUA_TNUMBER:
				return Lua.tonumber(l, v);
			case Lua.LUA_TSTRING:
				return Lua.tostring(l, v);
			default:
				return Convert.fromLua(l, v);
		}
	}

	/**
	 * 与 Convert.toLua 对非 null 返回值的处理相同：原始类型按 hxcpp 的
	 * `Dynamic::__GetType()` 值直接 push，绕过 Type.typeof 这次 Haxe 调用以及（对
	 * String 返回值的）`ValueType.TClass` 枚举分配；其它类型（对象/数组/Map/函数/枚举…）
	 * 原样交给 Convert.toLua。
	 */
	static inline function pushReturn(l:State, ret:Dynamic):Void {
		#if cpp
		var vt:Int = untyped __cpp__("(({0}).mPtr ? ({0}).mPtr->__GetType() : 0)", ret);
		switch (vt) {
			case 0xFF: // vtInt
				Lua.pushinteger(l, cast(ret, Int));
			case 1: // vtFloat
				Lua.pushnumber(l, ret);
			case 2: // vtBool
				Lua.pushboolean(l, ret);
			case 3: // vtString
				Lua.pushstring(l, cast(ret, String));
			default:
				Convert.toLua(l, ret);
		}
		#else
		Convert.toLua(l, ret);
		#end
	}

	/** 参数多于 5 个时的回退：从池里取数组，走原来的 Reflect.callMethod 路径。 */
	static function callWithArgsArray(l:State, cbf:Dynamic, nparams:Int):Dynamic {
		var args:Array<Dynamic> = argPool.length > 0 ? argPool.pop() : [];
		args.resize(nparams);
		var i:Int = 0;
		while (i < nparams) {
			args[i] = argFromLua(l, i + 1);
			i++;
		}
		var ret:Dynamic = Reflect.callMethod(null, cbf, args);
		var j:Int = 0;
		while (j < nparams) {
			args[j] = null;
			j++;
		}
		args.resize(0);
		if (argPool.length < ARG_POOL_MAX)
			argPool.push(args);
		return ret;
	}

	/**
	 * Id of `l`'s dispatch table. Stored *inside* the Lua state (registry), so it is
	 * shared with that state's coroutines and cannot be confused with another state.
	 */
	static function stateId(l:State, create:Bool):Int {
		if (isNullState(l))
			return 0;
		Lua.getfield(l, Lua.LUA_REGISTRYINDEX, STATE_ID_KEY);
		var id:Int = 0;
		if (Lua.isnumber(l, -1))
			id = Lua.tointeger(l, -1);
		Lua.pop(l, 1);
		if (id == 0 && create) {
			id = nextStateId++;
			byState.set(id, new Map<String, Dynamic>());
			Lua.pushinteger(l, id);
			Lua.setfield(l, Lua.LUA_REGISTRYINDEX, STATE_ID_KEY);
		}
		return id;
	}

	static function tableOf(l:State):Map<String, Dynamic> {
		var id = stateId(l, true);
		var t = byState.get(id);
		if (t == null) {
			t = new Map<String, Dynamic>();
			byState.set(id, t);
		}
		return t;
	}

	/** True when `l` itself has a callback registered under `fname`. */
	public static function has_callback(l:State, fname:String):Bool {
		var t = lookupTable(l);
		return t != null && t.exists(fname);
	}

	/**
	 * 丢掉 `l` 的回调表。关 state 之前必须调用它。
	 * English: Drop `l`'s dispatch table. Call this before closing a state.
	 */
	public static function forget_state(l:State):Void {
		var id = stateId(l, false);
		if (id == 0)
			return;

		byState.remove(id);
		// 指针缓存必须整张清掉：回调也可能跑在协程线程上（协程的 lua_State 地址与主
		// state 不同，但共享同一个 registry id），只按 l 的地址清会留下协程地址的旧条目；
		// 而 state 关闭后它的地址会被之后的 Lua state 复用。
		// English: clear the whole pointer cache; callbacks can run on coroutine threads
		// (different lua_State address, same registry id) and a closed state's address
		// can be reused by a later state.
		clearStateCache();

		// 顺手把 legacy 全局表里「值属于本 state」的名字也摘掉。只删登记过 owner 的，
		// 所以不会误伤别的 state 或外部直接写进 callbacks 的条目。
		// English: also drop legacy-global entries owned by this state; unregistered
		// (externally written) entries are left alone.
		var owned:Array<String> = [];
		for (name => owner in callbackOwner)
			if (owner == id)
				owned.push(name);
		for (name in owned) {
			callbackOwner.remove(name);
			callbacks.remove(name);
		}
	}

	public static function add_callback(l:State, fname:String, f:Dynamic):Bool {
		tableOf(l).set(fname, f);
		callbacks.set(fname, f); // legacy view for external readers
		callbackOwner.set(fname, stateId(l, false));
		Lua.add_callback_function(l, fname);
		return true;
	}

	public static function remove_callback(l:State, fname:String):Bool {
		var t = lookupTable(l);
		if (t != null)
			t.remove(fname);
		callbacks.remove(fname);
		callbackOwner.remove(fname);
		Lua.remove_callback_function(l, fname);
		return true;
	}

	public static inline function callback_handler(l:State, fname:String):Int {
		try {
			var t = lookupTable(l);
			var cbf:Dynamic = t != null ? mapGet(t, fname) : null;

			if (cbf == null)
				cbf = mapGet(callbacks, fname); // callbacks registered outside add_callback

			if (cbf == null)
				return 0;

			var ret:Dynamic = null;

			#if cpp
			// Reflect.callMethod(null, cbf, args) treats a String callback value as a method
			// name, needs a receiver object and throws "Invalid object" when o == null. Keep
			// that observable behaviour (and its exact error) on the original path.
			var isStringCallback:Bool = untyped __cpp__("(({0})->__GetType() == 3)", cbf);
			if (isStringCallback) {
				var nparamsStr:Int = Lua.gettop(l);
				var argsStr:Array<Dynamic> = [];
				var k:Int = 0;
				while (k < nparamsStr) {
					argsStr[k] = argFromLua(l, k + 1);
					k++;
				}
				ret = Reflect.callMethod(null, cbf, argsStr);
			} else {
				// 按闭包自己的声明参数个数（__ArgCount()）直接调用 Dynamic：
				// hxcpp 为每个 LocalFunc 闭包按精确参数个数生成了 __run(...) 重载
				// （HX_DYNAMIC_CALLn -> _hx_run(a0, ...)），Dynamic::operator() 对 0..5 个参数
				// 直接走 __run(...)，不建参数数组、不经过 Reflect.callMethod、不做
				// VirtualArray/Array<Dynamic> 转换。必须按 argc 而不是 Lua 实参个数调用：
				// 原生 Reflect.callMethod 路径对「实参少于声明参数」的可选参数闭包，会让
				// __Run 里的 inArgs[i] 越界读返回 null；hxcpp 的 Array 越界读就是 null，
				// 所以这里少传的参数补 null，调用完全等价；而按实参个数调用会落到基类
				// Object::__run(D...)（闭包没覆盖这个参数个数的重载），它内部还是会 new
				// 一个 Array_obj<Dynamic>，等于白优化。
				// Lua 多传的实参在原生路径里仍会被 Convert.fromLua 转换后丢弃；这里同样全部
				// 转换（保留 enableUnsupportedTraces 的 trace / function 参数 luaL_ref 等副作用），
				// 只是调用时只传前 argc 个。
				var nparams:Int = Lua.gettop(l);
				var argc:Int = untyped __cpp__("({0})->__ArgCount()", cbf);
				if (argc >= 0 && argc <= 5 && nparams <= 5) {
					var a0:Dynamic = null;
					var a1:Dynamic = null;
					var a2:Dynamic = null;
					var a3:Dynamic = null;
					var a4:Dynamic = null;
					if (nparams > 0)
						a0 = argFromLua(l, 1);
					if (nparams > 1)
						a1 = argFromLua(l, 2);
					if (nparams > 2)
						a2 = argFromLua(l, 3);
					if (nparams > 3)
						a3 = argFromLua(l, 4);
					if (nparams > 4)
						a4 = argFromLua(l, 5);
					// What Reflect.callMethod(null, func, args) does after converting args and before
					// func->__Run(args): func->__SetThis(null). A no-op for ordinary closures;
					// LocalThisFunc overrides it. (Kept after arg conversion to match its ordering.)
					untyped __cpp__("({0})->__SetThis(null())", cbf);
					switch (argc) {
						case 0:
							ret = cbf();
						case 1:
							ret = cbf(a0);
						case 2:
							ret = cbf(a0, a1);
						case 3:
							ret = cbf(a0, a1, a2);
						case 4:
							ret = cbf(a0, a1, a2, a3);
						default:
							ret = cbf(a0, a1, a2, a3, a4);
					}
				} else {
					// >5 个参数，或参数个数未知（非 LocalFunc 闭包）：走复用数组 + 原来的
					// Reflect.callMethod 路径，行为与原生完全一致。
					ret = callWithArgsArray(l, cbf, nparams);
				}
			}
			#else
			var nparams:Int = Lua.gettop(l);
			var args:Array<Dynamic> = [];
			for (i in 0...nparams)
				args[i] = Convert.fromLua(l, i + 1);
			ret = Reflect.callMethod(null, cbf, args);
			#end

			if (ret != null) {
				pushReturn(l, ret);
				return 1;
			}
		} catch (e:Dynamic) {
			if (sendErrorsToLua) {
				LuaL.error(l, 'CALLBACK ERROR! ${if (e.message != null) e.message else e}');
				return 0;
			}
			trace(e);
			throw(e);
		}
		return 0;
	}
}

typedef Lua_Debug = {
	@:optional var event:Int;
	@:optional var name:String;
	@:optional var namewhat:String;
	@:optional var what:String;
	@:optional var source:String;
	@:optional var currentline:Int;
	@:optional var nups:Int;
	@:optional var linedefined:Int;
	@:optional var lastlinedefined:Int;
	@:optional var short_src:Array<String>;
	@:optional var i_ci:Int;
}
