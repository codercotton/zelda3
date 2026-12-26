import AppKit
import SwiftUI
import Testing

/// AppKit's event loop inside the test's main loop. Without it, an event that AppKit posts stops the
/// main loop, and the test process ends in the middle, with success.
@MainActor let appLoop: Void = {
    // At once, because the launcher's model asks `NSApp` for its windows.
    NSApplication.shared.setActivationPolicy(.prohibited)
    CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) { NSApp.run() }
}()

/// A screen of the launcher in a window that is not open. The test reads and presses it through
/// its accessibility elements, as VoiceOver does.
@MainActor final class Screen {
    private let window: NSWindow

    init(_ view: some View) {
        _ = appLoop
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 3000), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.layoutIfNeeded()
        // SwiftUI makes the elements only while an assistive app asks for them.
        NSApplication.shared.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")
    }

    deinit {
        let window = window
        MainActor.assumeIsolated { window.contentView = nil }
    }

    /// One element. A SwiftUI element has the methods of `NSAccessibilityProtocol`, but not the protocol.
    struct Element {
        let object: NSObject

        private func read(_ name: String) -> Any? {
            object.responds(to: Selector(name)) ? object.perform(Selector(name))?.takeUnretainedValue() : nil
        }

        var children: [Element] { ((read("accessibilityChildren") as? [NSObject]) ?? []).map(Element.init) }
        var role: String { read("accessibilityRole") as? String ?? "" }
        /// What the element says: a text's own words, or a button's name.
        var name: String { [read("accessibilityLabel"), read("accessibilityTitle"), role == "AXStaticText" ? read("accessibilityValue") : nil]
            .compactMap { $0 as? String }.first { !$0.isEmpty } ?? "" }
        var value: String { read("accessibilityValue").map { "\($0)" } ?? "" }
        var isEnabled: Bool { object.value(forKey: "accessibilityEnabled") as? Bool ?? false }
        /// Press, Increment, Decrement or another action of an accessibility element.
        func perform(_ action: String) { object.perform(NSSelectorFromString("accessibilityPerform\(action)")) }
        func press() { perform("Press") }
    }

    /// Every element, from the top of the screen to its end.
    var elements: [Element] {
        func all(_ element: Element) -> [Element] { [element] + element.children.flatMap(all) }
        // Nothing draws a window that is not open, so ask for the changes since the last look.
        window.contentView!.needsLayout = true
        window.layoutIfNeeded()
        return all(Element(object: window.contentView!))
    }

    var texts: [String] { elements.filter { $0.role == "AXStaticText" }.map(\.name) }

    func says(_ text: String) -> Bool { texts.contains { $0.contains(text) } }

    /// The first element with this role and a name that starts so. With `row`, the first one after that row's name.
    func find(_ role: String, _ name: String = "", row: String? = nil) -> Element? {
        elements.drop { row != nil && $0.name != row }.first { $0.role == role && $0.name.hasPrefix(name) }
    }

    /// `find` for an element that must be there.
    func get(_ role: String, _ name: String = "", row: String? = nil) throws -> Element {
        try #require(find(role, name, row: row), "no \(role) \(name) \(row ?? "") in \(elements.map { "\($0.role) \($0.name)" })")
    }

    func button(_ name: String) throws -> Element { try get("AXButton", name) }
    func `switch`(_ row: String) throws -> Element { try get("AXCheckBox", row: row) }
}

/// Waits until something is true: SwiftUI and the programs that a test starts need a moment. The
/// limit counts turns of the main thread, which the tests share, so a busy Mac gets more time.
@MainActor func wait(_ what: String, _ location: SourceLocation = #_sourceLocation, until isTrue: () -> Bool) async throws {
    for _ in 0..<2000 {
        if isTrue() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    try #require(isTrue(), "waited too long for: \(what)", sourceLocation: location)
}
