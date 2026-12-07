import Cocoa

// No storyboard, no nib: the app is an agent with one panel it builds itself.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
