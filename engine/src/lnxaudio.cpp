/* Copyright (C) 2003-2015 LiveCode Ltd.

This file is part of LiveCode.

LiveCode is free software; you can redistribute it and/or modify it under
the terms of the GNU General Public License v3 as published by the Free
Software Foundation.

LiveCode is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS
FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more
details.

You should have received a copy of the GNU General Public License
along with LiveCode.  If not see <http://www.gnu.org/licenses/>.  */

/*
	X11Audio : Provides an abstraction between the aclip object and a Linux based audio system.
	Uses the PulseAudio 'simple' API (libpulse-simple), weak-linked at runtime via
	the generated linux.stubs.cpp stubs. On Haiku the native media kit
	(BSoundPlayer) is used instead, as there is no PulseAudio. Sample data is
	always normalized to unsigned 8-bit or signed 16-bit little-endian by
	MCAudioClip before playback.
*/

#include "prefix.h"

#include "globdefs.h"
#include "filedefs.h"
#include "objdefs.h"
#include "parsedef.h"

#include "object.h"
#include "stack.h"
#include "card.h"
#include "mcerror.h"
//#include "execpt.h"
#include "param.h"
#include "handler.h"
#include "util.h"
#include "globals.h"
#include "ports.cpp"

#include "lnxaudio.h"

#include <unistd.h>
#include <stdint.h>

extern "C" int initialise_weak_link_pulsesimple(void) ;

/* These resolve to the generated weak-link stubs for libpulse-simple */
extern "C"
{
	void *pa_simple_new(void *, void *, int, void *, void *, void *, void *, void *, void *) ;
	int pa_simple_write(void *, void *, long long int, void *) ;
	int pa_simple_drain(void *, void *) ;
	void pa_simple_free(void *) ;
}

/* Minimal subset of <pulse/sample.h> needed to construct a pa_sample_spec */
enum
{
	PA_SAMPLE_U8 = 0,
	PA_SAMPLE_S16LE = 3,
	PA_STREAM_PLAYBACK = 1
};

typedef struct
{
	int32_t format ;
	uint32_t rate ;
	uint8_t channels ;
} pa_sample_spec_compat ;

#if defined(__HAIKU__)
#include <stdio.h>
#include <stdlib.h>
#include <dlfcn.h>

/* Playback lives in libhaiku_audio.so (haiku_audio_player.cpp), loaded via
	dlopen/dlsym - the same pattern as libhaiku_menus.so.  It wraps the media
	kit's BSoundPlayer, whose constructor throws sound_error; the helper lib
	is built with exceptions enabled because the engine is not. */

typedef uint32_t (*haiku_audio_play_t)(const void *, uint32_t, float, uint32_t, uint32_t) ;

static haiku_audio_play_t s_haiku_audio_play = NULL ;
static bool s_haiku_audio_loaded = false ;

static bool MCHaikuAudioEnsureLoaded(void)
{
	if ( s_haiku_audio_loaded )
		return s_haiku_audio_play != NULL ;
	s_haiku_audio_loaded = true ;

	const char *t_libdir = getenv("ADD_LIBRARY_PATH") ;
	char t_libpath[1024] ;
	if ( t_libdir != NULL )
		snprintf(t_libpath, sizeof(t_libpath), "%s/libhaiku_audio.so", t_libdir) ;
	else
		snprintf(t_libpath, sizeof(t_libpath), "libhaiku_audio.so") ;

	void *t_lib = dlopen(t_libpath, RTLD_NOW) ;
	if ( t_lib == NULL )
		t_lib = dlopen("libhaiku_audio.so", RTLD_NOW) ;
	if ( t_lib == NULL )
		return false ;

	s_haiku_audio_play = (haiku_audio_play_t)dlsym(t_lib, "haiku_audio_play") ;
	return s_haiku_audio_play != NULL ;
}
#endif

X11Audio::X11Audio ( void)
{
	m_ready = false ;
	m_error = false ;
	m_channels = 1 ;
	m_width = 1 ;
}


X11Audio::~X11Audio(void)
{
}


bool X11Audio::init(char * p_hostname, uint2 p_channels, uint2 p_width)
{
	if ( !isinit() )
	{
#if defined(__HAIKU__)
		/* Native media-kit path via libhaiku_audio.so; no PulseAudio on Haiku.
			MCusePulseAudio is also the play() gate in aclip.cpp, so it must
			reflect "native audio available" rather than PulseAudio itself */
		m_ready = MCHaikuAudioEnsureLoaded() ;
		MCusePulseAudio = m_ready ;
#else
		MCusePulseAudio = ( initialise_weak_link_pulsesimple() != 0 ) ;
		m_ready = MCusePulseAudio == True ;
#endif

		m_channels = p_channels ;
		m_width = p_width ;

		return m_ready ;
	}
	return true ;
}

int X11Audio::play(int1 * p_sample, uint4 p_samplesize, uint p_rate)
{
	if ( !isinit() )
		return 0 ;

#if defined(__HAIKU__)
	if ( s_haiku_audio_play == NULL )
		return 0 ;

	return (int)s_haiku_audio_play(p_sample, p_samplesize, (float)p_rate,
		(uint32_t)m_channels, (uint32_t)m_width) ;
#else
	pa_sample_spec_compat t_spec ;
	t_spec . format = ( m_width == 1 ) ? PA_SAMPLE_U8 : PA_SAMPLE_S16LE ;
	t_spec . rate = p_rate ;
	t_spec . channels = (uint8_t)( m_channels > 0 ? m_channels : 1 ) ;

	int t_error = 0 ;
	void *t_stream = pa_simple_new(NULL, (void *)"XT7-A", PA_STREAM_PLAYBACK, NULL,
	                               (void *)"audioClip", (void *)&t_spec, NULL, NULL, &t_error);
	if ( t_stream == NULL )
	{
		m_error = true ;
		return 0 ;
	}

	/* pa_simple_write blocks until the whole buffer has been written */
	t_error = 0 ;
	int t_result = pa_simple_write(t_stream, p_sample, (long long int)p_samplesize, &t_error);
	if ( t_result < 0 )
	{
		m_error = true ;
		pa_simple_free(t_stream);
		return 0 ;
	}

	/* Wait for the buffered audio to finish playing before closing */
	pa_simple_drain(t_stream, &t_error);
	pa_simple_free(t_stream);

	return p_samplesize ;
#endif
}


void X11Audio::close(void)
{
}
