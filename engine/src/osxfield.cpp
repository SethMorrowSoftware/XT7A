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

#include "osxprefix.h"

#include <ApplicationServices/ApplicationServices.h>

#include "globdefs.h"
#include "filedefs.h"
#include "objdefs.h"
#include "parsedef.h"

#include "uidc.h"
#include "field.h"
#include "paragraf.h"
#include "cdata.h"
#include "mcerror.h"
//#include "execpt.h"
#include "exec.h"
#include "util.h"
#include "MCBlock.h"

#include "globals.h"

#include "text.h"

bool MCField::macmatchfontname(const char *p_font_name, char p_derived_font_name[])
{
	CFStringRef t_cf_name;
	t_cf_name = CFStringCreateWithCString(kCFAllocatorDefault, p_font_name, kCFStringEncodingUTF8);
	if (t_cf_name == NULL)
		return false;

	CTFontRef t_font;
	t_font = CTFontCreateWithName(t_cf_name, 0.0, NULL);
	CFRelease(t_cf_name);

	if (t_font == NULL)
		return false;

	CFStringRef t_full_name_ref;
	t_full_name_ref = CTFontCopyFullName(t_font);
	CFStringRef t_style_name_ref;
	t_style_name_ref = (CFStringRef)CTFontCopyAttribute(t_font, kCTFontStyleNameAttribute);

	char t_style_name[64] = "";
	if (t_style_name_ref != NULL)
	{
		CFStringGetCString(t_style_name_ref, t_style_name, sizeof(t_style_name), kCFStringEncodingUTF8);
		CFRelease(t_style_name_ref);
	}

	char t_full_name[256] = "";
	if (t_full_name_ref != NULL)
	{
		CFStringGetCString(t_full_name_ref, t_full_name, sizeof(t_full_name), kCFStringEncodingUTF8);
		CFRelease(t_full_name_ref);
	}

	CFRelease(t_font);

	if (t_full_name[0] == '\0')
		return false;

	size_t t_full_name_length = strlen(t_full_name);

	if (MCCStringEqualCaseless(t_style_name, "Regular"))
		; // Do nothing
	else if (MCCStringEndsWithCaseless(t_full_name, "Bold Italic"))
		t_full_name[t_full_name_length - 12] = '\0';
	else if (MCCStringEndsWithCaseless(t_full_name, "Bold"))
		t_full_name[t_full_name_length - 5] = '\0';
	else if (MCCStringEndsWithCaseless(t_full_name, "Italic"))
		t_full_name[t_full_name_length - 7] = '\0';

	strcpy(p_derived_font_name, t_full_name);

	return true;
}


