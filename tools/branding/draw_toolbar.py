#!/usr/bin/env python3
"""Draw the pictures of the XT7-A toolbar.

  python3 tools/branding/draw_toolbar.py

The toolbar wears OXT-Beyond's colours: line icons in a mid grey with an
orange accent, which read on the IDE's light look and on its dark one (the
7 engine follows Windows' dark mode), orange for a button pressed or a
toggle that is on, and a red "no" sign on Messages and Errors while they
are suppressed. A disabled button shows the same lines, faint.

Each picture is drawn once as an SVG and written as PNG files at 1x, 2x
("@extra-high") and 4x ("@ultra-high"); the 7 engine takes by itself the
smallest one at least as dense as the screen, so the icons stay sharp at
every display scale (225% takes the 4x one and shrinks it).

Writes ide/Tools/Toolset/resources/toolbar/<item>[-<state>][<density>].png
(and the same in resources/toolbar-<look> for each other look in LOOKS),
<state> one of hilited, depressed, hilited-depressed, disabled, and
divide.png, the line between groups of buttons. The toolbar library
(ide/Tools/Toolset/libraries/xt7atoolbar.livecodescript) points the
toolbar's buttons at them when the IDE starts. The Tools palette's
pictures are drawn by draw_tools.py, with the same helpers.

Renders with CairoSVG (python3 -m pip install cairosvg) where it is
installed, or else with Inkscape. Only this step needs them; the tests
read the committed PNG files.
"""

import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, '..', '..'))
OUT = os.path.join(REPO, 'ide', 'Tools', 'Toolset', 'resources', 'toolbar')

BOX = 28              # the picture, in points
DIVIDER = (2, 41)     # the divider's width and height

# the densities written: file suffix, scale
DENSITIES = (('', 1), ('@extra-high', 2), ('@ultra-high', 4))

# Colours that read on the light look and the dark one alike
INK = '#8A94A3'       # the lines of every icon
INK_DEFAULT = INK
ACCENT = '#FF7700'    # OXT-Beyond orange, the default look
# The looks a user can choose in Preferences > Appearance: (name, accent).
# The default is drawn to resources/toolbar and resources/tools, each other
# one to resources/toolbar-<name> and resources/tools-<name>, the same
# pictures with that accent in place of orange. The names are the values
# of the cXt7aToolbarLook preference (xt7atoolbar.livecodescript, which
# also has "classic": the toolbar and palette as OXT Lite 7 drew them).
COLOURS = [('green', '#358A51'), ('blue', '#2F6FD6'), ('graphite', '#6E7888')]
# The Beyond look (purple) and its variants in the other colours,
# beyond-<colour>, orange among them.
BEYOND = [('beyond', '#7C3AED')] + [('beyond-' + n, c) for n, c in [('orange', ACCENT)] + COLOURS]
LOOKS = [('', ACCENT)] + COLOURS + BEYOND
# The Beyond looks' toolbars are OXT-Beyond's own Lucide icons
# (draw_beyond.py); their Tools palettes are drawn here, in Beyond's ink
# and the look's colour, as OXT-Beyond's palette marks the tool chosen.
OWN_TOOLBAR = {n for n, _ in BEYOND}
LOOK_INK = {n: '#3B4554' for n, _ in BEYOND}
# Each Beyond look's pictures for the IDE's dark look (the systemAppearance
# is "dark": macOS and Windows in dark mode, a dark GTK theme on Linux),
# drawn to resources/<base>-<name>-dark: Beyond's slate ink would be dark
# lines on a dark bar, so these are light lines, and the colour a little
# lighter. The toolbar library takes them only while the IDE is dark.
DARK_INK = '#CBD5E1'
DARK_LIGHTEN = 0.2


def dark_looks():
    """(name, accent) of each Beyond look's dark pictures"""
    return [(n + '-dark', mix(c, '#FFFFFF', DARK_LIGHTEN)) for n, c in BEYOND]


def mix(colour, other, amount):
    """colour moved amount (0-1) of the way to other, as #rrggbb"""
    a = [int(colour[i:i + 2], 16) for i in (1, 3, 5)]
    b = [int(other[i:i + 2], 16) for i in (1, 3, 5)]
    return '#%02x%02x%02x' % tuple(round(x + (y - x) * amount) for x, y in zip(a, b))


RED = '#E5484D'       # the "suppressed" sign
DISABLED = 0.4        # the opacity of a disabled icon


# ---------------------------------------------------------------- helpers

def svg(w, h, body):
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" '
            'viewBox="0 0 %d %d" fill="none" stroke-linecap="round" '
            'stroke-linejoin="round">\n%s\n</svg>\n' % (w, h, w, h, body))


def rect(x, y, w, h, r=2, stroke=INK, fill='none', sw=1.25, fo=1.0, extra=''):
    return ('<rect x="%g" y="%g" width="%g" height="%g" rx="%g" stroke="%s" '
            'stroke-width="%g" fill="%s" fill-opacity="%g"%s/>'
            % (x, y, w, h, r, stroke, sw if stroke != 'none' else 0, fill, fo, extra))


def line(x1, y1, x2, y2, stroke=INK, sw=1.25, extra=''):
    return ('<line x1="%g" y1="%g" x2="%g" y2="%g" stroke="%s" stroke-width="%g"%s/>'
            % (x1, y1, x2, y2, stroke, sw, extra))


def path(d, stroke=INK, fill='none', sw=1.25, fo=1.0, extra=''):
    return ('<path d="%s" stroke="%s" stroke-width="%g" fill="%s" fill-opacity="%g"%s/>'
            % (d, stroke, sw if stroke != 'none' else 0, fill, fo, extra))


def circle(cx, cy, r, stroke=INK, fill='none', sw=1.25, fo=1.0):
    return ('<circle cx="%g" cy="%g" r="%g" stroke="%s" stroke-width="%g" fill="%s" fill-opacity="%g"/>'
            % (cx, cy, r, stroke, sw if stroke != 'none' else 0, fill, fo))


def group(body, opacity=1.0, transform=''):
    t = ' transform="%s"' % transform if transform else ''
    return '<g opacity="%g"%s>%s</g>' % (opacity, t, body)


def slash_badge(cx, cy, r=5):
    """A red "no" sign: messages or errors are suppressed."""
    k = (r - 1.9) * 0.71
    return (circle(cx, cy, r, 'none', '#FFFFFF', 0, 1) +
            circle(cx, cy, r - 0.6, RED, 'none', 1.5) +
            line(cx - k, cy + k, cx + k, cy - k, RED, 1.5))


# ------------------------------------------------ the glyphs (24 x 24 grid)

def g_inspector(ink, acc):
    s = 1.75
    return (line(3, 6, 21, 6, ink, s) + line(3, 12, 21, 12, ink, s) + line(3, 18, 21, 18, ink, s) +
            circle(8, 6, 2.4, acc, '#FFFFFF', s, 0) + circle(16, 12, 2.4, acc, '#FFFFFF', s, 0) +
            circle(10, 18, 2.4, acc, '#FFFFFF', s, 0))


def g_code(ink, acc):
    s = 1.75
    return (path('M8 6 L2.5 12 L8 18', ink, sw=s) + path('M16 6 L21.5 12 L16 18', ink, sw=s) +
            line(13.5, 4.5, 10.5, 19.5, acc, s))


def g_message_box(ink, acc):
    s = 1.75
    return (rect(2, 4, 20, 16, 2.5, ink, sw=s) + path('M6 9.5 L9 12 L6 14.5', acc, sw=s) +
            line(11, 15, 17, 15, ink, s))


def _two_boxes(ink, acc, s=1.6):
    return rect(3, 3, 11, 9, 1.5, ink, sw=s) + rect(9, 8.5, 11, 9, 1.5, acc, sw=s)


def _corners(ink, s=1.6):
    d = ''
    for (x, y, dx, dy) in ((1, 1, 1, 1), (23, 1, -1, 1), (1, 21, 1, -1), (23, 21, -1, -1)):
        d += 'M%g %g L%g %g L%g %g ' % (x, y + 3 * dy, x, y, x + 3 * dx, y)
    return path(d, ink, sw=s)


def g_group(ink, acc):
    return _two_boxes(ink, acc) + _corners(ink)


def g_ungroup(ink, acc):
    s = 1.6
    return (rect(1.5, 2, 10, 8, 1.5, ink, sw=s) + rect(12.5, 12, 10, 8, 1.5, acc, sw=s) +
            path('M13 4 L19 4 L19 8', ink, sw=s, extra=' stroke-dasharray="2 2"') +
            path('M11 18 L5 18 L5 14', ink, sw=s, extra=' stroke-dasharray="2 2"'))


def g_edit_group(ink, acc):
    s = 1.6
    return (_two_boxes(ink, ink, s) + _corners(ink, s) +
            path('M14.5 21.5 L15 18.5 L21 12.5 L23.5 15 L17.5 21 Z', acc, '#FFFFFF', s, 0))


def g_select_grouped(ink, acc):
    s = 1.6
    return (rect(2, 2, 11, 9, 1.5, ink, sw=s) + rect(7, 7, 11, 9, 1.5, ink, sw=s) +
            path('M13 12 L13 23 L15.8 20.3 L17.8 24.2 L19.6 23.3 L17.6 19.4 L21.3 19.2 Z', acc, acc, 1.2, 1))


def g_messages(ink, acc):
    s = 1.75
    return rect(2, 5, 20, 14, 2, ink, sw=s) + path('M2.8 6 L12 13 L21.2 6', acc, sw=s)


def g_errors(ink, acc):
    s = 1.75
    return (path('M12 3 L22 20.5 L2 20.5 Z', ink, sw=s) + line(12, 9.5, 12, 14, acc, s + 0.25) +
            circle(12, 17.3, 0.6, acc, acc, 1))


def g_dictionary(ink, acc):
    s = 1.6
    return (path('M12 6 C9.5 4 6 3.8 2.5 4.5 L2.5 19 C6 18.3 9.5 18.5 12 20.5 '
                 'C14.5 18.5 18 18.3 21.5 19 L21.5 4.5 C18 3.8 14.5 4 12 6 Z', ink, sw=s) +
            line(12, 6, 12, 20.5, ink, s) + line(5.5, 9, 9, 9.6, acc, s) + line(5.5, 12.5, 9, 13.1, acc, s) +
            line(15, 9.6, 18.5, 9, ink, s))


def g_resources(ink, acc):
    s = 1.6
    return (path('M9 17 C9 14.5 5.5 13 5.5 9 A6.5 6.5 0 0 1 18.5 9 C18.5 13 15 14.5 15 17 Z', ink, sw=s) +
            line(9.5, 20, 14.5, 20, ink, s) + line(10.5, 22.5, 13.5, 22.5, ink, s) +
            path('M10 11 L12 13 L14 11', acc, sw=s))


def g_sample_stacks(ink, acc):
    s = 1.6
    return (path('M12 3 L21.5 7.5 L12 12 L2.5 7.5 Z', acc, sw=s) +
            path('M2.5 12 L12 16.5 L21.5 12', ink, sw=s) + path('M2.5 16.5 L12 21 L21.5 16.5', ink, sw=s))


def g_tutorials(ink, acc):
    s = 1.6
    return (path('M12 4 L22.5 9 L12 14 L1.5 9 Z', ink, sw=s) +
            path('M6 11.2 L6 16 C6 18.5 18 18.5 18 16 L18 11.2', ink, sw=s) +
            line(22.5, 9, 22.5, 15, acc, s))


def g_test(ink, acc):
    s = 1.75
    return circle(12, 12, 9.5, ink, sw=s) + path('M10 8 L16 12 L10 16 Z', acc, acc, s, 1)


GLYPHS = {
    'inspector': g_inspector, 'code': g_code, 'message-box': g_message_box, 'group': g_group,
    'edit-group': g_edit_group, 'select-grouped': g_select_grouped, 'messages': g_messages,
    'errors': g_errors, 'dictionary': g_dictionary, 'resources': g_resources,
    'sample-stacks': g_sample_stacks, 'tutorials': g_tutorials, 'test': g_test,
}

# the toolbar's items; a toggle (on or off) has a "hilited" picture
ITEMS = ['inspector', 'code', 'message-box', 'group', 'edit-group', 'select-grouped',
         'messages', 'errors', 'dictionary', 'resources', 'sample-stacks', 'tutorials', 'test']
TOGGLES = {'group', 'select-grouped', 'messages', 'errors'}
# toggles whose "on" means suppressed, shown with the red sign
SUPPRESS = {'messages', 'errors'}
STATES = ['', 'depressed', 'disabled']
TOGGLE_STATES = ['hilited', 'hilited-depressed']


def icon_svg(item, state):
    """The glyph, 22 points square in the middle of 28. Group's hilited
    picture is Ungroup, an action, so it looks as a button that is not on."""
    glyph = GLYPHS[item]
    hilited = state in ('hilited', 'hilited-depressed')
    pressed = state in ('depressed', 'hilited-depressed')
    badge = ''
    if hilited and item == 'group':
        glyph = g_ungroup
        hilited = False
    if state == 'disabled':
        body = group(glyph(INK, INK), DISABLED)
    elif hilited and item in SUPPRESS:
        body = group(glyph(ACCENT, ACCENT) if pressed else glyph(INK, INK), 0.55)
        badge = slash_badge(21.5, 21.5, 5)
    elif hilited or pressed:
        body = glyph(ACCENT, ACCENT)
    else:
        body = glyph(INK, ACCENT)
    return svg(BOX, BOX, group(body, 1.0, 'translate(3 3) scale(0.9167)') + badge)


def divider_svg():
    w, h = DIVIDER
    return svg(w, h, line(1, 8, 1, 33, INK, 1, ' stroke-opacity="0.6"'))


def pictures():
    """(file name, svg, width, height) of every picture at 1x"""
    out = []
    for item in ITEMS:
        states = STATES + (TOGGLE_STATES if item in TOGGLES else [])
        for state in states:
            name = item + ('-' + state if state else '')
            out.append((name, icon_svg(item, state), BOX, BOX))
    out.append(('divide', divider_svg(), DIVIDER[0], DIVIDER[1]))
    return out


# ---------------------------------------------------------------- render

def inkscape():
    exe = shutil.which('inkscape')
    if exe:
        return exe
    for p in (r'C:\Program Files\Inkscape\bin\inkscape.exe',
              '/Applications/Inkscape.app/Contents/MacOS/inkscape'):
        if os.path.exists(p):
            return p
    return None


def render_all(pics, out):
    """Writes each of pics (name, svg, w, h) to out at every density;
    returns how many files it wrote."""
    os.makedirs(out, exist_ok=True)
    jobs = []
    for name, text, w, h in pics:
        for suffix, scale in DENSITIES:
            jobs.append((text, w * scale, h * scale, os.path.join(out, name + suffix + '.png')))
    try:
        import cairosvg
    except ImportError:
        cairosvg = None
    if cairosvg:
        for text, w, h, dest in jobs:
            cairosvg.svg2png(bytestring=text.encode('utf-8'), write_to=dest, output_width=w, output_height=h)
        return len(jobs)
    exe = inkscape()
    if not exe:
        sys.exit('needs CairoSVG or Inkscape to render the pictures')
    # one Inkscape run for them all
    tmp = tempfile.mkdtemp()
    try:
        actions = []
        for n, (text, w, h, dest) in enumerate(jobs):
            src = os.path.join(tmp, '%d.svg' % n)
            with open(src, 'w', encoding='utf-8', newline='\n') as f:
                f.write(text)
            actions.append('file-open:%s;export-width:%d;export-height:%d;export-background-opacity:0;'
                           'export-filename:%s;export-do;file-close' % (src, w, h, dest))
        script = os.path.join(tmp, 'actions.txt')
        with open(script, 'w', encoding='utf-8') as f:
            f.write(';'.join(actions))
        subprocess.run([exe, '--actions-file=' + script], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    missing = [dest for _, _, _, dest in jobs if not os.path.isfile(dest)]
    if missing:
        sys.exit('Inkscape did not write %d pictures, the first %s' % (len(missing), missing[0]))
    return len(jobs)


def clear(out):
    """Removes the PNG files of out, so none is left from an older drawing."""
    if os.path.isdir(out):
        for f in os.listdir(out):
            if f.endswith('.png'):
                os.remove(os.path.join(out, f))


def folder(base, name):
    """resources/<base> for the default look, resources/<base>-<name> for another"""
    return base + ('-' + name if name else '')


def draw_looks(module, base, skip=(), looks=None):
    """Draws module's pictures once per look into folder(base, name)."""
    total = 0
    try:
        for name, colour in (LOOKS if looks is None else looks):
            if name in skip:
                continue
            set_accent(colour, module, DARK_INK if name.endswith('-dark') else LOOK_INK.get(name, INK_DEFAULT))
            out = folder(base, name)
            clear(out)
            total += render_all(module.pictures(), out)
            print('wrote %s' % os.path.relpath(out, REPO))
    finally:
        set_accent(LOOKS[0][1], module, INK_DEFAULT)
    return total


def set_accent(colour, module=None, ink=None):
    """The accent (and ink) the drawing functions of this module and of
    module use (draw_tools imports them, so it has names of its own)."""
    global ACCENT, INK
    ACCENT = colour
    INK = ink or INK_DEFAULT
    if module is not None:
        if hasattr(module, 'ACCENT'):
            module.ACCENT = colour
        if hasattr(module, 'INK'):
            module.INK = INK


def main():
    n = draw_looks(sys.modules[__name__], OUT, OWN_TOOLBAR)
    print('wrote %d pictures' % n)


if __name__ == '__main__':
    sys.exit(main())
