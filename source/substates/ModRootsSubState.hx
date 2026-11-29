package substates;

import backend.MusicBeatSubstate;
import backend.ModRoots;
import flixel.util.FlxSpriteUtil;
import mohong.TraceManager;

#if sys
import sys.FileSystem;
#end

#if desktop
import lime.ui.FileDialog;
import lime.ui.FileDialogType;
#end

#if MODS_ALLOWED
/**
 * Mod folder manager (模组文件夹).
 *
 * Lists the engine's own mods/ folder plus every extra root the player added, and lets the
 * player add a folder through the OS folder picker (desktop) or a built-in directory browser
 * (Android, where the system picker cannot hand back a writable path), and remove an extra
 * one. The list is stored by backend.ModRoots in its own FlxSave, so it survives settings
 * resets and is shared by every copy of the engine on this machine.
 *
 * The screen is fully clickable/tappable (every row and button is a hitbox) in addition to
 * the keyboard shortcuts, because this feature has to work on phones as well.
 *
 * Android: reading another app folder needs storage access. Without it the manager refuses
 * to add anything and offers a GRANT button, because the feature cannot work without the
 * permission.
 *
 * `dirty` is read by ModsMenuState.closeSubState() to reload the mod list when something
 * changed.
 */
class ModRootsSubState extends MusicBeatSubstate
{
	/** Set when a root was added/removed, so the caller can rebuild its mod list. */
	public static var dirty:Bool = false;

	static inline var ROW_VISIBLE:Int = 6;
	static inline var ROW_HEIGHT:Float = 62;
	static inline var LIST_TOP:Float = 116;
	static inline var BROWSE_TOP:Float = 172;
	static inline var BROWSE_VISIBLE:Int = 5;
	static inline var BROWSE_HEIGHT:Float = 54;

	static inline var MODE_LIST:Int = 0;
	static inline var MODE_BROWSE:Int = 1;

	var bg:FlxSprite;
	var title:FlxText;
	var hint:FlxText;
	var status:FlxText;

	var mode:Int = MODE_LIST;
	var selected:Int = 0;
	var scrollTop:Int = 0;
	var waiting:Bool = false;

	// Rows (reused by both modes)
	var rowBg:FlxSprite;
	var rowTitle:Array<FlxText> = [];
	var rowSub:Array<FlxText> = [];
	var rowHit:Array<FlxSprite> = [];
	var rowRemove:Array<RootButton> = [];

	var buttons:Array<RootButton> = [];
	var btnAdd:RootButton;
	var btnBrowse:RootButton;
	var btnClose:RootButton;
	var btnUp:RootButton;
	var btnUse:RootButton;
	var btnCancel:RootButton;

	// Directory browser state
	var browsePath:String = '';
	var browseNames:Array<String> = [];
	var browseDirs:Array<String> = [];
	var browseSelected:Int = 0;
	var browseScroll:Int = 0;
	var browsePathTxt:FlxText;

	/** Android: true while the storage permission is missing (feature blocked). */
	var blocked:Bool = false;
	var permTimer:Float = 0;

	/** Dev probe only: start in the directory browser (SEIUN_UI_PROBE=roots_browse). */
	public var startInBrowse:Bool = false;

	#if desktop
	var dialog:FileDialog = null;
	#end

	override function create()
	{
		super.create();

		bg = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.BLACK);
		bg.alpha = 0;
		bg.scrollFactor.set();
		add(bg);
		FlxTween.tween(bg, {alpha: 0.86}, 0.18);

		title = new FlxText(0, 22, FlxG.width, Language.get('ModRoots.title', '模组文件夹 / MOD FOLDERS'), 32);
		title.setFormat(Paths.languageFont(), 32, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		title.borderSize = 2;
		title.scrollFactor.set();
		add(title);

		status = new FlxText(0, 72, FlxG.width - 80, '', 17);
		status.setFormat(Paths.languageFont(), 17, 0xFFFFCC00, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		status.borderSize = 1;
		status.scrollFactor.set();
		add(status);

		browsePathTxt = new FlxText(60, 108, FlxG.width - 120, '', 18);
		browsePathTxt.setFormat(Paths.languageFont(), 18, 0xFFB9D7FF, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		browsePathTxt.borderSize = 1;
		browsePathTxt.scrollFactor.set();
		browsePathTxt.visible = false;
		add(browsePathTxt);

		// One highlight bar, moved to whichever row is selected.
		rowBg = new FlxSprite(46, LIST_TOP).makeGraphic(Std.int(FlxG.width - 92), Std.int(ROW_HEIGHT - 6), FlxColor.TRANSPARENT);
		FlxSpriteUtil.drawRoundRect(rowBg, 0, 0, FlxG.width - 92, ROW_HEIGHT - 6, 10, 10, 0xFF8F7BFF);
		rowBg.alpha = 0.35;
		rowBg.scrollFactor.set();
		add(rowBg);

		var rowTop:Float = LIST_TOP;
		for (i in 0...ROW_VISIBLE)
		{
			var y:Float = rowTop + i * ROW_HEIGHT;
			var hit:FlxSprite = new FlxSprite(46, y).makeGraphic(Std.int(FlxG.width - 92), Std.int(ROW_HEIGHT - 6), FlxColor.WHITE);
			hit.alpha = 0.001;
			hit.scrollFactor.set();
			add(hit);
			rowHit.push(hit);

			var t:FlxText = new FlxText(66, y + 4, FlxG.width - 240, '', 20);
			t.setFormat(Paths.languageFont(), 20, FlxColor.WHITE, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
			t.borderSize = 1;
			t.scrollFactor.set();
			add(t);
			rowTitle.push(t);

			var s:FlxText = new FlxText(66, y + 31, FlxG.width - 240, '', 13);
			s.setFormat(Paths.languageFont(), 13, 0xFFCCCCCC, LEFT);
			s.scrollFactor.set();
			add(s);
			rowSub.push(s);

			var del:RootButton = new RootButton(FlxG.width - 150, y + 6, 92, 44, 'X', function() {
				removeSelected();
			}, 0xFFB33A3A);
			del.visible = false;
			add(del);
			rowRemove.push(del);
		}

		var by:Float = 520;
		btnAdd = addButton(120, by, 250, 62, Language.get('ModRoots.add', 'ADD FOLDER'), function() {
			primaryAction();
		}, 0xFF5A46C8);
		btnBrowse = addButton(390, by, 250, 62, Language.get('ModRoots.browse', 'BROWSE'), function() {
			openBrowser();
		}, 0xFF3C7A5A);
		btnClose = addButton(660, by, 250, 62, Language.get('ModRoots.close', 'CLOSE'), function() {
			close();
		}, 0xFF5A5A5A);

		btnUp = addButton(120, by, 250, 62, Language.get('ModRoots.up', 'UP'), function() {
			browseUp();
		}, 0xFF5A5A5A);
		btnUse = addButton(390, by, 250, 62, Language.get('ModRoots.use', 'USE THIS FOLDER'), function() {
			useBrowseFolder();
		}, 0xFF3C7A5A);
		btnCancel = addButton(660, by, 250, 62, Language.get('ModRoots.cancel', 'CANCEL'), function() {
			mode = MODE_LIST;
			refresh();
		}, 0xFF5A5A5A);

		hint = new FlxText(0, FlxG.height - 40, FlxG.width - 24, '', 15);
		hint.setFormat(Paths.languageFont(), 15, FlxColor.WHITE, CENTER);
		hint.alpha = 0.7;
		hint.scrollFactor.set();
		add(hint);

		updatePermissionState();
		refresh();
		if (startInBrowse) openBrowser();

		#if (TOUCH_CONTROLS || desktop)
		addVirtualPad(UP_DOWN, A_B);
		addPadCamera();
		#end
	}

	function addButton(x:Float, y:Float, w:Float, h:Float, text:String, cb:Void->Void, color:Int):RootButton
	{
		var b:RootButton = new RootButton(x, y, w, h, text, cb, color);
		add(b);
		buttons.push(b);
		return b;
	}

	// ───────────────────────────── permission gate ─────────────────────────────

	function updatePermissionState():Void
	{
		#if android
		blocked = !SUtil.hasStorageAccess();
		#else
		blocked = false;
		#end
	}

	function promptPermission():Void
	{
		setStatus(Language.get('ModRoots.needPermission',
			'需要「所有文件访问」权限才能读取外部模组文件夹，请授权后返回。 / Storage access is required to use external mod folders.'),
			0xFFFFCC00);
		#if android
		SUtil.requestStorageAccess();
		#end
	}

	// ───────────────────────────── list mode ─────────────────────────────

	function rootRowCount():Int
	{
		return ModRoots.rootCount();
	}

	function rowLabel(index:Int):String
	{
		if (index == 0)
			return Language.get('ModRoots.local', '本机 / LOCAL');
		return Language.get('ModRoots.extra', '扩展 / EXTRA ') + index;
	}

	/** Tail of a long path, so the useful part stays visible on a phone screen. */
	static function shortenPath(path:String, max:Int):String
	{
		if (path == null) return '';
		if (path.length <= max) return path;
		return '…' + path.substr(path.length - max + 1);
	}

	function refresh():Void
	{
		updatePermissionState();

		// Shared widgets
		var listMode:Bool = (mode == MODE_LIST);
		rowBg.visible = listMode;
		for (t in rowTitle) t.visible = listMode;
		for (s in rowSub) s.visible = listMode;
		for (h in rowHit) h.visible = listMode;
		for (d in rowRemove) d.visible = false;

		btnAdd.visible = btnBrowse.visible = btnClose.visible = listMode;
		btnUp.visible = btnUse.visible = btnCancel.visible = !listMode;
		browsePathTxt.visible = !listMode;

		btnAdd.setLabel(blocked
			? Language.get('ModRoots.grant', 'GRANT ACCESS')
			: Language.get('ModRoots.add', 'ADD FOLDER'));
		btnAdd.setColor(blocked ? 0xFFB33A3A : 0xFF5A46C8);

		if (listMode)
		{
			var count:Int = rootRowCount();
			if (selected >= count) selected = count - 1;
			if (selected < 0) selected = 0;
			if (selected < scrollTop) scrollTop = selected;
			if (selected >= scrollTop + ROW_VISIBLE) scrollTop = selected - ROW_VISIBLE + 1;
			if (scrollTop < 0) scrollTop = 0;

			for (slot in 0...ROW_VISIBLE)
			{
				var index:Int = scrollTop + slot;
				var rowY:Float = LIST_TOP + slot * ROW_HEIGHT;
				if (index >= count)
				{
					rowTitle[slot].visible = false;
					rowSub[slot].visible = false;
					rowHit[slot].visible = false;
					rowRemove[slot].visible = false;
					continue;
				}
				rowTitle[slot].text = rowLabel(index);
				rowTitle[slot].color = (index == selected) ? 0xFFFFE066 : FlxColor.WHITE;
				rowTitle[slot].y = rowY + 4;
				rowTitle[slot].visible = true;

				rowSub[slot].text = shortenPath(ModRoots.rootPath(index), 78);
				rowSub[slot].y = rowY + 31;
				rowSub[slot].visible = true;

				rowHit[slot].visible = true;
				rowHit[slot].y = rowY;

				var canRemove:Bool = (index > 0);
				rowRemove[slot].visible = canRemove;
				rowRemove[slot].y = rowY + 6;
			}
			rowBg.y = LIST_TOP + (selected - scrollTop) * ROW_HEIGHT;
			updateHint();
		}
		else
		{
			refreshBrowseRows();
			updateHint();
		}
	}

	function updateHint():Void
	{
		if (mode == MODE_LIST)
		{
			var removeHint:String = (selected > 0)
				? Language.get('ModRoots.hintRemove', '   [DEL] Remove')
				: '';
			hint.text = Language.get('ModRoots.hint', '[ENTER] Add folder')
				+ removeHint
				+ Language.get('ModRoots.hintClose', '   [ESC] Back');
		}
		else
		{
			hint.text = Language.get('ModRoots.hintBrowse',
				'[ENTER] Open folder   [SPACE] Use this folder   [ESC] Up / Back');
		}
		hint.screenCenter(X);
	}

	function setStatus(text:String, color:Int = 0xFFFFCC00):Void
	{
		if (status == null) return;
		status.color = color;
		status.text = text;
		status.screenCenter(X);
	}

	// ───────────────────────────── actions ─────────────────────────────

	function primaryAction():Void
	{
		if (mode == MODE_LIST)
		{
			if (blocked)
			{
				promptPermission();
				return;
			}
			#if android
			openBrowser();
			#else
			openFolderPicker();
			#end
		}
		else
		{
			enterBrowseSelection();
		}
	}

	function openFolderPicker():Void
	{
		if (waiting) return;

		#if desktop
		waiting = true;
		setStatus(Language.get('ModRoots.choosing', 'Select a folder in the dialog…'), FlxColor.WHITE);

		dialog = new FileDialog();
		dialog.onCancel.add(function()
		{
			dialog = null;
			waiting = false;
			setStatus(Language.get('ModRoots.cancelled', 'No folder selected.'), 0xFFAAAAAA);
		});
		dialog.onSelect.add(function(path:String)
		{
			dialog = null;
			waiting = false;
			onFolderSelected(path);
		});

		var startIn:String = null;
		if (selected > 0 && selected < ModRoots.rootCount())
			startIn = ModRoots.rootPath(selected);
		var opened:Bool = false;
		try
		{
			opened = dialog.browse(FileDialogType.OPEN_DIRECTORY, null, startIn,
				Language.get('ModRoots.pickTitle', '选择模组文件夹 / Select mod folder'));
		}
		catch (e:Dynamic)
		{
			TraceManager.warn('trace.modRoots.dialogFailed', 'Folder picker failed: {}', [Std.string(e)]);
			opened = false;
		}
		if (!opened)
		{
			dialog = null;
			waiting = false;
			setStatus(Language.get('ModRoots.unsupported', 'This platform cannot open a folder picker.'), 0xFFFF6666);
		}
		#else
		setStatus(Language.get('ModRoots.unsupported', 'This platform cannot open a folder picker.'), 0xFFFF6666);
		#end
	}

	function onFolderSelected(path:String):Void
	{
		var error:String = ModRoots.addRoot(path);
		if (error == null)
		{
			dirty = true;
			mode = MODE_LIST;
			selected = ModRoots.rootCount() - 1;
			FlxG.sound.play(Paths.sound('confirmMenu'), 0.6);
			setStatus(Language.get('ModRoots.added', 'Added: ') + shortenPath(ModRoots.rootPath(selected), 60), FlxColor.GREEN);
			TraceManager.info('trace.modRoots.addedFromUI', 'Added mod root {}', [ModRoots.rootPath(selected)]);
		}
		else if (error == 'duplicate')
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.5);
			setStatus(Language.get('ModRoots.duplicate', 'That folder is already in the list.'), 0xFFFF6666);
		}
		else
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.5);
			setStatus(Language.get('ModRoots.invalid', 'That folder does not exist (or is not a folder).'), 0xFFFF6666);
		}
		refresh();
	}

	function removeSelected():Void
	{
		if (mode != MODE_LIST) return;
		if (selected <= 0 || selected >= ModRoots.rootCount()) return;

		var removedIndex:Int = selected;
		var removedFolders:Array<String> = ModRoots.foldersOfRoot(removedIndex);
		var removedPath:String = ModRoots.rootPath(removedIndex);
		if (!ModRoots.removeRoot(removedIndex)) return;

		dirty = true;
		pruneModsList(removedFolders);
		selected = Std.int(Math.min(selected, ModRoots.rootCount() - 1));
		if (selected < 0) selected = 0;
		FlxG.sound.play(Paths.sound('cancelMenu'), 0.5);
		setStatus(Language.get('ModRoots.removed', 'Removed: ') + shortenPath(removedPath, 60), FlxColor.GREEN);
		TraceManager.info('trace.modRoots.removedFromUI', 'Removed mod root {}', [removedPath]);
		refresh();
	}

	/**
	 * Drops modsList.txt rows that belonged to the removed root and do not exist anywhere
	 * else any more. Disabled rows of other roots are kept.
	 */
	function pruneModsList(removedFolders:Array<String>):Void
	{
		#if sys
		if (removedFolders == null || removedFolders.length == 0) return;
		if (!FileSystem.exists('modsList.txt')) return;
		try
		{
			var lines:Array<String> = CoolUtil.coolTextFile('modsList.txt');
			var kept:Array<String> = [];
			for (line in lines)
			{
				var parts:Array<String> = line.trim().split('|');
				if (parts.length < 2 || parts[0].length == 0) continue;
				var folder:String = parts[0];
				if (removedFolders.contains(folder) && backend.ModRoots.rootForFolder(folder) < 0)
					continue;
				kept.push(line);
			}
			sys.io.File.saveContent('modsList.txt', kept.join('\n'));
			Paths.pushGlobalMods();
		}
		catch (e:Dynamic)
		{
			TraceManager.warn('trace.modRoots.pruneFailed', 'Could not update modsList.txt: {}', [Std.string(e)]);
		}
		#end
	}

	// ───────────────────────────── directory browser ─────────────────────────────

	function openBrowser():Void
	{
		if (mode == MODE_BROWSE) return;
		// Android cannot read other app folders without storage access: refuse instead of
		// showing an empty/erroring browser.
		if (blocked)
		{
			promptPermission();
			return;
		}
		mode = MODE_BROWSE;
		var start:String = browserStart();
		listDir(start);
		refresh();
	}

	function browserStart():String
	{
		#if android
		try
		{
			var candidates:Array<String> = SUtil.checkExternalPaths();
			for (c in candidates)
			{
				var p:String = normalizeDir(c);
				if (p != null && FileSystem.exists(p) && FileSystem.isDirectory(p))
					return p;
			}
			return normalizeDir('/storage/emulated/0');
		}
		catch (e:Dynamic) {}
		#end
		if (selected > 0 && selected < ModRoots.rootCount())
			return ModRoots.rootPath(selected);
		return ModRoots.rootPath(0);
	}

	static function normalizeDir(path:String):String
	{
		if (path == null || path.length == 0) return '';
		var p:String = path.split('\\').join('/');
		while (p.indexOf('//') >= 0) p = p.split('//').join('/');
		if (!p.endsWith('/')) p += '/';
		return p;
	}

	function parentDir(path:String):String
	{
		var p:String = normalizeDir(path);
		while (p.endsWith('/')) p = p.substr(0, p.length - 1);
		var slash:Int = p.lastIndexOf('/');
		if (slash <= 0) return p.substr(0, slash + 1);
		return p.substr(0, slash + 1);
	}

	function listDir(path:String):Void
	{
		browsePath = normalizeDir(path);
		browseNames = [];
		browseDirs = [];
		browseSelected = 0;
		browseScroll = 0;

		#if sys
		try
		{
			var dirs:Array<String> = [];
			for (name in FileSystem.readDirectory(browsePath))
			{
				if (name == '.' || name == '..') continue;
				try
				{
					if (FileSystem.isDirectory(browsePath + name)) dirs.push(name);
				}
				catch (e:Dynamic) {}
			}
			dirs.sort(function(a, b) return a.toLowerCase() < b.toLowerCase() ? -1 : 1);
			for (name in dirs)
			{
				browseNames.push(name);
				browseDirs.push(browsePath + name + '/');
			}
		}
		catch (e:Dynamic)
		{
			TraceManager.warn('trace.modRoots.browseFailed', 'Could not list {}: {}', [browsePath, Std.string(e)]);
			setStatus(Language.get('ModRoots.needPermission',
				'需要「所有文件访问」权限才能读取外部模组文件夹，请授权后返回。 / Storage access is required to use external mod folders.'),
				0xFFFF6666);
		}
		#end

		browsePathTxt.text = shortenPath(browsePath, 92);
	}

	/** Rows in browse mode: slot 0 is ".." (unless at the filesystem root). */
	function browseRowCount():Int
	{
		return browseDirs.length + 1;
	}

	function browseRowName(index:Int):String
	{
		if (index == 0)
			return browserStart() == browsePath ? Language.get('ModRoots.empty', '(no subfolders)') : '..';
		return browseNames[index - 1];
	}

	function refreshBrowseRows():Void
	{
		var count:Int = browseRowCount();
		if (browseSelected >= count) browseSelected = count - 1;
		if (browseSelected < 0) browseSelected = 0;
		if (browseSelected < browseScroll) browseScroll = browseSelected;
		if (browseSelected >= browseScroll + BROWSE_VISIBLE) browseScroll = browseSelected - BROWSE_VISIBLE + 1;
		if (browseScroll < 0) browseScroll = 0;

		for (slot in 0...BROWSE_VISIBLE)
		{
			var index:Int = browseScroll + slot;
			var rowY:Float = BROWSE_TOP + slot * BROWSE_HEIGHT;
			if (index >= count)
			{
				rowTitle[slot].visible = false;
				rowSub[slot].visible = false;
				rowHit[slot].visible = false;
				continue;
			}
			var isUp:Bool = (index == 0);
			rowTitle[slot].text = isUp ? '↑  ..' : browseRowName(index);
			rowTitle[slot].color = (index == browseSelected) ? 0xFFFFE066 : FlxColor.WHITE;
			rowTitle[slot].y = rowY + 8;
			rowTitle[slot].visible = true;

			rowSub[slot].text = isUp
				? shortenPath(parentDir(browsePath), 78)
				: shortenPath(browseDirs[index - 1], 78);
			rowSub[slot].y = rowY + 34;
			rowSub[slot].visible = true;

			rowHit[slot].y = rowY;
			rowHit[slot].visible = true;
		}
		rowBg.y = BROWSE_TOP + (browseSelected - browseScroll) * BROWSE_HEIGHT;
	}

	function enterBrowseSelection():Void
	{
		if (browseRowCount() <= 0) return;
		if (browseSelected == 0)
		{
			if (browserStart() == browsePath) return;
			listDir(parentDir(browsePath));
		}
		else
		{
			var dir:String = browseDirs[browseSelected - 1];
			if (dir != null) listDir(dir);
		}
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
		refresh();
	}

	function browseUp():Void
	{
		if (browserStart() == browsePath)
		{
			mode = MODE_LIST;
			refresh();
			return;
		}
		listDir(parentDir(browsePath));
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
		refresh();
	}

	function useBrowseFolder():Void
	{
		onFolderSelected(browsePath);
	}

	function moveBrowse(change:Int):Void
	{
		var count:Int = browseRowCount();
		if (count <= 0) return;
		browseSelected += change;
		if (browseSelected < 0) browseSelected = count - 1;
		if (browseSelected >= count) browseSelected = 0;
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.35);
		refresh();
	}

	// ───────────────────────────── input ─────────────────────────────

	override function update(elapsed:Float)
	{
		if (!waiting)
		{
			#if android
			// The permission dialog is a separate activity: poll so the UI unblocks itself
			// as soon as the player comes back with the permission granted.
			if (blocked)
			{
				permTimer += elapsed;
				if (permTimer >= 0.5)
				{
					permTimer = 0;
					if (SUtil.hasStorageAccess())
					{
						blocked = false;
						setStatus(Language.get('ModRoots.granted', 'Storage access granted.'), FlxColor.GREEN);
						refresh();
					}
				}
			}
			#end

			if (mode == MODE_LIST)
			{
				var count:Int = rootRowCount();
				if (controls.UI_UP_P)
				{
					selected--;
					if (selected < 0) selected = count - 1;
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.35);
					refresh();
				}
				if (controls.UI_DOWN_P)
				{
					selected++;
					if (selected >= count) selected = 0;
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.35);
					refresh();
				}
				var listWheel:Int = Std.int(FlxG.mouse.wheel);
				if (listWheel != 0)
				{
					selected -= listWheel;
					if (selected < 0) selected = 0;
					if (selected >= count) selected = count - 1;
					refresh();
				}

				if (controls.ACCEPT) primaryAction();
				else if (FlxG.keys.justPressed.DELETE || FlxG.keys.justPressed.BACKSPACE) removeSelected();
				else if (controls.BACK)
				{
					FlxG.sound.play(Paths.sound('cancelMenu'), 0.5);
					close();
				}
			}
			else
			{
				if (controls.UI_UP_P) moveBrowse(-1);
				if (controls.UI_DOWN_P) moveBrowse(1);
				var browseWheel:Int = Std.int(FlxG.mouse.wheel);
				if (browseWheel != 0) moveBrowse(-browseWheel);

				if (controls.ACCEPT) primaryAction();
				else if (FlxG.keys.justPressed.SPACE) useBrowseFolder();
				else if (controls.BACK || FlxG.keys.justPressed.BACKSPACE) browseUp();
			}

			// Mouse/touch: rows and buttons
			for (b in buttons)
			{
				if (!b.visible) continue;
				b.hover(b.containsMouse());
				if (b.clicked()) b.callback();
			}

			if (mode == MODE_LIST)
			{
				var rowHandled:Bool = false;
				for (slot in 0...ROW_VISIBLE)
				{
					if (rowHandled || !rowHit[slot].visible) continue;

					// The remove "X" sits on top of the row hitbox: handle it first and do
					// not also reselect the row when it was clicked.
					var del:RootButton = rowRemove[slot];
					if (del.visible)
					{
						del.hover(del.containsMouse());
						if (del.clicked())
						{
							selected = scrollTop + slot;
							removeSelected();
							rowHandled = true;
							continue;
						}
						if (del.containsMouse()) continue;
					}

					if (FlxG.mouse.justPressed && FlxG.mouse.overlaps(rowHit[slot]))
					{
						var index:Int = scrollTop + slot;
						if (index != selected)
						{
							selected = index;
							FlxG.sound.play(Paths.sound('scrollMenu'), 0.35);
							refresh();
						}
					}
				}
			}
			else
			{
				for (slot in 0...BROWSE_VISIBLE)
				{
					if (!rowHit[slot].visible) continue;
					if (FlxG.mouse.justPressed && FlxG.mouse.overlaps(rowHit[slot]))
					{
						var index:Int = browseScroll + slot;
						if (browseSelected == index) enterBrowseSelection();
						else
						{
							browseSelected = index;
							FlxG.sound.play(Paths.sound('scrollMenu'), 0.35);
							refresh();
						}
					}
				}
			}
		}

		super.update(elapsed);
	}

	#if (TOUCH_CONTROLS || desktop)
	override function destroy()
	{
		removeVirtualPad();
		super.destroy();
	}
	#end
}

/** Small rounded, clickable button with a label (works with mouse and touch). */
class RootButton extends FlxSpriteGroup
{
	public var bg:FlxSprite;
	public var label:FlxText;
	public var callback:Void->Void;
	public var baseColor:Int;

	public function new(x:Float, y:Float, w:Float, h:Float, text:String, cb:Void->Void, color:Int = 0xFF5A46C8)
	{
		super(x, y);
		callback = cb;
		baseColor = color;

		bg = new FlxSprite(0, 0).makeGraphic(Std.int(w), Std.int(h), FlxColor.TRANSPARENT);
		FlxSpriteUtil.drawRoundRect(bg, 0, 0, w, h, 10, 10, color);
		bg.alpha = 0.82;
		add(bg);

		label = new FlxText(0, 0, w, text, 20);
		label.setFormat(Paths.languageFont(), 20, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		label.borderSize = 1;
		label.y = (h - label.height) * 0.5;
		add(label);
	}

	public function setLabel(text:String):Void
	{
		label.text = text;
	}

	public function setColor(color:Int):Void
	{
		baseColor = color;
		bg.color = color;
	}

	public function hover(on:Bool):Void
	{
		bg.alpha = on ? 1 : 0.82;
	}

	public function containsMouse():Bool
	{
		if (!visible) return false;
		var mx:Float = FlxG.mouse.x;
		var my:Float = FlxG.mouse.y;
		return mx >= x && mx <= x + bg.width && my >= y && my <= y + bg.height;
	}

	public function clicked():Bool
	{
		return containsMouse() && FlxG.mouse.justPressed;
	}
}
#end
