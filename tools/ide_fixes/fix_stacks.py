#!/usr/bin/env python3
"""Fix bugs in the IDE's binary stacks that came with OXT Lite 7.

  python3 tools/ide_fixes/fix_stacks.py          change the stacks
  python3 tools/ide_fixes/fix_stacks.py --check  fail if one is not changed

Each fix replaces a whole handler, the way tools/branding/patch_stacks.py
does (its patch() and padded() are used here): the new handler is padded
to the old one's length with a comment line of spaces just above its
"end", so no length stored in the stack file moves and nothing else in the
file changes. A stack that has changed in another way stops the script
instead of being changed blindly. The old and the new handler are in
scripts/, so a review reads the change as text.

The bugs, all from OXT Lite 7 (7.4.1) by Tom Perry, imported in 3464cd7:

  - Application Overview, Cards and Controls: the right-click menu of the
    controls list did nothing at all. Lite 7 added "Export to file..." to
    it with an "if" that has no "end if", so the button's script does not
    compile and none of its items (Property Inspector, Edit Script, Cut,
    Copy, Paste, Clear, Refresh) ran. The missing "end if" is added.
  - Application Overview, the controls, audio clips and video clips menus:
    every choice was written to /tmp/mex-trace.log, and "Export to file..."
    wrote the export's result there before checking it, so the check read
    the result of that write instead: on Windows, where there is usually
    no \\tmp folder, a good export showed an error, and on macOS and Linux
    a failed export showed none. The lines that write the trace are taken
    out; nothing else in the three handlers changes.
  - Home, on Linux: the IDE's windows, and stacks that set no font of
    their own while the IDE is open, take their font from the Home stack.
    LiveCode 7.1.4 set it to Helvetica 12 on Linux; Lite 7 set DejaVu Sans
    10, which its engine drew as points at 96 dpi (13 pixels). Drawn at the
    size asked for, as LiveCode draws it again, that is 10 pixel text, so
    Home is Helvetica 12 again, as in LiveCode. Two spaces after the font's
    name keep the script's length. Windows and macOS are unchanged.
"""

import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, '..', '..'))
TOOLSET = os.path.join(REPO, 'ide', 'Tools', 'Toolset')

sys.path.insert(0, os.path.join(REPO, 'tools', 'branding'))
import patch_stacks  # noqa: E402  (patch, padded, read)

# stack file (relative to Toolset) -> [(file with the old handler, file with the new one)], in scripts/
REGIONS = {
    'palettes/revapplicationoverview.rev': [
        ('overview-controls-menu.old.txt', 'overview-controls-menu.new.txt'),
        ('overview-audio-menu.old.txt', 'overview-audio-menu.new.txt'),
        ('overview-video-menu.old.txt', 'overview-video-menu.new.txt'),
    ],
}


# stack file (relative to Toolset) -> [(old, new, count)]: same-length text
EDITS = {
    'home.rev': [
        (b'set the textFont of stack "Home" to "DejaVu Sans"\n'
         b'         set the textSize of stack "Home" to 10\n',
         b'set the textFont of stack "Home" to "Helvetica"  \n'
         b'         set the textSize of stack "Home" to 12\n', 1),
    ],
}


def changes_for(name):
    changes = list(EDITS.get(name, []))
    for old_file, new_file in REGIONS.get(name, []):
        old = patch_stacks.read(os.path.join(HERE, 'scripts', old_file))
        new = patch_stacks.read(os.path.join(HERE, 'scripts', new_file))
        changes.append((old, patch_stacks.padded(old, new), 1))
    return changes


def main(argv):
    check = '--check' in argv
    stale = []
    for name in sorted(set(REGIONS) | set(EDITS)):
        path = os.path.join(TOOLSET, name)
        with open(path, 'rb') as f:
            data = f.read()
        new = patch_stacks.patch(data, changes_for(name), name)
        if len(new) != len(data):
            raise SystemExit('%s: the size changed' % name)
        if new != data:
            if check:
                stale.append(name)
            else:
                with open(path, 'wb') as f:
                    f.write(new)
                print('changed %s' % name)
    if stale:
        print('not fixed: %s (run tools/ide_fixes/fix_stacks.py)' % ', '.join(stale))
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
