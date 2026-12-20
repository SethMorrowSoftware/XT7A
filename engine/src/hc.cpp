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

#include "prefix.h"

#include "globdefs.h"
#include "filedefs.h"
#include "objdefs.h"
#include "parsedef.h"
#include "mcio.h"

#include "aclip.h"
#include "font.h"
#include "util.h"
#include "cdata.h"
#include "button.h"
#include "field.h"
#include "paragraf.h"
#include "image.h"
#include "scrolbar.h"
#include "group.h"
#include "objptr.h"
#include "card.h"
#include "stack.h"
#include "hndlrlst.h"
#include "hc.h"

#include "exec-interface.h"

#include "globals.h"

static uint4 maxid;
static uint4 version;

static uint2 iconx, icony;
static uint2 cursorx, cursory;

static uint2 hc_icons[HC_NICONS] =
    {
        24694, 2002, 1000, 1001, 1002, 1003,
        1004, 1005, 1006, 1007, 1008, 1019, 26884, 18814, 27056, 15420,
        16560, 6720, 16692, 3584, 24317, 29903, 1014, 1013, 1012, 29019,
        2730, 30557, 26865, 9301, 27009, 2162, 32488, 2335, 5472, 766, 902,
        26425, 29114, 4895, 6724, 21449, 24830, 17779, 8419, 7417, 26020,
        15279, 19381, 22308, 14953, 6464, 6179, 3835, 29484, 9120, 19162,
        1016, 32650, 1011, 11045, 20098, 21700, 20689, 21847, 1017, 10610,
        20696, 17481, 3430, 11645, 4432, 20965, 17357, 21209, 8961, 22855,
        4263, 15972, 20186, 32670, 26635, 25002, 32462, 21060, 2507, 31685,
        1020, 23078, 19678, 2478, 14767, 1018, 1015, 1009, 8538, 9761, 7012,
        13149, 16344, 17343, 12195, 28023, 28024, 28022, 18222, 18223, 290,
        25309, 24753, 21437, 31885, 29589, 16735, 21711, 17214, 6544, 11260,
        7142, 18607, 21573, 21574, 21575, 21576, 24694, 6560, 6491, 12722,
        24081, 27328, 22978, 15993, 2181, 13744, 13745, 8323, 10935, 17838,
        17896, 17890, 17937, 23613, 8348, 8347, 8979, 8964, 8980, 6044,
        6043, 28811, 28810, 8350, 8349, 23717, 23718, 29654, 27774, 3071,
        3358, 27969, 9104, 10181, 12411, 19638, 17264, 11714, 17169, 3333,
        11216, 16321, 2101, 2102, 2103, 2104, 2105, 2106, 26665, 49012,
        59013, 49014, 49044, 49045, 49046, 49047, 49048, 49049, 49056,
        49124, 65535, 1, 2, 59457 };

static uint2 mc_icons[HC_NICONS] =
    {
        330, 361, 344, 344, 379, 379, 342, 343,
        359, 335, 336, 359, 379, 339, 356, 320, 321, 396, 325, 324, 319,
        322, 320, 321, 396, 325, 324, 319, 322, 320, 321, 396, 325, 324,
        319, 322, 320, 321, 396, 325, 324, 319, 322, 367, 368, 396, 365,
        366, 367, 368, 396, 601, 602, 601, 602, 601, 602, 601, 602, 351,
        352, 350, 353, 352, 353, 387, 388, 387, 345, 345, 346, 337, 369,
        369, 338, 338, 338, 338, 337, 348, 344, 330, 330, 330, 361, 361,
        361, 361, 330, 362, 363, 364, 370, 328, 354, 378, 370, 358, 330,
        395, 380, 342, 360, 360, 360, 358, 358, 395, 383, 339, 371, 343,
        330, 357, 344, 356, 605, 606, 395, 389, 805, 806, 807, 808, 361,
        384, 389, 338, 341, 350, 350, 350, 353, 352, 352, 352, 352, 387,
        388, 387, 387, 388, 321, 320, 368, 367, 361, 321, 320, 368, 367,
        368, 367, 368, 367, 378, 370, 304, 385, 368, 368, 348, 361, 361,
        330, 330, 330, 330, 330, 330, 372, 373, 374, 375, 376, 377, 394,
        386, 394, 386, 394, 394, 393, 392, 391, 390, 339, 348, 605, 604,
        331, 349 };

static uint1 hqx[82] =
    {
        0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 0, 0, 13,
        14, 15, 16, 17, 18, 19, 0, 20, 21, 0, 0, 0, 0, 0,
        0, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33,
        34, 35, 36, 0, 37, 38, 39, 40, 41, 42, 43, 0, 44,
        45, 46, 47, 0, 0, 0, 0, 48, 49, 50, 51,52, 53, 54,
        0, 55, 56, 57, 58, 59, 60, 0, 0, 61, 62, 63};

void hcstat_append(const char *msg, ...)
{
	// Build the new message string (msg is printf format string)
	va_list t_args;
	va_start(t_args, msg);
	MCAutoStringRef t_new_line;
	/* UNCHECKED */ MCStringFormatV(&t_new_line, msg, t_args);
	
	// Turn the current MChcstat stringref into a mutable stringref
	MCAutoStringRef t_mutable_hcstat;
	/* UNCHECKED */ MCStringMutableCopyAndRelease(MChcstat, &t_mutable_hcstat);

	// If the string isn't empty, it needs a return char
	if (!MCStringIsEmpty(*t_mutable_hcstat))
		/* UNCHECKED */ MCStringAppendChar(*t_mutable_hcstat, '\n');

	// Append the new line
	/* UNCHECKED */ MCStringAppend(*t_mutable_hcstat, *t_new_line);

	// We've released the previous MChcstat var above so just copy as immutable into MChcstat.
	/* UNCHECKED */ MCStringCopy(*t_mutable_hcstat, MChcstat);
}

static uint32_t MCHCBitmapStride(uint32_t p_width)
{
	// rows are padded to a multiple of 4 bytes
	return ((p_width + 31) & ~0x1F ) / 8;
}

// Shift a buffer right by p_bits bits (big-endian bit order, MSB first). Used
// by the dx delta pass of the WOBA decoder below.
static void MCHCBitmapShiftRight(uint8_t *p_buffer, uint32_t p_length, uint32_t p_bits)
{
	int32_t t_bytes = (int32_t)(p_bits >> 3);
	uint32_t t_bits = p_bits & 7;
	for (int32_t i = (int32_t)p_length - 1; i >= 0; i--)
	{
		int32_t t_src = i - t_bytes;
		uint8_t t_value = 0;
		if (t_src >= 0)
		{
			if (t_bits == 0)
				t_value = p_buffer[t_src];
			else
			{
				t_value = p_buffer[t_src] >> t_bits;
				if (t_src >= 1)
					t_value |= p_buffer[t_src - 1] << (8 - t_bits);
			}
		}
		p_buffer[i] = t_value;
	}
}

// IM-2014-04-08: [[ Bug 12101 ]] Modify to return decoded bitmap data directly
// Decoder reworked to follow the reference WOBA implementation (Rebecca
// Bettencourt's woba.cpp, MIT license): the 0xA0-0xBF repeat prefix now applies
// to all data/row opcodes and is always reset, opcode 0x87 (copy 3 rows back)
// is supported, the pattern buffer is indexed by absolute row number, and all
// reads/writes are bounds-checked against the compressed data size.
static bool convert_hcbitmap_data(uint1 *sptr, uint4 p_size, uint2 p_top, uint2 width, uint2 height, uint8_t *&r_bitmapdata)
{
	uint8_t *t_data;
	uint32_t t_stride;

	t_stride = MCHCBitmapStride(width);

	if (!MCMemoryNewArray(t_stride * (height + 64), t_data))
		return false;

	uint8_t *t_row;
	uint8_t *t_tmp;
	if (!MCMemoryNewArray(t_stride, t_row))
	{
		MCMemoryDeleteArray(t_data);
		return false;
	}
	if (!MCMemoryNewArray(t_stride, t_tmp))
	{
		MCMemoryDeleteArray(t_row);
		MCMemoryDeleteArray(t_data);
		return false;
	}

	r_bitmapdata = t_data;

	uint8_t t_pattern[8] = {0xaa, 0x55, 0xaa, 0x55, 0xaa, 0x55, 0xaa, 0x55};
	uint8_t t_operand[256];

	uint1 *send = sptr + p_size;
	uint1 *startptr = sptr;
	uint32_t x = 0;
	uint32_t y = 0;
	uint32_t dx = 0;
	uint32_t dy = 0;
	uint32_t repeat = 1;
	uint32_t i, k;

	while (sptr < send && y < height)
	{
		uint1 opcode = *sptr++;
		if (opcode == 0)
		{
			if (sptr >= send)
				break;
			opcode = *sptr++;
		}

		if ((opcode & 0x80) == 0)
		{
			// z zero bytes followed by d data bytes
			uint32_t nd = opcode >> 4;
			uint32_t nz = opcode & 0x0F;
			for (i = 0; i < nd && sptr < send; i++)
				t_operand[i] = *sptr++;
			while (repeat > 0)
			{
				for (k = 0; k < nz; k++)
				{
					if (x < t_stride)
						t_row[x] = 0;
					x++;
				}
				for (i = 0; i < nd; i++)
				{
					if (x < t_stride)
						t_row[x] = t_operand[i];
					x++;
				}
				repeat--;
			}
			repeat = 1;
		}
		else if ((opcode & 0xE0) == 0xC0)
		{
			// (opcode & 0x1F) * 8 bytes of literal data
			uint32_t nd = (opcode & 0x1F) << 3;
			for (i = 0; i < nd && sptr < send; i++)
				t_operand[i] = *sptr++;
			while (repeat > 0)
			{
				for (i = 0; i < nd; i++)
				{
					if (x < t_stride)
						t_row[x] = t_operand[i];
					x++;
				}
				repeat--;
			}
			repeat = 1;
		}
		else if ((opcode & 0xE0) == 0xE0)
		{
			// (opcode & 0x1F) * 16 bytes of zero
			uint32_t nz = (opcode & 0x1F) << 4;
			while (repeat > 0)
			{
				for (k = 0; k < nz; k++)
				{
					if (x < t_stride)
						t_row[x] = 0;
					x++;
				}
				repeat--;
			}
			repeat = 1;
		}

		if ((opcode & 0xE0) == 0xA0)
		{
			// repeat the next instruction this many times
			repeat = opcode & 0x1F;
		}
		else
		{
			switch (opcode)
			{
			case 0x80:
				// one row of raw data; a repeat replays the same source row
				x = 0;
				while (repeat > 0 && y < height)
				{
					uint32_t t_avail = MCU_min(t_stride, (uint32_t)(send - sptr));
					memcpy(&t_data[y * t_stride], sptr, t_avail);
					if (t_avail < t_stride)
						memset(&t_data[y * t_stride + t_avail], 0, t_stride - t_avail);
					y++;
					repeat--;
				}
				repeat = 1;
				sptr += MCU_min(t_stride, (uint32_t)(send - sptr));
				break;
			case 0x81:
				// white row
				x = 0;
				while (repeat > 0 && y < height)
				{
					memset(&t_data[y * t_stride], 0, t_stride);
					y++;
					repeat--;
				}
				repeat = 1;
				break;
			case 0x82:
				// black row
				x = 0;
				while (repeat > 0 && y < height)
				{
					memset(&t_data[y * t_stride], 0xFF, t_stride);
					y++;
					repeat--;
				}
				repeat = 1;
				break;
			case 0x83:
				// pattern row; pattern buffer is indexed by absolute row
				{
					uint1 t_byte = 0;
					if (sptr < send)
						t_byte = *sptr++;
					x = 0;
					while (repeat > 0 && y < height)
					{
						t_pattern[(p_top + y) & 7] = t_byte;
						memset(&t_data[y * t_stride], t_byte, t_stride);
						y++;
						repeat--;
					}
					repeat = 1;
				}
				break;
			case 0x84:
				// last pattern
				x = 0;
				while (repeat > 0 && y < height)
				{
					memset(&t_data[y * t_stride], t_pattern[(p_top + y) & 7], t_stride);
					y++;
					repeat--;
				}
				repeat = 1;
				break;
			case 0x85:
				// copy previous row
				x = 0;
				while (repeat > 0 && y < height)
				{
					if (y > 0)
						memcpy(&t_data[y * t_stride], &t_data[(y - 1) * t_stride], t_stride);
					y++;
					repeat--;
				}
				repeat = 1;
				break;
			case 0x86:
				// copy row two back
				x = 0;
				while (repeat > 0 && y < height)
				{
					if (y > 1)
						memcpy(&t_data[y * t_stride], &t_data[(y - 2) * t_stride], t_stride);
					y++;
					repeat--;
				}
				repeat = 1;
				break;
			case 0x87:
				// copy row three back
				x = 0;
				while (repeat > 0 && y < height)
				{
					if (y > 2)
						memcpy(&t_data[y * t_stride], &t_data[(y - 3) * t_stride], t_stride);
					y++;
					repeat--;
				}
				repeat = 1;
				break;
			case 0x88: dx = 16; dy = 0; break;
			case 0x89: dx = 0;  dy = 0; break;
			case 0x8A: dx = 0;  dy = 1; break;
			case 0x8B: dx = 0;  dy = 2; break;
			case 0x8C: dx = 1;  dy = 0; break;
			case 0x8D: dx = 1;  dy = 1; break;
			case 0x8E: dx = 2;  dy = 2; break;
			case 0x8F: dx = 8;  dy = 0; break;
			default:
				// a row completes once the partial-row accumulator fills it
				if (x >= t_stride)
				{
					x = 0;
					if (dx != 0)
					{
						memcpy(t_tmp, t_row, t_stride);
						for (k = 0; k < (t_stride << 3) / dx; k++)
						{
							MCHCBitmapShiftRight(t_tmp, t_stride, dx);
							for (i = 0; i < t_stride; i++)
								t_row[i] ^= t_tmp[i];
						}
					}
					if (dy != 0 && y >= dy)
						for (i = 0; i < t_stride; i++)
							t_row[i] ^= t_data[(y - dy) * t_stride + i];
					memcpy(&t_data[y * t_stride], t_row, t_stride);
					y++;
				}
				break;
			}
		}
	}
	if (y < height)
	{
		hcstat_append("Error: ran off end of image at offset %d line %d",
		        (int)(sptr - startptr), y);
	}
	MCMemoryDeleteArray(t_row);
	MCMemoryDeleteArray(t_tmp);
	return true;
}

static const char *convert_font(char *sptr)
{
	return sptr;  // pass font names directly through: will be ugly on Windows systems!
}

static uint2 convert_style(uint2 istyle)
{
	uint2 ostyle = FA_DEFAULT_STYLE;
	if (istyle != 0xFFFF)
	{
		if (istyle & HC_TSTYLE_BOLD)
			ostyle = (FE_NORMAL << 4) + MCFW_BOLD;
		if (istyle & HC_TSTYLE_ITALIC)
			ostyle |= FA_ITALIC;
		if (istyle & HC_TSTYLE_UNDERLINE)
			ostyle |= FA_UNDERLINE;
		if (istyle & HC_TSTYLE_GROUP)
			ostyle |= FA_LINK;
	}
	return ostyle;
}

static char *convert_string(const char *string)
{
	const uint1 *sptr = (const uint1 *)string;
	char *newstring = new char[strlen(string) + 1];
	uint1 *dptr = (uint1 *)newstring;
	while (*sptr)
	{
		if (*sptr == 0x0D)
			*dptr = '\n';
		else
#ifdef _MACOSX
			*dptr = *sptr;
#else
			*dptr = MCisotranslations[*sptr];
#endif

		dptr++;
		sptr++;
	}
	*dptr = *sptr;
	return newstring;
}

static char *convert_script(const char *string)
{
	if (!*string)
		return NULL;

	const uint1 *sptr = (const uint1 *)string;
	uint2 conversions = 0;
	uint2 length = 0;

	while (*sptr)
	{
		switch (*sptr)
		{
		case 0xB2:
		case 0xB3:
		case 0xAD:
			conversions++;
			break;
		default:
			break;
		}
		length++;
		sptr++;
	}
	sptr = (const uint1 *)string;
	char *newstring = new char[length + conversions + 1];
	uint1 *dptr = (uint1 *)newstring;
	while (*sptr)
	{
		switch (*sptr)
		{
		case 0x0D:
			*dptr = '\n';
			break;
		case 0xC2:
			*dptr = '\\';
			break;
		case 0xB2:
			*dptr++ = '<';
			*dptr = '=';
			break;
		case 0xB3:
			*dptr++ = '>';
			*dptr = '=';
			break;
		case 0xAD:
			*dptr++ = '<';
			*dptr = '>';
			break;
		default:
#ifdef _MACOSX
			*dptr = *sptr;
#else
			*dptr = MCisotranslations[*sptr];
#endif

			break;
		}
		dptr++;
		sptr++;
	}
	*dptr = *sptr;
	return newstring;
}

static MCHcfield *findfield(MCHcfield *flist, uint2 fid)
{
	if (flist != NULL)
	{
		MCHcfield *fptr = flist;
		do
		{
			if (fptr->id == fid)
				return fptr;
			fptr = (MCHcfield *)fptr->next();
		}
		while (fptr != flist);
	}
	return NULL;
}

static MCHcbutton *findbutton(MCHcbutton *blist, uint2 bid)
{
	if (blist != NULL)
	{
		MCHcbutton *bptr = blist;
		do
		{
			if (bptr->id == bid)
				return bptr;
			bptr = (MCHcbutton *)bptr->next();
		}
		while (bptr != blist);
	}
	return NULL;
}

MCHcsnd::MCHcsnd()
{
	name = NULL;
	data = NULL;
}

MCHcsnd::~MCHcsnd()
{
	if (name != NULL)
		delete name;
	if (data != NULL)
		delete data;
}

Boolean MCHcsnd::import(uint4 inid, char *inname, char *sptr)
{
	id = inid;
	maxid = MCU_max((uint4)id, maxid);
	name = inname;
	uint2 type = get_uint2(sptr);
	uint2 hsize;
	real8 baserate;
	if (type == 1)
	{
		if (sptr[40]) // compressed sound
			return False;
		hsize = get_uint4(&sptr[16]);
		rate = get_uint2(&sptr[28]);
		baserate = (real8)(sptr[41] - 0x3C);
		size = get_uint4(&sptr[32]);
	}
	else
	{
		hsize = get_uint4(&sptr[10]);
		if (sptr[hsize + 20]) // compressed sound
			return False;
		rate = get_uint2(&sptr[hsize + 8]);
		baserate = (real8)(sptr[hsize + 21] - 0x3C);
		size = get_uint4(&sptr[hsize + 4]);
	}
	rate = (uint2)((real8)rate / pow(1.05946309434, (real8)baserate));
	data = new int1[size];
	memcpy(data, sptr + hsize + 22, size);
	uint1 *dptr = (uint1 *)data;
	uint4 i = size;
	while (i--)
		*dptr++ -= 128;
	return True;
}

MCAudioClip *MCHcsnd::build()
{
	MCAudioClip *aptr = new MCAudioClip;
	aptr->size = size;
	aptr->setname_cstring(name);
	delete name;
	name = NULL;
	aptr->samples = (int1 *)data;
	data = NULL;
	aptr->nchannels = 1;
	aptr->format = AF_SLINEAR;
	aptr->rate = rate;
	aptr->swidth = 1;
	return aptr;
}

MCHctext::MCHctext()
{
	card = False;
	atts = NULL;
	string = NULL;
}

MCHctext::~MCHctext()
{
	delete atts;
	delete string;
}

IO_stat MCHctext::parse(char *sptr)
{
	uint1 *uint1ptr = (uint1 *)sptr;
	int2 fid = (*uint1ptr << 8) | *(uint1ptr + 1);
	if (fid < 0)
	{
		card = True;
		id = -fid;
	}
	else
		id = fid;
	if (version == 1)
		string = convert_string(&sptr[2]);
	else
	{
		uint2 offset;
		uint2 *uint2ptr = (uint2 *)sptr;
		uint2 tsize = swap_uint2(&uint2ptr[1]);
		if (uint1ptr[4] & 0x80)
		{
			uint2 natts = swap_uint2(&uint2ptr[2]) & 0x7FFF;
			tsize -= natts;
			offset = natts + 4;
			natts = (natts >> 1) - 1;
			atts = new uint2[natts + 1];
			uint2 i;
			for (i = 0 ; i < natts ; i++)
				atts[i] = swap_uint2(&uint2ptr[i + 3]);
			atts[natts] = tsize;
		}
		else
		{
			tsize--;
			offset = 5;
		}
		char *newstring = new char[tsize + 1];
		strncpy(newstring, &sptr[offset], tsize);
		newstring[tsize] = '\0';
		string = convert_string(newstring);
		delete newstring;
	}
	return IO_NORMAL;
}

MCCdata *MCHctext::buildf(MCHcstak *hcsptr, MCField *parent)
{
	MCCdata *fptr = new MCCdata(cid);
	if (string == NULL)
		string = MCU_empty();
	char *eptr = string;
	MCParagraph *paragraphs = NULL;
	const char *tname;
	uint2 tsize;
	uint2 tstyle;
	uint2 aindex = 2;
	uint2 aoffset = 0;
	uint2 alength = 0;

    MCExecContext ctxt(nil, nil, nil);
	if (atts != NULL)
	{
		hcsptr->getatts(atts[1], tname, tsize, tstyle);
		alength = atts[aindex];
	}
	do
	{
		char *sptr = eptr;
		eptr = strchr(sptr, '\n');
		if (eptr != NULL)
			*eptr++ = '\0';
		uint2 length = strlen(sptr);
		MCParagraph *pgptr = new MCParagraph;
		pgptr->setparent(parent);
		MCAutoStringRef t_string;
		/* UNCHECKED */ MCStringCreateWithNativeChars((const char_t*)sptr, length, &t_string);
		pgptr->settext(*t_string);
		pgptr->appendto(paragraphs);
		if (atts != NULL)
		{
			uint2 cindex = 0;
			do
			{
                if (tname != NULL)
                {
                    MCAutoStringRef t_fontname;
                    MCStringCreateWithCString(tname, &t_fontname);
                    pgptr -> SetTextFontOfCharChunk(ctxt, (integer_t)cindex, (integer_t)MCU_min(length, cindex + alength), *t_fontname);
                }
				if (tsize != 0xFFFF)
                {
                    uinteger_t t_size;
                    t_size = tsize;
                    pgptr -> SetTextSizeOfCharChunk(ctxt, (integer_t)cindex, (integer_t)MCU_min(length, cindex + alength), &t_size);
                }
				if (tstyle != FA_DEFAULT_STYLE)
                {
                    MCInterfaceTextStyle t_style;
                    t_style . style = tstyle;
                    pgptr -> SetTextStyleOfCharChunk(ctxt, (integer_t)cindex, (integer_t)MCU_min(length, cindex + alength), t_style);
                }
				uint2 tlength = alength;
				if (alength <= length - cindex && eptr != NULL)
				{
					Boolean skip = alength == length - cindex;
					hcsptr->getatts(atts[aindex + 1], tname, tsize, tstyle);
					aoffset = atts[aindex];
					aindex += 2;
					alength = atts[aindex] - aoffset;
					if (skip)
					{
						cindex++;
						alength--;
					}
				}
				else
					alength -= length + 1 - cindex;
				cindex += tlength;
			}
			while (cindex < length);
		}
	}
	while (eptr != NULL);
	fptr->setparagraphs(paragraphs);
	return fptr;
}

MCCdata *MCHctext::buildb()
{
	MCCdata *bptr = new MCCdata(cid);
	bptr->setset(string[0] == '1');
	return bptr;
}

char *MCHctext::buildm()
{
	char *tstring = string;
	string = NULL;
	return tstring;
}

MCHcfield::MCHcfield()
{
	name = NULL;
	script = NULL;
	text = NULL;
}

MCHcfield::~MCHcfield()
{
	delete name;
	delete script;
	while (text != NULL)
	{
		MCHctext *tptr = text->remove
		                 (text);
		delete tptr;
	}
}

IO_stat MCHcfield::parse(char *sptr)
{
	int2 *int2ptr = (int2 *)sptr;
	uint2 *uint2ptr = (uint2 *)sptr;

	id = swap_uint2(&uint2ptr[1]);
	rect.x = swap_int2(&int2ptr[4]);
	rect.y = swap_int2(&int2ptr[3]);
	rect.width = swap_int2(&int2ptr[6]) - rect.x + 1;
	rect.height = swap_int2(&int2ptr[5]) - rect.y + 1;
	atts = (sptr[5] << 8) | (sptr[14] & 0xFF);
	style = sptr[15];
	tfont = swap_uint2(&uint2ptr[11]);
	tsize = swap_uint2(&uint2ptr[12]);
	hctstyle = swap_uint2(&uint2ptr[13]);
	tstyle = convert_style(hctstyle);
	talign = (sptr[21] & 0xFF);
	theight = swap_uint2(&uint2ptr[14]);
	uint2 offset = 15;
	if (sptr[offset * 2])
		name = strclone(&sptr[offset * 2]);
	script = convert_script(&sptr[offset * 2 + strlen(&sptr[offset * 2]) + 2]);
	return IO_NORMAL;
}

MCControl *MCHcfield::build(MCHcstak *hcsptr, MCStack *sptr)
{
	MCField *fptr = (MCField *)MCtemplatefield->clone(False, OP_NONE, false);
	fptr->parent = sptr;
	fptr -> setname_cstring(name != NULL ? name : "");
	delete name;
	fptr->altid = id;
	fptr->obj_id = ++maxid;
	if (script != NULL)
	{
		fptr -> setscript_cstring(script);
		delete script;
	}
	name = script = NULL;
	fptr->rect = rect;
	fptr->fontheight = theight;
	const char *fontname = hcsptr->getfont(tfont);
	if (fontname != NULL || tsize != HC_DEFAULT_TEXT_SIZE
	        || tstyle != FA_DEFAULT_STYLE)
	{
		if (fontname == NULL)
			fontname = HC_DEFAULT_TEXT_FONT;

		// MW-2012-02-17: [[ LogFonts ]] Set the font attributes of the object.
        MCAutoStringRef t_fontname;
        /* UNCHECKED */ MCStringCreateWithCString(fontname, &t_fontname);
		fptr -> setfontattrs(*t_fontname, tsize, tstyle);
	}
	fptr->flags &= ~(F_STYLE | F_DISPLAY_STYLE | F_SHOW_LINES | F_LOCK_TEXT
	                 | F_AUTO_TAB | F_SHARED_TEXT
	                 | F_F_DONT_SEARCH | F_DONT_WRAP);
	if (atts & HC_F_MARGINS)
	{
		fptr->leftmargin = fptr->rightmargin =
		                       fptr->topmargin = fptr->bottommargin = 14;
	}
	else
	{
		fptr->leftmargin = fptr->rightmargin =
		                       fptr->topmargin = fptr->bottommargin = 8;
	}

	if (!(fptr->flags & F_LOCK_TEXT))
		rect = MCU_reduce_rect(rect, -MCfocuswidth);
	else
		fptr->flags &= ~F_TRAVERSAL_ON;

	if (atts & HC_F_MULTIPLE)
		fptr->flags |= F_MULTIPLE_HILITES;
	if (atts & HC_F_AUTO_SELECT)
		fptr->flags |= F_LIST_BEHAVIOR | F_TRAVERSAL_ON;
	if (atts & HC_F_SHOW_LINES)
		fptr->flags |= F_SHOW_LINES;
	if (atts & HC_F_LOCK_TEXT)
	{
		fptr->flags |= F_LOCK_TEXT;
		if (!(atts & HC_F_AUTO_SELECT))
			fptr->flags &= ~F_TRAVERSAL_ON;
	}
	if (atts & HC_F_AUTO_TAB)
		fptr->flags |= F_AUTO_TAB;
	if (atts & HC_F_UNFIXED_HEIGHT)
		fptr->flags &= ~F_FIXED_HEIGHT;
	if (atts & HC_F_SHARED_TEXT)
		fptr->flags |= F_SHARED_TEXT | F_LOCK_TEXT;
	if (atts & HC_F_DONT_SEARCH)
		fptr->flags |= F_F_DONT_SEARCH;
	if (atts & HC_F_DONT_WRAP)
		fptr->flags |= F_DONT_WRAP;
	if (atts & HC_F_INVISIBLE)
		fptr->flags &= ~F_VISIBLE;

	switch (talign)
	{
	case HC_TALIGN_LEFT:
		fptr->flags |= F_ALIGN_LEFT;
		break;
	case HC_TALIGN_CENTER:
		fptr->flags |= F_ALIGN_CENTER;
		break;
	case HC_TALIGN_RIGHT:
		fptr->flags |= F_ALIGN_RIGHT;
		break;
	}
	switch (style)
	{
	case HC_FSTYLE_TRANS:
		fptr->flags |= F_3D;
		break;
	case HC_FSTYLE_OPAQUE:
		fptr->flags |= F_OPAQUE | F_3D;
		break;
	case HC_FSTYLE_RECT:
		fptr->flags |= F_SHOW_BORDER | F_OPAQUE | F_3D;
		break;
	case HC_FSTYLE_SHADOW:
		fptr->flags |= F_SHOW_BORDER | F_OPAQUE | F_SHADOW;
		break;
	case HC_FSTYLE_SCROLL:
		fptr->flags |= F_SHOW_BORDER | F_OPAQUE | F_3D;
		fptr->flags &= ~F_SHOW_LINES;
		if (!(fptr->flags & F_VSCROLLBAR))
		{
			fptr->flags |= F_VSCROLLBAR;
			fptr->vscrollbar = new MCScrollbar(*MCtemplatescrollbar);
			fptr->vscrollbar->setparent(fptr);
			fptr->vscrollbar->allowmessages(False);
			fptr->vscrollbar->setflag(False, F_TRAVERSAL_ON);
			fptr->setsbrects();
		}
		break;
	}
	uint2 ci;
	if (!fptr->getcindex(DI_FORE, ci))
		ci = fptr->createcindex(DI_FORE);
	fptr->colors[ci].red = fptr->colors[ci].green = fptr->colors[ci].blue
	                     = hctstyle & HC_TSTYLE_OUTLINE ? MAXUINT2 : 0;
	fptr->colors[ci].flags = DoRed | DoGreen | DoBlue;
	while (text != NULL)
	{
		MCHctext *tptr = text->remove
		                 (text);
		MCCdata *newfdata = tptr->buildf(hcsptr, fptr);
		newfdata->appendto(fptr->fdata);
		delete tptr;
	}
	return fptr;
}

MCHcbutton::MCHcbutton()
{
	name = NULL;
	script = NULL;
	text = NULL;
}

MCHcbutton::~MCHcbutton()
{
	delete name;
	delete script;
	while (text != NULL)
	{
		MCHctext *tptr = text->remove
		                 (text);
		delete tptr;
	}
}

IO_stat MCHcbutton::parse(char *sptr)
{
	int2 *int2ptr = (int2 *)sptr;
	uint2 *uint2ptr = (uint2 *)sptr;

	id = swap_uint2(&uint2ptr[1]);
	rect.x = swap_int2(&int2ptr[4]);
	rect.y = swap_int2(&int2ptr[3]);
	rect.width = swap_int2(&int2ptr[6]) - rect.x + 1;
	rect.height = swap_int2(&int2ptr[5]) - rect.y + 1;
	atts = (sptr[5] << 8) | (sptr[14] & 0xFF);
	style = sptr[15];
	titlewidth = swap_uint2(&uint2ptr[8]);
	icon = swap_uint2(&uint2ptr[9]);
	tfont = swap_uint2(&uint2ptr[11]);
	tsize = swap_uint2(&uint2ptr[12]);
	hctstyle = swap_uint2(&uint2ptr[13]);
	tstyle = convert_style(hctstyle);
	talign = (sptr[21] & 0xFF);
	uint2 offset = 15;
	if (sptr[offset * 2])
		name = strclone(&sptr[offset * 2]);
	script = convert_script(&sptr[offset * 2 + strlen(&sptr[offset * 2]) + 2]);
	return IO_NORMAL;
}

MCControl *MCHcbutton::build(MCHcstak *hcsptr, MCStack *sptr)
{
	MCButton *bptr = (MCButton *)MCtemplatebutton->clone(False, OP_NONE, false);
	bptr->parent = sptr;
	bptr->setname_cstring(name != NULL ? name : "");
	delete name;
	bptr->altid = id;
	bptr->obj_id = ++maxid;
	bptr->rect = rect;
	if (script != NULL)
	{
		bptr -> setscript_cstring(script);
		delete script;
	}
	name = script = NULL;
	bptr->flags &= ~(F_STYLE | F_DISPLAY_STYLE | F_ALIGNMENT | F_SHOW_ICON
	                 | F_TRAVERSAL_ON | F_SHOW_NAME | F_AUTO_HILITE
	                 | F_SHARED_HILITE | F_HILITE_MODE | F_ARM_MODE);
	bptr->family = atts & 0x0F;
	if (!(atts & HC_B_NOT_SHARED))
		bptr->flags |= F_SHARED_HILITE;
	if (atts & HC_B_SHOW_NAME)
		bptr->flags |= F_SHOW_NAME;
	if (atts & HC_B_AUTO_HILITE || bptr->family)
		bptr->flags |= F_AUTO_HILITE;
	if (atts & HC_B_INVISIBLE)
		bptr->flags &= ~F_VISIBLE;
	if (atts & HC_B_DISABLED)
		bptr->flags |= F_DISABLED;
	while (text != NULL)
	{
		MCHctext *tptr = text->remove
		                 (text);
		if (!(bptr->flags & F_SHARED_HILITE) && tptr->cid != 0)
		{
			MCCdata *newbdata = tptr->buildb();
			newbdata->appendto(bptr->bdata);
		}
		else
		{
			MCStringRef t_menustring = nil;
			/* UNCHECKED */ MCStringCreateWithCString(tptr->buildm(), t_menustring);
			MCValueAssign(bptr->menustring, t_menustring);
			MCValueRelease(t_menustring);
		}
		delete tptr;
	}
	switch (style)
	{
	case HC_BSTYLE_TRANS:
		break;
	case HC_BSTYLE_OPAQUE:
		bptr->flags |= F_STANDARD | F_OPAQUE | F_HILITE_FILL | F_ARM_BORDER;
		break;
	case HC_BSTYLE_DEFAULT:
		bptr->flags |= F_DEFAULT;
	case HC_BSTYLE_STANDARD:
		bptr->flags |= F_STANDARD | F_SHOW_BORDER | F_OPAQUE
		               | F_3D | F_HILITE_BOTH | F_ARM_BORDER;
		break;
	case HC_BSTYLE_RECT:
		bptr->flags |= F_RECTANGLE | F_SHOW_BORDER | F_OPAQUE
		               | F_3D | F_HILITE_BOTH | F_ARM_BORDER;
		break;
	case HC_BSTYLE_SHADOW:
		bptr->flags |= F_STANDARD | F_SHOW_BORDER | F_OPAQUE
		               | F_SHADOW | F_HILITE_BOTH | F_ARM_BORDER;
		break;
	case HC_BSTYLE_ROUND:
		bptr->flags |=  F_ROUNDRECT | F_SHOW_BORDER | F_OPAQUE | F_HILITE_FILL;
		break;
	case HC_BSTYLE_CHECK:
		bptr->flags |= F_CHECK;
		talign = HC_TALIGN_LEFT;
		icon = 0;
		break;
	case HC_BSTYLE_RADIO:
		bptr->flags |= F_RADIO;
		talign = HC_TALIGN_LEFT;
		icon = 0;
		break;
	case HC_BSTYLE_OVAL:
		bptr->flags |= F_OVAL_BUTTON | F_HILITE_FILL;
		break;
	case HC_BSTYLE_POPUP:
		bptr->flags |= F_MENU | F_SHOW_BORDER | F_OPAQUE
		               | F_ALIGN_CENTER | F_ARM_BORDER;
		bptr->menumode = WM_OPTION;
		talign = HC_TALIGN_LEFT;
		bptr->menuhistory = icon;
		bptr->labelwidth = titlewidth;
		icon = 0;
		bptr->resetlabel();
		break;
	}
	switch (talign)
	{
	case HC_TALIGN_LEFT:
		bptr->flags |= F_ALIGN_LEFT;
		break;
	case HC_TALIGN_CENTER:
		bptr->flags |= F_ALIGN_CENTER;
		break;
	case HC_TALIGN_RIGHT:
		bptr->flags |= F_ALIGN_RIGHT;
		break;
	}
	uint4 iid = hcsptr->geticon(icon);
	if (iid != 0)
	{
		bptr->icons = new iconlist;
		memset(bptr->icons, 0, sizeof(iconlist));
		bptr->icons->iconids[CI_DEFAULT] = iid;	
		bptr->flags |= F_SHOW_ICON;

		// MW-2012-02-17: [[ LogFonts ]] Set the font attributes of the object.
		bptr -> setfontattrs(MCSTR("textfont"), 9, FA_DEFAULT_STYLE);
		bptr -> fontheight = 12;
	}
	else
	{
		bptr->fontheight = heightfromsize(tsize);
		const char *fontname = hcsptr->getfont(tfont);
		if (fontname != NULL || tsize != HC_DEFAULT_TEXT_SIZE
		        || tstyle != FA_DEFAULT_STYLE)
		{
			if (fontname == NULL)
				fontname = HC_DEFAULT_TEXT_FONT;

			// MW-2012-02-17: [[ LogFonts ]] Set the font attributes of the object.
            MCAutoStringRef t_fontname;
            /* UNCHECKED */ MCStringCreateWithCString(fontname, &t_fontname);
			bptr -> setfontattrs(*t_fontname, tsize, tstyle);
		}
	}
	uint2 ci;
	if (!bptr->getcindex(DI_FORE, ci))
		ci = bptr->createcindex(DI_FORE);
	bptr->colors[ci].red = bptr->colors[ci].green = bptr->colors[ci].blue
	                     = hctstyle & HC_TSTYLE_OUTLINE ? MAXUINT2 : 0;
	bptr->colors[ci].flags = DoRed | DoGreen | DoBlue;
	if (bptr->flags & F_SHARED_HILITE)
	{
		MCCdata *newbdata = new MCCdata(0);
		newbdata->setset(atts & HC_B_HILITED);
		newbdata->appendto(bptr->bdata);
	}
	return bptr;
}

MCHcbmap::MCHcbmap()
{
	name = NULL;
	mask = nil;
	data = nil;
	visible = True;
	xhot = yhot = 1;
}

MCHcbmap::~MCHcbmap()
{
	delete name;
	if (data != nil)
		MCMemoryDeleteArray(data);
	if (mask != nil)
		MCMemoryDeleteArray(mask);
}

void MCHcbmap::setvisible(Boolean newvis)
{
	visible = newvis;
}

void MCHcbmap::icon(uint4 inid, char *inname, char *sptr)
{
	id = inid;
	name = inname;
	rect.x = iconx;
	rect.y = icony;
	iconx += 32;
	if (iconx >= 512)
	{
		iconx = 0;
		icony += 32;
	}
	rect.width = rect.height = 32;
	// IM-2014-04-08: [[ Bug 12101 ]] Copy raw bitmap to data
	/* UNCHECKED */ MCMemoryAllocateCopy((uint8_t*)sptr, 128, data);
}

void MCHcbmap::cursor(uint4 inid, char *inname, char *sptr)
{
	id = inid;
	name = inname;
	rect.x = cursorx;
	rect.y = cursory;
	cursorx += 16;
	if (cursorx >= 512)
	{
		cursorx = 0;
		cursory += 16;
	}
	rect.width = rect.height = 16;
	mrect = rect;
	// IM-2014-04-08: [[ Bug 12101 ]] Copy raw bitmaps to data and mask
	/* UNCHECKED */ MCMemoryAllocateCopy((uint8_t*)sptr, 32, data);
	/* UNCHECKED */ MCMemoryAllocateCopy((uint8_t*)sptr + 32, 32, mask);
	xhot = get_uint2(&sptr[64]);
	yhot = get_uint2(&sptr[66]);
}

IO_stat MCHcbmap::parse(char *sptr, uint4 p_blocksize)
{
	int2 *int2ptr = (int2 *)sptr;
	uint4 *uint4ptr = (uint4 *)sptr;
	id = swap_uint4(&uint4ptr[2]);
	maxid = MCU_max(id, maxid);
	uint4 offset;
	uint4 masksize, imagesize;
	if (version == 1)
	{
		mrect.x = swap_int2(&int2ptr[15]) & 0xFFE0;
		mrect.y = swap_int2(&int2ptr[14]);
		mrect.width = (swap_int2(&int2ptr[17]) - mrect.x + 31) & 0xFFE0;
		mrect.height = swap_int2(&int2ptr[16]) - mrect.y;
		rect.x = swap_int2(&int2ptr[19]) & 0xFFE0;
		rect.y = swap_int2(&int2ptr[18]);
		rect.width = (swap_int2(&int2ptr[21]) - rect.x + 31) & 0xFFE0;
		rect.height = swap_int2(&int2ptr[20]) - rect.y;
		masksize = swap_uint4(&uint4ptr[13]);
		imagesize = swap_uint4(&uint4ptr[14]);
		offset = 60;
	}
	else
	{
		mrect.x = swap_int2(&int2ptr[17]) & 0xFFE0;
		mrect.y = swap_int2(&int2ptr[16]);
		mrect.width = (swap_int2(&int2ptr[19]) - mrect.x + 31) & 0xFFE0;
		mrect.height = swap_int2(&int2ptr[18]) - mrect.y;
		rect.x = swap_int2(&int2ptr[21]) & 0xFFE0;
		rect.y = swap_int2(&int2ptr[20]);
		rect.width = (swap_int2(&int2ptr[23]) - rect.x + 31) & 0xFFE0;
		rect.height = swap_int2(&int2ptr[22]) - rect.y;
		masksize = swap_uint4(&uint4ptr[14]);
		imagesize = swap_uint4(&uint4ptr[15]);
		offset = 64;
	}
	// Clamp the compressed data extents to the size of the block.
	if (offset >= p_blocksize)
		return IO_ERROR;
	masksize = MCU_min(masksize, p_blocksize - offset);
	// IM-2014-04-08: [[ Bug 12101 ]] Decode bitmap to mask
	if (masksize != 0)
		/* UNCHECKED */ convert_hcbitmap_data((uint8_t*)&sptr[offset], masksize, mrect.y, mrect.width, mrect.height, mask);
	else if (mrect.width != 0 && mrect.height != 0)
	{
		// A mask bounding rect without mask data means the mask is the whole
		// rect filled opaque.
		uint32_t t_maskbytes = MCHCBitmapStride(mrect.width) * mrect.height;
		if (MCMemoryNewArray(t_maskbytes, mask))
			memset(mask, 0xFF, t_maskbytes);
	}
	offset += masksize;
	if (offset >= p_blocksize)
		return IO_ERROR;
	imagesize = MCU_min(imagesize, p_blocksize - offset);
	// IM-2014-04-08: [[ Bug 12101 ]] Decode bitmap to data
	if (rect.width != 0 && rect.height != 0)
		/* UNCHECKED */ convert_hcbitmap_data((uint8_t*)&sptr[offset], imagesize, rect.y, rect.width, rect.height, data);
	return IO_NORMAL;
}

void MCImageBitmapApplyPlane(MCImageBitmap *p_dst, uint8_t *p_src, uindex_t p_src_stride, uint32_t p_value);
void surface_merge_with_mask(void *p_pixels, uint4 p_pixel_stride, void *p_mask, uint4 p_mask_stride, uint4 p_offset, uint4 p_width, uint4 p_height);
MCControl *MCHcbmap::build()
{
	if (data == nil)
		return nil;

	uint8_t *data2;
	data2 = nil;

	if (mask == nil)
	{
		// IM-2014-04-08: [[ Bug 12101 ]] Use data bitmap as mask if not given
		/* UNCHECKED */ MCMemoryAllocateCopy(data, rect.height * MCHCBitmapStride(rect.width), mask);
        mrect = rect;
	}
	else
	{
		MCRectangle trect = MCU_union_rect(mrect, rect);

		uint32_t t_stride;
		t_stride = MCHCBitmapStride(trect.width);

		uint32_t t_bytes;
		t_bytes = t_stride * trect.height;

		if (!MCU_equal_rect(trect, mrect))
		{
			// IM-2014-04-08: [[ Bug 12101 ]] Resize mask bitmap to new size
			uint8_t *t_newmask;
			t_newmask = nil;

			/* UNCHECKED */ MCMemoryNewArray(t_bytes, t_newmask);

			uint32_t t_mask_stride;
			t_mask_stride = MCHCBitmapStride(mrect.width);

			uint4 sbpl = t_mask_stride;
			uint4 offset = (mrect.y - trect.y) * t_stride + (mrect.x - trect.x) / 8;
			for (uint32_t i = 0 ; i < mrect.height ; i++)
				MCMemoryCopy(&t_newmask[i * t_stride + offset], &mask[i * sbpl], sbpl);
			MCMemoryDeleteArray(mask);
			mask = t_newmask;
			mrect = trect;
		}

		if (!MCU_equal_rect(trect, rect))
		{
			// IM-2014-04-08: [[ Bug 12101 ]] Resize data bitmap to new size
			uint8_t* t_newdata;
			t_newdata = nil;

			/* UNCHECKED */ MCMemoryNewArray(t_bytes, t_newdata);

			uint4 sbpl = MCHCBitmapStride(rect.width);
			uint4 offset = (rect.y - trect.y) * t_stride + (rect.x - trect.x) / 8;
			for (uint32_t i = 0 ; i < rect.height ; i++)
				MCMemoryCopy(&t_newdata[i * t_stride + offset], &data[i * sbpl], sbpl);
			MCMemoryDeleteArray(data);
			data = t_newdata;
			rect = trect;
		}

		// IM-2014-04-08: [[ Bug 12101 ]] Make bits set in data opaque in mask
		uint4 bytes = t_bytes;
		uint1 *sptr = data;
		uint1 *dptr = mask;
		while (bytes--)
			*dptr++ |= *sptr++;

		// IM-2014-04-08: [[ Bug 12101 ]] Extract bits set in mask but not in data - these will be opaque white in final image
		/* UNCHECKED */ MCMemoryAllocateCopy(mask, t_bytes, data2);
		bytes = t_bytes;
		sptr = data;
		dptr = data2;
		while (bytes--)
			*dptr++ ^= *sptr++;
	}

	MCImage *iptr = (MCImage *)MCtemplateimage->clone(False, OP_NONE, false);

	iptr->obj_id = id;
	iptr->rect = rect;
	if (!visible)
		iptr->flags &= ~F_VISIBLE;
	iptr->flags |= MCscreen->getpad() >> 3;
	iptr->flags |= F_RLE;

	uint32_t t_bytes, t_stride;
	t_stride = MCHCBitmapStride(rect.width);
	t_bytes = t_stride * rect.height;

	MCImageBitmap *t_bitmap = nil;
	MCImageCompressedBitmap *t_compressed = nil;
	/* UNCHECKED */ MCImageBitmapCreate(rect.width, rect.height, t_bitmap);
	// set first plane to opaque black
	MCImageBitmapApplyPlane(t_bitmap, data, t_stride, 0xFF000000);
	// set second plane to opaque white
	if (data2 != nil)
		MCImageBitmapApplyPlane(t_bitmap, data2, t_stride, 0xFFFFFFFF);
	if (mask != nil)
	{
		surface_merge_with_mask(t_bitmap->data, t_bitmap->stride, mask, t_stride, 0, rect.width, rect.height);
		MCImageBitmapCheckTransparency(t_bitmap);
	}
	MCImageCompress(t_bitmap, false, t_compressed);
	iptr->setcompressedbitmap(t_compressed);
	MCImageFreeBitmap(t_bitmap);
	MCImageFreeCompressedBitmap(t_compressed);

	if (mask != nil)
		MCMemoryDeleteArray(mask);
	if (data != nil)
		MCMemoryDeleteArray(data);
	if (data2 != nil)
		MCMemoryDeleteArray(data2);

	mask = data = data2 = nil;

	iptr->setname_cstring(name != NULL ? name : "");
	delete name;
	name = NULL;
	iptr->xhot = xhot;
	iptr->yhot = yhot;
	return iptr;
}

MCHccard::MCHccard()
{
	name = NULL;
	script = NULL;
	objects = NULL;
	hcbuttons = NULL;
	hcfields = NULL;
	hctexts = NULL;
}

MCHccard::~MCHccard()
{
	delete name;
	delete script;
	delete objects;
	while (hcbuttons != NULL)
	{
		MCHcbutton *bptr = hcbuttons->remove
		                   (hcbuttons);
		delete bptr;
	}
	while (hcfields != NULL)
	{
		MCHcfield *fptr = hcfields->remove
		                  (hcfields);
		delete fptr;
	}
	while (hctexts != NULL)
	{
		MCHctext *fptr = hctexts->remove
		                 (hctexts);
		delete fptr;
	}
}

IO_stat MCHccard::parse(char *sptr)
{
	uint2 *uint2ptr = (uint2 *)sptr;
	uint4 *uint4ptr = (uint4 *)sptr;
	id = swap_uint4(&uint4ptr[2]);
	maxid = MCU_max(id, maxid);
	uint2 ntext;
	uint4 offset;
	if (version == 1)
	{
		bmapid = swap_uint4(&uint4ptr[3]);
		bkgdid = swap_uint4(&uint4ptr[8]);
		nobjects = swap_uint2(&uint2ptr[18]);
		ntext = swap_uint2(&uint2ptr[22]);
		atts = sptr[18];
		offset = 25;
	}
	else
	{
		bmapid = swap_uint4(&uint4ptr[4]);
		bkgdid = swap_uint4(&uint4ptr[9]);
		nobjects = swap_uint2(&uint2ptr[20]);
		ntext = swap_uint2(&uint2ptr[24]);
		atts = sptr[20];
		offset = 27;
	}
	if (nobjects)
		objects = new uint2[nobjects];
	uint2 i;
	for (i = 0 ; i < nobjects ; i++)
	{
		objects[i] = sptr[offset * 2 + 4];
		switch (objects[i])
		{
		case HC_OTYPE_BUTTON:
			{
				MCHcbutton *newbutton = new MCHcbutton;
				newbutton->appendto(hcbuttons);
				if (newbutton->parse(&sptr[offset * 2]) != IO_NORMAL)
					return IO_ERROR;
			}
			break;
		case HC_OTYPE_FIELD:
			{
				MCHcfield *newfield = new MCHcfield;
				newfield->appendto(hcfields);
				if (newfield->parse(&sptr[offset * 2]) != IO_NORMAL)
					return IO_ERROR;
			}
			break;
		default:
			hcstat_append("Error: Unknown object type %x",
			        swap_uint2(&uint2ptr[offset]));
			break;
		}
		offset += swap_uint2(&uint2ptr[offset]) >> 1;
	}
	offset <<= 1;
	while (ntext--)
	{
		MCHctext *newtext = new MCHctext;
		newtext->cid = id;
		newtext->appendto(hctexts);
		if (newtext->parse(&sptr[offset]) != IO_NORMAL)
			return IO_ERROR;
		if (version == 1)
			if (newtext->string != NULL)
				offset += strlen(newtext->string) + 3;
			else
				offset += 3;
		else
			offset += (uint2ptr[(offset >> 1) + 1] + 1 & ~0x01) + 4;
	}

	if (sptr[offset])
		name = strclone(&sptr[offset]);
	script = convert_script(&sptr[offset + strlen(&sptr[offset]) + 1]);
	
	return IO_NORMAL;
}

MCCard *MCHccard::build(MCHcstak *hcsptr, MCStack *sptr)
{
	MCObjptr *newoptr;
	MCCard *cptr = MCtemplatecard->clone(False, False);
	cptr->obj_id = id;
	cptr->setname_cstring(name != NULL ? name : "");
	delete name;
	if (script != NULL)
	{
		cptr -> setscript_cstring(script);
		delete script;
	}
	name = script = NULL;
	if (atts & HC_BC_DONT_SEARCH)
		cptr->flags |= F_G_DONT_SEARCH;
	if (atts & HC_BC_CANT_DELETE)
		cptr->flags |= F_G_CANT_DELETE;
	newoptr = new MCObjptr;
	newoptr->setparent(cptr);
	newoptr->setid(bkgdid);
	newoptr->appendto(cptr->objptrs);
	if (bmapid != 0)
	{
		newoptr = new MCObjptr;
		newoptr->setparent(cptr);
		newoptr->setid(bmapid);
		newoptr->appendto(cptr->objptrs);
		MCHcbmap *bmptr = hcsptr->getbmap(bmapid);
		bmptr->setvisible((atts & HC_BC_HIDE_BMAP) == 0);
	}
	MCHcbkgd *bgptr = hcsptr->getbkgd(bkgdid);
	while (hctexts != NULL)
	{
		MCHctext *tptr = hctexts->remove
		                 (hctexts);
		if (tptr->card)
		{
			MCHcfield *fptr = findfield(hcfields, tptr->id);
			if (fptr != NULL)
				tptr->appendto(fptr->text);
			else
			{
				MCHcbutton *bptr = findbutton(hcbuttons, tptr->id);
				if (bptr != NULL)
					tptr->appendto(bptr->text);
				else
					delete tptr;
			}
		}
		else
		{
			MCHcfield *fptr = findfield(bgptr->hcfields, tptr->id);
			if (fptr != NULL)
				tptr->appendto(fptr->text);
			else
			{
				MCHcbutton *bptr = findbutton(bgptr->hcbuttons, tptr->id);
				if (bptr != NULL)
					tptr->appendto(bptr->text);
				else
					delete tptr;
			}
		}
	}
	uint2 i;
	for (i = 0 ; i < nobjects ; i++)
		switch (objects[i])
		{
		case HC_OTYPE_BUTTON:
			{
				MCHcbutton *bptr = hcbuttons->remove
				                   (hcbuttons);
				MCControl *newbutton = bptr->build(hcsptr, sptr);
				newbutton->setparent(sptr);
				newbutton->appendto(sptr->controls);
				newoptr = new MCObjptr;
				newoptr->setparent(cptr);
				newoptr->setid(newbutton->getid());
				newoptr->appendto(cptr->objptrs);
				delete bptr;
			}
			break;
		case HC_OTYPE_FIELD:
			{
				MCHcfield *fptr = hcfields->remove
				                  (hcfields);
				MCControl *newfield = fptr->build(hcsptr, sptr);
				newfield->setparent(sptr);
				newfield->appendto(sptr->controls);
				newoptr = new MCObjptr;
				newoptr->setparent(cptr);
				newoptr->setid(newfield->getid());
				newoptr->appendto(cptr->objptrs);
				delete fptr;
			}
			break;
		}
	return cptr;
}

MCHcbkgd::MCHcbkgd()
{
	name = NULL;
	script = NULL;
	objects = NULL;
	hcbuttons = NULL;
	hcfields = NULL;
	hctexts = NULL;
}

MCHcbkgd::~MCHcbkgd()
{
	delete name;
	delete script;
	delete objects;
	while (hcbuttons != NULL)
	{
		MCHcbutton *bptr = hcbuttons->remove
		                   (hcbuttons);
		delete bptr;
	}
	while (hcfields != NULL)
	{
		MCHcfield *fptr = hcfields->remove
		                  (hcfields);
		delete fptr;
	}
	while (hctexts != NULL)
	{
		MCHctext *fptr = hctexts->remove
		                 (hctexts);
		delete fptr;
	}
}

IO_stat MCHcbkgd::parse(char *sptr)
{
	uint2 *uint2ptr = (uint2 *)sptr;
	uint4 *uint4ptr = (uint4 *)sptr;
	id = swap_uint4(&uint4ptr[2]);
	maxid = MCU_max(id, maxid);
	uint4 offset;
	uint2 ntext;
	if (version == 1)
	{
		bmapid = swap_uint4(&uint4ptr[3]);
		nobjects = swap_uint2(&uint2ptr[16]);
		ntext = swap_uint2(&uint2ptr[20]);
		atts = sptr[18];
		offset = 23;
	}
	else
	{
		bmapid = swap_uint4(&uint4ptr[4]);
		nobjects = swap_uint2(&uint2ptr[18]);
		ntext = swap_uint2(&uint2ptr[22]);
		atts = sptr[20];
		offset = 25;
	}
	if (nobjects)
		objects = new uint2[nobjects];
	uint2 i;
	for (i = 0 ; i < nobjects ; i++)
	{
		objects[i] = sptr[offset * 2 + 4];
		switch (objects[i])
		{
		case HC_OTYPE_BUTTON:
			{
				MCHcbutton *newbutton = new MCHcbutton;
				newbutton->appendto(hcbuttons);
				if (newbutton->parse(&sptr[offset * 2]) != IO_NORMAL)
					return IO_ERROR;
			}
			break;
		case HC_OTYPE_FIELD:
			{
				MCHcfield *newfield = new MCHcfield;
				newfield->appendto(hcfields);
				if (newfield->parse(&sptr[offset * 2]) != IO_NORMAL)
					return IO_ERROR;
			}
			break;
		default:
			hcstat_append("Error: bad object type %x",
			        swap_uint2(&uint2ptr[offset]));
			break;
		}
		offset += swap_uint2(&uint2ptr[offset]) >> 1;
	}
	offset <<= 1;
	while (ntext--)
	{
		MCHctext *newtext = new MCHctext;
		newtext->cid = 0;
		newtext->appendto(hctexts);
		if (newtext->parse(&sptr[offset]) != IO_NORMAL)
			return IO_ERROR;
		if (version == 1)
			if (newtext->string != NULL)
				offset += strlen(newtext->string) + 3;
			else
				offset += 3;
		else
			offset += (uint2ptr[(offset >> 1) + 1] + 1 & ~0x01) + 4;
	}

	if (sptr[offset])
		name = strclone(&sptr[offset]);
	script = convert_script(&sptr[offset + strlen(&sptr[offset]) + 1]);
	return IO_NORMAL;
}

MCGroup *MCHcbkgd::build(MCHcstak *hcsptr, MCStack *sptr)
{
	MCGroup *gptr = (MCGroup *)MCtemplategroup->clone(False, OP_NONE, false);
	// MW-2011-08-09: [[ Groups ]] HC backgrounds are shared.
	gptr->flags = (gptr -> flags & ~F_GROUP_ONLY) | F_GROUP_SHARED;
	gptr->obj_id = id;
	gptr->setname_cstring(name != NULL ? name : "");
	delete name;
	gptr->rect = sptr->getrect();
	gptr->rect.x = gptr->rect.y = 0;
	if (script != NULL)
	{
		gptr -> setscript_cstring(script);
		delete script;
	}
	name = script = NULL;
	if (atts & HC_BC_DONT_SEARCH)
		gptr->flags |= F_G_DONT_SEARCH;
	if (atts & HC_BC_CANT_DELETE)
		gptr->flags |= F_G_CANT_DELETE;
	if (bmapid != 0)
	{
		MCHcbmap *bmptr = hcsptr->removebmap(bmapid);
		bmptr->setvisible((atts & HC_BC_HIDE_BMAP) == 0);
		MCControl *iptr = bmptr->build();
		delete bmptr;
		if (iptr != NULL)
		{
			iptr->setparent(gptr);
			iptr->appendto(gptr->controls);
		}
	}
	while (hctexts != NULL)
	{
		MCHctext *tptr = hctexts->remove
		                 (hctexts);
		MCHcfield *fptr = findfield(hcfields, tptr->id);
		if (fptr != NULL)
			tptr->appendto(fptr->text);
		else
		{
			MCHcbutton *bptr = findbutton(hcbuttons, tptr->id);
			if (bptr != NULL)
				tptr->appendto(bptr->text);
			else
				delete tptr;
		}
	}
	uint2 i;
	for (i = 0 ; i < nobjects ; i++)
		switch (objects[i])
		{
		case HC_OTYPE_BUTTON:
			{
				MCHcbutton *bptr = hcbuttons->remove
				                   (hcbuttons);
				MCControl *newbutton = bptr->build(hcsptr, sptr);
				newbutton->setparent(gptr);
				newbutton->appendto(gptr->controls);
				delete bptr;
			}
			break;
		case HC_OTYPE_FIELD:
			{
				MCHcfield *fptr = hcfields->remove
				                  (hcfields);
				MCControl *newfield = fptr->build(hcsptr, sptr);
				newfield->setparent(gptr);
				newfield->appendto(gptr->controls);
				delete fptr;
			}
			break;
		}
	return gptr;
}

MCHcstak::MCHcstak(char *inname)
{
	name = inname;
	script = NULL;
	fullbuffer = NULL;
	pages = NULL;
	marks = NULL;
	npages = 0;
	fonts = NULL;
	atts = NULL;
	nfonts = natts = 0;
	npbuffers = 0;
	pbuffersizes = NULL;
	pbuffers = NULL;
	hcbkgds = NULL;
	hcbmaps = NULL;
	hccards = NULL;
	icons = NULL;
	cursors = NULL;
	snds = NULL;
}

MCHcstak::~MCHcstak()
{
	delete name;
	delete script;
	delete fullbuffer;
	delete pages;
	delete marks;
	delete fonts;
	delete atts;
	uint4 i;
	for (i = 0 ; i < npbuffers ; i++)
		delete pbuffers[i];
	if (pbuffers != NULL)
	{
		delete pbuffers;
		delete pbuffersizes;
	}
	while (hcbkgds != NULL)
	{
		MCHcbkgd *bgptr = hcbkgds->remove
		                  (hcbkgds);
		delete bgptr;
	}
	while (hcbmaps != NULL)
	{
		MCHcbmap *bmptr = hcbmaps->remove
		                  (hcbmaps);
		delete bmptr;
	}
	while (hccards != NULL)
	{
		MCHccard *cptr = hccards->remove
		                 (hccards);
		delete cptr;
	}
	while (icons != NULL)
	{
		MCHcbmap *bmptr = icons->remove
		                  (icons);
		delete bmptr;
	}
	while (cursors != NULL)
	{
		MCHcbmap *bmptr = cursors->remove
		                  (cursors);
		delete bmptr;
	}
	while (snds != NULL)
	{
		MCHcsnd *sptr = snds->remove
		                (snds);
		delete sptr;
	}
}

uint4 MCHcstak::geticon(uint2 iid)
{
	if (iid == 0)
		return 0;
	if (icons != NULL)
	{
		MCHcbmap *bptr = icons;
		do
		{
			if (bptr->id == iid)
				return iid;
			bptr = bptr->next();
		}
		while (bptr != icons);
	}
	uint2 i;
	for (i = 0 ; i < HC_NICONS ; i++)
		if (iid == hc_icons[i])
			return mc_icons[i];
	return HC_DEFAULT_ICON;
}

MCHcbmap *MCHcstak::getbmap(uint4 bid)
{
	MCHcbmap *bptr = hcbmaps;
	do
	{
		if (bptr->id == bid)
			return bptr;
		bptr = bptr->next();
	}
	while (bptr != hcbmaps);
	return NULL;
}

MCHcbmap *MCHcstak::removebmap(uint4 bid)
{
	MCHcbmap *bptr = getbmap(bid);
	return bptr->remove
	       (hcbmaps);
}

MCHcbkgd *MCHcstak::getbkgd(uint4 bid)
{
	MCHcbkgd *bptr = hcbkgds;
	do
	{
		if (bptr->id == bid)
			return bptr;
		bptr = bptr->next();
	}
	while (bptr != hcbkgds);
	return NULL;
}

const char *MCHcstak::getfont(uint2 fid)
{
	uint2 i;
	for (i = 0 ; i < nfonts ; i++)
		if (fonts[i].id == fid)
			return fonts[i].name;
	return NULL;
}

void MCHcstak::getatts(uint2 aid, const char *&font,
                       uint2 &size, uint2 &style)
{
	uint2 i;
	for (i = 0 ; i < natts ; i++)
		if (atts[i].id == aid)
		{
			if (atts[i].fid != 0xFFFF)
				font = getfont(atts[i].fid);
			else
				font = NULL;
			size = atts[i].size;
			style = atts[i].style;
			return;
		}
	font = NULL;
	size = 0xFFFF;
	style = FA_DEFAULT_STYLE;
}

IO_stat MCHcstak::read(IO_handle stream)
{
	char header[HC_HEADER_SIZE];
	uint4 boffset = 0;
	uint4 roffset = 0;
	uint4 rsize = 0;
	HC_File_type filetype = HC_RAW;
	uint4 *uint4buff = (uint4 *)header;
	uint2 *uint2buff;
	uint4 size;
	if (IO_read(header, HC_HEADER_SIZE, stream) != IO_NORMAL)
		return IO_ERROR;
	swap_uint4(&uint4buff[1]);
	if (uint4buff[1] == HC_STAK)
	{
		MCS_seek_set(stream, 0);
		filetype = HC_RAW;
	}
	else
	{
		swap_uint4(&uint4buff[1]);
		if (header[0] == '\0' && header[74] == '\0' && header[82] == '\0')
		{
			if (!strnequal(&header[65], "STAK", 4))
				return IO_ERROR;
			filetype = HC_MACBIN;
			delete name;
			name = new char[strlen(&header[2]) + 1];
			strcpy(name, &header[2]);
			uint1 *uint1ptr = (uint1 *)header;
			roffset = uint1ptr[83] << 24 | uint1ptr[84] << 16
			          | uint1ptr[85] << 8 | uint1ptr[86];
			roffset += 128 + 127;
			roffset &= 0xFFFFFF80;
			rsize = uint1ptr[87] << 24 | uint1ptr[88] << 16
			        | uint1ptr[89] << 8 | uint1ptr[90];
			MCS_seek_set(stream, 128);
		}
		else
		{
			header[255] = '\0';
			uint4 foffset;
			if (MCU_offset("BinHex", header, foffset))
			{
				filetype = HC_BINHEX;
				while(header[foffset] != ':')
				{
					foffset++;
					if (header[foffset] == '\0')
						return IO_ERROR;
				}
				MCS_seek_set(stream, ++foffset);
				uint4 fsize = (uint4)MCS_fsize(stream) - foffset;
				char *tbuffer = new char[fsize * 3 / 4];
				uint1 *uint1ptr = (uint1 *)tbuffer;
				uint1 byte;
				uint2 tcount = 0;
				uint1 tbuf[4];
				uint4 tsize = fsize;
				while (tsize--)
				{
					if (IO_read_uint1(&byte, stream) != IO_NORMAL)
						return IO_ERROR;
					while ((byte == '\n' || byte == '\r') && tsize--)
						if (IO_read_uint1(&byte, stream) != IO_NORMAL)
							return IO_ERROR;
					if (byte == ':')
						break;
					tbuf[tcount++] = hqx[byte - '!'];
					if (tcount == 4)
					{
						uint1ptr[boffset++] = tbuf[0] << 2 | tbuf[1] >> 4;
						uint1ptr[boffset++] = tbuf[1] << 4 | tbuf[2] >> 2;
						uint1ptr[boffset++] = tbuf[2] << 6 | tbuf[3];
						tcount = 0;
					}
				}
				uint4 fullsize = fsize;
				fullbuffer = new char[fullsize];
				uint4 doffset = 0;
				uint1 *eptr = uint1ptr + boffset;
				while (uint1ptr < eptr)
				{
					uint1 byte = *uint1ptr++;
					uint2 count = 1;
					if (byte == 0x90 && *uint1ptr == 0)
						uint1ptr++;
					else
						if (*uint1ptr == 0x90)
						{
							uint1ptr++;
							count = *uint1ptr++;
							if (count == 0)
							{
								fullbuffer[doffset++] = byte;
								byte = 0x90;
								if (*uint1ptr == 0x90)
								{
									uint1ptr++;
									count = *uint1ptr++;
									if (count < 2)
										count = 2;
								}
								else
									count = 1;
							}
						}
					while (count--)
						fullbuffer[doffset++] = byte;
					if (doffset > fullsize - 256)
					{
						MCU_realloc((char **)&fullbuffer, fullsize,
						            fullsize + fsize, sizeof(uint1));
						fullsize += fsize;
					}
				}
				uint1ptr = (uint1 *)fullbuffer;
				delete name;
				name = new char[uint1ptr[0] + 1];
				strcpy(name, &tbuffer[1]);
				delete[] tbuffer;

				uint2 toffset = uint1ptr[0] + 2;
				if (!strnequal(&fullbuffer[toffset], "STAK", 4))
					return IO_ERROR;

				toffset += 10;
				roffset = uint1ptr[toffset] << 24 | uint1ptr[toffset + 1] << 16
				          | uint1ptr[toffset + 2] << 8 | uint1ptr[toffset + 3] + 2;
				toffset += 4;
				rsize = uint1ptr[toffset] << 24 | uint1ptr[toffset + 1] << 16
				        | uint1ptr[toffset + 2] << 8 | uint1ptr[toffset + 3];
				memcpy(fullbuffer, &fullbuffer[uint1ptr[0] + 22], roffset + rsize);
				boffset = 0;
			}
			else
				return IO_ERROR;
		}
	}
	uint2 i;
	uint4 type = 0;
	char *buffer;
	while (type != HC_TAIL)
	{
		if (filetype == HC_BINHEX)
		{
			buffer = &fullbuffer[boffset];
			uint2buff = (uint2 *)buffer;
			uint4buff = (uint4 *)buffer;
			type = swap_uint4(&uint4buff[1]);
			size = swap_uint4(&uint4buff[0]);
			boffset += size;
		}
		else
		{
			if (IO_read_uint4(&size, stream) != IO_NORMAL
			        || IO_read_uint4(&type, stream) != IO_NORMAL)
				return IO_ERROR;
			if (type == HC_BUGS)
				size = 512;
			fullbuffer = new char[size];
			if (IO_read(&fullbuffer[8], size - 8, stream) != IO_NORMAL)
				return IO_ERROR;
			buffer = fullbuffer;
			uint2buff = (uint2 *)buffer;
			uint4buff = (uint4 *)buffer;
		}
		uint2 offset;
		switch (type)
		{
		case HC_STAK:
			version = buffer[108];
			if (version > 2)
				return IO_ERROR;
			if (version == 0)
				version = 1;
			rect.width = swap_uint2(&uint2buff[221]);
			rect.height = swap_uint2(&uint2buff[220]);
			if (version == 1 || rect.width == 0 || rect.height == 0)
			{
				rect.width = 512;
				rect.height = 342;
			}
			script = convert_script(&buffer[1536]);
			break;
		case HC_LIST:
			if (version == 1)
				pagesize = swap_uint2(&uint2buff[12]);
			else
				pagesize = swap_uint2(&uint2buff[14]);
			break;
		case HC_PAGE:
			MCU_realloc((char **)&pbuffers, npbuffers,
			            npbuffers + 1, sizeof(char *));
			MCU_realloc((char **)&pbuffersizes, npbuffers,
			            npbuffers + 1, sizeof(uint2));
			pbuffersizes[npbuffers] = size;
			pbuffers[npbuffers] = new char[size];
			memcpy(pbuffers[npbuffers++], buffer, size);
			break;
		case HC_BKGD:
			{
				MCHcbkgd *newbkgd = new MCHcbkgd;
				newbkgd->appendto(hcbkgds);
				if (newbkgd->parse(buffer) != IO_NORMAL)
					return IO_ERROR;
			}
			break;
		case HC_CARD:
			{
				MCHccard *newcard = new MCHccard;
				newcard->appendto(hccards);
				if (newcard->parse(buffer) != IO_NORMAL)
					return IO_ERROR;
			}
			break;
		case HC_BMAP:
			{
				MCHcbmap *newbmap = new MCHcbmap;
				newbmap->appendto(hcbmaps);
				if (newbmap->parse(buffer, size) != IO_NORMAL)
					return IO_ERROR;
			}
			break;
		case HC_STBL:
			if ((natts = swap_uint2(&uint2buff[9])) != 0)
			{
				atts = new Hcatts[natts];
				offset = 13;
				for (i = 0 ; i < natts ; i++)
				{
					atts[i].id = swap_uint2(&uint2buff[offset]);
					atts[i].fid = swap_uint2(&uint2buff[offset + 5]);
					atts[i].style = convert_style(swap_uint2(&uint2buff[offset + 6]));
					atts[i].size = swap_uint2(&uint2buff[offset + 7]);
					offset += 12;
				}
			}
			break;
		case HC_FTBL:
			if ((nfonts = swap_uint2(&uint2buff[9])) != 0)
			{
				fonts = new Hcfont[nfonts];
				offset = 12;
				for (i = 0 ; i < nfonts ; i++)
				{
					fonts[i].id = swap_uint2(&uint2buff[offset]);
					fonts[i].name = convert_font(&buffer[(offset + 1) * 2]);
					offset += (strlen(&buffer[(offset + 1) * 2]) + 4) >> 1;
				}
			}
			break;
		case HC_FREE:
		case HC_MAST:
		case HC_PRNT:
		case HC_PRFT:
		case HC_PRST:
		case HC_TAIL:
			break;
		default:
			hcstat_append("Error: unknown section type -> %x", type);

			if (filetype == HC_BINHEX)
				return IO_ERROR;
			break;
		}
		if (filetype != HC_BINHEX)
		{
			delete fullbuffer;
			fullbuffer = NULL;
		}
	}
	if (filetype == HC_RAW || rsize == 0)
	{
#ifdef _MACOSX
		return macreadresources();
#else
			return IO_NORMAL;
#endif
	}
	if (filetype == HC_MACBIN)
	{
		fullbuffer = new char[rsize];
		MCS_seek_set(stream, roffset);
		if (MCS_readfixed(fullbuffer, rsize, stream) != IO_NORMAL)
			return IO_ERROR;
	}
	else
		memcpy(fullbuffer, &fullbuffer[roffset], rsize);
	iconx = icony = cursorx = cursory = 0;
	buffer = fullbuffer;
	uint4buff = (uint4 *)buffer;
	char *rdata = &buffer[swap_uint4(&uint4buff[0])];
	char *rheader = rdata + swap_uint4(&uint4buff[2]);
	uint2 typecount = get_uint2(&rheader[28]) + 1;
	char *strings = rheader + get_uint2(&rheader[26]);
	char *objects = &rheader[typecount * 8 + 30];
	for (i = 0 ; i < typecount ; i++)
	{
		uint4 type = get_uint4(&rheader[i * 8 + 30]);
		uint2 count = get_uint2(&rheader[i * 8 + 34]) + 1;
		while (count--)
		{
			uint2 id = get_uint2(objects);
			uint2 soffset = get_uint2(&objects[2]);
			char *tname;
			if (soffset == MAXUINT2)
				tname = MCU_empty();
			else
			{
				uint2 length = strings[soffset];
				tname = new char[length + 1];
				strncpy(tname, &strings[soffset + 1], length);
				tname[length] = '\0';
			}
			uint4 offset = get_uint4(&objects[4]);
			offset &= 0xFFFFFF;
			switch (type)
			{
			case HC_ICON:
				{
					MCHcbmap *newicon = new MCHcbmap;
					newicon->appendto(icons);
					newicon->icon(id, tname, &rdata[offset + 4]);
				}
				break;
			case HC_CURS:
				{
					MCHcbmap *newcurs = new MCHcbmap;
					newcurs->appendto(cursors);
					newcurs->cursor(id, tname, &rdata[offset + 4]);
				}
				break;
			case HC_SND:
				{
					MCHcsnd *newsnd = new MCHcsnd;
					if (newsnd->import(id, tname, &rdata[offset + 4]))
						newsnd->appendto(snds);
					else
						delete newsnd;
				}
				break;
			default:
				hcstat_append("Not converting %4.4s id %5d \"%s\"",
				        (char *)&type, id, tname);
				delete tname;
				break;
			}
			objects += 12;
		}
	}
	return IO_NORMAL;
}

MCStack *MCHcstak::build()
{
	MCStack *sptr = MCtemplatestack->clone();
	sptr->flags |= F_HC_STACK | F_HC_ADDRESSING | F_DYNAMIC_PATHS;
	const char *tname = strrchr(name, PATH_SEPARATOR);
	if (tname != NULL)
		tname += 1;
	else
		tname = name;
	sptr->setname_cstring(tname);
	delete name;
	if (script != NULL)
	{
		sptr -> setscript_cstring(script);
		delete script;
		if (sptr->hlist != NULL)
		{
			delete sptr->hlist;
			sptr->hlist = NULL;
		}
	}
	name = script = NULL;
	sptr->rect = rect;
	// MW-2012-02-17: [[ LogFonts ]] Set the font attributes of the object.
	sptr -> setfontattrs(MCSTR(HC_DEFAULT_TEXT_FONT), HC_DEFAULT_TEXT_SIZE, FA_DEFAULT_STYLE);
	sptr->fontheight = heightfromsize(HC_DEFAULT_TEXT_SIZE);
	uint4 i;
	for (i = 0 ; i < npbuffers ; i++)
	{
		buffer = pbuffers[i];
		uint4 *uint4buff = (uint4 *)buffer;
		MCU_realloc((char **)&pages, npages,
		            npages + pbuffersizes[i] / pagesize + 1, sizeof(uint4));
		MCU_realloc((char **)&marks, npages,
		            npages + pbuffersizes[i] / pagesize + 1, sizeof(uint1));
		uint2 offset = 0;
		do
		{
			// MW-2008-02-12: [[ Bug 5232 ]] Crash when importing certain HC stack - just added
			//   bounds checks.
			if ((offset * (pagesize / 4) + 6) * 4 + 4 > pbuffersizes[i])
				break;

			// MW-2008-02-27: [[ Bug 5977 ]] Originally adjusted for shorts.

			if ((offset * pagesize + 28) + 1 > pbuffersizes[i])
				break;
			pages[npages] = swap_uint4(&uint4buff[offset * (pagesize / 4) + 6]);
			marks[npages] = buffer[offset * pagesize + 28] & 0x10;
			offset++;
		}
		while (pages[npages++] != 0
		        && (offset - 1) * pagesize + 28 < pbuffersizes[i]);
		npages--;
		delete pbuffers[i];
	}
	if (pbuffers != NULL)
	{
		npbuffers = 0;
		delete pbuffers;
		pbuffers = NULL;
		delete pbuffersizes;
		pbuffersizes = NULL;
	}
	if (pages == NULL)
		while (hccards != NULL)
		{
			MCHccard *cptr = hccards->remove
			                 (hccards);
			MCCard *newcard = cptr->build(this, sptr);
			newcard->setparent(sptr);
			newcard->appendto(sptr->cards);
			delete cptr;
		}
	else
	{
		for (i = 0 ; i < npages ; i++)
		{
			MCHccard *cptr = hccards;
			do
			{
				if (cptr->id == pages[i])
				{
					cptr->remove
					(hccards);
					MCCard *newcard = cptr->build(this, sptr);
					newcard->setmark(marks[i]);
					newcard->setparent(sptr);
					newcard->appendto(sptr->cards);
					delete cptr;
					break;
				}
				cptr = cptr->next();
			}
			while (cptr != hccards);
		}
	}
	while (hcbkgds != NULL)
	{
		MCHcbkgd *bgptr = hcbkgds->remove
		                  (hcbkgds);
		MCControl *newobj = bgptr->build(this, sptr);
		newobj->setparent(sptr);
		newobj->appendto(sptr->controls);
		delete bgptr;
	}
	while (hcbmaps != NULL)
	{
		MCHcbmap *bmptr = hcbmaps->remove
		                  (hcbmaps);
		MCControl *newobj = bmptr->build();
		if (newobj != NULL)
		{
			newobj->setparent(sptr);
			newobj->appendto(sptr->controls);
		}
		delete bmptr;
	}
	if (icons != NULL)
	{
		MCGroup *gptr = (MCGroup *)MCtemplategroup->clone(False, OP_NONE, false);
		// MW-2011-08-09: [[ Groups ]] HC backgrounds are shared.
		gptr->flags = (gptr -> flags & ~F_GROUP_ONLY) | F_GROUP_SHARED;
		gptr->obj_id = ++maxid;
		gptr->setname_cstring("HC Icons");
		gptr->setparent(sptr);
		MCControl *cptr = (MCControl *)gptr;
		cptr->appendto(sptr->controls);
		while (icons != NULL)
		{
			MCHcbmap *bmptr = icons->remove
			                  (icons);
			MCControl *newobj = bmptr->build();
			if (newobj != NULL)
			{
				newobj->setparent(gptr);
				newobj->appendto(gptr->controls);
			}
			delete bmptr;
		}
	}
	if (cursors != NULL)
	{
		MCGroup *gptr = (MCGroup *)MCtemplategroup->clone(False, OP_NONE, false);
		gptr->obj_id = ++maxid;
		// MW-2011-08-09: [[ Groups ]] HC backgrounds are shared.
		gptr->flags = (gptr -> flags & ~F_GROUP_ONLY) | F_GROUP_SHARED;
		gptr->setname_cstring("HC cursors");
		gptr->setparent(sptr);
		MCControl *cptr = (MCControl *)gptr;
		cptr->appendto(sptr->controls);
		while (cursors != NULL)
		{
			MCHcbmap *bmptr = cursors->remove
			                  (cursors);
			MCControl *newobj = bmptr->build();
			if (newobj != NULL)
			{
				newobj->setparent(gptr);
				newobj->appendto(gptr->controls);
			}
			delete bmptr;
		}
	}
	while (snds != NULL)
	{
		MCHcsnd *sndptr = snds->remove
		                  (snds);
		MCAudioClip *aptr = sndptr->build();
		aptr->setparent(sptr);
		aptr->appendto(sptr->aclips);
		delete sndptr;
	}
	sptr->obj_id = maxid;
	return sptr;
}


IO_stat hc_import(MCStringRef name, IO_handle stream, MCStack *&sptr)
{
	maxid = 0;
	MCValueAssign(MChcstat, kMCEmptyString);

    char* t_name;
    /* UNCHECKED */ MCStringConvertToCString(name, t_name);
	MCHcstak *hcstak = new MCHcstak(t_name);
	hcstat_append("Loading stack %s...", t_name);
	uint2 startlen = MCStringGetLength(MChcstat);
	IO_stat stat;
	if ((stat = hcstak->read(stream)) == IO_NORMAL)
		sptr = hcstak->build();
	
	delete hcstak;
	if (!MClockerrors && MCStringGetLength(MChcstat) != startlen)
	{
		MCStack *tptr = MCdefaultstackptr->findstackname(MCN_hcstat);
		if (tptr != NULL)
		{
			sptr->open();
			tptr->openrect(MCdefaultstackptr->getrect(), WM_MODELESS,
			               NULL, WP_DEFAULT, OP_NONE);
		}
	}
	return stat;
}


