#!/usr/bin/env python3
"""
png_to_haiku_icons.py - convert a PNG to a Haiku .rdef icon resource script.

Generates 'ICON' (32x32 B_CMAP8) and 'MICN' (16x16 B_CMAP8) bitmap resources
for embedding into a Haiku executable via rc(1) + xres(1), so the file's icon
shows in Tracker/Deskbar. 'PNG ' resources are not honoured by BIconUtils.

Colour mapping replicates Haiku's FillColorMap(): for each pixel the 15-bit
RGB index is looked up in the index_map built from kSystemPalette using the
same psycho-visual distance metric (src/servers/app/SystemPalette.cpp,
headers/private/interface/Palette.h). Pixels with alpha < 128 map to index
255 (B_TRANSPARENT_MAGIC_CMAP8).

Usage:
    png_to_haiku_icons.py <input.png> <output.rdef>

Requires: Pillow (pip install pillow)
"""

import sys

# The BeOS/Haiku system palette (headers/private/interface/Palette.h,
# kSystemPalette), 256 entries.
K_SYSTEM_PALETTE = (
    (0,0,0), (8,8,8), (16,16,16), (24,24,24), (32,32,32), (40,40,40), (48,48,48), (56,56,56),
    (64,64,64), (72,72,72), (80,80,80), (88,88,88), (96,96,96), (104,104,104), (112,112,112), (120,120,120),
    (128,128,128), (136,136,136), (144,144,144), (152,152,152), (160,160,160), (168,168,168), (176,176,176), (184,184,184),
    (192,192,192), (200,200,200), (208,208,208), (216,216,216), (224,224,224), (232,232,232), (240,240,240), (248,248,248),
    (0,0,255), (0,0,229), (0,0,204), (0,0,179), (0,0,154), (0,0,129), (0,0,105), (0,0,80),
    (0,0,55), (0,0,30), (255,0,0), (228,0,0), (203,0,0), (178,0,0), (153,0,0), (128,0,0),
    (105,0,0), (80,0,0), (55,0,0), (30,0,0), (0,255,0), (0,228,0), (0,203,0), (0,178,0),
    (0,153,0), (0,128,0), (0,105,0), (0,80,0), (0,55,0), (0,30,0), (0,152,51), (255,255,255),
    (203,255,255), (203,255,203), (203,255,152), (203,255,102), (203,255,51), (203,255,0), (152,255,255), (152,255,203),
    (152,255,152), (152,255,102), (152,255,51), (152,255,0), (102,255,255), (102,255,203), (102,255,152), (102,255,102),
    (102,255,51), (102,255,0), (51,255,255), (51,255,203), (51,255,152), (51,255,102), (51,255,51), (51,255,0),
    (255,152,255), (255,152,203), (255,152,152), (255,152,102), (255,152,51), (255,152,0), (0,102,255), (0,102,203),
    (203,203,255), (203,203,203), (203,203,152), (203,203,102), (203,203,51), (203,203,0), (152,203,255), (152,203,203),
    (152,203,152), (152,203,102), (152,203,51), (152,203,0), (102,203,255), (102,203,203), (102,203,152), (102,203,102),
    (102,203,51), (102,203,0), (51,203,255), (51,203,203), (51,203,152), (51,203,102), (51,203,51), (51,203,0),
    (255,102,255), (255,102,203), (255,102,152), (255,102,102), (255,102,51), (255,102,0), (0,102,152), (0,102,102),
    (203,152,255), (203,152,203), (203,152,152), (203,152,102), (203,152,51), (203,152,0), (152,152,255), (152,152,203),
    (152,152,152), (152,152,102), (152,152,51), (152,152,0), (102,152,255), (102,152,203), (102,152,152), (102,152,102),
    (102,152,51), (102,152,0), (51,152,255), (51,152,203), (51,152,152), (51,152,102), (51,152,51), (51,152,0),
    (230,134,0), (255,51,203), (255,51,152), (255,51,102), (255,51,51), (255,51,0), (0,102,51), (0,102,0),
    (203,102,255), (203,102,203), (203,102,152), (203,102,102), (203,102,51), (203,102,0), (152,102,255), (152,102,203),
    (152,102,152), (152,102,102), (152,102,51), (152,102,0), (102,102,255), (102,102,203), (102,102,152), (102,102,102),
    (102,102,51), (102,102,0), (51,102,255), (51,102,203), (51,102,152), (51,102,102), (51,102,51), (51,102,0),
    (255,0,255), (255,0,203), (255,0,152), (255,0,102), (255,0,51), (255,175,19), (0,51,255), (0,51,203),
    (203,51,255), (203,51,203), (203,51,152), (203,51,102), (203,51,51), (203,51,0), (152,51,255), (152,51,203),
    (152,51,152), (152,51,102), (152,51,51), (152,51,0), (102,51,255), (102,51,203), (102,51,152), (102,51,102),
    (102,51,51), (102,51,0), (51,51,255), (51,51,203), (51,51,152), (51,51,102), (51,51,51), (51,51,0),
    (255,203,102), (255,203,152), (255,203,203), (255,203,255), (0,51,152), (0,51,102), (0,51,51), (0,51,0),
    (203,0,255), (203,0,203), (203,0,152), (203,0,102), (203,0,51), (255,227,70), (152,0,255), (152,0,203),
    (152,0,152), (152,0,102), (152,0,51), (152,0,0), (102,0,255), (102,0,203), (102,0,152), (102,0,102),
    (102,0,51), (102,0,0), (51,0,255), (51,0,203), (51,0,152), (51,0,102), (51,0,51), (51,0,0),
    (255,203,51), (255,203,0), (255,255,0), (255,255,51), (255,255,102), (255,255,152), (255,255,203), (255,255,255),
)

B_MINI_ICON = 16
B_LARGE_ICON = 32
B_TRANSPARENT_MAGIC_CMAP8 = 255


def _color_distance(r1, g1, b1, r2, g2, b2):
    """Psycho-visual color distance, mirroring Haiku's color_distance()."""
    rd = r1 - r2
    gd = g1 - g2
    bd = b1 - b2
    rmean = (r1 + r2) // 2
    return (((512 + rmean) * rd * rd) >> 8) + 4 * gd * gd \
        + (((767 - rmean) * bd * bd) >> 8)


def _closest_index(r, g, b):
    best = 0
    best_dist = None
    for i, (pr, pg, pb) in enumerate(K_SYSTEM_PALETTE):
        d = _color_distance(r, g, b, pr, pg, pb)
        if best_dist is None or d < best_dist:
            best, best_dist = i, d
    return best


def _build_index_map():
    """Replicates FillColorMap()'s index_map: 15-bit RGB -> palette index."""
    index_map = [0] * 32768
    for c in range(32768):
        r = (c & 0x7c00) >> 7
        g = (c & 0x3e0) >> 2
        b = (c & 0x1f) << 3
        index_map[c] = _closest_index(r, g, b)
    return index_map


def _to_cmap8(image, size, index_map):
    image = image.resize((size, size), Image.LANCZOS)
    px = image.load()
    out = bytearray(size * size)
    i = 0
    for y in range(size):
        for x in range(size):
            r, g, b, a = px[x, y]
            if a < 128:
                out[i] = B_TRANSPARENT_MAGIC_CMAP8
            else:
                index = ((r & 0xf8) << 7) | ((g & 0xf8) << 2) | (b >> 3)
                out[i] = index_map[index]
            i += 1
    return out


def main():
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(1)

    global Image
    from PIL import Image

    image = Image.open(sys.argv[1]).convert('RGBA')
    index_map = _build_index_map()

    large = _to_cmap8(image, B_LARGE_ICON, index_map)
    mini = _to_cmap8(image, B_MINI_ICON, index_map)

    with open(sys.argv[2], 'w') as f:
        f.write('resource large_icon $"%s";\n' % large.hex().upper())
        f.write('resource mini_icon $"%s";\n' % mini.hex().upper())

    print('Wrote %s (%d + %d bytes of icon data)'
          % (sys.argv[2], len(large), len(mini)))


if __name__ == '__main__':
    main()
