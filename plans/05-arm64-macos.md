# Plan 05: ARM64 (Apple Silicon) macOS Support

## Objective

Add native ARM64 macOS support to produce an Apple Silicon build of the LiveCode engine, ideally as part of a universal binary (`x86_64 + arm64`).

## Prerequisites

- Plan 01 (build system) must be complete
- Plan 02 (foundation layer) must be complete — specifically task 2.1 (add `__arm64__` to Mac section of `foundation.h`)
- Plan 03 (replace QuickDraw) must be complete — no Carbon/QuickDraw code remains
- Plan 04 (remove Carbon) must be complete — no Carbon dependencies remain
- Plan 06 (third-party libs) must be complete or in progress — all deps must build for arm64

## Tasks

### 5.1 — Add `__arm64__` to macOS section of `foundation.h`

**File:** `libfoundation/include/foundation.h:160-178`

Add after the `__x86_64__` case:

```c
#elif defined(__arm64__)
#define __64_BIT__ 1
#define __LITTLE_ENDIAN__ 1
#define __ARM64__ 1
#define __LP64__ 1
#define __HUGE__ 1
```

This is the same as the iOS ARM64 block at `foundation.h:271-276`.

### 5.2 — Update build config for ARM64

**File:** `config/mac.gypi`

- Set `MACOSX_DEPLOYMENT_TARGET[arch=arm64]` to `11.0` (Big Sur minimum)
- Set `target_sdk` to `macosx11.0` or later for ARM64 builds
- Ensure `ARCHS` can accept `arm64` (already handled by using `<(target_arch)` from Plan 01)

**File:** `config.sh:249-251`

Support `TARGET_ARCH="x86_64 arm64"` for universal binary builds. The `config.sh` already passes `target_arch` through to GYP, and Xcode handles multi-arch `ARCHS` values.

### 5.3 — Verify deployment code handles ARM64

**File:** `engine/src/deploy_macosx.cpp`

The deployment code already handles `CPU_TYPE_ARM64` and `kMCDeployArchitecture_ARM64` (see `deploy_macosx.cpp:1147-1148`, `deploy.h:32`). Verify:

- Fat binary generation includes ARM64 slices correctly
- The `diet_include_arch` function (`deploy_macosx.cpp:2249-2267`) handles `CPU_TYPE_ARM64` — currently it does **not** have a case for it. Add:
  ```cpp
  case CPU_TYPE_ARM64:
      return p_params -> keep_arm64;
  ```

- Add `keep_arm64` field to `MCDeployDietParameters` struct
- Add parsing of `"keep_arm64"` key in `deploy.cpp` (alongside existing `keep_arm` at line 879)

### 5.4 — Verify no architecture-specific assembly

The codebase has no inline assembly (confirmed during analysis). No assembly changes needed for ARM64.

### 5.5 — Test universal binary generation

Build both `x86_64` and `arm64` slices and combine into a universal binary:

```bash
# Build x86_64
TARGET_ARCH=x86_64 make config-mac && make compile-mac

# Build arm64
TARGET_ARCH=arm64 make config-mac && make compile-mac

# Combine (or use TARGET_ARCH="x86_64 arm64" if GYP/Xcode handles it)
lipo -create -output LiveCode-universal build-mac/x86_64/LiveCode build-mac/arm64/LiveCode
```

### 5.6 — Verify Rosetta 2 compatibility

Even with a native ARM64 build, verify that:
- The x86_64 build runs correctly under Rosetta 2 on Apple Silicon
- No assumptions about page size (ARM64 macOS uses 16KB pages vs x86_64's 4KB)
- The `MACHO_ALIGNMENT` in `deploy_macosx.cpp:1128` (currently 16384) is appropriate for ARM64

## Status

- [x] 5.1 — Add `__arm64__` to macOS foundation.h
- [x] 5.2 — Update build config for ARM64
- [x] 5.3 — Fix deployment code for ARM64 (diet_include_arch, keep_arm64)
- [x] 5.4 — Verify no architecture-specific assembly
- [ ] 5.5 — Test universal binary generation
- [ ] 5.6 — Verify Rosetta 2 compatibility and page size
