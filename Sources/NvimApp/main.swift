import AppKit

// Holding a key should repeat it (hjkl!), not open the accent picker. Scoped to this app only.
UserDefaults.standard.set(false, forKey: "ApplePressAndHoldEnabled")

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
