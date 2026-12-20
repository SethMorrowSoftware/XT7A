#!/usr/bin/env python3
"""Draw the toolbar's pictures in OXT-Beyond's look.

  python3 tools/branding/draw_beyond.py          every Beyond look
  python3 tools/branding/draw_beyond.py --dark   only their dark pictures

The Beyond look (Preferences > Appearance > Toolbar look, the default) is
OXT-Beyond's own toolbar: Lucide icons (lucide-static 0.469.0, ISC licence,
in lucide/ beside this file), 20 points square in the middle of 28, with a
stroke 1.85 wide, in the colours OXT-Beyond's toolbar uses
(OpenXTalk-Beyond ide/Toolset/palettes/menubar/images-web/README.md):

  (none)               stroke #3b4554
  -disabled            #3b4554, 32% opaque
  -depressed           #17202a, on a square with round corners, #dde2e8
  -hilited (on)        #c45f00, on the same square, #ffe8cf
  -hilited-depressed   #9a4a00, on the same square, #ffd7a8

Group's hilited pictures are Ungroup, an action, so they look as the plain
and pressed ones; Messages' are Lucide's message-square-off.

Writes ide/Tools/Toolset/resources/toolbar-beyond/, the same file names as
draw_toolbar.py writes (and at the same three densities), and its
LICENSE, Lucide's; then toolbar-beyond-<colour>/ for each colour of
draw_toolbar.BEYOND, where a toggle that is on is that colour, darkened,
on a tile of it mixed with white, in place of OXT-Beyond's orange.
"""

import os
import re
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import draw_toolbar  # noqa: E402
from draw_toolbar import REPO, ITEMS, TOGGLES, STATES, TOGGLE_STATES, BOX, DIVIDER, svg, render_all, clear  # noqa: E402

OUT = os.path.join(REPO, 'ide', 'Tools', 'Toolset', 'resources', 'toolbar-beyond')
LUCIDE = os.path.join(HERE, 'lucide')

# the toolbar's item -> the Lucide icon (OXT-Beyond's choice)
ICONS = {
    'inspector': 'sliders-horizontal', 'code': 'code-xml', 'message-box': 'square-terminal',
    'group': 'group', 'edit-group': 'square-pen', 'select-grouped': 'square-mouse-pointer',
    'messages': 'message-square', 'errors': 'triangle-alert', 'dictionary': 'book-a',
    'resources': 'lightbulb', 'sample-stacks': 'layers', 'tutorials': 'graduation-cap',
    'test': 'play',
}
HILITED_ICONS = {'group': 'ungroup', 'messages': 'message-square-off'}

INK = '#3b4554'
STYLE = {
    '': (INK, None, 1.0),
    'disabled': (INK, None, 0.32),
    'depressed': ('#17202a', '#dde2e8', 1.0),
    'hilited': ('#c45f00', '#ffe8cf', 1.0),
    'hilited-depressed': ('#9a4a00', '#ffd7a8', 1.0),
}
STROKE = 1.85
ICON = 20

# The same pictures for the IDE's dark look (draw_toolbar.DARK_INK): light
# lines on the dark bar, a pressed button's tile a lighter slate, a toggle
# that is on a light tint of its colour on a dark one. Written to
# toolbar-beyond[-<colour>]-dark; the toolbar library takes them while the
# IDE is dark.
DARK_STYLE = {
    '': (draw_toolbar.DARK_INK, None, 1.0),
    'disabled': (draw_toolbar.DARK_INK, None, 0.32),
    'depressed': ('#F1F5F9', '#475569', 1.0),
}
DARK_DIVIDER = '#566173'


def lucide_body(name):
    """The drawing inside a Lucide SVG, without its <svg> element."""
    with open(os.path.join(LUCIDE, name + '.svg'), encoding='utf-8') as f:
        text = f.read()
    m = re.search(r'<svg[^>]*>(.*)</svg>', text, re.S)
    return m.group(1).strip()


def icon_svg(item, state):
    name = ICONS[item]
    if state in ('hilited', 'hilited-depressed'):
        name = HILITED_ICONS.get(item, name)
        if item == 'group':
            # Ungroup is an action: it looks as a button that is not on
            state = 'depressed' if state == 'hilited-depressed' else ''
    stroke, back, opacity = STYLE[state]
    tile = ''
    if back:
        tile = '<rect x="0.5" y="0.5" width="27" height="27" rx="7" fill="%s"/>' % back
    scale = ICON / 24.0
    off = (BOX - ICON) / 2.0
    # Lucide draws at 24 with a stroke of 2; scaled to 20, a stroke of
    # STROKE / scale comes out STROKE wide
    body = ('<g transform="translate(%g %g) scale(%g)" fill="none" stroke="%s" stroke-width="%g" '
            'stroke-linecap="round" stroke-linejoin="round" opacity="%g">%s</g>'
            % (off, off, scale, stroke, STROKE / scale, opacity, lucide_body(name)))
    return svg(BOX, BOX, tile + body)


DIVIDER_INK = ['#d3d9e0']


def divider_svg():
    w, h = DIVIDER
    return svg(w, h, '<line x1="1" y1="8" x2="1" y2="%d" stroke="%s" stroke-width="1"/>' % (h - 8, DIVIDER_INK[0]))


def pictures():
    out = []
    for item in ITEMS:
        for state in STATES + (TOGGLE_STATES if item in TOGGLES else []):
            out.append((item + ('-' + state if state else ''), icon_svg(item, state), BOX, BOX))
    out.append(('divide', divider_svg(), DIVIDER[0], DIVIDER[1]))
    return out


def mix(colour, other, amount):
    """colour moved amount (0-1) of the way to other, as #rrggbb"""
    a = [int(colour[i:i + 2], 16) for i in (1, 3, 5)]
    b = [int(other[i:i + 2], 16) for i in (1, 3, 5)]
    return '#%02x%02x%02x' % tuple(round(x + (y - x) * amount) for x, y in zip(a, b))


def toggle_style(accent):
    """The on and on-pressed styles in accent's colours"""
    return {
        'hilited': (mix(accent, '#000000', 0.25), mix(accent, '#ffffff', 0.85), 1.0),
        'hilited-depressed': (mix(accent, '#000000', 0.4), mix(accent, '#ffffff', 0.72), 1.0),
    }


def dark_toggle_style(accent):
    """The on and on-pressed styles for the dark look: light lines of the
    colour on a dark tile of it"""
    return {
        'hilited': (mix(accent, '#ffffff', 0.45), mix(accent, '#000000', 0.55), 1.0),
        'hilited-depressed': (mix(accent, '#ffffff', 0.65), mix(accent, '#000000', 0.4), 1.0),
    }


def write(out):
    clear(out)
    n = render_all(pictures(), out)
    shutil.copy2(os.path.join(LUCIDE, 'LICENSE'), os.path.join(out, 'LICENSE'))
    print('wrote %d pictures to %s' % (n, os.path.relpath(out, REPO)))
    return n


def main(argv=()):
    """Every Beyond look's toolbar; with --dark, only their dark pictures"""
    own = dict(STYLE)
    try:
        if '--dark' not in argv:
            write(OUT)
            for name, accent in draw_toolbar.BEYOND:
                if name == 'beyond':
                    continue
                STYLE.update(toggle_style(accent))
                write(OUT + name[len('beyond'):])
        # the dark look: plain Beyond's toggles are OXT-Beyond's orange
        STYLE.update(DARK_STYLE)
        DIVIDER_INK[0] = DARK_DIVIDER
        for name, accent in draw_toolbar.BEYOND:
            STYLE.update(dark_toggle_style(draw_toolbar.ACCENT if name == 'beyond' else accent))
            write(OUT + name[len('beyond'):] + '-dark')
    finally:
        STYLE.clear()
        STYLE.update(own)
        DIVIDER_INK[0] = '#d3d9e0'


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
