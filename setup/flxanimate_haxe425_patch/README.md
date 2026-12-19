# flxanimate 4.0.0 — Haxe 4.2.5 compatibility patch

Psych Engine 1.0.4-era `flxanimate` 4.0.0 uses `??` (null-coalescing, Haxe 4.3+)
and `FlxPoint.negate()`, neither of which exists in SeiunEngine's pinned
toolchain (Haxe 4.2.5 + this repo's flixel fork).

`install_flxanimate.bat` installs `flxanimate 4.0.0` into the project-local
`.haxelib` and copies these three patched files over the library sources:

- `FlxElement.hx`        — replace `??` with explicit null checks
- `MacroAnimationData.hx`— replace `??` in the macro with a ternary
- `FlxAnimateFrames.hx`  — avoid `Null<FlxPoint>.negate()`

The patch is verified by `lime build windows -release` on 2026-08-10.


---

## Mask scratch-graphic lifetime fix (2026-12-19)

`Paths.purgeUnusedGraphics()` (called from `PlayState` every 15 s) destroys cached
`FlxGraphic`s whose `useCount <= 0`. `FlxLayer.updateBitmaps()` and
`SymbolParameters.updateBitmaps()` create their mask/filter scratch graphics through
`FlxG.bitmap.add(...)` without any FlxSprite owner, so their `useCount` stays 0 and
the purge destroyed them while the animation still rendered from them
(`FlxLayer.hx:353`, null reference in `FlxLayer.updateBitmaps`).

Two more patched files are copied by `install_flxanimate.bat`:

- `FlxLayer.hx`         — pin the mask parent graphic and both filter bitmaps with
  `useCount = 1`; release the pin before replacing/destroying them; treat a dead
  parent bitmap as a cache miss instead of dereferencing a null `bitmap`.
- `SymbolParameters.hx` — same pin/release lifetime for its filter bitmaps
  (`destroy`, `set_type`, `set_filters`, `updateBitmaps`).

The patch is verified by `lime build windows -release` on 2026-12-19.
