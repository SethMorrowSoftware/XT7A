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

// libhaiku_video.so - native video decode + audio for the Haiku engine port.
//
// mplayer's -vo x11 -wid embedding cannot work on Haiku: the engine's X11 is
// xlibe, whose window IDs are process-local (there is no X server), and the
// native 'haiku' vo ignores -wid entirely. The only way to draw video inside
// a player object is therefore to decode in-process and blit into the
// player's own GdkWindow.
//
// Pull model: the engine calls haiku_video_next() once per displayed frame
// from its message-loop timer, paced by haiku_video_frame_ms() (duration /
// frame_count). The pts embedded in some clips is unreliable (observed ~2x
// off), so pacing is by frame index, not pts.
//
// Audio (optional) is a BSoundPlayer fed from the file's audio track inside
// its own player callback - that runs on a media-kit thread.
//
// Two hard requirements baked in below:
//  - EVERY entry point is wrapped in try/catch: the engine is -fno-exceptions
//    and a media-kit exception escaping an extern "C" frame is std::terminate
//    -> abort() (observed in two crash reports).
//  - ALL track access is serialized on one BLocker: the audio callback runs
//    on BSoundPlayer's thread while the engine pumps/seeks on its own thread;
//    decoder add-ons share BMediaFile state and are not thread-safe.

#include <MediaFile.h>
#include <MediaTrack.h>
#include <MediaFormats.h>
#include <SoundPlayer.h>
#include <Bitmap.h>
#include <Entry.h>
#include <Locker.h>
#include <Autolock.h>

#include <string.h>
#include <stdlib.h>

struct HaikuVideo
{
	BMediaFile *file;
	BMediaTrack *track;
	BBitmap *bitmap;
	int32 width;
	int32 height;
	int64 duration_us;
	int64 frame_count;
	double frame_ms;
	bool eof;
	// audio
	BMediaTrack *atrack;
	BSoundPlayer *player;
	media_raw_audio_format afmt;
	bool has_audio;
	bool audio_started;
	// audio clock rebasing: media position = audio_base_us +
	// (CurrentTime() - audio_t0_us). Rebased on start/resume/seek because
	// BSoundPlayer's clock is a monotonic performance counter.
	bigtime_t audio_base_us;
	bigtime_t audio_t0_us;
	bool audio_clock_valid;
	// Serializes ALL BMediaFile/track access between the engine thread
	// (decode/seek) and the BSoundPlayer callback thread.
	BLocker *lock;
};

extern "C" {

void *haiku_video_open(const char *p_path)
{
	try {
	entry_ref t_ref;
	if (get_ref_for_path(p_path, &t_ref) != B_OK)
		return NULL;

	HaikuVideo *ctx = new HaikuVideo;
	memset(ctx, 0, sizeof(*ctx));
	ctx->lock = new BLocker("lcvideo-lock");

	ctx->file = new BMediaFile(&t_ref);
	if (ctx->file->InitCheck() != B_OK)
	{
		delete ctx->lock;
		delete ctx->file;
		delete ctx;
		return NULL;
	}

	// Pick video + audio tracks.
	int t_n = ctx->file->CountTracks();
	for (int i = 0; i < t_n; i++)
	{
		BMediaTrack *t_track = ctx->file->TrackAt(i);
		media_format t_fmt;
		t_track->EncodedFormat(&t_fmt);
		if (t_fmt.type == B_MEDIA_ENCODED_VIDEO || t_fmt.type == B_MEDIA_RAW_VIDEO)
		{
			if (ctx->track == NULL)
			{
				ctx->track = t_track;
				continue;
			}
		}
		else if (t_fmt.type == B_MEDIA_ENCODED_AUDIO || t_fmt.type == B_MEDIA_RAW_AUDIO)
		{
			if (ctx->atrack == NULL)
			{
				ctx->atrack = t_track;
				continue;
			}
		}
		ctx->file->ReleaseTrack(t_track);
	}
	if (ctx->track == NULL)
	{
		if (ctx->atrack != NULL)
			ctx->file->ReleaseTrack(ctx->atrack);
		delete ctx->lock;
		delete ctx->file;
		delete ctx;
		return NULL;
	}

	media_format t_out;
	memset(&t_out, 0, sizeof(t_out));
	t_out.type = B_MEDIA_RAW_VIDEO;
	t_out.u.raw_video.display.line_width = -1;
	t_out.u.raw_video.display.line_count = -1;
	t_out.u.raw_video.display.format = B_RGB32;
	t_out.u.raw_video.interlace = 1;
	t_out.u.raw_video.orientation = B_VIDEO_TOP_LEFT_RIGHT;
	if (ctx->track->DecodedFormat(&t_out) != B_OK)
	{
		if (ctx->atrack) ctx->file->ReleaseTrack(ctx->atrack);
		ctx->file->ReleaseTrack(ctx->track);
		delete ctx->lock;
		delete ctx->file;
		delete ctx;
		return NULL;
	}

	ctx->width = t_out.u.raw_video.display.line_width;
	ctx->height = t_out.u.raw_video.display.line_count;
	ctx->duration_us = ctx->track->Duration();
	ctx->frame_count = ctx->track->CountFrames();
	ctx->frame_ms = ctx->frame_count > 0
		? (double)ctx->duration_us / ctx->frame_count / 1000.0
		: 33.0;
	if (ctx->width <= 0 || ctx->height <= 0)
	{
		if (ctx->atrack) ctx->file->ReleaseTrack(ctx->atrack);
		ctx->file->ReleaseTrack(ctx->track);
		delete ctx->lock;
		delete ctx->file;
		delete ctx;
		return NULL;
	}

	ctx->bitmap = new BBitmap(BRect(0, 0, ctx->width - 1, ctx->height - 1), B_RGB32);
	if (ctx->bitmap->InitCheck() != B_OK)
	{
		if (ctx->atrack) ctx->file->ReleaseTrack(ctx->atrack);
		ctx->file->ReleaseTrack(ctx->track);
		delete ctx->lock;
		delete ctx->file;
		delete ctx;
		return NULL;
	}

	// Audio track: negotiate 16-bit PCM.
	if (ctx->atrack != NULL)
	{
		media_format a_out;
		memset(&a_out, 0, sizeof(a_out));
		a_out.type = B_MEDIA_RAW_AUDIO;
		a_out.u.raw_audio = media_raw_audio_format::wildcard;
		a_out.u.raw_audio.format = media_raw_audio_format::B_AUDIO_SHORT;
		a_out.u.raw_audio.channel_count = 2;
		a_out.u.raw_audio.buffer_size = 8192;
		if (ctx->atrack->DecodedFormat(&a_out) == B_OK)
		{
			ctx->afmt = a_out.u.raw_audio;
			ctx->has_audio = true;
		}
		else
		{
			ctx->file->ReleaseTrack(ctx->atrack);
			ctx->atrack = NULL;
		}
	}
	return ctx;
	} catch (...) {
		return NULL;
	}
}

int haiku_video_info(void *p_ctx, int32_t *r_width, int32_t *r_height, int64_t *r_duration_ms)
{
	try {
	HaikuVideo *ctx = (HaikuVideo *)p_ctx;
	if (ctx == NULL) return 0;
	if (r_width) *r_width = ctx->width;
	if (r_height) *r_height = ctx->height;
	if (r_duration_ms) *r_duration_ms = ctx->duration_us / 1000;
	return 1;
	} catch (...) {
		return 0;
	}
}

// Nominal ms per video frame - the engine re-arms its pump timer at this
// interval. Pacing by frame index (not embedded pts) because several clips
// carry ~2x-off timestamps.
double haiku_video_frame_ms(void *p_ctx)
{
	HaikuVideo *ctx = (HaikuVideo *)p_ctx;
	if (ctx == NULL) return 33.0;
	return ctx->frame_ms;
}

// Copy the next video frame into p_dst (width*height*4 ARGB). Returns 1 on
// success, -1 at end of stream / error.
int haiku_video_next(void *p_ctx, void *p_dst, int64_t *r_pts_ms)
{
	try {
	HaikuVideo *ctx = (HaikuVideo *)p_ctx;
	if (ctx == NULL || ctx->eof) return -1;

	int64_t t_frames = 1;
	media_header t_header;
	status_t t_status;
	{
		BAutolock t_l(ctx->lock);
		t_status = ctx->track->ReadFrames(ctx->bitmap->Bits(), &t_frames, &t_header);
	}
	if (t_status != B_OK || t_frames < 1)
	{
		ctx->eof = true;
		return -1;
	}

	int32 t_src_stride = ctx->bitmap->BytesPerRow();
	const uint8_t *t_src = (const uint8_t *)ctx->bitmap->Bits();
	uint32_t *t_dst = (uint32_t *)p_dst;
	for (int32 y = 0; y < ctx->height; y++)
	{
		const uint32_t *t_row = (const uint32_t *)(t_src + y * t_src_stride);
		uint32_t *t_orow = t_dst + y * ctx->width;
		for (int32 x = 0; x < ctx->width; x++)
			t_orow[x] = t_row[x] | 0xFF000000;
	}
	if (r_pts_ms) *r_pts_ms = t_header.start_time / 1000;
	return 1;
	} catch (...) {
		return -1;
	}
}

int haiku_video_seek(void *p_ctx, int64_t p_ms)
{
	try {
	HaikuVideo *ctx = (HaikuVideo *)p_ctx;
	if (ctx == NULL) return 0;
	bigtime_t t_time = p_ms * 1000;
	status_t t_status;
	{
		BAutolock t_l(ctx->lock);
		t_status = ctx->track->SeekToTime(&t_time, B_MEDIA_SEEK_CLOSEST_BACKWARD);
		if (t_status == B_OK && ctx->atrack != NULL)
		{
			bigtime_t t_atime = p_ms * 1000;
			if (ctx->atrack->SeekToTime(&t_atime, B_MEDIA_SEEK_CLOSEST_BACKWARD) == B_OK)
			{
				// Rebase the audio clock: CurrentTime() is monotonic across
				// seeks, so anchor media position here.
				ctx->audio_base_us = t_time;
				ctx->audio_t0_us = (ctx->player != NULL && ctx->audio_started)
					? ctx->player->CurrentTime() : 0;
			}
			else
				// Audio couldn't seek - it no longer tracks the video, so
				// stop using it as the sync clock or the video would chase
				// a wrong target (the "fast-forward" symptom).
				ctx->audio_clock_valid = false;
		}
	}
	if (t_status != B_OK)
		return 0;
	ctx->eof = false;
	return 1;
	} catch (...) {
		return 0;
	}
}

// ---- audio ----------------------------------------------------------------

static void hv_audio_cb(void *cookie, void *buffer, size_t size,
	const media_raw_audio_format &fmt)
{
	try {
	HaikuVideo *ctx = (HaikuVideo *)cookie;
	int bytes_per_frame = (fmt.format & 0xf) * fmt.channel_count;
	int64_t t_frames = (int64_t)(size / bytes_per_frame);
	media_header t_header;
	status_t t_status;
	{
		BAutolock t_l(ctx->lock);
		t_status = ctx->atrack->ReadFrames(buffer, &t_frames, &t_header);
	}
	if (t_status != B_OK || t_frames <= 0)
		memset(buffer, 0, size); // EOF - silence
	} catch (...) {
		memset(buffer, 0, size);
	}
}

int haiku_video_has_audio(void *p_ctx)
{
	HaikuVideo *ctx = (HaikuVideo *)p_ctx;
	return (ctx != NULL && ctx->has_audio) ? 1 : 0;
}

int haiku_audio_start(void *p_ctx)
{
	try {
	HaikuVideo *ctx = (HaikuVideo *)p_ctx;
	if (ctx == NULL || !ctx->has_audio) return 0;
	if (ctx->player == NULL)
		ctx->player = new BSoundPlayer(&ctx->afmt, "lcvideo", hv_audio_cb, NULL, ctx);
	if (ctx->player->InitCheck() != B_OK)
		return 0;
	if (!ctx->audio_started)
	{
		if (ctx->player->Start() != B_OK)
			return 0;
		ctx->audio_started = true;
		// audio_base_us already holds the media position (0 or last seek)
		ctx->audio_t0_us = ctx->player->CurrentTime();
		ctx->audio_clock_valid = true;
	}
	else
		// Already started = resume after pause: rebase t0 only (pause()
		// already folded elapsed time into audio_base_us).
		ctx->audio_t0_us = ctx->player->CurrentTime();
	ctx->player->SetHasData(true);
	return 1;
	} catch (...) {
		return 0;
	}
}

void haiku_audio_pause(void *p_ctx, int p_paused)
{
	try {
	HaikuVideo *ctx = (HaikuVideo *)p_ctx;
	if (ctx == NULL || ctx->player == NULL || !ctx->audio_started)
		return;
	if (p_paused)
		// Freeze the media position estimate; CurrentTime may keep running.
		ctx->audio_base_us += ctx->player->CurrentTime() - ctx->audio_t0_us;
	else
		ctx->audio_t0_us = ctx->player->CurrentTime();
	ctx->player->SetHasData(!p_paused);
	} catch (...) {
	}
}

// Media time of the audio actually reaching the DAC, in ms. -1 when audio
// isn't playing. Use as the master clock for A/V sync while unpaused.
int64_t haiku_audio_time_ms(void *p_ctx)
{
	try {
	HaikuVideo *ctx = (HaikuVideo *)p_ctx;
	if (ctx == NULL || ctx->player == NULL || !ctx->audio_started
		|| !ctx->audio_clock_valid)
		return -1;
	return (ctx->audio_base_us
		+ ctx->player->CurrentTime() - ctx->audio_t0_us) / 1000;
	} catch (...) {
		return -1;
	}
}

void haiku_video_close(void *p_ctx)
{
	try {
	HaikuVideo *ctx = (HaikuVideo *)p_ctx;
	if (ctx == NULL) return;
	// Stop() before touching tracks: it joins the player thread, after
	// which no callback can be inside a locked ReadFrames.
	if (ctx->player != NULL)
	{
		ctx->player->Stop();
		delete ctx->player;
	}
	{
		BAutolock t_l(ctx->lock);
		if (ctx->track) ctx->file->ReleaseTrack(ctx->track);
		if (ctx->atrack) ctx->file->ReleaseTrack(ctx->atrack);
	}
	delete ctx->bitmap;
	delete ctx->file;
	delete ctx->lock;
	delete ctx;
	} catch (...) {
	}
}

}
