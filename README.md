![XT7-A](.github/github-banner.jpeg)

# XT7-A

XT7-A is a free, open source xTalk development environment built on the
LiveCode Community 7 engine. You build programs with an English-like
scripting language in the HyperCard/HyperTalk tradition ("xTalk"): you lay
out stacks of cards with buttons, fields and other controls, and write
scripts that respond to what the user does.

```
on mouseUp
   put "Hello, world!" into field "Greeting"
end mouseUp
```

XT7-A stays on the 7 engine on purpose. It has no widgets and no LiveCode
Builder: the goal is a solid, fast, well-tested classic xTalk engine and
IDE that keeps running the stacks people already have.

<p align="center">
  <a href="https://github.com/saracen36/XT7A/releases/latest">
    <img src="https://img.shields.io/badge/DOWNLOAD-Latest%20Release-brightgreen?style=for-the-badge&logo=github"
         alt="Download latest release" height="50">
  </a>
</p>

## Status

The latest release:
[XT7-A for macOS](https://github.com/saracen36/XT7A/releases/latest)
— Intel (macOS 10.9 and later), Apple Silicon (macOS 11 and later), and a
universal build that runs natively on both. Builds for the other platforms
are still to come. The work ahead:

- Reproducible builds and continuous integration on Windows, macOS and
  Linux.
- A test suite, including a corpus of existing stacks that must keep
  opening and running exactly as before.
- Security and crash fixes, many of them carried over from
  OXT-Beyond and OXTB7,
  and current versions of the third-party libraries (OpenSSL 3.5 and Curl 8
  since 7.4.2).
- Quality-of-life fixes in the IDE, and the XT7-A branding.
- Installers and portable packages for each platform.

Compatibility comes first: a change that would alter what an existing
script or stack does is kept out, or made opt-in.

## Where XT7-A comes from

- **LiveCode Community 7.1.4** (2015), the GPLv3 edition of LiveCode by
  LiveCode Ltd and its contributors. That release is at
  [github.com/livecode/livecode](https://github.com/livecode/livecode/tree/7.1.4),
  with its `ide` and `thirdparty` submodules.
- **OXT Lite 7** by Tom Perry, which carries 7.1.4 forward as version
  7.4.1: 64-bit and Apple Silicon macOS work, Linux on ARM and RISC-V,
  Haiku and FreeBSD ports, a PowerPC Mac OS X 10.4 port, `webDownload` and
  other engine additions.
- **OXTB7** (OpenXTalk Beyond 7), the OpenXTalk community's continuation of
  OXT Lite 7 on the 7 engine -- was OXTB7, now XT7-A. saracen36 picked the
  project up and made this independent fork
  ([github.com/saracen36/XT7A](https://github.com/saracen36/XT7A)), which is
  now maintained separately from the previous maintainer.

This repository began as a snapshot of that tree, so its own history holds
XT7-A's changes only; [NOTICE-OF-MODIFICATIONS.md](NOTICE-OF-MODIFICATIONS.md)
says where the earlier history is. See also [CREDITS.md](CREDITS.md).
LiveCode's own README for this source is kept at
[docs/history/README-LiveCode-7.md](docs/history/README-LiveCode-7.md).

## Building

See [BUILDING.md](BUILDING.md): `tools/build-windows.ps1` on Windows and
`tools/build-linux.sh` on Linux fetch the prebuilt libraries and build every
engine and external. CI builds Windows and Linux on every pull request.

## Running on Linux

XT7-A needs GTK 2 (`libgtk2.0-0` on Debian and Ubuntu). Started from a
terminal, it can print two messages that come from GTK 2 and change nothing
in XT7-A:

- `Unable to locate theme engine in module_path: "adwaita"`: the desktop's
  theme is Adwaita and GTK 2's engine for it is not installed (Debian and
  Ubuntu have it in `gnome-themes-extra`). Controls are then drawn in GTK
  2's plain look.
- `GLib-GObject-CRITICAL ... GtkSettings ... instance finalization` when it
  quits: GTK 2 tidying up as the engine closes its connection to the
  display, after every window has closed.

To see which system libraries the engine loads, and from where, start it
with `XT7A_STUB_LOG=1` set.

## Community

Questions and discussion: the [OpenXTalk forums](https://openxtalk.org/forum/).
Bug reports and pull requests are welcome here.

## Licence

XT7-A is free software under the GNU General Public License version 3, with
the exception for OpenSSL and ATL that LiveCode Ltd granted; see
[LICENSE](LICENSE). Third-party libraries in `thirdparty/` keep their own
licences: the ones built from source in their own folders, the bundled
binaries in [thirdparty/licenses](thirdparty/licenses/README.md), and the
prebuilt OpenSSL, Curl and ICU in [prebuilt/licenses](prebuilt/licenses/README.md).
