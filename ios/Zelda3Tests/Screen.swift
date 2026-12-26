import SwiftUI
import Testing
@testable import Zelda3

/// A SwiftUI screen of the app in a window. The test reads and presses it through its accessibility
/// elements, as VoiceOver does. It is taller than the device, so a list has all its rows at once.
@MainActor final class Screen {
    #if os(tvOS)
    static let size = CGSize(width: 1280, height: 8000)
    #else
    static let size = CGSize(width: 640, height: 8000)
    #endif
    private let window: UIWindow

    /// SwiftUI makes the elements only while an assistive app or a test asks for them.
    static func makeElements() throws {
        typealias Switch = @convention(c) (Int32) -> Void
        let automation = try #require(dlsym(dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW), "_AXSSetAutomationEnabled"))
        unsafeBitCast(automation, to: Switch.self)(1)
    }

    init(_ view: some View) throws {
        try Self.makeElements()
        // A page that still slides away takes no press.
        UIView.setAnimationsEnabled(false)
        window = UIWindow(windowScene: try #require(appScene))
        let (outside, inside) = (UIViewController(), UIHostingController(rootView: view))
        window.rootViewController = outside
        outside.addChild(inside)
        outside.view.addSubview(inside.view)
        inside.view.frame = CGRect(origin: .zero, size: Self.size)
        inside.didMove(toParent: outside)
        window.makeKeyAndVisible()
    }

    isolated deinit {
        window.isHidden = true
        window.rootViewController = nil
        UIView.setAnimationsEnabled(true)
    }

    struct Element {
        let object: NSObject
        var label: String { object.accessibilityLabel ?? "" }
        var value: String { object.accessibilityValue ?? "" }
        /// A menu's button does not have the trait.
        var isEnabled: Bool { !object.accessibilityTraits.contains(.notEnabled) && (object as? UIControl)?.isEnabled != false }
        var isSelected: Bool { object.accessibilityTraits.contains(.selected) }
        @MainActor func press() { #expect(object.accessibilityActivate(), "\(label) takes no press") }
        /// A row's label is its name, and then its help. A section's title can have the same name.
        func isRow(_ name: String) -> Bool {
            object.accessibilityTraits.contains(.button) && (label == name || label.hasPrefix(name + ", "))
        }
    }

    /// Every element, from the top to the end.
    var elements: [Element] {
        window.layoutIfNeeded()
        return Self.elements
    }

    /// The elements in all windows of the app: a menu can have one of its own.
    static var elements: [Element] {
        func all(_ object: NSObject) -> [Element] {
            if object.isAccessibilityElement { return [Element(object: object)] }
            if (object as? UIView)?.isHidden == true { return [] }
            let count = object.accessibilityElementCount()
            let inner = count == NSNotFound ? [] : (0..<count).compactMap { object.accessibilityElement(at: $0) as? NSObject }
            return (inner.isEmpty ? (object as? UIView)?.subviews ?? [] : inner).flatMap(all)
        }
        return (appScene?.windows ?? []).flatMap(all)
    }

    /// The first view of a kind.
    func view<T: UIView>(_ kind: T.Type) -> T? {
        func first(_ view: UIView) -> T? { view as? T ?? view.subviews.lazy.compactMap(first).first }
        return first(window)
    }

    /// Waits for an element: SwiftUI needs a moment after a change.
    @discardableResult func find(_ what: String, where isTrue: (Element) -> Bool) async throws -> Element {
        for _ in 0..<300 {
            if let element = elements.first(where: isTrue) { return element }
            try await Task.sleep(for: .milliseconds(10))
        }
        return try #require(nil, "\(what) is not on the screen: \(elements.map(\.label))")
    }

    @discardableResult func text(_ text: String) async throws -> Element { try await find(text) { $0.label.contains(text) || $0.value.contains(text) } }
    func row(_ name: String) async throws -> Element { try await find(name) { $0.isRow(name) } }
    func press(_ name: String) async throws { try await row(name).press() }

    /// Opens a page of the settings. A style can have the page's name too, but not alone.
    func open(_ page: String) async throws {
        try await find(page) { $0.label == page }.press()
        try await wait("the page \(page)") { !elements.contains { $0.label.localizedCaseInsensitiveCompare("Every setting") == .orderedSame } }
    }

    func choose(_ choice: String, in name: String) async throws {
        #if os(tvOS)
        try await press(name)
        try await find(choice) { $0.label == choice }.press()
        // The page of the choices closes.
        _ = try await self.row(name)
        #else
        func actions(_ menu: UIMenu) -> [UIAction] { menu.children.flatMap { ($0 as? UIMenu).map(actions) ?? [$0 as? UIAction].compactMap(\.self) } }
        var action: UIAction?
        try await wait("\(choice) in the menu") {
            // SwiftUI can make a new button for new choices.
            let button = elements.first { $0.isRow(name) }?.object as? UIButton
            action = button?.menu.map(actions)?.first { $0.title == choice }
            return action != nil
        }
        action?.performWithSender(nil, target: nil)
        #endif
    }
}

@MainActor func wait(_ what: String, until isTrue: () throws -> Bool) async throws {
    for _ in 0..<400 {
        if try isTrue() { return }
        try await Task.sleep(for: .milliseconds(10))
    }
    try #require(Bool(false), "waited for \(what)")
}
