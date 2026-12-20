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

#include "lnxprefix.h"

#include "globdefs.h"
#include "filedefs.h"
#include "objdefs.h"
#include "parsedef.h"

#include "util.h"
#include "debug.h"

#include "lnxglx.h"

// GLX is only used on the Linux / FreeBSD desktop engine. Haiku's X11
// compatibility layer (Xlibe) does not provide GLX, and server builds have
// no display connection.
#if defined(_LINUX_DESKTOP) && !defined(__HAIKU__) && !defined(_SERVER)
#define MCLINUX_USE_GLX 1
#endif

#ifdef MCLINUX_USE_GLX

// The GL / GLX entry points are resolved through the weak-link stub loader
// (the GLX module in linux.stubs), so libGL need not be present at link or
// load time.
extern "C" int initialise_weak_link_GLX(void);

// [[ OpenGL compositor ]] The desktop OpenGL tilecache compositor renders
// directly into stack windows via GLX.

// The GLX header is wrapped in 'namespace x11' so that its X11 types
// (Display, XVisualInfo, ...) unify with the ones the engine already
// declares there (lnxprefix.h wraps <gdk/gdkx.h> the same way; Xlib.h is
// include-guarded so it is not redeclared). glx.h marks its prototypes
// extern "C", so the symbols still link directly against libGL.
namespace x11
{
#include <GL/glx.h>
}

namespace x11
{

// DefaultScreen is a macro, so it can only be used within namespace x11
// where _XPrivDisplay resolves.
static inline int MCX11DefaultScreen(Display *p_dpy)
{
	return DefaultScreen(p_dpy);
}

}

////////////////////////////////////////////////////////////////////////////////

static x11::Display *s_display = nil;
static x11::GLXContext s_context = nil;
static x11::GLXFBConfig s_fbconfig = nil;
static x11::GLXPbuffer s_pbuffer = 0;
static bool s_double_buffered = false;
static bool s_supported = false;

////////////////////////////////////////////////////////////////////////////////

// Chooses an FBConfig whose X visual matches the GdkVisual the engine uses
// for stack windows. This is what allows the GLX context to be bound to any
// stack window without changing how windows are created.
static bool MCLinuxGLXChooseFBConfig(void *p_gdk_screen, void *p_gdk_visual, bool p_double_buffer, x11::GLXFBConfig &r_config)
{
	int t_attribs[] =
	{
		GLX_RENDER_TYPE, GLX_RGBA_BIT,
		GLX_DRAWABLE_TYPE, GLX_WINDOW_BIT | GLX_PBUFFER_BIT,
		GLX_RED_SIZE, 8,
		GLX_GREEN_SIZE, 8,
		GLX_BLUE_SIZE, 8,
		GLX_ALPHA_SIZE, 8,
		GLX_DEPTH_SIZE, 0,
		GLX_STENCIL_SIZE, 0,
		GLX_SAMPLE_BUFFERS, 0,
		GLX_SAMPLES, 0,
		GLX_DOUBLEBUFFER, p_double_buffer ? True : False,
		None
	};

	int t_config_count;
	x11::GLXFBConfig *t_configs;
	t_configs = x11::glXChooseFBConfig(s_display, x11::MCX11DefaultScreen(s_display), t_attribs, &t_config_count);
	if (t_configs == nil)
		return false;

	bool t_found;
	t_found = false;
	for (int i = 0; i < t_config_count && !t_found; i++)
	{
		x11::XVisualInfo *t_vinfo;
		t_vinfo = x11::glXGetVisualFromFBConfig(s_display, t_configs[i]);
		if (t_vinfo == nil)
			continue;

		// The FBConfig can only be bound to our stack windows if its visual
		// is the one the engine chose when the display was opened.
		GdkVisual *t_gdk_visual;
		t_gdk_visual = x11::gdk_x11_screen_lookup_visual((GdkScreen *)p_gdk_screen, t_vinfo -> visualid);
		if (t_gdk_visual == (GdkVisual *)p_gdk_visual)
		{
			r_config = t_configs[i];
			t_found = true;
		}

		x11::XFree(t_vinfo);
	}

	x11::XFree(t_configs);

	return t_found;
}

bool MCLinuxGLXInitialize(void *p_display, void *p_gdk_screen, void *p_gdk_visual)
{
	if (s_supported)
		return true;

	// Resolve the GL / GLX entry points through the weak-link stub loader.
	// If libGL is missing, GLX is unsupported and stacks use software
	// rendering.
	if (initialise_weak_link_GLX() == 0)
		return false;

	s_display = (x11::Display *)p_display;

	int t_major, t_minor;
	if (!x11::glXQueryVersion(s_display, &t_major, &t_minor))
		return false;

	// We need GLX 1.3 for glXChooseFBConfig / glXCreateNewContext / pbuffers.
	if (t_major < 1 || (t_major == 1 && t_minor < 3))
		return false;

	// Prefer a double-buffered config (tear-free updates) but accept a
	// single-buffered one - the tilecache repaints the full scene each frame.
	if (!MCLinuxGLXChooseFBConfig(p_gdk_screen, p_gdk_visual, true, s_fbconfig))
	{
		if (!MCLinuxGLXChooseFBConfig(p_gdk_screen, p_gdk_visual, false, s_fbconfig))
			return false;
		s_double_buffered = false;
	}
	else
		s_double_buffered = true;

	s_context = x11::glXCreateNewContext(s_display, s_fbconfig, GLX_RGBA_TYPE, nil, True);
	if (s_context == nil)
		return false;

	// Create a small pbuffer to keep the context current while tile textures
	// are uploaded or destroyed outside of frame rendering. If this fails,
	// offscreen binds will attempt a drawable-less context instead.
	int t_pbuffer_attribs[] =
	{
		GLX_PBUFFER_WIDTH, 1,
		GLX_PBUFFER_HEIGHT, 1,
		None
	};
	s_pbuffer = x11::glXCreatePbuffer(s_display, s_fbconfig, t_pbuffer_attribs);

	s_supported = true;
	return true;
}

void MCLinuxGLXFinalize(void)
{
	if (!s_supported)
		return;

	x11::glXMakeCurrent(s_display, None, nil);

	if (s_pbuffer != 0)
		x11::glXDestroyPbuffer(s_display, s_pbuffer);
	s_pbuffer = 0;

	if (s_context != nil)
		x11::glXDestroyContext(s_display, s_context);
	s_context = nil;

	s_supported = false;
}

bool MCLinuxGLXIsSupported(void)
{
	return s_supported;
}

bool MCLinuxGLXBindOffscreen(void)
{
	if (!s_supported)
		return false;

	if (s_pbuffer != 0)
		return x11::glXMakeCurrent(s_display, s_pbuffer, s_context) == True;

	// No pbuffer - try a drawable-less (surfaceless) context bind.
	return x11::glXMakeContextCurrent(s_display, None, None, s_context) == True;
}

bool MCLinuxGLXBindDrawable(unsigned long p_drawable)
{
	if (!s_supported)
		return false;

	return x11::glXMakeCurrent(s_display, (x11::GLXDrawable)p_drawable, s_context) == True;
}

void MCLinuxGLXPresent(unsigned long p_drawable)
{
	if (!s_supported)
		return;

	if (s_double_buffered)
		x11::glXSwapBuffers(s_display, (x11::GLXDrawable)p_drawable);
	else
		x11::glFlush();
}

void MCLinuxGLXUnbind(void)
{
	if (!s_supported)
		return;

	x11::glXMakeCurrent(s_display, None, nil);
}

void *MCLinuxGLXGetProcAddress(const char *p_name)
{
	if (!s_supported)
		return nil;

	return (void *)x11::glXGetProcAddressARB((const x11::GLubyte *)p_name);
}

////////////////////////////////////////////////////////////////////////////////

#else

// [[ OpenGL compositor ]] Stubs for platforms without GLX.

bool MCLinuxGLXInitialize(void *p_display, void *p_gdk_screen, void *p_gdk_visual)
{
	return false;
}

void MCLinuxGLXFinalize(void)
{
}

bool MCLinuxGLXIsSupported(void)
{
	return false;
}

bool MCLinuxGLXBindOffscreen(void)
{
	return false;
}

bool MCLinuxGLXBindDrawable(unsigned long p_drawable)
{
	return false;
}

void MCLinuxGLXPresent(unsigned long p_drawable)
{
}

void MCLinuxGLXUnbind(void)
{
}

void *MCLinuxGLXGetProcAddress(const char *p_name)
{
	return nil;
}

#endif // MCLINUX_USE_GLX
