#!/usr/bin/env python3
"""Write the updater's record of the Toolset as shipped.

  python3 tools/update_baseline.py          rewrite ide/Tools/Toolset/updates/baseline.txt
  python3 tools/update_baseline.py --check  fail if it does not match the files

The IDE's updater (updates/oxtUpdater.livecodescript) reads baseline.txt,
one "<path in Toolset><tab><SHA-1>" line a file, to tell a file the user
changed from one the release shipped: a shipped file that does not match
its line is reported as "locally modified" and backed up before an update.
So the record must match the Toolset the release ships. Run this after
changing any file under ide/Tools/Toolset.
"""
import hashlib
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOOLSET = os.path.join(ROOT, 'ide', 'Tools', 'Toolset')
BASELINE = os.path.join(TOOLSET, 'updates', 'baseline.txt')
SKIP = {'updates/baseline.txt'}
SKIP_DIRS = ('updates/tmp/',)


def record():
    lines = []
    for dirpath, dirnames, filenames in os.walk(TOOLSET):
        dirnames.sort()
        for name in sorted(filenames):
            path = os.path.join(dirpath, name)
            rel = os.path.relpath(path, TOOLSET).replace(os.sep, '/')
            if rel in SKIP or rel.startswith(SKIP_DIRS):
                continue
            with open(path, 'rb') as f:
                lines.append('%s\t%s' % (rel, hashlib.sha1(f.read()).hexdigest()))
    return ''.join(line + '\n' for line in sorted(lines))


def main(argv):
    text = record()
    with open(BASELINE, 'rb') as f:
        current = f.read().decode('utf-8')
    if '--check' in argv:
        if current != text:
            print('ide/Tools/Toolset/updates/baseline.txt is out of date: run tools/update_baseline.py')
            return 1
        return 0
    if current != text:
        with open(BASELINE, 'w', encoding='utf-8', newline='\n') as f:
            f.write(text)
        print('wrote ide/Tools/Toolset/updates/baseline.txt')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
