package backend;

import openfl.filters.BitmapFilter;

// PsychCamera handles followLerp based on elapsed
// and stops camera from snapping at higher framerates

class PsychCamera extends FlxCamera
{
	override public function update(elapsed:Float):Void
	{
		// follow the target, if there is one
		if (target != null)
		{
			updateFollowDelta(elapsed);
		}

		updateScroll();
		updateFlash(elapsed);
		updateFade(elapsed);

		// updateFlash/updateFade run user completion callbacks, which are allowed to
		// remove (and therefore destroy()) this camera - e.g. cam.fade(..., callback)
		// calling FlxG.cameras.remove(cam, true). destroy() nulls flashSprite.
		if (flashSprite == null)
			return;

		// OpenFL's filters setter clones every filter and marks the whole display list
		// render-dirty, so writing it every frame is a per-frame allocation + a full-tree
		// dirty flag. A mod that mounts seven camera shaders would pay seven clones per
		// camera per frame for nothing: the uniforms (uTime, blurWidth, ...) live on the
		// shared Shader object, not on the filter. Only re-apply when the array really
		// changed - by identity *or* by content, because scripts do push() into
		// cam.filters in place and that never changes the reference.
		var desiredFilters:Null<Array<BitmapFilter>> = filtersEnabled ? filters : null;
		if (filtersDiffer(desiredFilters, _appliedFilterList))
		{
			// Keep a copy, so this array can never be the caller's array (an in-place push
			// is then visible next frame) and so later mutation of ours is impossible.
			_appliedFilterList = desiredFilters == null ? null : desiredFilters.copy();
			flashSprite.filters = desiredFilters;
		}

		updateFlashSpritePosition();
		updateShake(elapsed);
	}

	/** Last filter array actually pushed to flashSprite (a copy, never the caller's). */
	var _appliedFilterList:Null<Array<BitmapFilter>> = null;

	/** Null-safe identity + element comparison for two filter arrays. */
	static function filtersDiffer(a:Null<Array<BitmapFilter>>, b:Null<Array<BitmapFilter>>):Bool
	{
		if (a == b) return false;
		if (a == null || b == null) return true;
		if (a.length != b.length) return true;
		for (i in 0...a.length)
			if (a[i] != b[i]) return true;
		return false;
	}

	public function updateFollowDelta(?elapsed:Float = 0):Void
	{
		// Either follow the object closely,
		// or double check our deadzone and update accordingly.
		if (deadzone == null)
		{
			target.getMidpoint(_point);
			_point.addPoint(targetOffset);
			_scrollTarget.set(_point.x - width * 0.5, _point.y - height * 0.5);
		}
		else
		{
			var edge:Float;
			var targetX:Float = target.x + targetOffset.x;
			var targetY:Float = target.y + targetOffset.y;

			if (style == SCREEN_BY_SCREEN)
			{
				if (targetX >= (scroll.x + width))
				{
					_scrollTarget.x += width;
				}
				else if (targetX < scroll.x)
				{
					_scrollTarget.x -= width;
				}

				if (targetY >= (scroll.y + height))
				{
					_scrollTarget.y += height;
				}
				else if (targetY < scroll.y)
				{
					_scrollTarget.y -= height;
				}
			}
			else
			{
				edge = targetX - deadzone.x;
				if (_scrollTarget.x > edge)
				{
					_scrollTarget.x = edge;
				}
				edge = targetX + target.width - deadzone.x - deadzone.width;
				if (_scrollTarget.x < edge)
				{
					_scrollTarget.x = edge;
				}

				edge = targetY - deadzone.y;
				if (_scrollTarget.y > edge)
				{
					_scrollTarget.y = edge;
				}
				edge = targetY + target.height - deadzone.y - deadzone.height;
				if (_scrollTarget.y < edge)
				{
					_scrollTarget.y = edge;
				}
			}

			if ((target is FlxSprite))
			{
				if (_lastTargetPosition == null)
				{
					_lastTargetPosition = FlxPoint.get(target.x, target.y); // Creates this point.
				}
				_scrollTarget.x += (target.x - _lastTargetPosition.x) * followLead.x;
				_scrollTarget.y += (target.y - _lastTargetPosition.y) * followLead.y;

				_lastTargetPosition.x = target.x;
				_lastTargetPosition.y = target.y;
			}
		}

		if (followLerp >= 60 / FlxG.updateFramerate)
		{
			scroll.copyFrom(_scrollTarget); // no easing
		}
		else
		{
			scroll.x += (_scrollTarget.x - scroll.x) * followLerp * FlxG.updateFramerate / 60;
			scroll.y += (_scrollTarget.y - scroll.y) * followLerp * FlxG.updateFramerate / 60;
		}
	}

	override function set_followLerp(value:Float)
	{
		return followLerp = value;
	}
}