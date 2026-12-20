# Plan 03: Replace QuickDraw Rendering Context with Core Graphics

## Objective

Replace `MCQuickDrawContext` — which uses 32-bit-only QuickDraw APIs — with a Core Graphics (Quartz) based rendering context. This is the **largest single piece of work** in the modernisation effort.

## Background

`MCQuickDrawContext` (`engine/src/osxcontext.cpp`, `engine/src/osxcontext.h`) is the macOS implementation of the `MCContext` abstract rendering interface. It uses QuickDraw APIs extensively:

- **GWorld/PixMap**: `NewGWorld`, `DisposeGWorld`, `GetGWorldPixMap`, `LockPixels`, `UnlockPixels`, `GetPixBaseAddr`, `GetPixRowBytes`, `GetPixBounds`
- **Drawing**: `MoveTo`, `LineTo`, `FrameRect`, `PaintRect`, `EraseRect`, `ClipRect`, `CopyBits`
- **Pen state**: `PenMode`, `PenSize`, `PenPat`, `ForeColor`, `BackColor`
- **Text**: `DrawText`, `ATSUDrawText`, `ATSUCreateTextLayout`, `GetThemeTextDimensions`, `DrawThemeTextBox`
- **Patterns**: `PixPatHandle`, `DisposePixPat`, `NewPixPat`
- **Regions**: `NewRgn`, `DisposeRgn`, `RectRgn`

All of these are unavailable in 64-bit macOS.

## Approach

Create a new `MCCGContext` (or `MCOSXCGContext`) class that implements the same `MCContext` interface using:
- **Core Graphics** (`CGContextRef`) for all drawing operations
- **Core Text** for text rendering (replacing ATSUI)
- **CGLayer** or offscreen `CGContext` for layer compositing

### 3.1 — Create new Core Graphics context class

**New files:**
- `engine/src/osxcgcontext.h` — Class declaration
- `engine/src/osxcgcontext.mm` — Implementation

**Reference:** The existing `MCQuickDrawContext::lock_as_cg()` / `unlock_as_cg()` methods (`osxcontext.h:164-165`) already provide a `CGContextRef` from a QuickDraw port — this shows the bridge pattern that exists. The new class should eliminate the QuickDraw middleman entirely.

The class must implement all pure virtual methods of `MCContext` (defined in `engine/src/context.h`):
- `begin()`, `begin_with_effects()`, `end()`
- `setclip()`, `getclip()`, `clearclip()`
- `setorigin()`, `clearorigin()`
- `setquality()`, `setfunction()`, `getfunction()`, `setopacity()`, `getopacity()`
- `setforeground()`, `setbackground()`, `setdashes()`, `setfillstyle()`, `getfillstyle()`
- `setlineatts()`, `setgradient()`
- `drawline()`, `drawlines()`, `drawsegments()`, `drawtext()`, `drawrect()`, `fillrect()`, `fillrects()`
- `fillpolygon()`, `drawroundrect()`, `fillroundrect()`, `drawarc()`, `drawsegment()`, `fillarc()`
- `drawpath()`, `fillpath()`
- `draweps()`, `drawpict()`, `drawimage()`, `drawlink()`
- `textwidth()`
- `applywindowshape()`, `drawtheme()`, `copyarea()`, `combine()`
- `clear()`, `computemaskregion()`, `lock()`, `unlock()`
- `getdepth()`, `getblack()`, `getwhite()`, `getgray()`, `getbg()`
- `setexternalalpha()`
- `gettype()`, `changeopaque()`, `setprintmode()`

### 3.2 — Implement layer management with Core Graphics

Replace QuickDraw GWorld-based layers with:
- Offscreen `CGContext` created via `CGBitmapContextCreate`
- Track layers as a linked list (same structure as current `Layer` struct)
- Use `CGContextDrawImage` or direct pixel buffer compositing for layer `end()`

The existing surface combiner functions (`surface_merge`, `surface_combine_blendSrcOver_*`) operate on raw pixel buffers and are architecture-independent — they can be reused.

### 3.3 — Implement text rendering with Core Text

Replace ATSUI/ThemeTextBox usage with:
- `CTFontCreateWithName` / `CTFontCreateWithFontDescriptor` for font management
- `CTLine` / `CTLineDraw` for text drawing
- `CTLineGetTypographicBounds` for text measurement

### 3.4 — Implement pattern fills with Core Graphics

Replace `PixPatHandle`/`CopyBits` pattern tiling with:
- `CGPatternCreate` + `CGContextSetFillPattern` for pattern fills
- Or manually tile using `CGContextDrawImage` in a loop (simpler, matches existing approach)

### 3.5 — Wire up the new context

**Files to modify:**
- `engine/src/osxdc.h` / `osxdc.cpp` — Where `MCQuickDrawContext` is instantiated; switch to new class
- `engine/src/mac-core.mm` — Platform layer that creates rendering contexts
- Any code that calls `MCQuickDrawContext::create_with_port()` or `create_with_parameters()`

### 3.6 — Remove or gate `osxcontext.cpp`/`osxcontext.h`

Once the new context is working:
- Remove `osxcontext.cpp` and `osxcontext.h` entirely, OR
- Keep them behind `#ifdef __32_BIT__` for legacy 32-bit builds (not recommended — adds maintenance burden)

## Key Risks

- **Rendering fidelity**: QuickDraw has specific behaviours (pen positioning, rasterization rules) that may differ subtly from Core Graphics. Visual regression testing is essential.
- **Performance**: Core Graphics may have different performance characteristics. The surface combiner functions should be reused for pixel-level compositing to maintain parity.
- **Text metrics**: ATSUI and Core Text may produce slightly different text measurements, affecting field layout.

## Status

- [ ] 3.1 — Create `osxcgcontext.h` / `osxcgcontext.mm` with all MCContext methods
- [ ] 3.2 — Implement layer management with offscreen CGContexts
- [ ] 3.3 — Implement Core Text text rendering
- [ ] 3.4 — Implement pattern fills with CGPattern
- [ ] 3.5 — Wire up new context in platform layer
- [ ] 3.6 — Remove old QuickDraw context
