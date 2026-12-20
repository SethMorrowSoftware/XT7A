#!/usr/bin/env python3
"""Make a portable XT7-A folder from a build: the IDE, ready to run.

    python3 tools/package.py linux-x86_64-bin            # -> XT7-A-linux-x86_64/
    python3 tools/package.py win-x64-bin --out dist\\XT7-A
    python3 tools/package.py mac-bin                     # -> XT7-A-mac/xt7a.app

The engines the build leaves in <platform>-<arch>-bin/ cannot run the IDE
from there: the IDE (ide/Tools) has to sit beside the engine. This lays the
two out the way LiveCode 7's own installer did (Installer/package.txt):

    xt7a[.exe], revpdfprinter, revsecurity     the IDE engine and its helpers
    Toolset/ Plugins/ Resources/ Documentation/ the IDE, from ide/Tools
    Externals/                                  revxml, revzip, revdb (and on
      Externals.txt                             Windows revbrowser, revfont,
      Database Drivers/                         revspeech, revvideograbber),
        Database Drivers.txt                    with the lists the IDE reads
    Runtime/<Platform>/<arch>/                  what Save as Standalone copies
      Standalone[.exe], Support/, Externals/    for this platform

On macOS the IDE engine is an app bundle and the IDE goes inside it, in
xt7a.app/Contents/Tools, with the same Externals/ and Runtime/ folders
(Runtime/Mac OS X/x86-64 and arm64, both the universal Standalone.app);
revpdfprinter and revsecurity go in Contents/MacOS.

The package holds only files from the build and from ide/Tools, so it changes
nothing in how the engine or the IDE behave.
"""

import os
import shutil
import stat
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IDE_TOOLS = os.path.join(ROOT, 'ide', 'Tools')
RSRC = os.path.join(ROOT, 'engine', 'rsrc')

# Build folder architecture -> (Runtime platform folder, Runtime arch folder),
# the names revsaveasstandalone.livecodescript looks for.
RUNTIME_FOLDERS = {
    ('linux', 'x86_64'): ('Linux', 'x86-64'),
    ('linux', 'x86'): ('Linux', 'x86-32'),
    ('linux', 'arm64'): ('Linux', 'arm64'),
    ('linux', 'arm'): ('Linux', 'armv7-hf'),
    ('linux', 'riscv64'): ('Linux', 'riscv64'),
    ('freebsd', 'x86_64'): ('FreeBSD', 'x86-64'),
    ('haiku', 'x86_64'): ('Haiku', 'x86_64'),
    ('win', 'x64'): ('Windows', 'x86-64'),
    ('win', 'x86'): ('Windows', 'x86-32'),
}
# The macOS build is universal: one Standalone.app serves both folders.
MAC_RUNTIME_FOLDERS = [('Mac OS X', 'x86-64'), ('Mac OS X', 'arm64')]

# (name the IDE shows, file stem), in the order Installer/package.txt
# declares them.
EXTERNALS = {
    'linux': [('XML', 'revxml'), ('Revolution Zip', 'revzip')],
    'win': [('Speech', 'revspeech'), ('Video Grabber', 'revvideograbber'),
            ('XML', 'revxml'), ('Browser', 'revbrowser'),
            ('Revolution Zip', 'revzip'), ('Font Support', 'revfont')],
}
# macOS has no Video Grabber: it was built on QuickTime, which macOS 10.15
# removed (LiveCode 8 and later ship it for Windows only)
EXTERNALS['mac'] = [e for e in EXTERNALS['win'] if e[1] != 'revvideograbber']
# FreeBSD and Haiku build the same externals as Linux
EXTERNALS['freebsd'] = EXTERNALS['haiku'] = EXTERNALS['linux']
DATABASE = ('Database', 'revdb')
DRIVERS = [('MySQL', 'dbmysql'), ('ODBC', 'dbodbc'),
           ('PostgreSQL', 'dbpostgresql'), ('SqLite', 'dbsqlite')]
HELPERS = ['revpdfprinter', 'revsecurity']
WIN_MANIFESTS = ['w32-manifest-template.xml', 'w32-manifest-template-dpiaware.xml',
                 'w32-manifest-template-trustinfo.xml']


def platform_of(bin_folder):
    """('linux', 'x86_64') from linux-x86_64-bin, ('win', 'x64') from win-x64-bin."""
    name = os.path.basename(os.path.normpath(bin_folder))
    if name == 'mac-bin':
        return 'mac', 'universal'
    parts = name.split('-')
    if len(parts) == 3 and parts[2] == 'bin' and (parts[0], parts[1]) in RUNTIME_FOLDERS:
        return parts[0], parts[1]
    raise SystemExit('cannot tell the platform from the folder name %r '
                     '(expected linux-<arch>-bin, win-<arch>-bin, freebsd-x86_64-bin, '
                     'haiku-x86_64-bin or mac-bin)' % name)


def lib(platform, stem):
    if platform == 'mac':
        return stem + ('.dylib' if stem == 'revsecurity' else '.bundle')
    return stem + ('.dll' if platform == 'win' else '.so')


def exe(platform, stem):
    return stem + ('.exe' if platform == 'win' else '')


# Where the IDE (ide/Tools) goes in the package, and the IDE engine.
def tools_folder(platform):
    return 'xt7a.app/Contents/Tools' if platform == 'mac' else ''


def ide_engine(platform):
    return 'xt7a.app' if platform == 'mac' else exe(platform, 'xt7a')


def layout(platform, arch):
    """Return ([(source name in the bin folder, path in the package)], {list path: text}).

    Paths in the package use '/'. A source may be a folder (a macOS bundle).
    """
    tools = tools_folder(platform)
    prefix = tools + '/' if tools else ''
    if platform == 'mac':
        runtimes = [prefix + 'Runtime/%s/%s' % f for f in MAC_RUNTIME_FOLDERS]
        files = [('xt7a.app', 'xt7a.app')]
        for h in HELPERS:
            files.append((lib(platform, h), 'xt7a.app/Contents/MacOS/' + lib(platform, h)))
        for runtime in runtimes:
            files.append(('Standalone-Community.app', runtime + '/Standalone.app'))
    else:
        runtimes = ['Runtime/%s/%s' % RUNTIME_FOLDERS[(platform, arch)]]
        files = [(exe(platform, 'xt7a'), exe(platform, 'xt7a'))]
        for h in HELPERS:
            files.append((lib(platform, h), lib(platform, h)))
        files.append((exe(platform, 'standalone-community'), runtimes[0] + '/' + exe(platform, 'Standalone')))
    for runtime in runtimes:
        for h in HELPERS:
            files.append((lib(platform, h), runtime + '/Support/' + lib(platform, h)))
    if platform == 'haiku':
        # The helper libraries tools/build-haiku.sh makes; Haiku's loader
        # finds them in the lib/ folder beside the program (and Save as
        # Standalone copies the runtime's, revCopyHaikuLibs)
        files.append(('lib', 'lib'))
        files.append(('lib', runtimes[0] + '/lib'))

    externals = EXTERNALS[platform] + [DATABASE]
    ext_list = ''.join('%s,%s\n' % (title, lib(platform, stem)) for title, stem in externals)
    drv_list = ''.join('%s,%s\n' % (title, lib(platform, stem)) for title, stem in DRIVERS)
    lists = {}
    for base in [prefix] + [r + '/' for r in runtimes]:
        for _, stem in externals:
            files.append((lib(platform, stem), base + 'Externals/' + lib(platform, stem)))
        for _, stem in DRIVERS:
            files.append((lib(platform, stem), base + 'Externals/Database Drivers/' + lib(platform, stem)))
        lists[base + 'Externals/Externals.txt'] = ext_list
        lists[base + 'Externals/Database Drivers/Database Drivers.txt'] = drv_list
    return files, lists


# Copied when the build made them (the Android deploy helper is not built
# everywhere); the package is complete without them.
def optional_files(platform):
    tools = tools_folder(platform)
    prefix = tools + '/' if tools else ''
    return [(lib(platform, 'revandroid'), prefix + 'Externals/' + lib(platform, 'revandroid'))]


def _copy_ide(out):
    def ignore(folder, names):
        # ide/Tools/Externals holds only a macOS list; the package writes its own.
        if os.path.normpath(folder) == os.path.normpath(os.path.join(IDE_TOOLS, 'Externals')):
            return [n for n in names if n == 'Externals.txt']
        return [n for n in names if n == '.DS_Store']
    shutil.copytree(IDE_TOOLS, out, ignore=ignore, dirs_exist_ok=True)


def _copy(src, target, platform):
    os.makedirs(os.path.dirname(target), exist_ok=True)
    if os.path.isdir(src):
        # A macOS bundle: keep its framework links as links.
        shutil.copytree(src, target, symlinks=True)
        return
    shutil.copy2(src, target)
    if platform != 'win':
        mode = os.stat(target).st_mode
        os.chmod(target, mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)


def package(bin_folder, out):
    platform, arch = platform_of(bin_folder)
    files, lists = layout(platform, arch)
    missing = sorted({src for src, _ in files if not os.path.exists(os.path.join(bin_folder, src))})
    if missing:
        raise SystemExit('%s is missing %s' % (bin_folder, ', '.join(missing)))
    tools = os.path.join(out, *tools_folder(platform).split('/')) if tools_folder(platform) else out
    if os.path.exists(out):
        # Replace an earlier package, never some other folder by mistake.
        if not (os.path.isdir(os.path.join(tools, 'Toolset')) and
                os.path.exists(os.path.join(out, ide_engine(platform)))):
            raise SystemExit('%s is there and is not an XT7-A package; '
                             'remove it or choose another --out' % out)
        shutil.rmtree(out)
    files += [(src, dest) for src, dest in optional_files(platform)
              if os.path.exists(os.path.join(bin_folder, src))]
    # The IDE engine first: on macOS the IDE goes inside its bundle.
    for src, dest in files:
        _copy(os.path.join(bin_folder, src), os.path.join(out, *dest.split('/')), platform)
        if dest == ide_engine(platform):
            _copy_ide(tools)
    for dest, text in lists.items():
        target = os.path.join(out, *dest.split('/'))
        os.makedirs(os.path.dirname(target), exist_ok=True)
        with open(target, 'w', encoding='utf-8', newline='\n') as f:
            f.write(text)
    if platform == 'win':
        runtime = os.path.join(out, 'Runtime', *RUNTIME_FOLDERS[(platform, arch)])
        for name in WIN_MANIFESTS:
            shutil.copy2(os.path.join(RSRC, name), os.path.join(runtime, name))
        icons = os.path.join(runtime, 'Support', 'Sample Icons')
        os.makedirs(icons, exist_ok=True)
        for name in ('genericapp.ico', 'genericdoc.ico'):
            src = os.path.join(IDE_TOOLS, 'Resources', 'Sample Icons', name)
            if os.path.isfile(src):
                shutil.copy2(src, os.path.join(icons, name))
    return out


def main(argv):
    args = argv[1:]
    out = None
    if '--out' in args:
        i = args.index('--out')
        if i + 1 >= len(args):
            raise SystemExit('--out needs a folder')
        out = args[i + 1]
        del args[i:i + 2]
    if len(args) != 1:
        print(__doc__)
        raise SystemExit(2)
    platform, arch = platform_of(args[0])
    if platform == 'mac':
        out = out or os.path.join(ROOT, 'XT7-A-mac')
    else:
        out = out or os.path.join(ROOT, 'XT7-A-%s-%s' % (platform, arch))
    package(args[0], out)
    print('%s: the IDE is %s' % (out, ide_engine(platform)))


if __name__ == '__main__':
    main(sys.argv)
