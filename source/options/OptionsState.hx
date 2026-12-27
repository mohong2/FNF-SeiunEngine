package options;

import backend.MusicBeatState;
import backend.MusicBeatSubstate;
import states.MainMenuState;
import FlxTextMenuItem.FlxTextAttached;
import flixel.addons.display.FlxBackdrop;
#if cpp
import Discord.DiscordClient;
#end
import flixel.addons.display.FlxGridOverlay;
import flixel.FlxSubState;
import flixel.util.FlxSave;
import flixel.util.FlxTimer;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import haxe.Json;
import flixel.input.keyboard.FlxKey;
import flixel.graphics.FlxGraphic;
import flixel.util.FlxColor;
import openfl.Lib;
import flash.media.Sound;
import flixel.text.FlxText;
import flixel.FlxSprite;
import flixel.FlxBasic;
import Controls;
import flixel.math.FlxMath;
import Language;
import CoolUtil;
import Paths;
import ClientPrefs;
import Character;
import CheckboxThingie;
import Main;
import Note;
import StrumNote;
import StageData;
import states.PlayState;
import states.LoadingState;
import states.ModState;
import substates.ModSubState;
import mohong.TraceManager;
// Outside the Windows block on purpose: the panel row exists on every platform, only
// the console half of the old feature was Windows-only.
import mohong.trace.TraceOverlay;
#if (desktop && cpp && windows)
import mohong.Windows;
#end
#if android
import android.Tools as AndroidTools;
#end

using StringTools;

class OptionsState extends MusicBeatState
{
	static final MODE_CATEGORY:Int = 0;
	static final MODE_SETTINGS:Int = 1;
	static final TRANSITION_DURATION:Float = 0.3;
	static final ENTER_DURATION:Float = 0.4;

	/** Where the Renderer row parks itself while the picker is up (the page-title slot). */
	static final PICKER_ROW_X:Float = 110;
	static final PICKER_ROW_Y:Float = 36;
	/** How far the other rows slide left; comfortably past the edge of a 1280-wide screen. */
	static final ROW_RETREAT:Float = 900;
	/** Menu background, the violet the Renderer picker tints it towards, and the deep
	 *  teal the Render thread showcase tints it towards. */
	static final BG_MENU:Int = 0xff17719b;
	static final BG_PICKER:Int = 0xff1a0d33;
	static final BG_THREAD:Int = 0xff08232b;

	// ═══════════════════════════════════════════════════════════════
	//  Category data — driven by OptionLoader
	// ═══════════════════════════════════════════════════════════════
	var optionIds:Array<String> = [];
	var optionTexts:Array<String> = [];

	/** Refresh category list from OptionLoader. */
	function refreshCategoryLists()
	{
		var categories = OptionLoader.getCategories(#if mobile true #else false #end);
		optionIds = [];
		optionTexts = [];
		for (cat in categories)
		{
			optionIds.push(cat.id);
			optionTexts.push(OptionLoader.getCategoryName(cat));
		}
	}

	static var curSelected:Int = 0;

	/** Settings page to open as soon as this state is ready (set before switching to it). */
	public static var openPageOnEnter:String = null;

	/**
	 * Jump straight to a settings page from outside (e.g. the storage-location warning).
	 * Reuses the running instance when there is one, otherwise opens the state and lets
	 * update() consume openPageOnEnter once everything is built.
	 */
	public static function openPageNow(id:String):Void
	{
		openPageOnEnter = id;

		var current:Dynamic = FlxG.state;
		if (Std.isOfType(current, OptionsState))
		{
			openPageOnEnter = null;
			var state:OptionsState = cast current;
			state.openSelectedCategory(id);
			return;
		}

		backend.MusicBeatState.switchState(new OptionsState());
	}

	public static var onPlayState:Bool = false;
	#if ONLINE_ALLOWED
	// When set, pressing BACK returns into the online RoomState instead of the main menu. Set by
	// `online.substates.RoomSettingsSubstate`, and cleared when options are opened from the main
	// menu or from the pause menu, the same way `onPlayState` is handled in
	// `source/states/MainMenuState.hx:521` / `source/substates/PauseSubState.hx:546`.
	// Defaults to false, so the offline options screen keeps its original BACK behaviour.
	public static var onOnlineRoom:Bool = false;
	#end

	var categorySprites:Array<FlxSprite>;
	var settingsSprites:Array<FlxSprite>;

	var catGrpOptions:FlxTypedGroup<FlxText>;
	var catGrid:FlxBackdrop;
	static var scrollOffset:Float = 0;
	var targetScrollOffset:Float = 0;
	var itemSpacing:Float = 105;
	var baseY:Float = 120;
	var visibleTop:Float = 0;
	var visibleBottom:Float = 720;
	var catSelectorLeft:FlxText;
	var catSelectorRight:FlxText;
	#if (TOUCH_CONTROLS || desktop)
	var catTipText:FlxText;
	#end
	var setGrpOptions:FlxTypedGroup<FlxTextMenuItem>;
	var setCheckboxGroup:FlxTypedGroup<CheckboxThingie>;
	var setGrpTexts:FlxTypedGroup<FlxTextAttached>;
	var setOptionsArray:Array<Option>;
	var setCurSelected:Int = 0;
	var setCurOption:Option = null;
	var setBoyfriend:Character = null;
	var setDescBox:FlxSprite;
	var setDescText:FlxText;
	var setTitleText:FlxTextMenuItem;

	/** 0.7.3+ note-skin preview (four StrumNotes at the top of the options page). */
	var settingsNotes:FlxTypedGroup<StrumNote> = null;
	/** Preview slide-in / slide-out tween. */
	var settingsNotesTween:Array<FlxTween> = [];
	/** Row index of the noteSkin option in the list (-1 = absent on this page). */
	var settingsNoteSkinID:Int = -1;

	// ── Renderer picker ────────────────────────────────────────────────────────
	/** Row index of the Renderer option on the current page (-1 = absent). */
	var settingsRendererID:Int = -1;
	/** Card picker that takes the page over while the Renderer row is selected. */
	var rendererShowcase:RendererShowcase = null;
	/** The renderer confirmation substate is up: it owns this page until it closes. */
	var rendererConfirmOpen:Bool = false;
	/** True while the picker owns the page. */
	var rendererShowcaseOpen:Bool = false;
	/** The page opened straight onto the Renderer row; wait for the slide-in to settle. */
	var rendererShowcasePending:Bool = false;
	/** Resting position of every row, so retreating is always reversible. */
	var rowHomeX:Array<Float> = [];
	var rowHomeY:Array<Float> = [];
	/** Page title alpha captured when the picker dims it. */
	var rendererTitleAlpha:Float = 1;
	/** 0 = menu blue, 1 = picker violet; lerped so the swap cannot jump. */
	var bgTint:Float = 0;
	/** Debounce for ENTER on the Renderer row (controls.ACCEPT is a level, not an edge). */
	var rendererAcceptHeld:Bool = false;

	// ── Render thread showcase ──────────────────────────────────────────────────
	/** Row index of the render-thread option on the current page (-1 = absent). */
	var settingsRenderThreadID:Int = -1;
	/** Card showcase that takes the page over while the render-thread row is selected. */
	var renderThreadShowcase:RenderThreadShowcase = null;
	/** True while the showcase owns the page. */
	var renderThreadShowcaseOpen:Bool = false;
	/** The page opened straight onto the render-thread row; wait for the slide-in to settle. */
	var renderThreadShowcasePending:Bool = false;
	/** The render-thread row's checkbox, hidden while the showcase is up. */
	var renderThreadCheckbox:CheckboxThingie = null;
	/** Page title alpha captured when the showcase dims it. */
	var renderThreadTitleAlpha:Float = 1;
	/** Debounce for ENTER on the render-thread row. */
	var renderThreadAcceptHeld:Bool = false;

	var currentMode:Int = MODE_CATEGORY;
	var currentSettingsPage:String = '';
	var settingsPreviewMode:Bool = false;
	var currentPreviewPage:String = '';
	var optionPopupOpen:Bool = false;
	var previewCam:flixel.FlxCamera = null;
	var transitioning:Bool = false;

	var nextAccept:Int = 5;
	var holdTime:Float = 0;
	var holdValue:Float = 0;

	/** Description currently rasterized into setDescText. */
	var descShown:String = null;

	/** Description waiting for the cursor to settle, and its debounce countdown. */
	var descPending:String = null;
	var descSettleTime:Float = 0;

	/** How long the cursor must stand still before a deferred description is rendered. */
	static final DESC_SETTLE:Float = 0.12;

	/** Row index the settings page last sat on (-1 = freshly built page). */
	var lastSettingsSelected:Int = -1;

	var bg:FlxSprite;

	// ═══════════════════════════════════════════════════════════════
	//  CREATE
	// ═══════════════════════════════════════════════════════════════
	override function create()
	{
		#if desktop
		DiscordClient.changePresence("Options Menu", null);
		#end
		FlxG.mouse.visible = true;

		registerCallbacks();

		bg = new FlxSprite().loadGraphic(Paths.image('menuDesat'));
		bg.color = 0xff17719b;
		bg.screenCenter();
		bg.antialiasing = ClientPrefs.data.globalAntialiasing;
		bg.alpha = 0;
		add(bg);

		categorySprites = [];
		settingsSprites = [];

		buildCategoryView();
		playEnterAnimation();

		// Settings are not saved in create(): nothing has changed yet, and a sync flush only costs a frame on mobile

		#if (TOUCH_CONTROLS || desktop)
		addVirtualPad(UP_DOWN, A_B_C);
		#end

		// Warn about a non-root storage location on the way in too, in case the boot warning
		// was already dismissed or never reached (idempotent per cold start).
		SUtil.checkStorageRootWarning();

		OptionLoader.reloadAll(); // hot‑reload on every entry

		super.create();
	}

	/** Register option onChange callbacks. */
	function registerCallbacks()
	{
		var callbacks = [
			'onChangeAntiAliasing'         => onChangeAntiAliasing,
			'onChangeSeparateUpdateDraw'   => onChangeSeparateUpdateDraw,
			'onChangeFramerate'            => onChangeFramerate,
			'onChangeVSync'                => onChangeVSync,
			'onChangeRenderThread'         => onChangeRenderThread,
			'onChangeDrawFramerate'        => onChangeDrawFramerate,
			#if desktop 'onChangeWindowMode' => onChangeWindowMode, 
			 'onChangeRunInBackground'      => onChangeRunInBackground,
			'onChangeBackgroundDim'        => onChangeBackgroundDim,#end
			'onChangeFPSCounter'           => onChangeFPSCounter,
			'onChangePauseMusic'           => onChangePauseMusic,
			'onChangeStreamingAudio'       => onChangeStreamingAudio,
			'onChangeGameplayHitsoundVolume' => onChangeGameplayHitsoundVolume,
			'onChangeHitsound'             => onChangeHitsound,
			'onChangeMarvelousRatings'     => onChangeMarvelousRatings,
			'onChangeJudgementPreset'      => onChangeJudgementPreset,
			'onChangeMarvelousWindow'      => onChangeMarvelousWindow,
			'onChangeSickWindow'           => onChangeSickWindow,
			'onChangeGoodWindow'           => onChangeGoodWindow,
			'onChangeBadWindow'            => onChangeBadWindow,
			//'onChangeTailWindowMult'       => onChangeTailWindowMult,
			'onChangeLanguage'             => onChangeLanguage,
			'onChangeTracePanel'           => onChangeTracePanel,
			'onChangeTraceLevel'           => onChangeTraceLevel,
			'onChangeTraceTerminal'        => onChangeTraceTerminal,
			'onChangeTraceLogFile'         => onChangeTraceLogFile,
			'onClearImageCache'            => onClearImageCache,
			'onChangeGfxCompression'       => onChangeGfxCompression,
			'onChangeCompatEngine'         => onChangeCompatEngine,
			'onChangeShowWatermark'        => onChangeShowWatermark,
			'onChangeShowNoteOptimizationNotice' => onChangeShowNoteOptimizationNotice,
			'onClearChartCache'            => onClearChartCache,
			'onChangeStorageType'          => onChangeStorageType,
			'onChangeAutoExtractAssets'    => onChangeAutoExtractAssets,
			'onChangeRenderer'             => onChangeRenderer,
		];
		OptionLoader.setCallbacks(callbacks);
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		if (transitioning) return;

		// Deferred jump requested before this state existed (storage-location warning).
		if (openPageOnEnter != null)
		{
			var page:String = openPageOnEnter;
			openPageOnEnter = null;
			openSelectedCategory(page);
			return;
		}

		switch (currentMode)
		{
			case MODE_CATEGORY:  updateCategoryView(elapsed);
			case MODE_SETTINGS:  updateSettingsView(elapsed);
		}
	}

	function buildCategoryView()
	{
		refreshCategoryLists();
		categorySprites = [];

			catGrid = new FlxBackdrop(FlxGridOverlay.createGrid(80, 80, 160, 160, true, 0x33FFFFFF, 0x0));
		catGrid.velocity.set(40, 40);
		catGrid.alpha = 0;
		add(catGrid);
		categorySprites.push(catGrid);

		catGrpOptions = new FlxTypedGroup<FlxText>();
		add(catGrpOptions);

		for (i in 0...optionIds.length)
		{
			var txt = new FlxText(150, 0, 0, optionTexts[i], 32);
			txt.setFormat(Paths.optionsfont(), 50, FlxColor.WHITE, LEFT,
				FlxTextBorderStyle.OUTLINE_FAST, FlxColor.BLACK);
			txt.borderSize = 2.5;
			txt.ID = i;
			catGrpOptions.add(txt);
			categorySprites.push(txt);
		}

		catSelectorLeft = new FlxText(0, 0, 0, ">", 32);
		catSelectorLeft.setFormat(Paths.optionsfont(), 50, FlxColor.WHITE, LEFT,
			FlxTextBorderStyle.OUTLINE_FAST, FlxColor.BLACK);
		catSelectorLeft.borderSize = 2.5;
		add(catSelectorLeft);
		categorySprites.push(catSelectorLeft);

		catSelectorRight = new FlxText(0, 0, 0, "<", 32);
		catSelectorRight.setFormat(Paths.optionsfont(), 50, FlxColor.WHITE, LEFT,
			FlxTextBorderStyle.OUTLINE_FAST, FlxColor.BLACK);
		catSelectorRight.borderSize = 2.5;
		add(catSelectorRight);
		categorySprites.push(catSelectorRight);

		#if (TOUCH_CONTROLS || desktop)
		if (ClientPrefs.touchUIEnabled())
		{
			catTipText = new FlxText(10, FlxG.height - 24, 0,
				Language.get("option.tipText", "Press C to customize your mobile controls"), 16);
			catTipText.setFormat(Paths.optionsfont(), 16, FlxColor.WHITE, LEFT,
				FlxTextBorderStyle.OUTLINE_FAST, FlxColor.BLACK);
			catTipText.borderSize = 2.4;
			catTipText.scrollFactor.set();
			add(catTipText);
			categorySprites.push(catTipText);
		}
		#end

		targetScrollOffset = -(curSelected * itemSpacing);
		scrollOffset = targetScrollOffset;

		for (i in 0...catGrpOptions.length)
		{
			var item = catGrpOptions.members[i];
			if (item == null) continue;
			item.y = baseY + i * itemSpacing + scrollOffset;
		}

		changeCategorySelection(0);
	}

	function updateCategoryView(elapsed:Float)
	{
		scrollOffset = FlxMath.lerp(scrollOffset, targetScrollOffset,
			CoolUtil.boundTo(elapsed * 12, 0, 1));

		for (i in 0...catGrpOptions.length)
		{
			var item = catGrpOptions.members[i];
			if (item == null) continue;

			var screenY:Float = baseY + i * itemSpacing + scrollOffset;
			item.y = screenY;
			item.x = 150;

			var margin:Float = 80;
			var isVisible:Bool = (screenY + item.height > visibleTop - margin
							   && screenY < visibleBottom + margin);

			if (isVisible)
			{
				item.visible = true;
				item.active = true;
				var dist:Float = 0;
				if (screenY < visibleTop + margin)
					dist = (visibleTop + margin - screenY) / margin;
				else if (screenY + item.height > visibleBottom - margin)
					dist = (screenY + item.height - (visibleBottom - margin)) / margin;
				item.alpha = FlxMath.bound(1 - dist, 0, 1);
			}
			else
			{
				item.visible = false;
				item.active = false;
			}
		}

		var selItem = catGrpOptions.members[curSelected];
		if (selItem != null && selItem.visible)
		{
			catSelectorLeft.x = selItem.x - 63;
			catSelectorLeft.y = selItem.y;
			catSelectorRight.x = selItem.x + selItem.width + 15;
			catSelectorRight.y = selItem.y;
			catSelectorLeft.visible = true;
			catSelectorRight.visible = true;
			catSelectorLeft.alpha = selItem.alpha;
			catSelectorRight.alpha = selItem.alpha;
		}
		else
		{
			catSelectorLeft.visible = false;
			catSelectorRight.visible = false;
		}

		var keyboardUsed:Bool = controls.UI_UP_P || controls.UI_DOWN_P || controls.ACCEPT || controls.BACK;

		if (controls.UI_UP_P)    changeCategorySelection(-1);
		if (controls.UI_DOWN_P)  changeCategorySelection(1);

		if (!keyboardUsed)
		{
			if (FlxG.mouse.wheel > 0)   changeCategorySelection(-1);
			else if (FlxG.mouse.wheel < 0) changeCategorySelection(1);

			#if !TOUCH_CONTROLS
			{
				// Hover only emphasises: it must not move the selection, scroll the list or drag
				// the >/< cursor along with the pointer. Selecting and opening happen on click.
				var hovered:Int = -1;
				for (i in 0...catGrpOptions.length)
				{
					var item = catGrpOptions.members[i];
					if (item == null || !item.visible) continue;

					if (FlxG.mouse.overlaps(item, FlxG.camera))
					{
						hovered = i;
						break;
					}
				}

				if (hovered >= 0)
				{
					// Multiply the distance fade computed above so items scrolling in/out of
					// view keep fading instead of snapping to full opacity.
					for (j in 0...catGrpOptions.length)
					{
						var other = catGrpOptions.members[j];
						if (other == null || !other.visible) continue;
						if (j != hovered)
							other.alpha *= 0.6;
					}

					if (FlxG.mouse.justPressed && !(virtualPad != null && virtualPad.isMouseOverAnyButton()))
					{
						if (curSelected != hovered)
						{
							curSelected = hovered;
							targetScrollOffset = -(hovered * itemSpacing);
							updateCategoryPreview();
						}
						openSelectedCategory(optionIds[curSelected]);
					}
				}
			}
			#else
			{
				// Touch: one tap on a row selects *and* opens it. Mouse and touch share a single
				// trigger flag so they cannot both fire for the same gesture in one frame.
				var tapped:Bool = FlxG.mouse.justPressed;
				for (touch in FlxG.touches.list)
					if (touch.justPressed || touch.justReleased) tapped = true;

				if (tapped && !(virtualPad != null && virtualPad.isMouseOverAnyButton()))
				{
					for (i in 0...catGrpOptions.length)
					{
						var item = catGrpOptions.members[i];
						if (item == null || !item.visible) continue;

						var hit:Bool = FlxG.mouse.overlaps(item, FlxG.camera);
						if (!hit)
						{
							for (touch in FlxG.touches.list)
							{
								if (touch.overlaps(item))
								{
									hit = true;
									break;
								}
							}
						}
						if (!hit) continue;

						if (curSelected != i)
						{
							curSelected = i;
							targetScrollOffset = -(i * itemSpacing);
							updateCategoryPreview();
						}
						openSelectedCategory(optionIds[curSelected]);
						break;
					}
				}
			}
			#end
		}

		if (controls.ACCEPT)
			openSelectedCategory(optionIds[curSelected]);

		if (controls.BACK)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'));
			playExitAnimation(function() {
				if (onPlayState)
				{
					StageData.loadDirectory(PlayState.SONG);
					LoadingState.loadAndSwitchState(new PlayState());
					FlxG.sound.music.volume = 0;
				}
				#if ONLINE_ALLOWED
				else if (onOnlineRoom)
					LoadingState.loadAndSwitchState(new online.states.RoomState());
				#end
				else
					MusicBeatState.switchState(new MainMenuState());
			});
		}

		#if (TOUCH_CONTROLS || desktop)
		if (virtualPad != null && virtualPad.buttonC.justPressed)
		{
			persistentUpdate = false;
			openSubState(new android.AndroidControlsSubState());
		}
		#end
	}

	function changeCategorySelection(change:Int = 0, ?playSound:Bool = true)
	{
		curSelected += change;
		if (curSelected < 0) curSelected = optionIds.length - 1;
		if (curSelected >= optionIds.length) curSelected = 0;

		targetScrollOffset = -(curSelected * itemSpacing);
		updateCategoryPreview();

		if (change != 0 && playSound) FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
	}

	/** Category preview temporarily disabled. Kept for later re-enable. */
	function updateCategoryPreview():Void
	{
		destroySettingsSprites();
		settingsPreviewMode = false;
		currentPreviewPage = '';
	}

	function bringCategoryToFront():Void
	{
		if (catGrpOptions != null) { remove(catGrpOptions); add(catGrpOptions); }
		if (catGrid != null) { remove(catGrid); add(catGrid); }
		if (catSelectorLeft != null) { remove(catSelectorLeft); add(catSelectorLeft); }
		if (catSelectorRight != null) { remove(catSelectorRight); add(catSelectorRight); }
		#if (TOUCH_CONTROLS || desktop)
		if (catTipText != null) { remove(catTipText); add(catTipText); }
		#end
	}

	function openSelectedCategory(id:String)
	{
		#if (TOUCH_CONTROLS || desktop)
		removeVirtualPad();
		#end

		var categories = OptionLoader.getCategories(true);
		var foundCat:Dynamic = null;
		for (cat in categories)
		{
			if (cat.id == id)
			{
				foundCat = cat;
				break;
			}
		}

		if (foundCat == null)
		{
			fallbackOpenCategory(id);
			return;
		}

		switch (foundCat.type)
		{
			case 'settings':
				switchToSettings(id);

			case 'substate':
				if (foundCat.substateClass == null)
				{
					fallbackOpenCategory(id);
					return;
				}

				// Touch controls: open the Android control substate on desktop too (also forces the class to compile)
				if (foundCat.id == 'touch_controls')
				{
					transitioning = true;
					playExitAnimation(function() {
						openSubState(new android.AndroidControlsSubState());
					});
					return;
				}

				// Mod category -> ModSubState (script driven)
				if (foundCat.modSource != null && foundCat.modSource.length > 0)
				{
					transitioning = true;
					playExitAnimation(function() {
						openSubState(new substates.ModSubState(foundCat.substateClass));
					});
					return;
				}

				// Built-in category -> try to resolve the class, fall back to ModSubState
				var resolvedClass = Type.resolveClass(foundCat.substateClass);
				if (resolvedClass != null)
				{
					var substateClass:Class<FlxSubState> = cast resolvedClass;
					transitioning = true;
					playExitAnimation(function() {
						openSubState(Type.createInstance(substateClass, []));
					});
				}
				else
				{
					transitioning = true;
					playExitAnimation(function() {
						openSubState(new substates.ModSubState(foundCat.substateClass));
					});
				}

			case 'state':
				if (foundCat.stateClass == null)
				{
					fallbackOpenCategory(id);
					return;
				}

				// Mod category -> ModState (script driven)
				if (foundCat.modSource != null && foundCat.modSource.length > 0)
				{
					LoadingState.loadAndSwitchState(new states.ModState(foundCat.stateClass));
					return;
				}

				// Built-in category -> try to resolve the class, fall back to ModState
				var resolvedStateClass = Type.resolveClass(foundCat.stateClass);
				if (resolvedStateClass != null)
				{
					var stateClass:Class<MusicBeatState> = cast resolvedStateClass;
					LoadingState.loadAndSwitchState(Type.createInstance(stateClass, []));
				}
				else
				{
					LoadingState.loadAndSwitchState(new states.ModState(foundCat.stateClass));
				}

			default:
				fallbackOpenCategory(id);
		}
	}

	/** Fallback hardcoded category routing. */
	function fallbackOpenCategory(id:String)
	{
		switch (id)
		{
			case 'notecolor':
				transitionToSettingsSubState('notecolor');
			case 'controls':
				transitionToSettingsSubState('controls');
			case 'backup':
				transitionToSettingsSubState('backup');
			case 'adjust':
				LoadingState.loadAndSwitchState(new options.NoteOffsetState());
			default:
				// Unknown category: fall back to the category view
				FlxG.sound.play(Paths.sound('cancelMenu'));
		}
	}

	/** For pages that use openSubState: exit animation first. */
	function transitionToSettingsSubState(id:String)
	{
		transitioning = true;
		playExitAnimation(function() {
			switch (id)
			{
				case 'notecolor': openSubState(new options.NotesSubState());
				case 'notecolor_rgb': openSubState(new options.NotesSubStateNew());
				case 'controls':  openSubState(new options.ControlsSubState());
				case 'backup':    openSubState(new options.BackupSettingsSubState());
			}
		});
	}

	// ═══════════════════════════════════════════════════════════════════════════
	//  Settings editing view
	// ═══════════════════════════════════════════════════════════════════════════

	function buildSettingsView(optionsArray:Array<Option>, title:String, rpcTitle:String, ?previewMode:Bool = false)
	{
		destroySettingsSprites();

		settingsPreviewMode = previewMode;
		currentPreviewPage = '';

		setOptionsArray = optionsArray;
		descShown = null;
		descPending = null;
		descSettleTime = 0;
		lastSettingsSelected = -1;
		setCurSelected = 0;
		setCurOption = null;
		// setBoyfriend is not cleared: building bf is expensive (character JSON + atlas + animations), so it is reused
		nextAccept = 5;
		holdTime = 0;
		holdValue = 0;
		settingsSprites = [];

		#if desktop
		DiscordClient.changePresence(rpcTitle, null);
		#end

		setGrpOptions = new FlxTypedGroup<FlxTextMenuItem>();
		add(setGrpOptions);

		setGrpTexts = new FlxTypedGroup<FlxTextAttached>();
		add(setGrpTexts);

		setCheckboxGroup = new FlxTypedGroup<CheckboxThingie>();
		add(setCheckboxGroup);

		setDescBox = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		setDescBox.alpha = 0.6;
		add(setDescBox);
		settingsSprites.push(setDescBox);

		setTitleText = new FlxTextMenuItem(75, 40, title, 32);
		setTitleText.alpha = 0.4;
		add(setTitleText);
		settingsSprites.push(setTitleText);

		setDescText = new FlxText(50, 600, 1180, "", 32);
		// OUTLINE_FAST: the description text changes on every selection and a normal OUTLINE border re-rasterizes
		// the full width several times on mobile. OUTLINE_FAST draws the border in the shader and costs ~1/4.
		setDescText.setFormat(Paths.optionsfont(), 32, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE_FAST, FlxColor.BLACK);
		setDescText.scrollFactor.set();
		setDescText.borderSize = 2.4;
		add(setDescText);
		settingsSprites.push(setDescText);

		for (i in 0...setOptionsArray.length)
		{
			var optionText = new FlxTextMenuItem(290, 260, setOptionsArray[i].name, 48);
			optionText.isMenuItem = true;
			optionText.targetY = i;
			setGrpOptions.add(optionText);

			if (setOptionsArray[i].type == 'button')
			{
				optionText.x -= 10;
				optionText.startPosition.x -= 10;
				var valueText = new FlxTextAttached(
					Language.get("option.traceConsole.pressEnter", "[Press ENTER]"),
					36, optionText.width + 80);
				valueText.sprTracker = optionText;
				valueText.copyAlpha = true;
				valueText.ID = i;
				setGrpTexts.add(valueText);
				setOptionsArray[i].setChild(valueText);
			}
			else if (setOptionsArray[i].type == 'bool')
			{
				var checkbox = new CheckboxThingie(optionText.x - 10, optionText.y, setOptionsArray[i].getValue() == true);
				checkbox.sprTracker = optionText;
				checkbox.ID = i;
				setCheckboxGroup.add(checkbox);
			}
			else
			{
				optionText.x -= 10;
				optionText.startPosition.x -= 10;
				var valueText = new FlxTextAttached('' + setOptionsArray[i].getValue(), 48, optionText.width + 80);
				valueText.sprTracker = optionText;
				valueText.copyAlpha = true;
				valueText.ID = i;
				setGrpTexts.add(valueText);
				setOptionsArray[i].setChild(valueText);
			}
			settingsSprites.push(optionText);

			if (setOptionsArray[i].showBoyfriend)
			{
				settingsReloadBoyfriend();
			}
			settingsUpdateText(setOptionsArray[i]);
		}

		// Renderer row: the one page in the menu that gets a picker instead of a value line.
		// Home positions are captured here because the picker moves the rows by retargeting
		// their startPosition, and closing it has to put them back where the page built them.
		settingsRendererID = -1;
		settingsRenderThreadID = -1;
		renderThreadCheckbox = null;
		rowHomeX = [];
		rowHomeY = [];
		for (i in 0...setOptionsArray.length)
		{
			var row = setGrpOptions.members[i];
			rowHomeX.push(row != null ? row.startPosition.x : 280);
			rowHomeY.push(row != null ? row.startPosition.y : 260);
			if (setOptionsArray[i].variable == 'renderer')
				settingsRendererID = i;
			if (setOptionsArray[i].variable == 'renderThread')
				settingsRenderThreadID = i;
		}

		if (settingsRendererID >= 0 && !previewMode)
		{
			rendererShowcase = new RendererShowcase(setOptionsArray[settingsRendererID].options);
			add(rendererShowcase);
		}

		// Render thread row: the same full-page treatment the renderer picker used to get.
		// The two card labels are the localized names of the two modes of this switch.
		// The row's checkbox is tracked so it can be hidden while the showcase is up (it
		// follows the row into the title corner and would sit on top of the header there).
		if (settingsRenderThreadID >= 0 && !previewMode && backend.RenderThread.supported())
		{
			renderThreadShowcase = new RenderThreadShowcase([
				Language.get('option.renderThread.mode.single', 'Single-threaded'),
				Language.get('option.renderThread.mode.threaded', 'Render Thread'),
			]);
			add(renderThreadShowcase);

			for (checkbox in setCheckboxGroup.members)
			{
				if (checkbox != null && checkbox.ID == settingsRenderThreadID)
				{
					renderThreadCheckbox = checkbox;
					break;
				}
			}
		}

		changeSettingsSelection(0, !previewMode);
		settingsReloadCheckboxes();
		settingsSetupNotePreview(optionsArray);

		if (previewMode)
		{
			// Category view shows the complete settings page in a dimmed right-side window.
			setupSettingsPreviewCamera();
			setSettingsPreviewAlpha(0.18);
		}
		else
		{
			#if (TOUCH_CONTROLS || desktop)
			addVirtualPad(LEFT_FULL, A_B_C);
			addPadCamera();
			#end
		}
	}

	function setupSettingsPreviewCamera():Void
	{
		var camX:Int = 460;
		var camW:Int = Std.int(FlxG.width - camX - 20);
		if (camW <= 0) return;

		// Scale the full settings page so it fits inside the right-side preview window.
		var camZoom:Float = camW / FlxG.width;
		previewCam = new flixel.FlxCamera(camX, 0, camW, FlxG.height, camZoom);
		previewCam.bgColor.alpha = 0;
		FlxG.cameras.add(previewCam, false);

		for (s in settingsSprites)
			if (s != null) s.cameras = [previewCam];
		for (item in setGrpOptions.members)
			if (item != null) item.cameras = [previewCam];
		for (item in setGrpTexts.members)
			if (item != null) item.cameras = [previewCam];
		for (item in setCheckboxGroup.members)
			if (item != null) item.cameras = [previewCam];
		if (settingsNotes != null)
			for (note in settingsNotes)
				if (note != null) note.cameras = [previewCam];
		if (setBoyfriend != null)
			setBoyfriend.cameras = [previewCam];
	}

	function setSettingsPreviewAlpha(alpha:Float):Void
	{
		for (s in settingsSprites)
			if (s != null) s.alpha = alpha;
		for (item in setGrpOptions.members)
			if (item != null) item.alpha = alpha;
		for (item in setGrpTexts.members)
			if (item != null) item.alpha = alpha;
		for (item in setCheckboxGroup.members)
			if (item != null) item.alpha = alpha;
		if (settingsNotes != null)
			for (note in settingsNotes)
				if (note != null) note.alpha = alpha;
	}

	function destroySettingsSprites()
	{
		if (previewCam != null)
		{
			FlxG.cameras.remove(previewCam, true);
			previewCam = null;
		}

		if (settingsSprites != null)
		{
			for (s in settingsSprites)
			{
				if (s != null)
				{
					remove(s);
					s.destroy();
				}
			}
		}
		if (setGrpOptions != null) { remove(setGrpOptions); setGrpOptions.destroy(); setGrpOptions = null; }
		if (setGrpTexts != null) { remove(setGrpTexts); setGrpTexts.destroy(); setGrpTexts = null; }
		if (setCheckboxGroup != null) { remove(setCheckboxGroup); setCheckboxGroup.destroy(); setCheckboxGroup = null; }
		// bf is not destroyed: it is kept hidden and reused (rebuilding is expensive) and released with the state
		if (setBoyfriend != null)
		{
			setBoyfriend.visible = false;
			setBoyfriend.active = false;
		}
		if (settingsNotes != null) { remove(settingsNotes); settingsNotes.destroy(); settingsNotes = null; }
		for (t in settingsNotesTween) if (t != null) t.cancel();
		settingsNotesTween = [];
		settingsNoteSkinID = -1;

		// The picker owns sprites of its own; without this every visit would leave another
		// full set of cards, marks and halos behind.
		if (rendererShowcase != null)
		{
			remove(rendererShowcase);
			rendererShowcase.destroy();
			rendererShowcase = null;
		}
		rendererShowcaseOpen = false;
		rendererShowcasePending = false;
		rendererAcceptHeld = false;
		settingsRendererID = -1;

		// Same for the render-thread showcase: its cards, halos, edges, scan line and
		// texts belong to the page and would leak one full set per visit.
		if (renderThreadShowcase != null)
		{
			remove(renderThreadShowcase);
			renderThreadShowcase.destroy();
			renderThreadShowcase = null;
		}
		renderThreadShowcaseOpen = false;
		renderThreadShowcasePending = false;
		renderThreadAcceptHeld = false;
		renderThreadCheckbox = null;
		settingsRenderThreadID = -1;

		rowHomeX = [];
		rowHomeY = [];
		bgTint = 0;
	}

	/**
	 * 0.7.3+ note-skin preview: when the options page has a noteSkin option, four StrumNotes are shown
	 * at the top and refreshed on every skin change (same as the 0.6.3/0.7.3 VisualsUI).
	 */
	function settingsSetupNotePreview(optionsArray:Array<Option>)
	{
		if (settingsNotes != null) { remove(settingsNotes); settingsNotes.destroy(); settingsNotes = null; }
		settingsNoteSkinID = -1;
		for (t in settingsNotesTween) if (t != null) t.cancel();
		settingsNotesTween = [];

		var hasNoteSkin:Bool = false;
		for (i in 0...optionsArray.length)
		{
			var opt:Option = optionsArray[i];
			// The preview follows the note-skin and note-style options (Old = flat / New = 0.7.3 atlas)
			if (opt.variable == 'noteSkin' || opt.variable == 'noteStyle')
			{
				hasNoteSkin = true;
				// Preview slide-in row: prefer noteSkin, fall back to noteStyle
				if (opt.variable == 'noteSkin' || settingsNoteSkinID < 0)
					settingsNoteSkinID = i;
				var prevOnChange:Void->Void = opt.onChange;
				opt.onChange = function() {
					if (prevOnChange != null) prevOnChange();
					settingsReloadNoteSkin();
				};
			}
		}
		if (!hasNoteSkin) return;

		settingsNotes = new FlxTypedGroup<StrumNote>();
		add(settingsNotes);
		settingsNotesTween = [];
		for (i in 0...4)
		{
			var note:StrumNote = new StrumNote(370 + (560 / 4) * i, -200, i, 0);
			// Preview texture follows noteStyle (Old = flat NOTE_assets, New = noteSkins/NOTE_assets)
			note.texture = Note.defaultNoteSkin;
			note.reloadNote();
			note.centerOffsets();
			note.centerOrigin();
			note.playAnim('static');
			settingsNotes.add(note);
		}
		settingsNotes.visible = true;
		settingsReloadNoteSkin();
	}

	/** Refreshes the preview for the current noteSkin (StrumNote.reloadNote resolves the skin suffix). */
	function settingsReloadNoteSkin()
	{
		if (settingsNotes == null) return;
		for (note in settingsNotes)
		{
			// A noteStyle change needs the base texture swapped too; reloadNote alone only appends the skin suffix
			note.texture = Note.defaultNoteSkin;
			// The texture setter cannot be used: texture stays the base name (NOTE_assets), so changing the skin
			// leaves the value unchanged and the setter short-circuits. reloadNote re-resolves it via getNoteSkinPostfix.
			note.reloadNote();
			note.centerOffsets();
			note.centerOrigin();
			note.playAnim('static');
		}
	}

	function updateSettingsView(elapsed:Float)
	{
		updateDeferredDescription(elapsed);

		updateBackgroundTint(elapsed);

		// A page that lands on the renderer row the moment it is built (a mod can reorder
		// the Graphics page) asks for the picker while the slide-in is still running.
		// Opening it there looks like a glitch, so it is raised once the page has settled.
		if (rendererShowcasePending && !transitioning)
		{
			rendererShowcasePending = false;
			openRendererShowcase();
		}

		// Same queued-open rule for the render-thread showcase: a page can land on its row
		// while the slide-in is still running, and opening it under the transition reads as
		// a glitch.
		if (renderThreadShowcasePending && !transitioning)
		{
			renderThreadShowcasePending = false;
			openRenderThreadShowcase();
		}

		// Keyboard always wins on the frame it is used; mouse is ignored that frame.
		var keyboardUsed:Bool = controls.UI_UP_P || controls.UI_DOWN_P
			|| controls.ACCEPT || controls.BACK || controls.UI_LEFT_P || controls.UI_RIGHT_P
			|| controls.RESET;

		if (!keyboardUsed)
		{
			if (FlxG.mouse.wheel != 0)
			{
				changeSettingsSelection(-FlxG.mouse.wheel);
				FlxG.sound.play(Paths.sound('scrollMenu'));
			}

			// Clicks on the virtual pad must not fall through to the option row (double trigger)
			if (FlxG.mouse.justPressed && !(virtualPad != null && virtualPad.isMouseOverAnyButton()))
			{
				for (checkbox in setCheckboxGroup)
				{
					// Hidden checkboxes (the render-thread row while its showcase is up) must not
					// answer clicks through their old hitbox.
					if (checkbox.visible && FlxG.mouse.overlaps(checkbox))
					{
						setCurSelected = checkbox.ID;
						changeSettingsSelection(0);
						FlxG.sound.play(Paths.sound('scrollMenu'));
						setOptionsArray[checkbox.ID].setValue(!setOptionsArray[checkbox.ID].getValue());
						setOptionsArray[checkbox.ID].change();
						settingsReloadCheckboxes();
						break;
					}
				}
				for (text in setGrpTexts)
				{
					if (FlxG.mouse.overlaps(text))
					{
						setCurSelected = text.ID;
						changeSettingsSelection(0);

						var option = setOptionsArray[text.ID];
						if (option.type == 'string' || option.type == 'int'
							|| option.type == 'float' || option.type == 'percent')
						{
							// The picker was already raised by the click moving the cursor onto the Renderer
							// row, and stacking the value popup on it is the overlap this row must not make.
							if (!rendererRowOwnsInput()) openOptionPopup(option);
						}
						else if (option.type == 'button')
						{
							// Touch / mouse click on an action row = ACCEPT, which runs its onChange.
							FlxG.sound.play(Paths.sound('scrollMenu'));
							option.setValue((option.getValue() == true) ? false : true);
							option.change();
						}
						break;
					}
				}
			}
		}

		// A click or tap on a card asks for that renderer - the same question ACCEPT asks,
		// just aimed at the card under the pointer instead of the highlighted one.
		if (rendererShowcaseOpen && !keyboardUsed && FlxG.mouse.justPressed
			&& !(virtualPad != null && virtualPad.isMouseOverAnyButton()))
		{
			var card:Int = rendererShowcase.hoveredCard(FlxG.camera);
			if (card >= 0) requestRendererConfirm(card);
		}

		// A click or tap on a render-thread card picks that mode straight away - this switch
		// never asks for confirmation, so the card under the pointer is the choice.
		if (renderThreadShowcaseOpen && renderThreadShowcase != null && !keyboardUsed && FlxG.mouse.justPressed
			&& !(virtualPad != null && virtualPad.isMouseOverAnyButton()))
		{
			var card:Int = renderThreadShowcase.hoveredCard(FlxG.camera);
			if (card >= 0) applyRenderThreadChoice(card);
		}

		if (controls.UI_UP_P)   changeSettingsSelection(-1);
		if (controls.UI_DOWN_P) changeSettingsSelection(1);

		if (controls.BACK)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'));
			settingsSaveState();
			switchToCategory();
			return;
		}

		if (nextAccept <= 0)
		{
			// ACCEPT on the Renderer row asks for the highlighted card. It never writes the
			// preference on its own - requestRendererConfirm() is what raises the panel.
			// controls.ACCEPT is a level (true while the key is held), so the ask is
			// edge-triggered by hand.
			if (rendererShowcaseOpen && setCurOption != null && setCurOption.variable == 'renderer')
			{
				if (controls.ACCEPT && !rendererAcceptHeld)
				{
					rendererAcceptHeld = true;
					requestRendererConfirm(rendererShowcase.selected);
				}
				else if (!controls.ACCEPT)
					rendererAcceptHeld = false;
			}
			// Render thread showcase: Left/Right and ACCEPT both switch between the two
			// cards, and the choice is written immediately (no confirmation, exactly like the
			// checkbox it replaces). The generic checkbox path below must not also fire.
			if (setCurOption != null && setCurOption.variable == 'renderThread'
				&& renderThreadShowcaseOpen && renderThreadShowcase != null)
			{
				if (controls.UI_LEFT_P || controls.UI_RIGHT_P)
				{
					var target:Int = renderThreadShowcase.selected + (controls.UI_RIGHT_P ? 1 : -1);
					if (target < 0) target = 1;
					else if (target > 1) target = 0;
					applyRenderThreadChoice(target);
				}

				if (controls.ACCEPT && !renderThreadAcceptHeld)
				{
					renderThreadAcceptHeld = true;
					applyRenderThreadChoice(1 - renderThreadShowcase.selected);
				}
				else if (!controls.ACCEPT)
					renderThreadAcceptHeld = false;
			}

			var usesCheckbox = (setCurOption != null && (setCurOption.type == 'bool' || setCurOption.type == 'button'));

			if (usesCheckbox && !renderThreadRowOwnsInput())
			{
				if (controls.ACCEPT)
				{
					FlxG.sound.play(Paths.sound('scrollMenu'));
					setCurOption.setValue((setCurOption.getValue() == true) ? false : true);
					setCurOption.change();
					settingsReloadCheckboxes();
				}
			}
			else if (setCurOption != null && !renderThreadRowOwnsInput())
			{
				if (controls.ACCEPT && !rendererRowOwnsInput() && (setCurOption.type == 'string'
					|| setCurOption.type == 'int' || setCurOption.type == 'float'
					|| setCurOption.type == 'percent'))
				{
					openOptionPopup(setCurOption);
					return;
				}

				var isWindowMode:Bool = (setCurOption.variable == 'windowedmode');

				// The picker owns Left/Right on its row: the string cycling below would commit a
				// value on the key press, which is exactly what this row must not do. Left/Right
				// only moves the highlight; ACCEPT (a few lines up) is what asks for the switch.
				var rendererRow:Bool = rendererRowOwnsInput();

				if (rendererRow && (controls.UI_LEFT_P || controls.UI_RIGHT_P) && setCurOption.options != null)
				{
					var count:Int = setCurOption.options.length;
					var target:Int = rendererShowcase != null ? rendererShowcase.selected + (controls.UI_RIGHT_P ? 1 : -1) : 0;
					if (target < 0) target = count - 1;
					else if (target >= count) target = 0;
					rendererNavigate(target);
				}
				else if (!rendererRow && (controls.UI_LEFT || controls.UI_RIGHT))
				{
					var pressed = (controls.UI_LEFT_P || controls.UI_RIGHT_P);
					if (holdTime > 0.5 || pressed)
					{
						if (pressed)
						{
							var add:Dynamic = null;
							if (setCurOption.type != 'string')
								add = controls.UI_LEFT ? -setCurOption.changeValue : setCurOption.changeValue;

							switch (setCurOption.type)
							{
								case 'int' | 'float' | 'percent':
									holdValue = setCurOption.getValue() + add;
									if (holdValue < setCurOption.minValue) holdValue = setCurOption.minValue;
									else if (holdValue > setCurOption.maxValue) holdValue = setCurOption.maxValue;

									switch (setCurOption.type)
									{
										case 'int':
											holdValue = Math.round(holdValue);
											setCurOption.setValue(holdValue);
										case 'float' | 'percent':
											holdValue = FlxMath.roundDecimal(holdValue, setCurOption.decimals);
											setCurOption.setValue(holdValue);
									}
									settingsUpdateText(setCurOption);
									setCurOption.change();
									FlxG.sound.play(Paths.sound('scrollMenu'));

								case 'string':
									var num:Int = setCurOption.curOption;
									if (controls.UI_LEFT_P) --num;
									else num++;

									if (num < 0) num = setCurOption.options.length - 1;
									else if (num >= setCurOption.options.length) num = 0;

									setCurOption.curOption = num;
									setCurOption.setValue(setCurOption.options[num]);
									settingsUpdateText(setCurOption);

									if (!isWindowMode) setCurOption.change();
									FlxG.sound.play(Paths.sound('scrollMenu'));
							}
						}
						else if (setCurOption.type != 'string')
						{
							holdValue += setCurOption.scrollSpeed * elapsed * (controls.UI_LEFT ? -1 : 1);
							if (holdValue < setCurOption.minValue) holdValue = setCurOption.minValue;
							else if (holdValue > setCurOption.maxValue) holdValue = setCurOption.maxValue;

							switch (setCurOption.type)
							{
								case 'int':
									setCurOption.setValue(Math.round(holdValue));
								case 'float' | 'percent':
									setCurOption.setValue(FlxMath.roundDecimal(holdValue, setCurOption.decimals));
							}
							settingsUpdateText(setCurOption);
							setCurOption.change();
						}
					}

					if (setCurOption.type != 'string') holdTime += elapsed;
				}
				else if (controls.UI_LEFT_R || controls.UI_RIGHT_R)
				{
					settingsClearHold();
				}

				if (isWindowMode && controls.ACCEPT)
				{
					FlxG.sound.play(Paths.sound('confirmMenu'));
					setCurOption.change();
				}
			}

			if (#if (TOUCH_CONTROLS || desktop) (virtualPad != null && virtualPad.buttonC.justPressed) || #end controls.RESET)
			{
				for (i in 0...setOptionsArray.length)
				{
					var leOption = setOptionsArray[i];
					// A button row is an action with no default to restore; RESET must not run its onChange.
					if (leOption.type == 'button')
						continue;
					// The Renderer row changes a backend that needs a restart and a confirmation,
					// so a bulk reset must not switch it behind the player's back.
					if (leOption.variable == 'renderer')
						continue;
					leOption.setValue(leOption.defaultValue);
					if (leOption.type != 'bool')
					{
						if (leOption.type == 'string')
							leOption.curOption = leOption.options.indexOf(leOption.getValue());
						settingsUpdateText(leOption);
					}
					leOption.change();
				}
				FlxG.sound.play(Paths.sound('cancelMenu'));
				settingsReloadCheckboxes();
			}
		}

		if (setBoyfriend != null && !setBoyfriend.isAnimationNull() && setBoyfriend.isAnimationFinished())
			setBoyfriend.dance();

		if (nextAccept > 0) nextAccept -= 1;
	}

	function settingsUpdateText(option:Option)
	{
		var text:String = option.displayFormat;
		var val:Dynamic = option.getValue();
		if (option.type == 'percent') val *= 100;
		else if (option.type == 'string') val = option.localizedValueText(val);
		var def:Dynamic = option.defaultValue;
		// A button row's child is the "[Press ENTER]" label, which has no %v to show and must not be overwritten.
		if (option.type != 'button')
			option.text = text.replace('%v', val).replace('%d', def);
		if (option.child != null)
		{
			var parentText = setGrpOptions.members[setOptionsArray.indexOf(option)];
			if (parentText != null)
				option.child.offsetX = parentText.width + 80;
		}
	}

	/**
	 * Re-reads the text of one saved option. Global shortcuts (F11 window mode) change
	 * ClientPrefs while this page can be open, and the row would otherwise keep showing the
	 * value from before the key press until the page is rebuilt.
	 */
	public function refreshOptionsText(variable:String):Void
	{
		if (setOptionsArray == null) return;
		for (opt in setOptionsArray)
			if (opt != null && opt.variable == variable) settingsUpdateText(opt);
	}

	function settingsClearHold()
	{
		if (holdTime > 0.5) FlxG.sound.play(Paths.sound('scrollMenu'));
		holdTime = 0;
	}

	function openOptionPopup(option:Option):Void
	{
		if (option == null) return;
		optionPopupOpen = true;
		#if (TOUCH_CONTROLS || desktop)
		removeVirtualPad();
		#end
		openSubState(new OptionPopupSubState(option, function() {
			settingsUpdateText(option);
		}));
	}

	/**
	 * Shows the description of the current row.
	 *
	 * A single move renders right away and the description panel stays exactly as tall
	 * as the text it shows. While the player keeps moving (fast scrolling, a mouse
	 * wheel) the intermediate descriptions are replaced before they can be read, so
	 * only the one the cursor settles on is rasterized - one text update per scroll
	 * burst instead of one per step.
	 *
	 * (A constant-height text field would let FlxText reuse its bitmap instead of
	 * reallocating it, but the panel is sized from that field, so it was tried and
	 * reverted: it left a large empty box around short descriptions.)
	 */
	function requestSettingsDescription():Void
	{
		if (setDescText == null || setOptionsArray == null || setOptionsArray.length == 0) return;

		var desc:String = setOptionsArray[setCurSelected].description;

		if (desc == descShown)
		{
			descPending = null;
			return;
		}

		if (descSettleTime > 0)
		{
			descPending = desc;
			descSettleTime = DESC_SETTLE;
			return;
		}

		descPending = null;
		descSettleTime = DESC_SETTLE;
		applySettingsDescription(desc);
	}

	/** Rasterizes a description into the label (the expensive half of a cursor move). */
	function applySettingsDescription(desc:String):Void
	{
		descShown = desc;
		setDescText.text = desc;
		setDescText.screenCenter(Y);
		setDescText.y += 270;

		// Long descriptions (and the live status line the texture-compression row appends)
		// used to run off the bottom edge. Pin the field to the bottom instead of the centre
		// offset whenever it would not fit, so every page keeps its text on screen.
		var maxBottom:Float = FlxG.height - 30;
		if (setDescText.y + setDescText.height > maxBottom)
			setDescText.y = maxBottom - setDescText.height;

		setDescBox.setPosition(setDescText.x - 10, setDescText.y - 10);
		setDescBox.setGraphicSize(Std.int(setDescText.width + 20), Std.int(setDescText.height + 25));
		setDescBox.updateHitbox();
	}

	/** Renders a deferred description once the cursor has stopped moving. */
	function updateDeferredDescription(elapsed:Float):Void
	{
		if (descSettleTime <= 0) return;

		descSettleTime -= elapsed;
		if (descSettleTime > 0 || descPending == null) return;

		var pending:String = descPending;
		descPending = null;
		applySettingsDescription(pending);
	}

	function changeSettingsSelection(change:Int = 0, ?playSound:Bool = true)
	{
		setCurSelected += change;
		if (setCurSelected < 0) setCurSelected = setOptionsArray.length - 1;
		if (setCurSelected >= setOptionsArray.length) setCurSelected = 0;

		requestSettingsDescription();

		var bullShit:Int = 0;
		for (item in setGrpOptions.members)
		{
			item.targetY = bullShit - setCurSelected;
			bullShit++;
			item.alpha = 0.6;
			if (item.targetY == 0) item.alpha = 1;
		}
		for (text in setGrpTexts)
		{
			text.alpha = 0.6;
			if (text.ID == setCurSelected) text.alpha = 1;
		}

		if (setBoyfriend != null)
			setBoyfriend.visible = setOptionsArray[setCurSelected].showBoyfriend;

		// 0.7.3+ note-skin preview: slides in while the note-skin row is selected and
		// out when it leaves. Only a transition re-runs the slide: the old code
		// cancelled and re-created four tweens on *every* cursor move of the page.
		if (settingsNotes != null && settingsNoteSkinID >= 0
			&& (lastSettingsSelected == settingsNoteSkinID) != (setCurSelected == settingsNoteSkinID))
		{
			var targetY:Float = (setCurSelected == settingsNoteSkinID) ? 120 : -200;
			for (i in 0...settingsNotes.members.length)
			{
				var note:StrumNote = settingsNotes.members[i];
				if (note == null) continue;
				if (settingsNotesTween[i] != null) settingsNotesTween[i].cancel();
				settingsNotesTween[i] = FlxTween.tween(note, {y: targetY},
					Math.abs(note.y - targetY) / 600, {ease: FlxEase.quadInOut});
			}
		}

		// Crossing into or out of the renderer row hands the page over to (or back from) the
		// picker. Every route into a row - keys, wheel, mouse, touch, RESET - ends here, so
		// this is the only place the transition has to be hooked.
		updateRendererShowcase(lastSettingsSelected, setCurSelected);
		// Same crossing rule for the render-thread row: entering or leaving it opens and
		// closes its showcase. Every route into a row ends here, so this covers keys,
		// wheel, mouse, touch and RESET.
		updateRenderThreadShowcase(lastSettingsSelected, setCurSelected);

		lastSettingsSelected = setCurSelected;
		setCurOption = setOptionsArray[setCurSelected];
		if (playSound == true)
			FlxG.sound.play(Paths.sound('scrollMenu'));
	}

	function settingsReloadBoyfriend()
	{
		// Building bf parses the character JSON, loads atlases and rebuilds every animation: tens of
		// milliseconds on mobile. It is built once per OptionsState and reused across page visits.
		if (setBoyfriend == null)
		{
			setBoyfriend = new Character(840, 170, 'bf', true);
			setBoyfriend.setGraphicSize(Std.int(setBoyfriend.width * 0.75));
			setBoyfriend.updateHitbox();
			add(setBoyfriend);
		}
		else
		{
			// The preview camera may still be attached from previewMode; restore the default ones
			setBoyfriend.cameras = null;
			setBoyfriend.active = true;
		}
		if (!setBoyfriend.isAnimationNull())
			setBoyfriend.dance();
		setBoyfriend.visible = false;
	}

	function settingsReloadCheckboxes()
	{
		for (checkbox in setCheckboxGroup)
			checkbox.daValue = (setOptionsArray[checkbox.ID].getValue() == true);
	}

	function settingsSaveState()
	{
		ClientPrefs.saveSettings();
	}

	// ═══════════════════════════════════════════════════════════════════════════
	//  Renderer picker
	//
	//  0.2.2 builds none of this: backend.RendererChoice.IN_GAME_PICKER is false, the
	//  Renderer row is absent and settingsRendererID stays -1, so every function below
	//  returns at its first guard. Kept for the version that reopens the picker.
	// ═══════════════════════════════════════════════════════════════════════════

	/** The Renderer option on the current page, or null when this page has none. */
	function rendererOption():Option
	{
		if (settingsRendererID < 0 || setOptionsArray == null || settingsRendererID >= setOptionsArray.length)
			return null;
		return setOptionsArray[settingsRendererID];
	}

	/**
	 * True while the Renderer row owns the input.
	 *
	 * The picker *is* the editor for that row - Left/Right and the cards are the whole
	 * interaction - so the generic value popup must not open on top of it. It did, and the two
	 * panels landed on each other. The queued-open frame is covered too: ENTER can arrive while
	 * the page is still sliding in, before the picker has been raised.
	 */
	function rendererRowOwnsInput():Bool
	{
		return setCurOption != null && setCurOption.variable == 'renderer'
			&& (rendererShowcaseOpen || rendererShowcasePending);
	}

	/**
	 * Whether a card may actually be picked.
	 *
	 * Only a renderer this build and this platform can honour is selectable, and the answer
	 * comes from one place (backend.RendererChoice, through ClientPrefs.rendererAccepted) so
	 * the menu and the save-file clamp can never disagree.
	 */
	function rendererSelectable(index:Int):Bool
	{
		var opt:Option = rendererOption();
		if (opt == null || opt.options == null || index < 0 || index >= opt.options.length) return false;
		return ClientPrefs.rendererAccepted(opt.options[index]);
	}

	/** Index of the renderer that is currently saved for the next launch. */
	function savedRendererIndex():Int
	{
		var opt:Option = rendererOption();
		if (opt == null || opt.options == null) return 0;
		var found:Int = opt.options.indexOf(Std.string(opt.getValue()));
		return found < 0 ? 0 : found;
	}

	/** Why a card cannot be taken, in the player's language. */
	function rendererRefusalText():String
	{
		if (!backend.RendererChoice.available())
			return Language.get('option.renderer.notice.unavailable',
				'This build has no Vulkan backend, so OpenGL is the only renderer here.');
		return Language.get('option.renderer.notice.refused',
			'That renderer is not available in this build.');
	}

	/**
	 * Opens or closes the picker.
	 *
	 * The rows are never tweened here: FlxTextMenuItem lerps towards startPosition every
	 * frame, so retargeting that point *is* the slide, and the rows keep exactly the easing
	 * they use for every other cursor move.
	 */
	function setRendererPickerOpen(open:Bool, ?instant:Bool = false):Void
	{
		if (rendererShowcase == null || settingsRendererID < 0) return;
		if (rendererShowcaseOpen == open) return;
		rendererShowcaseOpen = open;

		for (i in 0...setGrpOptions.length)
		{
			var item = setGrpOptions.members[i];
			if (item == null || i >= rowHomeX.length) continue;

			if (i == settingsRendererID)
			{
				// The row itself stays readable - it is the header of the picker - so it is
				// pulled up and left into the corner the page title normally sits in.
				item.startPosition.x = open ? PICKER_ROW_X : rowHomeX[i];
				item.startPosition.y = open ? PICKER_ROW_Y : rowHomeY[i];
			}
			else
			{
				// Everything else retreats past the left edge. The offset is deliberately larger
				// than the screen so nothing can peek back in on a narrow window.
				item.startPosition.x = open ? rowHomeX[i] - ROW_RETREAT : rowHomeX[i];
				item.startPosition.y = rowHomeY[i];
			}

			if (instant == true) item.snapToPosition();
		}

		// The page title would land on top of the moved row, and the description panel sits
		// exactly where the picker's hint and notice go: both step aside for the duration.
		// (A three-line description is tall enough that merely dimming it still collided.)
		if (setTitleText != null)
		{
			if (open) rendererTitleAlpha = setTitleText.alpha;
			setTitleText.alpha = open ? 0 : rendererTitleAlpha;
		}
		// Faded, not toggled: a hard cut at the same moment the rows start sliding reads as
		// a glitch, and a tween makes the panel slide out of the way with them. cancelTweensOf
		// keeps a fast open/close from stacking two tweens on the same property.
		if (setDescText != null)
		{
			FlxTween.cancelTweensOf(setDescText, ['alpha']);
			FlxTween.tween(setDescText, {alpha: open ? 0 : 1}, 0.18, {ease: FlxEase.quadOut});
		}
		if (setDescBox != null)
		{
			FlxTween.cancelTweensOf(setDescBox, ['alpha']);
			FlxTween.tween(setDescBox, {alpha: open ? 0 : 0.6}, 0.18, {ease: FlxEase.quadOut});
		}
	}

	/**
	 * Called from changeSettingsSelection with the row the cursor came from and the one it
	 * landed on. Only a transition onto or off the Renderer row does anything.
	 */
	function updateRendererShowcase(previous:Int, current:Int):Void
	{
		if (rendererShowcase == null || settingsRendererID < 0) return;

		var wasOn:Bool = (previous == settingsRendererID);
		var isOn:Bool = (current == settingsRendererID);
		if (wasOn == isOn) return;

		if (isOn)
		{
			// The page was still sliding in when the cursor landed here, so the picker is
			// raised once that transition has finished.
			if (transitioning)
			{
				rendererShowcasePending = true;
				return;
			}
			openRendererShowcase();
		}
		else
		{
			closeRendererShowcase();
		}
	}

	function openRendererShowcase():Void
	{
		var opt:Option = rendererOption();
		if (opt == null || rendererShowcase == null || rendererShowcaseOpen) return;

		rendererShowcasePending = false;

		var index:Int = 0;
		if (opt.options != null)
		{
			var found:Int = opt.options.indexOf(Std.string(opt.getValue()));
			if (found >= 0) index = found;
		}

		rendererShowcase.enter(index);
		// The notice line reports the live state (which backend draws this frame, what is
		// only saved, whether the last launch fell back), so it is rebuilt on every open.
		rendererShowcase.refreshNotice();
		setRendererPickerOpen(true);
	}

	function closeRendererShowcase(?instant:Bool = false):Void
	{
		if (rendererShowcase == null || !rendererShowcaseOpen) return;
		rendererShowcase.leave();
		if (instant == true) rendererShowcase.hideNow();
		setRendererPickerOpen(false, instant);
	}

	/**
	 * Moves the highlight onto a card. Nothing is saved, nothing is confirmed: browsing the
	 * two renderers must stay free, and the preference only moves in applyRendererChoice().
	 */
	function rendererNavigate(index:Int):Void
	{
		if (rendererShowcase == null) return;
		if (rendererShowcase.selected == index) return;

		FlxG.sound.play(Paths.sound('scrollMenu'));
		rendererShowcase.select(index);
		rendererShowcase.refreshNotice();
	}

	/**
	 * Asks before a card is taken.
	 *
	 * This is the "confirm first" half of the row: the picker only proposes, and the actual
	 * write happens in applyRendererChoice() once RendererConfirmSubState answers yes. A card
	 * this build cannot honour is refused here instead (denied sound, the card lights up for
	 * a moment, the notice says why), and a card that is already saved has nothing to confirm.
	 */
	function requestRendererConfirm(index:Int):Void
	{
		var opt:Option = rendererOption();
		if (opt == null || opt.options == null) return;
		if (index < 0 || index >= opt.options.length) return;
		if (rendererConfirmOpen) return;

		if (rendererShowcase != null) rendererShowcase.select(index);

		if (!rendererSelectable(index))
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.7);
			if (rendererShowcase != null) rendererShowcase.deny(index, rendererRefusalText());
			return;
		}

		if (index == savedRendererIndex())
		{
			// Already the saved renderer: answer the press, but there is nothing to confirm.
			FlxG.sound.play(Paths.sound('scrollMenu'));
			if (rendererShowcase != null) rendererShowcase.flashNotice();
			return;
		}

		var from:String = opt.options[savedRendererIndex()];
		var to:String = opt.options[index];

		var message:String = Language.get('option.renderer.confirm.message',
			'The renderer is chosen while the game starts, so the switch takes effect on the next launch.\n'
			+ 'If Vulkan cannot start on this device, the engine writes OpenGL back into your settings by itself -'
			+ ' a broken driver can never leave you on a black window.');

		rendererConfirmOpen = true;
		openRendererConfirm(
			Language.get('option.renderer.confirm.title', 'Switch the renderer?'),
			from + '  →  ' + to,
			message,
			function()
			{
				applyRendererChoice(index);
			},
			function()
			{
				cancelRendererChoice();
			}
		);
	}

	/** Opens the confirmation panel and takes this page's input away until it closes. */
	function openRendererConfirm(title:String, target:String, message:String, onConfirm:Void->Void,
		onCancel:Void->Void):Void
	{
		// Same reason openOptionPopup() drops the pad: two pads (this page's and the panel's)
		// would both answer the same key, and the panel's would sit behind the dimmer.
		#if (TOUCH_CONTROLS || desktop)
		removeVirtualPad();
		#end

		openSubState(new RendererConfirmSubState(title, target, message, onConfirm, onCancel));
	}

	/**
	 * Writes the confirmed choice. The only place the saved renderer changes.
	 *
	 * The value is only a *preference* for the next launch - the backend that is drawing this
	 * frame cannot be swapped under a running game - so the row and the notice line are
	 * re-pointed to say "saved, applies on the next launch" instead of pretending otherwise.
	 */
	function applyRendererChoice(index:Int):Void
	{
		var opt:Option = rendererOption();
		if (opt == null || opt.options == null) return;
		if (index < 0 || index >= opt.options.length) return;
		if (!rendererSelectable(index)) return;

		opt.curOption = index;
		opt.setValue(opt.options[index]);
		settingsUpdateText(opt);
		opt.change();
		settingsSaveState();
	}

	/** The player said no: put the highlight back where the saved value is. */
	function cancelRendererChoice():Void
	{
		if (rendererShowcase == null) return;

		rendererShowcase.select(savedRendererIndex());
		rendererShowcase.refreshNotice();
	}

	/**
	 * Renderer row onChange.
	 *
	 * Runs once the confirmed choice has been written: the picker moves onto the saved card
	 * and the notice line is rebuilt, so the row describes what will happen on the next
	 * launch rather than what is drawing right now.
	 */
	function onChangeRenderer()
	{
		if (rendererShowcase == null) return;

		rendererShowcase.select(savedRendererIndex());
		rendererShowcase.refreshNotice();
		if (rendererShowcaseOpen) rendererShowcase.flashNotice();
	}


	// ═══════════════════════════════════════════════════════════════════════════
	//  Render thread showcase
	// ═══════════════════════════════════════════════════════════════════════════

	/** The render-thread option on the current page, or null when this page has none. */
	function renderThreadOption():Option
	{
		if (settingsRenderThreadID < 0 || setOptionsArray == null
			|| settingsRenderThreadID >= setOptionsArray.length)
			return null;
		return setOptionsArray[settingsRenderThreadID];
	}

	/**
	 * True while the render-thread row owns the input.
	 *
	 * The showcase *is* the editor for that row (Left/Right and ACCEPT move between its two
	 * cards), so the generic checkbox handler must not fire as well. The queued-open frame is
	 * covered too: the cursor can land on the row while the page is still sliding in.
	 */
	function renderThreadRowOwnsInput():Bool
	{
		return setCurOption != null && setCurOption.variable == 'renderThread'
			&& (renderThreadShowcaseOpen || renderThreadShowcasePending);
	}

	/** Index of the mode saved for the next launch (0 = single-threaded, 1 = render thread). */
	function savedRenderThreadIndex():Int
	{
		return (ClientPrefs.data != null && ClientPrefs.data.renderThread == true) ? 1 : 0;
	}

	/**
	 * Opens or closes the showcase, moving the rows the same way the renderer picker does:
	 * the target row parks in the title corner, every other row retreats past the left edge,
	 * the page title and description fade out, and the row's checkbox hides.
	 */
	function setRenderThreadPickerOpen(open:Bool, ?instant:Bool = false):Void
	{
		if (renderThreadShowcase == null || settingsRenderThreadID < 0) return;
		if (renderThreadShowcaseOpen == open) return;
		renderThreadShowcaseOpen = open;

		for (i in 0...setGrpOptions.length)
		{
			var item = setGrpOptions.members[i];
			if (item == null || i >= rowHomeX.length) continue;

			if (i == settingsRenderThreadID)
			{
				item.startPosition.x = open ? PICKER_ROW_X : rowHomeX[i];
				item.startPosition.y = open ? PICKER_ROW_Y : rowHomeY[i];
			}
			else
			{
				item.startPosition.x = open ? rowHomeX[i] - ROW_RETREAT : rowHomeX[i];
				item.startPosition.y = rowHomeY[i];
			}

			if (instant == true) item.snapToPosition();
		}

		// The checkbox follows the row into the title corner, where it would sit on top of
		// the header. Hidden while the showcase is up, restored when it closes.
		if (renderThreadCheckbox != null)
			renderThreadCheckbox.visible = !open;

		if (setTitleText != null)
		{
			if (open) renderThreadTitleAlpha = setTitleText.alpha;
			setTitleText.alpha = open ? 0 : renderThreadTitleAlpha;
		}
		if (setDescText != null)
		{
			FlxTween.cancelTweensOf(setDescText, ['alpha']);
			FlxTween.tween(setDescText, {alpha: open ? 0 : 1}, 0.18, {ease: FlxEase.quadOut});
		}
		if (setDescBox != null)
		{
			FlxTween.cancelTweensOf(setDescBox, ['alpha']);
			FlxTween.tween(setDescBox, {alpha: open ? 0 : 0.6}, 0.18, {ease: FlxEase.quadOut});
		}
	}

	/** Called from changeSettingsSelection; only crossing onto or off the row acts. */
	function updateRenderThreadShowcase(previous:Int, current:Int):Void
	{
		if (renderThreadShowcase == null || settingsRenderThreadID < 0) return;

		var wasOn:Bool = (previous == settingsRenderThreadID);
		var isOn:Bool = (current == settingsRenderThreadID);
		if (wasOn == isOn) return;

		if (isOn)
		{
			if (transitioning)
			{
				renderThreadShowcasePending = true;
				return;
			}
			openRenderThreadShowcase();
		}
		else
		{
			closeRenderThreadShowcase();
		}
	}

	function openRenderThreadShowcase():Void
	{
		var opt:Option = renderThreadOption();
		if (opt == null || renderThreadShowcase == null || renderThreadShowcaseOpen) return;

		renderThreadShowcasePending = false;
		renderThreadShowcase.enter(savedRenderThreadIndex());
		renderThreadShowcase.refreshNotice();
		setRenderThreadPickerOpen(true);
	}

	function closeRenderThreadShowcase(?instant:Bool = false):Void
	{
		if (renderThreadShowcase == null || !renderThreadShowcaseOpen) return;
		renderThreadShowcase.leave();
		if (instant == true) renderThreadShowcase.hideNow();
		setRenderThreadPickerOpen(false, instant);
	}

	/**
	 * Applies one of the two cards.
	 *
	 * The switch takes effect on the next launch and never asks for confirmation, so the
	 * choice is written here at once: the option's onChange mirrors it into
	 * renderThread.txt and saves the settings. Picking the card that is already current
	 * just answers the press with a notice flash.
	 */
	function applyRenderThreadChoice(index:Int):Void
	{
		var opt:Option = renderThreadOption();
		if (opt == null || renderThreadShowcase == null) return;

		var target:Int = index <= 0 ? 0 : 1;
		var value:Bool = target == 1;
		if (value == (opt.getValue() == true))
		{
			FlxG.sound.play(Paths.sound('scrollMenu'));
			renderThreadShowcase.select(target);
			renderThreadShowcase.refreshNotice();
			renderThreadShowcase.flashNotice();
			return;
		}

		renderThreadShowcase.select(target);
		opt.setValue(value);
		settingsUpdateText(opt);
		opt.change();
		settingsReloadCheckboxes();
		renderThreadShowcase.refreshNotice();
		renderThreadShowcase.flashNotice();
		FlxG.sound.play(Paths.sound('scrollMenu'));
	}

	/**
	 * Tilts the menu background towards the open showcase's colour: the renderer picker's
	 * violet, or the render-thread showcase's deep teal.
	 *
	 * Driven by a lerped 0..1 value instead of a FlxTween so a quick open/close cannot leave
	 * a half-applied colour behind; the endpoints snap so the category view, which resets the
	 * colour itself, always starts from the exact menu blue.
	 */
	function updateBackgroundTint(elapsed:Float):Void
	{
		if (bg == null) return;

		var target:Int = BG_MENU;
		if (rendererShowcaseOpen) target = BG_PICKER;
		else if (renderThreadShowcaseOpen) target = BG_THREAD;

		bgTint = FlxMath.lerp(bgTint, target == BG_MENU ? 0 : 1, 1 - Math.exp(-elapsed * 7));
		if (bgTint < 0.002)
		{
			bgTint = 0;
			bg.color = BG_MENU;
			return;
		}
		if (bgTint > 0.998)
		{
			bgTint = 1;
			bg.color = target;
			return;
		}
		bg.color = FlxColor.interpolate(BG_MENU, target, bgTint);
	}

	// Options built from JSON via OptionLoader — see assets/data/options/

	// ═══════════════════════════════════════════════════════════════════════════
	//  Transition animations
	// ═══════════════════════════════════════════════════════════════════════════

	/** Enter animation: items slide up with overshoot. */
	function playEnterAnimation()
	{
		bg.alpha = 0;
		FlxTween.tween(bg, {alpha: 1}, ENTER_DURATION * 0.7, {ease: FlxEase.quadOut});

		tweenEnterSprites(function(sprite) {
			sprite.y += 60;
			sprite.alpha = 0;
			FlxTween.tween(sprite, {y: sprite.y - 60, alpha: 1}, ENTER_DURATION * 1.2, {
				ease: FlxEase.backOut,
				startDelay: Math.random() * 0.2
			});
		});
	}

	/** Exit animation: fade out all. */
	function playExitAnimation(?onComplete:Void->Void)
	{
		transitioning = true;

		FlxTween.tween(bg, {alpha: 0}, 0.25, {ease: FlxEase.quadIn});

		var sprites = (currentMode == MODE_CATEGORY) ? categorySprites : settingsSprites;
		if (sprites != null)
		{
			for (s in sprites)
			{
				if (s == null) continue;
				FlxTween.tween(s, {alpha: 0}, 0.2, {
					ease: FlxEase.quadIn,
					startDelay: Math.random() * 0.1
				});
			}
		}

		if (onComplete != null)
			new FlxTimer().start(0.3, function(_) { onComplete(); });
	}

	/** Switch to settings view: category slides left, settings slides in. */
	function switchToSettings(page:String)
	{
		if (transitioning) return;
		transitioning = true;

		var categories = OptionLoader.getCategories(#if mobile true #else false #end);
		var catDef:Dynamic = null;
		for (c in categories)
			if (c.id == page) { catDef = c; break; }

		if (catDef == null)
		{
			TraceManager.error('trace.options.unknownCategory', 'Unknown settings category: {}', [page]);
			transitioning = false;
			return;
		}

		var optionsArray:Array<Option> = OptionLoader.loadOptionsForCategory(catDef);
		var title:String = OptionLoader.getCategoryName(catDef);
		var rpcTitle = (catDef.rpcTitleKey != null)
			? Language.get(catDef.rpcTitleKey, title + ' Settings Menu')
			: title + ' Settings Menu';

		if (optionsArray == null || optionsArray.length == 0)
		{
			TraceManager.warn('trace.options.emptyCategory', 'No options found for category: {}', [page]);
			transitioning = false;
			return;
		}

		hideAllSprites(settingsSprites);
		hideSubGroups();
		buildSettingsView(optionsArray, title, rpcTitle);
		for (s in settingsSprites)
		{
			if (s == null) continue;
			s.alpha = 0;
			s.visible = true;
		}
		setSubGroupsVisible(true);

		// The note-optimisation disclaimer belongs to this page, not to launch: raise it the
		// first time the page is opened in this process. showCustom does not block on
		// Android, so the slide-in transition below keeps running underneath either way.
		if (page == 'note_optimization' && backend.NoteOptimisationNotice.shouldShow())
			backend.NoteOptimisationNotice.show();

		currentMode = MODE_SETTINGS;
		currentSettingsPage = page;

		tweenSpriteSlideOut(categorySprites, -FlxG.width, TRANSITION_DURATION, FlxEase.cubeIn, function() {
			hideAllSprites(categorySprites);
		});

		setSubGroupsVisible(true);
		tweenSpriteSlideIn(settingsSprites, FlxG.width, TRANSITION_DURATION, FlxEase.backOut, function() {
			if (setDescBox != null) setDescBox.alpha = 0.6;
			transitioning = false;
		}, 0.1);

		#if (TOUCH_CONTROLS || desktop)
		removeVirtualPad();
		addVirtualPad(LEFT_FULL, A_B_C);
		#end
	}

	/** Switch to category view: settings slides right, category slides in. */
	function switchToCategory()
	{
		if (transitioning) return;
		transitioning = true;

		// Leaving the page with the picker up drops it without animating. The rows keep their
		// retreated positions: they are about to slide out and be destroyed, and snapping them
		// home first would pop the whole list back on screen for a frame.
		if (rendererShowcase != null && rendererShowcaseOpen)
		{
			rendererShowcase.hideNow();
			rendererShowcaseOpen = false;
		}
		if (renderThreadShowcase != null && renderThreadShowcaseOpen)
		{
			renderThreadShowcase.hideNow();
			renderThreadShowcaseOpen = false;
		}
		bgTint = 0;

		// A description fade may still be running from the picker; it would fight the
		// slide-out tween below for the same property.
		if (setDescText != null) FlxTween.cancelTweensOf(setDescText, ['alpha']);
		if (setDescBox != null) FlxTween.cancelTweensOf(setDescBox, ['alpha']);

		tweenSpriteSlideOut(settingsSprites, FlxG.width, TRANSITION_DURATION, FlxEase.cubeIn, function() {
			destroySettingsSprites();
		});

		bg.color = 0xff17719b;

		showAllSprites(categorySprites);
		catGrid.x = 0;
		for (i in 0...catGrpOptions.length)
		{
			var item = catGrpOptions.members[i];
			if (item == null) continue;
			item.x = 150;
			item.y = baseY + i * itemSpacing + scrollOffset;
		}
		var selItem = catGrpOptions.members[curSelected];
		if (selItem != null && selItem.visible)
		{
			catSelectorLeft.x = selItem.x - 63;
			catSelectorLeft.y = selItem.y;
			catSelectorRight.x = selItem.x + selItem.width + 15;
			catSelectorRight.y = selItem.y;
		}
		tweenSpriteSlideIn(categorySprites, -FlxG.width, TRANSITION_DURATION, FlxEase.backOut, function() {
			transitioning = false;
			currentMode = MODE_CATEGORY;
		}, 0.1);

		#if (TOUCH_CONTROLS || desktop)
		removeVirtualPad();
		addVirtualPad(UP_DOWN, A_B_C);
		#end
	}

	/** Tween enter sprites. */
	function tweenEnterSprites(fn:FlxSprite->Void)
	{
		var sprites = (currentMode == MODE_CATEGORY) ? categorySprites : settingsSprites;
		if (sprites == null) return;
		for (s in sprites)
		{
			if (s != null) fn(s);
		}
	}

	/** Slide sprites out by offsetX. */
	function tweenSpriteSlideOut(sprites:Array<FlxSprite>, offsetX:Float,
			duration:Float, ease:Float->Float, ?onComplete:Void->Void)
	{
		var completed:Int = 0;
		var total:Int = 0;
		for (s in sprites)
		{
			if (s == null) continue;
			total++;
			FlxTween.tween(s, {x: s.x + offsetX, alpha: 0}, duration, {
				ease: ease,
				onComplete: function(_) {
					completed++;
					if (completed >= total && onComplete != null) onComplete();
				}
			});
		}
		if (total == 0 && onComplete != null) onComplete();
	}

	/** Slide sprites in from offsetX. */
	function tweenSpriteSlideIn(sprites:Array<FlxSprite>, fromOffsetX:Float,
			duration:Float, ease:Float->Float, ?onComplete:Void->Void, startDelay:Float = 0)
	{
		var completed:Int = 0;
		var total:Int = 0;
		for (s in sprites)
		{
			if (s == null) continue;
			total++;
				var targetX = s.x;
			s.x = targetX + fromOffsetX;
			s.alpha = 0;
			FlxTween.tween(s, {x: targetX, alpha: 1}, duration, {
				ease: ease,
				startDelay: startDelay,
				onComplete: function(_) {
					completed++;
					if (completed >= total && onComplete != null) onComplete();
				}
			});
		}
		if (total == 0 && onComplete != null) onComplete();
	}

	/** Hide all sprites in array. */
	function hideAllSprites(sprites:Array<FlxSprite>)
	{
		if (sprites == null) return;
		for (s in sprites)
			if (s != null) s.visible = false;
	}

	/** Show all sprites in array. */
	function showAllSprites(sprites:Array<FlxSprite>)
	{
		if (sprites == null) return;
		for (s in sprites)
			if (s != null) s.visible = true;
	}

	/** Set settings sub-group visibility. */
	function setSubGroupsVisible(visible:Bool)
	{
		if (setGrpOptions != null) setGrpOptions.visible = visible;
		if (setGrpTexts != null) setGrpTexts.visible = visible;
		if (setCheckboxGroup != null) setCheckboxGroup.visible = visible;
	}

	/** Hide settings sub-groups. */
	function hideSubGroups() { setSubGroupsVisible(false); }

	// ═══════════════════════════════════════════════════════════════════════════
	//  Callbacks
	// ═══════════════════════════════════════════════════════════════════════════

	// ── Graphics ──

	function onChangeSeparateUpdateDraw()
	{
		if (FlxG.game != null)
			FlxG.game.separateUpdateDraw = ClientPrefs.data.separateUpdateDraw;

		// At a draw rate above the update rate most ticks run no logic step at all, and rebuilding
		// the draw list for an unchanged world is wasted work. Kept in lockstep with the mode
		// rather than the preference, in case anything changes the mode directly.
		// See FlxG.separateDrawSkipIdleFrames and FlxGame.invalidateDrawCache().
		FlxG.separateDrawSkipIdleFrames = (FlxG.game != null) ? FlxG.game.separateUpdateDraw : false;
	}

	function onChangeAntiAliasing()
	{
		forEachOfType(FlxSprite, function(s:FlxSprite) {
			if (!(s is FlxText))
				s.antialiasing = ClientPrefs.data.globalAntialiasing;
		});
	}

	function onChangeFramerate()
	{
		FlxG.updateFramerate = ClientPrefs.data.framerate;
		if (!ClientPrefs.data.separateUpdateDraw)
		{
			FlxG.drawFramerate = ClientPrefs.data.framerate;
			ClientPrefs.data.drawFramerate = ClientPrefs.data.framerate;
		}
	}

	/**
	 * VSync affects presentation, not the Update/Draw FPS: push the new mode to
	 * the Lime window straight away and persist it for the next launch. A false
	 * result is reported; ClientPrefs.applyVSyncPreference() has already armed a
	 * retry on the render callback if the context was not current yet.
	 */
	function onChangeRenderThread()
	{
		// 下次启动生效：把选择镜像写进 lime 创建窗口前读取的文件。
		backend.RenderThread.applyPreference(ClientPrefs.data.renderThread == true);

		// 与 VSync 一样立即存盘，避免从设置页直接退出时丢失。
		ClientPrefs.saveSettings();

		// RESET（或任何别的入口）改了同一个布尔值时，让展示的卡片与提示行跟上。
		if (renderThreadShowcase != null)
		{
			renderThreadShowcase.select(ClientPrefs.data.renderThread == true ? 1 : 0);
			renderThreadShowcase.refreshNotice();
			if (renderThreadShowcaseOpen) renderThreadShowcase.flashNotice();
		}
	}

	function onChangeVSync()
	{
		if (!ClientPrefs.applyVSyncPreference())
		{
			TraceManager.warn('trace.options.vsyncNotApplied',
				'VSync could not be applied to the window immediately; it will be retried on the next frame.', []);
		}

		// Toggling VSync is rare; write now instead of waiting for the page exit,
		// so the setting survives even if the game is closed from here.
		ClientPrefs.saveSettings();
	}

	function onChangeDrawFramerate()
	{
		FlxG.drawFramerate = ClientPrefs.data.drawFramerate;
		if (!ClientPrefs.data.separateUpdateDraw)
		{
			FlxG.updateFramerate = ClientPrefs.data.drawFramerate;
			ClientPrefs.data.framerate = ClientPrefs.data.drawFramerate;
		}
	}

	#if desktop
	function onChangeWindowMode()
	{
		try {
			// Shared with the boot path; see backend.WindowMode. 'borderless' is a true borderless
			// window (no decorations, sized over the display, SDL fullscreen kept off) rather
			// than an SDL fullscreen switch - that switch is what makes Windows hand the game to
			// Auto HDR and sit on a black screen for a moment.
			backend.WindowMode.apply(ClientPrefs.data.windowedmode);
		} catch(e:Dynamic) {
			TraceManager.error('trace.options.windowModeFailed', 'Failed to change window mode: {}', [e]);
		}
	}

	function onChangeRunInBackground()
	{
		FlxG.autoPause = ClientPrefs.data.runInBackground ? false : ClientPrefs.data.autoPause;
		Main.setupBackgroundDim();
	}

	function onChangeBackgroundDim()
	{
		// backend.AudioDim only changes the attenuation multiplier, so there is no volume value
		// to restore here; disabling the option simply re-evaluates the multiplier back to 1.
		Main.setupBackgroundDim();
	}
	#end

	// ── Visuals ──

	function onChangeFPSCounter()
	{
		if (Main.fpsVar != null) {
			Main.fpsVar.visible = ClientPrefs.data.showFPS && !Main.useOldFPS;
			Main.oldFpsVar.visible = ClientPrefs.data.showFPS && Main.useOldFPS;
		}
	}

	function onChangePauseMusic()
	{
		// nothing needed
	}

	function onChangeStreamingAudio()
	{
		// The setting is read at load time and Paths caches by path, so drop the music
		// copies: the next song / menu track then really reloads in the new mode instead
		// of reusing a Sound built (and cached) under the old one. SFX are never streamed,
		// and anything still playing keeps its own reference until it stops.
		var stale:Array<String> = [];
		for (key in Paths.currentTrackedSounds.keys())
			if (key != null && (key.indexOf('songs/') >= 0 || key.indexOf('music/') >= 0))
				stale.push(key);
		for (key in stale)
		{
			Paths.currentTrackedSounds.remove(key);
			Paths.untrackLocalAsset(key);
		}
	}

	// ── Gameplay ──

	function onChangeGameplayHitsoundVolume()
	{
		onChangeHitsound();
	}


	function onChangeHitsound()
	{
		var hs:String = ClientPrefs.data.hitsound;
		if (hs == null || hs.length == 0 || hs.toLowerCase() == 'none' || ClientPrefs.data.hitsoundVolume <= 0) return;

		try
		{
			var loaded:Sound = Paths.sound('hitsounds/' + hs);
			if (loaded != null)
				FlxG.sound.play(loaded, ClientPrefs.data.hitsoundVolume);
		}
		catch (e:Dynamic)
		{
			// Fall back to the default hit sound when the custom file is missing
			try { FlxG.sound.play(Paths.sound('hitsound'), ClientPrefs.data.hitsoundVolume); } catch (_:Dynamic) {}
		}
	}

	function onChangeMarvelousRatings()
	{
		// Only saving is needed; ratingsData is rebuilt from this toggle on the next PlayState entry
		ClientPrefs.saveSettings();
	}

	function onChangeJudgementPreset()
	{
		var preset:String = ClientPrefs.data.judgementPreset;
		if (preset == null || preset.length == 0 || preset == 'Custom') return;

		var timings:Array<Int> = backend.Ratings.returnPreset(preset);
		if (timings == null || timings.length < 4) return;

		ClientPrefs.data.judgementTimings = timings.copy();
		backend.Ratings.syncWindows();

		// Refresh every option label (the window values change with the preset)
		if (setOptionsArray != null)
			for (opt in setOptionsArray) settingsUpdateText(opt);

		ClientPrefs.saveSettings();
	}

	function onChangeMarvelousWindow()
	{
		ClientPrefs.data.judgementTimings[0] = ClientPrefs.data.marvelousWindow;
		backend.Ratings.syncWindows();
		ClientPrefs.data.judgementPreset = 'Custom';
		refreshJudgementPresetText();
	}

	function onChangeSickWindow()
	{
		ClientPrefs.data.judgementTimings[1] = ClientPrefs.data.sickWindow;
		backend.Ratings.syncWindows();
		ClientPrefs.data.judgementPreset = 'Custom';
		refreshJudgementPresetText();
	}

	function onChangeGoodWindow()
	{
		ClientPrefs.data.judgementTimings[2] = ClientPrefs.data.goodWindow;
		backend.Ratings.syncWindows();
		ClientPrefs.data.judgementPreset = 'Custom';
		refreshJudgementPresetText();
	}

	function onChangeBadWindow()
	{
		ClientPrefs.data.judgementTimings[3] = ClientPrefs.data.badWindow;
		backend.Ratings.syncWindows();
		ClientPrefs.data.judgementPreset = 'Custom';
		refreshJudgementPresetText();
	}
	/*

	function onChangeTailWindowMult()
	{
		var m:Float = ClientPrefs.data.tailWindowMult;
		if (Math.isNaN(m) || m <= 0)
			ClientPrefs.data.tailWindowMult = 2.0;
		else if (m > 8)
			ClientPrefs.data.tailWindowMult = 8;
		ClientPrefs.saveSettings();
	}
*/
	/** Refreshes the judgement-preset label (updates immediately after it becomes Custom). */
	function refreshJudgementPresetText()
	{
		if (setOptionsArray == null) return;
		for (opt in setOptionsArray)
			if (opt.variable == 'judgementPreset') settingsUpdateText(opt);
	}

	// ── Extra ──

	function onChangeLanguage()
	{
		#if (TOUCH_CONTROLS || desktop)
		removeVirtualPad();
		#end
		Language.load();
		rebuildCurrentPage();
		updateCategoryTexts();
	}

	/**
	 * The panel row is an action ([Press ENTER]), not a checkbox: it opens the trace
	 * panel and is closed again with Esc, F1 or the panel's own close chip.
	 *
	 * Opening it from here is safe on purpose - the panel is an overlay on Lib.current,
	 * not a state and not a substate, so this menu keeps its scroll position and its
	 * selection while the panel is up. Both read input from opposite sides of the same
	 * switch: the panel disables FlxG.keys/FlxG.mouse while it is open, so the menu
	 * behind it cannot react to the keys the panel is consuming.
	 */
	function onChangeTracePanel()
	{
		TraceOverlay.toggle();
	}

	/**
	 * Minimum level for the sinks *and* the starting filter of the panel. The panel
	 * also has per-level chips, so this is a default rather than a hard gate.
	 */
	function onChangeTraceLevel()
	{
		mohong.TraceManager.applyConsoleLevel(ClientPrefs.data.traceConsoleLevel);
	}

	/**
	 * Terminal sink. Allocating a console is allowed here and only here: this press is
	 * the player explicitly asking for a console window, which is why startup can no
	 * longer pop one up.
	 */
	function onChangeTraceTerminal()
	{
		mohong.TraceManager.syncWithPrefs(true);
	}

	/** Session log (logs/trace.txt). No console is allocated for it. */
	function onChangeTraceLogFile()
	{
		mohong.TraceManager.syncWithPrefs(false);
	}

	/**
	 * The storage type decides where the process working directory, the extracted assets and
	 * the native crash directory live. Changing it therefore has to invalidate the cached
	 * resolution and make sure the new root gets populated: otherwise the next launch reads a
	 * directory that was never extracted into, which is the "settings shows nothing at all"
	 * failure.
	 */
	function onChangeStorageType()
	{
		ClientPrefs.saveSettings();
		SUtil.invalidateStorageCache();

		// Re-resolve through the normal path (getStorageDirectory(true) caches the *forced*
		// path, which is only a guess) and re-apply it, so cwd, the crash directory and the
		// linemap all move to the new root together.
		var resolved:String = SUtil.applyStorageDirectory();
		mohong.TraceManager.info('trace.options.storageTypeChanged',
			'Storage type {} now resolves to {}', [ClientPrefs.data.storageType, resolved]);

		// A new choice deserves a fresh warning if it is still not the public root.
		SUtil.resetRootWarningForSession();
		SUtil.checkStorageRootWarning();

		#if mobile
		if (isOnRootStorageType())
		{
			backend.Dialog.showYesNo(
				Language.get('option.storageType.movedTitle', 'Storage Changed'),
				Language.get('option.storageType.movedBody',
					'The assets have not been extracted into the new location yet.\n\n'
					+ 'Extract them now (this can take a few minutes), or let the next launch do it.'),
				function() reextractNow(),
				function() {});
		}
		#end
	}

	#if mobile
	/** Whether the *selected* type is the public root one; used only to word the prompt. */
	function isOnRootStorageType():Bool
	{
		#if android
		return ClientPrefs.data.storageType == 'EXTERNAL';
		#else
		return false;
		#end
	}

	/** Run the blocking extraction pass for the new root immediately. */
	function reextractNow():Void
	{
		backend.MusicBeatState.switchState(new states.CopyState());
	}
	#end

	/** Auto-extraction changed; nothing to do beyond persisting, but keep the callback explicit. */
	function onChangeAutoExtractAssets()
	{
		ClientPrefs.saveSettings();
		mohong.TraceManager.info('trace.options.autoExtractChanged',
			'Auto-extract assets is now {}', [ClientPrefs.data.autoExtractAssets]);
	}

	/** "Clear image cache" action: releases every unreferenced cached image and reports back in a popup. */
	function onClearImageCache()
	{
		var result = Paths.clearImageCache();
		var msg:String;
		if (result.count <= 0)
		{
			msg = Language.get('option.clearImageCache.none', 'No unused cached images to release.');
		}
		else
		{
			var mbStr:String = Std.string(Math.round(result.bytes / 1048576 * 10) / 10);
			msg = Language.get('option.clearImageCache.released', 'Released {n} graphics (~{mb} MB).')
				.replace('{n}', Std.string(result.count))
				.replace('{mb}', mbStr);
		}
		backend.Dialog.show(Language.get('option.clearImageCache.doneTitle', 'Image Cache'), msg, 'Info');
	}

	/**
	 * "GPU Texture Compression" toggle.
	 *
	 * Nothing is rebuilt: the pass re-reads the setting on the next image load, and a song
	 * already playing is never touched (mid-song loads stay on the stock RGBA path). The
	 * row's description carries the live status line, so that is what gets refreshed here.
	 */
	function onChangeGfxCompression()
	{
		if (setOptionsArray == null) return;
		for (opt in setOptionsArray)
			if (opt != null && opt.variable == 'gfxCompression') OptionLoader.refreshGfxStatus(opt);

		// The panel under the list is sized from its text, so the description has to be
		// rasterized again rather than just re-read.
		descShown = null;
		requestSettingsDescription();
	}

	/**
	 * "Engine Compatibility" row.
	 *
	 * The row's description carries the live status line (what Auto resolved to), so it is
	 * rebuilt here: switching between Auto and a fixed version must say so immediately,
	 * including the "this song still uses X" note when a song is running.
	 */
	function onChangeCompatEngine()
	{
		backend.CompatEngine.refresh();
		if (setOptionsArray == null) return;
		for (opt in setOptionsArray)
			if (opt != null && opt.variable == 'compatEngine') OptionLoader.refreshCompatStatus(opt);

		// The panel under the list is sized from its text, so the description has to be
		// rasterized again rather than just re-read.
		descShown = null;
		requestSettingsDescription();
	}

	/** "Version watermark" toggle: the stage-level TextField follows the setting immediately. */
	function onChangeShowWatermark()
	{
		backend.Watermark.refresh();
	}

	/**
	 * "Show the notice again" action row on the note-optimisation page: re-display the
	 * disclaimer without a restart. Shares the body builder with the automatic popup
	 * (backend.NoteOptimisationNotice), so the two can never drift apart.
	 */
	function onChangeShowNoteOptimizationNotice()
	{
		backend.NoteOptimisationNotice.showAgain();
	}

	/** "Clear the chart cache" action: drops every cached note list and reports the freed space. */
	function onClearChartCache()
	{
		var freed:Float = ChartCache.clear();
		var mbStr:String = Std.string(Math.round(freed / 1048576 * 10) / 10);
		var msg:String = Language.get('option.clearChartCache.done', 'Deleted every cached chart note list (~{mb} MB).')
			.replace('{mb}', mbStr);
		backend.Dialog.show(Language.get('option.clearChartCache.doneTitle', 'Chart Cache'), msg, 'Info');
	}

	// ── Helpers ──

	/** Rebuild current page (e.g. after language switch). */
	function rebuildCurrentPage()
	{
		OptionLoader.reloadAll();

		if (currentMode == MODE_CATEGORY)
		{
			updateCategoryTexts();
		}
		else
		{
			switchToSettings(currentSettingsPage);
		}
	}

	function updateCategoryTexts()
	{
		refreshCategoryLists();
		for (i in 0...catGrpOptions.length)
		{
			var item = catGrpOptions.members[i];
			if (item != null && i < optionTexts.length)
			{
				item.text = optionTexts[i];
				item.setFormat(Paths.optionsfont(), 50, FlxColor.WHITE, LEFT,
					FlxTextBorderStyle.OUTLINE_FAST, FlxColor.BLACK);
				item.borderSize = 2.5;
			}
		}
	}

	// ═══════════════════════════════════════════════════════════════
	//  SubState return recovery
	// ═══════════════════════════════════════════════════════════════
	override function closeSubState()
	{
		super.closeSubState();
		ClientPrefs.saveSettings();

		if (optionPopupOpen || rendererConfirmOpen)
		{
			// Closing the dropdown/slider popup - or the renderer confirmation - should stay
			// in the settings page, not bounce back to the category view.
			optionPopupOpen = false;
			rendererConfirmOpen = false;
			transitioning = false;
			#if (TOUCH_CONTROLS || desktop)
			addVirtualPad(LEFT_FULL, A_B_C);
			addPadCamera();
			#end
			// An answer may have re-pointed the picker: re-read the notice line.
			if (rendererShowcase != null) rendererShowcase.refreshNotice();
			return;
		}

		OptionLoader.reloadAll();

		transitioning = false;
		currentMode = MODE_CATEGORY;
		destroySettingsSprites();

		bg.color = 0xff17719b;
		FlxTween.tween(bg, {alpha: 1}, 0.3, {ease: FlxEase.quadOut});

		showAllSprites(categorySprites);
		for (s in categorySprites)
		{
			if (s == null) continue;
			s.alpha = 1;
		}
		changeCategorySelection(0, false);

		#if (TOUCH_CONTROLS || desktop)
		addVirtualPad(UP_DOWN, A_B_C);
		#end
	}

	override function destroy()
	{
		super.destroy();
	}
}
	
