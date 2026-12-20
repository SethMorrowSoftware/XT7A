#!/usr/bin/env python3
"""Set up what the Haiku x86_64 build cross-compiles with, on Linux x86_64.

    python3 tools/haiku_sysroot.py [<folder>]

The folder defaults to prebuilt/haiku-additional-support/haiku-cross, where
tools/build-haiku.sh, tools/build_prebuilts.py and config/haiku.gypi look
(or set HAIKU_CROSS_DIR to another). It gets:

  cross-tools-x86_64/  Haiku's cross compiler (GCC 13) for Linux, from
                       github.com/haiku/haiku-toolchains-ubuntu;
  hosttools/           Haiku's host tools, for its "package" program;
  sysroot/             Haiku R1/beta5's system headers and libraries, and
                       the HaikuPorts libraries the engine includes or links
                       (iconv, Xlibe, Pango, Cairo, GLib, GdkPixbuf,
                       FreeType, Fontconfig, HarfBuzz), laid out as
                       /boot/system (where the compiler looks), with
                       sysroot/develop and sysroot/lib pointing there.

The two tool archives are checked against the SHA-256 written below; every
package against the checksum its repository lists for it. A folder already
set up keeps what it has and gets only what it lacks; delete it to set it up
again.
"""

import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_DEST = os.path.join(ROOT, 'prebuilt', 'haiku-additional-support', 'haiku-cross')

TOOLCHAINS = 'https://github.com/haiku/haiku-toolchains-ubuntu/releases/download/'
# (folder, url, sha256). GCC 13: Haiku R1/beta5's headers refuse GCC 15.
TOOLS = [
    ('cross-tools-x86_64',
     TOOLCHAINS + 'buildtools-x86_64-btrev43227/x86_64-linux-buildtools-x86_64-btrev43227.zip',
     '1e450bf74f37fe0b2652cad99287b111239135f56a52b5b45ce68aa7d2cc6262'),
    ('hosttools',
     TOOLCHAINS + 'hosttools-hrev60523/x86_64-linux-hosttools-hrev60523.zip',
     'b4cac64834d75be1a3fc45d0024ccc86a93211dd087ce1feafd9fc8a682aca3e'),
]

# (repository, packages). R1/beta5 is the release Haiku users run; HaikuPorts
# has one repository for every Haiku since beta5.
REPOSITORIES = [
    ('https://eu.hpkg.haiku-os.org/haiku/r1beta5/x86_64/current',
     ['haiku', 'haiku_devel']),
    ('https://eu.hpkg.haiku-os.org/haikuports/master/x86_64/current',
     ['libiconv', 'libiconv_devel', 'xlibe', 'xlibe_devel',
      'pango', 'pango_devel', 'cairo', 'cairo_devel', 'glib2', 'glib2_devel',
      'gdk_pixbuf', 'gdk_pixbuf_devel', 'freetype', 'freetype_devel',
      'fontconfig', 'fontconfig_devel', 'harfbuzz', 'harfbuzz_devel',
      # libstdc++ and libgcc_s, which every Haiku has installed
      'gcc_syslibs', 'gcc_syslibs_devel']),
]

MARKER = '.xt7a-packages'

CHECKS = ['cross-tools-x86_64/bin/x86_64-unknown-haiku-gcc', 'hosttools/package',
          'sysroot/develop/headers/posix/stdio.h', 'sysroot/develop/lib/libroot.so',
          'sysroot/develop/headers/iconv.h', 'sysroot/develop/lib/libX11.so',
          'sysroot/develop/lib/libpango-1.0.so', 'sysroot/develop/lib/libstdc++.so']


def log(msg):
    print('haiku_sysroot: ' + msg, flush=True)


def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for block in iter(lambda: f.read(1 << 20), b''):
            h.update(block)
    return h.hexdigest()


def download(url, dest, urlopen=urllib.request.urlopen):
    log('downloading ' + url)
    with urlopen(url, timeout=300) as r, open(dest + '.part', 'wb') as f:
        shutil.copyfileobj(r, f, 1 << 20)
    os.replace(dest + '.part', dest)


def repo_entries(listing):
    """{name: (version, architecture, checksum)} from `package_repo list -v`."""
    found = {}
    name = None
    fields = {}

    def keep():
        if name and 'checksum' in fields:
            found[name] = (fields.get('version'), fields.get('architecture'), fields['checksum'])

    for line in listing.splitlines():
        m = re.match(r'^\t([a-z-]+): (.*)$', line)
        if not m:
            continue
        key, value = m.group(1), m.group(2).strip()
        if key == 'name':
            keep()
            name, fields = value, {}
        elif key not in fields:
            fields[key] = value
    keep()
    return found


def package_url(base, name, version, arch):
    return '%s/packages/%s-%s-%s.hpkg' % (base, name, version, arch)


def run_package_tool(dest, args, **kw):
    tools = os.path.join(dest, 'hosttools')
    env = dict(os.environ, LD_LIBRARY_PATH=tools)
    return subprocess.run([os.path.join(tools, args[0])] + args[1:], env=env,
                          check=True, **kw)


def fetch_tools(dest, work):
    for folder, url, want in TOOLS:
        if os.path.isdir(os.path.join(dest, folder)):
            continue
        z = os.path.join(work, os.path.basename(url))
        download(url, z)
        got = sha256(z)
        if got != want:
            raise SystemExit('%s: SHA-256 %s, expected %s' % (url, got, want))
        # The build tools archive holds its folder; the host tools one holds
        # only the files
        with zipfile.ZipFile(z) as f:
            top = {n.split('/')[0] for n in f.namelist()}
            f.extractall(dest if top == {folder} else os.path.join(dest, folder))
        os.remove(z)
        # zipfile drops the executable bits
        for d, _, names in os.walk(os.path.join(dest, folder)):
            for n in names:
                p = os.path.join(d, n)
                os.chmod(p, os.stat(p).st_mode | 0o755)


def fetch_packages(dest, work, have):
    system = os.path.join(dest, 'sysroot', 'boot', 'system')
    os.makedirs(system, exist_ok=True)
    added = []
    for base, names in REPOSITORIES:
        wanted = [n for n in names if n not in have]
        if not wanted:
            continue
        repo = os.path.join(work, 'repo')
        download(base + '/repo', repo)
        listing = run_package_tool(dest, ['package_repo', 'list', '-v', repo],
                                   capture_output=True, text=True).stdout
        entries = repo_entries(listing)
        missing = [n for n in wanted if n not in entries]
        if missing:
            raise SystemExit('%s has no %s' % (base, ', '.join(missing)))
        for n in wanted:
            version, arch, want = entries[n]
            hpkg = os.path.join(work, '%s.hpkg' % n)
            download(package_url(base, n, version, arch), hpkg)
            got = sha256(hpkg)
            if got != want:
                raise SystemExit('%s: SHA-256 %s, the repository says %s' % (n, got, want))
            run_package_tool(dest, ['package', 'extract', '-C', system, hpkg])
            os.remove(hpkg)
            added.append(n)
    for link in ('develop', 'lib'):
        p = os.path.join(dest, 'sysroot', link)
        if not os.path.lexists(p):
            os.symlink(os.path.join('boot', 'system', link), p)
    return added


def installed(dest):
    try:
        with open(os.path.join(dest, MARKER), encoding='utf-8') as f:
            return [line.strip() for line in f if line.strip()]
    except OSError:
        return []


def check(dest):
    missing = [c for c in CHECKS if not os.path.exists(os.path.join(dest, c))]
    if missing:
        raise SystemExit('the Haiku cross folder lacks: %s' % ', '.join(missing))


def main(argv):
    dest = os.path.abspath(argv[1] if len(argv) > 1 else
                           os.environ.get('HAIKU_CROSS_DIR') or DEFAULT_DEST)
    os.makedirs(dest, exist_ok=True)
    have = installed(dest)
    with tempfile.TemporaryDirectory() as work:
        fetch_tools(dest, work)
        added = fetch_packages(dest, work, have)
    if added:
        with open(os.path.join(dest, MARKER), 'w', encoding='utf-8') as f:
            f.write(''.join(p + '\n' for p in have + added))
    check(dest)
    log('ready: ' + dest)


if __name__ == '__main__':
    main(sys.argv)
