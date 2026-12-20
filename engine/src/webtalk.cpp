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
// WebTalk export functions
//
// Implements 'import stack to file <filename> [as webtalk]' — exports the
// default stack (and each of its substacks) as a WebTalk JSON document.
//
// The emitted format mirrors what webtalk/js/lcc-oxt-reader.js produces when
// importing a binary stack into WebTalk: a bare JSON object for the first
// card, followed by '// CARD MARKER START/END: CARD ID [n]' sections for the
// remaining cards. Each section has the shape:
//
//   { "version": "1.0", "timestamp": "...",
//     "stackScript": "...", "stackProperties": {...},
//     "liveCodeImportGroup": "LiveCode-import[-N]",
//     "objects": [ {card}, {control}, ... ] }
//
// Substack cards are emitted as additional card sections whose objects are
// tagged with a per-substack 'LiveCode-import-N' group.
//
// Scripts are emitted block-commented so that no script errors are raised in
// WebTalk, using the same marker comment webtalk/js/lcc-oxt-exporter.js uses
// when exporting the other way. That marker is recognised (and unwrapped) by
// the OXT importer, so a round trip WebTalk -> oxtstack -> engine restores
// the verbatim script.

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
#include "image.h"
#include "objptr.h"
#include "card.h"
#include "stack.h"

#include "exec.h"

#include "globals.h"

#include "webtalk.h"

#include <stdio.h>
#include <stdarg.h>
#include <string.h>
#include <time.h>

////////////////////////////////////////////////////////////////////////////////

// Growable byte buffer holding UTF-8 output.
struct MCWebtalkBuf
{
	char *data;
	uint32_t len;
	uint32_t cap;
	bool ok;
};

static void wt_init(MCWebtalkBuf &b)
{
	b . data = nil;
	b . len = 0;
	b . cap = 0;
	b . ok = true;
}

static void wt_free(MCWebtalkBuf &b)
{
	MCMemoryDeleteArray(b . data);
	b . data = nil;
	b . len = b . cap = 0;
}

static void wt_reserve(MCWebtalkBuf &b, uint32_t p_extra)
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

static void wt_putn(MCWebtalkBuf &b, const char *p, uint32_t n)
{
	wt_reserve(b, n);
	if (!b . ok)
		return;
	memcpy(b . data + b . len, p, n);
	b . len += n;
	b . data[b . len] = '\0';
}

static void wt_puts(MCWebtalkBuf &b, const char *s)
{
	wt_putn(b, s, (uint32_t)strlen(s));
}

static void wt_putc(MCWebtalkBuf &b, char c)
{
	wt_putn(b, &c, 1);
}

static void wt_printf(MCWebtalkBuf &b, const char *fmt, ...)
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
	wt_putn(b, t_tmp, (uint32_t)t_n);
}

// Append a JSON-escaped string (incl. quotes) from UTF-8 bytes.
static void wt_json_utf8_body(MCWebtalkBuf &b, const char *p_utf8, uint32_t p_len)
{
	static const char *t_hex = "0123456789abcdef";
	for (uint32_t i = 0; i < p_len; i++)
	{
		uint8_t c = (uint8_t)p_utf8[i];
		switch (c)
		{
		case '"':  wt_puts(b, "\\\""); break;
		case '\\': wt_puts(b, "\\\\"); break;
		case '\n': wt_puts(b, "\\n");  break;
		case '\r': wt_puts(b, "\\r");  break;
		case '\t': wt_puts(b, "\\t");  break;
		case '\b': wt_puts(b, "\\b");  break;
		case '\f': wt_puts(b, "\\f");  break;
		default:
			if (c < 0x20)
			{
				char t_esc[7];
				t_esc[0] = '\\'; t_esc[1] = 'u'; t_esc[2] = '0'; t_esc[3] = '0';
				t_esc[4] = t_hex[c >> 4]; t_esc[5] = t_hex[c & 15]; t_esc[6] = '\0';
				wt_putn(b, t_esc, 6);
			}
			else
				wt_putc(b, (char)c);
		}
	}
}

// Append a complete JSON string literal (with quotes) for UTF-8 bytes.
static void wt_json_utf8(MCWebtalkBuf &b, const char *p_utf8, uint32_t p_len)
{
	wt_putc(b, '"');
	wt_json_utf8_body(b, p_utf8, p_len);
	wt_putc(b, '"');
}

// Append a JSON string from an MCStringRef (nil-safe -> "").
static void wt_json_string(MCWebtalkBuf &b, MCStringRef p_string)
{
	if (p_string == nil)
	{
		wt_puts(b, "\"\"");
		return;
	}
	char *t_utf8 = nil;
	uindex_t t_len = 0;
	if (!MCStringConvertToUTF8(p_string, t_utf8, t_len))
	{
		wt_puts(b, "\"\"");
		return;
	}
	wt_json_utf8(b, t_utf8, (uint32_t)t_len);
	MCMemoryDeleteArray(t_utf8);
}

static void wt_json_name(MCWebtalkBuf &b, MCNameRef p_name)
{
	wt_json_string(b, p_name == nil ? nil : MCNameGetString(p_name));
}

// Property-list helper: appends ',"key":' or '"key":' depending on first flag.
static void wt_prop_key(MCWebtalkBuf &b, const char *p_key, bool &r_first)
{
	if (!r_first)
		wt_putc(b, ',');
	r_first = false;
	wt_json_utf8(b, p_key, (uint32_t)strlen(p_key));
	wt_putc(b, ':');
}

static void wt_prop_string(MCWebtalkBuf &b, const char *p_key, MCStringRef p_value, bool &r_first)
{
	wt_prop_key(b, p_key, r_first);
	wt_json_string(b, p_value);
}

static void wt_prop_cstring(MCWebtalkBuf &b, const char *p_key, const char *p_value, bool &r_first)
{
	wt_prop_key(b, p_key, r_first);
	wt_json_utf8(b, p_value, (uint32_t)strlen(p_value));
}

static void wt_prop_number(MCWebtalkBuf &b, const char *p_key, int32_t p_value, bool &r_first)
{
	wt_prop_key(b, p_key, r_first);
	wt_printf(b, "%d", p_value);
}

////////////////////////////////////////////////////////////////////////////////

// Fetch a string-valued property into the caller's (fresh) MCAutoStringRef;
// returns true if a non-empty value was fetched. Property errors are
// swallowed - objects simply lack some props.
static bool wt_get_string_prop(MCExecContext& ctxt, MCObject *p_obj, uint32_t p_part,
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

// Emit an MCValueRef as proper JSON (used for nested custom-property values).
static void wt_json_value(MCExecContext& ctxt, MCWebtalkBuf &b, MCValueRef p_value)
{
	if (p_value == nil)
	{
		wt_puts(b, "\"\"");
		return;
	}
	switch (MCValueGetTypeCode(p_value))
	{
	case kMCValueTypeCodeArray:
		{
			wt_putc(b, '{');
			bool t_first = true;
			uintptr_t t_iter = 0;
			MCNameRef t_key;
			MCValueRef t_elem;
			while (MCArrayIterate((MCArrayRef)p_value, t_iter, t_key, t_elem))
			{
				wt_prop_key(b, MCNameGetCString(t_key), t_first);
				wt_json_value(ctxt, b, t_elem);
			}
			wt_putc(b, '}');
		}
		return;
	case kMCValueTypeCodeString:
	case kMCValueTypeCodeName:
		wt_json_string(b, (MCStringRef)p_value);
		return;
	case kMCValueTypeCodeBoolean:
		wt_puts(b, p_value == kMCTrue ? "true" : "false");
		return;
	case kMCValueTypeCodeNumber:
		{
			MCAutoStringRef t_str;
			if (ctxt . ConvertToString(p_value, &t_str))
			{
				char *t_utf8 = nil;
				uindex_t t_len = 0;
				if (MCStringConvertToUTF8(*t_str, t_utf8, t_len))
				{
					wt_putn(b, t_utf8, (uint32_t)t_len);
					MCMemoryDeleteArray(t_utf8);
				}
			}
			else
				ctxt . IgnoreLastError();
		}
		return;
	default:
		break;
	}
	MCAutoStringRef t_str;
	if (ctxt . ConvertToString(p_value, &t_str))
		wt_json_string(b, *t_str);
	else
	{
		ctxt . IgnoreLastError();
		wt_puts(b, "\"\"");
	}
}

// Emit a custom-property value the same way the JS importer does: scalars are
// stringified; arrays become a JSON.stringify text stored *as a string*.
static void wt_json_prop_value(MCExecContext& ctxt, MCWebtalkBuf &b, MCValueRef p_value)
{
	if (p_value != nil && MCValueGetTypeCode(p_value) == kMCValueTypeCodeArray)
	{
		MCWebtalkBuf t_tmp;
		wt_init(t_tmp);
		wt_json_value(ctxt, t_tmp, p_value);
		if (t_tmp . ok)
			wt_json_utf8(b, t_tmp . data, t_tmp . len);
		else
			wt_puts(b, "\"\"");
		wt_free(t_tmp);
		return;
	}
	MCAutoStringRef t_str;
	if (p_value != nil && ctxt . ConvertToString(p_value, &t_str))
		wt_json_string(b, *t_str);
	else
	{
		ctxt . IgnoreLastError();
		wt_puts(b, "\"\"");
	}
}

////////////////////////////////////////////////////////////////////////////////

// Scripts are block-commented for WebTalk. The marker matches the one used by
// 'export oxtstack' (webtalk/js/lcc-oxt-exporter.js SCRIPT_MARKER) so that the
// OXT importer recognises and unwraps the comment on a round trip.
static const char *kWTScriptMarker =
	"/* WebTalk script \xE2\x80\x94 block-commented for OXT export"
	" (verbatim in the uWebTalkScript custom property)";

static void wt_emit_script(MCWebtalkBuf &b, MCStringRef p_script)
{
	// The verbatim text is wrapped in the marker comment; a literal '* /'
	// pair in the script would close the comment early, so '*' '/' is
	// written as '* /' (the importer reverses this).
	wt_putc(b, '"');
	wt_json_utf8_body(b, kWTScriptMarker, (uint32_t)strlen(kWTScriptMarker));
	if (p_script != nil && !MCStringIsEmpty(p_script))
	{
		wt_puts(b, "\\n");
		char *t_utf8 = nil;
		uindex_t t_len = 0;
		if (MCStringConvertToUTF8(p_script, t_utf8, t_len))
		{
			MCWebtalkBuf t_shown;
			wt_init(t_shown);
			for (uindex_t i = 0; i < t_len; i++)
			{
				if (t_utf8[i] == '*' && i + 1 < t_len && t_utf8[i + 1] == '/')
				{
					wt_putn(t_shown, "* /", 3);
					i++;
				}
				else
					wt_putc(t_shown, t_utf8[i]);
			}
			if (t_shown . ok)
				wt_json_utf8_body(b, t_shown . data, t_shown . len);
			else
				b . ok = false;
			wt_free(t_shown);
			MCMemoryDeleteArray(t_utf8);
		}
		else
			b . ok = false;
	}
	wt_puts(b, "\\n*/\"");
}

////////////////////////////////////////////////////////////////////////////////

static const char *wt_type_string(Chunk_term p_type)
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
	default:           return nil;
	}
}

// Map MCButton style flags to the WebTalk button style name.
static const char *wt_button_style(uint4 p_flags)
{
	switch (p_flags & F_STYLE)
	{
	case F_STANDARD:    return "rectangle";
	case F_ROUNDRECT:   return "roundRect";
	case F_CHECK:       return "checkbox";
	case F_RADIO:       return "radio";
	case F_MENU:        return "popup";
	case F_OVAL_BUTTON: return "oval";
	case F_RECTANGLE:   return "rectangle";
	default:            return "rectangle";
	}
}

// Map MCGraphic style flags to the WebTalk graphic type name.
static const char *wt_graphic_style(uint4 p_flags)
{
	switch (p_flags & F_STYLE)
	{
	case F_G_RECTANGLE: return "rectangle";
	case F_ROUNDRECT:   return "roundRect";
	case F_OVAL:        return "oval";
	case F_REGULAR:     return "regular";
	case F_LINE:        return "line";
	case F_POLYGON:     return "polygon";
	case F_CURVE:       return "curve";
	default:            return "rectangle";
	}
}

static const char *wt_text_align(uint4 p_flags)
{
	switch (p_flags & F_ALIGNMENT)
	{
	case F_ALIGN_CENTER: return "center";
	case F_ALIGN_RIGHT:  return "right";
	default:             return "left";
	}
}

static void wt_emit_color(MCObject *p_obj, uint2 p_di, const char *p_key,
                          MCWebtalkBuf &b, bool &r_first)
{
	uint2 t_index;
	if (p_obj -> getcindex(p_di, t_index))
	{
		MCColor *t_colors = p_obj -> getcolors();
		if (t_colors != nil)
		{
			wt_prop_key(b, p_key, r_first);
			wt_printf(b, "\"rgb(%d,%d,%d)\"",
			          t_colors[t_index] . red / 257,
			          t_colors[t_index] . green / 257,
			          t_colors[t_index] . blue / 257);
		}
	}
}

// Emit the color properties matching the DI_* draw indexes used by the JS
// importer (foreground/background/hilite/border/top/bottom/shadow/focus).
static void wt_emit_colors(MCObject *p_obj, bool p_is_graphic,
                           MCWebtalkBuf &b, bool &r_first)
{
	if (p_is_graphic)
		wt_emit_color(p_obj, DI_FORE, "fillColor", b, r_first);
	else
		wt_emit_color(p_obj, DI_FORE, "foregroundColor", b, r_first);
	wt_emit_color(p_obj, DI_BACK,    "backgroundColor", b, r_first);
	wt_emit_color(p_obj, DI_HILITE,  "hiliteColor",     b, r_first);
	wt_emit_color(p_obj, DI_BORDER,  "borderColor",     b, r_first);
	wt_emit_color(p_obj, DI_TOP,     "topColor",        b, r_first);
	wt_emit_color(p_obj, DI_BOTTOM,  "bottomColor",     b, r_first);
	wt_emit_color(p_obj, DI_SHADOW,  "shadowColor",     b, r_first);
	wt_emit_color(p_obj, DI_FOCUS,   "focusColor",      b, r_first);
}

// Emit the elements of one custom property set, prefixing the keys with
// 'setName.' when the set is named.
static void wt_emit_propset(MCExecContext& ctxt, MCArrayRef p_props,
                            MCNameRef p_set_name, MCWebtalkBuf &b, bool &r_first)
{
	uintptr_t t_iter = 0;
	MCNameRef t_key;
	MCValueRef t_elem;
	while (MCArrayIterate(p_props, t_iter, t_key, t_elem))
	{
		if (p_set_name != nil && !MCNameIsEmpty(p_set_name))
		{
			MCAutoStringRef t_fullkey;
			/* UNCHECKED */ MCStringFormat(&t_fullkey, "%@.%@",
			                               MCNameGetString(p_set_name),
			                               MCNameGetString(t_key));
			if (!r_first)
				wt_putc(b, ',');
			r_first = false;
			wt_json_string(b, *t_fullkey);
			wt_putc(b, ':');
		}
		else
		{
			if (!r_first)
				wt_putc(b, ',');
			r_first = false;
			wt_json_string(b, MCNameGetString(t_key));
			wt_putc(b, ':');
		}
		wt_json_prop_value(ctxt, b, t_elem);
	}
}

// Emit 'customProperties' as a flat key->string map, named sets being
// prefixed 'setName.key' (mirrors flattenCustomProperties in the JS reader).
// When the object has a script, 'uWebTalkScript' carries the verbatim text so
// the commented 'script' field can be reversed on a round trip.
static void wt_emit_custom_props(MCExecContext& ctxt, MCObject *p_obj,
                                 MCStringRef p_script,
                                 MCWebtalkBuf &b, bool &r_first)
{
	bool t_opened = false;
	bool t_inner_first = true;

	if (p_script != nil && !MCStringIsEmpty(p_script))
	{
		wt_prop_key(b, "customProperties", r_first);
		wt_putc(b, '{');
		t_opened = true;
		wt_prop_key(b, "uWebTalkScript", t_inner_first);
		wt_json_string(b, p_script);
	}

	// The unnamed property set first, then each named set from the
	// 'customPropertySets' list.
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

			// Take line t_pass of the set-name list (split on '\n' as UTF-8
			// bytes - set names are plain ASCII in practice).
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

		if (!t_opened)
		{
			wt_prop_key(b, "customProperties", r_first);
			wt_putc(b, '{');
			t_opened = true;
		}
		// The separator state is shared across sets so keys in later sets are
		// still preceded by a comma.
		wt_emit_propset(ctxt, (MCArrayRef)*t_props,
		                t_pass == 0 ? (MCNameRef)nil : (MCNameRef)t_set_name,
		                b, t_inner_first);
	}

	if (t_opened)
		wt_putc(b, '}');
}

// Emit an object's position as WebTalk 'position' {left,top,width,height}.
static void wt_emit_position(MCObject *p_obj, MCWebtalkBuf &b)
{
	MCRectangle t_rect = p_obj -> getrect();
	wt_puts(b, "\"position\":{\"left\":\"");
	wt_printf(b, "%dpx\",\"top\":\"%dpx\",\"width\":\"%dpx\",\"height\":\"%dpx\"}",
	          t_rect . x, t_rect . y, t_rect . width, t_rect . height);
}

// Emit font props (textFont, textsize, textStyle) when explicitly set.
static void wt_emit_font_props(MCExecContext& ctxt, MCObject *p_obj,
                               MCWebtalkBuf &b, bool &r_first)
{
	MCAutoStringRef t_font, t_size, t_style;
	if (wt_get_string_prop(ctxt, p_obj, 0, P_TEXT_FONT, t_font))
		wt_prop_string(b, "textFont", *t_font, r_first);
	if (wt_get_string_prop(ctxt, p_obj, 0, P_TEXT_SIZE, t_size))
		wt_prop_string(b, "textsize", *t_size, r_first);
	if (wt_get_string_prop(ctxt, p_obj, 0, P_TEXT_STYLE, t_style))
		wt_prop_string(b, "textStyle", *t_style, r_first);
}

// Emit an image object's bitmap as a base64 PNG 'imageData' field, matching
// the {filename, type, data} shape the WebTalk importer expects.
static void wt_emit_image_data(MCImage *p_image, MCStringRef p_filename,
                               MCWebtalkBuf &b)
{
	MCImageBitmap *t_bitmap = nil;
	if (!p_image -> lockbitmap(t_bitmap, false, true) || t_bitmap == nil)
		return;

	IO_handle t_stream = MCS_fakeopenwrite();
	if (t_stream != nil &&
	    MCImageExport(t_bitmap, EX_PNG, nil, false, nil, t_stream, nil))
	{
		void *t_buffer = nil;
		uint32_t t_size = 0;
		if (MCS_closetakingbuffer_uint32(t_stream, t_buffer, t_size) == IO_NORMAL &&
		    t_buffer != nil && t_size > 0)
		{
			MCAutoDataRef t_data;
			if (MCDataCreateWithBytes((const byte_t *)t_buffer, t_size, &t_data))
			{
				MCAutoStringRef t_b64;
				MCU_base64encode(*t_data, &t_b64);
				wt_puts(b, ",\"imageData\":{\"filename\":");
				wt_json_string(b, p_filename);
				wt_puts(b, ",\"type\":\"image/png\",\"data\":");
				wt_json_string(b, *t_b64);
				wt_putc(b, '}');
			}
			MCMemoryDeleteArray(t_buffer);
		}
	}
	else if (t_stream != nil)
		MCS_close(t_stream);

	p_image -> unlockbitmap(t_bitmap);
}

////////////////////////////////////////////////////////////////////////////////

// Emit a single control as a WebTalk object.
static void wt_emit_control(MCExecContext& ctxt, MCControl *p_ctrl,
                            uint4 p_card_id, bool p_shared, MCWebtalkBuf &b)
{
	Chunk_term t_type = p_ctrl -> gettype();
	const char *t_typestr = wt_type_string(t_type);
	if (t_typestr == nil)
		return; // eps/magnify/... have no WebTalk equivalent

	uint4 t_flags = p_ctrl -> getflags();

	const char *t_gstyle = nil;
	const char *t_real_type = t_typestr;
	if (t_type == CT_GRAPHIC)
	{
		t_gstyle = wt_graphic_style(t_flags);
		if (strcmp(t_gstyle, "line") == 0 || strcmp(t_gstyle, "polygon") == 0 ||
		    strcmp(t_gstyle, "curve") == 0)
			t_real_type = "line";
		else if (strcmp(t_gstyle, "oval") == 0)
			t_real_type = "oval";
	}

	wt_putc(b, '{');

	// name - generate 'Type <id>' when unnamed, like the JS importer
	wt_puts(b, "\"name\":");
	if (p_ctrl -> isunnamed())
		wt_printf(b, "\"%c%s %u\"",
		          t_real_type[0] >= 'a' ? t_real_type[0] - 'a' + 'A' : t_real_type[0],
		          t_real_type + 1, p_ctrl -> getid());
	else
		wt_json_name(b, p_ctrl -> getname());

	wt_printf(b, ",\"id\":\"%u\",\"type\":\"%s\",", p_ctrl -> getid(), t_real_type);

	wt_emit_position(p_ctrl, b);

	wt_puts(b, ",\"script\":");
	wt_emit_script(b, p_ctrl -> _getscript());

	if (t_gstyle != nil)
		wt_printf(b, ",\"graphicType\":\"%s\"", t_gstyle);

	// ---- properties ----
	wt_puts(b, ",\"properties\":{");
	bool t_first = true;

	MCAutoStringRef t_filename;

	wt_emit_font_props(ctxt, p_ctrl, b, t_first);
	wt_prop_cstring(b, "textAlign", wt_text_align(t_flags), t_first);

	if (!(t_flags & F_VISIBLE))
		wt_prop_cstring(b, "visible", "false", t_first);
	if (p_shared)
		wt_prop_cstring(b, "asBackground", "true", t_first);
	if (t_flags & F_OPAQUE)
		wt_prop_cstring(b, "opaque", "true", t_first);

	wt_emit_colors(p_ctrl, t_type == CT_GRAPHIC, b, t_first);

	switch (t_type)
	{
	case CT_BUTTON:
		{
			wt_prop_cstring(b, "style", wt_button_style(t_flags), t_first);
			wt_prop_cstring(b, "showName", (t_flags & F_SHOW_NAME) ? "true" : "false", t_first);
			if (t_flags & F_SHOW_ICON)
				wt_prop_cstring(b, "showIcon", "true", t_first);
			if (t_flags & F_DISABLED)
				wt_prop_cstring(b, "disabled", "true", t_first);
			if (t_flags & F_AUTO_HILITE)
				wt_prop_cstring(b, "autoHilite", "true", t_first);
			MCAutoStringRef t_label;
			if (wt_get_string_prop(ctxt, p_ctrl, p_card_id, P_LABEL, t_label))
				wt_prop_string(b, "label", *t_label, t_first);
		}
		break;
	case CT_FIELD:
		{
			wt_prop_cstring(b, "style", "rectangle", t_first);
			wt_prop_cstring(b, "showBorder", (t_flags & F_SHOW_BORDER) ? "true" : "false", t_first);
			wt_prop_cstring(b, "lockText", (t_flags & F_LOCK_TEXT) ? "true" : "false", t_first);
			wt_prop_cstring(b, "dontWrap", (t_flags & F_DONT_WRAP) ? "true" : "false", t_first);
			if (t_flags & F_SHARED_TEXT)
				wt_prop_cstring(b, "sharedText", "true", t_first);
			if (t_flags & F_LIST_BEHAVIOR)
				wt_prop_cstring(b, "listBehavior", "true", t_first);
			MCAutoStringRef t_text;
			if (wt_get_string_prop(ctxt, p_ctrl, p_card_id, P_TEXT, t_text))
				wt_prop_string(b, "text", *t_text, t_first);
		}
		break;
	case CT_IMAGE:
		if (wt_get_string_prop(ctxt, p_ctrl, p_card_id, P_FILE_NAME, t_filename))
			wt_prop_string(b, "filename", *t_filename, t_first);
		break;
	case CT_GRAPHIC:
		{
			MCAutoStringRef t_linesize, t_points;
			if (wt_get_string_prop(ctxt, p_ctrl, p_card_id, P_LINE_SIZE, t_linesize))
				wt_prop_string(b, "lineSize", *t_linesize, t_first);
			if (wt_get_string_prop(ctxt, p_ctrl, p_card_id, P_POINTS, t_points))
			{
				// P_POINTS is a LF-separated list - WebTalk wants space-separated
				MCAutoStringRef t_spaced;
				if (MCStringMutableCopy(*t_points, &t_spaced))
				{
					MCStringFindAndReplaceChar(*t_spaced, '\n', ' ', kMCCompareExact);
					wt_prop_string(b, "points", *t_spaced, t_first);
				}
			}
		}
		break;
	case CT_GROUP:
		wt_prop_cstring(b, "style", "group", t_first);
		break;
	default:
		break;
	}

	wt_emit_custom_props(ctxt, p_ctrl, p_ctrl -> _getscript(), b, t_first);

	// imageData is a top-level member (not inside 'properties') - the WebTalk
	// importer reads objectData.imageData directly.
	wt_putc(b, '}');
	if (t_type == CT_IMAGE)
		wt_emit_image_data((MCImage *)p_ctrl, *t_filename, b);
	wt_putc(b, '}');
}

// Emit a group's children as flat sibling objects, like the JS importer.
static void wt_emit_group_children(MCExecContext& ctxt, MCGroup *p_group,
                                   uint4 p_card_id, bool p_shared, MCWebtalkBuf &b)
{
	MCControl *t_controls = p_group -> getcontrols();
	if (t_controls == nil)
		return;
	MCControl *t_ctrl = t_controls;
	do
	{
		wt_putc(b, ',');
		wt_emit_control(ctxt, t_ctrl, p_card_id, p_shared, b);
		t_ctrl = t_ctrl -> next();
	}
	while (t_ctrl != t_controls);
}

////////////////////////////////////////////////////////////////////////////////

// Reference counts used to mark shared (background) controls: a control
// referenced by more than one card is emitted once, flagged 'asBackground'.
struct MCWebtalkRefCount
{
	uint4 id;
	uint4 count;
	bool emitted;
};

struct MCWebtalkCardEmit
{
	MCExecContext& ctxt;
	MCWebtalkBuf &buf;
	MCStack *stack;
	MCWebtalkRefCount *refs;
	uint32_t nrefs;
	uint32_t card_index;
	const char *import_group;
	bool is_main;
};

static MCWebtalkRefCount *wt_find_ref(MCWebtalkCardEmit &e, uint4 p_id)
{
	for (uint32_t i = 0; i < e . nrefs; i++)
		if (e . refs[i] . id == p_id)
			return &e . refs[i];
	return nil;
}

// Count how many of this stack's cards reference each control id.
static void wt_count_refs(MCStack *p_stack, MCWebtalkRefCount *&r_refs, uint32_t &r_count)
{
	r_refs = nil;
	r_count = 0;
	uint32_t t_cap = 0;
	MCCard *t_first = p_stack -> getcards();
	if (t_first == nil)
		return;
	MCCard *t_card = t_first;
	do
	{
		MCObjptr *t_objs = t_card -> getobjptrs();
		if (t_objs != nil)
		{
			MCObjptr *t_op = t_objs;
			do
			{
				uint4 t_id = t_op -> getid();
				uint32_t i;
				for (i = 0; i < r_count; i++)
					if (r_refs[i] . id == t_id)
						break;
				if (i == r_count)
				{
					if (r_count == t_cap)
					{
						uint32_t t_newcap = t_cap == 0 ? 32 : t_cap * 2;
						if (!MCMemoryResizeArray(t_newcap, r_refs, t_cap))
							return; // out of memory - give up counting
					}
					r_refs[r_count] . id = t_id;
					r_refs[r_count] . count = 0;
					r_refs[r_count] . emitted = false;
					r_count++;
					i = r_count - 1;
				}
				r_refs[i] . count++;
				t_op = t_op -> next();
			}
			while (t_op != t_objs);
		}
		t_card = t_card -> next();
	}
	while (t_card != t_first);
}

// Emit the 'objects' entry for one card, then the controls its objptrs
// reference. Returns the JSON for the whole card section.
static void wt_emit_card_section(MCWebtalkCardEmit &e, MCCard *p_card,
                                 MCStringRef p_forced_name, bool p_first_of_stack)
{
	e . card_index++;
	MCWebtalkBuf &b = e . buf;

	if (e . card_index > 1)
		wt_printf(b, "\n\n// CARD MARKER START: CARD ID [%u]\n", e . card_index);

	wt_puts(b, "{\n  \"version\": \"1.0\",\n  \"timestamp\": \"");

	{
		time_t t_now = time(nil);
		struct tm *t_tm = gmtime(&t_now);
		char t_stamp[32];
		strftime(t_stamp, sizeof(t_stamp), "%Y-%m-%dT%H:%M:%S.000Z", t_tm);
		wt_puts(b, t_stamp);
	}

	wt_puts(b, "\"");

	// The main stack's script/custom props ride along on the first card.
	if (e . is_main && e . card_index == 1)
	{
		MCStringRef t_stack_script = e . stack -> _getscript();
		wt_puts(b, ",\n  \"stackScript\": ");
		wt_emit_script(b, t_stack_script);

		MCAutoValueRef t_props;
		e . stack -> GetCustomProperties(e . ctxt, &t_props);
		if (e . ctxt . HasError())
			e . ctxt . IgnoreLastError();
		bool t_has_props = *t_props != nil &&
			MCValueGetTypeCode(*t_props) == kMCValueTypeCodeArray;
		bool t_has_script = t_stack_script != nil &&
			!MCStringIsEmpty(t_stack_script);
		if (t_has_props || t_has_script)
		{
			wt_puts(b, ",\n  \"stackProperties\": ");
			bool t_first = true;
			wt_putc(b, '{');
			if (t_has_script)
			{
				wt_prop_key(b, "uWebTalkScript", t_first);
				wt_json_string(b, t_stack_script);
			}
			if (t_has_props)
				wt_emit_propset(e . ctxt, (MCArrayRef)*t_props, nil, b, t_first);
			wt_putc(b, '}');
		}
	}
	// Substack scripts are preserved under 'substackScript' on the first
	// card of each substack (a WebTalk-side importer can pick this up; the
	// field is ignored by the stock importer).
	else if (!e . is_main && p_first_of_stack)
	{
		MCStringRef t_sub_script = e . stack -> _getscript();
		if (t_sub_script != nil && !MCStringIsEmpty(t_sub_script))
		{
			wt_puts(b, ",\n  \"substackScript\": ");
			wt_json_string(b, t_sub_script);
		}
	}

	wt_printf(b, ",\n  \"liveCodeImportGroup\": \"%s\",\n  \"objects\": [\n",
	          e . import_group);

	// ---- the card object itself ----
	wt_puts(b, "    {\"name\": ");
	if (p_forced_name != nil)
		wt_json_string(b, p_forced_name);
	else if (p_card -> isunnamed())
		wt_printf(b, "\"card %u\"", e . card_index);
	else
		wt_json_name(b, p_card -> getname());

	if (e . card_index == 1)
		wt_puts(b, ", \"id\": \"card\"");
	else
		wt_printf(b, ", \"id\": \"card-%u\"", e . card_index);

	wt_puts(b, ", \"type\": \"card\"");
	wt_puts(b, ", \"position\": {\"left\": \"\", \"top\": \"\", \"width\": \"\", \"height\": \"\"}");
	wt_puts(b, ", \"script\": ");
	wt_emit_script(b, p_card -> _getscript());

	wt_puts(b, ", \"properties\": {");
	bool t_first = true;

	MCRectangle t_cardrect = e . stack -> getcardrect();
	wt_prop_number(b, "width", t_cardrect . width, t_first);
	wt_prop_number(b, "height", t_cardrect . height, t_first);

	// Stack-level colors become the card defaults on the first card (the
	// card's own colors follow, so they win on duplicate keys).
	if (e . is_main && e . card_index == 1)
		wt_emit_colors(e . stack, false, b, t_first);
	wt_emit_colors(p_card, false, b, t_first);
	wt_emit_custom_props(e . ctxt, p_card, p_card -> _getscript(), b, t_first);

	wt_puts(b, "}}");

	// ---- the card's controls ----
	MCObjptr *t_objs = p_card -> getobjptrs();
	if (t_objs != nil)
	{
		MCObjptr *t_op = t_objs;
		do
		{
			MCControl *t_ctrl = t_op -> getref();
			if (t_ctrl == nil)
			{
				t_op = t_op -> next();
				continue;
			}
			MCWebtalkRefCount *t_ref = wt_find_ref(e, t_ctrl -> getid());
			bool t_shared = t_ref != nil && t_ref -> count > 1;
			if (t_shared && t_ref -> emitted)
			{
				t_op = t_op -> next();
				continue;
			}
			if (t_ref != nil)
				t_ref -> emitted = true;

			wt_puts(b, ",\n    ");
			wt_emit_control(e . ctxt, t_ctrl, p_card -> getid(), t_shared, b);
			if (t_ctrl -> gettype() == CT_GROUP)
				wt_emit_group_children(e . ctxt, (MCGroup *)t_ctrl,
				                       p_card -> getid(), t_shared, b);

			t_op = t_op -> next();
		}
		while (t_op != t_objs);
	}

	wt_puts(b, "\n  ]\n}");

	if (e . card_index > 1)
		wt_printf(b, "\n// CARD MARKER END: CARD ID [%u]", e . card_index);
}

// Emit every card of the given stack.
static void wt_emit_stack_cards(MCWebtalkCardEmit &e, MCStringRef p_name_prefix)
{
	MCCard *t_first = e . stack -> getcards();
	if (t_first == nil)
		return;

	MCStringRef t_prefix = p_name_prefix;
	MCCard *t_card = t_first;
	uint32_t t_subcard = 0;
	do
	{
		t_subcard++;
		if (t_prefix != nil)
		{
			// 'substackName <card name|card n>'
			MCAutoStringRef t_forced;
			if (t_card -> isunnamed())
				/* UNCHECKED */ MCStringFormat(&t_forced, "%@card %u",
				                               t_prefix, t_subcard);
			else
				/* UNCHECKED */ MCStringFormat(&t_forced, "%@%@", t_prefix,
				                               MCNameGetString(t_card -> getname()));
			wt_emit_card_section(e, t_card, *t_forced, t_subcard == 1);
		}
		else
			wt_emit_card_section(e, t_card, nil, t_subcard == 1);
		t_card = t_card -> next();
	}
	while (t_card != t_first);
}

////////////////////////////////////////////////////////////////////////////////

IO_stat webtalk_export(MCExecContext& ctxt, MCStack *p_stack, IO_handle p_stream)
{
	if (p_stack == nil)
		return IO_ERROR;

	MCWebtalkBuf t_out;
	wt_init(t_out);

	MCWebtalkCardEmit e = { ctxt, t_out, p_stack, nil, 0, 0, "LiveCode-import", true };
	wt_count_refs(p_stack, e . refs, e . nrefs);
	wt_emit_stack_cards(e, nil);
	MCMemoryDeleteArray(e . refs);

	// Substacks: each card becomes a grouped card section of its own.
	uint32_t t_subindex = 0;
	MCStack *t_subfirst = p_stack -> getsubstacks();
	if (t_subfirst != nil)
	{
		MCStack *t_sub = t_subfirst;
		do
		{
			t_subindex++;
			char t_group[64];
			snprintf(t_group, sizeof(t_group), "LiveCode-import-%u", t_subindex + 1);

			MCAutoStringRef t_prefix;
			if (!t_sub -> isunnamed())
				/* UNCHECKED */ MCStringFormat(&t_prefix, "%@ ",
				                               MCNameGetString(t_sub -> getname()));
			else
				/* UNCHECKED */ MCStringFormat(&t_prefix, "substack %u ", t_subindex);

			MCWebtalkCardEmit t_se =
				{ ctxt, t_out, t_sub, nil, 0, e . card_index, t_group, false };
			wt_count_refs(t_sub, t_se . refs, t_se . nrefs);
			wt_emit_stack_cards(t_se, *t_prefix);
			e . card_index = t_se . card_index;
			MCMemoryDeleteArray(t_se . refs);

			t_sub = t_sub -> next();
		}
		while (t_sub != t_subfirst);
	}

	IO_stat t_stat = IO_NORMAL;
	if (t_out . ok && t_out . len > 0)
	{
		if (MCS_write(t_out . data, 1, t_out . len, p_stream) != IO_NORMAL)
			t_stat = IO_ERROR;
	}
	else if (!t_out . ok)
		t_stat = IO_ERROR;
	wt_free(t_out);
	return t_stat;
}

////////////////////////////////////////////////////////////////////////////////

MC_EXEC_DEFINE_EXEC_METHOD(Legacy, ExportWebtalkStack, 1)

void MCLegacyExecExportWebtalkStack(MCExecContext& ctxt, MCStringRef p_filename)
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
	    webtalk_export(ctxt, t_stack, t_stream) != IO_NORMAL)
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

MC_EXEC_DEFINE_EXEC_METHOD(Legacy, ExportWebtalkStackToVar, 1)

void MCLegacyExecExportWebtalkStackToVar(MCExecContext& ctxt, MCDataRef &r_data)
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
	    webtalk_export(ctxt, t_stack, t_stream) != IO_NORMAL ||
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
