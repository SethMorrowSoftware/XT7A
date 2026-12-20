"""Bugs that came with OXT Lite 7 (7.4.1, Tom Perry; imported in 3464cd7).

The engine-run checks are in tools/ci/ide_checks.py, which the Linux build
runs on the IDE it packs: every IDE script compiles, and the IDE tests in
tests/ide pass (tests/ide/middle-click.livecodescript). These are the
checks that need no engine.
"""
import os
import re
import subprocess
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TOOLSET = os.path.join(ROOT, 'ide', 'Tools', 'Toolset')
FIXES = os.path.join(ROOT, 'tools', 'ide_fixes')
sys.path.insert(0, FIXES)
sys.path.insert(0, os.path.join(ROOT, 'tools', 'ci'))
import fix_stacks  # noqa: E402
import ide_checks  # noqa: E402


def read(*parts):
    with open(os.path.join(ROOT, *parts), encoding='utf-8') as f:
        return f.read()


def handler(text, name):
    m = re.search(r'(?ms)^\s*(?:private\s+)?(?:on|command|function)\s+%s\b.*?^\s*end\s+%s\b' % (name, name), text)
    return m.group(0) if m else ''


class ApplicationOverviewMenus(unittest.TestCase):
    def test_the_stack_has_the_fixed_handlers(self):
        self.assertEqual(subprocess.call([sys.executable, os.path.join(FIXES, 'fix_stacks.py'), '--check']), 0)

    def test_every_fix_keeps_the_length(self):
        for name in fix_stacks.REGIONS:
            for old, new, _ in fix_stacks.changes_for(name):
                self.assertEqual(len(old), len(new))

    def test_the_controls_menu_closes_its_ifs(self):
        # Lite 7's "Export to file..." left an "if" open, so the menu's
        # script did not compile and none of its items ran
        new = read('tools', 'ide_fixes', 'scripts', 'overview-controls-menu.new.txt')
        old = read('tools', 'ide_fixes', 'scripts', 'overview-controls-menu.old.txt')
        opened = lambda s: len(re.findall(r'(?m)^\s*(?:else\s+)?if\b.*\bthen\s*$', s))
        closed = lambda s: len(re.findall(r'(?m)^\s*end\s+if\b', s))
        self.assertEqual(opened(new), closed(new))
        self.assertNotEqual(opened(old), closed(old))
        # an "else" must not follow a one-line "if", which it would belong to
        lines = new.split('\n')
        for i, line in enumerate(lines[1:], 1):
            if line.strip() == 'else':
                self.assertNotRegex(lines[i - 1], r'\bif\b.*\bthen\s+\S', lines[i - 1])

    def test_no_trace_is_written(self):
        for name in ('overview-controls-menu', 'overview-audio-menu', 'overview-video-menu'):
            self.assertIn('mex-trace', read('tools', 'ide_fixes', 'scripts', name + '.old.txt'))
            self.assertNotIn('mex-trace', read('tools', 'ide_fixes', 'scripts', name + '.new.txt'))
        with open(os.path.join(TOOLSET, 'palettes', 'revapplicationoverview.rev'), 'rb') as f:
            self.assertNotIn(b'mex-trace', f.read())

    def test_only_the_trace_and_the_end_if_change(self):
        for name in ('overview-controls-menu', 'overview-audio-menu', 'overview-video-menu'):
            old = [l for l in read('tools', 'ide_fixes', 'scripts', name + '.old.txt').split('\n')
                   if 'mex-trace' not in l]
            new = read('tools', 'ide_fixes', 'scripts', name + '.new.txt').split('\n')
            if name == 'overview-controls-menu':
                # the block form of the extension and copy ifs, and the end if
                new = [l for l in new if l.strip() not in ('end if',)]
                old = [l for l in old if l.strip() not in ('end if',)]
                strip = lambda ls: [re.sub(r'\s+', ' ', l).strip() for l in ls]
                self.assertEqual(sorted(set(strip(new)) - set(strip(old))),
                                 ['if not (tName ends with ".mov") then',
                                  'if not (tName ends with ".png") then', 'put ".mov" after tName',
                                  'put ".png" after tName',
                                  'put url ("binfile:" & tSrcFile) into url ("binfile:" & it)'])
            else:
                self.assertEqual(old, new)


class AndroidBuildLog(unittest.TestCase):
    # Lite 7's "temp diagnostic" wrote every Android build step to
    # /tmp/androidbuild.log, the jarsigner command with the keystore and key
    # passwords among them, in a folder every user can read
    FILES = ('revsaveasandroidstandalone', 'revdeploylibraryandroid', 'revdeploylibrary')

    def test_nothing_is_written_to_the_build_log(self):
        for name in self.FILES:
            for folder in (('ide', 'Tools', 'Toolset', 'libraries'), ('ide-support',)):
                path = os.path.join(ROOT, *folder, name + '.livecodescript')
                if os.path.isfile(path):
                    self.assertNotIn('androidbuild.log', read(path), path)

    def test_no_ide_script_writes_into_tmp(self):
        for folder, _, files in os.walk(TOOLSET):
            for name in files:
                with open(os.path.join(folder, name), 'rb') as f:
                    data = f.read()
                self.assertNotRegex(data, rb'after url \(?"file:/tmp/', name)

    def test_the_signing_step_is_unchanged(self):
        text = read('ide', 'Tools', 'Toolset', 'libraries', 'revsaveasandroidstandalone.livecodescript')
        self.assertIn('"-storepass", tKeystorePassword, "-keypass", tPrivateKeyPassword', text)
        self.assertIn('return it\nend doShellCommand', text)


class MiddleClick(unittest.TestCase):
    LIBS = ('ide', 'Tools', 'Toolset', 'libraries')

    def test_a_users_stack_in_run_mode_keeps_its_middle_click(self):
        down = handler(read(*self.LIBS, 'revbackscriptlibrary.livecodescript'), 'revIDEHandleMouseDown')
        self.assertRegex(down, r'if the tool is "browse tool" and not revOKTarget\(tTarget\) then\s+'
                               r'put false into sMiddleClickTaken')

    def test_only_a_toggling_click_is_swallowed(self):
        back = read(*self.LIBS, 'revbackscriptlibrary.livecodescript')
        front = read(*self.LIBS, 'revfrontscriptlibrary.livecodescript')
        self.assertIn('if pWhich is 2 and sMiddleClickTaken then return "exit to top"',
                      handler(back, 'revIDEHandleMouseUp'))
        self.assertIn('if pWhich is 2 and revIDEMiddleClickTaken() then exit to top',
                      handler(front, 'mouseRelease'))
        self.assertIn('if pButtonNo is 2 and revIDEMiddleClickTaken() then exit to top',
                      handler(front, 'mouseDoubleUp'))
        self.assertTrue(handler(back, 'revIDEMiddleClickTaken'))

    def test_every_other_mouse_release_passes_as_in_livecode(self):
        release = handler(read(*self.LIBS, 'revfrontscriptlibrary.livecodescript'), 'mouseRelease')
        self.assertEqual([l.strip() for l in release.split('\n') if l.strip() and not l.strip().startswith('#')],
                         ['on mouseRelease pWhich',
                          'if pWhich is 2 and revIDEMiddleClickTaken() then exit to top',
                          'pass mouseRelease', 'end mouseRelease'])

    def test_the_engine_test_is_there(self):
        self.assertTrue(os.path.isfile(os.path.join(ROOT, 'tests', 'ide', 'middle-click.livecodescript')))


class IdeChecks(unittest.TestCase):
    def test_the_baseline_is_livecodes_own_errors(self):
        allowed = ide_checks.read_baseline()
        self.assertEqual(len(allowed), 4)
        self.assertFalse([e for e in allowed if 'revapplicationoverview' in e])
        for error in allowed:
            self.assertEqual(len(error.split(' | ')), 4, error)

    def test_a_new_error_fails_and_a_fixed_one_is_reported(self):
        new, gone = ide_checks.compare(['a | b | line 1 | x', 'c | d | line 2 | y'], ['c | d | line 2 | y', 'e'])
        self.assertEqual(new, ['a | b | line 1 | x'])
        self.assertEqual(gone, ['e'])

    def test_the_linux_build_runs_the_checks(self):
        self.assertIn('python3 tools/ci/ide_checks.py XT7-A-linux-${{ matrix.arch }}',
                      read('.github', 'workflows', 'build-linux.yml'))


if __name__ == '__main__':
    unittest.main()
