# Plan 09: Build Prebuilt Dependencies & SDK Bootstrap

## Objective

Create an infallible build script that:
1. Detects and validates the available Xcode/SDK setup
2. Pre-fetches any missing SDK components needed for 10.9–10.14 targets
3. Builds all prebuilt dependencies (OpenSSL, Curl, ICU) for all target architectures
4. Supports macOS (i386, x86_64, arm64), Linux (x86, x86_64, arm, arm64), Windows (x86, x86_64)

## Background

The existing `prebuilt/` directory has build scripts for OpenSSL, Curl, and ICU, but:
- `platform.inc` hardcodes Xcode 3.2.6 / MacOSX10.5.sdk (ancient)
- No ARM64 macOS support
- No Linux ARM/ARM64 support
- No Windows x64 support
- The `fetch-libraries.sh` downloads prebuilt binaries from `downloads.livecode.com` (likely defunct)

## Dependencies to Build

| Library | Version | Used By | Notes |
|---------|---------|---------|-------|
| OpenSSL | 1.1.1w | libcurl, engine | TLS support (upgraded from 1.0.1s for arm64) |
| Curl | 7.88.1 | engine | HTTP/FTP client (upgraded from 7.47.1 for OpenSSL 1.1.x) |
| ICU | 67.1 | libskia, text rendering | Unicode support (upgraded from 55.1 for arm64) |
| CEF | (version file) | Browser widget | Chromium Embedded Framework |

## Tasks

### 9.1 — Update `platform.inc` for modern Xcode

- Remove hardcoded Xcode 3.2.6 path
- Auto-detect Xcode developer directory via `xcode-select -p`
- Auto-detect available SDKs via `xcodebuild -showsdks`
- Support macOS 10.9–14.x SDKs
- Add arm64 architecture support for macOS
- Add arm/arm64 architecture support for Linux

### 9.2 — Update `build-openssl.sh` for new architectures

- Add `darwin64-arm64-cc` spec for macOS ARM64
- Add `linux-aarch64` spec for Linux ARM64
- Add `linux-generic32` with ARM cross-compiler for Linux ARM

### 9.3 — Update `build-curl.sh` for new architectures

- Add ARM64 cross-compile support for macOS
- Add ARM/ARM64 cross-compile support for Linux

### 9.4 — Update `build-icu.sh` for new architectures

- Add ARM64 support for macOS
- Add ARM/ARM64 cross-compile support for Linux

### 9.5 — Update `fetch-libraries.sh` for new platforms

- Add `linux-arm`, `linux-arm64`, `win-x86_64` to platform list
- Add architecture lists for new platforms

### 9.6 — Create SDK bootstrap / validation script

Create `prebuilt/bootstrap-sdk.sh` that:
- Detects installed Xcode version
- Lists available macOS SDKs
- Validates that at least one SDK >= 10.9 is available
- If only modern SDKs (12+) are available, warns about 32-bit deprecation
- Downloads Xcode legacy tools if needed (for 10.9–10.14 targeting)
- Sets up the correct SDK path for the build scripts

### 9.7 — Update Makefile for new platforms

- Add `linux-arm` and `linux-arm64` to LINUX_ARCHS
- Update `guess_linux_arch` to detect ARM
- Add `win-x86_64` default target

## Status

- [x] 9.1 — Update platform.inc for modern Xcode
- [x] 9.2 — Update build-openssl.sh for new architectures (upgraded to 1.1.1w)
- [x] 9.3 — Update build-curl.sh for new architectures
- [x] 9.4 — Update build-icu.sh for new architectures
- [x] 9.5 — Update fetch-libraries.sh for new platforms
- [x] 9.6 — Create SDK bootstrap / validation script
- [x] 9.7 — Update Makefile for new platforms

## Build Test Results

- [x] OpenSSL 1.1.1w x86_64 macOS — builds OK
- [x] OpenSSL 1.1.1w arm64 macOS — builds OK (native target, no patching needed)
- [x] Universal fat library (x86_64 + arm64) — lipo OK
- [x] Curl 7.88.1 x86_64 macOS — builds OK
- [x] Curl 7.88.1 arm64 macOS — builds OK
- [x] Universal Curl fat library (x86_64 + arm64) — lipo OK
- [x] ICU 67.1 x86_64 macOS — builds OK
- [x] ICU 67.1 arm64 macOS — builds OK (native build, no cross-compile needed on arm64)
- [x] Universal ICU fat libraries (x86_64 + arm64) — lipo OK
- [ ] OpenSSL i386 macOS — needs 10.14 machine
- [ ] Curl i386 macOS — needs 10.14 machine
- [ ] ICU i386 macOS — needs 10.14 machine
