/* oxtSpeak - macOS speech backend (NSSpeechSynthesizer)
 *
 * Objective-C++; compile with clang -fobjc-arc or without ARC (this file
 * avoids autorelease assumptions by using an autorelease pool per call).
 * Links against AppKit (NSSpeechSynthesizer).
 *
 * Rate is mapped to NSSpeechSynthesizer's words-per-minute: 100% = 175 wpm.
 */

#include <cstring>

#include "oxtspeak.h"

#import <AppKit/AppKit.h>

class OsxSpeaker : public ISpeaker
{
public:
	OsxSpeaker(void);
	~OsxSpeaker(void);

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
	NSSpeechSynthesizer *m_synth;
	int m_rate_percent;
	int m_volume_percent;
};

OsxSpeaker::OsxSpeaker(void)
	: m_synth(NULL), m_rate_percent(100), m_volume_percent(100)
{
}

OsxSpeaker::~OsxSpeaker(void)
{
	Finalize();
}

bool OsxSpeaker::Initialize(void)
{
	NSAutoreleasePool *t_pool = [[NSAutoreleasePool alloc] init];
	m_synth = [[NSSpeechSynthesizer alloc] init];
	[t_pool release];
	return m_synth != NULL;
}

bool OsxSpeaker::Finalize(void)
{
	if (m_synth == NULL)
		return true;
	[m_synth stopSpeaking];
	[m_synth release];
	m_synth = NULL;
	return true;
}

bool OsxSpeaker::Start(const char *p_string, bool p_is_utf8)
{
	if (m_synth == NULL)
		return false;

	NSAutoreleasePool *t_pool = [[NSAutoreleasePool alloc] init];

	NSString *t_text;
	if (p_is_utf8)
		t_text = [NSString stringWithUTF8String:p_string];
	else
		t_text = [NSString stringWithCString:p_string encoding:NSISOLatin1StringEncoding];

	if (t_text == NULL)
		t_text = @"";

	// Apply pending settings each time - cheap and keeps us in sync.
	[m_synth setRate:(float)(m_rate_percent * 1.75f)];
	[m_synth setVolume:(float)m_volume_percent / 100.0f];

	BOOL t_ok = [m_synth startSpeakingString:t_text];
	[t_pool release];
	return t_ok == YES;
}

bool OsxSpeaker::Stop(void)
{
	if (m_synth == NULL)
		return true;
	[m_synth stopSpeaking];
	return true;
}

bool OsxSpeaker::Busy(void)
{
	return m_synth != NULL && [m_synth isSpeaking] == YES;
}

bool OsxSpeaker::ListVoices(SpeakerGender p_gender, SpeakerListVoicesCallback p_callback, void *p_context)
{
	NSAutoreleasePool *t_pool = [[NSAutoreleasePool alloc] init];

	NSArray *t_voices = [NSSpeechSynthesizer availableVoices];
	for (NSString *t_id in t_voices)
	{
		// Voice ids look like "com.apple.speech.synthesis.voice.Alex";
		// the friendly name is the last path component.
		NSString *t_name = [[t_id componentsSeparatedByString:@"."] lastObject];
		NSDictionary *t_attrs = [NSSpeechSynthesizer attributesForVoice:t_id];
		NSString *t_gender = [t_attrs objectForKey:NSVoiceGender];

		SpeakerGender t_g = kSpeakerGenderNeuter;
		if ([t_gender isEqualToString:NSVoiceGenderMale])
			t_g = kSpeakerGenderMale;
		else if ([t_gender isEqualToString:NSVoiceGenderFemale])
			t_g = kSpeakerGenderFemale;

		if (p_gender == kSpeakerGenderAll || p_gender == t_g)
			if (!p_callback(p_context, t_g, [t_name UTF8String]))
				break;
	}

	[t_pool release];
	return true;
}

bool OsxSpeaker::SetVoice(const char *p_voice)
{
	if (m_synth == NULL)
		return false;

	NSAutoreleasePool *t_pool = [[NSAutoreleasePool alloc] init];

	// Match the friendly name (last component) case-insensitively.
	BOOL t_ok = NO;
	NSArray *t_voices = [NSSpeechSynthesizer availableVoices];
	for (NSString *t_id in t_voices)
	{
		NSString *t_name = [[t_id componentsSeparatedByString:@"."] lastObject];
		if ([t_name caseInsensitiveCompare:[NSString stringWithUTF8String:p_voice]] == NSOrderedSame)
		{
			t_ok = [m_synth setVoice:t_id];
			break;
		}
	}

	[t_pool release];
	return t_ok == YES;
}

bool OsxSpeaker::SetRate(int p_rate)
{
	if (p_rate < 25)  p_rate = 25;
	if (p_rate > 400) p_rate = 400;
	m_rate_percent = p_rate;
	if (m_synth != NULL)
		[m_synth setRate:(float)(m_rate_percent * 1.75f)];
	return true;
}

bool OsxSpeaker::GetRate(int &r_rate)
{
	r_rate = m_rate_percent;
	return true;
}

bool OsxSpeaker::SetVolume(int p_volume)
{
	if (p_volume < 0)   p_volume = 0;
	if (p_volume > 100) p_volume = 100;
	m_volume_percent = p_volume;
	if (m_synth != NULL)
		[m_synth setVolume:(float)m_volume_percent / 100.0f];
	return true;
}

bool OsxSpeaker::GetVolume(int &r_volume)
{
	r_volume = m_volume_percent;
	return true;
}

////////////////////////////////////////////////////////////////////////////////

ISpeaker *InstantiateSpeaker(void)
{
	return new OsxSpeaker;
}
