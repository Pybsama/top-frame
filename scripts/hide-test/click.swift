// click: prints whether Top Frame's dashboard is on screen.
// click bar: prints where the bar of hidden icons is, or null.
// click clear: closes the notices macOS has on screen, and prints how many times it closed one.
// click X Y 0 tap: one click there.
// click X Y REST [px]: moves the pointer to X Y (points from the top left, or pixels), waits REST ms, clicks, and prints
// as JSON whether the dashboard was there before the click, whether the app in front changed while the pointer only
// rested, and how many ms after the click the dashboard was on screen (-1: not within 10 seconds).
import AppKit

/// The dashboard: a window on screen, as large as one, of a process with Top Frame's name.
func dashboard() -> Bool {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.contains { window in
        guard let owner = window[kCGWindowOwnerName as String] as? String, ["Top Frame", "barwatch"].contains(owner),
              let bounds = window[kCGWindowBounds as String] as? [String: CGFloat] else { return false }
        return bounds["Width"] ?? 0 >= 380 && bounds["Height"] ?? 0 >= 500
    }
}
/// The bar of hidden icons: a floating window of Top Frame's, lower than the dashboard. [x, y, width, height] in points.
func hiddenBar() -> [Int]? {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    // Tauri's "always on top" sets the window level to the floating level's key (5), not the level it stands for (3).
    let floating = [Int(CGWindowLevelForKey(.floatingWindow)), Int(CGWindowLevelKey.floatingWindow.rawValue)]
    for window in list {
        guard let owner = window[kCGWindowOwnerName as String] as? String, ["Top Frame", "barwatch"].contains(owner),
              floating.contains(window[kCGWindowLayer as String] as? Int ?? 0),
              let b = window[kCGWindowBounds as String] as? [String: CGFloat],
              let x = b["X"], let y = b["Y"], let width = b["Width"], let height = b["Height"],
              width >= 120, height >= 48, height < 480 else { continue }
        return [x, y, width, height].map { Int($0) }
    }
    return nil
}
func front() -> pid_t {
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05)) // NSWorkspace learns of a change here
    return NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
}
/// Closes one notice, or one stack of them, somewhere at or under this element. A notice has "Close" (a stack
/// "Clear All") as an action of its own, which works wherever it lies and without the pointer.
func closeNotice(_ element: AXUIElement, _ depth: Int = 0) -> Bool {
    var actions: CFArray?
    AXUIElementCopyActionNames(element, &actions)
    for action in actions as? [String] ?? [] where action.contains("Close") || action.contains("Clear") {
        if AXUIElementPerformAction(element, action as CFString) == .success { return true }
    }
    var children: CFTypeRef?
    AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
    return depth < 12 && (children as? [AXUIElement] ?? []).contains { closeNotice($0, depth + 1) }
}
if CommandLine.arguments.dropFirst().first == "bar" { print(hiddenBar().map { "\($0)" } ?? "null"); exit(0) }
if CommandLine.arguments.dropFirst().first == "clear" {
    var closed = 0
    for app in NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui") {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        while closed < 20, closeNotice(root) { closed += 1; usleep(800_000) }
    }
    print(closed)
    exit(0)
}
let number = CommandLine.arguments.dropFirst().compactMap(Double.init)
guard number.count == 3 else { print(dashboard()); exit(0) }
let scale = CommandLine.arguments.last == "px" ? NSScreen.main?.backingScaleFactor ?? 1 : 1
let place = CGPoint(x: number[0] / scale, y: number[1] / scale)
func post(_ type: CGEventType, _ at: CGPoint) {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: at, mouseButton: .left)?.post(tap: .cghidEventTap)
}
if CommandLine.arguments.last == "tap" { // one plain click, nothing to report
    post(.mouseMoved, place); usleep(150_000)
    post(.leftMouseDown, place); usleep(60_000); post(.leftMouseUp, place)
    exit(0)
}
post(.mouseMoved, CGPoint(x: place.x, y: place.y + 300)) // from somewhere else, so that it arrives
usleep(200_000)
let before = front()
post(.mouseMoved, place)
usleep(UInt32(number[2] * 1000))
let early = dashboard(), moved = number[2] > 0 && front() != before
post(.leftMouseDown, place); usleep(60_000); post(.leftMouseUp, place)
let start = DispatchTime.now().uptimeNanoseconds
var ms = -1.0
while ms < 0 {
    let passed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
    if dashboard() { ms = passed } else if passed > 10_000 { break } else { usleep(2000) }
}
print("{\"early\": \(early), \"front_changed\": \(moved), \"ms\": \(Int(ms))}")
