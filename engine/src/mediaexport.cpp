/* Copyright (C) 2024-2026 OpenXTalk Contributors.

This file is part of LiveCode / OpenXTalk.

LiveCode is free software; you can redistribute it and/or modify it under
the terms of the GNU General Public License v3 as published by the Free
Software Foundation. */

////////////////////////////////////////////////////////////////////////////////
//
//    mediaexport.cpp
//
//    Implementation of the _internal media-export command:
//
//      _internal media export <object> to <file>
//
//    Writes an object's embedded media data to a file:
//      - image      -> PNG (via MCImageExport)
//      - audioClip  -> WAV (raw samples wrapped in a RIFF/WAVE header)
//      - videoClip  -> embedded QuickTime data (.mov), written verbatim
//      - player     -> error: players reference external files
//
//    Everything happens in-process — no helper executables, no temp files —
//    so it works identically on Linux, Windows, macOS and Haiku.
//
////////////////////////////////////////////////////////////////////////////////

#include "prefix.h"

#include "globdefs.h"
#include "objdefs.h"
#include "parsedef.h"
#include "filedefs.h"
#include "mcio.h"

#include "exec.h"
#include "scriptpt.h"
#include "mcerror.h"
#include "globals.h"
#include "variable.h"
#include "express.h"
#include "chunk.h"
#include "internal.h"

#include "dispatch.h"
#include "stack.h"
#include "image.h"
#include "aclip.h"
#include "vclip.h"
#include "player.h"

#include "mediaexport.h"

////////////////////////////////////////////////////////////////////////////////

// WAVE file helpers (little-endian, platform independent)
static void wave_put_u32(char *p_dst, uint4 p_value)
{
	p_dst[0] = (char)(p_value & 0xFF);
	p_dst[1] = (char)((p_value >> 8) & 0xFF);
	p_dst[2] = (char)((p_value >> 16) & 0xFF);
	p_dst[3] = (char)((p_value >> 24) & 0xFF);
}

static void wave_put_u16(char *p_dst, uint2 p_value)
{
	p_dst[0] = (char)(p_value & 0xFF);
	p_dst[1] = (char)((p_value >> 8) & 0xFF);
}

// Wrap raw clip samples in a RIFF/WAVE container and write to p_stream.
// AF_SLINEAR = signed linear PCM, AF_ULINEAR = unsigned linear PCM,
// AF_MULAW = mu-law.
static bool mediaexport_write_wave(IO_handle p_stream, const int1 *p_samples, uint4 p_size,
                                  uint2 p_format, uint2 p_channels, uint2 p_swidth, uint2 p_rate)
{
	uint2 t_audio_format;
	uint2 t_bits_per_sample;

	if (p_format == AF_MULAW)
	{
		t_audio_format = 7; // ITU-T G.711 mu-law
		t_bits_per_sample = 8;
	}
	else if (p_format == AF_ULINEAR)
	{
		t_audio_format = 1;
		t_bits_per_sample = p_swidth * 8;
	}
	else // AF_SLINEAR
	{
		// WAV PCM: 8-bit samples are unsigned, 16-bit are signed LE.
		// Signed 8-bit is not representable, so fail rather than emit a
		// file that plays back wrong.
		if (p_swidth == 1)
			return false;
		t_audio_format = 1;
		t_bits_per_sample = p_swidth * 8;
	}

	char t_header[44];
	memcpy(t_header + 0, "RIFF", 4);
	wave_put_u32(t_header + 4, 36 + p_size);
	memcpy(t_header + 8, "WAVE", 4);
	memcpy(t_header + 12, "fmt ", 4);
	wave_put_u32(t_header + 16, 16);
	wave_put_u16(t_header + 20, t_audio_format);
	wave_put_u16(t_header + 22, p_channels);
	wave_put_u32(t_header + 24, p_rate);
	wave_put_u32(t_header + 28, p_rate * p_channels * p_swidth); // byte rate
	wave_put_u16(t_header + 32, p_channels * p_swidth);          // block align
	wave_put_u16(t_header + 34, t_bits_per_sample);
	memcpy(t_header + 36, "data", 4);
	wave_put_u32(t_header + 40, p_size);

	if (MCS_write(t_header, 1, 44, p_stream) != IO_NORMAL)
		return false;
	if (p_size != 0 && MCS_write(p_samples, 1, p_size, p_stream) != IO_NORMAL)
		return false;
	return true;
}

////////////////////////////////////////////////////////////////////////////////

MCInternalMediaExport::MCInternalMediaExport(void)
{
	m_object = nil;
	m_dest = nil;
}

MCInternalMediaExport::~MCInternalMediaExport(void)
{
	delete m_object;
	delete m_dest;
}

Parse_stat MCInternalMediaExport::parse(MCScriptPoint& sp)
{
	initpoint(sp);

	m_object = new MCChunk(False);
	if (m_object -> parse(sp, False) != PS_NORMAL)
	{
		MCperror -> add(PE_OBJECT_NAME, sp);
		return PS_ERROR;
	}

	if (sp . skip_token(SP_FACTOR, TT_TO, PT_TO) != PS_NORMAL)
	{
		MCperror -> add(PE_STATEMENT_BADPARAM, sp);
		return PS_ERROR;
	}

	if (sp . parseexp(False, True, &m_dest) != PS_NORMAL)
	{
		MCperror -> add(PE_STATEMENT_BADPARAM, sp);
		return PS_ERROR;
	}

	return PS_NORMAL;
}

void MCInternalMediaExport::exec_ctxt(MCExecContext &ctxt)
{
	MCObject *t_object;
	uint4 t_parid;
	if (!m_object -> getobj(ctxt, t_object, t_parid, True))
	{
		ctxt . SetTheResultToStaticCString("could not resolve object");
		return;
	}

	MCAutoStringRef t_filename;
	if (!ctxt . EvalExprAsStringRef(m_dest, EE_STATEMENT_BADPARAM, &t_filename))
	{
		ctxt . SetTheResultToStaticCString("bad destination file");
		return;
	}

	bool t_success = false;
	const char *t_error = nil;

	switch (t_object -> gettype())
	{
	case CT_IMAGE:
		{
			// Always PNG: lossless and decodes every rep type (resident
			// PNG/JPEG/GIF bytes as well as RLE bitmaps).
			MCInterfaceExecExportImageToFile(ctxt, (MCImage *)t_object, EX_PNG,
			                               nil, nil, *t_filename, nil);
			t_success = !MCresult -> isclear() ? false : true;
			if (!t_success)
				return; // exec method already set the result/threw
		}
		break;

	case CT_AUDIO_CLIP:
		{
			MCAudioClip *t_clip = (MCAudioClip *)t_object;
			if (t_clip -> size == 0 || t_clip -> samples == nil)
			{
				t_error = "audio clip has no embedded data";
				break;
			}
			IO_handle t_stream = MCS_open(*t_filename, kMCOpenFileModeCreate, False, False, 0);
			if (t_stream == nil)
			{
				t_error = "could not open destination file";
				break;
			}
			t_success = mediaexport_write_wave(t_stream, t_clip -> samples, t_clip -> size,
			                                  t_clip -> format, t_clip -> nchannels,
			                                  t_clip -> swidth, t_clip -> rate);
			MCS_close(t_stream);
			if (!t_success)
				t_error = "could not write WAV data";
		}
		break;

	case CT_VIDEO_CLIP:
		{
			MCVideoClip *t_clip = (MCVideoClip *)t_object;
			if (t_clip -> size == 0 || t_clip -> frames == nil)
			{
				t_error = "video clip has no embedded data";
				break;
			}
			IO_handle t_stream = MCS_open(*t_filename, kMCOpenFileModeCreate, False, False, 0);
			if (t_stream == nil)
			{
				t_error = "could not open destination file";
				break;
			}
			t_success = MCS_write(t_clip -> frames, 1, t_clip -> size, t_stream) == IO_NORMAL;
			MCS_close(t_stream);
			if (!t_success)
				t_error = "could not write file";
		}
		break;

	case CT_PLAYER:
		t_error = "players reference an external file; there is no embedded media to export";
		break;

	default:
		t_error = "object has no exportable media";
		break;
	}

	if (t_success)
		ctxt . SetTheResultToEmpty();
	else if (t_error != nil)
		ctxt . SetTheResultToStaticCString(t_error);
	else
		ctxt . SetTheResultToStaticCString("export failed");
}
