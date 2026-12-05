package;

#if DISCORD_ALLOWED
import sys.thread.Thread;

import hxdiscord_rpc.Discord;
import hxdiscord_rpc.Types;
#end

#if LUA_ALLOWED
import llua.Lua;
import llua.State;
#end

using StringTools;

/**
 * Discord Rich Presence wrapper.
 *
 * Backed by hxdiscord_rpc (https://github.com/MAJigsaw77/hxdiscord_rpc), which binds the
 * discord-rpc client directly through hxcpp. The public surface deliberately matches the old
 * linc_discord-rpc based class, so every existing caller (engine states, the online module and
 * Lua/HScript mods) keeps working unchanged:
 *
 *   DiscordClient.initialize() / shutdown() / changePresence(...)
 *   DiscordClient.clientID / _defaultID / isInitialized
 *
 * On targets where DISCORD_ALLOWED is not set every method still exists and compiles to a no-op,
 * so callers do not need their own #if guards.
 */
class DiscordClient
{
	public static var isInitialized:Bool = false;

	/** Application id used when no mod overrides it. */
	public static var _defaultID:String = "863222024192262205";

	/** Application id currently shown in Discord. Assigning a new one reconnects. */
	public static var clientID(default, set):String = _defaultID;

	#if DISCORD_ALLOWED
	/** Reused for every update; Discord copies the struct synchronously. */
	static var presence:DiscordRichPresence = new DiscordRichPresence();
	static var callbackThread:Thread = null;
	static var exitHookAdded:Bool = false;

	/** Cached pack.json branding for the selected mod; refreshed only when the folder changes. */
	static var logoFolder:String = null;
	static var logoImageKey:String = 'icon';
	static var logoImageText:String = null;
	#end

	public function new() {}

	/**
	 * Starts Discord RPC when it is not running yet. Kept as the entry point ClientPrefs uses.
	 */
	public static function check():Void
	{
		#if DISCORD_ALLOWED
		if (!isInitialized) initialize();
		#end
	}

	public static function initialize():Void
	{
		#if DISCORD_ALLOWED
		if (isInitialized) return;

		CoolUtil.traceMsg('trace.discordStart', 'Discord Client starting...');

		var handlers:DiscordEventHandlers = new DiscordEventHandlers();
		handlers.ready = cpp.Function.fromStaticFunction(onReady);
		handlers.disconnected = cpp.Function.fromStaticFunction(onDisconnected);
		handlers.errored = cpp.Function.fromStaticFunction(onError);

		// true keeps the old linc wrapper's autoRegister=1 behaviour.
		Discord.Initialize(clientID, cpp.RawPointer.addressOf(handlers), true, null);
		isInitialized = true;

		addExitHook();

		if (callbackThread == null)
		{
			callbackThread = Thread.create(function()
			{
				while (true)
				{
					if (isInitialized)
					{
						#if DISCORD_DISABLE_IO_THREAD
						// The library was built without its own IO thread, so the connection has to
						// be advanced here before callbacks are dispatched.
						Discord.UpdateConnection();
						#end
						Discord.RunCallbacks();
					}

					Sys.sleep(0.5);
				}
			});
		}

		CoolUtil.traceMsg('trace.discordStarted', 'Discord Client started.');
		#end
	}

	public static function shutdown():Void
	{
		#if DISCORD_ALLOWED
		if (!isInitialized) return;

		isInitialized = false;
		Discord.Shutdown();
		#end
	}

	/**
	 * Pushes a presence. endTimestamp is relative to now, in milliseconds, matching the
	 * long-standing engine/Lua signature.
	 */
	public static function changePresence(details:String, state:Null<String>, ?smallImageKey:String, ?hasStartTimestamp:Bool, ?endTimestamp:Float):Void
	{
		#if DISCORD_ALLOWED
		if (!isInitialized) return;

		var startTimestamp:Float = (hasStartTimestamp == true) ? Date.now().getTime() : 0;
		if (endTimestamp != null && endTimestamp > 0)
			endTimestamp = startTimestamp + endTimestamp;

		refreshModLogo();

		presence.details = details;
		presence.state = state;
		presence.largeImageKey = logoImageKey;
		presence.largeImageText = (logoImageText != null && logoImageText.length > 0)
			? logoImageText
			: "Engine Version: " + states.MainMenuState.psychEngineVersion;
		presence.smallImageKey = smallImageKey;
		// Obtained times are in milliseconds so they are divided so Discord can use it
		presence.startTimestamp = Std.int(startTimestamp / 1000);
		presence.endTimestamp = Std.int(endTimestamp / 1000);
		Discord.UpdatePresence(cpp.RawConstPointer.addressOf(presence));
		#end
	}

	/**
	 * Reconnects with _defaultID. The online menus call this before showing their own presence.
	 */
	public static function resetClientID():Void
	{
		clientID = _defaultID;
	}

	#if MODS_ALLOWED
	/**
	 * Applies the selected mod's pack.json discordRPC id when it declares one.
	 */
	public static function loadModRPC():Void
	{
		#if DISCORD_ALLOWED
		var cfg:backend.ModConfig = backend.ModConfig.load(backend.Mods.currentModDirectory);
		if (cfg.discordClientId != null && cfg.discordClientId.length > 0 && cfg.discordClientId != clientID)
			clientID = cfg.discordClientId;
		#end
	}
	#end

	/**
	 * Refreshes the presence shown while in an online room.
	 */
	public static function updateOnlinePresence():Void
	{
		#if (DISCORD_ALLOWED && ONLINE_ALLOWED)
		if (!isInitialized) return;

		var room = (online.GameClient.room == null) ? null : online.GameClient.room.state;
		if (room == null) return;

		var players:Int = online.GameClient.getPlayerCount();
		var playerText:String = players + (players == 1 ? ' player' : ' players');
		var privacy:String = room.isPrivate ? 'Private' : 'Public';
		var song:String = room.song;

		changePresence('Online - ' + privacy + ' Room', (song != null && song.length > 0) ? song + ' - ' + playerText : playerText);
		#end
	}

	#if LUA_ALLOWED
	public static function addLuaCallbacks(lua:State):Void
	{
		#if DISCORD_ALLOWED
		Lua_helper.add_callback(lua, "changePresence", function(details:String, state:Null<String>, ?smallImageKey:String, ?hasStartTimestamp:Bool, ?endTimestamp:Float) {
			changePresence(details, state, smallImageKey, hasStartTimestamp, endTimestamp);
		});
		#end
	}
	#end

	static function set_clientID(newID:String):String
	{
		if (newID == null || newID.length == 0) newID = _defaultID;

		var changed:Bool = (clientID != newID);
		clientID = newID;

		#if DISCORD_ALLOWED
		if (changed && isInitialized)
		{
			// Discord RPC only reads the application id during Initialize, so a new id means a
			// full reconnect. onReady()/the next changePresence() pushes the presence again.
			shutdown();
			initialize();
		}
		#end
		return newID;
	}

	#if DISCORD_ALLOWED
	static function onReady(request:cpp.RawConstPointer<DiscordUser>):Void
	{
		if (request != null && request[0].username != null)
		{
			var username:String = cast(request[0].username, String);
			var discriminator:String = cast(request[0].discriminator, String);
			if (discriminator != null && discriminator.length > 0 && discriminator != '0')
				CoolUtil.traceMsg('trace.discordReady', '(Discord) Connected to user {}#{}', [username, discriminator]);
			else
				CoolUtil.traceMsg('trace.discordReady', '(Discord) Connected to user {}', [username]);
		}

		changePresence('In the Menus', null);
	}

	static function onError(errorCode:Int, message:cpp.ConstCharStar):Void
	{
		CoolUtil.traceMsg('trace.discordError', 'Discord error! {} : {}', [errorCode, cast(message, String)]);
	}

	static function onDisconnected(errorCode:Int, message:cpp.ConstCharStar):Void
	{
		CoolUtil.traceMsg('trace.discordDisconnected', 'Discord disconnected! {} : {}', [errorCode, cast(message, String)]);
	}

	static function refreshModLogo():Void
	{
		#if MODS_ALLOWED
		var folder:String = states.MainMenuState.selectedModFolder;
		if (folder == null || folder.length == 0)
		{
			logoFolder = null;
			logoImageKey = 'icon';
			logoImageText = null;
			return;
		}

		if (folder == logoFolder) return;

		logoFolder = folder;
		logoImageKey = 'icon';
		logoImageText = null;

		try
		{
			var cfg:backend.ModConfig = backend.ModConfig.load(folder);
			if (cfg.discordLogoKey != null && cfg.discordLogoKey.length > 0) logoImageKey = cfg.discordLogoKey;
			if (cfg.discordLogoText != null && cfg.discordLogoText.length > 0) logoImageText = cfg.discordLogoText;
		}
		catch (e:Dynamic) {}
		#end
	}

	static function addExitHook():Void
	{
		if (exitHookAdded) return;
		exitHookAdded = true;

		try
		{
			lime.app.Application.current.onExit.add(function(_) shutdown());
		}
		catch (e:Dynamic) {}
	}
	#end
}
