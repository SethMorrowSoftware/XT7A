#!/usr/bin/env python3
"""Add the SteamOS runtime to a Linux XT7-A package made by tools/package.py.

    python3 tools/steamos_runtime.py XT7-A-linux-x86_64
    python3 tools/steamos_runtime.py XT7-A-linux-arm64 --libdir /usr/lib/aarch64-linux-gnu

Save as Standalone builds for "SteamOS x64" from Runtime/SteamOS/x86-64 and
for "SteamOS arm64" from Runtime/SteamOS/arm64 (revEngineCheck in
revsblibrary.livecodescript shows the choice only when that folder holds a
Standalone). A SteamOS standalone is the Linux standalone engine with the
GTK 2 stack beside it in lib/, because SteamOS 3 ships no GTK 2:
revCopySteamOSLibs copies lib/ next to the app and starts the engine through
a script that puts lib/ on LD_LIBRARY_PATH.

So the runtime is the package's own Runtime/Linux/<arch> (the same engine,
Support and Externals) plus lib/: every library the engine opens by name
(engine/src/linux.stubs) with all that those need, read from the ELF files
themselves, less the ones that must not be replaced (the C library, the C++
runtime and OpenGL, which belongs to the graphics driver) and the ones every
SteamOS 3 desktop already has (STEAMOS_HAS). In practice that is GTK 2 and
GDK 2 themselves, Xft, Xv and pango's Xft backend.
The gdk-pixbuf loaders for the common picture formats come along, with a
loaders.cache whose paths are relative to the app's folder (the launcher
changes to that folder first).

The build machine's libraries are used (CI installs libgtk2.0-0), so the
runtime matches the engine it was built with.

Those libraries are other projects' work, most of it under the LGPL, and a
standalone passes them on: lib/licenses/ holds the copyright file of the
package each one came from (Debian and Ubuntu keep it in
/usr/share/doc/<package>/copyright) and the full LGPL texts those files
name (thirdparty/licenses/texts).
"""

import os
import shutil
import stat
import subprocess
import sys

# Package Runtime arch folder -> SteamOS Runtime arch folder (the names
# revsaveasstandalone.livecodescript uses).
ARCHES = {'x86-64': 'x86-64', 'arm64': 'arm64'}
TRIPLETS = {'x86-64': 'x86_64-linux-gnu', 'arm64': 'aarch64-linux-gnu'}

# The libraries the engine opens with dlopen (engine/src/linux.stubs), less
# the ones it can live without that are long gone from distributions
# (lcms 1, GNOME 2) and the ones that belong to the host (OpenGL, PulseAudio).
ROOTS = [
    'libgtk-x11-2.0.so.0', 'libgdk-x11-2.0.so.0', 'libgdk_pixbuf-2.0.so.0',
    'libpangoxft-1.0.so.0', 'libpangoft2-1.0.so.0', 'libpangocairo-1.0.so.0',
    'libpango-1.0.so.0', 'libcairo.so.2', 'libgobject-2.0.so.0',
    'libglib-2.0.so.0', 'libX11.so.6', 'libXinerama.so.1', 'libXft.so.2',
    'libXv.so.1', 'libXcursor.so.1',
]

# Never bundled: with LD_LIBRARY_PATH set these would replace the host's own,
# and the C library and its loader must match each other, the C++ runtime
# must be at least as new as the engine needs (the host's is), and OpenGL is
# the graphics driver's.
HOST_LIBS = {
    'libc.so.6', 'libm.so.6', 'libpthread.so.0', 'libdl.so.2', 'librt.so.1',
    'libresolv.so.2', 'libutil.so.1', 'libanl.so.1', 'libnsl.so.1',
    'ld-linux-x86-64.so.2', 'ld-linux-aarch64.so.1', 'ld-linux.so.2',
    'ld-linux-armhf.so.3', 'libgcc_s.so.1', 'libstdc++.so.6',
    'libGL.so.1', 'libGLX.so.0', 'libGLdispatch.so.0', 'libEGL.so.1',
    'libOpenGL.so.0', 'libdrm.so.2',
}
# Nor are the libraries every SteamOS 3 desktop has (it ships GTK 3, and
# these are GTK 3's own; GTK 2 needs nothing beyond them): bundling older
# copies of X11, XCB or GLib would put them under the host's newer Mesa,
# GTK 3 and Qt in the same process. The host's are newer, and these keep
# their old interfaces, so the bundled GTK 2 runs on them.
STEAMOS_HAS = {
    'libX11.so.6', 'libXau.so.6', 'libXcomposite.so.1', 'libXcursor.so.1',
    'libXdamage.so.1', 'libXdmcp.so.6', 'libXext.so.6', 'libXfixes.so.3',
    'libXi.so.6', 'libXinerama.so.1', 'libXrandr.so.2', 'libXrender.so.1',
    'libxcb.so.1', 'libxcb-render.so.0', 'libxcb-shm.so.0',
    'libglib-2.0.so.0', 'libgobject-2.0.so.0', 'libgio-2.0.so.0',
    'libgmodule-2.0.so.0', 'libcairo.so.2', 'libpango-1.0.so.0',
    'libpangocairo-1.0.so.0', 'libpangoft2-1.0.so.0', 'libharfbuzz.so.0',
    'libfontconfig.so.1', 'libfreetype.so.6', 'libgdk_pixbuf-2.0.so.0',
    'libatk-1.0.so.0', 'libfribidi.so.0', 'libthai.so.0', 'libdatrie.so.1',
    'libgraphite2.so.3', 'libpixman-1.so.0', 'libpng16.so.16', 'libjpeg.so.8',
    'libz.so.1', 'libexpat.so.1', 'libffi.so.8', 'libpcre2-8.so.0',
    'libbz2.so.1.0', 'libbrotlicommon.so.1', 'libbrotlidec.so.1',
    'libzstd.so.1', 'liblzma.so.5', 'libmount.so.1', 'libblkid.so.1',
    'libselinux.so.1', 'libbsd.so.0', 'libmd.so.0',
}

# gdk-pixbuf loaders kept: the formats the old GTK 2 runtimes carried.
# Others (TIFF, SVG, HEIF, AVIF, JPEG XL, WebP) would bring libraries along.
LOADERS = ('ani', 'bmp', 'gif', 'ico', 'jpeg', 'png', 'pnm', 'qtif', 'tga',
           'xbm', 'xpm')
LOADER_DIR = 'gdk-pixbuf-2.0/2.10.0'


def needed(path):
    """The DT_NEEDED names of an ELF file, read with readelf."""
    out = subprocess.run(['readelf', '-dW', path], check=True,
                         stdout=subprocess.PIPE, universal_newlines=True).stdout
    names = []
    for line in out.splitlines():
        if '(NEEDED)' in line and '[' in line:
            names.append(line[line.index('[') + 1:line.rindex(']')])
    return names


def closure(roots, needed_of, find):
    """Every library the roots need, roots included, less the host's own
    (HOST_LIBS, STEAMOS_HAS), whose own needs are the host's too.

    needed_of(path) lists a file's DT_NEEDED names; find(name) gives a
    library's path or None. Returns ({name: path}, [names not found]).
    """
    found, missing, todo = {}, [], list(roots)
    while todo:
        name = todo.pop(0)
        if name in HOST_LIBS or name in STEAMOS_HAS or name in found or name in missing:
            continue
        path = find(name)
        if path is None:
            missing.append(name)
            continue
        found[name] = path
        todo.extend(needed_of(path))
    return found, missing


def finder(dirs):
    def find(name):
        for d in dirs:
            p = os.path.join(d, name)
            if os.path.exists(p):
                return os.path.realpath(p)
        return None
    return find


def loader_entries(cache_text):
    """Split a loaders.cache into (loader path, entry text) by its blank lines."""
    entries = []
    for block in cache_text.split('\n\n'):
        lines = [l for l in block.splitlines() if l and not l.startswith('#')]
        if lines and lines[0].startswith('"'):
            entries.append((lines[0].strip('"'), '\n'.join(lines)))
    return entries


def loader_wanted(path):
    stem = os.path.basename(path)
    if not stem.startswith('libpixbufloader-'):
        return False
    stem = stem[len('libpixbufloader-'):].split('.')[0].replace('_', '-')
    return stem in LOADERS


def relative_cache(cache_text, kept):
    """The cache with only the kept loaders, each pointing into lib/."""
    out = ['# GdkPixbuf loaders bundled with an XT7-A SteamOS standalone.',
           '# Paths are relative to the app folder; its launcher changes there.', '']
    for path, entry in loader_entries(cache_text):
        if os.path.basename(path) in kept:
            rel = 'lib/%s/loaders/%s' % (LOADER_DIR, os.path.basename(path))
            out.append(entry.replace('"%s"' % path, '"%s"' % rel, 1))
            out.append('')
    return '\n'.join(out)


def owning_package(path, run=subprocess.run):
    """The Debian package that installed path, or None (no dpkg, or a file
    no package owns)."""
    for candidate in dict.fromkeys([path, os.path.realpath(path)]):
        try:
            result = run(['dpkg-query', '-S', candidate], stdout=subprocess.PIPE,
                         stderr=subprocess.DEVNULL, universal_newlines=True)
        except OSError:
            return None
        if result.returncode == 0 and result.stdout.strip():
            # "libgtk2.0-0t64:amd64: /usr/lib/..."
            return result.stdout.split(': ', 1)[0].split(':')[0].split(',')[0].strip()
    return None


LICENCE_TEXTS = ['LGPL-2.0.txt', 'LGPL-2.1.txt']
TEXTS = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                     'thirdparty', 'licenses', 'texts')


def copy_licences(paths, dest, owner=owning_package, docs='/usr/share/doc', texts=TEXTS):
    """Put into dest the copyright file of the package of each of paths,
    as <package>.txt, and the LGPL texts. Returns the files written."""
    os.makedirs(dest)
    written = []
    for path in sorted(paths):
        package = owner(path)
        if not package or package + '.txt' in written:
            continue
        notice = os.path.join(docs, package, 'copyright')
        if os.path.isfile(notice):
            shutil.copyfile(notice, os.path.join(dest, package + '.txt'))
            written.append(package + '.txt')
    for name in LICENCE_TEXTS:
        if os.path.isfile(os.path.join(texts, name)):
            shutil.copyfile(os.path.join(texts, name), os.path.join(dest, name))
            written.append(name)
    with open(os.path.join(dest, 'README.txt'), 'w', encoding='utf-8', newline='\n') as f:
        f.write('The libraries in this lib folder are not part of XT7-A. They are GTK 2 and\n'
                'the libraries it needs, as the system this was built on had them, and each\n'
                'is under its own licence: <package>.txt is the copyright file of the package\n'
                'a library came from, and LGPL-2.0.txt and LGPL-2.1.txt are the licences most\n'
                'of those files name. Their source is published by the distribution the\n'
                'packages came from (Debian: https://sources.debian.org/, Ubuntu:\n'
                'https://launchpad.net/ubuntu).\n')
    written.append('README.txt')
    return written


def runtime_arch(package):
    linux = os.path.join(package, 'Runtime', 'Linux')
    if not os.path.isdir(linux):
        raise SystemExit('%s has no Runtime/Linux: not a Linux XT7-A package' % package)
    arches = [a for a in os.listdir(linux) if a in ARCHES]
    if len(arches) != 1:
        raise SystemExit('%s: expected one of %s in Runtime/Linux, found %s'
                         % (package, ', '.join(ARCHES), ', '.join(sorted(os.listdir(linux)))))
    return arches[0]


def make(package, libdir=None):
    arch = runtime_arch(package)
    libdir = libdir or os.path.join('/usr/lib', TRIPLETS[arch])
    dirs = [libdir, os.path.join('/lib', TRIPLETS[arch]), '/usr/lib', '/lib']
    source = os.path.join(package, 'Runtime', 'Linux', arch)
    target = os.path.join(package, 'Runtime', 'SteamOS', ARCHES[arch])
    if os.path.exists(target):
        shutil.rmtree(target)
    shutil.copytree(source, target, symlinks=True)

    loader_src = os.path.join(libdir, LOADER_DIR, 'loaders')
    loaders = []
    if os.path.isdir(loader_src):
        loaders = sorted(os.path.join(loader_src, n) for n in os.listdir(loader_src)
                         if loader_wanted(n))
    roots_needed = []
    for loader in loaders:
        roots_needed += needed(loader)
    libs, missing = closure(ROOTS + roots_needed, needed, finder(dirs))
    absent_roots = [r for r in ROOTS if r in missing or
                    (r not in STEAMOS_HAS and r not in libs)]
    if absent_roots:
        raise SystemExit('the build machine has no %s (install libgtk2.0-0)'
                         % ', '.join(absent_roots))
    if missing:
        raise SystemExit('cannot find %s, needed by the GTK 2 stack' % ', '.join(missing))

    lib = os.path.join(target, 'lib')
    os.makedirs(os.path.join(lib, LOADER_DIR, 'loaders'))
    for name, path in sorted(libs.items()):
        shutil.copy2(path, os.path.join(lib, name))
        os.chmod(os.path.join(lib, name), 0o755)
    kept = set()
    for loader in loaders:
        shutil.copy2(loader, os.path.join(lib, LOADER_DIR, 'loaders'))
        kept.add(os.path.basename(loader))
    cache = os.path.join(libdir, LOADER_DIR, 'loaders.cache')
    text = ''
    if os.path.isfile(cache):
        with open(cache, encoding='utf-8') as f:
            text = f.read()
    with open(os.path.join(lib, LOADER_DIR, 'loaders.cache'), 'w', encoding='utf-8',
              newline='\n') as f:
        f.write(relative_cache(text, kept))
    copy_licences(list(libs.values()) + loaders, os.path.join(lib, 'licenses'))
    standalone = os.path.join(target, 'Standalone')
    os.chmod(standalone, os.stat(standalone).st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
    return target, sorted(libs), sorted(kept)


def main(argv):
    args = argv[1:]
    libdir = None
    if '--libdir' in args:
        i = args.index('--libdir')
        if i + 1 >= len(args):
            raise SystemExit('--libdir needs a folder')
        libdir = args[i + 1]
        del args[i:i + 2]
    if len(args) != 1:
        print(__doc__)
        raise SystemExit(2)
    target, libs, loaders = make(args[0], libdir)
    print('%s: the Linux standalone engine, %d libraries and %d picture loaders'
          % (target, len(libs), len(loaders)))


if __name__ == '__main__':
    main(sys.argv)
