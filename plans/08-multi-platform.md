# Plan 08: Multi-Platform Support (Linux ARM, Windows x64, Raspberry Pi)

## Objective

Extend the build system to support all requested target platforms beyond macOS:
- Linux ARM 32-bit (Raspberry Pi 1/2/3/Zero)
- Linux ARM64/aarch64 (Raspberry Pi 4/5 64-bit)
- Windows x86_64 (64-bit)
- Retain existing Linux x86, x86_64, and Windows x86 support

## Completed Work

### 8.1 — Add Linux ARM64 (`__aarch64__`) to `foundation.h`

**File:** `libfoundation/include/foundation.h`

Added `__aarch64__` case to both the Linux and Android architecture sections:
```c
#elif defined(__aarch64__)
#define __64_BIT__ 1
#define __LITTLE_ENDIAN__ 1
#define __ARM64__ 1
#define __LP64__ 1
#define __HUGE__ 1
```

The Linux section already had `__arm__` (32-bit ARM) support. The iOS section already had `__arm64__`. The macOS section already had `__arm64__` (added in Plan 05).

### 8.2 — Add new platforms to `config.sh`

**File:** `config.sh`

- Added `linux-arm`, `linux-arm64`, `win-x86_64` to platform validation
- Added architecture defaults: `linux-arm` → `arm`, `linux-arm64` → `arm64`, `win-x86_64` → `x86_64`
- Updated `guess_platform()` to auto-detect ARM Linux hosts via `uname -m` (armv6l, armv7l, aarch64)
- Pass `target_arch` to Windows gyp invocation (was previously missing)
- Updated help text with new platforms

### 8.3 — Add ARM/ARM64 host detection to `arch.gypi`

**File:** `config/arch.gypi`

Added detection for:
- `arm`, `armv6l`, `armv7l`, `armv7hl` → `host_arch: 'arm'`
- `aarch64`, `arm64` → `host_arch: 'arm64'`

### 8.4 — Pass `target_arch` to Windows gyp

**File:** `config.sh`

The Windows gyp invocation was missing `-Dtarget_arch=${TARGET_ARCH}`. Now included so `win-x86_64` builds get the correct architecture.

## Build Target Matrix

| Platform | Command | Target Arch | Status |
|----------|---------|-------------|--------|
| macOS Universal | `./config.sh --platform mac` | `i386 x86_64` | ✅ Config ready |
| macOS x64 | `TARGET_ARCH=x86_64 ./config.sh --platform mac` | `x86_64` | ✅ Config ready |
| macOS ARM64 | `TARGET_ARCH=arm64 ./config.sh --platform mac` | `arm64` | ✅ Config ready |
| macOS 32-bit | `TARGET_ARCH=i386 ./config.sh --platform mac` | `i386` | ✅ Config ready |
| Linux x86 | `./config.sh --platform linux-x86` | `x86` | ✅ Already worked |
| Linux x86_64 | `./config.sh --platform linux-x86_64` | `x86_64` | ✅ Already worked |
| Linux ARM (Pi 32-bit) | `./config.sh --platform linux-arm` | `arm` | ✅ Config ready |
| Linux ARM64 (Pi 64-bit) | `./config.sh --platform linux-arm64` | `arm64` | ✅ Config ready |
| Windows x86 | `./config.sh --platform win-x86` | `x86` | ✅ Already worked |
| Windows x64 | `./config.sh --platform win-x86_64` | `x86_64` | ⚠️ Needs GetWindowLong audit |

## Remaining Work

### 8.5 — Windows x64 `GetWindowLong`/`SetWindowLong` audit

**File:** `engine/src/w32stack.cpp`

Several calls to `GetWindowLong`/`SetWindowLong` need to be changed to `GetWindowLongPtr`/`SetWindowLongPtr` for 64-bit Windows compatibility. Key issue: line 447 stores an `HWND` via `(LONG)` cast which would truncate on x64.

Priority: Low (only needed when actually building for Windows x64).

### 8.6 — Cross-compilation support for Linux ARM

Building for Raspberry Pi from x86/x86_64 Linux requires a cross-toolchain:
- 32-bit: `gcc-arm-linux-gnueabihf`
- 64-bit: `gcc-aarch64-linux-gnu`

The `config.sh` already passes `target_arch` to gyp for Linux builds. The cross-compiler needs to be set via `CC`, `CXX`, `AR`, etc. environment variables.

## Status

- [x] 8.1 — Add Linux ARM64 to foundation.h
- [x] 8.2 — Add new platforms to config.sh
- [x] 8.3 — Add ARM/ARM64 host detection to arch.gypi
- [x] 8.4 — Pass target_arch to Windows gyp
- [ ] 8.5 — Windows x64 GetWindowLong/SetWindowLong audit
- [ ] 8.6 — Cross-compilation support for Linux ARM
