// format.h — LiveCode / OpenXTalk stack file format constants
//
// Constants for the v7000 (REVO7000) binary stack file format, used by both
// the decoder and encoder. Sourced from the LiveCode Community 7.x engine
// (engine/src/filedefs.h, objdefs.h, object.h, objectstream.h, mcio.cpp).
//
// Only the v7000 code path is implemented, per the stack-decoder design.

#ifndef STACKDECODER_FORMAT_H
#define STACKDECODER_FORMAT_H

#include <cstdint>

// ============================================================================
// Object type tags (filedefs.h enum Object_type)
// ============================================================================
enum ObjectTag : uint8_t {
    OT_END            = 0,
    OT_HOME           = 1,
    OT_NOTHOME        = 2,
    OT_STACK          = 3,
    OT_CARD           = 4,
    OT_GROUP          = 5,
    OT_GROUPEND       = 6,
    OT_PTR            = 7,
    OT_BUTTON         = 8,
    OT_BDATA          = 9,
    OT_FIELD          = 10,
    OT_FDATA          = 11,
    OT_PARAGRAPH      = 12,
    OT_BLOCK          = 13,
    OT_IMAGE          = 14,
    OT_SCROLLBAR      = 15,
    OT_MAGNIFY        = 16,
    OT_COLORS         = 17,
    OT_GRAPHIC        = 18,
    OT_MCEPS          = 19,
    OT_AUDIO_CLIP     = 20,
    OT_VIDEO_CLIP     = 21,
    OT_ENCRYPT_STACK  = 22,
    OT_PLAYER         = 23,
    OT_CUSTOM         = 24,
    OT_STYLED_TEXT    = 25,
    OT_PARAGRAPH_EXT  = 26,
    OT_BLOCK_EXT      = 27
    // Note: OT_WIDGET (28) was introduced in LiveCode 8.x (file format 8000+)
    // and does not exist in the v7000 format this tool supports.
};

// ============================================================================
// Stack file format versions (stackfileformat.h)
// ============================================================================
constexpr uint32_t VER_1_0 = 1000;
constexpr uint32_t VER_1_3 = 1300;
constexpr uint32_t VER_1_4 = 1400;
constexpr uint32_t VER_2_0 = 2000;
constexpr uint32_t VER_2_3 = 2300;
constexpr uint32_t VER_2_4 = 2400;
constexpr uint32_t VER_2_7 = 2700;
constexpr uint32_t VER_5_5 = 5500;
constexpr uint32_t VER_7_0 = 7000;
constexpr uint32_t VER_8_0 = 8000;
constexpr uint32_t VER_8_1 = 8100;

// The only version this tool reads/writes.
constexpr uint32_t SUPPORTED_VERSION = VER_7_0;

// ============================================================================
// Object flags (objdefs.h) — base object flags field (u32)
// ============================================================================
constexpr uint32_t F_STYLE        = 0x7;            // bits 0-2
constexpr uint32_t F_FONT         = (1u << 3);
constexpr uint32_t F_SCRIPT       = (1u << 4);
constexpr uint32_t F_SHOW_BORDER  = (1u << 5);
constexpr uint32_t F_OPAQUE       = (1u << 6);
constexpr uint32_t F_SHADOW       = (1u << 7);
constexpr uint32_t F_3D           = (1u << 8);
constexpr uint32_t F_ALIGNMENT    = (3u << 9);      // bits 9-10
constexpr uint32_t F_VISIBLE      = (1u << 11);
constexpr uint32_t F_DISABLED     = (1u << 12);
constexpr uint32_t F_TRAVERSAL_ON = (1u << 13);
constexpr uint32_t F_AUTO_ARM     = (1u << 14);
constexpr uint32_t F_AUTO_HILITE  = (1u << 15);
constexpr uint32_t F_SHOW_ICON    = (1u << 17);
constexpr uint32_t F_SHOW_NAME    = (1u << 18);
constexpr uint32_t F_LABEL        = (1u << 21);
constexpr uint32_t F_NO_MARGINS   = (1u << 22);
constexpr uint32_t F_MENU_STRING  = (1u << 23);
constexpr uint32_t F_LABEL_WIDTH  = (1u << 24);
constexpr uint32_t F_HAS_ICONS    = (1u << 25);
constexpr uint32_t F_LOCK_LOCATION= (1u << 27);
constexpr uint32_t F_ARM_MODE     = (3u << 28);     // bits 28-29
constexpr uint32_t F_HILITE_MODE  = (3u << 30);     // bits 30-31

// Field-specific flags (in the same flags u32, but distinct meanings)
constexpr uint32_t F_VGRID        = (1u << 0);
constexpr uint32_t F_HGRID        = (1u << 1);
constexpr uint32_t F_DONT_WRAP    = (1u << 16);
constexpr uint32_t F_TABS         = (1u << 26);
constexpr uint32_t F_LOCK_TEXT    = (1u << 18);
constexpr uint32_t F_SHOW_LINES   = (1u << 19);
constexpr uint32_t F_SHARED_TEXT  = (1u << 20);
constexpr uint32_t F_LIST_BEHAVIOR= (1u << 21);
constexpr uint32_t F_SCROLLBAR    = (3u << 22);
constexpr uint32_t F_HSCROLLBAR   = (1u << 22);
constexpr uint32_t F_VSCROLLBAR   = (1u << 23);

// Image-specific flags
constexpr uint32_t F_TRUE_COLOR   = (1u << 15);
constexpr uint32_t F_HAS_FILENAME = (1u << 16);
constexpr uint32_t F_COMPRESSION  = (3u << 17 | 1u << 22);
constexpr uint32_t F_RLE          = (0u << 17);
constexpr uint32_t F_GIF          = (1u << 17);
constexpr uint32_t F_JPEG         = (2u << 17);
constexpr uint32_t F_PNG          = (3u << 17);
constexpr uint32_t F_PICT         = (1u << 22);
constexpr uint32_t F_REPEAT_COUNT = (1u << 20);
constexpr uint32_t F_SAVE_SIZE    = (1u << 23);
constexpr uint32_t F_ANGLE        = (1u << 26);

// Graphic-specific flags
constexpr uint32_t F_DASHES       = (1u << 20);
constexpr uint32_t F_G_ANTI_ALIASED = (1u << 24);
constexpr uint32_t F_G_LABEL      = (1u << 25);

// Button style values (F_STYLE bits)
constexpr uint32_t F_STANDARD     = 0;
constexpr uint32_t F_ROUNDRECT    = 1;
constexpr uint32_t F_CHECK        = 3;
constexpr uint32_t F_RADIO        = 4;
constexpr uint32_t F_MENU         = 5;
constexpr uint32_t F_OVAL_BUTTON  = 6;
constexpr uint32_t F_RECTANGLE    = 7;

// Graphic style values (F_STYLE bits)
constexpr uint32_t F_G_RECTANGLE  = 0;
constexpr uint32_t F_POLYGON      = 2;
constexpr uint32_t F_CURVE        = 3;
constexpr uint32_t F_OVAL         = 4;
constexpr uint32_t F_REGULAR      = 5;
constexpr uint32_t F_LINE         = 6;

// Stack-level flags
constexpr uint32_t F_TITLE        = (1u << 25);
constexpr uint32_t F_DECORATIONS  = (1u << 21);
constexpr uint32_t F_RESIZABLE    = (1u << 24);
constexpr uint32_t F_STACK_FILES  = (1u << 31);
constexpr uint32_t F_MENU_BAR     = (1u << 17);
constexpr uint32_t F_LINK_ATTS    = (1u << 5);

// Group-specific flags
constexpr uint32_t F_MARGINS      = (1u << 19);
constexpr uint32_t F_GROUP_ONLY   = (1u << 24);
constexpr uint32_t F_BOUNDING_RECT= (1u << 25);
constexpr uint32_t F_GROUP_SHARED = (1u << 30);

// Audio clip / video clip flags (objdefs.h)
constexpr uint32_t F_LOUDNESS     = (1u << 14);   // audio clip
constexpr uint32_t F_FRAME_RATE   = (1u << 14);   // video clip
constexpr uint32_t F_SCALE_FACTOR = (1u << 15);   // video clip

// Scrollbar-specific flags
constexpr uint32_t F_SAVE_ATTS    = (1u << 14);
constexpr uint32_t F_HAS_VALUES   = (1u << 16);
constexpr uint32_t F_MENU_LINES   = (1u << 26);
constexpr uint32_t F_DEFAULT      = (1u << 19);

// Block flags (objdefs.h)
constexpr uint32_t F_HAS_FNAME        = (1u << 24);
constexpr uint32_t F_HAS_FSIZE        = (1u << 25);
constexpr uint32_t F_HAS_FSTYLE       = (1u << 26);
constexpr uint32_t F_HAS_COLOR        = (1u << 14);
constexpr uint32_t F_HAS_METADATA     = (1u << 15);
constexpr uint32_t F_HAS_SHIFT        = (1u << 16);
constexpr uint32_t F_HAS_BACK_COLOR   = (1u << 17);
constexpr uint32_t F_HAS_COLOR_NAME   = (1u << 18);
constexpr uint32_t F_HAS_BACK_COLOR_NAME = (1u << 20);
constexpr uint32_t F_HAS_LINK         = (1u << 21);
constexpr uint32_t F_HAS_IMAGE        = (1u << 22);
constexpr uint32_t F_FLAGGED          = (1u << 23);
constexpr uint32_t F_FATTR_MASK       = (F_HAS_FNAME | F_HAS_FSIZE | F_HAS_FSTYLE);

// Font flags (objdefs.h)
constexpr uint32_t FF_HAS_UNICODE     = (1u << 6);
constexpr uint32_t FF_HAS_UNICODE_TAG = (1u << 7);
constexpr uint32_t FF_HAS_ALL_FATTR   = F_FATTR_MASK;

// ============================================================================
// Addflags — upper 12 bits of the npatterns u16 field (objdefs.h AF_*)
// ============================================================================
constexpr uint16_t AF_EXTENDED        = (1u << 4);
constexpr uint16_t AF_BLEND_LEVEL     = (1u << 5);
constexpr uint16_t AF_NO_FOCUS_BORDER = (1u << 6);
constexpr uint16_t AF_LINK_COLORS     = (1u << 7);
constexpr uint16_t AF_LONG_SCRIPT     = (1u << 8);
constexpr uint16_t AF_CANT_SELECT     = (1u << 9);
constexpr uint16_t AF_INK             = (1u << 10);
constexpr uint16_t AF_ALT_ID          = (1u << 11);
constexpr uint16_t AF_TOOL_TIP        = (1u << 12);
constexpr uint16_t AF_SHADOW_OFFSET   = (1u << 13);
constexpr uint16_t AF_BORDER_WIDTH    = (1u << 14);
constexpr uint16_t AF_CUSTOM_PROPS    = (1u << 15);

// ============================================================================
// dflags color bits (objdefs.h DF_*_COLOR) — which entries are in the packed
// `colors` array, in order DI_FORE..DI_FOCUS.
// ============================================================================
constexpr uint16_t DF_FORE_COLOR   = (1u << 0);
constexpr uint16_t DF_BACK_COLOR   = (1u << 1);
constexpr uint16_t DF_HILITE_COLOR = (1u << 2);
constexpr uint16_t DF_BORDER_COLOR = (1u << 3);
constexpr uint16_t DF_TOP_COLOR    = (1u << 4);
constexpr uint16_t DF_BOTTOM_COLOR = (1u << 5);
constexpr uint16_t DF_SHADOW_COLOR = (1u << 6);
constexpr uint16_t DF_FOCUS_COLOR  = (1u << 7);

// ============================================================================
// Value reference type codes (mcio.cpp enum) — used for custom property values
// and propsets in v>=7000.
// ============================================================================
enum ValueRefType : uint8_t {
    VR_NULL            = 0,
    VR_BOOLEAN_FALSE   = 1,
    VR_BOOLEAN_TRUE    = 2,
    VR_NUMBER_INTEGER  = 3,
    VR_NUMBER_DOUBLE   = 4,
    VR_NAME_EMPTY      = 5,
    VR_NAME_ANY        = 6,
    VR_STRING_EMPTY    = 7,
    VR_STRING_ANY      = 8,
    VR_DATA_EMPTY      = 9,
    VR_DATA_ANY        = 10,
    VR_ARRAY_EMPTY     = 11,
    VR_ARRAY_SEQUENCE  = 12,
    VR_ARRAY_MAP       = 13,
    VR_LIST_EMPTY      = 14,
    VR_LIST_ANY        = 15
};

// ============================================================================
// Extended data object extra flags (object.h) — bits in the extended-data tag
// flags field. The extended-data blob is preserved verbatim by this tool, but
// these are recorded for readability.
// ============================================================================
constexpr uint32_t OBJECT_EXTRA_ARRAYPROPS    = (1u << 0);
constexpr uint32_t OBJECT_EXTRA_PARENTSCRIPT  = (1u << 1);
constexpr uint32_t OBJECT_EXTRA_BITMAPEFFECTS = (1u << 2);
constexpr uint32_t OBJECT_EXTRA_LAYERMODE     = (1u << 3);
constexpr uint32_t OBJECT_EXTRA_FONTFLAGS     = (1u << 4);
constexpr uint32_t OBJECT_EXTRA_THEME_INFO    = (1u << 5);

// ============================================================================
// SAVE flags (filedefs.h) — top bits of legacy array nfilled count.
// ============================================================================
constexpr uint32_t SAVE_ENCRYPTED = 0x80000000u;
constexpr uint32_t SAVE_LARGE     = 0x40000000u;

// COMPACT_PARAGRAPHS (cdata.h) — top bit of cdata id.
constexpr uint32_t COMPACT_PARAGRAPHS = 0x80000000u;

// MAX_PLANES (objdefs.h) — RLE images with color_count <= MAX_PLANES store
// per-plane bitmasks; above that a single packed data block is stored.
constexpr uint32_t MAX_PLANES = 8;

// Window decoration bits (stack)
constexpr uint16_t WD_WDEF  = (1u << 15);
constexpr uint16_t WD_SHAPE = (1u << 5);

// Window menu modes (button) — file-format values.
// The engine enum (uidc.h) starts at WM_CLOSED=0, WM_TOP_LEVEL=1, ...,
// WM_MODAL=5, WM_SHEET=6, ... WM_OPTION=9, ...  On save, modes > WM_MODAL
// are shifted down by 1 (WM_SHEET was inserted late), so in the file:
//   WM_TOP_LEVEL=1, WM_OPTION=8, WM_CASCADE=9, WM_COMBO=10, ...
// The engine reads/writes menuhistory only for WM_OPTION or WM_TOP_LEVEL
// (when the button has a menuname or F_MENU_STRING).
constexpr uint8_t WM_OPTION     = 8;
constexpr uint8_t WM_TOP_LEVEL  = 1;

#endif // STACKDECODER_FORMAT_H
