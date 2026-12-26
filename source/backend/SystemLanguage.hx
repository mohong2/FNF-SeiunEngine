package backend;

import lime.system.Locale;

/**
 * Maps the device's system locale to one of the language folders this engine ships.
 *
 * This is only consulted when the save has no language yet -- the first launch of a
 * brand-new install. The chosen language is then written to the save, so later launches
 * (and later changes to the device language) never override the player's own choice.
 */
class SystemLanguage
{
	/** Language used when the locale is unknown or has no shipped translation. */
	public static inline var FALLBACK:String = 'English';

	/** Language selected for the current system locale. Never returns null. */
	public static function detect():String
	{
		return fromLocale(systemLocale());
	}

	/**
	 * Maps a locale string from any target:
	 *  - "zh_CN", "zh-CN", "zh_CN.UTF-8", "zh-Hans-CN", "zh-SG" -> ChineseSimplified
	 *  - "zh_TW", "zh-HK", "zh-Hant", "zh-Hant-TW", "zh-MO" -> ChineseTraditional
	 *  - "en", "en_US", ... -> English
	 *  - everything else -> English (the shipped fallback).
	 */
	public static function fromLocale(?locale:String):String
	{
		if (locale == null) return FALLBACK;

		var normalized:String = StringTools.trim(locale.toLowerCase());
		// Linux locales carry an encoding suffix ("zh_CN.UTF-8").
		var dot:Int = normalized.indexOf('.');
		if (dot >= 0) normalized = normalized.substr(0, dot);
		normalized = normalized.split('_').join('-');

		var parts:Array<String> = normalized.split('-');
		if (parts.length == 0 || parts[0].length == 0) return FALLBACK;

		switch (parts[0])
		{
			case 'zh':
				var script:String = null;
				var region:String = null;
				if (parts.length > 1)
				{
					if (parts[1] == 'hans' || parts[1] == 'hant')
					{
						script = parts[1];
						if (parts.length > 2) region = parts[2];
					}
					else
						region = parts[1];
				}
				// The script tag wins; without one, Taiwan / Hong Kong / Macau use Traditional.
				var traditional:Bool = script == 'hant'
					|| (script == null && (region == 'tw' || region == 'hk' || region == 'mo'));
				return traditional ? 'ChineseTraditional' : 'ChineseSimplified';

			case 'en':
				return 'English';

			default:
				return FALLBACK;
		}
	}

	/** Reads the system locale through Lime; never throws. */
	static function systemLocale():String
	{
		var locale:String = null;
		try
		{
			locale = Locale.systemLocale;
		}
		catch (e:Dynamic) {}

		#if (sys && !android)
		// Lime's native lookup covers Windows and Linux; if it found nothing, the usual
		// POSIX environment variables may still name the locale (e.g. a bare Linux session).
		if (locale == null || locale.length == 0)
		{
			try
			{
				var envLocale:String = Sys.getEnv('LC_ALL');
				if (envLocale == null || envLocale.length == 0) envLocale = Sys.getEnv('LANG');
				if (envLocale != null && envLocale.length > 0) locale = envLocale;
			}
			catch (e:Dynamic) {}
		}
		#end

		return locale;
	}
}
