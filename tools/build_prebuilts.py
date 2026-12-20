#!/usr/bin/env python3
"""Build the prebuilt OpenSSL and curl libraries from their official sources.

OXT Lite 7 linked OpenSSL 1.1.1, which no longer gets security fixes, and
curl 7.88. This script builds OpenSSL 3.5 (the long-term support release)
and curl 8 for one platform, from the sources named and checksummed in
prebuilt/versions/sources, laid out the way prebuilt/libopenssl.gyp and
prebuilt/libcurl.gyp link them:

    python3 tools/build_prebuilts.py build <platform> <out-folder>
    python3 tools/build_prebuilts.py assemble <old-prebuilt> <out> <built>...

Platforms: linux-x86_64, linux-arm64 (natively), linux-x86 (gcc -m32),
linux-arm (the arm-linux-gnueabihf cross compiler), mac (x86_64 and arm64,
joined by lipo), win32-x64 and win32-x86 (in a Visual Studio developer
prompt of that architecture, with Perl, NASM and CMake on PATH),
freebsd-x86_64 (clang-18 and lld-18 on Linux, against the FreeBSD sysroot
prebuilt/fetch-freebsd-sysroot.sh makes, or $FREEBSD_SYSROOT) and
haiku-x86_64 (Haiku's cross compiler on Linux, from $HAIKU_CROSS_DIR: its
cross-tools-x86_64 and sysroot folders, as tools/build-haiku.sh sets up).

The options are OXT-Beyond's (its prebuilt/scripts/build-openssl.sh and
build-curl.sh): static libraries, the legacy provider compiled into
libcrypto (encrypt still offers Blowfish, DES, RC2, RC4 and CAST), and curl
with HTTP(S) and FTP(S) only. macOS uses the system's libcurl, as before,
so only OpenSSL is built there.

"assemble" lays the new libraries over an unpacked copy of the previous
prebuilt release (ICU is kept as it was), removes the OpenSSL and curl
files they replace, and writes the shared include/openssl, whose
configuration.h picks the configuration of the platform being compiled
(the headers are otherwise the same everywhere). tools/prebuilts.py pack
then makes the release assets.
"""

import hashlib
import os
import re
import shutil
import subprocess
import sys
import tarfile
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCES = os.path.join(ROOT, 'prebuilt', 'versions', 'sources')

# As OXT-Beyond's build-openssl.sh. no-threads and no-async are left out on
# Windows, which has both built in (as OXT-Beyond's Windows build).
OPENSSL_OPTIONS = ['no-shared', 'no-module', 'no-apps', 'no-tests',
                   'no-docs', 'no-rc5']
OPENSSL_UNIX_OPTIONS = ['no-threads', 'no-async', '--libdir=lib']

# As OXT-Beyond's build-curl.sh: HTTP(S) and FTP(S) over OpenSSL, nothing
# else (the server engine's put and post, srvspec.cpp).
CURL_CONFIGURE = [
    '--disable-debug', '--enable-http', '--enable-ftp', '--disable-file',
    '--disable-ldap', '--disable-ldaps', '--disable-rtsp', '--disable-dict',
    '--disable-telnet', '--disable-tftp', '--disable-pop3', '--disable-imap',
    '--disable-smtp', '--disable-gopher', '--disable-mqtt', '--disable-smb',
    '--disable-manual', '--disable-docs', '--enable-shared=no',
    '--disable-sspi', '--disable-crypto-auth', '--disable-cookies',
    '--without-gnutls', '--without-mbedtls', '--without-wolfssl',
    '--without-rustls', '--without-libssh2', '--without-libssh',
    '--without-librtmp', '--without-libidn2', '--with-pic',
    '--without-nghttp2', '--without-nghttp3', '--without-ngtcp2',
    '--without-libpsl', '--without-brotli', '--without-zstd', '--without-zlib',
]
CURL_CMAKE = [
    '-DBUILD_SHARED_LIBS=OFF', '-DBUILD_STATIC_LIBS=ON', '-DCURL_STATIC_CRT=ON',
    '-DBUILD_CURL_EXE=OFF', '-DBUILD_TESTING=OFF', '-DBUILD_EXAMPLES=OFF',
    '-DBUILD_LIBCURL_DOCS=OFF', '-DBUILD_MISC_DOCS=OFF',
    '-DENABLE_CURL_MANUAL=OFF', '-DCURL_USE_OPENSSL=ON',
    '-DCURL_USE_SCHANNEL=OFF', '-DCURL_WINDOWS_SSPI=OFF',
    '-DOPENSSL_USE_STATIC_LIBS=ON', '-DOPENSSL_MSVC_STATIC_RT=ON',
    '-DUSE_WIN32_IDN=OFF', '-DUSE_LIBIDN2=OFF', '-DCURL_USE_LIBPSL=OFF',
    '-DCURL_USE_LIBSSH2=OFF', '-DCURL_USE_LIBSSH=OFF', '-DCURL_ZLIB=OFF',
    '-DCURL_BROTLI=OFF', '-DCURL_ZSTD=OFF', '-DUSE_NGHTTP2=OFF',
    '-DENABLE_UNICODE=OFF', '-DCURL_DISABLE_LDAP=ON', '-DCURL_DISABLE_LDAPS=ON',
    '-DCURL_DISABLE_RTSP=ON', '-DCURL_DISABLE_DICT=ON',
    '-DCURL_DISABLE_TELNET=ON', '-DCURL_DISABLE_TFTP=ON',
    '-DCURL_DISABLE_POP3=ON', '-DCURL_DISABLE_IMAP=ON',
    '-DCURL_DISABLE_SMTP=ON', '-DCURL_DISABLE_GOPHER=ON',
    '-DCURL_DISABLE_MQTT=ON', '-DCURL_DISABLE_SMB=ON',
    '-DCURL_DISABLE_FILE=ON', '-DCURL_DISABLE_COOKIES=ON',
]

# platform -> how to build it. 'folder' is the one under prebuilt/lib;
# 'arches' is a list of (OpenSSL target, extra Configure arguments,
# curl's environment, curl's configure --host) to build and lipo together (mac only).
TARGETS = {
    'linux-x86_64': {'folder': 'linux/x86_64', 'kind': 'unix',
                     'arches': [('linux-x86_64', [], {}, None)]},
    'linux-arm64': {'folder': 'linux/arm64', 'kind': 'unix',
                    'arches': [('linux-aarch64', [], {}, None)]},
    'linux-x86': {'folder': 'linux/x86', 'kind': 'unix',
                  'arches': [('linux-x86', ['-m32'], {'CC': 'gcc -m32'},
                              'i686-linux-gnu')]},
    'linux-arm': {'folder': 'linux/arm', 'kind': 'unix',
                  'arches': [('linux-armv4',
                              ['--cross-compile-prefix=arm-linux-gnueabihf-'],
                              {'CC': 'arm-linux-gnueabihf-gcc'},
                              'arm-linux-gnueabihf')]},
    # config/mac.gypi: 10.15, and 11.0 for arm64
    'mac': {'folder': 'mac', 'kind': 'mac', 'curl': False,
            'arches': [('darwin64-x86_64-cc', ['-mmacosx-version-min=10.15'],
                        {}, None),
                       ('darwin64-arm64-cc', ['-mmacosx-version-min=11.0'],
                        {}, None)]},
    'win32-x64': {'folder': 'win32/x64', 'kind': 'win',
                  'arches': [('VC-WIN64A', [], {}, None)]},
    'win32-x86': {'folder': 'win32/x86', 'kind': 'win',
                  'arches': [('VC-WIN32', [], {}, None)]},
    # Cross-compiled on Linux. {freebsd_sysroot}, {haiku_tools} and
    # {haiku_sysroot} are filled in by cross_paths() when the build runs.
    'freebsd-x86_64': {'folder': 'freebsd/x86_64', 'kind': 'unix',
                       'arches': [('BSD-x86_64',
                                   ['CC=clang-18', 'AR=llvm-ar-18',
                                    'RANLIB=llvm-ranlib-18',
                                    '--target=x86_64-unknown-freebsd14',
                                    '--sysroot={freebsd_sysroot}'],
                                   {'CC': 'clang-18 --target=x86_64-unknown-freebsd14'
                                          ' --sysroot={freebsd_sysroot}',
                                    'AR': 'llvm-ar-18', 'RANLIB': 'llvm-ranlib-18',
                                    'LDFLAGS': '-fuse-ld=lld-18'},
                                   'x86_64-unknown-freebsd14')]},
    'haiku-x86_64': {'folder': 'haiku/x86_64', 'kind': 'unix',
                     'arches': [('haiku-x86_64',
                                 ['CC=gcc',
                                  '--cross-compile-prefix={haiku_tools}/bin/x86_64-unknown-haiku-',
                                  '--sysroot={haiku_sysroot}'],
                                 {'CC': '{haiku_tools}/bin/x86_64-unknown-haiku-gcc'
                                        ' --sysroot={haiku_sysroot}',
                                  'AR': '{haiku_tools}/bin/x86_64-unknown-haiku-ar',
                                  'RANLIB': '{haiku_tools}/bin/x86_64-unknown-haiku-ranlib'},
                                 'x86_64-unknown-haiku')]},
}

# The names the gyp files link, per kind
OUTPUT_NAMES = {
    'unix': {'libcrypto.a': 'libcustomcrypto.a', 'libssl.a': 'libcustomssl.a'},
    'mac': {'libcrypto.a': 'libcustomcrypto.a', 'libssl.a': 'libcustomssl.a'},
    'win': {'libcrypto.lib': 'libeay32.lib', 'libssl.lib': 'ssleay32.lib'},
}

# Every OpenSSL or curl file a previous release may hold in a lib folder;
# assemble removes them before laying the new ones in.
REPLACED = {
    'libcustomcrypto.a', 'libcustomssl.a', 'libcrypto.a', 'libssl.a',
    'libcurl.a', 'libeay32.lib', 'ssleay32.lib', 'libcustomcrypto.lib',
    'libcustomssl.lib', 'libcrypto.lib', 'libssl.lib', 'libcurl_a.lib',
    # Made by the build from ssl.stubs since OpenSSL 3 (util/stubs_to_def.pl)
    'revsecurity.def',
}

# Which configuration-<platform>.h a compiler takes, first match wins.
CONFIG_DISPATCH = [
    ('defined(_WIN64)', 'win32-x64'),
    ('defined(_WIN32)', 'win32-x86'),
    ('defined(__APPLE__) && (defined(__arm64__) || defined(__aarch64__))', 'mac-arm64'),
    ('defined(__APPLE__) && defined(__x86_64__)', 'mac-x86_64'),
    ('defined(__FreeBSD__) && defined(__x86_64__)', 'freebsd-x86_64'),
    ('defined(__HAIKU__) && defined(__x86_64__)', 'haiku-x86_64'),
    ('defined(__x86_64__)', 'linux-x86_64'),
    ('defined(__aarch64__)', 'linux-arm64'),
    ('defined(__i386__)', 'linux-x86'),
    ('defined(__arm__)', 'linux-arm'),
]


def cross_paths(environ=None):
    """The folders the cross-compiled targets name: {freebsd_sysroot},
    {haiku_tools} and {haiku_sysroot}."""
    environ = os.environ if environ is None else environ
    haiku = environ.get('HAIKU_CROSS_DIR') or os.path.join(
        ROOT, 'prebuilt', 'haiku-additional-support', 'haiku-cross')
    return {
        'freebsd_sysroot': environ.get('FREEBSD_SYSROOT') or os.path.join(
            ROOT, 'thirdparty', 'BSD', 'freebsd-sysroot'),
        'haiku_tools': os.path.join(haiku, 'cross-tools-x86_64'),
        'haiku_sysroot': environ.get('HAIKU_SYSROOT') or os.path.join(haiku, 'sysroot'),
    }


def fill(value, paths):
    """A target's arguments or environment with the cross paths filled in."""
    if isinstance(value, str):
        return value.format(**paths)
    if isinstance(value, list):
        return [fill(v, paths) for v in value]
    if isinstance(value, dict):
        return {k: fill(v, paths) for k, v in value.items()}
    return value


def log(msg):
    print('build_prebuilts: ' + msg, flush=True)


def read_sources(path=SOURCES):
    """Return {name: (version, url, sha256)}."""
    sources = {}
    with open(path, encoding='utf-8') as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith('#'):
                continue
            parts = line.split()
            if (len(parts) != 4 or not re.fullmatch(r'[0-9a-f]{64}', parts[3])
                    or not parts[2].startswith('https://')):
                raise SystemExit('%s: cannot read the line %r' % (path, line))
            sources[parts[0]] = (parts[1], parts[2], parts[3])
    return sources


def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for block in iter(lambda: f.read(1 << 20), b''):
            h.update(block)
    return h.hexdigest()


def fetch_source(name, work, sources=None, urlopen=urllib.request.urlopen):
    """Download a source tarball (once) and refuse it unless it matches."""
    version, url, expected = (sources or read_sources())[name]
    downloads = os.path.join(work, 'downloads')
    os.makedirs(downloads, exist_ok=True)
    path = os.path.join(downloads, url.rsplit('/', 1)[-1])
    if not (os.path.exists(path) and sha256(path) == expected):
        log('downloading ' + url)
        part = path + '.part'
        with urlopen(url) as response, open(part, 'wb') as out:
            shutil.copyfileobj(response, out)
        os.replace(part, path)
    got = sha256(path)
    if got != expected:
        os.remove(path)
        raise SystemExit('%s: SHA-256 %s, expected %s; refused' % (url, got, expected))
    return path


def unpack(archive, dest):
    """Unpack a source tarball into dest (fresh), refusing unsafe members."""
    if os.path.exists(dest):
        shutil.rmtree(dest)
    os.makedirs(dest)
    with tarfile.open(archive) as tar:
        for member in tar.getmembers():
            target = os.path.realpath(os.path.join(dest, member.name))
            if not (target + os.sep).startswith(os.path.realpath(dest) + os.sep) \
                    or member.issym() and os.path.isabs(member.linkname) \
                    or member.isdev():
                raise SystemExit('%s: unsafe member %s' % (archive, member.name))
        tar.extractall(dest)
    entries = os.listdir(dest)
    if len(entries) != 1:
        raise SystemExit('%s: expected one top folder' % archive)
    return os.path.join(dest, entries[0])


def run(cmd, cwd, env=None):
    log('%s$ %s' % (cwd, ' '.join(cmd)))
    full = dict(os.environ)
    full.update(env or {})
    subprocess.run(cmd, cwd=cwd, env=full, check=True)


def jobs():
    return str(os.cpu_count() or 2)


def build_openssl_unix(src, install, target, extra, env):
    run(['./Configure', target] + OPENSSL_OPTIONS + OPENSSL_UNIX_OPTIONS +
        ['--prefix=' + install] + extra, src, env)
    run(['make', '-j' + jobs()], src, env)
    run(['make', 'install_sw'], src, env)


def build_openssl_win(src, install, target):
    run(['perl', 'Configure', target] + OPENSSL_OPTIONS +
        ['--prefix=' + install, '--openssldir=' + os.path.join(install, 'ssl')], src)
    run(['nmake', '/nologo'], src)
    run(['nmake', '/nologo', 'install_sw'], src)


def build_curl_unix(src, install, openssl, host, env):
    cmd = ['./configure'] + CURL_CONFIGURE + [
        '--prefix=' + install, '--with-openssl=' + openssl]
    if host:
        cmd.append('--host=' + host)
    run(cmd, src, env)
    run(['make', '-j' + jobs()], src, env)
    run(['make', 'install'], src, env)


def build_curl_win(src, build, install, openssl):
    run(['cmake', '-S', src, '-B', build, '-G', 'NMake Makefiles',
         '-DCMAKE_BUILD_TYPE=Release', '-DCMAKE_INSTALL_PREFIX=' + install,
         '-DOPENSSL_ROOT_DIR=' + openssl,
         '-DOPENSSL_INCLUDE_DIR=' + os.path.join(openssl, 'include'),
         '-DOPENSSL_CRYPTO_LIBRARY=' + os.path.join(openssl, 'lib', 'libcrypto.lib'),
         '-DOPENSSL_SSL_LIBRARY=' + os.path.join(openssl, 'lib', 'libssl.lib')]
        + CURL_CMAKE, src)
    run(['cmake', '--build', build], src)
    run(['cmake', '--install', build], src)


def build(platform, out, work):
    if platform not in TARGETS:
        raise SystemExit('unknown platform %s (one of %s)' % (platform, ', '.join(TARGETS)))
    spec = TARGETS[platform]
    kind = spec['kind']
    work = os.path.abspath(work)
    out = os.path.abspath(out)
    openssl_tgz = fetch_source('openssl', work)
    curl_tgz = fetch_source('curl', work) if spec.get('curl', True) else None
    lib_out = os.path.join(out, 'lib', *spec['folder'].split('/'))
    os.makedirs(lib_out, exist_ok=True)

    installs = []
    paths = cross_paths()
    for target, extra, env, host in spec['arches']:
        extra, env = fill(extra, paths), fill(env, paths)
        tag = '%s-%s' % (platform, target)
        install = os.path.join(work, 'install', tag)
        if os.path.exists(install):
            shutil.rmtree(install)
        src = unpack(openssl_tgz, os.path.join(work, 'src', 'openssl-' + tag))
        if kind == 'win':
            build_openssl_win(src, install, target)
        else:
            # env is curl's: OpenSSL takes its compiler from extra (a
            # cross prefix would be added to a CC given here too)
            build_openssl_unix(src, install, target, extra, {})
        if curl_tgz:
            csrc = unpack(curl_tgz, os.path.join(work, 'src', 'curl-' + tag))
            if kind == 'win':
                build_curl_win(csrc, os.path.join(work, 'build', 'curl-' + tag),
                               install, install)
            else:
                build_curl_unix(csrc, install, install, host, env)
        installs.append((target, install))

    names = OUTPUT_NAMES[kind]
    for built, name in names.items():
        parts = [os.path.join(i, 'lib', built) for _, i in installs]
        if len(parts) > 1:
            run(['lipo', '-create'] + parts + ['-output', os.path.join(lib_out, name)], work)
        else:
            shutil.copyfile(parts[0], os.path.join(lib_out, name))
    if curl_tgz:
        lib = os.path.join(installs[0][1], 'lib')
        found = [n for n in os.listdir(lib) if re.fullmatch(r'libcurl.*\.(a|lib)', n)]
        if len(found) != 1:
            raise SystemExit('expected one curl library in %s, found %s' % (lib, found))
        shutil.copyfile(os.path.join(lib, found[0]),
                        os.path.join(lib_out, 'libcurl_a.lib' if kind == 'win' else 'libcurl.a'))

    # Headers: the platform's configuration.h under its own name, so that
    # assemble can put every platform's side by side.
    inc = os.path.join(out, 'include')
    for target, install in installs:
        dest = os.path.join(inc, 'openssl')
        if os.path.exists(dest):
            shutil.rmtree(dest)
        _copy_headers(os.path.join(install, 'include', 'openssl'), dest)
        conf_name = platform
        if kind == 'mac':
            conf_name = 'mac-' + ('arm64' if 'arm64' in target else 'x86_64')
        os.replace(os.path.join(dest, 'configuration.h'),
                   os.path.join(inc, 'configuration-%s.h' % conf_name))
    if curl_tgz:
        dest = os.path.join(inc, 'curl')
        if os.path.exists(dest):
            shutil.rmtree(dest)
        _copy_headers(os.path.join(installs[0][1], 'include', 'curl'), dest)
    log('done: ' + out)


def configuration_dispatch(available):
    """configuration.h: include the configuration of the platform being built."""
    lines = [
        '/*',
        ' * XT7-A: OpenSSL writes configuration.h for one platform when it is',
        ' * built; the rest of its headers are the same everywhere. This picks',
        ' * the configuration of the platform being compiled, from the',
        ' * configuration-<platform>.h files tools/build_prebuilts.py saved.',
        ' */',
        '#ifndef XT7A_OPENSSL_CONFIGURATION_DISPATCH',
        '# define XT7A_OPENSSL_CONFIGURATION_DISPATCH',
    ]
    first = True
    for cond, name in CONFIG_DISPATCH:
        if name not in available:
            continue
        lines.append('# %s %s' % ('if' if first else 'elif', cond))
        lines.append('#  include "configuration-%s.h"' % name)
        first = False
    if first:
        raise SystemExit('no OpenSSL configuration to dispatch to')
    lines.append('# else')
    lines.append('#  error "No OpenSSL 3 configuration for this platform: build one with tools/build_prebuilts.py"')
    lines.append('# endif')
    lines.append('#endif')
    return '\n'.join(lines) + '\n'


def _header_text(data):
    """A header's bytes as every platform should have them: LF line ends, and
    the generated-from note as the Unix builds write it (the Windows builds
    say "makefile" and write the path with \\)."""
    data = data.replace(b'\r\n', b'\n')
    return re.sub(rb'Generated by \S+ from (\S+)',
                  lambda m: b'Generated by Makefile from ' + m.group(1).replace(b'\\', b'/'), data)


def _first_difference(a, b, rel):
    """The first line where two copies of a header differ, for the log."""
    try:
        with open(os.path.join(a, rel), 'rb') as x, open(os.path.join(b, rel), 'rb') as y:
            la = _header_text(x.read()).split(b'\n')
            lb = _header_text(y.read()).split(b'\n')
    except OSError as e:
        return '  %s: %s' % (rel, e)
    for i, (p, q) in enumerate(zip(la, lb)):
        if p != q:
            return '  %s line %d:\n    %r\n    %r' % (rel, i + 1, p, q)
    return '  %s: %d lines against %d' % (rel, len(la), len(lb))


def _copy_headers(src, dest):
    """Copy a header folder with LF line ends, leaving out OpenVMS's own files.

    The Windows builds write some generated headers with CRLF; the headers
    are otherwise the same on every platform, and assemble checks that."""
    for d, _, names in os.walk(src):
        rel = os.path.relpath(d, src)
        os.makedirs(os.path.join(dest, rel), exist_ok=True)
        for n in names:
            if n.startswith('__DECC_'):
                continue
            with open(os.path.join(d, n), 'rb') as f:
                data = _header_text(f.read())
            with open(os.path.join(dest, rel, n), 'wb') as f:
                f.write(data)


def _same_tree(a, b):
    """Relative paths whose contents differ (or exist on one side only)."""
    def files(root):
        found = {}
        for d, _, names in os.walk(root):
            for n in names:
                if n.startswith('__DECC_'):
                    continue
                p = os.path.join(d, n)
                found[os.path.relpath(p, root).replace(os.sep, '/')] = p
        return found
    fa, fb = files(a), files(b)
    diff = sorted(set(fa) ^ set(fb))
    for rel in set(fa) & set(fb):
        with open(fa[rel], 'rb') as x, open(fb[rel], 'rb') as y:
            if _header_text(x.read()) != _header_text(y.read()):
                diff.append(rel)
    return sorted(diff)


def assemble(old, out, built):
    """Lay the built libraries over a copy of the previous prebuilt folder."""
    if os.path.exists(out):
        raise SystemExit('%s exists; refusing to overwrite' % out)
    shutil.copytree(old, out)
    headers = None
    configs = {}
    curl = None
    for b in built:
        lib = os.path.join(b, 'lib')
        for d, _, names in os.walk(lib):
            if not names:
                continue
            rel = os.path.relpath(d, lib)
            dest = os.path.join(out, 'lib', rel)
            os.makedirs(dest, exist_ok=True)
            for n in os.listdir(dest):
                if n in REPLACED:
                    os.remove(os.path.join(dest, n))
            for n in names:
                shutil.copyfile(os.path.join(d, n), os.path.join(dest, n))
        inc = os.path.join(b, 'include')
        for n in os.listdir(inc):
            m = re.fullmatch(r'configuration-(.+)\.h', n)
            if m:
                configs[m.group(1)] = os.path.join(inc, n)
        if headers is None:
            headers = os.path.join(inc, 'openssl')
        else:
            diff = _same_tree(headers, os.path.join(inc, 'openssl'))
            if diff:
                raise SystemExit('OpenSSL headers differ between builds: %s\n%s'
                                 % (diff[:10], _first_difference(headers, os.path.join(inc, 'openssl'), diff[0])))
        if os.path.isdir(os.path.join(inc, 'curl')):
            if curl is None:
                curl = os.path.join(inc, 'curl')
            elif _same_tree(curl, os.path.join(inc, 'curl')):
                raise SystemExit('curl headers differ between builds')
    if headers is None:
        raise SystemExit('nothing built to assemble')
    write_headers(headers, configs, os.path.join(out, 'include', 'openssl'))
    if curl:
        dest = os.path.join(out, 'include', 'curl')
        if os.path.exists(dest):
            shutil.rmtree(dest)
        _copy_headers(curl, dest)


def write_headers(headers, configs, dest):
    """Write include/openssl: the shared headers plus every configuration."""
    if os.path.exists(dest):
        shutil.rmtree(dest)
    _copy_headers(headers, dest)
    for name, path in configs.items():
        shutil.copyfile(path, os.path.join(dest, 'configuration-%s.h' % name))
    with open(os.path.join(dest, 'configuration.h'), 'w', newline='\n') as f:
        f.write(configuration_dispatch(configs))


def main(argv):
    if len(argv) == 4 and argv[1] == 'build':
        build(argv[2], argv[3], os.path.join(os.path.abspath(argv[3]), '..', 'work-' + argv[2]))
        return
    if len(argv) >= 5 and argv[1] == 'assemble':
        assemble(argv[2], argv[3], argv[4:])
        return
    print(__doc__)
    raise SystemExit(2)


if __name__ == '__main__':
    main(sys.argv)
