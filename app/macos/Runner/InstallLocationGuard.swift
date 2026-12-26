import Cocoa

enum InstallLocationDecision: Equatable {
  case allow
  case requireMoveToApplications
}

enum InstallLocationPolicy {
  static let canonicalAppPath = "/Applications/Keeva.app"

  static func normalizedPath(_ path: String) -> String {
    let standardized = (path as NSString).standardizingPath
    if standardized.count > 1 && standardized.hasSuffix("/") {
      return String(standardized.dropLast())
    }
    return standardized
  }

  static func isInstalledAtCanonicalLocation(_ bundlePath: String) -> Bool {
    normalizedPath(bundlePath) == canonicalAppPath
  }

  static func evaluate(
    bundlePath: String,
    isDebugBuild: Bool,
    isRunningTests: Bool
  ) -> InstallLocationDecision {
    if isDebugBuild || isRunningTests || isInstalledAtCanonicalLocation(bundlePath) {
      return .allow
    }
    return .requireMoveToApplications
  }
}

enum InstallLocationGuard {
  private static let bundleIdentifier = "tech.taicheng.keeva"

  static func enforceIfNeeded(mainWindow: NSWindow?) -> Bool {
    #if DEBUG
    let isDebugBuild = true
    #else
    let isDebugBuild = false
    #endif
    let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    let decision = InstallLocationPolicy.evaluate(
      bundlePath: Bundle.main.bundlePath,
      isDebugBuild: isDebugBuild,
      isRunningTests: isRunningTests
    )
    if decision == .allow {
      return true
    }

    mainWindow?.orderOut(nil)
    NSApp.activate(ignoringOtherApps: true)

    let alert = NSAlert()
    alert.alertStyle = .informational
    alert.messageText = NSLocalizedString(
      "install_location.move_title",
      value: "Move Keeva to Applications",
      comment: ""
    )
    alert.informativeText = NSLocalizedString(
      "install_location.move_message",
      value: "Move Keeva to /Applications to continue using it.",
      comment: ""
    )
    alert.addButton(withTitle: NSLocalizedString(
      "install_location.move_button",
      value: "Move to Applications and Relaunch",
      comment: ""
    ))
    alert.addButton(withTitle: NSLocalizedString(
      "install_location.quit_button",
      value: "Quit",
      comment: ""
    ))

    if alert.runModal() == .alertFirstButtonReturn {
      if installToCanonicalPathAndRelaunch(from: Bundle.main.bundleURL) {
        NSApp.terminate(nil)
        return false
      }
      let failure = NSAlert()
      failure.alertStyle = .warning
      failure.messageText = NSLocalizedString(
        "install_location.move_failed_title",
        value: "Could Not Move Keeva Automatically",
        comment: ""
      )
      failure.informativeText = NSLocalizedString(
        "install_location.move_failed_message",
        value: "Drag Keeva into the Applications folder manually, then open it again.",
        comment: ""
      )
      failure.addButton(withTitle: NSLocalizedString(
        "install_location.ok_button",
        value: "OK",
        comment: ""
      ))
      failure.runModal()
    }

    NSApp.terminate(nil)
    return false
  }

  private static func installToCanonicalPathAndRelaunch(from sourceURL: URL) -> Bool {
    let destinationURL = URL(fileURLWithPath: InstallLocationPolicy.canonicalAppPath)
    terminateOtherInstances()

    let copied: Bool
    if copyWithDitto(from: sourceURL, to: destinationURL) {
      copied = true
    } else {
      copied = copyWithAdminPrivileges(from: sourceURL, to: destinationURL)
    }
    guard copied else { return false }

    let config = NSWorkspace.OpenConfiguration()
    config.createsNewApplicationInstance = true
    NSWorkspace.shared.openApplication(at: destinationURL, configuration: config, completionHandler: nil)
    return true
  }

  private static func terminateOtherInstances() {
    let selfPID = ProcessInfo.processInfo.processIdentifier
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
      .filter { $0.processIdentifier != selfPID }
    guard !others.isEmpty else { return }
    for app in others {
      app.terminate()
    }
    let deadline = Date().addingTimeInterval(3.0)
    while Date() < deadline && others.contains(where: { !$0.isTerminated }) {
      Thread.sleep(forTimeInterval: 0.1)
    }
  }

  private static func copyWithDitto(from sourceURL: URL, to destinationURL: URL) -> Bool {
    let parentDir = destinationURL.deletingLastPathComponent()
    let fileManager = FileManager.default
    guard fileManager.isWritableFile(atPath: parentDir.path) else {
      return false
    }
    let stagingURL = parentDir.appendingPathComponent(".Keeva.app.staging-\(UUID().uuidString)")
    let backupURL = parentDir.appendingPathComponent(".Keeva.app.backup-\(UUID().uuidString)")
    defer {
      try? fileManager.removeItem(at: stagingURL)
      try? fileManager.removeItem(at: backupURL)
    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    process.arguments = [sourceURL.path, stagingURL.path]
    do {
      try process.run()
      process.waitUntilExit()
      guard process.terminationStatus == 0 else { return false }

      if fileManager.fileExists(atPath: destinationURL.path) {
        try fileManager.moveItem(at: destinationURL, to: backupURL)
      }
      do {
        try fileManager.moveItem(at: stagingURL, to: destinationURL)
      } catch {
        if fileManager.fileExists(atPath: backupURL.path) {
          try? fileManager.moveItem(at: backupURL, to: destinationURL)
        }
        return false
      }
      return true
    } catch {
      return false
    }
  }

  private static func shellSingleQuote(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }

  private static func appleScriptEscape(_ value: String) -> String {
    value
      .replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "\"", with: "\\\"")
  }

  private static func copyWithAdminPrivileges(from sourceURL: URL, to destinationURL: URL) -> Bool {
    let src = shellSingleQuote(sourceURL.path)
    let dst = shellSingleQuote(destinationURL.path)
    let staging = shellSingleQuote("/Applications/.Keeva.app.staging-\(UUID().uuidString)")
    let backup = shellSingleQuote("/Applications/.Keeva.app.backup-\(UUID().uuidString)")
    let shellCommand =
      "/bin/rm -rf \(staging) \(backup) && /usr/bin/ditto \(src) \(staging) && " +
      "if [ -e \(dst) ]; then /bin/mv \(dst) \(backup); fi && " +
      "if /bin/mv \(staging) \(dst); then /bin/rm -rf \(backup); " +
      "else if [ -e \(backup) ]; then /bin/mv \(backup) \(dst); fi; /bin/rm -rf \(staging); exit 1; fi"
    let scriptSource = "do shell script \"\(appleScriptEscape(shellCommand))\" with administrator privileges"
    var errorInfo: NSDictionary?
    guard let script = NSAppleScript(source: scriptSource) else {
      return false
    }
    _ = script.executeAndReturnError(&errorInfo)
    return errorInfo == nil
  }
}
