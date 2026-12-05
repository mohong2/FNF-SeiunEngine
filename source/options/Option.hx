package options;

import FlxTextMenuItem.FlxTextAttached;


import Controls;
import Language;

using StringTools;

class Option
{
	public var child:FlxTextAttached;
	public var text(get, set):String;
	public var onChange:Void->Void = null; //Pressed enter (on Bool type options) or pressed/held left/right (on other types)

	public var type(get, default):String = 'bool'; //bool, int (or integer), float (or fl), percent, string (or str)
	// Bool will use checkboxes
	// Everything else will use a text

	public var showBoyfriend:Bool = false;
	public var scrollSpeed:Float = 50; //Only works on int/float, defines how fast it scrolls per second while holding left/right

	public var variable:String = null; //Variable from ClientPrefs.data.hx
	public var defaultValue:Dynamic = null;

	public var readOnly:Bool = false;
    public var readOnlyHint:String = "";

	public var curOption:Int = 0; //Don't change this
	public var options:Array<String> = null; //Only used in string type
	public var changeValue:Dynamic = 1; //Only used in int/float/percent type, how much is changed when you PRESS
	public var minValue:Dynamic = null; //Only used in int/float/percent type
	public var maxValue:Dynamic = null; //Only used in int/float/percent type
	public var decimals:Int = 1; //Only used in float/percent type

	public var displayFormat:String = '%v'; //How String/Float/Percent/Int values are shown, %v = Current value, %d = Default value
	public var description:String = '';
	/**
	 * The option's own description, without the live status line some rows append to it
	 * (see OptionLoader.refreshGfxStatus). First assignment wins, so a rebuild can never
	 * stack two status lines.
	 */
	public var descriptionBase:String = null;
	public var name:String = 'Unknown';

	public function new(name:String, description:String = '', variable:String, type:String = 'bool', defaultValue:Dynamic = 'null variable value', ?options:Array<String> = null)
	{
		this.name = name;
		this.description = description;
		this.variable = variable;
		this.type = type;
		this.defaultValue = defaultValue;
		this.options = options;

		if(defaultValue == 'null variable value')
		{
			var currentValue = getValue();
			if (currentValue != null) {
				defaultValue = currentValue;
			} else {
				switch(type)
				{
					case 'bool' | 'button':
						defaultValue = false;
					case 'int' | 'float':
						defaultValue = 0;
					case 'percent':
						defaultValue = 1;
					case 'string':
						defaultValue = '';
						if(options != null && options.length > 0) {
							defaultValue = options[0];
						}
				}
			}
		}

		if(getValue() == null) {
			setValue(defaultValue);
		}

		switch(type)
		{
			case 'string':
				if(options != null) {
					var num:Int = options.indexOf(getValue());
					if(num > -1) {
						curOption = num;
					}
				}
	
			case 'percent':
				displayFormat = '%v%';
				changeValue = 0.01;
				minValue = 0;
				maxValue = 1;
				scrollSpeed = 0.5;
				decimals = 2;
		}
	}


	public function change()
	{
		//nothing lol
		if(onChange != null) {
			onChange();
		}
	}

	/**
	 * 字符串选项的显示值: 优先查语言键 `option.<variable>.<value>` (如 option.noteRGBMode.On),
	 * 没有对应翻译时原样返回存储值, 因此未本地化取值的选项 (如 timeBarType) 显示不受影响。
	 */
	public function localizedValueText(value:Dynamic):String
	{
		var v:String = Std.string(value);
		if (type != 'string' || options == null || options.indexOf(v) < 0)
			return v;
		var key:String = 'option.' + variable + '.' + v;
		return Language.has(key) ? Language.get(key) : v;
	}

	dynamic public function getValue():Dynamic
	{
		var value = Reflect.getProperty(ClientPrefs.data, variable);
		if (value == null)
			value = Reflect.getProperty(ClientPrefs, variable);
		return value;
	}

	dynamic public function setValue(value:Dynamic)
	{
		try{
		return Reflect.setProperty(ClientPrefs.data, variable, value);
		}catch(e){
			return Reflect.setProperty(ClientPrefs, variable, value);
		}
	}

	public function setChild(child:FlxTextAttached)
	{
		this.child = child;
	}

	public function get_text()
	{
		if(child != null) {
			return child.text;
		}
		return null;
	}
	public function set_text(newValue:String = '')
	{
		if(child != null) {
			child.text = newValue;
		}
		return null;
	}

	public function get_type()
	{
		var newValue:String = 'bool';
		switch(type.toLowerCase().trim())
		{
			// 'button' must survive normalization — OptionsState renders it as a
			// "[Press ENTER]" action row, not a checkbox.
			case 'bool' | 'button' | 'int' | 'float' | 'percent' | 'string': newValue = type.toLowerCase().trim();
			case 'integer': newValue = 'int';
			case 'str': newValue = 'string';
			case 'fl': newValue = 'float';
		}
		type = newValue;
		return type;
	}
}