"""Tests for tools/build_prebuilts.py: python3 -m unittest discover -s tests/tools"""

import hashlib
import io
import os
import re
import subprocess
import sys
import tarfile
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'tools'))
import build_prebuilts as bp  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def write(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'wb' if isinstance(data, bytes) else 'w') as f:
        f.write(data)


def readb(path):
    with open(path, 'rb') as f:
        return f.read()


def read(path):
    with open(path, encoding='utf-8') as f:
        return f.read()


class FakeResponse(io.BytesIO):
    def __enter__(self):
        return self

    def __exit__(self, *a):
        self.close()


class BuildPrebuiltsTest(unittest.TestCase):

    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = self._tmp.name
        self.addCleanup(self._tmp.cleanup)

    # --- sources -------------------------------------------------------

    def test_sources_file_names_official_https_downloads(self):
        sources = bp.read_sources()
        self.assertEqual(set(sources), {'openssl', 'curl'})
        version, url, _ = sources['openssl']
        self.assertTrue(version.startswith('3.5.'), version)
        self.assertTrue(url.startswith('https://github.com/openssl/openssl/releases/download/'))
        self.assertTrue(sources['curl'][1].startswith('https://github.com/curl/curl/releases/download/'))

    def test_sources_file_refuses_a_line_without_a_checksum(self):
        path = os.path.join(self.tmp, 'sources')
        write(path, 'openssl 3.5.9 https://example.org/o.tar.gz\n')
        with self.assertRaises(SystemExit):
            bp.read_sources(path)

    def test_sources_file_refuses_plain_http(self):
        path = os.path.join(self.tmp, 'sources')
        write(path, 'openssl 3.5.9 http://example.org/o.tar.gz %s\n' % ('0' * 64))
        with self.assertRaises(SystemExit):
            bp.read_sources(path)

    def test_fetch_accepts_a_matching_download_and_reuses_it(self):
        data = b'the source'
        sources = {'x': ('1', 'https://example.org/x-1.tar.gz', hashlib.sha256(data).hexdigest())}
        calls = []

        def urlopen(url):
            calls.append(url)
            return FakeResponse(data)
        path = bp.fetch_source('x', self.tmp, sources, urlopen)
        self.assertEqual(readb(path), data)
        bp.fetch_source('x', self.tmp, sources, urlopen)
        self.assertEqual(len(calls), 1)

    def test_fetch_refuses_a_download_that_does_not_match(self):
        sources = {'x': ('1', 'https://example.org/x-1.tar.gz', '0' * 64)}
        with self.assertRaises(SystemExit) as cm:
            bp.fetch_source('x', self.tmp, sources, lambda url: FakeResponse(b'tampered'))
        self.assertIn('refused', str(cm.exception))
        self.assertFalse(os.path.exists(os.path.join(self.tmp, 'downloads', 'x-1.tar.gz')))

    def test_unpack_refuses_a_member_outside_the_folder(self):
        archive = os.path.join(self.tmp, 'bad.tar.gz')
        with tarfile.open(archive, 'w:gz') as tar:
            info = tarfile.TarInfo('../escape.txt')
            info.size = 1
            tar.addfile(info, io.BytesIO(b'x'))
        with self.assertRaises(SystemExit):
            bp.unpack(archive, os.path.join(self.tmp, 'out'))
        self.assertFalse(os.path.exists(os.path.join(self.tmp, 'escape.txt')))

    def test_unpack_returns_the_top_folder(self):
        archive = os.path.join(self.tmp, 'ok.tar.gz')
        with tarfile.open(archive, 'w:gz') as tar:
            info = tarfile.TarInfo('lib-1.0/README')
            info.size = 2
            tar.addfile(info, io.BytesIO(b'hi'))
        top = bp.unpack(archive, os.path.join(self.tmp, 'out'))
        self.assertEqual(read(os.path.join(top, 'README')), 'hi')

    # --- configuration.h ----------------------------------------------

    def test_dispatch_names_only_available_configurations(self):
        text = bp.configuration_dispatch({'linux-x86_64': 'a', 'win32-x64': 'b'})
        self.assertIn('#  include "configuration-linux-x86_64.h"', text)
        self.assertIn('#  include "configuration-win32-x64.h"', text)
        self.assertNotIn('configuration-mac', text)
        self.assertIn('#  error', text)
        # Windows comes before the generic x86_64 test (MSVC on x64 does not
        # define __x86_64__, but clang-cl does).
        self.assertLess(text.index('win32-x64'), text.index('linux-x86_64'))

    def test_dispatch_puts_mac_before_linux(self):
        text = bp.configuration_dispatch({k: '' for k in ('linux-x86_64', 'mac-x86_64', 'mac-arm64', 'linux-arm64')})
        self.assertLess(text.index('mac-x86_64'), text.index('linux-x86_64'))
        self.assertLess(text.index('mac-arm64'), text.index('linux-arm64'))

    def test_dispatch_compiles_to_the_right_configuration(self):
        cc = None
        for c in ('cc', 'gcc', 'clang'):
            if subprocess.run(['which', c], capture_output=True).returncode == 0:
                cc = c
                break
        if cc is None:
            self.skipTest('no C compiler')
        inc = os.path.join(self.tmp, 'openssl')
        configs = {}
        for name in ('linux-x86_64', 'linux-arm64', 'linux-x86', 'linux-arm'):
            p = os.path.join(self.tmp, 'c-' + name)
            write(p, 'static const char *which = "%s";\n' % name)
            configs[name] = p
        write(os.path.join(self.tmp, 'h', 'x'), '')
        bp.write_headers(os.path.join(self.tmp, 'h'), configs, inc)
        out = subprocess.run([cc, '-E', '-I', self.tmp, '-x', 'c', '-'],
                             input='#include <openssl/configuration.h>\n',
                             capture_output=True, text=True, check=True).stdout
        m = re.search(r'which = "([^"]+)"', out)
        import platform
        machine = platform.machine()
        expected = {'x86_64': 'linux-x86_64', 'AMD64': 'linux-x86_64',
                    'aarch64': 'linux-arm64', 'arm64': 'linux-arm64'}.get(machine)
        if expected is None or sys.platform != 'linux':
            self.skipTest('not a Linux x86_64 or arm64 host')
        self.assertEqual(m.group(1), expected)

    # --- assemble ------------------------------------------------------

    def _built(self, name, folder, libs, config, curl=True, header=b'same'):
        b = os.path.join(self.tmp, 'built-' + name)
        for lib in libs:
            write(os.path.join(b, 'lib', folder, lib), b'new ' + lib.encode())
        write(os.path.join(b, 'include', 'openssl', 'evp.h'), header)
        write(os.path.join(b, 'include', 'configuration-%s.h' % config), 'conf ' + config)
        if curl:
            write(os.path.join(b, 'include', 'curl', 'curl.h'), 'curl 8')
        return b

    def _old(self):
        old = os.path.join(self.tmp, 'old')
        for lib in ('libcustomcrypto.a', 'libcustomssl.a', 'libcurl.a', 'libicuuc.a'):
            write(os.path.join(old, 'lib', 'linux', 'x86', lib), b'old')
        for lib in ('libcrypto.a', 'libssl.a'):  # stale 1.1.1 copies
            write(os.path.join(old, 'lib', 'linux', 'x86', lib), b'old')
        for lib in ('libeay32.lib', 'ssleay32.lib', 'libcustomcrypto.lib',
                    'libcurl_a.lib', 'revsecurity.def', 'sicuuc.lib'):
            write(os.path.join(old, 'lib', 'win32', 'x86', lib), b'old')
        write(os.path.join(old, 'lib', 'haiku', 'x86_64', 'libcustomcrypto.a'), b'old')
        write(os.path.join(old, 'include', 'openssl', 'opensslconf.h'), '1.1.1')
        write(os.path.join(old, 'include', 'unicode', 'uchar.h'), 'icu')
        write(os.path.join(old, 'include', 'curl', 'curl.h'), 'curl 7')
        return old

    def test_assemble_replaces_openssl_and_curl_and_keeps_icu(self):
        out = os.path.join(self.tmp, 'out')
        bp.assemble(self._old(), out, [
            self._built('lx86', 'linux/x86', ['libcustomcrypto.a', 'libcustomssl.a', 'libcurl.a'], 'linux-x86'),
            self._built('w86', 'win32/x86', ['libeay32.lib', 'ssleay32.lib', 'libcurl_a.lib'], 'win32-x86'),
        ])
        lx = os.path.join(out, 'lib', 'linux', 'x86')
        self.assertEqual(sorted(os.listdir(lx)), ['libcurl.a', 'libcustomcrypto.a', 'libcustomssl.a', 'libicuuc.a'])
        self.assertEqual(readb(os.path.join(lx, 'libcustomcrypto.a')), b'new libcustomcrypto.a')
        self.assertEqual(readb(os.path.join(lx, 'libicuuc.a')), b'old')
        w = os.path.join(out, 'lib', 'win32', 'x86')
        # The old revsecurity.def goes: the build makes it from ssl.stubs
        self.assertEqual(sorted(os.listdir(w)), ['libcurl_a.lib', 'libeay32.lib', 'sicuuc.lib', 'ssleay32.lib'])
        # A platform nothing was built for is left as it was
        self.assertTrue(os.path.exists(os.path.join(out, 'lib', 'haiku', 'x86_64', 'libcustomcrypto.a')))
        inc = os.path.join(out, 'include')
        self.assertEqual(sorted(os.listdir(os.path.join(inc, 'openssl'))),
                         ['configuration-linux-x86.h', 'configuration-win32-x86.h', 'configuration.h', 'evp.h'])
        self.assertEqual(read(os.path.join(inc, 'curl', 'curl.h')), 'curl 8')
        self.assertEqual(read(os.path.join(inc, 'unicode', 'uchar.h')), 'icu')

    def test_assemble_refuses_headers_that_differ_between_builds(self):
        with self.assertRaises(SystemExit):
            bp.assemble(self._old(), os.path.join(self.tmp, 'out'), [
                self._built('a', 'linux/x86', ['libcustomcrypto.a'], 'linux-x86'),
                self._built('b', 'linux/arm', ['libcustomcrypto.a'], 'linux-arm', header=b'other'),
            ])

    def test_assemble_accepts_crlf_headers_and_writes_lf(self):
        # The Windows builds write some generated headers with CRLF
        out = os.path.join(self.tmp, 'out')
        w = self._built('w', 'win32/x86', ['libeay32.lib'], 'win32-x86', header=b'Generated by makefile from include\\openssl\\a.h.in\r\nb\r\n')
        write(os.path.join(w, 'include', 'openssl', '__DECC_INCLUDE_PROLOGUE.H'), b'vms')
        bp.assemble(self._old(), out, [
            w, self._built('l', 'linux/x86', ['libcustomcrypto.a'], 'linux-x86', header=b'Generated by Makefile from include/openssl/a.h.in\nb\n'),
        ])
        inc = os.path.join(out, 'include', 'openssl')
        self.assertEqual(readb(os.path.join(inc, 'evp.h')), b'Generated by Makefile from include/openssl/a.h.in\nb\n')
        self.assertFalse(os.path.exists(os.path.join(inc, '__DECC_INCLUDE_PROLOGUE.H')))

    def test_assemble_keeps_curl_headers_when_a_build_has_none(self):
        out = os.path.join(self.tmp, 'out')
        bp.assemble(self._old(), out, [
            self._built('m', 'mac', ['libcustomcrypto.a', 'libcustomssl.a'], 'mac-arm64', curl=False),
        ])
        self.assertEqual(read(os.path.join(out, 'include', 'curl', 'curl.h')), 'curl 7')

    def test_assemble_refuses_an_existing_output(self):
        out = os.path.join(self.tmp, 'out')
        os.makedirs(out)
        with self.assertRaises(SystemExit):
            bp.assemble(self._old(), out, [self._built('a', 'linux/x86', ['libcurl.a'], 'linux-x86')])

    # --- targets -------------------------------------------------------

    def test_every_target_lands_where_the_gyp_files_link(self):
        gyp = read(os.path.join(ROOT, 'prebuilt', 'libopenssl.gyp'))
        for platform, spec in bp.TARGETS.items():
            names = bp.OUTPUT_NAMES[spec['kind']].values()
            for name in names:
                self.assertIn(name, bp.REPLACED)
            if spec['kind'] == 'win':
                self.assertIn('-llibeay32', gyp)
                self.assertIn('-lssleay32', gyp)
            elif spec['kind'] == 'mac':
                self.assertIn("'lib/mac/libcustomcrypto.a'", gyp)
            else:
                self.assertIn('-lcustomcrypto', gyp)

    def test_every_built_platform_has_a_configuration_to_dispatch_to(self):
        dispatched = {name for _, name in bp.CONFIG_DISPATCH}
        for platform, spec in bp.TARGETS.items():
            if spec['kind'] == 'mac':
                self.assertTrue({'mac-x86_64', 'mac-arm64'} <= dispatched)
            else:
                self.assertIn(platform, dispatched)

    def test_unknown_platform_is_refused(self):
        with self.assertRaises(SystemExit):
            bp.build('amiga', os.path.join(self.tmp, 'o'), os.path.join(self.tmp, 'w'))


if __name__ == '__main__':
    unittest.main()
