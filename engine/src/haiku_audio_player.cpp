/* Copyright (C) 2024 LiveCode Ltd.

This file is part of LiveCode.

LiveCode is free software; you can redistribute it and/or modify it under
the terms of the GNU General Public License v3 as published by the Free
Software Foundation.

LiveCode is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or
FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
more details.

You should have received a copy of the GNU General Public License
along with LiveCode.  If not see <http://www.gnu.org/licenses/>.

  This file provides a PCM playback helper for Haiku, built as
  libhaiku_audio.so and loaded via dlopen/dlsym from lnxaudio.cpp
  (the same pattern as libhaiku_menus.so and libhaiku_file_dialog.so).

  It uses the media kit's BSoundPlayer, which is the same API MediaPlayer
  and other working audio applications use.  BGameSound/BSimpleGameSound
  cannot be used: on Haiku they rely on the media kit's GameProducer
  path which currently fails to connect (IsPlaying never completes).
  BSoundPlayer's constructor throws sound_error on failure, which is why
  this file is built with exceptions enabled rather than the engine's
  -fno-exceptions.
*/

#if defined(__HAIKU__)

#include <stdint.h>
#include <string.h>
#include <kernel/OS.h>
#include <kernel/image.h>
#include <media/SoundPlayer.h>
#include <media/MediaDefs.h>

struct MCHaikuAudioCtx
{
	const char *data;
	size_t size;
	size_t pos;
	volatile bool done;
};

/* Feeds the pending sample to BSoundPlayer one buffer at a time,
   zero-padding the final partial buffer so playback doesn't emit
   stale data after the sample ends. */
static void haiku_audio_play_buffer(void *cookie, void *buffer, size_t size,
	const media_raw_audio_format &format)
{
	MCHaikuAudioCtx *ctx = (MCHaikuAudioCtx *)cookie;
	size_t t_remaining = ctx->size - ctx->pos;
	size_t t_count = t_remaining < size ? t_remaining : size;
	memcpy(buffer, ctx->data + ctx->pos, t_count);
	if (t_count < size)
		memset((char *)buffer + t_count, 0, size - t_count);
	ctx->pos += t_count;
	if (ctx->pos >= ctx->size)
		ctx->done = true;
}

/* Plays a PCM sample synchronously (blocks until the whole buffer has
   been consumed), matching the pa_simple_drain semantics of the Linux
   PulseAudio path in lnxaudio.cpp.

   data     - raw PCM, unsigned 8-bit (width=1) or signed 16-bit LE (width=2)
   size     - length of data in bytes
   rate     - sample rate in Hz
   channels - channel count
   width    - bytes per sample (1 or 2)

   Returns the number of bytes played, or 0 on failure. */
extern "C" uint32_t haiku_audio_play(const void *data, uint32_t size,
	float rate, uint32_t channels, uint32_t width)
{
	media_raw_audio_format t_fmt;
	t_fmt.frame_rate = rate;
	t_fmt.channel_count = channels > 0 ? channels : 1;
	t_fmt.format = (width == 1) ? media_raw_audio_format::B_AUDIO_UCHAR
	                            : media_raw_audio_format::B_AUDIO_SHORT;
	t_fmt.byte_order = B_MEDIA_LITTLE_ENDIAN;
	t_fmt.buffer_size = 0;

	MCHaikuAudioCtx t_ctx = { (const char *)data, size, 0, false };

	try
	{
		BSoundPlayer t_player(&t_fmt, "XT7-A", haiku_audio_play_buffer,
			NULL, &t_ctx);
		if (t_player.InitCheck() != B_OK || t_player.Start() != B_OK)
			return 0;

		/* The buffer function runs on the media kit thread; wait until
		   all the sample has been consumed. */
		while (!t_ctx.done)
			snooze(5000);

		t_player.Stop(true, true);
	}
	catch (sound_error &)
	{
		return 0;
	}

	return size;
}

#endif // __HAIKU__
