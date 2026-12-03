import AppKit

// App chỉ sống trên thanh menu (LSUIElement), không có Dock icon.
LegacyMigration.run()

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
