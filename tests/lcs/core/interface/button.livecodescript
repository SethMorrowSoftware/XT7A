script "CoreInterfaceButton"
/*
Copyright (C) 2015 LiveCode Ltd.

This file is part of LiveCode.

LiveCode is free software; you can redistribute it and/or modify it under
the terms of the GNU General Public License v3 as published by the Free
Software Foundation.

LiveCode is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or
FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
for more details.

You should have received a copy of the GNU General Public License
along with LiveCode.  If not see <http://www.gnu.org/licenses/>.  */


on TestInterface92
   
   create stack "Test"
   set the defaultstack to "Test"
   
   create button "SelTest"
   
   set the style of button "SelTest" to "menu"
   
   set the menuMode of button "SelTest" to "Option"
   
   set the text of button "SelTest" to "bar" & CR & "foo"
   
   select line 2 of button "SelTest"
   
   TestAssert "test", the label of button "SelTest" is "foo"
end TestInterface92

on TestXT7AMenuHistoryZeroOptOut
   create stack "Test"
   set the defaultstack to "Test"

   create button "TabTest"
   set the style of button "TabTest" to "menu"
   set the menuMode of button "TabTest" to "tabbed"
   set the text of button "TabTest" to "one" & CR & "two" & CR & "three"

   set the menuHistory of button "TabTest" to 0
   TestAssert "menuHistory 0 clamps to 1 without opt-in", the menuHistory of button "TabTest" is 1
end TestXT7AMenuHistoryZeroOptOut

on TestXT7AMenuHistoryZeroOptIn
   create stack "Test"
   set the defaultstack to "Test"

   create button "TabTest"
   set the style of button "TabTest" to "menu"
   set the menuMode of button "TabTest" to "tabbed"
   set the text of button "TabTest" to "one" & CR & "two" & CR & "three"

   set the xt7aAllowMenuHistoryZero of button "TabTest" to true
   set the menuHistory of button "TabTest" to 0
   TestAssert "menuHistory 0 allowed with opt-in", the menuHistory of button "TabTest" is 0

   set the menuHistory of button "TabTest" to 2
   TestAssert "menuHistory 2 still works with opt-in", the menuHistory of button "TabTest" is 2

   set the menuHistory of button "TabTest" to 0
   TestAssert "menuHistory back to 0 with opt-in", the menuHistory of button "TabTest" is 0
end TestXT7AMenuHistoryZeroOptIn

on TestXT7AMenuHistoryZeroToggle
   create stack "Test"
   set the defaultstack to "Test"

   create button "TabTest"
   set the style of button "TabTest" to "menu"
   set the menuMode of button "TabTest" to "tabbed"
   set the text of button "TabTest" to "one" & CR & "two" & CR & "three"

   set the xt7aAllowMenuHistoryZero of button "TabTest" to true
   set the menuHistory of button "TabTest" to 0
   TestAssert "menuHistory 0 allowed while opted in", the menuHistory of button "TabTest" is 0

   set the xt7aAllowMenuHistoryZero of button "TabTest" to false
   set the menuHistory of button "TabTest" to 0
   TestAssert "menuHistory 0 clamps after opt-out", the menuHistory of button "TabTest" is 1
end TestXT7AMenuHistoryZeroToggle

on TestXT7AMenuHistoryZeroLeavesOtherButtonsAlone
   create stack "Test"
   set the defaultstack to "Test"

   -- a tabbed button that has not opted in never reads 0, whatever is set
   create button "TabTest"
   set the style of button "TabTest" to "menu"
   set the menuMode of button "TabTest" to "tabbed"
   set the text of button "TabTest" to "one" & CR & "two" & CR & "three"
   set the menuHistory of button "TabTest" to -1
   TestAssert "a negative menuHistory clamps to 1", the menuHistory of button "TabTest" is 1
   set the menuHistory of button "TabTest" to 9
   TestAssert "a menuHistory past the last tab clamps to it", the menuHistory of button "TabTest" is 3

   -- the property opts in tabbed buttons only: an option menu with it set
   -- keeps the clamp to 1
   create button "OptionTest"
   set the style of button "OptionTest" to "menu"
   set the menuMode of button "OptionTest" to "option"
   set the text of button "OptionTest" to "one" & CR & "two"
   set the xt7aAllowMenuHistoryZero of button "OptionTest" to true
   set the menuHistory of button "OptionTest" to 0
   TestAssert "an option menu keeps menuHistory 1", the menuHistory of button "OptionTest" is 1

   -- and a value that is not true does not opt in
   set the xt7aAllowMenuHistoryZero of button "TabTest" to "yes"
   set the menuHistory of button "TabTest" to 0
   TestAssert "a value that is not true does not opt in", the menuHistory of button "TabTest" is 1
end TestXT7AMenuHistoryZeroLeavesOtherButtonsAlone

on TestXT7AMenuHistoryZeroSendsNoMenuPick
   create stack "Test"
   set the defaultstack to "Test"

   create button "TabTest"
   set the style of button "TabTest" to "menu"
   set the menuMode of button "TabTest" to "tabbed"
   set the text of button "TabTest" to "one" & CR & "two" & CR & "three"
   set the xt7aAllowMenuHistoryZero of button "TabTest" to true
   set the script of button "TabTest" to "on menuPick pNew, pOld" & CR & \
         "set the cPicks of me to the cPicks of me & pNew & comma & pOld & numToChar(59)" & CR & \
         "end menuPick"

   -- (setting the menuHistory while it was 0 crashed the engine once)
   set the menuHistory of button "TabTest" to 2
   set the menuHistory of button "TabTest" to 0
   set the menuHistory of button "TabTest" to 3
   set the menuHistory of button "TabTest" to 0
   set the menuHistory of button "TabTest" to 0
   TestAssert "leaving 0 sends menuPick with an empty old tab, going to 0 sends none", \
         the cPicks of button "TabTest" is "two,one;three,;"
end TestXT7AMenuHistoryZeroSendsNoMenuPick

// Test all button-specific properties.
