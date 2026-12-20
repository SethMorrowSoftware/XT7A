"""Linux text drawn at LiveCode 7.1.4's sizes, and a quiet library loader.

OXT Lite 7 (7.4.1, Tom Perry; imported in 3464cd7) changed three things in
how the Linux engine sets text, each away from LiveCode 7.1.4:

  - a textSize became points, which libgraphics/src/lnxtext.cpp draws and
    measures at 96 dpi, so textSize 12 drew 16 pixel text
    (engine/src/lnxflst.cpp, pango_font_description_set_size);
  - the default font became DejaVu Sans 14 (engine/src/globals.cpp);
  - every line got 3 more pixels above it (lnxflst.cpp, ascent + 3);
  - the IDE's Home stack, whose font the IDE's windows take, became DejaVu
    Sans 10 in place of Helvetica 12 (tools/ide_fixes/fix_stacks.py).

Together a word was about half again as wide as LiveCode draws it, and the
IDE's windows and stacks laid out in LiveCode cut their words off. XT7-A
sets them as LiveCode 7.1.4 does again.

Lite 7 also printed a line on every start for each library the engine
loaded, and one for each place it looked first and did not find it
(util/weak_stub_maker.pl); LiveCode printed none. They are printed only
when XT7A_STUB_LOG is set.

The engine-run check is tests/ide/linux-text-size.livecodescript, run by
tools/ci/ide_checks.py: what the engine measures, and that the IDE's
Preferences labels fit.
"""
import os
import re
import subprocess
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def read(*parts):
    with open(os.path.join(ROOT, *parts), encoding='utf-8') as f:
        return f.read()


def code(text):
    """C++ without its comments"""
    text = re.sub(r'/\*.*?\*/', '', text, flags=re.S)
    return re.sub(r'//[^\n]*', '', text)


def linux_branch(text):
    m = re.search(r'#elif defined\(TARGET_PLATFORM_LINUX\)(.*?)#else', text, re.S)
    return m.group(1) if m else ''


class TextSizes(unittest.TestCase):
    def test_a_size_is_pixels(self):
        src = code(read('engine', 'src', 'lnxflst.cpp'))
        self.assertIn('pango_font_description_set_absolute_size(t_font -> description, p_size * PANGO_SCALE)', src)
        self.assertNotIn('pango_font_description_set_size(', src)

    def test_a_line_is_as_high_as_in_livecode(self):
        src = code(read('engine', 'src', 'lnxflst.cpp'))
        self.assertNotIn('t_ascent + 3', src)
        self.assertRegex(src, r'if \(t_ascent <= p_size\)\s*t_font -> ascent = t_ascent;\s*'
                              r'else\s*t_font -> ascent = p_size \* 7 / 8;\s*'
                              r't_font -> descent = \(t_height - t_ascent\);')

    def test_the_default_font_is_helvetica_12(self):
        branch = code(linux_branch(read('engine', 'src', 'globals.cpp')))
        self.assertIn('setfontattrs(MCSTR("Helvetica"), 12, FA_DEFAULT_STYLE)', branch)
        self.assertNotIn('DejaVu', branch)

    def test_the_ides_home_stack_is_helvetica_12_on_linux(self):
        # the IDE's windows, and stacks with no font of their own while the
        # IDE is open, take the Home stack's font (tools/ide_fixes)
        with open(os.path.join(ROOT, 'ide', 'Tools', 'Toolset', 'home.rev'), 'rb') as f:
            home = f.read()
        # revInternal__InitialiseDefaults' Linux case
        branch = home[home.index(b'case "Linux"\n         set the hidePalettes to false'):]
        branch = branch[:branch.index(b'break')]
        self.assertIn(b'set the textFont of stack "Home" to "Helvetica"', branch)
        self.assertIn(b'set the textSize of stack "Home" to 12', branch)
        self.assertNotIn(b'DejaVu', branch)
        windows = home[home.index(b'case "Windows"\n         set the hidePalettes to false'):]
        self.assertIn(b'set the textFont of stack "Home" to "Segoe UI"', windows[:windows.index(b'break')])

    def test_windows_and_macos_keep_their_fonts(self):
        src = read('engine', 'src', 'globals.cpp')
        for line in ('setfontattrs(MCSTR("Segoe UI"), 12, FA_DEFAULT_STYLE)',
                     'setfontattrs(MCSTR("Tahoma"), 11, FA_DEFAULT_STYLE)',
                     'setfontattrs(MCSTR("Lucida Grande"), 11, FA_DEFAULT_STYLE)',
                     'setfontattrs(MCSTR("Helvetica Neue"), 11, FA_DEFAULT_STYLE)'):
            self.assertIn(line, src)


class LibraryLoaderLines(unittest.TestCase):
    def generated(self, stubs):
        with tempfile.TemporaryDirectory() as work:
            out = os.path.join(work, 'stubs.cpp')
            subprocess.check_call(['perl', os.path.join(ROOT, 'util', 'weak_stub_maker.pl'),
                                   os.path.join(ROOT, 'engine', 'src', stubs), out])
            with open(out, encoding='utf-8') as f:
                return f.read().splitlines()

    def test_every_stub_line_waits_for_xt7a_stub_log(self):
        lines = self.generated('linux.stubs')
        printed = [i for i, line in enumerate(lines) if '[stub]' in line]
        # two for each library: lcms, pango, pangoft2, gtk and the rest
        self.assertGreater(len(printed), 20)
        for i in printed:
            self.assertIn('fprintf(stderr', lines[i])
            self.assertEqual(lines[i - 1].strip(), 'if (getenv("XT7A_STUB_LOG") != NULL)', lines[i])

    def test_the_libraries_are_still_looked_for_in_lib_first(self):
        text = '\n'.join(self.generated('linux.stubs'))
        self.assertIn('get_relative_lib_path("liblcms.so.1"', text)
        self.assertIn('initialise_weak_link_lcms_with_path("liblcms.so.1")', text)


if __name__ == '__main__':
    unittest.main()
