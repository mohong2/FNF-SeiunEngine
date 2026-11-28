package backend;

import ClientPrefs;

/**
 * 三引擎兼容层 (Psych Engine 0.6.3 / 0.7.3 / 1.0.4)。
 *
 * 玩家可在 设置 → Gameplay 里通过 `compatEngine` 选择要模拟的引擎版本:
 *   - "Auto"  : 沿用旧行为 —— 若旧版 `compatibility_mode` 开关为 true 则模拟 0.7.3,
 *               否则保持本引擎原生 0.6.3 行为 (向后兼容老存档)。
 *   - "0.6.3" : 强制 0.6.3 API / UI。
 *   - "0.7.3" : 强制 0.7.3 API / UI (等价于旧 compatibility_mode = true)。
 *   - "1.0.4" : 强制 1.0.4 API / UI (在 0.7.3 基础上补充 1.0.4 专属回调等)。
 *
 * 由于 Note 相关逻辑已改为缓存池/预加载实现, 所有版本差异都应通过这里的
 * 语义化判断来取 (is063 / is073 / is104 / isModern), 而不是散落各处判断
 * ClientPrefs 原始字段。
 */
class CompatEngine
{
	public static final AUTO:String = 'Auto';
	public static final PE_063:String = '0.6.3';
	public static final PE_073:String = '0.7.3';
	public static final PE_104:String = '1.0.4';

	/** 合法取值, 供设置项 / 校验使用。 */
	public static final VALUES:Array<String> = [AUTO, PE_063, PE_073, PE_104];

	static var _rawSel:String;
	static var _rawMode:Bool = false;
	static var _valid:Bool = false;
	static var _resolved:String = PE_063;
	static var _c063:Bool = true;
	static var _c073:Bool = false;
	static var _c104:Bool = false;
	static var _cModern:Bool = false;

	public static function refresh():Void
	{
		_valid = false;
	}

	inline static function sync():Void
	{
		var d:SaveVariables = ClientPrefs.data;
		var sel:String = (d == null) ? null : d.compatEngine;
		var mode:Bool = (d != null) && d.compatibility_mode;
		if (_valid && sel == _rawSel && mode == _rawMode) return;

		_rawSel = sel;
		_rawMode = mode;
		if (sel == null || sel.length == 0 || !VALUES.contains(sel))
			sel = AUTO;
		_resolved = (sel == AUTO) ? (mode ? PE_073 : PE_063) : sel;
		_c063 = (_resolved == PE_063);
		_c073 = (_resolved == PE_073);
		_c104 = (_resolved == PE_104);
		_cModern = _c073 || _c104;
		_valid = true;
	}

	/**
	 * 返回当前生效的引擎标识 ("Auto" 已被解析为具体版本)。
	 * Auto 语义: 旧 `compatibility_mode` 开 = 0.7.3, 关 = 0.6.3。
	 */
	public static function current():String
	{
		sync();
		return _resolved;
	}

	/** 当前是否模拟 Psych Engine 0.6.3。 */
	public static function is063():Bool
	{
		sync();
		return _c063;
	}

	/** 当前是否模拟 Psych Engine 0.7.3。 */
	public static function is073():Bool
	{
		sync();
		return _c073;
	}

	/** 当前是否模拟 Psych Engine 1.0.4。 */
	public static function is104():Bool
	{
		sync();
		return _c104;
	}

	/**
	 * 现代引擎 (0.7.3 / 1.0.4) 共有的行为:
	 *  - noteGroup/uiGroup/comboGroup + Bar 类 UI 结构
	 *  - onSpawnNote / onEvent 带 strumTime 参数
	 *  - goodNoteHit / opponentNoteHit 使用 Math.round(Math.abs(noteData))
	 *  - goodNoteHitPre / opponentNoteHitPre 回调
	 */
	public static function isModern():Bool
	{
		sync();
		return _cModern;
	}

	/**
	 * 旧版 `compatibility_mode` 布尔语义 (供 Lua/HScript 全局变量与
	 * 错误信息风格等沿用): 非 0.6.3 即为 true。
	 */
	public static function compatMode():Bool
	{
		sync();
		return !_c063;
	}

	/** 1.0.4 专属: 命中回调的 Pre 阶段是否在返回 Function_Stop 时提前中止。 */
	public static function stopOnPreHitStop():Bool
	{
		sync();
		return _c104;
	}

	// ======================================================================
	// 判定名词汇表 (0.6.3 / 0.7.3 / 1.0.4 一致)
	//
	// 三个版本的 Rating 表都只有 shit / bad / good / sick, 参考源码里 'marvelous'
	// 零命中 —— 它们的最好判定就是 sick。本引擎多出一档 marvelous (LeatherEngine
	// 风格), 引擎内部照旧用它做 HUD / 结算 / 计分 / 判定图 / 打击音, 但**模组读到的**
	// 判定名必须落回三个版本共有的词汇表: 模组普遍按名字映射判定 (例如
	// `if rating == 'sick'` 才加连击/准确率), 拿到 'marvelous' 会漏掉全部超完美命中,
	// 表现为准确率偏低、连击不涨。
	//
	// 所以这里没有开关也没有版本分支 —— 三个版本行为一致, 属于"API 对齐"而不是可选项。
	// ======================================================================

	/**
	 * 模组可见的判定名: 把引擎内部判定名折叠成 Psych 三个版本共有的写法
	 * (`marvelous` → `sick`)。只用于模组读到的字段 (Note.rating);
	 * 引擎自己的计数/结算/在线/回放仍用原始判定名 (Note.ratingRaw)。
	 */
	public static function ratingNameForScripts(name:String):String
	{
		return (name == 'marvelous') ? 'sick' : name;
	}

	// ======================================================================
	// 1.0.4 兼容: 可选参数的"版本相关默认值"
	//
	// Psych 1.0.4 把一批 Lua 回调的可选参数从"必填"放宽为"有默认值", 并且部分
	// 默认值与 0.6.3/0.7.3 不同。直接照抄 1.0.4 会改变本引擎原生 (0.6.3) 与
	// 0.7.3 模拟模式下的既有行为, 所以这里按当前 CompatEngine 版本取默认值:
	//   - 0.6.3 / 0.7.3: 保持各自原生默认值;
	//   - 1.0.4        : 采用 1.0.4 的默认值。
	//
	// 注意: 这些函数只用于"调用方省略参数"的情形; 显式传参永远优先。
	// ======================================================================

	/** setHealth() 省略参数时的血量默认值 (0.6.3/0.7.3 = 0, 1.0.4 = 1)。 */
	public static function defaultHealth():Float
	{
		return is104() ? 1 : 0;
	}

	/** loadFrames / makeAnimatedLuaSprite 省略 spriteType 时的默认值。 */
	public static function defaultSpriteType():String
	{
		return is104() ? 'auto' : 'sparrow';
	}

	/** setObjectCamera 省略 camera 时的默认值 (0.6.3/0.7.3 = '', 1.0.4 = 'game')。 */
	public static function defaultCamera():String
	{
		return is104() ? 'game' : '';
	}

	/** getMouseX/Y 与 getScreenPositionX/Y 省略 camera 时的默认值。 */
	public static function defaultMouseCamera():String
	{
		return is104() ? 'game' : '';
	}

	/**
	 * keyJustPressed / keyPressed / keyReleased 省略 name 时的默认值。
	 * 1.0.4 把 name 变为可选并默认 ''(空串 = 任意键); 0.6.3/0.7.3 下省略同样
	 * 落到空串分支, 因此三个版本语义一致。
	 */
	public static function defaultKeyName():String
	{
		return '';
	}

	/** mouseClicked / mousePressed / mouseReleased 省略 button 时的默认值 (三个版本都是 'left')。 */
	public static function defaultMouseButton():String
	{
		return 'left';
	}

	/** setAchievementScore 省略 value 时的默认值 (0.7.3 = 1, 1.0.4 = 0)。 */
	public static function defaultAchievementScore():Float
	{
		return is104() ? 0 : 1;
	}
}
