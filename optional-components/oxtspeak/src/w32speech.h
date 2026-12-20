/* oxtSpeak - Windows speech backend (SAPI5)
 *
 * Adapted from revspeech's w32sapi5speech. Needs atlsubset.h, which lives in
 * libcore/include - add that to the include path when compiling.
 */

#ifndef __W32SPEECH__
#define __W32SPEECH__

#ifndef __OXTSPEAK__
#include "oxtspeak.h"
#endif

#include <sapi.h>
#include <sperror.h>
#include <mlang.h>
#include <stdio.h>

#include "atlsubset.h"

class W32Speaker: public ISpeaker
{
public:
	bool isspeaking;

	W32Speaker(void);
	~W32Speaker(void);

	bool Initialize(void);
	bool Finalize(void);
	bool IsInited() {return bInited;}

	bool Start(const char* p_string, bool p_is_utf8);
	bool SpeakToFile(const char* p_string, const char* p_file);
	bool Stop(void);
	bool Busy(void);

	bool SetVolume(int p_volume);
	bool GetVolume(int& p_volume);

	bool ListVoices(SpeakerGender p_gender, SpeakerListVoicesCallback p_callback, void *p_context);
	bool SetVoice(const char* p_voice);

	bool SetRate(int p_rate);
	bool GetRate(int& p_rate);

	bool SetPitch(int p_pitch);
	bool GetPitch(int& p_pitch);

private:
	bool bInited;
	// Last Error Message
	char m_strLastError[256];

	// Internal Error Message
	void Error( WCHAR* pText ){wcscpy((WCHAR *)m_strLastError, pText); };
	void Error( WCHAR* pText, HRESULT hr){ sprintf(m_strLastError,"%s Error Code:0x%x", pText, hr); };

	// Pointer to our tts voice
	CComPtr<ISpVoice> m_cpVoice;

	bool m_bUseDefaultPitch;
	short m_Npitch;
};

////////////////////////////////////////////////////////////////////////////////

class CSpDynamicString
{
public:
	CSpDynamicString()
	{
		m_ptr = NULL;
	}

	~CSpDynamicString()
	{
		if (m_ptr != NULL)
			CoTaskMemFree(m_ptr);
	}

	WCHAR** operator &(void)
	{
		return &m_ptr;
	}

	operator WCHAR* (void)
	{
		return m_ptr;
	}

protected:
	WCHAR *m_ptr;
};

#endif
