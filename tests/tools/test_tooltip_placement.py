"""Builds and runs tests/tooltip/test_tooltip_placement.cpp: where the
engine opens a tooltip below the pointer (engine/src/tooltip-placement.h,
from OXT-Beyond). Also checks the engine asks each platform how far its
cursor reaches, so the tooltip opens below it and not under it.

Needs a C++ compiler (c++, g++ or clang++); skips without one.
"""

import os
import shutil
import subprocess
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def read(*parts):
    with open(os.path.join(ROOT, *parts), encoding='latin-1') as f:
        return f.read()


class TooltipPlacement(unittest.TestCase):

    def test_the_placement_rules(self):
        compiler = shutil.which('c++') or shutil.which('g++') or shutil.which('clang++')
        if compiler is None:
            self.skipTest('no C++ compiler')
        with tempfile.TemporaryDirectory() as tmp:
            exe = os.path.join(tmp, 'test_tooltip_placement')
            built = subprocess.run([compiler, '-std=c++11', '-Wall', '-I', os.path.join(ROOT, 'engine', 'src'),
                                    os.path.join(ROOT, 'tests', 'tooltip', 'test_tooltip_placement.cpp'), '-o', exe],
                                   capture_output=True, text=True)
            self.assertEqual(built.returncode, 0, built.stderr)
            run = subprocess.run([exe], capture_output=True, text=True)
            self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
            self.assertEqual(run.stdout.count('ok  '), 5, run.stdout)

    def test_the_tooltip_opens_below_the_cursor(self):
        tooltip = read('engine', 'src', 'tooltip.cpp')
        self.assertIn('MCTooltipCursorClearance(MCscreen -> getcursorextentbelowhotspot(), trect . height)', tooltip)
        self.assertIn('MCModeShowToolTip(trect . x, trect . y + trect . height,', tooltip)
        self.assertNotIn('trect . y + 16', tooltip)

    def test_every_desktop_platform_says_how_far_its_cursor_reaches(self):
        self.assertIn('return 0;', read('engine', 'src', 'uidc.cpp').split('MCUIDC::getcursorextentbelowhotspot')[1][:200])
        for header in ('w32dc.h', 'lnxdc.h', 'desktop-dc.h'):
            self.assertIn('virtual int32_t getcursorextentbelowhotspot(void);', read('engine', 'src', header), header)
        self.assertIn('int32_t MCScreenDC::getcursorextentbelowhotspot(void)', read('engine', 'src', 'w32dc.cpp'))
        self.assertIn('int32_t MCScreenDC::getcursorextentbelowhotspot(void)', read('engine', 'src', 'lnxcursor.cpp'))
        self.assertIn('int32_t MCPlatformGetCursorExtentBelowHotSpot(void)', read('engine', 'src', 'mac-cursor.mm'))
        self.assertIn('gdk_display_get_default_cursor_size', read('engine', 'src', 'linux.stubs'))
        self.assertIn('setIgnoresMouseEvents: YES', read('engine', 'src', 'mac-window.mm'))


if __name__ == '__main__':
    unittest.main()
