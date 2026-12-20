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


#ifndef MPLAYER_H
#define MPLAYER_H

class MPlayer
{
	public:
		MPlayer(void) ;
		~MPlayer(void) ;
	
		// Initilize the mplayer process and load in the specified media file.
		// This also creates a new child window of the given stack
        bool init (const char *p_filename, MCStack *p_stack, MCRectangle p_rect );
		bool shutdown ( void ) ;
	
		// Basic commands for manipulating the media
		void play ( bool p_play );
		void play ( void ) ;
		void pause ( void ); 
		void seek ( int4 p_amount ) ;
		void seek (void);
		void setcurtime ( uint4 p_time );
		void osd ( uint4 p_level );
		void osd ( void );
		void quit (void) ;
		void setspeed(double p_speed);
		void setlooping(bool p_loop);
		void setloudness(uint4 p_volume );

		// Access methods for getting data back about the media state etc.
	 	bool isplaying(void) { return m_playing; };
		bool isrunning(void) { return (m_window != DNULL); }; 
		bool ispaused (void) { return !m_playing; };
		Window getwindow (void) { return m_window ; } ;
		MCRectangle getrect (void) { return m_player_rect; };
		pid_t getpid(void) { return m_cpid; } ;
		uint4 getduration(void);
		uint4 gettimescale(void);
		uint4 getcurrenttime(void);
		uint4 getloudness(void);
		real8 getfps(void);
		bool getnaturalsize(uint2 &r_width, uint2 &r_height);

		// FPS overlay window (engine-drawn diagnostic readout, top-left of
		// the video window).
		void set_showfps(bool p_show);
		void overlay_fps(uint2 p_fps);

		// Commands used to manipulate the media players window.
		void resize( MCRectangle p_rect);
		
	private:
		bool m_playing ;
		char * m_filename ;
		uint4 m_osd_level ;
		MCStack *m_stack ;
		GdkWindow *m_window;
		GdkWindow *m_overlay;
		bool m_show_fps ;
		MCRectangle m_player_rect ;
		int m_pfd_write[2];
		int m_pfd_read[2];
	    pid_t m_cpid;
	
		uint4 m_duration ;
		uint4 m_timescale ;
		uint4 m_loudness ;
		real8 m_fps_nominal ;
		uint4 m_pausepos ;
	bool m_answered ;
	int4 m_natural_width ;
	int4 m_natural_height ;

	
		bool launch_player(const char *p_cmd, char *p_env_libpath) ;
		void create_fps_overlay(void) ;
		int observed_state(double *r_pos) ;
		void write_command ( char * p_cmd) ;
		char * read_command( char * p_ans ) ;
		char * get_property ( char * p_prop ) ;
		void set_property ( char * p_prop, char * p_value ) ;


} ;



#endif
