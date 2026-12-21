# Licences of the bundled third-party binaries

Some folders of `thirdparty/` hold other projects' libraries as built
binaries, with no source and, until this folder, no licence beside them.
This file says what each one is, which licence it is under and where its
source is; the licences themselves are here:

- `notices/<library>.txt`: the library's copyright notices and licence
  terms. Most are the `copyright` file of that library's Ubuntu 24.04
  package, which collects them from the library's source; the binaries here
  are other builds of the same libraries, sometimes of another version, so a
  copyright year or a contributor can differ from the exact source of a
  file. ICU's is the `LICENSE` of ICU 72 and Xlibe's the `LICENSE.txt` of
  its repository. Those package files also cover parts of a package that
  are not in these binaries (its documentation, its build scripts), under
  licences such as the GFDL that have no text here.
- `texts/`: the full text of the licences those notices name by a path
  such as `/usr/share/common-licenses/LGPL-2.1`: [LGPL 2.0](texts/LGPL-2.0.txt),
  [LGPL 2.1](texts/LGPL-2.1.txt), [GPL 2](texts/GPL-2.0.txt),
  [GPL 3](texts/GPL-3.0.txt), the
  [GCC Runtime Library Exception 3.1](texts/GCC-RUNTIME-EXCEPTION-3.1.txt),
  [Apache 2.0](texts/Apache-2.0.txt), [MPL 1.1](texts/MPL-1.1.txt), and
  [OpenSSL 1.1.1's licence](texts/OpenSSL-1.1.1.txt).

The libraries XT7-A builds from source (`thirdparty/lib*`) keep their
licences in their own folders, and the prebuilt OpenSSL, Curl and ICU that
builds download have theirs in `prebuilt/licenses/`. `tests/tools/test_thirdparty_licenses.py`
fails when a binary is added to one of the folders below without a row
here.

## What the LGPL and GPL libraries ask for

Many of these libraries are under the LGPL (the GNU C Library, GTK 2, GLib,
Pango, ATK, gdk-pixbuf, cairo, FriBidi and others), and libgcc and
libstdc++ under the GPL with the GCC Runtime Library Exception. Passing
their binaries on, in this repository, in an IDE download or inside a
standalone, comes with two duties: the licence text goes with them (this
folder), and the recipient must be able to get the source of the exact
version passed on. The "Source" column names where each project publishes
its releases. That is where to look, and it is not by itself the
"corresponding source" of these builds: the versions below are recorded
only where a folder's own files say them. A project that distributes these
binaries should either keep the matching source archives where the
binaries are downloaded from, or make the written offer the licences
describe.

## `thirdparty/SteamOS-libraries/` (Linux x86_64)

GTK 2 and what it needs, copied from an Arch Linux based system (the GNU C
Library in it is 2.37, its GCC runtime 13.1.1). The versions of the other
libraries were not recorded when they were copied. No script of this tree
reads the folder; `tools/steamos_runtime.py` makes the SteamOS runtime the
builds ship from Debian's packages instead.

| Files | Library | Licence | Notice | Source |
| --- | --- | --- | --- | --- |
| `libatk-1.0.so.0` | ATK | LGPL-2.0-or-later | [notices/atk.txt](notices/atk.txt) | https://download.gnome.org/sources/atk/ |
| `libbrotlicommon.so.1`, `libbrotlidec.so.1` | Brotli | MIT | [notices/brotli.txt](notices/brotli.txt) | https://github.com/google/brotli/releases |
| `libbz2.so.1.0` | bzip2 | bzip2 licence (BSD-like) | [notices/bzip2.txt](notices/bzip2.txt) | https://sourceware.org/pub/bzip2/ |
| `libcairo.so.2` | cairo | LGPL-2.1-only or MPL-1.1 | [notices/cairo.txt](notices/cairo.txt) | https://cairographics.org/releases/ |
| `libexpat.so.1` | Expat | MIT | [notices/expat.txt](notices/expat.txt) | https://github.com/libexpat/libexpat/releases |
| `libfontconfig.so.1` | Fontconfig | MIT-like (HPND) | [notices/fontconfig.txt](notices/fontconfig.txt) | https://www.freedesktop.org/software/fontconfig/release/ |
| `libfreetype.so.6` | FreeType | FreeType Licence (FTL) or GPL-2.0-or-later | [notices/freetype.txt](notices/freetype.txt) | https://download.savannah.gnu.org/releases/freetype/ |
| `libgcc_s.so.1`, `libstdc++.so.6` | GCC runtime libraries (libgcc, libstdc++) | GPL-3.0-or-later with the GCC Runtime Library Exception 3.1 | [notices/gcc.txt](notices/gcc.txt) | https://ftp.gnu.org/gnu/gcc/ |
| `libgdk_pixbuf-2.0.so.0` | gdk-pixbuf | LGPL-2.1-or-later | [notices/gdk-pixbuf.txt](notices/gdk-pixbuf.txt) | https://download.gnome.org/sources/gdk-pixbuf/ |
| `libgio-2.0.so.0`, `libglib-2.0.so.0`, `libgmodule-2.0.so.0`, `libgobject-2.0.so.0` | GLib (glib, gobject, gmodule, gio) | LGPL-2.1-or-later | [notices/glib.txt](notices/glib.txt) | https://download.gnome.org/sources/glib/ |
| `ld-linux-x86-64.so.2`, `libc.so.6`, `libm.so.6` | GNU C Library | LGPL-2.1-or-later | [notices/glibc.txt](notices/glibc.txt) | https://ftp.gnu.org/gnu/glibc/ |
| `libfribidi.so.0` | GNU FriBidi | LGPL-2.1-or-later | [notices/fribidi.txt](notices/fribidi.txt) | https://github.com/fribidi/fribidi/releases |
| `libgraphite2.so.3` | Graphite2 | LGPL-2.1-or-later, or MPL-1.1, or GPL-2.0-or-later | [notices/graphite2.txt](notices/graphite2.txt) | https://github.com/silnrsi/graphite/releases |
| `libgdk-x11-2.0.so.0`, `libgtk-x11-2.0.so.0` | GTK 2 (GTK and GDK) | LGPL-2.0-or-later | [notices/gtk2.txt](notices/gtk2.txt) | https://download.gnome.org/sources/gtk+/2.24/ |
| `libharfbuzz.so.0` | HarfBuzz | MIT ("Old MIT") | [notices/harfbuzz.txt](notices/harfbuzz.txt) | https://github.com/harfbuzz/harfbuzz/releases |
| `libicudata.so.72`, `libicuuc.so.72` | ICU (International Components for Unicode) | Unicode licence (ICU) | [notices/icu.txt](notices/icu.txt) | https://github.com/unicode-org/icu/releases |
| `libdatrie.so.1` | libdatrie | LGPL-2.1-or-later | [notices/libdatrie.txt](notices/libdatrie.txt) | https://linux.thai.net/pub/thailinux/software/libthai/ |
| `libffi.so.8` | libffi | MIT | [notices/libffi.txt](notices/libffi.txt) | https://github.com/libffi/libffi/releases |
| `libjpeg.so.8` | libjpeg-turbo | IJG, BSD-3-Clause and zlib | [notices/libjpeg-turbo.txt](notices/libjpeg-turbo.txt) | https://github.com/libjpeg-turbo/libjpeg-turbo/releases |
| `libpng16.so.16` | libpng | libpng licence | [notices/libpng.txt](notices/libpng.txt) | https://sourceforge.net/projects/libpng/files/ |
| `libthai.so.0` | libthai | LGPL-2.1-or-later | [notices/libthai.txt](notices/libthai.txt) | https://linux.thai.net/pub/thailinux/software/libthai/ |
| `libtiff.so.6` | LibTIFF | libtiff licence (BSD-like) | [notices/libtiff.txt](notices/libtiff.txt) | https://download.osgeo.org/libtiff/ |
| `libX11.so.6` | libX11 | MIT and similar (X.Org) | [notices/libx11.txt](notices/libx11.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libXau.so.6` | libXau | MIT (X.Org) | [notices/libxau.txt](notices/libxau.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libxcb-render.so.0`, `libxcb-shm.so.0`, `libxcb.so.1` | libxcb | MIT (X.Org) | [notices/libxcb.txt](notices/libxcb.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libXcomposite.so.1` | libXcomposite | MIT (X.Org) | [notices/libxcomposite.txt](notices/libxcomposite.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libXcursor.so.1` | libXcursor | MIT (X.Org) | [notices/libxcursor.txt](notices/libxcursor.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libXdamage.so.1` | libXdamage | MIT (X.Org) | [notices/libxdamage.txt](notices/libxdamage.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libXdmcp.so.6` | libXdmcp | MIT (X.Org) | [notices/libxdmcp.txt](notices/libxdmcp.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libXext.so.6` | libXext | MIT and similar (X.Org) | [notices/libxext.txt](notices/libxext.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libXfixes.so.3` | libXfixes | MIT (X.Org) | [notices/libxfixes.txt](notices/libxfixes.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libXft.so.2` | libXft | MIT (X.Org) | [notices/libxft.txt](notices/libxft.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libXi.so.6` | libXi | MIT (X.Org) | [notices/libxi.txt](notices/libxi.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libXinerama.so.1` | libXinerama | MIT (X.Org) | [notices/libxinerama.txt](notices/libxinerama.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libxml2.so.2` | libxml2 | MIT | [notices/libxml2.txt](notices/libxml2.txt) | https://download.gnome.org/sources/libxml2/ |
| `libXrandr.so.2` | libXrandr | MIT (X.Org) | [notices/libxrandr.txt](notices/libxrandr.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libXrender.so.1` | libXrender | MIT (X.Org) | [notices/libxrender.txt](notices/libxrender.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libXv.so.1` | libXv | MIT (X.Org) | [notices/libxv.txt](notices/libxv.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libpango-1.0.so.0`, `libpangocairo-1.0.so.0`, `libpangoft2-1.0.so.0`, `libpangoxft-1.0.so.0` | Pango | LGPL-2.0-or-later | [notices/pango.txt](notices/pango.txt) | https://download.gnome.org/sources/pango/ |
| `libpcre.so.1` | PCRE | BSD-3-Clause | [notices/pcre.txt](notices/pcre.txt) | https://sourceforge.net/projects/pcre/files/pcre/ |
| `libpcre2-8.so.0` | PCRE2 | BSD-3-Clause with the PCRE2 exception | [notices/pcre2.txt](notices/pcre2.txt) | https://github.com/PCRE2Project/pcre2/releases |
| `libpixman-1.so.0` | pixman | MIT | [notices/pixman.txt](notices/pixman.txt) | https://cairographics.org/releases/ |
| `libblkid.so.1`, `libmount.so.1`, `libuuid.so.1` | util-linux (libblkid, libmount, libuuid) | LGPL-2.1-or-later (libblkid, libmount); BSD-3-Clause (libuuid) | [notices/util-linux.txt](notices/util-linux.txt) | https://www.kernel.org/pub/linux/utils/util-linux/ |
| `liblzma.so.5` | XZ Utils (liblzma) | public domain / 0BSD | [notices/xz.txt](notices/xz.txt) | https://github.com/tukaani-project/xz/releases |
| `libz.so.1` | zlib | zlib licence | [notices/zlib.txt](notices/zlib.txt) | https://zlib.net/fossils/ |
| `libzstd.so.1` | Zstandard | BSD-3-Clause or GPL-2.0-only | [notices/zstd.txt](notices/zstd.txt) | https://github.com/facebook/zstd/releases |

`gdk-pixbuf-2.0/2.10.0/loaders.cache` is a list of image loaders that
gdk-pixbuf writes, not a library.

## `thirdparty/Haiku-libraries-x64/` (Haiku x86_64)

Copies of HaikuPorts' packages, with their versions in that folder's
`README.md`. Each library is there twice, under its short and its full
name; one row covers both. HaikuPorts' recipes, which name the source
archive of each package, are at https://github.com/haikuports/haikuports.

| Files | Library | Licence | Notice | Source |
| --- | --- | --- | --- | --- |
| `libcairo.so.2` | cairo | LGPL-2.1-only or MPL-1.1 | [notices/cairo.txt](notices/cairo.txt) | https://cairographics.org/releases/ |
| `libfontconfig.so.1` | Fontconfig | MIT-like (HPND) | [notices/fontconfig.txt](notices/fontconfig.txt) | https://www.freedesktop.org/software/fontconfig/release/ |
| `libfreetype.so.6` | FreeType | FreeType Licence (FTL) or GPL-2.0-or-later | [notices/freetype.txt](notices/freetype.txt) | https://download.savannah.gnu.org/releases/freetype/ |
| `libgcc_s.so.1`, `libstdc++.so.6` | GCC runtime libraries (libgcc, libstdc++) | GPL-3.0-or-later with the GCC Runtime Library Exception 3.1 | [notices/gcc.txt](notices/gcc.txt) | https://ftp.gnu.org/gnu/gcc/ |
| `libgdk_pixbuf-2.0.so.0` | gdk-pixbuf | LGPL-2.1-or-later | [notices/gdk-pixbuf.txt](notices/gdk-pixbuf.txt) | https://download.gnome.org/sources/gdk-pixbuf/ |
| `libgio-2.0.so.0`, `libglib-2.0.so.0`, `libgobject-2.0.so.0` | GLib (glib, gobject, gmodule, gio) | LGPL-2.1-or-later | [notices/glib.txt](notices/glib.txt) | https://download.gnome.org/sources/glib/ |
| `libfribidi.so.0` | GNU FriBidi | LGPL-2.1-or-later | [notices/fribidi.txt](notices/fribidi.txt) | https://github.com/fribidi/fribidi/releases |
| `libintl.so.8` | GNU gettext runtime (libintl) | LGPL-2.1-or-later | [notices/gettext.txt](notices/gettext.txt) | https://ftp.gnu.org/gnu/gettext/ |
| `libiconv.so.2` | GNU libiconv | LGPL-2.1-or-later | [notices/libiconv.txt](notices/libiconv.txt) | https://ftp.gnu.org/gnu/libiconv/ |
| `libharfbuzz.so.0` | HarfBuzz | MIT ("Old MIT") | [notices/harfbuzz.txt](notices/harfbuzz.txt) | https://github.com/harfbuzz/harfbuzz/releases |
| `libffi.so.8` | libffi | MIT | [notices/libffi.txt](notices/libffi.txt) | https://github.com/libffi/libffi/releases |
| `libjpeg.so.62` | libjpeg-turbo | IJG, BSD-3-Clause and zlib | [notices/libjpeg-turbo.txt](notices/libjpeg-turbo.txt) | https://github.com/libjpeg-turbo/libjpeg-turbo/releases |
| `libpng16.so.16` | libpng | libpng licence | [notices/libpng.txt](notices/libpng.txt) | https://sourceforge.net/projects/libpng/files/ |
| `libtiff.so.6` | LibTIFF | libtiff licence (BSD-like) | [notices/libtiff.txt](notices/libtiff.txt) | https://download.osgeo.org/libtiff/ |
| `libpango-1.0.so.0`, `libpangocairo-1.0.so.0`, `libpangoft2-1.0.so.0` | Pango | LGPL-2.0-or-later | [notices/pango.txt](notices/pango.txt) | https://download.gnome.org/sources/pango/ |
| `libpcre2-8.so.0` | PCRE2 | BSD-3-Clause with the PCRE2 exception | [notices/pcre2.txt](notices/pcre2.txt) | https://github.com/PCRE2Project/pcre2/releases |
| `libpixman-1.so.0` | pixman | MIT | [notices/pixman.txt](notices/pixman.txt) | https://cairographics.org/releases/ |
| `libX11.so.6`, `libXext.so.6` | Xlibe (the X11 calls on Haiku's own windows) | MIT | [notices/xlibe.txt](notices/xlibe.txt) | https://github.com/waddlesplash/xlibe |
| `libz.so.1` | zlib | zlib licence | [notices/zlib.txt](notices/zlib.txt) | https://zlib.net/fossils/ |

## `thirdparty/ARM-libraries-Linux32/` and `thirdparty/ARM-libraries-Linux64/` (Linux ARM)

Files unpacked from Debian packages by `build-pi-armv7-hf.sh` and
`build-pi-arm64-a76.sh`. Each folder already carries its packages' own
copyright files under `usr/share/doc/<package>/copyright`; the same
libraries' notices are here too. Debian's sources for a package are at
https://sources.debian.org/.

| Files | Library | Licence | Notice | Source |
| --- | --- | --- | --- | --- |
| `libX11.so.6` | libX11 | MIT and similar (X.Org) | [notices/libx11.txt](notices/libx11.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libXau.so.6` | libXau | MIT (X.Org) | [notices/libxau.txt](notices/libxau.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libxcb.so.1` | libxcb | MIT (X.Org) | [notices/libxcb.txt](notices/libxcb.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libXdmcp.so.6` | libXdmcp | MIT (X.Org) | [notices/libxdmcp.txt](notices/libxdmcp.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libXext.so.6` | libXext | MIT and similar (X.Org) | [notices/libxext.txt](notices/libxext.txt) | https://xorg.freedesktop.org/releases/individual/lib/ |
| `libz.so.1` | zlib | zlib licence | [notices/zlib.txt](notices/zlib.txt) | https://zlib.net/fossils/ |

## `thirdparty/standalones/` (Debian packages)

`.deb` files as Debian published them, for amd64 and i386: libgtk2.0-0
2.24.33, libpango-1.0-0 1.56.3, libfontconfig1 2.15.0, libfreetype6 2.13.3,
libjpeg62-turbo 2.1.5, libcups2 2.4.2 and libcanberra-gtk-module 0.30. Each
package holds its own `usr/share/doc/<package>/copyright`. The notices of
GTK 2, Pango, Fontconfig, FreeType and libjpeg-turbo are in the tables
above; the other two:

| Files | Library | Licence | Notice | Source |
| --- | --- | --- | --- | --- |
| `libcups2_*.deb` | CUPS | Apache-2.0 with the CUPS exception | [notices/cups.txt](notices/cups.txt) | https://github.com/OpenPrinting/cups/releases |
| `libcanberra-gtk-module_*.deb` | libcanberra | LGPL-2.1-or-later | [notices/libcanberra.txt](notices/libcanberra.txt) | http://0pointer.de/lennart/projects/libcanberra/ |

The source of each package, at the version in its file name, is at
https://snapshot.debian.org/ and https://sources.debian.org/.

## `thirdparty/ARM-libraries-arm64/` (macOS arm64)

Built for macOS on Apple Silicon and used by `build-arm64.sh` and
`build-standalones-mac.sh`. The versions are the ones the folder's
`pkgconfig` files give.

| Files | Library | Licence | Notice | Source |
| --- | --- | --- | --- | --- |
| `openssl/` (headers, `bin/openssl`, `bin/c_rehash`) | OpenSSL 1.1.1w | OpenSSL and SSLeay licences | [texts/OpenSSL-1.1.1.txt](texts/OpenSSL-1.1.1.txt) | https://www.openssl.org/source/old/1.1.1/ |
| `postgresql/` (headers, `libpq.5.14.dylib`) | PostgreSQL 14.10 client library | PostgreSQL licence | [notices/postgresql.txt](notices/postgresql.txt) | https://www.postgresql.org/ftp/source/v14.10/ |
| `iodbc/` (headers, `iodbctest`, `iodbctestw`) | iODBC 3.52.16 | LGPL-2.0-only or BSD-3-Clause | [notices/iodbc.txt](notices/iodbc.txt) | https://github.com/openlink/iODBC/releases/tag/v3.52.16 |
| `zlib/` (headers) | zlib 1.3.1 | zlib licence | [notices/zlib.txt](notices/zlib.txt) | https://zlib.net/fossils/ |
| `ARM bundles/`, `Database Drivers/` | XT7-A's own externals (revdb, revxml, revzip, revbrowser, revspeech and the database drivers), built from this tree | GPL-3.0 with LiveCode's exception, see `LICENSE` | | this repository |

OpenSSL 1.1.1 has had no public security fixes since September 2023. The
builds CI makes link the OpenSSL 3.5 of `prebuilt/` instead.

## `thirdparty/haiku-runtime/` (Haiku x86_64)

GTK 2.24.33, ATK and Xlibe as OXT Lite 7 built them for Haiku; that
folder's `README.md` lists them. Their notices are
[notices/gtk2.txt](notices/gtk2.txt), [notices/atk.txt](notices/atk.txt)
and [notices/xlibe.txt](notices/xlibe.txt).

## `thirdparty/python2/`

Python 2.7.18's source archive and an install built from it, under the
Python Software Foundation licence; the archive holds its `LICENSE`.
