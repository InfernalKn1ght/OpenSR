# Windows Quick Start - OpenSR MSVC Build

## One-Minute Setup

```powershell
# 1. Prerequisites installed?
# - Visual Studio 2022 (C++ workload)
# - Qt 6.12.0 msvc2022_64
# - OpenAL Soft 1.24.2 (extract to C:\openal-soft-1.24.2-bin)
# - mpg123 1.33.7 x64 (extract to C:\mpg123-1.33.7-x86-64)

# 2. From repo root, open "x64 Native Tools Command Prompt for VS 2022"

cd C:\path\to\OpenSR-Fork

# 3. Configure
cmake -G Ninja -S . -B build `
  -DCMAKE_PREFIX_PATH="C:/Qt/6.12.0/msvc2022_64" `
  -DCMAKE_BUILD_TYPE=Debug `
  -DBUILD_ALL_TOOLS=ON -DBUILD_TESTS=ON `
  -DOPENAL_INCLUDE_DIR="C:/openal-soft-1.24.2-bin/include" `
  -DOPENAL_LIBRARY="C:/openal-soft-1.24.2-bin/libs/Win64/OpenAL32.lib"

# 4. Build
cmake --build build --parallel

# 5. Deploy Qt runtime + run tests (sets all required DLL/QML/plugin paths)
.\opensr_setup.ps1 -Target demo
.\opensr_setup.ps1 -Target test
```

**Result:** 3/3 tests pass (`ship_test`, `qm_parser_test`, `opensr_ui_test`).

> The test executables live in `build\tests\...`, while Qt is staged in
> `build\Engine`. `opensr_setup.ps1 -Target test` sets `PATH`,
> `QT_PLUGIN_PATH` and `QML2_IMPORT_PATH` for them.

## With Spix/AnyRPC/GTest (GUI Tests)

```powershell
# From repo root (requires VS Developer Prompt)
.\opensr_setup.ps1 -Target spix -BuildType Debug

# Then configure with CMAKE_PREFIX_PATH including deps-install
cmake -G Ninja -S . -B build `
  -DCMAKE_PREFIX_PATH="$pwd\deps-install;C:/Qt/6.12.0/msvc2022_64" `
  -DCMAKE_BUILD_TYPE=Debug -DBUILD_ALL_TOOLS=ON -DBUILD_TESTS=ON `
  -DOPENAL_INCLUDE_DIR="C:/openal-soft-1.24.2-bin/include" `
  -DOPENAL_LIBRARY="C:/openal-soft-1.24.2-bin/libs/Win64/OpenAL32.lib"

cmake --build build --parallel
```

## Runtime

Full script help:

```powershell
.\opensr_setup.ps1 -Help
```

```powershell
# Prepare original SR2 assets and stage runtime (adjust -Assets)
.\opensr_setup.ps1 -Target data   -Assets "C:\path\to\SR2"
.\opensr_setup.ps1 -Target datfiles -Assets "C:\path\to\SR2" -Language Eng
.\opensr_setup.ps1 -Target demo

# Run from the repository root (cwd matters)
.\build\Engine\opensr.exe
```

`Eng.dat` is supported: startup scripts load both `rus.dat` and `eng.dat`,
ignoring whichever file is absent.

## Troubleshooting

| Error | Solution |
|-------|----------|
| `Cannot find OpenAL` | Download to C:\, adjust `-DOPENAL_INCLUDE_DIR` and `-DOPENAL_LIBRARY` |
| `DLL not found at runtime` | Add `build\Engine;build\Ranger;build\QM;build\World;C:\Qt\6.12.0\msvc2022_64\bin` to PATH |
| `module "QtQuick.Window" is not installed` | Run `-Target demo`; the script calls windeployqt with `--qmldir QML` |
| Qt platform plugin not found in tests | Run `-Target test` (sets `QT_PLUGIN_PATH`) |
| `Cannot load plugin "world"` | Run from repo root; `world.dll` must be in `build\Engine` or PATH |
| `LNK2038 RuntimeLibrary mismatch` | Rebuild deps with `-Dgtest_force_shared_crt=ON` |

## Documentation

- **Full guide:** `MSVC_BUILD_GUIDE.md`
- **What was fixed:** `MSVC_BUILD_COMPLETION.md`
- **Dev notes:** `../AGENTS.md` (search "MSVC")

## Verified Configuration

- **Qt 6.12.0 msvc2022_64** | **VS 2022** | **Ninja 1.13.2**
- **OpenAL Soft 1.24.2** | **mpg123 1.33.7**
- **Windows 10/11 x64**

---

**Tests:** ✓ ship_test | ✓ qm_parser_test | ✓ opensr_ui_test (3/3)  
**Original SR2 assets:** ✓ Main menu → New Game → generated star system, no QML/DLL errors  
**All tools:** ✓ Build  
**Status:** Verified on Windows
