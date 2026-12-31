import AppKit
import Darwin
import ImageIO
import UniformTypeIdentifiers
import Foundation
import LocalAuthentication
import Security
import ScreenCaptureKit
import XCTest

private final class SilentReadContext: LAContext {
  override func evaluatePolicy(_ policy: LAPolicy, localizedReason: String,
                               reply: @escaping @Sendable (Bool, Error?) -> Void) {
    XCTFail("A silent read must not request user authentication")
    reply(false, LAError(.appCancel))
  }
}

private final class ClamshellUnavailableContext: LAContext {
  override var biometryType: LABiometryType { .touchID }

  override func canEvaluatePolicy(_ policy: LAPolicy, error: NSErrorPointer) -> Bool {
    error?.pointee = LAError(.systemCancel) as NSError
    return false
  }
}

private final class MenuActionRecorder: NSObject {
  private(set) var count = 0
  @objc func record(_ sender: NSMenuItem) { count += 1 }
}

private final class MissingEntitlementKeychainBackend: KeychainBackend {
  func put(
    service: String,
    account: String,
    data: Data,
    policy: SecureStore.Policy,
    context: BiometricAuthContext?
  ) -> KeychainBackendResult<Void> {
    .missingEntitlement
  }

  func get(
    service: String,
    account: String,
    interactive: Bool,
    prompt: String,
    context: BiometricAuthContext?
  ) -> KeychainBackendResult<Data> {
    .missingEntitlement
  }

  func delete(service: String, account: String) -> KeychainBackendResult<Void> {
    .missingEntitlement
  }

  func list(service: String) -> KeychainBackendResult<[String]> {
    .missingEntitlement
  }
}

private final class ControlledContinuation {
  private let lock = NSLock()
  private var continuation: CheckedContinuation<Bool, Error>?
  private var pendingOutcome: Result<Bool, Error>?

  func wait() async throws -> Bool {
    try await withCheckedThrowingContinuation { cont in
      let immediate: Result<Bool, Error>? = lock.withLock {
        if let pendingOutcome {
          self.pendingOutcome = nil
          return pendingOutcome
        }
        self.continuation = cont
        return nil
      }
      if let immediate {
        cont.resume(with: immediate)
      }
    }
  }

  func resolve(with result: Result<Bool, Error>) {
    let cont: CheckedContinuation<Bool, Error>? = lock.withLock {
      if let continuation {
        self.continuation = nil
        return continuation
      }
      if pendingOutcome == nil {
        pendingOutcome = result
      }
      return nil
    }
    cont?.resume(with: result)
  }
}

private final class RecordingBiometricContext: BiometricAuthContext {
  var interactionNotAllowed = false
  private var storedDomainState: Data?
  var evaluatedPolicyDomainState: Data? {
    get {
      domainStateReadCount += 1
      onReadDomainState?()
      return storedDomainState
    }
    set { storedDomainState = newValue }
  }
  var biometryType: LABiometryType = .touchID
  var canEvaluateError: Error?
  var evaluateResult: Result<Bool, Error> = .success(true)
  private let events: () -> Void
  private(set) var canEvaluateCount = 0
  private(set) var evaluateCount = 0
  private(set) var domainStateReadCount = 0
  private(set) var evaluateReasons: [String] = []
  private(set) var interactionNotAllowedAtCanEvaluate: [Bool] = []
  private(set) var interactionNotAllowedAtEvaluate: [Bool] = []
  private(set) var invalidated = false
  private let onEvaluate: () -> Void
  var onReadDomainState: (() -> Void)?
  var evaluateHandler: ((String, RecordingBiometricContext) async throws -> Bool)?
  var onInvalidate: (() -> Void)?

  init(domainState: Data?, onEvent: @escaping () -> Void = {}, onEvaluate: @escaping () -> Void = {}) {
    self.storedDomainState = domainState
    self.events = onEvent
    self.onEvaluate = onEvaluate
  }

  func canEvaluateBiometrics() throws {
    canEvaluateCount += 1
    interactionNotAllowedAtCanEvaluate.append(interactionNotAllowed)
    events()
    if let canEvaluateError { throw canEvaluateError }
  }

  func evaluateBiometrics(localizedReason: String) async throws -> Bool {
    evaluateCount += 1
    evaluateReasons.append(localizedReason)
    interactionNotAllowedAtEvaluate.append(interactionNotAllowed)
    onEvaluate()
    if let evaluateHandler {
      return try await evaluateHandler(localizedReason, self)
    }
    return try evaluateResult.get()
  }

  func invalidate() {
    invalidated = true
    onInvalidate?()
  }
}

final class RunnerTests: XCTestCase {
  @MainActor
  func testStatusBarIconHasMenuBarSizeAndUsesSystemTint() {
    let icon = MenuWindow.statusBarIcon()
    XCTAssertEqual(icon.size, NSSize(width: 20, height: 20))
    XCTAssertTrue(icon.isTemplate)
  }

  @MainActor
  func testMenuWindowDisablesSharingByDefault() {
    let window = MenuWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)
    XCTAssertEqual(window.sharingType, .none)
  }

  #if DEBUG
  @MainActor
  func testDebugScreenCaptureUpdatesExistingAndNewWindows() {
    func makeWindow() -> MenuWindow {
      MenuWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)
    }
    let first = makeWindow()
    var windows = [first]
    defer { MenuWindow.setDebugScreenCaptureAllowed(false, in: windows) }

    MenuWindow.setDebugScreenCaptureAllowed(true, in: windows)
    let second = makeWindow()
    windows.append(second)
    XCTAssertEqual(first.sharingType, .readOnly)
    XCTAssertEqual(second.sharingType, .readOnly)

    MenuWindow.setDebugScreenCaptureAllowed(false, in: windows)
    XCTAssertEqual(first.sharingType, .none)
    XCTAssertEqual(second.sharingType, .none)
    XCTAssertEqual(makeWindow().sharingType, .none)
  }
  #endif

  func testMenuCommandRoutingHonorsRustStatusEnabledWithoutSpecialCases() throws {
    let presentation = try XCTUnwrap(StatusItemPresentation(arguments: [
      "header": "Synthetic",
      "actions": [
        ["id": "lock", "title": "Lock", "enabled": true, "reference": "R-lock"],
        ["id": "openMain", "title": "Open", "enabled": false, "reference": ""],
        ["id": "appSettings", "title": "Settings", "enabled": true, "reference": "R-settings"],
      ],
    ]))

    XCTAssertEqual(
      MenuCommandRouting.target(
        itemId: "lock",
        isStatusMenu: true,
        isRunning: true,
        hasNativeModal: false,
        statusPresentation: presentation,
        mainChannel: "main",
        foregroundChannel: nil as String?
      ),
      "main"
    )
    XCTAssertNil(
      MenuCommandRouting.target(
        itemId: "openMain",
        isStatusMenu: true,
        isRunning: true,
        hasNativeModal: false,
        statusPresentation: presentation,
        mainChannel: "main",
        foregroundChannel: "fg"
      )
    )

    XCTAssertNil(
      MenuCommandRouting.target(
        itemId: "appSettings",
        isStatusMenu: false,
        isRunning: true,
        hasNativeModal: false,
        statusPresentation: presentation,
        mainChannel: "main",
        foregroundChannel: nil as String?
      )
    )
    XCTAssertEqual(
      MenuCommandRouting.target(
        itemId: "appSettings",
        isStatusMenu: false,
        isRunning: true,
        hasNativeModal: false,
        statusPresentation: presentation,
        mainChannel: "main",
        foregroundChannel: "settings"
      ),
      "settings"
    )
  }

  func testStatusItemPresentationCarriesReferencesWithoutMenuBindingTable() throws {
    let presentation = try XCTUnwrap(StatusItemPresentation(arguments: [
      "header": "Synthetic",
      "actions": [
        ["id": "openMain", "title": "Open", "enabled": true, "reference": "R-open", "separatorBefore": true],
        ["id": "lock", "title": "Lock", "enabled": false, "reference": "", "separatorBefore": false],
        ["id": "opaque", "title": "Other", "enabled": true, "reference": "R-other"],
        ["id": "opaque-disabled", "title": "Disabled", "enabled": false, "reference": "R-disabled"],
      ],
    ]))
    XCTAssertEqual(presentation.action("openMain")?.reference, "R-open")
    XCTAssertEqual(presentation.action("lock")?.reference, "")
    XCTAssertEqual(presentation.actions.map(\.separatorBefore), [true, false, false, false])
    XCTAssertEqual(presentation.action("opaque")?.reference, "R-other")
    XCTAssertEqual(presentation.action("opaque-disabled")?.reference, "R-disabled")
    XCTAssertFalse(presentation.isActionEnabled("lock"))
    XCTAssertNil(presentation.action("missing"))
    let invalidActions: [[String: Any]] = [
      ["id": "openMain", "title": "Open", "enabled": true],
      ["id": "openMain", "title": "Open", "enabled": true, "reference": ""],
      ["id": "opaque", "title": "Other", "enabled": true, "reference": "R-other", "separatorBefore": 1],
      ["id": "opaque", "title": "Other", "enabled": true, "reference": "R-other", "separatorBefore": "true"],
      ["id": "opaque", "title": "Other", "enabled": 1, "reference": "R-other"],
    ]
    for action in invalidActions {
      XCTAssertNil(StatusItemPresentation(arguments: ["header": "Synthetic", "actions": [action]]))
    }
  }

  @MainActor
  func testVisibleMenuSeparatorsCollapseWithoutBusinessIdentifiers() {
    let menu = NSMenu()
    let leading = NSMenuItem.separator()
    let first = NSMenuItem(title: "First", action: nil, keyEquivalent: "")
    let middle = NSMenuItem.separator()
    let repeated = NSMenuItem.separator()
    let hidden = NSMenuItem(title: "Hidden", action: nil, keyEquivalent: "")
    let second = NSMenuItem(title: "Second", action: nil, keyEquivalent: "")
    let trailing = NSMenuItem.separator()
    hidden.isHidden = true
    for item in [leading, first, middle, hidden, repeated, second, trailing] { menu.addItem(item) }
    MenuWindow.collapseSeparators(in: menu)
    XCTAssertTrue(leading.isHidden)
    XCTAssertFalse(middle.isHidden)
    XCTAssertTrue(repeated.isHidden)
    XCTAssertTrue(trailing.isHidden)
    XCTAssertTrue(hidden.isHidden)
    second.isHidden = true
    MenuWindow.collapseSeparators(in: menu)
    XCTAssertTrue(middle.isHidden)
    XCTAssertTrue(repeated.isHidden)
    second.isHidden = false
    MenuWindow.collapseSeparators(in: menu)
    XCTAssertFalse(middle.isHidden)
  }

  func testMainMenuExposesTheApprovedCommandsAndShortcuts() throws {
    let runner = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let document = try XMLDocument(contentsOf: runner.appendingPathComponent("Runner/Base.lproj/MainMenu.xib"))
    let menus = try XCTUnwrap(document.nodes(forXPath: "//menu[@systemMenu='main']/items/menuItem/menu") as? [XMLElement])
    XCTAssertEqual(menus.map { $0.attribute(forName: "title")?.stringValue }, ["Keeva", "File", "Edit", "View", "Window"])
    XCTAssertTrue(try document.nodes(forXPath: "//menu[@systemMenu='services']").isEmpty)
    let file = try XCTUnwrap(menus.first { $0.attribute(forName: "title")?.stringValue == "File" })
    let items = try XCTUnwrap(file.nodes(forXPath: "items/menuItem[@title]") as? [XMLElement])
    XCTAssertEqual(items.map { $0.attribute(forName: "title")?.stringValue },
                   ["New Entry", "Save", "New Vault", "Open Vault…", "Vault Settings…", "Import…", "Export…", "Lock Vault", "Close Window"])
    XCTAssertEqual(items.map { $0.attribute(forName: "keyEquivalent")?.stringValue ?? "" },
                   ["n", "s", "N", "o", "", "", "", "l", "w"])
    let edit = try XCTUnwrap(menus.first { $0.attribute(forName: "title")?.stringValue == "Edit" })
    let editItems = try XCTUnwrap(edit.nodes(forXPath: "items/menuItem[@title]") as? [XMLElement])
    XCTAssertEqual(editItems.map { $0.attribute(forName: "title")?.stringValue },
                   ["Undo", "Redo", "Cut", "Copy", "Paste", "Delete", "Select All", "Edit Entry", "Move to Trash", "Search Vault"])
    let zhStringsURL = runner.appendingPathComponent("Runner/zh-Hans.lproj/MainMenu.strings")
    let zhStrings = try XCTUnwrap(NSDictionary(contentsOf: zhStringsURL) as? [String: String])
    XCTAssertEqual(zhStrings["Kfn-FG-HIJ.title"], "文件")
    XCTAssertEqual(zhStrings["newEntry-item.title"], "新建条目")
    XCTAssertEqual(zhStrings["lock-item.title"], "锁定密码库")
    XCTAssertEqual(zhStrings["recycleEntry-item.title"], "移入回收站")
    XCTAssertEqual(zhStrings["toggleSidebar-item.title"], "切换侧栏")

    // Full MainMenu.xib <-> zh-Hans.lproj/MainMenu.strings XML key parity (excluding app-name Keeva nodes).
    let brandIDs: Set<String> = ["1Xt-HY-uBw", "uQy-DD-JDr"]
    let titledNodes = try XCTUnwrap(document.nodes(forXPath: "//menu[@id and @title]|//menuItem[@id and @title]") as? [XMLElement])
    let expectedKeys = Set(titledNodes.compactMap { node -> String? in
      guard let id = node.attribute(forName: "id")?.stringValue, !brandIDs.contains(id) else {
        return nil
      }
      return "\(id).title"
    })
    let actualKeys = Set(zhStrings.keys)
    XCTAssertEqual(
      actualKeys,
      expectedKeys,
      "Missing: \(expectedKeys.subtracting(actualKeys).sorted()), extra: \(actualKeys.subtracting(expectedKeys).sorted())"
    )
    for (key, value) in zhStrings {
      XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty localization for \(key)")
    }
  }

  @MainActor
  func testCommandEquivalentUsesTheNativeItemOnceAndConsumesDisabledCommands() throws {
    let application = NSApplication.shared
    let previous = application.mainMenu
    defer { application.mainMenu = previous }
    let main = NSMenu()
    let file = NSMenu(title: "File")
    file.autoenablesItems = false
    main.addItem(withTitle: "File", action: nil, keyEquivalent: "").submenu = file
    let action = MenuActionRecorder()
    let item = file.addItem(withTitle: "Save", action: #selector(MenuActionRecorder.record(_:)), keyEquivalent: "s")
    item.identifier = .init("save")
    item.target = action
    application.mainMenu = main
    let window = MenuWindow(contentRect: .zero, styleMask: .titled, backing: .buffered, defer: true)
    let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                               timestamp: 0, windowNumber: 0, context: nil,
                                               characters: "s", charactersIgnoringModifiers: "s", isARepeat: false, keyCode: 1))
    XCTAssertTrue(window.performKeyEquivalent(with: event))
    XCTAssertEqual(action.count, 1)
    item.isEnabled = false
    XCTAssertTrue(window.performKeyEquivalent(with: event))
    XCTAssertEqual(action.count, 1)
    item.isEnabled = true
    item.isHidden = true
    XCTAssertTrue(window.performKeyEquivalent(with: event))
    XCTAssertEqual(action.count, 1)
    final class UnhideDelegate: NSObject, NSMenuDelegate {
      func menuNeedsUpdate(_ menu: NSMenu) {
        for item in menu.items { item.isHidden = false }
      }
    }
    let delegate = UnhideDelegate()
    file.delegate = delegate
    XCTAssertTrue(window.performKeyEquivalent(with: event))
    XCTAssertEqual(action.count, 2)
  }

  @MainActor
  func testSettingsViewWindowPassesTextActionsToContentEvenWhenEnabledOrHidden() throws {
    let application = NSApplication.shared
    let previous = application.mainMenu
    defer { application.mainMenu = previous }
    let main = NSMenu()
    let edit = NSMenu(title: "Edit")
    edit.autoenablesItems = false
    main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
    let action = MenuActionRecorder()
    let copyItem = edit.addItem(withTitle: "Copy", action: #selector(MenuActionRecorder.record(_:)), keyEquivalent: "c")
    copyItem.identifier = .init("copy")
    copyItem.target = action
    copyItem.isEnabled = true
    let pasteItem = edit.addItem(withTitle: "Paste", action: #selector(MenuActionRecorder.record(_:)), keyEquivalent: "v")
    pasteItem.identifier = .init("paste")
    pasteItem.target = action
    pasteItem.isEnabled = true
    let selectAllItem = edit.addItem(withTitle: "Select All", action: #selector(MenuActionRecorder.record(_:)), keyEquivalent: "a")
    selectAllItem.identifier = .init("selectAll")
    selectAllItem.target = action
    selectAllItem.isEnabled = false
    let undoItem = edit.addItem(withTitle: "Undo", action: #selector(MenuActionRecorder.record(_:)), keyEquivalent: "z")
    undoItem.identifier = .init("undo")
    undoItem.target = action
    undoItem.isHidden = true
    application.mainMenu = main
    final class RecordingContentView: NSView {
      var forwardedKeys: [String] = []
      override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let chars = event.charactersIgnoringModifiers {
          forwardedKeys.append(chars)
        }
        return true
      }
    }
    final class TextShortcutWindow: MenuWindow {
      override var passesTextActionsToContent: Bool { true }
    }
    let settings = TextShortcutWindow(contentRect: .zero, styleMask: .titled, backing: .buffered, defer: true)
    let contentView = RecordingContentView(frame: .zero)
    settings.contentView = contentView
    let mainWindow = MenuWindow(contentRect: .zero, styleMask: .titled, backing: .buffered, defer: true)
    let copyEvent = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                                   timestamp: 0, windowNumber: 0, context: nil,
                                                   characters: "c", charactersIgnoringModifiers: "c", isARepeat: false, keyCode: 8))
    let pasteEvent = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                                    timestamp: 0, windowNumber: 0, context: nil,
                                                    characters: "v", charactersIgnoringModifiers: "v", isARepeat: false, keyCode: 9))
    let selectAllEvent = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                                        timestamp: 0, windowNumber: 0, context: nil,
                                                        characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0))
    let undoEvent = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                                   timestamp: 0, windowNumber: 0, context: nil,
                                                   characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6))
    XCTAssertTrue(settings.performKeyEquivalent(with: copyEvent))
    XCTAssertTrue(settings.performKeyEquivalent(with: pasteEvent))
    XCTAssertTrue(settings.performKeyEquivalent(with: selectAllEvent))
    XCTAssertTrue(settings.performKeyEquivalent(with: undoEvent))
    XCTAssertEqual(contentView.forwardedKeys, ["c", "v", "a", "z"])
    XCTAssertEqual(action.count, 0)

    XCTAssertTrue(mainWindow.performKeyEquivalent(with: copyEvent))
    XCTAssertEqual(action.count, 1)
    XCTAssertTrue(mainWindow.performKeyEquivalent(with: selectAllEvent))
    XCTAssertEqual(action.count, 1)
    XCTAssertTrue(mainWindow.performKeyEquivalent(with: undoEvent))
    XCTAssertEqual(action.count, 1)
  }

  @MainActor
  func testUsesNativeTextResponderOnlyForNonMenuWindows() {
    let menuWindow = MenuWindow(contentRect: .zero, styleMask: .titled, backing: .buffered, defer: true)
    final class SettingsLikeWindow: MenuWindow {}
    let settingsWindow = SettingsLikeWindow(contentRect: .zero, styleMask: .titled, backing: .buffered, defer: true)
    let nativePanel = NSWindow(contentRect: .zero, styleMask: .titled, backing: .buffered, defer: true)

    XCTAssertFalse(MenuCommandRouting.usesNativeTextResponder(isStatusMenu: false, hasForegroundPlatform: false, keyWindow: menuWindow))
    XCTAssertFalse(MenuCommandRouting.usesNativeTextResponder(isStatusMenu: false, hasForegroundPlatform: false, keyWindow: settingsWindow))
    XCTAssertFalse(MenuCommandRouting.usesNativeTextResponder(isStatusMenu: true, hasForegroundPlatform: false, keyWindow: nativePanel))
    XCTAssertFalse(MenuCommandRouting.usesNativeTextResponder(isStatusMenu: false, hasForegroundPlatform: true, keyWindow: nativePanel))
    XCTAssertFalse(MenuCommandRouting.usesNativeTextResponder(isStatusMenu: false, hasForegroundPlatform: false, keyWindow: nil))
    XCTAssertTrue(MenuCommandRouting.usesNativeTextResponder(isStatusMenu: false, hasForegroundPlatform: false, keyWindow: nativePanel))
  }

  func testCloseTimeoutCancelsOnceAndIgnoresLateApproval() {
    var replies: [Bool] = []
    var cancellations = 0
    let reply = CloseReplyOnce { replies.append($0) }
    reply.finish(false) { cancellations += 1 }
    reply.finish(true)
    reply.finish(false) { cancellations += 1 }
    XCTAssertEqual(replies, [false])
    XCTAssertEqual(cancellations, 1)
  }

  func testTimelyCloseApprovalSuppressesCancellation() {
    var replies: [Bool] = []
    let reply = CloseReplyOnce { replies.append($0) }
    reply.finish(true)
    reply.finish(false) { XCTFail("A completed request must not send cancellation") }
    XCTAssertEqual(replies, [true])
  }

  func testClosePrepareTimeoutSettlesWindowOnceWithFalseAndIgnoresLateCallback() throws {
    var scheduledTimeout: (() -> Void)?
    var cancelCount = 0
    let coordinator = ClosePrepareCoordinator { timeout in
      scheduledTimeout = timeout
      return { cancelCount += 1 }
    }
    var invokedMethod: String?
    var lateCallback: ((Bool) -> Void)?
    var cleanupOutcomes: [Bool] = []

    coordinator.prepare(
      windowOnly: true,
      invoke: { method, callback in
        invokedMethod = method
        lateCallback = callback
      },
      cleanup: { approved in
        cleanupOutcomes.append(approved)
      }
    )

    XCTAssertEqual(invokedMethod, "windowWillClose")
    XCTAssertEqual(cleanupOutcomes, [])
    XCTAssertEqual(cancelCount, 0)

    let fireTimeout = try XCTUnwrap(scheduledTimeout)
    fireTimeout()
    XCTAssertEqual(cleanupOutcomes, [false])
    XCTAssertEqual(cancelCount, 0)

    lateCallback?(true)
    XCTAssertEqual(cleanupOutcomes, [false])
  }

  func testClosePrepareTimelyReplyCancelsTimeoutAndIgnoresLateTimeout() throws {
    var scheduledTimeout: (() -> Void)?
    var cancelCount = 0
    let coordinator = ClosePrepareCoordinator { timeout in
      scheduledTimeout = timeout
      return { cancelCount += 1 }
    }
    var cleanupOutcomes: [Bool] = []

    coordinator.prepare(
      windowOnly: true,
      invoke: { _, callback in
        callback(true)
      },
      cleanup: { approved in
        cleanupOutcomes.append(approved)
      }
    )

    XCTAssertEqual(cancelCount, 1)
    XCTAssertEqual(cleanupOutcomes, [true])
    try XCTUnwrap(scheduledTimeout)()
    XCTAssertEqual(cleanupOutcomes, [true])
  }

  func testClosePrepareMainProcessTimeoutSettlesOnceWithFalse() throws {
    var scheduledTimeout: (() -> Void)?
    let coordinator = ClosePrepareCoordinator { timeout in
      scheduledTimeout = timeout
      return {}
    }
    var invokedMethod: String?
    var lateCallback: ((Bool) -> Void)?
    var cleanupOutcomes: [Bool] = []

    coordinator.prepare(
      windowOnly: false,
      invoke: { method, callback in
        invokedMethod = method
        lateCallback = callback
      },
      cleanup: { approved in
        cleanupOutcomes.append(approved)
      }
    )

    XCTAssertEqual(invokedMethod, "applicationWillTerminate")
    try XCTUnwrap(scheduledTimeout)()
    XCTAssertEqual(cleanupOutcomes, [false])
    lateCallback?(true)
    XCTAssertEqual(cleanupOutcomes, [false])
  }

  func testNewFileGrantCreatesNothingUntilItIsConsumed() throws {
    try withSyntheticDirectory { directory in
      let destination = directory.appendingPathComponent("synthetic.bin")
      let files = ScopedFiles()
      let first = try files.selectNewFile(destination)
      XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
      XCTAssertNotNil(first.destinationIdentity)
      files.discardSaveGrant(first.token)
      XCTAssertThrowsError(try files.writeNewFile(first.token, bytes: Data([1, 2]))) {
        XCTAssertEqual(($0 as? FileOperationError)?.kind, .notFound)
      }
      XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))

      let second = try files.selectNewFile(destination)
      XCTAssertEqual(first.destinationIdentity, second.destinationIdentity)
      let created = try files.writeNewFile(second.token, bytes: Data([1, 2]))
      let result = try files.readFile(created.reference.data, maxBytes: 2)
      XCTAssertEqual(result.bytes, Data([1, 2]))
      XCTAssertNotNil(created.identity)
      XCTAssertEqual(result.identity, created.identity)
      XCTAssertEqual(created.reference.url, destination)
      XCTAssertThrowsError(try files.writeNewFile(second.token, bytes: Data([3]))) {
        XCTAssertEqual(($0 as? FileOperationError)?.kind, .notFound)
      }
    }
  }

  func testSaveGrantDestinationIdentityUsesOSVolumeAndMatchesEquivalentTargets() throws {
    try withSyntheticDirectory { directory in
      let sub = directory.appendingPathComponent("sub", isDirectory: true)
      try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: false)
      let files = ScopedFiles()

      let first = try files.selectNewFile(directory.appendingPathComponent("Alpha.kdbx"))
      let second = try files.selectNewFile(directory.appendingPathComponent("Beta.kdbx"))
      let otherDir = try files.selectNewFile(sub.appendingPathComponent("Alpha.kdbx"))
      let id1 = try XCTUnwrap(first.destinationIdentity)
      let id2 = try XCTUnwrap(second.destinationIdentity)
      let id3 = try XCTUnwrap(otherDir.destinationIdentity)
      XCTAssertNotEqual(id1, id2)
      XCTAssertNotEqual(id1, id3)
      XCTAssertFalse(id1.value.contains("Alpha.kdbx"))
      XCTAssertFalse(id1.value.contains(directory.path))

      let caseInsensitive = fpathconf(try ScopedFiles.openDirectory(directory), _PC_CASE_SENSITIVE) == 0
      if caseInsensitive {
        let differentCase = try files.selectNewFile(directory.appendingPathComponent("alpha.kdbx"))
        XCTAssertEqual(id1, differentCase.destinationIdentity)
      }
    }
  }

  func testNewFilePublicationPreservesCompetingDestination() throws {
    try withSyntheticDirectory { directory in
      let destination = directory.appendingPathComponent("synthetic.bin")
      let files = ScopedFiles()
      let grant = try files.selectNewFile(destination)
      try Data([2]).write(to: destination)
      XCTAssertThrowsError(try files.writeNewFile(grant.token, bytes: Data([1]))) {
        XCTAssertEqual(($0 as? FileOperationError)?.kind, .alreadyExists)
      }
      XCTAssertEqual(try Data(contentsOf: destination), Data([2]))
      XCTAssertThrowsError(try files.selectNewFile(destination)) {
        XCTAssertEqual(($0 as? FileOperationError)?.kind, .alreadyExists)
      }
    }
  }

  func testNewFilePublicationFailsBeforeWriteWhenParentIsUnavailable() throws {
    try withSyntheticDirectory { directory in
      let parent = directory.appendingPathComponent("parent", isDirectory: true)
      try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false)
      let destination = parent.appendingPathComponent("synthetic.bin")
      let files = ScopedFiles()
      let grant = try files.selectNewFile(destination)
      try FileManager.default.removeItem(at: parent)
      XCTAssertThrowsError(try files.writeNewFile(grant.token, bytes: Data([1]))) {
        let failure = $0 as? FileOperationError
        XCTAssertEqual(failure?.kind, .notFound)
        XCTAssertEqual(failure?.systemError, PlatformSystemErrorDetail(domain: .posix, code: ENOENT))
      }
      XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    }
  }

  func testSaveGrantsStayThreadSafeAndSingleUseUnderConcurrentSelectWriteAndDiscard() throws {
    try withSyntheticDirectory { directory in
      let files = ScopedFiles()
      let workers = 8
      let rounds = 40
      let failuresLock = NSLock()
      var failures: [String] = []
      func recordFailure(_ message: String) {
        failuresLock.withLock { failures.append(message) }
      }

      let startGate = DispatchGroup()
      startGate.enter()
      let doneGroup = DispatchGroup()
      for worker in 0..<workers {
        doneGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
          defer { doneGroup.leave() }
          startGate.wait()
          for round in 0..<rounds {
            let destination = directory.appendingPathComponent("concurrent-\(worker)-\(round).bin")
            do {
              let grant = try files.selectNewFile(destination)
              if round.isMultiple(of: 2) {
                let payload = Data([UInt8(worker & 0xFF), UInt8(round & 0xFF)])
                let created = try files.writeNewFile(grant.token, bytes: payload)
                let read = try files.readFile(created.reference.data, maxBytes: payload.count)
                if read.bytes != payload {
                  recordFailure("Unexpected bytes for \(destination.lastPathComponent)")
                }
                do {
                  _ = try files.writeNewFile(grant.token, bytes: payload)
                  recordFailure("Grant \(grant.token) was consumed twice")
                } catch let error as FileOperationError where error.kind == .notFound {
                }
              } else {
                files.discardSaveGrant(grant.token)
                do {
                  _ = try files.writeNewFile(grant.token, bytes: Data([1]))
                  recordFailure("Discarded grant \(grant.token) still succeeded")
                } catch let error as FileOperationError where error.kind == .notFound {
                }
                if FileManager.default.fileExists(atPath: destination.path) {
                  recordFailure("Discarded grant created file \(destination.lastPathComponent)")
                }
              }
            } catch {
              recordFailure("Worker \(worker) round \(round) failed: \(error)")
            }
          }
        }
      }
      startGate.leave()
      doneGroup.wait()
      XCTAssertEqual(failures, [])

      for trial in 0..<80 {
        let destination = directory.appendingPathComponent("race-\(trial).bin")
        let grant = try files.selectNewFile(destination)
        let payload = Data([UInt8(trial & 0xFF), 0xAA])
        let raceGate = DispatchGroup()
        raceGate.enter()
        let raceDone = DispatchGroup()
        var wins = 0
        var notFounds = 0
        var otherErrors: [Error] = []
        let outcomeLock = NSLock()
        for _ in 0..<2 {
          raceDone.enter()
          DispatchQueue.global(qos: .userInitiated).async {
            defer { raceDone.leave() }
            raceGate.wait()
            do {
              _ = try files.writeNewFile(grant.token, bytes: payload)
              outcomeLock.withLock { wins += 1 }
            } catch let error as FileOperationError where error.kind == .notFound {
              outcomeLock.withLock { notFounds += 1 }
            } catch {
              outcomeLock.withLock { otherErrors.append(error) }
            }
          }
        }
        raceGate.leave()
        raceDone.wait()
        XCTAssertTrue(otherErrors.isEmpty, "Unexpected racing errors on trial \(trial): \(otherErrors)")
        XCTAssertEqual(wins, 1, "Exactly one racer must consume grant on trial \(trial)")
        XCTAssertEqual(notFounds, 1, "Losing racer must observe notFound on trial \(trial)")
      }
    }
  }

  func testPostPublishFailurePreservesWhitelistedSystemErrorOnOutcomeUncertain() throws {
    try withSyntheticDirectory { directory in
      let files = ScopedFiles()

      let whitelistedDest = directory.appendingPathComponent("whitelisted.bin")
      XCTAssertThrowsError(
        try files.publish(at: whitelistedDest, bytes: Data([1, 2]), exclusive: true) { _, _ in
          throw NSError(domain: NSOSStatusErrorDomain, code: -67034)
        }
      ) {
        let failure = $0 as? FileOperationError
        XCTAssertEqual(failure?.kind, .outcomeUncertain)
        XCTAssertEqual(
          failure?.systemError,
          PlatformSystemErrorDetail(domain: .osStatus, code: -67034)
        )
      }
      XCTAssertEqual(try Data(contentsOf: whitelistedDest), Data([1, 2]))

      let unknownDest = directory.appendingPathComponent("unknown.bin")
      XCTAssertThrowsError(
        try files.publish(at: unknownDest, bytes: Data([3, 4]), exclusive: true) { _, _ in
          throw NSError(domain: "com.example.UntrustedDomain", code: 987654)
        }
      ) {
        let failure = $0 as? FileOperationError
        XCTAssertEqual(failure?.kind, .outcomeUncertain)
        XCTAssertNil(failure?.systemError)
      }
      XCTAssertEqual(try Data(contentsOf: unknownDest), Data([3, 4]))
    }
  }

  func testReadFileReturnsIdentityAndRespectsByteBound() throws {
    try withSyntheticDirectory { directory in
      let file = directory.appendingPathComponent("synthetic.bin")
      let bytes = Data(repeating: 3, count: 64 * 1024 + 1)
      try bytes.write(to: file)
      let files = ScopedFiles()
      let reference = try files.createReference(to: file)
      XCTAssertThrowsError(try files.readFile(reference.data, maxBytes: bytes.count - 1)) {
        XCTAssertEqual(($0 as? FileOperationError)?.kind, .tooLarge)
      }
      let result = try files.readFile(reference.data, maxBytes: bytes.count)
      XCTAssertEqual(result.bytes, bytes)
      XCTAssertNotNil(result.identity)
      XCTAssertEqual(result.writable, true)
      try Data().write(to: file)
      let empty = try files.readFile(reference.data, maxBytes: 0)
      XCTAssertTrue(empty.bytes.isEmpty)
      XCTAssertEqual(empty.identity, result.identity)
      let aboveLegacyCap = try files.readFile(reference.data, maxBytes: 33 * 1024 * 1024)
      XCTAssertTrue(aboveLegacyCap.bytes.isEmpty)
    }
  }

  func testReadFileRejectsNonregularTarget() throws {
    try withSyntheticDirectory { directory in
      let files = ScopedFiles()
      let reference = try files.createReference(to: directory)
      XCTAssertThrowsError(try files.readFile(reference.data, maxBytes: 100)) {
        XCTAssertEqual(($0 as? FileOperationError)?.kind, .invalidReference)
      }
    }
  }

  func testAtomicReplacementPreservesModeAndReturnsPublishedIdentity() throws {
    try withSyntheticDirectory { directory in
      let source = directory.appendingPathComponent("synthetic.bin")
      try Data([1]).write(to: source)
      XCTAssertEqual(chmod(source.path, 0o640), 0)
      let files = ScopedFiles()
      let reference = try files.createReference(to: source)
      let original = try XCTUnwrap(files.readFile(reference.data, maxBytes: 1).identity)
      let published = try XCTUnwrap(files.atomicReplace(reference.data, bytes: Data([2])))
      let result = try files.readFile(reference.data, maxBytes: 1)
      XCTAssertEqual(result.bytes, Data([2]))
      XCTAssertEqual(result.identity, published)
      XCTAssertNotEqual(published, original)
      let mode = try FileManager.default.attributesOfItem(atPath: source.path)[.posixPermissions] as? NSNumber
      XCTAssertEqual(mode?.intValue, 0o640)
    }
  }

  func testAtomicReplacementRejectsReadOnlyFileWithoutChangingIt() throws {
    try withSyntheticDirectory { directory in
      let source = directory.appendingPathComponent("synthetic.bin")
      let originalBytes = Data([1])
      try originalBytes.write(to: source)
      let files = ScopedFiles()
      let reference = try files.createReference(to: source)
      let original = try XCTUnwrap(files.readFile(reference.data, maxBytes: 1).identity)
      let manager = FileManager.default
      let mode = try XCTUnwrap(manager.attributesOfItem(atPath: source.path)[.posixPermissions])
      try manager.setAttributes([.posixPermissions: 0o400], ofItemAtPath: source.path)
      defer { XCTAssertNoThrow(try manager.setAttributes([.posixPermissions: mode], ofItemAtPath: source.path)) }

      XCTAssertThrowsError(try files.atomicReplace(reference.data, bytes: Data([2]))) {
        XCTAssertEqual(($0 as? FileOperationError)?.kind, .permissionDenied)
      }
      let result = try files.readFile(reference.data, maxBytes: 1)
      XCTAssertEqual(result.bytes, originalBytes)
      XCTAssertEqual(result.identity, original)
    }
  }

  func testAtomicReplacementRejectsReadOnlyDirectoryWithoutChangingFile() throws {
    try withSyntheticDirectory { directory in
      let source = directory.appendingPathComponent("synthetic.bin")
      let originalBytes = Data([1])
      try originalBytes.write(to: source)
      let files = ScopedFiles()
      let reference = try files.createReference(to: source)
      let original = try XCTUnwrap(files.readFile(reference.data, maxBytes: 1).identity)
      let manager = FileManager.default
      let mode = try XCTUnwrap(manager.attributesOfItem(atPath: directory.path)[.posixPermissions])
      try manager.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
      defer { XCTAssertNoThrow(try manager.setAttributes([.posixPermissions: mode], ofItemAtPath: directory.path)) }

      XCTAssertThrowsError(try files.atomicReplace(reference.data, bytes: Data([2]))) {
        XCTAssertEqual(($0 as? FileOperationError)?.kind, .permissionDenied)
      }
      let result = try files.readFile(reference.data, maxBytes: 1)
      XCTAssertEqual(result.bytes, originalBytes)
      XCTAssertEqual(result.identity, original)
    }
  }

  func testAtomicReplacementDoesNotRecreateRemovedFile() throws {
    try withSyntheticDirectory { directory in
      let source = directory.appendingPathComponent("synthetic.bin")
      try Data([1]).write(to: source)
      let files = ScopedFiles()
      let reference = try files.createReference(to: source)
      try FileManager.default.removeItem(at: source)

      XCTAssertThrowsError(try files.atomicReplace(reference.data, bytes: Data([2]))) {
        let failure = ($0 as? FileOperationError)?.kind
        XCTAssertTrue(failure == .notFound || failure == .invalidReference, "Unexpected failure: \($0)")
      }
      var info = stat()
      let status = lstat(source.path, &info)
      let failure = errno
      XCTAssertEqual(status, -1)
      XCTAssertEqual(failure, ENOENT)
    }
  }

  func testAtomicReplacementDoesNotFollowOrOverwriteSubstitutedSymlink() throws {
    try withSyntheticDirectory { directory in
      let source = directory.appendingPathComponent("synthetic.bin")
      let target = directory.appendingPathComponent("target.bin")
      try Data([1]).write(to: source)
      let targetBytes = Data([3])
      try targetBytes.write(to: target)
      let files = ScopedFiles()
      let reference = try files.createReference(to: source)
      let manager = FileManager.default
      try manager.removeItem(at: source)
      try manager.createSymbolicLink(atPath: source.path, withDestinationPath: target.lastPathComponent)

      XCTAssertThrowsError(try files.atomicReplace(reference.data, bytes: Data([2]))) {
        let failure = ($0 as? FileOperationError)?.kind
        XCTAssertTrue(failure == .notFound || failure == .invalidReference, "Unexpected failure: \($0)")
      }
      XCTAssertEqual(try manager.destinationOfSymbolicLink(atPath: source.path), target.lastPathComponent)
      XCTAssertEqual(try Data(contentsOf: target), targetBytes)
    }
  }

  func testDiscardingAnEarlierDropPreservesItsReplacement() throws {
    try withSyntheticDirectory { directory in
      let firstURL = directory.appendingPathComponent("synthetic-A")
      let secondURL = directory.appendingPathComponent("synthetic-B")
      try Data([1]).write(to: firstURL)
      try Data([2]).write(to: secondURL)
      let drops = DroppedFileHandles()
      let first = try drops.receive(firstURL)
      let second = try drops.receive(secondURL)
      drops.discard(first)
      XCTAssertThrowsError(try drops.take(first))
      XCTAssertThrowsError(try drops.receive(directory)) {
        XCTAssertEqual(($0 as? FileOperationError)?.kind, .invalidReference)
      }
      XCTAssertEqual(try drops.take(second), secondURL)
      XCTAssertThrowsError(try drops.take(second))
      let last = try drops.receive(firstURL)
      drops.discard(last)
      XCTAssertThrowsError(try drops.take(last))
    }
  }

  func testMultipleDropHandlesStayIndependentUntilTakenOrDiscarded() throws {
    try withSyntheticDirectory { directory in
      let firstURL = directory.appendingPathComponent("synthetic-A")
      let secondURL = directory.appendingPathComponent("synthetic-B")
      try Data([1]).write(to: firstURL)
      try Data([2]).write(to: secondURL)
      let drops = DroppedFileHandles()
      let first = try drops.receive(firstURL)
      let second = try drops.receive(secondURL)
      XCTAssertNotEqual(first, second)
      XCTAssertEqual(try drops.take(first), firstURL)
      XCTAssertThrowsError(try drops.take(first)) {
        XCTAssertEqual(($0 as? FileOperationError)?.kind, .notFound)
      }
      XCTAssertEqual(try drops.take(second), secondURL)
      XCTAssertThrowsError(try drops.take(second)) {
        XCTAssertEqual(($0 as? FileOperationError)?.kind, .notFound)
      }
    }
  }

  func testDropFilterAndHandlesRejectSymlinksToRegularFilesAndDirectories() throws {
    try withSyntheticDirectory { directory in
      let regularFile = directory.appendingPathComponent("synthetic-regular.kdbx")
      let subdir = directory.appendingPathComponent("synthetic-dir", isDirectory: true)
      let fileSymlink = directory.appendingPathComponent("synthetic-file-link.kdbx")
      let dirSymlink = directory.appendingPathComponent("synthetic-dir-link")
      try Data([1, 2, 3]).write(to: regularFile)
      try FileManager.default.createDirectory(at: subdir, withIntermediateDirectories: false)
      try FileManager.default.createSymbolicLink(atPath: fileSymlink.path, withDestinationPath: regularFile.path)
      try FileManager.default.createSymbolicLink(atPath: dirSymlink.path, withDestinationPath: subdir.path)

      XCTAssertNil(ScopedFiles.firstDroppedRegularFile(in: [fileSymlink, dirSymlink, subdir]))
      XCTAssertEqual(
        ScopedFiles.firstDroppedRegularFile(in: [fileSymlink, subdir, regularFile]),
        regularFile
      )
      let drops = DroppedFileHandles()
      XCTAssertThrowsError(try drops.receive(fileSymlink)) {
        XCTAssertEqual(($0 as? FileOperationError)?.kind, .invalidReference)
      }
      XCTAssertThrowsError(try drops.receive(dirSymlink)) {
        XCTAssertEqual(($0 as? FileOperationError)?.kind, .invalidReference)
      }
    }
  }

  private func withSyntheticDirectory(_ body: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(directory)
  }

  private func makeIsolatedStoreDirectory() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("keeva-secure-store-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
    return dir
  }

  func testHidingWindowAllowsAnotherProtectedReadAfterCancellation() async throws {
    let dir = try makeIsolatedStoreDirectory()
    let store = SecureStore(
      service: "tech.taicheng.keeva.contracts." + UUID().uuidString,
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage()
    )
    store.cancelAuthentication()
    do {
      _ = try await store.get("absent", prompt: "Synthetic contract read")
      XCTFail("The synthetic account must be absent")
    } catch {
      XCTAssertEqual((error as? SecureStore.Failure)?.kind, .notFound)
    }
  }

  func testClosingChannelCancelsProtectedReadsAndStillAllowsCleanup() async throws {
    let dir = try makeIsolatedStoreDirectory()
    let store = SecureStore(
      service: "tech.taicheng.keeva.contracts." + UUID().uuidString,
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage()
    )
    store.cancelAuthentication(closingStore: true)
    do {
      _ = try await store.get("absent", prompt: "Synthetic contract read")
      XCTFail("A closing store must reject new protected reads")
    } catch {
      XCTAssertEqual((error as? SecureStore.Failure)?.kind, .cancelled)
    }
    try store.delete("absent")
  }

  func testClosingStoreCompletesAPendingProtectedReadWithoutBiometricInput() async throws {
    let dir = try makeIsolatedStoreDirectory()
    let pending = ControlledContinuation()
    let started = expectation(description: "The protected read started")
    let returnedBeforeClose = XCTestExpectation(description: "The read returned before closing")
    let finished = expectation(description: "Closing must complete the pending read")
    var suspendNextContext = false
    var pendingContext: RecordingBiometricContext?
    let store = SecureStore(
      service: "tech.taicheng.keeva.contracts." + UUID().uuidString,
      makeContext: {
        let context = RecordingBiometricContext(domainState: Data([1, 2, 3]))
        if suspendNextContext {
          pendingContext = context
          context.evaluateHandler = { _, _ in
            started.fulfill()
            return try await pending.wait()
          }
          context.onInvalidate = {
            pending.resolve(with: .failure(LAError(.appCancel)))
          }
        }
        return context
      },
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage()
    )
    let account = "pending-read"
    try await store.put(account, Data(repeating: 0x07, count: 32), policy: "biometricProtected", prompt: "Synthetic contract enroll")
    defer {
      do {
        try store.delete(account)
        XCTAssertEqual(try store.list(), [], "The synthetic item must be removed after closing")
      } catch {
        XCTFail("Failed to remove synthetic item after closing: \(error)")
      }
    }

    suspendNextContext = true
    Task.detached {
      defer {
        returnedBeforeClose.fulfill()
        finished.fulfill()
      }
      do {
        _ = try await store.get(account, prompt: "Synthetic contract read")
        XCTFail("A protected read must not succeed without biometric input")
      } catch {
        XCTAssertEqual((error as? SecureStore.Failure)?.kind, .cancelled)
      }
    }
    await fulfillment(of: [started], timeout: 3)
    let before = await XCTWaiter.fulfillment(of: [returnedBeforeClose], timeout: 0.2)
    XCTAssertEqual(before, .timedOut, "The protected read must be pending at shutdown")
    store.cancelAuthentication(closingStore: true)
    await fulfillment(of: [finished], timeout: 3)
    XCTAssertEqual(pendingContext?.invalidated, true)
  }

  func testListingAndDeletingAnAccountAreScopedToItsService() async throws {
    let dir = try makeIsolatedStoreDirectory()
    let biometric = InMemoryBiometricStorage()
    let service = "tech.taicheng.keeva.contracts." + UUID().uuidString
    let store = SecureStore(
      service: service,
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: biometric
    )
    let other = SecureStore(
      service: service + ".other",
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: biometric
    )
    let account = "synthetic"
    try await store.put(account, Data(repeating: 0x07, count: 32), policy: "deviceUnlocked")
    XCTAssertEqual(try store.list(), [account])
    XCTAssertEqual(try other.list(), [])
    try store.delete(account)
    try store.delete(account) // idempotent
    XCTAssertEqual(try store.list(), [])
  }

  func testPuttingDuplicateAccountRecreatesItWithTheRequestedAccessPolicy() async throws {
    let dir = try makeIsolatedStoreDirectory()
    let service = "tech.taicheng.keeva.contracts." + UUID().uuidString
    let store = SecureStore(
      service: service,
      makeContext: { RecordingBiometricContext(domainState: Data([1, 2, 3])) },
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage()
    )
    let account = "synthetic-duplicate"
    let firstDek = Data(repeating: 0x01, count: 32)
    let secondDek = Data(repeating: 0x02, count: 32)
    try await store.put(account, firstDek, policy: "deviceUnlocked")

    try await store.put(account, secondDek, policy: "biometricProtected", prompt: "Synthetic contract enroll")
    do {
      _ = try await store.get(account, prompt: "")
      XCTFail("A silent read of a biometricProtected item must not succeed")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, SecureStore.Failure(errSecInteractionNotAllowed))
      XCTAssertEqual((error as? SecureStore.Failure)?.kind, .unavailable)
    }
    let stored = try await store.get(account, prompt: "Synthetic contract read")
    XCTAssertEqual(stored, secondDek)
  }

  func testSilentKeychainReadReportsInteractionRequiredWithoutOpeningAuthentication() async throws {
    let dir = try makeIsolatedStoreDirectory()
    let service = "tech.taicheng.keeva.contracts." + UUID().uuidString
    var createdContexts: [RecordingBiometricContext] = []
    let store = SecureStore(
      service: service,
      makeContext: {
        let context = RecordingBiometricContext(domainState: Data([1, 2, 3]))
        createdContexts.append(context)
        return context
      },
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage()
    )
    let account = "synthetic-silent-read"
    try await store.put(account, Data(repeating: 0x5A, count: 32), policy: "biometricProtected", prompt: "Synthetic contract enroll")
    createdContexts.removeAll()
    do {
      _ = try await store.get(account, prompt: "")
      XCTFail("A silent read must report interaction required")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, SecureStore.Failure(errSecInteractionNotAllowed))
    }
    XCTAssertEqual(createdContexts.first?.canEvaluateCount ?? 0, 0)
    XCTAssertEqual(createdContexts.first?.evaluateCount ?? 0, 0)
  }

  func testAllowBackgroundBiometricReadBypassesForegroundGateWhileDefaultStillRejects() async throws {
    let dir = try makeIsolatedStoreDirectory()
    let service = "tech.taicheng.keeva.contracts." + UUID().uuidString
    var foreground = true
    let store = SecureStore(
      service: service,
      makeContext: { RecordingBiometricContext(domainState: Data([9, 8, 7])) },
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage(),
      canPresentBiometrics: { foreground }
    )
    let account = "synthetic-external-headless"
    let dek = Data(repeating: 0x3C, count: 32)
    try await store.put(account, dek, policy: "biometricProtected", prompt: "Enroll")

    foreground = false
    do {
      _ = try await store.get(account, prompt: "Foreground unlock")
      XCTFail("Foreground interactive read must fail with notForeground when inactive")
    } catch {
      XCTAssertEqual((error as? SecureStore.Failure)?.kind, .notForeground)
    }

    let recovered = try await store.get(
      account,
      prompt: "External unlock",
      allowBackground: true
    )
    XCTAssertEqual(recovered, dek)
  }

  func testDataProtectionKeychainQueriesAndDuplicateHandling() async throws {
    var addedQueries: [[String: Any]] = []
    var copiedQueries: [[String: Any]] = []
    var deletedQueries: [[String: Any]] = []
    var items: [String: Data] = [:]
    var simulateDuplicateOnNextAdd = false
    var listOverride: [[String: Any]]?

    let ops = SystemKeychainOps(
      add: { cfQuery in
        let query = cfQuery as! [String: Any]
        addedQueries.append(query)
        if simulateDuplicateOnNextAdd {
          simulateDuplicateOnNextAdd = false
          return errSecDuplicateItem
        }
        guard let account = query[kSecAttrAccount as String] as? String,
              let data = query[kSecValueData as String] as? Data else {
          return errSecParam
        }
        items[account] = data
        return errSecSuccess
      },
      copyMatching: { cfQuery, resultPtr in
        let query = cfQuery as! [String: Any]
        copiedQueries.append(query)
        if query[kSecReturnAttributes as String] as? Bool == true {
          if let listOverride {
            resultPtr?.pointee = listOverride as CFArray
            return errSecSuccess
          }
          let attrs = items.keys.sorted().map { [kSecAttrAccount as String: $0] as [String: Any] }
          resultPtr?.pointee = attrs as CFArray
          return errSecSuccess
        }
        guard let account = query[kSecAttrAccount as String] as? String,
              let data = items[account] else {
          return errSecItemNotFound
        }
        resultPtr?.pointee = data as CFData
        return errSecSuccess
      },
      delete: { cfQuery in
        let query = cfQuery as! [String: Any]
        deletedQueries.append(query)
        guard let account = query[kSecAttrAccount as String] as? String else {
          return errSecParam
        }
        return items.removeValue(forKey: account) == nil ? errSecItemNotFound : errSecSuccess
      }
    )

    let backend = DataProtectionKeychainBackend(ops: ops)
    let dir = try makeIsolatedStoreDirectory()
    let service = "tech.taicheng.keeva.contracts." + UUID().uuidString
    let store = SecureStore(
      service: service,
      makeContext: { RecordingBiometricContext(domainState: Data([1, 2, 3])) },
      backend: backend,
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage()
    )

    let deviceDek = Data((0..<32).map(UInt8.init))
    try await store.put("dev-acct", deviceDek, policy: "deviceUnlocked")
    let devQuery = try XCTUnwrap(addedQueries.last)
    XCTAssertEqual(devQuery[kSecClass as String] as? String, kSecClassGenericPassword as String)
    XCTAssertEqual(devQuery[kSecUseDataProtectionKeychain as String] as? Bool, true)
    XCTAssertEqual(devQuery[kSecAttrService as String] as? String, service)
    XCTAssertEqual(devQuery[kSecAttrAccount as String] as? String, "dev-acct")
    XCTAssertEqual(devQuery[kSecValueData as String] as? Data, deviceDek)
    XCTAssertEqual(
      devQuery[kSecAttrAccessible as String] as? String,
      kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
    )
    XCTAssertNil(devQuery[kSecAttrAccessControl as String])

    // Duplicate item triggers delete + re-add.
    simulateDuplicateOnNextAdd = true
    let rotatedDek = Data((32..<64).map(UInt8.init))
    try await store.put("dev-acct", rotatedDek, policy: "deviceUnlocked")
    XCTAssertEqual(deletedQueries.count, 1)
    let rotatedRead = try await store.get("dev-acct", prompt: "")
    XCTAssertEqual(rotatedRead, rotatedDek)

    // Biometric query attaches SecAccessControl and LAContext, never kSecAttrAccessible.
    let bioDek = Data(repeating: 0xAB, count: 32)
    try await store.put("bio-acct", bioDek, policy: "biometricProtected", prompt: "Enable Touch ID")
    let bioQuery = try XCTUnwrap(addedQueries.last)
    XCTAssertEqual(bioQuery[kSecUseDataProtectionKeychain as String] as? Bool, true)
    XCTAssertNotNil(bioQuery[kSecAttrAccessControl as String])
    XCTAssertNil(bioQuery[kSecAttrAccessible as String])
    XCTAssertEqual(bioQuery[kSecValueData as String] as? Data, bioDek)

    // Direct native LAContext check on copy query for interactive vs silent reads.
    let nativeInteractive = LABiometricAuthContext()
    _ = backend.get(service: service, account: "bio-acct", interactive: true, prompt: "Unlock DEK", context: nativeInteractive)
    let interactiveQuery = try XCTUnwrap(copiedQueries.last)
    let interactiveCtx = try XCTUnwrap(interactiveQuery[kSecUseAuthenticationContext as String] as? LAContext)
    XCTAssertFalse(interactiveCtx.interactionNotAllowed)
    XCTAssertEqual(interactiveCtx.localizedReason, "Unlock DEK")

    let nativeSilent = LABiometricAuthContext()
    _ = backend.get(service: service, account: "bio-acct", interactive: false, prompt: "", context: nativeSilent)
    let silentQuery = try XCTUnwrap(copiedQueries.last)
    let silentCtx = try XCTUnwrap(silentQuery[kSecUseAuthenticationContext as String] as? LAContext)
    XCTAssertTrue(silentCtx.interactionNotAllowed)

    // list query never requests kSecReturnData and skips missing/empty account entries.
    listOverride = [
      [kSecAttrAccount as String: "bio-acct"],
      [kSecAttrAccount as String: ""],
      [:],
      [kSecAttrAccount as String: "dev-acct"],
      [kSecAttrAccount as String: 12345],
    ]
    XCTAssertEqual(try store.list(), ["bio-acct", "dev-acct"])
    let listQuery = try XCTUnwrap(copiedQueries.last)
    XCTAssertEqual(listQuery[kSecReturnAttributes as String] as? Bool, true)
    XCTAssertNil(listQuery[kSecReturnData as String])

    // delete is idempotent even when item is absent.
    try store.delete("dev-acct")
    try store.delete("dev-acct")
  }

  func testMissingEntitlementFallsBackToRawFileStoreWithStrictPermissionsAndSkipsCorruptListItems() async throws {
    let dir = try makeIsolatedStoreDirectory()
    let service = "tech.taicheng.keeva.contracts." + UUID().uuidString
    let store = SecureStore(
      service: service,
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage()
    )
    let account = "remote-connection-v1:synthetic"
    let dek = Data((0..<32).map(UInt8.init))
    try await store.put(account, dek, policy: "deviceUnlocked")

    let serviceDir = dir.appendingPathComponent(RawKeyFileStore.sha256Hex(service), isDirectory: true)
    let fileURL = serviceDir.appendingPathComponent(RawKeyFileStore.filename(for: account))
    let dirPerms = try FileManager.default.attributesOfItem(atPath: serviceDir.path)[.posixPermissions] as? Int
    let filePerms = try FileManager.default.attributesOfItem(atPath: fileURL.path)[.posixPermissions] as? Int
    XCTAssertEqual(dirPerms, 0o700)
    XCTAssertEqual(filePerms, 0o600)

    let reloaded = SecureStore(
      service: service,
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage()
    )
    let reloadedValue = try await reloaded.get(account, prompt: "")
    XCTAssertEqual(reloadedValue, dek)

    // Inject corrupt and mismatched-account fallback files; list must skip and keep valid entries.
    try Data("{corrupt-json".utf8).write(to: serviceDir.appendingPathComponent("corrupt.key"))
    let mismatched = try JSONEncoder().encode(["account": "other-account", "dek": dek.base64EncodedString()])
    try mismatched.write(to: serviceDir.appendingPathComponent(RawKeyFileStore.filename(for: "wrong-name")))
    let missingAccount = try JSONEncoder().encode(["dek": dek.base64EncodedString()])
    try missingAccount.write(to: serviceDir.appendingPathComponent("missing-account.key"))
    XCTAssertEqual(try reloaded.list(), [account])

    // Corrupt target file rejects read without crashing.
    try Data("not-json".utf8).write(to: fileURL, options: .atomic)
    do {
      _ = try await reloaded.get(account, prompt: "")
      XCTFail("Corrupt fallback file must fail read")
    } catch {
      XCTAssertEqual((error as? SecureStore.Failure)?.kind, .unavailable)
    }

    // Empty DEK is rejected without writing.
    do {
      try await store.put("empty-dek", Data(), policy: "deviceUnlocked")
      XCTFail("Empty DEK must be rejected")
    } catch {
      XCTAssertEqual((error as? SecureStore.Failure)?.kind, .failed)
    }
  }

  func testBiometricSecretsStayInMemoryOnlyOnFallbackAndShareAcrossWindowsUntilCleared() async throws {
    let dir = try makeIsolatedStoreDirectory()
    let sharedRam = InMemoryBiometricStorage()
    let service = "tech.taicheng.keeva.contracts." + UUID().uuidString
    let settingsWindowStore = SecureStore(
      service: service,
      makeContext: { RecordingBiometricContext(domainState: Data([1, 2, 3])) },
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: sharedRam
    )
    let mainWindowStore = SecureStore(
      service: service,
      makeContext: { RecordingBiometricContext(domainState: Data([1, 2, 3])) },
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: sharedRam
    )

    let bioDek = Data(repeating: 0x98, count: 32)
    let deviceDek = Data(repeating: 0x11, count: 32)
    try await settingsWindowStore.put("quick-uuid", bioDek, policy: "biometricProtected", prompt: "Enable Touch ID")
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), [], "Biometric fallback must never write files to disk")
    XCTAssertEqual(try mainWindowStore.list(), ["quick-uuid"])
    let sharedRead = try await mainWindowStore.get("quick-uuid", prompt: "Unlock")
    XCTAssertEqual(sharedRead, bioDek)

    // Simulating process restart clears RAM secrets while keeping fallback raw key files intact.
    try await mainWindowStore.put("remote-connection-v1:1", deviceDek, policy: "deviceUnlocked")
    sharedRam.clearAll()
    XCTAssertEqual(try mainWindowStore.list(), ["remote-connection-v1:1"])
    do {
      _ = try await mainWindowStore.get("quick-uuid", prompt: "Unlock")
      XCTFail("Cleared RAM biometric secret must report notFound after restart")
    } catch {
      XCTAssertEqual((error as? SecureStore.Failure)?.kind, .notFound)
    }
    let persistentAfterRestart = try await mainWindowStore.get("remote-connection-v1:1", prompt: "")
    XCTAssertEqual(persistentAfterRestart, deviceDek)
  }

  func testBiometryDomainStateChangeDeletesInvalidatedItemAndReportsNotFound() async throws {
    let dir = try makeIsolatedStoreDirectory()
    let biometric = InMemoryBiometricStorage()
    let service = "tech.taicheng.keeva.contracts." + UUID().uuidString
    var currentDomain = Data([1, 2, 3])
    let store = SecureStore(
      service: service,
      makeContext: { RecordingBiometricContext(domainState: currentDomain) },
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: biometric
    )
    let account = "stale-biometry"
    try await store.put(account, Data(repeating: 0x99, count: 32), policy: "biometricProtected", prompt: "Enroll")

    currentDomain = Data([1, 2, 4])
    do {
      _ = try await store.get(account, prompt: "Unlock")
      XCTFail("Domain state change must invalidate biometric item")
    } catch {
      XCTAssertEqual((error as? SecureStore.Failure)?.kind, .notFound)
    }
    XCTAssertEqual(try store.list(), [])
  }

  func testPutRejectsAnUnknownAccessPolicyWithoutFallingBack() async throws {
    let dir = try makeIsolatedStoreDirectory()
    let store = SecureStore(
      service: "tech.taicheng.keeva.contracts." + UUID().uuidString,
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage()
    )
    do {
      try await store.put("unknown-policy", Data(repeating: 0x07, count: 32), policy: "not-a-policy")
      XCTFail("An unknown policy must not be replaced by a platform default")
    } catch {
      XCTAssertEqual((error as? SecureStore.Failure)?.kind, .unavailable)
    }
    XCTAssertEqual(try store.list(), [], "A rejected policy must not write an item")
  }

  func testKeychainGetChecksPromptBeforeBiometricAuthenticationWithoutTouchingKeychain() async throws {
    let dir = try makeIsolatedStoreDirectory()
    var events: [String] = []
    var createdContexts: [RecordingBiometricContext] = []
    let store = SecureStore(
      service: "tech.taicheng.keeva.contracts." + UUID().uuidString,
      makeContext: {
        let context = RecordingBiometricContext(
          domainState: Data([1, 2, 3]),
          onEvent: { events.append("canEvaluate") },
          onEvaluate: { events.append("evaluate") }
        )
        createdContexts.append(context)
        return context
      },
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage()
    )

    let account = "synthetic-bio"
    let dek = Data(repeating: 0x42, count: 32)
    try await store.put(account, dek, policy: "biometricProtected", prompt: "Synthetic prompt")

    events.removeAll()
    createdContexts.removeAll()
    do {
      _ = try await store.get(account, prompt: "")
      XCTFail("Empty prompt must reject without authenticating")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, SecureStore.Failure(errSecInteractionNotAllowed))
    }
    XCTAssertEqual(createdContexts.first?.canEvaluateCount ?? 0, 0)
    XCTAssertEqual(createdContexts.first?.evaluateCount ?? 0, 0)

    events.removeAll()
    createdContexts.removeAll()
    let secret = try await store.get(account, prompt: "Synthetic prompt")
    XCTAssertEqual(secret, dek)
    XCTAssertEqual(events, ["canEvaluate", "evaluate"])

    events.removeAll()
    createdContexts.removeAll()
    do {
      _ = try await store.get(account, prompt: "   \n ")
      XCTFail("Whitespace-only prompt must reject without authenticating")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, SecureStore.Failure(errSecInteractionNotAllowed))
    }
    XCTAssertTrue(events.isEmpty)
    XCTAssertEqual(createdContexts.first?.evaluateCount ?? 0, 0)
  }

  func testSilentKeychainReadStillReportsInteractionRequiredWhenBiometryIsUnavailable() async throws {
    let dir = try makeIsolatedStoreDirectory()
    let biometric = InMemoryBiometricStorage()
    let service = "tech.taicheng.keeva.contracts." + UUID().uuidString
    let account = "synthetic-silent-unavailable"
    biometric.set(Data(repeating: 0x33, count: 32), domainState: Data([1, 2, 3]), service: service, account: account)

    var createdContexts: [RecordingBiometricContext] = []
    let store = SecureStore(
      service: service,
      makeContext: {
        let context = RecordingBiometricContext(domainState: Data([1, 2, 3]))
        context.canEvaluateError = LAError(.biometryNotAvailable)
        createdContexts.append(context)
        return context
      },
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: biometric
    )

    do {
      _ = try await store.get(account, prompt: "")
      XCTFail("A silent read must report interaction required even when biometry is unavailable")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, SecureStore.Failure(errSecInteractionNotAllowed))
      XCTAssertEqual((error as? SecureStore.Failure)?.kind, .unavailable)
    }
    XCTAssertEqual(createdContexts.first?.canEvaluateCount ?? 0, 0)
    XCTAssertEqual(createdContexts.first?.evaluateCount ?? 0, 0)
  }

  func testKeychainPutBiometryRejectsEmptyAndWhitespacePromptWithoutAuthOrWrite() async throws {
    let dir = try makeIsolatedStoreDirectory()
    var createdContexts: [RecordingBiometricContext] = []
    let store = SecureStore(
      service: "tech.taicheng.keeva.contracts." + UUID().uuidString,
      makeContext: {
        let context = RecordingBiometricContext(domainState: Data([1, 2, 3]))
        createdContexts.append(context)
        return context
      },
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage()
    )
    let existingDek = Data(repeating: 0x99, count: 32)
    try await store.put("existing", existingDek, policy: "deviceUnlocked")

    for (account, prompt) in [("fresh", ""), ("existing", "   \n\t ")] {
      do {
        try await store.put(account, Data(repeating: 0x01, count: 32), policy: "biometricProtected", prompt: prompt)
        XCTFail("Empty or whitespace prompt must reject without writing")
      } catch {
        XCTAssertEqual(error as? SecureStore.Failure, SecureStore.Failure(errSecInteractionNotAllowed))
        XCTAssertEqual((error as? SecureStore.Failure)?.kind, .unavailable)
      }
    }

    XCTAssertTrue(createdContexts.allSatisfy { $0.canEvaluateCount == 0 && $0.evaluateCount == 0 })
    XCTAssertEqual(try store.list(), ["existing"])
    let preservedExisting = try await store.get("existing", prompt: "")
    XCTAssertEqual(preservedExisting, existingDek)
  }

  func testKeychainPutBiometryAuthenticatesAndReadsDomainStateOnlyAfterSuccessBeforeWrite() async throws {
    let dir = try makeIsolatedStoreDirectory()
    let biometric = InMemoryBiometricStorage()
    let service = "tech.taicheng.keeva.contracts." + UUID().uuidString
    var trace: [String] = []
    var createdContexts: [RecordingBiometricContext] = []
    let store = SecureStore(
      service: service,
      makeContext: {
        let context = RecordingBiometricContext(
          domainState: nil,
          onEvent: { trace.append("canEvaluate") },
          onEvaluate: { trace.append("evaluate") }
        )
        context.onReadDomainState = {
          trace.append("readDomainState")
          XCTAssertEqual(context.evaluateCount, 1, "Domain state must not be read before biometric evaluation")
        }
        context.evaluateHandler = { _, ctx in
          ctx.evaluatedPolicyDomainState = Data([10, 20, 30])
          return true
        }
        createdContexts.append(context)
        return context
      },
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: biometric
    )

    let firstDek = Data(repeating: 0x78, count: 32)
    try await store.put("bio-enroll", firstDek, policy: "biometricProtected", prompt: "Enable Touch ID")
    XCTAssertEqual(trace, ["canEvaluate", "evaluate", "readDomainState"])
    let putContext = try XCTUnwrap(createdContexts.first)
    XCTAssertEqual(putContext.interactionNotAllowedAtCanEvaluate, [true])
    XCTAssertEqual(putContext.interactionNotAllowedAtEvaluate, [false])
    XCTAssertEqual(putContext.evaluateReasons, ["Enable Touch ID"])

    let storedEntry = try XCTUnwrap(biometric.get(service: service, account: "bio-enroll"))
    XCTAssertEqual(storedEntry.domainState, Data([10, 20, 30]))
    XCTAssertEqual(storedEntry.data, firstDek)

    let readBack = try await store.get("bio-enroll", prompt: "Unlock")
    XCTAssertEqual(readBack, firstDek)

    trace.removeAll()
    let secondDek = Data(repeating: 0x10, count: 32)
    try await store.put("bio-enroll", secondDek, policy: "biometricProtected", prompt: "Re-enroll Touch ID")
    XCTAssertEqual(trace, ["canEvaluate", "evaluate", "readDomainState"])
    let reenrolled = try await store.get("bio-enroll", prompt: "Unlock")
    XCTAssertEqual(reenrolled, secondDek)
  }

  func testKeychainPutBiometryFailurePreservesExistingItemAndMapsErrorsLikeGet() async throws {
    let dir = try makeIsolatedStoreDirectory()
    var nextCanEvaluateError: Error?
    var nextEvaluateResult: Result<Bool, Error> = .success(true)
    var createdContexts: [RecordingBiometricContext] = []
    let store = SecureStore(
      service: "tech.taicheng.keeva.contracts." + UUID().uuidString,
      makeContext: {
        let context = RecordingBiometricContext(domainState: Data([1, 2, 3]))
        context.canEvaluateError = nextCanEvaluateError
        context.evaluateResult = nextEvaluateResult
        createdContexts.append(context)
        return context
      },
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage()
    )

    let account = "existing-account"
    let existingDek = Data(repeating: 0x12, count: 32)
    let replacementDek = Data(repeating: 0x90, count: 32)
    try await store.put(account, existingDek, policy: "deviceUnlocked")

    nextEvaluateResult = .failure(LAError(.userCancel))
    do {
      try await store.put(account, replacementDek, policy: "biometricProtected", prompt: "Enable Touch ID")
      XCTFail("userCancel must fail without overwriting existing item")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, SecureStore.Failure(laError: LAError(.userCancel)))
    }
    XCTAssertEqual(createdContexts.last?.domainStateReadCount, 0)

    nextEvaluateResult = .failure(LAError(.authenticationFailed))
    do {
      try await store.put(account, replacementDek, policy: "biometricProtected", prompt: "Enable Touch ID")
      XCTFail("authenticationFailed must fail without overwriting existing item")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, SecureStore.Failure(laError: LAError(.authenticationFailed)))
    }

    nextEvaluateResult = .success(false)
    do {
      try await store.put(account, replacementDek, policy: "biometricProtected", prompt: "Enable Touch ID")
      XCTFail("False biometric evaluation must fail without overwriting existing item")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, .failed)
    }

    nextEvaluateResult = .success(true)
    nextCanEvaluateError = LAError(.biometryNotAvailable)
    do {
      try await store.put(account, replacementDek, policy: "biometricProtected", prompt: "Enable Touch ID")
      XCTFail("Unavailable biometrics must fail without overwriting existing item")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, SecureStore.Failure(laError: LAError(.biometryNotAvailable)))
    }
    XCTAssertEqual(createdContexts.last?.evaluateCount, 0)

    let preserved = try await store.get(account, prompt: "")
    XCTAssertEqual(preserved, existingDek)

    let disconnected = SecureStore.Failure(laError: LAError(.biometryDisconnected))
    XCTAssertEqual(disconnected.kind, .unavailable)
    XCTAssertEqual(disconnected.systemError?.domain, .localAuthentication)
    XCTAssertEqual(disconnected.systemError?.code, Int32(LAError.biometryDisconnected.rawValue))

    let notPaired = SecureStore.Failure(laError: LAError(.biometryNotPaired))
    XCTAssertEqual(notPaired.kind, .unavailable)
    XCTAssertEqual(notPaired.systemError?.domain, .localAuthentication)
    XCTAssertEqual(notPaired.systemError?.code, Int32(LAError.biometryNotPaired.rawValue))
  }

  func testCanEvaluateBiometricsMapsSystemCancelToUnavailableWhileEvaluateKeepsCancelled() async throws {
    let expectedSystemCancel = PlatformSystemErrorDetail(
      domain: .localAuthentication,
      code: Int32(LAError.systemCancel.rawValue)
    )
    let expectedUnavailable = SecureStore.Failure(.unavailable, systemError: expectedSystemCancel)

    let laContext = LABiometricAuthContext(context: ClamshellUnavailableContext())
    XCTAssertEqual(laContext.biometryType, .touchID)
    XCTAssertEqual(KeevaHostCodec.resolveBiometricCapabilityName(using: laContext), "")
    do {
      try laContext.canEvaluateBiometrics()
      XCTFail("canEvaluateBiometrics must throw .unavailable when closed clamshell returns systemCancel")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, expectedUnavailable)
    }

    let dir = try makeIsolatedStoreDirectory()
    var nextCanEvaluateError: Error?
    var nextEvaluateResult: Result<Bool, Error> = .success(true)
    let store = SecureStore(
      service: "tech.taicheng.keeva.contracts." + UUID().uuidString,
      makeContext: {
        let context = RecordingBiometricContext(domainState: Data([1, 2, 3]))
        context.canEvaluateError = nextCanEvaluateError
        context.evaluateResult = nextEvaluateResult
        return context
      },
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage()
    )

    let account = "clamshell-account"
    let dek = Data(repeating: 0x12, count: 32)
    nextCanEvaluateError = LAError(.systemCancel)
    do {
      try await store.put(account, dek, policy: "biometricProtected", prompt: "Enable Touch ID")
      XCTFail("put must map pre-flight canEvaluate systemCancel to .unavailable")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, expectedUnavailable)
    }

    nextCanEvaluateError = nil
    nextEvaluateResult = .success(true)
    try await store.put(account, dek, policy: "biometricProtected", prompt: "Enable Touch ID")

    nextCanEvaluateError = LAError(.systemCancel)
    do {
      _ = try await store.get(account, prompt: "Unlock")
      XCTFail("get must map pre-flight canEvaluate systemCancel to .unavailable")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, expectedUnavailable)
    }

    nextCanEvaluateError = nil
    nextEvaluateResult = .failure(LAError(.systemCancel))
    do {
      _ = try await store.get(account, prompt: "Unlock")
      XCTFail("get must map interactive evaluatePolicy systemCancel to .cancelled")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, SecureStore.Failure(.cancelled, systemError: expectedSystemCancel))
    }
  }

  func testDataProtectionKeychainBackendPreflightsClamshellOnlyForInteractiveNonNotFoundFailures() async throws {
    let dir = try makeIsolatedStoreDirectory()
    var copyStatus: OSStatus = errSecUserCanceled
    var createdContexts: [RecordingBiometricContext] = []
    var nextCanEvaluateError: Error? = LAError(.systemCancel)
    let ops = SystemKeychainOps(
      add: { _ in errSecSuccess },
      copyMatching: { _, _ in copyStatus },
      delete: { _ in errSecSuccess }
    )
    let backend = DataProtectionKeychainBackend(ops: ops)
    let store = SecureStore(
      service: "tech.taicheng.keeva.contracts." + UUID().uuidString,
      makeContext: {
        let context = RecordingBiometricContext(domainState: Data([1, 2, 3]))
        context.canEvaluateError = nextCanEvaluateError
        createdContexts.append(context)
        return context
      },
      backend: backend,
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage()
    )
    let expectedSystemCancel = PlatformSystemErrorDetail(
      domain: .localAuthentication,
      code: Int32(LAError.systemCancel.rawValue)
    )
    let expectedUnavailable = SecureStore.Failure(.unavailable, systemError: expectedSystemCancel)

    // Interactive errSecUserCanceled in closed clamshell maps to .unavailable (-4).
    copyStatus = errSecUserCanceled
    nextCanEvaluateError = LAError(.systemCancel)
    do {
      _ = try await store.get("acct", prompt: "Unlock")
      XCTFail("Expected .unavailable when interactive read hits errSecUserCanceled in clamshell")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, expectedUnavailable)
    }

    // Interactive errSecAuthFailed in closed clamshell maps to .unavailable (-4).
    copyStatus = errSecAuthFailed
    nextCanEvaluateError = LAError(.systemCancel)
    do {
      _ = try await store.get("acct", prompt: "Unlock")
      XCTFail("Expected .unavailable when interactive read hits errSecAuthFailed in clamshell")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, expectedUnavailable)
    }

    // Real user cancel when biometrics are available preserves .cancelled (OSStatus -128).
    copyStatus = errSecUserCanceled
    nextCanEvaluateError = nil
    do {
      _ = try await store.get("acct", prompt: "Unlock")
      XCTFail("Expected .cancelled when biometrics are available")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, SecureStore.Failure(errSecUserCanceled))
    }

    // errSecItemNotFound must not probe biometrics.
    createdContexts.removeAll()
    copyStatus = errSecItemNotFound
    nextCanEvaluateError = LAError(.systemCancel)
    do {
      _ = try await store.get("acct", prompt: "Unlock")
      XCTFail("Expected .notFound")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, SecureStore.Failure(errSecItemNotFound))
    }
    XCTAssertTrue(createdContexts.allSatisfy { $0.canEvaluateCount == 0 })

    // Silent reads must not probe biometrics.
    createdContexts.removeAll()
    copyStatus = errSecAuthFailed
    nextCanEvaluateError = LAError(.systemCancel)
    do {
      _ = try await store.get("acct", prompt: "")
      XCTFail("Expected .failed for silent read")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, SecureStore.Failure(errSecAuthFailed))
    }
    XCTAssertTrue(createdContexts.allSatisfy { $0.canEvaluateCount == 0 })
  }

  func testKeychainPutCancelsInFlightEnrollmentAndBlocksLateSuccessBeforeWrite() async throws {
    let dir = try makeIsolatedStoreDirectory()
    var activeContinuation: ControlledContinuation?
    var cancelViaAppCancel = true
    var createdContexts: [RecordingBiometricContext] = []
    var startedExpectation: XCTestExpectation?
    let store = SecureStore(
      service: "tech.taicheng.keeva.contracts." + UUID().uuidString,
      makeContext: {
        let context = RecordingBiometricContext(domainState: Data([5, 6, 7]))
        if let continuation = activeContinuation {
          context.evaluateHandler = { _, _ in
            startedExpectation?.fulfill()
            return try await continuation.wait()
          }
          if cancelViaAppCancel {
            context.onInvalidate = {
              continuation.resolve(with: .failure(LAError(.appCancel)))
            }
          }
        }
        createdContexts.append(context)
        return context
      },
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage()
    )

    let originalDek = Data(repeating: 0x11, count: 32)
    try await store.put("acct", originalDek, policy: "deviceUnlocked")

    let cont1 = ControlledContinuation()
    activeContinuation = cont1
    cancelViaAppCancel = true
    let started1 = expectation(description: "First enrollment started")
    startedExpectation = started1
    let putTask1 = Task {
      try await store.put("acct", Data(repeating: 0x22, count: 32), policy: "biometricProtected", prompt: "Enroll Touch ID")
    }
    await fulfillment(of: [started1], timeout: 2)
    store.cancelAuthentication(closingStore: false)
    do {
      try await putTask1.value
      XCTFail("Cancelled in-flight put must fail")
    } catch {
      XCTAssertEqual((error as? SecureStore.Failure)?.kind, .cancelled)
    }
    XCTAssertEqual(createdContexts.last?.invalidated, true)
    let acctAfterCancel1 = try await store.get("acct", prompt: "")
    XCTAssertEqual(acctAfterCancel1, originalDek)

    let cont2 = ControlledContinuation()
    activeContinuation = cont2
    cancelViaAppCancel = false
    let started2 = expectation(description: "Late-success enrollment started")
    startedExpectation = started2
    let putTask2 = Task {
      try await store.put("acct", Data(repeating: 0x33, count: 32), policy: "biometricProtected", prompt: "Enroll Touch ID")
    }
    await fulfillment(of: [started2], timeout: 2)
    let lateContext = try XCTUnwrap(createdContexts.last)
    store.cancelAuthentication(closingStore: false)
    XCTAssertTrue(lateContext.invalidated)
    cont2.resolve(with: .success(true))
    do {
      try await putTask2.value
      XCTFail("Late success after cancelAuthentication must not write")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, .cancelled)
    }
    XCTAssertEqual(lateContext.domainStateReadCount, 0)
    let acctAfterCancel2 = try await store.get("acct", prompt: "")
    XCTAssertEqual(acctAfterCancel2, originalDek)

    let cont3 = ControlledContinuation()
    activeContinuation = cont3
    let started3 = expectation(description: "Closing late-success enrollment started")
    startedExpectation = started3
    let putTask3 = Task {
      try await store.put("acct", Data(repeating: 0x44, count: 32), policy: "biometricProtected", prompt: "Enroll Touch ID")
    }
    await fulfillment(of: [started3], timeout: 2)
    store.cancelAuthentication(closingStore: true)
    cont3.resolve(with: .success(true))
    do {
      try await putTask3.value
      XCTFail("Late success after closingStore must not write")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, .cancelled)
    }

    activeContinuation = nil
    let countBeforeClosedPut = createdContexts.count
    do {
      try await store.put("acct", Data(repeating: 0x55, count: 32), policy: "biometricProtected", prompt: "Enroll Touch ID")
      XCTFail("Closed store must reject subsequent biometric put")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, .cancelled)
    }
    XCTAssertEqual(createdContexts.dropFirst(countBeforeClosedPut).first?.evaluateCount ?? 0, 0)
  }

  func testCancelAuthenticationAdvancesGenerationAndRejectsQueuedBiometricWorkBeforeEvaluate() async throws {
    let dir = try makeIsolatedStoreDirectory()
    var createdContexts: [RecordingBiometricContext] = []
    let store = SecureStore(
      service: "tech.taicheng.keeva.contracts." + UUID().uuidString,
      makeContext: {
        let context = RecordingBiometricContext(domainState: Data([1, 2, 3]))
        createdContexts.append(context)
        return context
      },
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage()
    )

    let dek = Data(repeating: 0x11, count: 32)
    try await store.put("acct", dek, policy: "biometricProtected", prompt: "Enroll Touch ID")
    let staleGeneration = store.currentAuthGeneration()
    store.cancelAuthentication(closingStore: false)
    XCTAssertNotEqual(store.currentAuthGeneration(), staleGeneration)

    let contextsBefore = createdContexts.count
    do {
      _ = try await store.get("acct", prompt: "Unlock", authGeneration: staleGeneration)
      XCTFail("Stale generation get must be cancelled before biometric evaluation")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, .cancelled)
    }
    do {
      try await store.put(
        "acct",
        Data(repeating: 0x22, count: 32),
        policy: "biometricProtected",
        prompt: "Enroll Touch ID",
        authGeneration: staleGeneration
      )
      XCTFail("Stale generation put must be cancelled before biometric evaluation")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, .cancelled)
    }
    XCTAssertTrue(createdContexts.dropFirst(contextsBefore).allSatisfy {
      $0.canEvaluateCount == 0 && $0.evaluateCount == 0
    })

    let freshGeneration = store.currentAuthGeneration()
    let data = try await store.get("acct", prompt: "Unlock", authGeneration: freshGeneration)
    XCTAssertEqual(data, dek)
  }

  func testKeychainPutDeviceBoundAllowsEmptyPromptWithoutBiometricAuth() async throws {
    let dir = try makeIsolatedStoreDirectory()
    var createdContexts: [RecordingBiometricContext] = []
    let store = SecureStore(
      service: "tech.taicheng.keeva.contracts." + UUID().uuidString,
      makeContext: {
        let context = RecordingBiometricContext(domainState: Data([1]))
        createdContexts.append(context)
        return context
      },
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage()
    )

    let firstDek = Data(repeating: 0x56, count: 32)
    let secondDek = Data(repeating: 0x78, count: 32)
    try await store.put("device-bound", firstDek, policy: "deviceUnlocked", prompt: "")
    try await store.put("device-bound", secondDek, policy: "deviceUnlocked")
    XCTAssertTrue(createdContexts.isEmpty, "deviceUnlocked put must not create biometric context")
    let deviceData = try await store.get("device-bound", prompt: "")
    XCTAssertEqual(deviceData, secondDek)
    XCTAssertTrue(createdContexts.allSatisfy { $0.canEvaluateCount == 0 && $0.evaluateCount == 0 })
  }

  func testKeychainListAndDeleteDistinguishMissingFromSystemErrors() async throws {
    let dir = try makeIsolatedStoreDirectory()
    let store = SecureStore(
      service: "tech.taicheng.keeva.contracts." + UUID().uuidString,
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage()
    )
    XCTAssertEqual(try store.list(), [])
    do {
      _ = try await store.get("absent", prompt: "Synthetic contract read")
      XCTFail("A missing account must not return protected data")
    } catch {
      let failure = error as? SecureStore.Failure
      XCTAssertEqual(failure?.kind, .notFound)
    }
    try store.delete("absent")
    XCTAssertEqual(SecureStore.Failure(errSecUserCanceled).kind, .cancelled)
    XCTAssertEqual(
      SecureStore.Failure(errSecUserCanceled).systemError,
      PlatformSystemErrorDetail(domain: .osStatus, code: errSecUserCanceled)
    )
    XCTAssertEqual(SecureStore.Failure(errSecAuthFailed).kind, .failed)
    XCTAssertEqual(
      SecureStore.Failure(errSecAuthFailed).systemError,
      PlatformSystemErrorDetail(domain: .osStatus, code: errSecAuthFailed)
    )
    XCTAssertEqual(SecureStore.Failure(errSecInteractionNotAllowed).kind, .unavailable)
    XCTAssertEqual(
      SecureStore.Failure(errSecInteractionNotAllowed).systemError,
      PlatformSystemErrorDetail(domain: .osStatus, code: errSecInteractionNotAllowed)
    )
  }

  func testUnentitledFallbackUsesLocalKeyFilesForDeviceUnlockedAndRAMForBiometric() async throws {
    let dir = try makeIsolatedStoreDirectory()
    let service = "tech.taicheng.keeva.contracts." + UUID().uuidString
    let fileStore = RawKeyFileStore(service: service, baseDirectoryURL: dir)
    let serviceDir = dir.appendingPathComponent(RawKeyFileStore.sha256Hex(service), isDirectory: true)
    let biometric = InMemoryBiometricStorage()
    var currentDomain = Data([0xAA, 0xBB])
    let store = SecureStore(
      service: service,
      makeContext: { RecordingBiometricContext(domainState: currentDomain) },
      backend: MissingEntitlementKeychainBackend(),
      storageDirectory: dir,
      biometricStorage: biometric
    )

    // deviceUnlocked round-trips via RawKeyFileStore and writes a .key file in serviceDir.
    let deviceDek = Data(repeating: 0x41, count: 32)
    try await store.put("dev-first", deviceDek, policy: "deviceUnlocked")
    XCTAssertEqual(try fileStore.read(account: "dev-first"), deviceDek)
    XCTAssertTrue(
      FileManager.default.fileExists(
        atPath: serviceDir.appendingPathComponent(RawKeyFileStore.filename(for: "dev-first")).path
      )
    )
    let readFirst = try await store.get("dev-first", prompt: "")
    XCTAssertEqual(readFirst, deviceDek)
    XCTAssertEqual(try store.list(), ["dev-first"])

    let dev2 = Data(repeating: 0x42, count: 32)
    try await store.put("dev-second", dev2, policy: "deviceUnlocked")
    let dev2FileURL = serviceDir.appendingPathComponent(RawKeyFileStore.filename(for: "dev-second"))
    XCTAssertTrue(FileManager.default.fileExists(atPath: dev2FileURL.path))
    let readSecond = try await store.get("dev-second", prompt: "")
    XCTAssertEqual(readSecond, dev2)
    XCTAssertEqual(try store.list(), ["dev-first", "dev-second"])

    // Re-enrolling as biometricProtected moves to RAM only and removes the .key file from disk.
    let bioDek = Data(repeating: 0x77, count: 32)
    try await store.put("dev-second", bioDek, policy: "biometricProtected", prompt: "Enable Touch ID")
    XCTAssertNil(try fileStore.read(account: "dev-second"))
    XCTAssertFalse(FileManager.default.fileExists(atPath: dev2FileURL.path))
    XCTAssertTrue(biometric.contains(service: service, account: "dev-second"))
    XCTAssertEqual(
      try FileManager.default.contentsOfDirectory(atPath: serviceDir.path),
      [RawKeyFileStore.filename(for: "dev-first")]
    )
    XCTAssertEqual(try store.list(), ["dev-first", "dev-second"])
    let readBio = try await store.get("dev-second", prompt: "Unlock")
    XCTAssertEqual(readBio, bioDek)

    // Domain state change invalidates RAM entry and deletes it.
    currentDomain = Data([0xCC, 0xDD])
    do {
      _ = try await store.get("dev-second", prompt: "Unlock")
      XCTFail("Changed biometry domain state must invalidate entry")
    } catch {
      XCTAssertEqual((error as? SecureStore.Failure)?.kind, .notFound)
    }
    XCTAssertEqual(try store.list(), ["dev-first"])

    // Delete removes the .key file from disk.
    try store.delete("dev-first")
    XCTAssertNil(try fileStore.read(account: "dev-first"))
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: serviceDir.path), [])
    XCTAssertEqual(try store.list(), [])
  }

  func testActiveDPKNotFoundDoesNotFallThroughAndListDoesNotUnionFallbackStores() async throws {
    let dir = try makeIsolatedStoreDirectory()
    let service = "tech.taicheng.keeva.contracts." + UUID().uuidString
    let fileStore = RawKeyFileStore(service: service, baseDirectoryURL: dir)
    let biometric = InMemoryBiometricStorage()
    let fallbackBytes = Data(repeating: 0x33, count: 32)
    try fileStore.write(account: "only-in-file", data: fallbackBytes)
    biometric.set(fallbackBytes, domainState: Data([1, 2]), service: service, account: "only-in-ram")

    var failDeleteStatus: OSStatus?
    var simulateDuplicate = false
    var primaryItems: [String: Data] = ["only-in-dpk": Data(repeating: 0x55, count: 32)]
    let ops = SystemKeychainOps(
      add: { cfQuery in
        let query = cfQuery as! [String: Any]
        if simulateDuplicate {
          simulateDuplicate = false
          return errSecDuplicateItem
        }
        primaryItems[query[kSecAttrAccount as String] as! String] = query[kSecValueData as String] as? Data
        return errSecSuccess
      },
      copyMatching: { cfQuery, resultPtr in
        let query = cfQuery as! [String: Any]
        if query[kSecReturnAttributes as String] as? Bool == true {
          let attrs = primaryItems.keys.sorted().map { [kSecAttrAccount as String: $0] as [String: Any] }
          resultPtr?.pointee = attrs as CFArray
          return errSecSuccess
        }
        guard let account = query[kSecAttrAccount as String] as? String,
              let data = primaryItems[account] else {
          return errSecItemNotFound
        }
        resultPtr?.pointee = data as CFData
        return errSecSuccess
      },
      delete: { cfQuery in
        if let status = failDeleteStatus {
          failDeleteStatus = nil
          return status
        }
        let query = cfQuery as! [String: Any]
        let account = query[kSecAttrAccount as String] as! String
        return primaryItems.removeValue(forKey: account) == nil ? errSecItemNotFound : errSecSuccess
      }
    )

    let store = SecureStore(
      service: service,
      makeContext: { RecordingBiometricContext(domainState: Data([1, 2])) },
      backend: DataProtectionKeychainBackend(ops: ops),
      storageDirectory: dir,
      biometricStorage: biometric
    )

    // Active DPK .notFound must never fall through to local key files or RAM storage.
    for account in ["only-in-file", "only-in-ram", "missing"] {
      do {
        _ = try await store.get(account, prompt: "Unlock")
        XCTFail("Active DPK .notFound must not fall through for \(account)")
      } catch {
        XCTAssertEqual((error as? SecureStore.Failure)?.kind, .notFound)
      }
    }
    XCTAssertEqual(try store.list(), ["only-in-dpk"])

    // Duplicate item delete failure in DPK surfaces mapped OSStatus error.
    simulateDuplicate = true
    failDeleteStatus = errSecUserCanceled
    do {
      try await store.put("only-in-dpk", Data(repeating: 0x66, count: 32), policy: "deviceUnlocked")
      XCTFail("Duplicate delete failure must throw")
    } catch {
      XCTAssertEqual(error as? SecureStore.Failure, SecureStore.Failure(errSecUserCanceled))
    }
    XCTAssertEqual(primaryItems["only-in-dpk"], Data(repeating: 0x55, count: 32))
  }

  func testUnentitledDPKBackendReturnsMissingEntitlementAcrossAllOperations() async throws {
    var addCalls = 0
    var copyCalls = 0
    var deleteCalls = 0
    let unentitledOps = SystemKeychainOps(
      add: { _ in
        addCalls += 1
        return errSecSuccess
      },
      copyMatching: { _, _ in
        copyCalls += 1
        return errSecItemNotFound
      },
      delete: { _ in
        deleteCalls += 1
        return errSecItemNotFound
      }
    )
    let backend = DataProtectionKeychainBackend(ops: unentitledOps, entitled: false)
    let service = "tech.taicheng.keeva.contracts." + UUID().uuidString
    let sampleDek = Data(repeating: 0x24, count: 32)

    if case .missingEntitlement = backend.put(
      service: service,
      account: "acct",
      data: sampleDek,
      policy: .deviceUnlocked,
      context: nil
    ) {} else {
      XCTFail("Unentitled DPK put must return .missingEntitlement")
    }
    if case .missingEntitlement = backend.get(
      service: service,
      account: "acct",
      interactive: false,
      prompt: "",
      context: nil
    ) {} else {
      XCTFail("Unentitled DPK get must return .missingEntitlement")
    }
    if case .missingEntitlement = backend.list(service: service) {} else {
      XCTFail("Unentitled DPK list must return .missingEntitlement")
    }
    if case .missingEntitlement = backend.delete(service: service, account: "acct") {} else {
      XCTFail("Unentitled DPK delete must return .missingEntitlement")
    }
    XCTAssertEqual(addCalls, 0)
    XCTAssertEqual(copyCalls, 0)
    XCTAssertEqual(deleteCalls, 0)

    // Cold-start unentitled fallback uses raw key files for deviceUnlocked and RAM for biometricProtected.
    let fallbackDir = try makeIsolatedStoreDirectory()
    let fallbackService = service + ".fallback"
    let fallbackBiometric = InMemoryBiometricStorage()
    let fallbackStore = SecureStore(
      service: fallbackService,
      makeContext: { RecordingBiometricContext(domainState: Data([0x10, 0x20])) },
      backend: backend,
      storageDirectory: fallbackDir,
      biometricStorage: fallbackBiometric
    )
    let fallbackFileStore = RawKeyFileStore(service: fallbackService, baseDirectoryURL: fallbackDir)
    let fallbackServiceDir = fallbackDir.appendingPathComponent(
      RawKeyFileStore.sha256Hex(fallbackService),
      isDirectory: true
    )
    let bioDek = Data(repeating: 0x25, count: 32)
    try await fallbackStore.put("dev-fallback", sampleDek, policy: "deviceUnlocked")
    try await fallbackStore.put("bio-fallback", bioDek, policy: "biometricProtected", prompt: "Enroll")
    XCTAssertEqual(try fallbackFileStore.read(account: "dev-fallback"), sampleDek)
    XCTAssertFalse(
      FileManager.default.fileExists(
        atPath: fallbackServiceDir.appendingPathComponent(RawKeyFileStore.filename(for: "bio-fallback")).path
      )
    )
    XCTAssertTrue(fallbackBiometric.contains(service: fallbackService, account: "bio-fallback"))
    let devRead = try await fallbackStore.get("dev-fallback", prompt: "")
    let bioRead = try await fallbackStore.get("bio-fallback", prompt: "Unlock")
    XCTAssertEqual(devRead, sampleDek)
    XCTAssertEqual(bioRead, bioDek)
    XCTAssertEqual(try fallbackStore.list(), ["bio-fallback", "dev-fallback"])
    try fallbackStore.delete("dev-fallback")
    try fallbackStore.delete("bio-fallback")
    XCTAssertEqual(try fallbackStore.list(), [])
    XCTAssertEqual(addCalls, 0)
    XCTAssertEqual(copyCalls, 0)
    XCTAssertEqual(deleteCalls, 0)
  }

  func testRuntimeMissingEntitlementLatchSurvivesAsymmetricNotFound() async throws {
    let service = "tech.taicheng.keeva.contracts." + UUID().uuidString
    let dir = try makeIsolatedStoreDirectory()
    var addCalls = 0
    var copyCalls = 0
    var deleteCalls = 0
    let asymmetricOps = SystemKeychainOps(
      add: { _ in
        addCalls += 1
        return errSecMissingEntitlement
      },
      copyMatching: { _, _ in
        copyCalls += 1
        return errSecItemNotFound
      },
      delete: { _ in
        deleteCalls += 1
        return errSecItemNotFound
      }
    )
    let store = SecureStore(
      service: service,
      makeContext: { RecordingBiometricContext(domainState: Data([0x50, 0x60])) },
      backend: DataProtectionKeychainBackend(ops: asymmetricOps, entitled: true),
      storageDirectory: dir,
      biometricStorage: InMemoryBiometricStorage()
    )

    let devDek = Data(repeating: 0x31, count: 32)
    let bioDek = Data(repeating: 0x32, count: 32)
    try await store.put("dev-acct", devDek, policy: "deviceUnlocked")
    XCTAssertEqual(addCalls, 1)
    // Once -34018 has latched dpkUnavailable, subsequent ops must bypass DPK completely.
    try await store.put("bio-acct", bioDek, policy: "biometricProtected", prompt: "Enroll")
    XCTAssertEqual(addCalls, 1)

    let readDev = try await store.get("dev-acct", prompt: "")
    let readBio = try await store.get("bio-acct", prompt: "Unlock")
    XCTAssertEqual(readDev, devDek)
    XCTAssertEqual(readBio, bioDek)
    XCTAssertEqual(try store.list(), ["bio-acct", "dev-acct"])
    XCTAssertEqual(copyCalls, 0)

    try store.delete("dev-acct")
    try store.delete("bio-acct")
    XCTAssertEqual(try store.list(), [])
    XCTAssertEqual(deleteCalls, 0)
  }

  func testStructuredSystemErrorWhitelistAndUnknownDomainDiscard() {
    XCTAssertEqual(PlatformSystemErrorDomain(rawDomain: NSCocoaErrorDomain), .cocoa)
    XCTAssertEqual(PlatformSystemErrorDomain(rawDomain: NSPOSIXErrorDomain), .posix)
    XCTAssertEqual(PlatformSystemErrorDomain(rawDomain: LAErrorDomain), .localAuthentication)
    XCTAssertEqual(PlatformSystemErrorDomain(rawDomain: NSOSStatusErrorDomain), .osStatus)
    XCTAssertNil(PlatformSystemErrorDomain(rawDomain: "com.example.UntrustedDomain"))
    XCTAssertNil(PlatformSystemErrorDetail.fromWhitelisted(domain: "com.example.UntrustedDomain", code: 987654))

    let posixErr = FileOperationError(posix: EACCES)
    XCTAssertEqual(posixErr.kind, .permissionDenied)
    XCTAssertEqual(posixErr.rawValue, "permissionDenied")
    XCTAssertEqual(posixErr.details?["domain"] as? String, "posix")
    XCTAssertEqual(posixErr.details?["code"] as? Int, Int(EACCES))

    let efbigErr = FileOperationError(posix: EFBIG)
    XCTAssertEqual(efbigErr.kind, .tooLarge)
    XCTAssertEqual(efbigErr.rawValue, "tooLarge")
    XCTAssertEqual(efbigErr.details?["domain"] as? String, "posix")
    XCTAssertEqual(efbigErr.details?["code"] as? Int, Int(EFBIG))

    let cocoaErr = FileOperationError(NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError))
    XCTAssertEqual(cocoaErr.kind, .permissionDenied)
    XCTAssertEqual(cocoaErr.details?["domain"] as? String, "cocoa")
    XCTAssertEqual(cocoaErr.details?["code"] as? Int, NSFileReadNoPermissionError)

    let unknownErr = FileOperationError(NSError(domain: "com.example.UntrustedDomain", code: 987654))
    XCTAssertEqual(unknownErr.kind, .io)
    XCTAssertNil(unknownErr.systemError)
    XCTAssertNil(unknownErr.details)

    let laErr = SecureStore.Failure(laError: LAError(.userCancel))
    XCTAssertEqual(laErr.kind, .cancelled)
    XCTAssertEqual(laErr.details?["domain"] as? String, "local_authentication")
    XCTAssertEqual(laErr.details?["code"] as? Int, LAError.userCancel.rawValue)
  }

  func testFileOperationErrorsClassifyPosixInvalidInputsWithoutEmittingInvalidArgument() {
    let einval = FileOperationError(posix: EINVAL)
    XCTAssertEqual(einval.kind, .io)
    XCTAssertEqual(einval.rawValue, "io")
    XCTAssertEqual(einval.details?["domain"] as? String, "posix")
    XCTAssertEqual(einval.details?["code"] as? Int, Int(EINVAL))

    let ebadf = FileOperationError(posix: EBADF)
    XCTAssertEqual(ebadf.kind, .io)
    XCTAssertEqual(ebadf.rawValue, "io")
  }

  func testWindowChromeMetricsConvertBottomLeftControlsToTopLeftLogicalCoordinates() {
    let contentFrame = NSRect(x: 0, y: 0, width: 1120, height: 760)
    let layoutRect = NSRect(x: 0, y: 0, width: 1120, height: 722)
    let controls = [
      NSRect(x: 14, y: 734, width: 14, height: 14),
      NSRect(x: 34, y: 734, width: 14, height: 14),
      NSRect(x: 54, y: 734, width: 14, height: 14),
    ]
    let metrics = WindowChromeMetrics.measure(
      contentFrameInWindow: contentFrame,
      contentLayoutRect: layoutRect,
      controlFramesInWindow: controls,
      fullSizeContentView: true,
      fullScreen: false)
    XCTAssertTrue(metrics.extendsIntoTitlebar)
    XCTAssertEqual(metrics.topInset, 38, accuracy: 0.01)
    XCTAssertEqual(metrics.controlRects, [
      NSRect(x: 14, y: 12, width: 14, height: 14),
      NSRect(x: 34, y: 12, width: 14, height: 14),
      NSRect(x: 54, y: 12, width: 14, height: 14),
    ])
  }

  func testWindowChromeMetricsExpandTopInsetWhenControlsExceedContentLayoutInset() {
    let metrics = WindowChromeMetrics.measure(
      contentFrameInWindow: NSRect(x: 8, y: 4, width: 780, height: 580),
      contentLayoutRect: NSRect(x: 8, y: 4, width: 780, height: 552),
      controlFramesInWindow: [NSRect(x: 20, y: 546, width: 14, height: 14)],
      fullSizeContentView: true,
      fullScreen: false)
    XCTAssertTrue(metrics.extendsIntoTitlebar)
    XCTAssertEqual(metrics.topInset, 38, accuracy: 0.01)
    XCTAssertEqual(metrics.controlRects, [NSRect(x: 12, y: 24, width: 14, height: 14)])
  }

  func testWindowChromeMetricsClearInsetsInFullScreenOrStandardTitlebar() {
    let controls = [NSRect(x: 14, y: 734, width: 14, height: 14)]
    let fullScreen = WindowChromeMetrics.measure(
      contentFrameInWindow: NSRect(x: 0, y: 0, width: 1440, height: 900),
      contentLayoutRect: NSRect(x: 0, y: 0, width: 1440, height: 872),
      controlFramesInWindow: controls,
      fullSizeContentView: true,
      fullScreen: true)
    XCTAssertEqual(fullScreen, .empty)

    let standardTitlebar = WindowChromeMetrics.measure(
      contentFrameInWindow: NSRect(x: 0, y: 0, width: 800, height: 600),
      contentLayoutRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      controlFramesInWindow: controls,
      fullSizeContentView: false,
      fullScreen: false)
    XCTAssertEqual(standardTitlebar, .empty)
  }

  func testTitlebarDoubleClickActionHonorsSystemPreferenceAndFullScreen() {
    XCTAssertEqual(TitlebarDoubleClickAction.resolve(preference: "Minimize", fullScreen: false), .minimize)
    XCTAssertEqual(TitlebarDoubleClickAction.resolve(preference: "Maximize", fullScreen: false), .maximize)
    XCTAssertEqual(TitlebarDoubleClickAction.resolve(preference: "None", fullScreen: false), .none)
    XCTAssertEqual(TitlebarDoubleClickAction.resolve(preference: nil, fullScreen: false), .maximize)
    XCTAssertEqual(TitlebarDoubleClickAction.resolve(preference: "Minimize", fullScreen: true), .none)
  }

  func testWindowGeometryPreservesRestoredSizeAfterInitialPresentation() {
    let visible = NSRect(x: 100, y: 50, width: 1000, height: 700)

    var fresh = WindowGeometry.PresentationState(hasRestoredFrame: false)
    let first = fresh.resolvePresentationChange(
      WindowPresentation(
        title: "Synthetic",
        initialSize: NSSize(width: 900, height: 600),
        minimumSize: NSSize(width: 500, height: 400),
        backgroundArgb: 0xFF102030
      ),
      currentContentSize: NSSize(width: 480, height: 360),
      visibleContentSize: visible.size
    )
    XCTAssertEqual(first.targetContentSize, NSSize(width: 900, height: 600))
    XCTAssertTrue(first.shouldCenter)
    XCTAssertEqual(first.minimumContentSize, NSSize(width: 500, height: 400))

    let themeUpdate = fresh.resolvePresentationChange(
      WindowPresentation(
        title: nil,
        initialSize: NSSize(width: 900, height: 600),
        minimumSize: NSSize(width: 500, height: 400),
        backgroundArgb: 0xFFFFFFFF
      ),
      currentContentSize: NSSize(width: 980, height: 680),
      visibleContentSize: visible.size
    )
    XCTAssertNil(themeUpdate.targetContentSize)
    XCTAssertFalse(themeUpdate.shouldCenter)

    var restored = WindowGeometry.PresentationState(hasRestoredFrame: true)
    let keepRestored = restored.resolvePresentationChange(
      WindowPresentation(
        title: "Synthetic",
        initialSize: NSSize(width: 900, height: 600),
        minimumSize: NSSize(width: 500, height: 400),
        backgroundArgb: nil
      ),
      currentContentSize: NSSize(width: 820, height: 550),
      visibleContentSize: visible.size
    )
    XCTAssertNil(keepRestored.targetContentSize)
    XCTAssertFalse(keepRestored.shouldCenter)
  }

  func testDefaultCanvasColorMatchesLightAndDarkTokens() throws {
    let light = try XCTUnwrap(NSAppearance(named: .aqua))
    let dark = try XCTUnwrap(NSAppearance(named: .darkAqua))

    var lightHex: UInt32 = 0
    light.performAsCurrentDrawingAppearance {
      let resolved = WindowPresentation.defaultCanvasColor.usingColorSpace(.sRGB)!
      let r = UInt32((resolved.redComponent * 255).rounded())
      let g = UInt32((resolved.greenComponent * 255).rounded())
      let b = UInt32((resolved.blueComponent * 255).rounded())
      lightHex = 0xFF000000 | (r << 16) | (g << 8) | b
    }
    XCTAssertEqual(lightHex, 0xFFF5F6F8)

    var darkHex: UInt32 = 0
    dark.performAsCurrentDrawingAppearance {
      let resolved = WindowPresentation.defaultCanvasColor.usingColorSpace(.sRGB)!
      let r = UInt32((resolved.redComponent * 255).rounded())
      let g = UInt32((resolved.greenComponent * 255).rounded())
      let b = UInt32((resolved.blueComponent * 255).rounded())
      darkHex = 0xFF000000 | (r << 16) | (g << 8) | b
    }
    XCTAssertEqual(darkHex, 0xFF17191F)
  }

  func testStartupWindowRevealControllerTransitions() {
    var pendingFlush: (() -> Void)?
    var timeoutCancelled = false
    var reveals = 0
    let controller = StartupWindowRevealController(
      scheduleFlush: { pendingFlush = $0 },
      scheduleTimeout: { _, _ in
        return { timeoutCancelled = true }
      },
      onReveal: { reveals += 1 }
    )
    XCTAssertEqual(controller.state, .idle)
    controller.beginWaiting()
    XCTAssertEqual(controller.state, .waiting)
    controller.markPresentationApplied()
    XCTAssertTrue(timeoutCancelled)
    XCTAssertEqual(controller.state, .flushing)
    XCTAssertEqual(reveals, 0)
    pendingFlush?()
    XCTAssertEqual(controller.state, .revealed)
    XCTAssertEqual(reveals, 1)
    controller.revealNow()
    XCTAssertEqual(reveals, 1)

    // Timeout fallback reveals when presentation never arrives.
    var timeoutReveals = 0
    var fallbackBlock: (() -> Void)?
    let timedOut = StartupWindowRevealController(
      scheduleFlush: { $0() },
      scheduleTimeout: { _, block in
        fallbackBlock = block
        return {}
      },
      onReveal: { timeoutReveals += 1 }
    )
    timedOut.beginWaiting()
    fallbackBlock?()
    XCTAssertEqual(timedOut.state, .revealed)
    XCTAssertEqual(timeoutReveals, 1)

    // Cancel prevents delayed flush or timeout from revealing.
    var cancelledReveals = 0
    var cancelledFlush: (() -> Void)?
    var cancelledTimeoutBlock: (() -> Void)?
    let cancelled = StartupWindowRevealController(
      scheduleFlush: { cancelledFlush = $0 },
      scheduleTimeout: { _, block in
        cancelledTimeoutBlock = block
        return {}
      },
      onReveal: { cancelledReveals += 1 }
    )
    cancelled.beginWaiting()
    cancelled.markPresentationApplied()
    cancelled.cancel()
    cancelledFlush?()
    cancelledTimeoutBlock?()
    XCTAssertEqual(cancelled.state, .cancelled)
    XCTAssertEqual(cancelledReveals, 0)
  }

  func testMainWindowBoundsFromFrameValidatesAndPreservesMaximized() {
    XCTAssertNil(MainWindowBounds.from(frame: NSRect(x: 0, y: 0, width: 0, height: 600), maximized: false))
    XCTAssertNil(MainWindowBounds.from(frame: NSRect(x: 0, y: 0, width: 800, height: -10), maximized: false))
    XCTAssertNil(MainWindowBounds.from(frame: NSRect(x: CGFloat.nan, y: 0, width: 800, height: 600), maximized: false))
    XCTAssertNil(MainWindowBounds.from(frame: NSRect(x: 0, y: CGFloat.infinity, width: 800, height: 600), maximized: false))
    XCTAssertNil(MainWindowBounds.from(frame: NSRect(x: 0, y: 0, width: 1e12, height: 600), maximized: false))

    let valid = MainWindowBounds.from(
      frame: NSRect(x: 120.4, y: 80.6, width: 1024.2, height: 768.8),
      maximized: true
    )
    XCTAssertEqual(
      valid,
      MainWindowBounds(x: 120, y: 81, width: 1024, height: 769, maximized: true)
    )
  }

  func testMainWindowBoundsClampsOffscreenOversizedAndMultiMonitorFrames() {
    let primary = NSRect(x: 0, y: 25, width: 1440, height: 875)
    let secondary = NSRect(x: 1440, y: 0, width: 1920, height: 1080)
    let screens = [primary, secondary]

    // Completely offscreen falls back to primary visible frame.
    let offscreen = MainWindowBounds(x: 5000, y: 4000, width: 900, height: 600, maximized: false)
    XCTAssertEqual(
      MainWindowBounds.clampedFrame(offscreen, visibleFrames: screens, primaryVisibleFrame: primary),
      NSRect(x: 540, y: 300, width: 900, height: 600)
    )

    // Straddling displays picks the display with the larger overlap area.
    let mostlySecondary = MainWindowBounds(x: 1340, y: 100, width: 1000, height: 700, maximized: false)
    XCTAssertEqual(
      MainWindowBounds.clampedFrame(mostlySecondary, visibleFrames: screens, primaryVisibleFrame: primary),
      NSRect(x: 1440, y: 100, width: 1000, height: 700)
    )

    // Oversized frame shrinks to target visible frame and anchors top edge.
    let oversized = MainWindowBounds(x: -100, y: -50, width: 2000, height: 1200, maximized: false)
    XCTAssertEqual(
      MainWindowBounds.clampedFrame(oversized, visibleFrames: [primary], primaryVisibleFrame: primary),
      primary
    )

    // Valid frame inside a screen stays untouched.
    let normal = MainWindowBounds(x: 200, y: 150, width: 960, height: 640, maximized: false)
    XCTAssertEqual(
      MainWindowBounds.clampedFrame(normal, visibleFrames: screens, primaryVisibleFrame: primary),
      normal.rect
    )

    // Empty screen list returns desired frame; non-positive bounds return nil.
    XCTAssertEqual(
      MainWindowBounds.clampedFrame(normal, visibleFrames: [], primaryVisibleFrame: nil),
      normal.rect
    )
    XCTAssertNil(
      MainWindowBounds.clampedFrame(
        MainWindowBounds(x: 0, y: 0, width: 0, height: 500, maximized: false),
        visibleFrames: screens,
        primaryVisibleFrame: primary
      )
    )
  }

  @MainActor
  func testWindowPresentationControllerRestoresClampedBoundsWithoutAutosaveName() {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered,
      defer: true
    )
    window.isReleasedWhenClosed = false
    let primary = NSRect(x: 0, y: 25, width: 1280, height: 775)
    let controller = WindowPresentationController()
    let restored = controller.configure(
      window: window,
      restoredBounds: MainWindowBounds(x: 9000, y: 9000, width: 800, height: 600, maximized: false),
      visibleFrames: [primary],
      primaryVisibleFrame: primary,
      setControllerBackground: { _ in }
    )
    XCTAssertTrue(restored)
    XCTAssertEqual(window.frameAutosaveName, "")
    XCTAssertTrue(primary.contains(window.frame))
    XCTAssertEqual(window.frame.size, NSSize(width: 800, height: 600))
    let captured = controller.captureBounds()
    XCTAssertEqual(captured?.width, 800)
    XCTAssertEqual(captured?.height, 600)
    XCTAssertEqual(captured?.maximized, false)
  }
}

final class ClipboardImageTests: XCTestCase {
  private func readClipboardPNG(
    _ reader: ClipboardImageReader,
    maxEdgePx: Int,
    maxBytes: Int
  ) -> Result<Data, PlatformImageError> {
    reader.readPasteboardBytes(maxBytes: maxBytes).flatMap {
      ClipboardImageReader.processPasteboardBytes($0, maxEdgePx: maxEdgePx, maxBytes: maxBytes)
    }
  }

  @MainActor
  func testH02TIFFRejectsByteAndPixelLimitsBeforeDecoding() throws {
    let board = NSPasteboard(name: .init("keeva-image-test-\(UUID().uuidString)"))
    defer { board.releaseGlobally() }
    let reader = ClipboardImageReader(pasteboard: board)
    let tiff = try syntheticImageData(width: 2, height: 65, type: .tiff)
    board.setData(tiff, forType: .tiff)
    assertImageFailure(readClipboardPNG(reader, maxEdgePx: 64, maxBytes: 4096), .tooLarge)
    assertImageFailure(readClipboardPNG(reader, maxEdgePx: 65, maxBytes: tiff.count - 1), .tooLarge)
    _ = try imageSuccess(readClipboardPNG(reader, maxEdgePx: 65, maxBytes: 4096))
    board.setData(Data([73, 73, 42, 0]), forType: .tiff)
    assertImageFailure(readClipboardPNG(reader, maxEdgePx: 64, maxBytes: 4096), .failed)
  }

  @MainActor
  func testH02TIFFConvertsToPNG() throws {
    let board = NSPasteboard(name: .init("keeva-image-test-\(UUID().uuidString)"))
    defer { board.releaseGlobally() }
    board.setData(try syntheticImageData(width: 3, height: 2, type: .tiff), forType: .tiff)
    let png = try imageSuccess(readClipboardPNG(
      ClipboardImageReader(pasteboard: board),
      maxEdgePx: 64,
      maxBytes: 4096))
    XCTAssertTrue(png.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]))
    let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
    let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    XCTAssertEqual(image.width, 3)
    XCTAssertEqual(image.height, 2)
  }

  @MainActor
  func testH02PNGRejectsByteAndPixelLimitsBeforeDecoding() throws {
    let board = NSPasteboard(name: .init("keeva-image-test-\(UUID().uuidString)"))
    defer { board.releaseGlobally() }
    let reader = ClipboardImageReader(pasteboard: board)
    let png = try syntheticImageData(width: 65, height: 2, type: .png)
    board.setData(png, forType: .png)
    assertImageFailure(readClipboardPNG(reader, maxEdgePx: 64, maxBytes: 4096), .tooLarge)
    assertImageFailure(readClipboardPNG(reader, maxEdgePx: 65, maxBytes: png.count - 1), .tooLarge)
    assertImageFailure(readClipboardPNG(reader, maxEdgePx: 0, maxBytes: 4096), .failed)
    assertImageFailure(readClipboardPNG(reader, maxEdgePx: -1, maxBytes: 4096), .failed)
    assertImageFailure(readClipboardPNG(reader, maxEdgePx: 65, maxBytes: 0), .failed)
    assertImageFailure(readClipboardPNG(reader, maxEdgePx: 65, maxBytes: -1), .failed)
    assertImageFailure(reader.readPasteboardBytes(maxBytes: 0), .failed)
    assertImageFailure(ClipboardImageReader.processPasteboardBytes((png: png, tiff: nil), maxEdgePx: 0, maxBytes: 4096), .failed)
    assertImageFailure(ClipboardImageReader.processPasteboardBytes((png: png, tiff: nil), maxEdgePx: 65, maxBytes: 0), .failed)
    XCTAssertTrue(try imageSuccess(readClipboardPNG(reader, maxEdgePx: 65, maxBytes: png.count)) == png)
    board.setData(Data([0, 1, 2, 3]), forType: .png)
    assertImageFailure(readClipboardPNG(reader, maxEdgePx: 64, maxBytes: 4096), .failed)
    board.setData(Data([137, 80, 78, 71, 13, 10, 26, 10]), forType: .png)
    assertImageFailure(readClipboardPNG(reader, maxEdgePx: 64, maxBytes: 4096), .failed)
  }

  @MainActor
  func testH02PNGIsReturnedWithoutReencoding() throws {
    let board = NSPasteboard(name: .init("keeva-image-test-\(UUID().uuidString)"))
    defer { board.releaseGlobally() }
    let png = try syntheticImageData(width: 3, height: 2, type: .png)
    board.setData(png, forType: .png)
    let result = readClipboardPNG(ClipboardImageReader(pasteboard: board), maxEdgePx: 64, maxBytes: 4096)
    let returned = try imageSuccess(result)
    XCTAssertTrue(returned == png, "PNG bytes must remain unchanged")
  }

  @MainActor
  func testH02EmptyAndTextClipboardHaveNoImage() {
    let board = NSPasteboard(name: .init("keeva-image-test-\(UUID().uuidString)"))
    defer { board.releaseGlobally() }
    let reader = ClipboardImageReader(pasteboard: board)
    assertImageFailure(readClipboardPNG(reader, maxEdgePx: 64, maxBytes: 4096), .empty)
    board.setString("synthetic text", forType: .string)
    assertImageFailure(readClipboardPNG(reader, maxEdgePx: 64, maxBytes: 4096), .empty)
  }
}

private func assertImageFailure<T>(_ result: Result<T, PlatformImageError>,
                                   _ expected: PlatformImageError,
                                   file: StaticString = #filePath, line: UInt = #line) {
  switch result {
  case .success: XCTFail("Expected image failure", file: file, line: line)
  case .failure(let error): XCTAssertEqual(error, expected, file: file, line: line)
  }
}

private func syntheticImage(width: Int, height: Int) throws -> CGImage {
  let bytes = Data(repeating: 127, count: width * height)
  let provider = try XCTUnwrap(CGDataProvider(data: bytes as CFData))
  return try XCTUnwrap(CGImage(width: width, height: height, bitsPerComponent: 8,
                              bitsPerPixel: 8, bytesPerRow: width,
                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [],
                              provider: provider, decode: nil, shouldInterpolate: false,
                              intent: .defaultIntent))
}

private func syntheticImageData(width: Int, height: Int, type: UTType) throws -> Data {
  let image = try syntheticImage(width: width, height: height)
  let data = NSMutableData()
  let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
  CGImageDestinationAddImage(destination, image, nil)
  XCTAssertTrue(CGImageDestinationFinalize(destination))
  return data as Data
}

private func imageSuccess(_ result: Result<Data, PlatformImageError>,
                          file: StaticString = #filePath, line: UInt = #line) throws -> Data {
  switch result {
  case .success(let data): return data
  case .failure(let error):
    XCTFail("Unexpected image error: \(error.rawValue)", file: file, line: line)
    throw error
  }
}

final class ScreenCaptureTests: XCTestCase {
  func testH03CaptureInterfaceCompilesWithoutRequestingScreenAccess() {
    // Reference the production interface only. Do not invoke it or trigger TCC.
    _ = ScreenCapturer().capture
  }

  func testH04EncodingRejectsByteAndNonpositiveLimits() throws {
    let input = try syntheticImage(width: 3, height: 2)
    assertImageFailure(ScreenCaptureEncoder.encodeGrayscalePNG(cgImage: input, maxEdgePx: 64, maxBytes: 1), .tooLarge)
    assertImageFailure(ScreenCaptureEncoder.encodeGrayscalePNG(cgImage: input, maxEdgePx: 64, maxBytes: 0), .failed)
    assertImageFailure(ScreenCaptureEncoder.encodeGrayscalePNG(cgImage: input, maxEdgePx: 64, maxBytes: -1), .failed)
    assertImageFailure(ScreenCaptureEncoder.encodeGrayscalePNG(cgImage: input, maxEdgePx: 0, maxBytes: 4096), .failed)
    assertImageFailure(ScreenCaptureEncoder.encodeGrayscalePNG(cgImage: input, maxEdgePx: -1, maxBytes: 4096), .failed)
    let png = try imageSuccess(ScreenCaptureEncoder.encodeGrayscalePNG(cgImage: input, maxEdgePx: 64, maxBytes: 4096))
    _ = try imageSuccess(ScreenCaptureEncoder.encodeGrayscalePNG(cgImage: input, maxEdgePx: 64, maxBytes: png.count))
    assertImageFailure(ScreenCaptureEncoder.encodeGrayscalePNG(cgImage: input, maxEdgePx: 64, maxBytes: png.count - 1), .tooLarge)

    for (edge, bytes) in [(0, 4096), (-1, 4096), (64, 0), (64, -1)] {
      let done = expectation(description: "Nonpositive screen capture bound fails without TCC")
      var outcome: Result<Data, PlatformImageError>?
      ScreenCapturer().capture(displayID: nil, excludeSelf: true, maxEdgePx: edge, maxBytes: bytes) { result in
        outcome = result
        done.fulfill()
      }
      wait(for: [done], timeout: 2)
      assertImageFailure(try XCTUnwrap(outcome), .failed)
    }
  }

  func testH04ScalingPreservesAspectRatioWithoutEnlarging() throws {
    for (width, height, edge, expectedWidth, expectedHeight) in [
      (12, 6, 4, 4, 2), (6, 12, 4, 2, 4), (3, 2, 64, 3, 2), (13, 7, 4, 4, 2),
      (5, 13, 4, 1, 4), (3000, 1000, 1000, 1000, 333),
    ] {
      let input = try syntheticImage(width: width, height: height)
      let png = try imageSuccess(ScreenCaptureEncoder.encodeGrayscalePNG(
        cgImage: input, maxEdgePx: edge, maxBytes: 4096))
      let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
      let output = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
      XCTAssertEqual(output.width, expectedWidth)
      XCTAssertEqual(output.height, expectedHeight)
    }
  }

  func testH04GrayscalePNGPreservesDirectionAndPaddedInputStride() throws {
    let bytes = Data([
      0, 0, 0, 255, 255, 0, 0, 255, 255, 255, 255, 255, 17, 33, 55, 99,
      255, 255, 255, 255, 0, 0, 255, 255, 0, 0, 0, 255, 17, 33, 55, 99,
    ])
    let provider = try XCTUnwrap(CGDataProvider(data: bytes as CFData))
    let input = try XCTUnwrap(CGImage(width: 3, height: 2, bitsPerComponent: 8,
      bitsPerPixel: 32, bytesPerRow: 16, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    let png = try imageSuccess(ScreenCaptureEncoder.encodeGrayscalePNG(
      cgImage: input, maxEdgePx: 64, maxBytes: 4096))
    let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
    let output = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    XCTAssertEqual(output.width, 3)
    XCTAssertEqual(output.height, 2)
    XCTAssertEqual(output.bitsPerComponent, 8)
    XCTAssertEqual(output.bitsPerPixel, 8)
    XCTAssertEqual(output.colorSpace?.model, .monochrome)
    let decoded = try XCTUnwrap(output.dataProvider?.data)
    let pixels = try XCTUnwrap(CFDataGetBytePtr(decoded))
    XCTAssertEqual(pixels[0], 0)
    XCTAssertEqual(pixels[2], 255)
    XCTAssertEqual(pixels[output.bytesPerRow], 255)
    XCTAssertEqual(pixels[output.bytesPerRow + 2], 0)
    XCTAssertGreaterThan(pixels[1], 0)
    XCTAssertLessThan(pixels[1], 255)
  }

  func testH03ScreenCaptureErrorsPreserveSystemFacts() {
    // Values come from SCError.h. This test never requests screen access.
    XCTAssertEqual(ScreenCaptureErrorMapper.map(NSError(domain: SCStreamErrorDomain, code: -3801)), .permissionDenied)
    XCTAssertEqual(ScreenCaptureErrorMapper.map(NSError(domain: SCStreamErrorDomain, code: -3814)), .unavailable)
    XCTAssertEqual(ScreenCaptureErrorMapper.map(NSError(domain: SCStreamErrorDomain, code: -3815)), .unavailable)
    XCTAssertEqual(ScreenCaptureErrorMapper.map(NSError(domain: SCStreamErrorDomain, code: -3817)), .cancelled)
    XCTAssertEqual(ScreenCaptureErrorMapper.map(NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)), .cancelled)
    XCTAssertEqual(ScreenCaptureErrorMapper.map(NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)), .cancelled)
    XCTAssertEqual(ScreenCaptureErrorMapper.map(NSError(domain: SCStreamErrorDomain, code: -3811)), .failed)
    XCTAssertEqual(ScreenCaptureErrorMapper.map(NSError(domain: "synthetic.other", code: -3801)), .failed)
  }
}
