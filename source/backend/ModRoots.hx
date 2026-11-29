package backend;

import flixel.util.FlxSave;
import mohong.TraceManager;

#if sys
import sys.FileSystem;
#end

using StringTools;

#if MODS_ALLOWED
/**
 * Extra mod roots ("模组文件夹").
 *
 * The engine always loads the game's own `mods/` folder (root 0). The player may add
 * additional absolute folders that also contain mod folders, for example another install's
 * `I:\mohongengine\mods` (or the install directory itself — a trailing `/mods` is
 * detected and used). Every root is merged into one flat mod list, so Freeplay / Story /
 * Mod Select / scripts see all mods as if they lived in the local folder.
 *
 * The list lives in its own FlxSave (`mod_roots`), separate from ClientPrefs, so deleting
 * or resetting the settings save never loses the player's folder choice. FlxSave stores
 * per Windows user (%APPDATA%/ninjamuffin99), which is why copies of the engine on the same
 * machine share the same list.
 *
 * A mod's identity is its folder name, the same as 0.7.3. When two roots contain a folder
 * with the same name they stay two *independent* mods: the first copy keeps the plain name
 * (`Foo`) and later copies get a root suffix (`Foo [2]`, `Foo [3]`, ...). Everything else in
 * the engine (Mod Select, modsList.txt, WeekData, scripts) only sees those keys, and
 * `Paths.mods()` resolves them back to `<root>/<real folder>/...`, so a script always reads
 * the files of the copy it belongs to instead of silently sharing another root's mod.
 *
 * A root's own root-level assets (weeks/, images/, data/ ... directly inside the root, not
 * inside a mod folder) use the marker `__SEIUN_ROOT__:<index>` as their "mod folder" so
 * that `Paths.currentModDirectory` can point at them.
 */
class ModRoots
{
	public static inline var MARKER_PREFIX:String = '__SEIUN_ROOT__:';
	static inline var SAVE_NAME:String = 'mod_roots';
	static inline var SAVE_COMPANY:String = 'ninjamuffin99';

	/** Absolute roots, forward slashes, trailing '/'. Index 0 is always the local mods/ folder. */
	static var roots:Array<String> = [];
	static var loaded:Bool = false;
	static var save:FlxSave = null;

	/** Mod key (`Foo`, `Foo [2]`, ...) -> root index. */
	static var folderRoot:Map<String, Int> = new Map();
	/** Mod key -> the folder name on disk (the key minus its root suffix). */
	static var folderReal:Map<String, String> = new Map();
	static var foldersPerRoot:Array<Array<String>> = [];
	static var foldersDirty:Bool = true;
	static var lastScan:Float = -1000;

	public static function ensureLoaded():Void
	{
		if (loaded) return;
		refreshLocal();

		#if sys
		try
		{
			var s:FlxSave = new FlxSave();
			if (!s.bind(SAVE_NAME, SAVE_COMPANY))
			{
				return;
			}
			save = s;
			var stored:Dynamic = s.data.extraRoots;
			if (stored != null && Std.isOfType(stored, Array))
			{
				for (p in cast(stored, Array<Dynamic>))
				{
					var norm:String = normalizeRoot(Std.string(p));
					if (norm != null && !hasRoot(norm))
						roots.push(norm);
				}
			}
			loaded = true;
		}
		catch (e:Dynamic)
		{
			TraceManager.warn('trace.modRoots.loadFailed', 'Could not load the mod folder list: {}', [Std.string(e)]);
			save = null;
		}

		// Dev/test hook: load extra roots without touching the player's saved list.
		// SEIUN_MOD_ROOTS="D:\a\mods;E:\b\mods" (never set in a normal run).
		try
		{
			var envRoots:String = Sys.getEnv('SEIUN_MOD_ROOTS');
			if (envRoots != null && envRoots.length > 0)
			{
				for (p in envRoots.split(';'))
				{
					var norm:String = normalizeRoot(p);
					if (norm != null && !hasRoot(norm)) roots.push(norm);
				}
			}
		}
		catch (e:Dynamic) {}
		#else
		loaded = true;
		#end

		foldersDirty = true;
	}

	/** Number of roots, including the local mods/ folder. */
	public static function rootCount():Int
	{
		ensureLoaded();
		return roots.length;
	}

	/** Absolute path of root `i` (trailing '/'). Root 0 is the game's own mods/ folder. */
	public static function rootPath(index:Int):String
	{
		ensureLoaded();
		if (index < 0 || index >= roots.length) return roots.length > 0 ? roots[0] : localRoot();
		return roots[index];
	}

	public static function localRoot():String
	{
		#if sys
		return normalizeSlashes(Sys.getCwd()) + 'mods/';
		#else
		return 'mods/';
		#end
	}

	/** All roots as absolute paths (root 0 first). */
	public static function allRoots():Array<String>
	{
		ensureLoaded();
		return roots.copy();
	}

	/** Paths of the user-added roots only (no local folder). */
	public static function extraRoots():Array<String>
	{
		ensureLoaded();
		var out:Array<String> = [];
		for (i in 1...roots.length) out.push(roots[i]);
		return out;
	}

	public static function isMarker(folder:String):Bool
	{
		return folder != null && folder.startsWith(MARKER_PREFIX);
	}

	public static function markerFor(index:Int):String
	{
		return MARKER_PREFIX + index;
	}

	public static function markerIndex(marker:String):Int
	{
		if (!isMarker(marker)) return -1;
		var rest:String = marker.substr(MARKER_PREFIX.length);
		var slash:Int = rest.indexOf('/');
		if (slash >= 0) rest = rest.substr(0, slash);
		return Std.parseInt(rest);
	}

	/**
	 * Resolves a key the way `Paths.mods()` used to: either an absolute-ish relative key
	 * into the local mods folder, a marker-prefixed key for a root's own assets, or a
	 * `<modFolder>/...` key whose mod folder was found in any root.
	 */
	public static function expandKey(key:String):String
	{
		ensureLoaded();
		if (key == null) key = '';

		if (key.startsWith(MARKER_PREFIX))
		{
			var rest:String = key.substr(MARKER_PREFIX.length);
			var slash:Int = rest.indexOf('/');
			var idx:Null<Int> = Std.parseInt(slash >= 0 ? rest.substr(0, slash) : rest);
			if (idx == null || idx < 0 || idx >= roots.length) return roots.length > 0 ? roots[0] : localRoot();
			var tail:String = slash >= 0 ? rest.substr(slash) : '';
			return roots[idx] + tail;
		}

		if (key.length == 0) return roots.length > 0 ? roots[0] : localRoot();

		scanFolders();
		var slash:Int = key.indexOf('/');
		var folder:String = slash >= 0 ? key.substr(0, slash) : key;
		var rootIndex:Int = folderRoot.exists(folder) ? folderRoot.get(folder) : -1;

		// A script inside a mod that is itself a duplicate (Foo [2]) may still ask for
		// "Foo/..." by its on-disk name. Resolve that to the script's own root instead of
		// the first root that happens to have a Foo, so the two copies never mix files.
		var current:String = Paths.currentModDirectory;
		if (current != null && current.length > 0 && !isMarker(current))
		{
			var currentRoot:Int = folderRoot.exists(current) ? folderRoot.get(current) : -1;
			if (currentRoot >= 0 && folder == realFolder(current)) rootIndex = currentRoot;
		}

		if (rootIndex < 0) return roots[0] + key; // not a known mod folder: local root, unchanged
		var tail:String = slash >= 0 ? key.substr(slash) : '';
		return roots[rootIndex] + realFolder(folder) + tail;
	}

	/** Folder name as it exists on disk; strips the [rootN] suffix duplicate roots get. */
	public static function realFolder(key:String):String
	{
		if (key == null || key.length == 0) return '';
		if (folderReal.exists(key)) return folderReal.get(key);
		return key;
	}

	/**
	 * Mod key that owns the folder an absolute path points into ('' for vanilla/unknown).
	 * Needed because on disk a mod is just its folder name, while two roots may both have
	 * Foo; the path alone does not say which key it belongs to.
	 */
	public static function keyForPath(path:String):String
	{
		var info = splitPath(path);
		if (info == null) return '';
		var rel:String = info.rel;
		while (rel.endsWith('/')) rel = rel.substr(0, rel.length - 1);
		if (rel.length == 0) return info.root == 0 ? '' : markerFor(info.root);

		var folder:String = rel.split('/')[0];
		scanFolders();
		for (key in folderRoot.keys())
		{
			if (folderRoot.get(key) == info.root && realFolder(key) == folder)
				return key;
		}
		return folder;
	}

	/** Root index that owns `folder`, or -1 when the name is unknown (treated as local). */
	public static function rootForFolder(folder:String):Int
	{
		if (folder == null || folder.length == 0) return 0;
		if (isMarker(folder)) return markerIndex(folder);
		ensureLoaded();
		scanFolders();
		return folderRoot.exists(folder) ? folderRoot.get(folder) : -1;
	}

	/** Absolute path of a mod folder (trailing '/'). */
	public static function pathForFolder(folder:String):String
	{
		if (folder == null || folder.length == 0) return rootPath(0);
		if (isMarker(folder))
		{
			var idx:Int = markerIndex(folder);
			return rootPath(idx);
		}
		var idx:Int = rootForFolder(folder);
		if (idx < 0) idx = 0;
		return rootPath(idx) + realFolder(folder) + '/';
	}

	/** Rebuilds the folder -> root map. Cheap: one readDirectory per root. */
	public static function scanFolders(?force:Bool = false):Void
	{
		if (!foldersDirty && !force) return;

		// getFolders() is called from a lot of places (menus, online handlers). Forcing a
		// full re-list on every call is what makes a mod installed at runtime show up
		// instantly, but re-reading every root dozens of times per frame would be worse
		// than the mod list it replaces: allow one forced rescan per 200 ms.
		var now:Float = haxe.Timer.stamp();
		if (force && !foldersDirty && now - lastScan < 0.2) return;
		lastScan = now;

		folderRoot = new Map();
		folderReal = new Map();
		foldersPerRoot = [];
		// Per-name duplicate counter, so keys stay stable when a root is removed
		// (index-based suffixes would renumber every later duplicate).
		var dupIndex:Map<String, Int> = new Map();

		#if sys
		for (i in 0...roots.length)
		{
			var list:Array<String> = [];
			var dir:String = roots[i];
			if (FileSystem.exists(dir) && FileSystem.isDirectory(dir))
			{
				try
				{
					for (name in FileSystem.readDirectory(dir))
					{
						var full:String = dir + name;
						if (!FileSystem.isDirectory(full)) continue;
						if (Paths.ignoreModFolders.contains(name)) continue;

						// Same folder name in another root: keep both, but give the later
						// copy a key of its own so enabling/loading one never touches the
						// other (and so its scripts resolve into its own folder).
						var key:String = name;
						if (folderRoot.exists(key))
						{
							var n:Int = dupIndex.exists(name) ? dupIndex.get(name) + 1 : 2;
							key = name + ' [' + n + ']';
							while (folderRoot.exists(key))
							{
								n++;
								key = name + ' [' + n + ']';
							}
							dupIndex.set(name, n);
						}

						list.push(key);
						folderRoot.set(key, i);
						folderReal.set(key, name);
					}
				}
				catch (e:Dynamic)
				{
					TraceManager.warn('trace.modRoots.scanFailed', 'Could not list mod folder {}: {}', [dir, Std.string(e)]);
				}
			}
			foldersPerRoot.push(list);
		}
		#end

		foldersDirty = false;
	}

	/** Every mod key of every root. Keys are unique; duplicates get a " [n]" suffix. */
	public static function getFolders():Array<String>
	{
		ensureLoaded();
		// Always re-list: mods can be installed while the game is running (ModInstaller,
		// the mods menu's auto-refresh) and the list must see the new folder immediately.
		scanFolders(true);
		var out:Array<String> = [];
		var seen:Map<String, Bool> = new Map();
		for (list in foldersPerRoot)
		{
			for (name in list)
			{
				if (seen.exists(name)) continue;
				seen.set(name, true);
				out.push(name);
			}
		}
		return out;
	}

	/**
	 * Adds a mod root. Returns null on success, or a short error code:
	 * "invalid" (not an existing directory), "duplicate" (already in the list).
	 */
	public static function addRoot(rawPath:String):String
	{
		ensureLoaded();
		var norm:String = normalizeRoot(rawPath);
		if (norm == null) return 'invalid';
		if (hasRoot(norm)) return 'duplicate';

		roots.push(norm);
		foldersDirty = true;
		scanFolders(true);
		persist();
		TraceManager.info('trace.modRoots.added', 'Mod folder added: {}', [norm]);
		return null;
	}

	/** Removes a user-added root by its root index (1..rootCount()-1). */
	public static function removeRoot(index:Int):Bool
	{
		ensureLoaded();
		if (index <= 0 || index >= roots.length) return false;
		roots.splice(index, 1);
		foldersDirty = true;
		scanFolders(true);
		persist();
		return true;
	}

	/** Removes every user-added root (the local mods/ folder stays). */
	public static function clearExtraRoots():Void
	{
		ensureLoaded();
		while (roots.length > 1) roots.pop();
		foldersDirty = true;
		scanFolders(true);
		persist();
	}

	public static function hasRoot(normPath:String):Bool
	{
		for (r in roots)
			if (samePath(r, normPath)) return true;
		return false;
	}

	/** User-facing label for a root index: the last one or two path segments. */
	public static function rootLabel(index:Int):String
	{
		var p:String = rootPath(index);
		while (p.endsWith('/')) p = p.substr(0, p.length - 1);
		var parts:Array<String> = p.split('/');
		if (parts.length < 2) return p;
		var a:String = parts[parts.length - 2];
		var b:String = parts[parts.length - 1];
		if (a.length == 0) return b;
		return a + '/' + b;
	}

	/** Display name for a mod folder key (plain folder, marker, or empty = vanilla). */
	public static function displayName(folder:String):String
	{
		if (folder == null || folder.length == 0) return Language.get('WeekData.vanilla', 'Vanilla');
		if (folder == '__ALL__') return Language.get('WeekData.allMods', 'All Mods');
		if (isMarker(folder))
		{
			var idx:Int = markerIndex(folder);
			return Language.get('ModRoots.rootAssets', '根目录资源 / Root assets: ') + rootLabel(idx);
		}
		// A duplicated folder from another root (Foo [2]): show the real name plus where
		// it came from, so two entries never look like the same mod.
		var idx:Int = rootForFolder(folder);
		var real:String = realFolder(folder);
		if (idx > 0 && real != folder)
			return real + '  (' + rootLabel(idx) + ')';
		return folder;
	}

	/** Flushes the root list into its own save. Safe to call often. */
	public static function persist():Void
	{
		if (save == null) return;
		#if sys
		try
		{
			var extra:Array<String> = [];
			for (i in 1...roots.length)
			{
				var p:String = roots[i];
				while (p.endsWith('/')) p = p.substr(0, p.length - 1);
				extra.push(p);
			}
			save.data.extraRoots = extra;
			save.data.version = 1;
			save.flush();
		}
		catch (e:Dynamic)
		{
			TraceManager.warn('trace.modRoots.saveFailed', 'Could not save the mod folder list: {}', [Std.string(e)]);
		}
		#end
	}

	/**
	 * Normalizes a player-supplied path into an absolute mods-root path with a trailing '/'.
	 * Accepts a game directory (containing mods/) or a mods directory itself.
	 * Returns null if the path is not an existing directory.
	 */
	public static function normalizeRoot(raw:String):String
	{
		#if sys
		if (raw == null) return null;
		var p:String = raw.trim();
		if (p.length == 0) return null;

		// Explorer's "Copy as path" wraps the path in quotes.
		if (p.startsWith('"') && p.endsWith('"') && p.length > 1) p = p.substr(1, p.length - 2);
		p = normalizeSlashes(p);
		if (!isAbsolute(p)) p = normalizeSlashes(Sys.getCwd()) + p;
		while (p.endsWith('/')) p = p.substr(0, p.length - 1);
		if (p.length == 0) return null;

		if (!FileSystem.exists(p) || !FileSystem.isDirectory(p)) return null;

		// A game install directory: use its mods/ subfolder.
		var base:String = p;
		var lastSlash:Int = base.lastIndexOf('/');
		var baseName:String = lastSlash >= 0 ? base.substr(lastSlash + 1) : base;
		if (baseName.toLowerCase() != 'mods')
		{
			var maybe:String = p + '/mods';
			if (FileSystem.exists(maybe) && FileSystem.isDirectory(maybe)) p = maybe;
		}
		return p + '/';
		#else
		return null;
		#end
	}

	/** True when `path` is any root folder (used by script-folder detection). */
	public static function isRootPath(path:String):Bool
	{
		ensureLoaded();
		if (path == null) return false;
		var norm:String = normalizeSlashes(path);
		if (!norm.endsWith('/')) norm += '/';
		for (r in roots)
			if (samePath(r, norm)) return true;
		return false;
	}

	/** Splits an absolute path into {root, rel}; returns null when it is outside every root. */
	public static function splitPath(path:String):{root:Int, rel:String}
	{
		ensureLoaded();
		var norm:String = normalizeSlashes(path);
		for (i in 0...roots.length)
		{
			var r:String = normalizeSlashes(roots[i]);
			if (samePath(norm, r)) return {root: i, rel: ''};
			if (norm.startsWith(r)) return {root: i, rel: norm.substr(r.length)};
		}
		return null;
	}

	/** Call after the process working directory moved (Android storage type switch). */
	public static function onCwdChanged():Void
	{
		refreshLocal();
		foldersDirty = true;
	}

	/** Mod folders that live in root `index` (used when a root is removed). */
	public static function foldersOfRoot(index:Int):Array<String>
	{
		scanFolders();
		if (index < 0 || index >= foldersPerRoot.length) return [];
		return foldersPerRoot[index].copy();
	}

	static function refreshLocal():Void
	{
		var local:String = localRoot();
		if (roots.length == 0)
		{
			roots.push(local);
			foldersDirty = true;
			return;
		}
		if (!samePath(roots[0], local))
		{
			roots[0] = local;
			foldersDirty = true;
		}
	}

	static function normalizeSlashes(p:String):String
	{
		if (p == null) return '';
		p = p.split('\\').join('/');
		while (p.indexOf('//') >= 0) p = p.split('//').join('/');
		return p;
	}

	static function samePath(a:String, b:String):Bool
	{
		return normalizeSlashes(a).toLowerCase() == normalizeSlashes(b).toLowerCase();
	}

	static function isAbsolute(p:String):Bool
	{
		if (p == null || p.length == 0) return false;
		if (p.charAt(0) == '/') return true;
		if (p.length > 2 && p.charAt(1) == ':' && p.charAt(2) == '/') return true;
		return false;
	}
}
#end
