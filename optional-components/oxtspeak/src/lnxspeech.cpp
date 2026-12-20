/* oxtSpeak - Linux speech backend (Piper neural TTS)
 *
 * Synthesizes with a bundled `piper` executable (see lnxspeech.h for the
 * expected payload layout) and streams the raw PCM to ALSA. libasound is
 * dlopen'd at runtime so the .so has no hard dependency on it; if ALSA is
 * missing we fall back to piping audio into paplay / aplay / play.
 */

#include <cstdlib>
#include <cstring>
#include <cstdio>
#include <cerrno>

#include <unistd.h>
#include <fcntl.h>
#include <dlfcn.h>
#include <dirent.h>
#include <signal.h>
#include <sys/wait.h>
#include <sys/stat.h>

#include "lnxspeech.h"

///////////////////////////////////////////////////////////////////////////////
// Minimal libasound surface, resolved via dlopen so we never hard-depend on it.

typedef struct _snd_pcm snd_pcm_t;
typedef int (*t_snd_pcm_open)(snd_pcm_t **, const char *, int, int);
typedef int (*t_snd_pcm_set_params)(snd_pcm_t *, int, int, unsigned int, unsigned int, int, unsigned int);
typedef long (*t_snd_pcm_writei)(snd_pcm_t *, const void *, unsigned long);
typedef int (*t_snd_pcm_recover)(snd_pcm_t *, int, int);
typedef int (*t_snd_pcm_prepare)(snd_pcm_t *);
typedef int (*t_snd_pcm_drop)(snd_pcm_t *);
typedef int (*t_snd_pcm_drain)(snd_pcm_t *);
typedef int (*t_snd_pcm_close)(snd_pcm_t *);

// snd_pcm_stream_t: PLAYBACK, SND_PCM_FORMAT_S16_LE, SND_PCM_ACCESS_RW_INTERLEAVED
enum { kAlsaStreamPlayback = 0, kAlsaFormatS16LE = 2, kAlsaAccessRWInterleaved = 3 };

static t_snd_pcm_open s_pcm_open;
static t_snd_pcm_set_params s_pcm_set_params;
static t_snd_pcm_writei s_pcm_writei;
static t_snd_pcm_recover s_pcm_recover;
static t_snd_pcm_prepare s_pcm_prepare;
static t_snd_pcm_drop s_pcm_drop;
static t_snd_pcm_drain s_pcm_drain;
static t_snd_pcm_close s_pcm_close;

///////////////////////////////////////////////////////////////////////////////

static bool file_exists(const std::string &p_path)
{
	struct stat t_st;
	return stat(p_path.c_str(), &t_st) == 0;
}

static std::string dirname_of(const std::string &p_path)
{
	std::string::size_type t_pos = p_path.find_last_of('/');
	return t_pos == std::string::npos ? "." : p_path.substr(0, t_pos);
}

///////////////////////////////////////////////////////////////////////////////

LnxSpeaker::LnxSpeaker(void)
	: m_rate_percent(100), m_volume_percent(100), m_sample_rate(22050),
	  m_busy(false), m_cancel(false), m_piper_pid(-1),
	  m_thread_running(false), m_alsa(NULL)
{
}

LnxSpeaker::~LnxSpeaker(void)
{
	Finalize();
}

///////////////////////////////////////////////////////////////////////////////

bool LnxSpeaker::FindPayload(void)
{
	const char *t_env = getenv("OXTSPEAK_HOME");
	if (t_env != NULL && file_exists(std::string(t_env) + "/piper"))
	{
		m_payload_dir = t_env;
	}
	else
	{
		// Locate the directory containing this .so via dladdr.
		Dl_info t_info;
		if (dladdr((void *)&LnxSpeaker::WorkerMain, &t_info) == 0 || t_info.dli_fname == NULL)
			return false;
		std::string t_base = dirname_of(t_info.dli_fname);
		// Candidates, first one containing a piper binary wins:
		//   <dir of .so>/oxtspeak            payload next to the external
		//   <dir of .so>/Externals/oxtspeak  external beside engine, payload under Externals/
		//   <dir of .so>/../oxtspeak         external under Externals/, payload beside engine
		static const char *s_subdirs[] = { "/oxtspeak", "/Externals/oxtspeak", "/../oxtspeak" };
		for (int i = 0; i < 3; i++)
		{
			std::string t_dir = t_base + s_subdirs[i];
			if (file_exists(t_dir + "/piper"))
			{
				m_payload_dir = t_dir;
				break;
			}
		}
		if (m_payload_dir.empty())
			m_payload_dir = t_base + "/oxtspeak";
	}

	m_piper_path = m_payload_dir + "/piper";
	if (!file_exists(m_piper_path))
		return false;

	return true;
}

void LnxSpeaker::ScanVoices(void)
{
	m_voices.clear();

	std::string t_dir = m_payload_dir + "/voices";
	DIR *t_dp = opendir(t_dir.c_str());
	if (t_dp == NULL)
		return;

	struct dirent *t_ent;
	while ((t_ent = readdir(t_dp)) != NULL)
	{
		std::string t_name = t_ent->d_name;
		// "*.onnx" but not "*.onnx.json"
		if (t_name.size() > 5 &&
			t_name.compare(t_name.size() - 5, 5, ".onnx") == 0)
		{
			m_voices.push_back(t_name.substr(0, t_name.size() - 5));
		}
	}
	closedir(t_dp);
}

bool LnxSpeaker::ReadSampleRate(const std::string &p_voice)
{
	std::string t_path = m_payload_dir + "/voices/" + p_voice + ".onnx.json";
	FILE *t_f = fopen(t_path.c_str(), "r");
	if (t_f == NULL)
		return false;

	char t_buf[16384];
	size_t t_n = fread(t_buf, 1, sizeof(t_buf) - 1, t_f);
	fclose(t_f);
	t_buf[t_n] = '\0';

	// Minimal scrape: "sample_rate": 22050
	const char *t_key = strstr(t_buf, "\"sample_rate\"");
	if (t_key == NULL)
		return false;
	const char *t_colon = strchr(t_key, ':');
	if (t_colon == NULL)
		return false;

	int t_rate = atoi(t_colon + 1);
	if (t_rate < 4000 || t_rate > 48000)
		return false;

	m_sample_rate = (unsigned int)t_rate;
	return true;
}

static bool load_alsa(void *&r_handle)
{
	const char *t_names[] = { "libasound.so.2", "libasound.so", NULL };
	for (int i = 0; t_names[i] != NULL; i++)
	{
		void *t_h = dlopen(t_names[i], RTLD_NOW | RTLD_LOCAL);
		if (t_h == NULL)
			continue;

		s_pcm_open       = (t_snd_pcm_open)dlsym(t_h, "snd_pcm_open");
		s_pcm_set_params = (t_snd_pcm_set_params)dlsym(t_h, "snd_pcm_set_params");
		s_pcm_writei     = (t_snd_pcm_writei)dlsym(t_h, "snd_pcm_writei");
		s_pcm_recover    = (t_snd_pcm_recover)dlsym(t_h, "snd_pcm_recover");
		s_pcm_prepare    = (t_snd_pcm_prepare)dlsym(t_h, "snd_pcm_prepare");
		s_pcm_drop       = (t_snd_pcm_drop)dlsym(t_h, "snd_pcm_drop");
		s_pcm_drain      = (t_snd_pcm_drain)dlsym(t_h, "snd_pcm_drain");
		s_pcm_close      = (t_snd_pcm_close)dlsym(t_h, "snd_pcm_close");

		if (s_pcm_open && s_pcm_set_params && s_pcm_writei && s_pcm_recover &&
			s_pcm_prepare && s_pcm_drop && s_pcm_drain && s_pcm_close)
		{
			r_handle = t_h;
			return true;
		}
		dlclose(t_h);
	}
	r_handle = NULL;
	return false;
}

bool LnxSpeaker::Initialize(void)
{
	if (!FindPayload())
		return false;

	ScanVoices();
	if (m_voices.empty())
		return false;

	// Pick initial voice: $OXTSPEAK_VOICE, else first found.
	const char *t_env_voice = getenv("OXTSPEAK_VOICE");
	if (t_env_voice != NULL && !SetVoice(t_env_voice))
		m_voice = m_voices.front();
	else if (m_voice.empty())
		m_voice = m_voices.front();

	ReadSampleRate(m_voice);

	load_alsa(m_alsa);  // NULL is fine - we fall back to a player app

	return true;
}

bool LnxSpeaker::Finalize(void)
{
	Stop();
	if (m_alsa != NULL)
	{
		dlclose(m_alsa);
		m_alsa = NULL;
	}
	return true;
}

///////////////////////////////////////////////////////////////////////////////

// Spawn a child connected to two pipes. Returns pid; *r_stdin gets the fd we
// write to, *r_stdout the fd we read from. Used for piper and for fallback
// audio players.
static pid_t spawn_piped(const char *p_workdir, char *const p_argv[],
						 int &r_stdin_fd, int &r_stdout_fd)
{
	int t_in[2], t_out[2];
	if (pipe(t_in) < 0 || pipe(t_out) < 0)
		return -1;

	pid_t t_pid = fork();
	if (t_pid == 0)
	{
		// Child
		dup2(t_in[0], STDIN_FILENO);
		dup2(t_out[1], STDOUT_FILENO);
		int t_devnull = open("/dev/null", O_WRONLY);
		if (t_devnull >= 0)
			dup2(t_devnull, STDERR_FILENO);

		close(t_in[0]);  close(t_in[1]);
		close(t_out[0]); close(t_out[1]);

		if (p_workdir != NULL)
			chdir(p_workdir);

		execvp(p_argv[0], p_argv);
		_exit(127);
	}

	close(t_in[0]);
	close(t_out[1]);
	r_stdin_fd = t_in[1];
	r_stdout_fd = t_out[0];
	return t_pid;
}

///////////////////////////////////////////////////////////////////////////////

void *LnxSpeaker::WorkerMain(void *p_context)
{
	((LnxSpeaker *)p_context)->Worker();
	return NULL;
}

void LnxSpeaker::Worker(void)
{
	// --- Start piper: text on stdin, raw s16le mono PCM on stdout ---
	char t_length_scale[32];
	// rate 100% -> length scale 1.0; 200% -> 0.5; 50% -> 2.0
	snprintf(t_length_scale, sizeof(t_length_scale), "%.3f", 100.0 / m_rate_percent);

	std::string t_model = m_payload_dir + "/voices/" + m_voice + ".onnx";
	std::string t_espeak_data = m_payload_dir + "/espeak-ng-data";

	char *t_piper_argv[] = {
		(char *)m_piper_path.c_str(),
		(char *)"--model",  (char *)t_model.c_str(),
		(char *)"--espeak_data", (char *)t_espeak_data.c_str(),
		(char *)"--length_scale", t_length_scale,
		(char *)"--output_raw",
		NULL
	};

	int t_piper_in = -1, t_piper_out = -1;
	m_piper_pid = spawn_piped(NULL, t_piper_argv, t_piper_in, t_piper_out);
	if (m_piper_pid < 0)
	{
		m_busy = false;
		return;
	}

	// --- Set up playback ---
	snd_pcm_t *t_pcm = NULL;
	pid_t t_player_pid = -1;
	int t_player_in = -1, t_player_dummy = -1;

	if (m_alsa != NULL)
	{
		if (s_pcm_open(&t_pcm, "default", kAlsaStreamPlayback, 0) < 0 ||
			s_pcm_set_params(t_pcm, kAlsaFormatS16LE, kAlsaAccessRWInterleaved,
							 1, m_sample_rate, 1, 250000) < 0)
		{
			if (t_pcm != NULL)
			{
				s_pcm_close(t_pcm);
				t_pcm = NULL;
			}
		}
	}

	if (t_pcm == NULL)
	{
		// No usable ALSA: pipe raw audio to an installed player command.
		char t_rate[16];
		snprintf(t_rate, sizeof(t_rate), "%u", m_sample_rate);

		char *t_paplay[] = { (char *)"paplay", (char *)"--raw",
			(char *)"--format=s16le", (char *)"--channels=1",
			(char *)"--rate", t_rate, NULL };
		char *t_aplay[] = { (char *)"aplay", (char *)"-q", (char *)"-t", (char *)"raw",
			(char *)"-f", (char *)"S16_LE", (char *)"-r", t_rate, (char *)"-c", (char *)"1", NULL };
		char *t_play[] = { (char *)"play", (char *)"-q", (char *)"-t", (char *)"raw",
			(char *)"-r", t_rate, (char *)"-e", (char *)"signed",
			(char *)"-b", (char *)"16", (char *)"-c", (char *)"1", (char *)"-", NULL };

		char **t_players[] = { t_paplay, t_aplay, t_play };
		for (int i = 0; i < 3 && t_player_pid < 0; i++)
		{
			// cheap existence check via PATH
			bool t_found = false;
			const char *t_path_env = getenv("PATH");
			if (t_path_env != NULL)
			{
				std::string t_paths = t_path_env;
				size_t t_pos = 0;
				while (!t_found)
				{
					size_t t_next = t_paths.find(':', t_pos);
					std::string t_dir = t_paths.substr(t_pos,
						t_next == std::string::npos ? t_next : t_next - t_pos);
					if (access((t_dir + "/" + t_players[i][0]).c_str(), X_OK) == 0)
						t_found = true;
					if (t_next == std::string::npos) break;
					t_pos = t_next + 1;
				}
			}
			if (t_found)
				t_player_pid = spawn_piped(NULL, t_players[i], t_player_in, t_player_dummy);
		}
	}

	// --- Feed the text to piper ---
	// (write once; piper reads stdin until EOF)
	{
		const char *t_ptr = m_pending_text.c_str();
		size_t t_left = m_pending_text.size();
		while (t_left > 0 && !m_cancel)
		{
			ssize_t t_w = write(t_piper_in, t_ptr, t_left);
			if (t_w <= 0)
			{
				if (errno == EINTR) continue;
				break;
			}
			t_ptr += t_w;
			t_left -= (size_t)t_w;
		}
		close(t_piper_in);
		t_piper_in = -1;
	}

	// --- Pump PCM from piper to the audio sink ---
	{
		char t_buf[16384];
		while (!m_cancel)
		{
			ssize_t t_n = read(t_piper_out, t_buf, sizeof(t_buf));
			if (t_n <= 0)
			{
				if (t_n < 0 && errno == EINTR) continue;
				break;
			}

			// Volume: software gain on the s16le stream
			if (m_volume_percent < 100)
			{
				int16_t *t_s = (int16_t *)t_buf;
				for (ssize_t i = 0; i < t_n / 2; i++)
					t_s[i] = (int16_t)((t_s[i] * m_volume_percent) / 100);
			}

			if (t_pcm != NULL)
			{
				unsigned long t_frames = (unsigned long)(t_n / 2);
				const char *t_p = t_buf;
				while (t_frames > 0 && !m_cancel)
				{
					long t_w = s_pcm_writei(t_pcm, t_p, t_frames);
					if (t_w < 0)
					{
						if (s_pcm_recover(t_pcm, (int)t_w, 1) < 0)
							break;
						continue;
					}
					t_p += t_w * 2;
					t_frames -= (unsigned long)t_w;
				}
			}
			else if (t_player_in >= 0)
			{
				const char *t_p = t_buf;
				ssize_t t_left = t_n;
				while (t_left > 0 && !m_cancel)
				{
					ssize_t t_w = write(t_player_in, t_p, (size_t)t_left);
					if (t_w <= 0)
					{
						if (errno == EINTR) continue;
						t_left = 0;
						break;
					}
					t_p += t_w;
					t_left -= t_w;
				}
			}
			// else: no sink at all - just drain piper output
		}
	}

	// --- Clean shutdown ---
	if (t_piper_out >= 0) close(t_piper_out);
	if (t_player_in >= 0) close(t_player_in);

	if (m_cancel)
		kill(m_piper_pid, SIGKILL);

	int t_status;
	waitpid(m_piper_pid, &t_status, 0);
	m_piper_pid = -1;

	if (t_player_pid > 0)
	{
		if (m_cancel)
			kill(t_player_pid, SIGKILL);
		waitpid(t_player_pid, &t_status, 0);
	}

	if (t_pcm != NULL)
	{
		if (m_cancel)
			s_pcm_drop(t_pcm);
		else
			s_pcm_drain(t_pcm);
		s_pcm_close(t_pcm);
	}

	m_busy = false;
}

bool LnxSpeaker::Start(const char *p_string, bool p_is_utf8)
{
	if (Busy())
		Stop();

	// Piper reads UTF-8 natively. Non-UTF8 (engine-native) text passes through
	// as-is, which is correct for ASCII and the common Latin-1 range.
	m_pending_text = p_string;
	m_pending_text += '\n';

	m_cancel = false;
	m_busy = true;

	if (pthread_create(&m_thread, NULL, WorkerMain, this) != 0)
	{
		m_busy = false;
		return false;
	}
	m_thread_running = true;
	return true;
}

bool LnxSpeaker::Stop(void)
{
	if (!m_thread_running)
		return true;

	m_cancel = true;
	if (m_piper_pid > 0)
		kill(m_piper_pid, SIGKILL);

	pthread_join(m_thread, NULL);
	m_thread_running = false;
	m_cancel = false;
	return true;
}

bool LnxSpeaker::Busy(void)
{
	return m_busy;
}

///////////////////////////////////////////////////////////////////////////////

bool LnxSpeaker::ListVoices(SpeakerGender p_gender, SpeakerListVoicesCallback p_callback, void *p_context)
{
	// Re-scan on every call so voices dropped into the voices folder at
	// runtime are picked up without reloading the external.
	ScanVoices();
	for (size_t i = 0; i < m_voices.size(); i++)
		if (!p_callback(p_context, kSpeakerGenderNeuter, m_voices[i].c_str()))
			return false;
	return true;
}

bool LnxSpeaker::SetVoice(const char *p_voice)
{
	std::string t_path = m_payload_dir + "/voices/" + p_voice + ".onnx";
	if (!file_exists(t_path))
		return false;
	m_voice = p_voice;
	ReadSampleRate(m_voice);
	return true;
}

bool LnxSpeaker::SetRate(int p_rate)
{
	if (p_rate < 25)  p_rate = 25;
	if (p_rate > 400) p_rate = 400;
	m_rate_percent = p_rate;
	return true;
}

bool LnxSpeaker::GetRate(int &r_rate)
{
	r_rate = m_rate_percent;
	return true;
}

bool LnxSpeaker::SetVolume(int p_volume)
{
	if (p_volume < 0)   p_volume = 0;
	if (p_volume > 100) p_volume = 100;
	m_volume_percent = p_volume;
	return true;
}

bool LnxSpeaker::GetVolume(int &r_volume)
{
	r_volume = m_volume_percent;
	return true;
}

///////////////////////////////////////////////////////////////////////////////

ISpeaker *InstantiateSpeaker(void)
{
	return new LnxSpeaker;
}
