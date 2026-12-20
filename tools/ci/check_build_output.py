#!/usr/bin/env python3
"""Check that a build's output folder holds every engine and external.

    python3 tools/ci/check_build_output.py win-x64-bin
    python3 tools/ci/check_build_output.py linux-x86_64-bin
    python3 tools/ci/check_build_output.py freebsd-x86_64-bin

The folder's name says the platform. A missing file fails the check, so a
build that silently skipped a target does not pass CI. With --server-test the
server engine also runs every tests/smoke/*.lc, and each must print what
its .expected file says (server-smoke: the language; crypto-compat:
encrypt, decrypt and the digests, as OpenSSL 1.1.1 gave them;
damaged-images: pictures that crashed or hung OXT Lite 7). A script finds
its input files under $XT7A_SMOKE_DIR, the tests/smoke folder.
"""

import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

ENGINES = ['xt7a', 'standalone-community', 'installer', 'server-community']
EXTERNALS = ['revsecurity', 'revdb', 'revxml', 'revzip', 'revpdfprinter',
             'dbsqlite', 'dbmysql', 'dbodbc', 'dbpostgresql']
WINDOWS_ONLY = ['revbrowser', 'revfont', 'revspeech', 'revvideograbber']
# The libraries tools/build-haiku.sh builds into lib/, which the Haiku
# engines load when they run
HAIKU_HELPERS = ['libhaiku_file_dialog.so', 'libhaiku_color_dialog.so',
                 'libhaiku_menus.so', 'libhaiku_ui_color.so', 'libhaiku_audio.so',
                 'libhaiku_video.so',
                 # thirdparty/haiku-runtime, as the engine asks for them
                 'libX11.so.6', 'libgdk-x11-2.0.so.0', 'libgtk-x11-2.0.so.0', 'libatk-1.0.so.0']
# On macOS the GUI engines are app bundles and the externals loadable
# bundles, as the gyp files name them; revsecurity is a plain dylib.
MAC_ENGINES = ['xt7a.app', 'Standalone-Community.app', 'Installer.app', 'server-community']
# No revvideograbber on macOS: it needs QuickTime, which macOS 10.15 removed
MAC_ONLY = ['revbrowser', 'revfont', 'revspeech']


def expected_files(folder):
    name = os.path.basename(os.path.normpath(folder))
    if name.startswith('win-'):
        return ([e + '.exe' for e in ENGINES] +
                [x + '.dll' for x in EXTERNALS + WINDOWS_ONLY])
    if name.startswith('linux-') or name == 'freebsd-x86_64-bin':
        return ENGINES + [x + '.so' for x in EXTERNALS]
    if name == 'haiku-x86_64-bin':
        return ENGINES + [x + '.so' for x in EXTERNALS] + ['lib/' + h for h in HAIKU_HELPERS]
    if name == 'mac-bin':
        return (MAC_ENGINES + ['revsecurity.dylib'] +
                [x + '.bundle' for x in EXTERNALS + MAC_ONLY if x != 'revsecurity'])
    raise SystemExit('cannot tell the platform from the folder name %r' % name)


def server_test(folder):
    """Run every tests/smoke/*.lc; each must print its .expected exactly."""
    name = os.path.basename(os.path.normpath(folder))
    exe = os.path.join(folder, 'server-community' + ('.exe' if name.startswith('win-') else ''))
    smoke = os.path.join(ROOT, 'tests', 'smoke')
    scripts = sorted(f for f in os.listdir(smoke) if f.endswith('.lc'))
    ok = bool(scripts)
    for script in scripts:
        base = script[:-3]
        with open(os.path.join(smoke, base + '.expected'), encoding='utf-8') as f:
            expected = f.read().replace('\r\n', '\n').strip()
        # A script finds its input files under $XT7A_SMOKE_DIR, given with
        # forward slashes, the engine's own separator on every platform
        env = dict(os.environ, XT7A_SMOKE_DIR=smoke.replace(os.sep, '/'))
        result = subprocess.run([exe, os.path.join(smoke, script)], capture_output=True,
                                timeout=300, env=env)
        output = result.stdout.decode('utf-8', 'replace').replace('\r\n', '\n').replace('\r', '\n').strip()
        if result.returncode != 0 or output != expected:
            print('%s failed (exit %d)' % (base, result.returncode))
            exp_lines, got_lines = expected.split('\n'), output.split('\n')
            for i in range(max(len(exp_lines), len(got_lines))):
                e = exp_lines[i] if i < len(exp_lines) else '<none>'
                g = got_lines[i] if i < len(got_lines) else '<none>'
                if e != g:
                    print('  line %d\n    expected: %s\n    got:      %s' % (i + 1, e, g))
            if result.stderr:
                print('--- stderr\n%s' % result.stderr.decode('utf-8', 'replace'))
            ok = False
        else:
            print('%s passed' % base)
    return ok


def main(argv):
    args = [a for a in argv[1:] if not a.startswith('--')]
    if len(args) != 1:
        print(__doc__)
        return 2
    folder = args[0]
    missing = [f for f in expected_files(folder) if not os.path.exists(os.path.join(folder, f))]
    for f in missing:
        print('missing: %s' % os.path.join(folder, f))
    ok = not missing
    if ok:
        print('%s: all %d engines and externals are there' % (folder, len(expected_files(folder))))
    if ok and '--server-test' in argv:
        ok = server_test(folder)
    return 0 if ok else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv))
