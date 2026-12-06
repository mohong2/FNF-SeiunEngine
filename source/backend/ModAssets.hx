package backend;

import Paths;

#if sys
import sys.FileSystem;
#end

using StringTools;

/**
 * 模组资源解析 / Mod asset resolution.
 *
 * 全引擎只有一条链，两个方向（见 docs/mod-isolation-scheme.md）：
 *
 *   P1 当前模组 → P2 全局模组（modsList 顺序）→ P3 各 mod root 的根目录
 *
 * - resolve()      顺着走：一个名字只留一个赢家（当前模组优先）。
 * - scriptPlan()   倒着走：本体/全局先跑，当前模组最后跑，可以覆盖前者。
 *
 * 链上的每一层都是 PE 本来就在查的目录，没有新增任何文件夹、字段或语法。
 * 换模组（Paths.currentModDirectory）或全局模组列表变化时调用 invalidate()。
 */
class ModAssets
{
	static var _epoch:Int = 0;
	static var _layers:Array<String> = null;
	/** rel -> 绝对路径（'' 表示查过、确实没有）。 */
	static var _resolved:Map<String, String> = new Map();
	/** rel -> 命中的层下标（0 = 当前模组）。 */
	static var _hitLayer:Map<String, Int> = new Map();
	/** 'shaders/<name>' -> 层目录（'' 表示没有）。 */
	static var _shaderDir:Map<String, String> = new Map();
	/** 已经写进日志的冲突，避免刷屏。 */
	static var _reported:Map<String, Bool> = new Map();

	public static inline function epoch():Int return _epoch;

	/** 链变了：清空全部缓存。 */
	public static function invalidate():Void
	{
		_epoch++;
		_layers = null;
		_resolved = new Map();
		_hitLayer = new Map();
		_shaderDir = new Map();
		_reported = new Map();
	}

	/**
	 * 优先级从高到低的模组层（绝对路径，结尾带 '/'）。
	 * 与 0.6.3 / 0.7.3 / 1.0.4 的 Paths.modFolders 完全一致：
	 * 当前模组 → 全局模组 → 每个 mod root 的根目录。
	 */
	public static function layers():Array<String>
	{
		#if !MODS_ALLOWED
		return [];
		#else
		if (_layers != null) return _layers;

		var out:Array<String> = [];
		var cur:String = Paths.currentModDirectory;
		if (cur != null && cur.length > 0)
			out.push(Paths.mods(cur + '/'));

		for (mod in Paths.getGlobalMods())
		{
			if (mod == null || mod.length == 0 || mod == cur) continue;
			out.push(Paths.mods(mod + '/'));
		}

		// 根目录层：当前模组所在 root 先查，其余按 root 顺序。
		var rootCount:Int = ModRoots.rootCount();
		var preferred:Int = -1;
		if (cur != null && cur.length > 0)
			preferred = ModRoots.rootForFolder(cur);
		for (k in 0...rootCount)
		{
			var i:Int = (preferred > 0) ? (k == 0 ? preferred : (k <= preferred ? k - 1 : k)) : k;
			out.push(ModRoots.rootPath(i));
		}

		_layers = out;
		return out;
		#end
	}

	/** 相对路径在链上的第一个命中（绝对路径）；没有则 null。 */
	public static function resolve(rel:String):String
	{
		#if !MODS_ALLOWED
		return null;
		#else
		if (rel == null || rel.length == 0) return null;
		var cached:String = _resolved.get(rel);
		if (cached != null) return cached.length == 0 ? null : cached;

		var ls:Array<String> = layers();
		var found:String = null;
		for (i in 0...ls.length)
		{
			var p:String = ls[i] + rel;
			if (FileSystem.exists(p))
			{
				found = p;
				_hitLayer.set(rel, i);
				break;
			}
		}
		_resolved.set(rel, found == null ? '' : found);
		return found;
		#end
	}

	/** 命中层下标（0 = 当前模组）；没找到返回 -1。 */
	public static function layerOf(rel:String):Int
	{
		resolve(rel);
		return _hitLayer.exists(rel) ? _hitLayer.get(rel) : -1;
	}

	/** 同一个相对路径在链上的全部命中，按优先级。只在诊断用，会多几次 exists。 */
	public static function resolveAll(rel:String):Array<{path:String, layer:Int}>
	{
		var out:Array<{path:String, layer:Int}> = [];
		#if MODS_ALLOWED
		if (rel == null || rel.length == 0) return out;
		var ls:Array<String> = layers();
		for (i in 0...ls.length)
		{
			var p:String = ls[i] + rel;
			if (FileSystem.exists(p)) out.push({path: p, layer: i});
		}
		#end
		return out;
	}

	/** 存在该子目录的模组层，按优先级（不含 assets）。 */
	public static function dirs(relDir:String):Array<String>
	{
		var out:Array<String> = [];
		#if MODS_ALLOWED
		if (relDir == null || relDir.length == 0) return out;
		for (l in layers())
		{
			var d:String = l + relDir;
			if (FileSystem.exists(d) && !out.contains(d)) out.push(d);
		}
		#end
		return out;
	}

	/**
	 * 着色器所在层：同一层里 <name>.frag / <name>.vert 至少有一个。
	 * frag 和 vert 必须来自同一层，否则 uniform 契约会串。
	 */
	public static function shaderLayer(name:String):String
	{
		#if !MODS_ALLOWED
		return null;
		#else
		if (name == null || name.length == 0) return null;
		var key:String = 'shaders/' + name;
		var cached:String = _shaderDir.get(key);
		if (cached != null) return cached.length == 0 ? null : cached;

		var ls:Array<String> = layers();
		var hits:Array<String> = [];
		var found:String = null;
		for (i in 0...ls.length)
		{
			var dir:String = ls[i] + 'shaders/';
			if (FileSystem.exists(dir + name + '.frag') || FileSystem.exists(dir + name + '.vert'))
			{
				hits.push(dir);
				if (found == null)
				{
					found = dir;
					_hitLayer.set(key, i);
				}
			}
		}
		_shaderDir.set(key, found == null ? '' : found);
		if (found != null && hits.length > 1)
			reportShadow(key, found, hits);
		return found;
		#end
	}

	/** 着色器冲突诊断：同名的另一份来自哪个模组。 */
	static function reportShadow(rel:String, winner:String, hits:Array<String>):Void
	{
		#if sys
		var key:String = rel + '|' + winner;
		if (_reported.exists(key)) return;
		_reported.set(key, true);
		var others:Array<String> = [];
		for (h in hits) if (h != winner) others.push(h);
		ScriptLog.write('shadow', rel + ' -> ' + winner + '   (also: ' + others.join(' | ') + ')');
		#end
	}

	/**
	 * 脚本执行计划 / Script execution plan.
	 *
	 * 同名文件只保留链上优先级最高的那一份（当前模组赢），
	 * 然后按"低优先级先跑、当前模组最后跑"排序，这样模组可以覆盖全局注入。
	 *
	 * @param relDir    相对模组根的目录，如 'data/ul-v3/'、'scripts/'、'hscripts/'
	 * @param assetDirs 额外的最低优先级目录（assets/preload/... 之类）
	 */
	public static function scriptPlan(relDir:String, ?assetDirs:Array<String>):Array<{name:String, path:String}>
	{
		var out:Array<{name:String, path:String}> = [];
		#if sys
		if (relDir == null) relDir = '';
		if (!relDir.endsWith('/')) relDir += '/';

		// 目录按优先级：当前模组 → 全局模组 → 根目录 → assets（最低）。
		var folders:Array<String> = dirs(relDir);
		if (assetDirs != null)
		{
			for (d in assetDirs)
			{
				if (d == null || d.length == 0) continue;
				if (!d.endsWith('/')) d += '/';
				if (FileSystem.exists(d) && !folders.contains(d)) folders.push(d);
			}
		}
		if (folders.length == 0) return out;

		var winners:Map<String, String> = new Map();
		var clashes:Array<String> = [];
		for (d in folders)
		{
			for (f in readDir(d))
			{
				if (!winners.exists(f)) winners.set(f, d + f);
				else if (winners.get(f) != d + f && clashes.length < 8 && isScriptName(f))
					clashes.push(f + ' <- ' + winners.get(f) + ' (ignored ' + d + ')');
			}
		}
		if (clashes.length > 0)
			ScriptLog.write('shadow', relDir + ' ' + clashes.join(' | '));

		// 执行顺序：优先级低的先跑（倒序遍历），只跑赢家。
		var i:Int = folders.length - 1;
		while (i >= 0)
		{
			var d:String = folders[i];
			var files:Array<String> = readDir(d);
			files.sort(function(a:String, b:String) return a < b ? -1 : (a > b ? 1 : 0));
			for (f in files)
			{
				if (winners.get(f) != d + f) continue;
				out.push({name: f, path: d + f});
			}
			i--;
		}
		#end
		return out;
	}

	/** 只给冲突日志用：目录/readme 之类不算脚本。 */
	static function isScriptName(f:String):Bool
	{
		var l:String = f.toLowerCase();
		return l.endsWith('.lua') || l.endsWith('.hx') || l.endsWith('.hscript') || l.endsWith('.hsc') || l.endsWith('.hxs');
	}

	static function readDir(dir:String):Array<String>
	{
		#if sys
		try
		{
			if (FileSystem.exists(dir) && FileSystem.isDirectory(dir))
				return FileSystem.readDirectory(dir);
		}
		catch (e:Dynamic) {}
		#end
		return [];
	}

	/** 诊断用：把一条 rel 的完整候选链打印出来。 */
	public static function explain(rel:String):String
	{
		var sb:String = '';
		var ls:Array<String> = layers();
		for (i in 0...ls.length)
		{
			#if sys
			var has:Bool = FileSystem.exists(ls[i] + rel);
			#else
			var has:Bool = false;
			#end
			sb += (has ? '[x] ' : '[ ] ') + 'P' + (i + 1) + ' ' + ls[i] + rel + '\n';
		}
		return sb;
	}
}
