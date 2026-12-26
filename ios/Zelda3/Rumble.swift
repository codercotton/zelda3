// Vibration on the iPhone, the iPad and the Apple TV: of the controllers, and of the iPhone itself
// while no controller is connected. `Host.h` declares `Host_Rumble` for the game's loop
// (`RumbleGamepads` in src/main.c).
//
// The app does not use SDL2's rumble here, for two reasons (SDL 2.32.10, SDL_mfijoystick.m):
// - The system stops the haptic engines when the app leaves the screen. SDL2 then drops its
//   engines and never makes new ones, so the controller stays still until it connects again.
// - SDL2 sets no sharpness. Some controllers in Switch mode are reported to play only
//   sharpness 0, and to stay still with no error at any other.
import CoreHaptics
import GameController

/// The running engines of each controller, by the place of the motor, and of the iPhone.
@MainActor private var engines: [ObjectIdentifier: [GCHapticsLocality: CHHapticEngine]] = [:]

/// Why the last pulse did not play, or nil. The Controller Buttons page shows it.
@MainActor private(set) var rumbleError: String?

/// Plays one pulse on every controller, or with none on the iPhone: a strength from 0 to 1 for the
/// heavy motor (left) and for the light one (right), and a length in seconds.
@_cdecl("Host_Rumble")
public func hostRumble(_ low: Float, _ high: Float, _ seconds: Double) {
    MainActor.assumeIsolated {
        rumbleError = nil
        for controller in GCController.controllers() {
            guard let haptics = controller.haptics else { continue }
            let places = haptics.supportedLocalities
            let motors: [(GCHapticsLocality, Float)] = places.isSuperset(of: [.leftHandle, .rightHandle])
                ? [(.leftHandle, low), (.rightHandle, high)] : [(.default, max(low, high))]
            for (place, strength) in motors where strength > 0 {
                pulse(on: controller, at: place, strength, sharpness: 0, seconds) { haptics.createEngine(withLocality: place) }
            }
        }
        #if os(iOS)
        // The iPhone has one motor. The sharpness tells the light motor from the heavy one.
        if phoneVibrates, low + high > 0 {
            pulse(on: UIDevice.current, at: .default, max(low, high), sharpness: high / (low + high), seconds) { try CHHapticEngine() }
        }
        #endif
    }
}

/// True when the system gives apps the vibration of a connected controller.
@MainActor var controllerVibrates: Bool { GCController.controllers().contains { $0.haptics != nil } }

#if os(iOS)
/// True on an iPhone with no controller. An iPad has no motor.
@MainActor var phoneVibrates: Bool { GCController.controllers().isEmpty && CHHapticEngine.capabilitiesForHardware().supportsHaptics }
#else
let phoneVibrates = false
#endif

@MainActor private func pulse(on device: AnyObject, at place: GCHapticsLocality, _ strength: Float, sharpness: Float, _ seconds: Double,
                              make: () throws -> CHHapticEngine?) {
    let id = ObjectIdentifier(device)
    do {
        let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: strength),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
        ], relativeTime: 0, duration: seconds)
        let engine = try engines[id]?[place] ?? start(make(), for: id, at: place)
        try engine.makePlayer(with: CHHapticPattern(events: [event], parameters: [])).start(atTime: CHHapticTimeImmediate)
    } catch {
        // The next pulse gets a new engine.
        engines[id]?[place] = nil
        rumbleError = error.localizedDescription
    }
}

@MainActor private func start(_ new: CHHapticEngine?, for id: ObjectIdentifier, at place: GCHapticsLocality) throws -> CHHapticEngine {
    guard let engine = new else { throw CHHapticError(.notSupported) }
    // Without this, the engine takes part in the game's sound.
    engine.playsHapticsOnly = true
    let forget = { @Sendable in DispatchQueue.main.async { MainActor.assumeIsolated { engines[id]?[place] = nil } } }
    engine.stoppedHandler = { _ in forget() }
    engine.resetHandler = { forget() }
    try engine.start()
    engines[id, default: [:]][place] = engine
    return engine
}
