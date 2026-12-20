# Haiku System Libraries (x86_64) - Backup

These are the Haiku system libraries required to run LiveCode Community
standalones on Haiku R1/beta6 x86_64. They are backed up here in case the
HaikuPorts repository becomes unavailable.

## Source

Copied from a running Haiku R1/beta6 x86_64 VM and the Haiku cross-compiler
sysroot. Versions match the installed packages as of 2026-09-10.

## Direct dependencies (bundled in standalone lib/)

| Library | Version | Package |
|---------|---------|---------|
| libX11.so.6.3.0 | 0.3.3 | xlibe |
| libXext.so.6.4.0 | 0.3.3 | xlibe |
| libpango-1.0.so.0.5800.0 | 1.58.0 | pango |
| libpangoft2-1.0.so.0.5800.0 | 1.58.0 | pango |
| libpangocairo-1.0.so.0.5800.0 | 1.58.0 | pango |
| libgobject-2.0.so.0.8800.1 | 2.88.1 | glib2 |
| libglib-2.0.so.0.8800.1 | 2.88.1 | glib2 |
| libgio-2.0.so.0.8800.1 | 2.88.1 | glib2 |
| libgdk_pixbuf-2.0.so.0.4400.7 | 2.44.7 | gdk_pixbuf |
| libcairo.so.2.11804.4 | 1.18.4 | cairo |
| libharfbuzz.so.0.61440.0 | 14.4.0 | harfbuzz |
| libfontconfig.so.1.16.1 | 2.18.2 | fontconfig |
| libfreetype.so.6.20.6 | 2.14.3 | freetype |

## Transitive dependencies (from Haiku system)

| Library | Version | Package |
|---------|---------|---------|
| libfribidi.so.0.4.0 | 1.0.16 | fribidi |
| libffi.so.8.1.4 | 3.4.6 | libffi |
| libintl.so.8.4.6 | 0.22.4 | gettext |
| libpcre2-8.so.0.14.0 | 10.45 | pcre2 |
| libpng16.so.16.53.0 | 1.6.53 | libpng |
| libjpeg.so.62.4.0 | 9e | libjpeg |
| libtiff.so.6.1.0 | 4.5.1 | libtiff |
| libz.so.1.3.2 | 1.3.2 | zlib |
| libpixman-1.so.0.46.4 | 0.46.4 | pixman |
| libiconv.so.2.7.0 | 1.17 | libiconv |
| libstdc++.so.6.0.32 | 13.3.0 | gcc_syslibs |
| libgcc_s.so.1 | 13.3.0 | gcc_syslibs |

## Install command (if packages are available)

    pkgman install xlibe xlibe_devel \
        cairo cairo_debuginfo \
        pango \
        glib2 \
        atk \
        gtk3 \
        gdk_pixbuf \
        fontconfig fontconfig_debuginfo \
        freetype freetype_debuginfo \
        harfbuzz harfbuzz_glib

## Note

The LiveCode standalone also bundles its own copies of GTK2, GDK2, ATK,
XRender, Xft, Xinerama, and supplement libraries (compiled from source
in prebuilt/lib/haiku/x86_64/src/). Those are NOT included here.
