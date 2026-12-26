import AppKit
import Testing
@testable import Zelda3Launcher

/// The keys go through the app's own events, as from a keyboard.
@MainActor @Suite("Key capture", .serialized)
struct KeyCaptureTests {
    private let capture = KeyCapture()

    init() { _ = appLoop }

    private func send(_ type: NSEvent.EventType, _ code: UInt16, _ characters: String = "", _ flags: NSEvent.ModifierFlags = [], again: Bool = false) {
        NSApplication.shared.sendEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                         characters: characters, charactersIgnoringModifiers: characters, isARepeat: again, keyCode: code)!)
    }

    /// What a binding records while the events come. Nil when it still waits or was cancelled.
    private func record(pad: Bool = false, _ events: () -> Void) -> String? {
        var result: String?
        capture.begin(id: "a", pad: pad) { result = $0 }
        #expect(capture.activeID == "a")
        events()
        return result
    }

    @Test func aKeyRecordsWithTheModifiersThatAreDown() {
        #expect(record { send(.keyDown, 12, "q") } == "q")
        #expect(capture.activeID == nil)
        #expect(record {
            send(.flagsChanged, 56, "", .shift)
            send(.flagsChanged, 59, "", [.shift, .control])
            send(.keyDown, 122, "\u{F704}", [.shift, .control])
        } == "Shift+Ctrl+F1")
        #expect(record { send(.keyDown, 24, "=", .command) } == "Cmd+=")
        #expect(record { send(.keyDown, 53, "\u{1B}", .option) } == "Alt+Escape")
    }

    @Test func aModifierAloneRecordsWhenItIsUp() {
        #expect(record { send(.flagsChanged, 60, "", .shift) } == nil)
        #expect(record { send(.flagsChanged, 60, "", .shift); send(.flagsChanged, 60) } == "Right Shift")
        #expect(record { send(.flagsChanged, 57, "", .capsLock) } == "CapsLock")
    }

    @Test func escapeAClickAndAKeyThatStaysDownRecordNothing() {
        #expect(record { send(.keyDown, 12, "q", again: true) } == nil)
        #expect(capture.activeID == "a")
        #expect(record { send(.keyDown, 53, "\u{1B}") } == nil)
        #expect(capture.activeID == nil)
        #expect(record {
            NSApplication.shared.sendEvent(NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        } == nil)
        #expect(capture.activeID == nil)
        // After the end no key records.
        send(.keyDown, 12, "q")
    }

    @Test func aNewBindingEndsTheOneThatWaits() {
        var first: String?
        capture.begin(id: "first") { first = $0 }
        #expect(record { send(.keyDown, 12, "q") } == "q")
        #expect(first == nil)
        // The keys belong to the app again.
        var reached = 0
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { reached += 1; return $0 }
        defer { NSEvent.removeMonitor(monitor!) }
        send(.keyDown, 12, "q")
        #expect(reached == 1)
    }

    @Test func aControllerButtonTakesNoKeyAndSaysThatThereIsNoController() async throws {
        #expect(record(pad: true) { send(.keyDown, 12, "q"); send(.flagsChanged, 57, "", .capsLock) } == nil)
        #expect(capture.prompt == "Looking for a controller…")
        let reading = Task { await capture.readPads() }
        try await wait("the answer of the controllers") { capture.prompt == "No controller found" }
        reading.cancel()
        await reading.value
        #expect(record(pad: true) { send(.keyDown, 53, "\u{1B}") } == nil)
        #expect(capture.activeID == nil)
        _ = record { #expect(capture.prompt == "Press a key…") }
    }
}
