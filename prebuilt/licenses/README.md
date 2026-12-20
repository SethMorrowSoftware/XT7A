# Licences of the prebuilt libraries

`tools/prebuilts.py` downloads prebuilt copies of these libraries, which
XT7-A's engines link statically. Their licences:

| Library | Version in the current set | Licence |
|---|---|---|
| OpenSSL | 3.5.9 (long-term support) | [OpenSSL-3.txt](OpenSSL-3.txt) (Apache License 2.0) |
| Curl | 8.22.0 (Linux and Windows; macOS uses the system's) | [curl.txt](curl.txt) |
| ICU | 58.2 | [ICU-58.txt](ICU-58.txt) |

OpenSSL and curl are built by `tools/build_prebuilts.py` from the official
sources named, with their SHA-256, in `prebuilt/versions/sources`, by the
"Prebuilt libraries" workflow. ICU is still the set OXT Lite 7 was built
with. The Haiku, FreeBSD and Linux RISC-V folders of the release also still
hold the OpenSSL 1.1.1 libraries OXT Lite 7 had: nothing builds those
platforms yet, and they need OpenSSL 3 built for them first.
