package states.stages;

import flixel.FlxG;
import flixel.group.FlxSpriteGroup;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import flixel.util.FlxTimer;
import openfl.display.BlendMode;
import BGSprite;
import ClientPrefs;
import Note.EventNote;

/**
 * Default "stage" background (Week 1).
 * Public fields on PlayState that this manages:
 *   - dadbattleSmokes (FlxSpriteGroup, created even though unused on stage)
 */
class BaseStage extends StageBackdrop
{
	public function new(playState:PlayState)
	{
		super(playState, 'stage');
	}

	override public function create():Void
	{
		// Stage back
		var bg:BGSprite = new BGSprite('stageback', -600, -200, 0.9, 0.9);
		add(bg);

		// Stage front
		var stageFront:BGSprite = new BGSprite('stagefront', -650, 600, 0.9, 0.9);
		stageFront.setGraphicSize(Std.int(stageFront.width * 1.1));
		stageFront.updateHitbox();
		add(stageFront);

		if (!ClientPrefs.data.lowQuality)
		{
			var stageLight:BGSprite = new BGSprite('stage_light', -125, -100, 0.9, 0.9);
			stageLight.setGraphicSize(Std.int(stageLight.width * 1.1));
			stageLight.updateHitbox();
			add(stageLight);

			var stageLight2:BGSprite = new BGSprite('stage_light', 1225, -100, 0.9, 0.9);
			stageLight2.setGraphicSize(Std.int(stageLight2.width * 1.1));
			stageLight2.updateHitbox();
			stageLight2.flipX = true;
			add(stageLight2);

			var stageCurtains:BGSprite = new BGSprite('stagecurtains', -500, -300, 1.3, 1.3);
			stageCurtains.setGraphicSize(Std.int(stageCurtains.width * 0.9));
			stageCurtains.updateHitbox();
			add(stageCurtains);
		}

		// Dadbattle smoke group — created here for event compatibility, unused on this stage
		playState.dadbattleSmokes = new FlxSpriteGroup();
		add(playState.dadbattleSmokes);
	}

	/**
	 * The 'Dadbattle Spotlight' overlay, spotlight and smoke belong to the Week 1 stage only.
	 *
	 * 0.6.3 created them in PlayState.eventPushed: a custom stage has no dadbattleSmokes, so
	 * dadbattleSmokes.alpha threw a null reference when the chart contained this event. 1.0.4
	 * lets the Week 1 stage (StageWeek1) handle it; this mirrors that structure in BaseStage
	 * so other stages no longer create these objects.
	 */
	override public function eventPushed(event:EventNote):Void
	{
		if (event == null || event.event != 'Dadbattle Spotlight') return;

		playState.dadbattleBlack = new BGSprite(null, -800, -400, 0, 0);
		playState.dadbattleBlack.makeGraphic(Std.int(FlxG.width * 2), Std.int(FlxG.height * 2), FlxColor.BLACK);
		playState.dadbattleBlack.alpha = 0.25;
		playState.dadbattleBlack.visible = false;
		add(playState.dadbattleBlack);

		playState.dadbattleLight = new BGSprite('spotlight', 400, -400);
		playState.dadbattleLight.alpha = 0.375;
		playState.dadbattleLight.blend = ADD;
		playState.dadbattleLight.visible = false;

		playState.dadbattleSmokes.alpha = 0.7;
		playState.dadbattleSmokes.blend = ADD;
		playState.dadbattleSmokes.visible = false;
		add(playState.dadbattleLight);
		add(playState.dadbattleSmokes);

		var offsetX = 200;
		var smoke:BGSprite = new BGSprite('smoke', -1550 + offsetX, 660 + FlxG.random.float(-20, 20), 1.2, 1.05);
		smoke.setGraphicSize(Std.int(smoke.width * FlxG.random.float(1.1, 1.22)));
		smoke.updateHitbox();
		smoke.velocity.x = FlxG.random.float(15, 22);
		smoke.active = true;
		playState.dadbattleSmokes.add(smoke);
		var smoke:BGSprite = new BGSprite('smoke', 1550 + offsetX, 660 + FlxG.random.float(-20, 20), 1.2, 1.05);
		smoke.setGraphicSize(Std.int(smoke.width * FlxG.random.float(1.1, 1.22)));
		smoke.updateHitbox();
		smoke.velocity.x = FlxG.random.float(-15, -22);
		smoke.active = true;
		smoke.flipX = true;
		playState.dadbattleSmokes.add(smoke);
	}

	/** 'Dadbattle Spotlight' trigger logic (previously the same branch in PlayState.triggerEventNote). */
	override public function eventTrigger(eventName:String, value1:String, value2:String):Bool
	{
		if (eventName != 'Dadbattle Spotlight') return false;

		var val:Null<Int> = Std.parseInt(value1);
		if (val == null) val = 0;

		switch (val)
		{
			case 1, 2, 3: //enable and target dad
				if (val == 1) //enable
				{
					playState.dadbattleBlack.visible = true;
					playState.dadbattleLight.visible = true;
					playState.dadbattleSmokes.visible = true;
					playState.defaultCamZoom += 0.12;
				}

				var who:Character = playState.dad;
				if (val > 2) who = playState.boyfriend;
				//2 only targets dad
				playState.dadbattleLight.alpha = 0;
				new FlxTimer().start(0.12, function(tmr:FlxTimer) {
					playState.dadbattleLight.alpha = 0.375;
				});
				playState.dadbattleLight.setPosition(who.getGraphicMidpoint().x - playState.dadbattleLight.width / 2, who.y + who.height - playState.dadbattleLight.height + 50);

			default:
				playState.dadbattleBlack.visible = false;
				playState.dadbattleLight.visible = false;
				playState.defaultCamZoom -= 0.12;
				FlxTween.tween(playState.dadbattleSmokes, {alpha: 0}, 1, {onComplete: function(twn:FlxTween)
				{
					playState.dadbattleSmokes.visible = false;
				}});
		}
		return true;
	}
}
