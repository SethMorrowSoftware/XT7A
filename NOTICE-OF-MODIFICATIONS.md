# Notice of modifications

XT7-A (was OXTB7, now XT7-A) is a modified version of **LiveCode Community
7.1.4**, the GPLv3 edition of LiveCode by LiveCode Ltd and its contributors
(2015), carried on through Tom Perry's **OXT Lite 7**. GPLv3 section 5(a)
asks a modified work to say that it was modified, and when. This file says
so.

Picked up by saracen36, and a fork made: an independent fork, now nothing
to do with the previous maintainer Seth.

- **What changed, and when.** This repository's Git history starts with
  LiveCode Community 7.1.4 unmodified (its first commit), followed by OXT
  Lite 7 as one commit (Tom Perry's changes, made up to November 2026),
  then OXTB7's own changes (from December 2026), and then XT7-A's.
  `git diff` between any of them shows the modifications exactly.
- **Files that came from LiveCode Community** and differ from it were
  modified for OXT Lite 7 (up to 2026), OXTB7 (2026) or XT7-A (2026
  onwards). This includes the IDE's binary stacks (`.livecode`, `.rev`),
  which cannot carry a comment, and the IDE, which OXT Lite 7 moved to the
  installed `ide/Tools` layout.
- **Files taken from OpenXTalk-Beyond.** The Python 3 version of gyp in
  `gyp/` and `util/invoke-unix.bat` come from OpenXTalk-Beyond, which
  modified them from LiveCode Community and says so at the top of each
  file; its history shows those changes.
- **Other projects' libraries** in `thirdparty/` keep their own licences.
  Changes to them are listed in the history in the same way.
