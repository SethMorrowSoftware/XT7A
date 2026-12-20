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

#ifndef __MC_LINUX_GLX__
#define __MC_LINUX_GLX__

// [[ OpenGL compositor ]] GLX context management for the desktop OpenGL
// tilecache compositor.
//
// A single GLX context is shared by all stacks / tilecaches. The context is
// bound to a small offscreen pbuffer (or made drawable-less, if supported)
// while tile textures are uploaded or destroyed, and bound to a stack's X11
// window while compositing a frame.
//
// Where GLX is unavailable (Haiku, server builds, or initialization failure)
// all entry points degrade gracefully - MCLinuxGLXIsSupported() returns false
// and the tilecache falls back to the software compositor.

// Called by MCScreenDC::open() after the screen's visual and colormap have
// been chosen. p_display is the X11 display connection, p_gdk_screen the
// GdkScreen and p_gdk_visual the GdkVisual that the engine uses for stack
// windows. A GLX framebuffer config is chosen to match that visual so that
// the shared context can render directly into any stack window.
bool MCLinuxGLXInitialize(void *p_display, void *p_gdk_screen, void *p_gdk_visual);

// Releases the shared GLX context. Called when the screen is closed.
void MCLinuxGLXFinalize(void);

// Returns true if a GLX context is available for rendering.
bool MCLinuxGLXIsSupported(void);

// Makes the shared GLX context current for offscreen operations - tile
// texture upload / deletion and offscreen snapshot rendering. Returns false
// if the context could not be made current.
bool MCLinuxGLXBindOffscreen(void);

// Makes the shared GLX context current for rendering into the given X11
// drawable (a stack window). Returns false if the context could not be bound.
bool MCLinuxGLXBindDrawable(unsigned long p_drawable);

// Presents pending rendering to the given drawable - swaps buffers if the
// context is double-buffered, flushes otherwise. Must be called while bound
// to that drawable.
void MCLinuxGLXPresent(unsigned long p_drawable);

// Unbinds the shared GLX context.
void MCLinuxGLXUnbind(void);

// Resolves a GL extension entry point via glXGetProcAddress. Returns nil if
// GLX is unavailable or the function is not found.
void *MCLinuxGLXGetProcAddress(const char *p_name);

#endif // __MC_LINUX_GLX__
