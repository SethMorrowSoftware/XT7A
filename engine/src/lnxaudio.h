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
	Uses the PulseAudio 'simple' API (libpulse-simple), weak-linked at runtime so
	the engine and standalones have no hard dependency on it. Works on systems
	running PulseAudio, PipeWire (pipewire-pulse), or compatible sound servers.
*/

#ifndef X11AUDIO_H
#define X11AUDIO_H

#include <sys/types.h>


class X11Audio
{
public:
	X11Audio(void);
	~X11Audio(void);
	bool init(char * p_hostname, uint2 p_channels, uint2 p_width );
	int play(int1 * p_sample, uint4 p_samplesize, uint p_rate);
	void close(void) ;
	int getloudness(void) { return 0; } ;
	void setloudness(int t_loudness) {} ;
	bool geterror(void) { return m_error ; } ;
	int getfd (void) { return isinit() ? 1 : -1; } ;


private:
	bool m_ready ;
	uint2 m_channels ;
	uint2 m_width ;
	bool m_error ;
	bool isinit(void) { return m_ready ; } ;
} ;




#endif
