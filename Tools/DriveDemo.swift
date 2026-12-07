// Drives one take of the QuietJump demo, for screen recording.
//
//   xcrun swiftc -O -o /tmp/qjdemo Tools/DriveDemo.swift
//   /tmp/qjdemo park     // park the pointer out of frame, before the recorder starts
//   /tmp/qjdemo          // run the take
//
// Every beat is fixed, so the take is the same every time and can be trimmed against a known clock.
// The walk never goes past the fourth row of five, and the take never ends a hold by releasing on a
// row it has not deliberately stepped to, so the last row (the terminal this is being driven from)
// cannot be switched to.

import Cocoa

let src = CGEventSource(stateID: .hidSystemState)

func optDown() {
    let e = CGEvent(keyboardEventSource: src, virtualKey: 58, keyDown: true)!
    e.type = .flagsChanged; e.flags = .maskAlternate; e.post(tap: .cghidEventTap)
}
func optUp() {
    let e = CGEvent(keyboardEventSource: src, virtualKey: 58, keyDown: false)!
    e.type = .flagsChanged; e.flags = []; e.post(tap: .cghidEventTap)
}
func key(_ code: CGKeyCode, _ flags: CGEventFlags = .maskAlternate) {
    let d = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: true)!
    d.flags = flags; d.post(tap: .cghidEventTap)
    usleep(25_000)
    let u = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false)!
    u.flags = flags; u.post(tap: .cghidEventTap)
}
func ms(_ n: UInt32) { usleep(n * 1000) }

let TAB: CGKeyCode = 48, ESC: CGKeyCode = 53, UP: CGKeyCode = 126
let S: CGKeyCode = 1, A: CGKeyCode = 0, F: CGKeyCode = 3, M: CGKeyCode = 46

let start = Date()
func beat(_ s: String) { print(String(format: "%6.2f  %@", Date().timeIntervalSince(start), s)); fflush(stdout) }

if CommandLine.arguments.count > 1 && CommandLine.arguments[1] == "park" {
    // Bottom left, clear of the panel and of every window's chrome.
    CGWarpMouseCursorPosition(CGPoint(x: 120, y: 1120))
    exit(0)
}

ms(1400)                                             // clean head, nothing happening

beat("1  the everyday case: one press, release")     // -> Preview
optDown(); ms(90); key(TAB); ms(1000); optUp(); ms(1700)

beat("2  walk two down")                             // -> Obsidian
optDown(); ms(90); key(TAB); ms(560); key(TAB); ms(900); optUp(); ms(1700)

beat("3  type to narrow the list")                   // -> Safari
optDown(); ms(90); key(TAB); ms(420)
key(S); ms(280); key(A); ms(280); key(F); ms(1000)
optUp(); ms(1700)

beat("4  minimize a window, then take it back")      // -> Obsidian, restored
optDown(); ms(90); key(TAB); ms(520)
key(M, [.maskAlternate, .maskShift]); ms(1250)       // row dims in place, selection steps on
key(UP); ms(950)                                     // back onto the minimized row
optUp(); ms(2000)                                    // releasing on it restores it

beat("5  escape, and nothing moves")
optDown(); ms(90); key(TAB); ms(850); key(ESC); ms(120); optUp(); ms(1300)

beat("6  back to where we started")                  // -> Safari
optDown(); ms(90); key(TAB); ms(850); optUp(); ms(1800)

beat("done")
