#!/usr/bin/env python3
"""
publish_update.py — build a Toolset update package for the OpenXTalk 7.4.1
in-engine updater.

    python3 publish_update.py --toolset /path/to/Toolset \
        --version 10059 --out /path/to/upload-dir

Produces exactly two files in the output directory:

    buildversion   plain text containing the build number
    Toolset.zip    the full Toolset payload (paths relative to Toolset/)

Upload BOTH files to the directory that updateURL.txt points at:

    <updatePackages>/buildversion
    <updatePackages>/Toolset.zip
    <updatePackages>/_index.oxtdir

_index.oxtdir is the engine's webDownload folder manifest
(relpath<TAB>size<TAB>sha256). With it present, "webDownload <dir>/, ..."
fetches every listed file with per-file SHA-256 verification.

How clients see it: Help > Check for Updates fetches <base>/buildversion;
if it's higher than the local buildversion file (next to the engine
binary), it downloads Toolset.zip, unpacks, shows the user what changed,
installs over the Toolset (backing up replaced files to
updates/backup/<version>/), writes the new buildversion, and resprings.

Packaging notes:
- updates/baseline.txt is generated automatically and embedded inside the
  zip (it lets clients flag locally-modified files, and it self-updates on
  install). It is also written next to the zip as baseline-for-installer.txt
  so it can be shipped inside a manual installer's Toolset/updates/.
- Updater housekeeping is never packaged: updates/incoming/, updates/backup/,
  updates/tmp/.
- The updater stack itself (updates/oxtUpdater.livecodescript), the dialog
  stack and updateURL.txt ARE included so they can be updated too.
"""

import argparse
import hashlib
import os
import sys
import zipfile

EXCLUDE_DIRS = {"updates/incoming", "updates/backup", "updates/tmp"}
# generated inside the zip, never taken from the source tree
EXCLUDE_FILES = {"updates/baseline.txt", "manifest.txt"}


def iter_files(root):
    """Yield (relpath, abspath) for every file under root, sorted."""
    root = os.path.abspath(root)
    for dirpath, dirnames, filenames in os.walk(root):
        rel_dir = os.path.relpath(dirpath, root).replace(os.sep, "/")
        if rel_dir == ".":
            rel_dir = ""
        dirnames[:] = sorted(
            d for d in dirnames
            if (rel_dir + "/" + d).lstrip("/") not in EXCLUDE_DIRS)
        for name in sorted(filenames):
            rel = (rel_dir + "/" + name).lstrip("/")
            if rel in EXCLUDE_FILES:
                continue
            yield rel, os.path.join(dirpath, name)


def sha1_file(path, chunk_size=1 << 20):
    h = hashlib.sha1()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(chunk_size), b""):
            h.update(chunk)
    return h.hexdigest()


def sha256_file(path, chunk_size=1 << 20):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(chunk_size), b""):
            h.update(chunk)
    return h.hexdigest()


def write_index_oxtdir(out_dir, names):
    """Write _index.oxtdir — the webDownload folder manifest.

    One line per published file: relpath<TAB>size<TAB>sha256.
    """
    lines = []
    for name in names:
        p = os.path.join(out_dir, name)
        lines.append("%s\t%d\t%s" % (name, os.path.getsize(p),
                                     sha256_file(p)))
    index_path = os.path.join(out_dir, "_index.oxtdir")
    with open(index_path, "w", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    return index_path


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--toolset", required=True,
                    help="path to the Toolset directory to publish")
    ap.add_argument("--version", required=True, type=int,
                    help="build version number (must be higher than the "
                         "version clients currently have)")
    ap.add_argument("--out", required=True,
                    help="output directory for buildversion + Toolset.zip")
    args = ap.parse_args()

    root = os.path.abspath(args.toolset)
    if not os.path.isdir(root):
        sys.exit("error: %s is not a directory" % root)
    os.makedirs(args.out, exist_ok=True)

    files = list(iter_files(root))

    # baseline of the package contents -> embedded in the zip AND emitted
    # separately for inclusion in manually-built installers
    baseline = "".join("%s\t%s\n" % (rel, sha1_file(abspath))
                       for rel, abspath in files)
    baseline_path = os.path.join(args.out, "baseline-for-installer.txt")
    with open(baseline_path, "w", newline="\n") as f:
        f.write(baseline)

    zip_path = os.path.join(args.out, "Toolset.zip")
    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("updates/baseline.txt", baseline)
        for rel, abspath in files:
            z.write(abspath, rel)

    with open(os.path.join(args.out, "buildversion"), "w") as f:
        f.write("%d\n" % args.version)

    index_path = write_index_oxtdir(args.out, ["buildversion",
                                             "Toolset.zip"])

    size = os.path.getsize(zip_path)
    print("wrote %s (%d files, %.1f MB)" % (zip_path, len(files) + 1,
                                            size / 1048576.0))
    print("wrote %s" % os.path.join(args.out, "buildversion"))
    print("wrote %s" % baseline_path)
    print("wrote %s" % index_path)
    print()
    print("Upload buildversion, Toolset.zip and _index.oxtdir to your "
          "update directory.")


if __name__ == "__main__":
    main()
