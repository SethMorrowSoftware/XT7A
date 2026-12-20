# Plan 07: Testing and Verification

## Objective

Establish a testing strategy to verify the 64-bit and ARM64 builds are functionally equivalent to the existing 32-bit build.

## Testing Layers

### 7.1 — Compile-time verification

- [ ] `TARGET_ARCH=x86_64 make config-mac` generates valid Xcode project
- [ ] `TARGET_ARCH=x86_64 make compile-mac` completes without errors
- [ ] `TARGET_ARCH=arm64 make config-mac` generates valid Xcode project
- [ ] `TARGET_ARCH=arm64 make compile-mac` completes without errors
- [ ] No `#error` or `#warning` about missing architecture defines
- [ ] `file` command confirms correct architecture:
  ```bash
  file _build/mac/Release/LiveCode
  # Should show: Mach-O 64-bit executable x86_64 (or arm64)
  ```

### 7.2 — Link-time verification

- [ ] No undefined symbols
- [ ] No architecture mismatch warnings
- [ ] No Carbon/QuickTime frameworks linked:
  ```bash
  otool -L _build/mac/Release/LiveCode | grep -i carbon
  # Should return nothing
  otool -L _build/mac/Release/LiveCode | grep -i quicktime
  # Should return nothing
  ```

### 7.3 — Smoke tests

Basic functionality tests on each architecture:
- [ ] Engine launches without crash
- [ ] Can open a stack file
- [ ] Can execute a simple script (e.g., `answer "hello"`)
- [ ] Window rendering works (controls visible, correct positions)
- [ ] Text rendering works (fonts correct, measurements accurate)
- [ ] Mouse/keyboard input works
- [ ] Menu bar works
- [ ] Clipboard copy/paste works
- [ ] File open/save dialogs work
- [ ] Printing works

### 7.4 — Rendering regression tests

The QuickDraw → Core Graphics transition (Plan 03) is the highest-risk area for regressions:
- [ ] Rectangle fill — correct color, no artifacts
- [ ] Rectangle stroke — correct line width, position
- [ ] Line drawing — correct endpoints, anti-aliasing
- [ ] Polygon fill — correct winding, no gaps
- [ ] Arc/circle rendering — correct shape
- [ ] Gradient fills — correct interpolation
- [ ] Pattern fills — correct tiling, alignment
- [ ] Image rendering — correct scaling, alpha compositing
- [ ] Text rendering — correct font, size, kerning, anti-aliasing
- [ ] Transparency/opacity — correct alpha blending
- [ ] Clip regions — correct clipping behavior
- [ ] Layer compositing — correct blend modes (GXcopy, GXblend, etc.)
- [ ] Bitmap effects (blur, shadow) — correct output

### 7.5 — Existing test suite

- [ ] Run `tests/` directory tests on x86_64 build
- [ ] Run `tests/` directory tests on arm64 build
- [ ] Compare results with 32-bit build (where 32-bit still runs)

### 7.6 — Cross-architecture verification

- [ ] Stack files saved on x86_64 open correctly on arm64
- [ ] Stack files saved on arm64 open correctly on x86_64
- [ ] Standalone applications built on x86_64 run on arm64 (via Rosetta 2)
- [ ] Standalone applications built on arm64 run on x86_64 (via Rosetta 2)
- [ ] Universal binary works on both architectures

### 7.7 — Performance benchmarks

- [ ] Rendering performance comparable to 32-bit (within 20%)
- [ ] Text layout performance acceptable
- [ ] No memory leaks or excessive allocations in new CG context
- [ ] No excessive CGContext state changes per frame

## Test Environment

| Machine | Architecture | OS Version | Role |
|---------|-------------|------------|------|
| Intel Mac | x86_64 | 10.14+ | Native x86_64 testing |
| Apple Silicon Mac | arm64 | 11.0+ | Native arm64 testing |
| Either | x86_64 under Rosetta | 11.0+ | Rosetta compatibility |
| 32-bit Mac | i386 | 10.6-10.14 | Baseline comparison (if available) |

## Continuous Integration

Consider adding CI targets:
- [ ] x86_64 macOS build
- [ ] arm64 macOS build
- [ ] Universal binary build
- [ ] Rendering regression screenshots

## Status

- [ ] 7.1 — Compile-time verification
- [ ] 7.2 — Link-time verification
- [ ] 7.3 — Smoke tests
- [ ] 7.4 — Rendering regression tests
- [ ] 7.5 — Existing test suite
- [ ] 7.6 — Cross-architecture verification
- [ ] 7.7 — Performance benchmarks
