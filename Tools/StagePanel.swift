// Stages the QuietJump panel for a still, then holds it open without moving the selection.
//
//   xcrun swiftc -O -o /tmp/qjshot Tools/StagePanel.swift
//   /tmp/qjshot <holdSeconds> <token,token,...>
//   tokens: tab | down | up | shiftm | shifth | t:<chars>
//
// The hold nudges Down and straight back Up every 350ms. That keeps the session alive the way a
// repeated Tab does, but the pair nets to zero, so the selection cannot walk down into a row we must
// not land on, and it sits on the intended row for all but 70ms of each cycle: a still taken at any
// moment lands on the row the script asked for. It always ends on Escape, never on a release, so
// nothing is ever switched to.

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

let TAB: CGKeyCode = 48, ESC: CGKeyCode = 53, DOWN: CGKeyCode = 125, UP: CGKeyCode = 126
let letters: [Character: CGKeyCode] = ["a":0,"s":1,"d":2,"f":3,"h":4,"g":5,"z":6,"x":7,"c":8,"v":9,
    "b":11,"q":12,"w":13,"e":14,"r":15,"y":16,"t":17,"o":31,"u":32,"i":34,"p":35,"l":37,"j":38,
    "k":40,"n":45,"m":46]

let hold = Double(CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "4") ?? 4
let script = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "tab"

optDown()
ms(120)

for token in script.split(separator: ",").map(String.init) {
    switch token {
    case "tab":    key(TAB)
    case "down":   key(DOWN)
    case "up":     key(UP)
    case "shiftm": key(letters["m"]!, [.maskAlternate, .maskShift])
    case "shifth": key(letters["h"]!, [.maskAlternate, .maskShift])
    default:
        if token.hasPrefix("t:") {
            for ch in token.dropFirst(2) {
                if let code = letters[ch] { key(code); ms(160) }
            }
        }
    }
    ms(260)
}

// Hold, netting to zero movement.
var elapsed = 0.0
while elapsed < hold {
    ms(350)
    key(DOWN)
    ms(70)
    key(UP)
    elapsed += 0.42
}

key(ESC)
ms(80)
optUp()
