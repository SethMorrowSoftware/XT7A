#!/usr/bin/env python3
"""Start the IDE from a package made by tools/package.py and check it works.

    python3 tools/ci/ide_smoke.py XT7-A-linux-x86_64 linux-x86_64-bin
    python3 tools/ci/ide_smoke.py XT7-A-mac mac-bin

On Linux it needs a display (CI runs it under xvfb-run).

The server engine from the build folder makes a small stack; the IDE engine
of the package opens it as a document, the way a user double-clicks one.
Once the IDE has started, the stack writes the engine version and the
externals the IDE loaded to a file, reports the toolbar and draws a word
twice, then quits. The check passes when the IDE started at all (an engine
that cannot find its Toolset stops with "Startup error"), loaded every
external the package lists in Externals.txt, the toolbar shows XT7-A's
pictures with no button or menu cut or overlapping (check_toolbar), the
About box's words have a colour in the IDE's dark look (check_about), and the
last glyph of a word is drawn whole (check_text).

On Linux the IDE then starts again in a dark GTK theme, the way a dark
desktop starts it, and the check passes when it chose its dark look and the
light pictures drawn for it (check_dark). On macOS and Windows it does the
same with --dark-desktop, which turns the user's own setting to dark mode
for that run and back after (CI passes it).

    --shots DIR   pictures of the toolbar, the Tools palette and the About
                  box, light-*.png and dark-*.png, to look at
"""

import contextlib
import os
import subprocess
import sys
import tempfile

# The platforms whose engine draws with X11, GDK and lnxtext.cpp: Linux,
# FreeBSD and Haiku (through Xlibe)
X11_PLATFORMS = ('linux', 'freebsd', 'haiku')

# The smoke stack's script. Once the IDE has started it writes:
#   XT7A_SMOKE_OUT      the engine version, then the externals the IDE loaded
#   XT7A_SMOKE_TOOLBAR  the platform, then for each toolbar button and menu
#                        the name of the picture it shows, its rect, its
#                        formatted width and whether it is visible, then the
#                        picture of a few of the Tools palette's buttons,
#                        then the systemAppearance and the text colour,
#                        then the About box's fields in the dark look
#                        (smokeAbout); with XT7A_SMOKE_DARK 1, only the
#                        look, the toolbar library's picture folders and
#                        the About box (smokeDark)
#   XT7A_SMOKE_SHOTS    with --shots: the folder and start of the name of
#                        the pictures of the windows (smokeShot)
#   XT7A_SMOKE_TEXT     <size>-a.png and <size>-b.png, words on the screen
#                        at each size, alone and with more text after them
#                        in the same run: their glyphs must be the same
SMOKE_SCRIPT = '''
on openStack
  send "smokeReport" to me in 3 seconds
end openStack

on smokeReport
  local tOut
  put the version & cr & the externals of stack "home" into tOut
  put tOut into URL ("binfile:" & $XT7A_SMOKE_OUT)
  if $XT7A_SMOKE_DARK is "1" then
    try
      smokeDark
    catch tError
      put "error" && line 1 of tError into URL ("binfile:" & $XT7A_SMOKE_TOOLBAR)
    end try
    smokeWindows
    quit 0
  end if
  try
    smokeToolbar
  catch tError
    put "error" && line 1 of tError into URL ("binfile:" & $XT7A_SMOKE_TOOLBAR)
  end try
  try
    smokeText
  end try
  smokeWindows
  quit 0
end smokeReport

-- the IDE started in a dark desktop: the look it chose, the folders the
-- toolbar library takes its pictures from and the picture Message Box
-- shows, then the About box
on smokeDark
  local tOut
  put "look" & tab & the systemAppearance & cr into tOut
  put "folders" & tab & value("xt7aLookFolder(" & quote & "toolbar" & quote & ")", stack "xt7aToolbar") & tab & \
        value("xt7aLookFolder(" & quote & "tools" & quote & ")", stack "xt7aToolbar") & cr after tOut
  put "picture" & tab & the filename of image id (the icon of button "Message Box" of card 1 of stack "revMenubar") of stack "revIcons" & cr after tOut
  smokeShot "revMenubar", "toolbar"
  smokeShot "revTools", "tools"
  put smokeAbout() after tOut
  put tOut into URL ("binfile:" & $XT7A_SMOKE_TOOLBAR)
end smokeDark

-- The About box opened in the IDE's dark look (lookAndFeel "Dark", which
-- macOS and Windows take in dark mode): each field, the colour of its
-- words, whether it shows, and whether it has any
function smokeAbout
  local tOut, tLook, tField
  put the lookAndFeel into tLook
  put "about" into tOut
  try
    set the lookAndFeel to "Dark"
    modeless stack "revAbout"
    smokeShot "revAbout", "about"
    repeat with i = 1 to the number of fields of card 1 of stack "revAbout"
      put the long id of field i of card 1 of stack "revAbout" into tField
      put tab & the short name of tField & "=" & the foregroundColor of tField & "=" & \
            the visible of tField & "=" & (the number of chars of the text of tField > 0) after tOut
    end repeat
    close stack "revAbout"
  catch tError
    put tab & "error" && item 1 to 3 of line 1 of tError after tOut
  end try
  set the lookAndFeel to tLook
  return tOut & cr
end smokeAbout

-- With XT7A_SMOKE_SHOTS, pictures of more of the IDE's windows, each
-- opened, drawn and closed in turn (after the reports, which they cannot
-- change)
on smokeWindows
  if $XT7A_SMOKE_SHOTS is empty then exit smokeWindows
  local tStack, tName
  repeat for each item tStack in "Message Box,revPreferencesGUI,revStandaloneSettings,revDictionary,revStartCenter"
    put tStack into tName
    replace space with "-" in tName
    try
      if tStack is "Message Box" then
        palette stack tStack
      else
        modeless stack tStack
      end if
      wait 1 second with messages
      smokeShot tStack, tName
      close stack tStack
    end try
  end repeat
end smokeWindows

-- With XT7A_SMOKE_SHOTS (a folder and the start of a name), a picture of
-- a window's card as the engine draws it, to look at: drawn offscreen, so
-- it needs no right to read the screen
on smokeShot pStack, pName
  if $XT7A_SMOKE_SHOTS is empty then exit smokeShot
  try
    export snapshot from this card of stack pStack to file ($XT7A_SMOKE_SHOTS & pName & ".png") as PNG
  end try
end smokeShot

on smokeToolbar
  local tOut, tButton, tIcon, tPicture
  put the platform & cr into tOut
  repeat for each item tButton in "Object Properties,Edit Script,Message Box,Group Controls,Edit Group,Select Grouped Controls,Suppress Messages,Suppress Errors,help1,Deploy"
    put the icon of button tButton of card 1 of stack "revMenubar" into tIcon
    put empty into tPicture
    if there is an image id tIcon of stack "revIcons" then put the short name of image id tIcon of stack "revIcons" into tPicture
    put "button" & tab & tButton & tab & tPicture & tab & the rect of button tButton of card 1 of stack "revMenubar" & tab & \
          the formattedWidth of button tButton of card 1 of stack "revMenubar" & tab & the visible of button tButton of card 1 of stack "revMenubar" & cr after tOut
  end repeat
  repeat with tN = 1 to the number of buttons of group "revMenubar" of card 1 of stack "revMenubar"
    put "menu" & tab & the short name of button tN of group "revMenubar" of card 1 of stack "revMenubar" & tab & tab & \
          the rect of button tN of group "revMenubar" of card 1 of stack "revMenubar" & tab & \
          the formattedWidth of button tN of group "revMenubar" of card 1 of stack "revMenubar" & tab & \
          the visible of button tN of group "revMenubar" of card 1 of stack "revMenubar" & cr after tOut
  end repeat
  put "window" & tab & tab & tab & the rect of stack "revMenubar" & cr after tOut
  -- the look the IDE chose (home.rev's setIDETheme) and its text colour
  put "look" & tab & the systemAppearance & tab & the effective foregroundColor of stack "revMenubar" & cr after tOut
  -- a few of the Tools palette's buttons: the picture each shows
  if there is a stack "revTools" then
    repeat for each item tButton in "1692,1695,1725,1835,1839,1840,1593,1587"
      put the icon of button id tButton of card 1 of stack "revTools" into tIcon
      put empty into tPicture
      if there is an image id tIcon of stack "revIcons" then put the short name of image id tIcon of stack "revIcons" into tPicture
      put "tool" & tab & tButton & tab & tPicture & cr after tOut
    end repeat
    put "toolswidth" & tab & the width of stack "revTools" & cr after tOut
  else
    put "tool" & tab & "none" & cr after tOut
  end if
  smokeShot "revMenubar", "toolbar"
  smokeShot "revTools", "tools"
  -- the default look, OXT-Beyond's: its toolbar pictures and its Tools palette
  put "lookdefault" & tab & the filename of image id (the icon of button "Message Box" of card 1 of stack "revMenubar") of stack "revIcons" & cr after tOut
  if there is a group "xt7aModern" of card 1 of stack "revTools" then
    put "modern" & tab & the cXt7aRows of group "xt7aModern" of card 1 of stack "revTools" & tab & the width of stack "revTools" & cr after tOut
  else
    put "modern" & tab & "none" & cr after tOut
  end if
  -- the palette's three dots: each layout, the text sizes, and a section
  -- folded away (the settings put back after)
  local tModes, tLayoutBefore, tTextBefore, tFoldBefore, tVisible
  put the cXt7aToolsLayout of stack "revPreferences" into tLayoutBefore
  put the cXt7aToolsText of stack "revPreferences" into tTextBefore
  put the cXt7aToolsFold of stack "revPreferences" into tFoldBefore
  -- and in each, the line under the list ("Drag onto a card, or
  -- double-click") shows whole: it wraps where the palette is narrow and
  -- its field grows to fit it, within the window
  local tFooter, tCut
  put 0 into tCut
  repeat for each item tMode in "List,Two columns,Icons only,List,Large text,Small text"
    dispatch "xt7aTmMenuPicked" to stack "xt7aToolbar" with tMode
    put tab & the width of stack "revTools" after tModes
    if there is a field "xt7aTmFooter" of card 1 of stack "revTools" then
      put the long id of field "xt7aTmFooter" of card 1 of stack "revTools" into tFooter
      if the formattedHeight of tFooter - the topMargin of tFooter - the bottomMargin of tFooter > the height of tFooter then
        add 1 to tCut
      else if the bottom of tFooter > the height of stack "revTools" then
        add 1 to tCut
      end if
    else
      add 1 to tCut
    end if
  end repeat
  dispatch "xt7aTmMenuPicked" to stack "xt7aToolbar" with "Show the controls"
  put 0 into tVisible
  if there is a group "xt7aTmList" of card 1 of stack "revTools" then
    repeat with i = 1 to the number of buttons of group "xt7aTmList" of card 1 of stack "revTools"
      if the visible of button i of group "xt7aTmList" of card 1 of stack "revTools" then add 1 to tVisible
    end repeat
  end if
  put tab & tVisible after tModes
  set the cXt7aToolsLayout of stack "revPreferences" to tLayoutBefore
  set the cXt7aToolsText of stack "revPreferences" to tTextBefore
  set the cXt7aToolsFold of stack "revPreferences" to tFoldBefore
  dispatch "xt7aToolsModern" to stack "xt7aToolbar"
  put "tmmodes" & tModes & cr after tOut
  put "tmfooter" & tab & tCut & cr after tOut
  -- Preferences' Toolbar look: leaving Beyond for hunter green waits for a
  -- restart; from orange, green shows at once
  local tLookBefore
  put the cXt7aToolbarLook of stack "revPreferences" into tLookBefore
  dispatch "xt7aSetToolbarLook" to stack "xt7aToolbar" with "green"
  put "lookrestart" & tab & the result & cr after tOut
  -- within Beyond's look, a colour shows at once: hunter green's pictures
  -- and Run/Edit switch, with no restart
  set the cXt7aToolbarLook of stack "revPreferences" to "beyond"
  dispatch "xt7aSetToolbarLook" to stack "xt7aToolbar" with "beyond-green"
  put "lookmodern" & tab & the result & tab & the filename of image id (the icon of button "Message Box" of card 1 of stack "revMenubar") of stack "revIcons" & tab & value("xt7aTmAccent()", stack "xt7aToolbar") & tab & the accentColor & cr after tOut
  set the cXt7aToolbarLook of stack "revPreferences" to "orange"
  dispatch "xt7aSetToolbarLook" to stack "xt7aToolbar" with "green"
  put "lookswitch" & tab & the filename of image id (the icon of button "Message Box" of card 1 of stack "revMenubar") of stack "revIcons" & cr after tOut
  set the cXt7aToolbarLook of stack "revPreferences" to tLookBefore
  put smokeAbout() after tOut
  put tOut into URL ("binfile:" & $XT7A_SMOKE_TOOLBAR)
end smokeToolbar

on smokeText
  local tOut, tText
  set the defaultStack to the short name of me
  -- clear of the Tools palette, which floats above every window and is
  -- wider in the OXT-Beyond look: the text is read back from the screen
  local tLeft
  put 100 into tLeft
  if there is a stack "revTools" and "revTools" is among the lines of the openStacks and the left of stack "revTools" < 520 then
    put max(tLeft, the right of stack "revTools" + 20) into tLeft
  end if
  set the rect of me to tLeft, 100, tLeft + 400, 160
  create field "a"
  set the rect of field "a" to 10, 10, 390, 50
  set the textFont of field "a" to empty
  set the showBorder of field "a" to false
  set the opaque of field "a" to true
  set the backgroundColor of field "a" to "white"
  set the textColor of field "a" to "black"
  repeat for each item tSize in "9,10,11,12,13,14"
    set the textSize of field "a" to tSize
    -- the words alone (a), then with more after them in the same run (b):
    -- no-break spaces do not end a run, as spaces do. From the screen, as
    -- a snapshot of the field alone is drawn another way.
    repeat for each item tCase in "a,b"
      put "Message Box" into tText
      if tCase is "b" then put numToCodepoint(160) & numToCodepoint(160) & numToCodepoint(160) & numToCodepoint(160) & "W" after tText
      put tText into field "a"
      wait 200 milliseconds with messages
      import snapshot from rect (globalLoc(the topLeft of field "a") & comma & globalLoc(the bottomRight of field "a"))
      export last image to file ($XT7A_SMOKE_TEXT & tSize & "-" & tCase & ".png") as PNG
      delete last image
    end repeat
    put tSize & cr after tOut
  end repeat
  put tOut into URL ("binfile:" & $XT7A_SMOKE_TEXT & "sizes.txt")
end smokeText
'''

MAKE_STACK = '''<?lc
create stack "xt7aIdeSmoke"
set the script of stack "xt7aIdeSmoke" to URL ("file:" & $XT7A_SMOKE_SCRIPT)
save stack "xt7aIdeSmoke" as $XT7A_SMOKE_STACK
if there is a file $XT7A_SMOKE_STACK then
  put "made"
else
  put "not made: " & the result
end if
?>
'''


def engine_name(folder, stem):
    exe = os.path.join(folder, stem + '.exe')
    return exe if os.path.isfile(exe) else os.path.join(folder, stem)


def mac_app(package):
    app = os.path.join(package, 'xt7a.app')
    return app if os.path.isdir(app) else None


def ide_paths(package):
    """(IDE engine executable, folder holding Toolset and Externals)."""
    app = mac_app(package)
    if app:
        return os.path.join(app, 'Contents', 'MacOS', 'xt7a'), os.path.join(app, 'Contents', 'Tools')
    return engine_name(package, 'xt7a'), package


def declared_externals(package):
    path = os.path.join(ide_paths(package)[1], 'Externals', 'Externals.txt')
    with open(path, encoding='utf-8') as f:
        return [line.split(',', 1)[1].strip() for line in f if ',' in line]


def check_report(report, externals):
    """Return the list of problems with the report the smoke stack wrote."""
    lines = [l.strip() for l in report.replace('\r\n', '\n').replace('\r', '\n').split('\n') if l.strip()]
    if not lines:
        return ['the IDE wrote an empty report']
    problems = []
    loaded = {os.path.basename(l.replace('\\', '/')) for l in lines[1:]}
    for name in externals:
        if name not in loaded:
            problems.append('the IDE did not load the external %s' % name)
    return problems


TOOLBAR_BUTTONS = ['Object Properties', 'Edit Script', 'Message Box', 'Group Controls', 'Edit Group',
                   'Select Grouped Controls', 'Suppress Messages', 'Suppress Errors', 'help1', 'Deploy']


def parse_rect(text):
    return [int(float(v)) for v in text.split(',')]


def check_toolbar(report):
    """Problems with the toolbar report: every button shows its XT7-A
    picture (libraries/xt7atoolbar.livecodescript), is at least as wide as
    its picture or label, and no two buttons (or, on Windows and Linux,
    two menus) overlap; the window holds them all; the Tools palette is
    open and its buttons show XT7-A's pictures too."""
    lines = [l for l in report.replace('\r\n', '\n').replace('\r', '\n').split('\n') if l.strip()]
    if not lines or lines[0].startswith('error'):
        return ['the toolbar report failed: %s' % (lines[0] if lines else 'empty')]
    platform, problems = lines[0].strip(), []
    buttons, menus, window, tools, look, tools_width = [], [], None, [], None, None
    look_switch = look_default = look_restart = modern = look_modern = tm_modes = tm_footer = None
    about = None
    for line in lines[1:]:
        f = line.split('\t')
        if f[0] == 'about':
            about = f[1:]
            continue
        if f[0] == 'toolswidth':
            tools_width = int(float(f[1] or 0)) if len(f) > 1 else 0
            continue
        if f[0] == 'look':
            look = (f[1].strip() if len(f) > 1 else '', f[2].strip() if len(f) > 2 else '')
            continue
        if f[0] == 'window':
            window = parse_rect(f[3])
            continue
        if f[0] == 'lookswitch':
            look_switch = f[1].replace('\\', '/') if len(f) > 1 else ''
            continue
        if f[0] == 'lookdefault':
            look_default = f[1].replace('\\', '/') if len(f) > 1 else ''
            continue
        if f[0] == 'tmmodes':
            tm_modes = [int(float(x or 0)) for x in f[1:]]
            continue
        if f[0] == 'tmfooter':
            tm_footer = f[1].strip() if len(f) > 1 else ''
            continue
        if f[0] == 'lookmodern':
            look_modern = [x.replace('\\', '/') for x in f[1:]] + ['', '', '', '']
            continue
        if f[0] == 'lookrestart':
            look_restart = f[1].strip() if len(f) > 1 else ''
            continue
        if f[0] == 'modern':
            modern = f[1:]
            continue
        if f[0] == 'tool':
            tools.append((f[1], f[2] if len(f) > 2 else ''))
            continue
        if len(f) < 6 or f[5].strip() != 'true':
            continue
        entry = (f[1], f[2], parse_rect(f[3]), int(float(f[4] or 0)))
        (buttons if f[0] == 'button' else menus).append(entry)
    names = [b[0] for b in buttons]
    for name in TOOLBAR_BUTTONS:
        if name not in names:
            problems.append('the toolbar button %r is missing or hidden' % name)
    for name, picture, rect, width in buttons:
        if not picture.startswith('xt7aToolbar '):
            problems.append('the toolbar button %r shows %r, not its XT7-A picture' % (name, picture))
        if rect[2] - rect[0] < width:
            problems.append('the toolbar button %r is %d wide, its label or picture %d'
                            % (name, rect[2] - rect[0], width))
    groups = [('toolbar button', buttons)]
    if platform != 'MacOS':
        groups.append(('menu', menus))
        for name, picture, rect, width in menus:
            if rect[2] - rect[0] < width:
                problems.append('the menu %r is %d wide, its title %d' % (name, rect[2] - rect[0], width))
    for kind, items in groups:
        ordered = sorted(items, key=lambda b: b[2][0])
        for a, b in zip(ordered, ordered[1:]):
            if b[2][0] < a[2][2]:
                problems.append('the %ss %r and %r overlap' % (kind, a[0], b[0]))
    if not tools or tools[0][0] == 'none':
        problems.append('the Tools palette is not open')
    for button, picture in tools:
        if button != 'none' and not picture.startswith('xt7aTools '):
            problems.append('the Tools palette button %s shows %r, not its XT7-A picture' % (button, picture))
    if look is None:
        problems.append('the toolbar report has no look')
    else:
        appearance, colour = look
        white = colour.replace(' ', '').lower() in ('white', '255,255,255')
        if appearance == 'light' and white:
            problems.append('the IDE writes white text on its light windows')
        # On Linux the smoke test tells the IDE, as KDE's Breeze Dark does,
        # that the desktop is dark (a gsettings that says so, first on its
        # PATH), while the engine draws with the light GTK 2 theme of CI:
        # what the engine paints must win, or the text is white on light
        if platform == 'Linux' and appearance != 'light':
            problems.append('the systemAppearance is %r while the engine paints light windows' % appearance)
    # KDE Plasma's window manager will not drag a window much narrower
    # than this by its title bar (7.4.2's palette, 87 wide, did not move)
    if platform == 'Linux' and tools and tools[0][0] != 'none':
        if tools_width is None:
            problems.append('the toolbar report has no width of the Tools palette')
        elif tools_width < TOOLS_LINUX_MIN_WIDTH:
            problems.append('the Tools palette is %d wide, under the %d KDE needs to move it'
                            % (tools_width, TOOLS_LINUX_MIN_WIDTH))
    # Preferences > Appearance > Toolbar look (xt7aSetToolbarLook)
    if look_switch is None:
        problems.append('the toolbar report has no look switch')
    elif '/toolbar-green/' not in look_switch:
        problems.append('choosing the hunter green look left the toolbar on %r' % look_switch)
    # the default look is OXT-Beyond's, with its Tools palette, in the
    # pictures for the IDE's look (light lines while it is dark)
    green = '/toolbar-beyond-green-dark/' if look and look[0] == 'dark' else '/toolbar-beyond-green/'
    if look_default is None or green not in look_default:
        problems.append('the default look is not Beyond\'s (Message Box shows %r)' % look_default)
    if look_restart != 'restart':
        problems.append('leaving the Beyond look did not wait for a restart (%r)' % look_restart)
    if look_modern is None:
        problems.append("the toolbar report has no change of Beyond's colour")
    # the palette's accent: the system's accent colour where the engine
    # gives one (xt7aTmAccent asks it first), otherwise hunter green's own
    elif (look_modern[0].strip() or green not in look_modern[1]
          or look_modern[2].strip() != (look_modern[3].strip() or '53,138,81')):
        problems.append("Beyond's look in hunter green did not show at once (%r)" % '|'.join(look_modern[:3]))
    if not modern or modern[0] == 'none':
        problems.append('the Tools palette is not laid out as Beyond\'s')
    elif int(float(modern[0] or 0)) != MODERN_ROWS or int(float(modern[1] or 0)) < 200:
        problems.append('Beyond\'s Tools palette has %s rows and is %s wide' % tuple(modern[:2]))
    # the palette's settings: list, two columns (wider), icons only, large
    # text (wider than small), then the controls folded away
    if tm_modes is None or len(tm_modes) < 7:
        problems.append("the toolbar report has no Tools palette settings")
    else:
        lst, cols, icons, _, large, small, shown = tm_modes[:7]
        if not (cols > lst >= 200 and icons >= 200 and large > small >= 200) or shown != 0:
            problems.append("the Tools palette's settings did not lay it out (%s)" % ','.join(map(str, tm_modes)))
    # the line under the list shows whole in every layout (it was cut to
    # "Drag onto a card, or" in Icons only)
    if tm_footer is None:
        problems.append("the toolbar report has no check of the Tools palette's footer")
    elif tm_footer != '0':
        problems.append("the Tools palette's footer is cut off in %s of its layouts" % tm_footer)
    problems += check_about(about)
    if window and buttons:
        right = max(b[2][2] for b in buttons)
        if right > window[2] - window[0]:
            problems.append('the toolbar (to %d) is wider than its window (%d)' % (right, window[2] - window[0]))
    return problems


def is_white(colour):
    """whether a colour as the engine gives it is white, or near enough
    that it would not read on the About box's white picture"""
    colour = colour.replace(' ', '').lower()
    if colour in ('white', '#ffffff'):
        return True
    parts = colour.split(',')
    if len(parts) == 3 and all(p.isdigit() for p in parts):
        return min(int(p) for p in parts) >= 220
    return False


def check_about(about):
    """Problems with the About box's fields in the IDE's dark look
    (smokeAbout): the look takes no colour from a card or a stack, so a
    field of words with no colour of its own is drawn white, on the box's
    white picture (7.4.3's About box was blank on a Mac in dark mode)"""
    if about is None:
        return ['the toolbar report has no About box']
    if about and about[0].startswith('error'):
        return ['the About box did not open in the dark look: %s' % about[0]]
    problems, shown = [], 0
    for entry in about:
        name, colour, visible, has_text = (entry.split('=') + ['', '', ''])[:4]
        if visible.strip() != 'true' or has_text.strip() != 'true':
            continue
        shown += 1
        if not colour.strip() or is_white(colour):
            problems.append("the About box's field %r is drawn white in the dark look (%r)" % (name, colour))
    if shown < 3:
        problems.append('the About box showed %d fields of words in the dark look' % shown)
    return problems


def check_dark(report):
    """Problems with the IDE started in a dark desktop (smokeDark): it chose
    its dark look, and the toolbar and Tools palette take the pictures drawn
    in light lines for it (the Beyond looks' own are dark slate, which a
    dark bar hides)"""
    lines = [l for l in report.replace('\r\n', '\n').replace('\r', '\n').split('\n') if l.strip()]
    if not lines or lines[0].startswith('error'):
        return ['the dark report failed: %s' % (lines[0] if lines else 'empty')]
    fields = {}
    for line in lines:
        f = line.split('\t')
        fields[f[0]] = [x.replace('\\', '/').strip() for x in f[1:]]
    problems = []
    look = (fields.get('look') or [''])[0]
    if look != 'dark':
        problems.append('in a dark GTK theme the systemAppearance is %r' % look)
    folders = fields.get('folders') or []
    if folders != ['toolbar-beyond-green-dark', 'tools-beyond-green-dark']:
        problems.append('in the dark look the pictures come from %r' % folders)
    picture = (fields.get('picture') or [''])[0]
    if '/toolbar-beyond-green-dark/' not in picture:
        problems.append('in the dark look Message Box shows %r' % picture)
    problems += check_about(fields.get('about'))
    return problems


TEXT_SIZES = [9, 10, 11, 12, 13, 14]

# the controls Beyond's Tools palette lists (kTmControls in xt7atoolbar)
MODERN_ROWS = 22

# (xt7aToolsWiden in libraries/xt7atoolbar.livecodescript makes it 112)
TOOLS_LINUX_MIN_WIDTH = 102


def read_png(path):
    """(width, height, rows of grey values) of an 8-bit PNG, by the
    standard library alone."""
    import struct
    import zlib
    with open(path, 'rb') as f:
        data = f.read()
    if data[:8] != b'\x89PNG\r\n\x1a\n':
        raise ValueError('not a PNG')
    pos, idat, head, palette = 8, b'', None, None
    while pos < len(data):
        length, kind = struct.unpack('>I4s', data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + length]
        if kind == b'IHDR':
            head = struct.unpack('>IIBBBBB', body)
        elif kind == b'PLTE':
            palette = [sum(body[i:i + 3]) // 3 for i in range(0, len(body), 3)]
        elif kind == b'IDAT':
            idat += body
        pos += 12 + length
    width, height, depth, colour, _, _, interlace = head
    channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}.get(colour)
    if depth != 8 or channels is None or interlace:
        raise ValueError('unsupported PNG (depth %d, colour %d, interlace %d)' % (depth, colour, interlace))
    raw, stride, rows, prev = zlib.decompress(idat), width * channels, [], bytearray(width * channels)
    for y in range(height):
        kind = raw[y * (stride + 1)]
        line = bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        for i in range(stride):
            a = line[i - channels] if i >= channels else 0
            b, c = prev[i], prev[i - channels] if i >= channels else 0
            if kind == 1:
                line[i] = (line[i] + a) & 255
            elif kind == 2:
                line[i] = (line[i] + b) & 255
            elif kind == 3:
                line[i] = (line[i] + (a + b) // 2) & 255
            elif kind == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[i] = (line[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        prev = line
        if colour == 3:
            rows.append([palette[v] for v in line])
        else:
            rows.append([sum(line[x * channels:x * channels + min(channels, 3)]) // min(channels, 3)
                         for x in range(width)])
    return width, height, rows


def ink_columns(rows, dark=128):
    width = len(rows[0])
    return [any(r[x] < dark for r in rows) for x in range(width)]


def check_text(path_a, path_b):
    """Problems with two pictures, from the screen, of "Message Box" in
    the same field: alone (a), where its "x" ends a run of text, and with
    more after it in the same run (b). Its glyphs must be the same in
    both. On Linux the end of the last glyph of every run was cut off
    wherever the screen's pixel scale is not exactly 1 (OXT Lite 7 and
    XT7-A before 7.4.2; a default Xvfb screen's is 1.042)."""
    try:
        wa, ha, a = read_png(path_a)
        wb, hb, b = read_png(path_b)
    except (OSError, ValueError) as e:
        return ['the pictures of text could not be read: %s' % e]
    if (wa, ha) != (wb, hb):
        return ['the pictures of text differ in size']
    ink = ink_columns(b)
    if True not in ink:
        return ['the picture of text shows no text']
    # "Message Box" ends where b's widest run of empty columns (before W) begins
    start = ink.index(True)
    last = len(ink) - ink[::-1].index(True)
    best, gap_start, run = 0, None, 0
    for x in range(start, last):
        if ink[x]:
            run = 0
        else:
            run += 1
            if run > best:
                best, gap_start = run, x - run + 1
    if gap_start is None:
        return ['the picture of text has no gap before its W']
    differ = sum(1 for y in range(ha) for x in range(start, gap_start) if abs(a[y][x] - b[y][x]) > 64)
    if differ > 3:
        return ['%d pixels of "Message Box" differ when it ends a run: its last glyph is cut' % differ]
    return []


# A dark GTK 2 theme for every widget, as a dark desktop gives the engine
DARK_GTKRC = '''style "xt7adark" {
  bg[NORMAL] = "#2b2b2b"
  bg[PRELIGHT] = "#3a3a3a"
  bg[ACTIVE] = "#333333"
  bg[SELECTED] = "#355a8c"
  base[NORMAL] = "#1e1e1e"
  fg[NORMAL] = "#e6e6e6"
  text[NORMAL] = "#e6e6e6"
}
class "*" style "xt7adark"
widget_class "*" style "xt7adark"
'''


def run_ide(ide, package, env):
    """(log, exit code) of the IDE opening the smoke stack"""
    try:
        run = subprocess.run([ide, env['XT7A_SMOKE_STACK']], cwd=package, env=env,
                             capture_output=True, timeout=180)
        log = (run.stdout + run.stderr).decode('utf-8', 'replace')
        code = run.returncode
    except subprocess.TimeoutExpired as e:
        log = ((e.stdout or b'') + (e.stderr or b'')).decode('utf-8', 'replace')
        code = 'timeout'
    return '\n'.join(l for l in log.splitlines() if not l.startswith('[stub]')), code


PERSONALIZE = r'Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'


@contextlib.contextmanager
def dark_desktop():
    """The desktop asks for dark mode while the block runs, and is put back
    after: macOS's AppleInterfaceStyle, Windows' AppsUseLightTheme, which
    the engine's systemAppearance reads (sysspec.cpp)"""
    if sys.platform == 'darwin':
        before = subprocess.run(['defaults', 'read', '-g', 'AppleInterfaceStyle'],
                                capture_output=True, text=True)
        subprocess.run(['defaults', 'write', '-g', 'AppleInterfaceStyle', 'Dark'], check=True)
        try:
            yield
        finally:
            if before.returncode == 0 and before.stdout.strip():
                subprocess.run(['defaults', 'write', '-g', 'AppleInterfaceStyle', before.stdout.strip()])
            else:
                subprocess.run(['defaults', 'delete', '-g', 'AppleInterfaceStyle'])
    elif sys.platform == 'win32':
        import winreg
        key = winreg.CreateKeyEx(winreg.HKEY_CURRENT_USER, PERSONALIZE, 0,
                                 winreg.KEY_QUERY_VALUE | winreg.KEY_SET_VALUE)
        try:
            before = winreg.QueryValueEx(key, 'AppsUseLightTheme')
        except OSError:
            before = None
        winreg.SetValueEx(key, 'AppsUseLightTheme', 0, winreg.REG_DWORD, 0)
        try:
            yield
        finally:
            if before is None:
                winreg.DeleteValue(key, 'AppsUseLightTheme')
            else:
                winreg.SetValueEx(key, 'AppsUseLightTheme', 0, before[1], before[0])
            winreg.CloseKey(key)
    else:
        yield


def parse_args(argv):
    """(package, build folder, whether to turn the desktop dark, the folder
    for pictures or None)"""
    args, dark, shots = [], False, None
    rest = list(argv[1:])
    while rest:
        a = rest.pop(0)
        if a == '--dark-desktop':
            dark = True
        elif a == '--shots' and rest:
            shots = rest.pop(0)
        elif a.startswith('--'):
            args = []
            break
        else:
            args.append(a)
    if len(args) != 2:
        print(__doc__)
        raise SystemExit(2)
    return os.path.abspath(args[0]), os.path.abspath(args[1]), dark, shots and os.path.abspath(shots)


def main(argv):
    package, bin_folder, dark_wanted, shots = parse_args(argv)
    work = tempfile.mkdtemp(prefix='xt7a-ide-smoke-')
    def place(name):
        return os.path.join(work, name).replace('\\', '/')
    env = dict(os.environ,
               XT7A_SMOKE_STACK=place('smoke.livecode'),
               XT7A_SMOKE_SCRIPT=place('smoke-script.txt'),
               XT7A_SMOKE_OUT=place('report.txt'),
               XT7A_SMOKE_TOOLBAR=place('toolbar.txt'),
               XT7A_SMOKE_TEXT=place('text-'))
    if shots:
        os.makedirs(shots, exist_ok=True)
        env['XT7A_SMOKE_SHOTS'] = os.path.join(shots, 'light-').replace('\\', '/')
    with open(env['XT7A_SMOKE_SCRIPT'], 'w', encoding='utf-8', newline='\n') as f:
        f.write(SMOKE_SCRIPT)
    maker = os.path.join(work, 'make-stack.lc')
    with open(maker, 'w', encoding='utf-8', newline='\n') as f:
        f.write(MAKE_STACK)
    made = subprocess.run([engine_name(bin_folder, 'server-community'), maker],
                          capture_output=True, timeout=120, env=env)
    if b'made' not in made.stdout:
        print('the server engine could not make the smoke stack:')
        print(made.stdout.decode('utf-8', 'replace'), made.stderr.decode('utf-8', 'replace'))
        return 1

    if sys.platform.startswith(X11_PLATFORMS):
        # a desktop that asks GTK 3 programs for dark (see check_toolbar)
        fake = os.path.join(work, 'fake-bin')
        os.mkdir(fake)
        with open(os.path.join(fake, 'gsettings'), 'w', newline='\n') as f:
            f.write("#!/bin/sh\necho \"'prefer-dark'\"\n")
        os.chmod(os.path.join(fake, 'gsettings'), 0o755)
        env['PATH'] = fake + os.pathsep + env.get('PATH', '')

    ide = ide_paths(package)[0]
    log, code = run_ide(ide, package, env)

    if not os.path.isfile(env['XT7A_SMOKE_OUT']):
        print('IDE smoke test failed: the IDE never ran the smoke stack (exit %s)' % code)
        print(log)
        return 1
    with open(env['XT7A_SMOKE_OUT'], encoding='utf-8', errors='replace') as f:
        report = f.read()
    problems = check_report(report, declared_externals(package))
    toolbar_report = '(none)'
    if os.path.isfile(env['XT7A_SMOKE_TOOLBAR']):
        with open(env['XT7A_SMOKE_TOOLBAR'], encoding='utf-8', errors='replace') as f:
            toolbar_report = f.read()
        problems += check_toolbar(toolbar_report)
    else:
        problems.append('the IDE wrote no toolbar report')
    # (the text is drawn by lnxtext.cpp on Linux alone; Windows and macOS
    # draw it their own way, and their light grey edges of glyphs would
    # make a pixel's count a matter of taste)
    sizes = env['XT7A_SMOKE_TEXT'] + 'sizes.txt'
    if not sys.platform.startswith(X11_PLATFORMS):
        pass
    elif sys.platform.startswith('haiku'):
        # Xlibe cannot read Haiku's screen back: a snapshot from the screen
        # comes back black there (as in OXT Lite 7), so there is no picture
        # of the text to measure
        pass
    elif os.path.isfile(sizes):
        with open(sizes, encoding='utf-8', errors='replace') as f:
            measured = [l.split('\t') for l in f.read().replace('\r', '\n').split('\n') if l.strip()]
        for (size,) in measured:
            problems += ['at size %s, %s' % (size, p) for p in
                         check_text(*[env['XT7A_SMOKE_TEXT'] + '%s-%s.png' % (size, k) for k in 'ab'])]
        if len(measured) != len(TEXT_SIZES):
            problems.append('the IDE drew text at %d sizes, not %d' % (len(measured), len(TEXT_SIZES)))
    else:
        problems.append('the IDE made no pictures of text')
    # Again in a dark desktop. On Linux a dark GTK 2 theme makes the
    # systemAppearance dark as a dark desktop does (the fake gsettings above
    # asks too), for this run alone; on macOS and Windows the user's own
    # setting is changed for the run, so only when asked (CI)
    if sys.platform.startswith('linux') or (dark_wanted and sys.platform in ('darwin', 'win32')):
        dark_env = dict(env, XT7A_SMOKE_DARK='1',
                        XT7A_SMOKE_OUT=place('report-dark.txt'),
                        XT7A_SMOKE_TOOLBAR=place('dark.txt'))
        if shots:
            dark_env['XT7A_SMOKE_SHOTS'] = os.path.join(shots, 'dark-').replace('\\', '/')
        if sys.platform.startswith('linux'):
            gtkrc = place('dark-gtkrc')
            with open(gtkrc, 'w', newline='\n') as f:
                f.write(DARK_GTKRC)
            dark_env['GTK2_RC_FILES'] = gtkrc
        with dark_desktop():
            dark_log, dark_code = run_ide(ide, package, dark_env)
        if os.path.isfile(dark_env['XT7A_SMOKE_TOOLBAR']):
            with open(dark_env['XT7A_SMOKE_TOOLBAR'], encoding='utf-8', errors='replace') as f:
                problems += check_dark(f.read())
        else:
            problems.append('the IDE in a dark theme wrote no report (exit %s)' % dark_code)
            log += '\n--- log in a dark theme\n' + dark_log
    if problems:
        print('IDE smoke test failed:\n  ' + '\n  '.join(problems))
        print('--- report\n' + report + '\n--- toolbar report\n' + toolbar_report + '\n--- log\n' + log)
        return 1
    print('IDE smoke test passed: version %s, externals %s; the toolbar, the About box and the text look right'
          % (report.splitlines()[0].strip(), ', '.join(declared_externals(package))))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
