# SeiunEngine Changelog

> A comprehensive record of every improvement, fix, and breakthrough from June 19, 2026 to January 2, 2027.

---

### June 19, 2026

- Fixed the issue where notes disappeared during the first section of the Senpai song.
- Fixed a crash on some Android devices when entering the Replay History or Game Over screens.
- Completely rewrote the Replay system.
- Updated Lua library to a newer version.
- Redesigned the Pause menu with a subtle 3D effect.
- Added a Trace console for debugging.
- Introduced settings backup and restore functionality.

---

### July 18, 2026 — Major Milestone Update

#### Scripting & Mod System

- HScript is now mature enough for building full-fledged mods, supporting custom icons and assets.
- Lua compatibility has been further improved (API still early-stage); both Lua and HScript can now modify (sub)states (not fully tested, may affect some mods).
- Added two FPS display options, configurable per mod.
- Health bar no longer uses mapping; now built natively with 073 Bar.hx, completely fixing display glitches.
- Lua and HScript both allow modifying (sub)state (early stage).

#### Editor & Charting

- Chart editor now supports importing/exporting Codename Engine (CNE) format, with save actions consolidated into a single Prompt window.
- Fixed missing close button (X) on Prompt windows for mobile devices.
- Fixed notes appearing on the opponent's side in the new chart editor.
- Fixed "Save and Playtest" in the old chart editor forcibly writing to disk (now it only playtests, no auto-save).
- Unified unsaved warning logic across both chart editors — now prompts before exit, reload, playtest, or preview; no more sneaky auto-saves.
- Added a "Chart Autosave" setting (off by default). When enabled, it creates timed backups.
- Fixed chart conversion issues specific to 0.6.3 format (separate fix on July 20).

#### Performance & Rendering

- Optimized frame rate and memory usage for charts with tens of thousands of notes (using atlas frame caching and faster loading).
- Further improved loading speed for massive note counts (cached frame scan results, single texture load per note).
- Fixed a self-referencing ring hazard in Note constructor (prevNote no longer points to itself).
- Minor rendering optimizations across the board.
- Removed multi-threading update due to persistent bugs.
- Fixed unusually long sustain notes when speed transitions from extremely slow to extremely fast.

#### UI & Interaction

- Rewrote the Settings menu (simplified to a single class), now allows mods to customize menus and animations via JSON + HScript + Lua.
- Overhauled mod loading: FreePlay now shows mods as tabs instead of dumping all songs; added a dedicated mod-switching substate (independent from FreePlay).
- Optimized combo sprite generation to reduce memory usage, preventing lag on messy charts.
- Kept the old Pause menu (OldPauseSubState) as an option.
- Backported PsychCamera and other classes from 0.7.3/1.0.4.
- Fixed mustHitSection blocking player character animations.
- Fixed practice mode accuracy display (display-only issue, no cheating).
- Fixed Replay not recording virtual controls on mobile, resulting in empty replays.
- Fixed menu not opening when only one mod is present.

#### Compatibility & Misc

- Added empty implementations of mobile virtual keys to MusicBeat(sub)State on PC builds, making PC support touchscreen-friendly.
- Fixed various Android-specific compatibility issues.

---

### July 19, 2026

- Fixed rotated="true" not correctly applying frame rotation in Sparrow XML animations.
- Added a global mod list option.
- Android: allowed users to choose custom file storage locations, adapting to Android's data directory restrictions on newer versions.
- Fixed character flipping not working correctly.
- Improved song loading speed.
- Code cleanup (removed HIM-related leftovers, restored CO compatibility, etc.).

---

### July 20, 2026

- Fixed chart conversion issues specific to 0.6.3 format (separate fix).

---

### July 21, 2026

- Removed the "Aggressive Android Optimization" setting.
- Fixed stage images being loaded in every scene unnecessarily.
- Fixed a crash when timeBar.cameras became null in compatibility mode.

---

### July 31, 2026 — Bulk Fixes & Enhancements

#### Scripting & Judgment

- Fixed Botplay not triggering Lua/HScript events for Hurt/ignoreNote hits.
- Fixed mod Main.hx leaking into other mods when no mod was explicitly selected.
- Fixed crash when pack.json lacked the restart field.
- Fixed songs starting before the countdown finished.
- Fixed note judgment ms being off during countdown (now consistent with normal play).
- Added "Ignore looping error scripts" setting (on by default) with a "Script error limit" (default 50). Scripts that repeatedly error will be silently disabled to prevent spam.
- HScript now follows the same error limit logic instead of showing a popup on first error.

#### Editor & Charting

- Fixed MasterEditorMenu loading vanilla resources instead of the selected mod's when first entering an editor.
- Unified unsaved warning logic across all editors (no more auto-saves).
- Added "Chart Autosave" toggle (off by default).

#### Performance & UI

- Even faster loading for massive note counts (cached frame scans, single texture load).
- KeyboardDisplay fully soft-coded: customizable key size, spacing, font, colors, transparency, etc., plus a fullyCustom mode with press/release/update hooks.
- Modernized Results and ScoreHistory screens with elastic (backOut) entrance animations, hover effects, and dynamic text layout — fixed overlapping and clipping issues.
- Pause menu now has higher transparency (black overlay, acrylic layer, glass cards are more see-through), with adjustable constants (BG_ALPHA, OVERLAY_ALPHA, etc.).
- Replay system further optimized.

---

### August 18, 2026

- Further note performance improvements: extra loading and rendering acceleration for extreme charts (hundreds of thousands of notes).
- Fixed a crash during chart conversion for the Vs Slice mod: resolves data parsing errors that caused program termination.
- Fixed various reported issues: mod compatibility, occasional crashes, and UI display glitches.
- Underlying upgrade to SDL3: migrated the render backend from SDL2 to SDL3, enhancing cross-platform graphics performance and input response, laying groundwork for future features.
- Fixed Windows icon error: resolved an issue where the Lime build process incorrectly injected the icon, causing display issues for the Windows executable.
- Added credits: supplementary contributor information has been added to the relevant in-game screens.

---

### August 19, 2026

- Fixed Replay playback failure. The specific causes are as follows:
  1. ScoreHistorySubstate.playReplay() invoked Song.loadFromJson() directly without switching to the mod directory of the song (unlike Freeplay), causing Paths.modsJson() to fail locating the mod chart and falling back to assets/data/.
  2. Replay judgment accuracy has been enhanced.
- Completely removed GPUTextureManager and the "GPU texture pooling" setting, fixing the issue where large images or full-screen areas would display as black blocks when the option was enabled.
- Added support for the new Adobe Animate (spritemap1) character format.
- Fixed FlxAnimate character animation playback issues.
- Fixed Lua playAnim interface failing to trigger character animations correctly in certain scenarios.
- Fixed StageData compatibility issues that caused mod stage loading failures or display errors.
- Fixed camera zoom logic to ensure scaling behavior matches expectations.
- Fixed healthBar.scale reading errors, resolving incorrect health bar scaling in certain mods.

---

### August 20, 2026 — SeiunEngine 0.7.3 Full Compatibility Patch

#### New 0.7.3 Compatibility Layer

- Added backend.Mods compatibility class (source/backend/Mods.hx), providing 0.7.3 mod HScript-dependent Mods APIs: currentModDirectory, getGlobalMods, pushGlobalMods, getModDirectories, mergeAllTextsNamed, directoriesWithFile, getPack, parseList, updateModList, loadTopMod. All delegated to Seiun's existing Paths and CoolUtil to avoid duplicate maintenance.
- Fixed Lua script onCreate being unable to register callbacks from other scripts (source/script/lua/FunkinLua.hx): the current Lua script is now temporarily added to PlayState.instance.luaArray before call('onCreate'), and removed after onCreate completes. This fixes the root cause of Pause.lua's parseJson returning nil during onCreate, and also fixes jsonReader.hx's createGlobalCallback failing to register with the current script.

#### Pause Menu / CustomSubstate

- CustomSubstate Lua global changed to safe value (source/script/lua/FunkinLua.hx): customSubstate on the Lua side no longer stores CustomSubstate instances directly; it now stores the substate name as a string (e.g., "NEW_pause_menu"). HScript side retains the actual CustomSubstate instance. Eliminates "Convert: Haxe value ... not supported" errors.

#### Version / Variable Compatibility

- version global now follows compatibility mode (source/script/lua/FunkinLua.hx, source/script/hscript/HScript.hx): version now equals CompatEngine.current() — 0.6.3 / 0.7.3 / 1.0.4 modes return the corresponding version string.
- opponentVocals renamed (source/states/PlayState.hx, source/editors/ChartingState.hx): all vocalsOpponent references renamed to opponentVocals to match 0.7.3.
- Added 0.7.3 properties: PlayState.inst as an instrumental alias pointing to FlxG.sound.music; PlayState.stageUI supporting the stageUI field from stage json; PlayState.iconsAnimations defaults to true for scripts like iconShake to read; StageData.StageFile now has an optional stageUI field.
- noteSkinPostfix / splashSkinPostfix (source/script/lua/FunkinLua.hx) no longer hardcoded to empty strings; now read from Note.getNoteSkinPostfix() and NoteSplash.getSplashSkinPostfix().

#### Missing Callback Completions

- Achievements system fully compatible (source/Achievements.hx): retained legacy Seiun achievement APIs (achievementsStuff, achievementsMap, henchmenDeath, loadAchievements, unlockAchievement, isAchievementUnlocked, getAchievementIndex, AchievementObject, AttachedAchievement); ported 0.7.3 achievement system (Achievement typedef, achievements, variables, achievementsUnlocked, getScore, setScore, addScore, unlock, isUnlocked, startPopup, createAchievement, reloadList, loadAchievementJson); added Lua callbacks (getAchievementScore, setAchievementScore, addAchievementScore, unlockAchievement, isAchievementUnlocked, achievementExists).
- Discord compatibility aliases (source/Discord.hx): added clientID and _defaultID static variables; source/script/lua/FunkinLua.hx added Lua callbacks (changeDiscordPresence, changeDiscordClientID).

#### Call Order Fixes

- PlayState onCreatePost order aligned with 0.7.3 (source/states/PlayState.hx): Lua onCreatePost called once before super.create(); HScript onCreatePost called once from within super.create(); removed the duplicate callOnScripts('onCreatePost') to prevent HScript from executing twice.

#### Sentinel Value Compatibility

- Function_Stop constants changed to 0.7.3 string sentinels (source/script/lua/FunkinLua.hx, source/psychlua/LuaUtils.hx, source/editors/EditorLua.hx): Function_Stop, Function_Continue, Function_StopLua, Function_StopHScript, Function_StopAll all changed to "##PSYCHLUA_*" strings, consistent with 0.7.3 / 1.0.4.

#### Controller / Input Compatibility

- keyboardJustPressed keyboard + gamepad fallback (source/script/lua/FunkinLua.hx): ENTER, SPACE, Z fall back to Controls.ACCEPT when keyboard not pressed; ESCAPE, BACKSPACE fall back to Controls.BACK; W, UP, S, DOWN, A, LEFT, D, RIGHT fall back to UI_*_P. keyboardPressed and keyboardReleased also have corresponding hold/release fallbacks.
- keyJustPressed / keyPressed / keyReleased default fallback (source/script/lua/FunkinLua.hx): unmatched names now fall through to controls.justPressed / pressed / justReleased, matching 0.7.3 ExtraFunctions behavior.

#### Version Display Adjustments

- Main menu PE version display (source/states/MainMenuState.hx): displays "Psych Engine v0.6.3+0.7.3+1.0.4 (Active: current compatibility version)"; all version text right-aligned against the screen edge to prevent overflow.
- In-game bottom-left PE version display (source/states/PlayState.hx): PE version in bottom-left corner changed to CompatEngine.current(), following the currently active compatibility mode.

---

### August 21, 2026

- Fixed several remaining issues with Replay (replay difficulty lock, replay data integrity, etc.).
- Removed the OSU tail judgment setting option (gameplay options, ClientPrefs and related replay/judgment code cleaned up).

---

### August 22, 2026 — Unified UI Architecture + Settings Popups

#### Shared UI Foundation (new source/backend/UIScreen.hx)

- Added UIScreen helper class unifying glass/acrylic UI across modern screens:
  - createScreenCamera(): creates a dedicated static screen-space camera, so substate UI is no longer shifted by PlayState/Freeplay camera scroll, zoom and follow; mouse hit testing stays accurate.
  - applyBlur() / clearBlur(): applies/removes a real OpenFL Gaussian-style blur on the underlying game/menu camera, gated by ClientPrefs.data.shaders.
  - makeGlassCard(): unified semi-transparent rounded glass card (subtle 1px white border, customizable fill).
- All hand-rolled cameras previously created by Results / ScoreHistory / Pause / settings popup now migrated to UIScreen.createScreenCamera().

#### Pause Menu (source/substates/PauseSubState.hx)

- Dedicated static screen-space camera + background Gaussian blur (radius 8) for a softer paused backdrop.
- Fixed mouse hit offset under the slideGroup perspective effect: hit testing now accounts for scale/origin transforms (previously only x/y offsets were compensated, so scaled button hitboxes were misaligned).
- Tuned 3D parallax parameters (offset 16/10 → 12/8, scale factor 0.008 → 0.005).
- Backdrop camera filters are restored on resume and destroy to avoid leftover blur.

#### Settings Menu (source/options/OptionsState.hx, new source/options/OptionPopupSubState.hx)

- New modal OptionPopupSubState:
  - String options: Enter/click opens a dropdown list; arrows or mouse hover move the highlight; Enter/click confirms; ESC/Back cancels.
  - Numeric options: Enter/click opens a slider; arrows or mouse drag change a temporary value; Enter confirms; ESC/Back cancels.
  - The popup is a real FlxSubState, so the parent settings view is paused while it is open — mouse and keyboard no longer fight; first-frame input skip prevents the triggering Enter/click from immediately confirming or cancelling.
  - Glass card panel with springy entrance animations; clicking outside the panel cancels.
- Category preview mode (updateCategoryPreview) temporarily disabled, interface kept for later re-enable.
- Mouse hover/wheel logic now only applies when no keyboard input is used (keyboardUsed check), fixing conflicts under mixed input.

#### Results Screen (source/substates/PlayStateResultsSubstate.hx)

- New top "Hero Card": score, accuracy, grade and max combo shown in large type with staggered lift-in animations.
- While results are open the underlying PlayState update is frozen (persistentUpdate = false) and a blur (radius 10) is applied, stopping the game camera from panning/zooming behind the UI; fully restored on close.
- Hit bar chart now supports Marvelous ratings: when enabled, Marvelous is its own gold-colored bucket at the front; Sick/Good/Bad/Shit/Miss bars lay out dynamically (row height/spacing auto-compresses when more than 5 rows).
- Mouse hit testing now uses getScreenBounds (honors scale/origin) so hover/click hotzones stay accurate.
- Panels switched to UIScreen.makeGlassCard; the grade icon moved to the hero card, vertically centered on the right.

#### Score History Screen (source/substates/ScoreHistorySubstate.hx)

- List rows redesigned: row height 40 → 58, each row now has subtitle text, a judgment icon and a hover row background; hovering selects the row.
- Double-click a row to play its replay (second click on the same row within 400ms); the detail card shakes if no replay data exists.
- Deletion now requires two RESET presses (second press within 2.5s actually deletes; ESC/timeout cancels), with a new deleteConfirm localization string.
- The whole screen uses a dedicated static camera + backdrop blur (radius 9); backdrop alpha auto-drops to 0.68 when shaders are enabled.
- Fixed list/selection state refresh after deleting an entry.

#### Trace System (source/mohong/TraceConsole.hx, source/mohong/TraceManager.hx)

- Console output is now off by default: on Windows the Trace Console is an explicit opt-in (no more silent console flooding when launched from a terminal); other desktop sys targets keep the historic stdout logging.
- Added console availability detection (setConsoleAvailable / isConsoleAvailable; Windows probes via Windows.hasConsole) to skip formatting when no output target is attached.
- Added console burst rate limiting (consoleRateLimit default 200 lines per consoleRateWindow 0.1s); excess lines stay in the ring buffer but are not flushed; output is not duplicated when a TraceConsole listener is live.
- Main.hx / TitleState.hx: Windows desktop applies the Trace Console preference after prefs are loaded (TraceManager.syncWithPrefs).

#### Charting & Notes (source/Note.hx, source/states/PlayState.hx)

- 0.6.3 custom note compatibility: EventNote / PreloadedChartNote gained noteSplashTexture / noteSplashHue / noteSplashSat / noteSplashBrt so Lua can set per-note splash skins and colors; only explicit Lua writes override (null = unset), otherwise the noteType setter's lane-color splash is kept — normal notes are no longer overridden to all-zero colors. Written after the noteType setter so the setter cannot stomp custom splashes.
- Fixed isGFSide detection: on old-format charts (isNewVer = false) isGF for GF-section notes was computed wrong (gfSec && rawData < noteAmmo broke after playOpponent reversal); now uses isGFSide = gfSec && (gottaHitNote == mustHit).
- Fixed health icon layering under the 0.7.3/1.0.4 compatibility Bar (a FlxSpriteGroup): custom icons could be covered by the bar background after character swaps. Added forceHealthIconsAboveBar(), re-inserting the icons right after healthBar on build and on boyfriendName/dadName changes.

#### HScript & Misc

- Config.hx: import whitelist simplified (dropped the #if !DOCUMENTATION and MODCHARTING_FEATURES conditional wrappers), allowed import packages listed uniformly.
- Localization: ScoreHistorySubstate gained deleteConfirm, and instructions updated to "UP/DOWN/HOVER: Select | ENTER/DOUBLE CLICK: Play | RESET x2: Delete | ESC: Back".

---

### August 23, 2026

- Fixed Android Pad-Custom key dragging getting stuck to a finger / unable to drop: rewrote the global single-button drag state into per-touch tracking (`Map<touch ID, FlxButton>`), so multiple buttons can be dragged simultaneously with multiple fingers, and a drag only ends when the touch that started it is released.
- Fixed buttons being draggable off screen: drag and saved-position loading are now clamped to the visible screen bounds.
- Fixed drag state not being cleared when switching control modes, Reset, or exiting; added stale-touch cleanup and safer handling of old/incomplete saved button arrays.
- Cleaned up leftover virtual pad / hitbox references when switching controls.

#### Note & Sustain Fixes (2026-08-23 follow-up)

- Fixed a gap between the TAP and the sustain head in upscroll: removed the non-vanilla upscroll-only offset (`+55` / `daPixelZoom*9.5`) so upscroll now matches 0.6.3 — vanilla applies no extra offset to upscroll sustains (positioned purely by `distance`) and is verified clean on both PC and Android. Applied to both gameplay (`PlayState`) and editor preview (`EditorPlayState`).
- Android sub-pixel seam guard for downscroll sustains: each non-pixel hold segment gets ~2px extra length at construction so adjacent segments (incl. the TAP↔sustain start) always overlap, avoiding hairline seams from fractional `scale.y` + non-AA on GLES. Frame-independent, no per-frame cost (conservative guard — keep only if still needed on Android).
- Fixed Hurt Note sustains disappearing as they pass through the receptors even when not pressed: the clip condition no longer treats `ignoreNote` (Hurt) notes as already-hit and clipping them early; a mustPress sustain is only clipped after it is actually hit (`wasGoodHit`), matching 0.6.3.
- Fixed a "phantom/virtual press" (a key showing as pressed with no touch): added an anti-stuck reset in the release poll — if a lane is genuinely not held (lost release from multi-binding/touch) but its strum is still `'pressed'`, it is forced back to `'static'`; it only fires when the lane truly is not held, so real holds are unaffected. ⚠ Not yet verified on device; awaiting an Android test.

---

### August 25, 2026 — Extreme 10k+ Note Performance + Android Touch Fixes

#### Extreme Performance for Massive Charts

An H-Slice-style optimization system for charts with tens of thousands of notes, targeting frame drops under extreme density (all off by default; enable per-option in Graphics Settings):

- New "Performance Mode" master switch with sub-options: batch-skip off-screen notes / fast note sorting / max concurrent notes / GC disable during gameplay; enabling the switch turns on batched hit resolution, merged popups & splashes, spawn throttling and other aggressive optimizations.
- Off-screen culling + visible-object horizon + object pooling: off-screen notes cost zero updates and zero draws; memory and CPU scale only with concurrently alive notes.
- Hot paths downgraded in complexity: compact alive lists, O(1) group appends, cached indices/trig, shader-free batching of neutral-color notes sharing one texture (thousands of notes merge into a single draw call).
- Botplay resolves due notes through the data layer in batches while presentation merges per frame, avoiding death spirals at extreme NPS.
- Change Mania event timeline caching: chart loading no longer scales quadratically with event count.
- Compatibility: Lua/HScript callback semantics remain vanilla when scripts are present; turning switches off restores stock behavior.

#### Android Touch Fixes (Hitbox piano keys stuck pressed / presses not registering)

Root cause: after switching Lime's backend to SDL3, when a system gesture steals an active touch (navigation-bar edge swipes, predictive back, palm rejection, notification shade, etc.) Android sends ACTION_CANCEL, which SDL3 maps to the new SDL_EVENT_FINGER_CANCELED event. Lime's SDL3 backend only handled FINGER DOWN/UP/MOTION and silently dropped the cancel. SDL had already removed the finger internally, but the upper layers (lime → openfl → flixel) kept the touch pressed forever — keys stopped releasing; afterwards, re-pressing on the same recycled pointer id produced no fresh just-pressed edge — presses stopped registering. Both symptoms share this root. (SDL2 was unaffected because upstream never handled ACTION_CANCEL at all.) Hitbox fingers rest along the bottom gesture zone and multi-finger drumming triggers palm rejection, so cancels occur frequently on modern Android.

Three-layer fix (defense in depth):

- Android Java template (SDLSurface.java): translates ACTION_CANCEL into ACTION_UP before it reaches SDL, so every canceled finger follows the normal release path — restoring SDL2-era behavior. Takes effect with the next APK build; no native library rebuild required.
- Lime SDL3 backend (SDLApplication.cpp): added the missing SDL_EVENT_FINGER_CANCELED case and dispatches it as TOUCH_END, fixing the lost-cancel at the source. Stacks in once the Lime native library is rebuilt.
- Engine button layer (android.flixel.FlxButton): fast-tap recovery — when a press+release both land within one frame window, flixel's FlxInput only keeps a justReleased edge with no justPressed frame, so the original logic dropped the entire tap ("sometimes can't press"). The button now synthesizes a full down/up callback pair so rapid drumming never loses hits. Enabled on touch platforms only, de-duplicated across multi-camera passes, and never interferes while another finger holds the lane. FlxHitbox and FlxVirtualPad share this button class and inherit the fix.

Bundled regression harness (temp/touch-fix-test/TouchFixTest.hx): replicates the FlxInput state machine, touch manager, lime event mapping and button logic layer by layer; 15 assertions cover stuck-key reproduction, reused-id missing edge, same-frame fast-tap loss/recovery, multi-camera deduplication and zero regression on normal press/hold/release — all passing. Full android-target Haxe compilation verified.

(You know what? I hate updating announcements first, so let's leave it to AI)

---

### August 27, 2026 — Rendering/Frame-rate Optimization Wrap-up

- Fixed SDL3 frame scheduling overspeed and jitter with wall-clock scheduling and high-resolution timing.
- Added uniform upload cache, override slot cache, optional drawQuads bounds fast path, and vertex-color batching.
- Android: strips invalid GLES uniform initializers; full GC before gameplay reduces first-hit stutter.
- FlxText re-rasterizes at the target scale to fix blurry text when the window is scaled up.
  
---

### August 27, 2026 — Crash Reporting & Diagnostics

- New SystemDiag report builder: every crash dump / copy / save now includes OS/CPU/memory/display info, Lime render context (type, version, attributes), GPU details (vendor, renderer, GL version, GLSL, driver, extension list), runtime state (draw calls, FPS, graphic cache, current state & song) and the last 400 game-log lines. Engine name is consistently "SeiunEngine".
- New GlErrorWatchdog: polls glGetError on render frames; renderer faults (GL_OUT_OF_MEMORY, GL_CONTEXT_LOST_WEBGL, ...) are logged and included in crash reports, de-duplicated to avoid log flooding.
- New NativeCrash hooks: Windows SEH captures exception code, faulting instruction pointer, access-target memory pointer, registers and faulting module; Linux/macOS catch SIGSEGV/SIGABRT/... with si_addr pointer and backtrace. Native hard crashes are no longer silent — the logs are attached verbatim to the next report.
- New heartbeat file (crash/heartbeat.txt): current state/fps/memory/GL error every ~5s (written only on real change), so even a process killed by the driver layer still leaves a location clue.
- Stack collection improved: non-FilePos entries are kept and the current call stack is used as fallback.

---

### August 28, 2026 — Build Fixes

- Re-enabled the hxcpp cache in CI for macOS arm64 after the toolchain fix, so Mac builds are faster again.
- Fixed perfMode regressions: with performance mode OFF, behavior is now exactly stock (no sneaky shader skipping / off-screen culling changes).

---

### August 30, 2026 (0.2.1hotfix)

#### The Big One (fix bugs)

- New **Turbo Mode** (off by default): the ultimate extreme-chart switch — forces botplay and turns high-density sections into precomputed aggregation + ghost-note collapsing + data-level bulk settlement instead of materializing tens of thousands of sprites. Also added string interning and Note field reordering (grouped by type to kill alignment holes), saving hundreds of MB on million-note charts.
- Graphics cache overhaul: AsyncGfxLoader / GfxLru / GfxPolicy now decode/repack on the main thread in small per-frame batches (no more stuttery loading screen), with stable canonical keys + alias registration so eviction can't kill textures still in use.
- Camera changes reverted: camGame back to FlxCamera, camFollow back to FlxPoint — PsychCamera's exponential smoothing and freezeCamera are gone, back to stock 0.6.3 camera behavior.
- Online: server.zip (15KB → 33MB) and online.zip refreshed; PlayState gained spectate mode, per-player skin replacement + nameplates, start gate, and host-only pause messaging.
- ⚠ Heads up: the current online code is NOT compiled into the game at all (ONLINE_ALLOWED is still commented out) — it's honestly a mess, so don't get your hopes up or ask when it ships. The code is just sitting there for now.

---

### November 29, 2026 — Extra mod folders & Freeplay load speed

- New **extra mod folders**: the Mods menu's `MOD FOLDERS` button adds any number of external roots (another install's directory, or its `mods/` folder). Every root's mods are merged into one list, so Mod Select, Freeplay's TAB filter, Story, scripts and options behave exactly as if the mods lived in the local `mods/`. The folder list is stored in its own `mod_roots` FlxSave, separate from ClientPrefs and the main save, and is shared by every SeiunEngine copy on the machine. See the "Extra mod folders" section of `Modding.md`.
- A folder name that exists in two roots is now **two independent mods** (internal keys `Foo` / `Foo [2]`, displayed with their source root): enable state, `modsList.txt`, scripts and asset lookups no longer collide; previously only the first copy was usable.
- The mod-folder manager is fully mouse/touch driven (rows and every button are tappable). Android gets a built-in directory browser and requires storage access; without it the screen shows `GRANT ACCESS` and refuses to add folders.
- Fixed Freeplay's selected-row highlight/scale not following the cursor (only the first row stayed bright) and the missing `>` cursor next to the selected song.
- **Freeplay entry**: only the rows inside the on-screen window are created (rows are recycled while scrolling and on filter switches), parsed week JSONs are cached by file size + mtime, and read-only score lookups no longer serialise and flush the whole save file. Measured with 61 mod folders / 220 songs: Freeplay create ~1.2 s → ~0.11 s; 606 selection steps ~4.7 s → ~1.0 s. With one extra root (113 folders / 293 songs) create stays around 0.13 s.
- PlayState key-check now uses pre-allocated buffers with reentrancy guards — no more per-frame array allocations on Android.
- Fixed PsychUIDropDownMenu positioning under wheel / re-parenting, plus a pile of small editor, pause-menu and LoadingState fixes.
- New settings: Turbo Mode, Note RGB Shader.
- **Render on Song Start now begins with the countdown**: enabling it starts recording as soon as the song is entered instead of after the countdown, and all of the setup cost (ffmpeg lookup, process spawn, ring allocation) moved to a background thread. It used to run synchronously on the main thread — a single `where ffmpeg` costs ~90 ms on Windows — which froze the first frame of the song. The countdown is included in the video; the muxed soundtrack is delayed with `-itsoffset` so the song still starts exactly on its frame.

#### GitHub Update Check Rework (fix too)

- New GitHubAPI.hx wrapping the GitHub REST API (releases / tags / commits / issues / PRs) with version comparison.
- Update check now queries GitHub Releases instead of pulling gitVersion.txt; new "accept prereleases" option; main menu shows "update available"; OutdatedState rewritten.
- Version bumped to 0.2.1hotfix; CHECK_FOR_UPDATES now compiles on desktop/mobile (previously only with online).

#### Android Permission Prompt Localization (android)

- "All files access" and "overlay" permission prompts no longer hardcode Chinese/English — they wait for language load and use the engine's own localized dialogs.
- Dialog gained cancelable support; the settings backup prompt now uses the new dialog API ("Backup Now / Later" with localized strings).
- New Android.json language files (SC / TC / EN); SeiunOverlay.java slimmed down.

#### Evening Fixes (a few more bugs)

- New "Clear Image Cache" button (in Graphics settings): press ENTER to release every uncached image (incl. the LRU pool), with a popup reporting how many graphics / MB were freed.
- Fixed copyKey crash on null: missing keybinds now return an empty array with a warning log instead of crashing.
- LuaJIT panic hook: unprotected Lua errors (no pcall boundary) no longer kill the process silently — a crash log is written first (Lua error + backtrace). On Windows, CRT abort / pure-virtual calls also go through the native crash recorder, and the SEH path now uses dbghelp stack walking (drop a PDB next to the exe to resolve function names & lines).

(That's today's work... changelog written by AI as usual.)

---

### September 12, 2026 (0.2.2 online pre-release: the beginning)

#### Crash diagnostics (the focus of this round)

- **Fixed the root cause of "crash logs tell us nothing".** Every `crash/native_crash_*.txt` after September 5 showed frames like `<sprintf>+0x20413`, which looked like random memory corruption. Three things had gone wrong at once:
  1. `HXCPP_DEBUG_LINK` in `Project.xml` had been **commented out** since the day it was added, so the linker never received `/DEBUG` and the exe carried no CodeView (RSDS) record.
  2. Without RSDS, dbghelp cannot pair the exe with a PDB by GUID and degrades to reading the PE export table — the exe exports only 179 symbols, one of which happens to be `sprintf`, so every address within 132 KB after it was labelled `<sprintf>+0x...`.
  3. `obj/ApplicationMain.pdb` was stuck at August 30 while the exe is relinked on every change, so the symbols no longer described the code.
- **Official builds now emit a `.map` symbol table** (`HXCPP_MAP_FILE=ApplicationMain.map`). This is the key trade-off: `HXCPP_DEBUG_LINK` makes MSVC write debug directory data into the image, growing the Windows exe from 29.6 MB to 47.1 MB — unacceptable for a release. The `.map` is a separate text file produced by the linker, **costs the exe exactly zero bytes**, and still carries every function's exact address, which is enough to turn a report's `Fault offset` back into a real function name. Measured exe: 29,649,408 bytes, identical to before; `.map`: 44 MB (4.7 MB zipped).
- **Crash reports now carry a build fingerprint**: `Build:` (exe/pdb size, mtime, plus an FNV-1a hash of the first and last 64 KB of the exe), `Main module:`, `Main module stamp: TimeDateStamp=...`, whether `Matching PDB:` exists, and most importantly `Symbols: SymType=...`. With `SymType` the report states for itself whether its symbols can be trusted — when it says `SymType=0 (SymNone)` the inline frame names are meaningless and only the `Fault offset` is usable, against the matching `.map`. This lands on both the SEH and SIGABRT paths and is written in the first disk phase, so it survives even if dbghelp later faults.
- **Two new triage tools**: `tools/mapresolve.py` (resolves offsets to function names from a `.map`, can scan a whole crash directory) and `tools/symbolize-crash.ps1` (one-shot wrapper: finds the `.map`, prints each report's build fingerprint first, then resolves in bulk).

#### CI: release builds now publish debug symbols

- All three desktop builds (Windows / Linux / macOS) produce a **separate `*-symbols` artifact** (90-day retention) containing the `.map` plus a usage note.
- Release packaging routes symbol artifacts into `crash-symbols/*.zip` on the GitHub Release, so they are **never mixed into the game archive players download** — the game zip still contains game files only.
- PDBs are deliberately **not** collected: with `HXCPP_DEBUG_LINK` off the linker never regenerates one, and the stale `.pdb` left in `obj/` would only mislead anyone who tried to resolve against it.

#### Three confirmed crash sources fixed

- **Null window handle causing a native null-pointer dereference** (`NativeWindow.close()` nulls `handle` but leaves `context` set, so the render loop keeps calling `ContextFlip()` on NULL). This matches the August 28–30 crashes exactly: the reports show `param[1]` values of `0x8` / `0x10` / `0x30` — struct member offsets, the signature of `this == nullptr` — and on August 30 it crashed five times in a row (19:35 / 19:36 / 19:37 / 19:47 / 20:00) with near-identical registers, i.e. a deterministic path rather than random corruption.
- **`SDL_GetBasePath()` freed with `SDL_free`**: in SDL3 that return value is a process-static cache owned by SDL and released only by `SDL_Quit`. The migration added a `(void*)` cast but kept the free, giving a use-after-free on the next call and a guaranteed double free at exit.
- **Out-of-bounds `members[idx]` on the strum group**: hxcpp's release builds return `null` for an out-of-bounds read instead of trapping, and the following dereference is an instant AV. This class had already crashed here twice and been hand-patched; nine more sites were still unguarded. The accompanying modulo-by-zero on an empty group (`strumIdx %= members.length`) is fixed too.

#### Notes

- The "update/render separation" theory was checked and **does not hold**: `RenderThread` is a stub (multi-threaded rendering was removed long ago) and `drawWrapper` is nulled in both `Main.hx` and `ClientPrefs.hx`, so rendering has always been single-threaded. The real update/draw rescheduling lives in lime's native frame loop, not in flixel.
- Also fixed: a camera could be destroyed from inside its own effect completion callback and then have `flashSprite` dereferenced unguarded.
- The full investigation (evidence, code locations, and the reasoning behind each trade-off) is kept in an internal document and is not shipped with the engine repository.
- ⚠ **The lime and flixel patches must be upstreamed to `mohong2/lime` and `mohong2/flixel`**, otherwise CI re-clones the dependencies and ships those two defects again.

(2026-09-12, changelog written by AI as usual.)

---

### September 26 – October 7, 2026 (0.2.2 Pre-Online.2)

> This entry records the final state of the whole Pre-Online.2 development cycle; intermediate states that later commits superseded or reverted are not listed separately. The player-facing announcement is `release-notes/0.2.2preonline2.md`.

#### Online: SQLite server, in-game hosting and LAN discovery

- **Server storage moved to SQLite**: WAL mode, a single connection plus one database mutex, an append-only schema versioned by `user_version` (13 tables); the legacy JSON files are imported once on first start and renamed to `*.imported-<timestamp>` (never deleted); tokens are stored only as HMAC-SHA256 hashes, compared in constant time, with expiry and revocation; `/dev/urandom` first (an HMAC DRBG where the device does not exist); structured JSON Lines logs rotated per day; a read-only `GET /api/health` plus `--log-dir` / `--log-level`; a standalone `SeiunServer.exe` with zero runtime dependencies can be built, and the neko target is unchanged. The external HTTP surface — signatures, error strings, ordering, pagination, id formats — is kept verbatim.
- **The admin console web page is compiled into the server** (a `server/web/` directory on disk still wins when present); announcement lengths are counted by characters (500 chars + a 2048-byte cap), already-corrupted values are repaired on load, and the same class of limit was swept across 12 user-visible endpoints; persisted announcements ride along with `GET /api/front`, the client renders them in a fixed area, and CJK wrapping counts characters.
- **In-game hosting (LAN HOST)**: the embedded server binds 2567 / 2568 inside the game process, ports increment upward when taken, the room code carries the host's LAN IP, guests join without an account, the local web console is login-free and read-only (`--console-local-readonly` is the standalone-server switch), and Android hosts on a best-effort basis; stopping releases the ports and hosting can be repeated in one session.
- **LAN discovery**: the server list gains "Search for Servers on This Network" — it listens for UDP 2569 broadcasts for 4 seconds and lists the servers it heard; ticking entries and pressing Add Selected Servers writes them into your list (existing entries cannot be ticked; the batch can be discarded). The per-NIC "Use This PC (LAN)" rows are gone (multi-NIC machines listed every IPv4 — including WSL / Hyper-V virtual adapters — and clicking one rewrote the currently selected server). Address probing reports three outcomes: reachable / timed out / protocol mismatch. Android allows plaintext `ws://` / `http://`; Windows hosting prints the firewall allow command.
- **Room pause policy** (host only / any player by default / legacy behaviour) is arbitrated solely by the server: pauses echo with the initiator's identity, resuming only works for the holder, and holder leaving / disconnecting / song end auto-broadcasts a resume. Both players get their own rating popup (the remote one anchors to that player's own character side, clamped to 5%–95% of screen width, same-side players spread apart horizontally).
- **Start gate**: after the host presses play everyone enters the chart and sees "Press ACCEPT to start" (ACCEPT / gamepad A / clicking the hint all count as ready); touch players get an A virtual button, and the countdown starts only when the host's start arrives.
- **The online menu navigation is unified** (OnlineNav / NavRepeat, one scheme for keyboard and touch); online gameplay logic moved from PlayState into a dedicated PlayOnline module; all runtime optimizations are switched off in memory for the current song online and restored from a snapshot on exit; sectioned charts are explicitly refused online; online chart analysis takes the key count from each note's own mania snapshot.
- **Fixed the native crash when quickly switching online screens (most frequent on Android)**: the embedded server's HTTP layer used to spawn one thread per connection, and while hosting in-process (LAN HOST) the client fires an announcement / player-count request on every screen switch — holding the back button made short-lived threads live and die at storm rate, racing hxcpp's generational-GC per-thread referrer chunk lifecycle (`mOldReferrers`), after which a GC write barrier dereferenced the corrupted chunk pointer (all three on-device crash stacks point at `StackContext::pushReferrer`). Fixed on both fronts: (1) the embedded HTTP layer now runs a fixed pool of 4 connection workers draining one blocking queue (`HttpServer`), and the client's online one-off tasks were funneled into a fixed 8-thread pool (`online.backend.Thread.run`) instead of one thread per request, so thread count no longer follows player input; (2) `HXCPP_GC_GENERATIONAL` is turned off (Project.xml) — generational mode was never hxcpp's upstream default, and with it off the GC write barriers compile to no-ops, removing the exact crashing code path (the cost: minor collections become full-heap marks, so GC pauses grow on huge charts; the standalone server binary has never run generational and survived a 100k-request stress of the same storage layer, which supports the choice).

#### Charts: cache, streaming and memory

- **Huge-chart cache `chart_cache/`**: the output of a streamed chart's note loop (complete DTOs) is written column-compressed (`.skel` / `.notes`); a hit replays the list and skips the skeleton scan, the per-section parse, the fold and the sort. Invalidation is "every section file's size + modification time + the caller's configuration string"; one 1.78 GB list became a few MB, with at most a 1 MB block held in memory. Measured: 45 GB amphotercity (2,064,278,444 taps → 4,291,710 representatives) caches to `.skel` 14,215,997 B + `.notes` 12,855,326 B. Settings: Huge Chart Cache / Compress the Chart Cache / Clear the Chart Cache (trilingual).
- **Song select skips preview parsing** for streaming-sized charts (the preview only needs the song name and `needsVoices`).
- **Sectioned-chart detection relaxed**: any starting index (0 / 1 / 5 / 100 all work), gaps are recorded instead of fatal, fewer than two numbered files is a single file; the `<song>.json` gate and the `.parts.json` manifest are unchanged; all 11 regression cases (7 synthetic + 4 real) behave as intended. A song split across several `<song>-<n>.json` files plays as one complete song.
- **Charts without an `events` field can stream too**: a byte-level feature test, so slide20 (2,105,875,665 B / 153,955,328 notes) no longer falls back to a whole-file DOM parse — the reason Freeplay used to freeze on it.
- **Note data moved to a column store**: one column per numeric field, chart-constant fields hoisted to a plain scalar (no column allocated) until the first divergence — the per-note footprint drops from about 358 B to a few tens of bytes; columns grow by doubling and can be filled while parsing, so hxcpp's block pool is no longer stretched to the chart's full size; script writes through `unspawnNotes` keep working on top of the column store.
- **Counters are Int64 now**: chart and hit counts beyond two billion no longer overflow.
- **Allocation-free note material reuse checks**: pooled note reloads used to build a material-key string per note just to compare it; the check is now field-by-field, so the reload path produces no string garbage at all.
- **Popup / splash / materialisation / drain budgets are charged by time**: these budgets were 60 fps design rates reset per *rendered* frame, so the per-second rate scaled with the fps cap (6x the design rate under a 360 fps cap); they now accumulate as elapsed x 60, are spent in whole units and are capped per frame — behaviour at 60 fps and below is bit-identical, and higher frame rates pay the same per-second rate as designed.
- **Allocation-free rating popups**: the image keys (rating / digits / COMBO) are built once and cached instead of concatenating strings for every sprite of every hit; combo digits go into a reused buffer; fades no longer depend on FlxTween's global manager — they are pooled records advanced by PlayState every frame (freezing on pause exactly like the movement does; online, each player's popup is ticked by its own instance), allocation-free in steady state.
- **Graphics purge reworked**: `purgeUnusedGraphics()` no longer re-scans every cache once per purged key — dead candidates are collected in one pass and removed in batches, ending the periodic multi-second main-thread freezes on long sessions; the Sparrow atlas frame caches registered by a purged graphic are evicted with it, so no "zombie atlas" is left behind (mods that spawn sprites dynamically used to render nothing and fall into a Lua error loop).

#### Graphics and rendering

- **Haxe 4.3.7 toolchain migration**: the compiler and API level 430 moved wholesale, hxcpp comes from this engine's maintained `haxe-4.3` branch, and CI / release builds are aligned; the engine code is adapted to 4.3.7's API changes.
- **Atlas repack hardening**: every pixel write goes through a bounds-checked `blit()` (invalid input is skipped and counted with a warning); the packed canvas is verified against the requested size (a clamped allocation abandons the repack and keeps the original); a source whose CPU copy was released never enters `copyPixels` (the whole repack aborts — never a transparent atlas); cross-thread results are published by the main thread; async workers are quieted before a forced GC — closing the class of "the heap got corrupted, and seconds later the GC thread crashed".
- **Async image loading removed**: `AsyncGfxLoader` and its setting are gone; bitmap decoding happens on the main thread in small per-frame batches (the GC-crash investigation's conclusion: the cross-thread bitmap publication path is a heap-corruption source, and the async win is not worth the risk).
- **Separate update / draw with idle-frame draw reuse**: a draw tick that ran no logic step re-presents the recorded draw commands instead of rebuilding the frame; code writing to `camera.canvas.graphics` directly should call `FlxGame.invalidateDrawCache()`.
- **Window modes unified**: the new `backend.WindowMode` handles windowed / fullscreen (a real SDL display-mode switch) / borderless (decorations off + fill + topmost) through one path shared by the boot flow and the options page.
- **PsychUIDropDownMenu reworked**: historical positioning problems (wheel / re-parenting) are folded into the new implementation; Dialog / NativeMem / TraceManager adjusted alongside.
- **O(1) input detection for replay recording**: a monotonic inputTick counter replaces 186 key probes per frame (measured 1547 ns → 0.9 ns per frame).
- **Side HUD: fixed field width + throttle under perfMode**: under Botplay / Turbo the counters change every frame, so the value-change skip never fires, and with a proportional font each autoSize re-layout allocated a brand-new bitmap + GPU texture into the bitmap cache; the side counters now use a fixed field width (single line, one bitmap reused forever), and with perfMode on (and Stock HUD Text Rewrite not forced) their readout is throttled to 20 Hz — exact per-value-change refresh stays when perfMode is off or `Stock HUD Text Rewrite` is on.

#### Video: playback and recording

- **Playback**: hxvlc 2.3.1 (libVLC 3.0.23) is in and the in-tree shadow copy is gone; `startVideo` accepts 1.0.4's full parameter set (canSkip / forMidSong / shouldLoop / playOnLoad); the hxcodec-style FlxVideo / FlxVideoSprite / VideoSprite wrappers and VideoPreloader are kept, so mods keep calling them the old way.
- **Recording (desktop)**: press F9 in a song (or enable Render on Song Start) to pipe the game frames plus the Inst / Voices mix into ffmpeg, writing to `render_video/`; encoders x264 / NVENC / AMF / QSV / x265 / VP9 / VP8 with CRF/CQP / VBR / CBR rate control; **1 frame = 1/fps of song time** (frame numbers derive from the Conductor clock, so pause / seek / speed changes align automatically and dropped frames never change the duration); rendering pins the frame rate with a fixed timestep; the ring buffer waits for the encoder instead of dropping frames; a preview render runs the whole pipeline without writing a file; a RenderIndicator badge shows the state; every render writes a `.log` next to the output. A new "Render" settings page (9 items, trilingual).

#### Scripting: 1.0.4 compatibility, HScript 1.3.0 and diagnostics

- **Full 1.0.4 Lua API alignment**: all 62 signatures Psych 1.0.4 relaxed are relaxed here too (`doTween*` / `noteTween*` `ease`, `mouseClicked/Pressed/Released` `button`, `getMouseX/Y`, `makeLuaText`, `startVideo`'s four new arguments, `precacheImage` `allowGPU`, `setProperty`-family `allowInstances`, `getPropertyFromGroup` / `setPropertyFromGroup` `allowMaps`, and so on); callback arguments match (`eventEarlyTrigger` gets `(event, value1, value2, strumTime)`, `onTweenCompleted(tag, vars)`); the missing `getFileTranslation` / `getTranslationPhrase` are added with a reader for 1.0.4's plain-text `data/<language>.lang` format (merged with the engine's JSON language tables, `{1}` / `{2}` substitution included); `Paths.getAtlas` / `Paths.getAsepriteAtlas` were ported so `'auto'` really auto-detects the atlas format; HScript gains `getModSetting` and optional-argument `keyJustPressed` / `keyPressed` / `keyReleased`. Types are widened (`addAnimation` takes an array or the `'0,1,2'` string form, framerates are `Float`, `setGraphicSize` takes `Float`), `removeFromGroup` answers both dialects, and version-dependent defaults (`setHealth`, `setObjectCamera`, `loadFrames`, …) go through `CompatEngine` — 0.6.3 / 0.7.3 modes stay byte-identical.
- **Mod JSON is parsed the way 1.0.4 parses it**: `pack.json`, `stages/*.json`, `data/settings.json` and `images/gfDanceTitle.json` use a tolerant-first parser (tjson, strict as fallback), so trailing commas and `//` / `/* */` comments no longer break loading; song / character / dialogue parsing stays strict, matching 1.0.4. Measured fix: one mod was never registered as a global mod because of a trailing comma in its `pack.json`; the global mod list goes 2 → 3.
- **`close()` no longer closes the wrong script**: linc_luajit's callback table is static and shared, so the last-created instance won and `close()` could act on a different script (the root cause of a mod's custom menu never appearing). The executing instance is recorded during dispatch, `close()` acts on it, and the log records `CLOSE() <script>`.
- **`callMethodFromObject` no longer calls with unresolved arguments**: `instanceArg(...)` resolves modchart sprites / texts before falling back to the variables map, and an unresolved argument skips the call with a logged warning — fixing a `0xC0000005` native crash from a mod passing null into `mouse.overlaps`.
- **`getDataFromSave` honours its default value** (0.7.3 / 1.0.4 semantics: an absent field returns the caller's default; 0.6.3 keeps the raw lookup) — fixing the "a 1.0.4 mod's options menu builds halfway and ESC stops working" class; `allowMaps` is honoured when reading again; tagged sounds are stored as `sound_<tag>`; tag-less `stopSound` / `pauseSound` / `resumeSound` / `getSoundTime` / `setSoundTime` act on `FlxG.sound.music`; a failed `playSound` no longer leaves a null slot.
- **Scripts are less able to kill the process**: `makeLuaSprite` and friends skip safely when the tag is missing; `safeColor()` replaces the hand-rolled hex conversions (a garbage colour yields opaque white; the strict validation applies in 1.0.4 mode only); key names are lower-cased in 0.7.3 / 1.0.4 modes only; the engine's software cursor is force-disabled before gameplay and restored by the pause menu; KeyboardDisplay and the side HUD hide together with `scoreTxt.visible` (the user's own hide-HUD setting and the online path are excluded).
- **1.0.4 judgement-name mapping**: a new option, "1.0.4 Judgement Names for Mods" (on by default, 1.0.4 compat mode only): the engine-private `marvelous` is rewritten to `sick` as scripts see it (what the same hit would have been called in 1.0.4), so judgement-by-name mods stop mis-counting accuracy / combo; the engine's own judgement, scoring, results, online and replays keep the real rating, and `Note.ratingRaw` preserves it for scripts that want it.
- **Script errors no longer disable the whole script, and silencing is off by default**: the error limit defaults to 0 — every error is printed no matter how many there are; with a positive limit, repeated errors only trigger silencing (one summary line, then rate-limited) while the script's other callbacks keep running; an error in a one-shot callback is just printed. The old behaviour — a per-frame callback erroring 50 times closing the whole script (so even `onEndSong` never arrived) — is gone.
- **Callback hot paths**: the double dispatch of `onStepHit` / `onBeatHit` / `onSectionHit` to HScript is fixed (the base class and `PlayState` each dispatched once — now exactly once, with the same count, position and arguments as the old implementation); the same fix applies to `TitleState.beatHit`; `RecalculateRating()` pushes its seven per-hit script globals in two sweeps instead of seven; the step / beat / section arguments reuse the pooled `backend.Scripts` slot; `CompatEngine` version resolution is cached O(1) (`isModern()` no longer linear-scans and resolves twice, plus an explicit `refresh()`).
- **Fast note sort by default**: `fastSort` is renamed `stockNoteSort` and its default is inverted — the living+visible-only sort (the old `fasterNoteSort`) is the default path, and only an online match asks for the stock full sort; the offline benchmark differs 7–26x at 500–8000 slots (2000 slots: 0.607ms → 0.083ms per frame), with zero observable draw-order differences for visible notes over 400 randomized comparisons; old saves storing `fastSort = false` are upgraded automatically.
- **A new "Script Optimization" settings page**: Reuse Script Callback Arguments (on by default) plus Stock Event Drain / Stock BPM Lookup Objects / Stock HUD Text Rewrite (off by default, preserving stock behaviour for scripts that read `eventNotes`, hold BPM objects, or write HUD text directly).
- **Script diagnostics `logs/script_log.txt`**: recreated each launch, capped at 20,000 lines; records every loaded Lua script's path, every scanned script folder (marked `MISSING` when absent), every script error (script + callback + raw error text), and which scripts received the lifecycle callbacks (`onCreate` / `onCreatePost` / `onDestroy` / `onSongStart` / `onEndSong` / `onPause` / `onResume`, from a fixed allow-list); `[scan]` lines state `currentMod` and `globalMods` (exactly what decides whether a mod's `data/<song>/` is searched); `[save]` / `[snd]` lines diagnose save-field and tagged-sound lookups.
- **The HScript engine hscript-seiun 1.3.0**: a profiled parser / interpreter rewrite (about 16% faster parsing, about 38% faster execution); new syntax — or-patterns, guarded wildcard cases, destructuring extensions, generic functions, map comprehensions, wildcard imports, object spread; fixes for script-class constructors with arguments, `super.new`, `Math` / `Std` / `Map` resolution, ClassExtendMacro deprecation warnings, `hscript.Bytes` (versioned format), `hscript.Async`, and eleven `Printer` defects.

#### Gameplay: Botplay NPS, results screen and note sustains

- **Turbo / Botplay HUD**: the Turbo label reads `TURBO BOTPLAY`; the score line reads `Notes: opponent + bf = total | NPS | HP`; NPS uses a monotonic-clock 1-second sliding window (100×10ms) with a fast rise / slow fall trajectory (a one-frame burst of 5000 decays over about 1.47 s), maxima keep the true window peaks, a script writing `opCombo` cannot fake a burst, and overly long numbers compact to stay on one line.
- **Results screen**: the perfect-plus bucket counts toward the note total (no more `FALSE` fallback icon); rating graphics fit a 240×90 frame (the 660×256 fallback no longer covers the card); the stats legend uses `fieldWidth = 0` so it never wraps, with graded shrinking (fixing the solid black block a wrapped row painted over its own field); the side HUD and the BOTPLAY / REPLAY / ms / judgement labels on camOther are hidden together.
- **Note sustain geometry (mod trimmed frames)**: sustain height normalization now uses the atlas's visible region height (a new `Note.sustainContentHeight()` unifies the four formulas in `setupNoteData` / `initNote` / `recalcSustainScale` / `resetNoteScaleForMania`); the falling-mode sustain anchor compensation sign is corrected (the near end lands exactly at `distance + swagWidth/2 + 0.45*stepCrochet`, independent of BPM / speed / trimming — the inverted sign used to bury the tail cap inside the sustain and grow the offset with BPM); the clip top edge uses the new `Note.contentTopInFrame()`. Default and built-in skins are bit-identical; measured on the Paranoia mod's `varelt-NOTE.png` across 150/522 BPM × 1.0/2.6 speed, the sustain's near end converges to 56.0 px in all four combinations, and tail-cap overlap goes from 69–121 px (buried) to 2.3–5.1 px (normal).

#### Crash diagnostics and symbols

- **Safe mode by default**: Haxe-level errors carry source file and line numbers out of the box (the linemap generation and refresh chain is fixed; `tools/refresh_linemap.ps1` is provided); the symbol flow is decoupled from the crash protection, so CI and release builds keep safe mode; a new `tools/symbolize_android.py` resolves Android crash addresses; `.map` symbols keep shipping separately on the Release, never inside the game archive.
- **Crash reports keep 150 lines of game log** (about 30 before), the native buffer grew to 32 KB, and the report context names the graphics settings in effect.
- **Group containers no longer dereference members whose memory is already gone**: such members are dropped from the container instead of being used.

#### Settings, localization and misc

- New settings pages: "Render" (the 9 recording options) and "Script Optimization" (4 options); the three chart-cache options; all strings ship in Simplified Chinese / Traditional Chinese / English.
- The options-layout check script baseline is fixed: new variables and pages registered, missing Traditional Chinese strings filled in, dead keys removed, and the literal `\n` in the English / Simplified Chinese render-page descriptions fixed; the three languages share one key set.
- Online strings use the same key set in all three languages; trace lines that previously had no key are localized.
- Opening a new file dialog while the previous one is still pending no longer throws into the main loop and kills the process: the state is reset, the attempt is logged, and `onError` runs; the chart editor's save / open paths were hardened accordingly.
- CI / releases: every release asset carries the real version (no more empty app versions); haxelib git auth is optional and non-fatal; the lime project file is pinned; the release body gains China mirror and accelerator links.

---

### October 11 - November 7, 2026 (0.2.2 Pre-Online.3)

> This entry records the final state of the whole Pre-Online.3 development cycle; intermediate states that later commits superseded or reverted (HUD text throttling and the hit-presentation queue, the graphics LRU and runtime atlas repack, the automatic diagnosis paragraph in crash reports) are not listed separately. The player-facing announcement is `release-notes/0.2.2preonline3.md`. **This is the last online pre-release**: there will be no `Pre-Online.4`, and online work ships with regular releases from here on.

#### Charts: new container, fast loading, 64-bit counters

- **New chart container `.chartpack` (SEIUNPK1)**: a chart is stored as a skeleton plus a group stream — the skeleton keeps every byte except the contents of each `sectionNotes` array (section objects, unknown fields, events and formatting survive byte for byte) with a NUL where the array belongs; the group stream writes one record per distinct `(time, lane, sustain, type)` plus a repeat count (varint + zlib). Reading a pack expands a group into raw notes carrying `repeat`, so the folder never allocates per duplicate. Times on the BPM grid use tick deltas, otherwise float64, tested at a `1e-6 ms` tolerance.
- **Measured**: tool side, the 17 funeral JSONs `76,765,170,749 B (71.5 GiB)` become `20,834 B` (`3,684,610x`, 23.47 s, 392.8 MB peak); engine side, amphotercity's 34 files `45,217,329,492 B (42.11 GiB)` become `2,535,680 B (2.42 MiB)` (`17,832x`), and the full chart (33 parts / 386,282 sections / about 2.064 billion notes) loads in 6-8 s cold (550,954 representatives, ~1.7 GB peak) or 4.7 s from cache (~1.5 GB); a 32 MB / 1,521,362-note slice takes 0.04 s through `songLoad` against 2.73 s for the same JSON.
- **New tooling**: `tools/chartpack/chartpack.mjs` is now a streaming byte parser (never holds the chart in memory), fast-forwards repeated runs with exponent-doubling plus binary search over `memcmp`, keeps its group tables in typed arrays and reads straight out of a ZIP; a windowed `chartpack-ui.exe` (English + Chinese, drag and drop, live ratios, optional portable build) ships alongside. The container is still v1, so the engine does not need a rebuild, and the engine only reads packs — it never converts JSON on its own.
- **Native scan and fold (`source/ChartNative.hx`)**: phase one scans every part in parallel and produces the merged skeleton, each section's `sectionNotes` byte range and the exact note count; phase two reads those ranges, decodes on workers and folds on one consumer in chart order, emitting packed columns without creating a Haxe object on the workers. Any failure **falls back to the Haxe path**. It only runs under Turbo or above 12,000,000 notes, never for charts with Change Mania events.
- **Chart JSON and addressing**: a stray byte inside `sectionNotes` no longer throws — the parser skips to the next array and counts what it skipped; a part beyond 2 GiB uses 64-bit `seek` / `tell` (`_hx_std_file_seek64`) instead of silently reading from a truncated offset; the fold ceiling moves from 60 million to 400 million rows; the skeleton cache becomes `chartstream-scan-v2` and a cache that was not fully consumed is treated as corrupt and rebuilt.
- **Play counters become Int64**: score, combo, every judgement bucket, misses and total playable notes are `haxe.Int64`; saves and replays write decimal strings and read back Int / Float / String. The real root cause was not overflow — `Int64` handed to `haxe.Json` serialises as an object and deserialises into `Null Object Reference`, inside the audio-finished callback where the crash handler cannot reach it, which is why "writing the score at the end of a song crashed the game". The `details` array is plain numbers again. The Lua / HScript boundary converts everything to a number (hxcpp reflection boxes an `Int64` at or above 2^31, which arrived in Lua as `nil` and in HScript as string concatenation).
- **Note reuse and memory**: the shader object survives pooling (hue/saturation/brightness reset only), lane colours are memoised per `(mania, lane)` (the old code allocated three `Array<Float>` per call), and the Turbo representative ceiling moves from 512 to 65536 (matching the native folder). A non-streamed chart with at least 100,000 notes that the engine read from disk releases its raw `sectionNotes` after being converted and keeps a reload recipe.
- **Note materials**: one entry point now applies the material, fixing "some notes do not take their colour" when the pooled path skipped `reloadNote`; white-atlas Hurt Notes use the RGB palette (`0xFF101010` / `0xFFFF0000` / `0xFF990022`) instead of unconditionally looking for the absent `HURTNOTE_assets` and clearing the frames, and Hurt splashes stop inheriting the lane colour.
- **Strum shaders attach on demand**: eight idle strums no longer carry an identity `ColorSwap` (flixel batches by shader instance, so eight arrows were eight draws that could not merge with the falling notes); the shader attaches only while the lane colour is non-neutral and is dropped when it returns.

#### Graphics: atlas cropping, palettes and image memory

- **Memory backend rewritten**: `GfxPolicy` / `GfxLru` / `GfxRepack` are deleted (strong references, destroying still-referenced graphics, forced GC, runtime repacking, and device-specific C++ crash paths). The new `GfxMemory` only releases the CPU pixel copy of a large image (>=512x512) after upload, and OpenFL re-decodes on demand; it never destroys graphics, evicts the cache or touches GC. `GfxSource` removes the decoded bitmap from OpenFL's cache so the release is real.
- **Atlas crop (step 1)**: crops the atlas to the area its frames actually use and shifts frame coordinates by the same amount; `offset` / `sourceSize` / names / order are untouched and every frame's `parent` / `uv` / `offset` / sampled pixels are re-checked, rolling back on any mismatch. Less than 0.5% saved is skipped.
- **Atlas repack (step 2: per-frame trim, dedup, tight packing)**: each frame is trimmed to its opaque bounds, identical tiles are kept once and the rest is repacked into a new canvas with frame coordinates rewritten; `offset` is compensated so sprite position and size are unchanged. Cells are compared byte-for-byte before the swap and every frame is validated and sampled after it, rolling back on failure. Less than 5% saved is skipped. Rotated / flipped frames roll back entirely.
- **Palette textures**: an image with at most 256 distinct colours becomes an 8-bit index plus a 256-entry palette whose entries are the exact premultiplied BGRA bytes, sampled `NEAREST`, with the batch count unchanged. More than 256 colours, no CPU pixels, an already-uploaded texture, no 8-bit index format, a shader compile failure or a failed sample check falls back to RGBA per image.
- **Measured** (Windows debug boot snapshot): decoded 85.9 -> 82.7 (crop) -> 57.3 MB, GPU 85.4 -> 79.4 -> 55.6 MB; the palette alone is decoded -17.5 MB (-23.4%) and GPU -15.9 to -20.8 MB (-22.2% to -29.1%), with one eligible image at `166.3 -> 41.6 MB (-75.0%)`; Atlas repacking touched 8 of the 11 boot atlases (-9.6% / -10.0%) for about 0.50 s of load time; three real mod atlases went from 467.9 to 117.0 MB (350.9 MB saved). This saves VRAM, not resident memory — the working set stayed inside +-3 MB.
- **GL submission cost**: the openfl fork caches viewport, texture bindings and an attribute-array bitmask and drops redundant `glEnable` calls, taking a fixed 95-draw frame from 3563 to 1746 GL calls (-51%); dynamic vertex buffers refresh in place with `bufferSubData` (falling back to `bufferData` only when they do not fit), with identical bytes reaching the GPU.
- **Options simplified**: "Texture Reuse Cache (LRU)" and "Runtime Texture Repack" are gone; "Big Texture RAM Release" becomes "Texture RAM Release" with the threshold lowered from 2048px to 512px, and "Clear Image Cache" now says images still in use are never touched.

#### Text: the HUD stays crisp, hit frames stop dropping

- **flixel fork**: the border pass goes from drawing the whole TextField once per offset (1 + 8 x `int(borderSize x borderQuality)`, 17 passes for the HUD) to rasterising the border colour once and stamping it with bitmap blits — 17 passes to 2, pixel-identical across 14 cases (byte-for-byte). Incremental rebuilds redraw only the device-pixel box covering the changed span and fall back to a full line whenever a safe box cannot be proven. An input signature skips rebuilds that would not change a pixel, and text whose signature has been stable for 750 ms is packed into a shared page (the menu's version block goes from 8 draw calls to 1, the whole menu from 14 to 7 batches).
- **openfl fork**: `TextField.setTextFormat()` no longer dirties the layout for a single-range, whole-field change that only touches non-metric properties.
- **Measured**: a score-line rebuild goes from `1594 to 1092 us` (median `2023 -> 1278 us`); the harness p50/p90/p99 at 1.5x goes from `788/1076/1389 to 185/234/391 us`; the layout triggered by a colour-only change goes from `148 to 0.3 us`; 541 samples compared with zero differing pixels.
- **HUD text behaviour is back to 0.6.3**: the hit-presentation queue, all text throttling and the 1x rasterisation cap are reverted (scripts read `scoreTxt` and `onUpdateScore` must see the new value on the frame of the hit, and 1x made text soft at higher window scales). The `Stock HUD Text Rewrite` option is deleted and the Script Optimization page drops from 4 entries to 3. Every saving above comes from the library patches, not from drawing less.
- **Splashes batch**: a neutral `ColorSwap` no longer attaches a shader, so several splashes share one batch.

#### Crash diagnostics: four paths, symbol files, one tool

- **Four paths, one exit**: `native` (SEH / signal), `haxe` (an uncaught exception reaching the top), `lime:*` (window / GL / audio / SDL init failing below Haxe) and `html5` (no native dialog, so the report is rendered into the page). Every report starts with `Kind:`, so the origin is never guessed from the file name; the native layer only leaves a `native_crash.pending` marker that the next start consumes before showing the crash screen.
- **Report contents**: `Kind` / `Date`, build identity (main module size and PE `TimeDateStamp`, whether a linemap is loaded), native diagnostics (OS, GPU and driver, environment, process directory, the real Win32 error code, with `LastError` snapshotted before the report writes anything), a `lime` module probe (ndll presence and bitness, raw `LoadLibrary` error) and the loaded module list. Reports are UTF-8 + BOM; Windows dialogs are UTF-16.
- **Symbols are always published**: the `hxcpp_symbols` switch is gone and a `<postbuild>` **moves** this link's `ApplicationMain.map` / `.pdb` (an unstripped `.so` on Android) into `export/symbols/<platform>-<mode>/` on every build, parking older bundles in `_stale/` and writing `build-info.txt` / `build.json` (exe size and PE `TimeDateStamp`). A report therefore carries `Build: 60396032B@1793431505s`, and the tool compares the same pair to decide whether a map belongs to that binary — an integer comparison, not modification times. The revision is inlined by `BuildStampMacro` asking git while Haxe compiles.
- **Tooling collapsed**: `tools/crash.py` replaces nine scripts (crash_triage / diag / mapresolve / verify_map / symbolize_android / gen_linemap / gen_linemap_msvc / linemap_compare / fnv1a) with status / report / bundle / ui / symbols / prune / triage / resolve / verify-map / symbolize / linemap subcommands. Splitting them was itself the bug: a report could be resolved against a map from a different build and every frame would still "resolve", to the wrong function.
- **Automatic advice removed**: the fixed "what / why / how to fix it" table is deleted from reports and dialogs (no table covers every failure, and a wrong guess is worse than none); the file carries facts, and the explanation comes from the issue thread.
- **Scope of verification**: only the Windows chain is verified end to end (report -> manifest -> resolution); Android / iOS / macOS locations are wired but not re-tested on device. Release builds carry no inline `[file:line]` by default (that needs a second build pass); `crash.py linemap` builds the table on demand.

#### Platforms and boot

- **iOS / macOS render scale**: new `backend/RenderScale.hx` lays the canvas out from the real stage-units-to-device-pixels mapping. The old `RatioScaleMode` computed the letterbox offset in one space and applied it in another, so on iOS/macOS the canvas moved right by `offset x pixelRatio`, the left stayed black and the right was clipped; a mismatch lays out inside the visible rectangle and logs `trace.render.inconsistent`, and a consistent stage renders exactly as before.
- **iOS fonts**: `.ttf/.otf` no longer go through `ByteArray.fromFile()` during extraction (on iOS the working directory is the Documents folder being filled), the readiness probes include `assets/fonts/vcr.ttf`, and the new `backend/FontRegistry.hx` registers a bundled font by absolute path and returns the family name, wired into `Paths.font` / `languageFont` / `optionsfont` with the matched path logged.
- **iOS / tvOS move to SDL3**: `lime-sdl3` covers `ios || tvos`, deployment target 13.0, device `universal`; iOS no longer defines `SDL_MAIN_HANDLED`, the frame loop is display-link driven without the first-tick stall, the home indicator is hidden, `DISPLAY_SCALE_CHANGED` is forwarded as a resize, device info reports the real iOS version and architecture, `applyStorageDirectory()` verifies the working directory, and boot logs and crash dumps carry a `Render scale: ...` line. Switching a platform needs one `lime rebuild <target>`. This build's iOS support is verified only at the code level and as far as "CI produces an `.ipa`" - no device has run the whole flow, and the IPA is ad-hoc signed without a provisioning profile, so it needs re-signing to install.
- **Android**: the crash report resolves `dl_iterate_phdr` at runtime with `dlsym` (the NDK only declares it at API 21 while this project builds with android-16, so a direct call did not compile on armv7) and POSIX gets `MAX_PATH`; the online chat box can close the soft keyboard, the first BACK press closes the IME instead of leaving the results screen, and a text prompt with typed text can be cancelled with a double B.
- **Judgement order**: `buildRatingsData()` is back to 0=sick / 1=good / 2=bad / 3=shit with marvelous appended at index 4 and a "best judgement first" priority — marvelous used to occupy index 0 and shift the whole table, so online score recalculation weighted the wrong tier.
- **Boot path**: on Windows the storage root becomes the executable's directory (it was the process working directory), so a shortcut, a cmd launch or a different working directory still finds `assets` / `mods` / `crash`.

#### Interface

- **State transitions**: new `backend/transition/` (`TransitionDirector` / `TransitionStyle` / `WipeVisual` / `FadeVisual`) with Wipe (0.25 s in + 0.03 s held + 0.35 s out), Fade and Off, exposed as the `transitionStyle` option on the Visuals page. The old `CustomFadeTransition` name and its `finishCallback` / `nextCamera` statics are kept, and a transition destroyed mid-flight fires the callback once so the switch cannot be lost to a black screen.
- **Menu effects removed**: the aurora, particles, beat pulses, selection glow, entry animations and the freeplay preview glow / now-playing label / EQ bars are gone (`MenuFX.hx` and its call sites in three menu states, `quickMenuTransition`, the `seiuMenuFx` option and its strings in three languages) — 1004 lines removed, with zero references left in HEAD.
- **Credits**: a GitHub contributors block (up to 30, 150px avatars cached for 6 hours) reads from the disk cache, then the live endpoint, then a bundled snapshot, marking the section `. offline` / `. cached` when offline; `tools/gen_contributors.py` refreshes the snapshot.

#### Forked library changes

- **hxcpp (`seiunengine-4.3.175`, rebased from 4.3.2 onto upstream v4.3.175)**: the rebase is the largest performance change this cycle (the old fork measured a 57.9-66.9 ms max frame and a 53.5-62.9 ms stall; after the rebase 34.9-38.9 / 39.7-46.2 ms). It fixes a GC row-count regression (`uint8_t` counters wrapping on the 508-row blocks of `HXCPP_GC_BIG_BLOCKS`, which under-reported heap usage and triggered a collection on nearly every new block), adopts the upstream weak-key ephemeron work, adds a marking-stack prefetch (x86-64 only), rebuilds the finalizer table instead of erasing while iterating, retunes compaction (maximum free space 1 GB -> 512 MB; the author's own conclusion is that only the cadence moves the worst stall, 36.1-39.0 ms), moves `hx::Boot()` inside the `try` and routes exceptions into an optional `seiun_fatal_report()`, switches Windows dialogs to `MessageBoxW`, adds `_hx_std_file_seek64` / `tell64`, swaps zlib 1.3.1 for zlib-ng 2.3.90 (`ZLIB_COMPAT`) and fixes `haxe.zip`'s streaming decompressor returning cumulative counts, and restores the build progress display with an end-of-build list of recompiled files.
- **openfl**: cached GL state and in-place vertex buffer updates (-51% GL calls on the same frame); `BitmapData` `dropCPU` / `restoreCPU` / 8-bit index textures / opaque RGB textures; `Shader.gfxTryCompile` and re-parsing of generated shader parameter tables; `TextField.setTextFormat()` no longer re-lays out for a colour-only change.
- **flixel**: `FlxText`'s border stamp, incremental rebuilds, no-op skipping and static-text page packing; `FlxGraphic`'s CPU-copy release and restore, palette and repack plan slots, idempotent destroy and live-reference guards; camera canvases skip the per-batch quad bounds rescan; a state being re-created is no longer destroyed; the preloader is a minimal progress screen with the boot state drawing the logo.
- **lime**: new `FatalReport` (SDL / window / GL / audio init failures write `crash/lime_<kind>_<time>.txt` themselves); asset manifests resolve from the executable's directory; native rebuilds default to SDL3 so one `lime rebuild` cannot overwrite an SDL3 `lime.ndll` with an SDL2 one; the Apple SDL3 backend wiring.
- **hscript-seiun 1.4.0**: regex literals `~/pattern/flags`, object and array spreads, structural switch patterns, `enum abstract` and class generics; runtime errors carry the script call stack and a spelling hint. The author's own note is "performance-neutral to slightly faster", so no percentage is claimed.
- **hxvlc 2.3.1** (libVLC 3.0.23): the macOS `libvlc.dylib` / `libvlccore.dylib` were 14- and 18-byte text files containing a symlink target, so every checkout failed to link; they are real x86_64 + arm64 fat binaries now. A CPU `BitmapData` render path returns for the no-Stage3D case, concurrent `initAsync` no longer creates two instances, and video instances get leak guards.
- **linc_luajit**: the 15 platform prebuilts are rebuilt entirely by CI with an architecture check that reads ELF / Mach-O / COFF headers, each with a sha256 manifest; the multi-state callback-table leak is fixed.
- **flixel-ui / flixel-addons**: a bare `case ID:` in `FlxUICursor` resolved to the inherited `FlxBasic.ID` instead of `SortMethod.ID` and Haxe degraded it to a catch-all; it is now explicit. `@:enum abstract` becomes Haxe 4's `enum abstract`.

#### Notes / known limitations

- **The `hxcpp` ref was wrong for a month and turned CI red**: `hmm.json` pointed at the pre-rebase `haxe-4.3`, while the `_hx_std_file_seek64` that `ChartStream.seekTo` calls through `__cpp__` only exists on the rebased `seiunengine-4.3.175`. That class of error lands *after* the Haxe build: Windows reports `error C3861: '_hx_std_file_seek64': identifier not found` and Android reports `use of undeclared identifier`, both of which read like engine bugs. The ref is `seiunengine-4.3.175` now, and every build lane runs a `verify-forks` step that fails within ten seconds, naming `hmm.json`, when the installed hxcpp lacks `_hx_std_file_seek64` / `_hx_std_file_tell64` or lime lacks `vulkan/haxe/seiun/vulkan`. The cache key also reads the ref out of `hmm.json` instead of hardcoding a branch per workflow (`main` and `haxe-4.3` both named something other than the branch being built). Once the caches started hitting, they exposed a second problem: **a precompiled header cannot be reused across runs**. clang bakes every header's mtime into the `.pch`, each run is a fresh clone whose headers carry today's mtime, and hxcpp only compares the group header's hash before reusing one - so the first group always dies with `fatal error: file '.../include/hx/LessThanEq.h' has been modified since the precompiled header '.../hxcpp.h.pch' was built` (`src/BuildInfo.cpp` carries the run id and therefore always recompiles, so it is the file that trips). Both Android legs and macOS x64 hit it. The three lanes now delete the `pch*` directories after restoring the cache (the object cache stays), which costs one translation unit per group. macOS x64 was worse: after printing `compile failed` the process hung for four hours until the 240-minute job timeout, A `timeout-minutes` on those steps was the first attempt, but composite action steps do not support the key - GitHub refuses to load the action at all and all seven lanes fail with `Unexpected value 'timeout-minutes'` within forty seconds. The bound is on the jobs instead: both macOS legs drop from 240 minutes to 90, so a hang costs at most an hour and a half.
- **The macOS arm64 lane has not been running at all**: `macos-14` is retired (actions/runner-images#15226), and a job that names it ends as `cancelled` within one second without executing a single step - so every green or red since October said nothing about arm64. It is `macos-15-intel` (x64) again, still cross-compiling. Native `macos-15` was tried: it starts, but the first `lime build` dies in `IconHelper` with `Failed to load library : lime.ndll`, because `tools/hxcpp/BuildTool.hx` puts an arm64 host's ndll in `ndll/MacArm64` while the CFFI loader only inspects `ndll/Mac64` - the fork's old `haxe-4.3` tip carries that fix (552e1d13), the rebased base does not. Switch back to native once it is ported. **Cross-compiling was wrong too**: `-arm64` produces two ndlls - `ndll/Mac64` (x86_64, the copy hxcpp builds for the host tools, which is what `IconHelper` dlopens) and `ndll/MacArm64` (arm64, the target) - and lime's `MacPlatform.getNdllDirectory()` always returned `Mac64`, so the `.app` shipped an arm64 executable beside an x86_64 `lime.ndll`: green build, dyld error on a real machine. It copies from `MacArm64` now when the target has `-arm64` and the host is not arm64 (lime `6a4e13a`), and the pipeline's architecture check no longer inspects all three ndll directories - only the target's, plus the one that actually ends up inside the `.app`. The old form treated the host's x86_64 copy as the product and failed.
- **iOS had never linked**: SDL3's rumble (`SDL3_RumbleMotor` in `project/lib/sdl3/src/joystick/apple/SDL_mfijoystick.m`, compiled into `liblime.a`) needs `CoreHaptics`, and xcodebuild stopped in `Ld ... SeiunEngine` with `Undefined symbols: _OBJC_CLASS_$_CHHapticPattern`, `_CHHapticEventTypeHapticContinuous` and five more. SDL3 weak-links that framework upstream, so `Project.xml` passes `-weak_framework CoreHaptics` for iOS (`ios.linker-flags` is a list of linker arguments, one per entry, so flag and value need a node each); it lands in `OTHER_LDFLAGS` of the generated project. The deployment target is already iOS 13.0 and `CoreHaptics` starts at iOS 13, so weak linking cannot break older systems.
- Atlas cropping keeps only the area each frame actually uses: a mod that reads an atlas bitmap directly at absolute coordinates loses what was outside. Atlases going through `Paths.getSparrowAtlas / getAtlas / getAsepriteAtlas / getPackerAtlas` are handled automatically; ones loaded with `FlxAtlasFrames.fromSparrow()` directly are not. Palette sampling is `NEAREST`, so a scaled, rotated, smoothed sprite filters differently from the RGBA LINEAR path. This pipeline has no player-facing switch, only the `FNF_GFX_ATLAS_CROP` / `FNF_GFX_ATLAS_REPACK` / `FNF_GFX_PALETTE` / `FNF_GFX_RGB` environment variables.
- The native fold path drops Alt Animation (`PlayState.nativeFoldToChartNotes` writes `'-alt'` and then overwrites it with `''`); it only affects Turbo / enormous charts on the native path. Recorded, not fixed.
- `.chartpack` is semantically equivalent, not byte-identical: note order within a section and number formatting can differ; when a base pack exists `<song>.parts.json` must ship with it or parts 2..N are not merged; the packer accepts only 3- or 4-scalar notes and errors on five or more; the tool needs Node 18+ and the UI needs .NET 4.8.
- With the Windows storage root now at the exe directory, installing into a read-only location fails to write saves and crash reports; macOS still uses `../Resources/` and Linux still uses the working directory. tvOS only has the define — no config and no CI, unbuilt and unverified.

---

### November 14, 2026 — Renderer option (preview)

- **New "Renderer" setting** (third row of the Graphics page): `ClientPrefs.data.renderer` remembers the graphics API the player picked, defaulting to `OpenGL`. **It is a preview and nothing more**: the engine only has an OpenGL path, which is also why only OpenGL can be picked, and the row carries a permanent "only OpenGL for now - the Vulkan switch arrives in a future update" notice. English / Simplified / Traditional Chinese all covered.
- **Its own card picker**: selecting the row sends every other row off to the left, slides the row itself into the page-title corner (the page title and the description panel fade out with them, since a three-line description lands right on top of the hint line) and hands the page to two OpenGL / Vulkan cards. Left/right (or a click on a card) lights the chosen card with its brand halo while the other is greyed out, an accent bar slides between them, and the background drifts from menu blue to deep violet. Enter/leave, the breathing halo and the notice flash are all driven by one `reveal` value through an exponential lerp instead of `FlxTween`s, so a fast open/close can never leave two animations fighting.
- **Marks**: the OpenGL and Vulkan logos come from public-domain SVGs on Wikimedia Commons (trademark restrictions only), resampled into white alpha masks that the code tints, so selected/unselected needs no second set of textures.
- **Real backend state**: new `backend.VulkanNotice.active`, set by `Main.installVulkan()` once the runtime succeeds. A build made with `-D seiun_vulkan` and launched with `--vulkan` gets an extra "this session is already drawing through Vulkan" line, so the row can never disagree with what the game is actually doing.
- **ENTER no longer stacks a panel on it**: pressing Enter (or clicking the row's text) while the picker was up opened the generic value popup right between the two cards. The row now belongs to the picker entirely - Enter only flashes the notice with a confirm sound - so the popup never appears there.
- **Legacy log fix** (`OptionLoader`): the builtin roots passed a `null` mod source into `trace.options.modLoaded`, so the console kept printing "loaded graphics ... from mod null" with a stray `{}`. Builtin / mod / patch loads now have their own keys, their own placeholder count, and report how many options were actually appended; the global-root category error got its own key too (it also left a `{}` behind).
- **Only OpenGL can be picked for now (the safeguard)**: `ClientPrefs.SUPPORTED_RENDERER` is the one renderer the picker accepts. Turning to Vulkan or clicking its card is **refused** - deny sound, the Vulkan card and its halo light up for a moment (so the finished artwork still gets shown), the notice flashes "Only OpenGL for now ..." - and neither the option nor the save moves. Left/Right on that row is handled by the picker itself now: the generic string cycling would commit the value before the row could refuse it. It wraps at both ends, so either direction always answers.
- **Save-file backstop**: `ClientPrefs.clampRenderer()` runs inside both `loadPrefs()` and `saveSettings()`, so a `Vulkan` stored by an earlier preview build (or pushed in by a mod through `Reflect`) is clamped back to `OpenGL`. A save can never claim a backend the session is not drawing with, and `SUPPORTED_RENDERER` is the single switch to flip when a real Vulkan path lands.

---

### November 14-15, 2026 — Vulkan backend, editor controls and the build pipeline

#### The experimental Vulkan backend (Windows)

- **Compiled in by default, off by default**: `Project.xml` carries `<define name="seiun_vulkan" if="windows" unless="SEIUN_NO_VULKAN"/>` and lime adds the Haxe side through `<source path="vulkan/haxe" if="seiun_vulkan"/>`. The game still starts on OpenGL; only `--vulkan` (or `SEIUN_VULKAN=1`) actually switches, and when the driver, the window or `Lime.ndll` refuses, `VkRuntime.onFallback` shows the reason and the session stays on OpenGL. Build with `-D SEIUN_NO_VULKAN` for an OpenGL-only binary.
- **Probe after the first frame**: `Main.installVulkanAfterFirstFrame()` waits for the first `ENTER_FRAME` before `installVulkan()`. `setupGame` can run before the window is shown, and probing early reads "the window is not visible yet" as "Vulkan is unavailable".
- **Quad batching**: `source/flixel/graphics/tile/FlxDrawQuadsItem.hx` (a local override of the upstream file) uploads one constant attribute while a whole batch agrees on colour and alpha, and only materialises per-vertex arrays when the batch really has to mix values (`hasVertexColors` / `uniformAlpha` are the invariants). Without `-Dseiun_vulkan` it compiles to upstream behaviour. Camera filters and the stage overlay go through the same path.
- **The image-memory decision follows the backend**: `GfxMemory` grew `externalActive` / `externalHolds` / `externalUpload`. Vulkan keeps its own texture table, and `Context3D.getTexture()` on a context that is about to be deleted would create textures nothing renders with, so "release the CPU copy after upload" is now answered by the active runtime.
- **The mouse uses the system cursor**: flixel's pointer is a Bitmap inside the stage, drawn by OpenFL's renderer; the Vulkan path does not draw it, and without the switch there is simply no mouse in the game.
- **End of frame**: the `window.onRender` handler submits the frame and then `cancel()`s lime's following GL buffer flip - without that, the empty GL frame paints over ours and the window alternates between the two renderers every frame.
- **`--vulkan-stats`** prints the average frame time plus `VkQuads` / `VkTextures` statistics every 60 frames.
- **A build compiled without Vulkan** reports it through `backend.VulkanNotice` (dialog plus a status record) when `--vulkan` is requested, instead of ignoring the flag. The renderer's classes are not even on the source path in such a build, which is why the notice lives in the engine. Scope: Windows only - macOS, Linux and mobile have no backend and no verification.

#### Editor controls and two layouts

- **`PsychUIBox` rebuilt**: draggable, double-click on the title collapses it (`smoothMinimize` is one smoothed factor per frame, never a tween, so a box destroyed mid-collapse cannot leave an animation running), a hovered unselected tab only lightens the black bar, and switching a page fades its controls in one after another. Hit testing is explicit rects (box / tab) now, never "a sprite that happens to be hidden" - that was the root cause of "a collapsed panel still eats clicks" - and an unselected page neither updates nor draws.
- **The other widgets share one event model**: `PsychUIButton` / `PsychUICheckBox` / `PsychUISlider` / `PsychUINumericStepper` / `PsychUIRadioGroup` / `PsychUIInputText` / `PsychUITab` / `PsychUIEventHandler` / `PsychUIHelper`.
- **Two chart editor layouts**: new `source/editors/chart/ChartEditorLayout.hx` (layout constants only) and `ChartEditorLayoutPanel.hx` (the top-right picker: two large buttons plus a white highlight that slides). `modern` is three floating panels with the grid centred; `classic` matches Psych 0.6.3 - grid on the left, a five-tab panel on the right, widened from 300 to 340 to hold the 0.7/1.0 widgets. Both layouts move the same control objects, so the two cannot diverge feature-wise.
- **`PsychUIDropDownMenuOld` deleted** (388 lines); the editors keep the new controls only.

#### Lua

- **Drop the callback table before closing a state**: `FunkinLua.stop`, `EditorLua` and even the throwaway state in `HScript` call `Lua_helper.forget_state(lua)` before `Lua.close(lua)`. Otherwise `Lua_helper.byState` keeps strong references to every closure a script registered, which outlives a script reload and an editor exit.
- **One stack discipline**: `LuaApi` no longer special-cases "the value is a function". `Convert.fromLua` does not `luaL_ref` (and pop) behind the caller's back any more, so every read is convert once, pop once.

#### Build pipeline and symbol publishing

- **Windows / Android builds fixed**: collapsing the crash tooling into `crash.py` (62d6044) deleted `tools/build_windows_symbols.ps1` and `tools/build_android_symbols.ps1`, but `.github/workflows/build-windows.yml` and `.github/actions/build-android/action.yml` still invoked them, so both targets failed in CI. Both are back to **one `lime build`**; the `<postbuild haxe="tools.SymbolsAfterBuild"/>` hook in `Project.xml` files the symbols under `export/symbols/<platform>-<mode>/`.
- **`build-desktop`'s "Collect crash symbols" became "Verify crash symbols"**: it no longer copies a `.map` around (that is exactly how a release publishes a map nobody has), it only checks the bundle the postbuild hook filed. On Windows it runs `python tools/crash.py verify-map <exe> <map>` and fails the build when the pair does not match.
- **One symbols archive per release**: new `python tools/crash.py package` folds every target's bundle into `SeiunEngine-symbols-<version>.zip` (`windows-x64/`, `android-arm64/`, ... plus `manifest.json` and `README.txt`). `build-all.yml` / `release.yml` no longer produce a `crash-symbols/*.zip` pile, and `append-mirror-links` no longer scans `crash-symbols/`. Big binaries are stored (not deflated), `.map` / `.json` / `.txt` are deflated - an 88 MB map becomes 9 MB.
- **Docs**: `tools/README.md`, `docs/crash-handling.md`, `docs/android-crash-reports.md`. The linemap is a **manual** path now (`python tools\crash.py linemap --android release --abi arm64-v8a` then `adb push` into `<storage>/linemap/`), not part of a build, and `refresh_linemap.ps1` does not exist.

#### Forked libraries

- **lime - the Vulkan renderer is compiled into `Lime.ndll`**: the whole `vulkan/` chain (loader / device / image / batch / glsl / program / api / haxe_api) is now part of the shared library, and `project/Build.xml` defaults `LIME_VULKAN=1` on `windows || linux || android` (`-Dlime-vulkan-off` leaves it out; `winrt` / `emscripten` never get it). `include.xml`'s `<source path="vulkan/haxe" if="seiun_vulkan"/>` adds the Haxe half to an application only when that define is set. Implemented: quad batches (one draw per batch), colour transforms, palette textures, camera filters (shader, blur, colour matrix, convolution), custom per-sprite shaders, the OpenFL overlay repaint and video frames a mod feeds into a sprite. Missing: glow / drop shadow / displacement-map filters, the triangle path, offscreen render textures, macOS / iOS (no Vulkan driver, and MoltenVK is not bundled).
- **lime - platform layer and runtime**: Win32 takes the process's largest visible window, X11 looks for the window whose `_NET_WM_PID` is this process; both create the surface themselves and follow resizes. Android cannot enumerate windows, so the host hands over an `ANativeWindow` through `lime_vulkan_set_android_window()` and the backend reports "unavailable" until it does (Wayland is not covered). Texture memory has an LRU budget (`VkTextures`), image memory is suballocated with direct BGRA upload, the pipeline cache is persisted, frame timings live in `perf.cpp` (`--vulkan-stats`), the batch shader scales the colour offset by alpha, blend modes gained subtract / darken / lighten, a texture that never reached the GPU is *reported* instead of drawn white, primitives are split to stay inside hxcpp's five-argument limit, and the test bed gained baseline scenes and pixel tests along with a fix for the demo teardown use-after-free.
- **lime - two problems that stopped the ndll from building at all**: `project/src/utils/FatalReport.cpp` included only `<stdio.h>`, which happens to pull the `va_*` macros in on MSVC and does not on gcc (`va_start was not declared in this scope`), so the Linux ndll never built; and hxcpp's clang Android toolchain passed no `-march`, so the 32-bit ABI defaulted to armv5te (`__ARM_ARCH` 5) and the Khronos headers refused to compile ("Vulkan is not supported for the armeabi NDK ABI"), taking the whole Android ndll build with them - `armeabi-v7a` now gets `-march=armv7-a`, matching the gcc toolchain. Also, `lime --version` no longer requires a host `lime.ndll` (`hxp.Log` loads it through CFFI to colour the terminal; CI passes `-nocffi`).
- **lime - CI**: every push rebuilds `Lime.ndll` for Windows / Linux / macOS / Android / iOS and uploads the artefacts, with a timeout on every step; on Windows it runs `vulkan/tests/check_exports.ps1`, so a missing export fails the build instead of the game.
- **flixel 4.11.0 - `FlxSave` rewritten, new `FlxSaveBackup`**: every flush first writes a rotating snapshot (3 by default, `MAX_KEEP=10`, `backupCount=0` disables; written to a temporary file and renamed, so a half-written one is never visible), `bind()` archives an unreadable save as `*.corrupt` and puts the newest valid snapshot back (`recovered=true`), writes are read back and repaired by default (`verifyWrites`), a write that would wipe the save (not serializable, an empty object over an existing file, above `maxSize`) is refused *before* the truncation, a failed snapshot does not overwrite by default (`abortWhenBackupFails`), `MinFileSize` is really forwarded to `flush()` instead of being dropped, and the reason for a failure lands in `status` / `lastError`. Old saves and mods that only call `bind()` / `flush()` keep working.
- **linc_luajit - the Lua stack and the callback table**: `Convert.fromLua` pushes a copy (`Lua.pushvalue`) before `LuaL.ref` on a function, so `fromLua` is net-neutral - in and out are the same size again and no call site has to re-derive whether the read popped (one wrong guess used to mean permanent stack drift). `Lua_helper` gained `callbackOwner` bookkeeping so `forget_state` also takes back the legacy global `callbacks` entries that belong to the closing state (`add_callback` / `remove_callback` keep it in sync), which stops a static map from pinning closed states.
- **hxcpp - the optional crash reporter symbol**: `seiun_fatal_report()` is weak, so a program that provides no reporter (every test app does not) must still link. MSVC x86's `/alternatename` wants the decorated COFF name (`_seiun_fatal_report`); the undecorated spelling is silently ignored and the link stops with `LNK2019`. On Darwin `__attribute__((weak))` only modifies a definition, so a reference stays strong and `weak_import` was no better (a Mach-O executable may not leave the symbol undefined at all - `ld64` reports undefined for `.weak_reference` just the same), so the header now provides a weak Mach-O definition (`N_WEAK_DEF`) that an application's strong definition coalesces over; ELF keeps plain weak.
- **hxcpp - libc++ and zlib**: `std::atomic<T>::value_type` does not exist in libc++ (what the NDK uses), which failed the Android build until the trait stopped using it; and zlib is no longer built with `ZLIB_WINAPI`, a flag only the `zlib_sources` group ever received while `ZLibCompress.cpp` / `ZLibUncompress.cpp` kept cdecl declarations - on Win32 that asks for `_deflate` when the library defines `_deflate@8` (x64 hides it because `__stdcall` decorates nothing there). Dropping it also restores the upstream convention.
- **openfl (tried, then reverted)**: on November 8 `BitmapData` was allowed to treat a non-`Context3D` GPU copy as the reason to release CPU pixels (to match Vulkan's own texture table); it was reverted in 8322dfa. The engine side answers the same question through the `GfxMemory.externalActive / externalHolds / externalUpload` callbacks now, so openfl does not need to change semantics. Net change: zero, recorded so the log does not read like a gap.
- **extension-androidtools**: the Gradle build cache that had been committed by accident is untracked again.

---

### November 22, 2026 — Vulkan renderer: switchable on Windows, not offered on Android yet

- **A real switch in the settings**: the Graphics page has a Renderer row with OpenGL and Vulkan. Picking one asks first (left/right to choose, accept to confirm, B/back to cancel, two clicks on the same card with the mouse) and only a confirmed pick is saved; the switch applies on the next launch, never to the running session.
- **It backs out on its own**: if the driver, the window or a pipeline fails, the session returns to OpenGL right away, the saved choice is put back to OpenGL and a dialog says why; a launch that dies during startup is recognised on the next boot, which stays on OpenGL and leaves a failure record behind. A broken driver never becomes a crash loop.
- **Frame rate**: Vulkan measured 33 fps -> **120 fps** (the configured cap) in the menu and 33 -> 89 on the results screen, with the whole render frame down from about 30 ms to about 3 ms.
- **Aspect ratio**: a landscape game shown as portrait on a portrait device, and the right edge clipped on non-16:9 screens, are both fixed.
- **Android is not offered yet**: this build opens Vulkan on Windows only; Android follows in a later version.

---

### November 22, 2026 - Two HUD switches and a Backup & Restore that works

#### The two oldest HUD texts finally get switches

- **Hit timing readout, on/off** (`showHitMs` on the Visuals page, on by default): the `+12.3ms` / `Miss` counter drawn at `comboOffset[6..7]` has existed since MohongEngine and never had a switch. It is hidden when the new option is off or when Hide HUD is on - both gates live in one helper, `PlayState.msReadoutVisible()` - and the hit / miss paths skip the text and the scale + alpha tweens entirely instead of updating an invisible object.
- **Song & version line, on/off** (`showVersionText` on the Visuals page, on by default): the bottom-left `<song> <difficulty> - SE <version> + PE <version>` line gets its own switch, deliberately independent from the ms readout.
- Both ship in English / Simplified / Traditional Chinese, are saved like every other ClientPrefs field, and old saves fall back to "on" (the previous behaviour).

#### Backup & Restore rewritten

The previous implementation compiled but could not have worked:

- **The container check compared the magic number with itself**, so the version check never ran.
- **Every Map and Int64 in the save was dropped**: the exporter converted fields to JSON by hand, so `songScores` / `songRating` / `gameplaySettings` / `modSettings` became empty objects and the restore skipped them. Note colours, combo offsets and arrow HSV were on an explicit skip list, so they were never in a backup at all.
- **Key binds were written to the wrong save object** (`controls_v2` with a `customControls` field, which nothing reads; the engine reads `controls_v3`), so restoring never restored key binds.
- **The screen had no virtual pad and no keyboard selection** - on Android there was no way to press anything, and on desktop Enter always meant "Backup".
- It wrote into the live save field by field with no validation, so a truncated file could half-apply.

The rewrite:

- **New pure container layer** (`backend/BackupFormat`): `SEB2` magic, version, XOR key slot, flags, plain-text length and an FNV-1a checksum of the payload; the byte stream is base64-encoded as the file body because OpenFL's `FileReference` writes text on every platform this engine ships. Wrong magic, truncation, an unknown version, a reserved flag and a checksum mismatch each produce a specific message instead of a half-restore. `SEB1` files written by the old code are still readable.
- **New payload model** (`backend/BackupData`): every field of `FlxG.save.data` is stored as `haxe.Serializer` output - the same serializer `FlxSave` uses - so Maps, Int64, nested arrays and mod-added fields round-trip exactly. Score files are stored as raw bytes plus size and hash. Score paths are normalised and validated (no `..`, no absolute path, no drive letters, only `.json` under `.scores`). A field that cannot be serialized is skipped at export time with a log line, never at restore time.
- **All-or-nothing restore** (`backend/BackupUtil`): every value and every score blob is decoded and verified before anything is written; the current data is first captured to `./.backups/SeiunEngine_AutoBackup_<date>.SEB` (newest 5 kept), and any failure while writing rolls that copy back and says so - re-importing an old backup is no longer a one-way trip.
- **It reloads what it restored**: `ClientPrefs.loadPrefs()` (settings and `controls_v3` key binds), `Highscore.load()`, `Allscore.load()`, the new `Achievements.reload()` and `StoryMenuState.weekCompleted`, then `Language.load()`; the options screen resets itself so the restored language and settings are what is on screen.
- **Legacy `SEB1` backups are upgraded** on read: highscore maps are rebuilt as real `Map`s, `gameplaySettings` / `weekCompleted` as Maps, key binds lifted out of `clientPrefs`, score entries decoded and re-checked. A legacy restore merges into the current save instead of clearing it, because the old exporter never captured the fields it skipped.
- **New screen**: two cards (Backup / Restore), left-right / mouse / touch selection, a confirmation dialog that shows the file's date, engine version, save-field and score-file counts and size before anything is touched, per-phase status lines, and error dialogs that name the reason.

---

### November 22, 2026 — A backup that no longer eats your RAM

- **Why it used gigabytes**: the old pipeline kept several full copies of the whole backup in memory — every score file was base64-encoded into a string, the strings were joined into one giant JSON string, that string was packed into a container, and the container was encoded again. For a 23 MB score history (119 files in .scores) the export peaked at **1.7 – 2.1 GB**; that is the "backup uses a lot of memory" the player saw.
- **The export now streams** (BackupStream + HeaderSink): the JSON is hashed, XORed, base64-encoded and written to disk one chunk at a time. The header is reserved on disk and patched with the payload length and checksum at the end (real files are seekable on desktop and mobile). The same data now peaks at **around 90 MB**, in exactly the same file format.
- **Save first, then write**: FileDialogHandler.savePath() only asks for a destination and the exporter streams into it; a failure deletes the partial file instead of leaving something that looks like a backup. Android's SAF can only receive a finished string, so that path still builds one — but only one.
- **Import no longer reads the file into one string**: the container is decoded in 64 KB chunks (BackupFormat.readContainer), and a header that claims more data than the file can possibly hold is rejected before anything is allocated for it.
- **Restore**: the safety copy is streamed straight to ./.backups/ and read back from disk for a rollback, instead of keeping a second full copy in memory; decoding happens once and is cached, so the validate → apply pass no longer decodes the same tens of megabytes twice.
- **Fixed while testing it**: parsing key binds dropped -1 (FlxKey.NONE / FlxGamepadInputID.NONE), so every restored bind with an empty second slot came back one element short. It is kept as-is now — found by comparing a real save before and after a restore.

---

### November 27 – December 6, 2026 (0.2.2)

> This entry records what **actually landed** in the 0.2.2 cycle. The player-facing notes are in `release-notes/0.2.2.md` (finalised on 2026-12-06). The final state of the online pre-release stage (Pre-Online.1 → Pre-Online.3) lives in those notes and is not repeated here.

#### Version and documentation

- The version string is `0.2.2`: `Project.xml` and the server console's `ConsoleApi.VERSION`, plus the two `BuildInfo` comments that used the old string as an example and the symbols example path in `tools/README.md`. The protocol versions (`Protocol.VERSION` / `NETWORK_VERSION`) are untouched, so the online handshake is unaffected.
- New `release-notes/0.2.2.md`: the final state of all three online pre-releases consolidated into one regular-release announcement — online play appears in the notes as an official feature for the first time, written in its final shape only, with approaches that later commits overturned left out. The file carries an "unfinished" notice at the top and a progress list at the end, both to be removed before publishing. The notes deliberately quote no pre-release benchmark figures; an "At a glance" section states the direction instead, because those figures were measured on particular machines with particular charts and publishing them turns them into promises.
- The September 12 entry is retitled "0.2.2 online pre-release: the beginning": it records the crash work from just before the online port, which is not part of the release cycle, and its old "(0.2.2)" suffix would have collided with this entry.

#### Script engine 1.5.0 (hscript-seiun)

- **A compiled execution backend**: `hscript.Compiler` lowers the AST to closures instead of walking it node by node.
- **Call frames link the captured environment**: `Interp.locals` now means the current call frame only, and the environment captured when a function was created lives in `frameParent`; the engine's `PlayStateInterp.resolveRaw` switched to `getLocal` accordingly — reading `locals` directly would miss outer variables a closure captured.
- **Two runtime guards**: `maxCallDepth` and a loop-iteration budget turn stack overflows and infinite loops into catchable script errors instead of taking the process down.
- Also: a fast path for anonymous-object fields, scope tags on local writes, faster script-class instantiation; a differential compiled-vs-interpreted test suite and Measure / Cmp / Diff bench harnesses ship with it — 649 assertions across compiled, interpreter-only and linked-frame builds.

#### The C++ runtime (the hxcpp fork)

- GC finalisers are registered only for values with a non-trivial destructor: `Boxed` no longer attaches a finaliser to every boxed value.
- Buffer pointers use `Pointer()` / `data()` instead of `&a[0]` (which is undefined behaviour on an empty array).
- `hxcpp.n` was rebuilt from the updated build-tool sources, and CI workflows moved to Node 24 actions.

#### The boot screen (the engine's own mark)

- **The engine finally has a mark of its own.** The splash no longer flies in HaxeFlixel's artwork — that said "flixel", not "Seiun". The new mark is drawn from geometry at runtime: a hexagonal core, two counter-rotating arcs, a 56-segment progress ring and a four-point star at the centre. Nothing is read from disk, so it renders completely on a first Android launch before `assets/` has been extracted. The drawing lives in the new `backend/boot/BootArt.hx`: every shape is rasterised at 2x and downsampled, which is what gives strokes and arcs an anti-aliased edge (openfl has none at 1x); glows, star tiles and the vignette are generated at half resolution and stretched, because a glow has no detail worth paying for.
- **The intro, rebuilt.** Four light streaks (not four bitmap quadrants) launch from the screen corners on the jingle's first four notes and arrive together on the fifth, ringing out on impact. The mark then rises out of the way while `SEIUN ENGINE` arrives letter by letter, followed by the hairline, `RHYTHM ENGINE`, the version line and the corner chips. Any key, click or gamepad button skips the intro; the loading itself is never skipped.
- **Loading no longer competes with the animation** — the ugliest part of the old boot. The previous splash decoded one atlas per frame while the choreography played, and a 100–300 ms decode landed exactly on top of it: it looked like a frozen game, not like loading. The intro now does **no work at all**; the precache starts once the intro is over and the bar is already on screen, and a frame is left alone after any item that took more than 40 ms so stalls cannot stack.
- **The timeline runs on real time.** The old clock clamped every frame to 1/60 s, so a loaded machine turned the whole intro into slow motion. It now follows elapsed real time with two guards: a frame slower than 300 ms *pauses* the timeline instead of fast-forwarding past the arrival, and the jingle corrects the picture while the two clocks are already close (so audio can never yank the scene forward by a beat).
- **Warm-up frames and texture pre-warming.** The first frame after `create()` is the most expensive in the engine (shader compilation, first texture uploads, first present), so the timeline waits until the renderer has drawn two frames. During those frames every element is drawn at alpha 0.012 — flixel skips drawing at alpha 0, and a skipped sprite never uploads its texture, so twelve wordmark letters, three chips and the whole mark would all pay their first upload on the frame they become visible, which is the worst possible moment. Pre-warming moves those uploads before the clock starts.
- **The bar, rebuilt.** Rounded track with quarter ticks, violet-to-cyan fill, a glowing (breathing) head that follows real progress, a highlight sweeping the filled stretch, the localised task line (it dips and returns when the text changes), the percentage, and a mono line underneath showing the asset key being decoded right now (`atlas / logoBumpin`).
- **Corners and version.** Platform and word size top-right; the renderer that is actually drawing this frame bottom-left, using the `options/renderers/opengl.png` / `vulkan.png` white masks already in the repository, tinted with the brand colour (the name alone when the assets are not unpacked yet); engine version and build under the title (`v0.2.2 | c6263c1+`). The renderer chip is rebuilt whole when a Vulkan session takes the window over mid-boot, because that is the real state, not the saved preference. Its icon is scaled about its top-left corner on purpose: a centred origin shifts artwork by `origin × (1 − scale)` the moment it is scaled, which is what pushed the Vulkan mark off the screen at first.
- **The exit is choreographed.** At 100% the screen holds for 0.55 s with a "ready" pulse (the head flares, the mark swells slightly) before a 0.5 s fade, instead of cutting to black.
- **The stage watermark steps aside** while the boot shows its own version line, and returns for the menus (still governed by the player's setting).
- **Dev probes**: `SEIUN_BOOT_HOLD=<seconds>` / `SEIUN_BOOT_PROGRESS=<0..1>` freeze one frame of the boot for screenshots, and `SEIUN_BOOT_STATS=1` prints the splash's end time and its worst frame to stdout. Unset in every normal run.
- New `backend/boot/`: `BootArt` (procedural drawing), `BootEmblem` (the mark and its motion), `BootChip` (corner label), `BootInfo` (version / platform / renderer, all defensive). `BootBar` and `BootState` were rewritten; `CopyState`'s surface (`bar`, `rangeStart`, `rangeEnd`, `handOver`, `EXTRACT_PORTION`) is unchanged.

#### PsychUI: the radio lists drew nothing

- **What broke.** The Pre-Online.3 rewrite replaced the old `recycle()`-based radio construction with a manual pool, and only the pooled branch called `add()`. A freshly built `PsychUIRadioItem` therefore never entered the group's `members`: it lived in `radios`, widened the hit box and could even be clicked blind, but `FlxTypedGroup.draw()` never reached it. Every list built on the spot came up empty — the chart editor's "Save Chart As..." prompt (all eight format rows and the whole Key-count row), the difficulty pickers, the file picker and the chart converter.
- **The fix.** `_addNewRadio()` now adds the item in both branches (fresh and pooled) and positions it afterwards, so `radios` and `members` cannot disagree again.

#### The mobile pad in the chart editors

- **What was wrong.** The editor pads were laid out for gameplay, not for an editor margin. `LEFT_FULL` puts its right button at x = 207..339, i.e. 59 px inside the classic chart grid (which starts at x = 280), so the leftmost notes could not be tapped; the top action row covered the modern layout's info box (x = 1000..1220, y = 360..580) over its full 111 px height; and the `NEW_CHART_EDITOR` Q/E pair sat at `FlxG.width - 952` (x = 328 on a 1280 px canvas), on top of the cross' right button (an 11 px overlap that made one tap hit both) and off the left edge on anything narrower.
- **The new arrangement** (`editors/EditorPadLayout`): the same buttons with the same mappings, at the 60 % scale the online screens already use - a direction cross in the bottom-left corner whose right edge stays at x <= 256 (left of the classic grid and of the modern centred grid), the Q/E pair just above it, and the action block in the bottom-right corner. The same placement is valid for the Modern and the Classic editor layout, so switching layouts no longer needs a re-layout, and both the new and the legacy chart editor use it.
- **Also fixed by the same change**: the pad now draws on its own camera (the chart camera scrolls every frame, so the pad no longer rides on it), the bottom status line is lifted above the buttons instead of staying underneath them, and the "Press F1 for help" hint is hidden on touch (it was both unreachable and covered).

#### Renderer

- **No in-game switch**: the Renderer row is gone from the built-in `assets/preload/data/options/graphics.json`, and `backend.RendererChoice` gained `IN_GAME_PICKER = false`, making `offered()` return false on every platform, so a leftover save, a mod-supplied option file or a copy read from another storage volume cannot put the row back. 0.2.2 ships no picker anywhere, Windows included.

#### Settings

- **"Touch/Swipe Gestures" removed**: this was a `[TEST]` experiment — `FlxMouse` synthesised one wheel notch once a left-button drag had accumulated 15 px of movement, rate-limited to one per 80 ms, meant to give touchscreens a drag-to-scroll path. In practice every drag scrolled an extra notch and fought panel and editor drags, virtual-pad drags and list clicks; a wheel or a touchpad already covers scrolling. The option, its three-language strings, `ClientPrefs.touchSwipeEnabled`, the `Main` / `OptionsState` wiring and the 52-line patch in `FlxMouse.update()` are gone. The `touchSwipeEnabled` key in an old save is ignored, no migration needed, and the touch pad / hitbox behaviour is unchanged.

#### Streaming audio

- **Audio no longer decodes a whole track into RAM.** Ogg Vorbis and MP3 are decoded on a Lime feeder thread while they play, keeping only a 16 × 8192-frame OpenAL ring (≈512 KiB); the `AudioBuffer` holds no PCM. The bundled `freakyMenu.ogg` drops from 19.0 MiB resident to 0, and from 234 ms to 0–6 ms to load.
- **Identical to a full decode**: decoding still goes through the same libvorbis `ov_read` path; 39 blocks of 8192 frames (including after a seek) match the full-decode PCM byte for byte (maxdiff = 0), and the mixing, volume, pitch and pan paths are untouched.
- **Measured in game**: on the same bopeebo chart the working set after the song starts falls from 364.5 MB to 281.3 MB (−83 MB with four streams resident), and the audio load inside `generateSong` from 249 ms to 4 ms.
- Menu music, Inst and Voices stream by default; **the chart editors still full-decode** (their waveform renderer reads `AudioBuffer.data`), and the two copies coexist under `stream:`-prefixed cache keys. wav/m4a, and any ogg/mp3 the probe rejects, fall back to a full decode; MP3 no longer needs converting to WAV first.
- **Fixed the song-position jumps (drifting hit windows / audible stutter).** `AL_SAMPLE_OFFSET` is relative to the *start of the queue*, but the first implementation based it on the block that was playing, so every block that had finished but was not yet unqueued was counted twice: each time the mixer finished a block (8192 frames ≈ 186 ms), `music.time` jumped a block forward and fell back once the feeder unqueued it. Hit windows slid back and forth (misses), and the 20 ms drift check in `PlayState.stepHit` tripped, calling `resyncVocals()` every step to re-seek the Inst and both vocal streams — that is the stutter you could hear. The base is now the oldest queued block, and the reported value is clamped monotonic (only a seek or a loop wrap may go back). Measured on bopeebo, 24 s / 8594 queries: 63 round trips of +205.8 ms / −185.8 ms before, 0 after, residual p99 = 17 ms (the mixer period), and the feeder never let the queue run dry.
- New `docs/audio-streaming.md` covers the design, time/seek/loop semantics, the byte-for-byte comparison and the two bugs that shaped it.
- **Switch and build flag**: Audio settings gained **Streaming Audio** (on by default, stored in `ClientPrefs.streamingAudio`), gated in one place by `Paths.wantsStreaming()`. Turning it off makes the next song / menu track load full-decode and drops the cached music copies; `-DSEIUN_NO_STREAMING` builds the engine without the native path at all and hides the row.
- **Android static check**: confirmed that the `LIME_OPENAL` section in `Build.xml` compiles both new files on Android, that every Windows-only call sits behind `#ifdef _WIN32`, that `fopen` reaches the extracted assets under the storage root, and that a failed probe falls back to a full decode. No NDK was installed on this machine, so Android was not built or run; streaming files that live only inside the APK still needs an `AAssetManager` branch.

#### Gameplay: async judgement (judging by the key's own timestamp)

- **A hit is no longer judged against "this frame".** Logic runs at a fixed 60 Hz, `keysCheck()` runs inside a logic step, and key events are pumped by SDL and only read on the next logic step: one physical press therefore carried a random 0–16.7 ms delay (mean 8.3 ms) between going down and being judged, and that delay changed with the frame rate. **Async Judgement** judges the press against the SDL event's own timestamp (`SDL_KeyboardEvent.timestamp`, nanoseconds), moving the judged moment about half a logic step earlier (measured event lag: p50 8.9 ms, mean 10.1 ms, n = 281) and making it frame-rate independent.
- **The timestamp crosses four layers.** Lime's `KeyEvent` gained `timestamp` (C++ writes the Haxe `KeyEventInfo` through a `ValuePointer`, so both field orders have to match and new fields go last); `NativeApplication.handleKeyEvent()` publishes `Window.keyEventTimestampNs` around the dispatch; OpenFL's `KeyboardEvent` gained `inputTimestampNs`, filled by `Stage.__onKey()`. **The three-argument `Window.onKeyDown` signature is untouched** — the dispatch is synchronous, so a static field carries the value and no existing listener (engine or mod) has to change. The legacy SDL2 backend reports 0 on purpose: there `SDL_KeyboardEvent.timestamp` counts from `SDL_Init` while `System::GetTimer()` is the performance counter, so the domains do not line up and a wrong time is worse than none.
- **The judge clock is a phase-locked loop anchored on the audio clock's mean.** New `backend/JudgeClock`: one sample per frame of (`System.getTimer()`, `music.time`), residual folded back at 0.05, correction capped at 0.5 ms per sample (the published clock never jumps), and a hard re-anchor when the residual exceeds 100 ms or the sample gap exceeds 250 ms (seek / rate change / pause). It converges to the *mean* of the mixer-quantised staircase rather than its minimum, which keeps the player's calibrated `ratingOffset` valid — that quantisation is shared with the old path, and chasing the minimum would shift judgement another half mixer period (~8–11 ms) that nobody agreed to. Simulated against the measured 17 ms quantisation (mixer periods 6.8–23.2 ms, 30/60/144 logic fps, 40 s runs): judging error p99 ≤ 1.4 ms, versus 16.7 ms today, converging in 0.4–3.7 s. The clock stays idle for the first second of a song (the same window as `audioClockReady` in `keyPressed()`) and falls back to the old path there.
- **Off by default; the desktop keyboard and the touch controls both use it.** Gamepad and mouse clicks have no event timestamp of their own (`controls` only exposes merged state), so they keep the old path — `inputTimestampNs == 0` / `pressTimestampNs == 0` means "unknown". With the switch off, `keysCheck` / `keyPressed` / `keyPressBatch` behave exactly as before: the batch path's clock swap is gated on the new preference. The option's platform moved from `desktop` to the new `native` value (desktop + Android/iOS, HTML5 alone excluded), so the row now appears in the mobile settings page too.
- **The touch timestamp crosses five layers.** `SDL_TouchFingerEvent.timestamp` (nanoseconds on the same `SDL_GetTicksNS` clock `System::GetTimer()` reports) → lime `TouchEvent.timestamp` / `Touch.timestamp` → OpenFL `TouchEvent.inputTimestampNs` (filled by `Stage.__onTouch()`) → Flixel `FlxTouch.inputTimestampNs` → `FlxButton.pressTimestampNs` → `PlayState.mobileNotePressed()`. The 4K virtual pad and hitbox report their lane and time on press; the multi-key hitbox comes through `mobileKeyPressed(key, tickNs)`. The desktop mouse proxy, synthesised `KeyboardEvent`s (the SPACE/SHIFT extras) and the legacy SDL2 backend all stay 0, and judgement falls back to the frame exactly as before.
- **Per lane, the newer of the keyboard and touch stamps wins.** `takeAsyncPressTime()` consumes the touch stamp (`_touchPressTick`) and the keyboard stamp (`_asyncPressTick`), keeps the larger one and applies the same 100 ms window — so a stale stamp left by a press that `strumsBlocked` swallowed cannot hijack the next key, while a finger that just landed always wins. Multi-key lanes above 4K never enter the `Controls` poll, so the async block in `keysCheck` counts `_mobilePressQueue` lanes as pressed this frame; the `lastNoteAnimation` branch no longer degrades to frame time either.
- **Testing touch without a touchscreen.** Launching with `SEIUN_TOUCH_PROBE=1` makes lime set `SDL_HINT_MOUSE_TOUCH_EVENTS` when it creates the window (it is forced to 0 otherwise, see `SDLWindow.cpp`), so mouse input also produces finger events and the whole pipeline (including `FlxButton` and judgement) runs on an ordinary desktop. Measured (Tutorial, hitbox, synthesised fingers): `judge src=touch` ages 4.2–16.0 ms (keyboard in the same run: 3.5–20 ms) and `frameSong − asyncSong` 0–10 ms, i.e. the judged moment moves to when the finger landed; with the switch off the same clicks produce no `judge` line at all. A normal launch never sets the variable and behaves identically.
- **Limits.** An Android APK needs the new lime native library (`lime rebuild android` once) — without it the ndll has no `timestamp` field, touch times stay 0 and judgement falls back automatically. iOS shares the same SDL3 path but was not verified on a device in this version, and touch *release* times (the `osuTailJudgement` tail) still use the frame time: this version only covers presses.
- **Replays re-judge at the original press times.** Each frame's `FrameSave.pressTimes` stores the song position every lane was actually judged at (-999999 = no async press in that frame), and playback feeds it straight back (`replayApplyInput() → keyPressed(lane, pressTimes[lane])`), so even *which note* a press caught matches the recording instead of being recomputed ~9 ms late at the frame boundary. `StateRecord.asyncJudge` records how the run was judged but is **not restored** on playback: judgement no longer depends on it, and restoring it would only overwrite the player's setting. Older replays without `pressTimes` keep the frame-time behaviour, and the online protocol is unchanged.
- **All three screens state it.** Whether the run used async judgement is stored in the score details (index 31): the results screen gained an "Async Judge: ON / OFF" line next to the judgement-window line (replays report what the recording used, and an older replay recorded with the option on but without press times is labelled "frame time"); the FreePlay history details show the same row for scores that have it; and the in-game pause screen's replay card was reworked - it used to paste the recorded score entry under a "Song History" heading, and now lists what this replay actually does (judgement windows it restored, async judgement incl. whether press times exist, frame count, version) with the recorded result on the right. Also dropped the duplicate `ReplayDifficultyLock` and the no-longer-true "replay data is not necessarily accurate" note from `pause.json`.
- **Edges: key repeat and focus loss.** System auto-repeat sends `KEY_DOWN` without `KEY_UP`, filtered by "is this lane already down"; a lost focus never delivers the missing `KEY_UP`, so `DEACTIVATE` clears the held state and the pending timestamps.
- **Cost**: one `System.getTimer()` plus ~10 float operations per logic frame; O(1) per key event (one array write, one array read, one subtraction), no allocation, no Map, no per-note work; with the switch off it is one boolean test per frame.

#### GPU texture compression (BC7, load-time)

- **Images now reach VRAM as BC7 blocks (8 bit/px) instead of RGBA (32 bit/px), encoded once while the loading screen is up.** Measured in game: the boot preload drops from 121.5 MB to 40.2 MB of texture bytes, bopeebo from 296.6 MB to 75.0 MB, and behind-the-screen (a mod song, 103 textures) from 304.8 MB to 79.9 MB; the compressed payloads are 103.6 MB / 108.5 MB for 108.6 MP / 113.7 MP of source art.
- **The CPU copy is actually released, and the fix was not free.** `GfxMemory` already drops RGBA pixels after the upload; the first version of the compressed path accidentally kept them alive because the BC7 restore closure captured the whole encode job (including `source`, the full RGBA buffer). On bopeebo that pinned every compressed image's CPU copy: the hxcpp heap sat at 412 MB against 35 MB with compression off, and process private memory at 770 MB against 588 MB. The worker now clears `source` right after encoding, the closure captures only the block payload plus width/height, and finished jobs drop their graphic/bitmap references: same scene is 112 MB of heap (the 103.6 MB payload) and 472 MB private, i.e. below the RGBA path. The RGBA fallback never had this problem - it drops through the same `commitAll`/`dropCPU` path and measured 35 MB of heap.
- **No cache files.** The block payload lives in RAM and doubles as the restore source: a CPU-pixel drop re-decodes the blocks (`bc7decomp`), a context loss re-uploads them, and the source PNG is never decoded twice. A pixel mutation clears the compressed state and falls back to RGBA for that bitmap.
- **Load time grows by 0.3-1.3 s, gameplay pays nothing.** bopeebo goes 0.89 s to 2.13 s and behind-the-screen 1.29 s to 2.36 s (boot 4.5 s to 4.8-5.1 s). The worker overlaps the PNG decode; 10 encoder threads reach ~30-40 MP/s on a 6C/12T CPU (29.5 MP boot pass ~0.8-1.0 s, 79 MP bopeebo pass ~1.6 s). Fewer threads are *slower* overall (4 threads: 3.22 s; 6 threads: 2.59 s on bopeebo) because the flush starts waiting for the queue.
- **Only loading-screen work is compressed.** Everything created up to the end of `PlayState.create()` is compressed, including the precache list, countdown/HUD sprites and prefetched script images (a `GfxCompress.loadPhase` flag covers the fact that `generateSong()` already sets `startedCountdown` internally). Images created after the countdown deliberately stay RGBA - the `f2e973d` rule that mid-song image loads follow the stock path is preserved, so no compression work is ever added to gameplay.
- **Script/event images are prefetched during the load screen.** `GfxPrefetch` scans the loaded Lua/HScript sources and the chart event strings for image-looking literals, resolves them with `Paths.imagePath()`, and pre-loads them within a 128 MP / 4 s budget (16 MP batches). Prefetched graphics are pinned for the song so the 15 s cache purge cannot throw them away before their event fires; behind-the-screen: 13 scripts, 368 literals, 22 images / 27 MP, 408 ms, 12 of them actually used.
- **Quality is visually transparent.** BC7 uber1 + linear (RGB) weights on the engine's own art: 53.45-63.30 dB RGB PSNR, 50.30-59.64 dB RGBA, SSIM >= 0.99980, max channel error 17-161, over GF_assets, halloween_bg, BOYFRIEND, tankGround and a mod icon. Linear weights are also 2-3x faster than the default perceptual weights (7.8-12.3 MP/s single-thread) and score *higher*; uber3 is a no-op and uber4 buys < 0.3 dB, so uber1 is the default.
- **Restore correctness:** the payload is premultiplied BGRA in the same row order as the RGBA upload (no flip, edge-replicated 4x4 padding), so the compressed texture is a drop-in replacement for the old `texImage2D` path. The GPU probe checks `COMPRESSED_TEXTURE_FORMATS` for `GL_BC7` and the `EXT_texture_compression_bptc` extension; without support every bitmap keeps the old RGBA path.
- **The bespoke crop/repack/palette pipeline is gone.** `GfxAtlasCrop`, `GfxAtlasRepack`, `GfxPalette`, `GfxPaletteShader`, the palette probe state and the palette shader branch in `FlxDrawQuadsItem` are deleted. That pipeline's per-image scan/quantize work was the known mid-song hitch source; the new path does no per-pixel work during gameplay at all. `GfxState` keeps reporting the payoff as `compressedTextures=` / `compressedSavedMB=` / `compress=`.
- **Native support**: BC7 encode/decode lives in `lime` (`project/include/graphics/format/BC7Codec.h`, `project/src/graphics/format/BC7Codec.cpp`, vendored `bc7enc`/`bc7decomp`), exposed through `lime.utils.TexCodec`; OpenFL gained `BitmapData.setCompressedRGBA()/clearCompressed()`, `Context3D.createCompressedRectangleTexture()` and `RectangleTexture.uploadCompressedData()`. A `lime rebuild windows` is required before building the engine.
- **Platforms**: the pass only helps where the renderer samples a GL block-compressed texture. Windows and Linux desktop GL 4.2+ expose BC7, so it is active there; macOS caps at GL 4.1 and mobile GLES (Android/iOS) almost never exposes BPTC, so the probe keeps every texture on the RGBA path. The Vulkan renderer keeps its own RGBA texture table, so compression is skipped whenever that backend is active. The native codec cross-compiles for Android arm64-v8a and armeabi-v7a (NDK r21e), and a startup 4x4 encode/decode self-test disables the pass when the linked liblime predates the codec - an Android build that was not preceded by `lime rebuild android` therefore falls back to RGBA instead of failing every image. Android was not run on a device.
- **Knobs**: `FNF_GFX_COMPRESS=0` (off), `FNF_GFX_COMPRESS_LEVEL` (0-4), `FNF_GFX_COMPRESS_THREADS`, `FNF_GFX_COMPRESS_MIN`, `FNF_GFX_PREFETCH`, `FNF_GFX_PREFETCH_MAX_MP`, `FNF_GFX_PREFETCH_MAX_MS`; traces via `FNF_GFX_TRACE`, `FNF_GFX_COMPRESS_TRACE`, `FNF_GFX_PREFETCH_TRACE`. Windows/x64 is the only platform built and run; Android compiles the same native sources but was not tested on a device.

#### Cleanup

- **Text bench probe removed**: `source/states/TextBenchState.hx` and its untracked OpenFL half `.haxelib/openfl/git/src/openfl/_internal/RenderProf.hx` (plus `.haxelib/openfl/probe-backup-20261128/`) are gone. That half was never in the OpenFL repository, so a clean environment could not compile the engine; the text-pipeline numbers stay in `docs/text-pipeline.md` and `docs/data/textprof-bopeebo-botplay.csv`, reproduced by building a temporary harness as the doc describes.

---

### December 6, 2026 — Trace console rewritten: it prints again, and it no longer stalls state changes

#### Why it was thrown away

The old `source/mohong/TraceConsole.hx` had three defects that covered for each other. First, `start()` returned early when already running, and it cached "no console attached" at startup; allocating a console later from the options row hit that early return, the cached flag never refreshed, and `shouldEmitConsole()` stayed false forever - the option printed nothing at all. Second, the actual write, `WriteConsoleW`, ran on the calling thread, and a freshly allocated console has QuickEdit on: selecting a single character in it suspends that write until the selection is released, and state transitions are exactly where the log bursts are. Third, every line allocated three strings and formatted a timestamp on the producer, with no cap on the buffer.

Together those are the two symptoms people reported - "turning it on does nothing" and "it freezes when the state changes". So it was replaced, not patched.

#### The new three-layer shape

```
producer -> TraceRing (bounded, no I/O, token bucket, fold counter)
         -> TraceSinkWorker (one writer thread, bounded queue, watchdog) -> file / terminal sinks
         -> TraceOverlay (main thread, reads the ring, draws the panel)
```

- **Producers do zero I/O.** Each line costs a truncation check, a module-name cache hit and one slot write - no formatting, no output strings, no sinks. `mohong.TraceManager` is still the only entry point; `info/warn/error/debug` and the query/export API kept their signatures, so none of the ~340 call sites or the `haxe.Log.trace` hook moved.
- **One writer thread.** All sink I/O happens there. The queue holds 2048 entries and overwrites its oldest when full, so the game never waits for a log line; a blocking console write or a slow disk flush costs log lines, nothing else.
- **Watchdog.** A write or flush over 250 ms retires that sink for the session and names it in the panel's status line. If a sink blocks forever (a console paused by QuickEdit) the writer thread is lost but the game is not: the panel reports `writer silent Ns`.
- **Hard memory ceiling.** 4096 entries and 4 MB of characters; a message over 2048 characters is truncated with a note of how much was dropped.
- **Storm protection.** A capture token bucket of 3000 lines per 250 ms; the excess is only counted, and one `<suppressed N lines>` line is written when the storm ends, so a gap in the log is always explained.
- **Fold counter.** Identical lines within 2 s collapse into one row with an `xN` count, and folded lines never reach a sink - a line that spams 5000 times occupies one line in the file.

#### New in-game trace panel

It no longer depends on a Windows console window. The panel is a plain OpenFL sprite on `Lib.current`, a sibling of `LoadingScreen` and `SideUI`: not a state, not a substate, it does not pause the game and does not touch the audio clock. A state switch cannot rebuild it or wait for it. While closed it is completely idle - not visible, not in the frame loop, no listeners, no polling.

- Desktop: **F1** (can be turned off in Options), or the Options row. Mobile: the Options row, touch-drag scrolling, and search through the same hidden-TextField bridge `PsychUIInputText` uses, which raises the system keyboard.
- Follow/freeze, per-level filters (1-4), live text search (IME included), module filter (M), copy (Ctrl+C), clear (Ctrl+L), wheel and arrow-key scrolling.
- While open the panel owns `FlxG.keys` / `FlxG.mouse` and draws its own cursor (the contract `SideUI` established), resetting both on open and on close so the key that opened it is never left held for the game.
- The status line is a self-check: `FPS | lines/s | entries/4096 | KB | writer Nms | suppressed N | dropped N`, plus the name of any sink the watchdog retired.

#### Options and cleanup

- New rows: `Trace Panel` (an action row), `Trace Panel Hotkey`, `Trace Output to a Terminal`, `Trace Log File`, `Trace Minimum Level`. Both sinks default off - a shipped build writes nothing unless the player asks; crash reports still take the ring tail from memory and force a flush before the report is built.
- Removed `traceConsoleEnabled` (the two sink switches say the same thing more precisely) and its special case in `OptionLoader`; added `traceTerminal` / `traceLogFile` / `traceHotkey` and kept `traceConsoleLevel`.
- Added `Windows.disableQuickEdit()`: a console this process allocated no longer suspends writes on a text selection.
- Deleted `source/mohong/TraceConsole.hx` and the never-called `Windows.reopenConsole()`.

---

### December 6, 2026 — Streaming audio: one wake per block instead of two hundred per second, and no more channel rebuilds on seek

#### What it cost

The streaming path was already correct - same PCM as a full decode, same time source - but it bought that with work nobody needed. Four separate things:

- **The feeder polled.** `StreamSource` woke every 5 ms per stream, and each wake did three `alGetSourcei` calls (each one takes OpenAL's context lock) before decoding back up to a full ring. With Inst + three vocal tracks that is ~600 wakeups and ~1800 device-lock acquisitions per second, all for audio that only needs topping up once every 93-186 ms.
- **It kept polling after EOF.** The decoder reaches EOF about three seconds before playback does (the ring is full), and the old self-tuning loop read "the queue is shrinking" as "wake sooner": every song ended with ~3000 one-millisecond wakeups draining the ring.
- **The game thread and the decoder shared a lock.** `GetTimeMs()` took `queueMutex` and then called into OpenAL, while the feeder held the same mutex across `alSourceQueueBuffers` - also a call that takes the device lock. Two threads queueing behind each other, once per frame per stream.
- **Every block cost three OpenAL calls.** `AL_BUFFERS_QUEUED` was re-queried per block and each block was queued with its own `alSourceQueueBuffers`.

And the largest cost was not in Lime at all. `FlxSound.set_time()` / `pause()` / `resume()` were implemented as `cleanup()` + `startSound()`: destroy the `SoundChannel`, then `Sound.play()` a new one. For a fully decoded sound that is a new AL source, cheap. For a streamed buffer `SoundChannel.stop()` reaches `AudioSource.dispose()` - close the decoder, delete 32 AL buffers, join the feeder thread - and `Sound.play()` reopens the file, rebuilds the ring and spawns a new thread. So every drift resync (`PlayState.stepHit` fires `resyncVocals()` when the audio clock and the frame clock disagree by more than 20 ms) tore down and rebuilt up to four streams **on the game thread**. That is the frame-time spike, and the gap is the audible stutter.

#### Native side

- **Water-mark scheduling.** After each fill the feeder computes when one block will have been consumed (`queuedMs - (ring-1) x blockMs`, ~93 ms when full, 1 ms while catching up) and sleeps exactly that long. Paused, stopped or finished streams sleep on the condition variable with **zero** wakeups. After EOF it sleeps for the queued tail instead of polling it.
- **Batched queueing.** The feeder owns the ring bookkeeping, so a wake does exactly one `AL_BUFFERS_PROCESSED` and one `AL_SOURCE_STATE` query, then hands every decoded block over in a single `alSourceQueueBuffers` call.
- **Lock-free time.** `GetTimeMs()` reads a seqlock-published snapshot (queue head frame, depth, last played frame) and one `AL_SAMPLE_OFFSET`. The queue belongs to the feeder thread alone; the game thread never waits for the decoder and the decoder never waits for the game thread. A retry covers the case where a block is retired between the two reads, and the fallback is the last *reported* position, never the last retired block (which can be a whole ring behind).
- **Smaller blocks.** 4096 frames (93 ms) instead of 8192, 32 of them instead of 16: same 2.9 s / 512 KiB of slack, half the decode burst, at most four blocks decoded per wake.
- **Feeder thread priority** drops below normal (Windows `THREAD_PRIORITY_BELOW_NORMAL`, Linux/Android `nice(10)`, Apple `QOS_CLASS_UTILITY`) - decoding always yields to the game and the mixer, the ring is what makes it safe.
- **Seek prebuffer 3 -> 2 blocks**, so a seek silences the stream for ~1.5 ms instead of ~3 ms.
- **`SEIUN_STREAM_TRACE=1`** prints one line per released stream (`[stream] 12.1s blocks=130 wakes=109 (9.0/s) underruns=0`), which is how a field report about stutter can be answered without a profiler.

#### Engine side

- `FlxSound.set_time()` seeks the live channel (`_channel.position = time` -> `AudioSource.time` -> native seek) and only rebuilds when no lime source is behind the channel.
- `FlxSound.pause()` pauses the lime source and keeps the channel; `resume()` resumes it, seeking first only if the position was changed while paused.
- `playing` is now `_channel != null && !_paused`, so a kept channel still reads as paused to everything that asks.
- `resyncVocals()` therefore becomes four native seeks instead of four destroy/create cycles; `setSongTime()` and the editor's scrubbing get the same treatment. The existing `prebufferSongAudio()` / `pauseAudioSource()` / `seekAudioToZero()` workarounds keep working and simply stop being load-bearing.

#### Measured

A new `stream-sim` harness runs the real feeder thread and the real `dr_mp3` decoder against a simulated OpenAL device that consumes frames in real time, across five scenarios (playthrough, seek, pause/resume, loop, dispose) on a 12 s file. Same harness, only `StreamSource.cpp` swapped:

| | 5 ms polling | event driven |
|---|---|---|
| feeder wakes, 12 s song | 2088 | **108** |
| feeder wakes, whole suite | 5140 | **394** |
| OpenAL calls, whole suite | 15021 | **5728** |
| process CPU, whole suite | ~359 ms | **~156 ms** |

Both implementations pass every assertion (ring never runs dry, time monotonic and within ~10 ms of the mixer, FINISHED with the file length, seek/pause/loop/dispose correct), so this is the same behaviour for a fraction of the work.

#### Compatibility

`AudioBuffer`, `NativeAudioSource` and the CFFI surface are unchanged, the reported time keeps the same meaning (queue head + `AL_SAMPLE_OFFSET`, monotonic clamp included) and the PCM handed to OpenAL is still byte-identical to a full decode. A `lime rebuild windows -64 -release -Dlime-sdl3 -Dhxcpp_api_level=430 -DLIME_VULKAN` is required (the shipped `lime.ndll` here has been rebuilt), and the engine needs a normal rebuild for the `FlxSound` half. `docs/audio-streaming.md` has the full write-up, including the pitfalls (seqlock retry, EOF sleeping, why the offset is measured from the queue head).

---

### December 13 – 27, 2026 (v0.2.2 hotfix)

> This entry records everything that landed after v0.2.2 up to the 0.2.2 hotfix finalisation; the player-facing notes are in `release-notes/0.2.2hotfix.md` (finalised on 2026-12-27).

#### Sustains and receptors: align to the visible centre of the arrow frame

- **What was wrong**: a mod atlas may put the hold / hold end frame first (e.g. `GlitchNotesPBF.xml`, `ItsTurnNote.xml`). The old code derived sustain offsets from the atlas's first frame and used the `width` after `setGraphicSize` as the receptor arrow anchor, so the arrow and the sustain ended up half an arrow apart on screen.
- `Note.frameContentCenterX(FlxFrame)` returns the horizontal centre of the visible content of the current frame (trimmed frames already carry `frameX` / `frameY` in `offset`); `arrowFrameContentCenterX()` takes the first frame of the lane's `Scroll` arrow animation as the reference; `syncSustainFrameOffset()` aligns the sustain's visible centre to the arrow and writes only the geometric delta into `offsetX`, leaving the `offsetX` written by charts or Lua untouched.
- A non-pixel `holdend` no longer uses the old `offsetX += width / 2` / `-= width / 2` approximation and takes the alignment above; frame / texture reloads (`reloadNote` / `reload`), k changes, `setNoteData` reuse and editor graphic-size changes re-sync. Pixel stages keep the 0.6.3 offsets and `+30 * Note.getManiaScale(mania)`.
- `StrumNote` records the scaled `anchorWidth` / `anchorHeight` of the static arrow frame at load time (from `sourceSize`) and `alignToAnchor()` centres on that anchor, so switching between press / confirm frames of different sizes does not move the lane centre; `width` / `height` remain for layout and scripts. In non-pixel stages, switching to a `Scroll` arrow frame now calls `updateHitbox()` so the hitbox matches the frame size.

#### Week 7 "Ugh": cutscene music no longer replaces the instrumental

- **What was wrong**: `prebufferSongAudio()` hands `Paths.inst()` to `FlxG.sound.music` at load. The Week 7 tank cutscenes (`CutsceneHandler.music = 'DISTORTO'`) and Week 6 dialogue music (Lunchbox / LunchboxScary) call `FlxG.sound.playMusic()` again on the same shared `FlxSound` and replace its `_sound`. Stock 0.6.3 `startSong()` unconditionally calls `playMusic(Paths.inst(...))` again; this engine's prebuffer path only seeks and replays whatever `FlxG.sound.music` holds, so `songLength` came from DISTORTO's 21.75 seconds and the song ended early.
- `_prebufferedInst` remembers the `Sound` that was prebuffered; `hasPrebufferedInst()` compares it with `FlxG.sound.music._sound`; when it was replaced, `startSong()` calls `prebufferSongAudio()` again and then `resumeSongAudio()`.
- The 20 ms vocal resync check in `stepHit()` now also requires `!musicEnded`, so a finished sound is not realigned after the music has ended.

#### Sing animations: section altAnim applies only to the opponent

- The 0.2.2 script-allocation optimisation cached sing animation names in one "character slot × lane" table with one shared `_sharedAnimSuffix` for the whole section; GF and player hits therefore took the section `altAnim` suffix instead of each Note's own `animSuffix`.
- The cache is now "suffix × lane": `refreshLaneSingAnimCache()` builds one table for `''` and one for `'-alt'` (`lanes * 2`), and the key no longer includes the suffix; `getSingAnimCached(note, suffix)` accepts only those two suffixes and returns null for `customCharAnim` and any other suffix, so callers fall back to the original `getSingAnim(note) + ...` concatenation.
- Opponent hits take the section `altAnim` suffix (as in Psych 0.6.3); GF and player hits use `note.animSuffix`; the `_sharedAnimSuffix` bookkeeping in `sectionHit()` is removed.

#### fixedTimestep does not leak into menus

- PlayState keeps `FlxG.fixedTimestep = false` (its logic and update-driven mod callbacks rely on that contract; a fixed step would change LimoStage's fast car, onUpdate scripts and several per-frame counters), but `create()` now records the value it found and `destroy()` restores it, so menus no longer inherit `false`.

#### VSync graphics option

- `ClientPrefs.data.vsync` (off by default) is now in the Graphics settings; `applyVSyncPreference()` is the only place that pushes the preference to the window: `lime.ui.Window.setVSyncMode(ON / OFF)`, with ON mapping to GL swap interval 1 / Vulkan FIFO and OFF to 0 / an uncapped present mode.
- It is applied after `loadPrefs()`, when the checkbox toggles, and on `onRenderContextRestored`; when the window / context is not ready it returns false and retries for 30 frames on `onRender`; a failure only logs a Trace warning and never shows the checkbox as enabled. At boot the Vulkan path creates its first swapchain from the saved value via `runtime.vsync`; an explicit `--vulkan-vsync` still wins and is not overridden afterwards. Localised labels and descriptions (three languages) are added; Update / Draw Framerate are unaffected.

#### First-launch language follows the system

- **New installs only**: when the save has no `language` value yet (the first launch of a brand-new install), `ClientPrefs.loadPrefs()` starts from the device locale instead of the hardcoded `English`: `zh` / `zh-Hans` / `zh-CN` / `zh-SG` → `ChineseSimplified`, `zh-Hant` / `zh-TW` / `zh-HK` / `zh-MO` → `ChineseTraditional`, everything else → `English`. The mapping lives in the new `backend/SystemLanguage` and reads `lime.system.Locale.systemLocale`. The chosen value is written to `funkin.sol` immediately, so later launches and later changes of the device language never override it; only the options menu changes the language after that. Verified on an Android 12 device (existing `English` save stays English under a `zh-Hans-CN` system; a save-less launch writes `ChineseSimplified`, and the startup dialogs are Chinese).
- `SUtil.ensureAndroidLanguageLoaded()` uses the same detection, so the popups shown before `ClientPrefs` is loaded (the permission / error dialogs raised from `Main.new()`) also follow the system language on that first launch instead of falling back to English.

#### Video cutscenes aligned per compat mode

- `PlayState.startVideo(name, forMidSong, canSkip, loop, playOnLoad)` matches the 1.0.4 parameter list and dispatches on `CompatEngine`: 0.6.3 uses `vlc.MP4Handler` and ignores `canSkip` (ENTER / SPACE skips immediately); 0.7.3 uses the same handler and never skips; 1.0.4 uses the new `objects.VideoSprite` (canPause / inCutscene / playbackRate / onVideoEnd / GameOver hooks; with `canSkip=true`, holding accept for one second skips and shows the `FlxPieDial` ring).
- `Controls.pressed('accept' / 'back' / 'pause' / 'reset')` now reads the real PRESSED state (new `*-held` actions); the `ACCEPT` / `BACK` … getters remain JUST_PRESSED edges, so menu logic is unchanged; `Controls.instance` is wired.
- 1.0.4 Lua `startVideo` removes the old `videoCutscene` first and stores the return value; `videoCutscene` follows `playbackRate` and is cleaned up on death / leaving the state. `Modding.md` gains a "Video startVideo" three-mode section.

#### Health icons: any frame layout

- `loadIconGraphic()` measures the image before choosing a grid: a square single icon (150×150, 151×151, …) stays single-frame; a wide image is split into `round(width / height)` horizontal frames; a tall image is split into `round(height / width)` vertical stacked frames; the classic 150×150 frame centring is unchanged.
- `getAnimationFrames(count)`: 1 frame → `[0, 0, 0]`, 2 frames → `[0, 1, 0]`, 3+ frames → every frame, so PlayState writing `curFrame` 0 / 1 / 2 directly stays in range; Freeplay's third-face check is relaxed from `== 3` to `>= 3`; the online `loadIcon` and `changeIcon` share the same loader.

#### Desktop: Windows 11 title bar colours

- On top of the existing DWM 19 / 20 dark frame, `Windows.enableDarkMode()` now sets the caption background to `#0C1F27` and the title text to `#5AD7FA` through DWM attributes 35 / 36 on Windows 11 (COLORREF is 0x00BBGGRR); older Windows rejects those attributes and keeps the dark frame. Still a no-op off Windows.

#### Chart editor: events.json merge and cameras

- Before opening the editor from gameplay, `autoLoadEventsForEditor()` reads the song folder's `events.json` with the same lookup rules as runtime, merges it into `SONG.events` de-duplicated by "time + event name + value1 + value2", and marks the SONG with `__seiunEventsMerged`; `PlayState.generateSong()` stops re-reading events.json when that marker is present (otherwise a playtest fires everything twice); `Song.stripRuntimeFields()` strips the marker too; new `Song.loadEventsJson` and `Song.eventSubKey`.
- Several editor popup buttons used `tab_group.cameras` instead of `state.cameras` and ended up outside the visible camera; they now use the state camera.

#### Huge charts: lazy chartpack inflation and native folding

- **Lazy `ChartPack`**: `load()` no longer inflates every part's group stream up front; `ensureGroups()` inflates a single part on demand and `releaseGroups()` drops it after reading or when the reader moves to the next part; a parsed skeleton string is released immediately (`ChartReader` manages this with `ensureSkeleton()` / `releaseSkeleton()` / `releaseGroups()`). Inflating all 152 parts of bewilderment would take 57 GB; now only one part is held at a time.
- **Native chartpack folding**: `ChartNative.foldPacks()` decodes each pack's group stream directly; repeat groups are absorbed into a representative up to `MAX_REPRESENTED` and emitted in chunks beyond that; cyclic charts (chartparts returning to an earlier time) are stably sorted and collapsed on the native side; `PlayState` prefers this path for packed streams and keeps the Haxe / GhostCollapser path as the fallback.
- **`noteDensity` weighting**: a folded representative carries the number of original notes it stands for; per-note scoring, combo, health gain / loss, miss count, `totalPlayed`, accuracy and Botplay's `addOpponentHit()` all accumulate by that weight, so folding does not distort results. Botplay opponent hits never pass through `updateScore()`, so the score text is flushed once per frame.
- **Release after play**: once every note has been generated, `Song.releaseStreamInfo()` and `ChartPack.clearCache()` run; in `destroy()`, if this state still owns SONG and it is DOM-released, `Song.releaseAfterPlay()` drops the per-note skeleton (kept when going to the editor); the next `generateSong()` reloads through `__seiunReload`, so retry / returning from options still works.

#### chartpack tool: 7z streaming and 1/16 tick

- `pack-zip` / `pack-7z` are aliases (the archive type is detected from the file header): a 7z is listed with `7z l -slt -ba`, and each entry is decoded with `7z x -so` straight to stdout into the same scanner — tens of GB are never extracted to disk first; `7z.exe` is located via `--7z=PATH`, `CHARTPACK_7Z`, next to the script / exe / archive, PATH and common install locations.
- **1/16 tick**: `base = 60000 / bpm / 3072 / 16`, and the time mode is decided at the first non-empty note (the old version fell back to float for the whole file when it found no BPM in the first 64 KiB of the first sectionNotes), so more huge charts land on tick; `verify` / `verify-zip` / `verify-7z` gain a per-section 128-bit multiset digest (`--digest`, enabled automatically for very large charts).
- The UI accepts 7z input and the new options with Chinese / English strings; the README adds 7z, 1/16 tick, tuning data and limits; `chartpack-ui.exe`, `chartpack.mjs` and the portable zip are rebuilt.

#### Forked libraries

- **hxcpp** (`seiunengine-4.3.175`, [mohong2/hxcpp](https://github.com/mohong2/hxcpp)):
  - `194d331f` — Windows builds validate the PCH from a compiler signature and dependency stamps instead of rebuilding it whenever a source file recompiles, and add the missing transitive header dependencies; dependency timestamps are shared within one freshness scan (about 34k fewer stat calls), progress and diagnostics are colourised, and `hxcpp.n` is rebuilt from the updated tools.
  - `7febf56d` / `9889922f` — typed catches, `Std.isOfType`, `is` and casts check an enum value against its own enum (`HX_DO_ENUM_RTTI` now gives `_hx_isEnumValueOf`, and `CastPtr` / `TCanCast` go through `hx::IsInstanceOfType`); an enum with no registered class still takes any enum value. Fixes `openfl/libhxcpp#491` / `HaxeFoundation/haxe#12151`; the same commit fixes cppia JIT host-enum argument alignment.
  - `6fef3776` — byte-buffer helpers (`__hxcpp_memory_get_*` / `set_*`, `__hxcpp_string_of_bytes`) check the position against the array's own length and throw Index Out of Bounds, in compiled code and in cppia (interpreted and JIT).
  - `d4393d67` — boxing keeps `-0.0` instead of turning it into `0` (upstream #1476).
  - `a42a22d8` — `_hx_std_file_write` compares the length with what remains after the position, so a range whose position + length overflows the largest Int can no longer write past the buffer.
  - `32086455` — on forced (major) collections without `HXCPP_GC_MOVING`, Immix now calls `calcMoveOrder()` and `releaseEmptyGroups()` after sweeping, returning fully empty block groups to the OS; no object is moved (`HXCPP_VISIT_ALLOCS && !HXCPP_GC_MOVING`).

- **lime** (`master`, [mohong2/lime](https://github.com/mohong2/lime)):
  - `a82eb93` — runtime `Window.setVSyncMode(WindowVSyncMode)` with ON / OFF / ADAPTIVE, wired through NativeCFFI to the SDL2 / SDL3 windows and the Vulkan renderer. OpenGL verifies that the calling thread owns the window's current context, reads the swap interval back and reports false when the driver could not honour the mode; Vulkan validates surface present modes and rebuilds the swapchain (FIFO / MAILBOX / IMMEDIATE / FIFO_RELAXED), applying a request made during a frame at the next frame boundary. Other backends and windows without a native handle return false.
  - `82d571d` — only web asset URLs consume `AssetsMacro.cacheVersion()`; native targets no longer get a random value that changed `AssetCache.cpp` and invalidated the Haxe PCH on every build.

- **flixel** (`master`, [mohong2/flixel](https://github.com/mohong2/flixel)):
  - `06f5762` — the fixed-timestep catch-up budget is a 100 ms absolute cap (never below one step) and is no longer recalculated when `drawFramerate` changes. Under VSync, real `ENTER_FRAME` intervals longer than the draw target no longer discard the fixed steps they paid for; both update modes still share the same `ENTER_FRAME`.
  - `d62aa9d` — the sprite fast path accepts positive uniform scale, keeps the `scale == 1` branch unchanged, and submits scaled quads directly with the `drawComplex`-equivalent matrix and frame-sized culling.

- **flixel-addons** (`seiunengine`, [mohong2/flixel-addons](https://github.com/mohong2/flixel-addons)):
  - `a5efee0` — `FlxBackdrop` forwards blend, smoothing and shader to its quad batch, fixing `BlendMode` being ignored.
  - `ce678c7` — `FlxPieDial` accepts Psych 1.0.4's constructor order: a Bool in the sixth argument selects the legacy `(X, Y, Radius, Color, Frames, Clockwise, InnerRadius)` order, while `FlxPieDialShape` / null keeps the newer Shape signature.

- **openfl** (`master`, [mohong2/openfl](https://github.com/mohong2/openfl)):
  - `ff986199` — uniform values are cached per linked program across Shader instances, ShaderBuffer storage stays with `bufferSubData`, same-program shader rebinds are skipped, the graphics matrix is computed once per render, and only the used vertex range is uploaded.

- **hscript-seiun** (`master`, [mohong2/hscript-seiun](https://github.com/mohong2/hscript-seiun)):
  - `33cb8d8` — follow-ups to 1.5.0: owner-tagged depth-0 writes replace three `exists()` probes with one `map.set`; pattern bindings and named local function references are scope 1, so writing to a shadowing switch binding no longer reaches a same-named global; script-class `new` caches the base class's `getInstanceFields` skip set per class and uses `Interp(true)`; `Compiler.invalidate()` recurses into `EClass` field bodies for hot reload; docs fixed; 656 assertions in the default, no-compiled and link-captures builds.

#### Note visibility written on `unspawnNotes` survives spawning

- **What was wrong**: Psych 0.6.3 / 0.7.3 keep the actual `Note` objects in `unspawnNotes`, so a chart script that sets `visible = false` on a row hides that note for the whole song. This engine stores rows as `PreloadedChartNote` columns and rebuilds the `Note` in `Note.setupNoteData()`, which ended with `if(!mustPress) visible = ClientPrefs.data.opponentStrums; else if(!visible) visible = true;` and discarded the script's value; the off-screen culler also restored `visible = true` unconditionally when a note scrolled back into range. Charts that hide scripted character notes (the-uprising's `opponent4` / `opponent5` / `GF Sing`, dustin's `opponent2` / `opponent3` and several other songs) therefore showed every hidden note on the opponent lanes and played the opponent's sing animation for the ones marked `noAnimation`.
- `Note.setupNoteData()` now gives an explicit `chartNoteData.visible == false` precedence over both the opponent-notes preference and the default-visible rule; notes the script did not hide still follow `ClientPrefs.data.opponentStrums` / player-visible defaults.
- `Note.cullPrevVisible` records the visibility a note had when `PlayState.updateDaNote()` culled it off-screen, and the un-cull restores that value instead of `true`; `resetForReuse()` / `reinitForPool()` reset the field. Verified with `SEIUN_CHART_PROBE=the-uprising:the-uprising-hard:0:dustin`: the parked rows are `visible=false` in `onCreatePost`, spawned `opponent2` / `opponent3` / `opponent4` notes stay `visible=false` both off-screen and in range, `noAnimation` is still applied, and `opponentNoteHit` still fires for them.

#### Build and release

- **Build numbers match local builds**: every platform build job (Windows / Linux / macOS / Android / iOS) now uses `fetch-depth: 0`, so the build number lime derives from `git rev-list HEAD --count` no longer reads 1 on a shallow clone; Android previously rejected CI builds as a downgrade because their versionCode was lower than a local build's.
- **Per-platform hashes on the release page**: new `tools/release_hashes.py`; the release job reads each platform's `build.json` `git.commit` (adding `+` when dirty) and lists the boot-screen / watermark hash next to each entry in the `Artifacts` list; an older run without manifests falls back to the build run's commit with a warning, and differing hashes across platforms also warn. The iOS manifest `SeiunEngine-ios-device-buildinfo` is uploaded separately (not into the game zip or the symbols archive) so the IPA gets a hash too; `*-buildinfo` is excluded from zipping and symbol packaging. Both `build-all.yml` and `release.yml` carry these changes.
- **flxanimate 4.0.0 patch**: `setup/flxanimate_haxe425_patch` gains `FlxLayer.hx` and `SymbolParameters.hx` (Haxe 4.2.5 compatibility + lifetime of scratch mask / filter graphics): `Paths.purgeUnusedGraphics()` runs from PlayState every 15 s and destroys cached `FlxGraphic`s with `useCount <= 0`; the scratch graphics created through `FlxG.bitmap.add(...)` by `FlxLayer.updateBitmaps()` / `SymbolParameters.updateBitmaps()` have no sprite owner, so the purge destroyed them and rendering dereferenced an empty bitmap. The patch pins them with `useCount = 1`, releases the pin before replacing / destroying them, and treats a dead parent bitmap as a cache miss; `install_flxanimate.bat` copies the two files too.
- **README credits**: README / ZHREADME gain a Referenced Engines section listing Psych Engine (0.6.3 / 0.7.3 / 1.0.4), H-Slice, JS Engine, Funkin-Psych-Online, NovaFlare Engine, Codename Engine, FNF-PsychEngine-EK and Leather Engine, plus an engines line at the end of the credits list.
- **Issue forms and contribution guide**: issue forms reworked bilingually, requiring version / platform / steps / actual vs expected / text logs, adding Android and iOS targets and replacing the feature-request quiz with a rejected-features checklist; new `.github/CONTRIBUTING.md` (scope and AI / bulk-report rules); `config.yml` links the docs; `server/README.md` documents where `EMAIL_BLACKLIST` comes from.
- **Other**: the `hxcpp_safe` section of `Project.xml` adds `HXCPP_STACK_LINE`; `gitVersion.txt` and `Project.xml` move to `0.2.2hotfix`; three unused images under `assets/secrets` are removed; new `CONTEXT.md` records the release vocabulary (formal release / Pre-Online / Alpha pre-release / hotfix / Release Notes / Full Changelog). Formal releases from `build-all.yml` and `release.yml` now append the Full Changelog compare link (previous formal release tag → this version) between the announcement and Build Info; `custom_notes` releases get it as well, Alpha pre-releases stay as they are.

#### Render thread (OpenGL + Vulkan)

- **New Graphics option「渲染线程 / Render Thread」** (Graphics page, below VSync, `renderThread` bool, **off by default**, takes effect on the **next launch**; desktop Windows/Linux/macOS + Android only, hidden on iOS/HTML5). Switching it writes the preference immediately and mirrors it into `<applicationStorageDirectory>/renderThread.txt`, which lime reads before the window exists. Description text: "把渲染的提交与上屏放到独立线程（OpenGL 走命令录制/回放，Vulkan 走队列提交线程），减轻主线程卡顿。更改在下一次启动游戏时生效；如果上一次启动在渲染线程就绪前中止，会自动关闭。"
- **OpenGL**: ported `Lv233-Haxe/Lime-Vulkan`'s Haxe command recorder/replayer (`lime.graphics.render.GLRecorder / GLReplayer / GLRenderThread / GLCommandBuffer / GLFrame / GLSyncRequest`) into the lime fork. The game thread records GL commands, a dedicated thread replays them into the real context and swaps buffers; 3 frame slots, synchronous calls round-trip through `invokeSync`, `readPixels` drains the frame first. The recorder is installed while the window is built but the thread only takes the context after the game calls `GLRenderThread.arm()` — `backend.RenderThread.startup()` arms it for an OpenGL session and calls `cancel()` when this launch is going to Vulkan, so the context is never moved mid-frame and Vulkan's `releaseOpenGL()` still sees the context on the game thread. No `render` hook changes were needed in OpenFL/flixel.
- **SDL3 backend**: `Window::ContextRelease()` + `lime_window_context_release` CFFI (per-thread `SDL_GL_MakeCurrent(window, NULL)`), vsync changes routed to the render thread (`SET_VSYNC` sync op), `GL.__setGLContext` / `RenderContext.__setGLContext` hooks and `lime_gl_object_deregister_by_id` for the in-stream deletes.
- **Vulkan (`seiun.vulkan`)**: a native submit thread now runs `vkQueueSubmit`/`vkQueuePresentKHR`; recording, `vkAcquireNextImageKHR`, `vkWaitForFences` and all per-slot CPU state stay on the game thread. Queue, swapchain and `vkDeviceWaitIdle` host access is serialised through one recursive mutex; present results (out-of-date / suboptimal / failure) are handled at the next frame boundary on the game thread. `lime_vulkan_set_submit_thread(int)` + `VkExtern.setSubmitThread` expose the switch; the same `renderThread.txt` gates it. GL recorder is skipped for Vulkan sessions (see arm/cancel above).
- **Self-healing**: an attempt marker `<applicationStorageDirectory>/renderThread-attempt.txt` is written before the thread takes over and removed after 300 replayed frames (GL) / 300 committed frames (Vulkan) or on a clean exit. If it is still there on the next launch, lime forces the single-threaded path, rewrites `renderThread.txt` to `off`, and the game puts `ClientPrefs.renderThread` back to false and shows the「渲染线程」warning dialog (same pattern as the Vulkan renderer's attempt marker). `--no-render-thread` on the command line is the highest-priority escape hatch.
- **Diagnostics**: `<applicationStorageDirectory>/renderThread.log` records install/cancel/arm/commit/recovery, Vulkan submit-thread enable/commit and any thread error (the release build has no console). `SEIUN_LAB_RENDER_THREAD=1/0` in the environment overrides the pref for one session (lab-only, like the other `SEIUN_LAB_*` overrides).
- **Verified on Windows (RTX 4060, 0.2.2hotfix build 412)**: render thread off (OpenGL baseline), on + OpenGL (title → main menu → Freeplay, 5619–9708 frames replayed, clean stop), on + Vulkan (title screen through the submit thread, 300-frame commit, mailbox present), Vulkan off + thread off, `--no-render-thread`, marker recovery dialog, stale-file vs saved-pref sync, minimize/restore on OpenGL. Known pre-existing issue (reproduced with the thread off too, not introduced here): Vulkan minimize → restore currently ends in a Vulkan fallback dialog (`lime_vulkan_batch_begin/batch_end` swapchain error).
---

### January 1, 2027 — Mod script hot paths: stop paying per frame for what changes once

#### What the baseline showed (Maxwell mod, measured)

The user report was that Maxwell (`mods/Maxwell`, `data/maxwell/zCameraFix.lua`) keeps writing to three cameras every frame, process memory rises and falls, and the frame rate follows. A baseline harness (`temp/script-perf/BASELINE.md`, `bench.lua`, six runs on the pre-change exe, same machine and save) measured the script side to a per-call level before touching anything:

- `zCameraFix.lua` issues **75 Lua→engine callbacks per frame** (3 cameras × 25 properties), not ~30: `getProperty` on `zoom`/`angle`/`x`/`y`/`width`/`height`/`scaleX`/`scaleY`/`canvas.x`/`canvas.__transform.*`/`flashSprite.*`/`_flashOffset.*`, plus `setProperty` on the canvas matrix and flash fields. Its per-frame replica cost **127 µs/frame** (1.7 µs/call).
- `titlestuff.lua` sets `setPropertyFromClass('lime.app.Application', 'current.window.title', ...)` every frame; a same-string write cost **300 µs per call** (275–315 µs), because it reaches the native `SetWindowTitle`. That single line was ~69 % of all script API cost per frame.
- Total direct script API cost in Maxwell: **≈438 µs/frame** (zCameraFix 127 + titlestuff 303 + goofy 4.6 + timeBar 1.2 + healthCounter 2.2), 15.3 % of the 2.878 ms frame that the save's 360 FPS cap produced (≈347 FPS actual), 2.6 % of a 60 FPS frame.
- Lua heap (`collectgarbage('count')`) swung only 0.23–0.31 MB while process PrivateMemory swung 75–108 MB — the memory rise/fall is not the Lua state or the script's short-lived allocations; it survives this change (see below).

#### Lua script layer

- **`source/script/lua/FunkinLua.hx`**
  - `splitPropertyPath()`: property paths are split once and cached (read-only, 2048-entry bound). `getProperty`/`setProperty`/`*FromGroup`/`*FromClass`/object helpers and the group get/set helpers all use it; a path with no `.` skips the split entirely, and `getVarInArray`/`setVarInArray`/`new_setVarInArray` only allocate a `split('[')` array when the name actually contains `[`. Before, every property call allocated one array for the dots plus one per segment for the brackets.
  - `resolveScriptClass()`: `Type.resolveClass` is cached after `classPathMap` alias expansion (classes never unload), so per-frame `getPropertyFromClass('flixel.FlxG', ...)` no longer resolves the class name on every call.
  - `getObjectDirectly()` no longer re-checks the state variables map through `getLuaObject()` (it was just checked); `getVarInArrayOutsideStateVars()` is the matching fast path after the root lookup, keeping the `[index]` and ChartNotes branches intact.
  - `getTextObject()` reads `PlayState`'s field once instead of twice (null test and return each called `Reflect.getProperty`).
  - `setVarInArray()`: writing `lime.ui.Window.title` is skipped when the new string equals the current title — the script-visible result is the same string, and no native window call is made. Any different value still goes through the original `Reflect.setProperty`.
  - All 0.6.3 / 0.7.3 / 1.0.4 branches, fallbacks, error paths and the state-variable shadowing rules are untouched; three parallel edits only removed duplicated lookups/allocations.
- **linc_luajit binding (`.haxelib/linc_luajit/git`, this project's own Lua binding repository)** — first landed as an engine shadow module `source/llua/Lua.hx`; at the user's request the shadow was removed and the same code now lives in the binding itself, together with the second-round native changes listed below:
  - the per-call Lua `stateId()` lookup (four C API calls: `lua_getfield`/`isnumber`/`tointeger`/`pop`, plus `byState.get`) is replaced by a cache keyed by the raw `lua_State*` (compared as `cpp::Reference<lua_State>.ptr`, avoiding the `PointerData` boxing of Haxe `==`); the cache has eight slots (four in the first round, eight in the second so the five per-frame Maxwell scripts no longer rotate through it). `forget_state()` clears the whole cache, so a closed state's address cannot be reused by a new state; coroutine threads are cached separately by their own pointer after a slow-path lookup.
  - `callback_handler()` no longer builds an `Array<Dynamic>` or calls `Reflect.callMethod` for the common case: it calls the closure's generated `__run` through `Dynamic::operator()` with the closure's declared argument count (`__ArgCount()`, 0–5 args), padding missing optional arguments with null and still converting (then discarding) surplus Lua arguments so conversion side effects (`luaL_ref`, trace) are preserved. More than five arguments or a non-closure keeps the old pooled-array + `Reflect.callMethod` path.
  - nil/bool/number/string argument conversion is inlined (table/function still falls back to `Convert.fromLua`), return values are pushed by `Dynamic::__GetType()` instead of `Type.typeof`, and `StringMap.get` is replaced by the same `__string_hash_get` the std method calls. `String` callback values keep the original `Reflect.callMethod` path and its exact `Invalid object` error.

#### Engine-side script writes and Flixel

- flixel fork (`.haxelib/flixel/git`, five local commits on top of `d62aa9d0`):
  - `102775fd` — in `FLX_DRAW_QUADS` mode (openfl ≥ 8, what this build uses) drop the per-quad `hasRGBMultipliers()`/`hasRGBAOffsets()` classification that `FlxDrawQuadsItem` never reads; inline `FlxDrawBaseItem.blendToInt()`.
  - `6474d0b8` — stop calling `reset()` a second time when popping a pooled draw item in `startQuadBatch()`/`getNewDrawTrianglesItem()`; `clearDrawStack()` already reset it before storing.
  - `c230d61e` — `FlxCamera.updateScroll()` returns immediately when all four scroll bounds are null (PlayState's three cameras), and the bounded branch uses plain `Float` comparisons instead of boxed `Null<Float>` + `FlxMath.bound`.
  - `e331fbf0` — `updateScrollRect()` no longer reads OpenFL's `scrollRect` getter (which `clone()`s a Rectangle on every camera zoom/scale update); FlxCamera keeps `_scrollRectBounds` and edits that instead, values written unchanged.
  - `cabe70c4` — `FlxSprite.getScreenBounds()` computes the scaled origin in two floats and returns directly when `angle == 0` instead of borrowing/returning a pooled `FlxPoint` and calling `getRotatedBounds()` (which is a no-op for unrotated sprites).
- These are all equivalence-preserving per `temp/script-perf/flixel-notes.md`; nothing was pushed to the fork.

#### Measured after round 1 (same harness, three runs per group)

Default group (save: 360 FPS target, vsync off, render thread on): mean frame 2.878 → 2.795 ms, **347.4 → 357.8 FPS** (now at the 360 cap), p99 6 → 4 ms, worst frame 24 → 14 ms, >16.7 ms frames 3 → 0 (median), **all-thread CPU per frame 3.116 → 2.281 ms (-26.8 %)**. 60 FPS group: p95 18 → 17 ms, p99 19/18 → 18 ms, worst 42 → 21 ms, no >33.4 ms frame.

Microbenchmarks (median of three; ns per call, default group): `getProperty('camHUD.canvas.__transform.a')` 1.9 µs → 0.9 µs; `setProperty` same path 2.1 → 0.95 µs; `getPropertyFromClass('flixel.FlxG', ...)` 1.4–1.5 → 0.5–0.65 µs; `getPropertyFromGroup` 1.2 → 0.6 µs; `setTextString` same value 0.85 → 0.35 µs; **window title same value 300 µs → 0.9 µs**; updateCam replica 1.7 µs/call → 0.806 µs/call (**≈127 → ≈60 µs/frame**). Together Maxwell's script API cost goes **≈438 → ≈66 µs/frame (-85 %)**.

Process memory: WorkingSet amplitude 75–77 MB before / 74–79 MB after, PrivateMemory 80–83 MB before / 83–85 MB after (60 FPS group 95–108 MB / 90–106 MB). The large private-memory sawtooth is therefore not caused by these script paths and remains an engine/GC/resource-cache question (the Lua heap only accounts for 0.23–0.31 MB).

#### Second round — move the bridge into linc_luajit and inline the remaining wrapper layers (same day)

The first round left `source/llua/Lua.hx` as an engine shadow module. The linc_luajit checkout under `.haxelib/linc_luajit/git` is this project's own repository (https://github.com/mohong2/linc_luajit-rewriten), so the shadow was removed and its code was moved into `.haxelib/linc_luajit/git/source/llua/Lua.hx`; the engine commit now only deletes `source/llua/Lua.hx`. While there, the remaining per-call wrapper cost was attacked on both sides of the Lua boundary.

- **linc_luajit native callback (`project/src/linc_lua.cpp`)**: `luaCallback` used to run `::String(lua_tostring(l, lua_upvalueindex(1)))` on every callback — a GC string allocation, strlen, UTF-8 scan and a fresh string hash for the `StringMap` lookup of the callback name. `add_callback_function` now makes the name permanent once with `::String::createPermanent` (deduplicated by content in hxcpp's rooted permanent-string set) and stores the small `::String` view in a Lua userdata upvalue; the hot path only dereferences it, and the baked hash makes the `__string_hash_get` lookup cheaper too. (Upvalue 1 of these callbacks is now a userdata instead of the name string; only `luaCallback` reads it.)
- **linc_luajit `Convert.hx`**: `toLua` and all nested conversions take a cpp scalar fast path through `Dynamic::__GetType()` (`null`/int/float/bool/string) instead of `Type.typeof` + `ValueType.TClass` enum allocation; `arrayToLua` uses `lua_rawseti`; `StringMap` → Lua table converts with one `__string_hash_keys` + `__string_hash_get` per key instead of two map iterators; `objectToLua` calls `Reflect.fields` once and reads/writes fields directly; Lua table → Haxe array/object no longer allocates 2–3 closures per table. `fromLua` is unchanged (the new `fromLuaFast` only inlines its six common branches for table elements). `LuaCallback.call` no longer allocates an empty array for zero-argument calls.
- **linc_luajit error path**: `linc::lual::error` passed script error text as `luaL_error`'s printf format string; it now formats it as `%s` (a `%` in a callback error message used to be mis-parsed / read a bogus vararg).
- **Engine script API wrappers (`source/script/lua/FunkinLua.hx`, `source/Int64Util.hx`, `source/backend/CompatEngine.hx`)**: inline the same hxcpp/std calls the Haxe wrappers made — `StringMap.get/exists` via `__string_hash_get/__string_hash_exists`, `Reflect.getProperty/setProperty` via `__Field/__SetField(..., paccAlways)`, `Std.isOfType` via `__instanceof`, `Type.typeof(v) == TInt` via `__GetType() == 0xFF`, the group Map check via `__GetClass()` compared with the four Map classes — and mark `splitPropertyPath`, `resolveScriptClass`, `getPropertyLoop`, `getStateVars`, `getInstance`, `getTargetInstance`, `Int64Util.toScript` and the `CompatEngine` predicates (`current/is063/is073/is104/isModern/compatMode/stopOnPreHitStop`) `inline` (Haxe still emits the named methods, so reflection/HScript callers keep working).
- **Engine call-path cleanups**: `Int64Util.toScript` only inspects `__GetType() == vtInt64(9)` (the only tag whose old `Type.typeof` landed in the `TClass` branch and made `Int64.isInt64` true) instead of calling `Type.typeof` on every property read; `getVarInArray` merges the `exists`+`get` pair into one lookup when a null value keeps the old fall-through; `getObjectDirectly` merges the variables lookup and folds the old `getVarInArrayOutsideStateVars` helper in place; `getPropertyFromGroup`/`setPropertyFromGroup` skip the first `Reflect.getProperty` when the object path contains a dot (its result was overwritten); `callMethodFromClass`/`createInstance` reuse the class-resolution cache (same lookup order and `objects.Character` normalisation); `callMethodFromObject` reuses the path-split cache; `callInner` pushes/reads scalar callback arguments inline and caches the fixed lifecycle-callback name set.
- **Measured after the second round** (same harness, three runs per group; run build SHA256 `980D8E…`): default group mean frame 2.795 → 2.782 ms, **357.8 → 359.5 FPS**, p95 4 → 3 ms, p99 4 → 4 ms, worst frame 14 → 8 ms, **all-thread CPU per frame 2.281 → 2.099 ms** (baseline 3.116). 60 FPS group unchanged as expected (60.000 FPS, p99 18 ms, worst 21 ms).
- **Microbenchmarks** (median of three, default group): deep `getProperty` 0.9 → 0.4 µs; deep `setProperty` 0.95 → 0.55 µs; `getPropertyFromClass` 0.65 → 0.35 µs; `getPropertyFromGroup` 0.6 → 0.4 µs; `setPropertyFromGroup` 0.75 → 0.6 µs; `setTextString` same value 0.35 → 0.25 µs; window title same value 0.9 → 0.65 µs; `getSongPosition` 0.15 → 0.1 µs; updateCam replica 0.806 → 0.467 µs/call (**≈60 → ≈35 µs/frame**). Together Maxwell's direct script API cost is estimated at **≈438 µs/frame at baseline → ≈66 µs after round 1 → ≈39 µs after round 2** (≈ -91 % overall; the replica is a direct measurement of the largest script, the rest are per-call microbenchmarks).
- **Final build**: the warning-cleanup rebuild (MSVC C4291 pragma around the placement new in `linc_lua.cpp`, no code change) is SHA256 `536B0EDB36249E55275FD269A9455FB1BC64CD3791BEB03F3C76D89F8109AFB3`; semantics 35/35 identical to baseline and one confirmation run measured 2.788 ms / 358.6 FPS (within run-to-run noise of the three measured runs).
- **Verification**: `haxelib run lime build windows -64 --haxeflag="--no-output"` exit 0; full build exit 0 (1m58s measured build, 1m00s incremental final); generated `obj/src/llua/Lua_helper.cpp` now comes from `.haxelib/linc_luajit/git/source/llua/Lua.hx` (8 `cachedState` slots, `__ArgCount`, `__string_hash_get`); `semantics-baseline.txt`, `semantics-after.txt`, `semantics-round2.txt` and `semantics-final.txt` are all line-for-line identical; `script_log.txt` has no error lines. Details: `temp/script-perf/linc-round2-notes.md`, `api-notes.md`, `linc-extra-notes.md`.

#### Verification

- `haxelib run lime build windows -64 --haxeflag="--no-output"` → exit 0; full `haxelib run lime build windows -64` → exit 0 (3m02s). The generated `obj/src/llua/Lua_helper.cpp` contains the bridge code (`__ArgCount`, `__string_hash_get`, cached state slots; after the second round it is compiled from `.haxelib/linc_luajit/git/source/llua/Lua.hx`).
- Semantic regression (`temp/script-perf/lead_semantics.lua`, 35 edge cases covering single/deep paths, `[index]`, group/class access, aliases, `allowMaps`, window title same-value, unknown fields and missing objects) is **line-for-line identical** between baseline and after (`semantics-baseline.txt` vs `semantics-after.txt`); `script_log.txt` has no error lines in either run.
- Harness and raw data: `temp/script-perf/BASELINE.md`, `AFTER.md`, `baseline-data/`, `run-bench.ps1`, `bench.lua`, `lead_semantics.lua`; flixel details in `flixel-notes.md`, bridge details in `lua-bridge-notes.md`, second-round details in `linc-round2-notes.md`, `api-notes.md` and `linc-extra-notes.md` (all under the git-ignored `temp/`).

---

### January 1–2, 2027 — FlxText bitmap reuse, opt-in profiler, and the flixel 5.5 / 5.6.1 script API

Three independent changes in the engine's flixel / OpenFL forks: the text renderer no longer reallocates its bitmap when a text changes size, the measurement tools that found that problem are now part of the tree behind a compile-time switch, and the script-visible API of flixel 5.5.0 / 5.6.1 — what Psych Engine 0.7.3 and 1.0.4 mods call — is available on the 4.11-based fork. All numbers below come from the same workload before and after: Maxwell (normal), botplay, 360 FPS cap, render thread on, same save.

#### FlxText: reuse the text bitmap instead of reallocating it on every rebuild

- **What it cost.** `FlxText.regenGraphic()` allocated a new `BitmapData` whenever the raster's pixel size changed, and with it a new `FlxGraphic`, GPU texture and `FlxGraphicsShader`, since all three live and die with the graphic. Any text whose width changes on every rebuild — a score, a percentage, a timer — paid for all three on every frame. In the measured song a single mod text that rewrites a percentage each frame (twelve decimal places, so a different width almost every time) cost **0.34 ms per frame** in `FlxText.draw()` plus **about 0.2 ms** in the render pass for the new shader's first-time setup, and produced **about 32 KB of large-object garbage per frame** (roughly 11 MB/s) — 22 % of the game loop's busy time and nearly all of its large-object allocation.
- **What changed** (`text/FlxText.hx`). The private bitmap is allocated on a 64 x 16 grid and kept for as long as the new raster still fits; only the frame — the part of the bitmap that is shown — follows the text. `width`, `height`, `frameWidth` and `frameHeight` keep their exact meaning; the bitmap itself only ever grows, and a new texture and shader are created only when it no longer fits. A transparent border colour keeps the exact-size bitmap, because that path clones the whole bitmap for its border pass.
- **Page stamping and `stampOnAtlas()` stay safe.** A bitmap that is not the text's own is never drawn into, and both paths copy the frame region only (`FlxTextPage.blit()` takes an optional source rectangle). Incremental (dirty-rectangle) rebuilds keep working.
- **Antialiased edges are unchanged.** Textures are sampled with clamp-to-edge, so on an exact-size bitmap a bilinear sample that reaches past the frame gets the edge pixel again. The frame's right and bottom edge is therefore repeated 2 px into the spare area of the bucket, which makes the larger bitmap sample exactly like an exact-size one.
- **The frame rectangle is owned by the frame and edited in place.** A pooled (weak) `FlxRect` is returned to the pool by the next `FlxFrame.copyTo()` and can later be handed out again and overwritten while `frameWidth` / `frameHeight` still look right; the symptom of that was a text that was intermittently clipped after a resize.

#### Opt-in measurement tools

- **`FlxFrameProf`** (`flixel.system`) records, per frame, the wall time of every `FlxGame` update and draw phase, of the two OpenFL phases that follow the ENTER_FRAME handler (`Stage.__update` and the render), the quads and draw calls submitted, and the large-object heap delta of each phase — one CSV row per frame plus a summary file. **`FlxTextProf`** records every text rebuild (layout, raster and stamp time, reallocations).
- Both are compiled in only with `-D SEIUN_PROF`: the class files and every hook in `FlxGame`, `FlxDrawQuadsItem` (fork and engine shadow), `FlxText` and OpenFL's `Stage`. A normal build contains no profiler class, no hook and no clock read. A profiler build still records only when `SEIUN_FRAME_PROF=1` / `SEIUN_TEXT_PROF=1` is set at runtime, so an instrumented binary is idle by default. `Project.xml` documents the switch.

#### Script-visible API compatibility with Psych Engine 0.7.3 / 1.0.4 (flixel 5.5.0 / 5.6.1, OpenFL 9.3)

Mods written for 0.7.3 and 1.0.4 call flixel 5.x members that the 4.11-based fork did not have, or had only on the `FlxVector` abstract, which script reflection cannot reach. Everything below is additive — existing defaults and behaviour are unchanged — and every new member is a plain public, non-inline member, so Lua and HScript reflection (`getProperty` / `setProperty` / `createInstance`) reach it. Ported from flixel 5.6.1, which is a superset of 5.5.0.

- **`FlxPoint`**: the 5.6.1 vector API is on the class itself — `dx/dy/rx/ry/lx/ly`, `length/lengthSquared/degrees/radians` (settable), `scale(x, ?y)`, `scalePoint/scaleNew/addNew/subtractNew/clone`, `dot/dotProduct/dotProdWithNormalizing`, `crossProductLength`, `isPerpendicular/isParallel`, `isZero/zero/normalize/isNormalized/truncate/isValid`, `rotateByRadians/Degrees`, `rotateWithTrig`, `setPolarRadians/Degrees`, `pivotRadians/Degrees`, `radiansTo/From`, `degreesTo/From`, `radiansBetween/degreesBetween`, `rightNormal/leftNormal`, `negate/negateNew`, `projectTo/projectToNormalized`, `perpProduct`, `ratio`, `findIntersection/findIntersectionInBounds`, `sign`, `dist/distSquared`, `bounce/bounceWithFriction`, `EPSILON/EPSILON_SQUARED`. `FlxVector.hx` is untouched (its abstract still shadows the class for typed code) and no operators were added.
- **`FlxAngle`**: `radiansFromOrigin`, `degreesFromOrigin`, `angleFromOrigin`, and `degreesBetween` / `radiansBetween` for Sprite, Point, Mouse and Touch.
- **`FlxSprite` / `FlxObject`**: `FlxSprite.defaultAntialiasing` (now the initial value of `antialiasing`), `setGraphicSize` takes `Float` sizes, `pixelsOverlapPoint` has the 5.x transform-aware behaviour, new `getPixelAt`, `getPixelAtScreen`, `transformWorldToPixels`, `transformWorldToPixelsSimple`, `transformScreenToPixels`; `setColorTransform` offsets and `FlxColorTransformUtil.setOffsets` widened to `Float`. `FlxObject.defaultMoves` (the initial value of `moves`).
- **Text**: `FlxText.underline` and `FlxText.fieldHeight` (fixed-height layout; underline and fixed height are part of the rebuild signature, so they invalidate the raster like any other formatting change) and `FlxTextFormat`'s fifth `underline` argument. `FlxBitmapText`'s constructor takes `(x, y, text, font)`, while a `FlxBitmapFont` as first argument still means the old `(font)` call.
- **Groups**: `FlxGroup.getFirst/getLast/getFirstIndex/getLastIndex/any/every/killMembers/reviveMembers`; `FlxSpriteGroup.findMinX/findMaxX/findMinY/findMaxY`.
- **`FlxCamera`**: `defaultZoom = 1.0`, `pixelPerfectShake` (used by `updateShake`), `bindScrollPos`, constructor `X/Y` as `Float`, and the view-margin system — `viewMarginX/Y`, settable `viewOffsetX/Y`, `viewMarginLeft/Top/Right/Bottom`, `viewWidth/Height`, `viewX/Y/Left/Top/Right/Bottom`, `getViewMarginRect()`; drawing, transforms, fill, follow and culling derive from the margins, which default to 0 so nothing moves. `FlxG.animationTimeScale` (reset with `FlxG.reset`).
- **State switching**: `FlxState.startOutro(onOutroComplete)`; `FlxG.switchState` performs the switch through it. The default callback is synchronous, so every existing state switches exactly as before; a state that overrides `startOutro` can now delay the switch.
- **Tweens and utilities**: `FlxTween.shake` (static and `FlxTweenManager` versions), `FlxSpriteUtil.setTint/flashTint/setBrightness`, `FlxSignal.removeAll/destroy`.
- **Animation and frames**: `FlxAnimation.frameDuration` (with `delay` as a get/set alias), writable `looped`, `loopPoint`, `timeScale` and the 5.6.1 per-frame-duration update. The engine's `FlxAnimationController` gains `numFrames` and `timeScale`, which multiplies on top of SeiunEngine's own `globalSpeed` / `followGlobalSpeed` (all default to 1), and `addByNames/addByStringIndices/addByIndices/addByPrefix` take a `Float` frame rate. `FlxFrame.duration`; `FlxFramesCollection.exists/getAllByPrefix/forEachByPrefix`, the frame-offset helpers, `setFrameDuration`, `pushFrame(frame, overwriteHash)`; `FlxAtlasFrames.fromAseprite`, `fromTexturePackerJson(…, useFrameDuration)`, `addAtlas`, `concat`. `FlxGraphic.isLoaded/isDestroyed/incrementUseCount/decrementUseCount` (the engine's own `useCount` management is unchanged).
- **Front ends**: `FlxG.sound.soundTray`, `showSoundTray(up = false)`; `FlxG.console.removeObject/removeFunction/removeByAlias/removeClass/removeEnum`; `FlxG.watch.addFunction/removeFunction`; `FlxG.plugins.addPlugin/addIfUniqueType/getPlugin/removePlugin/removeAllByType` next to the 4.x `add/get/remove`. The console and watch windows of the debugger got the matching function entries and `remove*` support.
- **OpenFL**: `ShaderFilter.blendMode` defaults to `NORMAL` and `clone()` copies it; `Transform.matrix3D` reads `c` / `d` from `rawData[4]` / `rawData[5]`, the column-major layout OpenFL 9.3 uses (the fork read `[5]` / `[6]`, which corrupted c / d for 2D matrices).
- **Deliberately not ported**: the four `ShaderFilter` extension accessors (same public fields; the 9.3 get/set form is a behaviour change), the `FlxDirectionFlags` / collision-enum refactors, `@:deprecated` markers and the other unrelated 5.6 rewrites.

#### Verification

- **Compatibility**: a test mod with 50 Lua checks and 136 HScript cases exercises the API above by reflection (values, defaults, setters, round-trips) and was run with `compatEngine` set to `0.7.3` and to `1.0.4`. Every check passes in both modes; the two outputs differ only in the mode strings and in time-dependent screen coordinates.
- **Regression**: the 35-case script-semantics suite is line-for-line identical to before, and the quads, draw calls and camera counts of every profiled frame are unchanged, so nothing moved and nothing re-batched.
- **Text reuse**: checked pixel-for-pixel against freshly created texts (the HUD font and border through repeated `-1.602ms` / `Miss` transitions, then 2,000 random strings) and against a scenario that deliberately hands the frame's rectangle back to the pool.

#### Build note

- flxanimate is now maintained as a fork branch (`mohong2/flxanimate`, branch `seiunengine`, based on v4.0.0) instead of the haxelib release plus the `setup/flxanimate_haxe425_patch` overwrite step. The branch carries all previously patched files (Haxe 4.2.5 compatibility, mask/filter scratch-graphic lifetime, and the `addAtlas` `override` required because this flixel fork provides `FlxAtlasFrames.addAtlas` while reporting a 4.x version). `hmm.json` installs it as a git dependency; the setup-time patch code and `setup/flxanimate_haxe425_patch/` were removed.

#### Measured results

Profiled on the same Maxwell song (botplay, normal, 360 FPS cap, render thread on; about 59 quads in 34 draw calls per frame) before and after, with the profiler installed on both sides:

- **Frame cost**: busy time (the `FlxGame` handler plus OpenFL's stage update and render) p50 **1.404 -> 1.052 ms (-25 %)**, mean 1.585 -> 1.213 ms (-23 %), p90 1.984 -> 1.562 ms. OpenFL render alone p50 **0.605 -> 0.321 ms (-47 %)**; the `FlxText` draw pass p50 0.397 -> 0.333 ms.
- **Memory**: large-object garbage per frame in the draw pass **25.5 -> 1.33 KB**, whole-frame heap growth 32.8 -> 8.7 KB/frame; frames that ran a garbage collection 0.6 % -> 0.3 %. The remaining ~5.5 KB/frame in the update phase is engine-side script allocation, outside the flixel / OpenFL layer.
- **Frame pacing** (final build, three runs per group): at the 360 FPS cap the mean frame is 2.778 / 2.783 / 2.787 ms (about 359 FPS actual), p99 4 ms, no frame above 16.7 ms; with a 60 FPS cap 16.667 ms and 60.000 FPS (two runs; the third had a single 134 ms stall, most likely background load), p99 18 ms in all runs. The cap means frame time is a target, so the saved CPU work shows up as lower busy time rather than a higher frame rate.
- **Nothing moved**: quads and draw calls per frame are unchanged (59.3 / 33.9 -> 59.5 / 34.0), the 35-case script semantics suite is identical, and every compatibility check passes.

---

### Acknowledgments

A huge thank you to all testers — your feedback has been invaluable in shaping SeiunEngine into what it is today.

---

*This changelog covers all significant changes from June 19, 2026 to January 2, 2027.*
