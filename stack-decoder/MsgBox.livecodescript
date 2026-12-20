script "MsgBoxTool"
-- ============================================================
-- MsgBox — a self-contained single-line and multi-line
-- message box stack for OXT.
--
-- No behaviors, no IDE hooks, no dependencies on the rest of
-- the IDE. Open this file in the IDE and it builds its own UI.
--
-- Usage:
--   Single-line: type a command, press Return/Enter to run it.
--   Multi-line:  check the "Multi-line" checkbox, type several
--                lines, then press Return on the last line to
--                run everything. Shift-Return inserts a newline.
--   "Run" button: runs the current input field contents.
--   "Clear" button: clears the output area.
-- ============================================================

on openStack
  buildUI
end openStack

-- ============================================================
-- Build the UI from scratch. All controls are created in code
-- so the stack file stays pure-script and portable.
-- ============================================================

command buildUI
  -- Stack appearance
  set the name of this stack to "MsgBox"
  set the rect of this stack to 200,200,690,560
  set the resizable of this stack to true
  set the minWidth of this stack to 360
  set the minHeight of this stack to 200

  -- Delete any pre-existing controls (idempotent rebuild)
  repeat with i = the number of controls of this card down to 1
    delete control i
  end repeat

  -- --- Single-line input field ---
  create field
  set the name of it to "singleField"
  set the rect of it to 10,10,470,32
  set the textFont of it to "Monaco"
  set the textSize of it to 13
  set the lockText of it to false
  set the showBorder of it to true
  set the tabGroup of it to 1
  set the script of it to ¬
    "on returnInField" & return & ¬
    "  dispatchMessage the text of me" & return & ¬
    "end returnInField" & return & ¬
    "on enterInField" & return & ¬
    "  dispatchMessage the text of me" & return & ¬
    "end enterInField"

  -- --- Multi-line input field (hidden by default) ---
  create field
  set the name of it to "multiField"
  set the rect of it to 10,10,470,180
  set the textFont of it to "Monaco"
  set the textSize of it to 13
  set the lockText of it to false
  set the showBorder of it to true
  set the vScrollbar of it to true
  set the tabGroup of it to 2
  set the visible of it to false
  set the script of it to ¬
    "on returnInField" & return & ¬
    "  if the shiftKey is down then" & return & ¬
    "    put return after the text of me" & return & ¬
    "    select after the text of me" & return & ¬
    "  else" & return & ¬
    "    dispatchMessage the text of me" & return & ¬
    "  end if" & return & ¬
    "end returnInField"

  -- --- Multi-line toggle checkbox ---
  create button
  set the name of it to "modeToggle"
  set the style of it to "checkbox"
  set the label of it to "Multi-line"
  set the rect of it to 10,38,140,58
  set the script of it to ¬
    "on mouseUp" & return & ¬
    "  toggleMode" & return & ¬
    "end mouseUp"

  -- --- Run button ---
  create button
  set the name of it to "runBtn"
  set the style of it to "roundRect"
  set the label of it to "Run"
  set the rect of it to 340,38,400,58
  set the script of it to ¬
    "on mouseUp" & return & ¬
    "  runCurrent" & return & ¬
    "end mouseUp"

  -- --- Clear button ---
  create button
  set the name of it to "clearBtn"
  set the style of it to "roundRect"
  set the label of it to "Clear"
  set the rect of it to 410,38,470,58
  set the script of it to ¬
    "on mouseUp" & return & ¬
    "  put empty into field " & QUOTE & "output" & QUOTE & return & ¬
    "end mouseUp"

  -- --- Output field ---
  create field
  set the name of it to "output"
  set the rect of it to 10,65,470,350
  set the textFont of it to "Monaco"
  set the textSize of it to 12
  set the lockText of it to true
  set the showBorder of it to true
  set the vScrollbar of it to true

  -- Start in single-line mode
  set the cMode of this stack to "single"
  focus on field "singleField"
end buildUI

-- ============================================================
-- Mode toggle: switch between single-line and multi-line.
-- ============================================================

command toggleMode
  if the cMode of this stack is "single" then
    set the cMode of this stack to "multi"
    set the visible of field "singleField" to false
    set the visible of field "multiField" to true
    set the rect of field "output" to 10,190,470,350
    set the hilited of button "modeToggle" to true
    focus on field "multiField"
  else
    set the cMode of this stack to "single"
    set the visible of field "multiField" to false
    set the visible of field "singleField" to true
    set the rect of field "output" to 10,65,470,350
    set the hilited of button "modeToggle" to false
    focus on field "singleField"
  end if
end toggleMode

-- ============================================================
-- Run the contents of whichever input field is active.
-- ============================================================

command runCurrent
  if the cMode of this stack is "single" then
    dispatchMessage the text of field "singleField"
  else
    dispatchMessage the text of field "multiField"
  end if
end runCurrent

-- ============================================================
-- Core: evaluate the user's input and show the result.
--
-- Preprocesses the code line-by-line: any bare "put <expr>"
-- (no into/after/before/to) gets redirected to our output field
-- so it doesn't go to the IDE's built-in message box. This works
-- for both single-line and multi-line input, including bare puts
-- inside repeat loops or if blocks.
--
-- If "do" fails because the input is a bare expression (not a
-- statement), falls back to value().
-- ============================================================

command dispatchMessage pCode
  local tResult, tErr, tModifiedCode, tLine

  if pCode is empty then
    exit dispatchMessage
  end if

  -- Preprocess: redirect bare "put" lines to our output field
  put empty into tModifiedCode
  repeat for each line tLine in pCode
    if word 1 of tLine is "put" and " into " is not in tLine and " after " is not in tLine and " before " is not in tLine and " to " is not in tLine then
      put tLine & " & return after field " & QUOTE & "output" & QUOTE & " of this card" & return after tModifiedCode
    else
      put tLine & return after tModifiedCode
    end if
  end repeat

  try
    do tModifiedCode
    put the result into tResult
    if tResult is not empty then
      put tResult & return after field "output"
    end if
  catch tErr
    -- Might be a bare expression, try value()
    try
      put value(pCode) into tResult
      if tResult is not empty then
        put tResult & return after field "output"
      end if
    catch tErr2
      put "Error: " & tErr & return after field "output"
    end try
  end try

  -- Auto-scroll the output to the bottom
  set the vScroll of field "output" to (the formattedHeight of field "output") - (the height of field "output")
end dispatchMessage

-- ============================================================
-- Handle stack resize: keep controls anchored to edges.
-- ============================================================

on resizeStack pNewWidth, pNewHeight
  if there is a field "output" of this card then
    set the rect of field "singleField" to 10,10,pNewWidth - 10,32
    set the rect of field "multiField" to 10,10,pNewWidth - 10,pNewHeight - 130
    set the rect of button "runBtn" to pNewWidth - 150,38,pNewWidth - 90,58
    set the rect of button "clearBtn" to pNewWidth - 80,38,pNewWidth - 10,58
    if the cMode of this stack is "single" then
      set the rect of field "output" to 10,65,pNewWidth - 10,pNewHeight - 10
    else
      set the rect of field "output" to 10,pNewHeight - 110,pNewWidth - 10,pNewHeight - 10
    end if
  end if
end resizeStack
