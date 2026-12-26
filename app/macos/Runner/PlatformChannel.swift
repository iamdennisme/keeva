import Cocoa
import FlutterMacOS

final class PlatformChannel: NSObject, FlutterStreamHandler, WindowChannelHost {
  let windowId: String
  private let methods: FlutterMethodChannel
  private let events: FlutterEventChannel
  private weak var window: MenuWindow?
  private var sink: FlutterEventSink?
  private let closePrepare = ClosePrepareCoordinator()
  private var observers: [(NotificationCenter, NSObjectProtocol)] = []
  private lazy var windowHandler = WindowChannelHandler(host: self)

  var menuReferences: [String: String] { window?.menuReferences ?? [:] }
  var hiddenMenuIds: Set<String> { window?.hiddenMenuIds ?? [] }

  init(messenger: FlutterBinaryMessenger, window: MenuWindow, windowId: String) {
    self.windowId = windowId
    self.methods = FlutterMethodChannel(name: "keeva/ui", binaryMessenger: messenger)
    self.events = FlutterEventChannel(name: "keeva/ui/events", binaryMessenger: messenger)
    self.window = window
    super.init()

    windowHandler.emitEvent = { [weak self] payload in
      guard let self, let sink = self.sink else { return false }
      sink(payload)
      return true
    }

    SecureKeyboardGuard.shared.attach(window)
    methods.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(FlutterMethodNotImplemented) }
      let handled = self.windowHandler.handle(method: call.method, arguments: call.arguments) { outcome in
        switch outcome {
        case .success(let value):
          result(value)
        case .failure(let error):
          result(FlutterError(code: error.code, message: nil, details: error.details?.foundationValue))
        }
      }
      if !handled {
        result(FlutterMethodNotImplemented)
      }
    }
    events.setStreamHandler(self)
  }

  func requestClose(
    id: String,
    scope: String,
    completion: @escaping (Result<Bool, PlatformChannelError>) -> Void
  ) {
    methods.invokeMethod("requestClose", arguments: ["id": id, "scope": scope]) { response in
      if let error = response as? FlutterError {
        completion(.failure(PlatformChannelError(code: error.code)))
      } else if (response as AnyObject?) === FlutterMethodNotImplemented {
        completion(.failure(.unsupported))
      } else if let approved = PlatformChannelArguments.strictBool(response) {
        completion(.success(approved))
      } else {
        completion(.failure(.failed))
      }
    }
  }

  func prepareToClose(completion: @escaping () -> Void) {
    detachSecurity()
    KeevaHostBridge.shared.setUIAttached(windowId: windowId, attached: false)
    closePrepare.prepare(
      windowOnly: true,
      invoke: { [methods, windowId] _, callback in
        methods.invokeMethod("windowWillClose", arguments: ["windowId": windowId]) { response in
          callback(response as? Bool == true)
        }
      },
      cleanup: { [self] _ in
        detachHandlers()
        completion()
      }
    )
  }

  func detachForShutdown() {
    detachSecurity()
    KeevaHostBridge.shared.setUIAttached(windowId: windowId, attached: false)
    detachHandlers()
  }

  private func detachSecurity() {
    if let window { SecureKeyboardGuard.shared.detach(window) }
  }

  private func detachHandlers() {
    removeObservers()
    sink = nil
    methods.setMethodCallHandler(nil)
    events.setStreamHandler(nil)
  }

  func menuSelected(_ item: String) {
    windowHandler.menuSelected(item)
  }

  func windowArgument(_ argument: String) {
    windowHandler.windowArgument(argument)
  }

  func fileDropped(handle: String) -> Bool {
    guard let sink else { return false }
    sink(["event": "fileDropped", "handle": handle])
    return true
  }

  func emitSettingsViewEvent(_ payload: [String: Any]) {
    _ = windowHandler.emitEvent?(payload)
  }

  func emitWindowInsets(windowId: String, metrics: WindowChromeMetrics) {
    _ = windowHandler.emitEvent?([
      "event": "windowInsetsChanged",
      "windowId": windowId,
      "insets": metrics.payload,
    ])
  }

  private func targetWindow(for targetId: String) -> NSWindow? {
    if targetId == "settings" {
      return (NSApp.delegate as? AppDelegate)?.activeSettingsWindow()
    }
    return window
  }

  func setSecureInputActive(_ active: Bool, windowId: String) -> OSStatus? {
    guard let target = targetWindow(for: windowId) else { return nil }
    return SecureKeyboardGuard.shared.setActive(active, for: target)
  }

  func updateMenuItems(references: [String: String], hiddenIds: Set<String>) -> Bool {
    guard let window else { return false }
    if window.menuReferences != references || window.hiddenMenuIds != hiddenIds {
      window.menuReferences = references
      window.hiddenMenuIds = hiddenIds
      (NSApp.delegate as? AppDelegate)?.refreshMenus()
    }
    return true
  }

  func activateMainWindow() -> Bool {
    (NSApp.delegate as? AppDelegate)?.activateMainWindow() == true
  }

  func mainViewId() -> Int? {
    (window as? MainFlutterWindow)?.mainViewId
  }

  func openSettingsView(argument: String?) -> Int? {
    (NSApp.delegate as? AppDelegate)?.openSettingsView(argument: argument)
  }

  func closeSettingsView() -> Bool {
    (NSApp.delegate as? AppDelegate)?.closeSettingsView() == true
  }

  func pickDirectory(initialDirectory: String?, windowId: String, completion: @escaping (String?) -> Void) {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = false
    panel.canCreateDirectories = true
    if let initialDirectory, !initialDirectory.isEmpty {
      var isDir: ObjCBool = false
      if FileManager.default.fileExists(atPath: initialDirectory, isDirectory: &isDir), isDir.boolValue {
        panel.directoryURL = URL(fileURLWithPath: initialDirectory, isDirectory: true)
      }
    }
    if let target = targetWindow(for: windowId), target.isVisible, target.attachedSheet == nil {
      panel.beginSheetModal(for: target) { response in
        completion(response == .OK ? panel.url?.path : nil)
      }
    } else {
      let response = panel.runModal()
      completion(response == .OK ? panel.url?.path : nil)
    }
  }

  func applyWindowPresentation(_ presentation: WindowPresentation, windowId: String) -> Bool {
    guard let configurable = targetWindow(for: windowId) as? WindowPresentationConfigurable else { return false }
    return configurable.applyWindowPresentation(presentation)
  }

  func closeWindow(windowId: String) -> Bool {
    guard let target = targetWindow(for: windowId) else { return false }
    DispatchQueue.main.async { target.performClose(nil) }
    return true
  }

  func currentWindowChromeMetrics(windowId: String) -> WindowChromeMetrics? {
    if windowId == "settings",
       let settings = (NSApp.delegate as? AppDelegate)?.activeSettingsWindow() {
      return settings.currentChromeMetrics()
    }
    guard let window, let contentView = window.contentView else { return nil }
    let contentFrameInWindow = contentView.convert(contentView.bounds, to: nil)
    let controlFrames = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton]
      .compactMap { type -> NSRect? in
        guard let button = window.standardWindowButton(type),
              button.window === window,
              !button.isHidden,
              !button.isHiddenOrHasHiddenAncestor
        else { return nil }
        return button.convert(button.bounds, to: nil)
      }
    return WindowChromeMetrics.measure(
      contentFrameInWindow: contentFrameInWindow,
      contentLayoutRect: window.contentLayoutRect,
      controlFramesInWindow: controlFrames,
      fullSizeContentView: window.styleMask.contains(.fullSizeContentView),
      fullScreen: window.styleMask.contains(.fullScreen)
    )
  }

  func startWindowDrag(windowId: String) {
    guard let target = targetWindow(for: windowId) else { return }
    let event = target.currentEvent ?? NSApp.currentEvent
    if let event, event.window === target,
       event.type == .leftMouseDown || event.type == .leftMouseDragged {
      target.performDrag(with: event)
    }
  }

  func performTitlebarDoubleClick(windowId: String) {
    guard let target = targetWindow(for: windowId) else { return }
    let action = TitlebarDoubleClickAction.resolve(
      preference: UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick"),
      fullScreen: target.styleMask.contains(.fullScreen)
    )
    DispatchQueue.main.async {
      switch action {
      case .minimize:
        target.miniaturize(nil)
      case .maximize:
        target.performZoom(nil)
      case .none:
        break
      }
    }
  }

  func performWindowControl(_ action: String, windowId: String) -> Bool {
    guard let target = targetWindow(for: windowId) else { return false }
    switch action {
    case "minimize":
      DispatchQueue.main.async { target.miniaturize(nil) }
      return true
    case "maximize":
      DispatchQueue.main.async { target.performZoom(nil) }
      return true
    case "close":
      DispatchQueue.main.async { target.performClose(nil) }
      return true
    default:
      return false
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    removeObservers()
    sink = events
    KeevaHostBridge.shared.setUIAttached(windowId: windowId, attached: true)
    windowHandler.flushPendingWindowArguments()
    if let window {
      observeWindowChrome(window, local: NotificationCenter.default)
    }
    DispatchQueue.main.async { [weak self] in
      self?.windowHandler.emitWindowInsetsIfChanged()
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    removeObservers()
    sink = nil
    KeevaHostBridge.shared.setUIAttached(windowId: windowId, attached: false)
    return nil
  }

  private func observeWindowChrome(_ window: NSWindow, local: NotificationCenter) {
    let windowNotifications: [Notification.Name] = [
      NSWindow.didResizeNotification,
      NSWindow.didEnterFullScreenNotification,
      NSWindow.didExitFullScreenNotification,
      NSWindow.didChangeBackingPropertiesNotification,
      NSWindow.didChangeScreenNotification,
    ]
    for name in windowNotifications {
      let token = local.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
        self?.windowHandler.emitWindowInsetsIfChanged()
      }
      observers.append((local, token))
    }
    var observedViews = Set<ObjectIdentifier>()
    for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
      guard let button = window.standardWindowButton(type) else { continue }
      for view in [button, button.superview].compactMap({ $0 }) {
        let id = ObjectIdentifier(view)
        guard observedViews.insert(id).inserted else { continue }
        view.postsFrameChangedNotifications = true
        let token = local.addObserver(
          forName: NSView.frameDidChangeNotification, object: view, queue: .main
        ) { [weak self] _ in
          self?.windowHandler.emitWindowInsetsIfChanged()
        }
        observers.append((local, token))
      }
    }
  }

  private func removeObservers() {
    for (center, token) in observers { center.removeObserver(token) }
    observers.removeAll()
  }

  deinit {
    removeObservers()
  }
}
