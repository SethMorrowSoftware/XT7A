#!/usr/bin/env python3
"""Make the FreeBSD x86_64 sysroot the FreeBSD build cross-compiles against.

    python3 tools/freebsd_sysroot.py [<folder>]

The folder defaults to thirdparty/BSD/freebsd-sysroot (where
tools/build-freebsd.sh and config/freebsd.gypi look). It gets:

  - FreeBSD's base system (headers, C runtime, libc and the other system
    libraries) from the release's base.txz, checked against the SHA-256 in
    the release's MANIFEST;
  - the X11 and OpenGL libraries and headers the engine links or includes,
    as FreeBSD packages from pkg.freebsd.org, each checked against the
    checksum the repository's catalogue (packagesite) lists for it.

The packages are looked up by name in the repository's current catalogue,
so a package that FreeBSD has since rebuilt is still found (the old script
named fixed package files, which went away when FreeBSD rebuilt them).

Needs tar with zstd support (GNU tar and the zstd program) on the Linux
host. A folder already made keeps its base system and gets only the
packages it does not have yet (the ones it has are listed in its
.xt7a-packages file); delete the folder to make it all again.
"""

import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_DEST = os.path.join(ROOT, 'thirdparty', 'BSD', 'freebsd-sysroot')

RELEASE = '14.2-RELEASE'
RELEASE_URLS = [
    'https://download.freebsd.org/releases/amd64/' + RELEASE,
    'http://ftp6.us.freebsd.org/pub/FreeBSD-Archive/old-releases/amd64/' + RELEASE,
]
PKG_URL = 'https://pkg.freebsd.org/FreeBSD:14:amd64/quarterly'

# The packages whose headers and libraries the engine compiles and links
# against (thirdparty/headers/linux/include has the GTK, Pango and Cairo
# headers; those libraries are loaded when the engine runs).
PACKAGES = ['libX11', 'libXext', 'libxcb', 'libXau', 'libXdmcp', 'xorgproto',
            'libglvnd',
            # linked by revpdfprinter
            'fontconfig', 'freetype2', 'glib', 'pango']

# What base.txz is cut down to: the rest is the installed system, which a
# sysroot does not need.
BASE_KEEP = ['./lib/', './usr/include/', './usr/lib/', './usr/libdata/']

# Lists the packages a folder has
MARKER = '.xt7a-packages'

# Files the build cannot do without.
CHECKS = ['usr/include/stdio.h', 'usr/lib/crt1.o', 'lib/libc.so.7',
          'usr/local/lib/libX11.so', 'usr/local/lib/libXext.so',
          'usr/local/include/X11/Xlib.h', 'usr/local/include/GL/gl.h',
          'usr/local/include/GL/glx.h']


def log(msg):
    print('freebsd_sysroot: ' + msg, flush=True)


def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for block in iter(lambda: f.read(1 << 20), b''):
            h.update(block)
    return h.hexdigest()


# pkg's own base32 alphabet (libpkg/pkg_checksum.c)
PKG_BASE32 = 'ybndrfg8ejkmcpqxot1uwisza345h769'


def pkg_base32(data):
    """pkg's base32: the bytes as one little-endian number, 5 bits a letter,
    lowest first."""
    n = int.from_bytes(data, 'little')
    return ''.join(PKG_BASE32[(n >> (5 * k)) & 31] for k in range((len(data) * 8 + 4) // 5))


def pkg_sum(path, want):
    """The checksum of a package file, in the form the catalogue gives it:
    '2$' and BLAKE2b in pkg's base32 (pkg 1.17 on), or SHA-256 in hex."""
    with open(path, 'rb') as f:
        data = f.read()
    if want.startswith('2$'):
        return '2$' + pkg_base32(hashlib.blake2b(data).digest())
    return hashlib.sha256(data).hexdigest()


def download(url, dest, urlopen=urllib.request.urlopen):
    log('downloading ' + url)
    with urlopen(url, timeout=120) as r, open(dest + '.part', 'wb') as f:
        shutil.copyfileobj(r, f, 1 << 20)
    os.replace(dest + '.part', dest)


def manifest_sum(text, name):
    """The SHA-256 a release MANIFEST gives for a distribution file."""
    for line in text.splitlines():
        parts = line.split('\t')
        if len(parts) >= 2 and parts[0] == name:
            return parts[1]
    raise SystemExit('the MANIFEST does not list %s' % name)


def packagesite_entries(text):
    """{name: (path, sha256)} from packagesite.yaml (one JSON object a line)."""
    found = {}
    for line in text.splitlines():
        line = line.strip()
        if not line:
            continue
        entry = json.loads(line)
        found[entry['name']] = (entry['repopath'] if 'repopath' in entry else entry['path'],
                                entry['sum'])
    return found


def resolve(entries, names):
    """The (name, path, sha256) of each package, in the order given."""
    missing = [n for n in names if n not in entries]
    if missing:
        raise SystemExit('the FreeBSD package catalogue has no %s' % ', '.join(missing))
    return [(n,) + entries[n] for n in names]


def untar(archive, dest, members=None):
    cmd = ['tar', '--warning=no-unknown-keyword', '-xf', archive, '-C', dest]
    if archive.endswith('.pkg') or archive.endswith('.zst'):
        cmd.insert(1, '--zstd')
    if members:
        cmd += ['--wildcards'] + [m + '*' for m in members]
    subprocess.run(cmd, check=True)


def fetch_base(dest, work, urlopen=urllib.request.urlopen):
    for base in RELEASE_URLS:
        try:
            manifest = os.path.join(work, 'MANIFEST')
            download(base + '/MANIFEST', manifest, urlopen)
            with open(manifest, encoding='utf-8') as f:
                want = manifest_sum(f.read(), 'base.txz')
            txz = os.path.join(work, 'base.txz')
            download(base + '/base.txz', txz, urlopen)
        except OSError as e:
            log('%s: %s' % (base, e))
            continue
        got = sha256(txz)
        if got != want:
            raise SystemExit('base.txz: SHA-256 %s, the MANIFEST says %s' % (got, want))
        log('base.txz checked; unpacking')
        untar(txz, dest, BASE_KEEP)
        os.remove(txz)
        return
    raise SystemExit('could not download base.txz from any mirror')


def fetch_packages(dest, work, names=PACKAGES, urlopen=urllib.request.urlopen):
    site = os.path.join(work, 'packagesite.pkg')
    download(PKG_URL + '/packagesite.pkg', site, urlopen)
    untar(site, work, ['packagesite.yaml'])
    with open(os.path.join(work, 'packagesite.yaml'), encoding='utf-8') as f:
        entries = packagesite_entries(f.read())
    for name, path, want in resolve(entries, names):
        pkg = os.path.join(work, os.path.basename(path))
        download(PKG_URL + '/' + path, pkg, urlopen)
        got = pkg_sum(pkg, want)
        if got != want:
            raise SystemExit('%s: SHA-256 %s, the catalogue says %s' % (name, got, want))
        untar(pkg, dest)
        os.remove(pkg)
    # The packages' own metadata, unpacked at the top of the folder
    for n in os.listdir(dest):
        if n.startswith('+') and os.path.isfile(os.path.join(dest, n)):
            os.remove(os.path.join(dest, n))


def installed(dest):
    try:
        with open(os.path.join(dest, MARKER), encoding='utf-8') as f:
            return [line.strip() for line in f if line.strip()]
    except OSError:
        return []


def check(dest):
    missing = [c for c in CHECKS if not os.path.lexists(os.path.join(dest, c))]
    if missing:
        raise SystemExit('the sysroot lacks: %s' % ', '.join(missing))


def main(argv):
    dest = os.path.abspath(argv[1]) if len(argv) > 1 else DEFAULT_DEST
    have_base = os.path.isdir(os.path.join(dest, 'usr', 'include'))
    have = installed(dest) if have_base else []
    wanted = [p for p in PACKAGES if p not in have]
    if have_base and not wanted:
        check(dest)
        log('already made: ' + dest)
        return
    os.makedirs(dest, exist_ok=True)
    with tempfile.TemporaryDirectory() as work:
        if not have_base:
            fetch_base(dest, work)
        fetch_packages(dest, work, wanted)
    with open(os.path.join(dest, MARKER), 'w', encoding='utf-8') as f:
        f.write(''.join(p + '\n' for p in have + wanted))
    check(dest)
    log('ready: ' + dest)


if __name__ == '__main__':
    main(sys.argv)
