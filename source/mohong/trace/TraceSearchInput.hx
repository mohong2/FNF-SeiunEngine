package mohong.trace;

import openfl.Lib;
import openfl.display.DisplayObjectContainer;
import openfl.display.Stage;
import openfl.events.Event;
// lime, not openfl: Window.setTextInputRect takes a lime.math.Rectangle, and the two
	// Rectangle classes are unrelated types as far as the compiler is concerned.
	import lime.math.Rectangle;
import openfl.text.TextField;
import openfl.text.TextFieldType;
import openfl.text.TextFormat;

/**
 * Keyboard capture for the panel's search box.
 *
 * The panel cannot use a Flixel input widget: it is a plain OpenFL sprite on
 * Lib.current with FlxG.keys switched off, and the widget classes expect a FlxG
 * state to live in. What Flixel's own text input does instead - and what this
 * mirrors - is a 1x1 TextField parked inside the owner, made the stage focus so
 * the OS delivers real text (IME composition included) instead of raw key codes.
 *
 * On Android that focused field is also what raises the soft keyboard, so the
 * same code path makes search usable on a phone without a second implementation.
 */
class TraceSearchInput
{
	/** Raised on every edit, with the new text. */
	public var onChange:String -> Void = null;

	/** Raised on Enter. */
	public var onSubmit:Void -> Void = null;

	var field:TextField;
	var owner:DisplayObjectContainer;
	var suppress:Bool = false;

	public function new()
	{
		field = new TextField();
		field.type = TextFieldType.INPUT;
		field.selectable = true;
		field.multiline = false;
		field.wordWrap = false;
		field.background = false;
		field.border = false;
		field.alpha = 0.01;
		field.width = 1;
		field.height = 1;
		field.defaultTextFormat = new TextFormat(null, 12, 0xFFFFFF);
		field.addEventListener(Event.CHANGE, onTextChanged);
	}

	function onTextChanged(_e:Event):Void
	{
		if (suppress || onChange == null)
			return;
		onChange(field.text != null ? field.text : '');
	}

	/** Park the field inside the overlay; it must be on the display list to focus. */
	public function attach(parent:DisplayObjectContainer):Void
	{
		if (parent == null || field.parent == parent)
			return;
		if (field.parent != null)
			field.parent.removeChild(field);
		parent.addChild(field);
		owner = parent;
	}

	public function isFocused():Bool
	{
		var stage:Stage = field.stage;
		return stage != null && stage.focus == field;
	}

	public function focus(x:Float, y:Float):Void
	{
		if (owner != null && field.parent == null)
			owner.addChild(field);
		var stage:Stage = field.stage;
		if (stage == null)
			return;

		field.x = x;
		field.y = y;
		stage.focus = field;

		#if mobile
		// The stage focus alone does not raise the native keyboard: the window has to
		// be told where the caret is, and Android needs the platform bridge.
		if (stage.window != null)
		{
			stage.window.setTextInputRect(new Rectangle(x, y, 1, 1));
			stage.window.textInputEnabled = true;
		}
		try
		{
			backend.SeiunOverlay.showKeyboard();
		}
		catch (e:Dynamic) {}
		#end
	}

	public function blur():Void
	{
		var stage:Stage = field.stage;
		if (stage == null)
			return;
		if (stage.focus == field)
			stage.focus = null;

		#if mobile
		if (stage.window != null)
			stage.window.textInputEnabled = false;
		try
		{
			backend.SeiunOverlay.dismissKeyboard();
		}
		catch (e:Dynamic) {}
		#end
	}

	public function getText():String
	{
		return field.text != null ? field.text : '';
	}

	/** Write without echoing back through onChange. */
	public function setText(value:String):Void
	{
		suppress = true;
		field.text = value != null ? value : '';
		suppress = false;
	}
}
