import AppKit

let application = NSApplication.shared
let delegate = SnepApp()
SnepApp.registerDefaults()
application.setActivationPolicy(.accessory)
application.delegate = delegate
application.run()
