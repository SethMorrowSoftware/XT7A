/* oxtSpeak - speech synthesis external for LiveCode
 *
 * LiveCode V0 external glue. The actual synthesis lives in a per-platform
 * backend implementing ISpeaker (see oxtspeak.h):
 *   lnxspeech.cpp  (Linux), w32speech.cpp (Windows), osxspeech.mm (macOS)
 *
 * LiveCode syntax:
 *   oxtSpeak "text to say"          (non-blocking)
 *   oxtStopSpeaking
 *   oxtIsSpeaking()                 -> "TRUE"/"FALSE"
 *   oxtSpeechVoices()               -> newline-delimited voice names
 *   oxtSetSpeechVoice "<name>"
 *   oxtSetSpeechRate <percent>      (100 = normal)
 *   oxtGetSpeechRate()
 *   oxtSetSpeechVolume <0-100>
 *   oxtGetSpeechVolume()
 *   oxtSpeechVersion()
 */

#include <cstdlib>
#include <cstring>
#include <cstdio>

#include <revolution/external.h>

#include "oxtspeak.h"

///////////////////////////////////////////////////////////////////////////////

static bool cstring_to_integer(const char *p_string, int& r_value)
{
	char *t_end_ptr;
	r_value = strtol(p_string, &t_end_ptr, 10);
	if (t_end_ptr != p_string + strlen(p_string))
		return false;
	return true;
}

static char *retstr(const char *p_string)
{
	return strdup(p_string != NULL ? p_string : "");
}

///////////////////////////////////////////////////////////////////////////////

static ISpeaker *s_speaker = NULL;
static bool s_speaker_failed = false;

static bool SpeakerLoad(void)
{
	if (s_speaker != NULL)
		return true;
	if (s_speaker_failed)
		return false;

	s_speaker = InstantiateSpeaker();
	if (s_speaker == NULL || !s_speaker -> Initialize())
	{
		delete s_speaker;
		s_speaker = NULL;
		s_speaker_failed = true;
		return false;
	}
	return true;
}

static bool SpeakerUnload(void)
{
	if (s_speaker == NULL)
		return true;
	if (!s_speaker -> Finalize())
		return false;
	delete s_speaker;
	s_speaker = NULL;
	s_speaker_failed = false;
	return true;
}

///////////////////////////////////////////////////////////////////////////////

void oxtSpeak(char *args[], int nargs, char **retstring,
              Bool *pass, Bool *error)
{
	*pass = False;
	*error = False;

	if (nargs != 1)
	{
		*error = True;
		*retstring = retstr("speakerr,expected a single text argument");
		return;
	}

	if (!SpeakerLoad())
	{
		*retstring = retstr("speakerr,unable to load speech provider");
		return;
	}

	if (!s_speaker -> Start(args[0], false))
		*retstring = retstr("speakerr,speech failed");
	else
		*retstring = retstr("");
}

void oxtSpeakUTF8(char *args[], int nargs, char **retstring,
                  Bool *pass, Bool *error)
{
	*pass = False;
	*error = False;

	if (nargs != 1)
	{
		*error = True;
		*retstring = retstr("speakerr,expected a single text argument");
		return;
	}

	if (!SpeakerLoad())
	{
		*retstring = retstr("speakerr,unable to load speech provider");
		return;
	}

	if (!s_speaker -> Start(args[0], true))
		*retstring = retstr("speakerr,speech failed");
	else
		*retstring = retstr("");
}

void oxtStopSpeaking(char *args[], int nargs, char **retstring,
                     Bool *pass, Bool *error)
{
	*pass = False;
	*error = False;

	if (s_speaker != NULL)
		s_speaker -> Stop();

	*retstring = retstr("");
}

void oxtIsSpeaking(char *args[], int nargs, char **retstring,
                   Bool *pass, Bool *error)
{
	*pass = False;
	*error = False;

	bool t_busy = (s_speaker != NULL && s_speaker -> Busy());
	*retstring = retstr(t_busy ? "TRUE" : "FALSE");
}

static bool oxtVoicesCallback(void *p_context, SpeakerGender p_gender, const char *p_voice)
{
	char **t_result_var = (char **)p_context;

	*t_result_var = (char *)realloc(*t_result_var, strlen(*t_result_var) + strlen(p_voice) + 2);
	if (**t_result_var != '\0')
		strcat(*t_result_var, "\n");
	strcat(*t_result_var, p_voice);

	return true;
}

void oxtSpeechVoices(char *args[], int nargs, char **retstring,
                     Bool *pass, Bool *error)
{
	*pass = False;
	*error = False;

	if (!SpeakerLoad())
	{
		*retstring = retstr("speakerr,unable to load speech provider");
		return;
	}

	char *result = (char *)malloc(1);
	result[0] = '\0';
	s_speaker -> ListVoices(kSpeakerGenderAll, oxtVoicesCallback, &result);

	*retstring = result;
}

void oxtSetSpeechVoice(char *args[], int nargs, char **retstring,
                       Bool *pass, Bool *error)
{
	*pass = False;
	*error = False;

	if (nargs != 1)
	{
		*error = True;
		*retstring = retstr("speakerr,expected a voice name");
		return;
	}

	if (!SpeakerLoad())
	{
		*retstring = retstr("speakerr,unable to load speech provider");
		return;
	}

	*retstring = retstr(s_speaker -> SetVoice(args[0]) ? "" : "speakerr,unknown voice");
}

void oxtSetSpeechRate(char *args[], int nargs, char **retstring,
                      Bool *pass, Bool *error)
{
	*pass = False;
	*error = False;

	if (nargs != 1)
	{
		*error = True;
		*retstring = retstr("speakerr,expected a rate");
		return;
	}

	int t_rate;
	if (!cstring_to_integer(args[0], t_rate))
	{
		*retstring = retstr("speakerr,rate must be an integer");
		return;
	}

	if (!SpeakerLoad())
	{
		*retstring = retstr("speakerr,unable to load speech provider");
		return;
	}

	*retstring = retstr(s_speaker -> SetRate(t_rate) ? "" : "speakerr,couldn't set rate");
}

void oxtGetSpeechRate(char *args[], int nargs, char **retstring,
                      Bool *pass, Bool *error)
{
	*pass = False;
	*error = False;

	int t_rate = 100;
	if (SpeakerLoad() && !s_speaker -> GetRate(t_rate))
	{
		*retstring = retstr("speakerr,couldn't get rate");
		return;
	}

	char t_buffer[16];
	sprintf(t_buffer, "%d", t_rate);
	*retstring = retstr(t_buffer);
}

void oxtSetSpeechVolume(char *args[], int nargs, char **retstring,
                        Bool *pass, Bool *error)
{
	*pass = False;
	*error = False;

	if (nargs != 1)
	{
		*error = True;
		*retstring = retstr("speakerr,expected a volume");
		return;
	}

	int t_volume;
	if (!cstring_to_integer(args[0], t_volume))
	{
		*retstring = retstr("speakerr,volume must be an integer");
		return;
	}
	if (t_volume < 0) t_volume = 0;
	if (t_volume > 100) t_volume = 100;

	if (!SpeakerLoad())
	{
		*retstring = retstr("speakerr,unable to load speech provider");
		return;
	}

	*retstring = retstr(s_speaker -> SetVolume(t_volume) ? "" : "speakerr,couldn't set volume");
}

void oxtGetSpeechVolume(char *args[], int nargs, char **retstring,
                        Bool *pass, Bool *error)
{
	*pass = False;
	*error = False;

	int t_volume = 100;
	if (SpeakerLoad() && !s_speaker -> GetVolume(t_volume))
	{
		*retstring = retstr("speakerr,couldn't get volume");
		return;
	}

	char t_buffer[16];
	sprintf(t_buffer, "%d", t_volume);
	*retstring = retstr(t_buffer);
}

void oxtSpeechLoad(char *args[], int nargs, char **retstring,
                   Bool *pass, Bool *error)
{
	*pass = False;
	*error = False;

	*retstring = retstr(SpeakerLoad() ? "" : "speakerr,unable to load speech provider");
}

void oxtSpeechUnload(char *args[], int nargs, char **retstring,
                     Bool *pass, Bool *error)
{
	*pass = False;
	*error = False;

	*retstring = retstr(SpeakerUnload() ? "" : "speakerr,couldn't unload speaker");
}

#define OXTSPEAK_VERSIONSTRING "1.0.0"

void oxtSpeechVersion(char *args[], int nargs, char **retstring,
                      Bool *pass, Bool *error)
{
	*pass = False;
	*error = False;
	*retstring = retstr(OXTSPEAK_VERSIONSTRING);
}

///////////////////////////////////////////////////////////////////////////////

EXTERNAL_BEGIN_DECLARATIONS("oxtSpeak")
	EXTERNAL_DECLARE_FUNCTION("oxtSpeechVersion", oxtSpeechVersion)
	EXTERNAL_DECLARE_COMMAND("oxtLoadSpeech", oxtSpeechLoad)
	EXTERNAL_DECLARE_COMMAND("oxtUnloadSpeech", oxtSpeechUnload)
	EXTERNAL_DECLARE_COMMAND("oxtSpeak", oxtSpeak)
	EXTERNAL_DECLARE_COMMAND_UTF8("oxtSpeak", oxtSpeakUTF8)
	EXTERNAL_DECLARE_COMMAND("oxtStopSpeaking", oxtStopSpeaking)
	EXTERNAL_DECLARE_FUNCTION("oxtIsSpeaking", oxtIsSpeaking)
	EXTERNAL_DECLARE_FUNCTION("oxtSpeechVoices", oxtSpeechVoices)
	EXTERNAL_DECLARE_COMMAND("oxtSetSpeechVoice", oxtSetSpeechVoice)
	EXTERNAL_DECLARE_COMMAND("oxtSetSpeechRate", oxtSetSpeechRate)
	EXTERNAL_DECLARE_FUNCTION("oxtGetSpeechRate", oxtGetSpeechRate)
	EXTERNAL_DECLARE_COMMAND("oxtSetSpeechVolume", oxtSetSpeechVolume)
	EXTERNAL_DECLARE_FUNCTION("oxtGetSpeechVolume", oxtGetSpeechVolume)
EXTERNAL_END_DECLARATIONS
