package;

import haxe.Timer;

/**
 * Dev-only Freeplay-entry probe (see ChartLoadProbe for the same pattern).
 *
 * Activation (environment only; normal gameplay never reaches this):
 *   SEIUN_FREEPLAY_PROBE=1
 *   SEIUN_FREEPLAY_PROBE_OUT=<optional result file path>
 *   SEIUN_FREEPLAY_PROBE_STAY=1  keeps the process alive after the result
 *
 * BootState.handOver() boots straight into FreeplayState; FreeplayState.create() reports
 * each phase through mark() and writes one key=value line per phase in finish().
 */
class FreeplayProbe
{
	public static var enabled:Bool = false;
	public static var stayAlive:Bool = false;
	public static var stress:Bool = false;
	public static var uiProbe:Bool = false;

	static var t0:Float = 0;
	static var outPath:String = 'freeplay_probe_result.txt';
	static var lines:Array<String> = [];

	public static function tryAutoStart():Bool
	{
		try
		{
			if (Sys.getEnv('SEIUN_FREEPLAY_PROBE') != '1') return false;
		}
		catch (e:Dynamic)
		{
			return false;
		}

		enabled = true;
		try
		{
			var out:String = Sys.getEnv('SEIUN_FREEPLAY_PROBE_OUT');
			if (out != null && out.length > 0) outPath = out;
			stayAlive = Sys.getEnv('SEIUN_FREEPLAY_PROBE_STAY') == '1';
			stress = Sys.getEnv('SEIUN_FREEPLAY_PROBE_STRESS') == '1';
			uiProbe = Sys.getEnv('SEIUN_FREEPLAY_PROBE_UI') == '1';
		}
		catch (e:Dynamic) {}

		#if MODS_ALLOWED
		states.MainMenuState.loadActiveMod();
		Paths.pushGlobalMods();
		Paths.currentModDirectory = states.MainMenuState.selectedModFolder;

		#end

		begin();
		FlxG.switchState(new states.FreeplayState());
		return true;
	}

	public static function begin():Void
	{
		if (!enabled) return;
		t0 = Timer.stamp();
		lines = [];
	}

	/** Records one phase; the value is the wall time in ms since begin(). */
	public static function mark(name:String):Void
	{
		if (!enabled) return;
		var ms:Float = (Timer.stamp() - t0) * 1000;
		lines.push(name + '=' + Std.string(Math.round(ms * 10) / 10));
	}

	public static function value(name:String, v:Dynamic):Void
	{
		if (!enabled) return;
		lines.push(name + '=' + Std.string(v));
	}

	/**
	 * Scrolls the whole list twice and back, binding and recycling every row on the way.
	 * Used by SEIUN_FREEPLAY_PROBE_STRESS=1 to prove the virtualized list holds up.
	 */
	public static function runStress(state:states.FreeplayState):Void
	{
		if (!enabled || !stress || state == null) return;
		var total:Int = state.filteredSongIndices.length;
		var t0:Float = Timer.stamp();
		var steps:Int = Std.int(Math.min(total * 2 + 20, 2000));
		for (i in 0...steps)
			state.changeSelection(3, false);
		for (i in 0...Std.int(Math.min(total, 500)))
			state.changeSelection(-1, false);
		var ms:Float = (Timer.stamp() - t0) * 1000;
		value('stressSteps', steps);
		value('stressMs', Std.string(Math.round(ms)));
		value('stressAlphabetMs', Std.string(Math.round(state.probeAlphabetMs)));
		value('stressIconMs', Std.string(Math.round(state.probeIconMs)));
		value('stressIconChanges', state.probeIconChanges);
		value('boundRowsAfterStress', state.boundRowCount());
		value('selectedAfterStress', states.FreeplayState.curSelected);
	}

	/** Builds the mod-folder manager once so its layout/font/language code is exercised. */
	public static function runUiProbe():Void
	{
		if (!enabled || !uiProbe) return;
		#if MODS_ALLOWED
		try
		{
			var sub = new substates.ModRootsSubState();
			sub.create();
			value('modRootsUI', 'ok');
			value('modRootsUiRoots', backend.ModRoots.rootCount());

			// Exercise the Android-style directory browser (same code path on desktop):
			// listing, paging, entering/leaving folders and the add/remove guards.
			try
			{
				@:privateAccess sub.openBrowser();
				@:privateAccess sub.moveBrowse(1);
				@:privateAccess sub.enterBrowseSelection();
				@:privateAccess sub.browseUp();
				value('modRootsBrowse', 'ok');
			}
			catch (e:Dynamic)
			{
				value('modRootsBrowse', 'fail: ' + Std.string(e));
			}
			sub.destroy();
		}
		catch (e:Dynamic)
		{
			value('modRootsUI', 'fail: ' + Std.string(e));
		}
		#end
	}

	public static function finish():Void
	{
		if (!enabled) return;
		mark('create_total');
		var text:String = lines.join('\n') + '\n';
		try sys.io.File.saveContent(outPath, text) catch (e:Dynamic) {}
		try Sys.println('[freeplay-probe]\n' + text) catch (e:Dynamic) {}
		if (!stayAlive) Sys.exit(0);
	}
}
