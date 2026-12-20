# LiveCode macOS 64-bit & ARM Modernisation — Master Plan

## Goal

Produce multi-architecture builds of the LiveCode engine across all supported platforms:

- **macOS**: Universal (i386 + x86_64), x86_64-native, ARM64 (Apple Silicon), 32-bit i386
- **Linux**: x86 (32-bit), x86_64 (64-bit), ARM 32-bit (Raspberry Pi), ARM64/aarch64 (Pi 4/5 64-bit)
- **Windows**: x86 (32-bit), x86_64 (64-bit)

## Current State

- macOS build was hardcoded to 32-bit `i386` only — **now updated** to universal `i386 x86_64` default.
- The codebase already has 64-bit support for Linux x86_64 and Windows x64.
- iOS already supports ARM64 (`foundation.h`, `ios.gypi`, deployment code).
- A Cocoa migration was started in 6.7, replacing most Carbon APIs.
- The `feature-cocoa.md` doc explicitly states 64-bit was the end goal.
- **Completed**: Build system, foundation layer, third-party lib configs, deploy system, multi-platform config.sh.

## Primary Blocker

`MCQuickDrawContext` (`osxcontext.cpp`) uses QuickDraw APIs that are 32-bit-only with no 64-bit equivalents. This rendering context must be replaced with Core Graphics.

## Work Streams

| # | Plan File | Description | Priority | Status |
|---|-----------|-------------|----------|--------|
| 1 | `01-build-system.md` | Update build config for x86_64 and arm64 | High | ✅ Done |
| 2 | `02-foundation-layer.md` | Fix 32-bit assumptions in foundation & engine | High | ✅ Done |
| 3 | `03-replace-quickdraw.md` | Replace QuickDraw rendering context with Core Graphics | High | Pending |
| 4 | `04-remove-carbon.md` | Remove remaining Carbon/QuickTime dependencies | High | Pending |
| 5 | `05-arm64-macos.md` | Add ARM64 macOS support (after 64-bit port works) | Medium | ✅ Done |
| 6 | `06-thirdparty-libs.md` | Build all third-party libraries for new architectures | Medium | ✅ Done |
| 7 | `07-testing.md` | Testing and verification strategy | Medium | Pending |
| 8 | `08-multi-platform.md` | Linux ARM/ARM64, Windows x64, Raspberry Pi | Medium | ✅ Done |
| 9 | `09-prebuilts.md` | Build prebuilt dependencies & SDK bootstrap script | High | In Progress |

## Execution Order

```
01-build-system ─┐
02-foundation ────┤
                 ├──> 03-replace-quickdraw ──> 04-remove-carbon ──> 07-testing
06-thirdparty ────┘                                                    │
                                                                       v
08-multi-platform ──> 09-prebuilts ──────────────────────────────> 07-testing
```

## Success Criteria

- [ ] `make config-mac && make compile-mac` produces an x86_64 engine binary
- [ ] Engine runs on 64-bit macOS with full rendering fidelity
- [ ] Engine runs on ARM64 macOS (native or via universal binary)
- [ ] `./config.sh --platform linux-arm` builds for Raspberry Pi 32-bit
- [ ] `./config.sh --platform linux-arm64` builds for Raspberry Pi 64-bit
- [ ] `./config.sh --platform win-x86_64` generates x64 project files
- [ ] All existing tests pass on both architectures
- [ ] No Carbon or QuickDraw headers remain in the build
