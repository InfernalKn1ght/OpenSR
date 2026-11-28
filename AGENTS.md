# AGENTS.md

## Branch context
- The `msvc-build` branch is dedicated to the MSVC/Windows port. CI (`.github/workflows/`) builds and lints only on Ubuntu with gcc/clang, so Windows-only breakage is not caught automatically.
- `opensr_setup.sh` is bash-only (symlinks, `realpath`) and has no Windows equivalent. Do not try to run it for an MSVC build. Use `opensr_setup.ps1` (`data`, `datfiles`, `tools`, `demo`, `test`, `spix` targets).

## Build
Requirements: Qt 6 (`Widgets Quick ShaderTools Gui GuiPrivate`), CMake, OpenAL, C++20. `engine` links `Qt6::GuiPrivate`, so build and run against the exact same Qt version.

Linux/CI (Ninja):
```bash
cmake -G Ninja -S . -B build -DBUILD_ALL_TOOLS=ON -DBUILD_TESTS=ON -DCMAKE_BUILD_TYPE=Debug
cmake --build build --parallel
```

Windows/MSVC (from a VS Developer prompt / `vcvars64.bat`):
```powershell
cmake -G Ninja -S . -B build-msvc `
  -DCMAKE_PREFIX_PATH=C:/Qt/6.x/msvc2022_64 `
  -DCMAKE_BUILD_TYPE=Debug -DBUILD_ALL_TOOLS=ON -DBUILD_TESTS=ON `
  -DOPENAL_INCLUDE_DIR=<openal-sdk>/include `
  -DOPENAL_LIBRARY=<openal-sdk>/libs/Win64/OpenAL32.lib
cmake --build build-msvc --parallel
```
- If `FindOpenAL` cannot find the SDK on Windows, pass the two `OPENAL_*` vars shown above (OpenAL Soft layout).
- With Ninja, append `-- -k 0` to keep compiling after the first failure and see all errors.
- Root `.gitignore` only ignores `/build` (plus `CMakeCache.txt`/`CMakeFiles`), so a `build-msvc/` directory leaves untracked files in `git status`.

## Tests
- All: `ctest --test-dir build --output-on-failure` (CI uses `cd build && ctest -VV`).
- One: `ctest --test-dir build -R qm_parser_test -V`; one Qt Test function: `build/tests/World/Ship/ship_test testCalcAngle`.
- `tests/World` and `tests/QM` are plain Qt Test. `tests/qml` is Spix+GTest and is only configured when `cmake/modules/FindAnyRPC.cmake` exists (copy it from Spix; `*.cmake` is gitignored, so use `git add -f`). It needs `./opensr_setup.sh -t demo` first and runs with `--test-mode`.
- Coverage: configure `-DENABLE_COVERAGE=ON` (forces `BUILD_TESTS`), then `cmake --build build --target global_coverage`. This path is Linux/gcovr-only.

## Layout
- `Ranger` → `RangerQt`: PKG/DAT/GAI/GI/HAI/PSD parsing. `ImagePlugin` → `QtOpenSRImagePlugin`: Qt image-format plugin for those formats.
- `QM` → quest-machine parser/player. `Engine` → app framework (resource manager, sound, QML) and the `opensr` executable. `World` → game logic, built as a QML plugin loaded via `Engine.loadPlugin("world")`.
- `tools` → standalone ResourceViewer/PlanetViewer/QuestPlayer/DATTools (all off by default; `BUILD_ALL_TOOLS=ON` enables them).
- Public headers live in `include/OpenSR/...`; module-private headers stay next to sources (`World/*.h`, `Engine/*_p.h`). Every new `.cpp`/`.h` must be added to the owning target's explicit source list (no GLOB), and shaders/QML to `Engine/shaders` in `qt6_add_shaders` / `QML/qml.qrc`.
- New World objects: subclass `WorldObject`, add `OPENSR_WORLD_OBJECT` in the header, and register in `World/WorldBindings.cpp` (`WorldObject::registerType<...>`) so QML and save/load see them.

## Runtime (cwd matters)
- Run from the repo root: `data/` defaults to `<cwd>/data`, `res:/` maps to `data/` + qrc, and `addPluginPath(cwd)` is used. A persisted `QSettings` value `engine/mainDataDir` overrides the default.
- `Engine.loadPlugin("world")` resolves against cwd: Linux needs the `libworld.so` symlink (`./opensr_setup.sh -t demo`); Windows needs `world.dll` in cwd. The image plugin must be `<cwd>/imageformats/QtOpenSRImagePlugin.dll` (no `lib` prefix on Windows).
- On Windows also put `build/Engine`, `build/Ranger`, `build/QM`, `build/World`, Qt `bin` and OpenAL `bin` on `PATH`.
- `--test-mode` loads `data/opensrTestMode.js` and needs no game assets. A normal run loads `data/opensr.js` and needs decoded `*.dat` + `*.pkg` in `data/` (see README; only SR2: Reboot assets are verified).
- `data/` contains tracked runtime scripts (`opensr.js`, `opensrTestMode.js`, fonts) and gitignored game assets. Do not commit decoded `.dat`/`.pkg` files or unpacked resource directories.

## MSVC / cross-DLL rules
- On MSVC every symbol used across a DLL boundary must be exported; Linux hides this. Classes used by other targets need `ENGINE_API` / `LIBRANGER_API` / `OPENSR_WORLD_API`, including `Q_OBJECT`/`Q_GADGET` classes (their moc symbols live in the DLL).
- Export macros guarded by `Q_CC_MSVC` must see `<QtGlobal>` first. `World/World.h` lacked that include, so `world.dll` exported nothing and `ship_test` failed to link.
- **Four critical MSVC fixes** (all applied in commit c2e299b):
  1. `Engine/MPG123MusicDecoder.cpp`: Replace POSIX `ssize_t` with `qptrdiff` (ptrdiff_t equivalent).
  2. `Engine/CMakeLists.txt`: Move `${OPENAL_INCLUDE_DIR}` to `PUBLIC` (public headers include `<AL/al.h>`).
  3. `include/OpenSR/Types.h`: Add `ENGINE_API` to `BezierCurve` class (Q_GADGET moc symbols must export).
  4. `World/World.h`: Add `#include <QtGlobal>` before `Q_CC_MSVC` check → exports now work.
  5. `include/OpenSR/QM/QM.h`: Add `__declspec(dllimport)` to import branch for WIN32.
- **Verified on**: Qt 6.12.0 msvc2022_64, VS 2022, Ninja, OpenAL Soft 1.24.2, mpg123 1.33.7
- **Test results**: `ship_test` ✓, `qm_parser_test` ✓, `opensr_ui_test` ✓ (3/3 with Qt staged)
- **Windows workflow**: `.\opensr_setup.ps1 -Target demo`, then `.\opensr_setup.ps1 -Target test`. The script sets `QT_PLUGIN_PATH` and `QML2_IMPORT_PATH` for the GUI test.
- See `docs/MSVC_BUILD_GUIDE.md` for complete Windows setup and troubleshooting.

## Style
- `.clang-format` (Microsoft base, Allman, 4 spaces, `InsertBraces`) is what CI enforces with clang-format 19 on changed files: `clang-format -i <files>`.
- `.clang-tidy` enables `bugprone-*`, `clang-analyzer-*`, `cppcoreguidelines-*` as errors. CI ignores `QML|data|.github|build|Engine/3rdparty|Engine/shaders|tools`.
- `astyle.sh` applies Allman style to changed files, but CI does not run it; `.clang-format` is the enforced source of truth.

## Future Work: Audio Library Modernization

**Current stack:**
- OpenAL Soft 1.24.2 (3D audio, last release 2023)
- mpg123 1.33.7 (MP3 decoding)
- libvorbisfile (OGG decoding)

**Motivation to upgrade:**
- OpenAL Soft is dormant; no active development
- Platform-specific audio APIs (PipeWire/ALSA on Linux, Wasapi on Windows, Core Audio on macOS) offer better integration and lower latency
- Opportunity to drop external dependency and simplify deployment

**Proposed migration (3–4 weeks effort):**
1. Abstract `SoundManager` audio backend: define internal interface for playback/recording/device enumeration
2. Implement platform-specific backends:
   - Linux: PipeWire (preferred) with ALSA fallback
   - Windows: Wasapi (via MMDEVAPI or newer APIs)
   - macOS: Core Audio (AVAudioEngine or AudioUnit)
3. Keep or replace codec libraries:
   - Option A: Keep mpg123 + libvorbis (simpler, proven)
   - Option B: Use FFmpeg for unified audio/video decoding (more complex, adds dependency)
4. Test on each platform with real game audio assets
5. Deprecate OpenAL Soft in build system

**Non-blocking:** Current OpenAL Soft builds and runs on Windows; migrate when maintainability becomes an issue.

## Git / Commit Policy

- Every commit made by the AI must have its subject prefixed with `[AI][human review required]`.
- Keep the marker when amending, rebasing or cherry-picking an AI-authored commit.
- Human-authored commits are not affected.
