# Plan 06: Build Third-Party Libraries for New Architectures

## Objective

Ensure all third-party libraries in `livecode-thirdparty/` compile and link correctly for x86_64 and arm64 macOS.

## Background

The `livecode-thirdparty/` directory contains prebuilt libraries and source for dependencies. These were built for `i386` and need to be rebuilt or reconfigured for 64-bit architectures.

## Libraries to Audit

Based on the directory structure:

| Library | Location | Notes |
|---------|----------|-------|
| libpng | `livecode-thirdparty/libpng/` | Image format support |
| libfreetype | `livecode-thirdparty/libfreetype/` | Font rendering |
| libz | `livecode-thirdparty/libz/` | Compression |
| libjpeg | `livecode-thirdparty/libjpeg/` (if present) | Image format |
| Other libs | `livecode-thirdparty/` | Audit all subdirs |

## Tasks

### 6.1 — Inventory all third-party libraries

List all libraries in `livecode-thirdparty/` and check:
- Do they have prebuilt binaries? What architecture?
- Do they have build scripts / Makefiles?
- Are they referenced in GYP files?

```bash
find livecode-thirdparty -name "*.a" -o -name "*.dylib" | head -50
find livecode-thirdparty -name "Makefile" -o -name "CMakeLists.txt" -o -name "*.gyp" | head -50
```

### 6.2 — Check prebuilt binaries architecture

```bash
for f in $(find livecode-thirdparty -name "*.a" -o -name "*.dylib"); do
    echo "=== $f ==="
    lipo -info "$f" 2>/dev/null || file "$f"
done
```

Any prebuilt `i386`-only binaries will need to be rebuilt from source for x86_64 and arm64.

### 6.3 — Rebuild libraries from source

For each library that has source:
1. Update build configuration for x86_64 and arm64
2. Build both architectures
3. Create universal binaries where appropriate using `lipo`

### 6.4 — Update GYP files for new library paths

**Files:** Various `.gyp` files in `livecode-thirdparty/`

Update library search paths, architecture flags, and include paths as needed.

### 6.5 — Replace any prebuilt-only libraries

If any third-party library only has prebuilt i386 binaries with no source:
- Find the upstream source and build from it
- Or find a modern replacement
- Or remove the dependency if it's optional

### 6.6 — Verify linking

After rebuilding, verify that the engine links successfully:
```bash
TARGET_ARCH=x86_64 make config-mac && make compile-mac
```

Check for any missing symbol or architecture mismatch errors.

## Status

- [x] 6.1 — Inventory all third-party libraries (all built from source, no prebuilt binaries)
- [x] 6.2 — Check prebuilt binaries architecture (none found — all source-based via GYP)
- [x] 6.3 — Rebuild libraries from source for x86_64 (libpq config created, others arch-agnostic)
- [x] 6.4 — Update GYP files (libpq.gyp updated with new config headers)
- [x] 6.5 — Replace prebuilt-only libraries (none needed — all have source)
- [ ] 6.6 — Verify linking for x86_64
- [x] 6.7 — Rebuild libraries for arm64 (libpq arm64 config created)
- [ ] 6.8 — Verify linking for arm64

## Completed Work

### libpq (PostgreSQL client)
- Created `pg_config.mac.x86_64.h` and `pg_config.mac.arm64.h` with correct LP64 values
  (`SIZEOF_SIZE_T=8`, `SIZEOF_UNSIGNED_LONG=8`, `MAXIMUM_ALIGNOF=8`, `HAVE_LONG_INT_64=1`, `INT64_FORMAT="%ld"`)
- Updated `pg_config.h` selector to route by architecture (`__x86_64__`, `__arm64__`), i386 fallback retained
- Added new files to `libpq.gyp` source list

### libiodbc (ODBC driver manager)
- Config is architecture-agnostic (no size-specific defines)
- Updated `config.h` selector to explicitly check `__ppc__` instead of relying on `MAC_OS_X_VERSION_MIN_REQUIRED`

### Skia
- Already has SSE2 and ARM NEON sources with runtime detection — no changes needed

### Deploy/Standalone System
- Added `keep_arm64` field to `MCDeployDietParameters` in `deploy.h`
- Added `CPU_TYPE_ARM64` case in `deploy_macosx.cpp:diet_include_arch`
- Added `keep_arm64` parameter parsing in `deploy.cpp`
