package backend;

#if sys
import sys.FileSystem;
import sys.io.File;
#end

/**
 * 引擎兼容性的自动检测（设置 → 脚本 → 引擎兼容模式 = Auto）。
 *
 * 设计原则：**宁可说"不知道"，也不猜错**。只有下面这几条证据会被采信，每一条都在
 * 三个 Psych Engine 源码树（0.6.3 / 0.7.3 / 1.0.4）里逐条核对过，并且先剥掉
 * 注释与字符串再匹配 —— 注释里提到某个函数名不算证据。
 *
 *   证据                                   约束
 *   ─────────────────────────────────────────────────────────────
 *   谱面 format 以 psych_v1 开头            = 1.0.4
 *   Lua 调用 1.0.4 才注册的回调             >= 1.0.4
 *   Lua 调用 0.7.3 才注册的回调             >= 0.7.3
 *   模组里存在 .hx / .hscript 脚本           >= 0.7.3
 *   血条 healthBar 用 0.7.3+ 的成员         >= 0.7.3
 *   血条 healthBar 用 0.6.3 的成员          = 0.6.3
 *   Lua 调用 1.0.4 已删除的回调             <= 0.7.3
 *
 * 解析规则：所有证据换算成 [minV, maxV] 约束求交集，取交集里**最低**的版本；
 * 交集为空 = 证据互相矛盾，不猜，报冲突并回落到旧兼容设置。
 *
 * 时机：切模组时算一次模组级结果（applyModPackConfig），进曲时叠加谱面证据
 * （PlayState.create），回放播放时再叠加录制时的版本（优先级最高）。结果只存
 * 内存，按模组文件夹缓存，永不写存档。
 */
class CompatDetect
{
	public static inline var V063:Int = 0;
	public static inline var V073:Int = 1;
	public static inline var V104:Int = 2;

	public static final VERSIONS:Array<String> = [CompatEngine.PE_063, CompatEngine.PE_073, CompatEngine.PE_104];

	/** 只有 1.0.4 注册的 Lua 回调（0.6.3 / 0.7.3 树里都查不到）。 */
	static final API_104:Array<String> = [
		'setCameraScroll', 'getTranslationPhrase', 'loadMultipleFrames',
		'updateScoreText', 'addCameraFollowPoint', 'getFileTranslation'
	];

	/** 0.7.3 与 1.0.4 注册、0.6.3 没有的 Lua 回调。 */
	static final API_073:Array<String> = [
		'startTween', 'setTextAutoSize', 'getColorFromName', 'addAnimationBySymbol',
		'getSoundPitch', 'setTextHeight', 'createInstance', 'unlockAchievement'
	];

	/** 0.6.3 与 0.7.3 注册、1.0.4 已删除的 Lua 回调。 */
	static final API_LE073:Array<String> = [
		'getHits', 'getScore', 'setGlobalFromScript'
	];

	/**
	 * 血条：0.6.3 的 healthBar 是 FlxBar，0.7.3 / 1.0.4 换成了 objects.Bar。
	 * 两个类的公开成员几乎不重合，所以脚本里碰一下就能区分。
	 */
	static final BAR_073:Array<String> = [
		'leftBar', 'rightBar', 'bg', 'bounds', 'barCenter', 'leftToRight',
		'setColors', 'setBounds', 'regenerateClips', 'valueFunction', 'enabled', 'barOffset'
	];

	/** 只在 0.6.3 的 FlxBar 上存在、0.7.3 的 Bar 里已经没有的成员。 */
	static final BAR_063:Array<String> = [
		'numDivisions', 'createFilledBar', 'createColoredFilledBar', 'createColoredEmptyBar',
		'createGradientBar', 'createImageBar', 'setRange', 'setCallbacks',
		'fillDirection', 'parentVariable', 'frontFrames', 'backFrames',
		'killOnEmpty', 'fixedPosition', 'pxPerPercent', 'pct'
	];

	static var _m104:Map<String, Bool> = toSet(API_104);
	static var _m073:Map<String, Bool> = toSet(API_073);
	static var _mLE073:Map<String, Bool> = toSet(API_LE073);
	static var _mBar073:Map<String, Bool> = toSet(BAR_073);
	static var _mBar063:Map<String, Bool> = toSet(BAR_063);

	static function toSet(list:Array<String>):Map<String, Bool>
	{
		var m:Map<String, Bool> = new Map();
		for (item in list) m.set(item, true);
		return m;
	}

	// ── 扫描预算（防止一个巨无霸模组在加载时卡住） ──
	static inline var MAX_FILES:Int = 260;
	static inline var MAX_DEPTH:Int = 3;
	static inline var MAX_FILE_BYTES:Int = 384 * 1024;
	static inline var MAX_TOTAL_BYTES:Int = 6 * 1024 * 1024;

	static final SCRIPT_EXTS:Array<String> = ['.lua', '.hx', '.hscript', '.hsc', '.hxs'];

	/** 纯资源目录：整棵跳过，省掉数千次 stat。 */
	static final SKIP_DIRS:Array<String> = [
		'images', 'sounds', 'music', 'songs', 'fonts', 'videos', 'shaders',
		'characters', 'screenshots', 'licenses', 'achievements', 'save', '.git'
	];

	/** 当前模组的证据集合。 */
	public static var modVerdict(default, null):Verdict = null;
	public static var modFolder(default, null):String = '';

	static var _songConflict:Bool = false;
	static var _scanTruncated:Bool = false;

	public static function getSongConflict():Bool return _songConflict;

	/**
	 * 切换/进入模组时调用：算一次模组级结果并把它送进 CompatEngine 的上下文槽。
	 * folder 为空 = 原版（清掉模组上下文）。
	 */
	public static function enterMod(folder:String):Void
	{
		if (folder == null) folder = '';
		_songConflict = false;
		if (folder.length == 0)
		{
			modFolder = '';
			modVerdict = null;
			CompatEngine.clearContext(CompatEngine.CTX_MOD);
			return;
		}

		var cached:Verdict = _cache.get(folder);
		if (cached == null)
		{
			cached = scanMod(folder);
			if (cached == null)
			{
				// 模组路径还没解析出来（切模组时 Paths.currentModDirectory 可能仍是旧的，
				// 同名模组跨多个根时会被解析到另一个副本）。不缓存、也不认这个结果，
				// 留到进曲时（那时 currentModDirectory 一定是对的）重算。
				modFolder = '';
				modVerdict = null;
				CompatEngine.clearContext(CompatEngine.CTX_MOD);
				return;
			}
			_cache.set(folder, cached);
		}
		modFolder = folder;
		modVerdict = cached;

		if (cached.hasEvidence && !verdictConflict(cached))
			CompatEngine.setContext(VERSIONS[cached.minV], 'mod', CompatEngine.CTX_MOD);
		else
			CompatEngine.clearContext(CompatEngine.CTX_MOD);

		ScriptLog.write('compat', 'mod "' + folder + '" -> ' + describeVerdict(cached));
	}

	/** 当前选中的模组换了（或还没算过）就补算一次；进曲前调用。 */
	public static function ensureMod():Void
	{
		var folder:String = Paths.currentModDirectory;
		if (folder == null) folder = '';
		if (folder != modFolder) enterMod(folder);
	}

	/**
	 * 进曲时调用：模组级证据 + 谱面证据求交集，得到本曲的版本。
	 * chartFormat 传 Song.originalChartFormat(SONG)（文件里原本的 format；psych_v1* 只有 1.0.4 会写）。
	 */
	public static function enterSong(?chartFormat:String):Void
	{
		ensureMod();
		_songConflict = false;

		var lo:Int = V063;
		var hi:Int = V104;
		var hasEvidence:Bool = false;
		var fromScripts:Bool = false;
		var fromChart:Bool = false;
		var modConflict:Bool = false;

		var mod:Verdict = modVerdict;
		if (mod != null && mod.hasEvidence)
		{
			lo = mod.minV;
			hi = mod.maxV;
			hasEvidence = true;
			fromScripts = true;
			modConflict = verdictConflict(mod);
		}

		if (chartFormat != null && StringTools.startsWith(chartFormat, 'psych_v1'))
		{
			// psych_v1 在 0.6.3 / 0.7.3 的源码里完全不存在，只可能是 1.0.4 写的。
			fromChart = true;
			hasEvidence = true;
			if (V104 > lo) lo = V104;
			if (V104 < hi) hi = V104;
		}

		if (!hasEvidence || lo > hi)
		{
			// 没有证据、或者证据互相矛盾：把歌曲级上下文让出来，模组级/旧设置接管。
			_songConflict = (hasEvidence && lo > hi) || modConflict;
			CompatEngine.clearContext(CompatEngine.CTX_SONG);
			ScriptLog.write('compat', 'song -> ' + (_songConflict ? 'conflict, fallback' : 'no evidence'));
			return;
		}

		if (!fromChart)
		{
			// 只有模组级证据: 上下文层已经由 enterMod() 放好了, 不要用歌曲级再盖一次,
			// 否则离开歌曲时 (leaveSong 清歌曲层) 连模组级结果一起丢掉。
			CompatEngine.clearContext(CompatEngine.CTX_SONG);
			ScriptLog.write('compat', 'song -> keep mod verdict ' + VERSIONS[lo]);
			return;
		}

		var source:String = fromScripts ? 'modsong' : 'song';
		CompatEngine.setContext(VERSIONS[lo], source, CompatEngine.CTX_SONG);
		ScriptLog.write('compat', 'song -> ' + VERSIONS[lo] + ' (' + source + ')');
	}

	/** 回放播放：把录制时用的版本压上去（优先级最高，退出回放自动失效）。 */
	public static function applyReplay(version:String):Void
	{
		if (version == null || version.length == 0) return;
		if (!CompatEngine.VALUES.contains(version)) return;
		CompatEngine.setContext(version, 'replay', CompatEngine.CTX_REPLAY);
	}

	/** 离开曲目：清掉歌曲级与回放级上下文，把模组级结果放回去。 */
	public static function leaveSong():Void
	{
		CompatEngine.clearContext(CompatEngine.CTX_REPLAY);
		CompatEngine.clearContext(CompatEngine.CTX_SONG);
		_songConflict = false;
		// 歌曲级/回放级写入时会顶掉模组级那一层 (同一个槽), 离开歌曲要把它恢复,
		// 否则回到菜单后状态行会从"自动识别 0.7.3"退回"未识别"。
		if (modVerdict != null && modVerdict.hasEvidence && !verdictConflict(modVerdict))
			CompatEngine.setContext(VERSIONS[modVerdict.minV], 'mod', CompatEngine.CTX_MOD);
	}

	/** 丢掉缓存（模组脚本改完想重新检测时用）。 */
	public static function invalidate(?folder:String):Void
	{
		if (folder == null) _cache.clear();
		else _cache.remove(folder);
		if (folder == null || folder == modFolder)
		{
			modVerdict = null;
			modFolder = '';
		}
	}

	static function verdictConflict(v:Verdict):Bool
	{
		return v != null && v.hasEvidence && v.minV > v.maxV;
	}

	/** 诊断日志用的一行摘要。 */
	public static function describeVerdict(v:Verdict):String
	{
		if (v == null) return 'none';
		if (!v.hasEvidence) return 'no evidence (' + v.scripts + ' scripts' + (v.truncated ? ', truncated' : '') + ')';
		var range:String = VERSIONS[v.minV] + (v.minV == v.maxV ? '' : '..' + VERSIONS[v.maxV]);
		if (v.minV > v.maxV) range = 'CONFLICT ' + VERSIONS[v.minV] + ' > ' + VERSIONS[v.maxV];
		return range + ' (' + v.scripts + ' scripts' + (v.sawHScript ? ', has .hx' : '') + (v.truncated ? ', truncated' : '') + ')';
	}

	// ======================================================================
	// 设置页的状态行
	// ======================================================================

	/**
	 * 引擎兼容模式那一行下方的实时状态行（设置页与暂停菜单都会看到）。
	 * 与 CompatEngine 的实际解析结果保持一致，绝不另算一套。
	 */
	public static function statusLine():String
	{
		var sel:String = ClientPrefs.data.compatEngine;
		var effective:String = CompatEngine.current();

		if (CompatEngine.songLocked() && CompatEngine.previewResolved() != effective)
			return fill('option.compatEngine.status.locked', 'This song still uses {v}; the change applies from the next song.', effective);

		if (sel != null && sel != CompatEngine.AUTO)
			return fill('option.compatEngine.status.manual', 'In use: {v} (chosen manually)', effective);

		var source:String = CompatEngine.contextSource();
		if (source == 'replay')
			return fill('option.compatEngine.status.replay', 'In use: {v} (the version this replay was recorded with)', effective);

		if (_songConflict)
			return fill('option.compatEngine.status.conflict', 'The evidence contradicts itself, so it fell back to {v}', effective);

		if (source == 'song' || source == 'modsong' || source == 'mod')
		{
			var whyKey:String = 'option.compatEngine.why.' + source;
			var whyDefault:String = (source == 'song') ? 'chart format' : (source == 'modsong' ? 'mod scripts and chart format' : 'mod scripts');
			var why:String = Language.get(whyKey, whyDefault);
			return fill('option.compatEngine.status.auto', 'Detected: {v} ({why})', effective, why);
		}

		return fill('option.compatEngine.status.none', 'Could not identify the version, keeping the old compatibility setting: {v}', effective);
	}

	static function fill(key:String, fallback:String, version:String, ?why:String):String
	{
		var text:String = Language.get(key, fallback);
		text = text.replace('{v}', version);
		if (why != null) text = text.replace('{why}', why);
		return text;
	}

	// ======================================================================
	// 扫描
	// ======================================================================

	static var _cache:Map<String, Verdict> = new Map();

	static var _budgetFiles:Int = 0;
	static var _budgetBytes:Int = 0;
	static var _lo:Int = V063;
	static var _hi:Int = V104;
	static var _seen:Bool = false;
	static var _sawHScript:Bool = false;

	/** 扫一个模组；模组文件夹当前解析不出来时返回 null（不缓存，留给下一次重试）。 */
	static function scanMod(folder:String):Verdict
	{
		_lo = V063;
		_hi = V104;
		_seen = false;
		_sawHScript = false;
		_scanTruncated = false;
		_budgetFiles = MAX_FILES;
		_budgetBytes = MAX_TOTAL_BYTES;

		var files:Array<String> = [];
		#if sys
		var root:String = Paths.mods(folder);
		if (root == null || root.length == 0 || !FileSystem.exists(root)) return null;
		walk(root, 0, files);
		#end

		for (path in files)
		{
			var lower:String = path.toLowerCase();
			var isHx:Bool = lower.endsWith('.hx') || lower.endsWith('.hscript') || lower.endsWith('.hsc') || lower.endsWith('.hxs');
			if (isHx && !_sawHScript)
			{
				// 0.6.3 的 PlayState 只认 .lua，.hx 脚本是 0.7.3 才有的加载路径。
				_sawHScript = true;
				_seen = true;
				if (V073 > _lo) _lo = V073;
			}
			scanFileText(path);
		}

		return {
			minV: _lo,
			maxV: _hi,
			hasEvidence: _seen,
			fromScripts: _seen,
			scripts: files.length,
			sawHScript: _sawHScript,
			truncated: _scanTruncated
		};
	}

	static function scanFileText(path:String):Void
	{
		if (_budgetFiles <= 0 || _budgetBytes <= 0) return;
		_budgetFiles--;
		var text:String = readLimited(path, MAX_FILE_BYTES);
		if (text == null)
		{
			_scanTruncated = true;
			return;
		}
		_budgetBytes -= text.length;
		if (_budgetBytes <= 0) _scanTruncated = true;

		// 注释先剥掉。字符串要不要保留取决于检测项: 函数调用必须把字符串清空,
		// 而血条这类“路径式” API 恰恰写在 setProperty('healthBar.bg.x') 的字符串里。
		checkBarPaths(stripComments(text, false));

		var ids:Map<String, Bool> = extractCalls(stripComments(text));
		if (ids == null) return;

		for (id in ids.keys())
		{
			if (_m104.exists(id))
			{
				_seen = true;
				if (V104 > _lo) _lo = V104;
			}
			else if (_m073.exists(id))
			{
				_seen = true;
				if (V073 > _lo) _lo = V073;
			}
			else if (_mLE073.exists(id))
			{
				_seen = true;
				if (V073 < _hi) _hi = V073;
			}
		}
	}

	static function readLimited(path:String, maxBytes:Int):String
	{
		#if sys
		try
		{
			// 必须按文件实际大小取: sys.io.Input.read(n) 在读到文件尾前就碰到 EOF 时会抛 Eof,
			// 于是"小文件 + 大上限"永远读不到内容 (以前整个模组都会被判成无法读取)。
			var size:Int = maxBytes;
			try size = FileSystem.stat(path).size catch (e:Dynamic) {}
			if (size <= 0) return '';
			if (size > maxBytes) size = maxBytes;

			var input = File.read(path);
			var bytes:haxe.io.Bytes = input.read(size);
			input.close();
			if (bytes == null || bytes.length == 0) return '';
			return bytes.toString();
		}
		catch (e:Dynamic)
		{
			return null;
		}
		#else
		return null;
		#end
	}

	#if sys
	static function walk(dir:String, depth:Int, out:Array<String>):Void
	{
		if (depth > MAX_DEPTH || out.length >= MAX_FILES) return;
		var names:Array<String> = null;
		try
		{
			if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return;
			names = FileSystem.readDirectory(dir);
		}
		catch (e:Dynamic) return;
		if (names == null) return;

		for (name in names)
		{
			var full:String = (dir.endsWith('/') || dir.endsWith('\\')) ? dir + name : dir + '/' + name;
			var isDir:Bool = false;
			try isDir = FileSystem.isDirectory(full) catch (e:Dynamic) {}
			if (isDir)
			{
				var lower:String = name.toLowerCase();
				if (SKIP_DIRS.indexOf(lower) >= 0) continue;
				walk(full, depth + 1, out);
			}
			else if (isScriptFile(name))
			{
				out.push(full);
				if (out.length >= MAX_FILES)
				{
					_scanTruncated = true;
					return;
				}
			}
		}
	}
	#end

	static function isScriptFile(name:String):Bool
	{
		var lower:String = name.toLowerCase();
		for (ext in SCRIPT_EXTS)
			if (lower.endsWith(ext)) return true;
		return false;
	}

	// ======================================================================
	// 文本处理：先剥注释和字符串，再只认"全局函数调用"
	// ======================================================================

	/**
	 * 把 Lua / HScript 的注释与字符串替换成空白（保留换行）。
	 * 支持 Lua 的 -- 行注释、--[[ ]] / --[==[ ]==] 块注释、引号字符串，
	 * 以及 Haxe 的 // 行注释、块注释、引号字符串。
	 */
	public static function stripComments(src:String, ?dropStrings:Bool = true):String
	{
		if (src == null) return '';
		var out:StringBuf = new StringBuf();
		var i:Int = 0;
		var n:Int = src.length;
		while (i < n)
		{
			var c:String = src.charAt(i);
			var c2:String = (i + 1 < n) ? src.charAt(i + 1) : '';

			if (c == '-' && c2 == '-')
			{
				var j:Int = i + 2;
				if (j < n && src.charAt(j) == '[')
				{
					var eq:Int = 0;
					j++;
					while (j < n && src.charAt(j) == '=') { eq++; j++; }
					if (j < n && src.charAt(j) == '[')
					{
						j++;
						var close:String = ']';
						for (k in 0...eq) close += '=';
						close += ']';
						var idx:Int = src.indexOf(close, j);
						if (idx < 0) idx = n;
						appendNewlines(out, src.substring(i, idx));
						i = idx + close.length;
						continue;
					}
				}
				while (i < n && src.charAt(i) != '\n') i++;
				out.add('\n');
				continue;
			}

			if (c == '/' && c2 == '/')
			{
				while (i < n && src.charAt(i) != '\n') i++;
				out.add('\n');
				continue;
			}

			if (c == '/' && c2 == '*')
			{
				var idx:Int = src.indexOf('*/', i + 2);
				if (idx < 0) idx = n;
				appendNewlines(out, src.substring(i, idx));
				i = idx + 2;
				continue;
			}

			if (c == '"' || c == '\'')
			{
				var quote:String = c;
				var s0:Int = i;
				i++;
				while (i < n)
				{
					var d:String = src.charAt(i);
					if (d == '\\') { i += 2; continue; }
					if (d == quote) { i++; break; }
					if (d == '\n') break;
					i++;
				}
				out.add(dropStrings ? ' ' : src.substring(s0, i));
				continue;
			}

			out.add(c);
			i++;
		}
		return out.toString();
	}

	static function appendNewlines(out:StringBuf, segment:String):Void
	{
		if (segment == null || segment.length == 0) return;
		var count:Int = 0;
		for (i in 0...segment.length)
			if (segment.charAt(i) == '\n') count++;
		for (i in 0...count) out.add('\n');
	}

	/** 收集"全局函数调用"（name 后跟左括号），跳过 obj.name( obj:name( 和 function name( 。 */
	public static function extractCalls(src:String):Map<String, Bool>
	{
		var out:Map<String, Bool> = new Map();
		if (src == null) return out;
		var n:Int = src.length;
		var i:Int = 0;
		while (i < n)
		{
			if (!isIdentStart(src.charCodeAt(i)))
			{
				i++;
				continue;
			}
			var start:Int = i;
			while (i < n && isIdentPart(src.charCodeAt(i))) i++;
			var id:String = src.substr(start, i - start);
			if (id.length > 64) continue;

			var k:Int = i;
			while (k < n && isSpace(src.charCodeAt(k))) k++;
			if (k >= n || src.charCodeAt(k) != 40) continue; // not a call

			// 排除定义与方法调用：function name( / obj.name( / obj:name(
			var p:Int = start - 1;
			while (p >= 0 && isSpace(src.charCodeAt(p))) p--;
			if (p >= 0)
			{
				var pc:String = src.charAt(p);
				if (pc == '.' || pc == ':') continue;
			}
			if (prevWord(src, start) == 'function') continue;
			out.set(id, true);
		}
		return out;
	}

	/**
	 * 血条证据: 脚本里出现 `healthBar.<成员>`（路径字符串或 HScript 成员访问）。
	 * 只认这个前缀, 并且要求左边不是标识符字符, 免得 `myhealthBar.x` 也算。
	 */
	static function checkBarPaths(src:String):Void
	{
		if (src == null) return;
		var needle:String = 'healthBar.';
		var idx:Int = src.indexOf(needle);
		while (idx >= 0)
		{
			var start:Int = idx + needle.length;
			var i:Int = start;
			while (i < src.length && isIdentPart(src.charCodeAt(i))) i++;
			var member:String = src.substring(start, i);
			if (member.length > 0 && (idx == 0 || !isIdentPart(src.charCodeAt(idx - 1))))
			{
				if (_mBar073.exists(member))
				{
					_seen = true;
					if (V073 > _lo) _lo = V073;
				}
				else if (_mBar063.exists(member))
				{
					_seen = true;
					if (V063 < _hi) _hi = V063;
				}
			}
			idx = src.indexOf(needle, i);
		}
	}

	static function prevWord(src:String, pos:Int):String
	{
		var p:Int = pos - 1;
		while (p >= 0 && isSpace(src.charCodeAt(p))) p--;
		var end:Int = p + 1;
		while (p >= 0 && isIdentPart(src.charCodeAt(p))) p--;
		var start:Int = p + 1;
		if (end <= start) return '';
		return src.substring(start, end);
	}

	static inline function isIdentStart(c:Int):Bool
		return (c >= 97 && c <= 122) || (c >= 65 && c <= 90) || c == 95;

	static inline function isIdentPart(c:Int):Bool
		return (c >= 97 && c <= 122) || (c >= 65 && c <= 90) || (c >= 48 && c <= 57) || c == 95;

	static inline function isSpace(c:Int):Bool
		return c == 32 || c == 9 || c == 10 || c == 13;
}

/** 一次检测的证据集合：版本区间 + 来源标记。 */
typedef Verdict = {
	/** 交集下界（V063/V073/V104）。 */
	var minV:Int;
	/** 交集上界。 */
	var maxV:Int;
	/** 是否找到任何证据。 */
	var hasEvidence:Bool;
	var fromScripts:Bool;
	/** 扫到的脚本文件数（诊断用）。 */
	var scripts:Int;
	var sawHScript:Bool;
	/** 预算用完，结果可能不完整。 */
	var truncated:Bool;
}
