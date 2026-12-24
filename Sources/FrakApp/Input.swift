import AppKit
import BBCController
import CoreHaptics
import FrakCore
import GameController
import simd

enum InputDevice {
    case keyboard, mouse, playstation, xbox, gamepad
}

/// How the player plays besides the keyboard, chosen with F8: keyboard only (the default), or a joystick /
/// game controller as well. The keyboard always works.
typealias ControlMode = BBCControlMode

struct MenuInput {
    var up = false, down = false, left = false, right = false
    var confirm = false, back = false, pause = false
}

/// Unifies the keyboard, the mouse and PS5 DualSense / Xbox gamepads; the mouse and the controller only count when
/// switched on (F8).
final class InputManager {
    private(set) var lastDevice: InputDevice = .keyboard
    private(set) var controllerName: String?

    private var keys = Set<UInt16>()
    private var pressedThisFrame = Set<UInt16>()
    var typedCharacters: [Character] = []

    var mousePoint: CGPoint?
    /// The mouse and the controller only count when the player has switched them on (F8).
    private(set) var mouseEnabled = false
    private(set) var controllerEnabled = false

    let controllerMonitor = BBCControllerMonitor()
    var hasController: Bool { controllerMonitor.hasController }
    var controllerBattery: BBCControllerBattery? { controllerMonitor.battery }
    private weak var controller: GCController?
    private var prevButtons: [String: Bool] = [:]
    private var prevStickX: Float = 0
    private var stickReturning = false
    private var haptics: CHHapticEngine?
    private var lastLight = SIMD3<Float>(-1, -1, -1)

    init() {
        NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in
            self?.pickController()
        }
        NotificationCenter.default.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            self?.pickController()
        }
        GCController.shouldMonitorBackgroundEvents = false
        GCController.startWirelessControllerDiscovery(completionHandler: nil)
        pickController()
    }

    private func pickController() {
        controllerMonitor.refreshController()
        let pick = controllerMonitor.controller
        if pick !== controller {
            controller = pick
            controllerName = pick?.vendorName
            setupHaptics()
            lastLight = SIMD3(-1, -1, -1)
            if let p = pick, controllerEnabled { lastDevice = Self.kind(of: p) }
        }
    }

    private static func kind(of c: GCController) -> InputDevice {
        if c.extendedGamepad is GCDualSenseGamepad || c.extendedGamepad is GCDualShockGamepad { return .playstation }
        if c.extendedGamepad is GCXboxGamepad { return .xbox }
        let name = (c.vendorName ?? "").lowercased()
        if name.contains("dualsense") || name.contains("dualshock") || name.contains("wireless controller") { return .playstation }
        if name.contains("xbox") { return .xbox }
        return .gamepad
    }

    // MARK: - View Events

    func keyDown(_ code: UInt16, characters: String?, isPlaying: Bool) {
        if !keys.contains(code) { pressedThisFrame.insert(code) }
        keys.insert(code)
        if let c = characters { typedCharacters.append(contentsOf: c) }
        if Self.gameKeys.contains(code) { lastDevice = .keyboard }
    }

    func keyUp(_ code: UInt16) { keys.remove(code) }

    func flagsChanged(_ flags: NSEvent.ModifierFlags) {
        let shiftDown = flags.contains(.shift)
        if shiftDown && !keys.contains(K.shift) {
            pressedThisFrame.insert(K.shift)
            keys.insert(K.shift)
        } else if !shiftDown {
            keys.remove(K.shift)
        }
    }

    func mouseMoved(to point: CGPoint, delta: CGFloat) {
        guard mouseEnabled else { return }
        mousePoint = point
        if delta > 3 { lastDevice = .mouse }
    }

    /// Switches the mouse and the controller on or off (F8); the keyboard always works.
    func setDevices(mouse: Bool, controller enable: Bool) {
        guard mouse != mouseEnabled || enable != controllerEnabled else { return }
        mouseEnabled = mouse
        controllerEnabled = enable
        clearAll()
        mousePoint = nil
        lastDevice = enable ? (controller.map(Self.kind(of:)) ?? .gamepad) : (mouse ? .mouse : .keyboard)
    }

    func wasPressed(_ code: UInt16) -> Bool { pressedThisFrame.contains(code) }

    func isHeld(_ code: UInt16) -> Bool { keys.contains(code) }

    /// Space, Return or A has just started the game, and must be let go before it does anything in it.
    func dropStartKeys() {
        for k in [K.space, K.enter, K.keypadEnter] {
            keys.remove(k)
            pressedThisFrame.remove(k)
        }
        startHeld = true
    }

    private var startHeld = false
    private func padA(_ pad: GCExtendedGamepad) -> Bool {
        if !pad.buttonA.isPressed { startHeld = false }
        return pad.buttonA.isPressed && !startHeld
    }

    func clearAll() {
        keys.removeAll()
        pressedThisFrame.removeAll()
        typedCharacters.removeAll()
        prevStickX = 0
        stickReturning = false
    }

    func endFrame() {
        pressedThisFrame.removeAll()
        typedCharacters.removeAll()
    }

    // MARK: - Gameplay & Menu Sampling

    func sampleGameplay(engine: FrakEngine, dt: Double = 1.0 / 60.0) -> InputState {
        var inp = InputState()
        let keyLeft = isHeld(K.left) || isHeld(K.a)
        let keyRight = isHeld(K.right) || isHeld(K.d)
        inp.left = keyLeft
        inp.right = keyRight
        inp.up = isHeld(K.up) || isHeld(K.w)
        inp.down = isHeld(K.down) || isHeld(K.s)
        inp.jumpHeld = isHeld(K.z) || isHeld(K.up) || isHeld(K.w)
        inp.jumpPressed = wasPressed(K.z) || (!engine.trogg.onLadder && (wasPressed(K.up) || wasPressed(K.w)))
        inp.fireHeld = isHeld(K.space) || isHeld(K.x) || isHeld(K.shift)
        inp.firePressed = wasPressed(K.space) || wasPressed(K.x) || wasPressed(K.shift)

        if controllerEnabled, let pad = controllerMonitor.extendedGamepad {
            func edge(_ k: String, _ now: Bool) -> Bool {
                let was = prevButtons[k] ?? false
                prevButtons[k] = now
                return now && !was
            }
            var used = false
            let dpadLeft = pad.dpad.left.isPressed
            let dpadRight = pad.dpad.right.isPressed
            if dpadLeft  { inp.left = true; used = true }
            if dpadRight { inp.right = true; used = true }

            let digitalX: Double = ((keyLeft || dpadLeft) ? -1.0 : 0.0) + ((keyRight || dpadRight) ? 1.0 : 0.0)

            let lx = pad.leftThumbstick.xAxis.value, ly = pad.leftThumbstick.yAxis.value
            let absX = abs(lx), prevAbs = abs(prevStickX)
            let returnRate = (prevAbs - absX) / max(0.004, Float(dt))
            if absX < 0.36 || (lx * prevStickX < 0) {
                stickReturning = false
            } else if absX < 0.88 && returnRate > 2.2 {
                stickReturning = true
            } else if stickReturning && absX > prevAbs + 0.04 && absX >= 0.40 {
                stickReturning = false
            }
            prevStickX = lx

            if digitalX != 0 {
                inp.moveX = digitalX
            } else if !stickReturning && absX >= 0.36 {
                let t = min(Float(1.0), (absX - 0.36) / (0.92 - 0.36))
                let mag = 0.36 + 0.64 * (t * t)
                inp.moveX = Double(lx < 0 ? -mag : mag)
                if lx < 0 { inp.left = true } else { inp.right = true }
                used = true
            } else {
                inp.moveX = 0.0
            }

            if ly >  0.40 || pad.dpad.up.isPressed    { inp.up = true; used = true }
            if ly < -0.40 || pad.dpad.down.isPressed  { inp.down = true; used = true }

            let jumpNow = padA(pad)
            if jumpNow { inp.jumpHeld = true; used = true }
            if edge("gp_jump", jumpNow) { inp.jumpPressed = true; used = true }

            let fireX = pad.buttonX.isPressed
            let fireB = pad.buttonB.isPressed
            let fireR1 = pad.rightShoulder.isPressed
            let fireR2 = pad.rightTrigger.value > 0.30
            if fireX || fireB || fireR1 || fireR2 { inp.fireHeld = true; used = true }
            if edge("gp_fire_x", fireX) || edge("gp_fire_b", fireB) || edge("gp_fire_r1", fireR1) || edge("gp_fire_r2", fireR2) {
                inp.firePressed = true
                used = true
            }

            if used { lastDevice = controller.map(Self.kind(of:)) ?? .gamepad }
        } else {
            inp.moveX = ((keyLeft ? -1.0 : 0.0) + (keyRight ? 1.0 : 0.0))
        }
        return inp
    }

    func consumeControllerPauseEdge() -> Bool {
        guard controllerEnabled, let pad = controllerMonitor.extendedGamepad else { return false }
        let now = pad.buttonMenu.isPressed
        let was = prevButtons["gp_menu"] ?? false
        prevButtons["gp_menu"] = now
        if now && !was {
            lastDevice = controller.map(Self.kind(of:)) ?? .gamepad
            return true
        }
        return false
    }

    func menu() -> MenuInput {
        var m = MenuInput()
        m.up = wasPressed(K.up) || wasPressed(K.w)
        m.down = wasPressed(K.down) || wasPressed(K.s)
        m.left = wasPressed(K.left) || wasPressed(K.a)
        m.right = wasPressed(K.right) || wasPressed(K.d)
        m.confirm = wasPressed(K.enter) || wasPressed(K.keypadEnter) || wasPressed(K.space)
        m.back = wasPressed(K.esc)
        m.pause = wasPressed(K.esc) || wasPressed(K.p)

        if controllerEnabled, let pad = controllerMonitor.extendedGamepad {
            func edge(_ key: String, _ now: Bool) -> Bool {
                let was = prevButtons[key] ?? false
                prevButtons[key] = now
                return now && !was
            }
            let ly = pad.leftThumbstick.yAxis.value, lx = pad.leftThumbstick.xAxis.value
            if edge("m_up", pad.dpad.up.isPressed || ly > 0.6) { m.up = true }
            if edge("m_down", pad.dpad.down.isPressed || ly < -0.6) { m.down = true }
            if edge("m_left", pad.dpad.left.isPressed || lx < -0.6) { m.left = true }
            if edge("m_right", pad.dpad.right.isPressed || lx > 0.6) { m.right = true }
            if edge("m_a", pad.buttonA.isPressed) { m.confirm = true }
            if edge("m_b", pad.buttonB.isPressed) { m.back = true }
            if edge("m_menu", pad.buttonMenu.isPressed) { m.pause = true }
        }
        return m
    }

    // MARK: - CoreHaptics + DualSense Light Bar

    private func setupHaptics() {
        haptics?.stop(completionHandler: nil)
        haptics = controller?.haptics?.createEngine(withLocality: .handles)
        try? haptics?.start()
    }

    func rumble(intensity: Float, sharpness: Float, duration: Double) {
        guard controllerEnabled, let haptics else { return }
        let i = CHHapticEventParameter(parameterID: .hapticIntensity, value: max(0.05, min(1, intensity)))
        let s = CHHapticEventParameter(parameterID: .hapticSharpness, value: max(0, min(1, sharpness)))
        let ev = CHHapticEvent(eventType: .hapticTransient, parameters: [i, s], relativeTime: 0, duration: duration)
        if let pat = try? CHHapticPattern(events: [ev], parameters: []), let pl = try? haptics.makePlayer(with: pat) {
            try? pl.start(atTime: 0)
        }
    }

    func updateLightBar(palette: LevelPalette, lightsOut: Bool, isDying: Bool) {
        guard controllerEnabled, let light = controllerMonitor.controller?.light else { return }
        var target = SIMD3<Float>(palette.trimAccent.r, palette.trimAccent.g, palette.trimAccent.b) * 0.75
        if isDying {
            target = SIMD3(1, 0.12, 0.08)
        } else if lightsOut {
            target = SIMD3(0.06, 0.06, 0.18)
        }
        if simd_distance(target, lastLight) > 0.04 {
            lastLight = target
            light.color = GCColor(red: target.x, green: target.y, blue: target.z)
        }
    }

    enum K {
        static let left: UInt16 = 123, right: UInt16 = 124, down: UInt16 = 125, up: UInt16 = 126
        static let a: UInt16 = 0, s: UInt16 = 1, d: UInt16 = 2, w: UInt16 = 13
        static let z: UInt16 = 6, x: UInt16 = 7
        static let f: UInt16 = 3, g: UInt16 = 5, m: UInt16 = 46, p: UInt16 = 35
        static let space: UInt16 = 49, shift: UInt16 = 56, enter: UInt16 = 36, keypadEnter: UInt16 = 76
        static let esc: UInt16 = 53, delete: UInt16 = 51
    }

    private static let gameKeys: Set<UInt16> = [K.left, K.right, K.up, K.down, K.a, K.s, K.d, K.w, K.z, K.x, K.space, K.shift]
}
