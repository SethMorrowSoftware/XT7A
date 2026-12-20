script "xt7atoolbar"

-- was OXTB7, now XT7-A: the look of the menu bar window (revMenubar): the toolbar's
-- pictures and the spacing of its buttons and of the menus above them.
--
-- revMenubar's preOpenStack ends in _revSizeToolbarButtons, which sends
-- xt7aToolbarSetup here. Nothing here adds a button, a menu or a menu
-- item, or changes what any of them does: only pictures, widths and
-- places change, and only in memory (no IDE stack is saved). If this file
-- is missing or anything here fails, the toolbar stays as the stack
-- itself lays it out.
--
-- The pictures are line icons in OXT-Beyond's grey and orange, drawn to
-- read on the IDE's light look and its dark one (drawn by
-- tools/branding/draw_toolbar.py into resources/toolbar, each also at two
-- and four times the size, "@extra-high" and "@ultra-high", which the
-- engine takes by itself on a denser screen). Each is an image this
-- library makes in stack "revIcons", where the toolbar's old pictures
-- are, named "xt7aToolbar <file>" and referring to its file; the buttons
-- point at them. revIcons' own images are left as they were, so anything
-- else that uses them looks as before. The Tools palette's pictures are
-- set the same way, by xt7aToolsSetup at the end of this file.
--
-- The widths: every toolbar button is as wide as its picture or its
-- label (measured plain and bold, since a toggle that is on shows its
-- label bold) and a margin each side, the groups of buttons apart with a
-- line between them, and the window as wide as the toolbar or the menus.
-- The View menu's Icons, Text and Full toolbar reset each button to its
-- cTopLeft, so that is set to the new place too. The menus (Windows and
-- Linux; on macOS the menus are the system's) are each as wide as its
-- title and the same margin, side by side; before, each had the width a
-- 2015 Mac font needed, so the gaps were uneven elsewhere.

constant kToolbarStack = "revMenubar"
constant kIconStack = "revIcons"
constant kImagePrefix = "xt7aToolbar "
constant kToolsStack = "revTools"
constant kToolsPrefix = "xt7aTools "

-- button name, the picture's name (resources/toolbar), and whether the
-- button is a toggle (its hilited picture shows "on", not "pressed")
constant kButtons = "Object Properties,inspector,false|Edit Script,code,false|Message Box,message-box,false|Group Controls,group,true|Edit Group,edit-group,false|Select Grouped Controls,select-grouped,true|Suppress Messages,messages,true|Suppress Errors,errors,true|help1,dictionary,false|ResourceCenter,resources,false|Rev Online,sample-stacks,false|Tutorials,tutorials,false|Deploy,test,false"

-- the toolbar's groups, left to right, and the images that are the lines
-- between them
constant kGroups = "Object Properties,Edit Script,Message Box|Group Controls,Edit Group,Select Grouped Controls|Suppress Messages,Suppress Errors|help1,ResourceCenter,Rev Online,Tutorials,Deploy"
constant kDividers = "1233,1235,1237"
constant kSpareDividers = "1238"

constant kFirstLeft = 8
constant kButtonMargin = 3
constant kButtonGap = 2
constant kDividerGap = 7
constant kMinPicture = 28
constant kMenuLeft = 2
constant kMenuMargin = 7
constant kWindowMargin = 8

command xt7aToolbarSetup
   if there is no stack kToolbarStack then exit xt7aToolbarSetup
   lock screen
   try
      -- the Classic look keeps the toolbar's own pictures (but is spaced
      -- as the others: its own places cut and overlapped labels)
      if xt7aLook() is not "classic" then xt7aToolbarPictures
   catch tError
      xt7aLog "pictures", tError
   end try
   try
      if xt7aModern() then xt7aBeyondBar
   catch tError
      xt7aLog "Beyond's bar", tError
   end try
   unlock screen
   -- the places once the window is open, when its fonts are the ones it
   -- draws with (in preOpenStack they are not yet: labels came out cut)
   send "xt7aToolbarLayoutAll" to me in 0 milliseconds
end xt7aToolbarSetup

-- The Beyond look's bar: OXT-Beyond's light slate behind the toolbar and
-- the menus, where the IDE's look is light (its dark look keeps its own)
command xt7aBeyondBar
   if xt7aIdeDark() then exit xt7aBeyondBar
   set the backgroundColor of stack kToolbarStack to "241,245,249"
end xt7aBeyondBar

command xt7aToolbarLayoutAll
   if there is no stack kToolbarStack then exit xt7aToolbarLayoutAll
   lock screen
   try
      if the platform is not "MacOS" then xt7aMenuLayout
   catch tError
      xt7aLog "menu layout", tError
   end try
   try
      xt7aToolbarLayout
   catch tError
      xt7aLog "toolbar layout", tError
   end try
   unlock screen
end xt7aToolbarLayoutAll

private command xt7aLog pWhat, pError
   try
      revInternal__Log "Message", "xt7aToolbar: the" && pWhat && "failed:" && line 1 of pError
   end try
end xt7aLog

-- The folder of the toolbar's pictures in the look chosen, with a slash
-- at its end
function xt7aToolbarFolder
   return xt7aResources() & xt7aLookFolder("toolbar") & "/"
end xt7aToolbarFolder

--------------------------------------------------------------- Looks

-- The look of the toolbar and the Tools palette, chosen in Preferences >
-- Appearance (xt7aPrefsAppearance) and kept in the preferences file as
-- cXt7aToolbarLook of stack "revPreferences". Each colour is the same
-- pictures with another accent (tools/branding/draw_toolbar.py, LOOKS):
-- orange is resources/toolbar and resources/tools, the others
-- resources/toolbar-<look> and resources/tools-<look>. "beyond" (in
-- hunter green, "beyond-green", the default) is OXT-Beyond's look: its
-- toolbar (Lucide icons on a light bar, tools/branding/draw_beyond.py)
-- and its kind of Tools palette, a list of
-- the controls by name with a filter, Run and Edit at the top
-- (xt7aToolsModern, at the end of this file). "classic" leaves
-- the toolbar's and the Tools palette's pictures as the IDE's own stacks
-- have them, as OXT Lite 7 showed them; the buttons and menus are still
-- spaced evenly (OXT Lite 7's own places cut and overlapped labels on
-- Linux and Windows) and the palette still widened on Linux. A colour
-- takes effect at once; Beyond or Classic, or leaving them, when XT7-A
-- next starts. The Beyond look comes in the same colours too
-- ("beyond-<colour>": resources/toolbar-beyond-<colour> and
-- tools-beyond-<colour>, and the Run/Edit switch), and moving between its
-- colours also takes effect at once.
constant kLookPref = "cXt7aToolbarLook"
-- Beyond's Tools palette: its colours and its filter (xt7aTmBuild)
local sTmColours, sTmFilter, sTmTicking
constant kLooks = "beyond,beyond-green,beyond-orange,beyond-blue,beyond-graphite,orange,green,blue,graphite,classic"
constant kLookNames = "Modern: purple (OXT-Beyond)|Modern: hunter green|Modern: orange|Modern: blue|Modern: graphite|Filled: orange|Filled: hunter green|Filled: blue|Filled: graphite|Classic (OXT Lite 7)"

-- True for the Beyond look, in any of its colours
function xt7aModern
   return char 1 to 6 of xt7aLook() is "beyond"
end xt7aModern

-- The family of pLook: modern, classic or filled (the colour looks)
private function xt7aLookKind pLook
   if char 1 to 6 of pLook is "beyond" then return "modern"
   if pLook is "classic" then return "classic"
   return "filled"
end xt7aLookKind

-- The look chosen: one of kLooks, beyond-green when none or another is set
function xt7aLook
   local tLook, tProp
   put kLookPref into tProp
   try
      put the tProp of stack "revPreferences" into tLook
   end try
   if tLook is among the items of kLooks then return tLook
   -- the default, for anyone who has not chosen: the modern look in
   -- hunter green
   return "beyond-green"
end xt7aLook

-- resources/<pBase> for orange, resources/<pBase>-<look> for another
-- colour whose folder is there (else orange's)
function xt7aLookFolder pBase
   local tLook
   put xt7aLook() into tLook
   if tLook is among the items of "orange,classic" then return pBase
   if there is no folder (xt7aResources() & pBase & "-" & tLook) then return pBase
   -- a Beyond look's lines are dark slate, drawn for its light bar: while
   -- the IDE is dark, its pictures drawn in light lines (draw_beyond.py
   -- and draw_tools.py --dark), where they are there
   if char 1 to 6 of tLook is "beyond" and xt7aIdeDark() then
      if there is a folder (xt7aResources() & pBase & "-" & tLook & "-dark") then return pBase & "-" & tLook & "-dark"
   end if
   return pBase & "-" & tLook
end xt7aLookFolder

-- Whether the IDE has its dark look: it chooses it from the
-- systemAppearance (home.rev's setIDETheme: lookAndFeel "Dark" and dark
-- windows on macOS and Windows, the GTK theme's own on Linux). Asked once
-- for every picture, and the engine may start a program to answer (macOS's
-- defaults, gsettings), so the answer is kept for a second: the toolbar's
-- and the palette's pictures, set together, take one answer, and a change
-- of the desktop's look shows the next time they are set.
local sIdeDark, sIdeDarkAt
constant kIdeDarkKeep = 2000
function xt7aIdeDark
   local tDark
   if sIdeDarkAt is a number and abs(the milliseconds - sIdeDarkAt) < kIdeDarkKeep then return sIdeDark
   put false into tDark
   try
      put (the systemAppearance is "dark") into tDark
   end try
   put tDark into sIdeDark
   put the milliseconds into sIdeDarkAt
   return tDark
end xt7aIdeDark

-- The name Preferences shows for pLook, and the look a name stands for
function xt7aLookName pLook
   set the itemDelimiter to comma
   get itemOffset(pLook, kLooks)
   if it is 0 then return empty
   set the itemDelimiter to "|"
   return item it of kLookNames
end xt7aLookName

function xt7aLookOf pName
   set the itemDelimiter to "|"
   get itemOffset(pName, kLookNames)
   if it is 0 then return empty
   set the itemDelimiter to comma
   return item it of kLooks
end xt7aLookOf

-- Chooses pLook. A colour shows at once; Classic, or leaving it, when
-- was OXTB7, now XT7-A next starts. Returns "restart" then, else empty.
command xt7aSetToolbarLook pLook
   local tOld, tProp
   if pLook is not among the items of kLooks then return empty
   put xt7aLook() into tOld
   put kLookPref into tProp
   set the tProp of stack "revPreferences" to pLook
   -- Classic's pictures and Beyond's palette are set as the IDE starts:
   -- a move into or out of either waits for the next start
   if tOld is pLook then return empty
   if xt7aLookKind(tOld) is not xt7aLookKind(pLook) or pLook is "classic" then return "restart"
   try
      xt7aLookRefresh
      if xt7aModern() then
         put xt7aTmColours() into sTmColours
         xt7aToolsModern
      end if
   catch tError
      xt7aLog "look", tError
   end try
   return empty
end xt7aSetToolbarLook

-- Points every picture this library made at its file in the look chosen;
-- the buttons show them at once, as they point at the same images
command xt7aLookRefresh
   local tName, tFile, tStack, tIcon
   if there is no stack kIconStack then exit xt7aLookRefresh
   lock screen
   repeat with i = 1 to the number of images of card 1 of stack kIconStack
      put the short name of image i of card 1 of stack kIconStack into tName
      if tName begins with kImagePrefix then
         put xt7aToolbarFolder() & char (the number of chars of kImagePrefix + 1) to -1 of tName & ".png" into tFile
      else if tName begins with kToolsPrefix then
         put xt7aResources() & xt7aLookFolder("tools") & "/" & char (the number of chars of kToolsPrefix + 1) to -1 of tName & ".png" into tFile
      else
         next repeat
      end if
      if there is a file tFile and the filename of image i of card 1 of stack kIconStack is not tFile then
         set the filename of image i of card 1 of stack kIconStack to tFile
         xt7aTintIcon the short id of image i of card 1 of stack kIconStack
      end if
   end repeat
   -- a button draws its picture again only when its icon is set
   repeat for each item tStack in kToolbarStack & comma & kToolsStack
      if there is no stack tStack then next repeat
      repeat with i = 1 to the number of buttons of card 1 of stack tStack
         put the icon of button i of card 1 of stack tStack into tIcon
         if tIcon is not an integer or tIcon is 0 then next repeat
         set the icon of button i of card 1 of stack tStack to 0
         set the icon of button i of card 1 of stack tStack to tIcon
      end repeat
   end repeat
   unlock screen
end xt7aLookRefresh

-- Preferences > Appearance: a "Toolbar look" menu under the tooltip
-- delay, made each time the card opens (in memory; the Preferences
-- window's stack is never saved). revpreferencesgui.rev's Appearance card
-- sends this from its preOpenCard.
constant kPrefsMenu = "xt7aToolbarLook"
constant kPrefsLabel = "xt7aToolbarLookLabel"
constant kPrefsNote = "xt7aToolbarLookNote"

command xt7aPrefsAppearance pCard
   local tGroup, tMenu, tLabel, tNote, tTop, tNames
   if pCard is empty then put the long id of the target into pCard
   put the long id of group "Appearance" of pCard into tGroup
   put the bottom of field "tooltip delay" of tGroup + 12 into tTop
   lock messages
   if there is no button kPrefsMenu of tGroup then
      clone button "Rulers" of tGroup
      put it into tMenu
      set the name of tMenu to kPrefsMenu
      set the script of tMenu to "on menuPick pName" & cr & \
            "   dispatch " & quote & "xt7aPrefsLookPicked" & quote & " to stack " & quote & "xt7aToolbar" & quote & " with pName, the long id of me" & cr & \
            "end menuPick"
      set the toolTip of tMenu to "The colour of the toolbar's and the Tools palette's pictures, or the classic toolbar"
      clone field "Label Field" of tGroup
      put it into tLabel
      set the name of tLabel to kPrefsLabel
      set the text of tLabel to "Toolbar look:"
      clone field "Label Field" of tGroup
      put it into tNote
      set the name of tNote to kPrefsNote
      set the textAlign of tNote to "left"
      set the text of tNote to "Takes effect when XT7-A next starts."
      set the visible of tNote to false
   end if
   put the long id of button kPrefsMenu of tGroup into tMenu
   put the long id of field kPrefsLabel of tGroup into tLabel
   put the long id of field kPrefsNote of tGroup into tNote
   set the rect of tLabel to the left of field "Label Field" of tGroup, tTop, \
         the right of field "Label Field" of tGroup, tTop + the height of field "Label Field" of tGroup
   set the rect of tMenu to the left of button "Rulers" of tGroup, tTop, \
         the left of button "Rulers" of tGroup + 150, tTop + the height of button "Rulers" of tGroup
   set the rect of tNote to the left of tMenu, the bottom of tMenu + 2, \
         the right of tGroup - 8, the bottom of tMenu + 2 + the height of tLabel
   put kLookNames into tNames
   replace "|" with cr in tNames
   set the text of tMenu to tNames
   set the label of tMenu to xt7aLookName(xt7aLook())
   unlock messages
end xt7aPrefsAppearance

-- The Toolbar look menu's choice: pName as it shows it, pMenu the menu
command xt7aPrefsLookPicked pName, pMenu
   local tLook
   put xt7aLookOf(pName) into tLook
   if tLook is empty then exit xt7aPrefsLookPicked
   xt7aSetToolbarLook tLook
   set the visible of field kPrefsNote of the owner of pMenu to (the result is "restart")
   set the label of pMenu to pName
end xt7aPrefsLookPicked

-- Toolset/resources/, with a slash at its end
private function xt7aResources
   local tPath
   put the filename of me into tPath
   set the itemDelimiter to slash
   -- .../Toolset/libraries/xt7atoolbar.livecodescript -> .../Toolset/
   delete item -2 to -1 of tPath
   return tPath & "/resources/"
end xt7aResources

-- The ID of the image showing resources/toolbar/<pName>.png, made the
-- first time; 0 when there is no such file
function xt7aToolbarImage pName
   return xt7aPicture("toolbar", kImagePrefix, pName)
end xt7aToolbarImage

-- The ID of the image showing resources/<pFolder>/<pName>.png, an image of
-- stack revIcons named pPrefix & pName, made the first time; 0 when there
-- is no such file. Its file's @extra-high and @ultra-high versions are
-- the engine's to choose by the screen's density.
private function xt7aPicture pFolder, pPrefix, pName
   local tName, tFile, tOldStack, tImage, tId
   put pPrefix & pName into tName
   put xt7aResources() & xt7aLookFolder(pFolder) & "/" & pName & ".png" into tFile
   if there is an image tName of card 1 of stack kIconStack then
      return the short id of image tName of card 1 of stack kIconStack
   end if
   if there is no file tFile then return 0
   put the defaultStack into tOldStack
   lock messages
   set the defaultStack to kIconStack
   create invisible image tName
   put it into tImage
   set the defaultStack to tOldStack
   set the filename of tImage to tFile
   put the short id of tImage into tId
   xt7aTintIcon tId
   unlock messages
   return tId
end xt7aPicture

-- Points each toolbar button at its pictures: its icon, its hilited icon
-- where it had one (on for a toggle, pressed for the others) and a
-- disabled one, drawn to be read, where the engine showed the icon as it
-- is. A button whose pictures are not all there keeps its own.
command xt7aToolbarPictures
   local tLine, tButton, tItem, tToggle, tIcon, tHilite, tDisabled, tDivider
   set the lineDelimiter to "|"
   set the itemDelimiter to comma
   repeat for each line tLine in kButtons
      put item 1 of tLine into tButton
      put item 2 of tLine into tItem
      put item 3 of tLine into tToggle
      if there is no button tButton of card 1 of stack kToolbarStack then next repeat
      put xt7aToolbarImage(tItem) into tIcon
      if tToggle then
         put xt7aToolbarImage(tItem & "-hilited") into tHilite
      else
         put xt7aToolbarImage(tItem & "-depressed") into tHilite
      end if
      put xt7aToolbarImage(tItem & "-disabled") into tDisabled
      if tIcon is 0 or tHilite is 0 or tDisabled is 0 then next repeat
      set the icon of button tButton of card 1 of stack kToolbarStack to tIcon
      if the hilitedIcon of button tButton of card 1 of stack kToolbarStack is not 0 then
         set the hilitedIcon of button tButton of card 1 of stack kToolbarStack to tHilite
      end if
      set the disabledIcon of button tButton of card 1 of stack kToolbarStack to tDisabled
   end repeat
   put xt7aToolbarFolder() & "divide.png" into tDivider
   if there is a file tDivider then
      repeat for each item tItem in kDividers
         if there is an image id tItem of card 1 of stack kToolbarStack then
            set the filename of image id tItem of card 1 of stack kToolbarStack to tDivider
         end if
      end repeat
   end if
end xt7aToolbarPictures

-- How wide a toolbar button must be: its picture or its label, plain or
-- bold, whichever is widest, and a margin each side
private function xt7aButtonWidth pButton
   local tStyle, tWidth
   put the textStyle of button pButton of card 1 of stack kToolbarStack into tStyle
   lock messages
   set the textStyle of button pButton of card 1 of stack kToolbarStack to "plain"
   put the formattedWidth of button pButton of card 1 of stack kToolbarStack into tWidth
   set the textStyle of button pButton of card 1 of stack kToolbarStack to "bold"
   put max(tWidth, the formattedWidth of button pButton of card 1 of stack kToolbarStack) into tWidth
   set the textStyle of button pButton of card 1 of stack kToolbarStack to tStyle
   unlock messages
   return max(tWidth, kMinPicture) + 2 * kButtonMargin
end xt7aButtonWidth

-- Lays the toolbar out, group by group, and sizes the window to it (or
-- to the menus, if they are wider)
command xt7aToolbarLayout
   local tGroup, tButton, tLeft, tTop, tWidth, tDividerNumber, tDivider, tRight, tAny, tStackLeft
   -- the engine gives a button's formatted width only once it is open
   if the formattedWidth of button "Message Box" of card 1 of stack kToolbarStack is 0 then exit xt7aToolbarLayout
   set the lineDelimiter to "|"
   set the itemDelimiter to comma
   put kFirstLeft into tLeft
   put 0 into tDividerNumber
   repeat for each line tGroup in kGroups
      put false into tAny
      repeat for each item tButton in tGroup
         if there is no button tButton of card 1 of stack kToolbarStack then next repeat
         if not the visible of button tButton of card 1 of stack kToolbarStack then next repeat
         if not tAny and tDividerNumber > 0 then
            -- the line before this group
            put item tDividerNumber of kDividers into tDivider
            if there is an image id tDivider of card 1 of stack kToolbarStack then
               set the left of image id tDivider of card 1 of stack kToolbarStack to tLeft + kDividerGap - kButtonGap
               set the visible of image id tDivider of card 1 of stack kToolbarStack to true
               put the right of image id tDivider of card 1 of stack kToolbarStack + kDividerGap into tLeft
            end if
         end if
         put true into tAny
         put xt7aButtonWidth(tButton) into tWidth
         put item 2 of the topLeft of button tButton of card 1 of stack kToolbarStack into tTop
         set the width of button tButton of card 1 of stack kToolbarStack to tWidth
         set the topLeft of button tButton of card 1 of stack kToolbarStack to tLeft, tTop
         if the cTopLeft of button tButton of card 1 of stack kToolbarStack is not empty then
            set the cTopLeft of button tButton of card 1 of stack kToolbarStack to tLeft, item 2 of the cTopLeft of button tButton of card 1 of stack kToolbarStack
         end if
         put tLeft + tWidth into tRight
         put tRight + kButtonGap into tLeft
      end repeat
      if tAny then add 1 to tDividerNumber
   end repeat
   -- a line not needed (a group with no button shown) stays hidden
   repeat with tDividerNumber = tDividerNumber to the number of items of kDividers
      put item tDividerNumber of kDividers into tDivider
      if there is an image id tDivider of card 1 of stack kToolbarStack then
         set the visible of image id tDivider of card 1 of stack kToolbarStack to false
      end if
   end repeat
   repeat for each item tDivider in kSpareDividers
      if there is an image id tDivider of card 1 of stack kToolbarStack then
         set the visible of image id tDivider of card 1 of stack kToolbarStack to false
      end if
   end repeat
   -- the window: as wide as the toolbar or the menus
   put max(tRight, xt7aMenusRight()) + kWindowMargin into tRight
   put the left of stack kToolbarStack into tStackLeft
   set the width of stack kToolbarStack to tRight
   set the left of stack kToolbarStack to tStackLeft
   if there is a button "Divider" of card 1 of stack kToolbarStack then
      set the width of button "Divider" of card 1 of stack kToolbarStack to tRight
      set the left of button "Divider" of card 1 of stack kToolbarStack to 0
   end if
end xt7aToolbarLayout

-- The right of the last menu (0 on macOS, where the menus are the system's)
private function xt7aMenusRight
   local tRight, tId
   if the platform is "MacOS" then return 0
   if there is no group "revMenubar" of card 1 of stack kToolbarStack then return 0
   put 0 into tRight
   repeat for each line tId in xt7aMenuIds()
      put max(tRight, the right of button id tId of card 1 of stack kToolbarStack) into tRight
   end repeat
   return tRight
end xt7aMenusRight

-- The IDs of the menus, left to right
private function xt7aMenuIds
   local tList, tCount, tN, tId, tIds
   put the number of buttons of group "revMenubar" of card 1 of stack kToolbarStack into tCount
   repeat with tN = 1 to tCount
      put the short id of button tN of group "revMenubar" of card 1 of stack kToolbarStack into tId
      put the left of button id tId of card 1 of stack kToolbarStack & comma & tId & return after tList
   end repeat
   sort lines of tList numeric by item 1 of each
   repeat for each line tN in tList
      if tN is not empty then put item 2 of tN & return after tIds
   end repeat
   delete the last char of tIds
   return tIds
end xt7aMenuIds

-- Each menu as wide as its title and a margin each side, side by side
command xt7aMenuLayout
   local tLeft, tId, tWidth, tTop
   if there is no group "revMenubar" of card 1 of stack kToolbarStack then exit xt7aMenuLayout
   -- every title is centred in its menu but Text's, which the stack has
   -- left aligned, so the gap before it was narrower and after it wider
   if there is a button "Text" of group "revMenubar" of card 1 of stack kToolbarStack then
      if the textAlign of button "Text" of group "revMenubar" of card 1 of stack kToolbarStack is "left" then
         set the textAlign of button "Text" of group "revMenubar" of card 1 of stack kToolbarStack to "center"
      end if
   end if
   put kMenuLeft into tLeft
   repeat for each line tId in xt7aMenuIds()
      if not the visible of button id tId of card 1 of stack kToolbarStack then next repeat
      put the formattedWidth of button id tId of card 1 of stack kToolbarStack into tWidth
      if tWidth is 0 then exit xt7aMenuLayout
      put tWidth + 2 * kMenuMargin into tWidth
      put the top of button id tId of card 1 of stack kToolbarStack into tTop
      set the width of button id tId of card 1 of stack kToolbarStack to tWidth
      set the topLeft of button id tId of card 1 of stack kToolbarStack to tLeft, tTop
      add tWidth to tLeft
   end repeat
end xt7aMenuLayout

----------------------------------------------------------- Tools palette

-- was OXTB7, now XT7-A: the Tools palette's pictures (revTools), drawn by
-- tools/branding/draw_tools.py into resources/tools at 1x, 2x and 4x.
-- revTools' preOpenStack sends xt7aToolsSetup here each time the palette
-- opens, after it has set each button's pictures for the platform. Only
-- pictures change, and only in memory: no button moves or changes what it
-- does, and revtools.rev and revicons.rev keep their own pictures. If
-- this file is missing or anything here fails, the palette keeps them.

-- (kToolsStack and kToolsPrefix are at the top, beside the toolbar's)

-- an object tool's button ID and picture; under the mouse the button is
-- hilited and shows <picture>-hover
constant kObjectTools = "1692,tool-button|1693,tool-default-button|1694,tool-checkbox|1695,tool-tab-panel|1696,tool-rectangle-button|1697,tool-label|1698,tool-field|1699,tool-radio|1700,tool-scrolling-field|1701,tool-table|1702,tool-list|1703,tool-data-grid|1704,tool-option-menu|1705,tool-pulldown-menu|1706,tool-combo-box|1714,tool-little-arrows|1715,tool-slider|1716,tool-progress|1719,tool-scrollbar|1725,tool-image|1762,tool-popup-menu|1764,tool-player"

-- a graphic or paint tool's, and Run's and Edit's (Windows' and Linux'
-- switchers), button ID and picture; chosen, it shows <picture>-on
constant kChoiceTools = "1835,draw-rectangle|1829,draw-round-rect|1832,draw-oval|1831,draw-reg-poly|1833,draw-line|1834,draw-polygon|1830,draw-curve|1593,paint-select|1597,paint-bucket|1594,paint-spray|1592,paint-eraser|1596,paint-pencil|1595,paint-brush|1839,tool-run|1944,tool-run|1840,tool-edit|1945,tool-edit"

-- the two menus of shapes, which show the one chosen: button ID, the
-- custom property that names a shape's picture, and the picture
constant kShapeMenus = "1587,cRectangleIcon,draw-rectangle|1587,cRoundedIcon,draw-round-rect|1587,cOvalIcon,draw-oval|1587,cRegularIcon,draw-reg-poly|1587,cPolygonIcon,draw-polygon|1850,cFreeHandIcon,paint-freehand|1850,cLineIcon,draw-line"

-- the custom properties revTools' preOpenStack takes a button's pictures
-- from on each platform
constant kIconProps = "cWinIcon,cWinVistaIcon,cLinuxIcon,cMacIcon"
constant kHiliteProps = "cWinHiliteIcon,cWinVistaHiliteIcon,cLinuxHiliteIcon,cMacHiliteIcon"

command xt7aToolsSetup
   if there is no stack kToolsStack or there is no stack kIconStack then exit xt7aToolsSetup
   lock screen
   try
      if xt7aLook() is not "classic" then xt7aToolsPictures
   catch tError
      xt7aLog "tools' pictures", tError
   end try
   if xt7aModern() then
      -- OXT-Beyond's palette, laid out once revTools' preOpenStack has put
      -- its own groups where it wants them
      send "xt7aToolsModern" to me in 0 milliseconds
   else
      try
         xt7aToolsWiden
      catch tError
         xt7aLog "tools' width", tError
      end try
   end if
   unlock screen
end xt7aToolsSetup

-- Linux: the Tools palette is at least kToolsLinuxWidth wide, its tools
-- in the middle. KDE Plasma's window manager would not move it by its
-- title bar, or with Alt, while it was 87 points wide (from 102 it does).
-- Every control on its card moves right by half of what the palette
-- grows, and so do the places revTools' own scripts put its groups back
-- to (cVisibleLoc of the switchers, cOnScreenLoc of the paint tools), so
-- showing and hiding them keeps them in the middle. The controls the
-- palette keeps out of sight left or right of its window stay where they
-- are, out of sight. Done once for each
-- time the stack is loaded (cXt7aShift says it was), in memory only.
constant kToolsLinuxWidth = 112
constant kToolsLocProps = "cVisibleLoc,cOnScreenLoc"

command xt7aToolsWiden
   local tStack, tShift, tCard, tControl, tProp, tLoc, tRect, tOldWidth
   if the platform is not "Linux" then exit xt7aToolsWiden
   put the long id of stack kToolsStack into tStack
   if the cXt7aShift of tStack is not empty then exit xt7aToolsWiden
   if the width of tStack >= kToolsLinuxWidth then exit xt7aToolsWiden
   put the width of tStack into tOldWidth
   put (kToolsLinuxWidth - tOldWidth) div 2 into tShift
   put the long id of card 1 of tStack into tCard
   repeat with i = 1 to the number of controls of tCard
      put the long id of control i of tCard into tControl
      if the long id of the owner of tControl is not tCard then next repeat
      if the left of tControl < 0 or the left of tControl >= tOldWidth then next repeat
      set the left of tControl to the left of tControl + tShift
      repeat for each item tProp in kToolsLocProps
         put the tProp of tControl into tLoc
         if tLoc is not a point then next repeat
         set the tProp of tControl to (item 1 of tLoc + tShift) & comma & item 2 of tLoc
      end repeat
   end repeat
   put the rect of tStack into tRect
   set the rect of tStack to item 1 of tRect, item 2 of tRect, item 1 of tRect + kToolsLinuxWidth, item 4 of tRect
   set the cXt7aShift of tStack to tShift
end xt7aToolsWiden

-- The ID of the image showing resources/tools/<pName>.png (0 if none)
function xt7aToolsImage pName
   return xt7aPicture("tools", kToolsPrefix, pName)
end xt7aToolsImage

command xt7aToolsPictures
   local tLine, tButton, tIcon, tProp, tMenu, tShapeIcon
   set the lineDelimiter to "|"
   set the itemDelimiter to comma
   repeat for each line tLine in kObjectTools
      xt7aToolPictures item 1 of tLine, item 2 of tLine, item 2 of tLine & "-hover"
   end repeat
   repeat for each line tLine in kChoiceTools
      xt7aToolPictures item 1 of tLine, item 2 of tLine, item 2 of tLine & "-on"
   end repeat
   -- each shape menu shows the picture of the shape chosen; its hilited
   -- picture was one for every shape, so it is none and the shape shows
   repeat for each line tLine in kShapeMenus
      if there is no button id (item 1 of tLine) of card 1 of stack kToolsStack then next repeat
      put the long id of button id (item 1 of tLine) of card 1 of stack kToolsStack into tButton
      put xt7aToolsImage(item 3 of tLine) into tIcon
      if tIcon is 0 then next repeat
      put item 2 of tLine into tProp
      put the tProp of tButton into tShapeIcon
      if tShapeIcon is not an integer or tShapeIcon is 0 then next repeat
      if the icon of tButton is tShapeIcon then set the icon of tButton to tIcon
      set the tProp of tButton to tIcon
      put true into tMenu[item 1 of tLine]
   end repeat
   repeat for each key tButton in tMenu
      set the hiliteIcon of button id tButton of card 1 of stack kToolsStack to 0
   end repeat
end xt7aToolsPictures

-- Button pId shows pictures pIcon and, hilited, pHilite: its icon and
-- hilited icon where it had one, and the custom properties the palette
-- takes them from. A button whose pictures are not both there keeps its own.
private command xt7aToolPictures pId, pIcon, pHilite
   local tButton, tIcon, tHilite, tProp
   if there is no button id pId of card 1 of stack kToolsStack then exit xt7aToolPictures
   put the long id of button id pId of card 1 of stack kToolsStack into tButton
   put xt7aToolsImage(pIcon) into tIcon
   put xt7aToolsImage(pHilite) into tHilite
   if tIcon is 0 or tHilite is 0 then exit xt7aToolPictures
   if the icon of tButton is not 0 then set the icon of tButton to tIcon
   if the hiliteIcon of tButton is not 0 then set the hiliteIcon of tButton to tHilite
   repeat for each item tProp in kIconProps
      if the tProp of tButton is an integer and the tProp of tButton is not 0 then set the tProp of tButton to tIcon
   end repeat
   repeat for each item tProp in kHiliteProps
      if the tProp of tButton is an integer and the tProp of tButton is not 0 then set the tProp of tButton to tHilite
   end repeat
end xt7aToolPictures

------------------------------------------------- Beyond's Tools palette

-- was OXTB7, now XT7-A: in the Beyond look the Tools palette is laid out as OXT-Beyond's:
-- Run and Edit at the top, a filter, the controls listed with their names
-- in two columns, then the shapes and the paint tools. It is the same
-- window (revTools) and the same tools: every row is a button with the
-- short name and custom properties of the palette's own button for that
-- control, so revTools' card script (which drags a new control out by the
-- name of the button pressed) and its stack script work as before; the
-- shapes and paint tools are revTools' own group "Graphics and paint",
-- moved under the list. revTools' other controls are only moved out of
-- sight. Everything is in memory: revtools.rev is not changed, and the
-- other looks show the palette as it was.

constant kTmGroup = "xt7aModern"
constant kTmList = "xt7aTmList"
constant kTmHead = 46
constant kTmPad = 10
constant kTmIconSlot = 40
constant kTmCell = 46
constant kTmPaint = "Graphics and paint"
-- the palette's own button for each control and the name the list shows
-- (its tooltip is the palette's own, the full name)
constant kTmControls = "1692,Button|1693,Default|1696,Rect Button|1694,Check Box|1699,Radio|1697,Label|1698,Field|1700,Scrolling|1702,List|1701,Table|1703,Data Grid|1695,Tab Panel|1704,Option|1705,Pulldown|1762,Pop-Up|1706,Combo Box|1715,Slider|1716,Progress|1719,Scrollbar|1714,Arrows|1725,Image|1764,Player"
-- the palette's controls that stay where revTools puts them
constant kTmKeep = "Graphics and paint,toolsHighlight"
-- the palette's own settings, kept in the preferences as the look is: how
-- the controls are laid out (a list, two columns, or only their pictures),
-- the size of their names, and the sections folded away
constant kTmLayoutPref = "cXt7aToolsLayout"
constant kTmLayouts = "list,columns,icons"
constant kTmTextPref = "cXt7aToolsText"
constant kTmTexts = "small,medium,large"
constant kTmTextSizes = "11,13,15"
constant kTmFoldPref = "cXt7aToolsFold"
constant kTmMenuText = "List|Two columns|Icons only|-|Small text|Medium text|Large text|-|Show the controls|Show the shapes and paint tools"

-- One of the palette's settings, pDefault when none (or another) is set
private function xt7aTmSetting pProp, pAllowed, pDefault
   local tValue
   try
      put the pProp of stack "revPreferences" into tValue
   end try
   if pAllowed is empty or tValue is among the items of pAllowed then
      if tValue is not empty or pAllowed is empty then return tValue
   end if
   return pDefault
end xt7aTmSetting

private command xt7aTmSetSetting pProp, pValue
   try
      set the pProp of stack "revPreferences" to pValue
   end try
end xt7aTmSetSetting

function xt7aTmLayoutMode
   return xt7aTmSetting(kTmLayoutPref, kTmLayouts, "list")
end xt7aTmLayoutMode

function xt7aTmTextSize
   local tWhich
   put itemOffset(xt7aTmSetting(kTmTextPref, kTmTexts, "medium"), kTmTexts) into tWhich
   return item tWhich of kTmTextSizes
end xt7aTmTextSize

-- true when the section pKey ("controls" or "shapes") is folded away
function xt7aTmFolded pKey
   return pKey is among the items of xt7aTmSetting(kTmFoldPref, empty, empty)
end xt7aTmFolded

-- The palette's width for its layout
-- (wide enough for the longest name, "Rect Button", at the text size chosen)
private function xt7aTmWidth
   local tSize
   put xt7aTmTextSize() into tSize
   if xt7aTmLayoutMode() is "columns" then return 2 * (kTmIconSlot + 10 + tSize * 8) + 2 * kTmPad
   if xt7aTmLayoutMode() is "icons" then return 4 * kTmCell + 2 * kTmPad + 12
   return max(244, kTmIconSlot + 36 + tSize * 11 + 2 * kTmPad)
end xt7aTmWidth
-- Colours for the light look and the dark one (as the IDE chooses it from
-- the systemAppearance): head, Run/Edit off, Run/Edit on, body, text,
-- quiet text, row under the mouse, filter field, field border
function xt7aTmColours
   local tA
   if xt7aIdeDark() then
      -- the dark the IDE gives its other windows (home.rev's
      -- setIDETheme: 56,56,56 on macOS, 30,30,30 on Windows, a mid
      -- grey on Linux where the engine paints the theme's own), the
      -- palette's steps lighter and darker around it
      local tBase
      if the platform contains "mac" then
         put 56 into tBase
      else if the platform contains "win" then
         put 30 into tBase
      else
         put 48 into tBase
      end if
      put xt7aTmGrey(tBase - 14) into tA["head"]
      put xt7aTmGrey(tBase - 20) into tA["headLine"]
      put "190,190,190" into tA["headText"]
      put xt7aTmGrey(tBase - 12) into tA["pillOff"]
      put "190,190,190" into tA["pillText"]
      put xt7aTmAccent() into tA["pillOn"]
      put xt7aTmGrey(tBase) into tA["body"]
      put "235,235,235" into tA["text"]
      put "160,160,160" into tA["quiet"]
      put xt7aTmGrey(tBase + 16) into tA["hover"]
      put xt7aTmGrey(tBase - 14) into tA["field"]
      put xt7aTmGrey(tBase + 24) into tA["border"]
   else
      put "214,222,233" into tA["head"]
      put "203,213,225" into tA["headLine"]
      put "30,41,59" into tA["headText"]
      put "30,41,59" into tA["pillOff"]
      put "203,213,225" into tA["pillText"]
      put xt7aTmAccent() into tA["pillOn"]
      put "232,237,243" into tA["body"]
      put "30,41,59" into tA["text"]
      put "100,116,139" into tA["quiet"]
      put "214,222,233" into tA["hover"]
      put "255,255,255" into tA["field"]
      put "203,213,225" into tA["border"]
   end if
   return tA
end xt7aTmColours

-- n,n,n for the palette's greys, kept in range
private function xt7aTmGrey pN
   put min(255, max(0, round(pN))) into pN
   return pN & comma & pN & comma & pN
end xt7aTmGrey

-- The Run/Edit switch's colour: the system's accent colour where the
-- engine reports it (macOS's controlAccentColor; the hilite colour on
-- other platforms), else the Beyond look's own, purple, or the colour
-- of its variant (the accents of tools/branding/draw_toolbar.py)
function xt7aTmAccent
   local tAccent
   try
      put the accentColor into tAccent
   end try
   if tAccent is not empty then return tAccent
   switch xt7aLook()
      case "beyond-green"
         return "53,138,81"
      case "beyond-orange"
         return "255,119,0"
      case "beyond-blue"
         return "47,111,214"
      case "beyond-graphite"
         return "110,120,136"
   end switch
   return "124,58,237"
end xt7aTmAccent

-- Recolours the image pId on card 1 of stack revIcons to the system's
-- accent colour, when the look is beyond-green (the look that follows
-- the accent) and the accent is not already that green. The PNG on disk
-- is untouched; each launch tints the pixels the file loads.
private command xt7aTintIcon pId
   if xt7aLook() is not "beyond-green" then exit xt7aTintIcon
   local tAccent
   try
      put the accentColor into tAccent
   end try
   if tAccent is empty or tAccent is "53,138,81" then exit xt7aTintIcon
   try
      replaceColour "53,138,81", tAccent, "40" in image id pId of card 1 of stack kIconStack
   catch tError
      xt7aLog "icon tint", tError
   end try
end xt7aTintIcon

command xt7aToolsModern
   local tStack, tCard
   if not xt7aModern() then exit xt7aToolsModern
   if there is no stack kToolsStack then exit xt7aToolsModern
   put the long id of stack kToolsStack into tStack
   put the long id of card 1 of tStack into tCard
   lock screen
   lock messages
   try
      put xt7aTmColours() into sTmColours
      if there is no group kTmGroup of tCard then
         -- create puts a control on the default stack's card
         local tDefault
         put the defaultStack into tDefault
         set the defaultStack to kToolsStack
         xt7aTmBuild tCard
         set the defaultStack to tDefault
      end if
      xt7aTmLayout tCard
   catch tError
      xt7aLog "Beyond's Tools palette", tError
   end try
   unlock messages
   unlock screen
   -- one quarter-second tick at a time, however often this is called
   if sTmTicking is not true then
      put true into sTmTicking
      xt7aTmTick
   end if
end xt7aToolsModern

-- A script that sends pMessage, with pParam, to this library
private function xt7aTmCall pEvent, pMessage, pParam
   local tLine
   put "   dispatch " & quote & pMessage & quote & " to stack " & quote & "xt7aToolbar" & quote into tLine
   if pParam is not empty then put " with " & pParam after tLine
   return "on" && pEvent & cr & tLine & cr & "end" && pEvent
end xt7aTmCall

private command xt7aTmPlain pObject
   set the showBorder of pObject to false
   set the opaque of pObject to false
   set the threeD of pObject to false
   set the traversalOn of pObject to false
end xt7aTmPlain

private function xt7aTmCaption pName, pText, pGroup
   local tField
   create field pName in pGroup
   put it into tField
   set the text of tField to pText
   set the lockText of tField to true
   xt7aTmPlain tField
   set the textSize of tField to 10
   set the textStyle of tField to "bold"
   return tField
end xt7aTmCaption

-- Makes the head, the filter and the rows, once for each time revTools is
-- loaded
private command xt7aTmBuild pCard
   local tGroup, tList, tLine, tId, tClassic, tRow, tIcon, tKey, tProps, tN, tObj
   reset the templateGraphic
   reset the templateButton
   reset the templateField
   reset the templateGroup
   create group kTmGroup
   put it into tGroup
   set the margins of tGroup to 0
   set the showBorder of tGroup to false
   -- the window behind it all, and its head
   repeat for each item tKey in "xt7aTmBody,xt7aTmHead,xt7aTmHeadLine"
      create graphic tKey in tGroup
      set the style of it to "rectangle"
      set the lineSize of it to 0
      set the opaque of it to true
   end repeat
   -- Run and Edit, a pill, each with its picture: a triangle, an arrow
   create graphic "xt7aTmPill" in tGroup
   set the style of it to "roundrect"
   set the roundRadius of it to 10
   set the lineSize of it to 0
   set the opaque of it to true
   repeat for each item tKey in "Run,Edit"
      create button ("xt7aTm" & tKey) in tGroup
      put it into tObj
      set the label of tObj to tKey
      set the style of tObj to "roundrect"
      set the showBorder of tObj to false
      set the threeD of tObj to false
      set the textStyle of tObj to "bold"
      set the textSize of tObj to 12
      set the borderWidth of tObj to 0
      set the autoHilite of tObj to false
      set the traversalOn of tObj to false
      set the textAlign of tObj to "left"
      if tKey is "Run" then
         set the toolTip of tObj to "Run mode: use the stacks as their users do"
      else
         set the toolTip of tObj to "Edit mode: choose and change controls"
      end if
      set the script of tObj to "on mouseDown" & cr & "end mouseDown" & cr & xt7aTmCall("mouseUp", "xt7aTmPick", quote & tKey & quote)
      create graphic ("xt7aTm" & tKey & "Mark") in tGroup
      set the style of it to "polygon"
      set the lineSize of it to 0
      set the filled of it to true
      set the opaque of it to true
      set the script of it to xt7aTmCall("mouseUp", "xt7aTmPick", quote & tKey & quote)
   end repeat
   -- the palette's settings: a menu that the three dots open
   create button "xt7aTmMore" in tGroup
   put it into tObj
   set the label of tObj to "..."
   xt7aTmPlain tObj
   set the style of tObj to "transparent"
   set the textStyle of tObj to "bold"
   set the textSize of tObj to 16
   set the autoHilite of tObj to false
   set the toolTip of tObj to "How the Tools palette shows its controls"
   set the script of tObj to xt7aTmCall("mouseDown", "xt7aTmMenu", empty)
   create button "xt7aTmMoreMenu" in tGroup
   put it into tObj
   set the style of tObj to "menu"
   set the menuMode of tObj to "popup"
   set the visible of tObj to false
   set the script of tObj to "on menuPick pItem" & cr & "   dispatch " & quote & "xt7aTmMenuPicked" & quote & \
         " to stack " & quote & "xt7aToolbar" & quote & " with pItem" & cr & "end menuPick"
   -- the filter, its magnifying glass, and the word in it while it is
   -- empty (over it, made after it)
   create field "xt7aTmFilter" in tGroup
   set the showBorder of it to true
   set the borderWidth of it to 1
   set the threeD of it to false
   set the opaque of it to true
   set the toolTip of it to "Show only the controls whose names have this in them"
   set the script of it to "on rawKeyUp" & cr & "   dispatch " & quote & "xt7aTmFiltered" & quote & \
         " to stack " & quote & "xt7aToolbar" & quote & cr & "   pass rawKeyUp" & cr & "end rawKeyUp"
   create graphic "xt7aTmLens" in tGroup
   set the style of it to "oval"
   set the filled of it to false
   set the opaque of it to false
   set the lineSize of it to 2
   set the antialiased of it to true
   create graphic "xt7aTmLensHandle" in tGroup
   set the style of it to "line"
   set the lineSize of it to 2
   set the antialiased of it to true
   create field "xt7aTmFilterHint" in tGroup
   set the text of it to "Filter"
   set the lockText of it to true
   xt7aTmPlain it
   set the disabled of it to true
   -- the sections' names, with a chevron each, which fold them away
   repeat for each item tKey in "Controls,Shapes"
      if tKey is "Controls" then
         put xt7aTmCaption("xt7aTmCaptionControls", "CONTROLS", tGroup) into tObj
      else
         put xt7aTmCaption("xt7aTmCaptionShapes", "SHAPES AND PAINT", tGroup) into tObj
      end if
      set the toolTip of tObj to "Click to show or hide this section"
      set the script of tObj to xt7aTmCall("mouseUp", "xt7aTmFold", quote & toLower(tKey) & quote)
      create graphic ("xt7aTmChev" & tKey) in tGroup
      set the style of it to "line"
      set the lineSize of it to 2
      set the antialiased of it to true
      set the script of it to xt7aTmCall("mouseUp", "xt7aTmFold", quote & toLower(tKey) & quote)
   end repeat
   put xt7aTmCaption("xt7aTmFooter", "Drag onto a card, or double-click", tGroup) into tObj
   set the textStyle of tObj to "plain"
   -- the list: a group of its own that scrolls when the screen is short
   create group kTmList in tGroup
   put it into tList
   set the margins of tList to 0
   set the showBorder of tList to false
   set the vScrollbar of tList to false
   -- the mouse's wheel scrolls it (the engine sends the wheel as keys)
   set the script of tList to "on rawKeyDown pKey" & cr & \
         "   if pKey is 65308 or pKey is 65309 then hide graphic " & quote & "xt7aTmHover" & quote & " of me" & cr & \
         "   if pKey is 65308 then set the vScroll of me to the vScroll of me + 40" & cr & \
         "   else if pKey is 65309 then set the vScroll of me to max(0, the vScroll of me - 40)" & cr & \
         "   else pass rawKeyDown" & cr & "end rawKeyDown"
   -- the row under the mouse
   create graphic "xt7aTmHover" in tList
   set the style of it to "roundrect"
   set the roundRadius of it to 8
   set the lineSize of it to 0
   set the opaque of it to true
   set the visible of it to false
   -- a row for each control: its picture, and over it a button that is
   -- the palette's own for that control by name and custom properties
   set the lineDelimiter to "|"
   set the itemDelimiter to comma
   put 0 into tN
   repeat for each line tLine in kTmControls
      put item 1 of tLine into tId
      if there is no button id tId of pCard then next repeat
      add 1 to tN
      put the long id of button id tId of pCard into tClassic
      create button ("xt7aTmIcon" & tN) in tList
      put it into tIcon
      set the showName of tIcon to false
      xt7aTmPlain tIcon
      set the autoHilite of tIcon to false
      set the icon of tIcon to the icon of tClassic
      set the cXt7aRow of tIcon to tN
      set the toolTip of tIcon to the toolTip of tClassic
      set the script of tIcon to xt7aTmForwardScript()
      create button (the short name of tClassic) in tList
      put it into tRow
      put the customProperties of tClassic into tProps
      set the customProperties of tRow to tProps
      set the cXt7aRow of tRow to tN
      set the cXt7aClassic of tRow to tId
      set the label of tRow to item 2 of tLine
      set the toolTip of tRow to the toolTip of tClassic
      set the style of tRow to "transparent"
      xt7aTmPlain tRow
      set the autoHilite of tRow to false
      set the textAlign of tRow to "left"
      set the script of tRow to xt7aTmRowScript()
      set the cXt7aRowId of tIcon to the short id of tRow
   end repeat
   set the lineDelimiter to return
   set the cXt7aRows of tGroup to tN
end xt7aTmBuild

-- A row's button: the mouse shows where it is, and a press goes on to the
-- card's script as on the palette's own buttons
private function xt7aTmRowScript
   return "on mouseEnter" & cr & "   dispatch " & quote & "xt7aTmHover" & quote & " to stack " & quote & "xt7aToolbar" & quote & " with the long id of me" & cr & "end mouseEnter" & cr & \
         "on mouseLeave" & cr & "   dispatch " & quote & "xt7aTmHover" & quote & " to stack " & quote & "xt7aToolbar" & quote & cr & "end mouseLeave"
end xt7aTmRowScript

-- A row's picture: everything the mouse does goes to the row's button
private function xt7aTmForwardScript
   local tScript, tMsg
   repeat for each item tMsg in "mouseDown,mouseUp,mouseDoubleUp,mouseEnter,mouseLeave,mouseRelease"
      put "on" && tMsg & cr & "   send " & quote & tMsg & quote & \
            " to button id (the cXt7aRowId of me) of the owner of me" & cr & "end" && tMsg & cr after tScript
   end repeat
   return tScript
end xt7aTmForwardScript

command xt7aTmHover pRow
   local tList, tRect
   if there is no stack kToolsStack then exit xt7aTmHover
   if there is no group kTmList of card 1 of stack kToolsStack then exit xt7aTmHover
   put the long id of group kTmList of card 1 of stack kToolsStack into tList
   if pRow is empty then
      set the visible of graphic "xt7aTmHover" of tList to false
      exit xt7aTmHover
   end if
   put the rect of pRow into tRect
   if xt7aTmLayoutMode() is not "icons" then put item 1 of tRect - 4 into item 1 of tRect
   set the rect of graphic "xt7aTmHover" of tList to tRect
   set the visible of graphic "xt7aTmHover" of tList to true
end xt7aTmHover

-- Run or Edit, as the palette's own buttons choose them
command xt7aTmPick pWhich
   if pWhich is "Run" then
      choose browse tool
   else
      choose pointer tool
   end if
   xt7aTmShowTool
end xt7aTmPick

-- The three dots: the settings, each that is on ticked
command xt7aTmMenu
   local tGroup, tText, tItem, tLine
   if there is no stack kToolsStack then exit xt7aTmMenu
   put the long id of group kTmGroup of card 1 of stack kToolsStack into tGroup
   set the itemDelimiter to "|"
   repeat for each item tItem in kTmMenuText
      put tItem into tLine
      switch tItem
         case "List"
            if xt7aTmLayoutMode() is "list" then put "!c" before tLine
            break
         case "Two columns"
            if xt7aTmLayoutMode() is "columns" then put "!c" before tLine
            break
         case "Icons only"
            if xt7aTmLayoutMode() is "icons" then put "!c" before tLine
            break
         case "Small text"
         case "Medium text"
         case "Large text"
            if toLower(word 1 of tItem) is xt7aTmSetting(kTmTextPref, kTmTexts, "medium") then put "!c" before tLine
            if xt7aTmLayoutMode() is "icons" then put "(" before tLine
            break
         case "Show the controls"
            if not xt7aTmFolded("controls") then put "!c" before tLine
            break
         case "Show the shapes and paint tools"
            if not xt7aTmFolded("shapes") then put "!c" before tLine
            break
      end switch
      put tLine & return after tText
   end repeat
   set the itemDelimiter to comma
   set the text of button "xt7aTmMoreMenu" of tGroup to tText
   popup button "xt7aTmMoreMenu" of tGroup at the bottomLeft of button "xt7aTmMore" of tGroup
end xt7aTmMenu

command xt7aTmMenuPicked pItem
   switch pItem
      case "List"
         xt7aTmSetSetting kTmLayoutPref, "list"
         break
      case "Two columns"
         xt7aTmSetSetting kTmLayoutPref, "columns"
         break
      case "Icons only"
         xt7aTmSetSetting kTmLayoutPref, "icons"
         break
      case "Small text"
      case "Medium text"
      case "Large text"
         xt7aTmSetSetting kTmTextPref, toLower(word 1 of pItem)
         break
      case "Show the controls"
         xt7aTmFold "controls"
         exit xt7aTmMenuPicked
      case "Show the shapes and paint tools"
         xt7aTmFold "shapes"
         exit xt7aTmMenuPicked
   end switch
   xt7aToolsModern
end xt7aTmMenuPicked

-- Folds the section pKey away, or back
command xt7aTmFold pKey
   local tFolded, tOffset
   put xt7aTmSetting(kTmFoldPref, empty, empty) into tFolded
   put itemOffset(pKey, tFolded) into tOffset
   if tOffset > 0 then
      delete item tOffset of tFolded
   else
      if tFolded is empty then
         put pKey into tFolded
      else
         put comma & pKey after tFolded
      end if
   end if
   xt7aTmSetSetting kTmFoldPref, tFolded
   xt7aToolsModern
end xt7aTmFold

command xt7aTmFiltered
   if there is no stack kToolsStack then exit xt7aTmFiltered
   put the text of field "xt7aTmFilter" of group kTmGroup of card 1 of stack kToolsStack into sTmFilter
   lock screen
   lock messages
   xt7aTmLayout the long id of card 1 of stack kToolsStack
   unlock messages
   unlock screen
end xt7aTmFiltered

-- A chevron in pRect: pointing down when its section is open, right when
-- it is folded
private command xt7aTmChevron pGraphic, pFolded, pColour
   local tX, tY
   put item 1 of the loc of pGraphic into tX
   put item 2 of the loc of pGraphic into tY
   if pFolded then
      set the points of pGraphic to (tX - 2) & comma & (tY - 4) & return & (tX + 2) & comma & tY & return & (tX - 2) & comma & (tY + 4)
   else
      set the points of pGraphic to (tX - 4) & comma & (tY - 2) & return & tX & comma & (tY + 2) & return & (tX + 4) & comma & (tY - 2)
   end if
   set the foregroundColor of pGraphic to pColour
end xt7aTmChevron

-- A section's name and chevron, from pY; returns where what follows starts
private function xt7aTmSection pGroup, pKey, pY, pA
   local tField, tChev
   put the long id of field ("xt7aTmCaption" & pKey) of pGroup into tField
   put the long id of graphic ("xt7aTmChev" & pKey) of pGroup into tChev
   set the visible of tField to true
   set the visible of tChev to true
   set the rect of tChev to kTmPad - 2, pY + 3, kTmPad + 8, pY + 15
   xt7aTmChevron tChev, xt7aTmFolded(toLower(pKey)), pA["quiet"]
   set the rect of tField to kTmPad + 8, pY, xt7aTmWidth() - kTmPad, pY + 18
   set the foregroundColor of tField to pA["quiet"]
   return pY + 22
end xt7aTmSection

-- Lays the palette out: everything of revTools' own out of sight but the
-- paint and draw tools, then the head, the filter, the controls the
-- filter lets through (as a list, in two columns, or as pictures alone),
-- the shapes, a word on how to use them, and the window around it all
private command xt7aTmLayout pCard
   local tGroup, tList, tStack, tA, tY, tN, tRow, tIcon, tShown, tColW, tX, tPaint, tRect, tLabel
   local tWidth, tMode, tSize, tRowH, tCols, tListTop, tListH, tScroll, tAvail, tScreen, tRest, tFoot
   local tFootLines, tFootH
   put the long id of group kTmGroup of pCard into tGroup
   put the long id of group kTmList of tGroup into tList
   put the long id of the owner of pCard into tStack
   put sTmColours into tA
   put xt7aTmWidth() into tWidth
   put xt7aTmLayoutMode() into tMode
   put xt7aTmTextSize() into tSize
   put tSize + 19 into tRowH
   -- revTools' own controls (and where its scripts put them back to)
   repeat with i = 1 to the number of controls of pCard
      if the long id of the owner of control i of pCard is not pCard then next repeat
      if the short name of control i of pCard is among the items of kTmKeep then next repeat
      if the long id of control i of pCard is tGroup then next repeat
      if the left of control i of pCard > -1000 then set the left of control i of pCard to the left of control i of pCard - 2000
      if the cVisibleLoc of control i of pCard is a point then set the cVisibleLoc of control i of pCard to -2000,-2000
   end repeat
   -- the head: Run and Edit, and the three dots
   set the rect of graphic "xt7aTmHead" of tGroup to 0, 0, tWidth, kTmHead
   set the backgroundColor of graphic "xt7aTmHead" of tGroup to tA["head"]
   set the rect of graphic "xt7aTmHeadLine" of tGroup to 0, kTmHead - 1, tWidth, kTmHead
   set the backgroundColor of graphic "xt7aTmHeadLine" of tGroup to tA["headLine"]
   set the rect of graphic "xt7aTmPill" of tGroup to kTmPad, 9, kTmPad + 136, kTmHead - 9
   set the backgroundColor of graphic "xt7aTmPill" of tGroup to tA["pillOff"]
   set the rect of button "xt7aTmRun" of tGroup to kTmPad + 3, 12, kTmPad + 66, kTmHead - 12
   set the rect of button "xt7aTmEdit" of tGroup to kTmPad + 70, 12, kTmPad + 133, kTmHead - 12
   set the margins of button "xt7aTmRun" of tGroup to "22,0,4,0"
   set the margins of button "xt7aTmEdit" of tGroup to "22,0,4,0"
   put kTmPad + 13 into tX
   put kTmHead div 2 into tY
   set the points of graphic "xt7aTmRunMark" of tGroup to tX - 3 & comma & tY - 5 & return & tX + 5 & comma & tY & return & tX - 3 & comma & tY + 5 & return & tX - 3 & comma & tY - 5
   put kTmPad + 80 into tX
   set the points of graphic "xt7aTmEditMark" of tGroup to tX - 3 & comma & tY - 6 & return & tX + 5 & comma & tY + 1 & return & tX + 1 & comma & tY + 2 & return & tX + 3 & comma & tY + 6 & return & tX + 1 & comma & tY + 7 & return & tX - 1 & comma & tY + 3 & return & tX - 3 & comma & tY + 5 & return & tX - 3 & comma & tY - 6
   set the rect of button "xt7aTmMore" of tGroup to tWidth - kTmPad - 30, 10, tWidth - kTmPad, kTmHead - 10
   set the textColor of button "xt7aTmMore" of tGroup to tA["headText"]
   -- the filter
   put kTmHead + 10 into tY
   set the rect of field "xt7aTmFilter" of tGroup to kTmPad, tY, tWidth - kTmPad, tY + 26
   set the textSize of field "xt7aTmFilter" of tGroup to 12
   set the margins of field "xt7aTmFilter" of tGroup to "24,3,4,2"
   set the backgroundColor of field "xt7aTmFilter" of tGroup to tA["field"]
   set the borderColor of field "xt7aTmFilter" of tGroup to tA["border"]
   set the foregroundColor of field "xt7aTmFilter" of tGroup to tA["text"]
   set the rect of graphic "xt7aTmLens" of tGroup to kTmPad + 8, tY + 7, kTmPad + 17, tY + 16
   set the foregroundColor of graphic "xt7aTmLens" of tGroup to tA["quiet"]
   set the points of graphic "xt7aTmLensHandle" of tGroup to kTmPad + 16 & comma & tY + 15 & return & kTmPad + 20 & comma & tY + 19
   set the foregroundColor of graphic "xt7aTmLensHandle" of tGroup to tA["quiet"]
   set the rect of field "xt7aTmFilterHint" of tGroup to kTmPad + 22, tY + 2, tWidth - kTmPad - 2, tY + 24
   set the textSize of field "xt7aTmFilterHint" of tGroup to 12
   set the foregroundColor of field "xt7aTmFilterHint" of tGroup to tA["quiet"]
   set the visible of field "xt7aTmFilterHint" of tGroup to (sTmFilter is empty)
   put tY + 36 into tY
   -- the controls
   put xt7aTmSection(tGroup, "Controls", tY, tA) into tListTop
   put tListTop into tY
   put the vScroll of tList into tScroll
   set the vScroll of tList to 0
   set the lockLoc of tList to false
   if tMode is "columns" then
      put 2 into tCols
      put (tWidth - 2 * kTmPad) div 2 into tColW
   else if tMode is "icons" then
      put (tWidth - 2 * kTmPad) div kTmCell into tCols
      put kTmCell into tColW
      put kTmCell - 4 into tRowH
   else
      put 1 into tCols
      put tWidth - 2 * kTmPad into tColW
   end if
   put 0 into tShown
   put the cXt7aRows of tGroup into tN
   repeat with i = 1 to tN
      put the long id of button ("xt7aTmIcon" & i) of tList into tIcon
      put the long id of button id (the cXt7aRowId of tIcon) of tList into tRow
      put the label of tRow into tLabel
      if xt7aTmFolded("controls") or \
            (sTmFilter is not empty and not (tLabel contains sTmFilter or the toolTip of tRow contains sTmFilter)) then
         set the visible of tIcon to false
         set the visible of tRow to false
         next repeat
      end if
      put kTmPad + (tShown mod tCols) * tColW into tX
      put tListTop + (tShown div tCols) * tRowH into tY
      set the visible of tIcon to true
      set the visible of tRow to true
      set the rect of tRow to tX, tY, tX + tColW, tY + tRowH
      set the textColor of tRow to tA["text"]
      set the textSize of tRow to tSize
      if tMode is "icons" then
         set the showName of tRow to false
         set the rect of tIcon to tX + 2, tY + 2, tX + tColW - 2, tY + tRowH - 2
      else
         set the showName of tRow to true
         set the margins of tRow to kTmIconSlot + 6 & ",0,4,0"
         set the rect of tIcon to tX + 2, tY + 2, tX + kTmIconSlot + 2, tY + tRowH - 2
      end if
      add 1 to tShown
   end repeat
   set the backgroundColor of graphic "xt7aTmHover" of tList to tA["hover"]
   set the visible of graphic "xt7aTmHover" of tList to false
   put tListTop + ((tShown + tCols - 1) div tCols) * tRowH into tY
   if tShown is 0 then put tListTop + 4 into tY
   put tY - tListTop into tListH
   -- what comes after the list, to see whether the screen has room for it all
   put the long id of group kTmPaint of pCard into tPaint
   put 34 into tRest
   if sTmFilter is empty or "shapes and paint" contains sTmFilter then
      add 30 to tRest
      if not xt7aTmFolded("shapes") then add the height of tPaint + 4 to tRest
   end if
   put the working screenRect into tScreen
   put item 4 of tScreen - max(item 2 of tScreen, the top of tStack) - 8 into tAvail
   if tListTop + tListH + tRest > tAvail then
      put max(3 * tRowH, tAvail - tListTop - tRest) into tListH
   end if
   set the rect of tList to 0, tListTop, tWidth, tListTop + max(tListH, 1)
   set the lockLoc of tList to true
   set the vScrollbar of tList to (tY - tListTop > tListH)
   if the vScrollbar of tList then set the scrollbarWidth of tList to 12
   set the vScroll of tList to tScroll
   set the visible of tList to (tShown > 0)
   put tListTop + tListH + 8 into tY
   -- the shapes and paint tools: revTools' own group, while the filter is
   -- empty (or asks for them)
   if sTmFilter is empty or "shapes and paint" contains sTmFilter then
      put xt7aTmSection(tGroup, "Shapes", tY, tA) into tY
      if xt7aTmFolded("shapes") then
         set the loc of tPaint to -2000, -2000
      else
         set the topLeft of tPaint to kTmPad, tY
         set the cOnScreenLoc of tPaint to the loc of tPaint
         put the bottom of tPaint + 4 into tY
      end if
   else
      set the visible of field "xt7aTmCaptionShapes" of tGroup to false
      set the visible of graphic "xt7aTmChevShapes" of tGroup to false
      set the loc of tPaint to -2000, -2000
   end if
   -- how to use them
   put the long id of field "xt7aTmFooter" of tGroup into tFoot
   set the rect of tFoot to kTmPad - 4, tY + 4, tWidth - kTmPad, tY + 22
   -- one line where it fits; where the palette is narrow (icons only) or
   -- the system's font wide, it wraps, and the field grows a line for each
   -- line more rather than cut the words off
   put the number of lines of the formattedText of tFoot into tFootLines
   put 18 into tFootH
   if tFootLines > 1 then
      add (tFootLines - 1) * round((the formattedHeight of tFoot - the topMargin of tFoot - the bottomMargin of tFoot) / tFootLines) to tFootH
      set the rect of tFoot to kTmPad - 4, tY + 4, tWidth - kTmPad, tY + 4 + tFootH
   end if
   set the foregroundColor of tFoot to tA["quiet"]
   put tY + tFootH + 10 into tY
   -- over the palette's new window, and so is its marker of the tool chosen
   set the layer of tPaint to the number of controls of pCard
   if there is a button "toolsHighlight" of pCard then set the layer of button "toolsHighlight" of pCard to the number of controls of pCard
   -- the window
   set the rect of graphic "xt7aTmBody" of tGroup to 0, 0, tWidth, tY
   set the backgroundColor of graphic "xt7aTmBody" of tGroup to tA["body"]
   set the cXt7aModernLoc of tGroup to the loc of tPaint
   put the rect of tStack into tRect
   -- the palette is wider than the classic one it replaces: keep it on
   -- the screen it was on, sliding it left (or up) rather than off the edge
   if item 1 of tRect < item 3 of tScreen and item 1 of tRect + tWidth > item 3 of tScreen then put max(item 1 of tScreen, item 3 of tScreen - tWidth) into item 1 of tRect
   if item 2 of tRect < item 4 of tScreen and item 2 of tRect + tY > item 4 of tScreen then put max(item 2 of tScreen, item 4 of tScreen - tY) into item 2 of tRect
   set the rect of tStack to item 1 of tRect, item 2 of tRect, item 1 of tRect + tWidth, item 2 of tRect + tY
   xt7aTmShowTool
end xt7aTmLayout

-- Run or Edit lit, as the tool is
private command xt7aTmShowTool
   local tGroup, tA, tOn, tOff
   if there is no stack kToolsStack then exit xt7aTmShowTool
   if there is no group kTmGroup of card 1 of stack kToolsStack then exit xt7aTmShowTool
   put the long id of group kTmGroup of card 1 of stack kToolsStack into tGroup
   put sTmColours into tA
   if the tool is "browse tool" then
      put "Run" into tOn
      put "Edit" into tOff
   else
      put "Edit" into tOn
      put "Run" into tOff
   end if
   if the backgroundColor of button ("xt7aTm" & tOn) of tGroup is tA["pillOn"] and \
         the backgroundColor of button ("xt7aTm" & tOff) of tGroup is tA["pillOff"] then exit xt7aTmShowTool
   lock screen
   set the backgroundColor of button ("xt7aTm" & tOn) of tGroup to tA["pillOn"]
   set the textColor of button ("xt7aTm" & tOn) of tGroup to "255,255,255"
   set the backgroundColor of graphic ("xt7aTm" & tOn & "Mark") of tGroup to "255,255,255"
   set the backgroundColor of button ("xt7aTm" & tOff) of tGroup to tA["pillOff"]
   set the textColor of button ("xt7aTm" & tOff) of tGroup to tA["pillText"]
   set the backgroundColor of graphic ("xt7aTm" & tOff & "Mark") of tGroup to tA["pillText"]
   repeat for each item tKey in "Run,Edit"
      set the opaque of button ("xt7aTm" & tKey) of tGroup to true
      set the borderColor of button ("xt7aTm" & tKey) of tGroup to the backgroundColor of button ("xt7aTm" & tKey) of tGroup
      relayer graphic ("xt7aTm" & tKey & "Mark") of tGroup after button ("xt7aTm" & tKey) of tGroup
   end repeat
   unlock screen
end xt7aTmShowTool

-- Every quarter second while the palette is open: Run or Edit lit as the
-- tool is, and the layout back if revTools' scripts moved its groups. One
-- chain of these at a time (sTmTicking); it ends when the palette closes
command xt7aTmTick
   local tGroup
   if not xt7aModern() or there is no stack kToolsStack or kToolsStack is not among the lines of the openStacks \
         or there is no group kTmGroup of card 1 of stack kToolsStack then
      put false into sTmTicking
      exit xt7aTmTick
   end if
   put the long id of group kTmGroup of card 1 of stack kToolsStack into tGroup
   lock messages
   xt7aTmShowTool
   if (sTmFilter is empty) and the loc of group kTmPaint of card 1 of stack kToolsStack is not the cXt7aModernLoc of tGroup then
      lock screen
      xt7aTmLayout the long id of card 1 of stack kToolsStack
      unlock screen
   end if
   unlock messages
   send "xt7aTmTick" to me in 250 milliseconds
end xt7aTmTick
