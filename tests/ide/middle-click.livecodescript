script "xt7aMiddleClickTest"
-- The IDE's middle-click toggle between the browse (run) and pointer
-- (edit) tools, which OXT Lite 7 added in revbackscriptlibrary,
-- revfrontscriptlibrary and revnomessageslibrary. Lite 7 took every middle
-- click, so a user's stack never saw one while the IDE was open. XT7-A
-- passes the click to a user's stack in run mode, as LiveCode did, and
-- toggles everywhere else.
--
-- Run by tools/ci/ide_checks.py with the IDE engine, no IDE:
--
--    xt7a -ui tests/ide/middle-click.livecodescript
--
--    XT7A_TOOLSET   the Toolset folder whose libraries are tested
--    XT7A_TEST_OUT  file to write the results to: a PASS or FAIL line
--                    for each check, then DONE
--
-- The front and back scripts are inserted as the IDE inserts them, and a
-- click is sent to a button as mouseDown, then mouseUp or mouseRelease,
-- which go through the front scripts like the engine's own. Each is sent
-- in 0 milliseconds, so it is an event of its own, as a real click is: the
-- front script ends a click it takes with "exit to top".

local sOut

on startup
   global gREVSuppressMessages
   put false into gREVSuppressMessages
   try
      loadLibraries $XT7A_TOOLSET & "/libraries"
      makeStack "MiddleClickUser"
      -- the IDE's own windows are the stacks whose names begin with "rev"
      makeStack "revMiddleClickIDE"
      -- the front script's revCheckToolbar reads the menu bar's
      -- cREVNewObject when the IDE's windows are updated
      makeStack "revMenubar"
      send "runCase 1" to me in 0 milliseconds
   catch tError
      put "FAIL error:" && line 1 of tError & return after sOut
      finish
   end try
end startup

command finish
   put "DONE" & return after sOut
   put sOut into URL ("binfile:" & $XT7A_TEST_OUT)
   -- the IDE's shutdown handlers expect the whole IDE
   lock messages
   quit 0
end finish

command loadLibraries pFolder
   lock messages
   repeat for each item tName in "revcommonlibrary,revfrontscriptlibrary,revbackscriptlibrary"
      get the name of stack (pFolder & "/" & tName & ".livecodescript")
   end repeat
   unlock messages
   start using stack "revcommonlibrary"
   insert the script of stack "revfrontscriptlibrary" into front
   insert the script of stack "revbackscriptlibrary" into back
   -- newTool and errorDialog below, ahead of the back script
   insert the script of me into front
end loadLibraries

-- The back script's newTool updates the IDE's palettes, which are not open
-- here, so the message stops before it
on newTool
end newTool

-- An error in the IDE's scripts is a failure, not a dialog no one answers
on errorDialog pError
   put "FAIL error:" && line 1 of pError & return after sOut
end errorDialog

command makeStack pName
   lock messages
   create stack pName
   set the defaultStack to pName
   create button "Target"
   set the script of button "Target" of stack pName to \
         "on mouseDown p" & return & "global gClicks" & return & "put " & quote & "down " & quote & " & p & comma after gClicks" & return & "end mouseDown" & return & \
         "on mouseUp p" & return & "global gClicks" & return & "put " & quote & "up " & quote & " & p & comma after gClicks" & return & "end mouseUp" & return & \
         "on mouseRelease p" & return & "global gClicks" & return & "put " & quote & "release " & quote & " & p & comma after gClicks" & return & "end mouseRelease"
   unlock messages
end makeStack

-- Each case, fields split by "/": the tool before the click, the stack
-- clicked, the mouse button, "up" or "release" after the mouseDown, what
-- the button should hear ("+" between messages), the tool after the click
-- and what the case checks. "revMiddleClickIDE" stands for one of the
-- IDE's own windows.
constant kCases = "browse/MiddleClickUser/2/up/down 2+up 2/browse/a user's stack in run mode gets a middle click, as in LiveCode;browse/MiddleClickUser/2/release/down 2+release 2/browse/and its mouseRelease;browse/MiddleClickUser/1/up/down 1+up 1/browse/a left click in run mode reaches the stack;pointer/MiddleClickUser/2/up//browse/in edit mode a middle click is taken and toggles to run mode;browse/revMiddleClickIDE/2/up//pointer/a middle click on the IDE's window in run mode is taken and toggles to edit mode;pointer/MiddleClickUser/2/release//browse/the mouseRelease of a click that toggled is taken too"

local sCase

command runCase pIndex
   global gClicks
   local tButton
   set the itemDelimiter to ";"
   if pIndex > the number of items of kCases then
      finish
      exit runCase
   end if
   put item pIndex of kCases into sCase
   set the itemDelimiter to "/"
   put empty into gClicks
   if item 1 of sCase is "browse" then
      choose browse tool
   else
      choose pointer tool
   end if
   put the long id of button "Target" of stack (item 2 of sCase) into tButton
   send "mouseDown" && item 3 of sCase to tButton in 0 milliseconds
   if item 4 of sCase is "release" then
      send "mouseRelease" && item 3 of sCase to tButton in 0 milliseconds
   else
      send "mouseUp" && item 3 of sCase to tButton in 0 milliseconds
   end if
   send "checkCase" && pIndex to me in 20 milliseconds
end runCase

command checkCase pIndex
   global gClicks
   local tWanted
   set the itemDelimiter to "/"
   put item 5 of sCase into tWanted
   replace "+" with comma in tWanted
   if tWanted is not empty then put comma after tWanted
   check item 7 of sCase, gClicks, tWanted
   check item 7 of sCase && "(the tool after it)", word 1 of the tool, item 6 of sCase
   send "runCase" && pIndex + 1 to me in 0 milliseconds
end checkCase

command check pName, pGot, pWanted
   if pGot is pWanted then
      put "PASS" && pName & return after sOut
   else
      put "FAIL" && pName & ": got" && quote & pGot & quote & ", wanted" && quote & pWanted & quote & return after sOut
   end if
end check
