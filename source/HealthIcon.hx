package;

import openfl.utils.Assets as OpenFlAssets;

using StringTools;

class HealthIcon extends FlxSprite
{
	public var sprTracker:FlxSprite;
	private var isOldIcon:Bool = false;
	private var isPlayer:Bool = false;
	private var char:String = '';
	public var frameCount:Int = 2;

	public function new(char:String = 'bf', isPlayer:Bool = false)
	{ 
		super();
		isOldIcon = (char == 'bf-old');
		this.isPlayer = isPlayer;
		pixelPerfectPosition = isPlayer;
		changeIcon(char);
		scrollFactor.set();
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		if (sprTracker != null)
			setPosition(sprTracker.x + sprTracker.width + 12, sprTracker.y - 30);
	}

	public function swapOldIcon() {
		if(isOldIcon = !isOldIcon) changeIcon('bf-old');
		else changeIcon('bf');
	}

	private var iconOffsets:Array<Float> = [0, 0, 0];

	/**
	 * Measures the image first, then loads it with the frame grid derived from its shape.
	 * Handles any square single icon (150x150, 151x151, ...), horizontal strips with any
	 * frame count, and vertically stacked icons. Classic frames stay centered on 150x150.
	 */
	private function loadIconGraphic(asset:flixel.system.FlxAssets.FlxGraphicAsset):Void {
		loadGraphic(asset);
		var imgWidth:Int = Math.floor(width);
		var imgHeight:Int = Math.floor(height);

		var cols:Int = 1;
		var rows:Int = 1;
		if (imgWidth > imgHeight)
			cols = Math.round(imgWidth / imgHeight);
		else if (imgHeight > imgWidth)
			rows = Math.round(imgHeight / imgWidth);
		if (cols < 1) cols = 1;
		if (rows < 1) rows = 1;

		var frameWidth:Int = Math.floor(imgWidth / cols);
		var frameHeight:Int = Math.floor(imgHeight / rows);
		loadGraphic(asset, true, frameWidth, frameHeight);
		frameCount = frames.frames.length;

		iconOffsets[0] = (frameWidth - 150) / 2;
		iconOffsets[1] = (frameHeight - 150) / 2;
		iconOffsets[2] = 0;

		updateHitbox();
	}

	/**
	 * PlayState addresses frames 0/1/2 (idle/losing/winning) directly, so sheets with
	 * fewer than 3 frames are padded, while 3+ frame sheets expose every frame.
	 */
	private static function getAnimationFrames(count:Int):Array<Int> {
		if (count <= 1) return [0, 0, 0];
		if (count == 2) return [0, 1, 0];
		return [for (i in 0...count) i];
	}

	public function changeIcon(char:String) {
		if(this.char != char) {
			var name:String = 'icons/' + char;
			if(!Paths.fileExists('images/' + name + '.png', IMAGE)) name = 'icons/icon-' + char; //Older versions of psych engine's support
			if(!Paths.fileExists('images/' + name + '.png', IMAGE)) name = 'icons/icon-face'; //Prevents crash from missing icon
			var file:Dynamic = Paths.image(name);

			loadIconGraphic(file);
			animation.add(char, getAnimationFrames(frameCount), 0, false, isPlayer);
			animation.play(char);
			pixelPerfectPosition = isPlayer;
			drawFrame(true);
			this.char = char;

			antialiasing = ClientPrefs.data.globalAntialiasing;
			if(char.endsWith('-pixel')) {
				antialiasing = false;
			}
		}
	}
	public var autoAdjustOffset:Bool = true;
	override function updateHitbox()
	{
		super.updateHitbox();
		if(autoAdjustOffset)
		{
			offset.x = iconOffsets[0];
			offset.y = iconOffsets[1];
		}
	}

	public function getCharacter():String {
		return char;
	}

	#if ONLINE_ALLOWED
	// ─── Online support: members the online code needs ──────────────────────────
	// These members are declared only for the online code (lobby sort/offset, remote
	// player icons). Everything here is guarded by ONLINE_ALLOWED so the macro-off build is
	// untouched.
	//
	// Implementation notes:
	//   * `loadIcon` shares `loadIconGraphic` with `changeIcon`, so online icons get the
	//     same flexible frame detection (single 150x150, 2/3/4+ strips, vertical stacks).
	//   * `findIconPath` returns the bare icon key and uses the engine's existing `Paths.fileExists`
	//     call (identical to what `changeIcon` above already does).
	// -------------------------------------------------------------------------

	/**
	 * NOTE: this engine's `isPlayer` field is private, so external code cannot promote it.
	 * Left as-is on purpose — promoting the field would be an unguarded change to the
	 * macro-off build. If a later layer turns out to read `icon.isPlayer` from outside, split
	 * the existing declaration inside an `#if ONLINE_ALLOWED` instead of adding a field.
	 */

	/** Online lobby sort/offset slot. */
	public var ox:Int;

	/** Snaps the icon to its tracker; the engine's `update()` inlines the same math. */
	public function snapToTracker() {
		if (sprTracker != null)
			setPosition(sprTracker.x + sprTracker.width + 12, sprTracker.y - 30);
	}

	/** Resolves an icon key, trying the two legacy fallbacks before the default face icon. */
	public static function findIconPath(char:String) {
		var name:String = 'icons/' + char;
		if (!Paths.fileExists('images/' + name + '.png', IMAGE))
			name = 'icons/icon-' + char; // Older versions of psych engine's support
		if (!Paths.fileExists('images/' + name + '.png', IMAGE))
			name = 'icons/icon-face'; // Prevents crash from missing icon
		return name;
	}

	/** Loads a graphic and re-derives the frame layout and per-icon offsets. */
	public function loadIcon(asset:flixel.system.FlxAssets.FlxGraphicAsset) {
		loadIconGraphic(asset);
		animation.add(char, getAnimationFrames(frameCount), 0, false, isPlayer);
	}
	#end
}