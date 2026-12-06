package flixel.system;

import flash.events.Event;
import flash.events.IEventDispatcher;
import flash.media.Sound;
import flash.media.SoundChannel;
import flash.media.SoundTransform;
import flash.net.URLRequest;
import flixel.FlxBasic;
 
 
 
import flixel.system.FlxAssets.FlxSoundAsset;
 
import flixel.util.FlxStringUtil;
import openfl.Assets;
#if flash11
import flash.utils.ByteArray;
#end
#if (openfl >= "8.0.0")
import openfl.utils.AssetType;
#end

/**
 * This is the universal flixel sound object, used for streaming, music, and sound effects.
 */
class FlxSound extends FlxBasic
{
	/**
	 * The x position of this sound in world coordinates.
	 * Only really matters if you are doing proximity/panning stuff.
	 */
	public var x:Float;

	/**
	 * The y position of this sound in world coordinates.
	 * Only really matters if you are doing proximity/panning stuff.
	 */
	public var y:Float;

	/**
	 * Whether or not this sound should be automatically destroyed when you switch states.
	 */
	public var persist:Bool;

	/**
	 * The ID3 song name. Defaults to null. Currently only works for streamed sounds.
	 */
	public var name(default, null):String;

	/**
	 * The ID3 artist name. Defaults to null. Currently only works for streamed sounds.
	 */
	public var artist(default, null):String;

	/**
	 * Stores the average wave amplitude of both stereo channels
	 */
	public var amplitude(default, null):Float;

	/**
	 * Just the amplitude of the left stereo channel
	 */
	public var amplitudeLeft(default, null):Float;

	/**
	 * Just the amplitude of the left stereo channel
	 */
	public var amplitudeRight(default, null):Float;

	/**
	 * Whether to call `destroy()` when the sound has finished playing.
	 */
	public var autoDestroy:Bool;

	/**
	 * Tracker for sound complete callback. If assigned, will be called
	 * each time when sound reaches its end.
	 */
	public var onComplete:Void->Void;

	/**
	 * Pan amount. -1 = full left, 1 = full right. Proximity based panning overrides this.
	 */
	public var pan(get, set):Float;

	/**
	 * Whether or not the sound is currently playing.
	 */
	public var playing(get, never):Bool;

	/**
	 * Set volume to a value between 0 and 1 to change how this sound is.
	 */
	public var volume(get, set):Float;

	/**
	 * Set pitch, which also alters the playback speed. Default is 1.
	 */
	public var pitch(get, set):Float;

	/**
	 * The position in runtime of the music playback in milliseconds.
	 * If set while paused, changes only come into effect after a `resume()` call.
	 */
	public var time(get, set):Float;

	/**
	 * The length of the sound in milliseconds.
	 * @since 4.2.0
	 */
	public var length(get, never):Float;

	/**
	 * The sound group this sound belongs to
	 */
	public var group(default, set):FlxSoundGroup;

	/**
	 * Whether or not this sound should loop.
	 */
	public var looped:Bool;

	/**
	 * In case of looping, the point (in milliseconds) from where to restart the sound when it loops back
	 * @since 4.1.0
	 */
	public var loopTime:Float = 0;

	/**
	 * At which point to stop playing the sound, in milliseconds.
	 * If not set / `null`, the sound completes normally.
	 * @since 4.2.0
	 */
	public var endTime:Null<Float>;

	/**
	 * The tween used to fade this sound's volume in and out (set via `fadeIn()` and `fadeOut()`)
	 * @since 4.1.0
	 */
	public var fadeTween:FlxTween;

	/**
	 * Internal tracker for a Flash sound object.
	 */
	@:allow(flixel.system.frontEnds.SoundFrontEnd.load)
	var _sound:Sound;

	/**
	 * Internal tracker for a Flash sound channel object.
	 */
	var _channel:SoundChannel;

	/**
	 * Internal tracker for a Flash sound transform object.
	 */
	var _transform:SoundTransform;

	/** Last values actually pushed to the native channel (see updateTransform). */
	var _appliedVolume:Float = -1;
	var _appliedPan:Float = -2;
	var _appliedPitch:Float = -999;

	/**
	 * Internal tracker for whether the sound is paused or not (not the same as stopped).
	 */
	var _paused:Bool;

	/**
	 * Internal tracker for volume.
	 */
	var _volume:Float;

	/**
	 * Internal tracker for sound channel position.
	 */
	var _time:Float = 0;

	/**
	 * Internal tracker for sound length, so that length can still be obtained while a sound is paused, because _sound becomes null.
	 */
	var _length:Float = 0;

	/**
	 * Internal tracker for pitch.
	 */
	var _pitch:Float = 1.0;

	/**
	 * Internal tracker for total volume adjustment.
	 */
	var _volumeAdjust:Float = 1.0;

	/**
	 * Internal tracker for the sound's "target" (for proximity and panning).
	 */
	var _target:FlxObject;

	/**
	 * Internal tracker for the maximum effective radius of this sound (for proximity and panning).
	 */
	var _radius:Float;

	/**
	 * Internal tracker for whether to pan the sound left and right.  Default is false.
	 */
	var _proximityPan:Bool;

	/**
	 * Helper var to prevent the sound from playing after focus was regained when it was already paused.
	 */
	var _alreadyPaused:Bool = false;

	/**
	 * The FlxSound constructor gets all the variables initialized, but NOT ready to play a sound yet.
	 */
	public function new()
	{
		super();
		reset();
	}

	/**
	 * An internal function for clearing all the variables used by sounds.
	 */
	function reset():Void
	{
		destroy();

		x = 0;
		y = 0;

		_time = 0;
		_paused = false;
		_volume = 1.0;
		_pitch = 1.0;
		_volumeAdjust = 1.0;
		looped = false;
		loopTime = 0.0;
		endTime = 0.0;
		_target = null;
		_radius = 0;
		_proximityPan = false;
		visible = false;
		amplitude = 0;
		amplitudeLeft = 0;
		amplitudeRight = 0;
		autoDestroy = false;

		if (_transform == null)
			_transform = new SoundTransform();
		_transform.pan = 0;
	}

	override public function destroy():Void
	{
		_transform = null;
		exists = false;
		active = false;
		_target = null;
		name = null;
		artist = null;

		if (_channel != null)
		{
			_channel.removeEventListener(Event.SOUND_COMPLETE, stopped);
			_channel.stop();
			_channel = null;
		}

		if (_sound != null)
		{
			_sound.removeEventListener(Event.ID3, gotID3);
			_sound = null;
		}

		onComplete = null;

		super.destroy();
	}

	/**
	 * Handles fade out, fade in, panning, proximity, and amplitude operations each frame.
	 */
	override public function update(elapsed:Float):Void
	{
		if (!playing)
			return;

		_time = _channel.position;

		var radialMultiplier:Float = 1.0;

		// Distance-based volume control
		if (_target != null)
		{
			var targetPosition = _target.getPosition();
			radialMultiplier = targetPosition.distanceTo(FlxPoint.weak(x, y)) / _radius;
			targetPosition.put();
			radialMultiplier = 1 - FlxMath.bound(radialMultiplier, 0, 1);

			if (_proximityPan)
			{
				var d:Float = (x - _target.x) / _radius;
				_transform.pan = FlxMath.bound(d, -1, 1);
			}
		}

		_volumeAdjust = radialMultiplier;
		updateTransform();

		if (_transform.volume > 0)
		{
			amplitudeLeft = _channel.leftPeak / _transform.volume;
			amplitudeRight = _channel.rightPeak / _transform.volume;
			amplitude = (amplitudeLeft + amplitudeRight) * 0.5;
		}
		else
		{
			amplitudeLeft = 0;
			amplitudeRight = 0;
			amplitude = 0;
		}

		if (endTime != null && _time >= endTime)
			stopped();
	}

	override public function kill():Void
	{
		super.kill();
		cleanup(false);
	}

	/**
	 * One of the main setup functions for sounds, this function loads a sound from an embedded MP3.
	 *
	 * @param	EmbeddedSound	An embedded Class object representing an MP3 file.
	 * @param	Looped			Whether or not this sound should loop endlessly.
	 * @param	AutoDestroy		Whether or not this FlxSound instance should be destroyed when the sound finishes playing.
	 * 							Default value is false, but `FlxG.sound.play()` and `FlxG.sound.stream()` will set it to true by default.
	 * @param	OnComplete		Called when the sound finished playing
	 * @return	This FlxSound instance (nice for chaining stuff together, if you're into that).
	 */
	public function loadEmbedded(EmbeddedSound:FlxSoundAsset, Looped:Bool = false, AutoDestroy:Bool = false, ?OnComplete:Void->Void):FlxSound
	{
		if (EmbeddedSound == null)
			return this;

		cleanup(true);

		if ((EmbeddedSound is Sound))
		{
			_sound = EmbeddedSound;
		}
		else if ((EmbeddedSound is Class))
		{
			_sound = Type.createInstance(EmbeddedSound, []);
		}
		else if ((EmbeddedSound is String))
		{
			if (Assets.exists(EmbeddedSound, AssetType.SOUND) || Assets.exists(EmbeddedSound, AssetType.MUSIC))
				_sound = Assets.getSound(EmbeddedSound);
			else
				FlxG.log.error('Could not find a Sound asset with an ID of \'$EmbeddedSound\'.');
		}

		// NOTE: can't pull ID3 info from embedded sound currently
		return init(Looped, AutoDestroy, OnComplete);
	}

	/**
	 * One of the main setup functions for sounds, this function loads a sound from a URL.
	 *
	 * @param	SoundURL		A string representing the URL of the MP3 file you want to play.
	 * @param	Looped			Whether or not this sound should loop endlessly.
	 * @param	AutoDestroy		Whether or not this FlxSound instance should be destroyed when the sound finishes playing.
	 * 							Default value is false, but `FlxG.sound.play()` and `FlxG.sound.stream()` will set it to true by default.
	 * @param	OnComplete		Called when the sound finished playing
	 * @param	OnLoad			Called when the sound finished loading.
	 * @return	This FlxSound instance (nice for chaining stuff together, if you're into that).
	 */
	public function loadStream(SoundURL:String, Looped:Bool = false, AutoDestroy:Bool = false, ?OnComplete:Void->Void, ?OnLoad:Void->Void):FlxSound
	{
		cleanup(true);

		_sound = new Sound();
		_sound.addEventListener(Event.ID3, gotID3);
		var loadCallback:Event->Void = null;
		loadCallback = function(e:Event)
		{
			(e.target : IEventDispatcher).removeEventListener(e.type, loadCallback);
			// Check if the sound was destroyed before calling. Weak ref doesn't guarantee GC.
			if (_sound == e.target)
			{
				_length = _sound.length;
				if (OnLoad != null)
					OnLoad();
			}
		}
		// Use a weak reference so this can be garbage collected if destroyed before loading.
		_sound.addEventListener(Event.COMPLETE, loadCallback, false, 0, true);
		_sound.load(new URLRequest(SoundURL));

		return init(Looped, AutoDestroy, OnComplete);
	}

	#if flash11
	/**
	 * One of the main setup functions for sounds, this function loads a sound from a ByteArray.
	 *
	 * @param	Bytes 			A ByteArray object.
	 * @param	Looped			Whether or not this sound should loop endlessly.
	 * @param	AutoDestroy		Whether or not this FlxSound instance should be destroyed when the sound finishes playing.
	 * 							Default value is false, but `FlxG.sound.play()` and `FlxG.sound.stream()` will set it to true by default.
	 * @return	This FlxSound instance (nice for chaining stuff together, if you're into that).
	 */
	public function loadByteArray(Bytes:ByteArray, Looped:Bool = false, AutoDestroy:Bool = false, ?OnComplete:Void->Void):FlxSound
	{
		cleanup(true);

		_sound = new Sound();
		_sound.addEventListener(Event.ID3, gotID3);
		_sound.loadCompressedDataFromByteArray(Bytes, Bytes.length);

		return init(Looped, AutoDestroy, OnComplete);
	}
	#end

	function init(Looped:Bool = false, AutoDestroy:Bool = false, ?OnComplete:Void->Void):FlxSound
	{
		looped = Looped;
		autoDestroy = AutoDestroy;
		updateTransform();
		exists = true;
		onComplete = OnComplete;
		_length = (_sound == null) ? 0 : _sound.length;
		endTime = _length;
		return this;
	}

	/**
	 * Call this function if you want this sound's volume to change
	 * based on distance from a particular FlxObject.
	 *
	 * @param	X			The X position of the sound.
	 * @param	Y			The Y position of the sound.
	 * @param	TargetObject		The object you want to track.
	 * @param	Radius			The maximum distance this sound can travel.
	 * @param	Pan			Whether panning should be used in addition to the volume changes.
	 * @return	This FlxSound instance (nice for chaining stuff together, if you're into that).
	 */
	public function proximity(X:Float, Y:Float, TargetObject:FlxObject, Radius:Float, Pan:Bool = true):FlxSound
	{
		x = X;
		y = Y;
		_target = TargetObject;
		_radius = Radius;
		_proximityPan = Pan;
		return this;
	}

	/**
	 * Call this function to play the sound - also works on paused sounds.
	 *
	 * @param   ForceRestart   Whether to start the sound over or not.
	 *                         Default value is false, meaning if the sound is already playing or was
	 *                         paused when you call play(), it will continue playing from its current
	 *                         position, NOT start again from the beginning.
	 * @param   StartTime      At which point to start playing the sound, in milliseconds.
	 * @param   EndTime        At which point to stop playing the sound, in milliseconds.
	 *                         If not set / `null`, the sound completes normally.
	 */
	public function play(ForceRestart:Bool = false, StartTime:Float = 0.0, ?EndTime:Float):FlxSound
	{
		if (!exists)
			return this;

		if (ForceRestart)
			cleanup(false, true);
		else if (playing) // Already playing sound
			return this;

		if (_paused)
			resume();
		else
			startSound(StartTime);

		endTime = EndTime;
		return this;
	}

	/**
	 * Unpause a sound. Only works on sounds that have been paused.
	 */
	public function resume():FlxSound
	{
		if (!_paused)
			return this;

		if (_channel != null)
		{
			// A position assigned while paused only lands here: seek the living
			// source (a native seek for streams) instead of rebuilding the channel.
			try
			{
				if (Math.abs(_channel.position - _time) > 1.0)
					_channel.position = _time;
			}
			catch (e:Dynamic) {}

			if (resumeChannel())
			{
				_paused = false;
				active = true;
				return this;
			}

			cleanup(false, false);
		}

		_paused = false;
		startSound(_time);
		return this;
	}

	/**
	 * Call this function to pause this sound.
	 */
	public function pause():FlxSound
	{
		if (!playing)
			return this;

		_time = _channel.position;

		// Keep the channel (and its lime AudioSource) alive. Destroying it costs
		// nothing for a fully decoded sound, but a streamed buffer owns its
		// decoder, ring and feeder thread: stop() tears all of that down and
		// resume() then pays for a fresh file open + decode + seek. A lime source
		// can pause in place for the price of one native call.
		if (pauseChannel())
		{
			_paused = true;
			active = false;
			return this;
		}

		_paused = true;
		cleanup(false, false);
		return this;
	}

	/**
	 * Call this function to stop this sound.
	 */
	public inline function stop():FlxSound
	{
		cleanup(autoDestroy, true);
		return this;
	}

	/**
	 * Helper function that tweens this sound's volume.
	 *
	 * @param	Duration	The amount of time the fade-out operation should take.
	 * @param	To			The volume to tween to, 0 by default.
	 */
	public inline function fadeOut(Duration:Float = 1, ?To:Float = 0, ?onComplete:FlxTween->Void):FlxSound
	{
		if (fadeTween != null)
			fadeTween.cancel();
		fadeTween = FlxTween.num(volume, To, Duration, {onComplete: onComplete}, volumeTween);

		return this;
	}

	/**
	 * Helper function that tweens this sound's volume.
	 *
	 * @param	Duration	The amount of time the fade-in operation should take.
	 * @param	From		The volume to tween from, 0 by default.
	 * @param	To			The volume to tween to, 1 by default.
	 */
	public inline function fadeIn(Duration:Float = 1, From:Float = 0, To:Float = 1, ?onComplete:FlxTween->Void):FlxSound
	{
		if (!playing)
			play();

		if (fadeTween != null)
			fadeTween.cancel();

		fadeTween = FlxTween.num(From, To, Duration, {onComplete: onComplete}, volumeTween);
		return this;
	}

	function volumeTween(f:Float):Void
	{
		volume = f;
	}

	/**
	 * Returns the currently selected "real" volume of the sound (takes fades and proximity into account).
	 *
	 * @return	The adjusted volume of the sound.
	 */
	public inline function getActualVolume():Float
	{
		return _volume * _volumeAdjust;
	}

	/**
	 * Helper function to set the coordinates of this object.
	 * Sound positioning is used in conjunction with proximity/panning.
	 *
	 * @param        X        The new x position
	 * @param        Y        The new y position
	 */
	public inline function setPosition(X:Float = 0, Y:Float = 0):Void
	{
		x = X;
		y = Y;
	}

	/**
	 * Call after adjusting the volume to update the sound channel's settings.
	 */
	@:allow(flixel.system.FlxSoundGroup)
	function updateTransform():Void
	{
		_transform.volume = #if FLX_SOUND_SYSTEM (FlxG.sound.muted ? 0 : 1) * FlxG.sound.volume * backend.AudioDim.factor * #end
			(group != null ? group.volume : 1) * _volume * _volumeAdjust;

		if (_channel == null)
			return;

		// update() calls this on every frame for every playing sound. Writing the same
		// values back to the channel runs gain/pan math (and a native setPitch) unchanged, so
		// skip the write when the final values did not move.
		if (Math.abs(_transform.volume - _appliedVolume) < 0.0001
			&& Math.abs(_transform.pan - _appliedPan) < 0.0001
			&& _pitch == _appliedPitch)
			return;

		_appliedVolume = _transform.volume;
		_appliedPan = _transform.pan;
		_appliedPitch = _pitch;

		_channel.soundTransform = _transform;

		var source:lime.media.AudioSource = getAudioSource(_channel);

		if (source != null)
		{
			#if cpp
			@:privateAccess
			source.__backend.setPitch(_pitch);
			// trace('changing $name pitch new $_pitch');
			#end
		}
	}

	/**
	 * Forces the next `updateTransform()` to push volume/pan/pitch to the native
	 * channel even when the values did not change.
	 *
	 * The `_applied*` cache above assumes FlxSound owns every write to the channel.
	 * Code that pokes the `lime.media.AudioSource` directly (PlayState's
	 * seekAudioToZero() restarts the source after a pre-buffer) can have its
	 * transform reset by lime, and the cache would then skip the restore - the song
	 * keeps playing at whatever volume the source ended up with.
	 */
	public inline function invalidateTransform():Void
	{
		_appliedVolume = -1;
		_appliedPan = -2;
		_appliedPitch = -999;
	}

	/**
	 * Pauses the lime source behind the current channel, if there is one.
	 *
	 * @return	true when a source was paused (false means: no live source, the
	 *          caller has to fall back to destroying the channel).
	 */
	function pauseChannel():Bool
	{
		var source:lime.media.AudioSource = getAudioSource(_channel);

		if (source == null)
			return false;

		try
		{
			source.pause();
			return true;
		}
		catch (e:Dynamic) {}

		return false;
	}

	/**
	 * Resumes the lime source behind the current channel, if there is one.
	 *
	 * @return	true when a source was resumed.
	 */
	function resumeChannel():Bool
	{
		var source:lime.media.AudioSource = getAudioSource(_channel);

		if (source == null)
			return false;

		try
		{
			source.play();
			return true;
		}
		catch (e:Dynamic) {}

		return false;
	}

	/**
	 * Resolves the `lime.media.AudioSource` behind a `flash.media.SoundChannel`.
	 *
	 * openfl 9.5.2 renamed the private `SoundChannel` field `__source` to `__audioSource`
	 * (the bundled 9.2.1 fork still uses `__source`). Keeping the version switch and the
	 * `@:privateAccess` in this single accessor lets every call site stay version-agnostic.
	 *
	 * @param	channel	The channel to inspect, may be null.
	 * @return	The audio source, or null when the channel has none.
	 */
	public static function getAudioSource(channel:SoundChannel):lime.media.AudioSource
	{
		if (channel == null)
			return null;

		var source:lime.media.AudioSource = null;

		@:privateAccess
		source = #if (openfl >= version("9.5.0")) channel.__audioSource #else channel.__source #end;

		return source;
	}

	/**
	 * An internal helper function used to attempt to start playing
	 * the sound and populate the _channel variable.
	 */
	function startSound(StartTime:Float):Void
	{
		if (_sound == null)
			return;

		_time = StartTime;
		_paused = false;
		_channel = _sound.play(_time, 0, _transform);
		_appliedVolume = -1;
		_appliedPan = -2;
		_appliedPitch = -999;
		if (_channel != null)
		{
			#if (sys && openfl_legacy)
			pitch = _pitch;
			#end
			_channel.addEventListener(Event.SOUND_COMPLETE, stopped);
			active = true;
		}
		else
		{
			exists = false;
			active = false;
		}
	}

	/**
	 * An internal helper function used to help Flash
	 * clean up finished sounds or restart looped sounds.
	 */
	function stopped(?_):Void
	{
		if (onComplete != null)
			onComplete();

		if (looped)
		{
			cleanup(false);
			play(false, loopTime, endTime);
		}
		else
			cleanup(autoDestroy);
	}

	/**
	 * An internal helper function used to help Flash clean up (and potentially re-use) finished sounds.
	 * Will stop the current sound and destroy the associated SoundChannel, plus,
	 * any other commands ordered by the passed in parameters.
	 *
	 * @param  destroySound    Whether or not to destroy the sound. If this is true,
	 *                         the position and fading will be reset as well.
	 * @param  resetPosition   Whether or not to reset the position of the sound.
	 */
	function cleanup(destroySound:Bool, resetPosition:Bool = true):Void
	{
		if (destroySound)
		{
			reset();
			return;
		}

		if (_channel != null)
		{
			_channel.removeEventListener(Event.SOUND_COMPLETE, stopped);
			_channel.stop();
			_channel = null;
		}

		active = false;
		// The channel is gone: the next one gets a fresh transform.
		invalidateTransform();

		if (resetPosition)
		{
			_time = 0;
			_paused = false;
		}
	}

	/**
	 * Internal event handler for ID3 info (i.e. fetching the song name).
	 */
	function gotID3(_):Void
	{
		name = _sound.id3.songName;
		artist = _sound.id3.artist;
		_sound.removeEventListener(Event.ID3, gotID3);
	}

	#if FLX_SOUND_SYSTEM
	@:allow(flixel.system.frontEnds.SoundFrontEnd)
	function onFocus():Void
	{
		if (!_alreadyPaused)
			resume();
	}

	@:allow(flixel.system.frontEnds.SoundFrontEnd)
	function onFocusLost():Void
	{
		_alreadyPaused = _paused;
		pause();
	}
	#end

	function set_group(group:FlxSoundGroup):FlxSoundGroup
	{
		if (this.group != group)
		{
			var oldGroup:FlxSoundGroup = this.group;

			// New group must be set before removing sound to prevent infinite recursion
			this.group = group;

			if (oldGroup != null)
				oldGroup.remove(this);

			if (group != null)
				group.add(this);

			updateTransform();
		}
		return group;
	}

	inline function get_playing():Bool
	{
		// A paused sound keeps its channel (see pause()), but it is not playing.
		return _channel != null && !_paused;
	}

	inline function get_volume():Float
	{
		return _volume;
	}

	function set_volume(Volume:Float):Float
	{
		_volume = FlxMath.bound(Volume, 0, 1);
		updateTransform();
		return Volume;
	}

	inline function get_pitch():Float
	{
		return _pitch;
	}

	function set_pitch(v:Float):Float
	{
		return _pitch = v;
	}

	inline function get_pan():Float
	{
		return _transform.pan;
	}

	inline function set_pan(pan:Float):Float
	{
		return _transform.pan = pan;
	}

	inline function get_time():Float
	{
		return _time;
	}

	function set_time(time:Float):Float
	{
		// A live lime source can move its playhead in place. Rebuilding the channel
		// used to be the only way, and for a streaming buffer that means reopening
		// the file, refilling the ring and spawning a new feeder thread - the whole
		// cost of starting the song, paid again on every seek (drift resyncs,
		// editors scrubbing, scripted jumps).
		if (playing && _channel != null && getAudioSource(_channel) != null)
		{
			if (time < 0)
				time = 0;

			_channel.position = time;
			return _time = time;
		}

		if (playing)
		{
			cleanup(false, true);
			startSound(time);
		}
		return _time = time;
	}

	inline function get_length():Float
	{
		return _length;
	}

	override public function toString():String
	{
		return FlxStringUtil.getDebugString([
			LabelValuePair.weak("playing", playing),
			LabelValuePair.weak("time", time),
			LabelValuePair.weak("length", length),
			LabelValuePair.weak("volume", volume),
			LabelValuePair.weak("pitch", pitch)
		]);
	}
}
