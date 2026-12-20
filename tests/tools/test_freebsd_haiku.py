"""Tests for the FreeBSD and Haiku builds: tools/freebsd_sysroot.py,
tools/haiku_sysroot.py, their targets in tools/build_prebuilts.py, their
layouts in tools/package.py and tools/ci/check_build_output.py, and the
virtual machine runners tools/ci/freebsd_vm.py and tools/ci/haiku_vm.py.

    python3 -m unittest discover -s tests/tools"""

import hashlib
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
sys.path.insert(0, os.path.join(ROOT, 'tools', 'ci'))
import build_prebuilts as bp  # noqa: E402
import check_build_output  # noqa: E402
import freebsd_sysroot  # noqa: E402
import freebsd_vm  # noqa: E402
import haiku_sysroot  # noqa: E402
import haiku_vm  # noqa: E402
import ide_smoke  # noqa: E402
import package  # noqa: E402


def write(path, data=''):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'wb' if isinstance(data, bytes) else 'w') as f:
        f.write(data)


def read(path):
    with open(path, encoding='utf-8') as f:
        return f.read()


class Temp(unittest.TestCase):

    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = self._tmp.name
        self.addCleanup(self._tmp.cleanup)


class FreeBSDSysrootTest(Temp):

    def test_pkg_base32_is_little_endian_five_bits_a_letter(self):
        self.assertEqual(freebsd_sysroot.pkg_base32(b'\0\0'), 'yyyy')
        # the lowest five bits come first
        self.assertEqual(freebsd_sysroot.pkg_base32(b'\x01'), 'by')
        self.assertEqual(freebsd_sysroot.pkg_base32(b'\x1f'), '9y')
        self.assertEqual(freebsd_sysroot.pkg_base32(b'\x20'), 'yb')
        # BLAKE2b-512, as the catalogue gives it: 103 letters
        self.assertEqual(len(freebsd_sysroot.pkg_base32(bytes(64))), 103)

    def test_pkg_sum_follows_the_form_the_catalogue_uses(self):
        path = os.path.join(self.tmp, 'a.pkg')
        write(path, b'package')
        blake = freebsd_sysroot.pkg_sum(path, '2$whatever')
        self.assertEqual(blake, '2$' + freebsd_sysroot.pkg_base32(hashlib.blake2b(b'package').digest()))
        self.assertEqual(freebsd_sysroot.pkg_sum(path, 'ab' * 32), hashlib.sha256(b'package').hexdigest())

    def test_manifest_sum(self):
        text = 'base.txz\t%s\t12\tbase\t"Base system"\ton\nkernel.txz\t%s\t3\tkernel\t""\ton\n' % ('a' * 64, 'b' * 64)
        self.assertEqual(freebsd_sysroot.manifest_sum(text, 'base.txz'), 'a' * 64)
        with self.assertRaises(SystemExit):
            freebsd_sysroot.manifest_sum(text, 'lib32.txz')

    def test_packagesite_entries_and_resolve(self):
        text = '\n'.join(json.dumps(e) for e in [
            {'name': 'libX11', 'repopath': 'All/libX11-1.8.pkg', 'sum': '2$abc'},
            {'name': 'glib', 'path': 'All/glib-2.80.pkg', 'sum': 'f' * 64},
        ]) + '\n\n'
        entries = freebsd_sysroot.packagesite_entries(text)
        self.assertEqual(entries['libX11'], ('All/libX11-1.8.pkg', '2$abc'))
        self.assertEqual(entries['glib'], ('All/glib-2.80.pkg', 'f' * 64))
        self.assertEqual(freebsd_sysroot.resolve(entries, ['glib', 'libX11']),
                         [('glib', 'All/glib-2.80.pkg', 'f' * 64), ('libX11', 'All/libX11-1.8.pkg', '2$abc')])
        with self.assertRaises(SystemExit):
            freebsd_sysroot.resolve(entries, ['pango'])

    def test_downloads_are_https_or_a_checked_mirror(self):
        self.assertTrue(freebsd_sysroot.PKG_URL.startswith('https://'))
        # base.txz is checked against the release's MANIFEST, so a plain
        # http mirror is acceptable for it
        self.assertTrue(all(u.startswith(('https://', 'http://')) for u in freebsd_sysroot.RELEASE_URLS))

    def test_check_names_what_is_missing(self):
        with self.assertRaises(SystemExit) as e:
            freebsd_sysroot.check(self.tmp)
        self.assertIn('stdio.h', str(e.exception))


class HaikuSysrootTest(Temp):

    LISTING = (
        'repository: HaikuPorts\n'
        '\tname: xlibe\n'
        '\tversion: 1.0~git-6\n'
        '\tarchitecture: x86_64\n'
        '\tchecksum: %s\n'
        '\tname: pango\n'
        '\tversion: 1.52.2-1\n'
        '\tarchitecture: x86_64\n'
        '\tchecksum: %s\n'
        '\tname: nochecksum\n'
        '\tversion: 1-1\n'
    ) % ('1' * 64, '2' * 64)

    def test_repo_entries(self):
        entries = haiku_sysroot.repo_entries(self.LISTING)
        self.assertEqual(entries['xlibe'], ('1.0~git-6', 'x86_64', '1' * 64))
        self.assertEqual(entries['pango'], ('1.52.2-1', 'x86_64', '2' * 64))
        self.assertNotIn('nochecksum', entries)

    def test_package_url(self):
        self.assertEqual(haiku_sysroot.package_url('https://r/x86_64/current', 'pango', '1.52.2-1', 'x86_64'),
                         'https://r/x86_64/current/packages/pango-1.52.2-1-x86_64.hpkg')

    def test_toolchain_downloads_are_https_and_pinned(self):
        for entry in haiku_sysroot.TOOLS:
            text = repr(entry)
            self.assertIn('https://', text)
            self.assertRegex(text, r'[0-9a-f]{64}')


class PrebuiltTargetsTest(unittest.TestCase):

    def test_targets_exist(self):
        for name in ('freebsd-x86_64', 'haiku-x86_64'):
            self.assertIn(name, bp.TARGETS)

    def test_freebsd_and_haiku_come_before_the_plain_x86_64_test(self):
        text = bp.configuration_dispatch({k: '' for k in ('linux-x86_64', 'freebsd-x86_64', 'haiku-x86_64')})
        self.assertLess(text.index('freebsd-x86_64'), text.index('linux-x86_64'))
        self.assertLess(text.index('haiku-x86_64'), text.index('linux-x86_64'))
        self.assertIn('defined(__FreeBSD__)', text)
        self.assertIn('defined(__HAIKU__)', text)

    def test_cross_paths_follow_the_environment(self):
        paths = bp.cross_paths({'FREEBSD_SYSROOT': '/fb', 'HAIKU_CROSS_DIR': '/hk'})
        self.assertEqual(paths['freebsd_sysroot'], '/fb')
        self.assertEqual(paths['haiku_tools'], os.path.join('/hk', 'cross-tools-x86_64'))
        self.assertEqual(paths['haiku_sysroot'], os.path.join('/hk', 'sysroot'))
        self.assertEqual(bp.cross_paths({'HAIKU_CROSS_DIR': '/hk', 'HAIKU_SYSROOT': '/s'})['haiku_sysroot'], '/s')
        defaults = bp.cross_paths({})
        self.assertTrue(defaults['freebsd_sysroot'].endswith(os.path.join('thirdparty', 'BSD', 'freebsd-sysroot')))

    def test_fill_reaches_into_lists_and_dicts(self):
        paths = {'freebsd_sysroot': '/fb', 'haiku_tools': '/t', 'haiku_sysroot': '/s'}
        self.assertEqual(bp.fill(['--sysroot={freebsd_sysroot}', 3], paths), ['--sysroot=/fb', 3])
        self.assertEqual(bp.fill({'CC': '{haiku_tools}/gcc --sysroot={haiku_sysroot}'}, paths),
                         {'CC': '/t/gcc --sysroot=/s'})
        # every target's arguments can be filled
        for target in bp.TARGETS.values():
            bp.fill(target, paths)


class PackageLayoutTest(Temp):

    def setUp(self):
        super().setUp()
        self.ide = os.path.join(self.tmp, 'ide-tools')
        write(os.path.join(self.ide, 'Toolset', 'home.rev'), 'home')
        saved = package.IDE_TOOLS
        package.IDE_TOOLS = self.ide
        self.addCleanup(setattr, package, 'IDE_TOOLS', saved)

    def make_bin(self, name):
        platform, arch = package.platform_of(name)
        folder = os.path.join(self.tmp, name)
        files, _ = package.layout(platform, arch)
        for src in {s for s, _ in files}:
            if src == 'lib':
                write(os.path.join(folder, 'lib', 'libhaiku_menus.so'), 'menus')
            else:
                write(os.path.join(folder, src), 'built ' + src)
        return folder

    def run_package(self, bin_folder):
        out = os.path.join(self.tmp, 'out')
        with redirect_stdout(io.StringIO()):
            package.package(bin_folder, out)
        return out

    def test_platforms_from_folder_names(self):
        self.assertEqual(package.platform_of('freebsd-x86_64-bin'), ('freebsd', 'x86_64'))
        self.assertEqual(package.platform_of('/x/haiku-x86_64-bin/'), ('haiku', 'x86_64'))
        for bad in ('freebsd-arm64-bin', 'haiku-x86-bin'):
            with self.assertRaises(SystemExit):
                package.platform_of(bad)

    def test_freebsd_package(self):
        out = self.run_package(self.make_bin('freebsd-x86_64-bin'))
        self.assertEqual(read(os.path.join(out, 'xt7a')), 'built xt7a')
        runtime = os.path.join(out, 'Runtime', 'FreeBSD', 'x86-64')
        self.assertEqual(read(os.path.join(runtime, 'Standalone')), 'built standalone-community')
        self.assertTrue(os.path.isfile(os.path.join(runtime, 'Externals', 'revxml.so')))
        self.assertTrue(os.path.isfile(os.path.join(out, 'Toolset', 'home.rev')))

    def test_haiku_package_has_lib_beside_the_ide_and_the_standalone(self):
        out = self.run_package(self.make_bin('haiku-x86_64-bin'))
        runtime = os.path.join(out, 'Runtime', 'Haiku', 'x86_64')
        self.assertEqual(read(os.path.join(runtime, 'Standalone')), 'built standalone-community')
        self.assertEqual(read(os.path.join(out, 'lib', 'libhaiku_menus.so')), 'menus')
        self.assertEqual(read(os.path.join(runtime, 'lib', 'libhaiku_menus.so')), 'menus')

    def test_runtime_folders_are_the_ones_save_as_standalone_reads(self):
        with open(os.path.join(ROOT, 'ide-support', 'revsaveasstandalone.livecodescript'),
                  encoding='utf-8', errors='replace') as f:
            script = f.read()
        for key in (('freebsd', 'x86_64'), ('haiku', 'x86_64')):
            self.assertIn('/%s/%s/Standalone' % package.RUNTIME_FOLDERS[key], script)

    def test_build_output_lists(self):
        freebsd = check_build_output.expected_files('freebsd-x86_64-bin')
        self.assertIn('xt7a', freebsd)
        self.assertIn('revxml.so', freebsd)
        haiku = check_build_output.expected_files('haiku-x86_64-bin')
        self.assertIn('lib/libhaiku_file_dialog.so', haiku)
        self.assertIn('lib/libhaiku_menus.so', haiku)
        self.assertFalse([f for f in freebsd if f.startswith('lib/')])

    def test_the_ide_smoke_test_treats_them_as_x11_platforms(self):
        self.assertTrue('freebsd14'.startswith(ide_smoke.X11_PLATFORMS))
        self.assertTrue('haiku1'.startswith(ide_smoke.X11_PLATFORMS))
        self.assertFalse('darwin'.startswith(ide_smoke.X11_PLATFORMS))


class VirtualMachineTest(Temp):

    def test_freebsd_checksum_file(self):
        text = 'SHA256 (%s) = %s\nSHA256 (other.xz) = %s\n' % (freebsd_vm.IMAGE, 'c' * 64, 'd' * 64)
        self.assertEqual(freebsd_vm.checksum_for(text, freebsd_vm.IMAGE), 'c' * 64)
        with self.assertRaises(SystemExit):
            freebsd_vm.checksum_for(text, 'missing.xz')

    def test_freebsd_cloud_init_lets_in_only_the_key(self):
        data = freebsd_vm.user_data('ssh-ed25519 AAAA test\n')
        self.assertTrue(data.startswith('#cloud-config\n'))
        self.assertIn('  - echo "ssh-ed25519 AAAA test" > /root/.ssh/authorized_keys\n', data)
        self.assertIn('PermitRootLogin prohibit-password', data)
        self.assertIn('PasswordAuthentication no', data)

    def test_haiku_checksum_file_in_both_forms(self):
        name = haiku_vm.IMAGE
        self.assertEqual(haiku_vm.checksum_of('SHA256 (%s) = %s' % (name, 'e' * 64), name), 'e' * 64)
        self.assertEqual(haiku_vm.checksum_of('%s  %s\n' % ('f' * 64, name), name), 'f' * 64)
        with self.assertRaises(SystemExit):
            haiku_vm.checksum_of('%s  other.iso' % ('f' * 64), name)

    def test_haiku_partition_is_found_in_the_mbr(self):
        mbr = bytearray(512)
        entry = bytes([0x80, 0, 0, 0, 0xeb, 0, 0, 0]) + (12288).to_bytes(4, 'little') + (2867200).to_bytes(4, 'little')
        mbr[446 + 16:446 + 32] = entry
        mbr[510:512] = b'\x55\xaa'
        path = os.path.join(self.tmp, 'any.iso')
        write(path, bytes(mbr))
        self.assertEqual(haiku_vm.bfs_partition(path), (12288 * 512, (12288 + 2867200) * 512))
        mbr[446 + 20] = 0x0c
        write(path, bytes(mbr))
        with self.assertRaises(SystemExit):
            haiku_vm.bfs_partition(path)

    def test_haiku_boot_script_runs_both_tests_and_shuts_down(self):
        script = haiku_vm.boot_script('XT7-A-haiku-x86_64', 'haiku-x86_64-bin')
        self.assertTrue(script.startswith('#!/bin/sh\n'))
        self.assertIn('check_build_output.py haiku-x86_64-bin --server-test', script)
        self.assertIn('ide_smoke.py XT7-A-haiku-x86_64 haiku-x86_64-bin', script)
        self.assertIn('pkgman install -y xlibe', script)
        self.assertTrue(script.rstrip().endswith('shutdown -q'))


@unittest.skipUnless(os.name == 'posix' and shutil.which('sh'), 'needs a POSIX sh')
class PackageInstallRetryTest(Temp):
    """The machines fetch their packages over the network, which can fail
    for a moment: 7.4.3's tag build lost its Haiku test to one "Server not
    found". Each install is tried again before the run gives up. These run
    the very shell the machines run, with fake pkgman, pkg and sleep."""

    def fakes(self, tool, fails):
        """a fake `tool` whose install (or any call, for pkg's bootstrap and
        update) fails the first `fails` times; it counts its calls"""
        bin_dir = os.path.join(self.tmp, 'bin')
        os.makedirs(bin_dir, exist_ok=True)
        count = os.path.join(self.tmp, tool + '.count')
        write(os.path.join(bin_dir, tool),
              '#!/bin/sh\n'
              'case "$*" in *install*) ;; *) exit 0 ;; esac\n'
              'n=$(cat %s 2>/dev/null || echo 0); n=$((n + 1)); echo $n > %s\n'
              '[ $n -gt %d ]\n' % (count, count, fails))
        write(os.path.join(bin_dir, 'sleep'), '#!/bin/sh\nexit 0\n')
        for name in (tool, 'sleep'):
            os.chmod(os.path.join(bin_dir, name), 0o755)
        env = dict(os.environ, PATH=bin_dir + os.pathsep + os.environ['PATH'])
        return env, count

    def haiku_install(self, fails):
        script = haiku_vm.boot_script('P', 'B')
        start = script.index('for i in $(seq 30)')
        end = script.index('echo "pkgman: $OK"') + len('echo "pkgman: $OK"')
        env, count = self.fakes('pkgman', fails)
        out = subprocess.run(['sh', '-c', script[start:end]], env=env, capture_output=True, text=True)
        return out.stdout, int(read(count))

    def test_haiku_tries_the_install_again(self):
        out, tries = self.haiku_install(fails=2)
        self.assertIn('pkgman: 0', out)
        self.assertEqual(tries, 3)

    def test_haiku_gives_up_after_five_tries(self):
        out, tries = self.haiku_install(fails=99)
        self.assertIn('pkgman: 1', out)
        self.assertEqual(tries, 5)

    def freebsd_install(self, fails):
        env, count = self.fakes('pkg', fails)
        r = subprocess.run(['sh', '-c', freebsd_vm.install_command()], env=env, capture_output=True)
        return r.returncode, int(read(count))

    def test_freebsd_tries_the_install_again(self):
        self.assertEqual(self.freebsd_install(fails=2), (0, 3))

    def test_freebsd_gives_up_after_five_tries(self):
        self.assertEqual(self.freebsd_install(fails=99), (1, 5))


if __name__ == '__main__':
    unittest.main()
