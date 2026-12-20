# Haiku runtime libraries (x86_64)

On Haiku the engine draws through X11 and GTK 2, as on Linux. Haiku has
neither: Xlibe gives it X11 calls, and HaikuPorts has GTK 3 and 4 only. OXT
Lite 7 shipped these libraries in its `Runtime/Haiku/x86_64/lib` folder,
built for Haiku x86_64; XT7-A ships the same files, unchanged, so the IDE and
standalones behave as they did there.

| File | What it is | Licence |
| --- | --- | --- |
| `libX11.so` | Xlibe (the X11 calls on Haiku's own windows), as OXT Lite 7 built it | MIT |
| `libXext.so`, `libXrender.so`, `libXft.so`, `libXinerama.so`, `libcairo_xlib_stub.so` | Small stand-ins for X extensions Xlibe does not have | MIT |
| `libatk-1.0.so` | ATK | LGPL 2.1 or later |
| `libgdk-x11-2.0.so`, `libgtk-x11-2.0.so` | GTK 2.24.33 and its GDK | LGPL 2.1 or later |

They need, from HaikuPorts, `pango cairo glib2 gdk_pixbuf fontconfig
freetype harfbuzz`. `tools/build-haiku.sh` copies them into
`haiku-x86_64-bin/lib/` with their `.so.N` names, and `tools/package.py`
puts that folder beside the IDE and the Haiku standalone engine.
GTK 2 and ATK's sources are at https://download.gnome.org/sources/ and
Xlibe's at https://github.com/waddlesplash/xlibe.
