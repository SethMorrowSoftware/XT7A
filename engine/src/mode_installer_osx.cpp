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

#include "globdefs.h"
#include "filedefs.h"
#include "objdefs.h"
#include "parsedef.h"
#include "osspec.h"

#include <sys/stat.h>

////////////////////////////////////////////////////////////////////////////////

typedef bool (*MCSystemListProcessesCallback)(void *context, uint32_t id, MCStringRef path, MCStringRef description);
typedef bool (*MCSystemListProcessModulesCallback)(void *context, MCStringRef path);

////////////////////////////////////////////////////////////////////////////////

bool MCSystemListProcesses(MCSystemListProcessesCallback p_callback, void* p_context)
{
	return false;
}

////////////////////////////////////////////////////////////////////////////////

bool MCSystemListProcessModules(uint32_t p_process_id, MCSystemListProcessModulesCallback p_callback, void *p_context)
{
	return false;
}

////////////////////////////////////////////////////////////////////////////////

// There is no registry on OSX, so this is irrelevant.
bool MCSystemCanDeleteKey(MCStringRef p_key)
{
	return false;
}

// This call simply checks to see if this user has 'write' privilege on the
// folder containing the file as this is what determines whether a file can
// be deleted.
bool MCSystemCanDeleteFile(MCStringRef p_file)
{
	MCAutoStringRef t_resolved_file_str;
	MCS_resolvepath(p_file, &t_resolved_file_str);
    
    MCAutoStringRefAsUTF8String t_resolved_file;
    /* UNCHECKED */ t_resolved_file.Lock(*t_resolved_file_str);
	
	// Now get the folder.
	if (strrchr(*t_resolved_file, '/') == nil)
		return false;
	
	strrchr(*t_resolved_file, '/')[0] = '\0';
	
	struct stat t_stat;
	if (stat(*t_resolved_file, &t_stat) != 0)
		return false;
	
	// Check for user 'write' bit.
	if (t_stat . st_uid == getuid() && (t_stat . st_mode & S_IWUSR) != 0)
		return true;
	
	// Check for same group and group 'write' bit
	if (t_stat . st_gid == getgid() && (t_stat . st_mode & S_IWGRP) != 0)
		return true;
	
	// Check for other
	if ((t_stat . st_mode & S_IWOTH) != 0)
		return true;
	
	return false;
}

////////////////////////////////////////////////////////////////////////////////

// MM-2011-03-16: Make the installer doc icon bounce.
// was OXTB7, now XT7-A: the Notification Manager (NMInstall) is gone from current macOS
// SDKs. NSApplication's requestUserAttention: bounces the dock icon the same
// way; it is called through the Objective-C runtime as this file is C++.

#include <objc/runtime.h>
#include <objc/message.h>

static long s_bounce_request = 0;

static id installer_nsapp(void)
{
	Class t_class = (Class)objc_getClass("NSApplication");
	if (t_class == nil)
		return nil;
	return ((id (*)(Class, SEL))objc_msgSend)(t_class, sel_registerName("sharedApplication"));
}

void MCSystemCancelRequestUserAttention(void)
{
	if (s_bounce_request != 0)
	{
		id t_app = installer_nsapp();
		if (t_app != nil)
			((void (*)(id, SEL, long))objc_msgSend)(t_app, sel_registerName("cancelUserAttentionRequest:"), s_bounce_request);
		s_bounce_request = 0;
	}
}

void MCSystemRequestUserAttention(void)
{
	if (s_bounce_request != 0)
		MCSystemCancelRequestUserAttention();

	id t_app = installer_nsapp();
	if (t_app != nil)
		// 0 is NSCriticalRequest: bounce until the app is brought forward, as the
		// Notification Manager did
		s_bounce_request = ((long (*)(id, SEL, unsigned long))objc_msgSend)(t_app, sel_registerName("requestUserAttention:"), 0UL);
}

// MM-2011-04-04: Added prototype.
void MCSystemBalloonNotification(MCStringRef p_title, MCStringRef p_message)
{
}

////////////////////////////////////////////////////////////////////////////////
