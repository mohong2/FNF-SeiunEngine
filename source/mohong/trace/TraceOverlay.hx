package mohong.trace;

import lime.system.Clipboard;
import mohong.TraceEntry;
import mohong.TraceLevel;
import mohong.TraceManager;
import openfl.Assets;
import openfl.Lib;
import openfl.display.Bitmap;
import openfl.display.BitmapData;
import openfl.display.Shape;
import openfl.display.Sprite;
import openfl.events.Event;
import openfl.events.KeyboardEvent;
import openfl.events.MouseEvent;
import openfl.events.TouchEvent;
import openfl.text.TextField;
import openfl.text.TextFieldAutoSize;
import openfl.text.TextFormat;
import openfl.ui.Keyboard;

import ClientPrefs;
import Language;
import Paths;

/** One clickable chip in the panel header. */
private typedef TraceChip = {
	var id:String;
	var box:Shape;
	var label:TextField;
	var x:Float;
	var y:Float;
	var w:Float;
	var h:Float;
}

/**
 * The in-game trace panel.
 *
 * Why it is built this way:
 *
 *  - It is a plain OpenFL sprite on Lib.current, a sibling of Main, exactly like
 *    LoadingScreen and SideUI. No state, no substate, no FlxG.paused, no audio
 *    clock. A state switch cannot destroy it, rebuild it, or wait for it, which is
 *    the mechanical reason this cannot hang state transitions the way the old
 *    console did.
 *  - While closed it costs nothing: not visible, not in the frame loop, no
 *    listeners, no polling. Every cost below is inside an open panel.
 *  - While open it reads entries out of the ring buffer on the frame loop. It never
 *    writes a log line itself and never touches a sink, so the panel cannot compete
 *    with the writer thread for anything.
 *  - It draws its own cursor and takes FlxG.keys/FlxG.mouse away from the game while
 *    open (the same contract SideUI uses). Raw stage events drive it, so the two
 *    input systems never disagree about who consumed a key.
 *
 * Per-frame budget while open: one revision check, at most 200 new entries scanned,
 * at most 30 TextField assignments and only for rows whose text actually changed,
 * one status string at 4 Hz.
 */
class TraceOverlay extends Sprite
{
	public static var instance(default, null):TraceOverlay = null;

	static inline var PAD:Int = 10;
	static inline var CHIP_GAP:Int = 6;
	static inline var MAX_ROWS:Int = 30;
	static inline var VIEW_CAP:Int = 4096;
	static inline var MAX_NEW_PER_FRAME:Int = 200;
	static inline var STATUS_INTERVAL:Float = 0.25;

	/**
	 * Called once from main(), right after the game sprite.
	 *
	 * It deliberately builds nothing: the cheapest closed state is a panel that does
	 * not exist yet. The sprite, its ~40 TextFields and its shapes are created by
	 * ensure() on the first open, so a session that never opens the panel never pays
	 * for it - not at startup, not per frame. Kept as the one documented wiring point.
	 */
	public static function install():Void
	{
		ensure();
	}

	static function ensure():TraceOverlay
	{
		if (instance != null)
			return instance;
		if (Lib.current == null)
			return null;
		instance = new TraceOverlay();
		Lib.current.addChild(instance);
		// addChild normally fires ADDED_TO_STAGE synchronously, but Lib.current may not
		// be on a stage yet when install() runs from main(); trying again here costs
		// nothing and keeps the hotkey from silently not existing.
		instance.bindKeys();
		return instance;
	}

	public static function toggle():Void
	{
		var panel:TraceOverlay = ensure();
		if (panel != null)
			panel.setOpen(!panel.open);
	}

	public static function show():Void
	{
		var panel:TraceOverlay = ensure();
		if (panel != null)
			panel.setOpen(true);
	}

	public static function hide():Void
	{
		if (instance != null)
			instance.setOpen(false);
	}

	public static function isOpen():Bool
	{
		return instance != null && instance.open;
	}

	// -------- state --------

	var open:Bool = false;
	var built:Bool = false;
	var bound:Bool = false;
	/** True while F1 is physically down, so auto-repeat cannot strobe the panel. */
	var f1Held:Bool = false;
	var f1At:Float = 0;
	/** Last touch timestamp; a mouse event this soon after one is a synthetic echo. */
	var lastTouchAt:Float = 0;

	var bg:Bitmap;
	var headerBar:Shape;
	var footerBar:Shape;
	var titleField:TextField;
	var hintField:TextField;
	var statusField:TextField;

	var rowFields:Array<TextField> = [];
	var rowTexts:Array<String> = [];
	var rowLevels:Array<Int> = [];

	var chips:Array<TraceChip> = [];
	var cursor:Shape;

	var search:TraceSearchInput;
	var searchText:String = '';

	/** Entries passing the current filter, oldest first. Always a subset of the ring. */
	var view:Array<TraceEntry> = [];
	var lastId:Int = 0;
	var lastRevision:Int = -1;

	var levelOn:Array<Bool> = [true, true, true, true];
	var moduleFilter:String = '';
	var moduleList:Array<String> = [];
	var moduleIndex:Int = 0;

	var follow:Bool = true;
	var scrollTop:Int = 0;
	var visibleRows:Int = 0;
	var viewWidth:Float = 0;
	var chipStartX:Float = 150;

	var dragging:Bool = false;
	var dragStartY:Float = 0;
	var dragStartScroll:Int = 0;

	var fontSize:Int = 14;
	var chipSize:Int = 12;
	var rowHeight:Float = 20;
	var rowsTop:Float = 0;
	var headerHeight:Float = 34;

	var toast:String = '';
	var toastUntil:Float = 0;

	var fps:Float = 60;
	var rate:Float = 0;
	var rateCount:Int = 0;
	var rateSince:Float = 0;
	var lastStatus:Float = 0;
	var lastFrameTime:Float = 0;

	var fontName:String = null;
	var formats:Map<Int, TextFormat> = new Map<Int, TextFormat>();

	public function new()
	{
		super();
		visible = false;
		mouseEnabled = false;
		addEventListener(Event.ADDED_TO_STAGE, onAddedToStage);
	}

	/**
	 * Everything that draws. Deferred to the first open, so a session that never
	 * opens the panel pays for one sprite and one listener and nothing else.
	 */
	function build():Void
	{
		if (built)
			return;
		built = true;

		fontName = resolveFontName();

		bg = new Bitmap(new BitmapData(1, 1, true, 0xF0000000));
		addChild(bg);

		headerBar = new Shape();
		addChild(headerBar);

		footerBar = new Shape();
		addChild(footerBar);

		titleField = makeField(fontSize, 0xFFFFFF);
		addChild(titleField);

		for (i in 0...MAX_ROWS)
		{
			var tf:TextField = makeField(fontSize, 0xDDDDDD);
			tf.visible = false;
			addChild(tf);
			rowFields.push(tf);
			rowTexts.push(null);
			rowLevels.push(-1);
		}

		hintField = makeField(Std.int(Math.max(9, fontSize - 3)), 0x9A9A9A);
		addChild(hintField);

		statusField = makeField(Std.int(Math.max(9, fontSize - 3)), 0x8FB8E0);
		addChild(statusField);

		buildChips();

		// Created last on purpose: OpenFL paints in child order, so every sibling added
		// after this one would draw over the pointer. The chips are the ones it matters
		// for - the pointer vanished exactly over the header, which is the row the player
		// is aiming at.
		cursor = new Shape();
		cursor.graphics.beginFill(0xFFFFFF, 0.9);
		cursor.graphics.moveTo(0, 0);
		cursor.graphics.lineTo(0, 14);
		cursor.graphics.lineTo(4, 10);
		cursor.graphics.lineTo(8, 15);
		cursor.graphics.lineTo(10, 13);
		cursor.graphics.lineTo(6, 9);
		cursor.graphics.lineTo(11, 8);
		cursor.graphics.lineTo(0, 0);
		cursor.graphics.endFill();
		addChild(cursor);
		#if mobile
		// A phone has no system cursor to replace, and the finger already marks the
		// pointer: drawing a second one under the fingertip is just noise.
		cursor.visible = false;
		#end

		search = new TraceSearchInput();
		search.onChange = function(text:String) {
			searchText = text;
			rebuildView();
			refreshChipTexts();
		};

		addEventListener(MouseEvent.MOUSE_DOWN, onMouseDown);
		addEventListener(MouseEvent.MOUSE_MOVE, onMouseMove);
		addEventListener(MouseEvent.MOUSE_UP, onMouseUp);
		addEventListener(MouseEvent.MOUSE_WHEEL, onMouseWheel);
		#if mobile
		addEventListener(TouchEvent.TOUCH_BEGIN, onTouchBegin);
		addEventListener(TouchEvent.TOUCH_MOVE, onTouchMove);
		addEventListener(TouchEvent.TOUCH_END, onTouchEnd);
		#end
	}

	function onAddedToStage(_e:Event):Void
	{
		bindKeys();
	}

	/**
	 * Bind the panel's one keyboard listener for the whole session.
	 *
	 * It is registered once and never removed, because the two obvious alternatives
	 * both fail: a hotkey handler that only exists while the panel is open can never
	 * open it, and a handler added by setOpen(true) is added in the middle of the very
	 * event that opened the panel, so the same F1 reaches it and closes the panel again
	 * in the same frame. One listener that checks "am I open?" has neither problem, and
	 * a single function call per keystroke is not a cost worth engineering around.
	 *
	 * Idempotent, and tolerant of being called before this sprite reaches the stage:
	 * ensure() retries it once the child has been added.
	 */
	function bindKeys():Void
	{
		if (bound || stage == null)
			return;
		bound = true;
		// No capture flag: an event whose target *is* the stage is dispatched in the
		// target phase, and a listener registered for the capture phase is skipped for
		// the target itself. Flixel's own keyboard manager registers the same way, which
		// is why matching it is what makes this listener fire at all.
		stage.addEventListener(KeyboardEvent.KEY_DOWN, onKeyDown);
		stage.addEventListener(KeyboardEvent.KEY_UP, onKeyUp);
		stage.addEventListener(Event.RESIZE, onResize);
	}

	function onResize(_e:Event):Void
	{
		if (open && built)
			layout();
	}

	// -------- open / close --------

	public function setOpen(value:Bool):Void
	{
		if (value == open)
			return;
		open = value;
		visible = value;

		if (value)
		{
			build();
			mouseEnabled = true;

			var pref:String = (ClientPrefs.data != null) ? ClientPrefs.data.traceConsoleLevel : 'DEBUG';
			applyLevelPref(pref);
			layout();
			rebuildView();
			scrollTop = 0;
			follow = true;
			lastFrameTime = 0;
			lastStatus = 0;
			rateSince = haxe.Timer.stamp();
			rateCount = 0;

			search.attach(this);
			addEventListener(Event.ENTER_FRAME, onFrame);
			grabGameInput(true);
			updateCursor();
		}
		else
		{
			search.blur();
			removeEventListener(Event.ENTER_FRAME, onFrame);
			grabGameInput(false);
			dragging = false;
			mouseEnabled = false;
		}
	}

	/**
	 * Hand the game's input managers over to the panel, then give them back on
	 * close. reset() on both edges matters: without it the key that opened the panel
	 * is still registered as held when the game gets control back.
	 */
	function grabGameInput(capture:Bool):Void
	{
		try
		{
			flixel.FlxG.keys.enabled = !capture;
			flixel.FlxG.mouse.enabled = !capture;
			flixel.FlxG.keys.reset();
		}
		catch (e:Dynamic) {}
	}

	/** Seed the chips from the saved minimum level. */
	function applyLevelPref(name:String):Void
	{
		if (name == null || name == '')
			return;
		var order:Int = switch (name.toUpperCase())
		{
			case 'INFO': 1;
			case 'WARN': 2;
			case 'ERROR': 3;
			default: 0;
		}
		for (i in 0...4)
			levelOn[i] = i >= order;
	}

	// -------- layout --------

	function layout():Void
	{
		var w:Float = Lib.application.window.width;
		var h:Float = Lib.application.window.height;
		if (w <= 1 || h <= 1)
		{
			w = 1280;
			h = 720;
		}

		bg.scaleX = w;
		bg.scaleY = h;

		fontSize = Std.int(Math.max(11, Math.min(24, 16 * h / 720)));
		chipSize = Std.int(Math.max(9, fontSize - 3));
		rowHeight = Math.round(fontSize * 1.45);
		viewWidth = w;

		applyFormat(titleField, 0xFFFFFF, fontSize);
		applyFormat(hintField, 0x9A9A9A, chipSize);
		applyFormat(statusField, 0x8FB8E0, chipSize);
		for (tf in rowFields)
			applyFormat(tf, 0xDDDDDD, fontSize);
		for (chip in chips)
			applyFormat(chip.label, 0xFFFFFF, chipSize);

		refreshChipTexts();

		titleField.text = 'TRACE  ' + TraceManager.getCount() + '/' + TraceRing.CAPACITY;
		chipStartX = Math.max(150, titleField.textWidth + PAD * 2);

		headerHeight = layoutChips(w);

		var footerHeight:Float = (chipSize + 2) * 2 + 12;
		rowsTop = headerHeight + 2;

		var rowsSpace:Float = h - rowsTop - footerHeight;
		visibleRows = Std.int(Math.max(4, Math.min(MAX_ROWS, Math.floor(rowsSpace / rowHeight))));

		drawBars(w, h, footerHeight);

		titleField.x = PAD;
		titleField.y = PAD - 2;

		for (i in 0...MAX_ROWS)
		{
			var tf:TextField = rowFields[i];
			tf.x = PAD;
			tf.y = rowsTop + i * rowHeight;
			tf.width = w - PAD * 2;
			tf.height = rowHeight;
			tf.visible = false;
			rowTexts[i] = null;
			rowLevels[i] = -1;
		}

		statusField.x = PAD;
		statusField.y = h - footerHeight + 3;
		statusField.width = w - PAD * 2;

		hintField.x = PAD;
		hintField.y = statusField.y + chipSize + 5;
		hintField.width = w - PAD * 2;
		hintField.text = Language.get('trace.panel.hint',
			'F1/Esc close   Space freeze   1-4 levels   / search   M module   wheel/arrows scroll   Ctrl+C copy   Ctrl+L clear');
	}

	function drawBars(w:Float, h:Float, footerHeight:Float):Void
	{
		headerBar.graphics.clear();
		headerBar.graphics.beginFill(0xFF101010, 0.95);
		headerBar.graphics.drawRect(0, 0, w, headerHeight);
		headerBar.graphics.endFill();
		headerBar.graphics.lineStyle(1, 0xFF3A6EA8, 0.9);
		headerBar.graphics.moveTo(0, headerHeight);
		headerBar.graphics.lineTo(w, headerHeight);

		footerBar.graphics.clear();
		footerBar.graphics.beginFill(0xFF101010, 0.95);
		footerBar.graphics.drawRect(0, h - footerHeight, w, footerHeight);
		footerBar.graphics.endFill();
		footerBar.graphics.lineStyle(1, 0xFF3A6EA8, 0.9);
		footerBar.graphics.moveTo(0, h - footerHeight);
		footerBar.graphics.lineTo(w, h - footerHeight);
	}

	/** Place the chips, wrapping when the window is narrow. Returns the header height. */
	function layoutChips(w:Float):Float
	{
		var x:Float = chipStartX;
		var y:Float = PAD;
		var chipH:Float = chipSize + CHIP_GAP * 2;

		for (chip in chips)
		{
			var chipW:Float = Math.ceil(chip.label.textWidth) + 16;
			chip.w = chipW;
			chip.h = chipH;
			if (x + chipW > w - PAD && x > PAD)
			{
				x = PAD;
				y += chipH + CHIP_GAP;
			}
			chip.x = x;
			chip.y = y;
			chip.box.x = x;
			chip.box.y = y;
			chip.label.x = x + 8;
			chip.label.y = y + CHIP_GAP;
			drawChip(chip);
			x += chipW + CHIP_GAP;
		}
		return Math.max(y + chipH + PAD, PAD * 2 + chipH);
	}

	function drawChip(chip:TraceChip):Void
	{
		var active:Bool = isChipActive(chip.id);
		var g:Shape = chip.box;
		g.graphics.clear();
		g.graphics.beginFill(active ? 0xFF2A6FDB : 0xFF242424, active ? 1 : 0.9);
		g.graphics.lineStyle(1, active ? 0xFF8FBBF0 : 0xFF4A4A4A, 1);
		g.graphics.drawRoundRect(0, 0, chip.w, chip.h, 4, 4);
		g.graphics.endFill();
		applyFormat(chip.label, active ? 0xFFFFFF : 0xAAAAAA, chipSize);
	}

	// -------- chips --------

	function buildChips():Void
	{
		makeChip('level0');
		makeChip('level1');
		makeChip('level2');
		makeChip('level3');
		makeChip('module');
		makeChip('search');
		makeChip('follow');
		makeChip('copy');
		makeChip('clear');
		makeChip('close');
		refreshChipTexts();
	}

	function makeChip(id:String):TraceChip
	{
		var box:Shape = new Shape();
		addChild(box);
		var label:TextField = makeField(chipSize, 0xFFFFFF);
		label.autoSize = TextFieldAutoSize.LEFT;
		label.selectable = false;
		label.mouseEnabled = false;
		addChild(label);
		var chip:TraceChip = { id: id, box: box, label: label, x: 0, y: 0, w: 0, h: 0 };
		chips.push(chip);
		return chip;
	}

	function refreshChipTexts():Void
	{
		setChipText('level0', 'DEBUG');
		setChipText('level1', 'INFO');
		setChipText('level2', 'WARN');
		setChipText('level3', 'ERROR');
		setChipText('module', 'MOD ' + (moduleFilter == '' ? 'ALL' : moduleFilter));
		setChipText('search', '/ ' + (searchText == '' ? Language.get('trace.panel.search', 'search') : searchText));
		setChipText('follow', follow ? Language.get('trace.panel.follow', 'LIVE') : Language.get('trace.panel.frozen', 'FROZEN'));
		setChipText('copy', 'COPY');
		setChipText('clear', 'CLEAR');
		setChipText('close', 'X');
	}

	function setChipText(id:String, text:String):Void
	{
		for (chip in chips)
		{
			if (chip.id == id)
			{
				chip.label.text = text;
				return;
			}
		}
	}

	function isChipActive(id:String):Bool
	{
		return switch (id)
		{
			case 'level0': levelOn[0];
			case 'level1': levelOn[1];
			case 'level2': levelOn[2];
			case 'level3': levelOn[3];
			case 'follow': follow;
			case 'module': moduleFilter != '';
			case 'search': searchText != '';
			default: false;
		}
	}

	function chipAt(x:Float, y:Float):TraceChip
	{
		for (chip in chips)
		{
			if (x >= chip.x && x <= chip.x + chip.w && y >= chip.y && y <= chip.y + chip.h)
				return chip;
		}
		return null;
	}

	function onChip(chip:TraceChip):Void
	{
		switch (chip.id)
		{
			case 'level0': toggleLevel(0);
			case 'level1': toggleLevel(1);
			case 'level2': toggleLevel(2);
			case 'level3': toggleLevel(3);
			case 'module': cycleModule();
			case 'search': focusSearch();
			case 'follow':
				follow = !follow;
				if (follow)
					scrollTop = Std.int(Math.max(0, view.length - visibleRows));
			case 'copy': copyView();
			case 'clear': doClear();
			case 'close': setOpen(false);
				return;
		}
		refreshChipTexts();
		layoutChips(Lib.application.window.width);
	}

	function toggleLevel(index:Int):Void
	{
		levelOn[index] = !levelOn[index];
		rebuildView();
		refreshChipTexts();
		layoutChips(Lib.application.window.width);
	}

	function cycleModule():Void
	{
		if (moduleList.length == 0)
			collectModules();
		if (moduleList.length == 0)
			return;
		moduleIndex = (moduleIndex + 1) % (moduleList.length + 1);
		moduleFilter = (moduleIndex == 0) ? '' : moduleList[moduleIndex - 1];
		rebuildView();
	}

	function collectModules():Void
	{
		var seen:Map<String, Bool> = new Map<String, Bool>();
		moduleList = [];
		for (entry in TraceManager.getRing().getAll())
		{
			if (entry.moduleName == null || entry.moduleName == 'unknown')
				continue;
			if (seen.exists(entry.moduleName))
				continue;
			seen.set(entry.moduleName, true);
			moduleList.push(entry.moduleName);
		}
		moduleList.sort(Reflect.compare);
	}

	function focusSearch():Void
	{
		search.attach(this);
		search.setText(searchText);
		// Anchor the IME / soft keyboard to the top of the list, not the status bar: on a
		// phone the keyboard covers the bottom third, and candidates placed there are
		// invisible.
		search.focus(PAD, rowsTop);
		toast = Language.get('trace.panel.searching', 'typing filters the list - Esc to leave');
		toastUntil = haxe.Timer.stamp() + 2.5;
	}

	// -------- data --------

	/** Full rescan. Only on open and when a filter changes. */
	function rebuildView():Void
	{
		var ring = TraceManager.getRing();
		var rev:Int = ring.revision;
		var newest:TraceEntry = ring.newest();
		var newestId:Int = (newest != null) ? newest.id : 0;

		var levels:Array<TraceLevel> = activeLevels();
		var modules:Array<String> = (moduleFilter == '') ? null : [moduleFilter];
		var needle:String = (searchText == '') ? null : searchText;

		view = ring.filter(levels, modules, needle, 0);

		// Anything that landed while the scan was running is newer than newestId: drop
		// it here so poll() picks it up exactly once instead of showing it twice.
		while (view.length > 0 && view[view.length - 1].id > newestId)
			view.pop();

		lastId = newestId;
		lastRevision = rev;
		scrollTop = 0;
		trimView();
	}

	function activeLevels():Array<TraceLevel>
	{
		var all:Bool = true;
		for (i in 0...4)
			if (!levelOn[i])
				all = false;
		if (all)
			return null;
		var levels:Array<TraceLevel> = [];
		if (levelOn[0]) levels.push(DEBUG);
		if (levelOn[1]) levels.push(INFO);
		if (levelOn[2]) levels.push(WARN);
		if (levelOn[3]) levels.push(ERROR);
		return levels;
	}

	/**
	 * Pull whatever arrived since the last frame. Bounded: a 10k lines/s burst must
	 * not turn one frame into a 10k entry scan.
	 */
	function poll():Void
	{
		var ring = TraceManager.getRing();
		if (ring.revision == lastRevision)
			return;
		lastRevision = ring.revision;

		var fresh:Array<TraceEntry> = ring.getSince(lastId, MAX_NEW_PER_FRAME);
		if (fresh.length == 0)
		{
			// Everything that arrived was folded into an existing row: the row holds a
			// live reference, so re-rendering picks up the new repeat count by itself.
			return;
		}

		for (entry in fresh)
		{
			if (entry.id > lastId)
				lastId = entry.id;
			if (passes(entry))
				view.push(entry);
		}
		rateCount += fresh.length;
		trimView();
	}

	function passes(entry:TraceEntry):Bool
	{
		if (!levelOn[TraceRing.levelOrder(entry.level)])
			return false;
		if (moduleFilter != '' && entry.moduleName != moduleFilter)
			return false;
		if (searchText != '')
		{
			var needle:String = searchText.toLowerCase();
			if (!matchText(entry, needle))
				return false;
		}
		return true;
	}

	static function matchText(entry:TraceEntry, needle:String):Bool
	{
		if (entry.message != null && entry.message.toLowerCase().indexOf(needle) >= 0)
			return true;
		if (entry.rawMessage != null && entry.rawMessage.toLowerCase().indexOf(needle) >= 0)
			return true;
		return entry.moduleName != null && entry.moduleName.toLowerCase().indexOf(needle) >= 0;
	}

	function trimView():Void
	{
		while (view.length > VIEW_CAP)
		{
			view.shift();
			if (scrollTop > 0)
				scrollTop--;
		}
	}

	function doClear():Void
	{
		TraceManager.clear();
		view = [];
		lastId = 0;
		lastRevision = -1;
		scrollTop = 0;
		follow = true;
		for (i in 0...MAX_ROWS)
		{
			rowTexts[i] = null;
			rowLevels[i] = -1;
		}
		toast = Language.get('trace.panel.cleared', 'cleared');
		toastUntil = haxe.Timer.stamp() + 1.5;
	}

	function copyView():Void
	{
		if (view.length == 0)
		{
			toast = Language.get('trace.panel.empty', 'nothing to copy');
			toastUntil = haxe.Timer.stamp() + 2.0;
			return;
		}

		var lines:Array<String> = [];
		var start:Int = Std.int(Math.max(0, view.length - 2000));
		for (i in start...view.length)
			lines.push(TraceSinkWorker.formatLine(view[i], false));

		try
		{
			Clipboard.text = lines.join('\n');
			toast = Language.get('trace.panel.copied', 'copied') + ' ' + lines.length;
		}
		catch (e:Dynamic)
		{
			toast = 'copy failed';
		}
		toastUntil = haxe.Timer.stamp() + 2.0;
	}

	// -------- frame --------

	function onFrame(_e:Event):Void
	{
		if (!open)
			return;

		var now:Float = haxe.Timer.stamp();
		if (lastFrameTime > 0)
		{
			var frame:Float = now - lastFrameTime;
			if (frame > 0.0001)
				fps = fps * 0.9 + (1 / frame) * 0.1;
		}
		lastFrameTime = now;

		poll();
		render();

		if (now - lastStatus >= STATUS_INTERVAL)
		{
			if (rateSince > 0 && now > rateSince)
				rate = rateCount / (now - rateSince);
			rateCount = 0;
			rateSince = now;
			lastStatus = now;
			updateStatus();
			refreshChipTexts();
			layoutChips(Lib.application.window.width);
		}

		updateCursor();
	}

	function render():Void
	{
		var total:Int = view.length;
		var maxTop:Int = Std.int(Math.max(0, total - visibleRows));
		if (follow)
			scrollTop = maxTop;
		if (scrollTop > maxTop)
			scrollTop = maxTop;
		if (scrollTop < 0)
			scrollTop = 0;

		var maxChars:Int = Std.int(Math.max(16, (viewWidth - PAD * 2) / (fontSize * 0.55)));

		for (i in 0...visibleRows)
		{
			var tf:TextField = rowFields[i];
			var idx:Int = scrollTop + i;
			if (idx < 0 || idx >= total)
			{
				if (tf.visible)
					tf.visible = false;
				continue;
			}

			var entry:TraceEntry = view[idx];
			var line:String = composeRow(entry, maxChars);
			if (rowTexts[i] != line)
			{
				rowTexts[i] = line;
				tf.text = line;
				tf.setTextFormat(formatFor(levelColor(entry.level)));
			}
			var order:Int = TraceRing.levelOrder(entry.level);
			if (rowLevels[i] != order)
			{
				rowLevels[i] = order;
				tf.setTextFormat(formatFor(levelColor(entry.level)));
			}
			if (!tf.visible)
				tf.visible = true;
		}

		for (i in visibleRows...MAX_ROWS)
		{
			if (rowFields[i].visible)
				rowFields[i].visible = false;
		}
	}

	function composeRow(entry:TraceEntry, maxChars:Int):String
	{
		var module:String = (entry.moduleName != null && entry.moduleName != 'unknown')
			? entry.moduleName + ':' + entry.lineNumber + ' '
			: '';
		var repeat:String = (entry.repeatCount > 1) ? '  x' + entry.repeatCount : '';
		var body:String = (entry.message != null) ? entry.message : '';
		var head:String = TraceSinkWorker.formatClock(entry.timestamp) + ' ' + TraceSinkWorker.levelName(entry.level) + ' ';
		var line:String = head + module + body + repeat;
		if (line.length > maxChars)
			line = line.substr(0, Std.int(Math.max(8, maxChars - 2))) + '..';
		return line;
	}

	function levelColor(level:TraceLevel):Int
	{
		return switch (level)
		{
			case DEBUG: 0x909090;
			case INFO: 0xE0E0E0;
			case WARN: 0xFFD24A;
			case ERROR: 0xFF6B6B;
		}
	}

	function updateStatus():Void
	{
		var ring = TraceManager.getRing();
		var status:TraceSinkWorker.TraceWorkerStatus = TraceManager.getWorker().status();

		var parts:Array<String> = [];
		if (haxe.Timer.stamp() < toastUntil && toast != '')
			parts.push(toast);
		parts.push('FPS ' + Std.int(fps));
		parts.push(Std.int(rate) + '/s');
		parts.push(ring.getCount() + '/' + TraceRing.CAPACITY);
		parts.push(Std.int(ring.getCharCount() / 1024) + 'KB');

		if (status.sinks == 0)
			parts.push('sinks off');
		else if (status.silence > 2.0)
			parts.push('writer silent ' + Std.int(status.silence) + 's');
		else
			parts.push('writer ' + Std.int(status.lastWriteMs) + 'ms');

		if (ring.suppressed > 0)
			parts.push('suppressed ' + ring.suppressed);
		if (status.dropped > 0)
			parts.push('dropped ' + status.dropped);
		if (status.disabledReason != null)
			parts.push(Std.string(status.disabledReason));

		statusField.text = parts.join('  |  ');

		// The header carries the entry count; without this it would still show the number
		// from the moment the panel opened.
		titleField.text = 'TRACE  ' + ring.getCount() + '/' + TraceRing.CAPACITY;
	}

	function updateCursor():Void
	{
		var st = stage;
		if (st == null)
			return;
		cursor.x = st.mouseX;
		cursor.y = st.mouseY;
	}

	// -------- input --------

	function onKeyDown(e:KeyboardEvent):Void
	{
		var code:Int = e.keyCode;

		if (code == Keyboard.F1)
		{
			var now:Float = haxe.Timer.stamp();
			// A held key sends repeated KEY_DOWN without an intervening KEY_UP, and
			// toggling on every one of them strobes the panel. One physical press toggles
			// once; the timeout is only a net for a KEY_UP that never arrives.
			if (f1Held && now - f1At < 1.0)
				return;
			f1Held = true;
			f1At = now;

			if (!open && ClientPrefs.data != null && ClientPrefs.data.traceHotkey == false)
				return;

			// Keep the F1 out of the game's keyboard manager: the panel owns it, and a
			// press the game never sees released would look like a stuck key.
			e.stopImmediatePropagation();
			setOpen(!open);
			return;
		}

		if (!open)
			return;

		var typing:Bool = search.isFocused();

		if (code == Keyboard.ESCAPE)
		{
			if (typing)
			{
				search.blur();
				return;
			}
			setOpen(false);
			return;
		}

		if (typing)
		{
			if (code == Keyboard.ENTER)
				search.blur();
			// Everything else belongs to the text field: IME composition, backspace,
			// selection. The panel must not steal those keys.
			return;
		}

		switch (code)
		{
			case Keyboard.SPACE:
				follow = !follow;
				if (follow)
					scrollTop = Std.int(Math.max(0, view.length - visibleRows));
				refreshChipTexts();
				layoutChips(Lib.application.window.width);
			case Keyboard.NUMBER_1: toggleLevel(0);
			case Keyboard.NUMBER_2: toggleLevel(1);
			case Keyboard.NUMBER_3: toggleLevel(2);
			case Keyboard.NUMBER_4: toggleLevel(3);
			case Keyboard.M: cycleModule();
			case Keyboard.SLASH: focusSearch();
			case Keyboard.UP: stepScroll(-1);
			case Keyboard.DOWN: stepScroll(1);
			case Keyboard.PAGE_UP: stepScroll(-visibleRows);
			case Keyboard.PAGE_DOWN: stepScroll(visibleRows);
			case Keyboard.HOME:
				follow = false;
				scrollTop = 0;
			case Keyboard.END: follow = true;
			case Keyboard.C:
				if (e.ctrlKey)
					copyView();
			case Keyboard.L:
				if (e.ctrlKey)
					doClear();
		}
	}

	function onKeyUp(e:KeyboardEvent):Void
	{
		if (e.keyCode == Keyboard.F1)
			f1Held = false;
	}

	function stepScroll(delta:Int):Void
	{
		follow = false;
		scrollTop += delta;
		var maxTop:Int = Std.int(Math.max(0, view.length - visibleRows));
		if (scrollTop < 0)
			scrollTop = 0;
		if (scrollTop > maxTop)
			scrollTop = maxTop;
		if (scrollTop == maxTop)
			follow = true;
	}

	/**
	 * One pointer path for mouse and touch.
	 *
	 * Desktop arrives as MouseEvent; a phone is listened to as TouchEvent directly
	 * rather than relying on the runtime synthesising mouse messages from touches,
	 * because that synthesis turns a drag into a stream of clicks. Both funnel into
	 * pointerDown/Move/Up, so there is exactly one place that decides what a tap on a
	 * chip or a drag on the list means.
	 */
	function onMouseDown(e:MouseEvent):Void
	{
		if (!open || touchEcho())
			return;
		pointerDown(e.stageX, e.stageY);
	}

	function onMouseMove(e:MouseEvent):Void
	{
		if (!open)
			return;
		if (!touchEcho())
			pointerMove(e.stageX, e.stageY);
		updateCursor();
	}

	function onMouseUp(_e:MouseEvent):Void
	{
		pointerUp();
	}

	#if mobile
	function onTouchBegin(e:TouchEvent):Void
	{
		if (!open)
			return;
		lastTouchAt = haxe.Timer.stamp();
		pointerDown(e.stageX, e.stageY);
	}

	function onTouchMove(e:TouchEvent):Void
	{
		if (!open)
			return;
		lastTouchAt = haxe.Timer.stamp();
		pointerMove(e.stageX, e.stageY);
		updateCursor();
	}

	function onTouchEnd(_e:TouchEvent):Void
	{
		lastTouchAt = haxe.Timer.stamp();
		pointerUp();
	}
	#end

	/**
	 * A mouse event that is really the synthetic echo of a touch. Taps would otherwise
	 * be handled twice - once as a touch, once as the mouse message it generated - and
	 * a chip would toggle back on itself.
	 */
	inline function touchEcho():Bool
	{
		return lastTouchAt > 0 && haxe.Timer.stamp() - lastTouchAt < 1.0;
	}

	function pointerDown(x:Float, y:Float):Void
	{
		var chip:TraceChip = chipAt(x, y);
		if (chip != null)
		{
			onChip(chip);
			return;
		}
		if (y >= rowsTop)
		{
			dragging = true;
			dragStartY = y;
			dragStartScroll = scrollTop;
		}
	}

	function pointerMove(x:Float, y:Float):Void
	{
		if (!dragging)
			return;
		var rows:Float = (y - dragStartY) / rowHeight;
		var target:Int = dragStartScroll - Std.int(rows);
		var maxTop:Int = Std.int(Math.max(0, view.length - visibleRows));
		scrollTop = Std.int(Math.max(0, Math.min(maxTop, target)));
		follow = (scrollTop >= maxTop);
	}

	function pointerUp():Void
	{
		dragging = false;
	}

	function onMouseWheel(e:MouseEvent):Void
	{
		if (!open)
			return;
		stepScroll(-Std.int(e.delta) * 3);
	}

	// -------- text helpers --------

	function makeField(size:Int, color:Int):TextField
	{
		var tf:TextField = new TextField();
		tf.selectable = false;
		tf.mouseEnabled = false;
		tf.multiline = false;
		tf.wordWrap = false;
		tf.autoSize = TextFieldAutoSize.NONE;
		tf.background = false;
		tf.border = false;
		tf.embedFonts = fontName != null;
		tf.defaultTextFormat = formatFor(color, size);
		return tf;
	}

	function applyFormat(tf:TextField, color:Int, size:Int):Void
	{
		tf.embedFonts = fontName != null;
		tf.defaultTextFormat = formatFor(color, size);
	}

	function formatFor(color:Int, size:Int = -1):TextFormat
	{
		if (size < 0)
			size = fontSize;
		var key:Int = (color << 8) | (size & 0xFF);
		var hit:TextFormat = formats.get(key);
		if (hit != null)
			return hit;
		var tf:TextFormat = new TextFormat(fontName, size, color, false);
		formats.set(key, tf);
		return tf;
	}

	/**
	 * The language pack's font, which is the only one guaranteed to have glyphs for
	 * the messages shown here (trace text is translated, so it is often CJK). Falls
	 * back to the platform font instead of crashing when a pack names a font that is
	 * not embedded.
	 */
	function resolveFontName():String
	{
		try
		{
			var path:String = Paths.languageFont();
			if (path == null)
				return null;
			var font = Assets.getFont(path);
			return (font != null) ? font.fontName : null;
		}
		catch (e:Dynamic)
		{
			return null;
		}
	}
}
