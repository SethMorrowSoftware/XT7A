# stack-decoder

A standalone command-line tool that converts LiveCode / OpenXTalk binary stack
files (`.livecode`, `.livecodestack`, `.oxtstack`, `.rev`) to and from a
human-editable JSON text format called **`.oxtstrings`**.

The binary stack format is proprietary and not text-editable. This tool makes
it text-editable: decode a binary stack to `.oxtstrings`, edit it in any text
or code editor, then encode it back to a binary stack. The round trip is
**byte-exact** for unedited content.

## Features

- **Self-contained**: no LiveCode engine, no external libraries, no runtime
  dependency. A single static C++ binary.
- **Cross-platform**: builds on macOS (x64/arm64), Linux (x64/arm64 incl.
  Raspberry Pi 4/5 64-bit), and Windows (x64).
- **Full-fidelity round trip**: every byte of the original is preserved.
  Editable fields (scripts, names, rects, custom properties, fonts, colors,
  flags) are fully parsed and re-serialized; binary or rarely-edited parts
  (image compressed data, the extended-data TLV blob, extended block attrs)
  are preserved as base64 "opaque" fields and written back verbatim.
- **v7000 only**: supports the modern `REVO7000` format (LiveCode 7.0+ /
  OpenXTalk). Legacy `REVO5500`/`REVO2700` and MetaCard 255-byte headers are
  not supported (by design — see *Scope* below).
- **Encrypted stacks**: not supported (the open-source/community engine does
  not encrypt stacks; commercial-only encrypted stacks are opaque).

## Build

```sh
make            # native build -> bin/stack-decoder
```

Requires only a C++17 compiler (clang, g++, or MSVC). No dependencies.

### Cross-compiling

```sh
make mac-arm64                          # macOS Apple Silicon
make mac-x64                            # macOS Intel
make mac-universal                      # universal macOS binary
make linux-x64                          # Linux x86-64
make linux-arm64  CXX=aarch64-linux-gnu-g++   # Linux ARM64 (Pi 4/5 64-bit)
make win-x64      CXX=x86_64-w64-mingw32-g++  # Windows x64 (.exe, static)
```

## Usage

```sh
stack-decoder decode  <input.livecode>  [output.oxtstrings]
stack-decoder encode  <input.oxtstrings> [output.livecode]
stack-decoder verify  <input.livecode>     # decode -> encode -> byte-compare
stack-decoder info    <input.livecode>     # quick summary
```

If the output path is omitted, `decode` writes `<input>.oxtstrings` and
`encode` writes `<input>.livecode`.

### Example: edit a script in a binary stack

```sh
stack-decoder decode MyStack.livecode MyStack.oxtstrings
# edit MyStack.oxtstrings in your editor — change a "script" field
stack-decoder encode MyStack.oxtstrings MyStack-edited.livecode
stack-decoder verify MyStack-edited.livecode   # confirm it round-trips
```

## The `.oxtstrings` format

A `.oxtstrings` file is UTF-8 JSON with this top-level shape:

```json
{
  "format": "oxtstrings",
  "formatVersion": 1,
  "stackFileVersion": 7000,
  "charset": 1,
  "saveType": 2,
  "stack": { ... a stack object ... },
  "substacks": [ ... stack objects ... ]
}
```

### Object fields

Every object (stack, card, control) shares the base object fields produced by
`MCObject::load`:

| field          | type   | notes                                                  |
|----------------|--------|--------------------------------------------------------|
| `id`           | int    | object id                                              |
| `name`         | string | object name                                            |
| `flags`        | int    | packed flags (see `format.h` `F_*`)                    |
| `fontIndex`    | int    | index into the stack font table (if `F_FONT`)          |
| `fontHeight`   | int    | (if `F_FONT`)                                          |
| `script`       | string | object script (if `F_SCRIPT`) — **editable**          |
| `dflags`       | int    | display flags (color presence bits, etc.)              |
| `ncolors`      | int    | number of packed colors                                |
| `colors`       | array  | `[{color:{red,green,blue}, colorname}]`               |
| `addflags`     | int    | upper 12 bits of npatterns (`AF_*`)                    |
| `patterns`     | array  | pattern ids (if any)                                   |
| `rect`         | object | `{x, y, width, height}` — **editable**                |
| `borderWidth`  | int    | (if `AF_BORDER_WIDTH`)                                 |
| `tooltip`      | string | (if `AF_TOOL_TIP`)                                     |
| `altId`        | int    | (if `AF_ALT_ID`)                                       |
| `ink`          | int    | (if `AF_INK`)                                          |
| `blendlevel`   | int    | (if `AF_BLEND_LEVEL`)                                  |
| `extendedData` | object | `{length, data}` — base64 TLV blob (opaque)            |
| `_restrictions`| int    | restrictions byte                                      |
| `customProperties` | object | named propsets → value refs (see below) — **editable** |

Type-specific fields (e.g. `label`, `margins`, `menumode` for buttons; `text`,
`fdata`, `tabs` for fields; `compressed` for images; `realpoints` for
graphics; `filename`, `starttime`, `endtime`, `rateRaw`, `userCallback` for
players) are added by each object type. See the source (`decoder.cpp`) for
the complete field list per type.

### Player object

Player objects (`type: "player"`) have these additional fields after the base
object fields:

| field          | type   | notes                                                  |
|----------------|--------|--------------------------------------------------------|
| `filename`     | string | media file path — **editable**                         |
| `starttime`    | int    | playback start time (u32)                              |
| `endtime`      | int    | playback end time (u32)                                |
| `rateRaw`      | int    | stored rate as int32 (= `rate / 10.0 * MAXINT4`)       |
| `userCallback` | string | user callback message — **editable**                   |

### Custom property values (value refs)

Custom properties use LiveCode's typed value-ref encoding. Each value is an
object with a `vr` type code and optional `value`:

```json
{ "vr": 8, "value": "some string" }        // VR_STRING_ANY
{ "vr": 3, "value": 42 }                    // VR_NUMBER_INTEGER
{ "vr": 4, "value": 3.14 }                  // VR_NUMBER_DOUBLE
{ "vr": 13, "value": { "key": <valueref> } }// VR_ARRAY_MAP (preserves key order)
{ "vr": 12, "value": [ <valueref>, ... ] }  // VR_ARRAY_SEQUENCE
{ "vr": 10, "value": "<base64>" }           // VR_DATA_ANY (binary)
{ "vr": 0 }                                 // VR_NULL
```

The `vr` code is preserved so the encoder writes the exact same type byte.
Map key order is preserved (the JSON object keeps insertion order).

### Opaque (base64) fields

These are preserved byte-for-byte but not re-serialized from editable fields:

- `extendedData.data` — the `AF_EXTENDED` TLV blob (parent scripts, bitmap
  effects, layer mode, font flags).
- `compressed.data` / `compressed.mask` / `compressed.planes` — raw image
  compressed bytes (RLE/GIF/JPEG/PNG/PICT). Editing these would require
  re-encoding the image; instead they are copied verbatim.
- `extAttrs` (on extended paragraphs/blocks) — the length-prefixed attr section.

## Scope and limitations

- **v7000 only.** Legacy formats (`REVO5500`, `REVO2700`, MetaCard header) are
  rejected. Adding them would require implementing their different field
  layouts and legacy string encodings (MacRoman/UTF-16).
- **Object types supported**: stack, card, button, field, image, graphic,
  group, scrollbar, player, audio clip, and video clip. Rare types (EPS,
  magnify, colors) are **not yet implemented** — the decoder throws a clear
  error naming the type and offset if encountered, so they can be added on
  demand. Audio/video clip sample/frame data is preserved as base64 opaque
  fields (`samples` / `frames`).
- **Widgets are not applicable**: the `OT_WIDGET` object type was introduced in
  LiveCode 8.x (file format version 8000+), which this tool does not support.
  Widgets cannot appear in v7000 stack files.
- **Encryption**: not supported. Community/open-source stacks are not
  encrypted, so this only affects commercial stacks saved with encryption.
- **Stack ordering**: the engine saves cards before background controls; this
  order is preserved. Audio/video clips are saved in stream order among the
  controls.

## stack-exporter

`stack-exporter` is a companion script that extracts embedded media from a
binary stack into a folder:

```sh
./stack-exporter "MyStack.oxtstack"              # -> ~/Desktop/MyStack/
./stack-exporter "MyStack.oxtstack" /path/to/dir # explicit output dir
```

- **image** objects → `.png` (LiveCode RLE bitmaps are decompressed, including
  palette and mask/alpha; payloads that already contain PNG/JPEG/GIF bytes are
  written out unchanged)
- **videoclip** objects → `.mov` (embedded QuickTime data)
- **audioclip** objects → `.wav` (raw samples wrapped in a RIFF/WAVE header)
- **player** objects and filename-based images → listed as external references
  in `_manifest.txt` (their media is not embedded in the stack)
- Byte-identical payloads are deduplicated. Requires only Python 3 stdlib.

## How it works

The decoder mirrors the field order of the LiveCode Community 7.x engine's
`MCObject::load` and the per-type `load` methods (see `engine/src/object.cpp`,
`stack3.cpp`, `card.cpp`, `button.cpp`, `field.cpp`, `image.cpp`,
`graphic.cpp`, `group.cpp`), restricted to the v7000 code path. The encoder is
the exact inverse, writing fields in the same order. The format constants are
in `src/format.h`.

The design is **hybrid**: editable text fields are parsed and re-serialized;
binary blobs are preserved verbatim as base64. This guarantees a byte-exact
round trip without requiring complete reverse-engineering of every sub-format
(image codecs, the extended-data TLV payload, extended block attributes).

## Testing

```sh
make test
```

Round-trip verifies against the bundled v7000 stacks in the parent tree
(`revtestexternal/*.livecode`, `engine/src/Environment.rev`). All produce a
byte-exact round trip. The 288 KB `Environment.rev` also survives a full
decode → external JSON round-trip (Python `json` parse + re-dump) → encode
cycle byte-exact, confirming the text format is stable across JSON
implementations.

## License

Same license as the surrounding LiveCode Community project (GPLv3). The
format knowledge is derived from the open-source LiveCode Community engine.
