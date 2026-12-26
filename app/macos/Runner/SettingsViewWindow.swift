import Cocoa
import FlutterMacOS

final class SettingsViewWindow: MenuWindow, NSWindowDelegate, WindowPresentationConfigurable {
  private(set) var controller: FlutterViewController?
  private(set) var viewId: Int?
  private let presentationController = WindowPresentationController()
  private var onCloseRequested: (() -> Void)?
  private var observers: [(NotificationCenter, NSObjectProtocol)] = []
  private var isDetaching = false

  override var passesTextActionsToContent: Bool { true }

  var onChromeMetricsChanged: ((WindowChromeMetrics) -> Void)?

  static func make(
    engine: FlutterEngine,
    relativeTo parentWindow: NSWindow?,
    onCloseRequested: @escaping () -> Void
  ) -> SettingsViewWindow? {
    let initialSize = NSSize(width: 780, height: 580)
    let origin: NSPoint
    if let parent = parentWindow {
      origin = NSPoint(
        x: parent.frame.midX - initialSize.width / 2,
        y: parent.frame.midY - initialSize.height / 2
      )
    } else if let visible = NSScreen.main?.visibleFrame {
      origin = NSPoint(
        x: visible.midX - initialSize.width / 2,
        y: visible.midY - initialSize.height / 2
      )
    } else {
      origin = NSPoint(x: 160, y: 120)
    }
    let rect = NSRect(origin: origin, size: initialSize)
    let window = SettingsViewWindow(
      contentRect: rect,
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered,
      defer: false
    )
    window.title = NSLocalizedString(
      "settings.window_title",
      value: "Settings",
      comment: ""
    )
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.isMovableByWindowBackground = false
    window.isReleasedWhenClosed = false
    window.allowsToolTipsWhenApplicationIsInactive = false
    window.autorecalculatesKeyViewLoop = false
    window.backgroundColor = WindowPresentation.defaultCanvasColor
    window.contentMinSize = NSSize(width: 640, height: 460)
    window.onCloseRequested = onCloseRequested

    let controller = FlutterViewController(engine: engine, nibName: nil, bundle: nil)
    controller.backgroundColor = window.backgroundColor
    let attachedViewId = Int(controller.viewIdentifier)
    window.controller = controller
    window.viewId = attachedViewId
    window.delegate = window
    window.contentViewController = controller
    window.setFrame(rect, display: true)
    SecureKeyboardGuard.shared.attach(window)
    window.observeChrome()
    return window
  }

  func applyWindowPresentation(_ presentation: WindowPresentation) -> Bool {
    if let title = presentation.title {
      self.title = title
    }
    if let minSize = presentation.minimumSize {
      self.contentMinSize = minSize
    }
    if let color = presentation.backgroundColor {
      self.backgroundColor = color
      controller?.backgroundColor = color
    }
    return true
  }

  func currentChromeMetrics() -> WindowChromeMetrics? {
    guard let contentView else { return nil }
    let contentFrameInWindow = contentView.convert(contentView.bounds, to: nil)
    let controlFrames = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton]
      .compactMap { type -> NSRect? in
        guard let button = standardWindowButton(type),
              button.window === self,
              !button.isHidden,
              !button.isHiddenOrHasHiddenAncestor
        else { return nil }
        return button.convert(button.bounds, to: nil)
      }
    return WindowChromeMetrics.measure(
      contentFrameInWindow: contentFrameInWindow,
      contentLayoutRect: contentLayoutRect,
      controlFramesInWindow: controlFrames,
      fullSizeContentView: styleMask.contains(.fullSizeContentView),
      fullScreen: styleMask.contains(.fullScreen)
    )
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    if isDetaching { return true }
    if let onCloseRequested {
      onCloseRequested()
      return false
    }
    return true
  }

  func detachAndClose() {
    guard !isDetaching else { return }
    isDetaching = true
    removeObservers()
    onCloseRequested = nil
    onChromeMetricsChanged = nil
    SecureKeyboardGuard.shared.detach(self)
    delegate = nil
    orderOut(nil)
    contentViewController = nil
    controller = nil
    viewId = nil
    close()
  }

  private func observeChrome() {
    let local = NotificationCenter.default
    let names: [Notification.Name] = [
      NSWindow.didResizeNotification,
      NSWindow.didEnterFullScreenNotification,
      NSWindow.didExitFullScreenNotification,
      NSWindow.didChangeBackingPropertiesNotification,
      NSWindow.didChangeScreenNotification,
    ]
    for name in names {
      let token = local.addObserver(forName: name, object: self, queue: .main) { [weak self] _ in
        guard let self, let metrics = self.currentChromeMetrics() else { return }
        self.onChromeMetricsChanged?(metrics)
      }
      observers.append((local, token))
    }
  }

  private func removeObservers() {
    for (center, token) in observers {
      center.removeObserver(token)
    }
    observers.removeAll()
  }

  deinit {
    removeObservers()
  }
}
