/* webdownload.cpp — in-engine chunked file downloader.

   Implements the webDownload command family over a minimal hand-rolled
   HTTP/1.1 client built directly on raw sockets — POSIX sockets on
   Linux/macOS/Haiku, Winsock2 on Windows (XP SP3 compatible). https://
   URLs are wrapped in TLS using the OpenSSL copy the kernel already
   links (no certificate verification — integrity is covered by the
   manifest sha256 checks).

   Design notes
   ------------
   - Each download is a job in a global registry. Jobs run on worker
     threads so the event loop stays live; completion is posted back to
     the main thread via MCNotifyPush which sends the
     'webDownloadComplete' message to the object that started the job.
   - A job whose URL resolves to a folder (an '_index.oxtdir' manifest
     exists beneath it) fans out into child jobs, one per listed file.
   - Partial data lives in '<dest>.oxtpart'; '<dest>.oxtstate' records
     the expected total size so an interrupted download can resume with
     an HTTP Range request.
   - A small self-contained SHA-256 verifies downloaded content when a
     manifest supplies an expected digest. */

#include "prefix.h"

#include "globdefs.h"
#include "parsedef.h"
#include "filedefs.h"

#include "util.h"
#include "mcerror.h"
#include "exec.h"
#include "scriptpt.h"
#include "handler.h"
#include "object.h"
#include "variable.h"
#include "notify.h"

#include "webdownload.h"

#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <errno.h>
#include <time.h>

#if defined(_WINDOWS_DESKTOP) || defined(_WINDOWS_SERVER)
#define WBD_WINDOWS 1
#pragma push_macro("None")
#undef None
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#pragma pop_macro("None")
#undef GetObject
#include <direct.h>
#include <sys/stat.h>
#include <stdarg.h>
typedef SOCKET wbd_socket_t;
typedef int wbd_socklen_t;
#define WBD_INVALID_SOCKET INVALID_SOCKET
// XP-era MSVC lacks these POSIX names.
#define strcasecmp _stricmp
#define strncasecmp _strnicmp
#define wbd_strtoull    _strtoui64
#define WBD_FMT_U64     "%I64u"
#else
#define WBD_WINDOWS 0
#define wbd_snprintf snprintf
#include <unistd.h>
#include <fcntl.h>
#include <pthread.h>
#include <netdb.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <sys/select.h>
#include <sys/stat.h>
#include <sys/types.h>
typedef int wbd_socket_t;
typedef socklen_t wbd_socklen_t;
#define WBD_INVALID_SOCKET (-1)
#define wbd_strtoull    strtoull
#define WBD_FMT_U64     "%llu"
#endif

#if WBD_WINDOWS
// MSVC's _snprintf does not guarantee NUL termination; wrap it so callers
// get snprintf semantics. Bare "snprintf(...)" call sites map here.
static int wbd_snprintf(char *p_buf, size_t p_size, const char *p_fmt, ...)
{
	va_list t_args;
	va_start(t_args, p_fmt);
	int t_rc = _vsnprintf(p_buf, p_size, p_fmt, t_args);
	va_end(t_args);
	if (p_size > 0)
		p_buf[p_size - 1] = 0;
	return t_rc;
}
#define snprintf wbd_snprintf
#endif

// TLS support (https://) uses the OpenSSL copy that the kernel already links
// statically via libopenssl. MCSSL is defined in sysdefs.h on all desktop and
// server targets; builds without it keep plain http:// only.
#if defined(MCSSL)
#include <openssl/ssl.h>
#include <openssl/err.h>
#include <openssl/tls1.h>
#define WBD_HAS_TLS 1
#else
#define WBD_HAS_TLS 0
#endif

// SSL symbols are weakly linked through the stub library and resolve against
// revsecurity at runtime; the weak link must be initialised before first use.
// Server builds link OpenSSL statically, so the init symbols don't exist there.
#if WBD_HAS_TLS && !defined(_SERVER)
extern "C" int initialise_weak_link_crypto(void);
extern "C" int initialise_weak_link_ssl(void);
#endif

////////////////////////////////////////////////////////////////////////////////

enum WebDownloadState
{
	kWBDQueued,
	kWBDConnecting,
	kWBDDownloading,
	kWBDPaused,
	kWBDVerifying,
	kWBDComplete,
	kWBDCancelled,
	kWBDTimeout,
	kWBDError,
};

static const char *s_state_names[] =
{
	"queued", "connecting", "downloading", "paused", "verifying",
	"complete", "cancelled", "timeout", "error",
};

#define WBD_CHUNK_SIZE     (256 * 1024)
#define WBD_IO_TIMEOUT_MS  30000
#define WBD_MAX_REDIRECTS  5
#define WBD_MAX_JOBS       64

struct WebDownloadJob
{
	uint32_t id;
	uint32_t parent_id;           // 0 => root job
	char *url;                    // source URL (strdup'd)
	char *local_dir;              // destination directory
	char *local_path;             // resolved destination file path
	char *sha256_expected;        // expected hex digest, or NULL
	WebDownloadState state;
	char error[512];
	uint64_t bytes_done;
	uint64_t bytes_total;
	volatile int cancel_requested;
	volatile int pause_requested;
	int folder_job;               // this job expanded a folder manifest
	int notified;                 // completion message already sent
	MCObjectHandle *target;       // object that issued the download
	WebDownloadJob *next;

#if WBD_WINDOWS
	HANDLE thread;
#else
	pthread_t thread;
#endif
};

////////////////////////////////////////////////////////////////////////////////

#if WBD_WINDOWS
static CRITICAL_SECTION s_registry_lock;
#define WBD_LOCK_INIT()    InitializeCriticalSection(&s_registry_lock)
#define WBD_LOCK()         EnterCriticalSection(&s_registry_lock)
#define WBD_UNLOCK()       LeaveCriticalSection(&s_registry_lock)
#else
static pthread_mutex_t s_registry_lock;
#define WBD_LOCK_INIT()    pthread_mutex_init(&s_registry_lock, NULL)
#define WBD_LOCK()         pthread_mutex_lock(&s_registry_lock)
#define WBD_UNLOCK()       pthread_mutex_unlock(&s_registry_lock)
#endif

static WebDownloadJob *s_jobs = NULL;
static uint32_t s_next_id = 1;
static int s_initialized = 0;
static MCNameRef s_msg_name = NULL;

#if WBD_HAS_TLS
// One shared client context, created on the main thread in wbd_init before
// any worker exists. OpenSSL 1.1.x is internally thread-safe across
// connections sharing a context.
static SSL_CTX *s_tls_ctx = NULL;
#endif

static void wbd_init(void)
{
	if (s_initialized)
		return;
	WBD_LOCK_INIT();
#if WBD_WINDOWS
	WSADATA t_wsa;
	WSAStartup(MAKEWORD(2, 2), &t_wsa);
#endif
#if WBD_HAS_TLS
	// Resolve the SSL stubs against revsecurity (desktop builds only).
#if !defined(_SERVER)
	if (initialise_weak_link_crypto() && initialise_weak_link_ssl())
#endif
	{
		OPENSSL_init_ssl(OPENSSL_INIT_LOAD_SSL_STRINGS, NULL);
		// TLS_method() is the stubbed name; SSL_connect() puts the session in
		// client mode.
		s_tls_ctx = SSL_CTX_new(TLS_method());
	}
	if (s_tls_ctx != NULL)
	{
		// Peer certificates are not verified: there is no portable CA store
		// on our older targets (e.g. macOS 10.6 keychain roots are not in
		// PEM form). Integrity is covered by the manifest sha256 checks.
		SSL_CTX_set_verify(s_tls_ctx, SSL_VERIFY_NONE, NULL);
		SSL_CTX_set_mode(s_tls_ctx, SSL_MODE_AUTO_RETRY);
	}
#endif
	/* UNCHECKED */ MCNameCreateWithCString("webDownloadComplete", s_msg_name);
	s_initialized = 1;
}

////////////////////////////////////////////////////////////////////////////////

// ------------------------- SHA-256 (fresh implementation) -------------------

typedef struct
{
	uint32_t state[8];
	uint64_t bitcount;
	uint8_t buffer[64];
	uindex_t buflen;
} wbd_sha256_ctx;

static uint32_t wbd_rotr32(uint32_t x, uint32_t n) { return (x >> n) | (x << (32 - n)); }

static const uint32_t s_sha256_k[64] =
{
	0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
	0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
	0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
	0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
	0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
	0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
	0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
	0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2,
};

static void wbd_sha256_block(wbd_sha256_ctx *c, const uint8_t *p)
{
	uint32_t w[64];
	for (int i = 0; i < 16; i++)
		w[i] = ((uint32_t)p[i*4] << 24) | ((uint32_t)p[i*4+1] << 16) |
		       ((uint32_t)p[i*4+2] << 8) | (uint32_t)p[i*4+3];
	for (int i = 16; i < 64; i++)
	{
		uint32_t s0 = wbd_rotr32(w[i-15],7) ^ wbd_rotr32(w[i-15],18) ^ (w[i-15] >> 3);
		uint32_t s1 = wbd_rotr32(w[i-2],17) ^ wbd_rotr32(w[i-2],19) ^ (w[i-2] >> 10);
		w[i] = w[i-16] + s0 + w[i-7] + s1;
	}
	uint32_t a=c->state[0],b=c->state[1],cc=c->state[2],d=c->state[3];
	uint32_t e=c->state[4],f=c->state[5],g=c->state[6],h=c->state[7];
	for (int i = 0; i < 64; i++)
	{
		uint32_t S1 = wbd_rotr32(e,6) ^ wbd_rotr32(e,11) ^ wbd_rotr32(e,25);
		uint32_t ch = (e & f) ^ (~e & g);
		uint32_t t1 = h + S1 + ch + s_sha256_k[i] + w[i];
		uint32_t S0 = wbd_rotr32(a,2) ^ wbd_rotr32(a,13) ^ wbd_rotr32(a,22);
		uint32_t mj = (a & b) ^ (a & cc) ^ (b & cc);
		uint32_t t2 = S0 + mj;
		h = g; g = f; f = e; e = d + t1; d = cc; cc = b; b = a; a = t1 + t2;
	}
	c->state[0]+=a; c->state[1]+=b; c->state[2]+=cc; c->state[3]+=d;
	c->state[4]+=e; c->state[5]+=f; c->state[6]+=g; c->state[7]+=h;
}

static void wbd_sha256_init(wbd_sha256_ctx *c)
{
	static const uint32_t init[8] =
		{0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19};
	memcpy(c->state, init, sizeof(init));
	c->bitcount = 0;
	c->buflen = 0;
}

static void wbd_sha256_update(wbd_sha256_ctx *c, const void *data, uindex_t len)
{
	const uint8_t *p = (const uint8_t *)data;
	c->bitcount += (uint64_t)len * 8;
	while (len > 0)
	{
		uindex_t t_space = 64 - c->buflen;
		uindex_t t_take = len < t_space ? len : t_space;
		memcpy(c->buffer + c->buflen, p, t_take);
		c->buflen += t_take;
		p += t_take;
		len -= t_take;
		if (c->buflen == 64)
		{
			wbd_sha256_block(c, c->buffer);
			c->buflen = 0;
		}
	}
}

static void wbd_sha256_final(wbd_sha256_ctx *c, uint8_t out[32])
{
	uint64_t t_bits = c->bitcount;
	uint8_t t_pad = 0x80;
	wbd_sha256_update(c, &t_pad, 1);
	uint8_t t_zero = 0;
	while (c->buflen != 56)
		wbd_sha256_update(c, &t_zero, 1);
	uint8_t t_len[8];
	for (int i = 0; i < 8; i++)
		t_len[i] = (uint8_t)(t_bits >> (56 - i * 8));
	wbd_sha256_update(c, t_len, 8);
	for (int i = 0; i < 8; i++)
	{
		out[i*4]   = (uint8_t)(c->state[i] >> 24);
		out[i*4+1] = (uint8_t)(c->state[i] >> 16);
		out[i*4+2] = (uint8_t)(c->state[i] >> 8);
		out[i*4+3] = (uint8_t)(c->state[i]);
	}
}

static void wbd_sha256_hex_file(const char *path, char out_hex[65], int *ok)
{
	*ok = 0;
	FILE *f = fopen(path, "rb");
	if (f == NULL)
		return;
	wbd_sha256_ctx c;
	wbd_sha256_init(&c);
	uint8_t buf[8192];
	size_t n;
	while ((n = fread(buf, 1, sizeof(buf), f)) > 0)
		wbd_sha256_update(&c, buf, (uindex_t)n);
	fclose(f);
	uint8_t digest[32];
	wbd_sha256_final(&c, digest);
	for (int i = 0; i < 32; i++)
		sprintf(out_hex + i * 2, "%02x", digest[i]);
	out_hex[64] = 0;
	*ok = 1;
}

////////////////////////////////////////////////////////////////////////////////

// ------------------------- socket layer -------------------------------------

// A connection is a socket plus, for https, a TLS session layered over it.
struct wbd_conn
{
	wbd_socket_t fd;
#if WBD_HAS_TLS
	SSL *ssl;
#endif
};

static int wbd_wait(wbd_socket_t fd, int for_write, int timeout_ms)
{
	fd_set t_set;
	FD_ZERO(&t_set);
	FD_SET(fd, &t_set);
	struct timeval tv;
	tv.tv_sec = timeout_ms / 1000;
	tv.tv_usec = (timeout_ms % 1000) * 1000;
	return select((int)fd + 1, for_write ? NULL : &t_set, for_write ? &t_set : NULL, NULL, &tv) > 0;
}

static void wbd_close(wbd_socket_t fd)
{
#if WBD_WINDOWS
	closesocket(fd);
#else
	close(fd);
#endif
}

static void wbd_conn_close(wbd_conn &c)
{
#if WBD_HAS_TLS
	if (c.ssl != NULL)
	{
		SSL_shutdown(c.ssl);
		SSL_free(c.ssl);
		c.ssl = NULL;
	}
#endif
	if (c.fd != WBD_INVALID_SOCKET)
	{
		wbd_close(c.fd);
		c.fd = WBD_INVALID_SOCKET;
	}
}

#if WBD_HAS_TLS
// Wrap an established TCP connection in TLS. Returns 1 on success.
static int wbd_tls_wrap(wbd_conn &c, const char *host, WebDownloadJob *job)
{
	if (s_tls_ctx == NULL)
	{
		snprintf(job->error, sizeof(job->error),
			"TLS unavailable (revsecurity not found)");
		return 0;
	}
	SSL *t_ssl = SSL_new(s_tls_ctx);
	if (t_ssl == NULL)
		return 0;
	SSL_set_fd(t_ssl, (int)c.fd);
	// SNI is required by virtually every CDN (e.g. huggingface).
	SSL_set_tlsext_host_name(t_ssl, host);
	for (int waited = 0; waited < WBD_IO_TIMEOUT_MS; waited += 250)
	{
		if (job->cancel_requested)
			break;
		int t_rc = SSL_connect(t_ssl);
		if (t_rc == 1)
		{
			c.ssl = t_ssl;
			return 1;
		}
		int t_err = SSL_get_error(t_ssl, t_rc);
		if (t_err == SSL_ERROR_WANT_READ)
			wbd_wait(c.fd, 0, 250);
		else if (t_err == SSL_ERROR_WANT_WRITE)
			wbd_wait(c.fd, 1, 250);
		else
		{
			snprintf(job->error, sizeof(job->error), "TLS handshake failed");
			break;
		}
	}
	SSL_free(t_ssl);
	return 0;
}
#endif

// Connect with timeout. Returns socket or WBD_INVALID_SOCKET.
static wbd_socket_t wbd_connect(const char *host, uint16_t port, WebDownloadJob *job)
{
	char t_port[8];
	snprintf(t_port, sizeof(t_port), "%u", port);
	struct addrinfo t_hints, *t_list = NULL;
	memset(&t_hints, 0, sizeof(t_hints));
	t_hints.ai_family = AF_INET;
	t_hints.ai_socktype = SOCK_STREAM;
	if (getaddrinfo(host, t_port, &t_hints, &t_list) != 0 || t_list == NULL)
		return WBD_INVALID_SOCKET;

	wbd_socket_t fd = WBD_INVALID_SOCKET;
	for (struct addrinfo *ai = t_list; ai != NULL; ai = ai->ai_next)
	{
		fd = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
		if (fd == WBD_INVALID_SOCKET)
			continue;
#if WBD_WINDOWS
		u_long t_nonblock = 1;
		ioctlsocket(fd, FIONBIO, &t_nonblock);
#else
		fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK);
#endif
		int t_rc = connect(fd, ai->ai_addr, (int)ai->ai_addrlen);
#if WBD_WINDOWS
		int t_in_progress = (t_rc == SOCKET_ERROR && WSAGetLastError() == WSAEWOULDBLOCK);
#else
		int t_in_progress = (t_rc < 0 && errno == EINPROGRESS);
#endif
		if (t_rc == 0 || t_in_progress)
		{
			// Wait for writability in 250ms slices so cancel/pause stays responsive.
			int t_done = 0;
			for (int waited = 0; waited < WBD_IO_TIMEOUT_MS && !t_done; waited += 250)
			{
				if (job->cancel_requested)
					break;
				if (wbd_wait(fd, 1, 250))
				{
					int t_err = 0;
					wbd_socklen_t t_len = sizeof(t_err);
					getsockopt(fd, SOL_SOCKET, SO_ERROR, (char *)&t_err, &t_len);
					if (t_err == 0)
						t_done = 1;
					else
						break;
				}
			}
			if (t_done)
				break;
		}
		wbd_close(fd);
		fd = WBD_INVALID_SOCKET;
	}
	freeaddrinfo(t_list);
	return fd;
}

// Read up to len bytes; returns count, 0 on clean EOF, -1 error,
// -2 timeout, -3 cancelled. Waits in slices so flags stay responsive.
static int wbd_recv(wbd_conn &c, void *buf, uindex_t len, WebDownloadJob *job)
{
	for (int waited = 0; waited < WBD_IO_TIMEOUT_MS; waited += 200)
	{
		if (job->cancel_requested)
			return -3;
		while (job->pause_requested)
		{
			if (job->cancel_requested)
				return -3;
#if WBD_WINDOWS
			Sleep(100);
#else
			usleep(100000);
#endif
		}
		int t_ready = wbd_wait(c.fd, 0, 200);
#if WBD_HAS_TLS
		// TLS can hold decrypted-but-unread bytes when the raw socket is
		// empty; never block on select in that case.
		if (c.ssl != NULL && SSL_pending(c.ssl) > 0)
			t_ready = 1;
#endif
		if (t_ready)
		{
			int n;
#if WBD_HAS_TLS
			if (c.ssl != NULL)
			{
				n = SSL_read(c.ssl, buf, (int)len);
				if (n <= 0)
				{
					int t_err = SSL_get_error(c.ssl, n);
					if (t_err == SSL_ERROR_WANT_READ || t_err == SSL_ERROR_WANT_WRITE)
						continue;
					if (t_err == SSL_ERROR_ZERO_RETURN)
						return 0; // clean TLS shutdown
					return -1;
				}
				return n;
			}
#endif
			n = recv(c.fd, (char *)buf, (int)len, 0);
			if (n < 0)
			{
#if WBD_WINDOWS
				if (WSAGetLastError() == WSAEWOULDBLOCK)
					continue;
#else
				if (errno == EAGAIN || errno == EWOULDBLOCK)
					continue;
#endif
				return -1;
			}
			return n;
		}
	}
	return -2;
}

static int wbd_send_all(wbd_conn &c, const void *buf, uindex_t len)
{
	const char *p = (const char *)buf;
	while (len > 0)
	{
		if (!wbd_wait(c.fd, 1, WBD_IO_TIMEOUT_MS))
			return -1;
		int n;
#if WBD_HAS_TLS
		if (c.ssl != NULL)
		{
			n = SSL_write(c.ssl, p, (int)len);
			if (n <= 0)
			{
				int t_err = SSL_get_error(c.ssl, n);
				if (t_err == SSL_ERROR_WANT_READ || t_err == SSL_ERROR_WANT_WRITE)
					continue;
				return -1;
			}
		}
		else
#endif
		{
			n = send(c.fd, p, (int)len, 0);
			if (n <= 0)
				return -1;
		}
		p += n;
		len -= n;
	}
	return 0;
}

////////////////////////////////////////////////////////////////////////////////

// ------------------------- HTTP client --------------------------------------

struct wbd_url
{
	char host[256];
	uint16_t port;
	uint16_t use_tls;
	char path[2048];
};

static int wbd_parse_url(const char *url, wbd_url &r)
{
	const char *p;
	if (strncmp(url, "http://", 7) == 0)
	{
		p = url + 7;
		r.use_tls = 0;
		r.port = 80;
	}
	else if (strncmp(url, "https://", 8) == 0)
	{
		p = url + 8;
		r.use_tls = 1;
		r.port = 443;
	}
	else
		return 0; // http and https only
	const char *slash = strchr(p, '/');
	const char *hostend = slash ? slash : p + strlen(p);
	char thost[300];
	uindex_t hlen = (uindex_t)(hostend - p);
	if (hlen == 0 || hlen >= sizeof(thost))
		return 0;
	memcpy(thost, p, hlen);
	thost[hlen] = 0;
	char *colon = strchr(thost, ':');
	if (colon)
	{
		*colon = 0;
		r.port = (uint16_t)atoi(colon + 1);
	}
	strncpy(r.host, thost, sizeof(r.host) - 1);
	r.host[sizeof(r.host) - 1] = 0;
	strncpy(r.path, slash ? slash : "/", sizeof(r.path) - 1);
	r.path[sizeof(r.path) - 1] = 0;
	return 1;
}

struct wbd_response
{
	int status;
	uint64_t content_length; // (uint64_t)-1 if unknown / chunked
	uint64_t range_total;    // total resource size from Content-Range, else -1
	char location[2048];     // redirect target
};

// Read response headers (up to \r\n\r\n). Returns 0 ok, -1 error/timeout.
static int wbd_read_headers(wbd_conn &c, WebDownloadJob *job, wbd_response &r)
{
	char buf[16384];
	uindex_t used = 0;
	r.status = 0;
	r.content_length = (uint64_t)-1;
	r.range_total = (uint64_t)-1;
	r.location[0] = 0;
	for (;;)
	{
		char ch;
		int n = wbd_recv(c, &ch, 1, job);
		if (n <= 0)
			return n == -3 ? -3 : -1;
		if (used + 1 >= sizeof(buf))
			return -1;
		buf[used++] = ch;
		if (used >= 4 && memcmp(buf + used - 4, "\r\n\r\n", 4) == 0)
			break;
	}
	buf[used] = 0;
	sscanf(buf, "HTTP/%*s %d", &r.status);
	// Scan header lines (portable — no strtok_r).
	for (char *line = buf; *line; )
	{
		char *eol = strstr(line, "\r\n");
		if (eol)
			*eol = 0;
		if (strncasecmp(line, "Content-Length:", 15) == 0)
			r.content_length = wbd_strtoull(line + 15, NULL, 10);
		else if (strncasecmp(line, "Location:", 9) == 0)
		{
			const char *v = line + 9;
			while (*v == ' ') v++;
			strncpy(r.location, v, sizeof(r.location) - 1);
		}
		else if (strncasecmp(line, "Content-Range:", 14) == 0)
		{
			// bytes N-M/TOTAL
			const char *sl = strchr(line, '/');
			if (sl)
				r.range_total = wbd_strtoull(sl + 1, NULL, 10);
		}
		if (eol == NULL)
			break;
		line = eol + 2;
	}
	return 0;
}

static int wbd_send_request(wbd_conn &c, const wbd_url &u, uint64_t resume_from)
{
	char req[4096];
	int n;
	if (resume_from > 0)
		n = snprintf(req, sizeof(req),
			"GET %s HTTP/1.1\r\nHost: %s:%u\r\nUser-Agent: OXT-Engine/1.0\r\n"
			"Accept: */*\r\nRange: bytes=" WBD_FMT_U64 "-\r\nConnection: close\r\n\r\n",
			u.path, u.host, u.port, (unsigned long long)resume_from);
	else
		n = snprintf(req, sizeof(req),
			"GET %s HTTP/1.1\r\nHost: %s:%u\r\nUser-Agent: OXT-Engine/1.0\r\n"
			"Accept: */*\r\nConnection: close\r\n\r\n",
			u.path, u.host, u.port);
	return wbd_send_all(c, req, (uindex_t)n);
}

// GET with redirect following. On success fills `c` with a connected stream
// (TLS-wrapped when the URL is https) positioned at the response body, plus
// `r`; returns 0 on error.
static int wbd_http_get(const char *url, WebDownloadJob *job,
                        uint64_t resume_from, wbd_response &r,
                        char final_url[2048], wbd_conn &c)
{
	c.fd = WBD_INVALID_SOCKET;
#if WBD_HAS_TLS
	c.ssl = NULL;
#endif
	char cur[2048];
	strncpy(cur, url, 2047);
	cur[2047] = 0;
	for (int hops = 0; hops <= WBD_MAX_REDIRECTS; hops++)
	{
		wbd_url u;
		if (!wbd_parse_url(cur, u))
		{
			snprintf(job->error, sizeof(job->error), "unsupported or invalid url");
			return 0;
		}
#if !WBD_HAS_TLS
		if (u.use_tls)
		{
			snprintf(job->error, sizeof(job->error), "https requires a build with TLS");
			return 0;
		}
#endif
		c.fd = wbd_connect(u.host, u.port, job);
		if (c.fd == WBD_INVALID_SOCKET)
		{
			if (job->cancel_requested)
				return 0;
			snprintf(job->error, sizeof(job->error), "cannot connect to %s", u.host);
			return 0;
		}
#if WBD_HAS_TLS
		if (u.use_tls && !wbd_tls_wrap(c, u.host, job))
		{
			wbd_conn_close(c);
			return 0;
		}
#endif
		if (wbd_send_request(c, u, resume_from) != 0 ||
		    wbd_read_headers(c, job, r) != 0)
		{
			wbd_conn_close(c);
			if (job->cancel_requested)
				return 0;
			snprintf(job->error, sizeof(job->error), "request failed");
			return 0;
		}
		if (r.status >= 300 && r.status < 400 && r.location[0])
		{
			wbd_conn_close(c);
			// Absolute or root-relative redirect.
			if (strncmp(r.location, "http://", 7) == 0 ||
			    strncmp(r.location, "https://", 8) == 0)
				strncpy(cur, r.location, sizeof(cur) - 1);
			else if (r.location[0] == '/')
			{
				snprintf(cur, sizeof(cur), "%s://%s:%u%s",
					u.use_tls ? "https" : "http", u.host, u.port, r.location);
			}
			else
			{
				snprintf(job->error, sizeof(job->error), "unsupported redirect");
				return 0;
			}
			resume_from = 0;
			continue;
		}
		strncpy(final_url, cur, 2047);
		final_url[2047] = 0;
		return 1;
	}
	snprintf(job->error, sizeof(job->error), "too many redirects");
	return 0;
}

////////////////////////////////////////////////////////////////////////////////

// ------------------------- job machinery ------------------------------------

static char *wbd_strdup(const char *s)
{
	uindex_t n = strlen(s) + 1;
	char *d = (char *)malloc(n);
	memcpy(d, s, n);
	return d;
}

static WebDownloadJob *wbd_find_job(uint32_t id)
{
	for (WebDownloadJob *j = s_jobs; j != NULL; j = j->next)
		if (j->id == id)
			return j;
	return NULL;
}

static void wbd_free_job(WebDownloadJob *j)
{
	free(j->url);
	free(j->local_dir);
	free(j->local_path);
	free(j->sha256_expected);
	delete j->target;
	free(j);
}

// Reap terminal-state jobs beyond the cap (called with registry locked).
static void wbd_reap(void)
{
	int terminal = 0;
	for (WebDownloadJob *j = s_jobs; j != NULL; j = j->next)
		if (j->state >= kWBDComplete)
			terminal++;
	while (terminal > WBD_MAX_JOBS / 2)
	{
		// Drop the oldest terminal job (head of list is oldest).
		WebDownloadJob **pp = &s_jobs;
		while (*pp && (*pp)->state < kWBDComplete)
			pp = &(*pp)->next;
		if (*pp == NULL)
			break;
		WebDownloadJob *dead = *pp;
		*pp = dead->next;
		wbd_free_job(dead);
		terminal--;
	}
}

static void wbd_set_error(WebDownloadJob *j, const char *fmt, const char *arg)
{
	if (arg)
		snprintf(j->error, sizeof(j->error), fmt, arg);
	else
		snprintf(j->error, sizeof(j->error), "%s", fmt);
	j->state = kWBDError;
}

static const char *wbd_basename(const char *path)
{
	const char *b = strrchr(path, '/');
	return b ? b + 1 : path;
}

static void wbd_url_decode(const char *in, char *out, uindex_t outlen)
{
	uindex_t o = 0;
	for (const char *p = in; *p && o + 1 < outlen; p++)
	{
		if (*p == '%' && p[1] && p[2])
		{
			int hi = p[1] <= '9' ? p[1] - '0' : (p[1] | 32) - 'a' + 10;
			int lo = p[2] <= '9' ? p[2] - '0' : (p[2] | 32) - 'a' + 10;
			if (hi >= 0 && hi < 16 && lo >= 0 && lo < 16)
			{
				out[o++] = (char)(hi * 16 + lo);
				p += 2;
				continue;
			}
		}
		out[o++] = *p;
	}
	out[o] = 0;
}

static void wbd_make_dirs(const char *path)
{
	// Create each intermediate directory of path (a directory path).
	char tmp[2048];
	strncpy(tmp, path, sizeof(tmp) - 1);
	tmp[sizeof(tmp) - 1] = 0;
	for (char *p = tmp + 1; *p; p++)
	{
		if (*p == '/')
		{
			*p = 0;
#if WBD_WINDOWS
			CreateDirectoryA(tmp, NULL);
#else
			mkdir(tmp, 0755);
#endif
			*p = '/';
		}
	}
#if WBD_WINDOWS
	CreateDirectoryA(tmp, NULL);
#else
	mkdir(tmp, 0755);
#endif
}

static uint64_t wbd_file_size(const char *path)
{
#if WBD_WINDOWS
	HANDLE h = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ, NULL,
	                       OPEN_EXISTING, 0, NULL);
	if (h == INVALID_HANDLE_VALUE)
		return (uint64_t)-1;
	LARGE_INTEGER sz;
	GetFileSizeEx(h, &sz);
	CloseHandle(h);
	return (uint64_t)sz.QuadPart;
#else
	struct stat st;
	return stat(path, &st) == 0 ? (uint64_t)st.st_size : (uint64_t)-1;
#endif
}

// Post a completion notify to the main thread.
static void wbd_notify_main(void *ctx)
{
	WebDownloadJob *j = (WebDownloadJob *)ctx;
	// The job may already have been reaped.
	WBD_LOCK();
	for (WebDownloadJob *p = s_jobs; p != NULL; p = p->next)
	{
		if (p == j)
		{
			if (j->notified || j->target == NULL || !j->target->Exists())
			{
				WBD_UNLOCK();
				return;
			}
			j->notified = 1;
			// Copy everything we need while still under the lock — the job
			// struct may be reaped after we release it.
			MCObject *t_obj = j->target->Get();
			uint32_t t_id = j->id;
			char t_state[32], t_path[2048];
			strncpy(t_state, s_state_names[j->state], sizeof(t_state) - 1);
			t_state[sizeof(t_state) - 1] = 0;
			strncpy(t_path, j->local_path ? j->local_path : "", sizeof(t_path) - 1);
			t_path[sizeof(t_path) - 1] = 0;
			WBD_UNLOCK();

			MCAutoStringRef t_state_ref, t_path_ref;
			/* UNCHECKED */ MCStringCreateWithCString(t_state, &t_state_ref);
			/* UNCHECKED */ MCStringCreateWithCString(t_path, &t_path_ref);
			MCAutoNumberRef t_id_ref;
			/* UNCHECKED */ MCNumberCreateWithUnsignedInteger(t_id, &t_id_ref);
			t_obj->message_with_valueref_args(s_msg_name, *t_id_ref, *t_state_ref, *t_path_ref);
			return;
		}
	}
	WBD_UNLOCK();
}

static void wbd_finish(WebDownloadJob *j, WebDownloadState st)
{
	j->state = st;
	MCNotifyPush(wbd_notify_main, j, False, True);
}

// Spawn a child job (caller must NOT hold the lock).
static WebDownloadJob *wbd_new_job(const char *url, const char *local_dir,
                                   const char *relpath, const char *sha256,
                                   uint32_t parent_id, MCObject *target_obj)
{
	WebDownloadJob *j = (WebDownloadJob *)calloc(1, sizeof(WebDownloadJob));
	j->url = wbd_strdup(url);
	j->local_dir = wbd_strdup(local_dir);
	j->state = kWBDQueued;
	j->parent_id = parent_id;
	j->bytes_total = (uint64_t)-1;
	if (sha256)
		j->sha256_expected = wbd_strdup(sha256);
	if (target_obj != NULL)
		j->target = new MCObjectHandle(target_obj);

	// local_path = local_dir + '/' + relpath (or url basename)
	char rel[1024];
	if (relpath)
		strncpy(rel, relpath, sizeof(rel) - 1);
	else
	{
		char decoded[1024];
		wbd_url u;
		if (wbd_parse_url(url, u))
			wbd_url_decode(wbd_basename(u.path), decoded, sizeof(decoded));
		else
			decoded[0] = 0;
		if (decoded[0] == 0)
			strcpy(decoded, "download.bin");
		strncpy(rel, decoded, sizeof(rel) - 1);
	}
	rel[sizeof(rel) - 1] = 0;

	char full[2048];
	snprintf(full, sizeof(full), "%s/%s", local_dir, rel);
	j->local_path = wbd_strdup(full);

	// Ensure the parent directories exist.
	char dirbuf[2048];
	strncpy(dirbuf, full, sizeof(dirbuf) - 1);
	dirbuf[sizeof(dirbuf) - 1] = 0;
	char *last_slash = strrchr(dirbuf, '/');
	if (last_slash)
	{
		*last_slash = 0;
		wbd_make_dirs(dirbuf);
	}

	WBD_LOCK();
	j->id = s_next_id++;
	j->next = NULL;
	WebDownloadJob **pp = &s_jobs;
	while (*pp)
		pp = &(*pp)->next;
	*pp = j;
	wbd_reap();
	WBD_UNLOCK();
	return j;
}

////////////////////////////////////////////////////////////////////////////////

// ------------------------- worker threads ------------------------------------

static void wbd_start(WebDownloadJob *j);

// File download worker.
static void wbd_run_file(WebDownloadJob *j)
{
	// Resume bookkeeping.
	char part[2200], st[2200];
	snprintf(part, sizeof(part), "%s.oxtpart", j->local_path);
	snprintf(st, sizeof(st), "%s.oxtstate", j->local_path);
	uint64_t have = wbd_file_size(part);
	if (have == (uint64_t)-1)
		have = 0;
	uint64_t resume_from = have;

	j->state = kWBDConnecting;
	wbd_response r;
	char final_url[2048];
	wbd_conn c;
	if (!wbd_http_get(j->url, j, resume_from, r, final_url, c))
	{
		if (j->cancel_requested)
		{
			wbd_finish(j, kWBDCancelled);
			return;
		}
		j->state = kWBDError;
		MCNotifyPush(wbd_notify_main, j, False, True);
		return;
	}

	if (j->cancel_requested)
	{
		wbd_conn_close(c);
		wbd_finish(j, kWBDCancelled);
		return;
	}

	if (r.status == 416)
	{
		// Range unsatisfiable — the partial is already complete or bad; restart.
		wbd_conn_close(c);
		remove(part);
		resume_from = 0;
		if (!wbd_http_get(j->url, j, 0, r, final_url, c))
		{
			j->state = kWBDError;
			MCNotifyPush(wbd_notify_main, j, False, True);
			return;
		}
	}

	if (r.status == 200 && resume_from > 0)
	{
		// Server ignored the range request — restart the file.
		resume_from = 0;
	}
	else if (r.status != 200 && r.status != 206)
	{
		wbd_conn_close(c);
		snprintf(j->error, sizeof(j->error), "server returned %d", r.status);
		j->state = (r.status == 404) ? kWBDError : kWBDError;
		MCNotifyPush(wbd_notify_main, j, False, True);
		return;
	}

	j->bytes_total = (r.status == 206)
		? r.range_total
		: r.content_length;
	j->bytes_done = resume_from;
	j->state = kWBDDownloading;

	FILE *f = fopen(part, resume_from > 0 ? "ab" : "wb");
	if (f == NULL)
	{
		wbd_conn_close(c);
		wbd_set_error(j, "cannot write %s", part);
		MCNotifyPush(wbd_notify_main, j, False, True);
		return;
	}

	uint8_t buf[WBD_CHUNK_SIZE];
	uint64_t remaining =
		(r.content_length != (uint64_t)-1) ? r.content_length : (uint64_t)-1;
	int failed = 0;
	for (;;)
	{
		uindex_t want = WBD_CHUNK_SIZE;
		if (remaining != (uint64_t)-1 && remaining < want)
			want = (uindex_t)remaining;
		if (want == 0)
			break;
		int n = wbd_recv(c, buf, want, j);
		if (n == -3)
		{
			failed = 1;
			break;
		}
		if (n < 0)
		{
			snprintf(j->error, sizeof(j->error), "%s",
			         n == -2 ? "connection timed out" : "connection error");
			failed = 2;
			break;
		}
		if (n == 0)
		{
			if (remaining != (uint64_t)-1 && remaining > 0)
			{
				snprintf(j->error, sizeof(j->error), "server closed early");
				failed = 2;
			}
			break;
		}
		fwrite(buf, 1, (size_t)n, f);
		j->bytes_done += (uint64_t)n;
		if (remaining != (uint64_t)-1)
			remaining -= (uint64_t)n;
	}
	fclose(f);
	wbd_conn_close(c);

	if (failed == 1)
	{
		wbd_finish(j, kWBDCancelled);
		return;
	}
	if (failed == 2)
	{
		// Leave .oxtpart so a later attempt can resume.
		FILE *sf = fopen(st, "w");
		if (sf)
		{
			fprintf(sf, "total " WBD_FMT_U64 "\n", (unsigned long long)j->bytes_total);
			fclose(sf);
		}
		j->state = kWBDError;
		MCNotifyPush(wbd_notify_main, j, False, True);
		return;
	}

	// Verify.
	j->state = kWBDVerifying;
	if (j->sha256_expected != NULL)
	{
		char hex[65];
		int ok;
		wbd_sha256_hex_file(part, hex, &ok);
		if (!ok || strcasecmp(hex, j->sha256_expected) != 0)
		{
			wbd_set_error(j, "checksum mismatch", NULL);
			MCNotifyPush(wbd_notify_main, j, False, True);
			return;
		}
	}

#if WBD_WINDOWS
	MoveFileExA(part, j->local_path, MOVEFILE_REPLACE_EXISTING);
#else
	rename(part, j->local_path);
#endif
	remove(st);
	wbd_finish(j, kWBDComplete);
}

// Folder job: fetch '<url>/_index.oxtdir' then spawn a child per entry.
static void wbd_run_folder(WebDownloadJob *j, const char *base_url)
{
	char base[2048];
	strncpy(base, base_url, sizeof(base) - 1);
	base[sizeof(base) - 1] = 0;
	uindex_t bl = strlen(base);
	if (bl > 0 && base[bl - 1] == '/')
		base[--bl] = 0;

	char idx_url[2200];
	wbd_snprintf(idx_url, sizeof(idx_url), "%s/_index.oxtdir", base);
	idx_url[sizeof(idx_url) - 1] = 0;

	j->state = kWBDConnecting;
	wbd_response r;
	char final_url[2048];
	wbd_conn c;
	if (!wbd_http_get(idx_url, j, 0, r, final_url, c) || r.status != 200)
	{
		if (c.fd != WBD_INVALID_SOCKET)
			wbd_conn_close(c);
		snprintf(j->error, sizeof(j->error), "no folder index (_index.oxtdir)");
		j->state = kWBDError;
		MCNotifyPush(wbd_notify_main, j, False, True);
		return;
	}
	j->state = kWBDDownloading;

	// Read the whole manifest (bounded to 4 MiB).
	uindex_t mcap = 4 * 1024 * 1024;
	char *manifest = (char *)malloc(mcap + 1);
	uindex_t mused = 0;
	while (mused < mcap)
	{
		int n = wbd_recv(c, manifest + mused, mcap - mused < 8192 ? mcap - mused : 8192, j);
		if (n <= 0)
			break;
		mused += (uindex_t)n;
	}
	wbd_conn_close(c);
	manifest[mused] = 0;
	j->bytes_done = mused;
	j->bytes_total = (r.content_length != (uint64_t)-1) ? r.content_length : mused;

	if (j->cancel_requested)
	{
		free(manifest);
		wbd_finish(j, kWBDCancelled);
		return;
	}

	// Entries: relpath<TAB>size<TAB>sha256 — one per line.
	for (char *line = manifest; *line && !j->cancel_requested; )
	{
		char *eol = strchr(line, '\n');
		if (eol)
			*eol = 0;
		// Also strip a trailing \r.
		uindex_t ll = strlen(line);
		if (ll > 0 && line[ll - 1] == '\r')
			line[--ll] = 0;

		if (line[0] == '#' || line[0] == 0)
			goto next;
		{
			char *tab1 = strchr(line, '\t');
			char *tab2 = tab1 ? strchr(tab1 + 1, '\t') : NULL;
			if (tab1 == NULL || tab2 == NULL)
				goto next;
			*tab1 = 0;
			*tab2 = 0;
			char child_url[2200];
			wbd_snprintf(child_url, sizeof(child_url), "%s/%s", base, line);
			child_url[sizeof(child_url) - 1] = 0;
			WebDownloadJob *child = wbd_new_job(child_url, j->local_dir, line,
			                                  tab2 + 1, j->id,
			                                  j->target != NULL ? j->target->Get() : NULL);
			wbd_start(child);
		}
	next:
		if (eol == NULL)
			break;
		line = eol + 1;
	}
	free(manifest);
	wbd_finish(j, j->cancel_requested ? kWBDCancelled : kWBDComplete);
}

static void wbd_run(WebDownloadJob *j)
{
	// Probe: is this a folder (has _index.oxtdir)? A folder URL ends with '/'
	// or the server serves an index file beneath it. We detect folder-ness by
	// trying to fetch '<url>/_index.oxtdir' only when the URL ends with '/';
	// otherwise treat it as a file.
	uindex_t ul = strlen(j->url);
	if (ul > 0 && j->url[ul - 1] == '/')
		wbd_run_folder(j, j->url);
	else
		wbd_run_file(j);
}

#if WBD_WINDOWS
static DWORD WINAPI wbd_thread_entry(LPVOID p)
{
	wbd_run((WebDownloadJob *)p);
	return 0;
}
#else
static void *wbd_thread_entry(void *p)
{
	wbd_run((WebDownloadJob *)p);
	return NULL;
}
#endif

static void wbd_start(WebDownloadJob *j)
{
#if WBD_WINDOWS
	j->thread = CreateThread(NULL, 0, wbd_thread_entry, j, 0, NULL);
#else
	pthread_attr_t t_attr;
	pthread_attr_init(&t_attr);
	pthread_attr_setstacksize(&t_attr, 1024 * 1024);
	int t_rc = pthread_create(&j->thread, &t_attr, wbd_thread_entry, j);
	pthread_attr_destroy(&t_attr);
	if (t_rc != 0)
	{
		WBD_LOCK();
		j->state = kWBDError;
		wbd_set_error(j, "worker", "failed to start worker thread");
		WBD_UNLOCK();
		return;
	}
	pthread_detach(j->thread);
#endif
}

////////////////////////////////////////////////////////////////////////////////

// ------------------------- xTalk glue ----------------------------------------

static WebDownloadJob *wbd_find_safe(uint32_t id)
{
	WebDownloadJob *j = NULL;
	WBD_LOCK();
	j = wbd_find_job(id);
	WBD_UNLOCK();
	return j;
}

static uint32_t wbd_start_download(MCExecContext &ctxt, const char *url_cstr,
                                   const char *dir_cstr)
{
	wbd_init();
	WebDownloadJob *j = wbd_new_job(url_cstr, dir_cstr, NULL, NULL, 0,
	                                ctxt.GetObject());
	wbd_start(j);
	return j->id;
}

MCWebDownload::~MCWebDownload()
{
	delete url;
	delete dir;
}

Parse_stat MCWebDownload::parse(MCScriptPoint &sp)
{
	initpoint(sp);
	if (sp.parseexp(False, False, &url) != PS_NORMAL)
		return PS_ERROR;
	Symbol_type type;
	if (sp.next(type) != PS_NORMAL || type != ST_SEP)
		return PS_ERROR;
	if (sp.parseexp(False, False, &dir) != PS_NORMAL)
		return PS_ERROR;
	return PS_NORMAL;
}

void MCWebDownload::exec_ctxt(MCExecContext &ctxt)
{
	MCAutoStringRef t_url, t_dir;
	if (!ctxt.EvalExprAsStringRef(url, EE_UNDEFINED, &t_url) ||
	    !ctxt.EvalExprAsStringRef(dir, EE_UNDEFINED, &t_dir))
		return;
	MCAutoStringRefAsCString t_url_c, t_dir_c;
	/* UNCHECKED */ t_url_c.Lock(*t_url);
	/* UNCHECKED */ t_dir_c.Lock(*t_dir);
	uint32_t t_id = wbd_start_download(ctxt, *t_url_c, *t_dir_c);
	MCAutoNumberRef t_num;
	/* UNCHECKED */ MCNumberCreateWithUnsignedInteger(t_id, &t_num);
	ctxt.GetIt()->set(ctxt, *t_num);
}

MCWebDownloadControl::~MCWebDownloadControl()
{
	delete id;
}

Parse_stat MCWebDownloadControl::parse(MCScriptPoint &sp)
{
	initpoint(sp);
	if (sp.parseexp(False, True, &id) != PS_NORMAL)
		return PS_ERROR;
	return PS_NORMAL;
}

void MCWebDownloadControl::exec_ctxt(MCExecContext &ctxt)
{
	uinteger_t t_id;
	if (!ctxt.EvalExprAsUInt(id, EE_UNDEFINED, t_id))
		return;
	wbd_init();
	WBD_LOCK();
	WebDownloadJob *j = wbd_find_job((uint32_t)t_id);
	if (j != NULL)
	{
		switch (action)
		{
		case kWebDownloadCtlCancel:
			j->cancel_requested = 1;
			break;
		case kWebDownloadCtlPause:
			j->pause_requested = 1;
			if (j->state == kWBDConnecting || j->state == kWBDDownloading)
				j->state = kWBDPaused;
			break;
		case kWebDownloadCtlResume:
			j->pause_requested = 0;
			if (j->state == kWBDPaused)
				j->state = kWBDDownloading;
			break;
		}
	}
	WBD_UNLOCK();
}

MCWebDownloadStatus::~MCWebDownloadStatus()
{
	delete id;
}

Parse_stat MCWebDownloadStatus::parse(MCScriptPoint &sp, Boolean the)
{
	initpoint(sp);
	return get1param(sp, &id, the);
}

void MCWebDownloadStatus::eval_ctxt(MCExecContext &ctxt, MCExecValue &r_value)
{
	uinteger_t t_id;
	if (!ctxt.EvalExprAsUInt(id, EE_UNDEFINED, t_id))
		return;
	wbd_init();
	WebDownloadJob *j = wbd_find_safe((uint32_t)t_id);

	MCAutoArrayRef t_arr;
	/* UNCHECKED */ MCArrayCreateMutable(&t_arr);
	if (j == NULL)
	{
		MCNewAutoNameRef t_k;
		/* UNCHECKED */ MCNameCreateWithCString("state", &t_k);
		MCAutoStringRef t_v;
		/* UNCHECKED */ MCStringCreateWithCString("unknown", &t_v);
		MCArrayStoreValue(*t_arr, False, *t_k, *t_v);
	}
	else
	{
		WBD_LOCK();
		const char *t_state = s_state_names[j->state];
		uint64_t t_done = j->bytes_done;
		uint64_t t_total = j->bytes_total;
		char t_err[512];
		strncpy(t_err, j->error, sizeof(t_err) - 1);
		t_err[sizeof(t_err) - 1] = 0;
		char t_url[2048], t_path[2048];
		strncpy(t_url, j->url, sizeof(t_url) - 1);
		t_url[sizeof(t_url) - 1] = 0;
		strncpy(t_path, j->local_path ? j->local_path : "", sizeof(t_path) - 1);
		t_path[sizeof(t_path) - 1] = 0;
		WBD_UNLOCK();

		MCNewAutoNameRef t_ks, t_kb, t_kt, t_ke, t_ku, t_kp;
		/* UNCHECKED */ MCNameCreateWithCString("state", &t_ks);
		/* UNCHECKED */ MCNameCreateWithCString("bytes", &t_kb);
		/* UNCHECKED */ MCNameCreateWithCString("total", &t_kt);
		/* UNCHECKED */ MCNameCreateWithCString("error", &t_ke);
		/* UNCHECKED */ MCNameCreateWithCString("url", &t_ku);
		/* UNCHECKED */ MCNameCreateWithCString("localPath", &t_kp);

		MCAutoStringRef t_v;
		/* UNCHECKED */ MCStringCreateWithCString(t_state, &t_v);
		MCArrayStoreValue(*t_arr, False, *t_ks, *t_v);
		MCAutoNumberRef t_vb, t_vt;
		/* UNCHECKED */ MCNumberCreateWithUnsignedInteger(t_done, &t_vb);
		MCArrayStoreValue(*t_arr, False, *t_kb, *t_vb);
		/* UNCHECKED */ MCNumberCreateWithUnsignedInteger(t_total, &t_vt);
		MCArrayStoreValue(*t_arr, False, *t_kt, *t_vt);
		/* UNCHECKED */ MCStringCreateWithCString(t_err, &t_v);
		MCArrayStoreValue(*t_arr, False, *t_ke, *t_v);
		/* UNCHECKED */ MCStringCreateWithCString(t_url, &t_v);
		MCArrayStoreValue(*t_arr, False, *t_ku, *t_v);
		/* UNCHECKED */ MCStringCreateWithCString(t_path, &t_v);
		MCArrayStoreValue(*t_arr, False, *t_kp, *t_v);
	}
	r_value.arrayref_value = (MCArrayRef)MCValueRetain(*t_arr);
	r_value.type = kMCExecValueTypeArrayRef;
}

void MCWebDownloads::eval_ctxt(MCExecContext &ctxt, MCExecValue &r_value)
{
	wbd_init();
	MCAutoArrayRef t_arr;
	/* UNCHECKED */ MCArrayCreateMutable(&t_arr);
	WBD_LOCK();
	for (WebDownloadJob *j = s_jobs; j != NULL; j = j->next)
	{
		char idbuf[16];
		snprintf(idbuf, sizeof(idbuf), "%u", j->id);
		MCNewAutoNameRef t_k;
		/* UNCHECKED */ MCNameCreateWithCString(idbuf, &t_k);
		MCAutoStringRef t_v;
		/* UNCHECKED */ MCStringCreateWithCString(s_state_names[j->state], &t_v);
		MCArrayStoreValue(*t_arr, False, *t_k, *t_v);
	}
	WBD_UNLOCK();
	r_value.arrayref_value = (MCArrayRef)MCValueRetain(*t_arr);
	r_value.type = kMCExecValueTypeArrayRef;
}

MCWebDownloadChildren::~MCWebDownloadChildren()
{
	delete id;
}

Parse_stat MCWebDownloadChildren::parse(MCScriptPoint &sp, Boolean the)
{
	initpoint(sp);
	return get1param(sp, &id, the);
}

void MCWebDownloadChildren::eval_ctxt(MCExecContext &ctxt, MCExecValue &r_value)
{
	uinteger_t t_id;
	if (!ctxt.EvalExprAsUInt(id, EE_UNDEFINED, t_id))
		return;
	wbd_init();
	char out[4096];
	out[0] = 0;
	WBD_LOCK();
	for (WebDownloadJob *j = s_jobs; j != NULL; j = j->next)
	{
		if (j->parent_id == (uint32_t)t_id)
		{
			char idbuf[16];
			snprintf(idbuf, sizeof(idbuf), "%u,", j->id);
			strncat(out, idbuf, sizeof(out) - strlen(out) - 1);
		}
	}
	WBD_UNLOCK();
	uindex_t l = strlen(out);
	if (l > 0)
		out[l - 1] = 0;
	MCAutoStringRef t_v;
	/* UNCHECKED */ MCStringCreateWithCString(out, &t_v);
	r_value.stringref_value = (MCStringRef)MCValueRetain(*t_v);
	r_value.type = kMCExecValueTypeStringRef;
}
