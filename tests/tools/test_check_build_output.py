"""Tests for tools/ci/check_build_output.py: python3 -m unittest discover -s tests/tools"""

import io
import os
import stat
import sys
import tempfile
import unittest
from contextlib import redirect_stdout

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'tools', 'ci'))
import check_build_output as cbo  # noqa: E402


@unittest.skipIf(sys.platform == 'win32', 'the fake engine is a shell script')
class ServerTestTest(unittest.TestCase):

    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.root = self._tmp.name
        self.smoke = os.path.join(self.root, 'tests', 'smoke')
        os.makedirs(self.smoke)
        self.folder = os.path.join(self.root, 'linux-x86_64-bin')
        os.makedirs(self.folder)
        self._old_root = cbo.ROOT
        cbo.ROOT = self.root
        self.addCleanup(setattr, cbo, 'ROOT', self._old_root)

    def engine(self, body):
        # A fake server engine: prints the file named <script>.out
        exe = os.path.join(self.folder, 'server-community')
        with open(exe, 'w') as f:
            f.write('#!/bin/sh\n' + body + '\n')
        os.chmod(exe, os.stat(exe).st_mode | stat.S_IEXEC)

    def script(self, name, expected, output):
        with open(os.path.join(self.smoke, name + '.lc'), 'w') as f:
            f.write('<?lc ?>')
        with open(os.path.join(self.smoke, name + '.expected'), 'w') as f:
            f.write(expected)
        with open(os.path.join(self.smoke, name + '.lc.out'), 'w') as f:
            f.write(output)

    def run_test(self):
        out = io.StringIO()
        with redirect_stdout(out):
            ok = cbo.server_test(self.folder)
        return ok, out.getvalue()

    def test_every_script_must_match(self):
        self.engine('cat "$1.out"')
        self.script('a', 'one\n', 'one\n')
        self.script('b', 'two\nthree\n', 'two\r\nthree\r\n')
        # macOS's server engine ends a line with CR, as LiveCode's did
        self.script('c', 'four\nfive\n', 'four\rfive\r')
        ok, out = self.run_test()
        self.assertTrue(ok, out)
        self.assertIn('a passed', out)
        self.assertIn('b passed', out)
        self.assertIn('c passed', out)

    def test_a_different_line_fails_and_is_named(self):
        self.engine('cat "$1.out"')
        self.script('a', 'one\n', 'one\n')
        self.script('crypto', 'x\nrc4 ok\n', 'x\nrc4 unsupported\n')
        ok, out = self.run_test()
        self.assertFalse(ok)
        self.assertIn('crypto failed', out)
        self.assertIn('line 2', out)
        self.assertIn('rc4 unsupported', out)

    def test_an_engine_that_fails_fails(self):
        self.engine('cat "$1.out"; exit 3')
        self.script('a', 'one\n', 'one\n')
        ok, out = self.run_test()
        self.assertFalse(ok)
        self.assertIn('exit 3', out)

    def test_scripts_are_told_where_their_files_are(self):
        self.engine('printf "%s\\n" "$XT7A_SMOKE_DIR"')
        self.script('a', self.smoke + '\n', '')
        ok, out = self.run_test()
        self.assertTrue(ok, out)

    def test_no_scripts_is_not_a_pass(self):
        self.engine('true')
        ok, _ = self.run_test()
        self.assertFalse(ok)


class ShippedSmokeTestsTest(unittest.TestCase):

    def test_every_smoke_script_has_an_expected_output(self):
        smoke = os.path.join(cbo.ROOT, 'tests', 'smoke')
        scripts = [f for f in os.listdir(smoke) if f.endswith('.lc')]
        for s in scripts:
            self.assertTrue(os.path.exists(os.path.join(smoke, s[:-3] + '.expected')), s)


if __name__ == '__main__':
    unittest.main()


class SmokeVersionTest(unittest.TestCase):
    """tests/smoke/server-smoke.lc prints the version, so its .expected
    names it: a version change that leaves that line behind fails every
    platform's build (7.4.3 and 7.4.5 did), and this says so first."""

    REPO = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')

    def test_the_server_smoke_test_expects_the_version_file_s_version(self):
        version = None
        with open(os.path.join(self.REPO, 'version'), encoding='utf-8') as f:
            for line in f:
                key, _, value = line.partition('=')
                if key.strip() == 'BUILD_SHORT_VERSION':
                    version = value.strip()
        self.assertTrue(version, 'the version file has no BUILD_SHORT_VERSION')
        smoke = os.path.join(self.REPO, 'tests', 'smoke')
        with open(os.path.join(smoke, 'server-smoke.lc'), encoding='utf-8') as f:
            puts = [l for l in f.read().splitlines() if l.startswith('put ')]
        self.assertEqual(puts[1], 'put the version & cr',
                         'the version is no longer the second line server-smoke.lc prints')
        with open(os.path.join(smoke, 'server-smoke.expected'), encoding='utf-8') as f:
            expected = f.read().splitlines()
        self.assertEqual(expected[1], version,
                         'tests/smoke/server-smoke.expected: line 2 must be the version in the version file')
