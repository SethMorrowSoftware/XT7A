script "oxtUpdater"
-- ======================================================================
--  oxtUpdater -- Toolset self-update mechanism for XT7-A
--  (updateURL.txt: the latest XT7-A release on GitHub, which carries
--  buildversion; OXT Lite 7's feed is not XT7-A's)
-- ======================================================================

local sLoaded
local sPendingInstall -- remote version while a downloaded update awaits user choice
local sPendingFiles, sPendingRemoved, sPendingModified
local sPendingURL, sPendingBase -- the download in flight
local sPendingDL              -- engine webDownload job id for the payload

-- ---------------------------------------------------------------------
-- Loading / unloading
-- ---------------------------------------------------------------------

on libraryStack
   oxtUpdaterInsertIntoBack
end libraryStack

on revLoadLibrary
   oxtUpdaterInsertIntoBack
end revLoadLibrary

on revUnloadLibrary
   remove the script of me from back
end revUnloadLibrary

private command oxtUpdaterInsertIntoBack
   if sLoaded then exit oxtUpdaterInsertIntoBack
   insert the script of me into back
   put true into sLoaded
   -- clear staging left behind by a quit/crash mid-update (guarded: the
   -- toolset path may not resolve this early in startup)
   try
      oxtDeleteFolder oxtTmpFolder()
   catch tErr
   end try
end oxtUpdaterInsertIntoBack

-- ---------------------------------------------------------------------
-- Menu integration (revMenubar dispatch hooks)
-- ---------------------------------------------------------------------

on revHookBuildObjectEditorMenu pMenuName, pMenu, @rModifiedMenu
   if pMenuName is "Help" then
      put pMenu into rModifiedMenu
      -- the stock item's handler fetches a long-dead runrev.com URL and
      -- fails silently; drop it so only our item remains
      local tLine
      put lineOffset("Check for Updates...", rModifiedMenu) into tLine
      if tLine = 0 then put lineOffset("(Check for Updates...", rModifiedMenu) into tLine
      if tLine > 0 then delete line tLine of rModifiedMenu
      if char -1 of rModifiedMenu is not return then put return after rModifiedMenu
      put "-" & return & "Check for Updates/|oxtCheckForUpdates" after rModifiedMenu
      return "handled"
   else
      pass revHookBuildObjectEditorMenu
   end if
end revHookBuildObjectEditorMenu

on revHookObjectEditorMenuPick pMenuName, pWhich
   -- match our tag and the stock item's label (in case it survives a
   -- different menubar build): both route to the OXT updater
   if pMenuName is "Help" and \
         (pWhich is "oxtCheckForUpdates" or pWhich is "Check for Updates...") then
      oxtRunUpdateCheck
      return "handled"
   else
      pass revHookObjectEditorMenuPick
   end if
end revHookObjectEditorMenuPick

-- ---------------------------------------------------------------------
-- Paths
-- ---------------------------------------------------------------------

private function oxtUpdatesFolder
   return revEnvironmentToolsetPath() & "/updates"
end oxtUpdatesFolder

private function oxtToolsetFolder
   return revEnvironmentToolsetPath()
end oxtToolsetFolder

private function oxtTmpFolder
   return oxtUpdatesFolder() & "/tmp"
end oxtTmpFolder

private function oxtTrim pText
   repeat while pText is not empty and charToNum(char 1 of pText) <= 32
      delete char 1 of pText
   end repeat
   repeat while pText is not empty and charToNum(char -1 of pText) <= 32
      delete char -1 of pText
   end repeat
   return pText
end oxtTrim

private function oxtReadUpdateURL
   local tFile
   put oxtUpdatesFolder() & "/updateURL.txt" into tFile
   if there is not a file tFile then return empty
   return oxtTrim(line 1 of url ("file:" & tFile))
end oxtReadUpdateURL

-- buildversion lives next to the engine binary
-- ---------------------------------------------------------------------
-- Engine download (webDownload) helpers
-- ---------------------------------------------------------------------

-- Download pURL into pDestDir using the engine's webDownload command.
-- Waits for completion (the event loop stays alive, so the IDE does not
-- freeze) but no longer than pTimeoutSecs. Returns the local path, or
-- "error <reason>".
private function oxtFetchFileToDir pURL, pDestDir, pTimeoutSecs
   local tID
   webDownload pURL, pDestDir
   put it into tID
   if tID is not a number then return "error webDownload did not start"
   local tStarted, tSt
   put the seconds into tStarted
   repeat forever
      put the webDownloadStatus of tID into tSt
      if tSt is an array and tSt["state"] is among the items of "complete,error,timeout,cancelled" then
         if tSt["state"] is "complete" then return tSt["localPath"]
         return "error" && tSt["state"] && tSt["error"]
      end if
      if the seconds - tStarted > pTimeoutSecs then
         webDownloadCancel tID
         return "error timeout"
      end if
      wait 100 milliseconds with messages
   end repeat
end oxtFetchFileToDir

-- YYYYMMDD-HHMMSS stamp used for user-file backups
private function oxtDatestamp
   local tNow
   put the seconds into tNow
   convert tNow to dateItems
   return format("%04d%02d%02d-%02d%02d%02d", item 1 of tNow, item 2 of tNow, \
         item 3 of tNow, item 4 of tNow, item 5 of tNow, item 6 of tNow)
end oxtDatestamp

private function oxtReadLocalVersion
   local tFile
   put the engine folder & "/buildversion" into tFile
   if there is not a file tFile then return 0
   return oxtTrim(url ("file:" & tFile)) + 0
end oxtReadLocalVersion

private command oxtWriteLocalVersion pVersion
   put pVersion into url ("file:" & the engine folder & "/buildversion")
end oxtWriteLocalVersion

-- ---------------------------------------------------------------------
-- Checksum / baseline helpers
-- ---------------------------------------------------------------------

private function oxtFileSHA1 pPath
   if there is not a file pPath then return empty
   local tData, tHex
   put url ("binfile:" & pPath) into tData
   get binaryDecode("H*", sha1Digest(tData), tHex)
   return tHex
end oxtFileSHA1

private function oxtDataSHA1 pData
   local tHex
   get binaryDecode("H*", sha1Digest(pData), tHex)
   return tHex
end oxtDataSHA1

-- baseline file -> array relpath = sha1
private function oxtReadBaselineFile pFile
   if there is not a file pFile then return empty
   local tBase, tLine
   set the itemDelimiter to tab
   repeat for each line tLine in url ("file:" & pFile)
      if tLine is empty then next repeat
      put item 2 of tLine into tBase[item 1 of tLine]
   end repeat
   return tBase
end oxtReadBaselineFile

private function oxtReadBaseline
   return oxtReadBaselineFile(oxtUpdatesFolder() & "/baseline.txt")
end oxtReadBaseline

-- ---------------------------------------------------------------------
-- Folder helpers
-- ---------------------------------------------------------------------

private command oxtEnsureFolder pPath
   if there is a folder pPath then return empty
   set the itemDelimiter to "/"
   local tPartial, i
   repeat with i = 1 to the number of items in pPath
      put item i of pPath after tPartial
      if tPartial is not empty and there is not a folder tPartial then
         create folder tPartial
      end if
      put "/" after tPartial
   end repeat
end oxtEnsureFolder

-- recursive delete of a folder and its contents
private command oxtDeleteFolder pFolder
   if there is not a folder pFolder then return empty
   local tOldFolder, tFiles, tFolders
   put the defaultFolder into tOldFolder
   set the defaultFolder to pFolder
   put the files into tFiles
   put the folders into tFolders
   repeat for each line tF in tFiles
      delete file (pFolder & "/" & tF)
   end repeat
   repeat for each line tD in tFolders
      if tD is "." or tD is ".." then next repeat
      oxtDeleteFolder (pFolder & "/" & tD)
   end repeat
   set the defaultFolder to tOldFolder
   delete folder pFolder
end oxtDeleteFolder

-- ---------------------------------------------------------------------
-- revzip (wrapped via "do"/"value" so this script still compiles if the
-- external is not loaded)
-- ---------------------------------------------------------------------

private function oxtZipOpen pPath
   try
      do "revZipOpenArchive" && quote & pPath & quote && "," && quote & "read" & quote
   catch tErr
      return "ziperr " & tErr
   end try
   return the result
end oxtZipOpen

private function oxtZipItems pPath
   try
      return value("revZipEnumerateItems(" & quote & pPath & quote & ")")
   catch tErr
      return empty
   end try
end oxtZipItems

private function oxtZipExtract pZip, pItem, pDest
   try
      do "revZipExtractItemToFile" && quote & pZip & quote && "," && \
            quote & pItem & quote && "," && quote & pDest & quote
   catch tErr
      return "ziperr " & tErr
   end try
   return the result
end oxtZipExtract

private function oxtZipClose pPath
   try
      do "revZipCloseArchive" && quote & pPath & quote
   catch tErr
      return "ziperr " & tErr
   end try
   return the result
end oxtZipClose

-- ---------------------------------------------------------------------
-- The non-blocking confirmation dialog.
-- xt7a-update.oxtstack is generated on demand (engine-serialised) so it
-- always exists; it can also be hand-edited with stack-decoder.
-- ---------------------------------------------------------------------

private function oxtDialogPath
   return oxtUpdatesFolder() & "/xt7a-update.oxtstack"
end oxtDialogPath

private function oxtEnsureDialogStack
   local tPath
   put oxtDialogPath() into tPath
   -- already in memory? reuse it (a second "create" would make a
   -- duplicate stack and double up the controls)
   if there is a stack "oxtUpdateDialog" then return tPath
   if there is a file tPath then return tPath

   create invisible stack "oxtUpdateDialog"
   set the defaultStack to "oxtUpdateDialog"
   set the rect of stack "oxtUpdateDialog" to 200,150,720,510
   set the resizable of stack "oxtUpdateDialog" to false
   set the title of stack "oxtUpdateDialog" to "OpenXTalk Update"

   create field "info"
   set the rect of field "info" of stack "oxtUpdateDialog" to 10,10,510,285
   set the opaque of field "info" of stack "oxtUpdateDialog" to true
   set the lockText of field "info" of stack "oxtUpdateDialog" to true
   set the dontWrap of field "info" of stack "oxtUpdateDialog" to false
   set the vscrollbar of field "info" of stack "oxtUpdateDialog" to true
   set the showBorder of field "info" of stack "oxtUpdateDialog" to true
   set the textSize of field "info" of stack "oxtUpdateDialog" to 12

   -- progress bar: frame graphic + fill graphic resized by the
   -- oxtUpdaterPollDownload timer
   create graphic "progressFrame"
   set the rect of graphic "progressFrame" of stack "oxtUpdateDialog" to 10,292,510,308
   set the style of graphic "progressFrame" of stack "oxtUpdateDialog" to "rectangle"
   set the opaque of graphic "progressFrame" of stack "oxtUpdateDialog" to false

   create graphic "progressBar"
   set the rect of graphic "progressBar" of stack "oxtUpdateDialog" to 11,293,11,307
   set the style of graphic "progressBar" of stack "oxtUpdateDialog" to "rectangle"
   set the opaque of graphic "progressBar" of stack "oxtUpdateDialog" to true
   set the foreColor of graphic "progressBar" of stack "oxtUpdateDialog" to "80,140,220"

   create button "Install Now"
   set the rect of button "Install Now" of stack "oxtUpdateDialog" to 390,315,510,345
   set the style of button "Install Now" of stack "oxtUpdateDialog" to "rectangle"
   set the enabled of button "Install Now" of stack "oxtUpdateDialog" to false
   set the script of button "Install Now" of stack "oxtUpdateDialog" to \
         "on mouseUp" & return & \
         "   send " & quote & "oxtUpdaterUserChoseInstall" & quote & " to stack " & quote & "oxtUpdater" & quote & return & \
         "end mouseUp"

   create button "Cancel"
   set the rect of button "Cancel" of stack "oxtUpdateDialog" to 270,315,375,345
   set the style of button "Cancel" of stack "oxtUpdateDialog" to "rectangle"
   set the script of button "Cancel" of stack "oxtUpdateDialog" to \
         "on mouseUp" & return & \
         "   send " & quote & "oxtUpdaterUserChoseCancel" & quote & " to stack " & quote & "oxtUpdater" & quote & return & \
         "end mouseUp"

   set the fileName of stack "oxtUpdateDialog" to tPath
   save stack "oxtUpdateDialog"
   return tPath
end oxtEnsureDialogStack

private command oxtShowDialog pText
   local tPath
   put oxtEnsureDialogStack() into tPath
   -- oxtEnsureDialogStack leaves the stack in memory; only open from disk
   -- if it isn't (e.g. a prebuilt .oxtstack shipped with the install)
   if there is not a stack "oxtUpdateDialog" then
      go invisible stack tPath
   end if
   put pText into field "info" of stack "oxtUpdateDialog"
   set the enabled of button "Install Now" of stack "oxtUpdateDialog" to false
   if there is a graphic "progressBar" of stack "oxtUpdateDialog" then
      set the rect of graphic "progressBar" of stack "oxtUpdateDialog" to 11,293,11,307
      set the visible of graphic "progressBar" of stack "oxtUpdateDialog" to true
   end if
   -- stack was created invisible (and may be reopened "go invisible");
   -- palette alone doesn't reset the visible flag
   set the visible of stack "oxtUpdateDialog" to true
   palette stack "oxtUpdateDialog"
end oxtShowDialog

-- ---------------------------------------------------------------------
-- Entry point -- Help > Check for Updates
-- ---------------------------------------------------------------------

command oxtRunUpdateCheck
   if sPendingInstall then
      -- an update is already staged and awaiting the user's choice
      if there is a stack "oxtUpdateDialog" then palette stack "oxtUpdateDialog"
      exit oxtRunUpdateCheck
   end if

   local tBase, tLocalVer, tRemoteVer
   local tUpdates, tTmp, tZipPath, tExtract

   put oxtUpdatesFolder() into tUpdates
   put oxtTmpFolder() into tTmp

   -- 1. URLs and versions
   put oxtReadUpdateURL() into tBase
   if tBase is empty then
      answer error "Cannot check for updates: no URL configured." & return & return & \
            "Expected a URL in:" & return & tUpdates & "/updateURL.txt" with "OK"
      exit oxtRunUpdateCheck
   end if
   if char -1 of tBase is "/" then delete char -1 of tBase

   put oxtReadLocalVersion() into tLocalVer

   -- fetch the remote build number with the engine's downloader; fall
   -- back to a direct fetch if this engine predates webDownload
   try
      put oxtFetchFileToDir(tBase & "/buildversion", tTmp, 30) into tFetch
      if tFetch begins with "error" then
         put oxtTrim(url (tBase & "/buildversion")) into tRemoteVer
      else
         put oxtTrim(url ("file:" & tFetch)) into tRemoteVer
      end if
   catch tErr
      put oxtTrim(url (tBase & "/buildversion")) into tRemoteVer
   end try

   if tRemoteVer is not a number or tRemoteVer + 0 <= 0 then
      answer error "Could not fetch the update version." & return & return & \
            "URL tried:" && tBase & "/buildversion" & return & \
            "Check your internet connection and updateURL.txt." with "OK"
      exit oxtRunUpdateCheck
   end if

   if tRemoteVer + 0 <= tLocalVer then
      answer "The OpenXTalk toolset is up to date. (build" && tLocalVer & ")" with "OK"
      exit oxtRunUpdateCheck
   end if

   -- 2. download the payload with the engine's webDownload command.
   --    The dialog opens immediately; a poll timer updates the progress
   --    bar and webDownloadComplete fires when the job finishes.
   oxtDeleteFolder tTmp
   oxtEnsureFolder (tTmp & "/extracted")

   put tBase & "/Toolset.zip" into sPendingURL
   put tRemoteVer into sPendingInstall
   put tBase into sPendingBase
   put empty into sPendingDL

   oxtShowDialog ("A toolset update is available (build" && tLocalVer && \
         "->" && tRemoteVer & ")." & return & return & "Downloading update package...")

   global gOXTUpdateAutoAccept
   if gOXTUpdateAutoAccept then
      -- automated-test path: wait on the download instead of callbacks
      put oxtFetchFileToDir(sPendingURL, tTmp, 600) into tFetch
      if tFetch begins with "error" then
         oxtUpdaterDownloadFinished sPendingURL, "error" && tFetch
      else
         oxtUpdaterDownloadFinished sPendingURL, "downloaded"
      end if
   else
      try
         webDownload sPendingURL, tTmp
         put it into sPendingDL
         send "oxtUpdaterPollDownload" to me in 400 milliseconds
      catch tErr
         -- this engine has no webDownload; fetch directly
         put url sPendingURL into url ("binfile:" & tTmp & "/Toolset.zip")
         if url sPendingURL is not empty then
            oxtUpdaterDownloadFinished sPendingURL, "downloaded"
         else
            oxtUpdaterDownloadFinished sPendingURL, "error download failed"
         end if
      end try
   end if
   exit oxtRunUpdateCheck
end oxtRunUpdateCheck

-- progress poll: reads the engine job record and updates the dialog bar
on oxtUpdaterPollDownload
   if sPendingDL is empty then exit oxtUpdaterPollDownload
   local tSt
   put the webDownloadStatus of sPendingDL into tSt
   if tSt is an array and there is a stack "oxtUpdateDialog" then
      local tKb, tRight
      put round(tSt["bytes"] / 1024) into tKb
      put "Downloading update package..." && tKb && "KB received" into \
            line 4 of field "info" of stack "oxtUpdateDialog"
      if tSt["total"] > 0 and there is a graphic "progressBar" of stack "oxtUpdateDialog" then
         put 11 + round((510 - 11) * (tSt["bytes"] / tSt["total"])) into tRight
         set the rect of graphic "progressBar" of stack "oxtUpdateDialog" to 11,293,tRight,307
      end if
   end if
   if tSt is not an array or tSt["state"] is not among the items of "complete,error,timeout,cancelled" then
      send "oxtUpdaterPollDownload" to me in 400 milliseconds
   end if
end oxtUpdaterPollDownload

-- engine completion message: (id, state, localPath)
on webDownloadComplete pID, pState, pPath
   if sPendingDL is not empty and pID is sPendingDL then
      put empty into sPendingDL
      if pState is "complete" then
         oxtUpdaterDownloadFinished sPendingURL, "downloaded"
      else
         oxtUpdaterDownloadFinished sPendingURL, "error" && pState
      end if
   end if
   pass webDownloadComplete
end webDownloadComplete

-- shared continuation once the zip is on disk (or download failed)
command oxtUpdaterDownloadFinished pUrl, pStatus
   put empty into sPendingURL
   local tTmp, tZipPath, tExtract
   put oxtTmpFolder() into tTmp
   put tTmp & "/Toolset.zip" into tZipPath
   put tTmp & "/extracted" into tExtract

   if item 1 of pStatus is not among the items of "downloaded,cached" or there is not a file tZipPath then
      put empty into sPendingInstall
      if there is a stack "oxtUpdateDialog" then
         put "Update download failed." & return & return & \
               "URL tried:" && pUrl & return & "Status:" && pStatus into \
               field "info" of stack "oxtUpdateDialog"
      else
         answer error "Failed to download the update package." & return & return & \
               "URL tried:" && pUrl with "OK"
      end if
      oxtDeleteFolder tTmp
      exit oxtUpdaterDownloadFinished
   end if

   -- 3. extract to tmp/extracted/
   put oxtZipOpen(tZipPath) into tErr
   if tErr begins with "ziperr" then
      oxtDeleteFolder tTmp
      put empty into sPendingInstall
      answer error "The downloaded update package could not be opened." & return & \
            "(" & tErr & ")" with "OK"
      exit oxtUpdaterDownloadFinished
   end if

   local tItems, tItem
   put oxtZipItems(tZipPath) into tItems
   if tItems is empty then
      get oxtZipClose(tZipPath)
      oxtDeleteFolder tTmp
      put empty into sPendingInstall
      answer error "The downloaded update package appears to be empty or corrupt." with "OK"
      exit oxtUpdaterDownloadFinished
   end if
   put tTmp & "/extracted" into tExtract

   local tExtractedFiles, tDest
   put empty into tExtractedFiles
   set the itemDelimiter to "/"
   repeat for each line tItem in tItems
      if tItem is empty then next repeat
      if char -1 of tItem is "/" then next repeat -- dir entry
      put tExtract & "/" & tItem into tDest
      oxtEnsureFolder item 1 to -2 of tDest
      put oxtZipExtract(tZipPath, tItem, tDest) into tErr
      if tErr begins with "ziperr" then
         get oxtZipClose(tZipPath)
         oxtDeleteFolder tTmp
         put empty into sPendingInstall
         answer error "Failed to unpack the update package." & return & \
               "(" & tItem & ":" && tErr & ")" with "OK"
         exit oxtUpdaterDownloadFinished
      end if
      put tItem & return after tExtractedFiles
   end repeat
   get oxtZipClose(tZipPath)

   -- 4. classify files
   local tOldBase, tNewBase
   put oxtReadBaseline() into tOldBase
   put oxtReadBaselineFile(tExtract & "/updates/baseline.txt") into tNewBase

   local tToInstall, tNewFiles, tLocallyModified, tRemoved
   local tRel, tLocalPath, tLocalSHA
   put empty into tToInstall
   put empty into tNewFiles
   put empty into tLocallyModified
   put empty into tRemoved

   repeat for each line tRel in tExtractedFiles
      if tRel is empty then next repeat
      put oxtToolsetFolder() & "/" & tRel into tLocalPath
      put oxtFileSHA1(tLocalPath) into tLocalSHA
      if tLocalSHA is empty then
         put tRel & return after tNewFiles
      else if tLocalSHA is oxtFileSHA1(tExtract & "/" & tRel) then
         next repeat -- identical, nothing to do
      else
         put tRel & return after tToInstall
         if tOldBase[tRel] is not empty and tLocalSHA is not tOldBase[tRel] then
            put tRel & return after tLocallyModified
         end if
      end if
   end repeat

   if tOldBase is an array then
      repeat for each key tRel in tOldBase
         if tNewBase[tRel] is empty and there is a file (oxtToolsetFolder() & "/" & tRel) then
            put tRel & return after tRemoved
            if oxtFileSHA1(oxtToolsetFolder() & "/" & tRel) is not tOldBase[tRel] then
               put tRel & return after tLocallyModified
            end if
         end if
      end repeat
   end if

   -- 5. summary text
   local tMsg, tLocalVer, tRemoteVer
   put oxtReadLocalVersion() into tLocalVer
   put sPendingInstall into tRemoteVer
   put "A toolset update is available" into tMsg
   put " (build" && tLocalVer && "->" && tRemoteVer & "):" & return & return after tMsg
   if tToInstall is not empty then
      put "To update:" & return after tMsg
      repeat for each line tRel in tToInstall
         if tRel is empty then next repeat
         if lineOffset(tRel, tLocallyModified) > 0 then
            put "  " & tRel && "(locally modified -- your copy will be kept in your customization backup-stacks folder)" & return after tMsg
         else
            put "  " & tRel & return after tMsg
         end if
      end repeat
   end if
   if tNewFiles is not empty then
      put return & "New files:" & return after tMsg
      repeat for each line tRel in tNewFiles
         if tRel is empty then next repeat
         put "  " & tRel & return after tMsg
      end repeat
   end if
   if tRemoved is not empty then
      put return & "Removed upstream (backed up, then deleted):" & return after tMsg
      repeat for each line tRel in tRemoved
         if tRel is empty then next repeat
         put "  " & tRel & return after tMsg
      end repeat
   end if
   if tToInstall is empty and tNewFiles is empty and tRemoved is empty then
      put return & "No file differences found -- local files already match this build." after tMsg
   end if
   put return & return & "Installing will reload all toolset stacks (respring)." & return & \
         "Save any work in open stacks first." after tMsg

   -- store what the install step needs
   put tExtractedFiles into sPendingFiles
   put tRemoved into sPendingRemoved
   put tLocallyModified into sPendingModified

   -- 6. hand off to the dialog (or auto-accept under test)
   global gOXTUpdateAutoAccept
   if gOXTUpdateAutoAccept then
      oxtUpdaterUserChoseInstall
   else if there is a stack "oxtUpdateDialog" then
      put tMsg into field "info" of stack "oxtUpdateDialog"
      if there is a graphic "progressBar" of stack "oxtUpdateDialog" then
         set the rect of graphic "progressBar" of stack "oxtUpdateDialog" to 11,293,509,307
      end if
      set the enabled of button "Install Now" of stack "oxtUpdateDialog" to true
   else
      oxtShowDialog tMsg
      if there is a stack "oxtUpdateDialog" then
         set the enabled of button "Install Now" of stack "oxtUpdateDialog" to true
      end if
   end if
end oxtUpdaterDownloadFinished

-- ---------------------------------------------------------------------
-- Dialog callbacks
-- ---------------------------------------------------------------------

command oxtUpdaterUserChoseCancel
   put false into sPendingInstall
   -- abort an in-flight download
   if sPendingDL is not empty then
      try
         webDownloadCancel sPendingDL
      catch tErr
      end try
      put empty into sPendingDL
   end if
   put empty into sPendingURL
   oxtDeleteFolder oxtTmpFolder()
   if there is a stack "oxtUpdateDialog" then close stack "oxtUpdateDialog"
end oxtUpdaterUserChoseCancel

command oxtUpdaterUserChoseInstall
   local tRemoteVer, tExtract, tToolset, tBackup
   put sPendingInstall into tRemoteVer
   put false into sPendingInstall
   put oxtTmpFolder() & "/extracted" into tExtract
   put oxtToolsetFolder() into tToolset
   put oxtUpdatesFolder() & "/backup/" & tRemoteVer into tBackup

   -- files the user changed locally go to their customization folder:
   --   revEnvironmentCustomizationPath()/backup-stacks/<datestamp>/<file>
   local tUserBackup
   put empty into tUserBackup
   try
      put revEnvironmentCustomizationPath() & "/backup-stacks/" & \
            oxtDatestamp() into tUserBackup
   catch tErr
   end try
   if tUserBackup is empty then put tBackup into tUserBackup

   if there is a stack "oxtUpdateDialog" then close stack "oxtUpdateDialog"

   lock messages
   lock screen
   set the itemDelimiter to "/"

   -- install every extracted file; back up anything being replaced
   local tRel, tSrc, tDst, tBackupPath
   repeat for each line tRel in sPendingFiles
      if tRel is empty then next repeat
      put tExtract & "/" & tRel into tSrc
      put tToolset & "/" & tRel into tDst
      if there is not a file tSrc then next repeat
      if there is a file tDst then
         if oxtFileSHA1(tDst) is oxtFileSHA1(tSrc) then next repeat -- unchanged
         if lineOffset(tRel, sPendingModified) > 0 then
            put tUserBackup & "/" & tRel into tBackupPath
         else
            put tBackup & "/" & tRel into tBackupPath
         end if
         oxtEnsureFolder item 1 to -2 of tBackupPath
         rename file tDst to tBackupPath
      end if
      oxtEnsureFolder item 1 to -2 of tDst
      rename file tSrc to tDst
   end repeat

   -- remove files deleted upstream
   repeat for each line tRel in sPendingRemoved
      if tRel is empty then next repeat
      put tToolset & "/" & tRel into tDst
      if there is a file tDst then
         if lineOffset(tRel, sPendingModified) > 0 then
            put tUserBackup & "/" & tRel into tBackupPath
         else
            put tBackup & "/" & tRel into tBackupPath
         end if
         oxtEnsureFolder item 1 to -2 of tBackupPath
         rename file tDst to tBackupPath
      end if
   end repeat

   -- record the new build number, then clean staging
   oxtWriteLocalVersion tRemoteVer
   oxtDeleteFolder oxtTmpFolder()

   unlock messages
   unlock screen

   -- reload the IDE
   _internal respring
   -- (never reached -- the handler chain unwinds)
end oxtUpdaterUserChoseInstall
