import Cocoa
import FlutterMacOS

class MainFlutterWindow: MenuWindow, NSWindowDelegate, WindowPresentationConfigurable {
  private(set) var platform: PlatformChannel?
  private(set) var engine: FlutterEngine?
  private(set) var controller: FlutterViewController?
  private(set) var isMultiViewEnabled = false
  private(set) var mainViewId: Int?
  private var didStartEngine = false
  private var didShutDownEngine = false
  private var isRestoringBounds = false
  private let presentationController = WindowPresentationController()
  private var startupReveal: StartupWindowRevealController?

  override func awakeFromNib() {
    styleMask.insert(.fullSizeContentView)
    titlebarAppearsTransparent = true
    titleVisibility = .hidden
    isMovableByWindowBackground = false
    isReleasedWhenClosed = false
    backgroundColor = WindowPresentation.defaultCanvasColor
    alphaValue = 0
    super.awakeFromNib()
  }

  @discardableResult
  func attachInitialEngine() -> Bool {
    guard !didStartEngine, engine == nil else { return didStartEngine }
    return startHost(preserveNibFrame: true)
  }

  static func makeProgrammatic() -> MainFlutterWindow? {
    let window = MainFlutterWindow(
      contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered,
      defer: false
    )
    window.title = "Keeva"
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.isMovableByWindowBackground = false
    window.isReleasedWhenClosed = false
    window.allowsToolTipsWhenApplicationIsInactive = false
    window.autorecalculatesKeyViewLoop = false
    return window.startHost(preserveNibFrame: false) ? window : nil
  }

  private func startHost(preserveNibFrame: Bool) -> Bool {
    let project = FlutterDartProject()
    let engine = FlutterEngine(name: "keeva.main", project: project, allowHeadlessExecution: true)
    self.engine = engine
    didShutDownEngine = false
    let multiViewSelector = Selector(("enableMultiView"))
    if engine.responds(to: multiViewSelector) {
      _ = engine.perform(multiViewSelector)
      isMultiViewEnabled = true
    } else {
      isMultiViewEnabled = false
    }

    let surface = WindowPresentation.defaultCanvasColor
    self.backgroundColor = surface
    isRestoringBounds = true
    defer { isRestoringBounds = false }
    let restoredBounds = KeevaHostBridge.shared.loadWindowBounds()
    let hasRestoredFrame = presentationController.configure(
      window: self,
      restoredBounds: restoredBounds,
      visibleFrames: NSScreen.screens.map(\.visibleFrame),
      primaryVisibleFrame: NSScreen.main?.visibleFrame
    ) { [weak self] color in
      self?.controller?.backgroundColor = color
    }
    delegate = self
    registerForDraggedTypes([.fileURL])

    self.alphaValue = 0
    let reveal = StartupWindowRevealController { [weak self] in
      CATransaction.flush()
      self?.alphaValue = 1
    }
    startupReveal = reveal
    reveal.beginWaiting()

    RegisterGeneratedPlugins(registry: engine)
    let channel = PlatformChannel(messenger: engine.binaryMessenger, window: self, windowId: "main")
    platform = channel

    guard engine.run(withEntrypoint: nil) else {
      NSLog("Failed to start %@ main FlutterEngine", preserveNibFrame ? "initial" : "recreated")
      cancelStartupRevealForHide()
      channel.detachForShutdown()
      delegate = nil
      unregisterDraggedTypes()
      _ = takeEngineForTeardown()
      engine.viewController = nil
      engine.shutDownEngine()
      return false
    }
    didStartEngine = true

    let controller = FlutterViewController(engine: engine, nibName: nil, bundle: nil)
    self.controller = controller
    self.mainViewId = Int(controller.viewIdentifier)
    controller.backgroundColor = self.backgroundColor
    let windowFrame = self.frame
    self.contentViewController = controller
    if preserveNibFrame || hasRestoredFrame {
      self.setFrame(windowFrame, display: true)
    }
    if restoredBounds?.maximized == true && !self.isZoomed {
      self.zoom(nil)
    }
    return true
  }

  func takeEngineForTeardown() -> FlutterEngine? {
    let taken = didShutDownEngine ? nil : engine
    didStartEngine = false
    didShutDownEngine = true
    engine = nil
    controller = nil
    platform = nil
    isMultiViewEnabled = false
    mainViewId = nil
    startupReveal = nil
    return taken
  }

  func applyWindowPresentation(_ presentation: WindowPresentation) -> Bool {
    let applied = presentationController.apply(presentation)
    if applied {
      startupReveal?.markPresentationApplied()
    }
    return applied
  }

  func revealForActivation() {
    startupReveal?.revealNow()
    if alphaValue < 1 {
      alphaValue = 1
    }
  }

  func cancelStartupRevealForHide() {
    startupReveal?.cancel()
    alphaValue = 1
  }

  func saveWindowBounds() {
    guard didStartEngine, !isRestoringBounds, !didShutDownEngine else { return }
    guard let bounds = presentationController.captureBounds() else { return }
    KeevaHostBridge.shared.saveWindowBounds(bounds)
  }

  func windowDidMove(_ notification: Notification) {
    guard !isRestoringBounds else { return }
    presentationController.recordFrameIfNormal()
  }

  func windowDidResize(_ notification: Notification) {
    guard !isRestoringBounds else { return }
    presentationController.recordFrameIfNormal()
    if !inLiveResize {
      saveWindowBounds()
    }
  }

  func windowDidEndLiveResize(_ notification: Notification) {
    saveWindowBounds()
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    guard platform != nil, let app = NSApp.delegate as? AppDelegate else { return true }
    app.requestWindowClose(self)
    return false
  }

  func windowWillClose(_ notification: Notification) {
    startupReveal?.cancel()
    guard !didShutDownEngine else { return }
    saveWindowBounds()
    KeevaHostBridge.shared.setUIAttached(windowId: "main", attached: false)
    KeevaHostBridge.shared.cancelWindowOperations(closingStore: false)
  }

  @objc func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    droppedURL(sender) == nil ? [] : .copy
  }

  @objc func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    guard let url = droppedURL(sender),
          let handle = try? KeevaHostBridge.shared.drops.receive(url) else { return false }
    if platform?.fileDropped(handle: handle) == true {
      return true
    }
    KeevaHostBridge.shared.fileDropped(handle: handle)
    return true
  }

  private func droppedURL(_ sender: NSDraggingInfo) -> URL? {
    guard let urls = sender.draggingPasteboard.readObjects(
      forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
    else { return nil }
    return ScopedFiles.firstDroppedRegularFile(in: urls)
  }
}

extension NSWindow {
  func activate() {
    if isMiniaturized { deminiaturize(nil) }
    NSApp.unhide(nil)
    NSApp.activate(ignoringOtherApps: true)
    orderFrontRegardless()
    makeKeyAndOrderFront(nil)
  }
}
