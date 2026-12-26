#if !os(tvOS)
import Testing
import UIKit
@testable import Zelda3

extension AppTests {
    /// The on-screen controls, touched by fingers that the test makes up.
    @MainActor final class TouchControlsTests {
        private final class Finger: UITouch {
            var place = CGPoint.zero
            override func location(in view: UIView?) -> CGPoint { place }
        }

        private let game = UIView()
        private let window: UIWindow
        private let before = UserDefaults.standard.string(forKey: TouchControls.key)

        init() throws {
            window = UIWindow(windowScene: try #require(appScene))
            window.rootViewController = UIViewController()
            window.makeKeyAndVisible()
            UserDefaults.standard.set("On", forKey: TouchControls.key)
            _ = hostTouchButtons()
            window.layoutIfNeeded()
        }

        isolated deinit {
            UserDefaults.standard.set(before, forKey: TouchControls.key)
            _ = hostTouchButtons()
            window.isHidden = true
        }

        private var controls: UIView { get throws { try #require(gameView?.subviews.first { $0.subviews.count == 12 }) } }

        private func button(_ name: String) throws -> UIView { try #require(controls.subviews.first { $0.accessibilityLabel == name }) }

        private func finger(at place: CGPoint) throws -> Finger {
            let finger = Finger()
            finger.place = place
            try controls.touchesBegan([finger], with: nil)
            return finger
        }

        /// The joypad's bits of the SNES buttons, as `HandleCommand` in `src/main.c` has them.
        static let bits: [(String, Int32)] = [("Up", 16), ("Down", 32), ("Left", 64), ("Right", 128), ("X", 512), ("B", 1), ("Y", 2), ("A", 256),
                                              ("L", 1024), ("R", 2048), ("Select", 4), ("Start", 8)]

        @Test func eachButtonIsAButtonOfTheGame() throws {
            for (name, bit) in Self.bits {
                let finger = try finger(at: button(name).center)
                #expect(hostTouchButtons() == bit, "\(name)")
                #expect(hostTouchButtons() == bit, "\(name) stays down")
                try controls.touchesEnded([finger], with: nil)
                #expect(hostTouchButtons() == 0, "\(name) is up")
            }
        }

        @Test func aTapThatEndsBetweenTwoFramesCounts() throws {
            try controls.touchesEnded([finger(at: button("A").center)], with: nil)
            #expect(hostTouchButtons() == 256)
            #expect(hostTouchButtons() == 0)
        }

        @Test func theThumbSteersInEightDirectionsAndPastThePad() throws {
            let middle = try CGPoint(x: button("Up").center.x, y: button("Left").center.y)
            let thumb = try finger(at: button("Right").center)
            let clockwise: [Int32] = [128, 128 | 32, 32, 32 | 64, 64, 64 | 16, 16, 16 | 128]
            for far in [40.0, 300] {
                for (eighth, bits) in clockwise.enumerated() {
                    let angle = Double(eighth) * .pi / 4
                    thumb.place = CGPoint(x: middle.x + far * cos(angle), y: middle.y + far * sin(angle))
                    try controls.touchesMoved([thumb], with: nil)
                    _ = hostTouchButtons()
                    #expect(hostTouchButtons() == bits, "\(eighth) at \(far)")
                }
            }
            thumb.place = middle
            try controls.touchesMoved([thumb], with: nil)
            _ = hostTouchButtons()
            #expect(hostTouchButtons() == 0)
            try controls.touchesCancelled([thumb], with: nil)
        }

        @Test func twoThumbsPlayAndOneRollsToTheNextButton() throws {
            let left = try finger(at: button("Left").center), right = try finger(at: button("B").center)
            #expect(hostTouchButtons() == 64 | 1)
            right.place = try button("Y").center
            try controls.touchesMoved([right], with: nil)
            _ = hostTouchButtons()
            #expect(hostTouchButtons() == 64 | 2)
            try controls.touchesEnded([left], with: nil)
            #expect(hostTouchButtons() == 2)
            try controls.touchesEnded([right], with: nil)
        }

        @Test func aThumbThatLiftsLeavesThePadToTheOtherOne() throws {
            let thumb = try finger(at: button("Left").center)
            try controls.touchesEnded([finger(at: button("A").center)], with: nil)
            _ = hostTouchButtons()
            // Past the pad, where only the thumb that has the pad steers.
            thumb.place.x -= 300
            try controls.touchesMoved([thumb], with: nil)
            #expect(hostTouchButtons() == 64)
            try controls.touchesEnded([thumb], with: nil)
            // These fingers do not go through UIKit, which gives a view one finger at a time without this.
            #expect(try controls.isMultipleTouchEnabled)
        }

        /// The buttons are clear of the camera and of each other on every screen the app runs on.
        @Test(arguments: [(CGSize(width: 844, height: 390), UIEdgeInsets(top: 0, left: 47, bottom: 21, right: 47)),
                          (CGSize(width: 1366, height: 1024), UIEdgeInsets(top: 24, left: 0, bottom: 20, right: 0)),
                          (CGSize(width: 480, height: 420), .zero), (CGSize(width: 320, height: 480), UIEdgeInsets(top: 20, left: 0, bottom: 0, right: 0))])
        func theControlsFitTheScreen(size: CGSize, safe: UIEdgeInsets) throws {
            let controls = try controls, root = try #require(window.rootViewController)
            root.additionalSafeAreaInsets = safe
            // The device's own safe area comes on top of the test's.
            let own = window.safeAreaInsets
            window.frame.size = CGSize(width: size.width + own.left + own.right, height: size.height + own.top + own.bottom)
            window.layoutIfNeeded()
            controls.layoutIfNeeded()
            let area = controls.bounds.inset(by: controls.safeAreaInsets).insetBy(dx: -0.5, dy: -0.5)
            let frames = controls.subviews.map(\.frame)
            #expect(frames.allSatisfy(area.contains), "\(frames) in \(area)")
            #expect(frames.allSatisfy { min($0.width, $0.height) > 12 }, "large enough for a finger: \(frames.map(\.size))")
            // The buttons of a diamond touch at their corners only.
            for (index, frame) in frames.enumerated() {
                for other in frames[(index + 1)...] {
                    let shared = frame.intersection(other)
                    #expect(shared.isNull || shared.width * shared.height < frame.width * frame.height * 0.02, "\(frame) \(other)")
                }
            }
            // A touch beside the controls goes to the game, which shows the gear.
            #expect(!controls.point(inside: CGPoint(x: controls.bounds.midX, y: 4), with: nil))
            #expect(try controls.point(inside: button("A").center, with: nil))
            // The HUD moves by the camera's part of the width.
            var insets: [Float] = [-1, -1]
            hostSideInsets(&insets)
            #expect(insets == [Float(controls.safeAreaInsets.left / controls.bounds.width), Float(controls.safeAreaInsets.right / controls.bounds.width)])
        }

        /// The system's bar is off on a closed iPhone Duo, so its camera is at the left end of a strip at the top.
        @Test func theHudIsClearOfTheCameraWithoutTheSystemsBar() throws {
            guard #available(iOS 27.1, *) else { return }
            final class Full: UIViewController {
                override var preferredVerticalBarBehavior: UIVerticalBarBehavior { .disabled }
            }
            window.rootViewController = Full()
            window.rootViewController?.additionalSafeAreaInsets.top = 100
            window.layoutIfNeeded()
            let game = try #require(gameView)
            var insets: [Float] = [-1, -1]
            hostSideInsets(&insets)
            #expect(insets == [Float(game.safeAreaInsets.top / game.bounds.width), Float(game.safeAreaInsets.right / game.bounds.width)])
        }

        /// The on-screen L toggles the lock-on. L on a controller or a keyboard does what the setting says.
        @Test func eachLHasItsTargetingType() {
            let hold = UInt32(kFeatures1_LockOn | kFeatures1_ItemBar), toggle = hold | UInt32(kFeatures1_LockOnToggle)
            let l: Int32 = 1024, a: Int32 = 256
            for now in [hold, toggle] {
                for setting in [hold, toggle] {
                    #expect(LockOn_ChooseType(now, setting, 0, l | a) == toggle, "on the screen")
                    #expect(LockOn_ChooseType(now, setting, l | a, 0) == setting, "on a controller")
                    #expect(LockOn_ChooseType(now, setting, l, l) == toggle, "on both")
                    #expect(LockOn_ChooseType(now, setting, a, a) == now, "no L: the type stays for the lock that is on")
                }
            }
            #expect(LockOn_ChooseType(0, 0, 0, l) == 0, "Classic has no lock")
        }

        @Test func offHidesTheControls() throws {
            _ = try finger(at: button("A").center)
            UserDefaults.standard.set("Off", forKey: TouchControls.key)
            #expect(hostTouchButtons() == 0)
            #expect(try controls.isHidden)
            UserDefaults.standard.set("On", forKey: TouchControls.key)
            #expect(hostTouchButtons() == 0, "the finger from before does not count")
            #expect(try !controls.isHidden)
            UserDefaults.standard.removeObject(forKey: TouchControls.key)
            #expect(TouchControls.standard == (UIDevice.current.userInterfaceIdiom == .pad ? .off : .automatic))
        }
    }
}
#endif
