# Intel x32 (i386) macOS Prebuilt Libraries

This folder contains build scripts for the three prebuilt libraries that
cannot be built directly from the LiveCode Xcode projects:

- **OpenSSL** 1.0.1s — libssl.a, libcrypto.a, libcustomssl.a, libcustomcrypto.a
- **ICU** 55.1 — libicudata.a, libicui18n.a, libicuio.a, libicutu.a, libicuuc.a
- **curl** 7.47.1 — libcurl.a

These scripts download the source tarballs from the internet and build them
for i386 with `MACOSX_DEPLOYMENT_TARGET=10.6`.

## Requirements

- macOS 10.13 (High Sierra) with Xcode 9.4
- Internet connection (to download source tarballs)
- The scripts use `clang` from Xcode (not gcc-4.2 as the original scripts did)

## Usage

These scripts are called automatically by `build-mac32.sh` (in the project
root). You should not need to run them manually.

To run them manually:
```bash
cd <project-root>
bash thirdparty/intel-x32-mac/build-openssl.sh
bash thirdparty/intel-x32-mac/build-icu.sh
bash thirdparty/intel-x32-mac/build-curl.sh
```

The resulting .a files are placed in `prebuilt/lib/mac/`.

## Notes

- ICU requires a "host" build (native arch) first, to produce the `icupkg`
  and `pkgdata` tools. These tools are then used to build the i386 target.
  On a 64-bit Mac, the host build is x86_64 and runs natively.
- The ICU minimal data file is downloaded from `downloads.livecode.com`.
  If that server is unavailable, the full ICU data is used instead.
- OpenSSL is built with `no-shared` (static only) and `no-hw` (no hardware
  acceleration) for maximum compatibility.
- curl is built with `--with-ssl` pointing to the OpenSSL install, so
  OpenSSL must be built first.
