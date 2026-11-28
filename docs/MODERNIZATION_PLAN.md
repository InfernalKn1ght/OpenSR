# OpenSR Modernization Plan

## 1. Goals

The modernization has four concrete outcomes:

1. **C++20 in practice, not only in CMake**
   - Remove C-style casts, C arrays, manual C-string handling, and unsafe type punning from first-party code.
   - Use `std::span`, `std::array`, `std::optional`, `std::variant`, `std::bit_cast`, `std::endian`, strong types, and RAII where they solve real problems.
   - Make ownership, lifetime, byte order, bounds, and integer conversions explicit.

2. **Safety of untrusted input**
   - Treat archives, images, DAT/PKG files, and save files as untrusted input.
   - Add checked arithmetic, exact-read requirements, allocation limits, parser depth limits, and malformed-input tests.
   - Run sanitizer and fuzz tests for the parser-heavy modules.

3. **C++ Core Guidelines enforcement**
   - Use clang-tidy 22 and clang-format 22.
   - Enable the full `cppcoreguidelines-*` set incrementally.
   - Reach a state with no unexplained suppressions and no blanket directory exclusions for first-party code.

4. **Qt RHI-only rendering**
   - Remove all direct OpenGL calls and OpenGL-specific Qt classes from OpenSR.
   - Render through Qt Quick Scene Graph/RHI or public/semi-public QRhi APIs.
   - Verify non-OpenGL backends: D3D on Windows, Metal on macOS, Vulkan on Linux/Windows where available.

## 2. Current baseline

### Already done

- `CMAKE_CXX_STANDARD 20`, `CMAKE_CXX_STANDARD_REQUIRED ON`, and `CMAKE_CXX_EXTENSIONS OFF` are set globally.
- CI now uses LLVM 22 for clang-format and clang-tidy (`9145dc5`).
- `ship_test`, `qm_parser_test`, and `opensr_ui_test` pass on Windows.
- Original SR2 assets launch successfully: main menu → New Game → generated star system.
- `GAIAnimatedImage` already uses `QSGMaterialShader`, `.qsb` shaders, and `QRhiTexture`.
- `std::bit_cast` and `std::make_unique` are already used in a few places.

### Important gaps

- C++20 is nominally enabled but barely used: no `std::span`, `std::optional`, `std::variant`, or `std::ranges`; only a few `enum class` uses.
- `cmake_minimum_required(VERSION 3.10)` predates CMake's C++20 support and is below a modern Qt 6 baseline.
- There is no repository-owned compiler warning policy or sanitizer configuration.
- `.clang-tidy` globally disables 12 important guideline checks, including C-style casts, `reinterpret_cast`, owning memory, C arrays, pointer arithmetic, magic numbers, and special member functions.
- CI lints changed files only; there is no full-repository tidy baseline.
- The dominant unsafe code is in binary parsers and Qt/C-API boundaries, not in `malloc`, `printf`, or varargs.
- `PlanetDrawer` is the real OpenGL blocker: it uses `QQuickFramebufferObject`, `QOpenGL*`, runtime GLSL compilation, and raw `gl*` calls.
- `TexturedPolyline` still uses `GL_TRIANGLES` and the ignored legacy flag `TextureOwnsGLTexture`.
- `GAITexture.h` leaks a private Qt header (`QtGui/private/qrhi_p.h`) into a public header.
- Stock `Qt6::Quick` may still link `Qt6OpenGL` transitively. Removing OpenSR's OpenGL code and removing the Qt OpenGL DLL from the binary are separate goals.

## 3. Guiding principles

- **No big-bang rewrite.** Every phase must leave Linux and Windows builds green.
- **Correctness before style.** Fix memory and bounds defects before making lint fatal.
- **Changed-file ratchet first, full repository second.** New violations are forbidden immediately; legacy violations are burned down module by module.
- **No mechanical cast replacement.** Replacing `(char *)` with `static_cast<char *>` does not fix aliasing, endianness, short reads, or overflow.
- **Qt ownership is explicit.** Keep QObject parent ownership where QML requires it; use `QPointer` for observers and smart pointers for non-Qt ownership.
- **Suppressions are local and documented.** No file-wide `NOLINT`, no new blanket directory exclusions, no unexplained global disables.
- **Rendering parity is measured.** Keep reference screenshots and performance numbers before changing the renderer.
- **Public ABI changes are deliberate.** Exported headers and MSVC DLL interfaces require coordinated changes.

## 4. Phased implementation

### Phase 0 — Baseline and safety net

**Scope:** 2–3 days.

1. Record clean GCC, Clang, and MSVC builds with all tools/tests.
2. Generate and archive `compile_commands.json`.
3. Capture reference images for:
   - main menu and GAI animation;
   - planet with zero, one, and two cloud layers;
   - atmosphere edge and lighting angles;
   - trajectory repeat/filtering;
   - high-DPI and transparent compositing.
4. Add a parser test corpus containing valid, truncated, corrupted, and boundary-case files.
5. Run a full clang-tidy 22 baseline and store diagnostics by check/module. Do not enable it as a blocking full-repo gate yet.

**Exit criteria:** reproducible baseline, reference images, diagnostic inventory, no unexplained test failures.

### Phase 1 — Fix confirmed correctness defects

**Priority: highest. Start before broad refactoring.**

Confirmed or strongly evidenced issues from the audit:

- `Ranger/PSDLoader.cpp`
  - `new uint16_t[...]` paired with scalar `delete`.
  - grayscale RLE path indexes beyond the allocated `rleSizes` array;
  - RLE byte-count underflow and unbounded scanline writes;
  - palette leak on invalid compression.
- `Engine/GAIAnimatedImage.cpp`
  - 32-bit multiplication before widening for seek-table allocation;
  - unchecked read lengths and multiple unchecked container indexes.
- `Ranger/HAILoader.cpp`
  - multiplication/addition performed in 32-bit before casting to `qint64`.
- `Ranger/PKG.cpp` / `Engine/ResourceManager.cpp`
  - 63-byte name fields may not be NUL-terminated before conversion to `QString`.
- `World/WorldManager.cpp`
  - failed world load can leave `m_context` dangling.
- `Engine/MPG123MusicDecoder.cpp` / `VorbisMusicDecoder.cpp`
  - `QLibrary` lifetime does not cover function-pointer use;
  - resolved symbols are not all validated;
  - Vorbis fallback uses the wrong library-name macro.
- Binary readers
  - host-endian reads, unchecked short reads, uninitialized wire structs, and narrowing conversions.

**Actions:**

1. Introduce checked binary helpers:
   - `std::span<const std::byte>` or `QByteArrayView` input;
   - exact-read functions;
   - explicit little-/big-endian conversion;
   - checked size arithmetic;
   - named error results.
2. Bound every allocation by input size and application limits.
3. Replace raw owning buffers with `std::vector`, `std::array`, `std::unique_ptr<T[]>`, or Qt containers.
4. Add regression tests for each fixed defect.
5. Add ASan/UBSan parser tests before changing parser structure.

**Exit criteria:** confirmed defects fixed, malformed-input tests pass under ASan/UBSan, valid assets still decode identically.

### Phase 2 — C++20 idioms and ownership cleanup

Proceed module by module, starting with the highest-risk code:

1. **Ranger parsers**
   - `std::span` for non-owning input ranges;
   - `std::array` for fixed wire fields;
   - `std::bit_cast` only for representation copying, not as a substitute for endian conversion;
   - checked offsets/counts and `std::optional` for optional headers/channels.
2. **QM parser/player**
   - `enum class` for token/operator types;
   - `std::variant` for tagged token values;
   - injected `<random>` engine instead of global `rand()`;
   - checked float-to-integer conversion.
3. **Engine**
   - RAII for OpenAL/mpg123/Vorbis resources;
   - `std::unique_ptr`/Qt parent ownership made explicit;
   - modern function-pointer `connect()` calls;
   - `nullptr`, `using`, `<cstdint>`, `<cstring>`, `std::numbers`.
4. **World**
   - fix observer versus owner pointers;
   - use `QPointer` where QObject lifetime is not guaranteed;
   - strong types for IDs, counts, and time units where they prevent mistakes.
5. **Tools/tests**
   - bring tools into the same lint policy after core modules are clean;
   - remove C-style casts and unsafe assumptions in test utilities.

**Rules:**

- Use concepts/ranges only at genuine template or algorithm boundaries.
- Do not add `std::format`, coroutines, or modules merely to appear modern; compiler/library support and project needs do not justify them yet.
- Prefer simple, readable C++20 over clever metaprogramming.

**Exit criteria:** no C-style casts in migrated modules, explicit ownership, parser APIs are bounds-safe, behavior tests unchanged.

### Phase 3 — clang-tidy 22 ratchet

LLVM 22 exposes 42 `cppcoreguidelines-*` checks. The current configuration disables 12 of them.

1. Keep the existing changed-file gate.
2. Add a full-repository advisory job with deduplicated output.
3. Re-enable checks in this order:
   1. `cppcoreguidelines-pro-type-cstyle-cast`
   2. `cppcoreguidelines-pro-type-reinterpret-cast`
   3. `cppcoreguidelines-narrowing-conversions`
   4. `cppcoreguidelines-pro-bounds-array-to-pointer-decay`
   5. `cppcoreguidelines-pro-bounds-constant-array-index`
   6. `cppcoreguidelines-avoid-c-arrays`
   7. `cppcoreguidelines-pro-bounds-pointer-arithmetic`
   8. `cppcoreguidelines-owning-memory`
   9. global-init, union, and special-member checks.
4. Replace global disables with narrowly scoped, explained suppressions only where Qt macros, C ABI boundaries, or required low-level layouts make the guideline inapplicable.
5. Add `HeaderFilterRegex` for first-party headers and mark Qt/external headers as system includes.
6. Make the full-repository job blocking only after the legacy count reaches zero.

**Exit criteria:** all 42 guideline checks enabled; zero unsuppressed first-party diagnostics; every suppression has a reason and owner.

### Phase 4 — QRhi migration

This can run in parallel with Phase 2 after the Phase 0 visual baseline is captured.

#### 4.1 Low-risk cleanup

- Replace `GL_TRIANGLES` with `QSGGeometry::DrawTriangles`.
- Remove `TextureOwnsGLTexture`.
- Forward-declare QRhi types in `include/OpenSR/GAITexture.h`; include `<rhi/qrhi.h>` only in the implementation.
- Remove `${OPENGL_INCLUDE_DIR}` from `tools/PlanetViewer/CMakeLists.txt`.
- Remove unused OpenGL/Qt Quick includes.
- Keep `Qt6::GuiPrivate` while direct QRhi headers are used.

#### 4.2 Planet shader conversion

Move the planet shaders out of `PlanetDrawer.cpp` into `.vert`/`.frag` files and compile them with `qt6_add_shaders()`:

- GLSL `#version 440`;
- explicit `layout(location=...)` inputs/outputs;
- `std140` uniform block;
- explicit sampler bindings;
- integer cloud-presence flags for predictable layout;
- preserve texture math, nearest filtering, repeat wrapping, atmosphere, blending, and color conventions.

#### 4.3 Planet renderer spike

Build a small spike comparing two valid RHI approaches:

1. **`QQuickRhiItem` + `QQuickRhiItemRenderer`**
   - Closest replacement for the current per-item FBO model.
   - Uses QRhi buffers, textures, samplers, shader bindings, pipelines, and command buffers directly.
   - Risk: technology-preview API and Qt-version sensitivity.
2. **`QQuickItem` + `QSGGeometryNode` + `QSGMaterialShader`**
   - Reuses the proven GAI architecture.
   - Stable Scene Graph API, also RHI/backend-neutral.
   - Requires manual management of three textures and uniform state.

**Decision criteria:** Qt 6.8/6.12 compatibility, backend portability, code complexity, resource lifetime, visual parity, and performance. Prefer the simpler stable option unless the direct QRhi path has a clear advantage.

#### 4.4 Replace `PlanetDrawer`

- Preserve the public QML type name, properties, signals, and registration.
- Remove `QQuickFramebufferObject`, `PlanetRenderer`, `QOpenGL*`, runtime GLSL compilation, and all `gl*` calls.
- Copy GUI-thread state into renderer-owned snapshots in `synchronize()`.
- Handle DPR, viewport, clip-space orientation, alpha blending, device loss, and Scene Graph invalidation.
- Validate resource creation and shader/pipeline failures.

#### 4.5 Threading and lifetime

- Replace shared mutable GAI frame state with queued immutable snapshots or explicit synchronization.
- Ensure QRhi textures are not destroyed while referenced by in-flight materials.
- Test minimize/restore, resize, close/reopen, and renderer invalidation.
- Keep software Scene Graph fallback out of the supported RHI matrix unless separately implemented.

**Exit criteria:** no OpenSR raw OpenGL calls; no `QOpenGL*` or `QQuickFramebufferObject`; planet/GAI/trajectory visuals match the baseline; non-OpenGL backend smoke tests pass.

### Phase 5 — Compiler, sanitizer, and CI hardening

1. Raise CMake minimum to 3.20+ and express C++20 through `target_compile_features(... cxx_std_20)` on an interface target.
2. Add a warning interface:
   - GCC/Clang: `-Wall -Wextra -Wpedantic -Wshadow -Wformat=2 -Wvla`;
   - MSVC: `/W4 /permissive- /Zc:__cplusplus /Zc:preprocessor /utf-8 /sdl`.
3. Add conversion/cast warnings gradually; do not enable `-Werror` before the baseline is clean.
4. Add ASan/UBSan test configurations and malformed-input corpora.
5. Add fuzzing for Ranger/QM/DAT/PKG/PSD/GAI/HAI parsers.
6. Add CI matrix:
   - Ubuntu GCC;
   - Ubuntu Clang + LLVM 22 lint;
   - Windows MSVC;
   - Linux Vulkan (software driver acceptable for CI);
   - Windows D3D11/D3D12; Metal on macOS when available.
7. Log the actual RHI backend and fail if a non-OpenGL backend was requested but OpenGL was selected.

## 5. Definition of done

### C++20 and safety

- First-party code contains no C-style casts, C arrays, unsafe C-string handling, or unchecked binary reads.
- Ownership is explicit and documented.
- Parser arithmetic is checked before multiplication/allocation.
- ASan/UBSan tests cover valid and malformed inputs.
- GCC, Clang, and MSVC build with C++20 and the agreed warning baseline.

### Lint and formatting

- clang-format 22 passes over all first-party C++ files.
- clang-tidy 22 passes with all 42 `cppcoreguidelines-*` checks enabled.
- No unexplained `NOLINT`, no file-wide suppressions, no new blanket exclusions.
- Full-repository lint is blocking, not only changed-file lint.

### Rendering

- No direct OpenGL API or OpenGL-specific Qt rendering class remains in OpenSR.
- Planet shaders are offline `.qsb` resources.
- Main menu, GAI animation, planets, atmosphere, clouds, and trajectories match reference images.
- At least one non-OpenGL RHI backend works on each supported platform.
- No data races or resource-lifetime failures under backend switching/device loss.

### CI

- Linux and Windows builds/tests are required checks.
- LLVM 22 is pinned for formatting and linting.
- Sanitizer and backend matrix jobs are stable.
- A transitive `Qt6OpenGL` dependency, if still present because of `Qt6::Quick`, is documented separately from OpenSR's source-level OpenGL removal.

## 6. Suggested pull-request sequence

1. **CI: LLVM 22** — done (`9145dc5`).
2. **Fix PSD/GAI/HAI/PKG/WorldManager correctness defects + regression tests.**
3. **Add checked binary-reader helpers and sanitizer test configuration.**
4. **Raise CMake baseline and add compiler warning interface.**
5. **Remove harmless GL remnants and private-header leakage.**
6. **Planet shader `.qsb` conversion.**
7. **Planet renderer spike and implementation.**
8. **Module-by-module C++20/ownership cleanup.**
9. **Re-enable guideline checks one group at a time.**
10. **Full lint, backend matrix, and Windows CI.**

## 7. Main risks and open decisions

- **Literal “all guidelines” versus Qt reality:** Qt macros, parent ownership, and low-level ABI boundaries require some local suppressions. The goal is zero unexplained diagnostics, not zero exceptions.
- **`QQuickRhiItem` maturity:** it is the most direct replacement but has preview/version risk. The spike must decide between it and the stable `QSGMaterialShader` route.
- **Binary OpenGL removal:** OpenSR can eliminate all direct OpenGL code. A custom Qt build may be required to remove the transitive `Qt6OpenGL` DLL completely.
- **Parser scope:** malformed-input handling is a larger and more valuable project than cosmetic C-style cleanup; it must come first.
- **CI cost:** full clang-analyzer and backend matrix jobs should be split or cached to keep PR feedback practical.
- **Visual regressions:** alpha, orientation, color order, and DPR behavior can change subtly across RHI backends; pixel/reference tests are mandatory.
