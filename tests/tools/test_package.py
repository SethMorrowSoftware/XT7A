"""Tests for tools/package.py and tools/ci/ide_smoke.py:
python3 -m unittest discover -s tests/tools"""

import contextlib
import io
import os
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools', 'ci'))
import package  # noqa: E402
import ide_smoke  # noqa: E402


def write(path, text=''):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(text)


def read(path):
    with open(path, encoding='utf-8') as f:
        return f.read()


class PackageTest(unittest.TestCase):

    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = self._tmp.name
        self.addCleanup(self._tmp.cleanup)
        # A small stand-in for ide/Tools.
        self.ide = os.path.join(self.tmp, 'ide-tools')
        write(os.path.join(self.ide, 'Toolset', 'home.rev'), 'home')
        write(os.path.join(self.ide, 'Plugins', 'p.rev'), 'plugin')
        write(os.path.join(self.ide, 'Externals', 'Externals.txt'), 'Speech,revspeech.bundle\r')
        write(os.path.join(self.ide, 'Resources', 'Sample Icons', 'genericapp.ico'), 'ico')
        write(os.path.join(self.ide, 'Toolset', '.DS_Store'), 'finder')
        saved = package.IDE_TOOLS
        package.IDE_TOOLS = self.ide
        self.addCleanup(setattr, package, 'IDE_TOOLS', saved)

    def make_bin(self, name, leave_out=()):
        platform, arch = package.platform_of(name)
        folder = os.path.join(self.tmp, name)
        files, _ = package.layout(platform, arch)
        for src in {s for s, _ in files} - set(leave_out):
            if src.endswith(('.app', '.bundle')):
                write(os.path.join(folder, src, 'Contents', 'MacOS', 'binary'), 'built ' + src)
            else:
                write(os.path.join(folder, src), 'built ' + src)
        symbols = {'linux': 'xt7a.dbg', 'win': 'xt7a.pdb', 'mac': 'xt7a.app.dSYM/x'}[platform]
        write(os.path.join(folder, symbols), 'symbols')
        return folder

    def run_package(self, bin_folder):
        out = os.path.join(self.tmp, 'out')
        with redirect_stdout(io.StringIO()):
            package.package(bin_folder, out)
        return out

    def test_platform_comes_from_the_folder_name(self):
        self.assertEqual(package.platform_of('linux-x86_64-bin'), ('linux', 'x86_64'))
        self.assertEqual(package.platform_of('some/where/win-x64-bin/'), ('win', 'x64'))
        self.assertEqual(package.platform_of('/x/mac-bin'), ('mac', 'universal'))
        for bad in ('linux-x86_64', 'mac-x64-bin', 'linux-sparc-bin', 'win-x64-out'):
            with self.assertRaises(SystemExit):
                package.platform_of(bad)

    def test_linux_package_has_the_ide_beside_the_engine(self):
        out = self.run_package(self.make_bin('linux-x86_64-bin'))
        self.assertEqual(read(os.path.join(out, 'xt7a')), 'built xt7a')
        self.assertTrue(os.access(os.path.join(out, 'xt7a'), os.X_OK))
        self.assertEqual(read(os.path.join(out, 'Toolset', 'home.rev')), 'home')
        self.assertTrue(os.path.isfile(os.path.join(out, 'Plugins', 'p.rev')))
        self.assertFalse(os.path.exists(os.path.join(out, 'Toolset', '.DS_Store')))
        self.assertFalse(os.path.exists(os.path.join(out, 'xt7a.dbg')))
        for helper in ('revpdfprinter.so', 'revsecurity.so'):
            self.assertTrue(os.path.isfile(os.path.join(out, helper)))

    def test_externals_and_their_lists_follow_installer_package_txt(self):
        out = self.run_package(self.make_bin('linux-x86_64-bin'))
        for base in (out, os.path.join(out, 'Runtime', 'Linux', 'x86-64')):
            ext = os.path.join(base, 'Externals')
            self.assertEqual(read(os.path.join(ext, 'Externals.txt')),
                             'XML,revxml.so\nRevolution Zip,revzip.so\nDatabase,revdb.so\n')
            self.assertEqual(read(os.path.join(ext, 'Database Drivers', 'Database Drivers.txt')),
                             'MySQL,dbmysql.so\nODBC,dbodbc.so\nPostgreSQL,dbpostgresql.so\n'
                             'SqLite,dbsqlite.so\n')
            for name in ('revxml.so', 'revzip.so', 'revdb.so'):
                self.assertEqual(read(os.path.join(ext, name)), 'built ' + name)
            for name in ('dbmysql.so', 'dbodbc.so', 'dbpostgresql.so', 'dbsqlite.so'):
                self.assertTrue(os.path.isfile(os.path.join(ext, 'Database Drivers', name)))

    def test_runtime_holds_the_standalone_engine(self):
        out = self.run_package(self.make_bin('linux-arm64-bin'))
        runtime = os.path.join(out, 'Runtime', 'Linux', 'arm64')
        self.assertEqual(read(os.path.join(runtime, 'Standalone')), 'built standalone-community')
        self.assertTrue(os.path.isfile(os.path.join(runtime, 'Support', 'revsecurity.so')))

    def test_windows_package(self):
        out = self.run_package(self.make_bin('win-x64-bin'))
        self.assertTrue(os.path.isfile(os.path.join(out, 'xt7a.exe')))
        self.assertFalse(os.path.exists(os.path.join(out, 'xt7a.pdb')))
        runtime = os.path.join(out, 'Runtime', 'Windows', 'x86-64')
        self.assertEqual(read(os.path.join(runtime, 'Standalone.exe')),
                         'built standalone-community.exe')
        for name in package.WIN_MANIFESTS:
            self.assertTrue(os.path.isfile(os.path.join(runtime, name)))
        self.assertTrue(os.path.isfile(os.path.join(runtime, 'Support', 'Sample Icons', 'genericapp.ico')))
        lines = read(os.path.join(out, 'Externals', 'Externals.txt')).splitlines()
        self.assertIn('Browser,revbrowser.dll', lines)
        self.assertIn('Database,revdb.dll', lines)

    def test_mac_package_puts_the_ide_inside_the_app(self):
        out = self.run_package(self.make_bin('mac-bin'))
        app = os.path.join(out, 'xt7a.app', 'Contents')
        self.assertEqual(read(os.path.join(app, 'MacOS', 'binary')), 'built xt7a.app')
        self.assertTrue(os.path.isdir(os.path.join(app, 'MacOS', 'revpdfprinter.bundle')))
        self.assertTrue(os.path.isfile(os.path.join(app, 'MacOS', 'revsecurity.dylib')))
        tools = os.path.join(app, 'Tools')
        self.assertEqual(read(os.path.join(tools, 'Toolset', 'home.rev')), 'home')
        self.assertFalse(os.path.exists(os.path.join(out, 'Toolset')))
        self.assertFalse(os.path.exists(os.path.join(out, 'xt7a.app.dSYM')))
        lines = read(os.path.join(tools, 'Externals', 'Externals.txt')).splitlines()
        self.assertEqual(lines[0], 'Speech,revspeech.bundle')
        self.assertIn('Database,revdb.bundle', lines)
        # No Video Grabber on macOS: it needs QuickTime, which macOS removed
        self.assertFalse([l for l in lines if 'revvideograbber' in l])
        self.assertTrue(os.path.isdir(os.path.join(tools, 'Externals', 'revxml.bundle')))
        self.assertTrue(os.path.isdir(os.path.join(tools, 'Externals', 'Database Drivers', 'dbsqlite.bundle')))
        for arch in ('x86-64', 'arm64'):
            runtime = os.path.join(tools, 'Runtime', 'Mac OS X', arch)
            self.assertEqual(read(os.path.join(runtime, 'Standalone.app', 'Contents', 'MacOS', 'binary')),
                             'built Standalone-Community.app')
            self.assertTrue(os.path.isfile(os.path.join(runtime, 'Support', 'revsecurity.dylib')))
            self.assertTrue(os.path.isfile(os.path.join(runtime, 'Externals', 'Externals.txt')))

    def test_mac_bundle_links_stay_links(self):
        folder = self.make_bin('mac-bin')
        os.symlink('MacOS/binary', os.path.join(folder, 'revzip.bundle', 'Contents', 'link'))
        out = self.run_package(folder)
        self.assertTrue(os.path.islink(os.path.join(
            out, 'xt7a.app', 'Contents', 'Tools', 'Externals', 'revzip.bundle', 'Contents', 'link')))

    def test_an_earlier_mac_package_is_replaced(self):
        folder = self.make_bin('mac-bin')
        out = self.run_package(folder)
        write(os.path.join(out, 'stale.txt'), 'old')
        self.run_package(folder)
        self.assertFalse(os.path.exists(os.path.join(out, 'stale.txt')))

    def test_the_macos_list_from_ide_tools_is_replaced(self):
        out = self.run_package(self.make_bin('linux-x86_64-bin'))
        self.assertNotIn('bundle', read(os.path.join(out, 'Externals', 'Externals.txt')))

    def test_a_missing_build_file_is_refused(self):
        folder = self.make_bin('linux-x86_64-bin', leave_out=['revxml.so'])
        with self.assertRaises(SystemExit) as caught:
            self.run_package(folder)
        self.assertIn('revxml.so', str(caught.exception))
        self.assertFalse(os.path.exists(os.path.join(self.tmp, 'out')))

    def test_an_earlier_package_is_replaced_but_no_other_folder(self):
        folder = self.make_bin('linux-x86_64-bin')
        out = self.run_package(folder)
        write(os.path.join(out, 'stale.txt'), 'old')
        self.run_package(folder)
        self.assertFalse(os.path.exists(os.path.join(out, 'stale.txt')))
        other = os.path.join(self.tmp, 'other')
        write(os.path.join(other, 'keep.txt'), 'mine')
        with self.assertRaises(SystemExit), redirect_stdout(io.StringIO()):
            package.package(folder, other)
        self.assertEqual(read(os.path.join(other, 'keep.txt')), 'mine')

    def test_revandroid_is_copied_only_when_built(self):
        folder = self.make_bin('linux-x86_64-bin')
        out = self.run_package(folder)
        self.assertFalse(os.path.exists(os.path.join(out, 'Externals', 'revandroid.so')))
        write(os.path.join(folder, 'revandroid.so'), 'android')
        out = self.run_package(folder)
        self.assertTrue(os.path.isfile(os.path.join(out, 'Externals', 'revandroid.so')))

    def test_every_runtime_folder_is_one_the_standalone_builder_knows(self):
        builder = os.path.join(HERE, '..', '..', 'ide', 'Tools', 'Toolset', 'libraries',
                               'revsaveasstandalone.livecodescript')
        if not os.path.isfile(builder):
            self.skipTest('no ide/Tools in this checkout')
        text = read(builder)
        for platform_folder, arch_folder in list(package.RUNTIME_FOLDERS.values()) + package.MAC_RUNTIME_FOLDERS:
            self.assertIn('"%s/%s"' % (platform_folder, arch_folder), text)


class IdeSmokeReportTest(unittest.TestCase):

    def test_a_report_with_every_external_passes(self):
        report = '7.4.1\n/x/Externals/revxml.so\n/x/Externals/revzip.so\n/x/Externals/revdb.so\n'
        self.assertEqual(ide_smoke.check_report(report, ['revxml.so', 'revzip.so', 'revdb.so']), [])

    def test_windows_paths_and_line_endings(self):
        report = '7.4.1\r\nC:\\XT7-A\\Externals\\revxml.dll\r\n'
        self.assertEqual(ide_smoke.check_report(report, ['revxml.dll']), [])

    def test_a_missing_external_fails(self):
        problems = ide_smoke.check_report('7.4.1\n/x/revxml.so\n', ['revxml.so', 'revdb.so'])
        self.assertEqual(problems, ['the IDE did not load the external revdb.so'])

    def test_the_ide_is_found_in_each_kind_of_package(self):
        with tempfile.TemporaryDirectory() as tmp:
            flat = os.path.join(tmp, 'XT7-A-linux-x86_64')
            write(os.path.join(flat, 'Externals', 'Externals.txt'), 'XML,revxml.so\n')
            self.assertEqual(ide_smoke.ide_paths(flat), (os.path.join(flat, 'xt7a'), flat))
            self.assertEqual(ide_smoke.declared_externals(flat), ['revxml.so'])
            mac = os.path.join(tmp, 'XT7-A-mac')
            tools = os.path.join(mac, 'xt7a.app', 'Contents', 'Tools')
            write(os.path.join(tools, 'Externals', 'Externals.txt'), 'XML,revxml.bundle\n')
            self.assertEqual(ide_smoke.ide_paths(mac),
                             (os.path.join(mac, 'xt7a.app', 'Contents', 'MacOS', 'xt7a'), tools))
            self.assertEqual(ide_smoke.declared_externals(mac), ['revxml.bundle'])

    def test_an_empty_report_fails(self):
        self.assertTrue(ide_smoke.check_report('\n', ['revxml.so']))


def png_bytes(rows):
    """an 8-bit grey PNG of rows of values, each row with filter 0"""
    import struct
    import zlib
    height, width = len(rows), len(rows[0])
    raw = b''.join(b'\x00' + bytes(r) for r in rows)

    def chunk(kind, body):
        return struct.pack('>I', len(body)) + kind + body + struct.pack('>I', zlib.crc32(kind + body) & 0xffffffff)
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 0, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))


def toolbar_report(platform='Linux', **changes):
    """a toolbar report as the smoke stack writes it, laid out right"""
    lines = [platform]
    left = 8
    for name in ide_smoke.TOOLBAR_BUTTONS:
        picture, width = changes.get(name, ('xt7aToolbar x', 50))
        lines.append('button\t%s\t%s\t%d,30,%d,73\t%d\ttrue' % (name, picture, left, left + 60, width))
        left += 62
    lines.append('button\tTutorials\tsimulate.png\t-100,30,-50,73\t40\tfalse')
    for i, name in enumerate(['File', 'Edit', 'Help']):
        lines.append('menu\t%s\t\t%d,1,%d,23\t30\ttrue' % (name, 2 + 50 * i, 52 + 50 * i))
    lines.append('window\t\t\t0,57,%d,132' % (left + 10))
    lines.append('look\t%s\t%s' % changes.get('look', ('light', '0,0,0')))
    for button in ('1692', '1835', '1587'):
        lines.append('tool\t%s\t%s' % (button, changes.get(button, 'xt7aTools x')))
    lines.append('toolswidth\t%s' % changes.get('toolswidth', 112))
    lines.append('lookdefault\t%s' % changes.get('lookdefault', '/o/resources/toolbar-beyond-green/message-box.png'))
    lines.append('lookrestart\t%s' % changes.get('lookrestart', 'restart'))
    lines.append('modern\t%s' % changes.get('modern', '22\t280'))
    lines.append('tmmodes\t%s' % changes.get('tmmodes', '244\t320\t216\t244\t264\t244\t0'))
    if changes.get('tmfooter', '0') is not None:
        lines.append('tmfooter\t%s' % changes.get('tmfooter', '0'))
    lines.append('lookmodern\t%s' % changes.get(
        'lookmodern', '\t/o/resources/toolbar-beyond-green/message-box.png\t53,138,81'))
    if changes.get('lookswitch', True):
        lines.append('lookswitch\t%s' % changes.get(
            'lookswitch_file', '/o/Toolset/resources/toolbar-green/message-box.png'))
    if changes.get('about', ABOUT) is not None:
        lines.append(changes.get('about', ABOUT))
    return '\n'.join(lines) + '\n'


# the About box in the dark look, as 7.4.4 reports it (smokeAbout)
ABOUT = ('about\tCopyright=125,125,126=true=true\tdisplayData=125,125,126=true=true'
         '\tCredits=125,125,126=true=true\tPause=125,125,126=true=false'
         '\tVersion=125,125,126=true=true\tEdition=125,125,126=true=true\tLicense=125,125,126=false=true')
# and as 7.4.3 reported it: no colour of their own, so white on white
ABOUT_743 = ('about\tCopyright==true=true\tdisplayData==true=true\tCredits==true=true'
             '\tPause==true=false\tVersion==true=true\tEdition==true=true\tLicense==false=true')


def dark_report(**changes):
    """the report of the IDE started in a dark theme (smokeDark)"""
    return '\n'.join([
        'look\t%s' % changes.get('look', 'dark'),
        'folders\t%s' % changes.get('folders', 'toolbar-beyond-green-dark\ttools-beyond-green-dark'),
        'picture\t%s' % changes.get('picture', '/o/Toolset/resources/toolbar-beyond-green-dark/message-box.png'),
        changes.get('about', ABOUT)]) + '\n'


class IdeSmokeDarkTest(unittest.TestCase):
    """The About box and the pictures in the IDE's dark look (richmond's
    Mac in dark mode, 7.4.3: a blank About box, toolbar icons hidden)"""

    def test_the_about_boxs_words_have_a_colour_in_the_dark_look(self):
        self.assertEqual(ide_smoke.check_about(ABOUT.split('\t')[1:]), [])
        problems = ide_smoke.check_about(ABOUT_743.split('\t')[1:])
        self.assertEqual(len(problems), 5)
        self.assertEqual(problems[0], "the About box's field 'Copyright' is drawn white in the dark look ('')")
        white = ABOUT.replace('Credits=125,125,126', 'Credits=255,255,255')
        self.assertEqual(ide_smoke.check_about(white.split('\t')[1:]),
                         ["the About box's field 'Credits' is drawn white in the dark look ('255,255,255')"])
        light = ABOUT.replace('Version=125,125,126', 'Version=230,230,230')
        self.assertEqual(ide_smoke.check_about(light.split('\t')[1:]),
                         ["the About box's field 'Version' is drawn white in the dark look ('230,230,230')"])
        self.assertFalse(ide_smoke.is_white('black'))
        self.assertTrue(ide_smoke.is_white('White'))
        # a field that is hidden or has no words is not drawn
        self.assertEqual(ide_smoke.check_about(['Pause==true=false', 'License==false=true', 'A=1,1,1=true=true',
                                                'B=1,1,1=true=true', 'C=1,1,1=true=true']), [])

    def test_an_about_box_that_did_not_open_or_show_fails(self):
        self.assertEqual(ide_smoke.check_about(None), ['the toolbar report has no About box'])
        self.assertEqual(ide_smoke.check_about(['error 219,4,7']),
                         ['the About box did not open in the dark look: error 219,4,7'])
        self.assertEqual(ide_smoke.check_about([]), ['the About box showed 0 fields of words in the dark look'])

    def test_the_toolbar_report_carries_the_about_box(self):
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report(about=None)),
                         ['the toolbar report has no About box'])
        self.assertEqual(len(ide_smoke.check_toolbar(toolbar_report(about=ABOUT_743))), 5)

    def test_a_dark_desktop_takes_the_light_pictures(self):
        self.assertEqual(ide_smoke.check_dark(dark_report()), [])
        self.assertEqual(ide_smoke.check_dark(dark_report().replace('\n', '\r\n')), [])
        self.assertEqual(ide_smoke.check_dark(dark_report(
            picture='C:\\o\\resources\\toolbar-beyond-green-dark\\m.png')), [])
        # 7.4.3: the Beyond look's slate lines, on a dark bar
        self.assertEqual(ide_smoke.check_dark(dark_report(
            folders='toolbar-beyond-green\ttools-beyond-green',
            picture='/o/resources/toolbar-beyond-green/message-box.png')),
            ["in the dark look the pictures come from ['toolbar-beyond-green', 'tools-beyond-green']",
             "in the dark look Message Box shows '/o/resources/toolbar-beyond-green/message-box.png'"])
        self.assertEqual(ide_smoke.check_dark(dark_report(look='light')),
                         ["in a dark GTK theme the systemAppearance is 'light'"])
        self.assertEqual(len(ide_smoke.check_dark(dark_report(about=ABOUT_743))), 5)
        self.assertEqual(ide_smoke.check_dark('error 219\n'), ['the dark report failed: error 219'])
        self.assertEqual(ide_smoke.check_dark(''), ['the dark report failed: empty'])

    def test_the_arguments(self):
        here = os.path.abspath
        self.assertEqual(ide_smoke.parse_args(['x', 'pkg', 'bin']), (here('pkg'), here('bin'), False, None))
        self.assertEqual(ide_smoke.parse_args(['x', '--dark-desktop', 'pkg', 'bin', '--shots', 'pics']),
                         (here('pkg'), here('bin'), True, here('pics')))
        for wrong in (['x', 'pkg'], ['x', 'pkg', 'bin', '--what'], ['x', 'pkg', 'bin', '--shots']):
            with self.assertRaises(SystemExit):
                with contextlib.redirect_stdout(io.StringIO()):
                    ide_smoke.parse_args(wrong)

    def test_a_dark_desktop_is_put_back(self):
        # on Linux the dark theme is the run's own environment: nothing of
        # the user's is changed
        if sys.platform in ('darwin', 'win32'):
            self.skipTest('changes the desktop')
        with mock.patch.object(ide_smoke.subprocess, 'run') as run:
            with ide_smoke.dark_desktop():
                pass
        run.assert_not_called()
        # on macOS the setting is written, then put back as it was
        calls = []

        def fake(cmd, **kw):
            calls.append(cmd)
            return subprocess.CompletedProcess(cmd, 1, '', '')
        with mock.patch.object(ide_smoke.sys, 'platform', 'darwin'), \
                mock.patch.object(ide_smoke.subprocess, 'run', side_effect=fake):
            with ide_smoke.dark_desktop():
                self.assertEqual(calls[-1], ['defaults', 'write', '-g', 'AppleInterfaceStyle', 'Dark'])
        self.assertEqual(calls[-1], ['defaults', 'delete', '-g', 'AppleInterfaceStyle'])

    def test_the_smoke_stack_reports_what_the_checks_read(self):
        script = ide_smoke.SMOKE_SCRIPT
        self.assertIn('put smokeAbout() after tOut\n  put tOut into URL ("binfile:" & $XT7A_SMOKE_TOOLBAR)\nend smokeToolbar',
                      script)
        self.assertIn('if $XT7A_SMOKE_DARK is "1" then', script)
        for word in ('"look"', '"folders"', '"picture"', '"about"', 'set the lookAndFeel to "Dark"',
                     'set the lookAndFeel to tLook'):
            self.assertIn(word, script)
        self.assertIn('class "*" style "xt7adark"', ide_smoke.DARK_GTKRC)
        # pictures only when asked for, of the card, drawn offscreen
        self.assertIn('if $XT7A_SMOKE_SHOTS is empty then exit smokeShot', script)
        self.assertIn('export snapshot from this card of stack pStack to file', script)


class IdeSmokeToolbarTest(unittest.TestCase):

    def test_a_toolbar_laid_out_right_passes(self):
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report()), [])
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report().replace('\n', '\r\n')), [])

    def test_a_dark_ide_shows_the_dark_pictures_of_the_default_look(self):
        # (Haiku's smoke run: the fake gsettings makes it dark)
        dark = toolbar_report('Haiku', look=('dark', '255,255,255'),
                              lookdefault='/o/resources/toolbar-beyond-green-dark/message-box.png',
                              lookmodern='\t/o/resources/toolbar-beyond-green-dark/m.png\t53,138,81')
        self.assertEqual(ide_smoke.check_toolbar(dark), [])
        light_pictures = toolbar_report('Haiku', look=('dark', '255,255,255'))
        self.assertEqual(ide_smoke.check_toolbar(light_pictures), [
            "the default look is not Beyond's (Message Box shows "
            "'/o/resources/toolbar-beyond-green/message-box.png')",
            "Beyond's look in hunter green did not show at once "
            "('|/o/resources/toolbar-beyond-green/message-box.png|53,138,81')"])
        # and a light one, the light pictures
        self.assertEqual(len(ide_smoke.check_toolbar(toolbar_report(
            lookdefault='/o/resources/toolbar-beyond-green-dark/message-box.png'))), 1)

    def test_the_default_look_is_beyonds_with_its_palette(self):
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report(lookdefault='/o/resources/toolbar/m.png')),
                         ["the default look is not Beyond's (Message Box shows '/o/resources/toolbar/m.png')"])
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report(lookrestart='')),
                         ["leaving the Beyond look did not wait for a restart ('')"])
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report(modern='none')),
                         ["the Tools palette is not laid out as Beyond's"])
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report(modern='21\t280')),
                         ["Beyond's Tools palette has 21 rows and is 280 wide"])

    def test_the_palettes_settings_lay_it_out(self):
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report(tmmodes='244\t244\t216\t244\t264\t244\t0')),
                         ["the Tools palette's settings did not lay it out (244,244,216,244,264,244,0)"])
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report(tmmodes='244\t320\t216\t244\t264\t244\t44')),
                         ["the Tools palette's settings did not lay it out (244,320,216,244,264,244,44)"])
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report(tmmodes='244')),
                         ["the toolbar report has no Tools palette settings"])

    def test_the_palettes_footer_shows_whole(self):
        # 7.4.3's first build cut it to "Drag onto a card, or" in Icons only
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report(tmfooter='1')),
                         ["the Tools palette's footer is cut off in 1 of its layouts"])
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report(tmfooter=None)),
                         ["the toolbar report has no check of the Tools palette's footer"])

    def test_beyonds_colours_show_at_once(self):
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report(
            lookmodern='restart\t/o/resources/toolbar-beyond-green/m.png\t53,138,81')),
            ["Beyond's look in hunter green did not show at once "
             "('restart|/o/resources/toolbar-beyond-green/m.png|53,138,81')"])
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report(
            lookmodern='\t/o/resources/toolbar-beyond/m.png\t53,138,81')),
            ["Beyond's look in hunter green did not show at once "
             "('|/o/resources/toolbar-beyond/m.png|53,138,81')"])
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report(
            lookmodern='\tC:\\o\\toolbar-beyond-green\\m.png\t53,138,81')), [])

    def test_the_palettes_accent_is_the_systems_where_there_is_one(self):
        # xt7aTmAccent returns the accentColor when the engine has one
        # (Linux under Xvfb: 75,105,131), and the look's colour otherwise
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report(
            lookmodern='\t/o/resources/toolbar-beyond-green/m.png\t75,105,131\t75,105,131')), [])
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report(
            lookmodern='\t/o/resources/toolbar-beyond-green/m.png\t53,138,81\t')), [])
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report(
            lookmodern='\t/o/resources/toolbar-beyond-green/m.png\t53,138,81\t75,105,131')),
            ["Beyond's look in hunter green did not show at once "
             "('|/o/resources/toolbar-beyond-green/m.png|53,138,81')"])

    def test_a_look_that_does_not_switch_fails(self):
        report = toolbar_report(lookswitch_file='/o/Toolset/resources/toolbar/message-box.png')
        self.assertEqual(ide_smoke.check_toolbar(report),
                         ["choosing the hunter green look left the toolbar on "
                          "'/o/Toolset/resources/toolbar/message-box.png'"])
        report = toolbar_report(lookswitch_file='C:\\o\\resources\\toolbar-green\\m.png')
        self.assertEqual(ide_smoke.check_toolbar(report), [])
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report(lookswitch=False)),
                         ['the toolbar report has no look switch'])

    def test_an_old_picture_fails(self):
        problems = ide_smoke.check_toolbar(toolbar_report(**{'Edit Script': ('scroll.png', 40)}))
        self.assertEqual(problems, ["the toolbar button 'Edit Script' shows 'scroll.png', not its XT7-A picture"])

    def test_a_button_narrower_than_its_label_fails(self):
        problems = ide_smoke.check_toolbar(toolbar_report(**{'Message Box': ('xt7aToolbar m', 75)}))
        self.assertEqual(problems, ["the toolbar button 'Message Box' is 60 wide, its label or picture 75"])

    def test_overlapping_menus_fail_but_not_on_macos(self):
        report = toolbar_report().replace('menu\tEdit\t\t52,1,102,23', 'menu\tEdit\t\t48,1,102,23')
        self.assertEqual(ide_smoke.check_toolbar(report), ["the menus 'File' and 'Edit' overlap"])
        self.assertEqual(ide_smoke.check_toolbar(report.replace('Linux', 'MacOS', 1)), [])

    def test_a_missing_button_and_a_narrow_window_fail(self):
        report = toolbar_report().replace('button\tDeploy\t', 'button\tGone\t')
        self.assertIn("the toolbar button 'Deploy' is missing or hidden", ide_smoke.check_toolbar(report))
        narrow = toolbar_report().replace('window\t\t\t0,57,', 'window\t\t\t0,57,1') .replace(',57,1%d' % (8 + 62 * 10 + 10), ',57,500')
        self.assertTrue(any('wider than its window' in p for p in ide_smoke.check_toolbar(narrow)))

    def test_an_old_tools_palette_picture_fails(self):
        problems = ide_smoke.check_toolbar(toolbar_report(**{'1835': 'Rectangle.png'}))
        self.assertEqual(problems, ["the Tools palette button 1835 shows 'Rectangle.png', not its XT7-A picture"])

    def test_a_tools_palette_not_open_fails(self):
        report = '\n'.join(l for l in toolbar_report().split('\n') if not l.startswith('tool\t')) + '\ntool\tnone\n'
        self.assertEqual(ide_smoke.check_toolbar(report), ['the Tools palette is not open'])

    def test_white_text_on_light_windows_fails(self):
        problems = ide_smoke.check_toolbar(toolbar_report(look=('light', '255,255,255')))
        self.assertEqual(problems, ['the IDE writes white text on its light windows'])
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report(look=('light', 'white'))),
                         ['the IDE writes white text on its light windows'])

    def test_linux_must_follow_what_the_engine_paints(self):
        # 7.4.2 said dark on KDE's Breeze Dark and drew white on light
        dark = dict(look=('dark', '255,255,255'),
                    lookdefault='/o/resources/toolbar-beyond-green-dark/message-box.png',
                    lookmodern='\t/o/resources/toolbar-beyond-green-dark/m.png\t53,138,81')
        problems = ide_smoke.check_toolbar(toolbar_report(**dark))
        self.assertEqual(problems, ["the systemAppearance is 'dark' while the engine paints light windows"])
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report('Win32', **dark)), [])

    def test_a_report_without_a_look_fails(self):
        report = '\n'.join(l for l in toolbar_report().split('\n') if not l.startswith('look\t'))
        self.assertEqual(ide_smoke.check_toolbar(report), ['the toolbar report has no look'])

    def test_a_tools_palette_too_narrow_for_kde_fails_on_linux(self):
        # 7.4.2's palette, 87 wide, could not be dragged under KDE Plasma
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report(toolswidth=87)),
                         ['the Tools palette is 87 wide, under the 102 KDE needs to move it'])
        self.assertEqual(ide_smoke.check_toolbar(toolbar_report('Win32', toolswidth=87)), [])

    def test_a_failed_report_fails(self):
        self.assertEqual(ide_smoke.check_toolbar('error no such object\n'),
                         ['the toolbar report failed: error no such object'])


class IdeSmokeTextTest(unittest.TestCase):

    def picture(self, name, ink):
        """a white strip 40 wide, dark in the columns of ink"""
        rows = [[0 if x in ink and 2 <= y < 8 else 255 for x in range(40)] for y in range(10)]
        path = os.path.join(self.tmp, name)
        with open(path, 'wb') as f:
            f.write(png_bytes(rows))
        return path

    def setUp(self):
        self.tmpdir = tempfile.TemporaryDirectory()
        self.tmp = self.tmpdir.name

    def tearDown(self):
        self.tmpdir.cleanup()

    # "Message Box" in columns 3 to 19 (a gap between the words at 10), W at 28
    WORDS = set(range(3, 9)) | set(range(12, 20))
    W = set(range(28, 32))

    def test_words_drawn_the_same_both_ways_pass(self):
        a = self.picture('a.png', self.WORDS)
        b = self.picture('b.png', self.WORDS | self.W)
        self.assertEqual(ide_smoke.check_text(a, b), [])

    def test_words_cut_short_when_they_end_a_run_fail(self):
        # the case of XT7-A before 7.4.2: two columns of the last glyph lost
        a = self.picture('a.png', self.WORDS - {18, 19})
        b = self.picture('b.png', self.WORDS | self.W)
        problems = ide_smoke.check_text(a, b)
        self.assertEqual(len(problems), 1)
        self.assertIn('its last glyph is cut', problems[0])

    def test_no_text_and_no_picture_fail(self):
        a = self.picture('a.png', set())
        self.assertEqual(ide_smoke.check_text(a, a), ['the picture of text shows no text'])
        self.assertTrue(ide_smoke.check_text(os.path.join(self.tmp, 'none.png'), a))

    def test_read_png_reads_filtered_colour_pictures(self):
        # the toolbar's pictures: RGBA, every row filtered (by CairoSVG)
        path = os.path.join(HERE, '..', '..', 'ide', 'Tools', 'Toolset', 'resources', 'toolbar', 'code@extra-high.png')
        if not os.path.isfile(path):
            self.skipTest('no toolbar pictures in this checkout')
        width, height, rows = ide_smoke.read_png(path)
        self.assertEqual((width, height), (56, 56))
        self.assertEqual(len(rows), 56)
        self.assertTrue(any(ide_smoke.ink_columns(rows)))

if __name__ == '__main__':
    unittest.main()
