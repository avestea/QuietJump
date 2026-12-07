// Drives the switcher with synthetic input, so a measured run is the same run every time.
//
//   xcrun swiftc -O -o /tmp/drive Tools/DriveSwitcher.swift
//   /tmp/drive 120 900 579        // seconds, then a screen point inside the panel for the click cycle
//
// Events are posted with CGEventPost, which needs Accessibility permission for whatever runs this.
// Option is held across a whole cycle by posting flagsChanged directly, since the app watches the
// modifier rather than the key: that is what makes a multi-Tab walk and a row click reachable at all.
// Five cycle shapes rotate. Omit the click point and that cycle becomes a shift-Tab walk upwards.
//
// It takes over the keyboard and moves focus between windows for as long as it runs.

import Cocoa

let src = CGEventSource(stateID: .hidSystemState)

func optDown() {
    let e = CGEvent(keyboardEventSource: src, virtualKey: 58, keyDown: true)!
    e.type = .flagsChanged
    e.flags = .maskAlternate
    e.post(tap: .cghidEventTap)
}
func optUp() {
    let e = CGEvent(keyboardEventSource: src, virtualKey: 58, keyDown: false)!
    e.type = .flagsChanged
    e.flags = []
    e.post(tap: .cghidEventTap)
}
func key(_ code: CGKeyCode, _ flags: CGEventFlags = .maskAlternate) {
    let d = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: true)!
    d.flags = flags
    d.post(tap: .cghidEventTap)
    usleep(20_000)
    let u = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false)!
    u.flags = flags
    u.post(tap: .cghidEventTap)
}
func click(_ p: CGPoint) {
    let d = CGEvent(mouseEventSource: src, mouseType: .leftMouseDown, mouseCursorPosition: p, mouseButton: .left)!
    d.flags = .maskAlternate
    d.post(tap: .cghidEventTap)
    usleep(40_000)
    let u = CGEvent(mouseEventSource: src, mouseType: .leftMouseUp, mouseCursorPosition: p, mouseButton: .left)!
    u.flags = .maskAlternate
    u.post(tap: .cghidEventTap)
}
func ms(_ n: UInt32) { usleep(n * 1000) }

let TAB: CGKeyCode = 48, ESC: CGKeyCode = 53
let DOWN: CGKeyCode = 125, UP: CGKeyCode = 126, LEFT: CGKeyCode = 123, RIGHT: CGKeyCode = 124
let S: CGKeyCode = 1, A: CGKeyCode = 0, DEL: CGKeyCode = 51

let args = CommandLine.arguments
let duration = Double(args.count > 1 ? args[1] : "120") ?? 120
var clickPoint: CGPoint? = nil
if args.count > 3, let x = Double(args[2]), let y = Double(args[3]) { clickPoint = CGPoint(x: x, y: y) }

func log(_ s: String) {
    print(String(format: "%6.1f  %@", Date().timeIntervalSince(start), s))
    fflush(stdout)
}
let start = Date()
var cycle = 0
while Date().timeIntervalSince(start) < duration {
    cycle += 1
    switch cycle % 5 {
    case 1: // plain switch to previous window
        log("A: opt+tab -> release (switch)")
        optDown(); ms(80); key(TAB); ms(350); optUp(); ms(1200)
    case 2: // two tabs down, switch
        log("B: opt+tab tab -> release (switch two down)")
        optDown(); ms(80); key(TAB); ms(250); key(TAB); ms(250); optUp(); ms(1200)
    case 3: // open, type a filter, backspace, escape
        log("C: opt+tab, filter 's','a', backspace, esc")
        optDown(); ms(80); key(TAB); ms(250)
        key(S); ms(200); key(A); ms(250); key(DEL); ms(200)
        key(ESC); ms(150); optUp(); ms(1200)
    case 4: // open, arrow around, escape
        log("D: opt+tab, arrows, esc")
        optDown(); ms(80); key(TAB); ms(200)
        key(DOWN); ms(150); key(DOWN); ms(150); key(RIGHT); ms(150); key(UP); ms(150); key(LEFT); ms(200)
        key(ESC); ms(150); optUp(); ms(1200)
    default: // open and click a row (or shift-tab up + switch if no point given)
        if let p = clickPoint {
            log("E: opt+tab, click row at \(Int(p.x)),\(Int(p.y))")
            optDown(); ms(80); key(TAB); ms(350); click(p); ms(200); optUp(); ms(1200)
        } else {
            log("E: opt+shift+tab -> release (switch up)")
            optDown(); ms(80); key(TAB, [.maskAlternate, .maskShift]); ms(300); optUp(); ms(1200)
        }
    }
}
log("done, \(cycle) cycles")
