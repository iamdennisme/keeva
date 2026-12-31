import AppKit
import ApplicationServices
import Carbon
import Foundation

// MARK: - Wire types & codec

final class AutoTypeUTF16Secret: Equatable, CustomStringConvertible, CustomDebugStringConvertible {
  private var buffer: [UniChar]

  init(_ string: String) {
    self.buffer = Array(string.utf16)
  }

  init(units: [UniChar]) {
    self.buffer = units
  }

  deinit {
    wipe()
  }

  var isEmpty: Bool { buffer.isEmpty }
  var count: Int { buffer.count }

  func withUnits<R>(_ body: ([UniChar]) throws -> R) rethrows -> R {
    try body(buffer)
  }

  func wipe() {
    AutoTypeCodec.wipe(&buffer)
  }

  var description: String {
    "AutoTypeUTF16Secret(count: \(buffer.count))"
  }

  var debugDescription: String {
    description
  }

  static func == (lhs: AutoTypeUTF16Secret, rhs: AutoTypeUTF16Secret) -> Bool {
    lhs.buffer == rhs.buffer
  }
}

enum AutoTypeHotkeyKey: String, CaseIterable, Equatable {
  case a, b, c, d, e, f, g, h, i, j, k, l, m
  case n, o, p, q, r, s, t, u, v, w, x, y, z
  case digit0, digit1, digit2, digit3, digit4
  case digit5, digit6, digit7, digit8, digit9
  case backquote
  case space
  case f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12

  var virtualKeyCode: UInt32 {
    let code: Int
    switch self {
    case .a: code = kVK_ANSI_A
    case .b: code = kVK_ANSI_B
    case .c: code = kVK_ANSI_C
    case .d: code = kVK_ANSI_D
    case .e: code = kVK_ANSI_E
    case .f: code = kVK_ANSI_F
    case .g: code = kVK_ANSI_G
    case .h: code = kVK_ANSI_H
    case .i: code = kVK_ANSI_I
    case .j: code = kVK_ANSI_J
    case .k: code = kVK_ANSI_K
    case .l: code = kVK_ANSI_L
    case .m: code = kVK_ANSI_M
    case .n: code = kVK_ANSI_N
    case .o: code = kVK_ANSI_O
    case .p: code = kVK_ANSI_P
    case .q: code = kVK_ANSI_Q
    case .r: code = kVK_ANSI_R
    case .s: code = kVK_ANSI_S
    case .t: code = kVK_ANSI_T
    case .u: code = kVK_ANSI_U
    case .v: code = kVK_ANSI_V
    case .w: code = kVK_ANSI_W
    case .x: code = kVK_ANSI_X
    case .y: code = kVK_ANSI_Y
    case .z: code = kVK_ANSI_Z
    case .digit0: code = kVK_ANSI_0
    case .digit1: code = kVK_ANSI_1
    case .digit2: code = kVK_ANSI_2
    case .digit3: code = kVK_ANSI_3
    case .digit4: code = kVK_ANSI_4
    case .digit5: code = kVK_ANSI_5
    case .digit6: code = kVK_ANSI_6
    case .digit7: code = kVK_ANSI_7
    case .digit8: code = kVK_ANSI_8
    case .digit9: code = kVK_ANSI_9
    case .backquote: code = kVK_ANSI_Grave
    case .space: code = kVK_Space
    case .f1: code = kVK_F1
    case .f2: code = kVK_F2
    case .f3: code = kVK_F3
    case .f4: code = kVK_F4
    case .f5: code = kVK_F5
    case .f6: code = kVK_F6
    case .f7: code = kVK_F7
    case .f8: code = kVK_F8
    case .f9: code = kVK_F9
    case .f10: code = kVK_F10
    case .f11: code = kVK_F11
    case .f12: code = kVK_F12
    }
    return UInt32(code)
  }
}

struct AutoTypeGlobalHotkey: Equatable {
  let modifiers: UInt32
  let key: AutoTypeHotkeyKey

  var isValid: Bool {
    modifiers != 0 && (modifiers & ~AutoTypeCodec.modMask) == 0
  }
}

enum AutoTypeInputKey: String, CaseIterable, Equatable {
  case tab
  case enter
  case space
  case backspace
  case delete
  case insert
  case escape
  case up
  case down
  case left
  case right
  case home
  case end
  case pageUp
  case pageDown
  case f1
  case f2
  case f3
  case f4
  case f5
  case f6
  case f7
  case f8
  case f9
  case f10
  case f11
  case f12
  case f13
  case f14
  case f15
  case f16
  case clearField

  var virtualKeyCode: CGKeyCode? {
    switch self {
    case .tab: return CGKeyCode(kVK_Tab)
    case .enter: return CGKeyCode(kVK_Return)
    case .space: return CGKeyCode(kVK_Space)
    case .backspace: return CGKeyCode(kVK_Delete)
    case .delete: return CGKeyCode(kVK_ForwardDelete)
    case .insert: return CGKeyCode(kVK_Help)
    case .escape: return CGKeyCode(kVK_Escape)
    case .up: return CGKeyCode(kVK_UpArrow)
    case .down: return CGKeyCode(kVK_DownArrow)
    case .left: return CGKeyCode(kVK_LeftArrow)
    case .right: return CGKeyCode(kVK_RightArrow)
    case .home: return CGKeyCode(kVK_Home)
    case .end: return CGKeyCode(kVK_End)
    case .pageUp: return CGKeyCode(kVK_PageUp)
    case .pageDown: return CGKeyCode(kVK_PageDown)
    case .f1: return CGKeyCode(kVK_F1)
    case .f2: return CGKeyCode(kVK_F2)
    case .f3: return CGKeyCode(kVK_F3)
    case .f4: return CGKeyCode(kVK_F4)
    case .f5: return CGKeyCode(kVK_F5)
    case .f6: return CGKeyCode(kVK_F6)
    case .f7: return CGKeyCode(kVK_F7)
    case .f8: return CGKeyCode(kVK_F8)
    case .f9: return CGKeyCode(kVK_F9)
    case .f10: return CGKeyCode(kVK_F10)
    case .f11: return CGKeyCode(kVK_F11)
    case .f12: return CGKeyCode(kVK_F12)
    case .f13: return CGKeyCode(kVK_F13)
    case .f14: return CGKeyCode(kVK_F14)
    case .f15: return CGKeyCode(kVK_F15)
    case .f16: return CGKeyCode(kVK_F16)
    case .clearField: return nil
    }
  }
}

enum AutoTypeInputStep: Equatable {
  case text(AutoTypeUTF16Secret)
  case key(AutoTypeInputKey)
  case modifiedKey(AutoTypeInputKey, modifiers: UInt32)
  case modifiedChar(UnicodeScalar, modifiers: UInt32)
  case delayMs(UInt32)

  func wipe() {
    if case .text(let secret) = self {
      secret.wipe()
    }
  }
}

struct AutoTypeParsedWindowHandle: Equatable {
  let pid: pid_t
  let bindingToken: UInt64?
}

enum AutoTypeFocusedWindowQuery<Window> {
  case window(Window)
  case noFocusedWindow
  case unavailable
}

final class AutoTypeWindowBindingStore<Window> {
  private struct Entry {
    let token: UInt64
    let pid: pid_t
    let window: Window
  }

  private let lock = NSLock()
  private let maxEntries: Int
  private var nextToken: UInt64 = 0
  private var entries: [Entry] = []

  init(maxEntries: Int = 8) {
    self.maxEntries = max(1, maxEntries)
  }

  func insert(pid: pid_t, window: Window) -> UInt64 {
    lock.withLock {
      nextToken &+= 1
      if nextToken == 0 {
        nextToken = 1
      }
      let token = nextToken
      entries.append(Entry(token: token, pid: pid, window: window))
      if entries.count > maxEntries {
        entries.removeFirst(entries.count - maxEntries)
      }
      return token
    }
  }

  func lookup(pid: pid_t, token: UInt64) -> Window? {
    lock.withLock {
      entries.first(where: { $0.token == token && $0.pid == pid })?.window
    }
  }

  func remove(token: UInt64) {
    lock.withLock {
      entries.removeAll { $0.token == token }
    }
  }

  func clear() {
    lock.withLock {
      entries.removeAll()
    }
  }
}

struct AutoTypeWindowTarget: Equatable {
  let windowHandle: String
  let windowTitle: String
  let appId: String?
  let appName: String?

  func encodeJSON() -> Data? {
    let payload: [String: Any] = [
      "windowHandle": windowHandle,
      "windowTitle": windowTitle,
      "appId": appId ?? NSNull(),
      "appName": appName ?? NSNull(),
    ]
    return try? JSONSerialization.data(withJSONObject: payload, options: [])
  }
}

enum AutoTypeCodec {
  static let modCtrl: UInt32 = 1 << 0
  static let modAlt: UInt32 = 1 << 1
  static let modShift: UInt32 = 1 << 2
  static let modMeta: UInt32 = 1 << 3
  static let modMask: UInt32 = modCtrl | modAlt | modShift | modMeta

  static let capabilityReady = "ready"
  static let capabilityPermissionRequired = "permissionRequired"

  static func carbonModifiers(from mask: UInt32) -> UInt32 {
    var result: UInt32 = 0
    if (mask & modCtrl) != 0 { result |= UInt32(controlKey) }
    if (mask & modAlt) != 0 { result |= UInt32(optionKey) }
    if (mask & modShift) != 0 { result |= UInt32(shiftKey) }
    if (mask & modMeta) != 0 { result |= UInt32(cmdKey) }
    return result
  }

  static func cgEventFlags(from mask: UInt32) -> CGEventFlags {
    var flags: CGEventFlags = []
    if (mask & modCtrl) != 0 { flags.insert(.maskControl) }
    if (mask & modAlt) != 0 { flags.insert(.maskAlternate) }
    if (mask & modShift) != 0 { flags.insert(.maskShift) }
    if (mask & modMeta) != 0 { flags.insert(.maskCommand) }
    return flags
  }

  static func isUnregisterRequest(_ raw: String?) -> Bool {
    guard let raw else { return true }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty || trimmed == "null"
  }

  static func decodeHotkeyJSON(_ json: String) -> AutoTypeGlobalHotkey? {
    guard let data = json.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data, options: []),
          let dict = object as? [String: Any],
          dict.count == 2,
          let modifiers = exactUInt32(dict["modifiers"]),
          let keyWire = dict["key"] as? String,
          let key = AutoTypeHotkeyKey(rawValue: keyWire) else {
      return nil
    }
    let hotkey = AutoTypeGlobalHotkey(modifiers: modifiers, key: key)
    return hotkey.isValid ? hotkey : nil
  }

  static func decodeStepsJSON(_ json: String) -> [AutoTypeInputStep]? {
    var bytes = Array(json.utf8)
    defer { wipe(&bytes) }
    return decodeStepsJSONBytes(&bytes)
  }

  static func decodeStepsJSONBytes(_ utf8Bytes: inout [UInt8]) -> [AutoTypeInputStep]? {
    defer { wipe(&utf8Bytes) }
    return autoreleasepool {
      guard !utf8Bytes.isEmpty else { return nil }
      let object: Any
      do {
        object = try utf8Bytes.withUnsafeBytes { raw in
          let data = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: raw.baseAddress!), count: raw.count, deallocator: .none)
          return try JSONSerialization.jsonObject(with: data, options: [])
        }
      } catch {
        return nil
      }
      guard let array = object as? [Any] else { return nil }
      var steps: [AutoTypeInputStep] = []
      steps.reserveCapacity(array.count)
      for element in array {
        guard let dict = element as? [String: Any] else {
          wipeSteps(steps)
          return nil
        }
        if dict.count == 1, let (field, value) = dict.first {
          switch field {
          case "text":
            guard let text = value as? String else {
              wipeSteps(steps)
              return nil
            }
            steps.append(.text(AutoTypeUTF16Secret(text)))
          case "key":
            guard let keyWire = value as? String,
                  let key = AutoTypeInputKey(rawValue: keyWire) else {
              wipeSteps(steps)
              return nil
            }
            steps.append(.key(key))
          case "delayMs":
            guard let delay = exactUInt32(value) else {
              wipeSteps(steps)
              return nil
            }
            steps.append(.delayMs(delay))
          default:
            wipeSteps(steps)
            return nil
          }
        } else if dict.count == 2,
                  let modifiers = exactUInt32(dict["modifiers"]),
                  modifiers != 0,
                  (modifiers & ~modMask) == 0 {
          if let keyWire = dict["key"] as? String {
            guard let key = AutoTypeInputKey(rawValue: keyWire), key != .clearField else {
              wipeSteps(steps)
              return nil
            }
            steps.append(.modifiedKey(key, modifiers: modifiers))
          } else if let chStr = dict["char"] as? String,
                    chStr.unicodeScalars.count == 1,
                    let scalar = chStr.unicodeScalars.first {
            steps.append(.modifiedChar(scalar, modifiers: modifiers))
          } else {
            wipeSteps(steps)
            return nil
          }
        } else {
          wipeSteps(steps)
          return nil
        }
      }
      return steps
    }
  }

  static func wipeSteps(_ steps: [AutoTypeInputStep]) {
    for step in steps {
      step.wipe()
    }
  }

  static func formatWindowHandle(pid: pid_t, bindingToken: UInt64? = nil) -> String {
    guard let token = bindingToken, token > 0 else {
      return String(pid)
    }
    return "\(pid):\(token)"
  }

  static func parseWindowHandle(_ handle: String) -> AutoTypeParsedWindowHandle? {
    guard !handle.isEmpty else { return nil }
    let parts = handle.split(separator: ":", omittingEmptySubsequences: false)
    guard parts.count == 1 || parts.count == 2 else { return nil }
    let pidPart = parts[0]
    guard !pidPart.isEmpty,
          pidPart.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }),
          let pid = pid_t(pidPart),
          pid > 0 else {
      return nil
    }
    if parts.count == 1 {
      return AutoTypeParsedWindowHandle(pid: pid, bindingToken: nil)
    }
    let tokenPart = parts[1]
    guard !tokenPart.isEmpty,
          tokenPart.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }),
          let token = UInt64(tokenPart),
          token > 0 else {
      return nil
    }
    return AutoTypeParsedWindowHandle(pid: pid, bindingToken: token)
  }

  static func isTargetWindowFocused<Window>(
    frontmostPID: pid_t?,
    targetPID: pid_t,
    expectedWindow: Window?,
    queryFocusedWindow: () -> AutoTypeFocusedWindowQuery<Window>,
    windowsEqual: (Window, Window) -> Bool
  ) -> Bool {
    guard frontmostPID == targetPID else { return false }
    guard let expectedWindow else { return true }
    switch queryFocusedWindow() {
    case .window(let current):
      return windowsEqual(current, expectedWindow)
    case .noFocusedWindow, .unavailable:
      return false
    }
  }

  static func utf16Chunks(of units: [UniChar], maxUnits: Int = 16) -> [Range<Int>] {
    guard !units.isEmpty, maxUnits > 0 else { return [] }
    var ranges: [Range<Int>] = []
    var start = 0
    while start < units.count {
      var end = min(start + maxUnits, units.count)
      if end < units.count && UTF16.isLeadSurrogate(units[end - 1]) {
        if end - start > 1 {
          end -= 1
        } else {
          end = min(end + 1, units.count)
        }
      }
      ranges.append(start..<end)
      start = end
    }
    return ranges
  }

  static func wipe(_ buffer: inout [UInt8]) {
    guard !buffer.isEmpty else { return }
    let byteCount = buffer.count
    buffer.withUnsafeMutableBytes { raw in
      guard let base = raw.baseAddress else { return }
      _ = memset_s(base, byteCount, 0, byteCount)
    }
  }

  static func wipe(_ buffer: inout [UniChar]) {
    guard !buffer.isEmpty else { return }
    let byteCount = buffer.count * MemoryLayout<UniChar>.stride
    buffer.withUnsafeMutableBytes { raw in
      guard let base = raw.baseAddress else { return }
      _ = memset_s(base, byteCount, 0, byteCount)
    }
  }

  private static func exactUInt32(_ value: Any?) -> UInt32? {
    guard let number = value as? NSNumber,
          CFGetTypeID(number) != CFBooleanGetTypeID(),
          !CFNumberIsFloatType(number) else {
      return nil
    }
    let signed = number.int64Value
    guard signed >= 0, signed <= Int64(UInt32.max) else {
      return nil
    }
    return UInt32(signed)
  }
}

// MARK: - Carbon global hotkey & CGEvent input injector

final class AutoTypeHost {
  typealias TriggerHandler = (Data) -> Void
  typealias CompletionHandler = (KeevaHostOpStatus, Data?, PlatformSystemErrorDetail?) -> Void

  static let accessibilitySettingsURLString =
    "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
  fileprivate static let hotKeySignature: OSType = 0x4B45_5641 // "KEVA"
  fileprivate static let hotKeyIDValue: UInt32 = 1

  private static let modifierWaitTimeout: TimeInterval = 1.5
  private static let modifierPollInterval: TimeInterval = 0.015
  private static let activationWaitTimeout: TimeInterval = 0.4
  private static let activationPollInterval: TimeInterval = 0.02
  private static let textChunkInterDelay: TimeInterval = 0.002
  private static let keyInterDelay: TimeInterval = 0.005
  private static let clearFieldInterDelay: TimeInterval = 0.015
  private static let axMessagingTimeout: Float = 0.15
  private static let maxDelayMs: UInt32 = 30_000
  private static let delaySliceMs: UInt32 = 25

  private static let physicalModifierKeys: [CGKeyCode] = [
    CGKeyCode(kVK_Command),
    CGKeyCode(kVK_RightCommand),
    CGKeyCode(kVK_Control),
    CGKeyCode(kVK_RightControl),
    CGKeyCode(kVK_Option),
    CGKeyCode(kVK_RightOption),
    CGKeyCode(kVK_Shift),
    CGKeyCode(kVK_RightShift),
  ]

  private let injectionQueue = DispatchQueue(
    label: "tech.taicheng.keeva.autotype",
    qos: .userInteractive
  )
  private let cancelLock = NSLock()
  private var shuttingDown = false
  private var cancelEpoch: UInt64 = 0
  private let windowBindings = AutoTypeWindowBindingStore<AXUIElement>()

  // Main-thread only (Carbon event loop).
  private var eventHandlerRef: EventHandlerRef?
  private var hotKeyRef: EventHotKeyRef?
  private var registeredHotkey: AutoTypeGlobalHotkey?

  private let onTrigger: TriggerHandler

  init(onTrigger: @escaping TriggerHandler) {
    self.onTrigger = onTrigger
  }

  deinit {
    unregisterAllOnCurrentThreadIfMain()
  }

  func inputInjectionCapability() -> String {
    AXIsProcessTrusted()
      ? AutoTypeCodec.capabilityReady
      : AutoTypeCodec.capabilityPermissionRequired
  }

  func openAccessibilitySettings(completion: @escaping (Bool) -> Void) {
    let open = {
      let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
      _ = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
      guard let url = URL(string: Self.accessibilitySettingsURLString) else {
        completion(false)
        return
      }
      completion(NSWorkspace.shared.open(url))
    }
    if Thread.isMainThread {
      open()
    } else {
      DispatchQueue.main.async(execute: open)
    }
  }

  func setGlobalHotkey(
    hotkeyJSON: String?,
    completion: @escaping CompletionHandler
  ) {
    if AutoTypeCodec.isUnregisterRequest(hotkeyJSON) {
      cancelLock.withLock {
        cancelEpoch &+= 1
      }
      windowBindings.clear()
      onMain { [weak self] in
        guard let self else {
          completion(.cancelled, nil, nil)
          return
        }
        self.unregisterHotKey()
        completion(.ok, nil, nil)
      }
      return
    }
    guard let json = hotkeyJSON, let hotkey = AutoTypeCodec.decodeHotkeyJSON(json) else {
      completion(.unsupported, nil, nil)
      return
    }
    onMain { [weak self] in
      guard let self else {
        completion(.cancelled, nil, nil)
        return
      }
      if self.isShuttingDown() {
        completion(.cancelled, nil, nil)
        return
      }
      if let status = self.installEventHandlerIfNeeded(), status != noErr {
        completion(
          .failed,
          nil,
          PlatformSystemErrorDetail(domain: .osStatus, code: status)
        )
        return
      }
      let previous = self.registeredHotkey
      self.unregisterHotKey()
      let status = self.registerHotKey(hotkey)
      if status == noErr {
        completion(.ok, nil, nil)
        return
      }
      if let previous {
        _ = self.registerHotKey(previous)
      }
      let mapped: KeevaHostOpStatus = status == eventHotKeyExistsErr ? .alreadyExists : .failed
      completion(
        mapped,
        nil,
        PlatformSystemErrorDetail(domain: .osStatus, code: status)
      )
    }
  }

  func performInputSequence(
    windowHandle: String,
    stepsJSONBytes: [UInt8]?,
    completion: @escaping CompletionHandler
  ) {
    guard var rawBytes = stepsJSONBytes else {
      completion(.unsupported, nil, nil)
      return
    }
    let epoch = cancelLock.withLock { () -> UInt64? in
      guard !shuttingDown else { return nil }
      return cancelEpoch
    }
    guard let expectedEpoch = epoch else {
      AutoTypeCodec.wipe(&rawBytes)
      completion(.cancelled, nil, nil)
      return
    }
    injectionQueue.async { [weak self] in
      guard let self else {
        AutoTypeCodec.wipe(&rawBytes)
        completion(.cancelled, nil, nil)
        return
      }
      self.executeInputSequence(
        windowHandle: windowHandle,
        rawBytes: &rawBytes,
        expectedEpoch: expectedEpoch,
        completion: completion
      )
    }
  }

  func shutdown() {
    cancelLock.withLock {
      shuttingDown = true
      cancelEpoch &+= 1
    }
    windowBindings.clear()
    if Thread.isMainThread {
      unregisterAll()
    } else {
      DispatchQueue.main.sync {
        self.unregisterAll()
      }
    }
  }

  // MARK: - Carbon hotkey internals (main thread)

  private func installEventHandlerIfNeeded() -> OSStatus? {
    if eventHandlerRef != nil { return noErr }
    var eventSpec = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard),
      eventKind: UInt32(kEventHotKeyPressed)
    )
    let userData = Unmanaged.passUnretained(self).toOpaque()
    var handler: EventHandlerRef?
    let status = InstallEventHandler(
      GetApplicationEventTarget(),
      autoTypeCarbonHotKeyHandler,
      1,
      &eventSpec,
      userData,
      &handler
    )
    if status == noErr {
      eventHandlerRef = handler
    }
    return status
  }

  private func registerHotKey(_ hotkey: AutoTypeGlobalHotkey) -> OSStatus {
    let hotKeyID = EventHotKeyID(signature: Self.hotKeySignature, id: Self.hotKeyIDValue)
    var ref: EventHotKeyRef?
    let status = RegisterEventHotKey(
      hotkey.key.virtualKeyCode,
      AutoTypeCodec.carbonModifiers(from: hotkey.modifiers),
      hotKeyID,
      GetApplicationEventTarget(),
      0,
      &ref
    )
    if status == noErr, let ref {
      hotKeyRef = ref
      registeredHotkey = hotkey
    }
    return status
  }

  private func unregisterHotKey() {
    if let ref = hotKeyRef {
      UnregisterEventHotKey(ref)
      hotKeyRef = nil
    }
    registeredHotkey = nil
  }

  private func unregisterAll() {
    unregisterHotKey()
    if let handler = eventHandlerRef {
      RemoveEventHandler(handler)
      eventHandlerRef = nil
    }
  }

  private func unregisterAllOnCurrentThreadIfMain() {
    guard Thread.isMainThread else { return }
    unregisterAll()
  }

  fileprivate func handleHotKeyPressed() {
    guard !isShuttingDown() else { return }
    guard let app = NSWorkspace.shared.frontmostApplication else { return }
    let pid = app.processIdentifier
    guard pid != ProcessInfo.processInfo.processIdentifier else { return }
    let focusedQuery = Self.copyFocusedWindow(pid: pid)
    let windowHandle: String
    let windowTitle: String
    if case .window(let axWindow) = focusedQuery {
      let token = windowBindings.insert(pid: pid, window: axWindow)
      windowHandle = AutoTypeCodec.formatWindowHandle(pid: pid, bindingToken: token)
      windowTitle = Self.readWindowTitle(axWindow)
    } else {
      windowHandle = AutoTypeCodec.formatWindowHandle(pid: pid)
      windowTitle = ""
    }
    let target = AutoTypeWindowTarget(
      windowHandle: windowHandle,
      windowTitle: windowTitle,
      appId: app.bundleIdentifier,
      appName: app.localizedName
    )
    guard let jsonData = target.encodeJSON() else { return }
    onTrigger(jsonData)
  }

  private static func copyFocusedWindow(pid: pid_t) -> AutoTypeFocusedWindowQuery<AXUIElement> {
    guard AXIsProcessTrusted() else { return .unavailable }
    let appElement = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(appElement, axMessagingTimeout)
    var focusedWindow: CFTypeRef?
    let err = AXUIElementCopyAttributeValue(
      appElement,
      kAXFocusedWindowAttribute as CFString,
      &focusedWindow
    )
    switch err {
    case .success:
      guard let windowRef = focusedWindow,
            CFGetTypeID(windowRef) == AXUIElementGetTypeID() else {
        return .noFocusedWindow
      }
      return .window(unsafeDowncast(windowRef, to: AXUIElement.self))
    case .noValue, .attributeUnsupported, .invalidUIElement:
      return .noFocusedWindow
    default:
      return .unavailable
    }
  }

  private static func readWindowTitle(_ windowElement: AXUIElement) -> String {
    AXUIElementSetMessagingTimeout(windowElement, axMessagingTimeout)
    var titleValue: CFTypeRef?
    guard AXUIElementCopyAttributeValue(
      windowElement,
      kAXTitleAttribute as CFString,
      &titleValue
    ) == .success,
      let title = titleValue as? String else {
      return ""
    }
    return title
  }

  // MARK: - Sequence execution (serial background queue)

  private func executeInputSequence(
    windowHandle: String,
    rawBytes: inout [UInt8],
    expectedEpoch: UInt64,
    completion: @escaping CompletionHandler
  ) {
    guard let steps = AutoTypeCodec.decodeStepsJSONBytes(&rawBytes) else {
      completion(.unsupported, nil, nil)
      return
    }
    defer {
      AutoTypeCodec.wipeSteps(steps)
    }

    guard let target = AutoTypeCodec.parseWindowHandle(windowHandle) else {
      completion(.failed, nil, nil)
      return
    }
    let targetPID = target.pid
    guard targetPID != ProcessInfo.processInfo.processIdentifier else {
      completion(.notForeground, nil, nil)
      return
    }
    let expectedWindow: AXUIElement?
    if let token = target.bindingToken {
      guard let bound = windowBindings.lookup(pid: targetPID, token: token) else {
        completion(.notForeground, nil, nil)
        return
      }
      expectedWindow = bound
    } else {
      expectedWindow = nil
    }
    defer {
      if let token = target.bindingToken {
        windowBindings.remove(token: token)
      }
    }
    guard !isCancelled(expectedEpoch: expectedEpoch) else {
      completion(.cancelled, nil, nil)
      return
    }
    guard AXIsProcessTrusted() else {
      completion(.permissionDenied, nil, nil)
      return
    }

    if !waitForModifiersReleased(expectedEpoch: expectedEpoch) {
      completion(.cancelled, nil, nil)
      return
    }

    if !ensureTargetForeground(
      pid: targetPID,
      expectedWindow: expectedWindow,
      expectedEpoch: expectedEpoch
    ) {
      let status: KeevaHostOpStatus = isCancelled(expectedEpoch: expectedEpoch) ? .cancelled : .notForeground
      completion(status, nil, nil)
      return
    }

    // Private state prevents inheriting physical modifier flags from the session.
    let eventSource = CGEventSource(stateID: .privateState)

    for step in steps {
      if isCancelled(expectedEpoch: expectedEpoch) {
        completion(.cancelled, nil, nil)
        return
      }
      if !isTargetFocused(pid: targetPID, expectedWindow: expectedWindow) {
        completion(.notForeground, nil, nil)
        return
      }

      switch step {
      case .text(let secret):
        let status = injectText(
          secret,
          targetPID: targetPID,
          expectedWindow: expectedWindow,
          expectedEpoch: expectedEpoch,
          source: eventSource
        )
        if status != .ok {
          completion(status, nil, nil)
          return
        }
      case .key(let key):
        let status = injectKey(
          key,
          modifiers: 0,
          targetPID: targetPID,
          expectedWindow: expectedWindow,
          expectedEpoch: expectedEpoch,
          source: eventSource
        )
        if status != .ok {
          completion(status, nil, nil)
          return
        }
      case .modifiedKey(let key, let modifiers):
        let status = injectKey(
          key,
          modifiers: modifiers,
          targetPID: targetPID,
          expectedWindow: expectedWindow,
          expectedEpoch: expectedEpoch,
          source: eventSource
        )
        if status != .ok {
          completion(status, nil, nil)
          return
        }
      case .modifiedChar(let scalar, let modifiers):
        let status = injectModifiedChar(
          scalar,
          modifiers: modifiers,
          source: eventSource
        )
        if status != .ok {
          completion(status, nil, nil)
          return
        }
      case .delayMs(let ms):
        let status = sleepInterruptibly(
          ms: min(ms, Self.maxDelayMs),
          targetPID: targetPID,
          expectedWindow: expectedWindow,
          expectedEpoch: expectedEpoch
        )
        if status != .ok {
          completion(status, nil, nil)
          return
        }
      }
    }

    completion(.ok, nil, nil)
  }

  private func waitForModifiersReleased(expectedEpoch: UInt64) -> Bool {
    let deadline = Date().addingTimeInterval(Self.modifierWaitTimeout)
    while anyPhysicalModifierPressed() {
      if isCancelled(expectedEpoch: expectedEpoch) || Date() >= deadline {
        return false
      }
      Thread.sleep(forTimeInterval: Self.modifierPollInterval)
    }
    return !isCancelled(expectedEpoch: expectedEpoch)
  }

  private func anyPhysicalModifierPressed() -> Bool {
    Self.physicalModifierKeys.contains { key in
      CGEventSource.keyState(.combinedSessionState, key: key)
    }
  }

  private func ensureTargetForeground(
    pid: pid_t,
    expectedWindow: AXUIElement?,
    expectedEpoch: UInt64
  ) -> Bool {
    if isTargetFocused(pid: pid, expectedWindow: expectedWindow) { return true }
    guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated else {
      return false
    }
    // Activating the target app causes Keeva to resign active so SecureKeyboardGuard releases Secure Event Input.
    DispatchQueue.main.sync {
      NSApp.yieldActivation(to: app)
      _ = app.activate()
    }
    if let expectedWindow {
      AXUIElementSetMessagingTimeout(expectedWindow, Self.axMessagingTimeout)
      _ = AXUIElementPerformAction(expectedWindow, kAXRaiseAction as CFString)
    }
    let deadline = Date().addingTimeInterval(Self.activationWaitTimeout)
    while !isTargetFocused(pid: pid, expectedWindow: expectedWindow) {
      if isCancelled(expectedEpoch: expectedEpoch) || Date() >= deadline || app.isTerminated {
        return false
      }
      Thread.sleep(forTimeInterval: Self.activationPollInterval)
    }
    return !isCancelled(expectedEpoch: expectedEpoch)
      && isTargetFocused(pid: pid, expectedWindow: expectedWindow)
  }

  private func isTargetFocused(pid: pid_t, expectedWindow: AXUIElement?) -> Bool {
    AutoTypeCodec.isTargetWindowFocused(
      frontmostPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
      targetPID: pid,
      expectedWindow: expectedWindow,
      queryFocusedWindow: { Self.copyFocusedWindow(pid: pid) },
      windowsEqual: { CFEqual($0, $1) }
    )
  }

  private func injectText(
    _ secret: AutoTypeUTF16Secret,
    targetPID: pid_t,
    expectedWindow: AXUIElement?,
    expectedEpoch: UInt64,
    source: CGEventSource?
  ) -> KeevaHostOpStatus {
    secret.withUnits { units in
      let ranges = AutoTypeCodec.utf16Chunks(of: units)
      for range in ranges {
        if isCancelled(expectedEpoch: expectedEpoch) { return .cancelled }
        if !isTargetFocused(pid: targetPID, expectedWindow: expectedWindow) { return .notForeground }
        var chunk = Array(units[range])
        defer { AutoTypeCodec.wipe(&chunk) }
        guard postUnicodeChunk(chunk, source: source) else {
          return .failed
        }
        Thread.sleep(forTimeInterval: Self.textChunkInterDelay)
      }
      return .ok
    }
  }

  private func postUnicodeChunk(_ chunk: [UniChar], source: CGEventSource?) -> Bool {
    guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
          let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else {
      return false
    }
    keyDown.flags = []
    keyUp.flags = []
    chunk.withUnsafeBufferPointer { ptr in
      guard let base = ptr.baseAddress else { return }
      keyDown.keyboardSetUnicodeString(stringLength: ptr.count, unicodeString: base)
      keyUp.keyboardSetUnicodeString(stringLength: ptr.count, unicodeString: base)
    }
    keyDown.post(tap: .cghidEventTap)
    keyUp.post(tap: .cghidEventTap)
    return true
  }

  static func ansiFallbackKeyCode(forCharacter ch: Character) -> (CGKeyCode, Bool)? {
    switch ch {
    case "a": return (CGKeyCode(kVK_ANSI_A), false)
    case "b": return (CGKeyCode(kVK_ANSI_B), false)
    case "c": return (CGKeyCode(kVK_ANSI_C), false)
    case "d": return (CGKeyCode(kVK_ANSI_D), false)
    case "e": return (CGKeyCode(kVK_ANSI_E), false)
    case "f": return (CGKeyCode(kVK_ANSI_F), false)
    case "g": return (CGKeyCode(kVK_ANSI_G), false)
    case "h": return (CGKeyCode(kVK_ANSI_H), false)
    case "i": return (CGKeyCode(kVK_ANSI_I), false)
    case "j": return (CGKeyCode(kVK_ANSI_J), false)
    case "k": return (CGKeyCode(kVK_ANSI_K), false)
    case "l": return (CGKeyCode(kVK_ANSI_L), false)
    case "m": return (CGKeyCode(kVK_ANSI_M), false)
    case "n": return (CGKeyCode(kVK_ANSI_N), false)
    case "o": return (CGKeyCode(kVK_ANSI_O), false)
    case "p": return (CGKeyCode(kVK_ANSI_P), false)
    case "q": return (CGKeyCode(kVK_ANSI_Q), false)
    case "r": return (CGKeyCode(kVK_ANSI_R), false)
    case "s": return (CGKeyCode(kVK_ANSI_S), false)
    case "t": return (CGKeyCode(kVK_ANSI_T), false)
    case "u": return (CGKeyCode(kVK_ANSI_U), false)
    case "v": return (CGKeyCode(kVK_ANSI_V), false)
    case "w": return (CGKeyCode(kVK_ANSI_W), false)
    case "x": return (CGKeyCode(kVK_ANSI_X), false)
    case "y": return (CGKeyCode(kVK_ANSI_Y), false)
    case "z": return (CGKeyCode(kVK_ANSI_Z), false)
    case "0": return (CGKeyCode(kVK_ANSI_0), false)
    case "1": return (CGKeyCode(kVK_ANSI_1), false)
    case "2": return (CGKeyCode(kVK_ANSI_2), false)
    case "3": return (CGKeyCode(kVK_ANSI_3), false)
    case "4": return (CGKeyCode(kVK_ANSI_4), false)
    case "5": return (CGKeyCode(kVK_ANSI_5), false)
    case "6": return (CGKeyCode(kVK_ANSI_6), false)
    case "7": return (CGKeyCode(kVK_ANSI_7), false)
    case "8": return (CGKeyCode(kVK_ANSI_8), false)
    case "9": return (CGKeyCode(kVK_ANSI_9), false)
    case "-": return (CGKeyCode(kVK_ANSI_Minus), false)
    case "=": return (CGKeyCode(kVK_ANSI_Equal), false)
    case "+": return (CGKeyCode(kVK_ANSI_Equal), true)
    case "[": return (CGKeyCode(kVK_ANSI_LeftBracket), false)
    case "]": return (CGKeyCode(kVK_ANSI_RightBracket), false)
    case "{": return (CGKeyCode(kVK_ANSI_LeftBracket), true)
    case "}": return (CGKeyCode(kVK_ANSI_RightBracket), true)
    case "\\": return (CGKeyCode(kVK_ANSI_Backslash), false)
    case ";": return (CGKeyCode(kVK_ANSI_Semicolon), false)
    case "'": return (CGKeyCode(kVK_ANSI_Quote), false)
    case ",": return (CGKeyCode(kVK_ANSI_Comma), false)
    case ".": return (CGKeyCode(kVK_ANSI_Period), false)
    case "/": return (CGKeyCode(kVK_ANSI_Slash), false)
    case "`": return (CGKeyCode(kVK_ANSI_Grave), false)
    case "~": return (CGKeyCode(kVK_ANSI_Grave), true)
    case "^": return (CGKeyCode(kVK_ANSI_6), true)
    case "%": return (CGKeyCode(kVK_ANSI_5), true)
    case "(": return (CGKeyCode(kVK_ANSI_9), true)
    case ")": return (CGKeyCode(kVK_ANSI_0), true)
    default: return nil
    }
  }

  static func resolveKeyCodeWithShift(forCharacter target: Character) -> (CGKeyCode, Bool)? {
    let lowered = String(target).lowercased()
    let exact = String(target)
    if let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
       let rawPtr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) {
      let layoutData = Unmanaged<CFData>.fromOpaque(rawPtr).takeUnretainedValue() as Data
      if !layoutData.isEmpty {
        let keyboardType = UInt32(LMGetKbdType())
        let match = layoutData.withUnsafeBytes { rawBuffer -> (CGKeyCode, Bool)? in
          guard let layoutPtr = rawBuffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else {
            return nil
          }
          var chars = [UniChar](repeating: 0, count: 4)
          for keyCode in UInt16(0)..<UInt16(128) {
            var deadKeyState: UInt32 = 0
            var length = 0
            let status = UCKeyTranslate(
              layoutPtr, keyCode, UInt16(kUCKeyActionDisplay), 0, keyboardType,
              OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, chars.count, &length, &chars
            )
            if status == noErr, length > 0 {
              let produced = String(utf16CodeUnits: chars, count: length)
              if produced.lowercased() == lowered {
                return (CGKeyCode(keyCode), false)
              }
            }
          }
          let shiftState = UInt32(shiftKey >> 8)
          for keyCode in UInt16(0)..<UInt16(128) {
            var deadKeyState: UInt32 = 0
            var length = 0
            let status = UCKeyTranslate(
              layoutPtr, keyCode, UInt16(kUCKeyActionDisplay), shiftState, keyboardType,
              OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, chars.count, &length, &chars
            )
            if status == noErr, length > 0 {
              let produced = String(utf16CodeUnits: chars, count: length)
              if produced == exact {
                return (CGKeyCode(keyCode), true)
              }
            }
          }
          return nil
        }
        if let match { return match }
      }
    }
    return ansiFallbackKeyCode(forCharacter: Character(lowered))
  }

  static func resolveKeyCode(forCharacter target: Character, fallback: CGKeyCode) -> CGKeyCode {
    resolveKeyCodeWithShift(forCharacter: target)?.0 ?? fallback
  }

  private func injectKey(
    _ key: AutoTypeInputKey,
    modifiers: UInt32,
    targetPID: pid_t,
    expectedWindow: AXUIElement?,
    expectedEpoch: UInt64,
    source: CGEventSource?
  ) -> KeevaHostOpStatus {
    if key == .clearField {
      guard modifiers == 0 else { return .unsupported }
      let selectAllKey = DispatchQueue.main.sync {
        Self.resolveKeyCode(forCharacter: "a", fallback: CGKeyCode(kVK_ANSI_A))
      }
      guard postVirtualKey(selectAllKey, flags: .maskCommand, source: source) else {
        return .failed
      }
      Thread.sleep(forTimeInterval: Self.clearFieldInterDelay)
      if isCancelled(expectedEpoch: expectedEpoch) { return .cancelled }
      if !isTargetFocused(pid: targetPID, expectedWindow: expectedWindow) { return .notForeground }
      guard postVirtualKey(CGKeyCode(kVK_Delete), flags: [], source: source) else {
        return .failed
      }
      Thread.sleep(forTimeInterval: Self.keyInterDelay)
      return .ok
    }
    guard let code = key.virtualKeyCode,
          postVirtualKey(code, flags: AutoTypeCodec.cgEventFlags(from: modifiers), source: source) else {
      return .failed
    }
    Thread.sleep(forTimeInterval: Self.keyInterDelay)
    return .ok
  }

  private func injectModifiedChar(
    _ scalar: UnicodeScalar,
    modifiers: UInt32,
    source: CGEventSource?
  ) -> KeevaHostOpStatus {
    let resolved = DispatchQueue.main.sync {
      Self.resolveKeyCodeWithShift(forCharacter: Character(scalar))
    }
    guard let (code, needsShift) = resolved else {
      return .unsupported
    }
    var flags = AutoTypeCodec.cgEventFlags(from: modifiers)
    if needsShift {
      flags.insert(.maskShift)
    }
    guard postVirtualKey(code, flags: flags, source: source) else {
      return .failed
    }
    Thread.sleep(forTimeInterval: Self.keyInterDelay)
    return .ok
  }

  private func postVirtualKey(
    _ keyCode: CGKeyCode,
    flags: CGEventFlags,
    source: CGEventSource?
  ) -> Bool {
    guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
          let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
      return false
    }
    keyDown.flags = flags
    keyUp.flags = flags
    keyDown.post(tap: .cghidEventTap)
    keyUp.post(tap: .cghidEventTap)
    return true
  }

  private func sleepInterruptibly(
    ms: UInt32,
    targetPID: pid_t,
    expectedWindow: AXUIElement?,
    expectedEpoch: UInt64
  ) -> KeevaHostOpStatus {
    var remaining = ms
    while remaining > 0 {
      if isCancelled(expectedEpoch: expectedEpoch) { return .cancelled }
      if !isTargetFocused(pid: targetPID, expectedWindow: expectedWindow) { return .notForeground }
      let slice = min(remaining, Self.delaySliceMs)
      Thread.sleep(forTimeInterval: TimeInterval(slice) / 1000.0)
      remaining -= slice
    }
    return .ok
  }

  private func isShuttingDown() -> Bool {
    cancelLock.withLock { shuttingDown }
  }

  private func isCancelled(expectedEpoch: UInt64) -> Bool {
    cancelLock.withLock { shuttingDown || cancelEpoch != expectedEpoch }
  }

  private func onMain(_ work: @escaping () -> Void) {
    if Thread.isMainThread {
      work()
    } else {
      DispatchQueue.main.async(execute: work)
    }
  }
}

private func autoTypeCarbonHotKeyHandler(
  _ nextHandler: EventHandlerCallRef?,
  _ event: EventRef?,
  _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
  guard let event, let userData else {
    return OSStatus(eventNotHandledErr)
  }
  var hotKeyID = EventHotKeyID()
  let status = GetEventParameter(
    event,
    EventParamName(kEventParamDirectObject),
    EventParamType(typeEventHotKeyID),
    nil,
    MemoryLayout<EventHotKeyID>.size,
    nil,
    &hotKeyID
  )
  guard status == noErr,
        hotKeyID.signature == AutoTypeHost.hotKeySignature,
        hotKeyID.id == AutoTypeHost.hotKeyIDValue else {
    return OSStatus(eventNotHandledErr)
  }
  let host = Unmanaged<AutoTypeHost>.fromOpaque(userData).takeUnretainedValue()
  host.handleHotKeyPressed()
  return noErr
}
