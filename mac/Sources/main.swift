import AppKit

let arguments = CommandLine.arguments
var testDirectory: String?
if let flag = arguments.firstIndex(of: "--selftest"), flag + 1 < arguments.count {
    testDirectory = arguments[flag + 1]
    Stealth = true
}
// `--synctest <folder>`: runs just the phone-sync server on a copy-free test store, accepting pairing by itself.
var syncTestDirectory: String?
if let flag = arguments.firstIndex(of: "--synctest"), flag + 1 < arguments.count {
    syncTestDirectory = arguments[flag + 1]
    Stealth = true
}

// Only one Peel at a time.
if testDirectory == nil, syncTestDirectory == nil, let bundleID = Bundle.main.bundleIdentifier {
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
    if !others.isEmpty { exit(0) }
}

let storeURL: URL
if let testDirectory {
    storeURL = URL(fileURLWithPath: testDirectory).appendingPathComponent("selftest-notes.json")
    try? FileManager.default.removeItem(at: storeURL)
} else if let syncTestDirectory {
    storeURL = URL(fileURLWithPath: syncTestDirectory).appendingPathComponent("notes.json")
} else {
    storeURL = Store.defaultURL
}

let application = NSApplication.shared
let delegate = AppDelegate(store: Store(url: storeURL), testDirectory: testDirectory)
delegate.syncTestDirectory = syncTestDirectory
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
