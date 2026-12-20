"""Tests for tools/runtimes.py: python3 -m unittest discover -s tests/tools"""

import io
import os
import stat
import sys
import tarfile
import tempfile
import unittest
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
import runtimes  # noqa: E402


def add_tar(tar, name, data=b'', mode=0o644, link=None):
    info = tarfile.TarInfo(name)
    if link:
        info.type = tarfile.SYMTYPE
        info.linkname = link
        tar.addfile(info)
        return
    info.size = len(data)
    info.mode = mode
    tar.addfile(info, io.BytesIO(data))


class Gather(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dist = self.tmp.name
        with tarfile.open(os.path.join(self.dist, 'XT7-A-linux-x86_64.tar.gz'), 'w:gz') as tar:
            add_tar(tar, 'XT7-A-linux-x86_64/xt7a', b'ide', 0o755)
            add_tar(tar, 'XT7-A-linux-x86_64/Toolset/home.rev', b'home')
            add_tar(tar, 'XT7-A-linux-x86_64/Runtime/Linux/x86-64/Standalone', b'lin', 0o755)
            add_tar(tar, 'XT7-A-linux-x86_64/Runtime/SteamOS/x86-64/Standalone', b'lin', 0o755)
            add_tar(tar, 'XT7-A-linux-x86_64/Runtime/SteamOS/x86-64/lib/libgtk-x11-2.0.so.0', b'gtk', 0o755)
        with zipfile.ZipFile(os.path.join(self.dist, 'XT7-A-windows-x64.zip'), 'w') as z:
            z.writestr('XT7-A-windows-x64/xt7a.exe', b'ide')
            z.writestr('XT7-A-windows-x64\\Runtime\\Windows\\x86-64\\Standalone.exe', b'win')
        with zipfile.ZipFile(os.path.join(self.dist, 'XT7-A-mac.zip'), 'w') as z:
            for arch in ('x86-64', 'arm64'):
                base = 'xt7a.app/Contents/Tools/Runtime/Mac OS X/%s/Standalone.app/Contents/' % arch
                info = zipfile.ZipInfo(base + 'MacOS/Standalone-Community')
                info.create_system = 3
                info.external_attr = (stat.S_IFREG | 0o755) << 16
                z.writestr(info, b'mac')
                link = zipfile.ZipInfo(base + 'Frameworks/Current')
                link.create_system = 3
                link.external_attr = (stat.S_IFLNK | 0o777) << 16
                z.writestr(link, b'A')
            # a Runtime folder deeper in the IDE is not the package's
            z.writestr('xt7a.app/Contents/Tools/Toolset/x/Runtime/y/Standalone', b'no')
        bsd = os.path.join(self.dist, 'runtime-freebsd-x86_64', 'Runtime', 'FreeBSD', 'x86-64')
        os.makedirs(bsd)
        with open(os.path.join(bsd, 'Standalone'), 'wb') as f:
            f.write(b'bsd')
        os.chmod(os.path.join(bsd, 'Standalone'), 0o755)

    def tearDown(self):
        self.tmp.cleanup()

    def test_every_platforms_runtime_is_gathered(self):
        files = runtimes.gather(self.dist)
        self.assertEqual(runtimes.engines(files), [
            'FreeBSD/x86-64', 'Linux/x86-64', 'Mac OS X/arm64', 'Mac OS X/x86-64',
            'SteamOS/x86-64', 'Windows/x86-64'])
        self.assertNotIn('Runtime/y/Standalone', files)
        self.assertFalse(any('xt7a' in n or 'Toolset' in n for n in files))
        self.assertIn('Runtime/SteamOS/x86-64/lib/libgtk-x11-2.0.so.0', files)

    def test_the_zip_keeps_modes_and_links(self):
        out = os.path.join(self.dist, 'XT7-A-runtimes.zip')
        runtimes.write(runtimes.gather(self.dist), out)
        with zipfile.ZipFile(out) as z:
            modes = {i.filename: i.external_attr >> 16 for i in z.infolist()}
            self.assertEqual(modes['Runtime/Linux/x86-64/Standalone'] & 0o777, 0o755)
            if os.name != 'nt':  # Windows' files have no executable bit to keep
                self.assertEqual(modes['Runtime/FreeBSD/x86-64/Standalone'] & 0o777, 0o755)
            link = 'Runtime/Mac OS X/arm64/Standalone.app/Contents/Frameworks/Current'
            self.assertTrue(stat.S_ISLNK(modes[link]))
            self.assertEqual(z.read(link), b'A')
            readme = z.read('README.txt').decode()
            self.assertIn('My XT7A', readme)
            self.assertIn('FreeBSD/x86-64', readme)
        # a second run reads its own zip as no download
        self.assertEqual(runtimes.engines(runtimes.gather(self.dist))[0], 'FreeBSD/x86-64')

    def test_two_different_files_at_one_place_stop_it(self):
        with tarfile.open(os.path.join(self.dist, 'XT7-A-linux-arm64.tar.gz'), 'w:gz') as tar:
            add_tar(tar, 'XT7-A-linux-arm64/Runtime/Linux/x86-64/Standalone', b'other', 0o755)
        with self.assertRaises(SystemExit) as e:
            runtimes.gather(self.dist)
        self.assertIn('Runtime/Linux/x86-64/Standalone', str(e.exception))


class IdeFindsThem(unittest.TestCase):
    def test_the_builder_falls_back_to_the_users_runtime_folder(self):
        path = os.path.join(HERE, '..', '..', 'ide', 'Tools', 'Toolset', 'libraries',
                            'revsaveasstandalone.livecodescript')
        with open(path, encoding='utf-8') as f:
            text = f.read()
        self.assertIn('private command revUserRuntimeFallback @rEngines, pPlatform, pRuntime', text)
        self.assertIn('revUserRuntimeFallback tEngineSourceFile, tPlatform, revEnvironmentRuntimePath()',
                      text)


if __name__ == '__main__':
    unittest.main()
