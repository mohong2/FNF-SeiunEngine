package substates;

import states.FreeplayState;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import flixel.math.FlxMath;
import flixel.tweens.FlxTween;
import flixel.tweens.FlxEase;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.util.FlxTimer;
import flixel.util.FlxSpriteUtil;
import states.LoadingState;
import states.PlayState;
import ClientPrefs;
import Highscore;
import Allscore;
import Replay;
import Song;
#if sys
import sys.FileSystem;
#end
import openfl.display.BitmapData;
import openfl.display.Shape;
import openfl.geom.Rectangle;
import mohong.TraceManager;
import CoolUtil;
import SUtil;
import backend.UIScreen;

class ScoreHistorySubstate extends MusicBeatSubstate
{
	var bg:FlxSprite;
	var titleTxt:FlxText;
	var titleUnderline:FlxSprite;

	var dateListGroup:FlxTypedGroup<FlxText>;
	var rowSubTexts:FlxTypedGroup<FlxText>;
	var rowBGGroup:FlxTypedGroup<FlxSprite>;
	var rowIconGroup:FlxTypedGroup<FlxSprite>;
	var dateListBG:FlxSprite;
	var selector:FlxSprite;

	/** Dedicated static screen-space camera for correct mouse hit testing. */
	var substateCam:flixel.FlxCamera;
	/** Viewport camera that crops the score rows to the list panel. */
	var listCam:flixel.FlxCamera;
	var backdropCam:flixel.FlxCamera;
	var prevCamFilters:Array<openfl.filters.BitmapFilter> = null;

	var deleteConfirmPending:Bool = false;
	var deleteConfirmTimer:FlxTimer = null;
	var deleteConfirmTxt:FlxText;
	var noticeTxt:FlxText = null;
	var noticeTimer:FlxTimer = null;

	var hoverRow:Int = -1;
	var lastClickRow:Int = -1;
	var lastClickTick:Int = 0;

	var detailGroup:FlxTypedGroup<FlxText>;
	var detailBG:FlxSprite;
	/** Reused label/value controls. Rebuilding ~20 FlxTexts (and tweens) on every selection was the main UI hitch. */
	var detailTextPool:Array<FlxText> = [];
	var detailTextUsed:Int = 0;

	var graphBG:FlxSprite;
	var graphNote:FlxSprite;
	/** Reused vector canvas for the judgement scatter; only the bitmap target is recreated. */
	var graphShape:Shape = null;
	var graphTween:FlxTween = null;
	var graphTimer:FlxTimer = null;
	var graphPendingEntry:ScoreEntry = null;
	var graphShownFor:ScoreEntry = null;
	// Scratch buffers for grouping scatter points by colour (one fill per colour instead of one per note).
	var graphX:Array<Float> = [];
	var graphY:Array<Float> = [];
	var graphColor:Array<Int> = [];
	static inline var GRAPH_DEBOUNCE:Float = 0.08;
	/** Labels are static per language; cache their measured widths instead of allocating temp FlxTexts every selection. */
	var labelWidthCache:Map<String, Float> = new Map();
	/** Row whose selected styling is currently applied, so a selection only repaints two rows. */
	var lastPaintedSelected:Int = -1;

	var entries:Array<ScoreEntry> = [];
	var curSelected:Int = 0;
	var songName:String;
	var difficulty:Int;
	/** Stable difficulty name this history was opened for (survives difficulty-list reordering). */
	var difficultyName:String;
	var folderFilter:String = '';

	var scrollOffset:Float = 0;
	var itemHeight:Float = 58;
	var listStartY:Float = 150;
	var listVisibleHeight:Float = 390;

	var isEmpty:Bool = false;
	var emptyMsg:FlxText;

	var displayedScore:Float = 0;
	var targetScore:haxe.Int64 = 0;
	var displayedAccuracy:Float = 0;
	var targetAccuracy:Float = 0;
	var scoreText:FlxText;
	var accuracyText:FlxText;

	var lastSelected:Int = -1;

	var accentColor:FlxColor = FlxColor.fromRGB(0, 200, 220);
	var panelColor:FlxColor = FlxColor.fromRGB(15, 30, 40);
	var detailPanelColor:FlxColor = FlxColor.fromRGB(25, 40, 50);

	var scoreAnimCompleted:Bool = false;
	var ratingIcon:FlxSprite;
	var ratingIconTween:FlxTween;

	public function new(songName:String, difficulty:Int, ?difficultyName:String)
	{
		super();

		// Dedicated static camera + blurred frozen menu behind the history screen.
		substateCam = UIScreen.createScreenCamera();
		cameras = [substateCam];
		backdropCam = FlxG.camera;
		prevCamFilters = backdropCam.filters;
		UIScreen.applyBlur(backdropCam, 9);

		bg = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.BLACK);
		bg.alpha = ClientPrefs.data.shaders ? 0.68 : 0.85;
		add(bg);

		this.songName = songName;
		this.difficulty = difficulty;
		this.difficultyName = (difficultyName != null && difficultyName.trim().length > 0)
			? difficultyName : Allscore.getDifficultyName(difficulty);
		try
		{
			// The directory is shared by mods that ship the same song/difficulty, so keep the
			// history scoped to the mod currently selected in Freeplay.
			var folderFilter:String = '';
			if (FreeplayState.instance != null)
			{
				var songData = FreeplayState.instance.getCurrentSong();
				if (songData != null)
					folderFilter = (songData.modFolder != null && songData.modFolder.length > 0)
						? songData.modFolder : (songData.folder != null ? songData.folder : '');
			}
			this.folderFilter = folderFilter;
			entries = Allscore.getHistory(songName, difficulty, folderFilter, this.difficultyName);
		}
		catch(e:Dynamic)
		{
			TraceManager.error('trace.scoreHistory.loadHistory', 'ScoreHistorySubstate - Failed to load history: {}', [e]);
			entries = [];
		}
		if (entries == null) entries = [];

		titleTxt = new FlxText(0, 25, FlxG.width, Language.get("ScoreHistorySubstate.title", "HISTORY"), 36);
		titleTxt.setFormat(Paths.languageFont(), 36, FlxColor.WHITE, CENTER);
		titleTxt.alpha = 0;
		add(titleTxt);

		var subtitleTxt = new FlxText(0, 65, FlxG.width, songName + " - " + CoolUtil.difficultyString(), 18);
		subtitleTxt.setFormat(Paths.languageFont(), 18, FlxColor.GRAY, CENTER);
		subtitleTxt.alpha = 0;
		add(subtitleTxt);

		titleUnderline = new FlxSprite().makeGraphic(240, 3, accentColor);
		titleUnderline.screenCenter(X);
		titleUnderline.y = 100;
		titleUnderline.scale.x = 0;
		add(titleUnderline);

		// dateListBG: 400x440, detailBG: 820x260, graphBG: 820x160
		dateListBG = createRoundedPanel(20, 130, 400, 440, panelColor);
		add(dateListBG);
		detailBG = createRoundedPanel(440, 130, 820, 260, detailPanelColor);
		add(detailBG);
		graphBG = createRoundedPanel(440, 410, 820, 160, panelColor);
		add(graphBG);

		rowBGGroup = new FlxTypedGroup<FlxSprite>();
		add(rowBGGroup);
		dateListGroup = new FlxTypedGroup<FlxText>();
		add(dateListGroup);
		rowSubTexts = new FlxTypedGroup<FlxText>();
		add(rowSubTexts);
		rowIconGroup = new FlxTypedGroup<FlxSprite>();
		add(rowIconGroup);
		detailGroup = new FlxTypedGroup<FlxText>();
		add(detailGroup);

		selector = new FlxSprite().makeGraphic(360, 52, FlxColor.fromRGBFloat(0/255, 200/255, 220/255, 0.18));
		selector.visible = false;
		add(selector);

		// The list holds more rows than fit in the panel. FlxText.clipRect is not a
		// usable scroll window on the tile renderer (a non-zero clipRect.y shifts the
		// text down instead of cropping it), so crop the row layers with a viewport
		// camera. The rows keep their normal screen coordinates; the camera only
		// limits what is drawn to the list area.
		listCam = UIScreen.createViewportCamera(dateListBG.x, listStartY - 3, Std.int(dateListBG.width),
			Std.int(listVisibleHeight + 3));
		rowBGGroup.cameras = [listCam];
		dateListGroup.cameras = [listCam];
		rowSubTexts.cameras = [listCam];
		rowIconGroup.cameras = [listCam];
		selector.cameras = [listCam];

		// graphNote: 800x140 inside 820x160 panel (10px padding)
		graphNote = new FlxSprite(450, 420).makeGraphic(800, 140, FlxColor.TRANSPARENT);
		graphNote.alpha = 0;
		add(graphNote);

		ratingIcon = new FlxSprite();
		ratingIcon.visible = false;
		ratingIcon.alpha = 0;
		add(ratingIcon);

		var instructionsTxt = new FlxText(0, FlxG.height - 60, FlxG.width,
			Language.get("ScoreHistorySubstate.instructions", "UP/DOWN: Select  |  ENTER: Play  |  RESET: Delete  |  ESC: Back"), 14);
		instructionsTxt.setFormat(Paths.languageFont(), 14, FlxColor.GRAY, CENTER);
		instructionsTxt.alpha = 0;
		add(instructionsTxt);

		deleteConfirmTxt = new FlxText(dateListBG.x + 12, dateListBG.y + dateListBG.height - 26,
			dateListBG.width - 24, "", 14);
		deleteConfirmTxt.setFormat(Paths.languageFont(), 14, FlxColor.fromRGB(255, 180, 100), CENTER);
		deleteConfirmTxt.visible = false;
		add(deleteConfirmTxt);

		noticeTxt = new FlxText(0, FlxG.height - 34, FlxG.width, "", 14);
		noticeTxt.setFormat(Paths.languageFont(), 14, FlxColor.fromRGB(255, 110, 110), CENTER);
		noticeTxt.visible = false;
		add(noticeTxt);

		#if android
		addVirtualPad(LEFT_FULL, SCORE_HISTORY_SUBSTATE);
		addPadCamera();
		#end

		refreshList();

		// -- Modern jelly entrance --
		titleTxt.scale.set(0.82, 0.82);
		FlxTween.tween(titleTxt, {alpha: 1}, 0.35, {ease: FlxEase.sineOut});
		FlxTween.tween(titleTxt.scale, {x: 1, y: 1}, 0.6, {ease: FlxEase.backOut});

		FlxTween.tween(subtitleTxt, {alpha: 1}, 0.4, {ease: FlxEase.quartOut, startDelay: 0.1});
		FlxTween.tween(titleUnderline.scale, {x: 1}, 0.5, {ease: FlxEase.quartOut, startDelay: 0.2});

		jellyPopIn(dateListBG, 0.15);
		jellyPopIn(detailBG, 0.2);
		jellyPopIn(graphBG, 0.25);

		FlxTween.tween(instructionsTxt, {alpha: 1}, 0.4, {ease: FlxEase.quartOut, startDelay: 0.3});
	}

	/** Jelly pop-in for panels (spring scale + fade). */
	function jellyPopIn(spr:FlxSprite, delay:Float):Void
	{
		spr.scale.set(0.85, 0.85);
		FlxTween.tween(spr.scale, {x: 1, y: 1}, 0.5, {ease: FlxEase.backOut, startDelay: delay});
	}

	function createRoundedPanel(x:Float, y:Float, width:Int, height:Int, color:FlxColor):FlxSprite
	{
		#if android
		// On some Android devices FlxSpriteUtil.drawRoundRect with a transparent background crashes, so a plain rect is used
		var panel = new FlxSprite(x, y).makeGraphic(width, height, color);
		panel.alpha = 0.72;
		return panel;
		#else
		var panel = UIScreen.makeGlassCard(x, y, width, height, 16, FlxColor.fromRGBFloat(0.07, 0.10, 0.18, 0.62));
		panel.alpha = 0.78;
		return panel;
		#end
	}

	/** Returns the next reusable label/value control, creating it only on the first pass. */
	function acquireDetailText():FlxText
	{
		if (detailTextUsed < detailTextPool.length)
		{
			var pooled:FlxText = detailTextPool[detailTextUsed];
			detailTextUsed++;
			return pooled;
		}

		var txt:FlxText = new FlxText(0, 0, 0, "", 17);
		txt.scrollFactor.set();
		detailTextPool.push(txt);
		detailGroup.add(txt);
		detailTextUsed++;
		return txt;
	}

	/** Hides controls beyond the current row count (without destroying them). */
	function hideUnusedDetailTexts():Void
	{
		for (i in detailTextUsed...detailTextPool.length)
		{
			var txt:FlxText = detailTextPool[i];
			txt.visible = false;
			txt.alpha = 0;
		}
	}

	/** Measures a label once per locale; the old path created and destroyed temp FlxTexts on every selection. */
	function measureLabelWidth(label:String):Float
	{
		var key:String = label + ":";
		if (labelWidthCache.exists(key)) return labelWidthCache.get(key);
		var p:FlxText = new FlxText(0, 0, 0, key, 17);
		p.setFormat(Paths.languageFont(), 17, FlxColor.WHITE, LEFT);
		var w:Float = p.width;
		p.destroy();
		labelWidthCache.set(key, w);
		return w;
	}

	function hideAllDetailTexts():Void
	{
		detailTextUsed = 0;
		hideUnusedDetailTexts();
	}

	/** Destroys old row widgets before a real list rebuild (delete/refresh), cancelling their tweens first. */
	function destroyGroupMembers<T:flixel.FlxBasic>(group:FlxTypedGroup<T>):Void
	{
		for (item in group.members)
		{
			if (item == null) continue;
			FlxTween.cancelTweensOf(item);
			item.destroy();
		}
		group.clear();
	}

	/** Cancels a pending debounced graph draw. */
	function cancelGraphUpdate():Void
	{
		if (graphTimer != null)
		{
			graphTimer.cancel();
			graphTimer = null;
		}
		graphPendingEntry = null;
	}

	function hideGraph():Void
	{
		if (graphTween != null)
		{
			graphTween.cancel();
			graphTween = null;
		}
		graphNote.alpha = 0;
		graphShownFor = null;
	}

	/**
	 * Defers a scatter draw so that holding an arrow or sweeping the mouse across rows does not
	 * rasterise every intermediate entry. The final selection is drawn once the selection settles.
	 */
	function scheduleGraph(e:ScoreEntry):Void
	{
		cancelGraphUpdate();
		if (e == null)
		{
			hideGraph();
			return;
		}
		if (e == graphShownFor) return;

		hideGraph();
		graphPendingEntry = e;
		graphTimer = new FlxTimer().start(GRAPH_DEBOUNCE, function(_)
		{
			graphTimer = null;
			var target:ScoreEntry = graphPendingEntry;
			graphPendingEntry = null;
			if (target == null) return;
			if (curSelected < 0 || curSelected >= entries.length || entries[curSelected] != target) return;
			updateGraph(target);
		});
	}

	override function create()
	{
		super.create();
	}

	function getRatingIconName(entry:ScoreEntry):String
	{
		if (entry == null) return "FALSE";

		var totalNotes:haxe.Int64 = entry.sicks + entry.goods + entry.bads + entry.shits + entry.misses;

		if (totalNotes <= 0)
			return "FALSE";

		var accuracy:Float = entry.ratingPercent;

		if (accuracy >= 1.0)
			return "phi";

		if (accuracy >= 0.95 && entry.misses == 0 && entry.bads == 0 && entry.shits == 0)
			return "fc v";

		if (accuracy >= 0.95 && entry.misses == 0)
			return "v";

		if (accuracy >= 0.9)
			return "v";

		if (accuracy >= 0.8)
			return "s";

		if (accuracy >= 0.7)
			return "a";

		if (accuracy >= 0.6)
			return "b";

		if (accuracy >= 0.4)
			return "c";

		if (accuracy >= 0.2)
			return "f";

		return "false";
	}

	function showRatingIcon(entry:ScoreEntry)
	{
		if (ratingIconTween != null)
			ratingIconTween.cancel();

		try
		{
			var iconName = getRatingIconName(entry);
			var iconPath = 'assets/images/freeplayr/$iconName.png';

			if (Paths.fileExists('images/freeplayr/$iconName.png', IMAGE))
				ratingIcon.loadGraphic(Paths.image('freeplayr/$iconName'));
			else
				ratingIcon.loadGraphic(Paths.image('freeplayr/FALSE'));

			ratingIcon.setGraphicSize(Std.int(ratingIcon.width * 0.5));
			ratingIcon.updateHitbox();
		}
		catch(e:Dynamic)
		{
			TraceManager.error('trace.scoreHistory.loadRatingIcon', 'ScoreHistorySubstate - Failed to load rating icon: {}', [e]);
			ratingIcon.visible = false;
			return;
		}
		ratingIcon.x = detailBG.x + detailBG.width - ratingIcon.width - 40;
		ratingIcon.y = FlxG.height + ratingIcon.height;
		ratingIcon.visible = true;
		ratingIcon.alpha = 1;

		ratingIconTween = FlxTween.tween(ratingIcon, {y: detailBG.y + detailBG.height - ratingIcon.height - 20}, 0.6, {
			ease: FlxEase.backOut,
			onComplete: function(_) {
				ratingIconTween = null;
			}
		});
	}

	function hideRatingIcon()
	{
		if (ratingIconTween != null)
			ratingIconTween.cancel();

		ratingIconTween = FlxTween.tween(ratingIcon, {alpha: 0, y: FlxG.height + ratingIcon.height}, 0.3, {
			ease: FlxEase.quadIn,
			onComplete: function(_) {
				ratingIcon.visible = false;
				ratingIconTween = null;
			}
		});
	}

	function refreshList()
	{
		// clear() only unlinks members; destroy them so repeated refreshes do not strand text/sprites.
		destroyGroupMembers(dateListGroup);
		destroyGroupMembers(rowSubTexts);
		destroyGroupMembers(rowBGGroup);
		destroyGroupMembers(rowIconGroup);
		cancelGraphUpdate();
		hideAllDetailTexts();
		hideGraph();
		lastPaintedSelected = -1;
		cancelDeleteConfirm();

		if (emptyMsg != null)
		{
			remove(emptyMsg);
			emptyMsg = null;
		}

		isEmpty = (entries.length == 0);

		if (isEmpty)
		{
			emptyMsg = new FlxText(0, 280, FlxG.width, Language.get("ScoreHistorySubstate.emptyMsg", "No recorded scores yet"), 20);
			emptyMsg.setFormat(Paths.languageFont(), 20, FlxColor.GRAY, CENTER);
			emptyMsg.alpha = 0;
			add(emptyMsg);
			FlxTween.tween(emptyMsg, {alpha: 1}, 0.3);
			selector.visible = false;
			hideRatingIcon();
			return;
		}

		for (i in 0...entries.length)
		{
			var e = entries[i];
			var dateParts = e.date.split(" ");
			var dateStr = dateParts.length > 1 ? dateParts[0] : e.date;
			var timeStr = dateParts.length > 1 ? dateParts[1] : "";

			// Row background pill
			#if android
			var rowBG = new FlxSprite(30, 0).makeGraphic(360, 52, FlxColor.fromRGBFloat(1, 1, 1, 0.06));
			#else
			var rowBG = new FlxSprite(30, 0).makeGraphic(360, 52, FlxColor.TRANSPARENT);
			FlxSpriteUtil.drawRoundRect(rowBG, 0, 0, 360, 52, 14, 14,
				FlxColor.fromRGBFloat(1, 1, 1, 0.06),
				{thickness: 0, color: FlxColor.TRANSPARENT});
			#end
			rowBG.alpha = 0.45;
			rowBGGroup.add(rowBG);

			var fullText = dateStr + "  " + timeStr + "  -  " + e.score + "pts";
			var dateText = new FlxText(46, 0, 300, fullText, 15);
			dateText.setFormat(Paths.languageFont(), 15, (i == curSelected) ? FlxColor.WHITE : FlxColor.fromRGB(180, 200, 210), LEFT);
			dateText.alpha = 1;
			dateListGroup.add(dateText);

			// Detailed secondary line: accuracy / grade / FC / max combo / misses / replay marker
			var accStr:String = Highscore.floorDecimal(normalizeAccuracy((e.ratingPercent >= 0 ? e.ratingPercent : 0)), 2) + "%";
			var subStr:String = accStr + "  " + e.ratingName;
			if (e.ratingFC != null && e.ratingFC.length > 0)
				subStr += " (" + e.ratingFC + ")";
			subStr += "  " + Language.get("ScoreHistorySubstate.maxCombo", "Max Combo") + " " + e.maxCombo;
			subStr += "  " + Language.get("ScoreHistorySubstate.misses", "Misses") + " " + e.misses;
			if (Allscore.hasReplayData(e))
				subStr += "  ●";

			var subText = new FlxText(46, 24, 300, subStr, 12);
			subText.setFormat(Paths.languageFont(), 12, FlxColor.fromRGB(150, 165, 180), LEFT);
			subText.alpha = 1;
			rowSubTexts.add(subText);

			// Small rating icon on the right edge of the row
			try
			{
				var iconName:String = getRatingIconName(e);
				if (Paths.fileExists('images/freeplayr/$iconName.png', IMAGE))
				{
					var icon = new FlxSprite();
					icon.loadGraphic(Paths.image('freeplayr/$iconName'));
					icon.setGraphicSize(26);
					icon.updateHitbox();
					icon.alpha = 0.55;
					rowIconGroup.add(icon);
				}
			}
			catch (_:Dynamic) {}
		}

		scrollOffset = 0;
		updateListPositions();
		adjustScrollToSelected();
		updateSelectorPosition();
		updateDetails();
		updateSelectionColors();

		// Rows use their final alphas directly. The old entrance pass allocated four tweens per
		// history entry on every refresh, which made large histories visibly hitch.
	}

	function updateListPositions()
	{
		if (isEmpty) return;
		var i = 0;
		for (text in dateListGroup.members)
		{
			var y:Float = listStartY + i * itemHeight - scrollOffset;
			text.y = y;
			if (i < rowSubTexts.members.length) rowSubTexts.members[i].y = y + 25;
			if (i < rowBGGroup.members.length)
			{
				var bg = rowBGGroup.members[i];
				bg.y = y - 3;
			}
			if (i < rowIconGroup.members.length)
			{
				var icon = rowIconGroup.members[i];
				icon.y = y + (itemHeight - icon.height) / 2;
				icon.x = dateListBG.x + dateListBG.width - icon.width - 44;
			}
			i++;
		}
	}

	function adjustScrollToSelected()
	{
		if (isEmpty) return;

		var selectedY = listStartY + curSelected * itemHeight - scrollOffset;
		var minY = listStartY;
		var maxY = listStartY + listVisibleHeight - itemHeight;

		if (selectedY < minY)
			scrollOffset = listStartY + curSelected * itemHeight - minY;
		else if (selectedY > maxY)
			scrollOffset = listStartY + curSelected * itemHeight - maxY;

		var maxScroll = Math.max(0, entries.length * itemHeight - listVisibleHeight);
		scrollOffset = FlxMath.bound(scrollOffset, 0, maxScroll);

		updateListPositions();
	}

	function updateSelectorPosition()
	{
		if (isEmpty || curSelected < 0 || curSelected >= entries.length)
		{
			selector.visible = false;
			return;
		}

		var targetY = listStartY + curSelected * itemHeight - scrollOffset - 3;
		selector.y = FlxMath.lerp(selector.y, targetY, 0.3);
		selector.x = 30;
		selector.visible = true;
	}

	function updateSelectionColors()
	{
		if (isEmpty)
		{
			lastPaintedSelected = -1;
			return;
		}
		var previous:Int = lastPaintedSelected;
		lastPaintedSelected = curSelected;
		if (previous == curSelected) return;
		paintSelectionRow(previous, false);
		paintSelectionRow(curSelected, true);
	}

	function paintSelectionRow(index:Int, selected:Bool):Void
	{
		if (index < 0 || index >= dateListGroup.members.length) return;
		dateListGroup.members[index].color = selected ? FlxColor.WHITE : FlxColor.fromRGB(180, 200, 210);
		if (index < rowSubTexts.members.length)
			rowSubTexts.members[index].color = selected ? FlxColor.fromRGB(220, 235, 250) : FlxColor.fromRGB(150, 165, 180);
		if (index < rowBGGroup.members.length)
			rowBGGroup.members[index].alpha = selected ? 1.0 : 0.45;
		if (index < rowIconGroup.members.length)
			rowIconGroup.members[index].alpha = selected ? 1.0 : 0.55;
	}

	function updateDetails()
	{
		detailTextUsed = 0;
		scoreAnimCompleted = false;
		hideRatingIcon();

		if (isEmpty || curSelected < 0 || curSelected >= entries.length)
		{
			hideAllDetailTexts();
			cancelGraphUpdate();
			hideGraph();
			return;
		}

		var e = entries[curSelected];
		var col1X:Float = 470;
		var col2X:Float = 900;
		var startY:Float = 148;
		var lineH:Float = 22;

		targetScore = e.score;
		targetAccuracy = normalizeAccuracy(e.ratingPercent);
		// Show the saved values immediately. The old count-up restarted from zero on every selection
		// and rewrote two FlxText texts every frame, regenerating their native textures continuously.
		displayedScore = Int64Util.toFloat(targetScore);
		displayedAccuracy = targetAccuracy;

		// ---- Collect label/value pairs per column first (so we can measure label widths) ----
		var rows1:Array<{label:String, value:String, color:FlxColor, size:Int}> = [];
		var rows2:Array<{label:String, value:String, color:FlxColor, size:Int}> = [];

		function mk(label:String, value:String, color:FlxColor, ?size:Int = 17):{label:String, value:String, color:FlxColor, size:Int}
		{
			return {label: label, value: value, color: color, size: size};
		}

		// -- Left column --
		var dateLabel:String = e.date;
		if (Allscore.hasUnknownFolder(e))
			dateLabel += " " + Language.get("ScoreHistorySubstate.legacyFolderUnknown", "(legacy mod unknown)");
		rows1.push(mk(Language.get("ScoreHistorySubstate.date", "Date"), dateLabel, FlxColor.WHITE));
		rows1.push(mk(Language.get("ScoreHistorySubstate.score", "Score"), Std.string(displayedScore), FlxColor.fromRGB(255, 215, 0), 20));
		rows1.push(mk(Language.get("ScoreHistorySubstate.accuracy", "Accuracy"), Highscore.floorDecimal(displayedAccuracy, 2) + '%', FlxColor.WHITE, 18));
		rows1.push(mk(Language.get("ScoreHistorySubstate.rating", "Grade"), e.ratingName, getGradeColor(e.ratingName)));
		rows1.push(mk(Language.get("ScoreHistorySubstate.songRating", "Song Rating"), e.ratingFC, FlxColor.WHITE));
		rows1.push(mk(Language.get("ScoreHistorySubstate.maxCombo", "Max Combo"), Std.string(e.maxCombo), FlxColor.WHITE));

		var replayStatus = Allscore.getReplayStatus(e);
		var hasReplay:Bool = replayStatus.ok;
		var replayLabel:String;
		if (hasReplay)
			replayLabel = Language.get("ScoreHistorySubstate.replayDataYes", "Available");
		else if (replayStatus.reason == "too_large")
			replayLabel = Language.get("ScoreHistorySubstate.replayDataTooLarge", "Too large");
		else if (replayStatus.reason == "missing" || replayStatus.reason == "io_error")
			replayLabel = Language.get("ScoreHistorySubstate.replayDataNo", "Not Available");
		else
			replayLabel = Language.get("ScoreHistorySubstate.replayDataDamaged", "Damaged");
		rows1.push(mk(Language.get("ScoreHistorySubstate.replayData", "Replay"), replayLabel,
			hasReplay ? FlxColor.GREEN : FlxColor.RED));

		// Async judgement: recorded per run in details[31] (older scores have no such field, so the row is
		// skipped instead of guessing from the current setting). It lives in this column because the right
		// one is already full: its judge row alone can wrap to two lines.
		if (e.details != null && e.details.length > 31 && e.details[31] != null)
		{
			var asyncOn:Bool = (e.details[31] == true || Std.string(e.details[31]).toLowerCase() == 'true');
			rows1.push(mk(Language.get("ResultsScreen.asyncJudge", "Async Judge"),
				asyncOn ? Language.get("ScoreHistorySubstate.on", "ON") : Language.get("ScoreHistorySubstate.off", "OFF"),
				asyncOn ? FlxColor.fromRGB(255, 215, 0) : FlxColor.GRAY));
		}

		// -- Right column --
		if (e.marvelouses != null)
			rows2.push(mk(Language.get("ScoreHistorySubstate.marvelouses", "Marvelouses"), Std.string(e.marvelouses), FlxColor.fromRGB(255, 215, 0)));
		rows2.push(mk(Language.get("ScoreHistorySubstate.sicks", "Sicks"), Std.string(e.sicks), FlxColor.fromRGB(0, 255, 255)));
		rows2.push(mk(Language.get("ScoreHistorySubstate.goods", "Goods"), Std.string(e.goods), FlxColor.WHITE));
		rows2.push(mk(Language.get("ScoreHistorySubstate.bads", "Bads"), Std.string(e.bads), FlxColor.GRAY));
		rows2.push(mk(Language.get("ScoreHistorySubstate.shits", "Shits"), Std.string(e.shits), FlxColor.GRAY));
		rows2.push(mk(Language.get("ScoreHistorySubstate.misses", "Misses"), Std.string(e.misses), FlxColor.fromRGB(255, 100, 100)));
		rows2.push(mk(Language.get("ScoreHistorySubstate.songSpeed", "Song Speed"), Std.string(e.songSpeed), FlxColor.fromRGB(200, 200, 200)));
		rows2.push(mk(Language.get("ScoreHistorySubstate.playbackRate", "Playback Rate"), Std.string(e.playbackRate), FlxColor.fromRGB(200, 200, 200)));
		rows2.push(mk(Language.get("ScoreHistorySubstate.songSpeedType", "Speed Type"), e.songSpeedType, FlxColor.fromRGB(200, 200, 200)));

		if (e.details != null && e.details.length >= 24)
		{
			var judgeType:String = (e.details.length > 26 && e.details[26] != null)
				? Std.string(e.details[26])
				: '';
			// Compact layout, same shape as the results screen: "Preset (25/50/70/100) 10f".
			// The old spaced-out form ("25 / 50 / 70 / 100 / 10f") is ~44 chars and wrapped inside this
			// column, drawing its second line on top of the following row.
			var windows:String = "";
			if (e.details.length > 24 && e.details[24] != null)
			{
				var timings:Array<Dynamic> = e.details[24];
				if (timings != null && timings.length >= 4)
				{
					if (judgeType.length == 0)
						judgeType = backend.Ratings.presetNameForTimings([
							Std.parseInt(timings[0]), Std.parseInt(timings[1]),
							Std.parseInt(timings[2]), Std.parseInt(timings[3])
						]);
					// Marvelous window counts only when the rating was enabled for that run
					var marvOn:Bool = (e.details.length > 25 && e.details[25] != null
						&& (e.details[25] == true || Std.string(e.details[25]).toLowerCase() == 'true'));
					if (marvOn)
						windows += Std.string(e.details.length > 30 && e.details[30] != null ? e.details[30] : timings[0]) + "/";
				}
			}
			windows += Std.string(e.details[20]) + "/" + Std.string(e.details[21]) + "/" + Std.string(e.details[22]);
			if (judgeType.length == 0)
				judgeType = Language.get("ScoreHistorySubstate.custom", "Custom");
			// Left column: it has fewer rows and a wider value column than the right one, so the
			// "Preset (25/50/70/100) 10f" string fits (and wraps into a free row if it does not).
			rows1.push(mk(Language.get("ScoreHistorySubstate.judgeWindows", "Judge Type / Win"),
				judgeType + " (" + windows + ") " + Std.string(e.details[23]) + "f", FlxColor.fromRGB(180, 180, 200)));

			// osu! tail judgement: whether this score had it enabled (skipped for old records)
			if (e.details.length > 27 && e.details[27] != null)
			{
				var tailOn:Bool = (e.details[27] == true || Std.string(e.details[27]).toLowerCase() == 'true');
				rows2.push(mk(Language.get("ScoreHistorySubstate.tailJudgement", "Tail Judgement"),
					tailOn ? Language.get("ScoreHistorySubstate.on", "ON") : Language.get("ScoreHistorySubstate.off", "OFF"),
					tailOn ? FlxColor.fromRGB(255, 215, 0) : FlxColor.GRAY));
			}
		}

		// ---- Measure widest label per column (capped so long labels never crush the value column) ----
		var LABEL_CAP:Float = 200;
		var col1LabelW:Float = 0;
		for (r in rows1)
		{
			var w:Float = measureLabelWidth(r.label);
			if (w > col1LabelW) col1LabelW = w;
		}
		if (col1LabelW > LABEL_CAP) col1LabelW = LABEL_CAP;

		var col2LabelW:Float = 0;
		for (r in rows2)
		{
			var w:Float = measureLabelWidth(r.label);
			if (w > col2LabelW) col2LabelW = w;
		}
		if (col2LabelW > LABEL_CAP) col2LabelW = LABEL_CAP;

		var col1ValX:Float = col1X + col1LabelW + 12;
		var col2ValX:Float = col2X + col2LabelW + 12;
		// Guarantee generous value room so long strings (judge windows, speed type) never clip/wrap
		var col1ValW:Float = Math.max(180, Math.min(260, col2X - col1ValX - 24));
		var col2ValW:Float = Math.max(220, Math.min(360, detailBG.x + detailBG.width - col2ValX - 16));

		// ---- Render with spring entrance (long labels wrap to 2 lines so values stay readable) ----
		var gi:Int = 0;
		var y:Float = startY;
		for (r in rows1)
		{
			var labelOver:Bool = measureLabelWidth(r.label) > col1LabelW;
			var lh:Float = labelOver ? lineH * 2 : lineH;

			var labelTxt:FlxText = acquireDetailText();
			labelTxt.visible = true;
			labelTxt.x = col1X;
			labelTxt.y = y;
			labelTxt.text = r.label + ":";
			labelTxt.fieldWidth = col1LabelW + 4;
			labelTxt.wordWrap = labelOver;
			labelTxt.setFormat(Paths.languageFont(), 17, FlxColor.fromRGB(140, 150, 160), LEFT);
			labelTxt.alpha = 1;

			var valTxt:FlxText = acquireDetailText();
			valTxt.visible = true;
			valTxt.x = col1ValX;
			valTxt.y = y;
			valTxt.text = r.value;
			valTxt.fieldWidth = col1ValW;
			// Never wrap a value: this font's line box is ~2.2x its size, so a wrapped second line would be
			// drawn far below the row and over the next one (that was the judge/async collision).
			// Shrink the size until the string fits the column instead.
			valTxt.wordWrap = false;
			valTxt.setFormat(Paths.languageFont(), r.size, r.color, LEFT);
			var rawW:Float = valTxt.textField.textWidth;
			if (rawW > 0 && rawW > valTxt.width - 8)
			{
				var fitSize:Int = Std.int(r.size * (valTxt.width - 8) / rawW);
				if (fitSize < 11) fitSize = 11;
				valTxt.setFormat(Paths.languageFont(), fitSize, r.color, LEFT);
			}
			valTxt.alpha = 1;

			// Keep references for the live score/accuracy counters
			if (gi == 1) scoreText = valTxt;
			if (gi == 2) accuracyText = valTxt;
			y += lh;
			gi++;
		}

		gi = 0;
		y = startY;
		for (r in rows2)
		{
			var labelOver:Bool = measureLabelWidth(r.label) > col2LabelW;
			var lh:Float = labelOver ? lineH * 2 : lineH;

			var labelTxt:FlxText = acquireDetailText();
			labelTxt.visible = true;
			labelTxt.x = col2X;
			labelTxt.y = y;
			labelTxt.text = r.label + ":";
			labelTxt.fieldWidth = col2LabelW + 4;
			labelTxt.wordWrap = labelOver;
			labelTxt.setFormat(Paths.languageFont(), 17, FlxColor.fromRGB(140, 150, 160), LEFT);
			labelTxt.alpha = 1;

			var valTxt:FlxText = acquireDetailText();
			valTxt.visible = true;
			valTxt.x = col2ValX;
			valTxt.y = y;
			valTxt.text = r.value;
			valTxt.fieldWidth = col2ValW;
			valTxt.wordWrap = false;
			valTxt.setFormat(Paths.languageFont(), r.size, r.color, LEFT);
			var rawW2:Float = valTxt.textField.textWidth;
			if (rawW2 > 0 && rawW2 > valTxt.width - 8)
			{
				var fitSize2:Int = Std.int(r.size * (valTxt.width - 8) / rawW2);
				if (fitSize2 < 11) fitSize2 = 11;
				valTxt.setFormat(Paths.languageFont(), fitSize2, r.color, LEFT);
			}
			valTxt.alpha = 1;
			y += lh;
			gi++;
		}

		hideUnusedDetailTexts();
		scheduleGraph(e);
	}

	function updateGraph(e:ScoreEntry)
	{
		if (graphTween != null)
		{
			graphTween.cancel();
			graphTween = null;
		}
		if (e == null || e.details == null || e.details.length < 11)
		{
			hideGraph();
			return;
		}
		var noteTime:Array<Float> = e.details[9];
		var noteMs:Array<Float> = e.details[10];
		var songLen:Float = e.details[2];
		if (noteTime == null || noteMs == null || songLen <= 0)
		{
			hideGraph();
			return;
		}

		var sickWindow = ClientPrefs.data.sickWindow;
		var goodWindow = ClientPrefs.data.goodWindow;
		var badWindow = ClientPrefs.data.badWindow;
		var marvelousWindow = ClientPrefs.data.marvelousWindow;
		var hasMarvelous = ClientPrefs.data.marvelousRatings;
		var safeFrames:Float = ClientPrefs.data.safeFrames;

		if (e.details != null && e.details.length > 24 && e.details[24] != null)
		{
			var recTimings:Array<Dynamic> = e.details[24];
			if (recTimings != null && recTimings.length >= 4)
			{
				marvelousWindow = recTimings[0];
				sickWindow = recTimings[1];
				goodWindow = recTimings[2];
				badWindow = recTimings[3];
			}
		}
		// The graph describes the recorded run, so use its own safe-zone/marvelous flags rather
		// than whatever the player has selected now.
		if (e.details.length > 23 && e.details[23] != null)
		{
			var recSafe:Float = Std.parseFloat(Std.string(e.details[23]));
			if (!Math.isNaN(recSafe) && recSafe > 0) safeFrames = recSafe;
		}
		if (e.details.length > 25 && e.details[25] != null)
			hasMarvelous = (e.details[25] == true || Std.string(e.details[25]).toLowerCase() == 'true');
		var safeZoneOffset:Float = (safeFrames / 60) * 1000;
		if (safeZoneOffset <= 0) safeZoneOffset = 1;

		var drawW:Float = 800;
		var drawH:Float = 140;
		var noteSize:Float = 2.0;
		var moveSize:Float = 0.8;
		var len:Int = Math.floor(Math.min(noteTime.length, noteMs.length));

		try
		{
			// Use OpenFL Shape/Graphics + BitmapData to guarantee a clean canvas each time.
			// FlxSpriteUtil keeps internal state that causes drawings to accumulate across calls.
			if (graphShape == null) graphShape = new Shape();
			var shape:Shape = graphShape;
			var gfx = shape.graphics;
			gfx.clear();

			// Collect dots first so all notes of one colour share a single fill state. Doing
			// beginFill/endFill per dot made the shape command list needlessly expensive.
			graphX.resize(len);
			graphY.resize(len);
			graphColor.resize(len);
			for (i in 0...len)
			{
				var msAbs = Math.abs(noteMs[i]);
				var colorIndex:Int;

				if (hasMarvelous && msAbs <= marvelousWindow)
					colorIndex = 0;
				else if (msAbs <= sickWindow)
					colorIndex = 1;
				else if (msAbs <= goodWindow)
					colorIndex = 2;
				else if (msAbs <= badWindow)
					colorIndex = 3;
				else if (msAbs <= safeZoneOffset)
					colorIndex = 4;
				else
					colorIndex = 5;

				var timeFrac:Float = noteTime[i] / songLen;
				if (timeFrac < 0) timeFrac = 0;
				if (timeFrac > 1) timeFrac = 1;

				var x:Float = drawW * timeFrac;
				var y:Float;

				if (msAbs <= safeZoneOffset)
					y = drawH * 0.5 + drawH * 0.5 * moveSize * (noteMs[i] / safeZoneOffset);
				else
					y = drawH * 0.5 + drawH * 0.5 * 0.9;

				graphX[i] = x;
				graphY[i] = y;
				graphColor[i] = colorIndex;
			}

			var palette:Array<Int> = [0xFFFFD700, 0xFF00FFFF, 0xFF00FF00, 0xFFFF7F00, 0xFFFF5858, 0xFFFF0000];
			for (colorIndex in 0...palette.length)
			{
				var fillStarted:Bool = false;
				for (i in 0...len)
				{
					if (graphColor[i] != colorIndex) continue;
					if (!fillStarted)
					{
						gfx.beginFill(palette[colorIndex]);
						fillStarted = true;
					}
					gfx.drawCircle(graphX[i], graphY[i], noteSize);
				}
				if (fillStarted) gfx.endFill();
			}

			// center line
			gfx.lineStyle(2, 0x7FFFFFFF);
			gfx.moveTo(0, drawH * 0.5);
			gfx.lineTo(drawW, drawH * 0.5);

			if (hasMarvelous && marvelousWindow <= sickWindow)
			{
				gfx.lineStyle(2, 0x7FFFD700);
				var my = drawH * 0.5 + drawH * 0.5 * moveSize * (marvelousWindow / safeZoneOffset);
				gfx.moveTo(0, my);
				gfx.lineTo(drawW, my);
				gfx.moveTo(0, drawH - my);
				gfx.lineTo(drawW, drawH - my);
			}

			// sick window lines
			gfx.lineStyle(2, 0x7F00FFFF);
			var sy = drawH * 0.5 + drawH * 0.5 * moveSize * (sickWindow / safeZoneOffset);
			gfx.moveTo(0, sy);
			gfx.lineTo(drawW, sy);
			gfx.moveTo(0, drawH - sy);
			gfx.lineTo(drawW, drawH - sy);

			// good window lines
			if (sickWindow <= goodWindow)
			{
				gfx.lineStyle(2, 0x7F00FF00);
				var gy = drawH * 0.5 + drawH * 0.5 * moveSize * (goodWindow / safeZoneOffset);
				gfx.moveTo(0, gy);
				gfx.lineTo(drawW, gy);
				gfx.moveTo(0, drawH - gy);
				gfx.lineTo(drawW, drawH - gy);
			}

			// bad window lines
			if (sickWindow <= badWindow || goodWindow <= badWindow)
			{
				gfx.lineStyle(2, 0x7FFF7F00);
				var by = drawH * 0.5 + drawH * 0.5 * moveSize * (badWindow / safeZoneOffset);
				gfx.moveTo(0, by);
				gfx.lineTo(drawW, by);
				gfx.moveTo(0, drawH - by);
				gfx.lineTo(drawW, drawH - by);
			}

			// shit boundary
			gfx.lineStyle(2, 0x7FFF5858);
			var shitY = drawH * 0.5 + drawH * 0.5 * moveSize;
			gfx.moveTo(0, shitY);
			gfx.lineTo(drawW, shitY);
			gfx.moveTo(0, drawH - shitY);
			gfx.lineTo(drawW, drawH - shitY);

			// Redraw into the sprite's existing bitmap. Allocating a new BitmapData and calling
			// loadGraphic() on every selection churned a new FlxGraphic/texture per row, which was
			// the remaining per-selection memory growth. The canvas size never changes.
			var bmp:BitmapData = graphNote.pixels;
			if (bmp == null)
			{
				hideGraph();
				return;
			}
			bmp.lock();
			bmp.fillRect(new Rectangle(0, 0, drawW, drawH), 0x00000000);
			bmp.unlock();
			bmp.draw(shape);
			graphNote.dirty = true;
			graphShownFor = e;
			graphTween = FlxTween.tween(graphNote, {alpha: 1}, 0.25, {
				onComplete: function(_) { graphTween = null; }
			});
		}
		catch(e:Dynamic)
		{
			TraceManager.error('trace.scoreHistory.renderGraph', 'ScoreHistorySubstate - Failed to render graph: {}', [e]);
			hideGraph();
		}
	}

	function normalizeAccuracy(percent:Float):Float
	{
		if (Math.isNaN(percent) || percent < 0) return 0;
		var pct:Float = percent * 100;
		if (pct >= 99.99) return 100;
		return pct;
	}

	function getGradeColor(rating:String):FlxColor
	{
		return switch(rating.toUpperCase())
		{
			case "SFC", "GFC": FlxColor.fromRGB(255, 215, 0);
			case "FC": FlxColor.fromRGB(0, 255, 0);
			case "SDCB", "GSDCB": FlxColor.CYAN;
			case "CLEAR": FlxColor.WHITE;
			default: FlxColor.GRAY;
		}
	}

	function changeSelection(change:Int, playSound:Bool = true)
	{
		if (isEmpty) return;
		if (deleteConfirmPending)
			cancelDeleteConfirm();

		var previousSelected = curSelected;
		curSelected += change;
		if (curSelected < 0) curSelected = entries.length - 1;
		if (curSelected >= entries.length) curSelected = 0;

		if (curSelected == previousSelected) return;

		lastSelected = previousSelected;
		updateSelectionColors();
		adjustScrollToSelected();

		var targetY = listStartY + curSelected * itemHeight - scrollOffset - 3;
		FlxTween.tween(selector, {y: targetY}, 0.35, {ease: FlxEase.backOut});

		updateDetails();
		if (playSound)
			FlxG.sound.play(Paths.sound('scrollMenu'));
	}

	function playReplay(entry:ScoreEntry)
	{
		if (entry == null || entry.songName == null || entry.songName == "") return;

		try
		{
			#if sys
			var replayPath:String = Allscore.prepareReplayFile(entry);
			if (replayPath == null)
			{
				CoolUtil.traceMsg('trace.scoreHistory.playReplay', 'Cannot play replay: replay data is missing or damaged.', []);
				showNotice(getReplayFailureText(Allscore.getReplayStatus(entry).reason));
				return;
			}
			Replay.preparedPath = replayPath;
			#end

			// The stored index is only a snapshot of the old difficulty list. Resolve the chart
			// from the recorded name so reordering custom difficulties cannot load the wrong chart.
			var replayDifficulty:Int = ScoreQueryRules.resolveDifficultyIndex(CoolUtil.difficulties, entry.difficultyName, entry.difficulty);
			PlayState.replayMode = true;
			PlayState.isStoryMode = false;
			PlayState.storyDifficulty = replayDifficulty;
			PauseSubState.entries = Allscore.lightEntryForPlayback(entry);
			var songLowercase:String = Paths.formatToSongPath(entry.songName);
			var poop:String = Highscore.formatSong(songLowercase, replayDifficulty);

			// Locate by the mod folder stored with the score/replay first; old saves have no folder and
			// fall back to the mod directory of the song currently selected in Freeplay.
			var modFolder:String = entry.folder != null ? entry.folder : '';
			var hasFolder:Bool = entry.folder != null;
			if (!hasFolder && FreeplayState.instance != null)
			{
				var songData = FreeplayState.instance.getCurrentSong();
				if (songData != null)
				{
					// modFolder is passed explicitly from WeekData when the list is built and is more
					// reliable than folder (Paths.currentModDirectory at creation time).
					modFolder = (songData.modFolder != null && songData.modFolder.length > 0)
						? songData.modFolder
						: (songData.folder != null ? songData.folder : '');
					hasFolder = true;
				}
			}
			var prevModDir:String = Paths.currentModDirectory;
			if (hasFolder) Paths.currentModDirectory = modFolder;
			Replay.dbgLog('[DEBUG-rpl] playReplay modFolder=' + modFolder);

			try
			{
				PlayState.SONG = Song.loadFromJson(poop, songLowercase);
			}
			catch (e:Dynamic)
			{
				// Missing / damaged chart: report it instead of failing vaguely (a replay needs the local chart)
				Paths.currentModDirectory = prevModDir;
				PlayState.replayMode = false;
				Replay.dbgLog('[DEBUG-rpl] playReplay chart missing/corrupt: ' + Std.string(e));
				CoolUtil.traceMsg('trace.scoreHistory.playReplay', 'Cannot play replay: chart file not found or corrupted ({}).', [poop]);
				showNotice(Language.get("ScoreHistorySubstate.chartMissing", "Chart file not found or damaged"));
				return;
			}
			// prevModDir is intentionally not restored: PlayState still resolves audio/images through that mod folder.
			Replay.dbgLog('[DEBUG-rpl] playReplay loaded song=' + (PlayState.SONG != null ? PlayState.SONG.song : 'NULL'));
			PlayState.changedDifficulty = false;
			restoreBackdrop();
			close();
			Replay.dbgLog('[DEBUG-rpl] playReplay switching to PlayState');
			LoadingState.loadAndSwitchState(new PlayState());
		}
		catch(e:Dynamic)
		{
			Replay.dbgLog('[DEBUG-rpl] playReplay EXCEPTION: ' + Std.string(e));
			TraceManager.error('trace.scoreHistory.playReplay', 'ScoreHistorySubstate - Failed to play replay: {}', [e]);
			showNotice(Language.get("ScoreHistorySubstate.replayUnavailable", "Replay is missing or damaged"));
		}
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		FreeplayState.instance.canInput = false;

		if (!scoreAnimCompleted && scoreText != null && accuracyText != null && !isEmpty)
		{
			scoreAnimCompleted = true;
			if (curSelected >= 0 && curSelected < entries.length)
				showRatingIcon(entries[curSelected]);
		}

		if (!isEmpty && selector.visible)
			updateSelectorPosition();

		if (!isEmpty)
			updateMouseInteraction();

		if (isEmpty)
		{
			if (controls.BACK) exitSubstate();
			return;
		}

		if (controls.BACK)
		{
			if (deleteConfirmPending)
				cancelDeleteConfirm();
			else
			{
				exitSubstate();
				return;
			}
		}

		if (controls.ACCEPT)
		{
			var selected = entries[curSelected];
			if (selected == null) return;
			var replayStatus = Allscore.getReplayStatus(selected);
			var hasReplay:Bool = replayStatus.ok;

			if (hasReplay)
			{
				FlxTween.tween(detailBG, {alpha: 0.8}, 0.1, {
					onComplete: function(_) { FlxTween.tween(detailBG, {alpha: 0.6}, 0.1); }
				});
				new FlxTimer().start(0.2, function(tmr) { playReplay(selected); });
			}
			else
			{
				showNotice(getReplayFailureText(replayStatus.reason));
				var origX = detailBG.x;
				FlxTween.tween(detailBG, {x: origX - 5}, 0.05, {
					onComplete: function(_) {
						FlxTween.tween(detailBG, {x: origX + 5}, 0.05, {
							onComplete: function(_) {
								FlxTween.tween(detailBG, {x: origX}, 0.05);
							}
						});
					}
				});
			}
		}

		if (controls.UI_UP_P) changeSelection(-1);
		if (controls.UI_DOWN_P) changeSelection(1);

		if (controls.RESET #if android || virtualPad.buttonC.justPressed #end)
		{
			if (deleteConfirmPending)
				doDeleteSelected();
			else
				startDeleteConfirm();
		}
	}

	function getRowIndexAt(mx:Float, my:Float):Int
	{
		if (isEmpty || dateListGroup.members.length == 0) return -1;
		var left:Float = dateListBG.x + 8;
		var right:Float = dateListBG.x + dateListBG.width - 8;
		if (mx < left || mx > right) return -1;
		// Rows outside the viewport are cropped by listCam; do not let the padding
		// above/below the list (or an off-screen row) react to clicks.
		if (my < listStartY - 3 || my > listStartY + listVisibleHeight) return -1;

		for (i in 0...dateListGroup.members.length)
		{
			var y:Float = dateListGroup.members[i].y;
			if (my >= y - 4 && my <= y + itemHeight - 4)
				return i;
		}
		return -1;
	}

	function updateMouseInteraction():Void
	{
		if (FlxG.mouse == null) return;

		var cam:flixel.FlxCamera = (substateCam != null) ? substateCam : FlxG.camera;
		var mousePt = FlxG.mouse.getWorldPosition(cam, flixel.math.FlxPoint.get());
		var row:Int = getRowIndexAt(mousePt.x, mousePt.y);
		mousePt.put();

		// Hover auto-select (no sound spam while moving the cursor)
		if (row >= 0 && row != curSelected)
			changeSelection(row - curSelected, false);

		if (FlxG.mouse.justPressed)
		{
			if (row >= 0)
			{
				if (row != curSelected)
					changeSelection(row - curSelected, false);

				// Double-click plays if a replay exists (or shakes the detail card otherwise)
				if (row == curSelected && row == lastClickRow && (FlxG.game.ticks - lastClickTick) < 400)
				{
					var selected = entries[curSelected];
					if (selected != null)
					{
						var status = Allscore.getReplayStatus(selected);
						if (status.ok)
							playReplay(selected);
						else
						{
							showNotice(getReplayFailureText(status.reason));
							var origX = detailBG.x;
							FlxTween.tween(detailBG, {x: origX - 5}, 0.05, {
								onComplete: function(_)
								{
									FlxTween.tween(detailBG, {x: origX + 5}, 0.05, {
										onComplete: function(_)
										{
											FlxTween.tween(detailBG, {x: origX}, 0.05);
										}
									});
								}
							});
						}
					}
					lastClickRow = -1;
				}
				else
				{
					lastClickRow = row;
					lastClickTick = FlxG.game.ticks;
				}
			}
		}
	}

	function startDeleteConfirm():Void
	{
		if (deleteConfirmPending) return;
		deleteConfirmPending = true;
		if (deleteConfirmTxt != null)
		{
			deleteConfirmTxt.text = Language.get("ScoreHistorySubstate.deleteConfirm",
				"Press RESET again to confirm delete  |  ESC to cancel");
			deleteConfirmTxt.visible = true;
		}
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
		if (deleteConfirmTimer != null) deleteConfirmTimer.cancel();
		deleteConfirmTimer = new FlxTimer().start(2.5, function(_) cancelDeleteConfirm());
	}

	/** Player-facing text for a failed replay open; oversize keeps the file and must say so. */
	function getReplayFailureText(reason:String):String
	{
		if (reason == "too_large")
			return Language.get("ScoreHistorySubstate.replayTooLargeNotice",
				"Replay is too large for built-in playback; the file was kept");
		return Language.get("ScoreHistorySubstate.replayUnavailable", "Replay is missing or damaged");
	}

	/** Transient player-visible failure status (never a silent log-only failure). */
	function showNotice(text:String, ?color:FlxColor):Void
	{
		if (noticeTxt == null) return;
		if (noticeTimer != null)
		{
			noticeTimer.cancel();
			noticeTimer = null;
		}
		noticeTxt.text = text;
		noticeTxt.color = color != null ? color : FlxColor.fromRGB(255, 110, 110);
		noticeTxt.visible = true;
		noticeTimer = new FlxTimer().start(2.2, function(_)
		{
			if (noticeTxt != null) noticeTxt.visible = false;
			noticeTimer = null;
		});
	}

	function cancelDeleteConfirm():Void
	{
		deleteConfirmPending = false;
		if (deleteConfirmTimer != null)
		{
			deleteConfirmTimer.cancel();
			deleteConfirmTimer = null;
		}
		if (deleteConfirmTxt != null)
			deleteConfirmTxt.visible = false;
	}

	function doDeleteSelected():Void
	{
		cancelDeleteConfirm();
		FlxG.sound.play(Paths.sound('cancelMenu'));
		var selected:ScoreEntry = (curSelected >= 0 && curSelected < entries.length) ? entries[curSelected] : null;
		if (selected != null && selected.filePath != null && selected.filePath.length > 0)
		{
			// A successful delete only removes this one file; no need to re-read/decrypt every
			// remaining replay in the directory just to refresh the list.
			if (Allscore.deleteEntryByFilePath(selected.filePath)) entries.splice(curSelected, 1);
			else entries = Allscore.getHistory(songName, difficulty, folderFilter, difficultyName);
		}
		else
		{
			Allscore.deleteEntry(songName, difficulty, curSelected, folderFilter, difficultyName);
			entries = Allscore.getHistory(songName, difficulty, folderFilter, difficultyName);
		}

		if (entries.length == 0) curSelected = 0;
		else
		{
			if (curSelected >= entries.length) curSelected = entries.length - 1;
			if (curSelected < 0) curSelected = 0;
		}
		refreshList();
	}

	function exitSubstate()
	{
		FlxTween.tween(titleTxt, {alpha: 0}, 0.2);
		FlxTween.tween(dateListBG, {alpha: 0}, 0.2);
		FlxTween.tween(detailBG, {alpha: 0}, 0.2);
		FlxTween.tween(graphBG, {alpha: 0}, 0.2);
		FlxTween.tween(graphNote, {alpha: 0}, 0.15);
		FlxTween.tween(selector, {alpha: 0}, 0.2);
		FlxTween.tween(ratingIcon, {alpha: 0}, 0.2);

		for (item in dateListGroup.members)
			FlxTween.tween(item, {alpha: 0}, 0.15);
		for (item in rowSubTexts.members)
			FlxTween.tween(item, {alpha: 0}, 0.15);
		for (item in rowBGGroup.members)
			FlxTween.tween(item, {alpha: 0}, 0.15);
		for (item in rowIconGroup.members)
			FlxTween.tween(item, {alpha: 0}, 0.15);
		for (item in detailGroup.members)
			FlxTween.tween(item, {alpha: 0}, 0.15);

		new FlxTimer().start(0.2, function(tmr) {
			restoreBackdrop();
			close();
			FreeplayState.instance.canInput = true;
		});
		FlxG.sound.play(Paths.sound('cancelMenu'), 1);
	}

	function restoreBackdrop():Void
	{
		if (backdropCam != null)
			backdropCam.filters = prevCamFilters;
	}

	override function destroy():Void
	{
		cancelGraphUpdate();
		hideGraph();
		if (ratingIconTween != null)
		{
			ratingIconTween.cancel();
			ratingIconTween = null;
		}
		if (deleteConfirmTimer != null)
		{
			deleteConfirmTimer.cancel();
			deleteConfirmTimer = null;
		}
		if (noticeTimer != null)
		{
			noticeTimer.cancel();
			noticeTimer = null;
		}
		restoreBackdrop();
		if (listCam != null && FlxG.cameras.list.indexOf(listCam) != -1)
			FlxG.cameras.remove(listCam, true);
		listCam = null;
		if (substateCam != null)
		{
			FlxG.cameras.remove(substateCam, true);
			substateCam = null;
		}
		super.destroy();
	}
}
