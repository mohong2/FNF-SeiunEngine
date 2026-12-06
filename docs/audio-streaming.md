# 流式音频（Ogg Vorbis / MP3）

这份文档记录「音频不再整段解码常驻」这件事：为什么要做、data path 长什么样、和全解码版本在听感上是否一致、引擎侧怎么用，以及踩过的坑。

所有数据都在 Windows / x64 / release 实测，素材是仓库自带的 `assets/preload/music/freakyMenu.ogg`（112.95 s，2,040,005 B）和 `assets/songs/bopeebo`。

## 1. 结论

| | 全解码（原路径） | 流式（现在） |
|---|---|---|
| 常驻 PCM | 19,924,992 B（19.0 MiB，freakyMenu） | 0 B |
| 解码缓冲 | — | 32 × 4096 帧 × 4 B ≈ 512 KiB |
| 加载耗时 | 234 ms（解码整首） | 0–6 ms（只读头部） |
| 播放中 seek | 直接改 AL 缓冲偏移 | 解码器 seek + 重填队列 |
| 输出 PCM | 与 libvorbis `ov_read` 一致 | **逐字节相同**（见 §5） |
| feeder 唤醒（12 s 歌） | 2088 次（每 5 ms 一次） | **108 次**（队列水位驱动，见 §6） |

引擎内实测（同一份 bopeebo 谱面、同一台机器、进入歌曲后 6 秒取工作集平均值）：

- 全解码：**364.5 MB**
- 流式：**281.3 MB**

差 **83 MB**。这次会话里流过的 4 条 PCM 合计约 90 MB（`freakyMenu` 19.9 MB + `bopeebo/Inst` 13.5 MB + `bopeebo/Voices` 13.5 MB + 暂停音乐 `tea-time` 42.7 MB，按字节换算），采样时其中一部分已经被释放，所以实测差值是 83 MB；`generateSong` 内的加载耗时也从 249 ms 降到 4 ms。

## 2. 为什么不是 SDL_AudioStream

Lime 的播放链是 **OpenAL**：`AudioBuffer` → `AudioSource` → `NativeAudioSource` → OpenAL source/buffer。SDL3 的 `SDL_AudioStream` 是「格式转换 + 队列」层，不是 Ogg/MP3 解码器；把 SDL3 整套音频搬进来会换掉混音、pan、gain、pitch、监听器和 Haxe/OpenFL 的既有语义，也会让「和完全加载听感一致」变成一件要靠重采样猜的事。

所以实现是：**feeder 线程解码 → OpenAL 环形队列**。解码仍用 Lime 自带的 libvorbis（和全解码同一条 `ov_read` 路径），MP3 用 vendored dr_mp3，输出的 PCM 与全解码版本完全一致，混音路径一个字都没改。

## 3. 结构

```
Paths.inst()/voices()/music()
  └─ AudioBuffer.fromStreamFile(path)          只读头部：channels / sampleRate / 总帧数
       └─ Sound.fromAudioBuffer()              普通 Sound，data == null
            └─ Sound.play() → new AudioSource(buffer)
                 └─ NativeAudioSource.init()   streamHandle >= 0，不再创建静态 AL buffer
                      └─ lime_stream_source_create_file(path)
                           └─ StreamSource（C++，feeder 线程）
                                ├─ StreamDecoder（libvorbis / dr_mp3）每块 4096 帧
                                └─ 32 个 AL buffer 的环形队列（≈2.97 s @44.1 kHz）
```

- **每块 4096 帧（44.1 kHz 下 93 ms），环里 32 块（≈2.97 s，约 512 KiB）**；预填 2 块后 `alSourcePlay`。
- **feeder 由队列水位驱动，不再定时轮询**：每次补完算出「还要多久才会被混音吃掉一块」（满环时约一个块的时长，接近空时 1 ms），睡到那个时刻；暂停、停止、播完时直接挂在条件变量上，**零唤醒**。一次唤醒最多解码 4 块，一次性用 `alSourceQueueBuffers` 批量入队，只查一次 `AL_BUFFERS_PROCESSED` 与一次 `AL_SOURCE_STATE`。
- **时间**：`queueInfo` 记录每个已入队块的起始帧，`currentTime = queueInfo.front().startFrame + AL_SAMPLE_OFFSET`（偏移是相对**队首**的，见 §7和§8）。seek 期间先返回目标值（`seekInFlight`），feeder 应用后切回真实时间，所以拖动进度条不会出现「时间往回跳」。上报值再经过一次单调钳制：只有 seek 或循环回绕（跨度大于一块）才允许后退。
- **循环**：不用 `AL_LOOPING`（队列源上它无效），由 feeder 在 EOF 时把解码器 seek 回 0 继续填，语义等于 `Sound.play(loops)`，播完最后一轮才置 FINISHED。
- **完成**：队列排空 + EOF → `state = FINISHED`；EOF 之后 feeder 直接睡到队列排完（不再是 1 ms 空转），Haxe 侧 25 ms 轮询一次派发 `AudioSource.onComplete`（`SoundChannel` 的 `SOUND_COMPLETE` 由此照常触发）。
- **控制**：play / pause / stop / seek / loops / gain / pitch / position 全部转发到原生源，静音、淡入淡出、`FlxSound.volume`、`pitch`（变速）行为与静态路径一致。

## 4. 和全解码是否一致

不一致是这次最不能接受的结果，所以做了逐字节对比：

1. 全解码：`AudioBuffer.fromFile` 后把 `data` 存成 `full.raw`（19,924,992 B）。
2. 流式：让 feeder 把每个交给 OpenAL 的块（块头记录起始帧）dump 出来，播放中途 seek 到 60 s。
3. 用 39 个块（0 s → 64 s，含 seek 之后）逐块和 `full.raw` 对比：

```
blocks: 39  mismatched: 0  maxdiff: 0
```

包括 seek 之后的块。也就是说：同一段音频，流式路径交给 OpenAL 的 PCM 与全解码完全相同，听感差异只可能来自「播放时序」，不可能来自采样值。

## 5. 引擎侧策略

- `Paths.music()` / `inst()` / `voices()` / `playervoices()` / `opponentvoices()` 默认 `streaming = true`；只有 **ogg / mp3** 走流式，wav / m4a 仍然全解码。
- **图表编辑器例外**：波形要读 `AudioBuffer.data`，所以 `ChartingState` / `NewChartingState` 显式传 `streaming = false`，并且波形代码补了 `data != null` 判断——编辑器自己的那份是全解码，游戏内那份是流式，二者用不同的缓存键共存。
- 缓存键加 `stream:` 前缀，避免「编辑器加载过的全解码副本」被游戏内误用（反之亦然）。
- MP3 不再必须先转 WAV：`Paths.inst` 对 mp3 直接建流，`DrMp3Tools.decodeFileToWav` 只作为探测失败时的兜底。
- 音效（`Paths.sound`）保持全解码：它们短、频繁触发，流式只会增加线程和队列开销。
- **设置开关**：设置 → Audio 新增 `Streaming Audio`（默认开），存进 `ClientPrefs.streamingAudio`，由 `Paths.wantsStreaming()` 统一把关。关掉后下一次加载歌曲 / 菜单音乐就退回全解码；`onChangeStreamingAudio` 会把已经缓存的歌曲 / 菜单音乐副本丢掉，否则切换后仍会复用旧模式下的缓存。图表编辑器的 `streaming = false` 不受影响——这个开关只能把「流式」降成「全解码」，不能反过来让需要 PCM 的代码拿到流。
- **编译宏**：`Project.xml` 定义 `seiun_streaming`（默认存在）。用 `-DSEIUN_NO_STREAMING` 编出纯全解码版本：`Paths.wantsStreaming()` 编译期直接返回 false，设置页那一行也由 `OptionLoader` 的 `define` 门控隐藏。

## 6. 性能（2026-12 重做）

旧实现的成本不在解码，而在「为了把环填满花了多少白工」：feeder 每 5 ms 醒一次，每次唤醒做三次 `alGetSourcei`（每次都要拿 OpenAL 的 context 锁），而 `GetTimeMs()` 每帧查询时还要过 `queueMutex` 与设备锁，主线程和 feeder 线程互相排队。EOF 之后更糟：环里还压着约 3 秒数据，feeder 却按 1 ms 的节奏空转，直到队列排空。

现在的做法：

| | 旧（5 ms 轮询） | 新（水位驱动） |
|---|---|---|
| feeder 唤醒（12 s 歌） | 2088 次 | **108 次** |
| 整套模拟测试的唤醒数 | 5140 | **394** |
| OpenAL 调用（同一套测试） | 15021 | **5728** |
| 进程 CPU（同一 30 s 脚本） | ~359 ms | **~156 ms** |

数据来自 `tests/stream-sim`（见 §9）：真的 feeder 线程、真的 dr_mp3 解码，配一个按实时消费的模拟 OpenAL 设备，两次运行只差被替换的 `StreamSource.cpp`。

- **水位驱动**：补完一次后按 `queuedMs - (环-1) × blockMs` 算出下个 deadline（满环 ≈ 93 ms），暂停 / 停止 / 播完时睡在条件变量上（0 唤醒）；EOF 之后直接睡到队列排空。
- **批量入队 + 去掉逐块查询**：队列账本（`queueInfo` / `queuedFrames`）由 feeder 独占，一次唤醒只查一次 `AL_BUFFERS_PROCESSED`、一次 `AL_SOURCE_STATE`，解码好的若干块用一次 `alSourceQueueBuffers` 交出去。
- **时间查询不加锁**：队首帧号用 seqlock 发布，`GetTimeMs()` 是「读快照 + 一次 `AL_SAMPLE_OFFSET`」，不再抢 `queueMutex`，主线程永远不会等解码线程（反过来也一样）。
- **feeder 线程降优先级**（Windows `THREAD_PRIORITY_BELOW_NORMAL`、Linux/Android `nice(10)`、Apple `QOS_CLASS_UTILITY`）：解码永远让位给游戏与混音线程，靠 2.9 s 的环兜住。
- **更小块、更平滑的突发**：8192 帧/块改为 4096 帧/块（93 ms），单次解码突发减半；一次唤醒最多 4 块，填满环分摊到若干次短唤醒。
- **seek 预缓冲 3 块 → 2 块**：拖动 / 重同步的静音缺口变短。
- **断流可观测**：设 `SEIUN_STREAM_TRACE=1` 时，每条流被释放会打一行 `[stream] … wakes=… underruns=…`，现场报告「有没有真的断过」不用加 profiler。

### 6.1 引擎侧：`FlxSound` 不再重建通道

这一条比 C++ 那边更要紧。`source/flixel/system/FlxSound.hx` 原来的 `time` / `pause()` / `resume()` 都是「`cleanup()` + `startSound()`」：销毁 `SoundChannel` 再 `Sound.play()` 建一个新的。全解码音频那只是重挂一个 AL source，代价可接受；但流式音频的 `SoundChannel.stop()` 会 `AudioSource.dispose()` —— 关解码器、删 32 个 AL buffer、join feeder 线程，`Sound.play()` 再把文件重新打开、重建整条流水线。

于是每一次「漂移 > 20 ms」的 `resyncVocals()`（Inst + 至多 3 条人声）就是 4 次完整的流重建，全部发生在主线程：帧时间爆掉，音频也跟着一顿一顿。`PlayState` 里 `prebufferSongAudio()` / `pauseAudioSource()` / `seekAudioToZero()` 这三个补丁正是绕开它才写的。

改法：

- `set_time()` 直接 `_channel.position = time`（→ `AudioSource.time` → 原生 seek）；只有后面没有 lime source（非 native 平台）才回退到重建。
- `pause()` 调 `AudioSource.pause()`，通道保留；`resume()` 调 `AudioSource.play()`，只有暂停期间改过位置时才先 seek。暂停的流在 feeder 侧就是挂在条件变量上，零唤醒、零 CPU。
- `playing` 变成 `_channel != null && !_paused`：暂停的通道还活着，但不算在播。

效果：`resyncVocals()` 从「4 次 destroy + 4 次 create」变成「几次 CFFI 调用 + 4 次原生 seek」，不再有主线程上的解码器开关与线程 join。

## 7. 踩过的坑（重要）

**feeder 线程不是 hxcpp 线程。** 最初版本用 `lime::fread / lime::fseek` 解码，结果播放 5 块后整个进程卡死 5 秒然后 0xC0000005。原因是 Lime 的文件封装在每次读写外层套了 `System::GCEnterBlocking ()` / `GCExitBlocking ()`，那是给 hxcpp 线程用的；在自建 std::thread 上调用会破坏 GC 的线程状态。

修法：解码器改用纯 CRT stdio（`StreamOpenFile` 在 Windows 上用 `_wfopen`，保留 UTF-8 路径能力），整条 feeder 线程不再碰任何 hxcpp 运行时。内存流仍然用 `alloc_root` 保住 `Bytes`。

**dispose 与时间查询的竞态。** Haxe 侧每 25 ms 轮询一次时间，可能在 `dispose()` 摧毁原生源的同一刻进来。注册表因此改成 `shared_ptr`：查询拿到自己的引用，对象不会在调用中途被释放；`Destroy()` 置 `destroyed` 标记，之后的查询立即返回 0。

**`AL_SAMPLE_OFFSET` 是相对「队列起点」的，不是相对「正在播放的缓冲」。** OpenAL Soft 的 `GetSourceOffset ()` 把当前缓冲之前的每个已入队缓冲长度都加进 `readPos`（`project/lib/openal/OpenAL32/alSource.c` 里那行 `if(!readFin) readPos += BufferList->max_samples;`）。最初的实现拿 `AL_BUFFERS_PROCESSED` 当索引取「正在播放的那块」的起始帧，再叠加这个偏移，等于把「已经放完、但 feeder 还没出队」的块算了两遍：Mixer 每放完一块（8192 帧 ≈ 186 ms），`music.time` 就往前跳一整块，feeder 出队（≤5 ms 后）再掉回去。

游戏里这就是「打击判定忽前忽后」：`PlayState.update` 每帧把 `Conductor.songPosition = FlxG.sound.music.time`，位置跳 186 ms 时音符判定窗口整体错位，直接 miss；而 `PlayState.stepHit` 的 20 ms 漂移检查会被误触发，每步都调一次 `resyncVocals()`，把 Inst 与几条人声流全部 seek 一遍——听感上就是音频卡顿。音频本身没有断流（feeder 从未让队列跑空），卡顿来自这些多余的 seek。

修法是把基准换成**队列里最老的一块** `queueInfo.front().startFrame`（它和 `AL_SAMPLE_OFFSET` 的零点严格对齐），并把上报值做成单调：只有 seek（`FlushQueue` 清空并重置下限）或循环回绕（跨度大于一块）才允许后退，混音周期量化造成的几毫秒回退则被钳住。实测同一份 bopeebo、24 s、8594 次查询：修前 63 次 +205.8 ms / −185.8 ms 的来回跳，修后 0 次，残差 p99 = 17 ms（就是混音周期本身的量化），与全解码路径同一个时间源。

**快照和 `AL_SAMPLE_OFFSET` 必须来自同一个队列。** 去掉 `queueMutex` 之后队首帧号会被 feeder 线程并发更新：如果「读队首」和「读偏移」之间正好有一块被出队，两者说的就是不同的队列头，加起来会少一整块。现在用一个 seqlock（`queueSeq` 奇偶）包住每次队列变更，读侧发现序号变了就重读，最多试 4 次；来不及就退回上一次上报值，绝不退回「最后播完的帧」（那可能落后整个环）。

**EOF 之后不要按 1 ms 轮询。** 解码器提前约 3 秒就 EOF（环是满的），旧逻辑看到「队列在变少」就把 sleep 压到 1 ms，于是每首歌结尾都有约三千次空转唤醒。现在 `eof` 分支直接睡到 `queuedMs`（上限 1 s），一次播放的尾部只剩两三次唤醒。

**主线程不能被 feeder 挡住。** 旧 `GetTimeMs()` 拿着 `queueMutex` 去调 `alGetSourcei`，而 feeder 在 `alSourceQueueBuffers` 期间也持有同一把锁（那是一次会拿设备锁的调用）——两个线程互相排队。现在队列账本只归 feeder 所有，主线程只读原子快照，谁都不会等谁。

## 8. 限制

- 每条流一个解码线程 + 32 个 AL buffer；一首歌有 Inst、Voices（可能还有 Player/Opponent）时就是 2–4 条，仍然远小于整首 PCM。
- 只支持 Ogg Vorbis 与 MP3；其他容器/编码回退到全解码（`AudioBuffer.fromStreamFile` 返回 null）。
- 编辑器波形、以及任何需要 `buffer.data` 的地方必须显式要求全解码。
- 本机只验证了 Windows/x64。**Android 只做了静态检查**（本机没装 NDK，没有编 Android，也没有真机跑）：`project/Build.xml` 的 `LIME_OPENAL` 段在 Android 上同样开启（`LIME_OPENALSOFT` 的条件是 `windows || linux || mac || android`），两个新编译单元会进 `liblime.so`；`_wfopen` / `MultiByteToWideChar` 全在 `#ifdef _WIN32` 内，Android 只走 `::fopen`；`std::thread` / `<atomic>` / `<mutex>` 是 NDK libc++ 的标准部分；feeder 的降优先级走 `setpriority(PRIO_PROCESS, 0, 10)`（Linux 上是按线程生效）。引擎在 Android 上先 `Sys.setCwd()` 到解包根目录再加载，`assets/...` 与 `mods/...` 都是真实文件，`fopen` 能打开。资源只在 APK 内（未解包）时探测会失败并自动回退全解码，不会崩。**仍需真机验证**：APK-only 资源、feeder 线程在省电 / 大小核调度下的唤醒、以及含中文或空格的路径。要做 APK 内流式，得在 `StreamOpenFile` 里补 `AAssetManager` 分支。

## 9. 关键文件

Lime（`.haxelib/lime/git`）：

- `project/include/media/StreamDecoder.h`、`project/src/media/StreamDecoder.cpp` — 拉式解码器（vorbis / dr_mp3）
- `project/src/media/StreamSource.cpp` — feeder 线程、水位驱动的环形队列、seqlock 时间快照、CFFI 入口
- `project/lib/drmp3/dr_mp3.h` — vendored dr_mp3
- `tests/stream-sim/` — 模拟 OpenAL 设备的回归测试（真 feeder + 真 dr_mp3），以及新旧实现的对比数据
- `src/lime/media/AudioBuffer.hx` — `fromStreamFile` / `fromStreamBytes` / `duration`
- `src/lime/_internal/backend/native/NativeAudioSource.hx` — 原生源代理
- `src/lime/_internal/backend/native/NativeCFFI.hx` — CFFI 声明
- `project/Build.xml` — 编译单元与 include

OpenFL（`.haxelib/openfl/git`）：

- `src/openfl/media/Sound.hx` — `length` 改读 `AudioBuffer.duration`

引擎：

- `source/Paths.hx` — 流式策略、缓存键、`wantsStreaming()` 开关
- `source/ClientPrefs.hx` — `streamingAudio` 设置
- `source/flixel/system/FlxSound.hx` — `time` / `pause()` / `resume()` 改为复用活着的通道（见 §6.1）
- `assets/preload/data/options/audio.json` — Audio 页的开关行
- `source/options/OptionLoader.hx` — `define` 门控（`SEIUN_NO_STREAMING` 时隐藏）
- `source/options/OptionsState.hx` — 切换时丢弃缓存的歌曲 / 菜单音乐
- `Project.xml` — `seiun_streaming` 定义
- `source/editors/ChartingState.hx`、`source/editors/NewChartingState.hx` — 编辑器强制全解码

## 10. 构建开关速查

| 构建 / 设置 | 结果 |
|---|---|
| 默认构建 | `seiun_streaming` 存在；菜单音乐、Inst、Voices 流式；设置页显示 `Audio > Streaming Audio`（默认开） |
| `lime build windows -64 -release -DSEIUN_NO_STREAMING` | `Paths.wantsStreaming()` 编译期恒为 `false`；设置行隐藏；全部走全解码 |
| 运行时把 `Streaming Audio` 关掉 | 不重编；下一次加载歌曲 / 菜单音乐时退回全解码，切换瞬间清掉已缓存的音乐副本 |
| 图表编辑器 | 始终全解码（不读设置） |
| WAV / M4A / 探测失败的 Ogg/MP3 | 始终全解码（运行时自动回退） |
| `SEIUN_STREAM_TRACE=1` | 每条流释放时打一行 `[stream]` 统计（唤醒数 / 解码块数 / 断流次数） |
