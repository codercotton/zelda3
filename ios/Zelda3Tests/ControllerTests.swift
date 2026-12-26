import Combine
import Foundation
import Testing
@testable import LauncherCore
@testable import Zelda3

extension AppTests {
    /// What the app reads from a controller (`main.c`), with controllers that SDL2 makes up.
    @MainActor final class ControllerTests {
        private var sticks: [OpaquePointer] = []

        init() {
            // The simulator always has a controller of its own, and SDL2 lists it first. Leave it out.
            SDL_SetHint(SDL_HINT_JOYSTICK_MFI, "0")
            SDL_Init(UInt32(SDL_INIT_GAMECONTROLLER))
        }

        isolated deinit {
            disconnect()
            SDL_QuitSubSystem(UInt32(SDL_INIT_GAMECONTROLLER))
            SDL_SetHint(SDL_HINT_JOYSTICK_MFI, nil)
        }

        private func disconnect() {
            sticks.forEach(SDL_JoystickClose)
            for _ in sticks { SDL_JoystickDetachVirtual(0) }
            sticks = []
        }

        private func connect(vendor: UInt16 = 0x045E, product: UInt16 = 0x02FD) throws -> OpaquePointer {
            var about = SDL_VirtualJoystickDesc()
            (about.version, about.type) = (UInt16(SDL_VIRTUAL_JOYSTICK_DESC_VERSION), UInt16(SDL_JOYSTICK_TYPE_GAMECONTROLLER.rawValue))
            (about.naxes, about.nbuttons) = (UInt16(SDL_CONTROLLER_AXIS_MAX.rawValue), UInt16(SDL_CONTROLLER_BUTTON_MAX.rawValue))
            (about.vendor_id, about.product_id) = (vendor, product)
            let index = SDL_JoystickAttachVirtualEx(&about)
            let stick = try #require(SDL_JoystickOpen(index))
            sticks.append(stick)
            // SDL2 starts the triggers of a made-up controller in the middle.
            for axis in [SDL_CONTROLLER_AXIS_TRIGGERLEFT, SDL_CONTROLLER_AXIS_TRIGGERRIGHT] { SDL_JoystickSetVirtualAxis(stick, axis.rawValue, -32768) }
            return stick
        }

        private var pressed: String? { Host_ControllerButton().map { String(cString: $0) } }

        @Test func withNoControllerThereIsNoButton() {
            var letters = false
            #expect(pressed == nil)
            #expect(Host_Controller(&letters) == nil)
        }

        @Test func eachButtonHasItsNameInTheSettings() throws {
            let stick = try connect()
            #expect(pressed == "")
            for (button, name) in ParserTests.gameButtons.prefix(15).enumerated() {
                SDL_JoystickSetVirtualButton(stick, Int32(button), 1)
                #expect(pressed == name)
                SDL_JoystickSetVirtualButton(stick, Int32(button), 0)
                #expect(pressed == "")
            }
        }

        @Test func aTriggerIsAButtonFromThePointWhereTheGameTakesIt() throws {
            let stick = try connect()
            for (axis, name) in [(SDL_CONTROLLER_AXIS_TRIGGERLEFT, "L2"), (SDL_CONTROLLER_AXIS_TRIGGERRIGHT, "R2")] {
                // A joystick's axis goes from -32768 to 32767, a controller's trigger from 0 to 32767.
                for (value, expected) in [(Int16(-1000), ""), (0, name), (32767, name), (-32768, "")] {
                    SDL_JoystickSetVirtualAxis(stick, axis.rawValue, value)
                    #expect(pressed == expected, "\(value)")
                }
            }
        }

        /// The letters on the Controller Buttons page are the ones on the player's controller.
        @Test(arguments: [(UInt16(0x045E), UInt16(0x02FD), false), (0x057E, 0x2009, true), (0x054C, 0x0CE6, false)])
        func aSwitchControllerHasNintendosLetters(vendor: UInt16, product: UInt16, letters: Bool) throws {
            _ = try connect(vendor: vendor, product: product)
            var nintendo = !letters
            #expect(Host_Controller(&nintendo) != nil)
            #expect(nintendo == letters)
        }

        #if !os(tvOS)
        /// Automatic shows the on-screen controls while no controller is connected.
        @Test func aControllerHidesTheOnScreenControls() throws {
            let defaults = UserDefaults.standard, before = defaults.string(forKey: TouchControls.key)
            defer { defaults.set(before, forKey: TouchControls.key) }
            for (choice, withNone, withOne) in [("Automatic", true, false), ("On", true, true), ("Off", false, false)] {
                defaults.set(choice, forKey: TouchControls.key)
                #expect(TouchControls.shows == withNone, "\(choice)")
                _ = try connect()
                #expect(TouchControls.shows == withOne, "\(choice)")
                disconnect()
            }
        }
        #endif

        /// The page that gives each button of the game its button on the controller.
        @Test func thePageTakesTheButtonThatThePlayerPresses() async throws {
            let player = Player(), store = SettingsStore(install: try player.device("this device"))
            let setting = try #require(SettingsSchema.find(.gamepadMap, "Controls"))
            var saved: String { SettingsStore(install: store.install).value(setting) }
            let first = saved
            let screen = try Screen(SettingsScreen(size: Screen.size) {}.environment(store))
            try await screen.open("Controller Buttons")
            try await screen.text("Not connected")
            for name in SettingsSchema.snesButtons { _ = try await screen.row(name) }
            #expect(try await !screen.row("Reset to Defaults").isEnabled)
            // The game's B is the button at the bottom. Nintendo has a B there, too.
            let stick = try connect(vendor: 0x057E, product: 0x2009)
            try await screen.find("the letter B") { $0.isRow("B") && ($0.label + $0.value).hasSuffix("B") }
            #expect(try await !screen.row("Test Vibration").isEnabled)
            try await screen.press("X")
            try await screen.text("Press a button…")
            #if os(tvOS)
            // Each press is also one for the screen, so the other rows take none until the button is up.
            try await screen.find("the other rows off") { $0.isRow("A") && !$0.isEnabled }
            #endif
            // The page must see all buttons up first. It reads them with a timer of this run loop, so after two
            // turns of a slower one it did, also when another test held up the main thread.
            for await _ in Timer.publish(every: 0.1, on: .main, in: .common).autoconnect().values.prefix(2) {}
            SDL_JoystickSetVirtualButton(stick, SDL_CONTROLLER_BUTTON_LEFTSTICK.rawValue, 1)
            try await wait("the button in the file") { saved != first }
            SDL_JoystickSetVirtualButton(stick, SDL_CONTROLLER_BUTTON_LEFTSTICK.rawValue, 0)
            try await screen.find("the other rows on") { $0.isRow("A") && $0.isEnabled }
            #expect(splitList(saved, count: 12)[8] == "L3")
            #expect(splitList(saved, count: 12).enumerated().filter { $0.offset != 8 }.map(\.element) == splitList(first, count: 12).enumerated().filter { $0.offset != 8 }.map(\.element))
            try await screen.find("Reset to Defaults") { $0.isRow("Reset to Defaults") && $0.isEnabled }.press()
            try await wait("the first buttons") { saved == first }
        }

        /// The button that closes the settings is still down after it. The game must not take it as a
        /// new press: A on the start menu's entry would open the settings again.
        @Test(arguments: [nil, "Classic"]) func theSettingsEndWhenTheButtonIsUp(style: String?) throws {
            let player = Player(), files = FileManager.default, before = files.currentDirectoryPath
            defer { files.changeCurrentDirectoryPath(before) }
            files.changeCurrentDirectoryPath(try player.device("this device").folder.path(percentEncoded: false))
            try Screen.makeElements()
            let stick = try connect()
            // The settings screen has a loop of its own, so the player's presses come from timers.
            func later(_ seconds: Double, _ work: @escaping @MainActor () -> Void) {
                RunLoop.main.add(Timer(timeInterval: seconds, repeats: false) { _ in MainActor.assumeIsolated(work) }, forMode: .default)
            }
            var isUp = false
            func press() {
                guard let done = Screen.elements.first(where: { $0.label == "Done" }) else { return later(0.05, press) }
                if let style { Screen.elements.first { $0.isRow(style) }?.press() }
                SDL_JoystickSetVirtualButton(stick, SDL_CONTROLLER_BUTTON_A.rawValue, 1)
                done.press()
                later(0.3) {
                    SDL_JoystickSetVirtualButton(stick, SDL_CONTROLLER_BUTTON_A.rawValue, 0)
                    isUp = true
                }
            }
            later(0.05, press)
            // True when a setting changed: the game then starts again.
            #expect(hostSettings() == (style != nil))
            #expect(isUp)
        }

        /// A pulse with no motor to play it is no error.
        @Test func aPulseWithNoMotorIsNoError() {
            hostRumble(1, 1, 0.1)
            #expect(rumbleError == nil)
        }
    }
}
