/* oxtSpeak - speech synthesis external for LiveCode
 *
 * Cross-platform speech backend interface. One backend is compiled per
 * platform:
 *   lnxspeech.cpp  - Linux: Piper neural TTS (payload beside the .so)
 *   w32speech.cpp  - Windows: SAPI5
 *   osxspeech.mm   - macOS: NSSpeechSynthesizer
 *
 * Each backend file implements InstantiateSpeaker() and the ISpeaker
 * methods below.
 */

#ifndef __OXTSPEAK__
#define __OXTSPEAK__

enum SpeakerGender
{
	kSpeakerGenderAll,
	kSpeakerGenderMale,
	kSpeakerGenderFemale,
	kSpeakerGenderNeuter
};

typedef bool (*SpeakerListVoicesCallback)(void *p_context, SpeakerGender p_gender, const char *p_voice);

class ISpeaker
{
public:
	virtual ~ISpeaker(void) {};

	// Called once, lazily, before first use.
	virtual bool Initialize(void) = 0;
	virtual bool Finalize(void) = 0;

	// Queue speech. Must return immediately (non-blocking); audio plays
	// on the backend's own thread. p_is_utf8 tells the backend whether
	// p_string is UTF-8 or the engine's native encoding.
	virtual bool Start(const char *p_string, bool p_is_utf8) = 0;
	virtual bool Stop(void) = 0;
	virtual bool Busy(void) = 0;

	// Enumerate voices; p_callback invoked once per voice name.
	virtual bool ListVoices(SpeakerGender p_gender, SpeakerListVoicesCallback p_callback, void *p_context) = 0;
	virtual bool SetVoice(const char *p_voice) = 0;

	// Rate as a percentage of normal speed (100 = normal).
	virtual bool SetRate(int p_rate) = 0;
	virtual bool GetRate(int &r_rate) = 0;

	// Volume 0-100.
	virtual bool SetVolume(int p_volume) = 0;
	virtual bool GetVolume(int &r_volume) = 0;
};

// Each platform backend provides this factory.
extern ISpeaker *InstantiateSpeaker(void);

#endif
