/* oxtSpeak - Linux speech backend (Piper neural TTS)
 *
 * Uses a bundled Piper payload kept beside oxtSpeak.so:
 *
 *   oxtSpeak.so
 *   oxtspeak/
 *       piper                 piper executable
 *       lib/                  shared libs it needs (libonnxruntime etc.)
 *       espeak-ng-data/       phonemization data
 *       voices/
 *           <voice>.onnx      neural voice model
 *           <voice>.onnx.json model config (sample rate etc.)
 *
 * The payload dir is found via $OXTSPEAK_HOME, else as "<dir of .so>/oxtspeak".
 * Playback goes through ALSA (dlopen'd libasound) or falls back to piping
 * raw audio to paplay/aplay/pw-play - whichever exists.
 */

#ifndef __LNXSPEECH__
#define __LNXSPEECH__

#ifndef __OXTSPEAK__
#include "oxtspeak.h"
#endif

#include <pthread.h>
#include <unistd.h>
#include <signal.h>
#include <atomic>
#include <string>
#include <vector>

class LnxSpeaker : public ISpeaker
{
public:
	LnxSpeaker(void);
	~LnxSpeaker(void);

	bool Initialize(void);
	bool Finalize(void);

	bool Start(const char *p_string, bool p_is_utf8);
	bool Stop(void);
	bool Busy(void);

	bool ListVoices(SpeakerGender p_gender, SpeakerListVoicesCallback p_callback, void *p_context);
	bool SetVoice(const char *p_voice);

	bool SetRate(int p_rate);
	bool GetRate(int &r_rate);

	bool SetVolume(int p_volume);
	bool GetVolume(int &r_volume);

private:
	// Located payload
	std::string m_payload_dir;      // .../oxtspeak
	std::string m_piper_path;       // .../oxtspeak/piper
	std::vector<std::string> m_voices;
	std::string m_voice;

	// Settings
	int m_rate_percent;             // 100 = normal
	int m_volume_percent;           // 0-100
	unsigned int m_sample_rate;     // from voice .onnx.json

	// Playback state
	std::string m_pending_text;
	std::atomic<bool> m_busy;
	std::atomic<bool> m_cancel;
	pthread_t m_thread;
	pid_t m_piper_pid;
	bool m_thread_running;

	void *m_alsa;                   // dlopen'd libasound handle (NULL = use player app)

	bool FindPayload(void);
	void ScanVoices(void);
	bool ReadSampleRate(const std::string &p_voice);
	static void *WorkerMain(void *p_context);
	void Worker(void);
};

#endif
