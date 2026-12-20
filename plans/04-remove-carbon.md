# Plan 04: Remove Remaining Carbon/QuickTime Dependencies

## Objective

Remove or replace all remaining Carbon and QuickTime API usage so the codebase compiles cleanly in 64-bit (where Carbon/QuickTime are unavailable).

## Background

The Cocoa migration in 6.7 replaced *most* Carbon usage with Cocoa. However, 14 files still include `<Carbon/Carbon.h>` or `<QuickTime/QuickTime.h>` (via `osxprefix.h`). Some of these are the QuickDraw context (handled in Plan 03), but others use Carbon for non-rendering purposes.

## Files with Carbon/QuickTime Includes

| File | Include | Notes |
|------|---------|-------|
| `engine/src/osxprefix.h` | `<Carbon/Carbon.h>`, `<QuickTime/QuickTime.h>` | Master prefix — included by many files |
| `engine/src/osxcontext.cpp` | via `osxprefix.h` | QuickDraw context (Plan 03) |
| `engine/src/osxcontext.h` | via `osxprefix.h` | QuickDraw context (Plan 03) |
| `engine/src/mac-core.mm` | `<Cocoa/Cocoa.h>`, `<Carbon/Carbon.h>` | Platform layer — check what Carbon is still needed |
| `engine/src/mac-abort.mm` | via `osxprefix.h` | `CheckEventQueueForUserCancel` |
| `engine/src/mac-cursor.mm` | via `osxprefix.h` | Cursor management |
| `engine/src/mac-dialog.mm` | via `osxprefix.h` | Dialog handling |
| `engine/src/mac-menu.mm` | via `osxprefix.h` | Menu handling |
| `engine/src/mac-pasteboard.mm` | via `osxprefix.h` | Clipboard/pasteboard |
| `engine/src/mac-qt-recorder.mm` | via `osxprefix.h` | QuickTime sound recording |
| `engine/src/mac-window.mm` | via `osxprefix.h` | Window management |
| `engine/src/sysosxrandom.cpp` | via `osxprefix.h` | Random number generation |
| `engine/src/player-legacy.cpp` | `<QuickTime/QuickTime.h>` | Legacy QuickTime player |
| `engine/src/quicktime.cpp` | `<QuickTime/QuickTime.h>` | QuickTime integration |
| `engine/src/cgimageutil.cpp` | via `osxprefix.h` | CG image utilities |
| `engine/src/desktop-dc.cpp` | via `osxprefix.h` | Desktop device context |

## Tasks

### 4.1 — Rewrite `osxprefix.h`

**File:** `engine/src/osxprefix.h`

Currently includes `<Carbon/Carbon.h>` and `<QuickTime/QuickTime.h>` unconditionally. Replace with:
- `<Cocoa/Cocoa.h>` (provides Core Graphics, Core Text, AppKit)
- `<CoreFoundation/CoreFoundation.h>`
- Individual headers for any specific APIs still needed

Remove the `pStrcpy` function (uses `BlockMove` — Carbon) and `MCS_path2FSSpec` declaration (uses `FSSpec` — Carbon). Replace with modern equivalents if still used.

### 4.2 — Audit and replace Carbon APIs in platform files

For each `mac-*.mm` file, identify what Carbon APIs are still used and replace:

- **`mac-abort.mm`**: `CheckEventQueueForUserCancel()` → use `NSAbortRenderingCheck` or a Cocoa equivalent
- **`mac-cursor.mm`**: Carbon cursor APIs → `NSCursor` / `NSImage`
- **`mac-dialog.mm`**: Carbon dialog APIs → `NSAlert` / `NSOpenPanel` / `NSSavePanel`
- **`mac-menu.mm`**: Carbon menu APIs → `NSMenu` / `NSMenuItem`
- **`mac-pasteboard.mm`**: Carbon scrap/clipboard → `NSPasteboard`
- **`mac-window.mm`**: Carbon window APIs → `NSWindow` (check what's left after 6.7 migration)
- **`sysosxrandom.cpp`**: Check if it uses Carbon for entropy — likely replace with `SecRandomCopyBytes`
- **`desktop-dc.cpp`**: Check Carbon usage — likely `GetMainDevice()` / `GDHandle` → replace with NSScreen

### 4.3 — Handle QuickTime dependencies

**Files:** `engine/src/quicktime.cpp`, `engine/src/player-legacy.cpp`, `engine/src/mac-qt-recorder.mm`

The `dontUseQT` property is already true by default on Mac (per `feature-cocoa.md`), and AVKit is used on 10.8+. Options:

1. **Gate QuickTime code behind `#ifdef __32_BIT__`** — preserves legacy 32-bit builds
2. **Remove QuickTime code entirely** — cleaner, but loses legacy support
3. **Replace with AVFoundation** — most thorough, but significant work

Recommendation: Gate behind `#ifdef __32_BIT__` for now, with a note that full removal should follow once 32-bit support is dropped.

### 4.4 — Verify no Carbon types remain in headers

Search for Carbon types that may leak into shared headers:
- `CGrafPtr`, `GWorldPtr`, `PixMapHandle`, `GDevice`, `GDHandle`
- `FSSpec`, `FSRef`
- `RgnHandle`, `Pattern`, `PixPatHandle`
- `OSErr`, `OSStatus`
- `Rect`, `Point`, `BitMap`

These should not appear in any header that is included by architecture-independent code.

### 4.5 — Update GYP build files

Remove any Carbon/QuickTime framework link flags from `.gyp` files and add:
- `Cocoa.framework`
- `CoreFoundation.framework`
- `CoreGraphics.framework`
- `CoreText.framework`
- `AVKit.framework` (if replacing QuickTime player)
- `AVFoundation.framework` (if replacing QuickTime recording)

## Status

- [ ] 4.1 — Rewrite osxprefix.h
- [ ] 4.2 — Audit and replace Carbon APIs in mac-*.mm files
- [ ] 4.3 — Handle QuickTime dependencies
- [ ] 4.4 — Verify no Carbon types in shared headers
- [ ] 4.5 — Update GYP framework links
