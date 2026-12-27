package backend;

#if ((lime_opengl || lime_opengles) && !macro)
import lime.graphics.render.RenderThreadPreference;
#end

/**
 * 渲染线程（游戏侧部分）。
 *
 * lime 在创建窗口之前就要知道是否启用渲染线程，所以它读取的是
 * <applicationStorageDirectory>/renderThread.txt（默认关）。这里负责：
 *   - 把设置界面里的 ClientPrefs.data.renderThread 镜像写进那个文件；
 *   - 启动时把上一次的崩溃标记（渲染线程没撑到“证明自己”）反映回设置；
 *   - 本局如果要把窗口交给 Vulkan，就在第一帧之前取消 OpenGL 渲染线程，
 *     Vulkan 用自己的提交线程，共用同一个开关。
 *
 * 真正把 OpenGL/Vulkan 放到线程里的代码在 lime 分叉里：
 * src/lime/graphics/render/GLRenderThread.hx 与 vulkan/native/src/device.cpp。
 */
class RenderThread
{
	/** 是否启用多线程渲染（读取 lime 的启动文件，含本局的自动禁用）。 */
	public static var enabled(get, never):Bool;

	/** 线程模式名称 */
	public static var threadMode(get, never):String;

	/** 上一次启动是否因渲染线程崩在就绪前而被自动关闭（只在本局为 true）。 */
	public static var recovered(get, never):Bool;

	/** 本平台是否提供这个开关：桌面三平台 + Android；iOS/HTML5 等不显示。 */
	public static inline function supported():Bool
	{
		#if ((desktop && !html5) || android)
		return true;
		#else
		return false;
		#end
	}

	static function get_enabled():Bool
	{
		#if ((lime_opengl || lime_opengles) && !macro)
		return RenderThreadPreference.value == RenderThreadPreference.ON;
		#else
		return false;
		#end
	}

	static function get_threadMode():String
	{
		#if ((lime_opengl || lime_opengles) && !macro)
		if (RenderThreadPreference.recoveredFromCrash) return "Single-Thread (recovered)";
		return enabled ? "Render Thread" : "Single-Thread";
		#else
		return "Single-Thread";
		#end
	}

	static function get_recovered():Bool
	{
		#if ((lime_opengl || lime_opengles) && !macro)
		return RenderThreadPreference.recoveredFromCrash;
		#else
		return false;
		#end
	}

	/**
	 * 本局实际在跑的线程：'vk'（Vulkan 提交线程）、'gl'（OpenGL 命令回放线程）或 ''（单线程）。
	 * 供设置页的渲染线程展示用，以免把“下次启动的选项”和“本局真的在跑什么”混在一起。
	 */
	public static function sessionMode():String
	{
		#if (seiun_vulkan && !macro)
		if (RendererChoice.active && RenderThreadPreference.enabled) return 'vk';
		#end
		#if ((lime_opengl || lime_opengles) && !macro)
		if (lime.graphics.render.GLRenderThread.active) return 'gl';
		#end
		return '';
	}

	/** 设置项切换时把选择镜像写进 lime 的启动文件（下次启动生效）。 */
	public static function applyPreference(value:Bool):Void
	{
		#if ((lime_opengl || lime_opengles) && !macro)
		RenderThreadPreference.value = value ? RenderThreadPreference.ON : RenderThreadPreference.OFF;
		#end
	}

	/**
	 * 启动时调用一次（ClientPrefs 已加载、第一帧之前）。
	 * @return 上一次启动是否因渲染线程崩溃而被自动关闭（Main 据此弹提示）。
	 */
	public static function startup():Bool
	{
		#if ((lime_opengl || lime_opengles) && !macro)
		var recovered:Bool = RenderThreadPreference.recoveredFromCrash;

		if (recovered)
		{
			// lime 已经把文件写回 off 并删掉标记；把设置也改回关，避免下次又开。
			if (ClientPrefs.data.renderThread != false)
			{
				ClientPrefs.data.renderThread = false;
				ClientPrefs.saveSettings();
			}
		}
		else
		{
			// 以设置为准同步启动文件（存档被手动改过、首次运行等情况）。
			var want:Bool = ClientPrefs.data.renderThread == true;
			var isOn:Bool = RenderThreadPreference.value == RenderThreadPreference.ON;
			if (want != isOn) applyPreference(want);
		}

		RenderThreadPreference.log("startup: recovered=" + recovered + " savedPref=" + ClientPrefs.data.renderThread
			+ " file=" + RenderThreadPreference.value + " enabled=" + RenderThreadPreference.enabled
			+ " reason=" + RenderThreadPreference.disabledReason);

		var goingVulkan:Bool = false;
		#if (seiun_vulkan && !macro)
		goingVulkan = backend.RendererChoice.shouldStart();
		#end

		if (goingVulkan)
		{
			// 本局要把窗口交给 Vulkan：OpenGL 渲染线程绝不能先接管 GL 上下文，
			// 否则 Vulkan 的 releaseGL 看到的就不是游戏线程上的上下文了。
			try lime.graphics.render.GLRenderThread.cancel() catch (e:Dynamic) {}
			RenderThreadPreference.log("this launch hands the window to Vulkan: GL recorder removed");
		}
		else if (RenderThreadPreference.enabled)
		{
			// 确认本局留在 OpenGL：让渲染线程在下一帧边界接管上下文。
			try lime.graphics.render.GLRenderThread.arm() catch (e:Dynamic) {}
		}

		return recovered;
		#else
		return false;
		#end
	}

	/** @return 是否有线程在跑（由 lime 在实际接管窗口时决定，这里只报告开关状态） */
	public static function start():Bool
	{
		return false; // 线程由 lime 在第一帧启动/安装，这里保留旧 API 兼容
	}

	/** 保留旧 API：当前线程直接执行绘制函数。 */
	public static function submitRender(drawFn:Void->Void):Void { drawFn(); }

	/** 保留旧 API：不支持异步提交函数对象。 */
	public static function submitRenderAsync(drawFn:Void->Void):Bool { return false; }

	public static function stop():Void {}

	public static function flushTraces():Void {}

	public static function getStats():String
	{
		return "RenderThread: " + (enabled ? "on (next launch)" : "off") + (supported() ? "" : " (unsupported platform)");
	}

	public static function isHealthy():Bool
	{
		return false;
	}
}
