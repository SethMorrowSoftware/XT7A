thirdparty/legacy
=================

This folder is for external dependencies needed when building LiveCode 7.1.4
on macOS 10.15 with Xcode 11.3.1, that cannot be sourced from the project itself.

Subdirectories:
  bin/       - Standalone binaries to add to PATH (e.g. perl, python2)
  lib/       - Libraries to add to LIBRARY_PATH
  include/   - Headers to add to C_INCLUDE_PATH / CPLUS_INCLUDE_PATH

The build-old-xcode.sh script automatically picks up anything placed in these
directories and adds them to the appropriate PATH variables.

On a typical macOS 10.15 + Xcode 11.3.1 setup, this folder should be empty —
perl and python2 ship with macOS 10.15, and the prebuilt libraries are already
in the prebuilt/ folder within the project.

Only use this folder if the build reports missing tools or libraries that are
not available on the target machine and cannot be installed via
`xcode-select --install`.
