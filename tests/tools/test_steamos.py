"""Tests for tools/steamos_runtime.py and tools/ci/standalone_smoke.py:
python3 -m unittest discover -s tests/tools"""

import os
import re
import sys
import tempfile
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..', '..')
sys.path.insert(0, os.path.join(ROOT, 'tools'))
sys.path.insert(0, os.path.join(ROOT, 'tools', 'ci'))
import steamos_runtime as sr  # noqa: E402
import standalone_smoke  # noqa: E402


def write(path, text=''):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(text)


class Closure(unittest.TestCase):
    GRAPH = {
        'libgtk-x11-2.0.so.0': ['libgdk-x11-2.0.so.0', 'libglib-2.0.so.0', 'libc.so.6'],
        'libgdk-x11-2.0.so.0': ['libX11.so.6', 'libnew.so.1'],
        'libnew.so.1': ['libstdc++.so.6'],
        'libX11.so.6': ['libxcb.so.1'],
    }

    def run_closure(self, roots, graph=None):
        graph = graph or self.GRAPH
        return sr.closure(roots, lambda p: graph.get(os.path.basename(p), []),
                          lambda n: '/l/' + n if n in graph or n.startswith('lib') else None)

    def test_bundles_gtk2_and_what_the_host_lacks(self):
        found, missing = self.run_closure(['libgtk-x11-2.0.so.0'])
        self.assertEqual(sorted(found), ['libgdk-x11-2.0.so.0', 'libgtk-x11-2.0.so.0', 'libnew.so.1'])
        self.assertEqual(missing, [])

    def test_never_the_c_library_cxx_runtime_or_opengl(self):
        found, _ = self.run_closure(['libc.so.6', 'libstdc++.so.6', 'libGL.so.1', 'libgcc_s.so.1'])
        self.assertEqual(found, {})

    def test_stops_at_the_hosts_libraries(self):
        # libX11 is the host's, so its own needs (libxcb) are never visited
        seen = []
        sr.closure(['libX11.so.6'], lambda p: seen.append(p) or ['libxcb.so.1'],
                   lambda n: '/l/' + n)
        self.assertEqual(seen, [])

    def test_reports_what_it_cannot_find(self):
        found, missing = sr.closure(['libgtk-x11-2.0.so.0'], lambda p: ['libgone.so.9'],
                                    lambda n: None if n == 'libgone.so.9' else '/l/' + n)
        self.assertEqual(missing, ['libgone.so.9'])

    def test_roots_are_what_the_engine_opens(self):
        # every root is a library engine/src/linux.stubs names
        with open(os.path.join(ROOT, 'engine', 'src', 'linux.stubs'), encoding='utf-8') as f:
            stubs = set(re.findall(r'lib[\w+.-]+\.so(?:\.\d+)*', f.read()))
        self.assertEqual(sorted(set(sr.ROOTS) - stubs), [])
        self.assertIn('libgtk-x11-2.0.so.0', sr.ROOTS)
        self.assertNotIn('libgtk-x11-2.0.so.0', sr.STEAMOS_HAS)
        self.assertNotIn('libgdk-x11-2.0.so.0', sr.STEAMOS_HAS)


CACHE = '''# GdkPixbuf Image Loader Modules file
# Automatically generated file, do not edit

"/usr/lib/x86_64-linux-gnu/gdk-pixbuf-2.0/2.10.0/loaders/libpixbufloader-bmp.so"
"bmp" 5 "gdk-pixbuf" "BMP" "LGPL"
"image/bmp" ""
"bmp" ""
"BM" "" 100

"/usr/lib/x86_64-linux-gnu/gdk-pixbuf-2.0/2.10.0/loaders/libpixbufloader-svg.so"
"svg" 6 "gdk-pixbuf" "SVG" "LGPL"
"image/svg+xml" ""
"svg" ""
"<svg" "*    " 100
'''


class Loaders(unittest.TestCase):
    def test_keeps_the_common_formats_only(self):
        self.assertTrue(sr.loader_wanted('libpixbufloader-png.so'))
        self.assertTrue(sr.loader_wanted('libpixbufloader-xpm.so'))
        self.assertFalse(sr.loader_wanted('libpixbufloader-svg.so'))
        self.assertFalse(sr.loader_wanted('libpixbufloader-tiff.so'))
        self.assertFalse(sr.loader_wanted('libsomething.so'))

    def test_cache_points_into_the_apps_lib_folder(self):
        text = sr.relative_cache(CACHE, {'libpixbufloader-bmp.so'})
        self.assertIn('"lib/gdk-pixbuf-2.0/2.10.0/loaders/libpixbufloader-bmp.so"', text)
        self.assertIn('"bmp" 5 "gdk-pixbuf" "BMP" "LGPL"', text)
        self.assertNotIn('/usr/lib', text)
        self.assertNotIn('svg', text)


class Make(unittest.TestCase):
    def test_runtime_is_the_linux_runtime_plus_lib(self):
        with tempfile.TemporaryDirectory() as d:
            pkg = os.path.join(d, 'XT7-A-linux-x86_64')
            linux = os.path.join(pkg, 'Runtime', 'Linux', 'x86-64')
            write(os.path.join(linux, 'Standalone'), 'engine')
            write(os.path.join(linux, 'Externals', 'Externals.txt'), 'XML,revxml.so\n')
            libdir = os.path.join(d, 'libs')
            for name in sr.ROOTS + ['libextra.so.1']:
                write(os.path.join(libdir, name), name)
            write(os.path.join(libdir, sr.LOADER_DIR, 'loaders', 'libpixbufloader-bmp.so'), 'bmp')
            write(os.path.join(libdir, sr.LOADER_DIR, 'loaders', 'libpixbufloader-svg.so'), 'svg')
            write(os.path.join(libdir, sr.LOADER_DIR, 'loaders.cache'),
                  CACHE.replace('/usr/lib/x86_64-linux-gnu', libdir))
            graph = {'libgtk-x11-2.0.so.0': ['libextra.so.1', 'libglib-2.0.so.0']}
            with mock.patch.object(sr, 'needed', lambda p: graph.get(os.path.basename(p), [])):
                target, libs, loaders = sr.make(pkg, libdir)
            self.assertEqual(target, os.path.join(pkg, 'Runtime', 'SteamOS', 'x86-64'))
            self.assertTrue(os.path.isfile(os.path.join(target, 'Standalone')))
            self.assertTrue(os.access(os.path.join(target, 'Standalone'), os.X_OK))
            self.assertTrue(os.path.isfile(os.path.join(target, 'Externals', 'Externals.txt')))
            self.assertIn('libextra.so.1', libs)
            self.assertIn('libgtk-x11-2.0.so.0', libs)
            self.assertNotIn('libglib-2.0.so.0', libs)
            self.assertEqual(loaders, ['libpixbufloader-bmp.so'])
            with open(os.path.join(target, 'lib', sr.LOADER_DIR, 'loaders.cache')) as f:
                self.assertNotIn(libdir, f.read())
            # the Linux runtime itself is untouched
            self.assertFalse(os.path.exists(os.path.join(linux, 'lib')))
            # and the libraries' licences go with them
            self.assertTrue(os.path.isfile(os.path.join(target, 'lib', 'licenses', 'README.txt')))


class Licences(unittest.TestCase):
    def test_each_package_s_copyright_file_and_the_lgpl_texts_go_along(self):
        with tempfile.TemporaryDirectory() as d:
            docs = os.path.join(d, 'doc')
            write(os.path.join(docs, 'libgtk2.0-0t64', 'copyright'), 'GTK notice')
            write(os.path.join(docs, 'libxft2', 'copyright'), 'Xft notice')
            texts = os.path.join(d, 'texts')
            for name in sr.LICENCE_TEXTS:
                write(os.path.join(texts, name), name)
            owners = {'/l/libgtk-x11-2.0.so.0': 'libgtk2.0-0t64', '/l/libgdk-x11-2.0.so.0': 'libgtk2.0-0t64',
                      '/l/libXft.so.2': 'libxft2', '/l/libmystery.so.1': None, '/l/libnodoc.so.1': 'nodoc'}
            dest = os.path.join(d, 'lib', 'licenses')
            written = sr.copy_licences(list(owners), dest, owner=owners.get, docs=docs, texts=texts)
            self.assertEqual(sorted(written), sorted(
                ['libgtk2.0-0t64.txt', 'libxft2.txt', 'README.txt'] + sr.LICENCE_TEXTS))
            self.assertEqual(sorted(os.listdir(dest)), sorted(written))
            with open(os.path.join(dest, 'libgtk2.0-0t64.txt')) as f:
                self.assertEqual(f.read(), 'GTK notice')

    def test_the_lgpl_texts_are_in_the_tree(self):
        for name in sr.LICENCE_TEXTS:
            self.assertTrue(os.path.isfile(os.path.join(sr.TEXTS, name)), name)

    def test_the_package_is_read_from_dpkg_s_answer(self):
        def run(answer, code=0):
            def fake(cmd, **kw):
                self.assertEqual(cmd[:2], ['dpkg-query', '-S'])
                return mock.Mock(returncode=code, stdout=answer)
            return fake
        self.assertEqual(sr.owning_package('/x', run('libgtk2.0-0t64:amd64: /x\n')), 'libgtk2.0-0t64')
        self.assertEqual(sr.owning_package('/x', run('zlib1g: /x\n')), 'zlib1g')
        self.assertIsNone(sr.owning_package('/x', run('', 1)))

        def no_dpkg(cmd, **kw):
            raise FileNotFoundError('dpkg-query')
        self.assertIsNone(sr.owning_package('/x', no_dpkg))

    def test_refuses_a_machine_without_gtk2(self):
        with tempfile.TemporaryDirectory() as d:
            pkg = os.path.join(d, 'p')
            write(os.path.join(pkg, 'Runtime', 'Linux', 'x86-64', 'Standalone'), 'engine')
            libdir = os.path.join(d, 'empty')
            os.makedirs(libdir)
            with mock.patch.object(sr, 'needed', lambda p: []), \
                    mock.patch.object(sr, 'finder', lambda dirs: (lambda n: None)):
                with self.assertRaises(SystemExit) as e:
                    sr.make(pkg, libdir)
            self.assertIn('libgtk-x11-2.0.so.0', str(e.exception))

    def test_refuses_a_package_that_is_not_linux(self):
        with tempfile.TemporaryDirectory() as d:
            with self.assertRaises(SystemExit):
                sr.make(d)


class Report(unittest.TestCase):
    def test_gtk_from_the_apps_lib_passes(self):
        report = '7.4.3\nLinux\nlib\t/app/lib/libgtk-x11-2.0.so.0\nlib\t/app/lib/libgdk-x11-2.0.so.0\n'
        self.assertEqual(standalone_smoke.check_report(report, True), [])

    def test_gtk_from_the_host_fails(self):
        report = ('7.4.3\nLinux\nlib\t/usr/lib/libgtk-x11-2.0.so.0\n'
                  'lib\t/app/lib/libgdk-x11-2.0.so.0\n')
        problems = standalone_smoke.check_report(report, True)
        self.assertEqual(len(problems), 1)
        self.assertIn('/usr/lib/libgtk-x11-2.0.so.0', problems[0])

    def test_no_gtk_fails(self):
        problems = standalone_smoke.check_report('7.4.3\nLinux\n', True)
        self.assertEqual(len(problems), 2)

    def test_an_empty_report_fails(self):
        self.assertEqual(len(standalone_smoke.check_report('', True)), 1)

    def test_wrong_platform_fails(self):
        report = '7.4.3\nFreeBSD\n'
        self.assertIn('FreeBSD', standalone_smoke.check_report(report, False)[0])


if __name__ == '__main__':
    unittest.main()
