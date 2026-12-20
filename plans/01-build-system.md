# Plan 01: Update Build System for 64-bit and ARM64

## Objective

Update the GYP build configuration and `config.sh` to support `x86_64` and `arm64` target architectures for macOS.

## Files to Modify

- `config/mac.gypi` — Xcode build settings for macOS
- `config.sh` — Build configuration script (architecture defaults)

## Tasks

### 1.1 — Update `config.sh` default architecture

**File:** `config.sh:249-251`

Currently:
```bash
mac*|ios*)
  case ${XCODE_TARGET_SDK} in
    macosx*)         TARGET_ARCH="i386" ;;
```

Change to:
```bash
macosx*)         TARGET_ARCH="x86_64" ;;
```

Allow `TARGET_ARCH` to be overridden via environment variable (already supported — `config.sh:243` checks `if test -z "$TARGET_ARCH"`).

For universal builds, allow: `TARGET_ARCH="x86_64 arm64"`.

### 1.2 — Update `config/mac.gypi` architecture settings

**File:** `config/mac.gypi:169-197`

Currently all three configurations (Debug/Release/Fast) hardcode:
```python
'ARCHS': 'i386',
```

Change to use the `target_arch` variable (as iOS already does in `ios.gypi:194`):
```python
'ARCHS': '<(target_arch)',
```

### 1.3 — Update deployment target

**File:** `config/mac.gypi:27`

Currently:
```python
'MACOSX_DEPLOYMENT_TARGET': '10.6',
```

- For x86_64: bump to at least `10.7` (first OS to drop 32-bit kernel support).
- For arm64: must be `11.0` (Big Sur minimum for Apple Silicon).

Consider making this conditional on target architecture:
```python
'MACOSX_DEPLOYMENT_TARGET[arch=x86_64]': '10.7',
'MACOSX_DEPLOYMENT_TARGET[arch=arm64]': '11.0',
```

### 1.4 — Update default SDK

**File:** `config/mac.gypi:4`

Currently:
```python
'target_sdk%': 'macosx10.8',
```

Update to a more modern SDK. At minimum `macosx10.9` (first to support ARC, etc.). For ARM64, use `macosx11.0` or later.

### 1.5 — Add CLANG_CXX_LIBRARY setting

**File:** `config/mac.gypi` (xcode_settings block)

iOS already sets `'CLANG_CXX_LIBRARY': 'libc++'` (`ios.gypi:36`). macOS does not. Add this to ensure 64-bit builds use the modern C++ standard library instead of the deprecated libstdc++.

### 1.6 — Verify GYP generates correct Xcode project

After changes, run:
```bash
make config-mac
```
and verify the generated Xcode project targets the correct architecture(s).

## Status

- [x] 1.1 — Update config.sh default arch (now `i386 x86_64` universal)
- [x] 1.2 — Update mac.gypi ARCHS to use target_arch
- [x] 1.3 — Update deployment target (10.7, arm64 override to 11.0)
- [x] 1.4 — Update default SDK (macosx10.9)
- [x] 1.5 — Add CLANG_CXX_LIBRARY (libc++)
- [ ] 1.6 — Verify generated project
