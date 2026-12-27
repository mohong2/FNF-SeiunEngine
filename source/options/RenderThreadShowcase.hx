package options;

import ClientPrefs;
import Language;
import flixel.graphics.FlxGraphic;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextAlign;
import flixel.text.FlxText.FlxTextBorderStyle;

using StringTools;

/**
 * Full-page showcase for the Render Thread row of the Graphics page.
 *
 * It follows the shape of the (currently unlisted) renderer picker: the row is pulled
 * into the page-title corner, the other rows retreat, and two cards rise into the
 * space that opens up. The two cards are the two modes of this one switch:
 *
 *   slot 0 - single-threaded (one lane: the game thread records and presents),
 *   slot 1 - render thread   (two lanes: recording and presentation overlap).
 *
 * Each card carries a white-mask icon tinted with the card's accent, an accent edge
 * that lights up while selected, and a soft scan line sweeping over the selected
 * card - the small animated hint that this page is about how frames are drawn.
 *
 * Every value is driven from a single `reveal` lerp plus the renderer picker's
 * exponential row lerp, so opening, closing and changing the choice can never
 * leave a tween half-applied. Nothing is confirmed here: the caller writes the
 * choice as soon as the player picks a card, exactly like the old checkbox.
 */
class RenderThreadShowcase extends FlxTypedGroup<FlxSprite>
{
	/** Accent per slot, index-aligned with the two modes of the switch. */
	static final ACCENTS:Array<Int> = [0xFF8FA8C4, 0xFF3CE0B0];

	/** Tint the marks fall back to while their card is not the current choice. */
	static final IDLE_TINT:Int = 0xFF7C8798;
	static final IDLE_CARD_ALPHA:Float = 0.45;
	static final IDLE_MARK_ALPHA:Float = 0.85;
	static final IDLE_CAPTION_ALPHA:Float = 0.55;
	static final IDLE_EDGE_ALPHA:Float = 0.22;

	static final CARD_W:Int = 460;
	static final CARD_H:Int = 300;
	static final GAP:Int = 100;
	static final TOP:Float = 170;
	/** Icon centre, measured from the top of its card. */
	static final MARK_Y:Float = 122;
	/** Caption top, measured from the top of its card. */
	static final CAPTION_Y:Float = 206;
	static final BAR_Y:Float = 488;
	static final BAR_W:Int = 340;
	static final BAR_H:Int = 6;
	static final HINT_Y:Float = 524;
	static final NOTICE_Y:Float = 574;

	/** Enter/leave rise in pixels, and how snappy the reveal lerp is. */
	static final RISE:Float = 34;
	static final REVEAL_SPEED:Float = 10;
	/** How far the second card lags behind the first, as a fraction of the reveal. */
	static final STAGGER:Float = 0.14;

	/** Colour of the live-state notice, before a change flashes it white. */
	static final NOTICE_TINT:Int = 0xFF9FE9D5;

	/** Breathing range of the halo behind the selected card. */
	static final GLOW_MIN:Float = 0.20;
	static final GLOW_MAX:Float = 0.38;

	static final SLOTS:Int = 2;

	var cards:Array<FlxSprite> = [];
	var edges:Array<FlxSprite> = [];
	var halos:Array<FlxSprite> = [];
	var marks:Array<FlxSprite> = [];
	var captions:Array<FlxText> = [];
	/** Per-slot halo strength, lerped so a halo fades out instead of snapping off. */
	var haloLevel:Array<Float> = [];

	var scan:FlxSprite;
	var bar:FlxSprite;
	var hint:FlxText;
	var notice:FlxText;

	/** 0 = fully hidden, 1 = fully on screen; every sprite is placed from this. */
	var reveal:Float = 0;
	/** Seconds since the showcase opened, used for the halo breathing and the scan line. */
	var clock:Float = 0;
	/** 1 right after the choice changes, decays to 0: flashes the notice. */
	var noticeFlash:Float = 0;

	/** Card labels, index-aligned with the slots (single-threaded, render thread). */
	var labels:Array<String>;

	/** Slot currently picked (0 = single-threaded, 1 = render thread). */
	public var selected(default, null):Int = 0;
	/** True from enter() until leave() has faded the showcase out. */
	public var opened(default, null):Bool = false;

	public function new(labels:Array<String>)
	{
		super();
		// Never drawn until the row is selected; this also gates the whole group's draw.
		visible = false;
		this.labels = labels;
		build();
	}

	// ═══════════════════════════════════════════════════════════════════════════
	//  Build
	// ═══════════════════════════════════════════════════════════════════════════

	/**
	 * Left edge of a card. The pair is centred on whatever the game's native width is, so the
	 * showcase stays centred on a non-1280 layout instead of hanging off one side.
	 */
	static function slotLeft(index:Int):Float
	{
		var total:Float = SLOTS * CARD_W + (SLOTS - 1) * GAP;
		return (FlxG.width - total) * 0.5 + index * (CARD_W + GAP);
	}

	function labelAt(index:Int):String
	{
		return (labels != null && index >= 0 && index < labels.length) ? labels[index] : '';
	}

	function build():Void
	{
		var cardGraphic:FlxGraphic = Paths.image('options/renderers/card');
		var edgeGraphic:FlxGraphic = Paths.image('options/renderers/card-edge');
		var haloGraphic:FlxGraphic = Paths.image('options/renderers/glow');
		var markGraphics:Array<FlxGraphic> = [
			Paths.image('options/renderers/thread-single'),
			Paths.image('options/renderers/thread-render'),
		];

		// Halos first: a halo is wide enough to reach under its neighbour, so every halo has
		// to be behind every card.
		for (i in 0...SLOTS)
		{
			var centerX:Float = slotLeft(i) + CARD_W * 0.5;
			var halo = new FlxSprite(centerX - haloGraphic.width * 0.5, TOP + CARD_H * 0.5 - haloGraphic.height * 0.5,
				haloGraphic);
			halo.color = ACCENTS[i];
			halo.alpha = 0;
			halo.visible = false;
			add(halo);
			halos.push(halo);
			haloLevel.push(0);
		}

		for (i in 0...SLOTS)
		{
			var card = new FlxSprite(slotLeft(i), TOP, cardGraphic);
			card.alpha = 0;
			add(card);
			cards.push(card);
		}

		// Accent edge: a white rounded outline tinted per card, laid over the card texture.
		for (i in 0...SLOTS)
		{
			var edge = new FlxSprite(slotLeft(i), TOP, edgeGraphic);
			edge.color = ACCENTS[i];
			edge.alpha = 0;
			add(edge);
			edges.push(edge);
		}

		// Scan line: white so its colour comes from sprite.color, like the renderer picker's bar.
		scan = new FlxSprite(0, 0).makeGraphic(CARD_W - 14, 2, FlxColor.WHITE);
		scan.alpha = 0;
		add(scan);

		for (i in 0...SLOTS)
		{
			var graphic:FlxGraphic = markGraphics[i];
			var centerX:Float = slotLeft(i) + CARD_W * 0.5;
			var mark = new FlxSprite(centerX - graphic.width * 0.5, TOP + MARK_Y - graphic.height * 0.5, graphic);
			mark.alpha = 0;
			add(mark);
			marks.push(mark);
		}

		for (i in 0...SLOTS)
		{
			var caption = new FlxText(slotLeft(i), TOP + CAPTION_Y, CARD_W, labelAt(i), 31);
			caption.setFormat(Paths.languageFont(), 31, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE_FAST,
				FlxColor.BLACK);
			caption.borderSize = 3;
			caption.alpha = 0;
			add(caption);
			captions.push(caption);
		}

		// White graphic: the bar is tinted through sprite.color each frame; colour multiplies
		// the texture, so baking the accent in would tint it twice.
		bar = new FlxSprite(slotLeft(0) + (CARD_W - BAR_W) * 0.5, BAR_Y).makeGraphic(BAR_W, BAR_H, FlxColor.WHITE);
		bar.color = ACCENTS[0];
		bar.alpha = 0;
		add(bar);

		hint = new FlxText(0, HINT_Y, FlxG.width,
			Language.get('option.renderThread.hint', 'Press Left / Right to look, ACCEPT to switch'), 26);
		hint.setFormat(Paths.optionsfont(), 26, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE_FAST, FlxColor.BLACK);
		hint.borderSize = 2.4;
		hint.alpha = 0;
		add(hint);

		notice = new FlxText(0, NOTICE_Y, FlxG.width, noticeFor(), 26);
		// White here as well: the accent tint (and the white flash on a change) comes from
		// sprite.color in update(), which multiplies the rasterized text.
		notice.setFormat(Paths.optionsfont(), 26, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE_FAST, FlxColor.BLACK);
		notice.color = NOTICE_TINT;
		notice.borderSize = 2.4;
		notice.alpha = 0;
		notice.wordWrap = true;
		add(notice);
	}

	// ═══════════════════════════════════════════════════════════════════════════
	//  Notice line
	// ═══════════════════════════════════════════════════════════════════════════

	/**
	 * What the line under the cards says right now: which threading mode is drawing
	 * this session, and which one the next launch will use. The row is the only place that
	 * can tell a choice that is *saved* apart from a thread that is *running*.
	 */
	public function noticeFor():String
	{
		if (backend.RenderThread.recovered)
			return Language.get('renderThread.recovered.message',
				'The previous launch stopped before the render thread was ready, so the setting was turned off.');

		var saved:Bool = ClientPrefs.data != null && ClientPrefs.data.renderThread == true;
		var nextLabel:String = labelAt(saved ? 1 : 0);

		var mode:String = backend.RenderThread.sessionMode();
		var session:String;
		if (mode == 'gl')
			session = Language.get('option.renderThread.session.gl', 'OpenGL render thread');
		else if (mode == 'vk')
			session = Language.get('option.renderThread.session.vk', 'Vulkan submit thread');
		else
			session = Language.get('option.renderThread.session.single', 'single-threaded');

		var text:String = Language.get('option.renderThread.notice', 'This session: {session} · Next launch: {next}');
		return StringTools.replace(StringTools.replace(text, '{session}', session), '{next}', nextLabel);
	}

	/** Re-reads the notice line; the text is re-rasterized only when it actually differs. */
	public function refreshNotice():Void
	{
		if (notice == null) return;

		var text:String = noticeFor();
		if (notice.text != text) notice.text = text;
	}

	// ═══════════════════════════════════════════════════════════════════════════
	//  State
	// ═══════════════════════════════════════════════════════════════════════════

	/** Starts the fade/slide in. Safe to call again after leave(). */
	public function enter(index:Int):Void
	{
		opened = true;
		reveal = 0;
		clock = 0;
		noticeFlash = 0;
		selected = clampSlot(index);
		for (i in 0...SLOTS)
			haloLevel[i] = 0;
		visible = true;
	}

	/** Fades the showcase out; the sprites hide themselves once the reveal reaches 0. */
	public function leave():Void
	{
		opened = false;
	}

	/** Picks a slot without flashing the notice (that is the caller's call). */
	public function select(index:Int):Void
	{
		selected = clampSlot(index);
	}

	/** Highlights the notice: called when the player actually changes the value. */
	public function flashNotice():Void
	{
		noticeFlash = 1;
	}

	/** Slot under the pointer, or -1. Lets a click/touch on a card do what ACCEPT does. */
	public function hoveredCard(camera:FlxCamera):Int
	{
		for (i in 0...SLOTS)
			if (FlxG.mouse.overlaps(cards[i], camera))
				return i;
		return -1;
	}

	/** Drops the showcase without the fade, for page changes and teardown. */
	public function hideNow():Void
	{
		opened = false;
		reveal = 0;
		visible = false;
		for (i in 0...SLOTS)
		{
			haloLevel[i] = 0;
			halos[i].visible = false;
		}
	}

	static inline function clampSlot(index:Int):Int
	{
		if (index < 0) return 0;
		if (index > SLOTS - 1) return SLOTS - 1;
		return index;
	}

	// ═══════════════════════════════════════════════════════════════════════════
	//  Frame
	// ═══════════════════════════════════════════════════════════════════════════

	override function update(elapsed:Float):Void
	{
		var k:Float = 1 - Math.exp(-elapsed * REVEAL_SPEED);

		var goal:Float = opened ? 1 : 0;
		reveal = FlxMath.lerp(reveal, goal, k);
		if (Math.abs(reveal - goal) < 0.002)
			reveal = goal;

		// Fully closed: stop drawing and stop paying for the per-sprite maths, but keep
		// updating so a later enter() picks straight back up.
		if (!opened && reveal <= 0)
		{
			visible = false;
			super.update(elapsed);
			return;
		}
		visible = true;

		clock += elapsed;
		if (noticeFlash > 0)
			noticeFlash = Math.max(0, noticeFlash - elapsed * 1.8);

		var breathe:Float = 0.5 + 0.5 * Math.sin(clock * 2.4);

		for (i in 0...SLOTS)
		{
			// The second card starts once the reveal has passed STAGGER, which turns a single
			// driving value into a cascade without a timeline of its own.
			var local:Float = FlxMath.bound((reveal - i * STAGGER) / (1 - i * STAGGER), 0, 1);
			var current:Bool = (i == selected);
			var lift:Float = current ? 1 : 0;

			var card = cards[i];
			card.alpha = FlxMath.lerp(IDLE_CARD_ALPHA, 1, lift) * local;
			card.y = TOP + (1 - local) * RISE;

			var edge = edges[i];
			// A selected edge breathes with the halo; an idle one keeps a faint accent rim.
			edge.alpha = (current ? (0.72 + 0.28 * breathe) : IDLE_EDGE_ALPHA) * local;
			edge.y = card.y;

			var mark = marks[i];
			mark.alpha = FlxMath.lerp(IDLE_MARK_ALPHA, 1, lift) * local;
			mark.y = TOP + MARK_Y - mark.frameHeight * 0.5 + (1 - local) * RISE;
			mark.color = FlxColor.interpolate(mark.color, FlxColor.interpolate(IDLE_TINT, ACCENTS[i], lift), k);

			var caption = captions[i];
			caption.alpha = FlxMath.lerp(IDLE_CAPTION_ALPHA, 1, lift) * local;
			caption.y = TOP + CAPTION_Y + (1 - local) * RISE;
			caption.color = FlxColor.interpolate(caption.color,
				FlxColor.interpolate(0xFFC9D2DE, ACCENTS[i], lift), k);

			// Halo: chases the breathing target while selected, 0 otherwise.
			var target:Float = current ? (GLOW_MIN + (GLOW_MAX - GLOW_MIN) * breathe) : 0;
			haloLevel[i] = FlxMath.lerp(haloLevel[i], target, k);
			var halo = halos[i];
			halo.alpha = haloLevel[i] * local;
			halo.visible = halo.alpha > 0.002;
		}

		// Scan line: sweeps down the selected card and fades at both ends of the sweep.
		var scanPhase:Float = (clock * 0.42) % 1;
		scan.x = slotLeft(selected) + 7;
		scan.y = TOP + 8 + scanPhase * (CARD_H - 16);
		scan.color = FlxColor.interpolate(ACCENTS[selected], FlxColor.WHITE, 0.25);
		scan.alpha = reveal * 0.13 * Math.sin(scanPhase * Math.PI);

		// Selector bar: slides across the gap and takes the accent of whatever it points at.
		bar.x = FlxMath.lerp(bar.x, slotLeft(selected) + (CARD_W - BAR_W) * 0.5, k);
		bar.color = FlxColor.interpolate(bar.color, ACCENTS[selected], k);
		bar.alpha = reveal;

		hint.y = HINT_Y + (1 - reveal) * 16;
		hint.alpha = reveal * 0.85;

		// The notice reports the live threading state, so it never fully fades while the
		// showcase is open; changing the value pushes it white for a moment instead of
		// replacing it.
		notice.y = NOTICE_Y + (1 - reveal) * 16 - noticeFlash * 6;
		notice.alpha = reveal * (0.85 + 0.15 * noticeFlash);
		notice.color = FlxColor.interpolate(NOTICE_TINT, FlxColor.WHITE, noticeFlash);

		super.update(elapsed);
	}
}
