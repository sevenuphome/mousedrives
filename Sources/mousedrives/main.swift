import ApplicationServices
import Foundation
import IOKit.hid

struct MouseDrivesError: Error, CustomStringConvertible {
    let description: String
}

struct Config: Codable {
    var devices: [DeviceConfig]

    static let sample = Config(devices: [
        DeviceConfig(
            nameContains: "Naga",
            vendorId: nil,
            productId: nil,
            bindings: [
                ButtonBinding(page: 9, usage: 1, action: .mouseButton(4)),
                ButtonBinding(page: 9, usage: 2, action: .mouseButton(5)),
                ButtonBinding(page: 9, usage: 3, action: .mouseButton(6)),
                ButtonBinding(page: 9, usage: 4, action: .mouseButton(7)),
                ButtonBinding(page: 9, usage: 5, action: .mouseButton(8)),
                ButtonBinding(page: 9, usage: 6, action: .mouseButton(9)),
                ButtonBinding(page: 9, usage: 7, action: .mouseButton(10)),
                ButtonBinding(page: 9, usage: 8, action: .mouseButton(11)),
                ButtonBinding(page: 9, usage: 9, action: .mouseButton(12)),
                ButtonBinding(page: 9, usage: 10, action: .mouseButton(13)),
                ButtonBinding(page: 9, usage: 11, action: .mouseButton(14)),
                ButtonBinding(page: 9, usage: 12, action: .mouseButton(15))
            ]
        )
    ])
}

struct DeviceConfig: Codable {
    var nameContains: String?
    var vendorId: Int?
    var productId: Int?
    var bindings: [ButtonBinding]
}

struct ButtonBinding: Codable {
    var page: Int
    var usage: Int
    var action: Action
}

enum Action: Codable {
    case shortcut(key: String, modifiers: [String])
    case text(String)
    case shell(String)
    case mouseButton(Int)
    case mouseClick(Int)

    enum CodingKeys: String, CodingKey {
        case type
        case key
        case modifiers
        case value
        case command
        case button
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)

        switch type {
        case "shortcut":
            self = .shortcut(
                key: try container.decode(String.self, forKey: .key),
                modifiers: try container.decodeIfPresent([String].self, forKey: .modifiers) ?? []
            )
        case "text":
            self = .text(try container.decode(String.self, forKey: .value))
        case "shell":
            self = .shell(try container.decode(String.self, forKey: .command))
        case "mouseButton":
            self = .mouseButton(try container.decode(Int.self, forKey: .button))
        case "mouseClick":
            self = .mouseClick(try container.decode(Int.self, forKey: .button))
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: container,
                debugDescription: "Unsupported action type: \(type)"
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)

        switch self {
        case let .shortcut(key, modifiers):
            try container.encode("shortcut", forKey: .type)
            try container.encode(key, forKey: .key)
            try container.encode(modifiers, forKey: .modifiers)
        case let .text(value):
            try container.encode("text", forKey: .type)
            try container.encode(value, forKey: .value)
        case let .shell(command):
            try container.encode("shell", forKey: .type)
            try container.encode(command, forKey: .command)
        case let .mouseButton(button):
            try container.encode("mouseButton", forKey: .type)
            try container.encode(button, forKey: .button)
        case let .mouseClick(button):
            try container.encode("mouseClick", forKey: .type)
            try container.encode(button, forKey: .button)
        }
    }
}

struct DeviceInfo {
    let name: String
    let vendorId: Int?
    let productId: Int?

    func matches(_ config: DeviceConfig) -> Bool {
        if let nameContains = config.nameContains,
           !name.localizedCaseInsensitiveContains(nameContains) {
            return false
        }

        if let vendorId = config.vendorId, self.vendorId != vendorId {
            return false
        }

        if let productId = config.productId, self.productId != productId {
            return false
        }

        return true
    }
}

struct HIDButton: Hashable {
    let page: Int
    let usage: Int
}

final class MouseDrives {
    private let mode: Mode
    private let config: Config
    private let manager: IOHIDManager
    private var bindingsByDevice = [IOHIDDevice: [HIDButton: Action]]()
    private var listenedDevices = Set<IOHIDDevice>()
    private var printedListenDeviceKeys = Set<String>()
    private var activeMouseButtonsByDevice = [IOHIDDevice: Set<Int>]()
    private var lastTriggerByButton = [HIDButton: CFAbsoluteTime]()

    init(mode: Mode, config: Config) {
        self.mode = mode
        self.config = config
        self.manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    func run() throws {
        IOHIDManagerSetDeviceMatchingMultiple(manager, [
            [
                kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
                kIOHIDDeviceUsageKey: kHIDUsage_GD_Mouse
            ] as CFDictionary,
            [
                kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
                kIOHIDDeviceUsageKey: kHIDUsage_GD_Pointer
            ] as CFDictionary,
            [
                kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
                kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard
            ] as CFDictionary,
            [
                kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
                kIOHIDDeviceUsageKey: kHIDUsage_GD_Keypad
            ] as CFDictionary,
            [
                kIOHIDDeviceUsagePageKey: 12,
                kIOHIDDeviceUsageKey: 1
            ] as CFDictionary
        ] as CFArray)

        let openResult = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard openResult == kIOReturnSuccess else {
            throw MouseDrivesError(description: "Could not open HID manager: \(openResult)")
        }

        if mode == .list {
            listDevices()
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            return
        }

        IOHIDManagerRegisterDeviceMatchingCallback(manager, deviceMatchedCallback, Unmanaged.passUnretained(self).toOpaque())
        IOHIDManagerRegisterDeviceRemovalCallback(manager, deviceRemovedCallback, Unmanaged.passUnretained(self).toOpaque())
        IOHIDManagerRegisterInputValueCallback(manager, inputValueCallback, Unmanaged.passUnretained(self).toOpaque())
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)

        switch mode {
        case .listen:
            print("Listening for mouse buttons. Press Ctrl-C to stop.")
        case .rawListen:
            print("Listening for raw Naga HID events. Press Ctrl-C to stop.")
        case .run:
            warnIfAccessibilityPermissionMissing()
            KeyboardSuppressor.start()
            print("Running mouse mappings. Press Ctrl-C to stop.")
        case .list:
            break
        }

        CFRunLoopRun()
    }

    private func listDevices() {
        guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>, !devices.isEmpty else {
            print("No mouse devices found.")
            return
        }

        let unique = Dictionary(grouping: devices.map(DeviceInfo.init(device:)), by: uniqueKey)
            .compactMap(\.value.first)
            .sorted { $0.name < $1.name }

        for device in unique {
            print(format(device: device))
        }
    }

    func matched(device: IOHIDDevice) {
        let info = DeviceInfo(device: device)

        switch mode {
        case .list:
            print(format(device: info))
        case .listen, .rawListen:
            guard config.devices.contains(where: { info.matches($0) }) else {
                return
            }

            listenedDevices.insert(device)
            let key = uniqueKey(for: info)
            if !printedListenDeviceKeys.contains(key) {
                printedListenDeviceKeys.insert(key)
                print("Device: \(format(device: info))")
            }
        case .run:
            let actions = config.devices
                .filter { info.matches($0) }
                .flatMap(\.bindings)
                .reduce(into: [HIDButton: Action]()) { result, binding in
                    result[HIDButton(page: binding.page, usage: binding.usage)] = binding.action
                }

            if !actions.isEmpty {
                bindingsByDevice[device] = actions
                print("Mapped \(actions.count) buttons for \(info.name)")
            }
        }
    }

    func removed(device: IOHIDDevice) {
        bindingsByDevice.removeValue(forKey: device)
        listenedDevices.remove(device)
        activeMouseButtonsByDevice.removeValue(forKey: device)
    }

    func input(device: IOHIDDevice, value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        let page = Int(IOHIDElementGetUsagePage(element))
        let usage = Int(IOHIDElementGetUsage(element))
        let pressed = IOHIDValueGetIntegerValue(value) != 0

        guard usage > 0 else {
            return
        }

        guard isMappableInput(page: page) else {
            return
        }

        switch mode {
        case .listen, .rawListen:
            guard listenedDevices.contains(device) else {
                return
            }

            let info = DeviceInfo(device: device)
            if mode == .rawListen {
                print("\(Date()) \(info.name): page=\(page) usage=\(usage) value=\(IOHIDValueGetIntegerValue(value))")
            } else if pressed {
                print("\(info.name): page=\(page) usage=\(usage)")
            }
        case .run:
            if isKeyboardArrayRelease(page: page, usage: usage, pressed: pressed) {
                releaseActiveMouseButtons(for: device)
                return
            }

            let button = HIDButton(page: page, usage: usage)
            guard let action = bindingsByDevice[device]?[button] else {
                return
            }

            guard shouldRun(button: button, pressed: pressed) else {
                return
            }

            if pressed, page == kHIDPage_KeyboardOrKeypad {
                KeyboardSuppressor.suppress(hidUsage: usage)
            }

            run(action, pressed: pressed, device: device)
        case .list:
            break
        }
    }

    private func run(_ action: Action, pressed: Bool, device: IOHIDDevice) {
        switch action {
        case let .shortcut(key, modifiers):
            guard pressed else {
                return
            }

            Keyboard.send(key: key, modifiers: modifiers)
        case let .text(value):
            guard pressed else {
                return
            }

            Keyboard.type(value)
        case let .shell(command):
            guard pressed else {
                return
            }

            Process.detached(command)
        case let .mouseButton(button):
            Mouse.send(button: button, pressed: pressed)
            if pressed {
                activeMouseButtonsByDevice[device, default: []].insert(button)
            } else {
                activeMouseButtonsByDevice[device]?.remove(button)
            }
        case let .mouseClick(button):
            guard pressed else {
                return
            }

            Mouse.click(button: button)
        }
    }

    private func releaseActiveMouseButtons(for device: IOHIDDevice) {
        guard let buttons = activeMouseButtonsByDevice[device], !buttons.isEmpty else {
            return
        }

        for button in buttons {
            Mouse.send(button: button, pressed: false)
        }

        activeMouseButtonsByDevice[device] = []
    }

    private func shouldRun(button: HIDButton, pressed: Bool) -> Bool {
        guard pressed else {
            return true
        }

        let now = CFAbsoluteTimeGetCurrent()
        if let lastTrigger = lastTriggerByButton[button], now - lastTrigger < 0.25 {
            return false
        }

        lastTriggerByButton[button] = now
        return true
    }

    private func format(device: DeviceInfo) -> String {
        let vendor = device.vendorId.map { String(format: "0x%04x", $0) } ?? "unknown"
        let product = device.productId.map { String(format: "0x%04x", $0) } ?? "unknown"
        return "\(device.name) vendor=\(vendor) product=\(product)"
    }

    private func uniqueKey(for device: DeviceInfo) -> String {
        "\(device.name)|\(device.vendorId ?? -1)|\(device.productId ?? -1)"
    }

    private func isMappableInput(page: Int) -> Bool {
        page == kHIDPage_Button || page == kHIDPage_KeyboardOrKeypad || page == 12 || page >= 0xff00
    }

    private func isKeyboardArrayRelease(page: Int, usage: Int, pressed: Bool) -> Bool {
        page == kHIDPage_KeyboardOrKeypad && pressed && usage == Int(UInt32.max)
    }

    private func warnIfAccessibilityPermissionMissing() {
        guard !AXIsProcessTrusted() else {
            return
        }

        print("Accessibility permission is required to send shortcuts.")
        print("Open System Settings > Privacy & Security > Accessibility, then allow Terminal or the built binary.")
    }
}

enum Mode {
    case run
    case listen
    case rawListen
    case list
}

enum Keyboard {
    static func send(key: String, modifiers: [String]) {
        guard let keyCode = keyCodes[key.lowercased()] else {
            fputs("Unknown key in config: \(key)\n", stderr)
            return
        }

        let flags = modifiers.reduce(CGEventFlags()) { partial, modifier in
            partial.union(flag(for: modifier))
        }

        let source = CGEventSource(stateID: .hidSystemState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        down?.flags = flags
        up?.flags = flags
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }

    static func keyCode(forHIDUsage usage: Int) -> CGKeyCode? {
        hidUsageKeyCodes[usage]
    }

    static func type(_ text: String) {
        for scalar in text.unicodeScalars {
            let source = CGEventSource(stateID: .hidSystemState)
            let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true)
            let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
            var value = UniChar(scalar.value)
            down?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &value)
            up?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &value)
            down?.post(tap: .cghidEventTap)
            up?.post(tap: .cghidEventTap)
        }
    }

    private static func flag(for modifier: String) -> CGEventFlags {
        switch modifier.lowercased() {
        case "command", "cmd", "meta":
            return .maskCommand
        case "shift":
            return .maskShift
        case "option", "alt":
            return .maskAlternate
        case "control", "ctrl":
            return .maskControl
        case "function", "fn":
            return .maskSecondaryFn
        default:
            return []
        }
    }

    private static let keyCodes: [String: CGKeyCode] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7,
        "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15,
        "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22,
        "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29,
        "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "return": 36,
        "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43,
        "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49,
        "`": 50, "delete": 51, "escape": 53, "esc": 53, "left": 123,
        "right": 124, "down": 125, "up": 126, "f1": 122, "f2": 120,
        "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100,
        "f9": 101, "f10": 109, "f11": 103, "f12": 111
    ]

    private static let hidUsageKeyCodes: [Int: CGKeyCode] = [
        30: 18,
        31: 19,
        32: 20,
        33: 21,
        34: 23,
        35: 22,
        36: 26,
        37: 28,
        38: 25,
        39: 29,
        45: 27,
        46: 24
    ]
}

final class KeyboardSuppressor {
    nonisolated(unsafe) private static var eventTap: CFMachPort?
    nonisolated(unsafe) private static var suppressedUntilByKeyCode = [CGKeyCode: CFAbsoluteTime]()

    static var eventTapPort: CFMachPort? {
        eventTap
    }

    static func start() {
        guard eventTap == nil else {
            return
        }

        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: keyboardSuppressorCallback,
            userInfo: nil
        ) else {
            print("Could not create keyboard suppression event tap. Check Input Monitoring and Accessibility permissions.")
            return
        }

        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, CFRunLoopMode.commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    static func suppress(hidUsage: Int) {
        guard let keyCode = Keyboard.keyCode(forHIDUsage: hidUsage) else {
            return
        }

        suppressedUntilByKeyCode[keyCode] = CFAbsoluteTimeGetCurrent() + 5.0
    }

    static func shouldSuppress(event: CGEvent) -> Bool {
        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        let now = CFAbsoluteTimeGetCurrent()

        guard let suppressedUntil = suppressedUntilByKeyCode[keyCode], suppressedUntil >= now else {
            suppressedUntilByKeyCode.removeValue(forKey: keyCode)
            return false
        }

        return true
    }
}

enum Mouse {
    static func click(button: Int) {
        send(button: button, pressed: true)
        usleep(80_000)
        send(button: button, pressed: false)
    }

    static func send(button: Int, pressed: Bool) {
        guard button > 0 else {
            fputs("Mouse button numbers start at 1.\n", stderr)
            return
        }

        let source = CGEventSource(stateID: .hidSystemState)
        let location = CGEvent(source: source)?.location ?? .zero
        guard let cgButton = CGMouseButton(rawValue: UInt32(button - 1)) else {
            fputs("Unsupported mouse button: \(button)\n", stderr)
            return
        }

        let type = eventType(button: button, pressed: pressed)
        let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: location, mouseButton: cgButton)
        event?.setIntegerValueField(CGEventField.mouseEventButtonNumber, value: Int64(button - 1))
        event?.post(tap: CGEventTapLocation.cghidEventTap)
    }

    private static func eventType(button: Int, pressed: Bool) -> CGEventType {
        switch button {
        case 1:
            return pressed ? .leftMouseDown : .leftMouseUp
        case 2:
            return pressed ? .rightMouseDown : .rightMouseUp
        default:
            return pressed ? .otherMouseDown : .otherMouseUp
        }
    }
}

extension DeviceInfo {
    init(device: IOHIDDevice) {
        self.name = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? "Unknown mouse"
        self.vendorId = (IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? NSNumber)?.intValue
        self.productId = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? NSNumber)?.intValue
    }
}

extension Process {
    static func detached(_ command: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", command]

        do {
            try process.run()
        } catch {
            fputs("Could not run shell action: \(error)\n", stderr)
        }
    }
}

func deviceMatchedCallback(context: UnsafeMutableRawPointer?, result: IOReturn, sender: UnsafeMutableRawPointer?, device: IOHIDDevice) {
    guard let context else {
        return
    }

    Unmanaged<MouseDrives>
        .fromOpaque(context)
        .takeUnretainedValue()
        .matched(device: device)
}

func deviceRemovedCallback(context: UnsafeMutableRawPointer?, result: IOReturn, sender: UnsafeMutableRawPointer?, device: IOHIDDevice) {
    guard let context else {
        return
    }

    Unmanaged<MouseDrives>
        .fromOpaque(context)
        .takeUnretainedValue()
        .removed(device: device)
}

func inputValueCallback(context: UnsafeMutableRawPointer?, result: IOReturn, sender: UnsafeMutableRawPointer?, value: IOHIDValue) {
    guard let context, let sender else {
        return
    }

    Unmanaged<MouseDrives>
        .fromOpaque(context)
        .takeUnretainedValue()
        .input(device: unsafeBitCast(sender, to: IOHIDDevice.self), value: value)
}

func keyboardSuppressorCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let tap = KeyboardSuppressor.eventTapPort {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
        return Unmanaged.passUnretained(event)
    }

    guard type == .keyDown || type == .keyUp else {
        return Unmanaged.passUnretained(event)
    }

    if KeyboardSuppressor.shouldSuppress(event: event) {
        return nil
    }

    return Unmanaged.passUnretained(event)
}

func configURL() -> URL {
    FileManager.default
        .homeDirectoryForCurrentUser
        .appendingPathComponent(".config/mousedrives/config.json")
}

func loadConfig() throws -> Config {
    let url = configURL()

    guard FileManager.default.fileExists(atPath: url.path) else {
        return .sample
    }

    let data = try Data(contentsOf: url)
    return try JSONDecoder().decode(Config.self, from: data)
}

func installSampleConfig() throws {
    let url = configURL()
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)

    if FileManager.default.fileExists(atPath: url.path) {
        print("Config already exists: \(url.path)")
        return
    }

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(Config.sample)
    try data.write(to: url)
    print("Created \(url.path)")
}

func usage() {
    print("""
    mousedrives

    Commands:
      install-config   Write a starter config to ~/.config/mousedrives/config.json
      list             List connected HID input devices
      listen           Print button page/usage values as you press mouse buttons
      listen-raw       Print raw press/release HID values
      run              Run mappings from config
      send-mouse-click <n>
      send-mouse-down <n>
      send-mouse-up <n>
    """)
}

do {
    let command = CommandLine.arguments.dropFirst().first ?? "run"

    switch command {
    case "install-config":
        try installSampleConfig()
    case "list":
        try MouseDrives(mode: .list, config: try loadConfig()).run()
    case "listen":
        try MouseDrives(mode: .listen, config: try loadConfig()).run()
    case "listen-raw":
        try MouseDrives(mode: .rawListen, config: try loadConfig()).run()
    case "run":
        try MouseDrives(mode: .run, config: try loadConfig()).run()
    case "send-mouse-click":
        let button = Int(CommandLine.arguments.dropFirst(2).first ?? "") ?? 4
        Mouse.click(button: button)
    case "send-mouse-down":
        let button = Int(CommandLine.arguments.dropFirst(2).first ?? "") ?? 4
        Mouse.send(button: button, pressed: true)
    case "send-mouse-up":
        let button = Int(CommandLine.arguments.dropFirst(2).first ?? "") ?? 4
        Mouse.send(button: button, pressed: false)
    case "help", "--help", "-h":
        usage()
    default:
        usage()
        throw MouseDrivesError(description: "Unknown command: \(command)")
    }
} catch {
    fputs("\(error)\n", stderr)
    exit(1)
}
