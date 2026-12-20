# Plan 02: Fix 32-bit Assumptions in Foundation & Engine

## Objective

Fix hardcoded 32-bit assumptions and pointer-size truncations that will break when compiling for 64-bit (x86_64 or arm64).

## Tasks

### 2.1 — Add `__arm64__` case to macOS section of `foundation.h`

**File:** `libfoundation/include/foundation.h:160-178`

The Mac section currently handles `__i386`, `__ppc__`, and `__x86_64__` but has no `__arm64__` case. Add:

```c
#elif defined(__arm64__)
#define __64_BIT__ 1
#define __LITTLE_ENDIAN__ 1
#define __ARM64__ 1
#define __LP64__ 1
#define __HUGE__ 1
```

This mirrors the iOS ARM64 block at `foundation.h:271-276`.

### 2.2 — Fix `stackcache.cpp` hardcoded UINTPTR_MAX

**File:** `engine/src/stackcache.cpp:28-31`

Currently:
```cpp
#define UINDEX_MAX UINT32_MAX
#define UINDEX_MIN UINT32_MIN
#define UINTPTR_MAX UINT32_MAX
#define UINTPTR_MIN UINT32_MIN
```

The `UINTPTR_MAX`/`UINTPTR_MIN` defines are wrong for 64-bit — they truncate pointer-sized values. These local defines should be removed and the standard values from `foundation.h` used instead. The `UINDEX_MAX`/`UINDEX_MIN` defines are fine (uindex_t is always uint32_t).

### 2.3 — Fix pointer-to-uint32 truncation in `customprinter.cpp`

**File:** `engine/src/customprinter.cpp:188`
```cpp
r_image . id = (uint32_t)(intptr_t)p_image;
```

**File:** `engine/src/customprinter.cpp:579`
```cpp
t_image . id = (uint32_t)(intptr_t)p_mark -> image . descriptor . data_bits;
```

These cast a pointer to `uint32_t` via `intptr_t`, truncating on 64-bit. The `id` field is used as an opaque identifier passed to the printer device. Options:
- Widen the `id` field to `uintptr_t` (preferred if the struct is internal)
- Use a hash of the pointer instead
- Use a counter/registry if the struct is part of a stable ABI

**Action:** Check `MCCustomPrinterImage` struct definition to determine if the `id` field can be widened.

### 2.4 — Audit for other pointer-to-32-bit casts

Search the engine for patterns like `(uint32_t)(intptr_t)`, `(uint32_t)ptr`, or `(int32_t)ptr` that would truncate on 64-bit:

```bash
grep -rn '(uint32_t)(intptr_t)' engine/src/ libfoundation/src/ libgraphics/src/
grep -rn '(int32_t)(intptr_t)' engine/src/ libfoundation/src/ libgraphics/src/
```

Fix any found by widening the target type or using `uintptr_t`/`intptr_t`.

### 2.5 — Verify `hash_t` type works on 64-bit

**File:** `libfoundation/include/foundation.h:501-525`

Under `__HUGE__` (64-bit), `hash_t` becomes `uint64_t` while `uindex_t` stays `uint32_t`. Verify all hash table implementations handle this correctly. The hash table size arrays in `stackcache.cpp` and `foundation-value.cpp` already have `#ifdef __HUGE__` guards for larger table sizes — verify these are adequate.

### 2.6 — Verify `FORMAT_ARG` sizing in string formatting

**File:** `libfoundation/src/foundation-string.cpp:836-842`

```cpp
#if defined(__32_BIT__)
#define FORMAT_ARG_32_BIT 1
#define FORMAT_ARG_64_BIT 2
#elif defined(__64_BIT__)
#define FORMAT_ARG_32_BIT 1
#define FORMAT_ARG_64_BIT 1
#endif
```

This is already correct — on 64-bit, both 32-bit and 64-bit args consume 1 slot (since `va_arg` uses `uintptr_t`). No change needed, but verify it compiles.

## Status

- [ ] 2.1 — Add `__arm64__` to macOS section of foundation.h
- [ ] 2.2 — Fix stackcache.cpp UINTPTR defines
- [ ] 2.3 — Fix customprinter.cpp pointer truncation
- [ ] 2.4 — Audit for other pointer-to-32-bit casts
- [ ] 2.5 — Verify hash_t on 64-bit
- [ ] 2.6 — Verify FORMAT_ARG sizing
