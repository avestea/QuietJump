// Holds the switcher panel open, so something slow can be run against the process while it is up.
//
//   xcrun swiftc -O -o /tmp/hold Tools/HoldPanel.swift
//   (sleep 1; vmmap "$(pgrep -x QuietJump)" > open.txt) & /tmp/hold 8; wait
//
// A full `vmmap` takes about 0.6s and the panel does not stay up that reliably on its own: it closes
// after roughly a second and a half even with Option still held down, since a synthetic modifier does
// not keep the session alive the way a real one does. So this re-posts Tab every 400ms, which is a
// selection move rather than a reopen and holds the same panel open for as long as it is asked to.
//
// Events are posted with CGEventPost, which needs Accessibility permission for whatever runs this.
// It takes over the keyboard for the duration, and ends on the window the walk landed on.

import Cocoa

let src = CGEventSource(stateID: .hidSystemState)

func option(_ down: Bool) {
    let e = CGEvent(keyboardEventSource: src, virtualKey: 58, keyDown: down)!
    e.type = .flagsChanged
    e.flags = down ? .maskAlternate : []
    e.post(tap: .cghidEventTap)
}
func key(_ code: CGKeyCode) {
    let d = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: true)!
    d.flags = .maskAlternate
    d.post(tap: .cghidEventTap)
    usleep(20_000)
    let u = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false)!
    u.flags = .maskAlternate
    u.post(tap: .cghidEventTap)
}

let TAB: CGKeyCode = 48, ESC: CGKeyCode = 53
let seconds = Double(CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "8") ?? 8

option(true)
usleep(120_000)
key(TAB)
var elapsed = 0.0
while elapsed < seconds {
    usleep(400_000)
    key(TAB)
    elapsed += 0.4
}
// Escape rather than a release, so the walk does not switch to whatever it happened to stop on.
key(ESC)
usleep(60_000)
option(false)
