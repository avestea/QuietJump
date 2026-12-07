#!/bin/bash
# Superseded by Tools/DriveDemo.swift, and kept only as a record of the approach.
#
# This drove the panel through System Events and needed a person to start the recording by hand.
# Both jobs are done by the Swift driver now, which posts CGEvents directly and parks the pointer
# itself, so a take is repeatable rather than merely re-runnable.
#
# Drives QuietJump through a demo loop for screen recording.
#
# Ghostty is deliberately NOT hidden: hiding it does not remove it from the panel anyway, because
# Settings.showsWindowsElsewhere covers "windows of apps hidden with Cmd-H" and defaults to true.
#
# Instead the other apps are activated in sequence first, which pushes Ghostty to the BACK of the
# most-recently-used order the panel is built from. The demo then never presses Tab enough times to
# reach it, so the switcher can never commit onto the terminal.
set -u

PREROLL="${1:-15}"

# Build the MRU order. Last one activated ends up first in the panel; Ghostty, untouched, ends up last.
osascript <<'AS'
tell application "Obsidian" to activate
delay 0.7
tell application "Preview" to activate
delay 0.7
tell application "Safari" to activate
delay 0.7
tell application "Finder" to activate
delay 0.7
AS

echo "MRU rebuilt, Ghostty is last. Start your recording now (Cmd-Shift-5). Demo begins in ${PREROLL}s."
sleep "$PREROLL"

# Never more than 3 tabs forward: with four other apps ahead of it, that cannot reach the terminal.
osascript <<'AS'
tell application "System Events"
    -- Pass one: summon and walk forwards, then commit.
    key down option
    delay 0.35
    key code 48
    delay 1.1
    key code 48
    delay 0.85
    key code 48
    delay 0.85
    key up option
    delay 1.8

    -- Pass two: summon again and step back the other way.
    key down option
    delay 0.35
    key code 48
    delay 0.9
    key code 48 using {shift down}
    delay 1.0
    key up option
    delay 1.6

    -- Pass three: a short one, the everyday case.
    key down option
    delay 0.3
    key code 48
    delay 0.8
    key up option
end tell
AS

sleep 4.0
echo "done"
