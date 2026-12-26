import AppKit
import Foundation

protocol WindowChannelHost: AnyObject {
  func setSecureInputActive(_ active: Bool, windowId: String) -> OSStatus?
  func updateMenuItems(references: [String: String], hiddenIds: Set<String>) -> Bool
  func activateMainWindow() -> Bool
  func applyWindowPresentation(_ presentation: WindowPresentation, windowId: String) -> Bool
  func closeWindow(windowId: String) -> Bool
  func currentWindowChromeMetrics(windowId: String) -> WindowChromeMetrics?
  func startWindowDrag(windowId: String)
  func performTitlebarDoubleClick(windowId: String)
  func performWindowControl(_ action: String, windowId: String) -> Bool
  func mainViewId() -> Int?
  func openSettingsView(argument: String?) -> Int?
  func closeSettingsView() -> Bool
  func pickDirectory(initialDirectory: String?, windowId: String, completion: @escaping (String?) -> Void)
}

final class WindowChannelHandler: PlatformMethodHandling {
  private weak var host: WindowChannelHost?
  private var lastWindowChromeMetrics: WindowChromeMetrics?
  private var pendingWindowArguments: [String] = []
  var emitEvent: (([String: Any]) -> Bool)?

  init(host: WindowChannelHost) {
    self.host = host
  }

  func menuSelected(_ item: String) {
    _ = emitEvent?(["event": "menuSelected", "item": item])
  }

  func windowArgument(_ argument: String) {
    if emitEvent?(["event": "windowArgument", "argument": argument]) != true {
      pendingWindowArguments.append(argument)
    }
  }

  func flushPendingWindowArguments() {
    let pending = pendingWindowArguments
    pendingWindowArguments.removeAll()
    for argument in pending {
      windowArgument(argument)
    }
  }

  func emitWindowInsetsIfChanged(windowId: String = "main") {
    guard let host, let metrics = host.currentWindowChromeMetrics(windowId: windowId) else { return }
    if windowId == "main" {
      guard metrics != lastWindowChromeMetrics else { return }
      if emitEvent?(["event": "windowInsetsChanged", "windowId": windowId, "insets": metrics.payload]) == true {
        lastWindowChromeMetrics = metrics
      }
      return
    }
    _ = emitEvent?(["event": "windowInsetsChanged", "windowId": windowId, "insets": metrics.payload])
  }

  private static func targetWindowId(_ arguments: Any?) -> String {
    (arguments as? [String: Any])?["windowId"] as? String ?? "main"
  }

  func handle(method: String, arguments: Any?, reply: @escaping PlatformReply) -> Bool {
    guard let host else { return false }
    let windowId = Self.targetWindowId(arguments)
    switch method {
    case "closeWindow":
      guard host.closeWindow(windowId: windowId) else {
        reply(.failure(.invalidArgument))
        return true
      }
      reply(.success(nil))
    case "activateWindow":
      guard host.activateMainWindow() else {
        reply(.failure(.notFound))
        return true
      }
      reply(.success(nil))
    case "windowInsets":
      let metrics = host.currentWindowChromeMetrics(windowId: windowId) ?? .empty
      if windowId == "main" {
        lastWindowChromeMetrics = metrics
      }
      reply(.success(metrics.payload))
    case "startWindowDrag":
      host.startWindowDrag(windowId: windowId)
      reply(.success(nil))
    case "performTitlebarDoubleClick":
      host.performTitlebarDoubleClick(windowId: windowId)
      reply(.success(nil))
    case "performWindowControl":
      guard let args = arguments as? [String: Any],
            let action = args["action"] as? String,
            host.performWindowControl(action, windowId: windowId) else {
        reply(.failure(.invalidArgument))
        return true
      }
      reply(.success(nil))
    case "setSecureInputActive":
      handleSetSecureInputActive(arguments, windowId: windowId, host: host, reply: reply)
    case "setMenuItems":
      handleSetMenuItems(arguments, host: host, reply: reply)
    case "setWindowPresentation":
      handleSetWindowPresentation(arguments, windowId: windowId, host: host, reply: reply)
    case "mainViewId":
      reply(.success(host.mainViewId()))
    case "openSettingsView":
      let argument = (arguments as? [String: Any])?["argument"] as? String
      DispatchQueue.main.async { [weak host] in
        reply(.success(host?.openSettingsView(argument: argument)))
      }
    case "closeSettingsView":
      DispatchQueue.main.async { [weak host] in
        _ = host?.closeSettingsView()
        reply(.success(nil))
      }
    case "pickDirectory":
      let initialDirectory = (arguments as? [String: Any])?["initialDirectory"] as? String
      DispatchQueue.main.async { [weak host] in
        guard let host else {
          reply(.success(nil))
          return
        }
        host.pickDirectory(initialDirectory: initialDirectory, windowId: windowId) { path in
          reply(.success(path))
        }
      }
    default:
      return false
    }
    return true
  }

  private func handleSetSecureInputActive(_ arguments: Any?, windowId: String, host: WindowChannelHost, reply: @escaping PlatformReply) {
    let args = arguments as? [String: Any] ?? [:]
    guard let active = PlatformChannelArguments.strictBool(args["active"]),
          let status = host.setSecureInputActive(active, windowId: windowId) else {
      reply(.failure(.invalidArgument))
      return
    }
    if status != noErr {
      reply(.failure(PlatformChannelError(code: "secure_input_failed", details: .integer(Int(status)))))
      return
    }
    reply(.success(nil))
  }

  private func handleSetMenuItems(_ arguments: Any?, host: WindowChannelHost, reply: @escaping PlatformReply) {
    let args = arguments as? [String: Any] ?? [:]
    guard let items = args["items"] as? [[String: Any]] else {
      reply(.failure(.invalidArgument))
      return
    }
    var references: [String: String] = [:]
    var hiddenIds = Set<String>()
    for item in items {
      guard let id = item["id"] as? String,
            let enabled = PlatformChannelArguments.strictBool(item["enabled"]),
            let visible = PlatformChannelArguments.strictBool(item["visible"]) else {
        reply(.failure(.invalidArgument))
        return
      }
      if !visible { hiddenIds.insert(id) }
      if enabled, let reference = item["reference"] as? String {
        references[id] = reference
      }
    }
    guard host.updateMenuItems(references: references, hiddenIds: hiddenIds) else {
      reply(.failure(.invalidArgument))
      return
    }
    reply(.success(nil))
  }

  private func handleSetWindowPresentation(_ arguments: Any?, windowId: String, host: WindowChannelHost, reply: @escaping PlatformReply) {
    guard let args = arguments as? [String: Any],
          let presentation = WindowPresentation.parse(args, allowEmpty: false),
          host.applyWindowPresentation(presentation, windowId: windowId) else {
      reply(.failure(.invalidArgument))
      return
    }
    reply(.success(nil))
  }
}
