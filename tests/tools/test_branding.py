"""XT7-A's name and art in the IDE, and what the rebrand leaves alone.

The art is drawn by tools/branding/draw_branding.py; these tests read the
committed files, so they need nothing but Python.
"""
import hashlib
import os
import plistlib
import re
import subprocess
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BRANDING = os.path.join(ROOT, 'tools', 'branding')
SKIN = os.path.join(ROOT, 'ide', 'Tools', 'Toolset', 'resources', 'community', 'ideSkin')
PALETTES = os.path.join(ROOT, 'ide', 'Tools', 'Toolset', 'palettes')
RSRC = os.path.join(ROOT, 'engine', 'rsrc')
sys.path.insert(0, BRANDING)
import ico  # noqa: E402
import icns  # noqa: E402
import patch_stacks  # noqa: E402


def read(*parts):
    with open(os.path.join(ROOT, *parts), 'rb') as f:
        return f.read()


def pixels(path):
    with open(path, 'rb') as f:
        return ico.png_rgba(f.read())


def sha256(*parts):
    return hashlib.sha256(read(*parts)).hexdigest()


class Art(unittest.TestCase):
    def test_sizes_are_the_ones_the_ide_lays_out(self):
        for name, size in (('splash.png', (591, 306)), ('about-background.png', (532, 327)),
                           ('logo.png', (201, 54)), ('logo@extra-high.png', (402, 108)),
                           ('logo-8.png', (248, 152))):
            w, h, _ = pixels(os.path.join(SKIN, name))
            self.assertEqual((w, h), size, name)

    def test_splash_is_opaque_and_light_under_the_status_line(self):
        # home.rev makes the splash's alpha the window's shape, and writes the
        # loading status in black at 187,267
        w, h, rows = pixels(os.path.join(SKIN, 'splash.png'))
        self.assertTrue(all(row[i] == 255 for row in rows for i in range(3, len(row), 4)),
                        'the splash has see-through pixels, which would cut holes in its window')
        x1, y1, x2, y2 = 0, 245, 591, 290
        for y in range(y1, y2):
            for x in range(x1, x2):
                r, g, b = rows[y][4 * x:4 * x + 3]
                self.assertGreater((r + g + b) / 3, 190, 'dark pixel at %d,%d under the status line' % (x, y))

    def test_about_background_is_white_where_the_about_box_writes(self):
        w, h, rows = pixels(os.path.join(SKIN, 'about-background.png'))
        self.assertTrue(all(row[i] == 255 for row in rows for i in range(3, len(row), 4)))
        for y in range(110, h):
            self.assertEqual(rows[y], b'\xff' * 4 * w, 'row %d is not plain white' % y)

    def test_every_engine_icon_is_xt7as(self):
        # The IDE, the default standalone icon and the installer share the
        # icon; stack files share the document icon. None is OXT Lite 7's
        # "OXT L7" or LiveCode's any more.
        old = {'36499931637050ee5b0a6c75813de9e2fcdb71c575a94740e238c6a1be212578',
               '9b8b1106362d57a2d3508458f9ce668153acd82b7ac208f3f0c379d35c3c83b2',
               'bf5609d186f8cb35b4f132a58a17d8266237329742a49aae76ea12ecc8587af0'}
        for name in ('development.ico', 'standalone.ico', 'installer.ico', 'document.ico'):
            self.assertEqual(len(ico.check(read('engine', 'rsrc', name))), 7, name)
        for name in ('LiveCode.icns', 'Standalone.icns', 'Installer.icns', 'LiveCodeDoc.icns', 'StandaloneDoc.icns'):
            self.assertEqual(icns.check(read('engine', 'rsrc', name))[0], [], name)
        for name in ('appicon-32.png', 'standalone.ico', 'Standalone.icns', 'development.ico'):
            self.assertNotIn(sha256('engine', 'rsrc', name), old, name)
        self.assertEqual(read('engine', 'rsrc', 'standalone.ico'), read('engine', 'rsrc', 'development.ico'))
        self.assertEqual(read('engine', 'rsrc', 'LiveCodeDoc.icns'), read('engine', 'rsrc', 'StandaloneDoc.icns'))
        self.assertEqual(pixels(os.path.join(RSRC, 'appicon-32.png'))[:2], (32, 32))


    def test_the_icon_is_the_xt7a_tile(self):
        # XT7-A's own icon: a navy rounded tile with the "XT7A" wordmark and
        # an amber accent -- transparent outside the corners, opaque and
        # dark blue in the middle, amber in its accents.
        for size in (64, 128, 256, 512, 1024):
            w, h, rows = pixels(os.path.join(BRANDING, 'png', 'xt7a-%d.png' % size))
            amber = 0
            for y in range(h):
                for x in range(w):
                    r, g, b, a = rows[y][4 * x:4 * x + 4]
                    amber += a > 200 and r > 200 and 100 < g < 190 and b < 100
            self.assertGreater(amber / (w * h), 0.02, size)
            r, g, b, a = rows[h // 2][4 * (w // 2):4 * (w // 2) + 4]
            self.assertEqual(a, 255, 'see-through middle at %d px' % size)
            self.assertLess(r, 60, 'not navy at the middle at %d px' % size)
            self.assertGreater(b, g, 'not navy at the middle at %d px' % size)
            self.assertLess(rows[2][3], 16, 'opaque corner at %d px' % size)
        with open(os.path.join(BRANDING, 'svg', 'icon.svg'), encoding='utf-8') as f:
            self.assertNotIn('class="beyond"', f.read())


class Names(unittest.TestCase):
    def test_stacks_are_rebranded(self):
        self.assertEqual(subprocess.call([sys.executable, os.path.join(BRANDING, 'patch_stacks.py'), '--check']), 0)
        menubar = read('ide', 'Tools', 'Toolset', 'palettes', 'revmenubar.rev')
        self.assertIn(b'put "XT7-A" into tTitle', menubar)
        self.assertNotIn(b'"OXTL7"', menubar)

    def test_stack_patches_keep_every_length(self):
        for name in set(patch_stacks.PATCHES) | set(patch_stacks.REGIONS):
            for olds, new, _ in patch_stacks.changes_for(name):
                olds = list(olds) if isinstance(olds, tuple) else [olds]
                for old in olds:
                    self.assertEqual(len(old), len(new), (name, old[:40]))
            data = read('ide', 'Tools', 'Toolset', *name.split('/'))
            self.assertEqual(data[:8], b'REVO7000', name)

    def test_stack_patch_refuses_a_changed_stack(self):
        with self.assertRaises(SystemExit):
            patch_stacks.patch(b'nothing to see', [(b'OXTL', b'XT7A', 1)], 'x')
        self.assertEqual(patch_stacks.patch(b'a OXTL b', [(b'OXTL', b'XT7A', 1)], 'x'), b'a XT7A b')
        self.assertEqual(patch_stacks.patch(b'a XT7A b', [(b'OXTL', b'XT7A', 1)], 'x'), b'a XT7A b')

    def test_handler_replacement_keeps_the_length(self):
        old = b'command x\n  put 1 into y\n  put 2 into z\nend x'
        new = patch_stacks.padded(old, b'command x\n  put 3 into y\nend x')
        self.assertEqual(len(new), len(old))
        self.assertTrue(new.startswith(b'command x\n  put 3 into y\n  --'))
        self.assertTrue(new.endswith(b'\nend x'))
        with self.assertRaises(SystemExit):
            patch_stacks.padded(b'short', b'much longer than that')

    def test_preferences_carry_over_from_oxt_lite_7(self):
        home = read('ide', 'Tools', 'Toolset', 'home.rev')
        # was OXTB7, now XT7-A's own preferences file (xt7a.rev), logs and crash reports
        self.assertIn(b'constant kProductName = "XT7A"', home)
        # filled from OXT Lite 7's oxtl7.rev when it does not exist yet
        self.assertIn(b'put sPreferencesPath & "/oxtl7.rev" into tOldNewPreferencesStackFile', home)
        self.assertIn(b'if there is no file tPreferencesStackFile7 and there is a file tOldNewPreferencesStackFile then',
                      home)

    def test_user_folder_falls_back_to_oxt_lite_7s(self):
        home = read('ide', 'Tools', 'Toolset', 'home.rev')
        self.assertIn(b'put "XT7A,OXTL" into tN', home)
        self.assertIn(b'put "xt7a,oxtl" into tN', home)
        self.assertIn(b'if there is no folder (tPath & item 1 of tN) and there is a folder (tPath & item 2 of tN) '
                      b'then delete item 1 of tN', home)
        self.assertNotIn(b'"/My OXTL"', home)

    def test_windows_associations_are_xt7as_own(self):
        home = read('ide', 'Tools', 'Toolset', 'home.rev')
        self.assertNotIn(b'OXTLStack', home)
        self.assertNotIn(b'OXTLScriptOnlyStack', home)
        self.assertEqual(home.count(b'XT7AStack'), 5)

    def test_updater_record_matches_the_toolset(self):
        self.assertEqual(subprocess.call([sys.executable, os.path.join(ROOT, 'tools', 'update_baseline.py'), '--check']), 0)
        self.assertTrue(os.path.isfile(os.path.join(ROOT, 'ide', 'Tools', 'Toolset', 'updates', 'xt7a-update.oxtstack')))

    def test_no_oxt_lite_7_name_left_in_the_ide(self):
        # Only the image path saved in revAbout (never shown), the legacy
        # database drivers' download address, and the places that read OXT
        # Lite 7's files to carry them over still name it
        allowed = (b'Resurrection', b'oxtl7.rev', b'"XT7A,OXTL"', b'"xt7a,oxtl"', b'(My OXTL)',
                   b' -- OXTL', b'OXTL7-updates/LegacyDriverInstaller')
        for dirpath, _, files in os.walk(os.path.join(ROOT, 'ide', 'Tools', 'Toolset')):
            for name in files:
                with open(os.path.join(dirpath, name), 'rb') as f:
                    data = f.read()
                for m in re.finditer(rb'(?i)oxtl', data):
                    around = data[max(0, m.start() - 60):m.end() + 40]
                    self.assertTrue(any(a in around for a in allowed), (name, around))

    def test_about_text(self):
        text = read('ide', 'Tools', 'about.txt')
        self.assertTrue(text.startswith(b'XT7-A\r\r'))
        self.assertNotIn(b'oxtl7', text)
        self.assertIn(b'Thanks to the following who supported the production of Open Source LiveCode Community', text)
        self.assertNotIn(b'Seth Morrow', text)

    def test_file_dialogs_offer_the_same_files(self):
        back = read('ide', 'Tools', 'Toolset', 'libraries', 'revbackscriptlibrary.livecodescript').decode('latin-1')
        common = read('ide', 'Tools', 'Toolset', 'libraries', 'revcommonlibrary.livecodescript').decode('latin-1')
        self.assertEqual(back.count('type "XT7-A Stack|oxtstack,livecode,rev|RSTK"'), 5)
        self.assertIn('type "XT7-A Stacks|oxtstack,livecode,rev,mc|RSTK,MSTK"', common)
        self.assertIn('type "XT7-A Stacks|oxtstack,livecode,rev,mc,livecodescript|RSTK,MSTK"', common)
        self.assertNotIn('oxtl7 Stack', back + common)

    def test_windows_version_info(self):
        rc = read('engine', 'rsrc', 'development.rc').decode('latin-1')
        self.assertIn('"ProductName",\t\t"XT7-A\\0"', rc)
        self.assertIn('"FileDescription",\t"XT7-A for Windows\\0"', rc)
        self.assertIn('"OriginalFilename",\t"xt7a.exe\\0"', rc)
        self.assertNotIn('oxtl7', rc)

    def test_mac_bundle(self):
        plist = plistlib.loads(read('engine', 'rsrc', 'LiveCode-Info.plist'))
        self.assertEqual(plist['CFBundleName'], 'XT7-A')
        self.assertEqual(plist['CFBundleExecutable'], '$(PRODUCT_NAME)')
        self.assertIn('oxtstack', plist['CFBundleDocumentTypes'][0]['CFBundleTypeExtensions'])
        self.assertIn('livecode', plist['CFBundleDocumentTypes'][0]['CFBundleTypeExtensions'])
        self.assertIn('rev', plist['CFBundleDocumentTypes'][0]['CFBundleTypeExtensions'])

    def test_the_ide_engine_is_xt7a(self):
        gyp = read('engine', 'engine.gyp').decode('utf-8').replace('\r\n', '\n')  # CRLF in a Windows checkout
        self.assertIn("'target_name': 'development',\n\t\t\t'product_name': 'xt7a',", gyp)
        self.assertIn("'<(PRODUCT_DIR)/xt7a.app/Contents/MacOS'", gyp)
        self.assertNotIn('oxtl7', gyp)


TOOLBAR = os.path.join(ROOT, 'ide', 'Tools', 'Toolset', 'resources', 'toolbar')
TOOLS = os.path.join(ROOT, 'ide', 'Tools', 'Toolset', 'resources', 'tools')
TOOLBAR_LIBRARY = os.path.join('ide', 'Tools', 'Toolset', 'libraries', 'xt7atoolbar.livecodescript')
sys.path.insert(0, BRANDING)
import draw_toolbar  # noqa: E402
import draw_tools  # noqa: E402
import draw_beyond  # noqa: E402


def library_constant(name):
    text = read(TOOLBAR_LIBRARY).decode('utf-8-sig')
    m = re.search(r'^constant %s = "([^"]*)"' % name, text, re.M)
    return m.group(1)


def library_constant_number(name):
    text = read(TOOLBAR_LIBRARY).decode('utf-8-sig')
    return re.search(r'^constant %s = (\d+)' % name, text, re.M).group(1)


def ink(path):
    """how much a picture paints: the sum of its alpha, and the mean
    colour of what it paints"""
    w, h, rows = pixels(path)
    total, rgb = 0, [0, 0, 0]
    for row in rows:
        for x in range(w):
            r, g, b, a = row[4 * x:4 * x + 4]
            total += a
            for i, v in enumerate((r, g, b)):
                rgb[i] += v * a
    return total, [v / max(total, 1) for v in rgb]


def red_pixels(path):
    """how many pixels are the red of the "suppressed" sign"""
    w, h, rows = pixels(path)
    n = 0
    for row in rows:
        for x in range(w):
            r, g, b, a = row[4 * x:4 * x + 4]
            if a > 200 and r > 180 and g < 110 and b < 110:
                n += 1
    return n


def luminance(rgb):
    return 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]


class Pictures(object):
    """Checks shared by the toolbar's and the Tools palette's pictures."""

    def check_every_density(self, module, folder):
        expected = set()
        for name, svg, w, h in module.pictures():
            for suffix, scale in draw_toolbar.DENSITIES:
                path = os.path.join(folder, name + suffix + '.png')
                self.assertTrue(os.path.isfile(path), path)
                width, height, rows = pixels(path)
                self.assertEqual((width, height), (w * scale, h * scale), path)
                expected.add(name + suffix + '.png')
        present = {f for f in os.listdir(folder) if f.endswith('.png')}
        self.assertEqual(present, expected)


class Toolbar(unittest.TestCase, Pictures):
    """The toolbar's pictures (tools/branding/draw_toolbar.py) and the
    library that shows them (libraries/xt7atoolbar.livecodescript)."""

    def test_every_picture_is_there_at_each_density_and_no_other(self):
        # 1x, and 2x and 4x, which the engine takes on a denser screen
        self.assertEqual([s for s, _ in draw_toolbar.DENSITIES], ['', '@extra-high', '@ultra-high'])
        self.check_every_density(draw_toolbar, TOOLBAR)

    def test_the_pictures_are_drawn_here_and_carry_no_other_licence(self):
        # the toolbar's pictures are XT7-A's own drawings (draw_toolbar.py)
        self.assertFalse(os.path.exists(os.path.join(TOOLBAR, 'LICENSE')))

    def test_the_library_is_found_by_its_stack_name(self):
        # home.rev maps every file in libraries/ to the stack named as the
        # file without ".livecodescript" (char 1 to -16)
        first = read(TOOLBAR_LIBRARY).decode('utf-8-sig').splitlines()[0]
        self.assertEqual(first, 'script "xt7atoolbar"')
        self.assertEqual(os.path.basename(TOOLBAR_LIBRARY)[:-15], 'xt7atoolbar')

    def test_the_menu_bar_hands_its_toolbar_to_the_library(self):
        data = read('ide', 'Tools', 'Toolset', 'palettes', 'revmenubar.rev')
        self.assertIn(b'dispatch "xt7aToolbarSetup" to stack "xt7aToolbar"', data)
        self.assertIn(b'command xt7aToolbarSetup\n', read(TOOLBAR_LIBRARY).replace(b'\r\n', b'\n'))

    def test_every_button_the_library_names_has_all_its_pictures(self):
        toggles = set()
        buttons = []
        for entry in library_constant('kButtons').split('|'):
            button, item, toggle = entry.split(',')
            buttons.append(button)
            self.assertIn(item, draw_toolbar.ITEMS)
            states = ['', '-disabled', '-hilited' if toggle == 'true' else '-depressed']
            for state in states:
                self.assertTrue(os.path.isfile(os.path.join(TOOLBAR, item + state + '.png')), item + state)
            if toggle == 'true':
                toggles.add(item)
        self.assertEqual(toggles, draw_toolbar.TOGGLES)
        # the buttons are the toolbar's own (cButtonsList of revMenubar's card)
        data = read('ide', 'Tools', 'Toolset', 'palettes', 'revmenubar.rev')
        listed = re.search(rb'cButtonsList\x08\x01.([^\x00]*)\x00', data, re.S).group(1).decode('latin-1')
        own = re.findall(r'button "([^"]+)"', listed)
        self.assertEqual(sorted(buttons), sorted(own))
        grouped = [b for g in library_constant('kGroups').split('|') for b in g.split(',')]
        self.assertEqual(sorted(grouped), sorted(own))

    def test_disabled_pictures_are_the_same_lines_fainter(self):
        for item in draw_toolbar.ITEMS:
            normal, normal_rgb = ink(os.path.join(TOOLBAR, item + '@ultra-high.png'))
            faint, faint_rgb = ink(os.path.join(TOOLBAR, item + '-disabled@ultra-high.png'))
            # faint by opacity, not by colour, so it reads on light and dark
            self.assertLess(faint, normal * 0.6, item)
            self.assertGreater(faint, normal * 0.25, item)

    def test_pressed_and_on_pictures_are_orange_and_suppressed_ones_marked(self):
        for item in draw_toolbar.ITEMS:
            total, rgb = ink(os.path.join(TOOLBAR, item + '-depressed@ultra-high.png'))
            self.assertGreater(rgb[0], rgb[2] + 150, item)  # orange: far more red than blue
        total, rgb = ink(os.path.join(TOOLBAR, 'select-grouped-hilited@ultra-high.png'))
        self.assertGreater(rgb[0], rgb[2] + 150)
        for item in draw_toolbar.SUPPRESS:
            self.assertEqual(red_pixels(os.path.join(TOOLBAR, item + '@ultra-high.png')), 0, item)
            self.assertGreater(red_pixels(os.path.join(TOOLBAR, item + '-hilited@ultra-high.png')), 40, item)

    def test_the_icons_read_on_light_and_dark(self):
        # the grey of the lines is far from the light look's background
        # (about 241) and the dark look's (about 32)
        for item in draw_toolbar.ITEMS:
            total, rgb = ink(os.path.join(TOOLBAR, item + '@ultra-high.png'))
            self.assertTrue(80 < luminance(rgb) < 190, (item, rgb))


class ToolsPalette(unittest.TestCase, Pictures):
    """The Tools palette's pictures (tools/branding/draw_tools.py), set by
    the same library each time the palette opens."""

    def test_every_picture_is_there_at_each_density_and_no_other(self):
        self.check_every_density(draw_tools, TOOLS)

    def test_every_tool_the_library_names_has_its_two_pictures(self):
        named = set()
        for entry in library_constant('kObjectTools').split('|'):
            button, name = entry.split(',')
            named.add(int(button))
            for picture in (name, name + '-hover'):
                self.assertTrue(os.path.isfile(os.path.join(TOOLS, picture + '.png')), picture)
        for entry in library_constant('kChoiceTools').split('|'):
            button, name = entry.split(',')
            named.add(int(button))
            for picture in (name, name + '-on'):
                self.assertTrue(os.path.isfile(os.path.join(TOOLS, picture + '.png')), picture)
        for entry in library_constant('kShapeMenus').split('|'):
            button, prop, name = entry.split(',')
            self.assertIn(button, ('1587', '1850'))
            self.assertTrue(re.match(r'^c[A-Za-z]+Icon$', prop), prop)
            self.assertTrue(os.path.isfile(os.path.join(TOOLS, name + '.png')), name)
        # 22 object tools, 13 graphic and paint tools, Run and Edit twice
        self.assertEqual(len(named), 22 + 13 + 4)

    def test_each_picture_is_the_size_of_the_one_it_replaces(self):
        sizes = {name: (w, h) for name, _, w, h in draw_tools.pictures()}
        # a few the palette lays out by: its buttons do not move
        self.assertEqual(sizes['tool-button'], (34, 21))
        self.assertEqual(sizes['tool-scrollbar'], (54, 21))
        self.assertEqual(sizes['tool-run'], (20, 20))
        self.assertEqual(sizes['paint-bucket'], (16, 16))

    def test_the_palette_hands_its_pictures_to_the_library(self):
        data = read('ide', 'Tools', 'Toolset', 'palettes', 'revtools.rev')
        self.assertIn(b'   try\n      dispatch "xt7aToolsSetup" to stack "xt7aToolbar"\n   catch tError\n   end try\n'
                      b'   initializeImageTools\n', data)
        self.assertIn(b'command xt7aToolsSetup\n', read(TOOLBAR_LIBRARY).replace(b'\r\n', b'\n'))

    def test_the_palettes_own_code_is_unchanged_but_for_comments_and_the_call(self):
        old = read('tools', 'branding', 'scripts', 'tools-preopen.old.txt').replace(b'\r\n', b'\n')
        new = read('tools', 'branding', 'scripts', 'tools-preopen.new.txt').replace(b'\r\n', b'\n')

        def code(text, drop=b''):
            out = []
            for line in text.replace(drop, b'').split(b'\n'):
                line = re.sub(rb'\s*--.*$', b'', line).rstrip()
                if line.strip() and not line.strip().startswith(b'#'):
                    out.append(line)
            return out
        call = (b'   try\n      dispatch "xt7aToolsSetup" to stack "xt7aToolbar"\n   catch tError\n   end try\n')
        self.assertIn(call, new)
        self.assertEqual(code(new, call), code(old))

    def test_the_hover_and_chosen_pictures_are_orange(self):
        for name, _, w, h in draw_tools.pictures():
            if name.endswith('-hover') or name.endswith('-on'):
                total, rgb = ink(os.path.join(TOOLS, name + '@ultra-high.png'))
                self.assertGreater(rgb[0], rgb[2] + 120, name)


def hex_rgb(colour):
    return tuple(int(colour[i:i + 2], 16) for i in (1, 3, 5))


class Looks(unittest.TestCase, Pictures):
    """The toolbar looks chosen in Preferences > Appearance: each colour is
    every toolbar and Tools palette picture again with its accent
    (draw_toolbar.LOOKS), and the library knows the same looks."""

    RESOURCES = os.path.join(ROOT, 'ide', 'Tools', 'Toolset', 'resources')

    def test_each_colour_has_every_picture(self):
        for name, colour in draw_toolbar.LOOKS[1:]:
            self.check_every_density(draw_beyond if name in draw_toolbar.OWN_TOOLBAR else draw_toolbar,
                                     os.path.join(self.RESOURCES, 'toolbar-' + name))
            self.check_every_density(draw_tools, os.path.join(self.RESOURCES, 'tools-' + name))

    def test_the_default_is_orange_in_the_old_folders(self):
        self.assertEqual(draw_toolbar.LOOKS[0], ('', '#FF7700'))
        self.assertEqual(draw_toolbar.ACCENT, '#FF7700')
        self.assertEqual(draw_tools.ACCENT, '#FF7700')

    def test_each_colour_is_drawn_in_its_accent(self):
        for name, colour in draw_toolbar.LOOKS[1:]:
            want = hex_rgb(colour)
            pairs = [('tools', 'draw-rectangle-on@ultra-high.png')]
            if name not in draw_toolbar.OWN_TOOLBAR:
                pairs.append(('toolbar', 'inspector-depressed@ultra-high.png'))
            for folder, picture in pairs:
                total, rgb = ink(os.path.join(self.RESOURCES, folder + '-' + name, picture))
                for got, expected in zip(rgb, want):
                    self.assertLess(abs(got - expected), 30, (name, folder, rgb, colour))

    def test_the_library_knows_the_same_looks(self):
        looks = library_constant('kLooks').split(',')
        names = library_constant('kLookNames').split('|')
        self.assertEqual(len(looks), len(names))
        self.assertEqual(looks[0], 'beyond')  # first in the menu
        # the default for anyone who has not chosen: modern, hunter green
        lib = read(TOOLBAR_LIBRARY).decode('utf-8-sig')
        self.assertIn('return "beyond-green"\n', lib.replace('\r\n', '\n'))
        self.assertIn('classic', looks)
        self.assertEqual(sorted(l for l in looks if l not in ('orange', 'classic')),
                         sorted(n for n, _ in draw_toolbar.LOOKS[1:]))
        self.assertIn('Modern: hunter green', names)
        self.assertIn('Filled: hunter green', names)

    def test_the_library_declares_its_constants_before_using_them(self):
        # a constant used above its declaration reads as its own name
        text = read(TOOLBAR_LIBRARY).decode('utf-8-sig').replace('\r\n', '\n')
        text = '\n'.join(l.split('--')[0] for l in text.split('\n'))  # code, not comments
        for m in re.finditer(r'^constant (k\w+) =', text, re.M):
            first_use = re.search(r'\b%s\b' % m.group(1), text)
            self.assertEqual(first_use.start(), m.start() + len('constant '), m.group(1))

    def test_beyonds_toolbar_is_lucide_in_beyonds_colours(self):
        folder = os.path.join(self.RESOURCES, 'toolbar-beyond')
        self.assertTrue(os.path.isfile(os.path.join(folder, 'LICENSE')))
        for item, icon in draw_beyond.ICONS.items():
            self.assertTrue(os.path.isfile(os.path.join(BRANDING, 'lucide', icon + '.svg')), icon)
        total, rgb = ink(os.path.join(folder, 'inspector@ultra-high.png'))
        for got, want in zip(rgb, hex_rgb(draw_beyond.INK)):
            self.assertLess(abs(got - want), 20)
        # A toggle that is on is drawn in Beyond's orange: count the pixels
        # of that ink, not the mean, which the light orange tile pulls pale.
        self.assertGreater(self.near(os.path.join(folder, 'errors-hilited@ultra-high.png'),
                                     draw_beyond.STYLE['hilited'][0]), 50)

    @staticmethod
    def near(path, colour):
        """how many opaque pixels of the picture are about colour"""
        w, h, rows = pixels(path)
        want = hex_rgb(colour)
        return sum(1 for row in rows for x in range(w)
                   if row[4 * x + 3] > 200
                   and sum(abs(row[4 * x + i] - want[i]) for i in range(3)) < 60)

    def test_beyonds_colours_mark_a_toggle_in_their_colour(self):
        for name, accent in draw_toolbar.BEYOND[1:]:
            folder = os.path.join(self.RESOURCES, 'toolbar-' + name)
            self.assertTrue(os.path.isfile(os.path.join(folder, 'LICENSE')), name)
            on = draw_beyond.toggle_style(accent)['hilited'][0]
            path = os.path.join(folder, 'errors-hilited@ultra-high.png')
            self.assertGreater(self.near(path, on), 50, name)
            if name != 'beyond-orange':  # else Beyond's own orange is near enough
                self.assertEqual(self.near(path, draw_beyond.STYLE['hilited'][0]), 0, name)

    def test_the_run_edit_switch_is_each_looks_colour(self):
        text = read(TOOLBAR_LIBRARY).decode('utf-8-sig').replace('\r\n', '\n')
        body = text[text.index('function xt7aTmAccent'):text.index('end xt7aTmAccent')]
        for name, accent in draw_toolbar.BEYOND[1:]:
            rgb = ','.join(str(v) for v in hex_rgb(accent))
            self.assertRegex(body, r'case "%s"\s+return "%s"' % (name, rgb))
        self.assertIn('return "%s"' % ','.join(str(v) for v in hex_rgb(draw_toolbar.BEYOND[0][1])), body)

    def test_beyonds_palette_lists_the_palettes_own_controls(self):
        rows = library_constant('kTmControls').split('|')
        self.assertEqual(len(rows), 22)
        ids = [r.split(',')[0] for r in rows]
        objects = [t.split(',')[0] for t in library_constant('kObjectTools').split('|')]
        self.assertEqual(sorted(ids), sorted(objects))

    def test_preferences_asks_the_library_for_its_menu(self):
        data = read('ide', 'Tools', 'Toolset', 'palettes', 'revpreferencesgui.rev')
        self.assertIn(b'dispatch "xt7aPrefsAppearance" to stack "xt7aToolbar"', data)
        lib = read(TOOLBAR_LIBRARY).replace(b'\r\n', b'\n')
        for handler in (b'command xt7aPrefsAppearance', b'command xt7aPrefsLookPicked',
                        b'command xt7aSetToolbarLook', b'function xt7aLook\n'):
            self.assertIn(handler, lib)


def contrast(a, b):
    """the WCAG contrast ratio of two colours (r, g, b), 0-255"""
    def lum(rgb):
        c = [v / 255.0 for v in rgb]
        c = [v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4 for v in c]
        return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
    hi, lo = sorted((lum(a), lum(b)), reverse=True)
    return (hi + 0.05) / (lo + 0.05)


class DarkLooks(unittest.TestCase, Pictures):
    """The Beyond looks' pictures for the IDE's dark look: the same
    pictures in light lines (draw_beyond.py and draw_tools.py --dark),
    which the toolbar library takes while the systemAppearance is dark.
    Beyond's own slate lines were near invisible on a Mac in dark mode
    (richmond, 7.4.3)."""

    RESOURCES = Looks.RESOURCES
    # the bars they are drawn on in the dark look: home.rev's setIDETheme
    # (macOS 56,56,56; Windows 30,30,30), the Tools palette's body
    # (xt7aTmColours) and a dark GTK theme's
    BARS = [(56, 56, 56), (30, 30, 30), (30, 41, 59), (43, 43, 43)]

    def test_each_beyond_look_has_every_picture_in_the_dark(self):
        self.assertEqual([n for n, _ in draw_toolbar.dark_looks()], [n + '-dark' for n, _ in draw_toolbar.BEYOND])
        for name, _ in draw_toolbar.dark_looks():
            toolbar = os.path.join(self.RESOURCES, 'toolbar-' + name)
            self.check_every_density(draw_beyond, toolbar)
            self.assertTrue(os.path.isfile(os.path.join(toolbar, 'LICENSE')), name)
            self.check_every_density(draw_tools, os.path.join(self.RESOURCES, 'tools-' + name))
            # and the same names as its light look's, so any picture the
            # library asks for is in both
            for base in ('toolbar-', 'tools-'):
                self.assertEqual(sorted(os.listdir(os.path.join(self.RESOURCES, base + name))),
                                 sorted(os.listdir(os.path.join(self.RESOURCES, base + name[:-len('-dark')]))))

    def test_only_the_beyond_looks_have_dark_pictures(self):
        dark = sorted(f for f in os.listdir(self.RESOURCES) if f.endswith('-dark'))
        want = sorted(base + n for n, _ in draw_toolbar.dark_looks() for base in ('toolbar-', 'tools-'))
        self.assertEqual(dark, want)

    def test_the_dark_lines_read_on_every_dark_bar(self):
        for name, _ in draw_toolbar.dark_looks():
            for folder, picture in (('toolbar-', 'message-box@ultra-high.png'),
                                    ('toolbar-', 'inspector@ultra-high.png'),
                                    ('tools-', 'draw-rectangle@ultra-high.png')):
                total, rgb = ink(os.path.join(self.RESOURCES, folder + name, picture))
                for bar in self.BARS:
                    self.assertGreater(contrast(rgb, bar), 7, (name, picture, bar, rgb))
            # the light look's own lines are the ones that do not
            total, rgb = ink(os.path.join(self.RESOURCES, 'toolbar-' + name[:-5], 'message-box@ultra-high.png'))
            self.assertLess(contrast(rgb, (56, 56, 56)), 2, name)

    def test_disabled_dark_pictures_are_fainter(self):
        folder = os.path.join(self.RESOURCES, 'toolbar-beyond-green-dark')
        for item in ('group', 'edit-group', 'test'):
            normal, _ = ink(os.path.join(folder, item + '@ultra-high.png'))
            faint, _ = ink(os.path.join(folder, item + '-disabled@ultra-high.png'))
            self.assertLess(faint, normal * 0.5, item)
            self.assertGreater(faint, normal * 0.2, item)

    def test_a_toggle_that_is_on_shows_its_colour_in_the_dark(self):
        for (name, accent), (dark, _) in zip(draw_toolbar.BEYOND, draw_toolbar.dark_looks()):
            on = draw_beyond.dark_toggle_style(draw_toolbar.ACCENT if name == 'beyond' else accent)['hilited']
            path = os.path.join(self.RESOURCES, 'toolbar-' + dark, 'errors-hilited@ultra-high.png')
            self.assertGreater(Looks.near(path, on[0]), 50, dark)
            self.assertGreater(contrast(hex_rgb(on[0]), hex_rgb(on[1])), 3, dark)

    def test_the_palettes_chosen_tool_is_its_colour_lightened(self):
        for name, colour in draw_toolbar.dark_looks():
            total, rgb = ink(os.path.join(self.RESOURCES, 'tools-' + name, 'draw-rectangle-on@ultra-high.png'))
            for got, expected in zip(rgb, hex_rgb(colour)):
                self.assertLess(abs(got - expected), 30, (name, rgb, colour))

    def test_the_library_takes_them_only_while_the_ide_is_dark(self):
        text = read(TOOLBAR_LIBRARY).decode('utf-8-sig').replace('\r\n', '\n')
        body = text[text.index('function xt7aLookFolder'):text.index('end xt7aLookFolder')]
        code = '\n'.join(l.split('--')[0] for l in body.split('\n'))
        self.assertIn('if char 1 to 6 of tLook is "beyond" and xt7aIdeDark() then', code)
        self.assertIn('if there is a folder (xt7aResources() & pBase & "-" & tLook & "-dark") then '
                      'return pBase & "-" & tLook & "-dark"', code)
        # the light look's folder is still the answer otherwise
        self.assertTrue(code.rstrip().endswith('return pBase & "-" & tLook'))
        dark = text[text.index('function xt7aIdeDark'):text.index('end xt7aIdeDark')]
        self.assertIn('put (the systemAppearance is "dark") into tDark', dark)
        self.assertIn('try', dark)  # an engine without the property says light
        # asked for every picture, and on macOS and Linux the engine may
        # start a program to answer: the answer is kept a moment (asked
        # each time, a slow Haiku was still setting pictures when the IDE
        # smoke test read the toolbar)
        self.assertIn('if sIdeDarkAt is a number and abs(the milliseconds - sIdeDarkAt) < kIdeDarkKeep then return sIdeDark', dark)
        self.assertIn('put the milliseconds into sIdeDarkAt', dark)
        self.assertLessEqual(int(library_constant_number('kIdeDarkKeep')), 5000)
        # one place decides it, for the bar, the palette and the pictures
        code = '\n'.join(l.split('--')[0] for l in text.split('\n'))
        self.assertEqual(code.count('the systemAppearance'), 1)
        self.assertEqual(code.count('xt7aIdeDark()'), 3)

    def test_the_about_box_gives_each_field_its_grey(self):
        # (patch_stacks.py --check, in Names, holds the stack to the text)
        # (the scripts as patch_stacks.py reads them: a checkout on Windows
        # may have given them CRLF line ends)
        old = read('tools', 'branding', 'scripts', 'about-preopen.old.txt').replace(b'\r\n', b'\n')
        new = read('tools', 'branding', 'scripts', 'about-preopen.new.txt').replace(b'\r\n', b'\n')
        stack = read('ide', 'Tools', 'Toolset', 'palettes', 'revabout.rev')
        self.assertNotIn(old, stack)
        self.assertIn(b'   repeat for each item tField in "Copyright,displayData,Credits,Pause,Version,Edition,License"\n'
                      b'      get the effective foregroundColor of field tField of me\n'
                      b'      set the foregroundColor of field tField of me to it\n'
                      b'   end repeat\n', new)
        # what the box did before is kept, in the same order: all of it but
        # the branch for engines before 7, which never runs
        lines = [l.strip() for l in old.decode('latin-1').split('\n') if l.strip()]
        branch = lines.index('if char 1 of the version < 7 then')
        other = lines.index('else', branch)
        done = lines.index('end if', other)
        self.assertIn('about-background_legacy.png', lines[branch + 1])
        kept = lines[:branch] + lines[other + 1:done] + lines[done + 1:]
        now = iter(l.strip() for l in new.decode('latin-1').split('\n') if l.strip())
        for line in kept:
            if not line.startswith('local '):
                self.assertIn(line, now, line)
        # and the new lines run before the background is set and shown
        text = new.decode('latin-1')
        self.assertLess(text.index('end repeat'), text.index('setBackgroundImage tPath'))

if __name__ == '__main__':
    unittest.main()
