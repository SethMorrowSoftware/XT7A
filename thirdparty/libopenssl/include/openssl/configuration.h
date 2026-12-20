/*
 * XT7-A: OpenSSL writes configuration.h for one platform when it is
 * built; the rest of its headers are the same everywhere. This picks
 * the configuration of the platform being compiled, from the
 * configuration-<platform>.h files tools/build_prebuilts.py saved.
 */
#ifndef XT7A_OPENSSL_CONFIGURATION_DISPATCH
# define XT7A_OPENSSL_CONFIGURATION_DISPATCH
# if defined(_WIN64)
#  include "configuration-win32-x64.h"
# elif defined(_WIN32)
#  include "configuration-win32-x86.h"
# elif defined(__APPLE__) && (defined(__arm64__) || defined(__aarch64__))
#  include "configuration-mac-arm64.h"
# elif defined(__APPLE__) && defined(__x86_64__)
#  include "configuration-mac-x86_64.h"
# elif defined(__x86_64__)
#  include "configuration-linux-x86_64.h"
# elif defined(__aarch64__)
#  include "configuration-linux-arm64.h"
# elif defined(__i386__)
#  include "configuration-linux-x86.h"
# elif defined(__arm__)
#  include "configuration-linux-arm.h"
# else
#  error "No OpenSSL 3 configuration for this platform: build one with tools/build_prebuilts.py"
# endif
#endif
