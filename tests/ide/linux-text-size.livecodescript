script "xt7aLinuxTextSizeTest"
-- Linux text at the size a script asks for, as in LiveCode 7.1.4 and on
-- Windows and macOS. OXT Lite 7 drew a textSize as points at 96 dpi and
-- made DejaVu Sans 14 the default font, so its words were about half again
-- as wide as LiveCode's, and the IDE's windows, laid out in LiveCode, cut
-- them off: "roperty labels are:" in Preferences. tests/tools/
-- test_linux_text.py reads the engine's source; this asks the engine.
--
-- Run by tools/ci/ide_checks.py with the IDE engine, no IDE:
--
--    xt7a -ui tests/ide/linux-text-size.livecodescript
--
--    XT7A_TOOLSET   the Toolset folder whose Preferences window is measured
--    XT7A_TEST_OUT  file to write the results to: a PASS or FAIL line
--                    for each check, then DONE
--
-- On Windows and macOS there is nothing to check: one PASS line says so.

local sOut

on startup
   try
      if the platform is "Linux" then
         checkDefaultFont
         checkPixels
         checkPreferencesLabels
      else
         put "PASS not Linux: nothing to check" & return after sOut
      end if
   catch tError
      put "FAIL error:" && line 1 of tError & return after sOut
   end try
   put "DONE" & return after sOut
   put sOut into URL ("binfile:" & $XT7A_TEST_OUT)
   lock messages
   quit 0
end startup

-- a field that sets no font takes LiveCode 7.1.4's Linux default
command checkDefaultFont
   create invisible stack "xt7aLinuxTextDefault"
   set the defaultStack to "xt7aLinuxTextDefault"
   create field "Words"
   check "the default font", the effective textFont of field "Words", "Helvetica"
   check "the default size", the effective textSize of field "Words", 12
end checkDefaultFont

-- ten capital Ms of DejaVu Sans at textSize 100 are 863 pixels wide: an M
-- is 1767/2048 of the size (DejaVu Sans' own advance width). Drawn as
-- points at 96 dpi they were 1150.
command checkPixels
   local tWidth
   if "DejaVu Sans" is not among the lines of the fontNames then
      put "PASS DejaVu Sans is not installed: the width in pixels is not checked" & return after sOut
      exit checkPixels
   end if
   create field "Ms"
   set the dontWrap of field "Ms" to true
   set the textFont of field "Ms" to "DejaVu Sans"
   set the textSize of field "Ms" to 100
   put "MMMMMMMMMM" into field "Ms"
   put the formattedWidth of char 1 to -1 of field "Ms" into tWidth
   check "ten Ms of DejaVu Sans 100 are 840 to 890 pixels wide (were 1150)", \
         tWidth, max(840, min(890, tWidth))
end checkPixels

-- every right-aligned label of Preferences' General card fits its field,
-- where fontconfig gives Helvetica as a face of Helvetica's widths, as it
-- does wherever Liberation Sans, Nimbus Sans or Arimo is installed. Where
-- it falls back to a wider face (DejaVu Sans), a long label can still be
-- cut, as it was in LiveCode 7.1.4.
command checkPreferencesLabels
   local tStack, tField, tWidth, tCount, tFace
   put 0 into tCount
   put word 1 to -1 of shell("fc-match -f '%{family}' Helvetica") into tFace
   if not (tFace begins with "Liberation Sans" or tFace begins with "Nimbus Sans" \
         or tFace begins with "Arimo" or tFace begins with "Helvetica" \
         or tFace begins with "TeX Gyre Heros") then
      put "PASS Helvetica is" && quote & tFace & quote & ", not a face of its widths: the labels are not measured" & return after sOut
      exit checkPreferencesLabels
   end if
   put $XT7A_TOOLSET & "/palettes/revpreferencesgui.rev" into tStack
   lock messages
   go invisible stack tStack
   put the short name of this stack into tStack
   repeat with i = 1 to the number of fields of card 1 of stack tStack
      put the long id of field i of card 1 of stack tStack into tField
      if the textAlign of tField is not "right" or the text of tField is empty then next repeat
      add 1 to tCount
      put the formattedWidth of char 1 to -1 of tField into tWidth
      check "Preferences:" && quote & line 1 of the text of tField & quote && "fits its label", \
            tWidth <= the width of tField, true
   end repeat
   unlock messages
   check "Preferences has right-aligned labels to measure", tCount >= 4, true
end checkPreferencesLabels

command check pName, pGot, pWanted
   if pGot is pWanted then
      put "PASS" && pName & return after sOut
   else
      put "FAIL" && pName & ": got" && quote & pGot & quote & ", wanted" && quote & pWanted & quote & return after sOut
   end if
end check
