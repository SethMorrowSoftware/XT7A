script "CoreSystemShell"
/*
shell() on Linux with no display (-ui), as the tests themselves run.
OXT Lite 7 reaped a command's shell only in the GDK event loop, which never
runs with -ui: a command that ended a moment after closing its output was
taken for one still running, killed after a second, and reported as exit
status -1. The test runner runs every test through shell(), so a random
test failed now and then ("Subprocess exited with status -1").
*/

private function __NotUnix
   return the platform is not "Linux" and the platform is not "MacOS"
end __NotUnix

on TestShellSaysACommandEndedWell
   local tOut, tBad, tSlow
   if __NotUnix() then
      TestSkip "shell() with sh", "not on" && the platform
      exit TestShellSaysACommandEndedWell
   end if
   put 0 into tBad
   repeat with i = 1 to 200
      put shell("sleep 0.002; echo hi") into tOut
      if the result is not empty or tOut is not "hi" & return then add 1 to tBad
   end repeat
   TestAssert "commands that end well all say so, 200 of them (" & tBad && "did not)", tBad is 0
end TestShellSaysACommandEndedWell

on TestShellGivesTheExitStatus
   if __NotUnix() then
      TestSkip "shell() with sh", "not on" && the platform
      exit TestShellGivesTheExitStatus
   end if
   get shell("exit 3")
   TestAssert "a command that exits with 3 gives 3", the result is 3
   get shell("true")
   TestAssert "one that exits with 0 gives empty", the result is empty
end TestShellGivesTheExitStatus

on TestShellDoesNotWaitForAnEndedCommand
   local tStart
   if __NotUnix() then
      TestSkip "shell() with sh", "not on" && the platform
      exit TestShellDoesNotWaitForAnEndedCommand
   end if
   put the milliseconds into tStart
   repeat 20 times
      get shell("sleep 0.002")
   end repeat
   -- (one took a second when its shell was not seen to end)
   TestAssert "twenty short commands take under 10 seconds", the milliseconds - tStart < 10000
end TestShellDoesNotWaitForAnEndedCommand
