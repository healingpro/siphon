// Small native operations for the local runner. No permission requests.
import AppKit
import ApplicationServices

func require(_ ok: Bool, _ message: String) {
    if !ok {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}

func checkSession() {
    let session = CGSessionCopyCurrentDictionary() as? [String: Any]
    require(session?["CGSSessionScreenIsLocked"] as? Bool != true &&
            session?["kCGSSessionOnConsoleKey"] as? Bool == true, "Desktop locked or unavailable")
}

func preflight() {
    checkSession()
    require(AXIsProcessTrusted(), "Missing Accessibility")
    require(CGPreflightPostEventAccess(), "Missing input posting permission")
    require(CGPreflightScreenCaptureAccess(), "Missing Screen Recording")
    require(!NSScreen.screens.isEmpty, "Missing displays")
    for screen in NSScreen.screens {
        print("display", screen.frame, "scale", screen.backingScaleFactor)
    }
    // Same read-only Space lookup as src/spaces.blood.
    typealias Connection = @convention(c) () -> Int32
    typealias Spaces = @convention(c) (Int32) -> Unmanaged<CFArray>
    guard let connection = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SLSMainConnectionID"),
          let query = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SLSCopyManagedDisplaySpaces")
    else { require(false, "Missing Space lookup"); return }
    let result = unsafeBitCast(query, to: Spaces.self)(unsafeBitCast(connection, to: Connection.self)())
    let displays = result.takeRetainedValue() as? [[String: Any]] ?? []
    require(displays.contains { display in
        let spaces = display["Spaces"] as? [[String: Any]] ?? []
        return spaces.filter { $0["type"] as? Int == 0 }.count >= 2
    }, "Add a second ordinary desktop in Mission Control")
}

// Only the two Quick quit fixtures install this delegate. Both refuse an
// ordinary quit, so a force gesture cannot pass by sending a normal quit.
final class QuitFixture: NSObject, NSApplicationDelegate {
    let window: NSWindow
    let result: String

    init(_ window: NSWindow, _ result: String) {
        self.window = window
        self.result = result
        window.isDocumentEdited = !result.isEmpty
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard window.isDocumentEdited else { return .terminateCancel }
        let alert = NSAlert()
        alert.messageText = "Save changes to the disposable document?"
        alert.addButton(withTitle: "Save")
        let cancel = alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { response in
            sender.reply(toApplicationShouldTerminate: false)
            if response == .alertSecondButtonReturn && self.window.isDocumentEdited {
                try? Data().write(to: URL(fileURLWithPath: self.result))
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            if alert.window.isVisible && alert.window.sheetParent === self.window {
                cancel.performClick(nil)
            }
        }
        return .terminateLater
    }
}

func fixture(_ ready: String) throws {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let owner = getppid()
    var windows = [NSWindow]()
    for x in [100, 480] {
        let window = NSWindow(contentRect: NSRect(x: x, y: 250, width: 300, height: 210),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "Disposable fixture"
        window.tabbingMode = .disallowed
        window.orderFrontRegardless()
        windows.append(window)
    }
    Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
        if getppid() != owner { exit(1) }
    }
    let delegate = args.count > 3 ? QuitFixture(windows[0], args[3]) : nil
    app.delegate = delegate
    try Data().write(to: URL(fileURLWithPath: ready))
    withExtendedLifetime((windows, delegate)) { app.run() }
}

let args = CommandLine.arguments
switch args[1] {
case "preflight": preflight()
case "session": checkSession()
case "fixture": try fixture(args[2])
case "front":
    print(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0)
case "pointer":
    guard let point = CGEvent(source: nil)?.location else { exit(1) }
    print(point.x, point.y)
case "release":
    // Only run after an interrupted suite on a previously idle desktop.
    for key: CGKeyCode in [48, 53, 55, 56, 58, 59] {
        CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: false)?.post(tap: .cghidEventTap)
    }
    for (type, button): (CGEventType, CGMouseButton) in [
        (.leftMouseUp, .left), (.rightMouseUp, .right), (.otherMouseUp, .center)
    ] where CGEventSource.buttonState(.combinedSessionState, button: button) {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGEvent(source: nil)!.location,
                mouseButton: button)?.post(tap: .cghidEventTap)
    }
case "warp":
    require(CGWarpMouseCursorPosition(CGPoint(x: Double(args[2])!, y: Double(args[3])!)) == .success,
            "Pointer restoration failed")
case "read", "write":
    let domain = args[2] as CFString
    let keys = ["persistent-others", "orientation", "autohide", "magnification", "largesize"]
    if args[1] == "write" {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        let values = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: Any]
        for key in keys {
            CFPreferencesSetAppValue(key as CFString, values[key] as CFPropertyList?, domain)
        }
    }
    require(CFPreferencesAppSynchronize(domain), "Preference synchronization failed")
    let values = CFPreferencesCopyMultiple(keys as CFArray, domain, kCFPreferencesCurrentUser,
                                            kCFPreferencesAnyHost) as? [String: Any] ?? [:]
    FileHandle.standardOutput.write(try PropertyListSerialization.data(fromPropertyList: values,
                                                                      format: .binary, options: 0))
case "dock":
    guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
    else { exit(1) }
    let pid = dock.processIdentifier
    if args.count == 3 && args[2] == "restart" {
        require(kill(pid, SIGTERM) == 0, "Dock restart failed")
    } else {
        var items: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid),
                                                   kAXChildrenAttribute as CFString, &items)
        if result != .success || (items as? [Any])?.isEmpty != false { exit(1) }
    }
    print(pid)
default: exit(2)
}
