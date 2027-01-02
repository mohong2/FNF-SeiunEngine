package objects;

import flixel.math.FlxRect;

class Bar extends FlxSpriteGroup
{
	public var leftBar:FlxSprite;
	public var rightBar:FlxSprite;
	public var bg:FlxSprite;
	public var valueFunction:Void->Float = null;
	public var percent(default, set):Float = 0;
	/** Rendered fill percentage; eases toward `percent` while visualSmooth is on. Scripts read `percent`. */
	public var visualPercent(default, null):Float = 0;
	/** Visual-only smoothing (same idea as FlxBar.visualSmooth): off by default so time bars stay exact. */
	public var visualSmooth:Bool = false;
	public var visualSmoothSpeed:Float = 8;
	public var bounds:Dynamic = {min: 0, max: 1};
	public var leftToRight(default, set):Bool = true;
	/** Upstream-exact fill boundary (from `percent`), for scripts that compute positions from it. */
	public var barCenter(default, null):Float = 0;
	/** Smoothed boundary matching what is actually drawn; used to place the health icons. */
	public var visualBarCenter(default, null):Float = 0;
	var _visualInit:Bool = false;

	// you might need to change this if you want to use a custom bar
	public var barWidth(default, set):Int = 1;
	public var barHeight(default, set):Int = 1;
	public var barOffset:FlxPoint = new FlxPoint(3, 3);

	public function new(x:Float, y:Float, image:String = 'healthBar', valueFunction:Void->Float = null, boundX:Float = 0, boundY:Float = 1)
	{
		super(x, y);
		
		this.valueFunction = valueFunction;
		setBounds(boundX, boundY);
		
		// 0.7.3/1.0.4: bg (transparent-window frame) is drawn OVER the bars, so pick the
		// framed healthBar/timeBar asset unless a mod overrides the image itself.
		bg = new FlxSprite().loadGraphic(Paths.image(Paths.hudBarImageKey(image)));
		bg.antialiasing = ClientPrefs.data.globalAntialiasing;
		barWidth = Std.int(bg.width - 6);
		barHeight = Std.int(bg.height - 6);

		leftBar = new FlxSprite().makeGraphic(Std.int(bg.width), Std.int(bg.height), FlxColor.WHITE);
		//leftBar.color = FlxColor.WHITE;
		leftBar.antialiasing = antialiasing = ClientPrefs.data.globalAntialiasing;

		rightBar = new FlxSprite().makeGraphic(Std.int(bg.width), Std.int(bg.height), FlxColor.WHITE);
		rightBar.color = FlxColor.BLACK;
		rightBar.antialiasing = ClientPrefs.data.globalAntialiasing;

		// Upstream order: the frame image is added last so it renders on top of the fill bars.
		add(leftBar);
		add(rightBar);
		add(bg);
		regenerateClips();
	}

	public var enabled:Bool = true;
	override function update(elapsed:Float) {
		if(!enabled)
		{
			super.update(elapsed);
			return;
		}

		if(valueFunction != null)
		{
			var value:Null<Float> = FlxMath.remapToRange(FlxMath.bound(valueFunction(), bounds.min, bounds.max), bounds.min, bounds.max, 0, 100);
			percent = (value != null ? value : 0);
		}
		else percent = 0;

		if (visualSmooth)
		{
			if (!_visualInit)
			{
				_visualInit = true;
				visualPercent = percent;
				updateBar();
			}
			else if (visualPercent != percent)
			{
				visualPercent += (percent - visualPercent) * (1 - Math.exp(-elapsed * visualSmoothSpeed));
				if (Math.abs(percent - visualPercent) < 0.02) visualPercent = percent;
				updateBar();
			}
		}
		else visualPercent = percent;
		super.update(elapsed);
	}
	
	public function setBounds(min:Float, max:Float)
	{
		bounds.min = min;
		bounds.max = max;
	}

	public function setColors(left:FlxColor = null, right:FlxColor = null)
	{
		if (left != null)
			leftBar.color = left;
		if (right != null)
			rightBar.color = right;
	}

	public function updateBar()
	{
		if(leftBar == null || rightBar == null) return;

		leftBar.setPosition(bg.x, bg.y);
		rightBar.setPosition(bg.x, bg.y);

		var exactSize:Float = 0;
		if(leftToRight) exactSize = FlxMath.lerp(0, barWidth, percent / 100);
		else exactSize = FlxMath.lerp(0, barWidth, 1 - percent / 100);

		var leftSize:Float = exactSize;
		if (visualSmooth)
		{
			if(leftToRight) leftSize = FlxMath.lerp(0, barWidth, visualPercent / 100);
			else leftSize = FlxMath.lerp(0, barWidth, 1 - visualPercent / 100);
		}

		leftBar.clipRect.width = leftSize;
		leftBar.clipRect.height = barHeight;
		leftBar.clipRect.x = barOffset.x;
		leftBar.clipRect.y = barOffset.y;

		rightBar.clipRect.width = barWidth - leftSize;
		rightBar.clipRect.height = barHeight;
		rightBar.clipRect.x = barOffset.x + leftSize;
		rightBar.clipRect.y = barOffset.y;

		barCenter = leftBar.x + exactSize + barOffset.x;
		visualBarCenter = leftBar.x + leftSize + barOffset.x;

		// flixel is retarded
		leftBar.clipRect = leftBar.clipRect;
		rightBar.clipRect = rightBar.clipRect;
	}

	public function regenerateClips()
	{
		if(leftBar != null)
		{
			leftBar.setGraphicSize(Std.int(bg.width), Std.int(bg.height));
			leftBar.updateHitbox();
			leftBar.clipRect = new FlxRect(0, 0, Std.int(bg.width), Std.int(bg.height));
		}
		if(rightBar != null)
		{
			rightBar.setGraphicSize(Std.int(bg.width), Std.int(bg.height));
			rightBar.updateHitbox();
			rightBar.clipRect = new FlxRect(0, 0, Std.int(bg.width), Std.int(bg.height));
		}
		updateBar();
	}

	private function set_percent(value:Float)
	{
		var doUpdate:Bool = false;
		if(value != percent) doUpdate = true;
		percent = value;

		if(doUpdate) updateBar();
		return value;
	}

	private function set_leftToRight(value:Bool)
	{
		leftToRight = value;
		updateBar();
		return value;
	}

	private function set_barWidth(value:Int)
	{
		barWidth = value;
		regenerateClips();
		return value;
	}

	private function set_barHeight(value:Int)
	{
		barHeight = value;
		regenerateClips();
		return value;
	}
}
