#!/usr/bin/env python3
"""Put XT7-A's name where the IDE's binary stacks show OXTB7's or OXT Lite 7's.

  python3 tools/branding/patch_stacks.py          change the stacks
  python3 tools/branding/patch_stacks.py --check  fail if one is not changed

Every change replaces bytes with the same number of bytes, inside a
script, a label or a field's text, so no length stored in the stack file
moves and nothing else in the file changes: the stacks open as before, in
every engine that opened them. (Saving them with the engine instead would
rewrite their font tables for the platform that saved them.) A change
that replaces a whole handler (REGIONS) is padded to the old length with
a comment line of spaces just above the handler's "end". Each text to
replace must be found exactly as often as the table says, or be replaced
already, so a stack that has changed in another way stops the script
instead of being changed blindly.

Each table entry's "old" may be a tuple of earlier forms of the same
bytes: the OXT Lite 7 original and the OXTB7 intermediate (was OXTB7, now
XT7-A). Whichever is found is replaced, so a stack at either earlier
stage is brought to XT7-A's.

What changes for users (all in the IDE; nothing a user's stack reads or
sets):
  - the menu bar window is titled "XT7-A <version>"; Preferences, the file
    associations dialog and the About box's stored text say XT7A/XT7-A;
  - the IDE's preferences file is xt7a.rev (it was oxtb7.rev, and
    oxtl7.rev before that): when there is none yet, OXT Lite 7's
    oxtl7.rev is copied to it on the first start, so settings carry over
    and OXT Lite 7 keeps its own file;
  - on Windows, .oxtstack and .oxtscript are associated with XT7-A through
    classes of its own (XT7AStack, XT7AScriptOnlyStack);
  - the logs and crash reports are named XT7A... (kProductName);
  - the user folder (plugins, externals) is "My XT7A" (Linux ~/my_xt7a);
    while it does not exist and OXT Lite 7's "My OXTL" (~/my_oxtl) does,
    that one stays in use, so nothing a user put there is lost;
  - the menu bar window's _revSizeToolbarButtons hands the toolbar's
    pictures and spacing to libraries/xt7atoolbar.livecodescript;
  - the Tools palette's preOpenStack hands the tools' pictures to the same
    library (xt7aToolsSetup), in room made by dropping commented-out code;
  - Preferences > Appearance asks the same library for its "Toolbar look"
    menu (xt7aPrefsAppearance), in room made the same way;
  - the About box's words keep their grey in the IDE's dark look
    (lookAndFeel "Dark", macOS and Windows in dark mode), which takes no
    colour from a card and drew them white on the box's white picture:
    each field is given the grey it inherits. The room is the branch for
    engines before 7, which never runs.
"""

import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, '..', '..'))
TOOLSET = os.path.join(REPO, 'ide', 'Tools', 'Toolset')

# stack file (relative to Toolset) -> [(old-or-(old, old, ...), new, count)]
PATCHES = {
    'palettes/revmenubar.rev': [
        ((b'put "OXTL7" into tTitle', b'put "OXTB7" into tTitle'),
         b'put "XT7-A" into tTitle', 1),
    ],
    'palettes/revpreferencesgui.rev': [
        ((b"OXTL's own windows", b"OXTB's own windows"), b"XT7A's own windows", 3),
        ((b'Contextual menus work in oxtl7 windows', b'Contextual menus work in OXTB7 windows'),
         b'Contextual menus work in XT7-A windows', 1),
        ((b'OXTL UI ', b'OXTB UI '), b'XT7A UI ', 2),
        ((b'Name of OXTL property', b'Name of OXTB property'), b'Name of XT7A property', 1),
        ((b'"OXTL must be restarted', b'"OXTB must be restarted'), b'"XT7A must be restarted', 1),
        ((b'"Restart OXTL ', b'"Restart OXTB '), b'"Restart XT7A ', 1),
        ((b', OXTL needs to know', b', OXTB needs to know'), b', XT7A needs to know', 4),
    ],
    'palettes/revabout.rev': [
        # the credits field's saved text (loadText replaces it from about.txt
        # when the box opens); the image's saved file path is left alone
        ((b'<p>oxtl7</p>', b'<p>OXTB7</p>'), b'<p>XT7-A</p>', 1),
        ((b'<p>oxtl7 is the open', b'<p>OXTB7 is the open'), b'<p>XT7-A is the open', 1),
        ((b'\x05oxtl7\r', b'\x05OXTB7\r'), b'\x05XT7-A\r', 1),
        ((b'Uoxtl7 is the open', b'UOXTB7 is the open'), b'UXT7-A is the open', 1),
        ((b'professionals, oxtl7 is', b'professionals, OXTB7 is'), b'professionals, XT7-A is', 2),
        ((b'<p>oxtl7 lets you', b'<p>OXTB7 lets you'), b'<p>XT7-A lets you', 1),
        ((b'\x0foxtl7 lets you', b'\x0fOXTB7 lets you'), b'\x0fXT7-A lets you', 1),
        ((b'on which oxtl7 is based', b'on which OXTB7 is based'), b'on which XT7-A is based', 2),
    ],
    'home.rev': [
        # the preferences file, logs and crash reports
        ((b'constant kProductName = "OXTL"', b'constant kProductName = "OXTB"'),
         b'constant kProductName = "XT7A"', 1),
        # the older preferences file copied when there is none: OXT Lite 7's
        # oxtl7.rev in place of LiveCode 5's reventerprise.rev
        (b'put sPreferencesPath & "/reventerprise.rev" into tOldNewPreferencesStackFile',
         b'put sPreferencesPath & "/oxtl7.rev" into tOldNewPreferencesStackFile -- OXTL', 1),
        # the file associations dialog
        ((b'OXTL File Associations', b'OXTB File Associations'), b'XT7A File Associations', 1),
        ((b'OXTL files (those with', b'OXTB files (those with'), b'XT7A files (those with', 2),
        # Windows file associations: XT7-A's own classes, so associating
        # .oxtstack and .oxtscript with XT7-A leaves OXT Lite 7's alone
        ((b'OXTLStack', b'OXTBStack'), b'XT7AStack', 5),
        ((b'OXTLScriptOnlyStack', b'OXTBScriptOnlyStack'), b'XT7AScriptOnlyStack', 5),
    ],
}

# stack file -> [(files with earlier forms of the handler, file with the
# new one)], in scripts/. The first old file is the text as LiveCode/OXT
# Lite 7 shipped it; each later one is a form this script itself wrote
# (the OXTB7 stage), which sits in the stack padded to the first's length.
REGIONS = {
    'home.rev': [(['home-customization-path.old.txt',
                   'home-customization-path.oxtb.txt'],
                  'home-customization-path.new.txt')],
    'palettes/revmenubar.rev': [(['menubar-size-toolbar.old.txt',
                                  'menubar-size-toolbar.oxtb.txt'],
                                 'menubar-size-toolbar.new.txt')],
    'palettes/revtools.rev': [(['tools-preopen.old.txt',
                                'tools-preopen.oxtb.txt'],
                               'tools-preopen.new.txt')],
    'palettes/revpreferencesgui.rev': [(['prefs-appearance.old.txt',
                                        'prefs-appearance.oxtb.txt'],
                                       'prefs-appearance.new.txt')],
    'palettes/revabout.rev': [(['about-preopen.old.txt',
                                'about-preopen.oxtb.txt'],
                               'about-preopen.new.txt')],
}


def read(path):
    with open(path, 'rb') as f:
        # the handler texts are kept with LF; a Windows checkout may give CRLF
        return f.read().replace(b'\r\n', b'\n')


def padded(old, new):
    """new, made as long as old with a comment line of spaces above its
    last line (the handler's "end")."""
    if len(new) + 5 > len(old):
        raise SystemExit('the new handler is %d bytes; the old one only %d' % (len(new), len(old)))
    head, last = new.rsplit(b'\n', 1)
    out = head + b'\n  --' + b' ' * (len(old) - len(new) - 5) + b'\n' + last
    assert len(out) == len(old)
    return out


def changes_for(name):
    changes = list(PATCHES.get(name, []))
    for old_files, new_file in REGIONS.get(name, []):
        olds = [read(os.path.join(HERE, 'scripts', old_files[0]))]
        for mid in old_files[1:]:
            olds.append(padded(olds[0], read(os.path.join(HERE, 'scripts', mid))))
        new = read(os.path.join(HERE, 'scripts', new_file))
        changes.append((tuple(olds), padded(olds[0], new), 1))
    return changes


def patch(data, changes, name):
    for old, new, count in changes:
        olds = list(old) if isinstance(old, (tuple, list)) else [old]
        for o in olds + [new]:
            if len(o) != len(new):
                raise SystemExit('%s: %r and %r differ in length' % (name, o[:40], new[:40]))
        done = data.count(new)
        if done == count and all(data.count(o) == 0 for o in olds):
            continue
        present = [o for o in olds if data.count(o) == count]
        absent_or_full = all(data.count(o) in (0, count) for o in olds)
        if len(present) == 1 and done == 0 and absent_or_full:
            data = data.replace(present[0], new)
        else:
            raise SystemExit('%s: expected %d of %r (or of the new text), found %d and %d'
                             % (name, count, olds[0][:60], sum(data.count(o) for o in olds), done))
    return data


def main(argv):
    check = '--check' in argv
    stale = []
    for name in sorted(set(PATCHES) | set(REGIONS)):
        path = os.path.join(TOOLSET, name)
        with open(path, 'rb') as f:
            data = f.read()
        new = patch(data, changes_for(name), name)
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
        print('not rebranded: %s (run tools/branding/patch_stacks.py)' % ', '.join(stale))
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
