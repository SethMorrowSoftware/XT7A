# Notice of modifications

XT7-A (was OXTB7, now XT7-A) is a modified version of **LiveCode Community
7.1.4**, the GPLv3 edition of LiveCode by LiveCode Ltd and its contributors
(2015), carried on through Tom Perry's **OXT Lite 7**. GPLv3 section 5(a)
asks a modified work to say that it was modified, and when. This file says
so.

Picked up by saracen36, and a fork made: an independent fork, now nothing
to do with the previous maintainer Seth.

- **What changed, and when.** This repository was imported as a snapshot,
  so its own Git history covers XT7-A's changes only. The lineage is:
  LiveCode Community 7.1.4 (github.com/livecode/livecode tree/7.1.4),
  then Tom Perry's OXT Lite 7 (distributed as source snapshots; the
  OpenXTalk project mirrors the Lite line at
  github.com/openxtalk/OpenXTalk-Lite), then OXTB7's own changes (from
  December 2026; its development history is in
  github.com/SethMorrowSoftware/OXTB7), and then XT7-A. `git diff`
  between the corresponding trees in those places shows the
  modifications exactly.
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
  Changes to them are listed in the history in the same way. The ones kept
  as built binaries, unchanged, are listed with their licences in
  `thirdparty/licenses/README.md`.
