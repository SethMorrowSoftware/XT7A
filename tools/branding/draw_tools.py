#!/usr/bin/env python3
"""Draw the pictures of the XT7-A Tools palette.

  python3 tools/branding/draw_tools.py          every look
  python3 tools/branding/draw_tools.py --dark   only the Beyond looks' dark pictures

The Tools palette (revtools.rev) showed bitmaps of 2008, 9 to 54 pixels
across, which a screen at 150% or more blows up into blurred, jagged
pictures. These are the same tools drawn again as line icons in the
toolbar's colours (draw_toolbar.py), each the size of the picture or the
button it replaces, so nothing in the palette moves. An object tool's
hover picture is the drawing in orange on a soft orange tile; a graphic
or paint tool, and Run and Edit, are orange when chosen.

Writes ide/Tools/Toolset/resources/tools/<name>[<density>].png, at 1x, 2x
and 4x like the toolbar's, and resources/tools-<look> for each other look
in draw_toolbar.LOOKS. The toolbar library
(libraries/xt7atoolbar.livecodescript, xt7aToolsSetup) points the
palette's buttons at them each time the palette opens; revtools.rev's own
pictures, and revicons.rev's, are left as they are.
"""

import os
import sys

from draw_toolbar import (REPO, INK, ACCENT, svg, rect, line, path, circle,
                          render_all, clear)

OUT = os.path.join(REPO, 'ide', 'Tools', 'Toolset', 'resources', 'tools')
SW = 1.25


# ------------------------------------------------------------ the tools
# Each picture is the size of its button, so the button looks the same size
# as before; the hover look is the same drawing in orange on a soft tile.

def t_button(w, h, a, ink):
    return rect(4, h / 2 - 5, w - 8, 10, 3, ink) + line(w / 2 - 6, h / 2, w / 2 + 6, h / 2, a, SW)


def t_default_button(w, h, a, ink):
    return (rect(4, h / 2 - 5, w - 8, 10, 3, a, a, SW, 0.9) +
            line(w / 2 - 6, h / 2, w / 2 + 6, h / 2, '#FFFFFF', SW))


def t_rect_button(w, h, a, ink):
    return rect(4, h / 2 - 5, w - 8, 10, 0.5, ink) + line(w / 2 - 6, h / 2, w / 2 + 6, h / 2, a, SW)


def t_checkbox(w, h, a, ink):
    x, y = w / 2 - 5.5, h / 2 - 5.5
    return rect(x, y, 11, 11, 2.5, ink) + path('M%g %g L%g %g L%g %g' % (x + 2.8, y + 5.8, x + 4.8, y + 7.8, x + 8.4, y + 3.4), a, sw=1.6)


def t_radio(w, h, a, ink):
    return circle(w / 2, h / 2, 5.5, ink) + circle(w / 2, h / 2, 2.4, 'none', a, 0, 1)


def t_tabs(w, h, a, ink):
    return (path('M4 %g L4 8 Q4 6 6 6 L13 6 Q15 6 15 8 L15 11' % (h - 5), ink) +
            rect(4, 11, w - 8, h - 16, 2, ink) +
            path('M16 11 L16 9 Q16 7.5 17.5 7.5 L23 7.5 Q24.5 7.5 24.5 9 L24.5 11', ink) +
            line(9, 20, w - 9, 20, a) + line(9, 25, w - 13, 25, ink) + line(9, 30, w - 11, 30, ink))


def t_label(w, h, a, ink):
    cx = w / 2
    return (path('M%g %g L%g %g L%g %g M%g %g L%g %g' % (cx - 9, h / 2 + 5, cx - 5, h / 2 - 5, cx - 1, h / 2 + 5,
                                                         cx - 7.6, h / 2 + 1.6, cx - 2.4, h / 2 + 1.6), ink, sw=1.4) +
            line(cx + 2, h / 2 + 1, cx + 9, h / 2 + 1, a) + line(cx + 2, h / 2 + 4.5, cx + 7, h / 2 + 4.5, ink))


def t_field(w, h, a, ink):
    return (rect(3, h / 2 - 5.5, w - 6, 11, 2, ink) +
            line(8, h / 2 - 2.8, 8, h / 2 + 2.8, a, 1.4) + line(6.6, h / 2 - 2.8, 9.4, h / 2 - 2.8, a, 1.2) +
            line(6.6, h / 2 + 2.8, 9.4, h / 2 + 2.8, a, 1.2))


def _scroller(w, h, ink, a, top, bottom, x=None):
    x = w - 9 if x is None else x
    return (line(x, top, x, bottom, ink) + rect(x + 1.8, top + 2.5, 2.4, 5, 1.2, 'none', a, 0, 1))


def t_scrolling_field(w, h, a, ink):
    return (rect(3, 3, w - 6, h - 6, 2, ink) + line(7, 8, w - 13, 8, ink) +
            line(7, 12, w - 15, 12, ink) + line(7, 16, w - 17, 16, ink) + _scroller(w, h, ink, a, 3.6, h - 3.6))


def t_table(w, h, a, ink):
    return (rect(3, 3, w - 6, h - 6, 2, ink) + line(3, 9, w - 3, 9, ink) + line(3, 15, w - 3, 15, ink) +
            line(w / 3 + 1, 3, w / 3 + 1, h - 3, ink) + line(2 * w / 3 - 1, 3, 2 * w / 3 - 1, h - 3, ink) +
            rect(w / 3 + 1.8, 9.8, w / 3 - 3.6, 4.4, 0.6, 'none', a, 0, 0.9))


def t_list(w, h, a, ink):
    return (rect(3, 3, w - 6, h - 6, 2, ink) + rect(4.5, 9.2, w - 15, 5, 1, 'none', a, 0, 0.9) +
            line(7, 6.8, w - 14, 6.8, ink) + line(7, 17, w - 16, 17, ink) + _scroller(w, h, ink, a, 3.6, h - 3.6))


def t_datagrid(w, h, a, ink):
    return (rect(3, 3, w - 6, h - 6, 2, ink) + rect(3.6, 3.6, w - 7.2, 4.6, 1.4, 'none', a, 0, 0.9) +
            line(3, 13, w - 3, 13, ink) + line(3, 17, w - 3, 17, ink) +
            line(w / 2, 8.2, w / 2, h - 3, ink))


def t_option(w, h, a, ink):
    return (rect(3, h / 2 - 5.5, w - 6, 11, 3, ink) + line(7, h / 2, w - 16, h / 2, ink) +
            path('M%g %g L%g %g L%g %g' % (w - 11, h / 2 - 1.5, w - 8.5, h / 2 + 1.2, w - 6, h / 2 - 1.5), a, sw=1.5))


def t_pulldown(w, h, a, ink):
    return (line(3, 5, w - 3, 5, ink) + line(5, 2.2, 12, 2.2, ink) +
            rect(7, 8, w - 14, h - 10, 2, ink) + rect(8.6, 12, w - 17.2, 4.4, 1, 'none', a, 0, 0.9) +
            line(11, 20, w - 13, 20, ink))


def t_combobox(w, h, a, ink):
    return (rect(3, h / 2 - 5.5, w - 6, 11, 2.5, ink) + line(w - 12, h / 2 - 5.5, w - 12, h / 2 + 5.5, ink) +
            line(7, h / 2 - 2.8, 7, h / 2 + 2.8, a, 1.4) +
            path('M%g %g L%g %g L%g %g' % (w - 9.6, h / 2 - 1.4, w - 7.6, h / 2 + 1, w - 5.6, h / 2 - 1.4), a, sw=1.4))


def t_popup(w, h, a, ink):
    return (rect(5, 4, w - 10, h - 8, 2.5, ink) + line(9, 9, w - 14, 9, ink) +
            rect(6.6, 12, w - 13.2, 4.6, 1, 'none', a, 0, 0.9) + line(9, 21, w - 16, 21, ink) +
            path('M%g %g L%g %g L%g %g Z' % (w - 9, 13.2, w - 9, h - 2.5, w - 5.5, h - 5.5), ink, '#FFFFFF', 1, 0))


def t_little_arrows(w, h, a, ink):
    cx = w / 2
    return (rect(cx - 5, 2.5, 10, h - 5, 2.5, ink) + line(cx - 5, h / 2, cx + 5, h / 2, ink) +
            path('M%g %g L%g %g L%g %g' % (cx - 2.2, 7.6, cx, 5.6, cx + 2.2, 7.6), a, sw=1.4) +
            path('M%g %g L%g %g L%g %g' % (cx - 2.2, h - 7.6, cx, h - 5.6, cx + 2.2, h - 7.6), a, sw=1.4))


def t_slider(w, h, a, ink):
    return (line(4, h / 2, w - 4, h / 2, ink, 1.6) + line(4, h / 2, w / 2 - 2, h / 2, a, 1.6) +
            circle(w / 2 + 1, h / 2, 3.6, a, '#FFFFFF', 1.4, 0))


def t_progress(w, h, a, ink):
    return (rect(3, h / 2 - 3.5, w - 6, 7, 3.5, ink) + rect(4.6, h / 2 - 1.9, (w - 9.2) * 0.55, 3.8, 1.9, 'none', a, 0, 1))


def t_scrollbar(w, h, a, ink):
    return (rect(3, h / 2 - 5, w - 6, 10, 2.5, ink) +
            path('M%g %g L%g %g L%g %g' % (9, h / 2 - 2.2, 6.8, h / 2, 9, h / 2 + 2.2), ink, sw=1.3) +
            path('M%g %g L%g %g L%g %g' % (w - 9, h / 2 - 2.2, w - 6.8, h / 2, w - 9, h / 2 + 2.2), ink, sw=1.3) +
            rect(w / 2 - 7, h / 2 - 2.4, 14, 4.8, 2.4, 'none', a, 0, 1))


def t_image(w, h, a, ink):
    return (rect(2.5, 4, w - 5, h - 8, 2.5, ink) + circle(8, 9.6, 1.8, 'none', a, 0, 1) +
            path('M3.4 %g L9 %g L12.5 %g L15 %g L%g %g' % (h - 6, h - 11.5, h - 8, h - 10.5, w - 3.4, h - 6.5), ink, sw=SW))


def t_player(w, h, a, ink):
    return (rect(2.5, 4, w - 5, h - 8, 2.5, ink) +
            path('M%g %g L%g %g L%g %g Z' % (w / 2 - 2.5, h / 2 - 4, w / 2 + 4, h / 2, w / 2 - 2.5, h / 2 + 4), a, a, 1.2, 1))


def t_pointer(w, h, a, ink):
    """The Edit tool (arrow with the move cross)."""
    return (path('M5 3 L5 15.5 L8 12.7 L10.2 17 L12.2 16 L10 11.8 L14 11.6 Z', ink, ink, 1.1, 0.12) +
            path('M15.5 12 L15.5 19 M12 15.5 L19 15.5 M14 13.5 L15.5 12 L17 13.5 M14 17.5 L15.5 19 L17 17.5 '
                 'M13.5 14 L12 15.5 L13.5 17 M17.5 14 L19 15.5 L17.5 17', a, sw=1.1))


def t_browse(w, h, a, ink):
    """The Run (browse) tool: a plain arrow."""
    return path('M7 3 L7 16.5 L10.2 13.5 L12.6 18.2 L14.8 17.1 L12.4 12.6 L16.7 12.4 Z', a, a, 1.2, 0.25)


CONTROL_TOOLS = [
    # name, drawing, width, height  (the size of the button)
    ('tool-button', t_button, 34, 21),
    ('tool-default-button', t_default_button, 34, 21),
    ('tool-checkbox', t_checkbox, 18, 21),
    ('tool-tab-panel', t_tabs, 38, 40),
    ('tool-rectangle-button', t_rect_button, 34, 21),
    ('tool-label', t_label, 34, 21),
    ('tool-field', t_field, 38, 21),
    ('tool-radio', t_radio, 18, 21),
    ('tool-scrolling-field', t_scrolling_field, 34, 24),
    ('tool-table', t_table, 38, 24),
    ('tool-list', t_list, 34, 24),
    ('tool-data-grid', t_datagrid, 38, 24),
    ('tool-option-menu', t_option, 34, 21),
    ('tool-pulldown-menu', t_pulldown, 38, 26),
    ('tool-combo-box', t_combobox, 34, 21),
    ('tool-little-arrows', t_little_arrows, 15, 22),
    ('tool-slider', t_slider, 38, 21),
    ('tool-progress', t_progress, 34, 21),
    ('tool-scrollbar', t_scrollbar, 54, 21),
    ('tool-image', t_image, 22, 24),
    ('tool-popup-menu', t_popup, 38, 27),
    ('tool-player', t_player, 22, 24),
]

# The Edit and Run tools at the top of the palette: "standard" buttons the
# engine draws a frame around, with a 20 x 20 picture in it.
MODE_TOOLS = [
    ('tool-run', t_browse, 20, 20),
    ('tool-edit', t_pointer, 20, 20),
]


# Graphic and paint tools: pictures the size of the old ones (the buttons
# draw their own frame), selected = orange.
def p_rect(w, h, a):
    return rect(1, 1.5, w - 2, h - 3, 0.5, a)


def p_round_rect(w, h, a):
    return rect(1, 1.5, w - 2, h - 3, 3.2, a)


def p_oval(w, h, a):
    return '<ellipse cx="%g" cy="%g" rx="%g" ry="%g" stroke="%s" stroke-width="%g"/>' % (w / 2, h / 2, w / 2 - 1, h / 2 - 1, a, SW)


def p_reg_poly(w, h, a):
    import math
    pts = []
    for i in range(6):
        t = math.pi / 6 + i * math.pi / 3
        pts.append('%g,%g' % (w / 2 + (w / 2 - 1) * math.cos(t), h / 2 + (h / 2 - 1) * math.sin(t)))
    return '<polygon points="%s" stroke="%s" stroke-width="%g"/>' % (' '.join(pts), a, SW)


def p_line(w, h, a):
    return line(1.5, h - 1.5, w - 1.5, 1.5, a)


def p_polygon(w, h, a):
    return path('M1.5 %g L4 2 L%g 4 L%g %g L7 %g Z' % (h - 2, w - 4, w - 1.5, h - 3, h - 5.5), a)


def p_curve(w, h, a):
    return path('M1.5 %g C3 1 6 1 6 %g S9 %g %g 1.5' % (h - 2, h / 2, h - 1, w - 1.5), a)


def p_select(w, h, a):
    return rect(1, 1.5, w - 2, h - 3, 0.5, a, extra=' stroke-dasharray="2 1.6"')


def p_bucket(w, h, a):
    return (path('M2.5 7 L8 1.8 L13.6 7.4 L8.4 12.6 Q7.3 13.7 6.2 12.6 L2.5 8.9 Q1.6 8 2.5 7 Z', a) +
            path('M13.8 9.4 Q15.2 11.6 13.8 12.8 Q12.4 11.6 13.8 9.4 Z', a, a, 0.8, 1) + line(2.8, 7.8, 13.2, 7.8, a))


def p_spray(w, h, a):
    return (rect(2.6, 6, 6.8, h - 7, 1.5, a) + rect(4, 3.2, 4, 2.8, 0.8, a) +
            circle(10.6, 2.2, 0.55, 'none', a, 0, 1) + circle(11.4, 4.4, 0.55, 'none', a, 0, 1) +
            circle(9.6, 4.2, 0.5, 'none', a, 0, 1))


def p_eraser(w, h, a):
    return (path('M5.5 12.5 L1.6 8.6 Q1 8 1.6 7.4 L7.6 1.4 Q8.2 0.8 8.8 1.4 L13.4 6 Q14 6.6 13.4 7.2 L8.1 12.5 Z', a) +
            line(4.2 + 0.4, 4.8 + 0.4, 9.6 + 0.4, 10.2 + 0.4, a) + line(5.5, 12.5, 13.5, 12.5, a))


def p_pencil(w, h, a):
    return path('M2.8 %g L2.2 %g L6.6 2 Q7 1.3 7.7 1.7 L8 1.9 Q8.4 2.4 8 3.1 L3.8 %g Z' % (h - 1.2, h - 3.6, h - 2.2), a)


def p_brush(w, h, a):
    return (path('M6.5 9.5 L12.8 1.6 Q13.6 0.9 14.2 1.5 Q14.6 2.1 14 2.8 L8.2 11 Z', a) +
            path('M6.3 9.8 Q3.8 9.8 3.4 12.4 Q3.2 14 1.2 14.8 Q5.6 15.6 7.6 13.4 Q8.6 12.2 8.1 11.2 Z', a, a, 1, 0.9))


def p_freehand(w, h, a):
    return path('M1.5 %g C3 %g 2 4 5 3 S7.5 %g 9.5 1.5' % (h - 1.5, h - 5, h - 2), a)


GRAPHIC_TOOLS = [
    # name, drawing, width, height  (the size of the picture replaced)
    ('draw-rectangle', p_rect, 14, 12),
    ('draw-round-rect', p_round_rect, 14, 12),
    ('draw-oval', p_oval, 12, 12),
    ('draw-reg-poly', p_reg_poly, 14, 14),
    ('draw-line', p_line, 11, 11),
    ('draw-polygon', p_polygon, 14, 12),
    ('draw-curve', p_curve, 11, 12),
    ('paint-select', p_select, 14, 12),
    ('paint-bucket', p_bucket, 16, 16),
    ('paint-spray', p_spray, 12, 16),
    ('paint-eraser', p_eraser, 15, 14),
    ('paint-pencil', p_pencil, 9, 16),
    ('paint-brush', p_brush, 15, 16),
    ('paint-freehand', p_freehand, 11, 12),
]


def hover_tile(w, h):
    """The look of a Tools palette button under the mouse."""
    return rect(0.5, 0.5, w - 1, h - 1, 3.5, ACCENT, ACCENT, 1, 0.16, ' stroke-opacity="0.55"')


def pictures():
    """(file name, svg, width, height) of every picture at 1x"""
    out = []
    for name, fn, w, h in CONTROL_TOOLS:
        out.append((name, svg(w, h, fn(w, h, ACCENT, INK)), w, h))
        out.append((name + '-hover', svg(w, h, hover_tile(w, h) + fn(w, h, ACCENT, ACCENT)), w, h))
    for name, fn, w, h in MODE_TOOLS:
        out.append((name, svg(w, h, fn(w, h, INK, INK)), w, h))
        out.append((name + '-on', svg(w, h, fn(w, h, ACCENT, ACCENT)), w, h))
    for name, fn, w, h in GRAPHIC_TOOLS:
        out.append((name, svg(w, h, fn(w, h, INK)), w, h))
        out.append((name + '-on', svg(w, h, fn(w, h, ACCENT)), w, h))
    return out


def main(argv=()):
    """Every look's pictures; with --dark, only the Beyond looks' dark ones"""
    import draw_toolbar
    n = 0
    if '--dark' not in argv:
        n += draw_toolbar.draw_looks(sys.modules[__name__], OUT)
    n += draw_toolbar.draw_looks(sys.modules[__name__], OUT, looks=draw_toolbar.dark_looks())
    print('wrote %d pictures' % n)


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
