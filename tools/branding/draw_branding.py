#!/usr/bin/env python3
"""Draw the XT7-A artwork and write every file made from it.

  python3 tools/branding/draw_branding.py

XT7-A's own artwork: xt7a-icon.png (the app icon, a navy rounded tile
with "XT7A") and xt7a-splash.png (the wide banner art), both kept next to
this script. The svg/ drawings compose them with the wordmark and the
document page.

Writes, from the repository root:
  tools/branding/svg/*.svg              the drawings (the source)
  tools/branding/png/xt7a-<n>.png      the icon, 16 to 1024 px
  ide/Tools/Toolset/resources/community/ideSkin/
      splash.png                        the IDE's splash (591 x 306)
      about-background.png              the About box (532 x 327)
      logo.png, logo@extra-high.png     the wordmark (201 x 54, 402 x 108)
      logo-8.png                        the logo with its words (248 x 152)
  tools/branding/png/xt7a-document-<n>.png
                                        the stack file icon, a page with the logo
  engine/rsrc/development.ico, standalone.ico, installer.ico
  engine/rsrc/LiveCode.icns, Standalone.icns, Installer.icns
                                        the icon, for Windows and macOS: the
                                        IDE, the default of a standalone the
                                        IDE builds, and the installer
  engine/rsrc/document.ico, LiveCodeDoc.icns, StandaloneDoc.icns
                                        the stack file icon
  engine/rsrc/appicon-32.png            the Linux window icon (every engine)
  branding/xt7a-icon.icns, xt7a-icon.ico
                                        the icon, kept for the build scripts

A standalone whose settings name its own icons still gets those; only
the default (OXT Lite 7's "OXT L7" icon before) is XT7-A's now.

Where the IDE writes over the art, the art is left plain (the tests in
tests/tools/test_branding.py hold it to that):
  splash.png: field "status" is centred at 187,267, right aligned, in the
  stack's default (black) text colour, and the splash's alpha is the
  window's shape (home.rev sets the windowShape to it), so the splash is
  opaque everywhere and light under the status line.
  about-background.png: the About box (revabout.rev) puts its fields
  "version" and "edition" (black), its credits and its icons on the
  white below and right of the logo, and takes its shape from the image,
  so it is opaque and white there, as before.

Needs CairoSVG (python3 -m pip install cairosvg) and the DejaVu Sans font;
only this drawing step needs them. Without a working CairoSVG (its cairo
library is x86_64-only on this arm64 Mac) it falls back to rendering the
SVGs in Chrome's headless shell -- playwright's
chromium_headless_shell-* under ~/Library/Caches/ms-playwright -- with the
DejaVu fonts pulled in from LibreOffice.app's copies, and sips doing the
downscaling. The tests read the committed PNG files.
"""

import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, '..', '..'))
SKIN = os.path.join(REPO, 'ide', 'Tools', 'Toolset', 'resources', 'community', 'ideSkin')
RSRC = os.path.join(REPO, 'engine', 'rsrc')

ORANGE = '#F59E26'   # the artwork's amber
NAVY = '#0A1E49'     # the artwork's dark blue
INK = NAVY
GREY = '#5B6672'
ICON_MASTER = os.path.join(HERE, 'xt7a-icon.png')
SPLASH_MASTER = os.path.join(HERE, 'xt7a-splash.png')

ICON_SIZES = (16, 24, 32, 48, 64, 128, 256, 512, 1024)
SMALL_ICON_MAX = 48

# The svg/ drawings sit in svg/, so the masters next to this script are
# "../" away from them.
ICON_HREF = '../xt7a-icon.png'
SPLASH_HREF = '../xt7a-splash.png'


def icon():
    """The app icon: xt7a-icon.png as drawn, its rounded tile and
    transparent corners."""
    return svg(1024, 1024, f'<image href="{ICON_HREF}" width="1024" height="1024"/>')


def icon_small():
    return icon()


def nested_logo(x, y, size):
    return f'<image x="{x}" y="{y}" width="{size}" height="{size}" href="{ICON_HREF}"/>'


def svg(w, h, body):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">'
            f'{body}</svg>\n')


def wordmark(x, y, size, fg=INK, anchor='start'):
    """"XT7" in the navy and "-A" in the amber, all one size. DejaVu Sans
    Bold: "XT7" is 2.149 em wide and "-A" 1.189 em (separate <text>s:
    CairoSVG does not centre a line of <tspan>s)."""
    xt7, a = 2.149 * size, 1.189 * size
    if anchor == 'middle':
        x = x - (xt7 + a) / 2
    join = x + xt7
    return (f'<text x="{join:.1f}" y="{y}" text-anchor="end" font-family="DejaVu Sans" font-weight="bold" '
            f'font-size="{size}" fill="{fg}">XT7</text>'
            f'<text x="{join:.1f}" y="{y}" font-family="DejaVu Sans" font-weight="bold" '
            f'font-size="{size}" fill="{ORANGE}">-A</text>')


# The splash, at 2x (rendered at 591 x 306): the banner art cropped to
# fill the top, and below SPLASH_ART_BOTTOM (1x) a light band, where the
# IDE writes its loading status in black.
SPLASH_ART_BOTTOM = 232
SPLASH_STATUS = (0, 255, 591, 280)


def splash():
    return svg(1182, 612, f'''<image href="{SPLASH_HREF}" x="0" y="0" width="1182" height="{SPLASH_ART_BOTTOM * 2}" preserveAspectRatio="xMidYMid slice"/>
<rect x="0" y="{SPLASH_ART_BOTTOM * 2}" width="1182" height="{612 - SPLASH_ART_BOTTOM * 2}" fill="#EDF1F5"/>
<rect x="391" y="{SPLASH_ART_BOTTOM * 2 + 4}" width="400" height="4" rx="2" fill="{ORANGE}" fill-opacity="0.7"/>''')


def about():
    # 532 x 327, white as before; the logo and the wordmark where OXT Lite 7's
    # logo was (x 18 to 190, y 20 to 100)
    return svg(532, 327, f'''<rect width="532" height="327" fill="#FFFFFF"/>
{nested_logo(14, 16, 84)}{wordmark(104, 76, 38)}''')


def logo_wide():
    # 402 x 108 (logo@extra-high; logo.png is it at half size)
    return svg(402, 108, f'{nested_logo(4, 4, 100)}{wordmark(114, 74, 60)}')


def logo_tall():
    # 248 x 152 (logo-8)
    return svg(248, 152, f'{nested_logo(74, 2, 100)}{wordmark(124, 142, 34, anchor="middle")}')


def document():
    """A page with its corner folded and the logo on it: stack files."""
    return svg(1024, 1024, f'''<defs><linearGradient id="page" x1="0" y1="0" x2="0" y2="1">
<stop offset="0" stop-color="#FFFFFF"/><stop offset="1" stop-color="#E4E8EC"/></linearGradient></defs>
<path d="M200 40 H660 L860 240 V984 H200 Z" fill="url(#page)" stroke="#9AA3AD" stroke-width="12" stroke-linejoin="round"/>
<path d="M660 40 V240 H860 Z" fill="#C9D0D7" stroke="#9AA3AD" stroke-width="12" stroke-linejoin="round"/>
{nested_logo(270, 330, 520)}''')


def document_small():
    return svg(1024, 1024, f'''<path d="M170 30 H680 L880 230 V994 H170 Z" fill="#FFFFFF" stroke="#7D8792" stroke-width="40" stroke-linejoin="round"/>
<path d="M680 30 V230 H880 Z" fill="#C9D0D7" stroke="#7D8792" stroke-width="40" stroke-linejoin="round"/>
{nested_logo(215, 300, 620)}''')


def start_center():
    """The Start Center's background (742 x 455): the icon and wordmark
    on a navy band over a light card."""
    icon_w, gap, size = 64, 20, 46
    x = (742 - (icon_w + gap + 3.338 * size)) / 2
    return svg(742, 455, f'''<defs><linearGradient id="band" x1="0" y1="0" x2="0" y2="1">
<stop offset="0" stop-color="#102A5C"/><stop offset="1" stop-color="#071434"/></linearGradient></defs>
<rect width="742" height="455" fill="#EDF1F5"/>
<rect width="742" height="96" fill="url(#band)"/>
<rect y="96" width="742" height="4" fill="{ORANGE}"/>
{nested_logo(f'{x:.1f}', 16, icon_w)}{wordmark(x + icon_w + gap, 64, size, fg='#FFFFFF')}''')


DRAWINGS = {
    'document.svg': document,
    'document-small.svg': document_small,
    'icon.svg': icon,
    'icon-small.svg': icon_small,
    'splash.svg': splash,
    'about.svg': about,
    'logo-wide.svg': logo_wide,
    'logo-tall.svg': logo_tall,
    'start-center.svg': start_center,
}


def render(name, out, width, height):
    try:
        import cairosvg
    except (ImportError, OSError):
        render_chrome(name, out, width, height)
        return
    cairosvg.svg2png(url=os.path.join(HERE, 'svg', name), write_to=out,
                     output_width=width, output_height=height)
    print('wrote %s (%d x %d)' % (os.path.relpath(out, REPO), width, height))


CHROME = '/Applications/LibreOffice.app/Contents/Resources/fonts/truetype'


def chrome_shell():
    import glob
    hits = sorted(glob.glob(os.path.expanduser(
        '~/Library/Caches/ms-playwright/chromium_headless_shell-*/'
        'chrome-headless-shell-*/chrome-headless-shell')))
    if not hits:
        raise SystemExit('no cairosvg and no chrome-headless-shell to render with')
    return hits[-1]


def render_chrome(name, out, width, height):
    """Rasterise the SVG with chrome-headless-shell at its own (2x) size and
    downscale with sips; the DejaVu fonts come from LibreOffice.app via
    @font-face, so the wordmark's metrics match CairoSVG's."""
    import subprocess, tempfile
    svg_path = os.path.join(HERE, 'svg', name)
    with open(svg_path, encoding='utf-8') as f:
        body = f.read()
    html = ('<!doctype html><base href="file://%s/"><style>'
            '@font-face{font-family:"DejaVu Sans";src:url("file://%s/DejaVuSans.ttf")}'
            '@font-face{font-family:"DejaVu Sans";font-weight:bold;'
            'src:url("file://%s/DejaVuSans-Bold.ttf")}'
            'body{margin:0}svg{display:block}</style>%s'
            % (os.path.join(HERE, 'svg'), CHROME, CHROME, body))
    m = re.search(r'width="(\d+)" height="(\d+)"', body)
    with tempfile.TemporaryDirectory() as tmp:
        page = os.path.join(tmp, 'page.html')
        shot = os.path.join(tmp, 'shot.png')
        with open(page, 'w', encoding='utf-8') as f:
            f.write(html)
        subprocess.check_call([chrome_shell(), '--screenshot=' + shot,
                               '--window-size=%s,%s' % (m.group(1), m.group(2)),
                               '--default-background-color=00000000',
                               '--hide-scrollbars', 'file://' + page],
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.check_call(['sips', '-z', str(height), str(width), shot,
                               '--out', out],
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    print('wrote %s (%d x %d)' % (os.path.relpath(out, REPO), width, height))


def main():
    os.makedirs(os.path.join(HERE, 'svg'), exist_ok=True)
    for name, draw in DRAWINGS.items():
        with open(os.path.join(HERE, 'svg', name), 'w', encoding='utf-8', newline='\n') as f:
            f.write(draw())
    png = os.path.join(HERE, 'png')
    os.makedirs(png, exist_ok=True)
    for n in ICON_SIZES:
        render('icon-small.svg' if n <= SMALL_ICON_MAX else 'icon.svg',
               os.path.join(png, 'xt7a-%d.png' % n), n, n)
    render('splash.svg', os.path.join(SKIN, 'splash.png'), 591, 306)
    render('about.svg', os.path.join(SKIN, 'about-background.png'), 532, 327)
    render('logo-wide.svg', os.path.join(SKIN, 'logo.png'), 201, 54)
    render('logo-wide.svg', os.path.join(SKIN, 'logo@extra-high.png'), 402, 108)
    render('logo-tall.svg', os.path.join(SKIN, 'logo-8.png'), 248, 152)
    render('start-center.svg', os.path.join(SKIN, 'startCenterBackground.png'), 742, 455)
    for n in ICON_SIZES:
        render('document-small.svg' if n <= SMALL_ICON_MAX else 'document.svg',
               os.path.join(png, 'xt7a-document-%d.png' % n), n, n)
    import shutil
    shutil.copyfile(os.path.join(png, 'xt7a-32.png'), os.path.join(RSRC, 'appicon-32.png'))
    print('wrote engine/rsrc/appicon-32.png')

    sys.path.insert(0, HERE)
    import ico
    import icns
    win_sizes = (16, 24, 32, 48, 64, 128, 256)
    mac_sizes = (32, 64, 128, 256, 512, 1024)
    for kind, names in (('', ('development.ico', 'standalone.ico', 'installer.ico')),
                        ('-document', ('document.ico',))):
        for name in names:
            ico.write(os.path.join(RSRC, name), [os.path.join(png, 'xt7a%s-%d.png' % (kind, n)) for n in win_sizes])
            print('wrote engine/rsrc/%s' % name)
    for kind, names in (('', ('LiveCode.icns', 'Standalone.icns', 'Installer.icns')),
                        ('-document', ('LiveCodeDoc.icns', 'StandaloneDoc.icns'))):
        data = icns.build_from_files([os.path.join(png, 'xt7a%s-%d.png' % (kind, n)) for n in mac_sizes])
        for name in names:
            with open(os.path.join(RSRC, name), 'wb') as f:
                f.write(data)
            print('wrote engine/rsrc/%s' % name)
    icons = os.path.join(REPO, 'branding')
    ico.write(os.path.join(icons, 'xt7a-icon.ico'),
              [os.path.join(png, 'xt7a-%d.png' % n) for n in win_sizes])
    with open(os.path.join(icons, 'xt7a-icon.icns'), 'wb') as f:
        f.write(icns.build_from_files([os.path.join(png, 'xt7a-%d.png' % n) for n in mac_sizes]))
    print('wrote branding/xt7a-icon.ico and branding/xt7a-icon.icns')
    return 0


if __name__ == '__main__':
    sys.exit(main())
