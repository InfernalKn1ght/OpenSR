# MSVC/Windows Build Guide for OpenSR

## Overview

This guide covers building OpenSR on Windows using MSVC 2022, Ninja, and Qt 6. The `msvc-build` branch contains all necessary fixes for cross-DLL symbol visibility and platform-specific code.

## Requirements

### Essential
- **Visual Studio 2022 Community** (C++ workload)
- **Qt 6.12.0** msvc2022_64 (Widgets, Quick, ShaderTools, GuiPrivate, Test modules)
- **CMake 3.10+** (included with VS or standalone)
- **Ninja** (included with VS; also at `C:\Program Files\Microsoft Visual Studio\18\Community\Common7\IDE\CommonExtensions\Microsoft\CMake\Ninja\ninja.exe`)
- **OpenAL Soft 1.24.2** (or compatible) x64 SDK
- **mpg123 1.33.7** x64 (for MP3 music support)

### Optional (for GUI tests)
- **GTest 1.15.2+** (via `deps/googletest`)
- **AnyRPC** (via `deps/anyrpc`)
- **Spix** (via `deps/spix`)

## Setup

### 1. Install Dependencies

Download and extract to your preferred location:

```powershell
# OpenAL Soft
# Download: https://openal-soft.org/openal-binaries/openal-soft-1.24.2-bin.zip
# Extract to: C:\openal-soft-1.24.2-bin

# mpg123
# Download: https://www.mpg123.de/download/win64/mpg123-1.33.7-x86-64.zip
# Extract to: C:\mpg123-1.33.7-x86-64
```

### 2. Build Spix/AnyRPC/GTest (Optional, for GUI Tests)

Use the provided PowerShell setup script:

```powershell
cd C:\path\to\OpenSR-Fork
.\opensr_setup.ps1 -Target spix -BuildType Debug
```

This will:
- Clone `deps/spix`, `deps/anyrpc`, `deps/googletest`
- Build and install to `deps-install/`
- Copy `FindAnyRPC.cmake` to `cmake/modules/`

### 3. Configure the Build

From a **Visual Studio Developer Command Prompt** (x64):

```powershell
$repo = "C:\path\to\OpenSR-Fork"
$deps = "$repo\deps-install"
$qt = "C:\Qt\6.12.0\msvc2022_64"
$openal = "C:\openal-soft-1.24.2-bin"

cmake -G Ninja `
  -S $repo -B "$repo\build" `
  -DCMAKE_PREFIX_PATH="$deps;$qt" `
  -DCMAKE_BUILD_TYPE=Debug `
  -DBUILD_ALL_TOOLS=ON `
  -DBUILD_TESTS=ON `
  -DOPENAL_INCLUDE_DIR="$openal/include" `
  -DOPENAL_LIBRARY="$openal/libs/Win64/OpenAL32.lib"
```

**Key notes:**
- `-DCMAKE_PREFIX_PATH` must include both `deps-install` (for Spix/AnyRPC/GTest) and Qt
- If building without GUI tests, omit `-DCMAKE_PREFIX_PATH=$deps` (AnyRPC/GTest will not be found, which is OK)
- Use absolute paths or forward slashes for CMake

### 4. Build

```powershell
cmake --build "$repo\build" --parallel -- -k 0
```

The `-- -k 0` flag tells Ninja to continue after the first error and report all failures at once.

**Expected output:**
- `engine.dll`, `world.dll`, `RangerQt.dll`, `QM.dll`
- Tools: `opensr-resourceviewer.exe`, `opensr-planet-viewer.exe`, etc.
- Executables: `opensr.exe`
- Tests: `ship_test.exe`, `qm_parser_test.exe`, `opensr_ui_test.exe`

### 5. Run Tests

The recommended way is the setup script; it configures the runtime paths for
both the C++ tests and the Spix GUI test:

```powershell
cd $repo
.\opensr_setup.ps1 -Target demo
.\opensr_setup.ps1 -Target test
```

Equivalent manual environment:

```powershell
$build = "$repo\build"
$qt = "C:\Qt\6.12.0\msvc2022_64"
$deps = "$repo\deps-install"
$env:PATH = "$build\Engine;$build\Ranger;$build\QM;$build\World;$qt\bin;$deps\lib;$deps\bin;$env:PATH"
$env:QT_PLUGIN_PATH = "$build\Engine"
$env:QML2_IMPORT_PATH = "$build\Engine\qml"

ctest --test-dir $build --output-on-failure
```

**Expected results: all 3 pass:**
- `ship_test`: **PASS**
- `qm_parser_test`: **PASS**
- `opensr_ui_test`: **PASS**

`QT_PLUGIN_PATH` is needed because the platform plugins live in
`build\Engine\platforms`, not next to the test executable. `QML2_IMPORT_PATH`
points to the QML modules deployed by `windeployqt`.

### 6. Stage Runtime for Demo/Tools

Use the script (it also passes `--qmldir QML`, which is required for
`QtQuick.Window` and the other QML imports):

```powershell
cd $repo
.\opensr_setup.ps1 -Target demo
.\opensr_setup.ps1 -Target tools
& ".\build\Engine\opensr.exe"
```

Manual equivalent for the demo:

```powershell
$build = "$repo\build"
$engine = "$build\Engine"
$qt = "C:\Qt\6.12.0\msvc2022_64"
$openal = "C:\openal-soft-1.24.2-bin"
$mpg = "C:\mpg123-1.33.7-x86-64"

# Deploy Qt runtime, including QML imports from qml.qrc
& "$qt\bin\windeployqt.exe" --debug --no-translations --qmldir "$repo\QML" "$engine\opensr.exe"

# Copy DLLs
Copy-Item "$build\World\world.dll" "$engine\"
Copy-Item "$build\Ranger\RangerQt.dll" "$engine\"
Copy-Item "$build\QM\QM.dll" "$engine\"
Copy-Item "$openal\router\Win64\OpenAL32.dll" "$engine\"
Copy-Item "$openal\bin\Win64\soft_oal.dll" "$engine\"
Copy-Item "$mpg\libmpg123-0.dll" "$engine\mpg123.dll"

# Image plugin
New-Item -ItemType Directory -Force "$engine\imageformats" | Out-Null
Copy-Item "$build\ImagePlugin\QtOpenSRImagePlugin.dll" "$engine\imageformats\"

# Run from repo root
cd $repo
& "$engine\opensr.exe"
```

### 7. Original SR2 Assets (Verified)

Verified with the original English Space Rangers 2 installation:

```powershell
$assets = "C:\path\to\SR2"   # directory containing DATA, CFG, Music
.\opensr_setup.ps1 -Target data     -Assets $assets
.\opensr_setup.ps1 -Target datfiles -Assets $assets -Language Eng
.\opensr_setup.ps1 -Target demo
.\build\Engine\opensr.exe
```

`opensr.js` loads both `rus.dat` and `eng.dat`; `Engine.addDATFile()` silently
ignores a missing file, so either language works. The startup script writes the
test save to `World.tempDir` (`%TEMP%\test.osr` on Windows) instead of the
hardcoded POSIX `/tmp/test.osr`.

Verified flow: main menu → New Game → generated star system with sun, planets,
ship and station. No QML, plugin or DLL errors.

## MSVC-Specific Fixes Applied

### 1. **Engine/CMakeLists.txt**: OpenAL headers for DLL consumers
- **Problem**: `include/OpenSR/SoundManager.h` includes `<AL/al.h>` publicly, but `${OPENAL_INCLUDE_DIR}` was `PRIVATE`
- **Solution**: Moved to `PUBLIC` so consumers of `engine.dll` can resolve the include
- **Impact**: Fixes linker errors in `world.dll` and tools

### 2. **World/World.h**: Include `<QtGlobal>` before export macro
- **Problem**: `#ifdef Q_CC_MSVC` was checked before `<QtGlobal>` was included, so `Q_CC_MSVC` was undefined and `OPENSR_WORLD_API` expanded to nothing
- **Solution**: Added `#include <QtGlobal>` at the top of the file
- **Impact**: `world.dll` now exports all public symbols; `ship_test` can link against it

### 3. **include/OpenSR/Types.h**: Export `BezierCurve` Q_GADGET
- **Problem**: `BezierCurve` is a `Q_GADGET` but lacked `ENGINE_API`, so its moc-generated `staticMetaObject` was not exported from `engine.dll`
- **Solution**: Added `ENGINE_API` to class definition
- **Impact**: Fixes unresolved `BezierCurve::staticMetaObject` in consumers

### 4. **include/OpenSR/QM/QM.h**: Add import declaration
- **Problem**: The `else` branch (DLL import) for `WIN32` had `#define QM_API` with no `__declspec(dllimport)`
- **Solution**: Added `__declspec(dllimport)` so consumers of `QM.dll` properly import symbols
- **Impact**: Cleaner linking; prevents potential linker warnings

### 5. **Engine/MPG123MusicDecoder.cpp**: Replace POSIX `ssize_t`
- **Problem**: MSVC does not define `ssize_t` (POSIX type); compilation failed
- **Solution**: Replaced with `qptrdiff`, which is `ptrdiff_t` on all platforms and guaranteed signed
- **Impact**: Code compiles without additional includes or macros

## Troubleshooting

### Cannot find `FindAnyRPC.cmake`
- Run `.\opensr_setup.ps1 -Target spix` to build and install dependencies
- Or manually copy `deps\spix\cmake\modules\FindAnyRPC.cmake` to `cmake\modules\`

### DLL not found errors at runtime
- Ensure all DLLs are in the same directory as the executable or on `PATH`
- For tools and plugins, run `windeployqt.exe` with `--qmldir QML`
- Check `build\Engine\`, `build\Ranger\`, `build\QM\`, `build\World\` for required DLLs

### `module "QtQuick.Window" is not installed`
- `windeployqt` cannot see imports inside `qml.qrc` unless given `--qmldir`
- Run `.\opensr_setup.ps1 -Target demo`
- For tests, `QML2_IMPORT_PATH=$build\Engine\qml` is required

### Qt platform plugin not found
- Platform plugins are deployed to `build\Engine\platforms`, not next to test executables
- Run `.\opensr_setup.ps1 -Target test`; it sets `QT_PLUGIN_PATH=$build\Engine`

### Runtime library mismatch (LNK2038, `MDd` vs `MTd`)
- Rebuild dependencies with matching runtime library flags
- For GTest: use `-Dgtest_force_shared_crt=ON` for shared CRT in Debug mode

### "Cannot load plugin world"
- Ensure `world.dll` is in `build\Engine` or on `PATH`
- Run from the repository root; `Engine.loadPlugin("world")` adds cwd to the plugin path

## Future Improvements

### Audio Library Modernization
The current audio stack uses:
- **OpenAL Soft 1.24.2** (last release: 2023) for 3D audio
- **mpg123 1.33.7** (maintained) for MP3 decoding
- **libvorbisfile** (via libvorbis) for OGG decoding

**Recommended migration path:**
1. **Replace OpenAL with PipeWire** (Linux) or **Core Audio** (macOS) or **Wasapi** (Windows) — platform-specific APIs offer better integration and no external dependency
2. **Keep mpg123 or switch to FFmpeg** — FFmpeg provides unified audio/video decoding but adds complexity
3. **Consider WebAudio API subset** — if moving to web/WASM platform in future

**Effort:** Medium (3–4 weeks). Would require:
- Abstracting `SoundManager` audio backend interface
- Implementing platform-specific audio drivers
- Testing on each platform

## CI/CD

The `.github/workflows/build.yml` currently builds only on Ubuntu with GCC. To add Windows CI:

1. Add a Windows job using `windows-latest`
2. Use `jurplel/install-qt-action` with `arch: win64_msvc2022_64`
3. Download and extract OpenAL Soft and mpg123 in the workflow
4. Run the configure + build commands above
5. Run C++ tests only (GUI tests are optional for now)

Example workflow snippet:

```yaml
windows:
  runs-on: windows-latest
  steps:
    - uses: actions/checkout@v3
    - uses: ilammy/msvc-dev-cmd@v1
      with:
        arch: x64
    - uses: jurplel/install-qt-action@v3
      with:
        version: '6.12.0'
        arch: 'win64_msvc2022_64'
        modules: 'qtshadertools'
    - run: |
        cmake -G Ninja -S . -B build `
          -DCMAKE_PREFIX_PATH="C:/Qt/6.12.0/msvc2022_64" `
          -DCMAKE_BUILD_TYPE=Release `
          -DBUILD_ALL_TOOLS=ON -DBUILD_TESTS=ON `
          -DOPENAL_INCLUDE_DIR=... -DOPENAL_LIBRARY=...
        cmake --build build --parallel
        cd build && ctest -R "ship_test|qm_parser_test" --output-on-failure
```

## References

- **Qt6 Windows Deployment**: https://doc.qt.io/qt-6/windows-deployment.html
- **OpenAL Soft**: https://openal-soft.org/
- **mpg123**: https://www.mpg123.de/
- **CMake MSVC Support**: https://cmake.org/cmake/help/latest/generator/Visual%20Studio%2016%202019.html
- **DLL Export on Windows**: https://docs.microsoft.com/en-us/cpp/cpp/dllexport-dllimport

## Contact

For issues specific to the MSVC/Windows port, check the `msvc-build` branch and refer to `../AGENTS.md` for more context.
