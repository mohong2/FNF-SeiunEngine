package;

 
import flixel.system.FlxAssets.FlxShader;

/**
 * HSV 调色容器。
 *
 * 万级 Note 性能关键点: Flixel 的 `startQuadBatch` 按**着色器对象标识**分批
 * (`_headTiles.shader == shader` 才复用当前批次), 所以"每 Note 一个 ColorSwapShader
 * 实例"会把同贴图的音符拆成每帧数百到上千个 draw call —— 实测 6,000 Note 同刻压力谱:
 * 6024 个 draw item / 6047 个 quad, 共享着色器后降到 38 个批次。
 *
 * 因此着色器改为懒创建 + 只读共享: 中性参数 (hue/sat/brt 全 0) 的所有 ColorSwap 共用
 * 同一个实例 (见 `_neutral`), 参与渲染的 GLSL 与 uniform 完全不变, 只是批次能重新合并;
 * 参数一旦离开中性区间就写时复制到私有实例并通知持有者重新挂载 (`onChange`),
 * 所以共享实例的值永远不被改动。
 */
class ColorSwap {
	/**
	 * 共享的中性着色器实例。
	 *
	 * Flixel 的 `FlxCamera.startQuadBatch` 用 **对象标识** 判断能否合批，所以"每个 Note 自己
	 * new 一个参数完全相同的 ColorSwapShader"会让同贴图的音符拆成数千个 draw call ——
	 * 密集段每帧数千次 drawElements（实测 6,000 Note 同刻压力谱为 6024 个 draw item）。
	 *
	 * 因此中性参数 (hue/sat/brt 全 0) 共用这一个实例：着色器照旧参与渲染，输出与逐实例
	 * 完全相同（同一段 GLSL、同一组 uniform），但批次能合并回去。
	 * 一旦某个 ColorSwap 的参数离开中性区间，先在 syncShader 里脱离共享、拿到私有实例，
	 * 再写 uniform，所以共享实例的值永远不被改动（写时复制）。
	 */
	static var _neutral:ColorSwapShader = null;

	/**
	 * 按 (hue, saturation, brightness) 精确值共享的着色器。
	 *
	 * 轨道色只有少数几组组合，共享之后同轨道的 Note 共用同一个 `FlxShader` 实例，
	 * Flixel 的批次才不会被"每个 Note 一个实例"拆开（配合 NoteGroup 的同轨道连续绘制）。
	 */
	static var _colorShaders:Map<String, ColorSwapShader> = null;
	static var _colorShaderCount:Int = 0;

	/** 共享色实例的上限: 模组给单个 Note 逐帧改色时退回私有实例，避免无界增长。 */
	static inline var MAX_SHARED_COLORS:Int = 256;

	var _shader:ColorSwapShader = null;
	/** True 表示 _shader 指向共享实例（中性实例或按色缓存实例，只读）。 */
	var _shared:Bool = false;

	static function neutralShader():ColorSwapShader
	{
		if (_neutral == null)
		{
			_neutral = new ColorSwapShader();
			_neutral.uTime.value = [0.0, 0.0, 0.0];
			_neutral.awesomeOutline.value = [false];
		}
		return _neutral;
	}

	/**
	 * 丢弃按颜色共享的实例（state / 模组边界调用，见 Paths.clearAtlasFramesCache）。
	 *
	 * 缓存是 static 的：不清的话上一首歌 / 上一个模组的轨道色组合会一直占着 GL program
	 * （最多 MAX_SHARED_COLORS 个）。已经挂载到 Note 上的实例由 Note 自己持有，
	 * 这里只是让后续查询重新建实例，渲染结果不变。
	 */
	public static function resetShared():Void
	{
		if (_colorShaders != null)
			_colorShaders.clear();
		_colorShaderCount = 0;
	}

	/** 取/建按颜色共享的着色器实例；缓存满时返回 null（调用方退回私有实例）。 */
	static function sharedForColor(h:Float, s:Float, b:Float):ColorSwapShader
	{
		if (_colorShaders == null)
			_colorShaders = new Map<String, ColorSwapShader>();

		var key:String = h + '|' + s + '|' + b;
		var instance:ColorSwapShader = _colorShaders.get(key);
		if (instance != null)
			return instance;

		if (_colorShaderCount >= MAX_SHARED_COLORS)
			return null;

		instance = new ColorSwapShader();
		instance.uTime.value = [h, s, b];
		instance.awesomeOutline.value = [false];
		_colorShaders.set(key, instance);
		_colorShaderCount++;
		return instance;
	}

	/**
	 * 原子地设置轨道色（hue/saturation/brightness），并把着色器解析到共享实例。
	 *
	 * `Note.applyLaneColor()` 每生成/复用一条 Note 都会调用它: 逐个 set 属性会把
	 * 共享实例写成私有实例，这里一次性算完再挂载，同色 Note 才能继续共用一个实例。
	 */
	public function setColor(h:Float, s:Float, b:Float):Void
	{
		@:bypassAccessor
		{
			hue = h;
			saturation = s;
			brightness = b;
		}

		if (isNeutral())
		{
			_shader = neutralShader();
			_shared = true;
		}
		else
		{
			var instance:ColorSwapShader = sharedForColor(h, s, b);
			if (instance != null)
			{
				_shader = instance;
				_shared = true;
			}
			else
			{
				_shader = new ColorSwapShader();
				_shader.uTime.value = [h, s, b];
				_shader.awesomeOutline.value = [false];
				_shared = false;
			}
		}

		if (onChange != null)
			onChange();
	}

	/** 懒创建: 只有真正需要 GPU 调色时才实例化 GLSL 程序。 */
	public var shader(get, never):ColorSwapShader;
	function get_shader():ColorSwapShader
	{
		if (_shader == null)
		{
			if (isNeutral())
			{
				_shader = neutralShader();
				_shared = true;
			}
			else
			{
				var instance:ColorSwapShader = sharedForColor(hue, saturation, brightness);
				if (instance != null)
				{
					_shader = instance;
					_shared = true;
				}
				else
				{
					_shader = new ColorSwapShader();
					_shader.uTime.value = [hue, saturation, brightness];
					_shader.awesomeOutline.value = [false];
					_shared = false;
				}
			}
		}
		return _shader;
	}

	public var hue(default, set):Float = 0;
	public var saturation(default, set):Float = 0;
	public var brightness(default, set):Float = 0;

	/** 值变化回调 (Note 用它在中性↔非中性之间挂/摘着色器)。 */
	public var onChange:Void->Void = null;

	function syncShader():Void
	{
		if (_shader == null)
		{
			// 还没挂载过: 首次 get_shader() 会自己决定共享还是私有。
		}
		else if (isNeutral())
		{
			// 回到中性: 换回中性共享实例，让后续批次重新合并。
			if (_shader != neutralShader())
			{
				_shader = neutralShader();
				_shared = true;
			}
		}
		else if (_shared)
		{
			// 离开共享实例: 写时复制到私有实例, 否则写 uniform 会污染同色 Note。
			_shared = false;
			_shader = new ColorSwapShader();
			_shader.awesomeOutline.value = [false];
			_shader.uTime.value = [hue, saturation, brightness];
		}
		else
		{
			_shader.uTime.value[0] = hue;
			_shader.uTime.value[1] = saturation;
			_shader.uTime.value[2] = brightness;
		}

		if (onChange != null)
			onChange();
	}

	private function set_hue(value:Float) {
		hue = value;
		syncShader();
		return hue;
	}

	private function set_saturation(value:Float) {
		saturation = value;
		syncShader();
		return saturation;
	}

	private function set_brightness(value:Float) {
		brightness = value;
		syncShader();
		return brightness;
	}

	/** 是否为恒等变换 (无需着色器参与渲染)。 */
	public inline function isNeutral():Bool
	{
		return hue == 0 && saturation == 0 && brightness == 0;
	}

	public function new()
	{
	}
}

class ColorSwapShader extends FlxShader {
	@:glFragmentSource('
		varying float openfl_Alphav;
		varying vec4 openfl_ColorMultiplierv;
		varying vec4 openfl_ColorOffsetv;
		varying vec2 openfl_TextureCoordv;

		uniform bool openfl_HasColorTransform;
		uniform vec2 openfl_TextureSize;
		uniform sampler2D bitmap;

		uniform bool hasTransform;
		uniform bool hasColorTransform;

		vec4 flixel_texture2D(sampler2D bitmap, vec2 coord)
		{
			vec4 color = texture2D(bitmap, coord);
			if (!hasTransform)
			{
				return color;
			}

			if (color.a == 0.0)
			{
				return vec4(0.0, 0.0, 0.0, 0.0);
			}

			if (!hasColorTransform)
			{
				return color * openfl_Alphav;
			}

			color = vec4(color.rgb / color.a, color.a);

			mat4 colorMultiplier = mat4(0);
			colorMultiplier[0][0] = openfl_ColorMultiplierv.x;
			colorMultiplier[1][1] = openfl_ColorMultiplierv.y;
			colorMultiplier[2][2] = openfl_ColorMultiplierv.z;
			colorMultiplier[3][3] = openfl_ColorMultiplierv.w;

			color = clamp(openfl_ColorOffsetv + (color * colorMultiplier), 0.0, 1.0);

			if (color.a > 0.0)
			{
				return vec4(color.rgb * color.a * openfl_Alphav, color.a * openfl_Alphav);
			}
			return vec4(0.0, 0.0, 0.0, 0.0);
		}

		uniform vec3 uTime;
		uniform bool awesomeOutline;

		const float offset = 1.0 / 128.0;
		vec3 normalizeColor(vec3 color)
		{
			return vec3(
				color[0] / 255.0,
				color[1] / 255.0,
				color[2] / 255.0
			);
		}

		vec3 rgb2hsv(vec3 c)
		{
			vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
			vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
			vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));

			float d = q.x - min(q.w, q.y);
			float e = 1.0e-10;
			return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
		}

		vec3 hsv2rgb(vec3 c)
		{
			vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
			vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
			return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
		}

		void main()
		{
			vec4 color = flixel_texture2D(bitmap, openfl_TextureCoordv);

			vec4 swagColor = vec4(rgb2hsv(vec3(color[0], color[1], color[2])), color[3]);

			// [0] is the hue???
			swagColor[0] = swagColor[0] + uTime[0];
			swagColor[1] = swagColor[1] + uTime[1];
			swagColor[2] = swagColor[2] * (1.0 + uTime[2]);
			
			if(swagColor[1] < 0.0)
			{
				swagColor[1] = 0.0;
			}
			else if(swagColor[1] > 1.0)
			{
				swagColor[1] = 1.0;
			}

			color = vec4(hsv2rgb(vec3(swagColor[0], swagColor[1], swagColor[2])), swagColor[3]);

			if (awesomeOutline)
			{
				 // Outline bullshit?
				vec2 size = vec2(3, 3);

				if (color.a <= 0.5) {
					float w = size.x / openfl_TextureSize.x;
					float h = size.y / openfl_TextureSize.y;
					
					if (flixel_texture2D(bitmap, vec2(openfl_TextureCoordv.x + w, openfl_TextureCoordv.y)).a != 0.
					|| flixel_texture2D(bitmap, vec2(openfl_TextureCoordv.x - w, openfl_TextureCoordv.y)).a != 0.
					|| flixel_texture2D(bitmap, vec2(openfl_TextureCoordv.x, openfl_TextureCoordv.y + h)).a != 0.
					|| flixel_texture2D(bitmap, vec2(openfl_TextureCoordv.x, openfl_TextureCoordv.y - h)).a != 0.)
						color = vec4(1.0, 1.0, 1.0, 1.0);
				}
			}
			gl_FragColor = color;

			/* 
			if (color.a > 0.5)
				gl_FragColor = color;
			else
			{
				float a = flixel_texture2D(bitmap, vec2(openfl_TextureCoordv + offset, openfl_TextureCoordv.y)).a +
						  flixel_texture2D(bitmap, vec2(openfl_TextureCoordv, openfl_TextureCoordv.y - offset)).a +
						  flixel_texture2D(bitmap, vec2(openfl_TextureCoordv - offset, openfl_TextureCoordv.y)).a +
						  flixel_texture2D(bitmap, vec2(openfl_TextureCoordv, openfl_TextureCoordv.y + offset)).a;
				if (color.a < 1.0 && a > 0.0)
					gl_FragColor = vec4(0.0, 0.0, 0.0, 0.8);
				else
					gl_FragColor = color;
			} */
		}')
	@:glVertexSource('
		attribute float openfl_Alpha;
		attribute vec4 openfl_ColorMultiplier;
		attribute vec4 openfl_ColorOffset;
		attribute vec4 openfl_Position;
		attribute vec2 openfl_TextureCoord;

		varying float openfl_Alphav;
		varying vec4 openfl_ColorMultiplierv;
		varying vec4 openfl_ColorOffsetv;
		varying vec2 openfl_TextureCoordv;

		uniform mat4 openfl_Matrix;
		uniform bool openfl_HasColorTransform;
		uniform vec2 openfl_TextureSize;

		attribute float alpha;
		attribute vec4 colorMultiplier;
		attribute vec4 colorOffset;
		uniform bool hasColorTransform;
		
		void main(void)
		{
			openfl_Alphav = openfl_Alpha;
			openfl_TextureCoordv = openfl_TextureCoord;

			if (openfl_HasColorTransform) {
				openfl_ColorMultiplierv = openfl_ColorMultiplier;
				openfl_ColorOffsetv = openfl_ColorOffset / 255.0;
			}

			gl_Position = openfl_Matrix * openfl_Position;

			openfl_Alphav = openfl_Alpha * alpha;
			if (hasColorTransform)
			{
				openfl_ColorOffsetv = colorOffset / 255.0;
				openfl_ColorMultiplierv = colorMultiplier;
			}
		}')

	public function new()
	{
		super();
	}
}
