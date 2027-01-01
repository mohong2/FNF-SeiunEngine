package;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.frames.FlxAtlasFrames;
import flixel.system.FlxAssets.FlxShader;
import openfl.utils.AssetType;
import shaders.RGBPalette;
import shaders.RGBPalette.RGBShaderReference;

using StringTools;

class StrumNote extends FlxSprite
{
	private var colorSwap:ColorSwap;
	/** 0.7.3/1.0.4 compatibility: RGB reference (lazy; falls back to colorSwap until a script changes it). */
	public var rgbShader:RGBShaderReference = null;
	/** 0.7.3 compatibility: useRGBShader toggle (static animations stay unshaded). */
	public var useRGBShader:Bool = true;
	/** True when the texture is a 0.7.3 white note atlas (noteSkins/*) and should be tinted by the RGB shader. */
	public var useRgbColor:Bool = false;
	public var resetAnim:Float = 0;
	private var noteData:Int = 0;
	public var direction:Float = 90;//plan on doing scroll directions soon -bb
	public var downScroll:Bool = false;//plan on doing scroll directions soon -bb
	public var sustainReduce:Bool = true;

	/** Multi-key: lane of this strum (0 ~ ammo-1). */
	public var lane(default, null):Int = 0;

	public var animationArray:Array<String> = ['static', 'pressed', 'confirm'];
	public var static_anim(default, set):String = "static";
	public var pressed_anim(default, set):String = "pressed";
	public var confirm_anim(default, set):String = "confirm";

	private function set_static_anim(value:String):String {
		if (!PlayState.isPixelStage) {
			animation.addByPrefix('static', value);
			animationArray[0] = value;
			if (animation.curAnim != null && animation.curAnim.name == 'static') playAnim('static');
		}
		return value;
	}

	private function set_pressed_anim(value:String):String {
		if (!PlayState.isPixelStage) {
			animation.addByPrefix('pressed', value);
			animationArray[1] = value;
			if (animation.curAnim != null && animation.curAnim.name == 'pressed') playAnim('pressed');
		}
		return value;
	}

	private function set_confirm_anim(value:String):String {
		if (!PlayState.isPixelStage) {
			animation.addByPrefix('confirm', value);
			animationArray[2] = value;
			if (animation.curAnim != null && animation.curAnim.name == 'confirm') playAnim('confirm');
		}
		return value;
	}

	private var player:Int;
	/**
	 * 箭头帧（static 动画首帧）的未缩放尺寸。
	 *
	 * 早先这里缓存的是「缩放后的锚点尺寸」，但编辑器会把箭头重新 setGraphicSize 到网格大小，
	 * 之后再 playAnim('static')（如停止播放、切 vortex）仍用旧缩放算 offset，箭头就会整体
	 * 偏出网格约 34px。这里改存源尺寸，每次 alignToAnchor 都按当前 scale 重算。
	 */
	private var anchorSourceWidth:Float = 0;
	private var anchorSourceHeight:Float = 0;

	public var texture(default, set):String = null;
	private function set_texture(value:String):String {
		if(texture != value) {
			texture = value;
			reloadNote();
		}
		return value;
	}

	/** SPACE strums reuse the UP animation. */
	inline static function strumToBase(strumAnim:String):String
	{
		return (strumAnim == 'SPACE') ? 'UP' : strumAnim;
	}

	public function new(x:Float, y:Float, leData:Int, player:Int) {
		noteData = leData;
		this.player = player;
		lane = leData;
		super(x, y);

		// The 0.6.3 atlas names strum animations by direction (arrowLEFT / left press / left confirm);
		// the SPACE lane reuses the up direction.
		animationArray[0] = strumToBase(EKData.getStrumAnim(PlayState.mania, leData));
		animationArray[1] = animationArray[0].toLowerCase();
		animationArray[2] = animationArray[1];

		// Follows the Old/New note style setting (Old = flat NOTE_assets, New = noteSkins/NOTE_assets).
		var skin:String = Note.defaultNoteSkin;
		if(PlayState.SONG != null && PlayState.SONG.arrowSkin != null && PlayState.SONG.arrowSkin.length > 1)
			skin = PlayState.SONG.arrowSkin;
		// Multi-key: always use the stock ColorSwap so the shader stays active; custom skins are not tinted automatically.
		// Neutral colours attach no shader at all: flixel splits a batch on shader *identity*, so one
		// ColorSwap instance per strum turned eight identical arrows into eight draw calls even though
		// the shader was an identity transform. The shader is built and attached by refreshSwapShader()
		// only once the lane colour is actually non-neutral (press/confirm), exactly like Note does.
		colorSwap = new ColorSwap();
		colorSwap.onChange = refreshSwapShader;
		// 0.7.3/1.0.4 compatibility: the RGB reference is lazy. Static animations keep the original
		// texture; it takes over only once a script changes rgbShader (falling back to colorSwap).
		rgbShader = new RGBShaderReference(this, Note.initializeGlobalRGBShader(leData));
		rgbShader.fallbackColorSwap = colorSwap;
		rgbShader.enabled = false;
		shader = null;
		// In the editor / test environment (PlayState.instance == null) the chart's disableNoteRGB
		// always applies; the player's noteRGBMode only matters during real gameplay.
		var chartDisabled:Bool = (PlayState.SONG != null && PlayState.SONG.disableNoteRGB);
		if (PlayState.instance == null ? chartDisabled : ClientPrefs.noteRGBDisabled(chartDisabled))
		{
			rgbShader.forceDisabled = true;
			useRGBShader = false;
		}
		texture = skin;
		scrollFactor.set();
	}

	public function reloadNote()
	{
		var lastAnim:String = null;
		if(animation.curAnim != null) lastAnim = animation.curAnim.name;
		anchorSourceWidth = 0;
		anchorSourceHeight = 0;

		// Note skin selection: append the chosen noteSkin to the texture name when the file exists.
		// Same order as Note.reloadNote: try the direct suffix first (legacy NOTE_assets-<skin> /
		// new noteSkins/NOTE_assets-<skin>). A legacy texture never falls back to noteSkins/*,
		// which would force the legacy style onto the new atlas.
		var loadSkin:String = (texture != null) ? texture : Note.defaultNoteSkin;
		var skinPostfix:String = Note.getNoteSkinPostfix();
		if (skinPostfix.length > 0)
		{
			var direct:String = loadSkin + skinPostfix;
			if (Paths.fileExists('images/' + direct + '.png', IMAGE))
				loadSkin = direct;
			else if (ClientPrefs.data.noteStyle == 'New' && !loadSkin.startsWith('noteSkins/'))
			{
				var prefixed:String = 'noteSkins/' + loadSkin + skinPostfix;
				if (Paths.fileExists('images/' + prefixed + '.png', IMAGE))
					loadSkin = prefixed;
			}
		}

		if(PlayState.isPixelStage)
		{
			loadGraphic(Paths.image('pixelUI/' + loadSkin));
			width = width / 4;
			height = height / 5;
			loadGraphic(Paths.image('pixelUI/' + loadSkin), true, Math.floor(width), Math.floor(height));
			antialiasing = false;
			var b:Int = EKData.getBaseTexture(PlayState.mania, lane);
			setGraphicSize(Std.int(width * PlayState.daPixelZoom * (EKData.pixelScales[PlayState.mania] / EKData.pixelScales[3])));
			updateHitbox();
			animation.add('static', [b]);
			animation.add('pressed', [b + 4, b + 8], 12, false);
			animation.add('confirm', [b + 12, b + 16], 24, false);
		}
		else
		{
			frames = Paths.getSparrowAtlas(loadSkin);
			if (frames != null)
			{
				animation.addByPrefix('static', 'arrow' + animationArray[0]);
				animation.addByPrefix('pressed', animationArray[1] + ' press', 24, false);
				animation.addByPrefix('confirm', animationArray[1] + ' confirm', 24, false);

				antialiasing = ClientPrefs.data.globalAntialiasing;
				setGraphicSize(Std.int(width * 0.7 * Note.noteScale(PlayState.mania)));
			}
		}
		updateHitbox();

		// 模组图集可能把 hold end/hold piece 放在最前面（GlitchNotesPBF.xml、ItsTurnNote.xml 都是如此）。
		// 此时 setGraphicSize 读到的 width 是长条帧宽度，直接拿它当箭头居中锚点会让受体
		// 向左上收缩，音符箭头却仍按自己的箭头帧绘制 —— 在画面上就是箭头相对长条偏右偏下。
		// 这里记录 static 箭头帧的未缩放尺寸；alignToAnchor() 每次按当前 scale 重算，
		// 既对齐 press/confirm 等不同大小的帧，也能跟上编辑器改过的缩放。
		if (frames != null)
		{
			var staticAnim = animation.getByName('static');
			if (staticAnim != null && staticAnim.frames != null && staticAnim.frames.length > 0)
			{
				var staticFrame = frames.frames[staticAnim.frames[0]];
				if (staticFrame != null)
				{
					anchorSourceWidth = staticFrame.sourceSize.x;
					anchorSourceHeight = staticFrame.sourceSize.y;
				}
			}
		}
		if (anchorSourceWidth <= 0 || anchorSourceHeight <= 0)
		{
			anchorSourceWidth = frameWidth;
			anchorSourceHeight = frameHeight;
		}
		alignToAnchor();

		// 0.7.3 atlases: noteSkins/* white textures are tinted by the RGB shader, otherwise ColorSwap.
		useRgbColor = (loadSkin != null && loadSkin.startsWith('noteSkins/'));
		if (rgbShader != null)
		{
			rgbShader.whiteAtlas = useRgbColor;
			rgbShader.fallbackColorSwap = colorSwap;
			rgbShader.enabled = useRgbColor;
		}

		if(lastAnim != null) playAnim(lastAnim, true);
	}

	public function postAddedToGroup() {
		playAnim('static');
		/**
		 * Multi-key positioning:
		 * 1K-3K are laid out by width, 4K by swagWidth, 5K+ by (width - lessX), plus xtra/50/screen half minus restPosition.
		 **/
		switch (PlayState.mania)
		{
			case 0 | 1 | 2: x += width * noteData;
			case 3: x += (Note.swagWidth * noteData);
			default: x += ((width - EKData.lessX[PlayState.mania]) * noteData);
		}
		x += EKData.offsetX[PlayState.mania];
		x += 50;
		x += ((FlxG.width / 2) * player);
		ID = noteData;
		x -= EKData.restPosition[PlayState.mania];
	}

	override function update(elapsed:Float) {
		if(resetAnim > 0) {
			resetAnim -= elapsed;
			if(resetAnim <= 0) {
				playAnim('static');
				resetAnim = 0;
			}
		}
		if(animation.curAnim != null && animation.curAnim.name == 'confirm' && !PlayState.isPixelStage) {
			centerOrigin();
		}
		super.update(elapsed);
	}

	public function playAnim(anim:String, ?force:Bool = false) {
		animation.play(anim, force);
		alignToAnchor();
		if (useRgbColor) {
			// 0.7.3 atlas: 'static' shows the raw white texture, press/confirm are tinted by the RGB palette.
			rgbShader.enabled = (animation.curAnim != null && animation.curAnim.name != 'static');
		} else if(animation.curAnim == null || animation.curAnim.name == 'static') {
			colorSwap.hue = 0;
			colorSwap.saturation = 0;
			colorSwap.brightness = 0;
		} else {
			// Lane colour (base texture colour + target delta + the user's arrowHSV offset).
			applyLaneColor();

			if(animation.curAnim.name == 'confirm' && !PlayState.isPixelStage) {
				centerOrigin();
			}
		}
		refreshSwapShader();
	}

	/** 用 static 箭头帧的缩放后锚点居中，press/confirm 换帧时轨道中心不会跟着变。 */
	function alignToAnchor():Void
	{
		var targetW:Float = ((anchorSourceWidth > 0) ? anchorSourceWidth : frameWidth) * Math.abs(scale.x);
		var targetH:Float = ((anchorSourceHeight > 0) ? anchorSourceHeight : frameHeight) * Math.abs(scale.y);
		offset.x = (frameWidth - targetW) * 0.5;
		offset.y = (frameHeight - targetH) * 0.5;
		centerOrigin();
	}

	/**
	 * Attaches the ColorSwap program only while the lane colour is non-neutral.
	 *
	 * An identity ColorSwap still puts every strum in its own draw item (flixel batches on the
	 * shader instance, not on its uniforms), which is why the eight idle strums used to cost eight
	 * draws. Dropping the shader while neutral lets the idle strums - and the falling notes, which
	 * never attach one - share a single batch.
	 */
	function refreshSwapShader():Void
	{
		if (colorSwap == null) return;
		// The RGB palette owns the sprite's shader while it is active (0.7.3 white atlases).
		if (rgbShader != null && rgbShader.enabled && !rgbShader.forceDisabled && ClientPrefs.data.shaders) return;
		if (rgbShader != null && rgbShader.whiteAtlas)
		{
			if (shader != null) shader = null;
			return;
		}
		var target:FlxShader = colorSwap.isNeutral() ? null : colorSwap.shader;
		if (shader != target) shader = target;
	}

	/** Applies the lane colour to ColorSwap (same as Note). */
	public function applyLaneColor():Void
	{
		if (colorSwap == null) return;
		var delta:Array<Float> = EKData.getLaneColorSwap(PlayState.mania, lane);
		var colorIdx:Int = EKData.letterColorIndex.get(EKData.getLetter(PlayState.mania, lane));
		if (colorIdx < 0) colorIdx = lane;
		var hsv:Array<Int> = (colorIdx < ClientPrefs.data.arrowHSV.length) ? ClientPrefs.data.arrowHSV[colorIdx] : [0, 0, 0];
		var hue:Float = delta[0] + hsv[0] / 360;
		while (hue < 0) hue += 1;
		while (hue >= 1) hue -= 1;
		colorSwap.hue = hue;
		colorSwap.saturation = delta[1] + hsv[1] / 100;
		colorSwap.brightness = delta[2] + hsv[2] / 100;
	}
}
