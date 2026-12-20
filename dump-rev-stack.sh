#!/bin/bash
###############################################################################
# dump-rev-stack.sh
#
# Dump the scripts from a LiveCode .rev (or .livecode) stack file to a text file.
#
# This tool uses the LiveCode engine in headless (-ui) mode to load a stack
# file and extract all scripts (stack script, card scripts, object scripts)
# into a human-readable text file.
#
# Usage:
#   bash dump-rev-stack.sh <input.rev> [output.txt]
#
# If no output file is specified, the output is written to <input>.scripts.txt
#
# Example:
#   bash dump-rev-stack.sh MyStack.rev MyStack_scripts.txt
###############################################################################

set -eu

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Check arguments
if [ $# -lt 1 ]; then
    echo "Usage: bash dump-rev-stack.sh <input.rev> [output.txt]"
    echo ""
    echo "  input.rev    - The LiveCode stack file to dump scripts from"
    echo "  output.txt   - Output text file (default: <input>.scripts.txt)"
    exit 1
fi

INPUT_STACK="$1"
if [ ! -f "$INPUT_STACK" ]; then
    echo "ERROR: Input stack file not found: $INPUT_STACK"
    exit 1
fi

# Resolve to absolute path
INPUT_STACK="$(cd "$(dirname "$INPUT_STACK")" && pwd)/$(basename "$INPUT_STACK")"

# Output file
if [ $# -ge 2 ]; then
    OUTPUT_FILE="$2"
else
    OUTPUT_FILE="${INPUT_STACK%.*}.scripts.txt"
fi

# Resolve to absolute path
OUTPUT_FILE="$(cd "$(dirname "$OUTPUT_FILE")" 2>/dev/null && pwd)/$(basename "$OUTPUT_FILE")" 2>/dev/null || \
    OUTPUT_FILE="$(pwd)/$(basename "$OUTPUT_FILE")"

# ---------------------------------------------------------------------------
# Find the LiveCode engine
# ---------------------------------------------------------------------------
# Try several possible engine locations
ENGINE=""

# 1. Check for x86_64 build (Release)
for candidate in \
    "${SCRIPT_DIR}/_build/mac/Release/xt7a.app/Contents/MacOS/xt7a" \
    "${SCRIPT_DIR}/_build/mac-arm64/Release/xt7a.app/Contents/MacOS/xt7a" \
    "${SCRIPT_DIR}/_build/linux-x86_64/livecode/out/Release/xt7a" \
    "${SCRIPT_DIR}/_build/linux-x86/livecode/out/Release/xt7a"
do
    if [ -f "$candidate" ]; then
        ENGINE="$candidate"
        break
    fi
done

# 2. Check for Debug builds
if [ -z "$ENGINE" ]; then
    for candidate in \
        "${SCRIPT_DIR}/_build/mac/Debug/xt7a.app/Contents/MacOS/xt7a" \
        "${SCRIPT_DIR}/_build/mac-arm64/Debug/xt7a.app/Contents/MacOS/xt7a" \
        "${SCRIPT_DIR}/_build/linux-x86_64/livecode/out/Debug/xt7a" \
        "${SCRIPT_DIR}/_build/linux-x86/livecode/out/Debug/xt7a"
    do
        if [ -f "$candidate" ]; then
            ENGINE="$candidate"
            break
        fi
    done
fi

# 3. Check for the standalone engine in Runtime
if [ -z "$ENGINE" ]; then
    for candidate in \
        "${SCRIPT_DIR}/ide/Tools/Runtime/Mac OS X/x86-32/Standalone.app/Contents/MacOS/Standalone-Community" \
        "${SCRIPT_DIR}/ide/Tools/Runtime/Linux/x86-64/Standalone" \
        "${SCRIPT_DIR}/ide/Tools/Runtime/Linux/x86-32/Standalone"
    do
        if [ -f "$candidate" ]; then
            ENGINE="$candidate"
            break
        fi
    done
fi

if [ -z "$ENGINE" ]; then
    echo "ERROR: Could not find a LiveCode engine."
    echo ""
    echo "Searched for:"
    echo "  _build/mac/Release/xt7a.app/Contents/MacOS/xt7a"
    echo "  _build/mac-arm64/Release/xt7a.app/Contents/MacOS/xt7a"
    echo "  _build/linux-x86_64/livecode/out/Release/xt7a"
    echo "  _build/linux-x86/livecode/out/Release/xt7a"
    echo "  (and Debug variants)"
    echo "  ide/Tools/Runtime/*/Standalone*"
    echo ""
    echo "Build the engine first using build-release.sh or build-arm64.sh"
    exit 1
fi

echo "Using engine: $ENGINE"
echo "Input stack:  $INPUT_STACK"
echo "Output file:  $OUTPUT_FILE"
echo ""

# ---------------------------------------------------------------------------
# Create the dump script that the engine will execute
# ---------------------------------------------------------------------------
DUMP_SCRIPT="$(mktemp /tmp/dump_rev_stack_XXXXXX.livecode)"

cat > "$DUMP_SCRIPT" << 'LIVECODE_EOF'
on dumpStackScripts pInputFile, pOutputFile
   lock messages
   lock screen
   
   -- Load the stack file
   go stack pInputFile
   
   if the result is not empty then
      write "ERROR: Could not load stack: " & the result & return to stdout
      exit dumpStackScripts
   end if
   
   put the short name of this stack into tStackName
   
   -- Open output file
   open file pOutputFile for write
   if the result is not empty then
      write "ERROR: Could not open output file: " & the result & return to stdout
      exit dumpStackScripts
   end if
   
   -- Write header
   write "###############################################################################" & return to file pOutputFile
   write "# Stack script dump: " & pInputFile & return to file pOutputFile
   write "# Stack name: " & tStackName & return to file pOutputFile
   write "# Generated: " & the long date & " " & the long time & return to file pOutputFile
   write "###############################################################################" & return & return to file pOutputFile
   
   -- Dump stack script
   put the script of this stack into tStackScript
   if tStackScript is not empty then
      write "===============================================================================" & return to file pOutputFile
      write "STACK SCRIPT: " & tStackName & return to file pOutputFile
      write "===============================================================================" & return & return to file pOutputFile
      write tStackScript & return & return to file pOutputFile
   end if
   
   -- Dump stack custom properties (cRevStandaloneSettings if present)
   put the customProperties["cRevStandaloneSettings"] of this stack into tStandaloneSettings
   if tStandaloneSettings is not empty then
      write "-------------------------------------------------------------------------------" & return to file pOutputFile
      write "STANDALONE SETTINGS:" & return to file pOutputFile
      write "-------------------------------------------------------------------------------" & return to file pOutputFile
      repeat for each key tKey in tStandaloneSettings
         write tKey & ": " & tStandaloneSettings[tKey] & return to file pOutputFile
      end repeat
      write return to file pOutputFile
   end if
   
   -- Dump card scripts
   repeat with i = 1 to the number of cards in this stack
      put the short name of card i into tCardName
      if tCardName is empty then put "card " & i into tCardName
      put the script of card i into tCardScript
      if tCardScript is not empty then
         write "===============================================================================" & return to file pOutputFile
         write "CARD SCRIPT: " & tCardName & return to file pOutputFile
         write "===============================================================================" & return & return to file pOutputFile
         write tCardScript & return & return to file pOutputFile
      end if
      
      -- Dump objects on this card
      dumpObjectScripts pOutputFile, "button", i
      dumpObjectScripts pOutputFile, "field", i
      dumpObjectScripts pOutputFile, "image", i
      dumpObjectScripts pOutputFile, "graphic", i
      dumpObjectScripts pOutputFile, "player", i
      dumpObjectScripts pOutputFile, "audio clip", i
      dumpObjectScripts pOutputFile, "video clip", i
      dumpObjectScripts pOutputFile, "group", i
      dumpObjectScripts pOutputFile, "scrollbar", i
      dumpObjectScripts pOutputFile, "progressbar", i
   end repeat
   
   -- Dump substack scripts
   repeat with i = 1 to the number of substacks of this stack
      put the short name of substack i of this stack into tSubstackName
      put the script of substack i of this stack into tSubstackScript
      if tSubstackScript is not empty then
         write "===============================================================================" & return to file pOutputFile
         write "SUBSTACK SCRIPT: " & tSubstackName & return to file pOutputFile
         write "===============================================================================" & return & return to file pOutputFile
         write tSubstackScript & return & return to file pOutputFile
      end if
      
      -- Dump cards in substack
      repeat with j = 1 to the number of cards in substack i of this stack
         put the short name of card j of substack i of this stack into tCardName
         if tCardName is empty then put "card " & j of tSubstackName into tCardName
         put the script of card j of substack i of this stack into tCardScript
         if tCardScript is not empty then
            write "===============================================================================" & return to file pOutputFile
            write "CARD SCRIPT: " & tCardName & " (in " & tSubstackName & ")" & return to file pOutputFile
            write "===============================================================================" & return & return to file pOutputFile
            write tCardScript & return & return to file pOutputFile
         end if
         
         -- Dump objects on substack cards
         dumpObjectScriptsOnSubstack pOutputFile, "button", i, j
         dumpObjectScriptsOnSubstack pOutputFile, "field", i, j
         dumpObjectScriptsOnSubstack pOutputFile, "image", i, j
         dumpObjectScriptsOnSubstack pOutputFile, "graphic", i, j
         dumpObjectScriptsOnSubstack pOutputFile, "player", i, j
         dumpObjectScriptsOnSubstack pOutputFile, "group", i, j
      end repeat
   end repeat
   
   -- Write footer
   write "###############################################################################" & return to file pOutputFile
   write "# End of dump" & return to file pOutputFile
   write "###############################################################################" & return to file pOutputFile
   
   close file pOutputFile
   
   write "DONE: Scripts dumped to " & pOutputFile & return to stdout
end dumpStackScripts

on dumpObjectScripts pOutputFile, pObjectType, pCardNum
   repeat with j = 1 to the number of pObjectType & "s" of card pCardNum
      put the short name of pObjectType j of card pCardNum into tObjName
      if tObjName is empty then put pObjectType & " " & j of card pCardNum into tObjName
      put the script of pObjectType j of card pCardNum into tObjScript
      if tObjScript is not empty then
         write "-------------------------------------------------------------------------------" & return to file pOutputFile
         write uppercase(pObjectType) & " SCRIPT: " & tObjName & " (card " & pCardNum & ")" & return to file pOutputFile
         write "-------------------------------------------------------------------------------" & return to file pOutputFile
         write tObjScript & return & return to file pOutputFile
      end if
   end repeat
end dumpObjectScripts

on dumpObjectScriptsOnSubstack pOutputFile, pObjectType, pSubstackNum, pCardNum
   repeat with j = 1 to the number of pObjectType & "s" of card pCardNum of substack pSubstackNum of this stack
      put the short name of pObjectType j of card pCardNum of substack pSubstackNum of this stack into tObjName
      if tObjName is empty then put pObjectType & " " & j into tObjName
      put the script of pObjectType j of card pCardNum of substack pSubstackNum of this stack into tObjScript
      if tObjScript is not empty then
         write "-------------------------------------------------------------------------------" & return to file pOutputFile
         write uppercase(pObjectType) & " SCRIPT: " & tObjName & " (substack " & pSubstackNum & ", card " & pCardNum & ")" & return to file pOutputFile
         write "-------------------------------------------------------------------------------" & return to file pOutputFile
         write tObjScript & return & return to file pOutputFile
      end if
   end repeat
end dumpObjectScriptsOnSubstack

-- Main entry point
on startup
   put $1 into tInputFile
   put $2 into tOutputFile
   
   if tInputFile is empty then
      write "ERROR: No input file specified" & return to stdout
      exit startup
   end if
   
   if tOutputFile is empty then
      put tInputFile & ".scripts.txt" into tOutputFile
   end if
   
   dumpStackScripts tInputFile, tOutputFile
   
   quit
end startup
LIVECODE_EOF

# ---------------------------------------------------------------------------
# Run the LiveCode engine with the dump script
# ---------------------------------------------------------------------------
log "Running dump script..."

# Pass the input and output file paths as command-line arguments
# The engine makes these available as $1, $2, etc.
"$ENGINE" -ui "$DUMP_SCRIPT" "$INPUT_STACK" "$OUTPUT_FILE" 2>&1

RUN_EXIT=$?

# Clean up the temp script
rm -f "$DUMP_SCRIPT"

if [ $RUN_EXIT -ne 0 ]; then
    echo ""
    echo "ERROR: LiveCode engine exited with code $RUN_EXIT"
    exit $RUN_EXIT
fi

# Check output
if [ -f "$OUTPUT_FILE" ]; then
    echo ""
    echo "Scripts dumped to: $OUTPUT_FILE"
    echo "File size: $(du -h "$OUTPUT_FILE" | cut -f1)"
    echo "Line count: $(wc -l < "$OUTPUT_FILE")"
else
    echo ""
    echo "ERROR: Output file was not created: $OUTPUT_FILE"
    exit 1
fi

echo ""
echo "=== dump-rev-stack.sh finished ==="
