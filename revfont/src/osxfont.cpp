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

#include <map>
#include <string>

#include <string.h>
#include <sys/stat.h>
#include <CoreText/CoreText.h>

#include "revfont.h"

// was OXTB7, now XT7-A: the ATS font calls this used (ATSFontActivateFromFileSpecification,
// FSSpec) are gone from current macOS SDKs. Core Text registers the same
// file for this process only, as ATS's local context did, and the results
// are those the ATS version gave: not found when there is no such file, a
// bad font when macOS will not take it.

std::map<std::string, CFURLRef> s_font_map;

static CFURLRef font_url(const char *p_filename)
{
	return CFURLCreateFromFileSystemRepresentation(kCFAllocatorDefault,
		(const UInt8 *)p_filename, strlen(p_filename), false);
}

FontLoadStatus FontLoad(const char *p_filename)
{
	struct stat t_info;
	if (p_filename == NULL || stat(p_filename, &t_info) != 0)
		return kFontLoadStatusNotFound;

	CFURLRef t_url;
	t_url = font_url(p_filename);
	if (t_url == NULL)
		return kFontLoadStatusNotFound;

	CFErrorRef t_error;
	t_error = NULL;
	bool t_registered;
	t_registered = CTFontManagerRegisterFontsForURL(t_url, kCTFontManagerScopeProcess, &t_error);
	if (!t_registered && t_error != NULL &&
		CFErrorGetCode(t_error) == kCTFontManagerErrorAlreadyRegistered)
		t_registered = true; // ATS let a font be loaded twice
	if (t_error != NULL)
		CFRelease(t_error);

	if (!t_registered)
	{
		CFRelease(t_url);
		return kFontLoadStatusBadFont;
	}

	std::string t_key(p_filename);
	if (s_font_map . count(t_key) == 0)
		s_font_map[t_key] = t_url;
	else
		CFRelease(t_url);

	return kFontLoadStatusSuccess;
}

bool FontUnload(const char *p_filename)
{
	std::map<std::string, CFURLRef>::iterator t_it;
	t_it = s_font_map . find(p_filename);
	if (t_it == s_font_map . end())
		return false;

	CTFontManagerUnregisterFontsForURL(t_it -> second, kCTFontManagerScopeProcess, NULL);
	CFRelease(t_it -> second);
	s_font_map . erase(t_it);

	return true;
}
