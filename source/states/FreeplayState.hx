package states;

import backend.seiun.ui.*;
import substates.ResetScoreSubState;
import substates.GameplayChangersSubstate;
import substates.ScoreHistorySubstate;
import substates.ModSelectSubstate;

import flixel.ui.FlxBar;
#if ONLINE_ALLOWED
// Only the `LockInSprite`/`Heart` helpers added at the bottom of this file under
// ONLINE_ALLOWED need this type; importing it inside the guard keeps the macro-off
// module imports (and therefore the macro-off build) unchanged.
import flixel.system.FlxAssets.FlxGraphicAsset;
// Needed for online song selection sync and for returning to the room from Freeplay.
import online.GameClient;
#end
import flixel.effects.FlxFlicker;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.FlxCamera;
#if cpp
import Discord.DiscordClient;
#end
import editors.ChartingState;
import flash.text.TextField;
import flixel.addons.display.FlxGridOverlay;
import flixel.addons.transition.FlxTransitionableState;
import lime.utils.Assets;
import flixel.system.FlxSound;
import flixel.util.FlxTimer;
import openfl.utils.Assets as OpenFlAssets;
import WeekData;
import mohong.TraceManager;
import flixel.input.keyboard.FlxKey;
#if MODS_ALLOWED
import sys.FileSystem;
#end

using StringTools;

class FreeplayState extends SeiunMenuState
{
	public static var instance:FreeplayState = null;
	public var songs:Array<SongMetadata> = [];
	public var playingMusic:Bool = false;
	public var paused:Bool = false;
	public var curTime:Float = 0;
	public var previewSongTxt:FlxText;
	public var previewTimeTxt:FlxText;
	public var progressBar:FlxBar;
	public var confirmTween:FlxTween;
	public var canInput:Bool = true; 
	public var previewBG:FlxSprite;
	public var previewGroup:FlxTypedGroup<FlxSprite>;
	public var previewExiting:Bool = false;
	public var wasVisible:Map<FlxSprite, Bool> = new Map(); 
	public var playbackRate:Float = 1.0;
	public var selector:FlxText;
	/** The ">" marker that follows the highlighted song row. */
	var selCursor:Alphabet;
	/** Free-running clock for the cursor's bob (stops when the state is paused). */
	var uiTime:Float = 0;
	public static var curSelected:Int = 0;
	public static var vocals:FlxSound = null;
	public var currentsongname:String = "";
	public var curDifficulty:Int = -1;
	public static var lastDifficultyName:String = '';
	public var scoreBG:FlxSprite;
	public var scoreText:FlxText;
	public var diffText:FlxText;
	/** Multi-file (segmented) chart state of the selected song; see ChartParts. */
	public var multiFileText:FlxText;
	public var lerpScore:haxe.Int64 = 0;
	public var lerpRating:Float = 0;
	public var intendedScore:haxe.Int64 = 0;
	public var intendedRating:Float = 0;
	
	public var grpSongs:FlxTypedGroup<Alphabet>;

	/**
	 * Sparse visual-index -> row bindings. Only the rows that can be on screen exist
	 * (2*ROW_WINDOW+1 at most); they are bound when an index scrolls into the window and
	 * recycled when it leaves. Building one Alphabet + one HealthIcon per song was the
	 * reason entering Freeplay took seconds with many mods: every icon decodes a PNG and
	 * every Alphabet builds one sprite per letter.
	 */
	var rowAt:Array<Alphabet> = [];
	var iconAt:Array<HealthIcon> = [];
	var rowPool:Array<Alphabet> = [];
	var iconPool:Array<HealthIcon> = [];

	/** Dev probe accumulators (see FreeplayProbe); free in a normal build. */
	public var probeAlphabetMs:Float = 0;
	public var probeIconMs:Float = 0;
	public var probeIconChanges:Int = 0;

	/**
	 * Row the selection look was last applied to (-1 = a freshly built list needs a
	 * full re-seat). It is what lets changeSelection() touch only the two rows that
	 * actually changed instead of re-tweening the whole song list on every key press.
	 */
	var syncedSelection:Int = -1;

	/**
	 * Rows further than this from the selection are parked: they keep their target
	 * position so they stay laid out, but stop updating their letters and stop
	 * drawing. Only about 2*ROW_WINDOW rows are ever on screen, so a list of several
	 * hundred songs no longer updates thousands of sprites every frame.
	 */
	static inline var ROW_WINDOW:Int = 8;

	/** Last values written into the HUD string; see the score update in update(). */
	var shownScore:haxe.Int64 = 0;
	var shownRating:Float = 0;
	var shownScoreInitialised:Bool = false;

	public var bg:FlxSprite;
	public var intendedColor:Int;
	public var colorTween:FlxTween;
	public var mouseOverlapIndex:Int = -1;
	
	private var curPlaying:Bool = false;
	private var holdTime:Float = 0;
	private var instPlaying:Int = -1;

	var autoPreviewNext:Bool = false;
	var autoMusicActive:Bool = false;
	var holdingNav:Bool = false;
	var holdStartSelected:Int = -1;
	var autoMusicSong:String = '';
	var autoMusicTimer:FlxTimer = null;

	// 新增：错误提示相关变量
	public var missingTextBG:FlxSprite;
	public var missingText:FlxText;
	public var isShowingError:Bool = false;

	// === NEW: Mod folder filtering ===
	public static inline var ALL_FILTER:String = '__ALL__'; // Sentinel for "show all songs"
	public var modList:Array<String> = [];        // Unique mod folders (sorted, vanilla first, ALL_FILTER first)
	public var filteredSongIndices:Array<Int> = []; // Maps visual index → songs array index
	static var curSelectedMod:Int = 0;            // Persists across state recreations
	static var lastSelectedModFolder:String = ALL_FILTER;  // Folder name for restoring after state rebuild; starts at "All"
	var modFilterText:FlxText;                    // Shows current filter name

	override function create()
	{
		FreeplayProbe.begin();
		Paths.clearStoredMemory();
		Paths.clearUnusedMemory();
		FreeplayProbe.mark('clearMemory');
		instance = this;
		persistentUpdate = true;
		PlayState.isStoryMode = false;
		WeekData.reloadWeekFiles(false);
		FreeplayProbe.mark('reloadWeekFiles');
		FreeplayProbe.value('weeks', WeekData.weeksList.length);
		#if (sys && MODS_ALLOWED)
		FreeplayProbe.value('weekCacheHits', WeekData.weekCacheHits);
		FreeplayProbe.value('weekCacheMisses', WeekData.weekCacheMisses);
		#end
		FlxG.mouse.visible = true;
		#if cpp
		// Updating Discord Rich Presence
		DiscordClient.changePresence("In the Menus", null);
		#end

		for (i in 0...WeekData.weeksList.length) {
			if(weekIsLocked(WeekData.weeksList[i])) continue;

			var leWeek:WeekData = WeekData.weeksLoaded.get(WeekData.weeksList[i]);
			var leSongs:Array<String> = [];
			var leChars:Array<String> = [];

			for (j in 0...leWeek.songs.length)
			{
				leSongs.push(leWeek.songs[j][0]);
				leChars.push(leWeek.songs[j][1]);
			}

			WeekData.setDirectoryFromWeek(leWeek);
			for (song in leWeek.songs)
			{
				var colors:Array<Int> = song[2];
				if(colors == null || colors.length < 3)
				{
					colors = [146, 113, 253];
				}
				// Pass the week's mod folder to identify which mod this song belongs to
				var weekModFolder:String = (leWeek.folder != null && leWeek.folder.length > 0) ? leWeek.folder : '';
				addSong(song[0], i, song[1], FlxColor.fromRGB(colors[0], colors[1], colors[2]), weekModFolder);
			}
		}
		// The globally active mod (selected via MainMenuState's ModSelectSubstate)
		// always determines asset loading.  Freeplay's own mod filter is only
		// for song display — it does NOT change which mod's assets are used.
		// However, if the Freeplay filter is set to a specific mod folder, we
		// must point Paths.currentModDirectory there so PlayState can resolve
		// the mod's audio/images when the user enters a song.
		Paths.currentModDirectory = MainMenuState.selectedModFolder;
		FreeplayProbe.mark('collectSongs');
		FreeplayProbe.value('songs', songs.length);
		var probeSongFolder:String = '';
		var probeSongName:String = '';
		for (s in songs)
		{
			if (s.songName == 'ProbeDupSong')
			{
				probeSongName = s.songName;
				probeSongFolder = s.folder;
			}
		}
		if (probeSongName.length > 0)
			FreeplayProbe.value('probeDupSongFolder', probeSongFolder);
		#if MODS_ALLOWED
		// The diagnostics below touch the filesystem (folder scan + one exists() per song
		// folder). Only do that when the probe is active: a normal run should not pay for
		// dev instrumentation on every Freeplay entry.
		if (FreeplayProbe.enabled)
		{
		FreeplayProbe.value('modRoots', backend.ModRoots.rootCount());
		FreeplayProbe.value('modRootPaths', backend.ModRoots.allRoots().join(';'));
		var modKeys:Array<String> = backend.ModRoots.getFolders();
		FreeplayProbe.value('modKeys', modKeys.length);
		var dupKeys:Int = 0;
		var dupSample:String = '';
		for (k in modKeys)
		{
			if (k.indexOf(' [') > 0)
			{
				dupKeys++;
				if (dupSample.length == 0) dupSample = k;
			}
		}
		FreeplayProbe.value('dupModKeys', dupKeys);
		if (dupSample.length > 0) FreeplayProbe.value('dupModSample', dupSample);
		var extraFolders:Map<String, Bool> = new Map();
		for (song in songs)
		{
			var f:String = song.folder;
			if (f != null && f.length > 0 && backend.ModRoots.rootForFolder(f) > 0)
				extraFolders.set(f, true);
		}
		var extraCount:Int = 0;
		for (key in extraFolders.keys()) extraCount++;
		FreeplayProbe.value('extraRootFolders', extraCount);
		var modSongs:Int = 0;
		var folderSet:Map<String, Bool> = new Map();
		for (song in songs)
		{
			var f:String = song.folder;
			if (f != null && f.length > 0) { modSongs++; folderSet.set(f, true); }
		}
		var folderCount:Int = 0;
		for (key in folderSet.keys()) folderCount++;
		FreeplayProbe.value('modSongs', modSongs);
		FreeplayProbe.value('songFolders', folderCount);
		#if sys
		var badFolders:Int = 0;
		for (key in folderSet.keys())
		{
			if (!sys.FileSystem.exists(backend.ModRoots.pathForFolder(key))) badFolders++;
		}
		FreeplayProbe.value('badFolders', badFolders);
		#end
		}
		#end

		// === Build mod folder list and restore last selected mod ===
		buildModList();
		FreeplayProbe.mark('buildModList');
		FlxG.keys.preventDefaultKeys.remove(TAB);

		// Apply the restored filter: for ALL_FILTER keep the MainMenu mod,
		// for a specific mod switch to it.
		if (curSelectedMod >= 0 && curSelectedMod < modList.length)
		{
			var selMod:String = modList[curSelectedMod];
			if (selMod != ALL_FILTER) Paths.currentModDirectory = selMod;
		}

		/*		//KIND OF BROKEN NOW AND ALSO PRETTY USELESS//

		var initSonglist = CoolUtil.coolTextFile(Paths.txt('freeplaySonglist'));
		for (i in 0...initSonglist.length)
		{
			if(initSonglist[i] != null && initSonglist[i].length > 0) {
				var songArray:Array<String> = initSonglist[i].split(":");
				addSong(songArray[0], 0, songArray[1], Std.parseInt(songArray[2]));
			}
		}*/

		bg = new FlxSprite().loadGraphic(Paths.image('menuDesat'));
		bg.antialiasing = ClientPrefs.data.globalAntialiasing;
		add(bg);
		bg.screenCenter();

		grpSongs = new FlxTypedGroup<Alphabet>();
		add(grpSongs);

		// The ">" cursor that sits left of the selected song. (The vanilla field was
		// declared but never created in 0.6.3, so it silently disappeared; this brings
		// it back and keeps it glued to the highlighted row.)
		selCursor = new Alphabet(0, 0, '>', true);
		selCursor.visible = false;
		add(selCursor);

		previewGroup = new FlxTypedGroup<FlxSprite>();

		previewBG = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.BLACK);
		previewBG.alpha = 0;
		previewGroup.add(previewBG);

		previewSongTxt = new FlxText(0, 0, FlxG.width, "", 44);
		previewSongTxt.setFormat(Paths.languageFont(), 44, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		previewSongTxt.borderSize = 3;
		previewSongTxt.scrollFactor.set();
		previewSongTxt.alpha = 0;
		previewGroup.add(previewSongTxt);

		previewTimeTxt = new FlxText(0, 0, FlxG.width, "", 22);
		previewTimeTxt.setFormat(Paths.languageFont(), 22, 0xFFFFE9F5, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		previewTimeTxt.borderSize = 2;
		previewTimeTxt.scrollFactor.set();
		previewTimeTxt.alpha = 0;
		previewGroup.add(previewTimeTxt);

		progressBar = new FlxBar(0, 0, LEFT_TO_RIGHT, Std.int(FlxG.width * 0.55), 18, null, "", 0, 100, true);
		progressBar.createFilledBar(0xFF1E1B2E, 0xFFFD719B);
		progressBar.scrollFactor.set();
		progressBar.alpha = 0;
		previewGroup.add(progressBar);

		previewGroup.visible = false;
		add(previewGroup);

		// === Create mod filter header bar ===
		createModFilterUI();
		FreeplayProbe.mark('filterUI');

		// === Only create song items for the currently selected mod folder ===
		rebuildFilteredSongs();
		FreeplayProbe.mark('buildRows');
		FreeplayProbe.value('rows', boundRowCount());
		FreeplayProbe.value('filteredSongs', filteredSongIndices.length);
		WeekData.setDirectoryFromWeek();

		// Sync the asset directory with Freeplay's own mod filter.
		// This ensures PlayState loads the correct mod resources without touching
		// MainMenuState.selectedModFolder (the "fully loaded mod").
		// NOTE: must be placed AFTER WeekData.setDirectoryFromWeek() which resets to "".
		if (curSelectedMod >= 0 && curSelectedMod < modList.length)
		{
			var selMod:String = modList[curSelectedMod];
			if (selMod != ALL_FILTER) Paths.currentModDirectory = selMod;
		}

		// Always reload background and menu music from the (possibly updated) directory.
		// This also cleanly replaces any music started by PlayStateResultsSubstate / PauseSubState
		// before switching back here, so there is no one-frame "vanilla music" artifact.
		bg.loadGraphic(Paths.image('menuDesat'));
		bg.screenCenter();
		bg.antialiasing = ClientPrefs.data.globalAntialiasing;
		SeiunMenuState.ensureMenuMusic(1);

		scoreText = new FlxText(FlxG.width * 0.7, 5, 0, "", 32);
		scoreText.setFormat(Paths.languageFont(), 32, FlxColor.WHITE, RIGHT);

		scoreBG = new FlxSprite(scoreText.x - 6, 0).makeGraphic(1, 66, 0xFF000000);
		scoreBG.alpha = 0.6;
		add(scoreBG);

		diffText = new FlxText(scoreText.x, scoreText.y + 36, 0, "", 24);
		diffText.font = Paths.font("vcr.ttf"); 
		add(diffText);

		// Which multi-file mode this song will load with, toggled in place with M (PC) / the
		// on-screen D button (Android). Screen-wide and right aligned, so neither a long localised
		// label nor the key hint can leave the screen; see updateMultiFileText().
		// Paths.languageFont(), not vcr.ttf: the label is localised, and vcrcn (the Chinese font the
		// language files select through their "ttf" key) is what carries the CJK glyphs.
		multiFileText = new FlxText(6, diffText.y + 28, FlxG.width - 12, "", 18);
		multiFileText.setFormat(Paths.languageFont(), 18, FlxColor.WHITE, RIGHT);
		multiFileText.alpha = 0.75;
		add(multiFileText);

		add(scoreText);

		missingTextBG = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.BLACK);
		missingTextBG.alpha = 0.6;
		missingTextBG.visible = false;
		add(missingTextBG);
		
		missingText = new FlxText(50, 0, FlxG.width - 100, '', 24);
		missingText.setFormat(Paths.font("vcr.ttf"), 24, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		missingText.scrollFactor.set();
		missingText.visible = false;
		add(missingText);

		if(curSelected >= filteredSongIndices.length) curSelected = 0;
		var initSong = getCurrentSong();
		if(initSong != null) {
			bg.color = initSong.color;
			intendedColor = bg.color;
		}


		if(lastDifficultyName == '')
		{
			lastDifficultyName = CoolUtil.defaultDifficulty;
		}

		curDifficulty = Math.round(Math.max(0, CoolUtil.defaultDifficulties.indexOf(lastDifficultyName)));
		
		changeSelection();
		changeDiff();


		#if PRELOAD_ALL
		// Auto-play the selected song's BGM after the menu settles in
		if (ClientPrefs.data.freeplayAutoPreview)
			new FlxTimer().start(1.1, function(tmr:FlxTimer)
			{
				if (ClientPrefs.data.freeplayAutoPreview && !playingMusic && !paused && canInput)
					startAutoMusic();
			});
		#end

		var swag:Alphabet = new Alphabet(1, 0, "swag");

		// JUST DOIN THIS SHIT FOR TESTING!!!
		/* 
			var md:String = Markdown.markdownToHtml(Assets.getText('CHANGELOG.md'));

			var texFel:TextField = new TextField();
			texFel.width = FlxG.width;
			texFel.height = FlxG.height;
			// texFel.
			texFel.htmlText = md;

			FlxG.stage.addChild(texFel);

			// scoreText.textField.htmlText = md;

			trace(md);
		 */

		var textBG:FlxSprite = new FlxSprite(0, FlxG.height - 26).makeGraphic(FlxG.width, 26, 0xFF000000);
		textBG.alpha = 0.6;
		add(textBG);


		#if PRELOAD_ALL
		var leText:String = ClientPrefs.touchUIEnabled()
			? Language.get("FreeplayState.leText.android", "Press X to listen to the Song / Press C to open the Gameplay Changers Menu / Press Y to Reset your Score and Accuracy. / Press V to view the Score History.")
			: Language.get("FreeplayState.leText", "Press SPACE to listen to the Song / Press CTRL to open the Gameplay Changers Menu / Press RESET to Reset your Score and Accuracy. / Press H to view the Score History.");
		var size:Int = 16;

		#else
		var leText:String = ClientPrefs.touchUIEnabled()
			? Language.get("FreeplayState.leText.NOTRELOAD_ALL.android", "Press C to open the Gameplay Changers Menu / Press Y to Reset your Score and Accuracy. / Press V to view the Score History.")
			: Language.get("FreeplayState.leText.NOTRELOAD_ALL", "Press CTRL to open the Gameplay Changers Menu / Press RESET to Reset your Score and Accuracy. / Press H to view the Score History.");
		var size:Int = 18;

		#end
		var text:FlxText = new FlxText(textBG.x, textBG.y + 4, FlxG.width, leText, size);
		text.setFormat(Paths.languageFont(), size, FlxColor.WHITE, RIGHT);
		text.scrollFactor.set();
		add(text);
		#if (TOUCH_CONTROLS || desktop)
		addVirtualPad(LEFT_FULL, A_B_C_V_X_Y_D);
		#end
		super.create();

		#if LUA_ALLOWED
		initLuaScripts();
		setOnLuas('controls', controls);
		setOnLuas('state', this);
		callOnLuas('onCreatePost', []);
		#end
		FreeplayProbe.runUiProbe();
		FreeplayProbe.runStress(this);
		FreeplayProbe.finish();
	}


	override function closeSubState() {
		if (pendingModIndex >= 0)
		{
			applyPendingModSelection();
		}
		changeSelection(0, false);
		persistentUpdate = true;
		canInput = true;
		#if (TOUCH_CONTROLS || desktop)
		removeVirtualPad();
		addVirtualPad(LEFT_FULL, A_B_C_V_X_Y_D);
		#end
		super.closeSubState();
	}

	public function addSong(songName:String, weekNum:Int, songCharacter:String, color:Int, ?modFolder:String = '')
	{
		songs.push(new SongMetadata(songName, weekNum, songCharacter, color, modFolder));
	}

	// === NEW: Mod folder filtering functions ===

	/** Get the real songs[] index for the currently selected filtered item */
	function getRealSelectedIndex():Int
	{
		if (filteredSongIndices.length == 0) return -1;
		if (curSelected < 0 || curSelected >= filteredSongIndices.length) return -1;
		return filteredSongIndices[curSelected];
	}

	/** Get the current SongMetadata from the filtered list */
	public function getCurrentSong():SongMetadata
	{
		var idx = getRealSelectedIndex();
		return (idx >= 0) ? songs[idx] : null;
	}

	function buildModList()
	{
		modList = [];
		// "All Songs" filter goes first
		modList.push(ALL_FILTER);
		for (song in songs)
		{
			var mf:String = (song.modFolder != null && song.modFolder.length > 0) ? song.modFolder : '';
			if (!modList.contains(mf))
				modList.push(mf);
		}
		// Sort the non-sentinel entries: vanilla first, then alphabetically
		var tail:Array<String> = modList.filter(function(v) return v != ALL_FILTER);
		tail.sort(function(a, b) {
			if (a == '') return -1;
			if (b == '') return 1;
			return (a < b) ? -1 : ((a > b) ? 1 : 0);
		});
		modList = [ALL_FILTER].concat(tail);

		// Restore previously selected mod:
		// - If lastSelectedModFolder is ALL_FILTER (initial/default), stay on "All" (index 0).
		// - Otherwise try to restore the exact folder the user picked (including '' for Vanilla).
		curSelectedMod = 0;
		if (lastSelectedModFolder != ALL_FILTER)
		{
			var idx = modList.indexOf(lastSelectedModFolder);
			if (idx >= 0) curSelectedMod = idx;
		}
		if (curSelectedMod >= modList.length) curSelectedMod = 0;
	}

	function createModFilterUI()
	{
		// Current filter name (top-left)
		modFilterText = new FlxText(10, 10, 0, '', 20);
		modFilterText.setFormat(Paths.languageFont(), 20, FlxColor.WHITE, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		modFilterText.borderSize = 1.5;
		modFilterText.scrollFactor.set();
		add(modFilterText);

		// Small hint for mod switching
		var hint = new FlxText(FlxG.width - 5, FlxG.height - 50, 0,
			ClientPrefs.touchUIEnabled()
				? Language.get('Mod.hint.android', '[G] Switch Mod')
				: Language.get('Mod.hint', '[TAB] Switch Mod'),
			16);
		hint.setFormat(Paths.languageFont(), 16, FlxColor.WHITE, RIGHT);
		hint.alpha = 0.5;
		hint.x = FlxG.width - hint.width - 10;
		add(hint);
	}

	function refreshModFilterUI()
	{
		updateModFilterText();
	}

	// Pending mod switch (set by substate callback, applied in closeSubState)
	var pendingModIndex:Int = -1;

	function openModSelect()
	{
		// Stop preview if playing
		if (playingMusic) stopPreview();

		pendingModIndex = -1;
		persistentUpdate = false;
		var substate = new ModSelectSubstate(
			modList,
			curSelectedMod,
			function(newModIndex:Int) {
				pendingModIndex = newModIndex;
			},
			function() {
				// Cancel - do nothing
			}
		);
		// Freeplay 的模组切换仅用于过滤歌曲列表，不涉及游戏重启，隐藏重启警告
		substate.suppressRestartWarning = true;
		openSubState(substate);
	}

	function applyPendingModSelection()
	{
		if (pendingModIndex < 0 || pendingModIndex >= modList.length || pendingModIndex == curSelectedMod)
		{
			pendingModIndex = -1;
			return;
		}

		curSelectedMod = pendingModIndex;
		lastSelectedModFolder = modList[curSelectedMod]; // Save for next state creation
		pendingModIndex = -1;
		curSelected = 0;
		holdTime = 0;

		// When the user picks a different mod filter via TAB, switch asset
		// loading to that mod so background, character icons, menu music etc.
		// resolve correctly.  This does NOT affect the "fully loaded mod"
		// selected in MainMenuState — that one controls TitleState, window
		// title/icon and other global aspects.
		var modFolder:String = modList[curSelectedMod];
		if (modFolder == ALL_FILTER)
		{
			// "All" filter — keep MainMenu's active mod for asset loading
			Paths.currentModDirectory = MainMenuState.selectedModFolder;
		}
		else
		{
			Paths.currentModDirectory = modFolder;
		}

		// Reload background image from the (possibly new) mod — for ALL_FILTER
		// this stays on MainMenu's mod so the background is consistent.
		bg.loadGraphic(Paths.image('menuDesat'));
		bg.screenCenter();
		bg.antialiasing = ClientPrefs.data.globalAntialiasing;

		// Rebuild song list with the new mod's songs
		rebuildFilteredSongs();
		changeSelection(0, false);
		changeDiff();

		#if PRELOAD_ALL
		// Reload music: auto BGM follows the new selection, otherwise menu music
		if (ClientPrefs.data.freeplayAutoPreview && !playingMusic && !paused)
			scheduleAutoMusic(0.1);
		else
			SeiunMenuState.playMenuMusic(1);
		#else
		SeiunMenuState.playMenuMusic(1);
		#end

		FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
	}

	// ───────────────────────────── Row virtualization ─────────────────────────────

	/** Row bound to a visual index, or null when that index is outside the window. */
	public function getRow(visualIndex:Int):Alphabet
	{
		if (visualIndex < 0 || visualIndex >= rowAt.length) return null;
		return rowAt[visualIndex];
	}

	/** Health icon bound to a visual index, or null when outside the window. */
	public function getRowIcon(visualIndex:Int):HealthIcon
	{
		if (visualIndex < 0 || visualIndex >= iconAt.length) return null;
		return iconAt[visualIndex];
	}

	public function boundRowCount():Int
	{
		var n:Int = 0;
		for (row in rowAt) if (row != null) n++;
		return n;
	}

	function rebuildFilteredSongs()
	{
		// Recycle every row instead of destroying it: switching the mod filter then costs
		// the same handful of rows as scrolling, not a full rebuild.
		parkAllRows();
		mouseOverlapIndex = -1; // Reset mouse tracking to prevent stale index crash
		syncedSelection = -1;   // the new rows need a full selection re-seat


		// Build filtered indices
		var currentModFolder:String = modList[curSelectedMod];
		var isAllFilter:Bool = (currentModFolder == ALL_FILTER);
		filteredSongIndices = [];
		for (i in 0...songs.length)
		{
			if (isAllFilter)
			{
				filteredSongIndices.push(i); // Show ALL songs
			}
			else
			{
				var mf:String = (songs[i].modFolder != null && songs[i].modFolder.length > 0) ? songs[i].modFolder : '';
				if (mf == currentModFolder)
					filteredSongIndices.push(i);
			}
		}

		rowAt = [];
		iconAt = [];
		for (i in 0...filteredSongIndices.length)
		{
			rowAt.push(null);
			iconAt.push(null);
		}

		if (filteredSongIndices.length > 0)
		{
			if (curSelected >= filteredSongIndices.length) curSelected = filteredSongIndices.length - 1;
			if (curSelected < 0) curSelected = 0;
			bg.color = songs[filteredSongIndices[curSelected]].color;
			intendedColor = bg.color;
		}

		refreshRows();

		FreeplayProbe.value('alphabetMs', Std.string(Math.round(probeAlphabetMs)));
		FreeplayProbe.value('iconMs', Std.string(Math.round(probeIconMs)));
		FreeplayProbe.value('boundRows', boundRowCount());

		// Update the filter display text
		updateModFilterText();
	}

	/** Binds the rows inside the on-screen window and parks everything outside it. */
	function refreshRows():Void
	{
		var count:Int = filteredSongIndices.length;
		if (count == 0)
		{
			parkAllRows();
			return;
		}

		var first:Int = Std.int(Math.max(0, curSelected - ROW_WINDOW));
		var last:Int = Std.int(Math.min(count, curSelected + ROW_WINDOW + 1));

		for (i in 0...rowAt.length)
		{
			if (rowAt[i] == null) continue;
			if (i < first || i >= last) parkRow(i);
		}

		for (i in first...last)
		{
			if (rowAt[i] != null) continue;
			bindRow(i);
		}

		for (i in first...last)
		{
			var row:Alphabet = rowAt[i];
			if (row == null) continue;
			row.targetY = i - curSelected;
			if (!row.active)
			{
				row.snapToPosition();
				row.active = true;
				row.visible = true;
			}
			var icon:HealthIcon = iconAt[i];
			if (icon != null) icon.visible = true;
		}
	}

	function parkAllRows():Void
	{
		for (i in 0...rowAt.length) parkRow(i);
	}

	/** Returns a row/icon pair to the pool, hiding it and freeing its letters. */
	function parkRow(index:Int):Void
	{
		var row:Alphabet = (index >= 0 && index < rowAt.length) ? rowAt[index] : null;
		if (row == null) return;
		rowAt[index] = null;

		FlxTween.cancelTweensOf(row);
		FlxTween.cancelTweensOf(row.scale);
		row.text = '';
		row.alpha = 1;
		row.active = false;
		row.visible = false;
		if (!rowPool.contains(row)) rowPool.push(row);

		var icon:HealthIcon = (index < iconAt.length) ? iconAt[index] : null;
		iconAt[index] = null;
		if (icon != null)
		{
			FlxTween.cancelTweensOf(icon);
			FlxTween.cancelTweensOf(icon.scale);
			icon.alpha = 1;
			icon.visible = false;
			icon.sprTracker = null;
			if (!iconPool.contains(icon)) iconPool.push(icon);
		}
	}

	/** Binds the song at visual index `index` to a pooled (or freshly created) row. */
	function bindRow(index:Int):Void
	{
		var realIndex:Int = filteredSongIndices[index];
		if (realIndex < 0 || realIndex >= songs.length) return;
		var songData:SongMetadata = songs[realIndex];

		// ── Row ──
		var probeStart:Float = haxe.Timer.stamp();
		var row:Alphabet = (rowPool.length > 0) ? rowPool.pop() : null;
		if (row == null)
		{
			row = new Alphabet(90, 325, '', true);
			row.isMenuItem = true;
			grpSongs.add(row);
		}
		row.setScale(1, 1);
		row.text = songData.songName;
		var maxWidth = 980;
		if (row.width > maxWidth)
			row.scaleX = maxWidth / row.width;
		probeAlphabetMs += (haxe.Timer.stamp() - probeStart) * 1000;

		row.targetY = index - curSelected;
		row.snapToPosition();
		row.alpha = (index == curSelected) ? 1 : 0.6;
		row.active = true;
		row.visible = true;
		rowAt[index] = row;

		// ── Icon ──
		// Temporarily switch to the song's original mod folder to load its character
		// icon, then restore the active (fully loaded) mod.
		probeStart = haxe.Timer.stamp();
		var savedModDir:String = Paths.currentModDirectory;
		Paths.currentModDirectory = songData.folder;
		var icon:HealthIcon = (iconPool.length > 0) ? iconPool.pop() : null;
		if (icon == null)
		{
			icon = new HealthIcon(songData.songCharacter);
			add(icon);
		}
		else
		{
			if (icon.getCharacter() != songData.songCharacter) probeIconChanges++;
			icon.changeIcon(songData.songCharacter);
		}
		Paths.currentModDirectory = savedModDir;
		probeIconMs += (haxe.Timer.stamp() - probeStart) * 1000;

		icon.sprTracker = row;
		icon.setPosition(row.x + row.width + 12, row.y - 30);
		// A recycled icon may still carry the previous selection's scale/face.
		icon.scale.set(1, 1);
		if (icon.frameCount >= 3 && icon.animation != null && icon.animation.curAnim != null)
			icon.animation.curAnim.curFrame = 0;
		icon.alpha = (index == curSelected) ? 1 : 0.6;
		icon.visible = true;
		iconAt[index] = icon;

		// A row that scrolls into the window must already carry the selected/unselected
		// look (scale, brightness, icon face). Without this it shows up at full size
		// until the cursor moves again, so the list visibly "pops" while scrolling.
		applyRowLook(index, index == curSelected, false);
	}

	function updateModFilterText()
	{
		if (modFilterText == null) return;
		var currentModFolder:String = modList[curSelectedMod];
		var label:String;
		if (currentModFolder == ALL_FILTER)
			label = Language.get("FreeplayState.allMods", "All Mods");
		else
			label = WeekData.getModFolderDisplayName(currentModFolder);
		modFilterText.text = Language.get("FreeplayState.modFilter", "Mod: ") + label;
	}

	public function weekIsLocked(name:String):Bool {
		var leWeek:WeekData = WeekData.weeksLoaded.get(name);
		return (!leWeek.startUnlocked && leWeek.weekBefore.length > 0 && (!StoryMenuState.weekCompleted.exists(leWeek.weekBefore) || !StoryMenuState.weekCompleted.get(leWeek.weekBefore)));
	}

	/*public function addWeek(songs:Array<String>, weekNum:Int, weekColor:Int, ?songCharacters:Array<String>)
	{
		if (songCharacters == null)
			songCharacters = ['bf'];

		var num:Int = 0;
		for (song in songs)
		{
			addSong(song, weekNum, songCharacters[num]);
			this.songs[this.songs.length-1].color = weekColor;

			if (songCharacters.length != 1)
				num++;
		}
	}*/

	override function update(elapsed:Float)
	{
		#if LUA_ALLOWED
		callOnLuas('onUpdate', [elapsed]);
		#end
		#if HSCRIPT_ALLOWED
		callOnHscript('onUpdate', [elapsed]);
		#end

		var curSong = getCurrentSong();
		if(curSong != null) currentsongname = curSong.songName;
		
		if (FlxG.sound.music.volume < 0.7)
		{
			FlxG.sound.music.volume += 0.5 * FlxG.elapsed;
		}

		updateSelectionCursor(elapsed);

		var targetScoreF:Float = Int64Util.toFloat(intendedScore);
		var currentScoreF:Float = Int64Util.toFloat(lerpScore);
		currentScoreF = Math.floor(FlxMath.lerp(currentScoreF, targetScoreF, CoolUtil.boundTo(elapsed * 24, 0, 1)));
		lerpScore = haxe.Int64.fromFloat(currentScoreF);
		lerpRating = FlxMath.lerp(lerpRating, intendedRating, CoolUtil.boundTo(elapsed * 12, 0, 1));

		if (Math.abs(targetScoreF - currentScoreF) <= 10)
		lerpScore = intendedScore;
		if (Math.abs(lerpRating - intendedRating) <= 0.01)
			lerpRating = intendedRating;

		// The HUD string is only rebuilt when a displayed value actually changed.
		// Doing it unconditionally concatenated (and re-assigned) a fresh string every
		// single frame, which is pure garbage-collector pressure while scrolling.
		if (!shownScoreInitialised || lerpScore != shownScore || lerpRating != shownRating)
		{
			shownScoreInitialised = true;
			shownScore = lerpScore;
			shownRating = lerpRating;

			var ratingSplit:Array<String> = Std.string(Highscore.floorDecimal(lerpRating * 100, 2)).split('.');
			if(ratingSplit.length < 2) { //No decimals, add an empty space
				ratingSplit.push('');
			}

			while(ratingSplit[1].length < 2) { //Less than 2 decimals in it, add decimals then
				ratingSplit[1] += '0';
			}
			scoreText.text = Language.get("FreeplayState.scoreText", "PERSONAL BEST:") + lerpScore + ' (' + ratingSplit.join('.') + '%)';
			positionHighscore();
		}

		var upP = controls.UI_UP_P;
		var downP = controls.UI_DOWN_P;
		var accepted = controls.ACCEPT;
		var space = #if (TOUCH_CONTROLS || desktop) (virtualPad != null && virtualPad.buttonX.justPressed)  || #end	FlxG.keys.justPressed.SPACE;
		var ctrl = #if (TOUCH_CONTROLS || desktop) (virtualPad != null && virtualPad.buttonC.justPressed)   || #end FlxG.keys.justPressed.CONTROL;
		var history = #if (TOUCH_CONTROLS || desktop) (virtualPad != null && virtualPad.buttonV.justPressed) || #end FlxG.keys.justPressed.H;
		// Multi-file chart toggle: M (PC) / the on-screen D button (Android, addVirtualPad above).
		var multiFileToggle = #if (TOUCH_CONTROLS || desktop) (virtualPad != null && virtualPad.buttonD.justPressed) || #end FlxG.keys.justPressed.M;
		// === Mod folder switching: TAB (PC) / G button (Android) to open selection overlay ===
		if (!playingMusic)
		{
			if (FlxG.keys.justPressed.TAB
				#if (TOUCH_CONTROLS || desktop) || (virtualPad != null && virtualPad.buttonEx.justPressed) #end)
			{
				openModSelect();
				return;
			}
		}
		#if !TOUCH_CONTROLS
		// 防穿透: 鼠标在虚拟按键上时, 下层歌曲列表不做悬停/点击判定
		var overControls:Bool = (virtualPad != null && virtualPad.isMouseOverAnyButton());
		if (!overControls)
		{
		// Only the rows inside the parked window are on screen, so the hover scan
		// walks that window instead of the entire song list every single frame.
		var hoverFirst:Int = Std.int(Math.max(0, curSelected - ROW_WINDOW));
		var hoverLast:Int = Std.int(Math.min(rowAt.length, curSelected + ROW_WINDOW + 1));
		var newMouseOverlapIndex = -1;
		for (i in hoverFirst...hoverLast) {
			var song = rowAt[i];
			var icon = iconAt[i];
			if (song != null && (FlxG.mouse.overlaps(song) || (icon != null && FlxG.mouse.overlaps(icon)))) {
				newMouseOverlapIndex = i;
				break;
			}
		}
		
		if (mouseOverlapIndex != newMouseOverlapIndex) {
			if (mouseOverlapIndex >= 0 && mouseOverlapIndex < rowAt.length && mouseOverlapIndex != curSelected) {
				var oldRow = rowAt[mouseOverlapIndex];
				var oldIcon = iconAt[mouseOverlapIndex];
				if (oldRow != null) oldRow.alpha = 0.6;
				if (oldIcon != null) oldIcon.alpha = 0.6;
			}
			
			if (newMouseOverlapIndex >= 0 && newMouseOverlapIndex != curSelected) {
				var newRow = rowAt[newMouseOverlapIndex];
				var newIcon = iconAt[newMouseOverlapIndex];
				if (newRow != null) newRow.alpha = 1.0;
				if (newIcon != null) newIcon.alpha = 1.0;
			}
			
			mouseOverlapIndex = newMouseOverlapIndex;
		}
		
		if (FlxG.mouse.justPressed && mouseOverlapIndex >= 0 && mouseOverlapIndex != curSelected && !playingMusic) {
			curSelected = mouseOverlapIndex;
			autoPreviewNext = true;
			changeSelection();
			changeDiff();
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
		}
		}
		#end
		// 开启触屏支持后, 鼠标点击不再直接进歌, 防止误触 (用虚拟按键/键盘确认)
		if (FlxG.mouse.justPressed && mouseOverlapIndex == curSelected && !playingMusic && !ClientPrefs.data.touchControls) {
			if (canInput) {
				accepted = true; 
			}
		}

		var shiftMult:Int = 1;
		if(#if (TOUCH_CONTROLS || desktop) (virtualPad != null && virtualPad.buttonZ.pressed) || #end FlxG.keys.pressed.SHIFT) shiftMult = 3;
		if (!playingMusic){
		if(filteredSongIndices.length > 1)
		{
			if (upP)
			{
				holdingNav = true;
				holdStartSelected = curSelected;
				autoPreviewNext = true;
				changeSelection(-shiftMult);
				holdTime = 0;
			}
			if (downP)
			{
				holdingNav = true;
				holdStartSelected = curSelected;
				autoPreviewNext = true;
				changeSelection(shiftMult);
				holdTime = 0;
			}
		
			if(controls.UI_DOWN || controls.UI_UP)
			{
				var checkLastHold:Int = Math.floor((holdTime - 0.5) * 10);
				holdTime += elapsed;
				var checkNewHold:Int = Math.floor((holdTime - 0.5) * 10);

				if(holdTime > 0.5 && checkNewHold - checkLastHold > 0)
				{
					changeSelection((checkNewHold - checkLastHold) * (controls.UI_UP ? -shiftMult : shiftMult));
					changeDiff();
				}
			}
			else if (holdingNav)
			{
				// Key released: settle the auto BGM on the final selected song
				holdingNav = false;
				#if PRELOAD_ALL
				if (ClientPrefs.data.freeplayAutoPreview && !playingMusic && !paused
					&& curSelected != holdStartSelected)
					scheduleAutoMusic(0.2);
				#end
			}

			if(FlxG.mouse.wheel != 0)
			{
				FlxG.sound.play(Paths.sound('scrollMenu'), 0.2);
				autoPreviewNext = true;
				changeSelection(-shiftMult * FlxG.mouse.wheel, false);
				changeDiff();
				}
			}
	
		if (controls.UI_LEFT_P)
			changeDiff(-1);
		else if (controls.UI_RIGHT_P)
			changeDiff(1);
		else if (upP || downP) changeDiff();
}
	

		if (controls.BACK && canInput)
		{
			if (playingMusic)
			{
				stopPreview();
			}else{
			persistentUpdate = false;
			if(colorTween != null) {
				colorTween.cancel();
			}
			FlxG.sound.play(Paths.sound('cancelMenu'));
			canInput = false;
			stopAutoMusic();
			// Smooth exit: songs fly out, then a short fade into the main menu.
			// Only the bound rows are on screen; the rest do not exist (virtualized).
			for (i in 0...rowAt.length)
			{
				var it:Alphabet = rowAt[i];
				if (it == null) continue;
				var icon:HealthIcon = iconAt[i];

				// Parked rows are off-screen and the state is gone in 0.42s: fading
				// them out would allocate a tween per song for nothing.
				if (!it.active)
				{
					it.alpha = 0;
					if (icon != null) icon.alpha = 0;
					continue;
				}

				// Stagger by distance to the selection: the old formula counted from
				// the end of the list, so with a few hundred songs the visible rows near
				// the top were delayed by seconds and never animated at all.
				var delay:Float = Math.abs(i - curSelected) * 0.025;
				FlxTween.tween(it, {alpha: 0, x: it.x - 260}, 0.28, {startDelay: delay, ease: FlxEase.quadIn});
				if (icon != null)
					FlxTween.tween(icon, {alpha: 0}, 0.28, {startDelay: delay, ease: FlxEase.quadIn});
			}
			new FlxTimer().start(0.42, function(tmr:FlxTimer)
			{
				#if ONLINE_ALLOWED
				// While online and connected, leaving Freeplay returns to the room screen instead of
				// the main menu (early return below).
				if (GameClient.isConnected())
				{
					MusicBeatState.switchState(new online.states.RoomState());
					return;
				}
				#end
				MusicBeatState.switchState(new MainMenuState());
			});
			}
		}
		if (space && canInput)
    	{
		var realIdx = getRealSelectedIndex();
        if (instPlaying != realIdx && !playingMusic)
        {
            startPreview();
        }
        else if (instPlaying == realIdx && playingMusic)
        {
            if (paused)
            {
                resumePreview();
            }
            else
            {
                pausePreview();
            }
        }
		}
		if (playingMusic && !paused)
    	{
        curTime = FlxG.sound.music.time;
        updatePreviewTexts();

        if (controls.UI_LEFT_P)
        {
            jumpPreview(-5000);
        }
        if (controls.UI_RIGHT_P)
        {
            jumpPreview(5000);
        }
        
        if (controls.RESET)
        {
            jumpPreview(0); 
        }
        

        if (curTime >= FlxG.sound.music.length)
        {
            stopPreview();
        }
    }
	    if (playingMusic)
   		 {
			if (FlxG.keys.justPressed.UP #if (TOUCH_CONTROLS || desktop) || (virtualPad != null && virtualPad.buttonUp.justPressed) #end)
			{
				playbackRate += 0.05;
				if (playbackRate > 3.0) playbackRate = 3.0;
				setPlaybackRate();
				updatePreviewTexts();
				FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
			}
			else if (FlxG.keys.justPressed.DOWN	#if (TOUCH_CONTROLS || desktop) || (virtualPad != null && virtualPad.buttonDown.justPressed) #end)
			{
				playbackRate -= 0.05;
				if (playbackRate < 0.25) playbackRate = 0.25;
				setPlaybackRate();
				updatePreviewTexts();
				FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
			}
	}
		if(ctrl)
		{
			persistentUpdate = false;
			openSubState(new GameplayChangersSubstate());
		}
		else if(history)
		{
			canInput = false;
			persistentUpdate = false;
			openSubState(new ScoreHistorySubstate(getCurrentSong().songName, curDifficulty, CoolUtil.difficulties[curDifficulty]));
		}
		else if(multiFileToggle && canInput)
		{
			// Per-song, on the spot: the next chart load of this song uses the new mode.
			var multiFileSong:String = currentMultiFileSongKey();
			if (multiFileSong != null)
			{
				ChartParts.cycleSongOverride(multiFileSong, ClientPrefs.segmentedChartMode());
				updateMultiFileText();
				FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
			}
		}
		else if(space && canInput)
		{
			var realIdx = getRealSelectedIndex();
			if(instPlaying != realIdx)
			{
				#if PRELOAD_ALL
				destroyFreeplayVocals();
				FlxG.sound.music.volume = 0;

				// Temporarily switch to the song's mod folder for chart/voice loading,
				// then restore the globally active mod.
				var prevModDir:String = Paths.currentModDirectory;
				Paths.currentModDirectory = getCurrentSong().folder;
				var poop:String = Highscore.formatSong(getCurrentSong().songName.toLowerCase(), curDifficulty);
				// A streaming-sized chart is not parsed just to preview the song: this block runs on
				// every selection (PRELOAD_ALL) and loadFromJson() scans the whole chart file, which is
				// seconds for a 2 GB chart and minutes for a segmented 8 GB one. The preview only needs
				// the song name and needsVoices, so the parse is skipped and the selection still counts
				// as handled (instPlaying is advanced below).
				var previewSongName:String = getCurrentSong().songName.toLowerCase();
				if (!chartFileIsLarge(previewSongName, poop))
				{
					PlayState.SONG = Song.loadFromJson(poop, previewSongName);
					if (PlayState.SONG.needsVoices)
						vocals = new FlxSound().loadEmbedded(Paths.voices(PlayState.SONG.song));
					else
						vocals = new FlxSound();

					FlxG.sound.list.add(vocals);
					FlxG.sound.playMusic(Paths.inst(PlayState.SONG.song), 0.7);
					vocals.play();
					vocals.persist = true;
					vocals.looped = true;
					vocals.volume = 0.7;
				}
				else
				{
					TraceManager.info('trace.freeplay.previewSkip',
						'preview chart parse skipped, chart file is streaming-sized: {} / {}',
						[previewSongName, poop]);
				}
				Paths.currentModDirectory = prevModDir;
				instPlaying = realIdx;
				#end
			}
		}
		else if (accepted && canInput && !isShowingError)
		{
			#if ONLINE_ALLOWED
			// While online, selecting a song in Freeplay only syncs the song/mod to the room
			// (server RoomLogic.hx "setSong" handler) instead of entering local PlayState.
			// The freeplay ACCEPT handler is diverted before the local song-entry path below.
			// `GameClient.isConnected()` is a runtime condition and cannot be used in `#if`, so a runtime
			// flag wraps the local song-entry logic; with the macro off the block disappears.
			var onlineBlocked:Bool = GameClient.isConnected();
			if (onlineBlocked)
				sendOnlineSong();
			if (!onlineBlocked)
			{
			#end
			PlayState.replayMode = false;
			var selectedSong:Alphabet = getRow(curSelected);
			var icon:HealthIcon = getRowIcon(curSelected);
			
			var curSongData = getCurrentSong();
			var songLowercase:String = Paths.formatToSongPath(curSongData.songName);
			var poop:String = Highscore.formatSong(songLowercase, curDifficulty);
			
			// Switch to the song's own mod folder so chart JSON loads correctly.
			// DO NOT restore prevModDir after success — PlayState must keep this
			// mod directory to resolve the mod's audio/images during gameplay.
			// FreeplayState.create() will re-sync the directory when we return.
			var prevModDir:String = Paths.currentModDirectory;
			Paths.currentModDirectory = curSongData.folder;
			try
			{
				var testSong = Song.loadFromJson(poop, songLowercase);
				if (testSong == null)
				{
					Paths.currentModDirectory = prevModDir;
					throw "Song data is null";
				}
				PlayState.SONG = testSong;
				PlayState.isStoryMode = false;
				PlayState.storyDifficulty = curDifficulty;
				// Intentionally NOT restoring prevModDir — PlayState needs this.
			}
			catch(e:Dynamic)
			{
				Paths.currentModDirectory = prevModDir;
				TraceManager.error('trace.freeplay.loadError', 'ERROR! {}', [e]);
				var errorStr:String = e.toString();
				if (Std.string(e).startsWith('[file_contents,assets/data/')) 
					errorStr = 'Missing file: ' + errorStr.substring(34, errorStr.length-1);
				else if (errorStr == "Song data is null")
					errorStr = "Song data is empty or corrupted";
				
				missingText.text = 'ERROR WHILE LOADING CHART:\n$errorStr';
				missingText.screenCenter(Y);
				missingText.visible = true;
				missingTextBG.visible = true;
				FlxG.sound.play(Paths.sound('cancelMenu'));
				
				isShowingError = true;
				canInput = true;
				persistentUpdate = true;
				return;
			}
			
			canInput = false;
			persistentUpdate = false;
			FlxG.sound.play(Paths.sound('confirmMenu'), 0.7);
			var sel:Alphabet = getRow(curSelected);
			
			TraceManager.info('trace.freeplay.currentWeek', 'CURRENT WEEK: {}', [WeekData.getWeekFileName()]);
				if(colorTween != null) {
				colorTween.cancel();
			}
						
			missingText.visible = false;
			missingTextBG.visible = false;

			#if (TOUCH_CONTROLS || desktop)
			// 在切换状态前移除虚拟手柄，防止按键状态残留到 PlayState
			removeVirtualPad();
			#end

			if (FlxG.keys.pressed.SHIFT){
			if(ClientPrefs.data.newchartingstate)
			LoadingState.loadAndSwitchState(new editors.NewChartingState());
			else
				LoadingState.loadAndSwitchState(new editors.ChartingState());
				FlxG.sound.music.volume = 0;
				destroyFreeplayVocals();
			}else{
				// Simple, safe exit: selected song pops, others fade, then a
				// normal transition takes us into PlayState. No camera
				// zoom/scroll tricks that could leak into gameplay.
				if (sel != null)
					FlxTween.tween(sel.scale, {x: 1.45, y: 1.45}, 0.25, {ease: FlxEase.quadOut});
				if (icon != null)
					FlxTween.tween(icon.scale, {x: 1.45, y: 1.45}, 0.25, {ease: FlxEase.quadOut});
				for (i in 0...rowAt.length)
				{
					if (i == curSelected) continue;
					var row:Alphabet = rowAt[i];
					if (row == null) continue;
					var rowIcon:HealthIcon = iconAt[i];
					if (!row.active)
					{
						row.alpha = 0;
						if (rowIcon != null) rowIcon.alpha = 0;
						continue;
					}
					FlxTween.tween(row, {alpha: 0, x: row.x + 220}, 0.3, {ease: FlxEase.quadIn});
					if (rowIcon != null)
						FlxTween.tween(rowIcon, {alpha: 0}, 0.3, {ease: FlxEase.quadIn});
				}
				stopAutoMusic();
				destroyFreeplayVocals();
				FlxG.sound.music.volume = 0;
				new FlxTimer().start(0.3, function(tmr:FlxTimer)
				{
					LoadingState.loadAndSwitchState(new PlayState());
				});
			}
			trace(poop);
			#if ONLINE_ALLOWED
			}
			#end
		}
		else if(#if (TOUCH_CONTROLS || desktop) (virtualPad != null && virtualPad.buttonY.justPressed) ||#end controls.RESET)
		{
			persistentUpdate = false;
			var resetSong = getCurrentSong();
			openSubState(new ResetScoreSubState(resetSong.songName, curDifficulty, resetSong.songCharacter));
			FlxG.sound.play(Paths.sound('scrollMenu'));
		}
		#if HSCRIPT_ALLOWED
		callOnHscript('onUpdatePost', [elapsed]);
		#end
		super.update(elapsed);
	}

	public static function destroyFreeplayVocals() {
		if(vocals != null) {
			vocals.stop();
			vocals.destroy();
		}
		vocals = null;
	}

	public function changeDiff(change:Int = 0)
	{
		curDifficulty += change;

		if (curDifficulty < 0)
			curDifficulty = CoolUtil.difficulties.length-1;
		if (curDifficulty >= CoolUtil.difficulties.length)
			curDifficulty = 0;

		lastDifficultyName = CoolUtil.difficulties[curDifficulty];

		var curSong = getCurrentSong();
		#if !switch
		if(curSong != null) {
			intendedScore = Highscore.getScore(curSong.songName, curDifficulty);
			intendedRating = Highscore.getRating(curSong.songName, curDifficulty);
		}
		#end

		PlayState.storyDifficulty = curDifficulty;
		if (CoolUtil.difficulties.length == 1) diffText.text = '' + CoolUtil.difficultyString() + ' ';
		else 
		diffText.text = '< ' + CoolUtil.difficultyString() + ' >';

		positionHighscore();
		updateMultiFileText();
		missingText.visible = false;
		missingTextBG.visible = false;
		isShowingError = false;
	}

	public function changeSelection(change:Int = 0, playSound:Bool = true)
	{
		if(playSound) FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);

		curSelected += change;

		var maxVis:Int = filteredSongIndices.length;
		if (curSelected < 0)
			curSelected = maxVis - 1;
		if (curSelected >= maxVis)
			curSelected = 0;

		var curSong = getCurrentSong();
		if(curSong == null) return;

		var newColor:Int = curSong.color;
		if(newColor != intendedColor) {
			if(colorTween != null) {
				colorTween.cancel();
			}
			intendedColor = newColor;
			colorTween = FlxTween.color(bg, 1, bg.color, intendedColor, {
				onComplete: function(twn:FlxTween) {
					colorTween = null;
				}
			});
		}
		
		missingText.visible = false;
		missingTextBG.visible = false;
		isShowingError = false;
		
		// ── Rows: bind the window, then tweak only the two rows whose look changed ──
		// The previous version cancelled and re-created two tweens for *every* song
		// on every cursor move (plus a cancelTweensOf sweep over all of them), so a
		// long list allocated hundreds of tween objects per key press. That is the
		// frame drop that showed up once there were many songs.
		refreshRows();

		var previous:Int = syncedSelection;
		if (previous < 0 || previous >= filteredSongIndices.length)
		{
			// Fresh list (create / mod filter switch): seat every bound row in one pass.
			for (i in 0...rowAt.length)
				if (rowAt[i] != null) applyRowLook(i, i == curSelected, false);
		}
		else if (previous != curSelected)
		{
			applyRowLook(previous, false, true);
			applyRowLook(curSelected, true, true);
		}
		syncedSelection = curSelected;

		// selector.y = (70 * curSelected) + 30;

		#if !switch
		if(curSong != null) {
			intendedScore = Highscore.getScore(curSong.songName, curDifficulty);
			intendedRating = Highscore.getRating(curSong.songName, curDifficulty);
		}
		#end

		// NOTE: Do NOT set Paths.currentModDirectory here!
		// The globally active mod (selected via ModSelectSubstate / MainMenuState)
		// must stay intact. Song-specific mod folders are only used temporarily
		// when actually loading chart/voice data (see preview & accept handlers).
		PlayState.storyWeek = curSong.week;

		CoolUtil.difficulties = CoolUtil.defaultDifficulties.copy();
		var diffStr:String = WeekData.getCurrentWeek().difficulties;
		if(diffStr != null) diffStr = diffStr.trim(); //Fuck you HTML5

		if(diffStr != null && diffStr.length > 0)
		{
			var diffs:Array<String> = diffStr.split(',');
			var i:Int = diffs.length - 1;
			while (i > 0)
			{
				if(diffs[i] != null)
				{
					diffs[i] = diffs[i].trim();
					if(diffs[i].length < 1) diffs.remove(diffs[i]);
				}
				--i;
			}

			if(diffs.length > 0 && diffs[0].length > 0)
			{
				CoolUtil.difficulties = diffs;
			}
		}
		
		if(CoolUtil.difficulties.contains(CoolUtil.defaultDifficulty))
		{
			curDifficulty = Math.round(Math.max(0, CoolUtil.defaultDifficulties.indexOf(CoolUtil.defaultDifficulty)));
		}
		else
		{
			curDifficulty = 0;
		}

		var newPos:Int = CoolUtil.difficulties.indexOf(lastDifficultyName);
		//trace('Pos of ' + lastDifficultyName + ' is ' + newPos);
		if(newPos > -1)
		{
			curDifficulty = newPos;
		}

		// Auto BGM follows the selected song (no preview UI, no vocals)
		#if PRELOAD_ALL
		if (ClientPrefs.data.freeplayAutoPreview && !playingMusic && !paused)
		{
			if (autoPreviewNext || !autoMusicActive)
				scheduleAutoMusic();
		}
		autoPreviewNext = false;
		#else
		autoPreviewNext = false;
		#end
	}

	/**
	 * Applies the selected/unselected look (row scale + health icon face) to a single
	 * song row. `animate` is false during a full re-seat, where every row is placed
	 * in one pass and nothing should be tweened.
	 */
	function applyRowLook(index:Int, selected:Bool, animate:Bool):Void
	{
		if (index < 0) return;

		var item:Alphabet = getRow(index);
		if (item != null)
		{
			var target:Float = selected ? 1.2 : 0.85;
			// Keep a very long title inside the list column: shrink both states by the same
			// factor instead of letting the selected scale clip the text.
			if (item.width > 0)
			{
				var maxWidth:Float = 980;
				var wanted:Float = item.width * 1.2;
				if (wanted > maxWidth) target *= maxWidth / wanted;
			}
			FlxTween.cancelTweensOf(item.scale);
			if (animate)
				FlxTween.tween(item.scale, {x: target, y: target}, 0.25, {ease: selected ? FlxEase.backOut : FlxEase.quadOut});
			else
				item.scale.set(target, target);

			// Brightness. The rows are pooled, so the alpha a row got when it was first
			// bound stayed on it forever unless the selection look rewrites it: with the
			// cursor moving, every row kept the dimness of whatever index it was born at
			// and only the first bound row looked selected.
			item.alpha = selected ? 1 : 0.6;
		}

		var icon:HealthIcon = getRowIcon(index);
		if (icon == null) return;

		FlxTween.cancelTweensOf(icon.scale);
		if (animate)
			FlxTween.tween(icon.scale, {x: selected ? 1.2 : 0.85, y: selected ? 1.2 : 0.85}, 0.25,
				{ease: selected ? FlxEase.backOut : FlxEase.quadOut});
		else
			icon.scale.set(selected ? 1.2 : 0.85, selected ? 1.2 : 0.85);

		icon.alpha = selected ? 1 : 0.6;
		// Icon highlight + losing/winning face (health icons with 3+ frames)
		if (icon.frameCount >= 3 && icon.animation != null && icon.animation.curAnim != null)
			icon.animation.curAnim.curFrame = selected ? 2 : 0;
	}

	/** Keeps the ">" cursor glued to the highlighted row (hidden during previews/errors). */
	function updateSelectionCursor(elapsed:Float):Void
	{
		if (selCursor == null) return;
		uiTime += elapsed;

		var row:Alphabet = getRow(curSelected);
		if (row == null || playingMusic || paused || isShowingError || !canInput)
		{
			selCursor.visible = false;
			return;
		}

		selCursor.visible = true;
		selCursor.x = row.x - selCursor.width - 14;
		selCursor.y = row.y + (row.height - selCursor.height) * 0.5 + Math.sin(uiTime * 3.2) * 5;
	}

	public function positionHighscore() {
		scoreText.x = FlxG.width - scoreText.width - 6;

		scoreBG.scale.x = FlxG.width - scoreText.x + 6;
		scoreBG.x = FlxG.width - (scoreBG.scale.x / 2);
		diffText.x = Std.int(scoreBG.x + (scoreBG.width / 2));
		diffText.x -= diffText.width / 2;
	}

	/** Arrange the preview UI elements (called when a preview starts). */
	function layoutPreviewUI():Void
	{
		previewSongTxt.screenCenter(X);
		previewSongTxt.y = FlxG.height * 0.3;
		previewTimeTxt.screenCenter(X);
		previewTimeTxt.y = FlxG.height * 0.44;
		progressBar.x = (FlxG.width - progressBar.width) * 0.5;
		progressBar.y = FlxG.height * 0.49;
	}

	/** Smooth staggered entrance for the preview UI. */
	function showPreviewUI():Void
	{
		previewGroup.visible = true;
		layoutPreviewUI();

		// Backdrop fades in first
		previewBG.alpha = 0;
		FlxTween.tween(previewBG, {alpha: 0.62}, 0.3, {ease: FlxEase.sineOut});

		// Foreground elements slide up with a stagger
		var order:Array<FlxSprite> = [previewSongTxt, previewTimeTxt, progressBar];
		for (i in 0...order.length)
		{
			var member:FlxSprite = order[i];
			if (member == null) continue;
			FlxTween.cancelTweensOf(member);
			member.alpha = 0;
			member.y += 26;
			FlxTween.tween(member, {alpha: 1, y: member.y - 26}, 0.35, {
				startDelay: 0.08 + i * 0.06,
				ease: FlxEase.sineOut
			});
		}
	}

	/** Smooth fade-out for the preview UI, then calls onComplete. */
	function hidePreviewUI(onComplete:Void->Void):Void
	{
		previewExiting = true;
		FlxTween.tween(previewBG, {alpha: 0}, 0.25, {ease: FlxEase.quadIn});

		var order:Array<FlxSprite> = [previewSongTxt, previewTimeTxt, progressBar];
		var done:Int = 0;
		for (member in order)
		{
			if (member == null) { done++; continue; }
			FlxTween.tween(member, {alpha: 0, y: member.y + 18}, 0.22, {
				ease: FlxEase.quadIn,
				onComplete: function(twn:FlxTween)
				{
					done++;
					if (done >= order.length)
					{
						if (!previewExiting) return; // a new preview already started
						previewGroup.visible = false;
						previewExiting = false;
						if (onComplete != null) onComplete();
					}
				}
			});
		}
	}
	
	public function startPreview()
	{
		autoMusicActive = false;
		previewExiting = false;
		FlxTween.cancelTweensOf(previewBG);
		#if PRELOAD_ALL
		destroyFreeplayVocals();
		FlxG.sound.music.volume = 0;
		var previewSong = getCurrentSong();

		// Temporarily switch to the song's mod for chart/voice loading,
		// then restore the globally active mod.
		var prevModDir:String = Paths.currentModDirectory;
		Paths.currentModDirectory = previewSong.folder;
		var poop:String = Highscore.formatSong(previewSong.songName.toLowerCase(), curDifficulty);
		PlayState.SONG = Song.loadFromJson(poop, previewSong.songName.toLowerCase());
		
		if (PlayState.SONG.needsVoices)
			vocals = new FlxSound().loadEmbedded(Paths.voices(PlayState.SONG.song));
		else
			vocals = new FlxSound();

		FlxG.sound.list.add(vocals);
		SeiunMenuState.markMenuMusicStopped();
		FlxG.sound.playMusic(Paths.inst(PlayState.SONG.song), 0.7);
		vocals.play();
		vocals.persist = true;
		vocals.looped = true;
		vocals.volume = 0.7;
		Paths.currentModDirectory = prevModDir;
		#end
		
		instPlaying = getRealSelectedIndex();
		playingMusic = true;
		paused = false;
		curTime = 0;
		playbackRate = 1.0;
		
		hideNonPreviewElements();
		
		showPreviewUI();
		updatePreviewTexts();
	}

	public function stopPreview()
	{
		playingMusic = false;
		paused = false;
		playbackRate = 1.0;
		destroyFreeplayVocals();
		FlxG.sound.music.stop();
		FlxG.sound.music.volume = 0;
		instPlaying = -1;

		hidePreviewUI(function()
		{
			restoreNonPreviewElements();
			SeiunMenuState.playMenuMusic(1);

			#if PRELOAD_ALL
			// Auto BGM resumes after a manual preview is closed (if enabled)
			if (ClientPrefs.data.freeplayAutoPreview && !playingMusic && canInput)
				scheduleAutoMusic(0.3);
			#end
		});
	}

	/** Play the selected song's instrumental quietly as background music (no preview UI, no vocals). */
	public function startAutoMusic()
	{
		#if PRELOAD_ALL
		var autoSong = getCurrentSong();
		if (autoSong == null) return;
		var songKey:String = autoSong.folder + ':' + autoSong.songName;
		if (autoMusicActive && autoMusicSong == songKey) return; // already playing this song

		destroyFreeplayVocals();
		SeiunMenuState.markMenuMusicStopped();

		var prevModDir:String = Paths.currentModDirectory;
		Paths.currentModDirectory = autoSong.folder;
		FlxG.sound.music.stop();
		FlxG.sound.music.volume = 0;
		FlxG.sound.playMusic(Paths.inst(autoSong.songName), 0.55);
		Paths.currentModDirectory = prevModDir;

		autoMusicActive = true;
		autoMusicSong = songKey;
		#end
	}

	/** Debounced auto BGM switch: waits for the player to settle on a song. */
	public function scheduleAutoMusic(delay:Float = 0.45):Void
	{
		#if PRELOAD_ALL
		if (autoMusicTimer != null)
		{
			autoMusicTimer.cancel();
			autoMusicTimer = null;
		}
		autoMusicTimer = new FlxTimer().start(delay, function(tmr:FlxTimer)
		{
			autoMusicTimer = null;
			if (ClientPrefs.data.freeplayAutoPreview && !playingMusic && !paused && canInput)
				startAutoMusic();
		});
		#end
	}

	/** Stop the background auto BGM (restores nothing; menu music is handled by callers). */
	public function stopAutoMusic()
	{
		if (!autoMusicActive) return;
		autoMusicActive = false;
		FlxG.sound.music.stop();
		FlxG.sound.music.volume = 0;
	}

	public function setPlaybackRate()
	{
		FlxG.sound.music.pitch = playbackRate;
		if (vocals != null) vocals.pitch = playbackRate;
	}

	#if ONLINE_ALLOWED
	/**
	 * Applies the room's `songspeed` gameplay setting to the freeplay/lobby BGM.
	 * `online/states/RoomState.hx` calls it when the host changes that setting, so the local
	 * lobby/room music follows the host.
	 *
	 * The speed is resolved through `PlayState.songSpeed` / `playbackRate`
	 * (`PlayState.set_playbackRate`, `source/states/PlayState.hx:1995`, which sets
	 * `FlxAnimationController.globalSpeed` as a side effect this helper must not duplicate).
	 * `ClientPrefs.getGameplaySetting(name)` takes an optional default.
	 * Only a single `vocals` track is handled because the freeplay state holds one; there is no
	 * separate opponent-vocals track to keep in sync.
	 * Guarded by ONLINE_ALLOWED because only the online room flow calls it.
	 */
	public static function updateFreeplayMusicPitch()
	{
		// `getGameplaySetting` returns `Dynamic`; on static targets a `Dynamic` that holds null cannot
		// be implicitly read into a non-nullable `Float`, so it is read as `Null<Float>` first.
		var setting:Null<Float> = ClientPrefs.getGameplaySetting('songspeed', 1);
		var rate:Float = (setting != null && !Math.isNaN(setting) && setting > 0) ? setting : 1;

		for (v in [FlxG.sound.music, vocals])
		{
			if (v == null) continue;
			v.pitch = rate;
		}
	}
	#end
	
	public function pausePreview()
	{
		if (playingMusic && !paused)
		{
			paused = true;
			FlxG.sound.music.pause();
			if (vocals != null) vocals.pause();
			updatePreviewTexts();
		}
	}

	public function resumePreview()
	{
		if (playingMusic && paused)
		{
			paused = false;
			FlxG.sound.music.resume();
			if (vocals != null) vocals.resume();
			updatePreviewTexts();
		}
	}

	public function jumpPreview(amount:Float)
	{
		if (!playingMusic) return;
		
		var wasPlaying = !paused;
		if (wasPlaying) pausePreview();
		
		curTime += amount;
		if (curTime < 0) curTime = 0;
		if (curTime > FlxG.sound.music.length) curTime = FlxG.sound.music.length;
		
		FlxG.sound.music.time = curTime;
		if (vocals != null) vocals.time = curTime;
		
		if (wasPlaying) resumePreview();
		
		updatePreviewTexts();
	}

	/**
	 * Song key for the per-song multi-file choice: the same value Song.loadFromJson() receives as its
	 * folder, so a choice made here is picked up by the next chart load of this song.
	 */
	function currentMultiFileSongKey():String
	{
		var song = getCurrentSong();
		return (song == null) ? null : Paths.formatToSongPath(song.songName);
	}

	/**
	 * Labels the selected song's multi-file state: whether it is a segmented chart at all, which mode
	 * it will load with, and the key that switches it. Non-segmented songs are labelled too, so the
	 * two kinds can be told apart at a glance -- but dimmed, and without a key hint that would do
	 * nothing there.
	 */
	function updateMultiFileText():Void
	{
		if (multiFileText == null) return;

		var key:String = currentMultiFileSongKey();
		var segmented:Bool = songHasSegmentedChart(key);
		var label:String;
		if (!segmented)
		{
			label = Language.get('FreeplayState.multiFileNone', 'MULTI-FILE: NONE');
		}
		else
		{
			var mode:String = ChartParts.effectiveSongMode(key, ClientPrefs.segmentedChartMode());
			if (mode == ChartParts.MODE_OFF)
				label = Language.get('FreeplayState.multiFileSegments', 'MULTI-FILE: SEGMENTS ONLY');
			else if (mode == ChartParts.MODE_MANIFEST)
				label = Language.get('FreeplayState.multiFileManifest', 'MULTI-FILE: MANIFEST ONLY');
			else
				label = Language.get('FreeplayState.multiFileMerged', 'MULTI-FILE: MERGED');

			// "*" marks a choice made for this song rather than the saved option.
			if (ChartParts.songOverride(key) != null) label += ' *';
			// The key that switches it, shown next to the state it switches (touch UI uses its button).
			label += '  ' + (ClientPrefs.touchUIEnabled()
				? Language.get('FreeplayState.multiFileKeyHint.android', '[D]')
				: Language.get('FreeplayState.multiFileKeyHint', '[M]'));
		}

		multiFileText.text = label;
		multiFileText.y = diffText.y + 28;
		// Dim the "nothing to merge here" case so segmented songs stay the ones that stand out.
		multiFileText.alpha = segmented ? 0.75 : 0.4;
		multiFileText.visible = true;
	}

	/**
	 * Whether the chart a preview would load is large enough that parsing it would stall the menu.
	 *
	 * Mirrors Song.loadFromJson()'s lookup order (mod file, then the plain path) and falls back to
	 * the segmented-chart part list, because a segmented chart has no one-file chart at all. The
	 * threshold is ChartStream's own streaming threshold, so preview and loader agree on "large".
	 */
	static function chartFileIsLarge(songLowercase:String, chartKey:String):Bool
	{
		#if sys
		var oneFile:Array<String> = [];
		#if MODS_ALLOWED
		oneFile.push(Paths.modsJson(songLowercase + '/' + chartKey));
		#end
		oneFile.push(Paths.json(songLowercase + '/' + chartKey));
		for (c in oneFile)
		{
			if (c == null || !FileSystem.exists(c)) continue;
			if (ChartStream.isLargeChart(c)) return true;
		}

		// Segmented chart: every part counts, and there is no <song>.json to find.
		var dirs:Array<String> = [];
		#if MODS_ALLOWED
		if (Paths.currentModDirectory != null && Paths.currentModDirectory.length > 0)
			dirs.push(Paths.mods(Paths.currentModDirectory + '/data/' + songLowercase));
		dirs.push(Paths.mods('data/' + songLowercase));
		#end
		dirs.push(Paths.getPreloadPath('data/' + songLowercase));
		for (dir in dirs)
		{
			var parts:Array<String> = ChartParts.resolveForChart(dir, songLowercase, chartKey, ChartParts.MODE_AUTO);
			if (parts == null) continue;
			var total:Float = 0;
			for (part in parts)
			{
				var st = FileSystem.stat(part);
				if (st != null) total += st.size;
			}
			if (total >= ChartStream.MIN_STREAM_BYTES) return true;
		}
		#end
		return false;
	}

	/** Per-session cache of "does this song's chart folder hold a segmented chart". */
	static var segmentedSongCache:Map<String, Bool> = new Map<String, Bool>();

	/**
	 * Whether the selected song's chart folder holds a segmented chart (see ChartParts), so the state
	 * line and its key hint appear exactly when they are useful instead of on every song.
	 */
	function songHasSegmentedChart(songKey:String):Bool
	{
		if (songKey == null || songKey.length == 0) return false;
		if (segmentedSongCache.exists(songKey)) return segmentedSongCache.get(songKey);

		var song:Dynamic = getCurrentSong();
		var dirs:Array<String> = [];
		#if MODS_ALLOWED
		if (song != null && song.folder != null && song.folder.length > 0)
			dirs.push(Paths.mods(song.folder + '/data/' + songKey));
		dirs.push(Paths.mods('data/' + songKey));
		#end
		dirs.push(Paths.getPreloadPath('data/' + songKey));

		// MODE_AUTO on purpose: the question is "does this song have parts at all", independent of
		// the mode in use (MODE_OFF would hide the parts and mislabel the song as not segmented).
		var found:Bool = false;
		for (dir in dirs)
		{
			if (ChartParts.resolveForChart(dir, songKey, songKey, ChartParts.MODE_AUTO) != null)
			{
				found = true;
				break;
			}
		}
		segmentedSongCache.set(songKey, found);
		return found;
	}

	public function updatePreviewTexts()
	{
		if (!playingMusic) return;
		
		var timeStr = formatTime(curTime / 1000) + ' / ' + formatTime(FlxG.sound.music.length / 1000);
		previewTimeTxt.text = timeStr;

		if (FlxG.sound.music.length > 0) {
			var progress = (curTime / FlxG.sound.music.length) * 100;
			progressBar.value = progress;
		}

		var rateText:String = (playbackRate != 1) ? '  (' + playbackRate + 'x)' : '';
		var pSong = getCurrentSong();
		var pName:String = (pSong != null) ? pSong.songName : '?';
		previewSongTxt.text = pName;
		if (paused)
			previewTimeTxt.text = timeStr + '  (PAUSED)';
		else
			previewTimeTxt.text = timeStr + rateText;
	}
	
	public function formatTime(seconds:Float):String
	{
		var minutes:Int = Math.floor(seconds / 60);
		var sec:Int = Math.floor(seconds % 60);
		return minutes + ':' + (sec < 10 ? '0' : '') + sec;
	}
	
	public function hideNonPreviewElements()
	{
		wasVisible = new Map();
		
		for (i in 0...rowAt.length) {
			// Hide every song row (including the selected one) so the preview UI
			// never overlaps the list. Unbound indices do not exist.
			var row = rowAt[i];
			if (row == null) continue;
			wasVisible.set(row, row.visible);
			row.visible = false;

			var icon = iconAt[i];
			if (icon != null) {
				wasVisible.set(icon, icon.visible);
				icon.visible = false;
			}
		}
		
		wasVisible.set(scoreBG, scoreBG.visible);
		wasVisible.set(scoreText, scoreText.visible);
		wasVisible.set(diffText, diffText.visible);
		wasVisible.set(multiFileText, multiFileText.visible);
		
		scoreBG.visible = false;
		scoreText.visible = false;
		diffText.visible = false;
		multiFileText.visible = false;
	}

	public function restoreNonPreviewElements()
	{
		for (i in 0...rowAt.length) {
			var row = rowAt[i];
			if (row != null && wasVisible.exists(row)) {
				row.visible = wasVisible.get(row);
			}

			var icon = iconAt[i];
			if (icon != null && wasVisible.exists(icon)) {
				icon.visible = wasVisible.get(icon);
			}
		}
		if (wasVisible.exists(scoreBG)) scoreBG.visible = wasVisible.get(scoreBG);
		if (wasVisible.exists(scoreText)) scoreText.visible = wasVisible.get(scoreText);
		if (wasVisible.exists(diffText)) diffText.visible = wasVisible.get(diffText);
		if (wasVisible.exists(multiFileText)) multiFileText.visible = wasVisible.get(multiFileText);
	}

	override function destroy()
    {
		if (autoMusicTimer != null)
		{
			autoMusicTimer.cancel();
			autoMusicTimer = null;
		}
		instance = null;
        super.destroy();
    }

	#if ONLINE_ALLOWED
	/**
	 * Sends the song selected in Freeplay to the online room.
	 *
	 * Called from the freeplay ACCEPT handler (`selectedItem == 0`) while the client is
	 * connected; it builds the payload and calls `GameClient.send("setSong", data)`.
	 * The data shape matches `applySong` in the server's `RoomLogic.hx`:
	 *   `[songLowercase, formattedChart, diff, md5, modDir, modUrl, diffList]`
	 *
	 * When a mod has no valid URL, the mod is still sent and the situation is reported through
	 * `Alert` (other players receive the URL).
	 *
	 * The chart hash is wrapped in `ShitUtil.tempSwitchMod` before hashing: without that step
	 * `Song.loadRawSong()` throws `Missing file:` for mod songs and `setSong` is never sent.
	 *
	 * Only the song metadata is broadcast; the audio itself is transferred separately.
	 */
	function sendOnlineSong():Void {
		var songData = getCurrentSong();
		var songLowercase:String = Paths.formatToSongPath(songData.songName);
		var poop:String = Highscore.formatSong(songLowercase, curDifficulty);

		var modDir:String = songData.folder;
		if (modDir == null)
			modDir = "";

		var modUrl:String = online.mods.OnlineMods.getModURL(modDir);

		// Online only promises one-file charts: a segmented (ChartParts) chart has no single file
		// for `Song.hashRawSong`, and without a hash the server can never set `hasSong`, so the
		// room would wait forever. Refuse the selection here, with a clear message, instead of
		// sending `setSong` with the empty md5 a failed hash would leave behind.
		if (GameClient.chartIsSegmented(poop, songLowercase, modDir)) {
			GameClient.refuseSegmentedChart();
			return;
		}

		var chartMd5:String = null;
		try {
			// The chart hash is built after switching `Mods.currentModDirectory` to the song's mod.
			// Without it
			// `Paths.modsJson()` inside `Song.loadRawSong()` only looks in the base directory
			// (`assets/data/<song>/`), so mod songs throw `Missing file:` and the catch below
			// swallows it -- `setSong` is never sent and the room `song` stays at its default.
			// `ShitUtil.tempSwitchMod` adds this step (restored on the way out, so Freeplay's
			// later `currentModDirectory` is unchanged). `songData.folder` is the song's mod:
			// `WeekData.setDirectoryFromWeek()` (`WeekData.hx:263-268`) sets it to
			// `leWeek.folder` before `addSong()`, and `SongMetadata.folder` records that value.
			online.util.ShitUtil.tempSwitchMod(modDir, function () {
				chartMd5 = Song.hashRawSong(poop, songLowercase);
			});
		}
		catch (e:Dynamic) {
			trace('ERROR! $e');
			// No hash means no `verifyChart` from anyone: the room cannot start. Say so instead of
			// sending `setSong` and leaving the room stuck.
			GameClient.refuseUnhashableChart(e);
			return;
		}

		// A "" hash would look like a successful selection while the server can never verify it.
		if (chartMd5 == null || chartMd5.length == 0) {
			GameClient.refuseUnhashableChart('empty chart hash for ' + poop + ' (' + songLowercase + ')');
			return;
		}

		var data:Array<Dynamic> = [
			songLowercase,
			poop,
			curDifficulty,
			chartMd5,
			modDir,
			modUrl,
			backend.Difficulty.list
		];
		trace(data);
		GameClient.send("setSong", data);
		online.gui.Alert.alert("Room song set to:\n" + songLowercase + " (" + poop + ")"
			+ (modDir != "" ? "\nMod: " + modDir + (modUrl == null || modUrl == "" ? "\n(WARNING: this mod has no URL, others can't download it)" : "") : ""));
	}
	#end
}

class SongMetadata
{
	public var songName:String = "";
	public var week:Int = 0;
	public var songCharacter:String = "";
	public var color:Int = -7179779;
	public var folder:String = "";
	public var modFolder:String = "";

	public function new(song:String, week:Int, songCharacter:String, color:Int, ?modFolder:String = '')
	{
		this.songName = song;
		this.week = week;
		this.songCharacter = songCharacter;
		this.color = color;
		this.folder = Paths.currentModDirectory;
		if(this.folder == null) this.folder = '';
		this.modFolder = (modFolder != null && modFolder.length > 0) ? modFolder : this.folder;
	}
}

#if ONLINE_ALLOWED
	/**
	 * Two small helper classes used by the "favourite skins" overlay:
	 * `class Heart extends LockInSprite` / `class LockInSprite extends FlxSprite`.
	 * The only consumer is `online/states/SkinsState.hx`, which does
	 * `selState.grpIconsOverlay.recycle(Heart)` in its `renderCallback`
	 * (`source/online/states/SkinsState.hx:659`).
	 *
	 * `Paths.image('heart')` resolves to `assets/shared/images/heart.png`, an asset that only these
	 * helper classes use.
	 *
	 * The overlay only appears for a *favourited* skin and the surrounding menu is part of the
	 * mod-download/GameBanana flow, which cannot be exercised offline; the path therefore stays
	 * unverified at runtime. Guarded by ONLINE_ALLOWED because nothing else declares these
	 * helper classes.
	 */
class Heart extends LockInSprite {
	public function new(?target:FlxSprite) {
		super(target, Paths.image('heart'));
	}
}

class LockInSprite extends FlxSprite {
	public var target(default, set):FlxSprite;

	public function new(target:FlxSprite, ?asset:FlxGraphicAsset) {
		super(0, 0, asset);

		this.target = target;
	}

	public var copyScaling:Bool = true;

	override function update(elapsed) {
		super.update(elapsed);

		if (target == null || !target.alive) {
			kill();
			return;
		}

		x = target.x;
		y = target.y;
		alpha = target.alpha;
		if (copyScaling) {
			scale.x = target.scale.x;
			scale.y = target.scale.y;
		}
		visible = target.active && target.visible;
	}

	function set_target(v:FlxSprite) {
		target = v;
		revive();
		return target;
	}
}
#end
