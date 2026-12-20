/* Copyright (C) 2003-2015 LiveCode Ltd.

This file is part of LiveCode.

LiveCode is free software; you can redistribute it and/or modify it under
the terms of the GNU General Public License v3 as published by the Free
Software Foundation.

LiveCode is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or
FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
for more details.

You should have received a copy of the GNU General Public License
along with LiveCode.  If not see <http://www.gnu.org/licenses/>.  */

//
// ODT (OpenDocument Text) export functions
//
// Implements 'export stack to file <filename> as odt' (and the 'to <var>'
// form) — exports the default stack (and each of its substacks) as a
// LibreOffice-compatible OpenDocument Text document.
//
// Each card becomes a page sized to the card, and each control becomes an
// individual, selectable draw object positioned where it is drawn in the
// stack:
//   - fields and buttons become text frames containing real text
//   - images are embedded as PNG pictures
//   - graphics become native draw shapes (rect/ellipse/line/polygon)
//   - scrollbars, players and other unrepresentable controls are embedded
//     as per-control snapshot images
//   - groups and cards are transparent frames so they remain selectable
// An object's script (followed by its custom properties) is stored in the
// object's <svg:desc>, which is the 'Alt Text' field of the LibreOffice
// object description dialog. Controls are emitted as native draw shapes
// (draw:rect / draw:ellipse / draw:line / draw:polygon) rather than
// draw:frame objects, because Writer drops svg:title/svg:desc on frames
// but preserves them on shapes.
//
// An ODT file is a zip archive. The required layout is:
//   mimetype            - first entry, stored uncompressed
//   META-INF/manifest.xml
//   content.xml         - the document body
//   styles.xml          - page layouts / master pages
//   meta.xml            - document metadata
//   Pictures/*.png      - embedded images (referenced from content.xml)
// Entries after 'mimetype' are deflate-compressed using zlib (the engine
// already links it for the compress() function and minizip reader).
//

#include "prefix.h"

#include "globdefs.h"
#include "filedefs.h"
#include "objdefs.h"
#include "parsedef.h"
#include "mcio.h"

#include "util.h"
#include "object.h"
#include "mccontrol.h"
#include "group.h"
#include "graphic.h"
#include "image.h"
#include "imagebitmap.h"
#include "objptr.h"
#include "card.h"
#include "stack.h"

#include "exec.h"

#include "globals.h"

#include "odt.h"

#include "zlib.h"

#include <stdio.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <time.h>

////////////////////////////////////////////////////////////////////////////////

// Growable byte buffer holding UTF-8 / binary output.
struct MCOdtBuf
{
	char *data;
	uint32_t len;
	uint32_t cap;
	bool ok;
};

static void odt_init(MCOdtBuf &b)
{
	b . data = nil;
	b . len = 0;
	b . cap = 0;
	b . ok = true;
}

static void odt_free(MCOdtBuf &b)
{
	MCMemoryDeleteArray(b . data);
	b . data = nil;
	b . len = b . cap = 0;
}

static void odt_reserve(MCOdtBuf &b, uint32_t p_extra)
{
	if (!b . ok)
		return;
	if (b . len + p_extra + 1 > b . cap)
	{
		uint32_t t_newcap = b . cap * 2 + p_extra + 64;
		if (!MCMemoryResizeArray(t_newcap, b . data, b . cap))
		{
			b . ok = false;
			return;
		}
	}
}

static void odt_putn(MCOdtBuf &b, const void *p, uint32_t n)
{
	odt_reserve(b, n);
	if (!b . ok)
		return;
	memcpy(b . data + b . len, p, n);
	b . len += n;
	b . data[b . len] = '\0';
}

static void odt_puts(MCOdtBuf &b, const char *s)
{
	odt_putn(b, s, (uint32_t)strlen(s));
}

static void odt_putc(MCOdtBuf &b, char c)
{
	odt_putn(b, &c, 1);
}

static void odt_printf(MCOdtBuf &b, const char *fmt, ...)
{
	if (!b . ok)
		return;
	char t_tmp[512];
	va_list t_args;
	va_start(t_args, fmt);
	int t_n = vsnprintf(t_tmp, sizeof(t_tmp), fmt, t_args);
	va_end(t_args);
	if (t_n < 0)
	{
		b . ok = false;
		return;
	}
	odt_putn(b, t_tmp, (uint32_t)t_n);
}

// Little-endian writers for the zip structures (the host may be either
// endian, so always serialise explicitly).
static void odt_u16(MCOdtBuf &b, uint16_t v)
{
	odt_putc(b, (char)(v & 0xff));
	odt_putc(b, (char)((v >> 8) & 0xff));
}

static void odt_u32(MCOdtBuf &b, uint32_t v)
{
	odt_putc(b, (char)(v & 0xff));
	odt_putc(b, (char)((v >> 8) & 0xff));
	odt_putc(b, (char)((v >> 16) & 0xff));
	odt_putc(b, (char)((v >> 24) & 0xff));
}

////////////////////////////////////////////////////////////////////////////////

// Emit a pixel coordinate as an ODF inch length (1 px = 1/96 in). Formatted
// manually so the decimal point is locale-independent.
static void odt_len(MCOdtBuf &b, int32_t p_px)
{
	int64_t t_v = ((int64_t)p_px * 10000 + 48) / 96; // 1/10000 inch units
	bool t_neg = t_v < 0;
	if (t_neg)
		t_v = -t_v;
	odt_printf(b, "%s%u.%04uin", t_neg ? "-" : "",
	           (uint32_t)(t_v / 10000), (uint32_t)(t_v % 10000));
}

// Simple XML escaper for element text and attribute values.
static void odt_esc(MCOdtBuf &b, const char *p_utf8, uint32_t p_len,
                    bool p_attribute)
{
	for (uint32_t i = 0; i < p_len; i++)
	{
		char c = p_utf8[i];
		switch (c)
		{
		case '&': odt_puts(b, "&amp;"); break;
		case '<': odt_puts(b, "&lt;"); break;
		case '>': odt_puts(b, "&gt;"); break;
		case '"': odt_puts(b, p_attribute ? "&quot;" : "\""); break;
		case '\r': break; // strip CR; CRLF pairs produce one newline
		default:
			if ((uint8_t)c >= 0x20 || c == '\n' || c == '\t')
				odt_putc(b, c);
			break;
		}
	}
}

// Emit UTF-8 text as ODF paragraph character data: XML markup characters
// escaped, newlines -> <text:line-break/>, tabs -> <text:tab/> and space
// runs -> <text:s/> (ODF collapses consecutive spaces otherwise).
static void odt_xml_flush_run(MCOdtBuf &b, char p_char, uint32_t p_count)
{
	if (p_char == '\t')
		while (p_count-- > 0)
			odt_puts(b, "<text:tab/>");
	else if (p_count == 1)
		odt_putc(b, ' ');
	else
		odt_printf(b, "<text:s text:c=\"%u\"/>", p_count);
}

static void odt_xml_text(MCOdtBuf &b, const char *p_utf8, uint32_t p_len)
{
	char t_runch = ' ';
	uint32_t t_run = 0;
	for (uint32_t i = 0; i < p_len; i++)
	{
		char c = p_utf8[i];
		if (c == ' ' || c == '\t')
		{
			if (t_run > 0 && t_runch != c)
			{
				odt_xml_flush_run(b, t_runch, t_run);
				t_run = 0;
			}
			if (t_run == 0)
				t_runch = c;
			t_run++;
			continue;
		}
		if (t_run > 0)
		{
			odt_xml_flush_run(b, t_runch, t_run);
			t_run = 0;
		}
		switch (c)
		{
		case '&':  odt_puts(b, "&amp;"); break;
		case '<':  odt_puts(b, "&lt;"); break;
		case '>':  odt_puts(b, "&gt;"); break;
		case '\n': odt_puts(b, "<text:line-break/>"); break;
		case '\r': break;
		default:
			if ((uint8_t)c >= 0x20)
				odt_putc(b, c);
			break;
		}
	}
	if (t_run > 0)
		odt_xml_flush_run(b, t_runch, t_run);
}

// Convert an MCStringRef to freshly-allocated UTF-8 (caller frees).
static bool odt_to_utf8(MCStringRef p_string, char *&r_utf8, uint32_t &r_len)
{
	r_utf8 = nil;
	r_len = 0;
	if (p_string == nil)
		return false;
	uindex_t t_len = 0;
	if (!MCStringConvertToUTF8(p_string, r_utf8, t_len))
		return false;
	r_len = (uint32_t)t_len;
	return true;
}

// Append an MCStringRef as raw UTF-8 (no escaping).
static void odt_utf8(MCOdtBuf &b, MCStringRef p_string)
{
	char *t_utf8 = nil;
	uint32_t t_len = 0;
	if (odt_to_utf8(p_string, t_utf8, t_len))
		odt_putn(b, t_utf8, t_len);
	MCMemoryDeleteArray(t_utf8);
}

static void odt_color(MCOdtBuf &b, const MCColor &c)
{
	odt_printf(b, "#%02X%02X%02X", c . red / 257, c . green / 257,
	           c . blue / 257);
}

// Get an object's draw colour by index; returns false when unset.
static bool odt_get_color(MCObject *p_obj, uint2 p_di, MCColor &r_color)
{
	uint2 t_index;
	if (!p_obj -> getcindex(p_di, t_index))
		return false;
	MCColor *t_colors = p_obj -> getcolors();
	if (t_colors == nil)
		return false;
	r_color = t_colors[t_index];
	return true;
}

// Fetch a string-valued property; returns false on error or empty value.
static bool odt_get_string_prop(MCExecContext& ctxt, MCObject *p_obj, uint32_t p_part,
                                Properties p_which, MCAutoStringRef& r_value)
{
	p_obj -> getstringprop(ctxt, p_part, p_which, False, &r_value);
	if (ctxt . HasError())
	{
		ctxt . IgnoreLastError();
		return false;
	}
	return !MCStringIsEmpty(*r_value);
}

////////////////////////////////////////////////////////////////////////////////

// Collected resources discovered while emitting the body: embedded PNG
// pictures, referenced font names, and distinct page sizes.
struct MCOdtPic
{
	char name[48];
	uint8_t *data;
	uint32_t size;
};

struct MCOdtDoc
{
	MCExecContext& ctxt;
	MCOdtDoc(MCExecContext& c) : ctxt(c) {}
	MCOdtBuf body;     // document text content
	MCOdtBuf styles;   // generated automatic styles
	uint32_t styleno;  // unique style-name counter
	MCOdtPic *pics;
	uint32_t npics, cappics;
	char (*fonts)[64];
	uint32_t nfonts, capfonts;
	int32_t (*sizes)[2]; // distinct card sizes {w,h}
	uint32_t nsizes, capsizes;
};

static void odt_doc_init(MCOdtDoc &d)
{
	odt_init(d . body);
	odt_init(d . styles);
	d . styleno = 0;
	d . pics = nil;
	d . npics = d . cappics = 0;
	d . fonts = nil;
	d . nfonts = d . capfonts = 0;
	d . sizes = nil;
	d . nsizes = d . capsizes = 0;
}

static void odt_doc_free(MCOdtDoc &d)
{
	for (uint32_t i = 0; i < d . npics; i++)
		MCMemoryDeallocate(d . pics[i] . data);
	MCMemoryDeleteArray(d . pics);
	MCMemoryDeleteArray(d . fonts);
	MCMemoryDeleteArray(d . sizes);
	odt_free(d . body);
	odt_free(d . styles);
}

// Register a PNG payload as 'Pictures/imgN.png'; returns its ODF path.
static const char *odt_add_pic(MCOdtDoc &d, uint8_t *p_data, uint32_t p_size)
{
	if (d . npics == d . cappics)
	{
		uint32_t t_newcap = d . cappics == 0 ? 16 : d . cappics * 2;
		if (!MCMemoryResizeArray(t_newcap, d . pics, d . cappics))
			return nil;
	}
	snprintf(d . pics[d . npics] . name, sizeof(d . pics[0] . name),
	         "Pictures/img%u.png", d . npics + 1);
	d . pics[d . npics] . data = p_data;
	d . pics[d . npics] . size = p_size;
	d . npics++;
	return d . pics[d . npics - 1] . name;
}

// Register a font face name (deduplicated).
static void odt_add_font(MCOdtDoc &d, const char *p_name)
{
	if (p_name == nil || p_name[0] == '\0')
		return;
	for (uint32_t i = 0; i < d . nfonts; i++)
		if (strcmp(d . fonts[i], p_name) == 0)
			return;
	if (d . nfonts == d . capfonts)
	{
		uint32_t t_newcap = d . capfonts == 0 ? 8 : d . capfonts * 2;
		if (!MCMemoryResizeArray(t_newcap, d . fonts, d . capfonts))
			return;
	}
	snprintf(d . fonts[d . nfonts], 64, "%s", p_name);
	d . nfonts++;
}

// Register a card size; returns its 0-based index (used for page styles).
static uint32_t odt_add_size(MCOdtDoc &d, int32_t p_w, int32_t p_h)
{
	for (uint32_t i = 0; i < d . nsizes; i++)
		if (d . sizes[i][0] == p_w && d . sizes[i][1] == p_h)
			return i;
	if (d . nsizes == d . capsizes)
	{
		uint32_t t_newcap = d . capsizes == 0 ? 8 : d . capsizes * 2;
		if (!MCMemoryResizeArray(t_newcap, d . sizes, d . capsizes))
			return 0;
	}
	d . sizes[d . nsizes][0] = p_w;
	d . sizes[d . nsizes][1] = p_h;
	d . nsizes++;
	return d . nsizes - 1;
}

// Allocate the next automatic-style name (G1, G2, ... / T1, T2, ...).
static void odt_next_style(MCOdtDoc &d, char p_prefix, char *r_name, uint32_t p_size)
{
	snprintf(r_name, p_size, "%c%u", p_prefix, ++d . styleno);
}

////////////////////////////////////////////////////////////////////////////////

static const char *odt_type_name(Chunk_term p_type)
{
	switch (p_type)
	{
	case CT_BUTTON:    return "button";
	case CT_FIELD:     return "field";
	case CT_IMAGE:     return "image";
	case CT_SCROLLBAR: return "scrollbar";
	case CT_PLAYER:    return "player";
	case CT_GRAPHIC:   return "graphic";
	case CT_GROUP:     return "group";
	case CT_CARD:      return "card";
	case CT_STACK:     return "stack";
	default:           return "control";
	}
}

static const char *odt_align_str(uint4 p_flags)
{
	switch (p_flags & F_ALIGNMENT)
	{
	case F_ALIGN_CENTER: return "center";
	case F_ALIGN_RIGHT:  return "right";
	default:             return "left";
	}
}

// Parse a LiveCode textStyle string ("plain", "bold,italic", ...) into
// ODF flags.
static void odt_textstyle_flags(MCStringRef p_style, bool &r_bold, bool &r_italic,
                                bool &r_underline, bool &r_strike)
{
	r_bold = r_italic = r_underline = r_strike = false;
	if (p_style == nil)
		return;
	char *t_utf8 = nil;
	uint32_t t_len = 0;
	if (!odt_to_utf8(p_style, t_utf8, t_len))
		return;
	for (uint32_t i = 0; i < t_len; i++)
		t_utf8[i] = (char)tolower((uint8_t)t_utf8[i]);
	r_bold = strstr(t_utf8, "bold") != nil;
	r_italic = strstr(t_utf8, "italic") != nil;
	r_underline = strstr(t_utf8, "underline") != nil;
	r_strike = strstr(t_utf8, "strike") != nil;
	MCMemoryDeleteArray(t_utf8);
}

////////////////////////////////////////////////////////////////////////////////

// Append 'path = value' lines for one custom-property element; nested
// arrays are flattened into dotted keys. Output is plain text (used for
// the <svg:desc> description, not XML).
static void odt_desc_prop_value(MCExecContext& ctxt, MCOdtBuf &t,
                                MCOdtBuf &r_key, MCValueRef p_value,
                                uint32_t p_depth)
{
	if (p_value != nil &&
	    MCValueGetTypeCode(p_value) == kMCValueTypeCodeArray &&
	    p_depth < 8)
	{
		MCArrayRef t_array = (MCArrayRef)p_value;
		uintptr_t t_iter = 0;
		MCNameRef t_key;
		MCValueRef t_elem;
		bool t_any = false;
		while (MCArrayIterate(t_array, t_iter, t_key, t_elem))
		{
			uint32_t t_saved = r_key . len;
			if (t_saved > 0)
				odt_putc(r_key, '.');
			odt_puts(r_key, MCNameGetCString(t_key));
			odt_desc_prop_value(ctxt, t, r_key, t_elem, p_depth + 1);
			r_key . len = t_saved;
			if (r_key . data != nil)
				r_key . data[t_saved] = '\0';
			t_any = true;
		}
		if (!t_any)
		{
			odt_putn(t, r_key . data, r_key . len);
			odt_puts(t, " = {}\n");
		}
		return;
	}

	MCAutoStringRef t_str;
	if (p_value != nil && ctxt . ConvertToString(p_value, &t_str))
	{
		odt_putn(t, r_key . data, r_key . len);
		odt_puts(t, " = ");
		odt_utf8(t, *t_str);
		odt_putc(t, '\n');
	}
	else
	{
		ctxt . IgnoreLastError();
		odt_putn(t, r_key . data, r_key . len);
		odt_puts(t, " = (not text)\n");
	}
}

static void odt_desc_propset(MCExecContext& ctxt, MCArrayRef p_props,
                             MCNameRef p_set_name, MCOdtBuf &t)
{
	uintptr_t t_iter = 0;
	MCNameRef t_key;
	MCValueRef t_elem;
	while (MCArrayIterate(p_props, t_iter, t_key, t_elem))
	{
		MCOdtBuf t_path;
		odt_init(t_path);
		if (p_set_name != nil && !MCNameIsEmpty(p_set_name))
		{
			odt_puts(t_path, MCNameGetCString(p_set_name));
			odt_putc(t_path, '.');
		}
		odt_puts(t_path, MCNameGetCString(t_key));
		if (t_path . ok)
			odt_desc_prop_value(ctxt, t, t_path, t_elem, 0);
		else
			t . ok = false;
		odt_free(t_path);
	}
}

// Append 'key = value' lines for the unnamed set then each named set.
static void odt_desc_custom_props(MCExecContext& ctxt, MCObject *p_obj, MCOdtBuf &t)
{
	for (uint32_t t_pass = 0; ; t_pass++)
	{
		MCAutoNameRef t_set_name;
		if (t_pass > 0)
		{
			MCAutoStringRef t_sets;
			p_obj -> getstringprop(ctxt, 0, P_CUSTOM_PROPERTY_SETS, False, &t_sets);
			if (ctxt . HasError())
			{
				ctxt . IgnoreLastError();
				break;
			}
			if (*t_sets == nil || MCStringIsEmpty(*t_sets))
				break;

			char *t_utf8 = nil;
			uindex_t t_len = 0;
			if (!MCStringConvertToUTF8(*t_sets, t_utf8, t_len))
				break;
			uindex_t t_start = 0, t_seen = 0;
			bool t_found = false;
			for (uindex_t i = 0; i <= t_len; i++)
			{
				if (i == t_len || t_utf8[i] == '\n')
				{
					t_seen++;
					if (t_seen == t_pass)
					{
						if (i > t_start)
						{
							MCAutoStringRef t_set;
							/* UNCHECKED */ MCStringCreateWithBytes(
								(const byte_t *)t_utf8 + t_start, i - t_start,
								kMCStringEncodingUTF8, false, &t_set);
							t_found = MCNameCreate(*t_set, t_set_name);
						}
						break;
					}
					t_start = i + 1;
				}
			}
			MCMemoryDeleteArray(t_utf8);
			if (!t_found || MCNameIsEmpty((MCNameRef)t_set_name))
				break;
		}

		MCAutoValueRef t_props;
		if (t_pass == 0)
			p_obj -> GetCustomProperties(ctxt, &t_props);
		else
			p_obj -> GetCustomPropertiesElement(ctxt, (MCNameRef)t_set_name, &t_props);
		if (ctxt . HasError())
		{
			ctxt . IgnoreLastError();
			continue;
		}
		if (*t_props == nil || MCValueGetTypeCode(*t_props) != kMCValueTypeCodeArray)
			continue;

		odt_desc_propset(ctxt, (MCArrayRef)*t_props,
		                 t_pass == 0 ? (MCNameRef)nil : (MCNameRef)t_set_name, t);
	}
}

// Build an object's Description text: the verbatim script followed (after
// a separator) by its custom properties. May be empty.
static void odt_build_desc(MCOdtDoc &d, MCObject *p_obj, MCOdtBuf &t)
{
	MCStringRef t_script = p_obj -> _getscript();
	if (t_script != nil && !MCStringIsEmpty(t_script))
		odt_utf8(t, t_script);

	uint32_t t_before_props = t . len;
	odt_desc_custom_props(d . ctxt, p_obj, t);
	if (t . len > t_before_props && t_before_props > 0)
	{
		// Custom props were appended after the script - insert a separator.
		MCOdtBuf t_rest;
		odt_init(t_rest);
		odt_putn(t_rest, t . data + t_before_props, t . len - t_before_props);
		t . len = t_before_props;
		t . data[t . len] = '\0';
		odt_puts(t, "\n-- custom properties --\n");
		odt_putn(t, t_rest . data, t_rest . len);
		odt_free(t_rest);
	}
}

// Emit <svg:title> and <svg:desc> for an object inside a draw element.
// p_desc_prefix, when non-empty, is prepended to the description (used to
// attach a stack's script to its first card).
static void odt_emit_title_desc(MCOdtDoc &d, MCObject *p_obj,
                                const MCOdtBuf *p_desc_prefix)
{
	odt_printf(d . body, "<svg:title>");
	const char *t_type = odt_type_name(p_obj -> gettype());
	if (p_obj -> isunnamed())
		odt_printf(d . body, "%s %u", t_type, p_obj -> getid());
	else
	{
		char *t_utf8 = nil;
		uint32_t t_len = 0;
		if (odt_to_utf8(MCNameGetString(p_obj -> getname()), t_utf8, t_len))
			odt_esc(d . body, t_utf8, t_len, false);
		MCMemoryDeleteArray(t_utf8);
	}
	odt_puts(d . body, "</svg:title>");

	MCOdtBuf t_desc;
	odt_init(t_desc);
	if (p_desc_prefix != nil && p_desc_prefix -> len > 0)
	{
		odt_putn(t_desc, p_desc_prefix -> data, p_desc_prefix -> len);
		odt_putc(t_desc, '\n');
	}
	odt_build_desc(d, p_obj, t_desc);
	if (t_desc . ok && t_desc . len > 0)
	{
		odt_puts(d . body, "<svg:desc>");
		odt_esc(d . body, t_desc . data, t_desc . len, false);
		odt_puts(d . body, "</svg:desc>");
	}
	else if (!t_desc . ok)
		d . body . ok = false;
	odt_free(t_desc);
}

////////////////////////////////////////////////////////////////////////////////

// Emit a graphic style for a shape: fill colour (or none), stroke and
// vertical text alignment.
static void odt_graphic_style(MCOdtDoc &d, const char *p_name,
                              const MCColor *p_fill, const MCColor *p_stroke,
                              int32_t p_stroke_px, const char *p_valign)
{
	odt_printf(d . styles,
	           "<style:style style:name=\"%s\" style:family=\"graphic\">"
	           "<style:graphic-properties", p_name);
	if (p_fill != nil)
	{
		odt_puts(d . styles, " draw:fill=\"solid\" draw:fill-color=\"");
		odt_color(d . styles, *p_fill);
		odt_putc(d . styles, '"');
	}
	else
		odt_puts(d . styles, " draw:fill=\"none\"");
	if (p_stroke != nil)
	{
		odt_puts(d . styles, " draw:stroke=\"solid\" svg:stroke-color=\"");
		odt_color(d . styles, *p_stroke);
		odt_puts(d . styles, "\" svg:stroke-width=\"");
		odt_len(d . styles, p_stroke_px);
		odt_putc(d . styles, '"');
	}
	else
		odt_puts(d . styles, " draw:stroke=\"none\"");
	if (p_valign != nil)
		odt_printf(d . styles, " draw:textarea-vertical-align=\"%s\"", p_valign);
	odt_puts(d . styles, "/></style:style>\n");
}

// Emit a paragraph style used inside a text box.
static void odt_para_style(MCOdtDoc &d, const char *p_name, const char *p_align,
                           const MCColor *p_color, const char *p_font,
                           int32_t p_size, bool p_bold, bool p_italic,
                           bool p_underline, bool p_strike)
{
	odt_printf(d . styles,
	           "<style:style style:name=\"%s\" style:family=\"paragraph\">"
	           "<style:paragraph-properties fo:text-align=\"%s\"/>"
	           "<style:text-properties", p_name, p_align);
	if (p_font != nil)
		odt_printf(d . styles, " style:font-name=\"%s\"", p_font);
	if (p_size > 0)
		odt_printf(d . styles, " fo:font-size=\"%dpt\"", p_size);
	if (p_color != nil)
	{
		odt_puts(d . styles, " fo:color=\"");
		odt_color(d . styles, *p_color);
		odt_putc(d . styles, '"');
	}
	if (p_bold)
		odt_puts(d . styles, " fo:font-weight=\"bold\"");
	if (p_italic)
		odt_puts(d . styles, " fo:font-style=\"italic\"");
	if (p_underline)
		odt_puts(d . styles, " style:text-underline-style=\"solid\""
		           " style:text-underline-width=\"auto\""
		           " style:text-underline-color=\"font-color\"");
	if (p_strike)
		odt_puts(d . styles, " style:text-line-through-style=\"solid\"");
	odt_puts(d . styles, "/></style:style>\n");
}

// Fetch an object's font settings for a text style. Returns the (possibly
// nil) font name via r_font (allocated into a caller-held buffer).
static void odt_get_font(MCOdtDoc &d, MCObject *p_obj, uint4 p_part,
                         char *r_font, uint32_t p_font_cap,
                         int32_t &r_size, bool &r_bold, bool &r_italic,
                         bool &r_underline, bool &r_strike)
{
	r_font[0] = '\0';
	r_size = 0;
	r_bold = r_italic = r_underline = r_strike = false;

	MCAutoStringRef t_font, t_size, t_style;
	if (odt_get_string_prop(d . ctxt, p_obj, p_part, P_TEXT_FONT, t_font))
	{
		char *t_utf8 = nil;
		uint32_t t_len = 0;
		if (odt_to_utf8(*t_font, t_utf8, t_len))
		{
			snprintf(r_font, p_font_cap, "%.*s", (int)t_len, t_utf8);
			odt_add_font(d, r_font);
		}
		MCMemoryDeleteArray(t_utf8);
	}
	if (odt_get_string_prop(d . ctxt, p_obj, p_part, P_TEXT_SIZE, t_size))
	{
		char *t_utf8 = nil;
		uint32_t t_len = 0;
		if (odt_to_utf8(*t_size, t_utf8, t_len))
			r_size = atoi(t_utf8);
		MCMemoryDeleteArray(t_utf8);
	}
	if (odt_get_string_prop(d . ctxt, p_obj, p_part, P_TEXT_STYLE, t_style))
		odt_textstyle_flags(*t_style, r_bold, r_italic, r_underline, r_strike);
}

// Emit the common shape opening attributes (anchor + svg x/y/width/height).
static void odt_frame_attrs(MCOdtDoc &d, const MCRectangle &r, const char *p_gstyle)
{
	if (p_gstyle != nil)
		odt_printf(d . body, " draw:style-name=\"%s\"", p_gstyle);
	odt_puts(d . body, " text:anchor-type=\"paragraph\"");
	odt_puts(d . body, " svg:x=\""); odt_len(d . body, r . x);
	odt_puts(d . body, "\" svg:y=\""); odt_len(d . body, r . y);
	odt_puts(d . body, "\" svg:width=\""); odt_len(d . body, r . width);
	odt_puts(d . body, "\" svg:height=\""); odt_len(d . body, r . height);
	odt_putc(d . body, '"');
}

// Emit the draw:name attribute for an object.
static void odt_name_attr(MCOdtDoc &d, MCObject *p_obj)
{
	odt_puts(d . body, " draw:name=\"");
	const char *t_type = odt_type_name(p_obj -> gettype());
	if (p_obj -> isunnamed())
		odt_printf(d . body, "%s %u", t_type, p_obj -> getid());
	else
	{
		char *t_utf8 = nil;
		uint32_t t_len = 0;
		if (odt_to_utf8(MCNameGetString(p_obj -> getname()), t_utf8, t_len))
			odt_esc(d . body, t_utf8, t_len, true);
		MCMemoryDeleteArray(t_utf8);
	}
	odt_putc(d . body, '"');
}

// Emit a rect shape containing text (field, button, placeholder or group).
// A real draw shape is used rather than a text frame because Writer drops
// <svg:title>/<svg:desc> on draw:frame but keeps them on draw shapes - so
// the object's script survives into its Alt Text field. p_text may be nil
// for an empty rect; p_valign may be nil or "middle"/"bottom".
static void odt_emit_text_frame(MCOdtDoc &d, MCObject *p_obj, uint4 p_part,
                                const MCRectangle &r, MCStringRef p_text,
                                const char *p_valign, bool p_border)
{
	uint4 t_flags = p_obj -> getflags();

	// Style: fill = backgroundColor when opaque, border when drawn.
	// Buttons default to the theme grey when opaque without a colour set.
	MCColor t_fill, t_border, t_fore;
	MCColor t_default_fill = { 0, 0xd3d3, 0xd3d3, 0xd3d3, 0, 0 };
	bool t_has_fill = false;
	if (t_flags & F_OPAQUE)
	{
		t_has_fill = odt_get_color(p_obj, DI_BACK, t_fill);
		if (!t_has_fill && p_obj -> gettype() == CT_BUTTON)
		{
			t_fill = t_default_fill;
			t_has_fill = true;
		}
	}
	bool t_has_border = p_border && odt_get_color(p_obj, DI_BORDER, t_border);
	bool t_has_fore = odt_get_color(p_obj, DI_FORE, t_fore);

	char t_gs[16], t_ps[16];
	odt_next_style(d, 'G', t_gs, sizeof(t_gs));
	odt_next_style(d, 'T', t_ps, sizeof(t_ps));

	MCColor t_default_border = { 0, 0, 0, 0, 0, 0 };
	odt_graphic_style(d, t_gs, t_has_fill ? &t_fill : nil,
	                  p_border ? (t_has_border ? &t_border : &t_default_border) : nil,
	                  1, p_valign);

	char t_font[64];
	int32_t t_size;
	bool t_bold, t_italic, t_underline, t_strike;
	odt_get_font(d, p_obj, p_part, t_font, sizeof(t_font), t_size,
	             t_bold, t_italic, t_underline, t_strike);
	odt_para_style(d, t_ps, odt_align_str(t_flags),
	               t_has_fore ? &t_fore : nil,
	               t_font[0] ? t_font : nil, t_size,
	               t_bold, t_italic, t_underline, t_strike);

	odt_puts(d . body, "<draw:rect");
	odt_frame_attrs(d, r, t_gs);
	odt_name_attr(d, p_obj);
	odt_putc(d . body, '>');
	odt_emit_title_desc(d, p_obj, nil);

	char *t_utf8 = nil;
	uint32_t t_len = 0;
	odt_to_utf8(p_text, t_utf8, t_len);
	// One <text:p> per line.
	uint32_t t_start = 0;
	for (uint32_t i = 0; i <= t_len; i++)
	{
		if (i == t_len || t_utf8[i] == '\n')
		{
			odt_printf(d . body, "<text:p text:style-name=\"%s\">", t_ps);
			odt_xml_text(d . body, t_utf8 + t_start, i - t_start);
			odt_puts(d . body, "</text:p>");
			t_start = i + 1;
		}
	}
	MCMemoryDeleteArray(t_utf8);

	odt_puts(d . body, "</draw:rect>");
}

// Snapshot a control to a PNG payload (for control types with no text
// representation - scrollbars, players, etc).
static bool odt_snapshot_png(MCControl *p_ctrl, uint8_t *&r_data, uint32_t &r_size)
{
	MCImageBitmap *t_bitmap = p_ctrl -> snapshot(nil, nil, 1.0, true);
	if (t_bitmap == nil)
		return false;
	MCImageBitmapUnpremultiply(t_bitmap);
	MCImageBitmapCheckTransparency(t_bitmap);

	IO_handle t_stream = MCS_fakeopenwrite();
	void *t_buffer = nil;
	uint32_t t_bufsize = 0;
	bool t_ok = t_stream != nil &&
	    MCImageExport(t_bitmap, EX_PNG, nil, false, nil, t_stream, nil) &&
	    MCS_closetakingbuffer_uint32(t_stream, t_buffer, t_bufsize) == IO_NORMAL &&
	    t_buffer != nil;
	if (!t_ok && t_stream != nil)
		MCS_close(t_stream);
	MCImageFreeBitmap(t_bitmap);
	if (!t_ok)
		return false;
	r_data = (uint8_t *)t_buffer;
	r_size = t_bufsize;
	return true;
}

// Emit a rect shape filled with an embedded picture. The bitmap is used as
// the shape fill (rather than a draw:frame + draw:image) so the shape keeps
// its <svg:title>/<svg:desc> through the Writer import.
static void odt_emit_pic_frame(MCOdtDoc &d, MCObject *p_obj,
                               const MCRectangle &r, const char *p_path)
{
	if (p_path == nil)
		return;
	char t_gs[16], t_fn[24];
	odt_next_style(d, 'G', t_gs, sizeof(t_gs));
	snprintf(t_fn, sizeof(t_fn), "fill_%s", t_gs);
	odt_printf(d . styles, "<draw:fill-image draw:name=\"%s\""
	           " xlink:href=\"%s\" xlink:type=\"simple\" xlink:show=\"embed\""
	           " xlink:actuate=\"onLoad\"/>\n", t_fn, p_path);
	odt_printf(d . styles,
	           "<style:style style:name=\"%s\" style:family=\"graphic\">"
	           "<style:graphic-properties draw:fill=\"bitmap\""
	           " draw:fill-image-name=\"%s\" style:repeat=\"stretch\"/>"
	           "</style:style>\n", t_gs, t_fn);

	odt_puts(d . body, "<draw:rect");
	odt_frame_attrs(d, r, t_gs);
	odt_name_attr(d, p_obj);
	odt_putc(d . body, '>');
	odt_emit_title_desc(d, p_obj, nil);
	odt_puts(d . body, "</draw:rect>");
}

// Emit an image control, embedding its bitmap as PNG.
static void odt_emit_image(MCOdtDoc &d, MCImage *p_img, const MCRectangle &r)
{
	MCImageBitmap *t_bitmap = nil;
	uint8_t *t_data = nil;
	uint32_t t_size = 0;

	if (p_img -> lockbitmap(t_bitmap, false, true) && t_bitmap != nil)
	{
		IO_handle t_stream = MCS_fakeopenwrite();
		void *t_buffer = nil;
		uint32_t t_bufsize = 0;
		if (t_stream != nil &&
		    MCImageExport(t_bitmap, EX_PNG, nil, false, nil, t_stream, nil) &&
		    MCS_closetakingbuffer_uint32(t_stream, t_buffer, t_bufsize) == IO_NORMAL &&
		    t_buffer != nil)
		{
			t_data = (uint8_t *)t_buffer;
			t_size = t_bufsize;
		}
		else if (t_stream != nil)
			MCS_close(t_stream);
		p_img -> unlockbitmap(t_bitmap);
	}

	if (t_data != nil)
		odt_emit_pic_frame(d, p_img, r, odt_add_pic(d, t_data, t_size));
	else
		// No bitmap - placeholder frame keeps the object selectable.
		odt_emit_text_frame(d, p_img, 0, r, nil, nil, true);
}

// Emit a graphic control as a native ODF draw shape where possible.
static void odt_emit_graphic(MCOdtDoc &d, MCGraphic *p_graphic, const MCRectangle &r)
{
	uint4 t_flags = p_graphic -> getflags();
	const char *t_element = nil;
	uint4 t_style = t_flags & F_STYLE;
	switch (t_style)
	{
	case F_G_RECTANGLE:
	case F_ROUNDRECT:  t_element = "draw:rect"; break;
	case F_OVAL:       t_element = "draw:ellipse"; break;
	case F_LINE:       t_element = "draw:line"; break;
	case F_POLYGON:
	case F_REGULAR:
	case F_CURVE:      t_element = "draw:polygon"; break;
	default: break;
	}

	if (t_element == nil)
		return;

	// Colours: backgroundColor is the fill (drawn when opaque), the
	// foregroundColor is the line colour - which defaults to black.
	MCColor t_fill, t_stroke = { 0, 0, 0, 0, 0, 0 };
	bool t_has_fill = (t_flags & F_OPAQUE) != 0 && odt_get_color(p_graphic, DI_BACK, t_fill);
	odt_get_color(p_graphic, DI_FORE, t_stroke);

	char t_gs[16];
	odt_next_style(d, 'G', t_gs, sizeof(t_gs));
	{
		MCAutoStringRef t_linesize;
		int32_t t_lw = 1;
		if (odt_get_string_prop(d . ctxt, p_graphic, 0, P_LINE_SIZE, t_linesize))
		{
			char *t_utf8 = nil;
			uint32_t t_len = 0;
			if (odt_to_utf8(*t_linesize, t_utf8, t_len))
				t_lw = atoi(t_utf8);
			MCMemoryDeleteArray(t_utf8);
		}
		odt_graphic_style(d, t_gs, t_has_fill ? &t_fill : nil, &t_stroke,
		                  t_lw, nil);
	}

	if (strcmp(t_element, "draw:line") == 0)
	{
		odt_printf(d . body, "<draw:line draw:style-name=\"%s\"", t_gs);
		odt_name_attr(d, p_graphic);
		odt_puts(d . body, " svg:x1=\""); odt_len(d . body, r . x);
		odt_puts(d . body, "\" svg:y1=\""); odt_len(d . body, r . y);
		odt_puts(d . body, "\" svg:x2=\""); odt_len(d . body, r . x + r . width);
		odt_puts(d . body, "\" svg:y2=\""); odt_len(d . body, r . y + r . height);
		odt_puts(d . body, "\">");
		odt_emit_title_desc(d, p_graphic, nil);
		odt_puts(d . body, "</draw:line>");
		return;
	}

	odt_printf(d . body, "<%s draw:style-name=\"%s\"", t_element, t_gs);
	odt_name_attr(d, p_graphic);
	odt_frame_attrs(d, r, nil);

	if (strcmp(t_element, "draw:polygon") == 0)
	{
		// Points are card coords -> relative to the shape's own rect.
		MCAutoStringRef t_points;
		odt_get_string_prop(d . ctxt, p_graphic, 0, P_POINTS, t_points);
		char *t_utf8 = nil;
		uint32_t t_len = 0;
		odt_to_utf8(*t_points, t_utf8, t_len);
		odt_printf(d . body, " svg:viewBox=\"0 0 %d %d\" draw:points=\"",
		           r . width > 0 ? r . width : 1, r . height > 0 ? r . height : 1);
		bool t_first = true;
		uint32_t t_start = 0;
		for (uint32_t i = 0; i <= t_len && t_utf8 != nil; i++)
		{
			if (i == t_len || t_utf8[i] == '\n')
			{
				int t_x = 0, t_y = 0;
				if (sscanf(t_utf8 + t_start, "%d,%d", &t_x, &t_y) == 2)
				{
					if (!t_first)
						odt_putc(d . body, ' ');
					t_first = false;
					odt_printf(d . body, "%d,%d", t_x - r . x, t_y - r . y);
				}
				t_start = i + 1;
			}
		}
		MCMemoryDeleteArray(t_utf8);
		odt_putc(d . body, '"');
	}
	else if (t_style == F_ROUNDRECT)
		odt_puts(d . body, " draw:corner-radius=\"0.0625in\"");

	odt_putc(d . body, '>');
	odt_emit_title_desc(d, p_graphic, nil);
	odt_printf(d . body, "</%s>", t_element);
}

// Emit one control as an individual draw object at its rect.
static void odt_emit_control(MCOdtDoc &d, MCControl *p_ctrl, uint4 p_card_id)
{
	Chunk_term t_type = p_ctrl -> gettype();
	uint4 t_flags = p_ctrl -> getflags();
	MCRectangle t_rect = p_ctrl -> getrect();

	if (!(t_flags & F_VISIBLE))
	{
		// Hidden controls are not drawn in the stack; keep them as
		// transparent frames so they stay selectable and carry their
		// Description (script/custom props).
		odt_emit_text_frame(d, p_ctrl, p_card_id, t_rect, nil, nil, false);
		return;
	}

	switch (t_type)
	{
	case CT_FIELD:
		{
			MCAutoStringRef t_text;
			odt_get_string_prop(d . ctxt, p_ctrl, p_card_id, P_TEXT, t_text);
			odt_emit_text_frame(d, p_ctrl, p_card_id, t_rect, *t_text, nil,
			                    (t_flags & F_SHOW_BORDER) != 0);
		}
		break;
	case CT_BUTTON:
		{
			MCAutoStringRef t_label;
			if (!odt_get_string_prop(d . ctxt, p_ctrl, p_card_id, P_LABEL, t_label)
			    && (t_flags & F_SHOW_NAME) != 0 && !p_ctrl -> isunnamed())
				t_label = MCNameGetString(p_ctrl -> getname());
			odt_emit_text_frame(d, p_ctrl, p_card_id, t_rect, *t_label,
			                    "middle", true);
		}
		break;
	case CT_IMAGE:
		odt_emit_image(d, (MCImage *)p_ctrl, t_rect);
		break;
	case CT_GRAPHIC:
		odt_emit_graphic(d, (MCGraphic *)p_ctrl, t_rect);
		break;
	case CT_GROUP:
		// The group frame stays transparent; its children are emitted as
		// siblings immediately after so they draw above it.
		odt_emit_text_frame(d, p_ctrl, p_card_id, t_rect, nil, nil,
		                    (t_flags & F_SHOW_BORDER) != 0);
		break;
	default:
		{
			// Scrollbars, players, eps, etc: embed a snapshot so the
			// element stays individual and selectable.
			uint8_t *t_data = nil;
			uint32_t t_size = 0;
			if (odt_snapshot_png(p_ctrl, t_data, t_size))
				odt_emit_pic_frame(d, p_ctrl, t_rect,
				                   odt_add_pic(d, t_data, t_size));
			else
				odt_emit_text_frame(d, p_ctrl, p_card_id, t_rect, nil,
				                    "middle", true);
		}
		break;
	}
}

// Emit a group's children (each an individual frame).
static void odt_emit_group_children(MCOdtDoc &d, MCGroup *p_group, uint4 p_card_id)
{
	MCControl *t_controls = p_group -> getcontrols();
	if (t_controls == nil)
		return;
	MCControl *t_ctrl = t_controls;
	do
	{
		odt_emit_control(d, t_ctrl, p_card_id);
		if (t_ctrl -> gettype() == CT_GROUP)
			odt_emit_group_children(d, (MCGroup *)t_ctrl, p_card_id);
		t_ctrl = t_ctrl -> next();
	}
	while (t_ctrl != t_controls);
}

////////////////////////////////////////////////////////////////////////////////

// Emit one card page: a page-break paragraph (which anchors all of the
// card's frames), a full-page card frame carrying the card's background
// colour + description, then one draw object per visible control.
static void odt_emit_card(MCOdtDoc &d, MCStack *p_stack, MCCard *p_card,
                          bool p_first_card, bool p_stack_first)
{
	MCRectangle t_cardrect = p_stack -> getcardrect();
	uint32_t t_size_index = odt_add_size(d, t_cardrect . width, t_cardrect . height);

	// The paragraph that starts the page also anchors every frame.
	odt_printf(d . body, "<text:p text:style-name=\"Page%u_%s\">",
	           t_size_index, p_first_card ? "first" : "brk");

	// The card itself: a page-sized shape so it is selectable and can carry
	// the card's script/custom props in its Description.
	MCColor t_fill;
	bool t_has_fill = odt_get_color(p_card, DI_BACK, t_fill);
	char t_gs[16];
	odt_next_style(d, 'G', t_gs, sizeof(t_gs));
	odt_graphic_style(d, t_gs, t_has_fill ? &t_fill : nil, nil, 0, nil);

	MCRectangle t_pagerect = { 0, 0, t_cardrect . width, t_cardrect . height };
	odt_puts(d . body, "<draw:rect");
	odt_frame_attrs(d, t_pagerect, t_gs);
	odt_puts(d . body, " draw:name=\"");
	if (p_card -> isunnamed())
		odt_printf(d . body, "card %u", p_card -> getid());
	else
	{
		char *t_utf8 = nil;
		uint32_t t_len = 0;
		if (odt_to_utf8(MCNameGetString(p_card -> getname()), t_utf8, t_len))
			odt_esc(d . body, t_utf8, t_len, true);
		MCMemoryDeleteArray(t_utf8);
	}
	odt_puts(d . body, "\">");
	{
		// On the first card of a stack, prepend the stack's own script and
		// custom properties so nothing in the stack is dropped.
		MCOdtBuf t_prefix;
		odt_init(t_prefix);
		if (p_stack_first)
			odt_build_desc(d, p_stack, t_prefix);
		odt_emit_title_desc(d, p_card,
		                    t_prefix . ok && t_prefix . len > 0 ? &t_prefix : nil);
		if (!t_prefix . ok)
			d . body . ok = false;
		odt_free(t_prefix);
	}
	odt_puts(d . body, "</draw:rect>");

	MCObjptr *t_objs = p_card -> getobjptrs();
	if (t_objs != nil)
	{
		MCObjptr *t_op = t_objs;
		do
		{
			MCControl *t_ctrl = t_op -> getref();
			if (t_ctrl != nil)
			{
				odt_emit_control(d, t_ctrl, p_card -> getid());
				if (t_ctrl -> gettype() == CT_GROUP)
					odt_emit_group_children(d, (MCGroup *)t_ctrl,
					                        p_card -> getid());
			}
			t_op = t_op -> next();
		}
		while (t_op != t_objs);
	}

	odt_puts(d . body, "</text:p>\n");
}

// Emit all cards of a stack.
static void odt_emit_stack_cards(MCOdtDoc &d, MCStack *p_stack, bool &r_first)
{
	MCCard *t_first_card = p_stack -> getcards();
	if (t_first_card == nil)
		return;
	MCCard *t_card = t_first_card;
	do
	{
		odt_emit_card(d, p_stack, t_card, r_first, t_card == t_first_card);
		r_first = false;
		t_card = t_card -> next();
	}
	while (t_card != t_first_card);
}

////////////////////////////////////////////////////////////////////////////////

static const char kOdtNamespaces[] =
	" xmlns:office=\"urn:oasis:names:tc:opendocument:xmlns:office:1.0\""
	" xmlns:style=\"urn:oasis:names:tc:opendocument:xmlns:style:1.0\""
	" xmlns:text=\"urn:oasis:names:tc:opendocument:xmlns:text:1.0\""
	" xmlns:draw=\"urn:oasis:names:tc:opendocument:xmlns:drawing:1.0\""
	" xmlns:fo=\"urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0\""
	" xmlns:svg=\"urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0\""
	" xmlns:xlink=\"http://www.w3.org/1999/xlink\"";

static const char kOdtMimetype[] =
	"application/vnd.oasis.opendocument.text";

// Emit the whole content.xml for the stack and its substacks.
static void odt_emit_content(MCExecContext& ctxt, MCStack *p_stack,
                             MCOdtDoc &d, MCOdtBuf &b)
{
	bool t_first = true;
	odt_emit_stack_cards(d, p_stack, t_first);
	MCStack *t_subfirst = p_stack -> getsubstacks();
	if (t_subfirst != nil)
	{
		MCStack *t_sub = t_subfirst;
		do
		{
			odt_emit_stack_cards(d, t_sub, t_first);
			t_sub = t_sub -> next();
		}
		while (t_sub != t_subfirst);
	}

	odt_puts(b, "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
	            "<office:document-content");
	odt_puts(b, kOdtNamespaces);
	odt_puts(b, " office:version=\"1.2\">\n<office:scripts/>\n");

	// Font face declarations for every textFont encountered.
	odt_puts(b, "<office:font-face-decls>");
	for (uint32_t i = 0; i < d . nfonts; i++)
		odt_printf(b, "<style:font-face style:name=\"%s\"/>", d . fonts[i]);
	odt_puts(b, "</office:font-face-decls>\n");

	// Automatic styles: the generated graphic/paragraph styles plus one
	// page-break paragraph style per card size.
	odt_puts(b, "<office:automatic-styles>\n");
	odt_putn(b, d . styles . data, d . styles . len);
	for (uint32_t i = 0; i < d . nsizes; i++)
	{
		odt_printf(b,
		           "<style:style style:name=\"Page%u_brk\" style:family=\"paragraph\""
		           " style:master-page-name=\"MP%u\">"
		           "<style:paragraph-properties fo:break-before=\"page\"/>"
		           "</style:style>\n", i, i);
		odt_printf(b,
		           "<style:style style:name=\"Page%u_first\" style:family=\"paragraph\""
		           " style:master-page-name=\"MP%u\"/>\n", i, i);
	}
	odt_puts(b, "</office:automatic-styles>\n");

	odt_puts(b, "<office:body>\n<office:text>\n");
	odt_putn(b, d . body . data, d . body . len);
	odt_puts(b, "</office:text>\n</office:body>\n</office:document-content>\n");
}

// Emit styles.xml: a page layout + master page per distinct card size.
static void odt_emit_styles(MCOdtDoc &d, MCOdtBuf &b)
{
	odt_puts(b, "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
	            "<office:document-styles");
	odt_puts(b, kOdtNamespaces);
	odt_puts(b, " office:version=\"1.2\">\n<office:styles/>\n");

	odt_puts(b, "<office:automatic-styles>\n");
	for (uint32_t i = 0; i < d . nsizes; i++)
	{
		odt_printf(b, "<style:page-layout style:name=\"PL%u\">"
		           "<style:page-layout-properties fo:page-width=\"", i);
		odt_len(b, d . sizes[i][0]);
		odt_puts(b, "\" fo:page-height=\"");
		odt_len(b, d . sizes[i][1]);
		odt_puts(b, "\" style:print-orientation=\"portrait\" fo:margin=\"0in\"/>"
		           "</style:page-layout>\n");
	}
	odt_puts(b, "</office:automatic-styles>\n<office:master-styles>\n");
	for (uint32_t i = 0; i < d . nsizes; i++)
		odt_printf(b, "<style:master-page style:name=\"MP%u\""
		           " style:page-layout-name=\"PL%u\"/>\n", i, i);
	odt_puts(b, "</office:master-styles>\n</office:document-styles>\n");
}

// Emit META-INF/manifest.xml listing the fixed entries plus every picture.
static void odt_emit_manifest(MCOdtDoc &d, MCOdtBuf &b)
{
	odt_puts(b, "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
	            "<manifest:manifest"
	            " xmlns:manifest=\"urn:oasis:names:tc:opendocument:xmlns:manifest:1.0\""
	            " manifest:version=\"1.2\">\n"
	            "<manifest:file-entry manifest:full-path=\"/\""
	            " manifest:media-type=\"application/vnd.oasis.opendocument.text\"/>\n"
	            "<manifest:file-entry manifest:full-path=\"content.xml\""
	            " manifest:media-type=\"text/xml\"/>\n"
	            "<manifest:file-entry manifest:full-path=\"styles.xml\""
	            " manifest:media-type=\"text/xml\"/>\n"
	            "<manifest:file-entry manifest:full-path=\"meta.xml\""
	            " manifest:media-type=\"text/xml\"/>\n");
	for (uint32_t i = 0; i < d . npics; i++)
		odt_printf(b, "<manifest:file-entry manifest:full-path=\"%s\""
		           " manifest:media-type=\"image/png\"/>\n", d . pics[i] . name);
	odt_puts(b, "</manifest:manifest>\n");
}

// Emit meta.xml for the stack.
static void odt_emit_meta(MCStack *p_stack, MCOdtBuf &b)
{
	odt_puts(b,
		"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
		"<office:document-meta"
		" xmlns:office=\"urn:oasis:names:tc:opendocument:xmlns:office:1.0\""
		" xmlns:meta=\"urn:oasis:names:tc:opendocument:xmlns:meta:1.0\""
		" xmlns:dc=\"http://purl.org/dc/elements/1.1/\""
		" office:version=\"1.2\">\n"
		"<office:meta>"
		"<meta:generator>LiveCode Community 7.4.1</meta:generator>");

	odt_puts(b, "<dc:title>");
	if (p_stack -> isunnamed())
		odt_printf(b, "stack %u", p_stack -> getid());
	else
	{
		char *t_utf8 = nil;
		uint32_t t_len = 0;
		if (odt_to_utf8(MCNameGetString(p_stack -> getname()), t_utf8, t_len))
			odt_esc(b, t_utf8, t_len, false);
		MCMemoryDeleteArray(t_utf8);
	}
	odt_puts(b, "</dc:title>");

	{
		time_t t_now = time(nil);
		struct tm *t_tm = gmtime(&t_now);
		char t_stamp[32];
		strftime(t_stamp, sizeof(t_stamp), "%Y-%m-%dT%H:%M:%S", t_tm);
		odt_puts(b, "<meta:creation-date>");
		odt_puts(b, t_stamp);
		odt_puts(b, "</meta:creation-date>");
	}

	odt_puts(b, "</office:meta>\n</office:document-meta>\n");
}

////////////////////////////////////////////////////////////////////////////////

// ---- zip packaging ------------------------------------------------------

struct MCOdtZipItem
{
	const char *name;
	const uint8_t *data;
	uint32_t data_size;
	uint32_t crc;
	uint32_t offset;
	uint8_t *cdata;
	uint32_t csize;
	uint16_t method;
};

// One file to put in the zip: the fields the writer fills in start empty.
// (A function rather than a braced list, which C++03 compilers other than
// GCC refuse in an assignment: clang for FreeBSD.)
static MCOdtZipItem odt_zip_item(const char *p_name, const uint8_t *p_data,
								 uint32_t p_size, uint16_t p_method)
{
	MCOdtZipItem t_item;
	t_item . name = p_name;
	t_item . data = p_data;
	t_item . data_size = p_size;
	t_item . crc = 0;
	t_item . offset = 0;
	t_item . cdata = nil;
	t_item . csize = 0;
	t_item . method = p_method;
	return t_item;
}

// Raw-deflate p_in using zlib (windowBits < 0 = no zlib header, matching
// the zip 'deflate' method).
static bool odt_zip_deflate(const uint8_t *p_in, uint32_t p_in_size,
                            uint8_t *&r_out, uint32_t &r_out_size)
{
	z_stream t_stream;
	MCMemoryClear(&t_stream, sizeof(t_stream));
	if (deflateInit2(&t_stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED,
	                 -MAX_WBITS, 8, Z_DEFAULT_STRATEGY) != Z_OK)
		return false;

	uLongf t_bound = deflateBound(&t_stream, p_in_size);
	uint8_t *t_buf = nil;
	bool t_ok = MCMemoryAllocate(t_bound, (void *&)t_buf);
	if (t_ok)
	{
		t_stream . next_in = (Bytef *)p_in;
		t_stream . avail_in = p_in_size;
		t_stream . next_out = t_buf;
		t_stream . avail_out = (uInt)t_bound;
		t_ok = deflate(&t_stream, Z_FINISH) == Z_STREAM_END;
	}
	deflateEnd(&t_stream);

	if (t_ok)
	{
		r_out = t_buf;
		r_out_size = (uint32_t)(t_bound - t_stream . avail_out);
	}
	else
		MCMemoryDeallocate(t_buf);
	return t_ok;
}

// Serialise the items as a zip archive into b: local file headers + data,
// central directory, end-of-central-directory record.
static bool odt_zip_write(MCOdtBuf &b, MCOdtZipItem *p_items, uint32_t p_count)
{
	for (uint32_t i = 0; i < p_count; i++)
	{
		MCOdtZipItem &it = p_items[i];
		it . offset = b . len;
		it . crc = crc32(0, it . data, it . data_size);
		if (it . method == 8 &&
		    !odt_zip_deflate(it . data, it . data_size, it . cdata, it . csize))
			return false;
		if (it . method == 0)
			it . csize = it . data_size;

		uint16_t t_namelen = (uint16_t)strlen(it . name);
		odt_puts(b, "PK\x03\x04");
		odt_u16(b, 20);            // version needed
		odt_u16(b, 0);             // flags
		odt_u16(b, it . method);
		odt_u16(b, 0);             // mod time
		odt_u16(b, 0x21);          // mod date = 1980-01-01
		odt_u32(b, it . crc);
		odt_u32(b, it . csize);
		odt_u32(b, it . data_size);
		odt_u16(b, t_namelen);
		odt_u16(b, 0);             // extra length
		odt_putn(b, it . name, t_namelen);
		odt_putn(b, it . method == 8 ? it . cdata : it . data, it . csize);
	}
	if (!b . ok)
		return false;

	uint32_t t_cd_offset = b . len;
	for (uint32_t i = 0; i < p_count; i++)
	{
		MCOdtZipItem &it = p_items[i];
		uint16_t t_namelen = (uint16_t)strlen(it . name);
		odt_puts(b, "PK\x01\x02");
		odt_u16(b, 20);            // version made by
		odt_u16(b, 20);            // version needed
		odt_u16(b, 0);             // flags
		odt_u16(b, it . method);
		odt_u16(b, 0);
		odt_u16(b, 0x21);
		odt_u32(b, it . crc);
		odt_u32(b, it . csize);
		odt_u32(b, it . data_size);
		odt_u16(b, t_namelen);
		odt_u16(b, 0);             // extra
		odt_u16(b, 0);             // comment
		odt_u16(b, 0);             // disk number
		odt_u16(b, 0);             // internal attrs
		odt_u32(b, 0);             // external attrs
		odt_u32(b, it . offset);
		odt_putn(b, it . name, t_namelen);
	}
	uint32_t t_cd_size = b . len - t_cd_offset;

	odt_puts(b, "PK\x05\x06");
	odt_u16(b, 0);                 // this disk
	odt_u16(b, 0);                 // cd start disk
	odt_u16(b, (uint16_t)p_count);
	odt_u16(b, (uint16_t)p_count);
	odt_u32(b, t_cd_size);
	odt_u32(b, t_cd_offset);
	odt_u16(b, 0);                 // comment length

	return b . ok;
}

////////////////////////////////////////////////////////////////////////////////

IO_stat odt_export(MCExecContext& ctxt, MCStack *p_stack, IO_handle p_stream)
{
	if (p_stack == nil)
		return IO_ERROR;

	MCOdtDoc d(ctxt);
	odt_doc_init(d);

	MCOdtBuf t_content, t_styles, t_manifest, t_meta, t_zip;
	odt_init(t_content);
	odt_init(t_styles);
	odt_init(t_manifest);
	odt_init(t_meta);
	odt_init(t_zip);

	odt_emit_content(ctxt, p_stack, d, t_content);
	odt_emit_styles(d, t_styles);
	odt_emit_manifest(d, t_manifest);
	odt_emit_meta(p_stack, t_meta);

	uint32_t t_nitems = 5 + d . npics;
	MCOdtZipItem *t_items = nil;
	bool t_ok = MCMemoryNewArray(t_nitems, t_items);
	if (t_ok)
	{
		uint32_t i = 0;
		t_items[i++] = odt_zip_item("mimetype", (const uint8_t *)kOdtMimetype,
			(uint32_t)strlen(kOdtMimetype), 0);
		t_items[i++] = odt_zip_item("META-INF/manifest.xml", (const uint8_t *)t_manifest . data,
			t_manifest . len, 8);
		t_items[i++] = odt_zip_item("content.xml", (const uint8_t *)t_content . data,
			t_content . len, 8);
		t_items[i++] = odt_zip_item("styles.xml", (const uint8_t *)t_styles . data,
			t_styles . len, 8);
		t_items[i++] = odt_zip_item("meta.xml", (const uint8_t *)t_meta . data,
			t_meta . len, 8);
		for (uint32_t p = 0; p < d . npics; p++)
			t_items[i++] = odt_zip_item(d . pics[p] . name, d . pics[p] . data,
				d . pics[p] . size, 8);

		t_ok = t_content . ok && t_styles . ok && t_manifest . ok &&
		       t_meta . ok && odt_zip_write(t_zip, t_items, t_nitems);
		for (i = 0; i < t_nitems; i++)
			MCMemoryDeallocate(t_items[i] . cdata);
		MCMemoryDeleteArray(t_items);
	}

	IO_stat t_stat = IO_NORMAL;
	if (!t_ok || t_zip . data == nil ||
	    MCS_write(t_zip . data, 1, t_zip . len, p_stream) != IO_NORMAL)
		t_stat = IO_ERROR;

	odt_free(t_content);
	odt_free(t_styles);
	odt_free(t_manifest);
	odt_free(t_meta);
	odt_free(t_zip);
	odt_doc_free(d);
	return t_stat;
}

////////////////////////////////////////////////////////////////////////////////

MC_EXEC_DEFINE_EXEC_METHOD(Legacy, ExportOdtStack, 1)

void MCLegacyExecExportOdtStack(MCExecContext& ctxt, MCStringRef p_filename)
{
	if (!ctxt . EnsureDiskAccessIsAllowed())
		return;

	MCStack *t_stack = MCdefaultstackptr;
	if (t_stack == nil)
	{
		ctxt . LegacyThrow(EE_EXPORT_NOSELECTED);
		return;
	}

	MCU_watchcursor(t_stack, True);

	IO_handle t_stream;
	if ((t_stream = MCS_open(p_filename, kMCOpenFileModeCreate, False, False, 0)) == NULL ||
	    odt_export(ctxt, t_stack, t_stream) != IO_NORMAL)
	{
		if (t_stream != NULL)
			MCS_close(t_stream);
		MCU_unwatchcursor(t_stack, True);
		ctxt . LegacyThrow(EE_EXPORT_CANTWRITE);
		return;
	}
	MCS_close(t_stream);

	MCU_unwatchcursor(t_stack, True);

	ctxt . SetTheResultToEmpty();
}

MC_EXEC_DEFINE_EXEC_METHOD(Legacy, ExportOdtStackToVar, 1)

void MCLegacyExecExportOdtStackToVar(MCExecContext& ctxt, MCDataRef &r_data)
{
	MCStack *t_stack = MCdefaultstackptr;
	if (t_stack == nil)
	{
		ctxt . LegacyThrow(EE_EXPORT_NOSELECTED);
		return;
	}

	MCU_watchcursor(t_stack, True);

	IO_handle t_stream = MCS_fakeopenwrite();
	void *t_buffer = nil;
	uint32_t t_size = 0;
	if (t_stream == nil ||
	    odt_export(ctxt, t_stack, t_stream) != IO_NORMAL ||
	    MCS_closetakingbuffer_uint32(t_stream, t_buffer, t_size) != IO_NORMAL ||
	    t_buffer == nil ||
	    !MCDataCreateWithBytes((const byte_t *)t_buffer, t_size, r_data))
	{
		MCMemoryDeleteArray(t_buffer);
		MCU_unwatchcursor(t_stack, True);
		ctxt . LegacyThrow(EE_EXPORT_CANTWRITE);
		return;
	}
	MCMemoryDeleteArray(t_buffer);

	MCU_unwatchcursor(t_stack, True);

	ctxt . SetTheResultToEmpty();
}
