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

#include "globdefs.h"

#include <Carbon/Carbon.h>
#ifdef FEATURE_QUICKTIME
#include <QuickTime/QuickTime.h>
#endif

#include <unistd.h>

inline char *pStrcpy(unsigned char *dest, const unsigned char *src)
{
	memmove(dest, src, (long)*src + 1);
	return (char*)dest;
}

inline unsigned char *c2pstr(char *str)
{
	size_t t_len = strlen(str);
	if (t_len > 255) t_len = 255;
	memmove(str + 1, str, t_len);
	str[0] = (unsigned char)t_len;
	return (unsigned char *)str;
}

inline char *p2cstr(unsigned char *str)
{
	size_t t_len = str[0];
	memmove(str, str + 1, t_len);
	str[t_len] = '\0';
	return (char *)str;
}

inline void p2cstrcpy(char *dest, const unsigned char *src)
{
	size_t t_len = src[0];
	memmove(dest, src + 1, t_len);
	dest[t_len] = '\0';
}

inline void c2pstrcpy(unsigned char *dest, const char *src)
{
	size_t t_len = strlen(src);
	if (t_len > 255) t_len = 255;
	dest[0] = (unsigned char)t_len;
	memmove(dest + 1, src, t_len);
}

#ifdef __LP64__
#define typeLongInteger     typeSInt32
#define typeShortFloat      typeIEEE32BitFloatingPoint
#define typeLongFloat       typeIEEE64BitFloatingPoint
#define typeMagnitude       typeUInt32
#define typeFSS             typeFileURL
#endif

extern OSErr MCS_path2FSSpec(const char *fname, FSSpec *fspec);
extern OSErr MCS_path2FSSpec(MCStringRef p_filename, FSSpec *fspec);

extern OSErr MCS_fsref_to_fsspec(const FSRef *p_fsref, FSSpec *r_fsspec);

extern OSErr MCS_mac_pathtoref(MCStringRef p_path, FSRef& r_ref);
extern bool MCS_mac_fsref_to_path(FSRef& p_ref, MCStringRef& r_path);

extern bool MCS_mac_openresourcefile_with_path(MCStringRef p_path, SInt8 p_permission, bool p_create, SInt16& r_fork_ref, MCStringRef& r_error);
extern void MCS_mac_closeresourcefile(SInt16 p_fork_ref);

extern bool MCS_mac_FSSpec2path(FSSpec *fileSpec, MCStringRef &r_path);

class MCMacOSXTransferData;
