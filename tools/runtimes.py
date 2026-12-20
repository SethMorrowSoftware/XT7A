#!/usr/bin/env python3
"""Gather every platform's standalone engines into one download.

    python3 tools/runtimes.py dist XT7-A-runtimes.zip

Each IDE download carries the engines Save as Standalone needs for its own
platform only (Runtime/<Platform>/<arch>; the Linux ones also SteamOS).
This reads the downloads in <dist> (XT7-A-linux-*.tar.gz,
XT7-A-windows-*.zip, XT7-A-mac.zip) and any folder there named runtime-*
holding a Runtime/ tree (an engine built apart from the IDE), and writes
one zip whose Runtime/ folder holds them all. Unzipped into the user's
XT7A folder (My XT7A in Documents on Windows and macOS, ~/my_xt7a on
Linux), the IDE offers every platform in Standalone Settings and builds
from there (revEngineCheck and revUserRuntimeFallback in
revsaveasstandalone.livecodescript); the IDE's own engines stay as they
are.

File modes and symbolic links are kept, so the engines stay executable.
The same file from two downloads (the macOS download has its universal
Standalone.app under both x86-64 and arm64) is written once; two
different files at one place stop the script.
"""

import io
import os
import stat
import sys
import tarfile
import zipfile

README = '''Standalone engines for every platform XT7-A builds for.

Unzip this into your XT7A folder, so that its Runtime folder sits there:
  Windows: Documents\\My XT7A        (My OXTL if you still use OXT Lite 7's)
  macOS:   Documents/My XT7A
  Linux:   ~/my_xt7a
(Preferences > Files & Memory shows the folder in use.)

Then File > Standalone Application Settings offers each platform below,
and Save as Standalone builds from these engines. The engines that came
with XT7-A itself are used first for your own platform.

'''


def _entry(platform_path):
    """Runtime/... from a path in a download, or None when not in Runtime."""
    parts = platform_path.replace('\\', '/').split('/')
    if 'Runtime' not in parts:
        return None
    i = parts.index('Runtime')
    # only the package's own Runtime folder: at the top of a runtime-*
    # folder, in the package's folder, or in the app's Contents/Tools
    head = parts[:i]
    if not (len(head) <= 1 or (len(head) == 3 and head[1:] == ['Contents', 'Tools'])):
        return None
    rest = [p for p in parts[i:] if p]
    return '/'.join(rest) if len(rest) > 1 else None


def from_tar(path):
    with tarfile.open(path) as tar:
        for m in tar.getmembers():
            name = _entry(m.name)
            if name is None or m.isdir():
                continue
            if m.issym():
                yield name, m.linkname.encode('utf-8'), stat.S_IFLNK | 0o777
            elif m.isfile():
                yield name, tar.extractfile(m).read(), stat.S_IFREG | (m.mode & 0o7777)


def from_zip(path):
    with zipfile.ZipFile(path) as z:
        for info in z.infolist():
            name = _entry(info.filename)
            if name is None or info.is_dir():
                continue
            mode = info.external_attr >> 16
            if not mode:
                # made on Windows: no Unix mode; an .exe or a .dll needs none
                mode = stat.S_IFREG | 0o644
            yield name, z.read(info), mode


def from_folder(path):
    for folder, dirs, files in os.walk(path):
        for f in files + [d for d in dirs if os.path.islink(os.path.join(folder, d))]:
            full = os.path.join(folder, f)
            name = _entry(os.path.relpath(full, path))
            if name is None:
                continue
            if os.path.islink(full):
                yield name, os.readlink(full).encode('utf-8'), stat.S_IFLNK | 0o777
            else:
                with open(full, 'rb') as fh:
                    yield name, fh.read(), stat.S_IFREG | (os.stat(full).st_mode & 0o7777)


def sources(dist):
    for name in sorted(os.listdir(dist)):
        path = os.path.join(dist, name)
        if name.startswith('XT7-A-') and name.endswith('.tar.gz'):
            yield name, from_tar(path)
        elif name.startswith('XT7-A-') and name.endswith('.zip') and 'runtimes' not in name:
            yield name, from_zip(path)
        elif name.startswith('runtime-') and os.path.isdir(path):
            yield name, from_folder(path)


def gather(dist):
    """{Runtime/... path: (bytes, mode, source)}"""
    files = {}
    for source, entries in sources(dist):
        for name, data, mode in entries:
            if name in files:
                if files[name][0] != data:
                    raise SystemExit('%s differs in %s and %s' % (name, files[name][2], source))
                continue
            files[name] = (data, mode, source)
    return files


def engines(files):
    """Runtime/<Platform>/<arch> folders that hold a Standalone"""
    found = set()
    for name in files:
        parts = name.split('/')
        if len(parts) >= 4 and parts[3].startswith('Standalone'):
            found.add('/'.join(parts[1:3]))
    return sorted(found)


def write(files, out):
    found = engines(files)
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
        readme = zipfile.ZipInfo('README.txt', (2026, 1, 1, 0, 0, 0))
        readme.external_attr = (stat.S_IFREG | 0o644) << 16
        z.writestr(readme, README + ''.join('  %s\n' % f for f in found))
        for name in sorted(files):
            data, mode, _ = files[name]
            info = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
            info.create_system = 3  # Unix, so the mode is read back
            info.external_attr = mode << 16
            info.compress_type = zipfile.ZIP_STORED if stat.S_ISLNK(mode) else zipfile.ZIP_DEFLATED
            z.writestr(info, data)
    return found


def main(argv):
    if len(argv) != 3:
        print(__doc__)
        return 2
    files = gather(argv[1])
    if not files:
        raise SystemExit('no Runtime folder in any download in %s' % argv[1])
    found = write(files, argv[2])
    print('%s: %d files, engines for %s' % (argv[2], len(files), ', '.join(found)))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
