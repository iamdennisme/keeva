import AppKit
import CryptoKit
import Darwin
import Foundation
import Security

enum MacosPackageFileCheck: Equatable {
  case regularFile
  case notFound
  case invalid
}

enum MacosPackageInstallOutcome: Equatable {
  case launched(needsTermination: Bool)
  case fallbackOpened(hint: String)

  var jsonPayload: Data? {
    switch self {
    case .launched(let needsTermination):
      return KeevaHostCodec.encodeJSON([
        "status": "launched",
        "needs_termination": needsTermination,
      ])
    case .fallbackOpened(let hint):
      return KeevaHostCodec.encodeJSON([
        "status": "fallback_opened",
        "hint": hint,
      ])
    }
  }
}

protocol MacosPackageInstallOps {
  func checkPackageFile(at url: URL) -> MacosPackageFileCheck
  func isRealDirectory(at url: URL) -> Bool
  func createMountPoint() throws -> URL
  func mountDMG(at dmgURL: URL, mountPoint: URL) -> Bool
  func unmountDMG(at mountPoint: URL)
  func removeItemIfExists(at url: URL)
  func leafCertificateSHA1(at url: URL) -> String?
  func currentAppBundleURL() -> URL
  func currentProcessIdentifier() -> Int32
  func isWritable(directory url: URL) -> Bool
  func writeExecutableScript(_ script: String, to url: URL) throws
  func launchDetachedScript(at scriptURL: URL) throws
  func openInFinder(_ dmgURL: URL) -> Bool
}

struct SystemMacosPackageInstallOps: MacosPackageInstallOps {
  private let temporaryDirectory: URL

  init(temporaryDirectory: URL = FileManager.default.temporaryDirectory) {
    self.temporaryDirectory = temporaryDirectory
  }

  func checkPackageFile(at url: URL) -> MacosPackageFileCheck {
    var st = stat()
    let result = url.path.withCString { lstat($0, &st) }
    guard result == 0 else {
      return (errno == ENOENT || errno == ENOTDIR) ? .notFound : .invalid
    }
    return (st.st_mode & S_IFMT) == S_IFREG ? .regularFile : .invalid
  }

  func isRealDirectory(at url: URL) -> Bool {
    var st = stat()
    let result = url.path.withCString { lstat($0, &st) }
    guard result == 0 else {
      return false
    }
    return (st.st_mode & S_IFMT) == S_IFDIR
  }

  func createMountPoint() throws -> URL {
    let mountPoint = temporaryDirectory
      .appendingPathComponent("keeva-update-mount-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(
      at: mountPoint,
      withIntermediateDirectories: true,
      attributes: [.posixPermissions: NSNumber(value: 0o700)]
    )
    return mountPoint
  }

  func mountDMG(at dmgURL: URL, mountPoint: URL) -> Bool {
    runProcess(
      executablePath: "/usr/bin/hdiutil",
      arguments: [
        "attach",
        "-nobrowse",
        "-readonly",
        "-noautoopen",
        "-mountpoint",
        mountPoint.path,
        dmgURL.path,
      ]
    ) == 0
  }

  func unmountDMG(at mountPoint: URL) {
    _ = runProcess(
      executablePath: "/usr/bin/hdiutil",
      arguments: ["detach", mountPoint.path, "-force"]
    )
  }

  func removeItemIfExists(at url: URL) {
    try? FileManager.default.removeItem(at: url)
  }

  func leafCertificateSHA1(at url: URL) -> String? {
    var staticCode: SecStaticCode?
    guard SecStaticCodeCreateWithPath(url as CFURL, SecCSFlags(), &staticCode) == errSecSuccess,
          let code = staticCode else {
      return nil
    }
    guard SecStaticCodeCheckValidity(code, SecCSFlags(), nil) == errSecSuccess else {
      return nil
    }
    var infoCF: CFDictionary?
    guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &infoCF) == errSecSuccess,
          let info = infoCF as? [String: Any],
          let certificates = info[kSecCodeInfoCertificates as String] as? [SecCertificate],
          let leafCertificate = certificates.first else {
      return nil
    }
    let derData = SecCertificateCopyData(leafCertificate) as Data
    guard !derData.isEmpty else {
      return nil
    }
    return Insecure.SHA1.hash(data: derData)
      .map { String(format: "%02x", $0) }
      .joined()
  }

  func currentAppBundleURL() -> URL {
    Bundle.main.bundleURL
  }

  func currentProcessIdentifier() -> Int32 {
    ProcessInfo.processInfo.processIdentifier
  }

  func isWritable(directory url: URL) -> Bool {
    FileManager.default.isWritableFile(atPath: url.path)
  }

  func writeExecutableScript(_ script: String, to url: URL) throws {
    let data = Data(script.utf8)
    try data.write(to: url, options: .atomic)
    try FileManager.default.setAttributes(
      [.posixPermissions: NSNumber(value: 0o700)],
      ofItemAtPath: url.path
    )
  }

  func launchDetachedScript(at scriptURL: URL) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
    process.arguments = ["/bin/sh", scriptURL.path]
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
  }

  func openInFinder(_ dmgURL: URL) -> Bool {
    NSWorkspace.shared.open(dmgURL)
  }

  private func runProcess(executablePath: String, arguments: [String]) -> Int32? {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executablePath)
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    do {
      try process.run()
      process.waitUntilExit()
      return process.terminationStatus
    } catch {
      return nil
    }
  }
}

final class MacosPackageInstaller {
  static let supportedKind = "macos_dmg"
  static let appBundleName = "Keeva.app"
  static let helperRelativePath = "Contents/Helpers/KeevaNativeMessagingHost"
  static let fallbackHint = NSLocalizedString(
    "updater.dmg_fallback_hint",
    value: "Update image verified. Drag Keeva into the Applications folder in the opened window to finish updating.",
    comment: ""
  )

  private let ops: MacosPackageInstallOps
  private let temporaryDirectory: URL

  init(
    ops: MacosPackageInstallOps = SystemMacosPackageInstallOps(),
    temporaryDirectory: URL = FileManager.default.temporaryDirectory
  ) {
    self.ops = ops
    self.temporaryDirectory = temporaryDirectory
  }

  func install(packagePath: String, kind: String) -> Result<MacosPackageInstallOutcome, KeevaHostOpStatus> {
    guard kind == Self.supportedKind else {
      return .failure(.unsupported)
    }
    guard let dmgURL = Self.validatePackagePath(packagePath) else {
      return .failure(.invalidReference)
    }
    switch ops.checkPackageFile(at: dmgURL) {
    case .regularFile:
      break
    case .notFound:
      return .failure(.notFound)
    case .invalid:
      return .failure(.invalidReference)
    }

    let mountPointURL: URL
    do {
      mountPointURL = try ops.createMountPoint()
    } catch {
      return .failure(.failed)
    }

    guard ops.mountDMG(at: dmgURL, mountPoint: mountPointURL) else {
      ops.removeItemIfExists(at: mountPointURL)
      return .failure(.failed)
    }

    var shouldUnmount = true
    defer {
      if shouldUnmount {
        ops.unmountDMG(at: mountPointURL)
        ops.removeItemIfExists(at: mountPointURL)
      }
    }

    let targetAppURL = ops.currentAppBundleURL()
    let candidateAppURL = mountPointURL.appendingPathComponent(Self.appBundleName, isDirectory: true)
    let candidateHelperURL = candidateAppURL.appendingPathComponent(Self.helperRelativePath)

    guard ops.isRealDirectory(at: candidateAppURL) else {
      return .failure(.invalidReference)
    }

    guard let expectedSHA1 = Self.normalizedSHA1(ops.leafCertificateSHA1(at: targetAppURL)),
          let candidateAppSHA1 = Self.normalizedSHA1(ops.leafCertificateSHA1(at: candidateAppURL)),
          let candidateHelperSHA1 = Self.normalizedSHA1(ops.leafCertificateSHA1(at: candidateHelperURL)),
          candidateAppSHA1 == expectedSHA1,
          candidateHelperSHA1 == expectedSHA1 else {
      return .failure(.invalidReference)
    }

    let parentDirURL = targetAppURL.deletingLastPathComponent()
    if ops.isWritable(directory: parentDirURL) {
      let runID = UUID().uuidString
      let stagingURL = parentDirURL.appendingPathComponent(".Keeva.app.staging-\(runID)")
      let backupURL = parentDirURL.appendingPathComponent(".Keeva.app.backup-\(runID)")
      let scriptURL = temporaryDirectory.appendingPathComponent("keeva-update-swap-\(runID).sh")
      let script = Self.buildSwapScript(
        pid: ops.currentProcessIdentifier(),
        sourceAppURL: candidateAppURL,
        targetAppURL: targetAppURL,
        stagingURL: stagingURL,
        backupURL: backupURL,
        mountPointURL: mountPointURL,
        scriptURL: scriptURL
      )
      do {
        try ops.writeExecutableScript(script, to: scriptURL)
      } catch {
        ops.removeItemIfExists(at: scriptURL)
        return .failure(.failed)
      }
      do {
        try ops.launchDetachedScript(at: scriptURL)
      } catch {
        ops.removeItemIfExists(at: scriptURL)
        return .failure(.failed)
      }
      shouldUnmount = false
      return .success(.launched(needsTermination: true))
    }

    ops.unmountDMG(at: mountPointURL)
    ops.removeItemIfExists(at: mountPointURL)
    shouldUnmount = false

    guard ops.openInFinder(dmgURL) else {
      return .failure(.failed)
    }
    return .success(.fallbackOpened(hint: Self.fallbackHint))
  }

  static func validatePackagePath(_ path: String) -> URL? {
    guard !path.isEmpty,
          path.hasPrefix("/"),
          !path.hasPrefix("//"),
          !path.split(separator: "/").contains(".."),
          !path.unicodeScalars.contains(where: {
            $0.value < 0x20 || $0.value == 0x7F || CharacterSet.controlCharacters.contains($0)
          }),
          path.lowercased().hasSuffix(".dmg") else {
      return nil
    }
    return URL(fileURLWithPath: path)
  }

  static func shellSingleQuote(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }

  static func buildSwapScript(
    pid: Int32,
    sourceAppURL: URL,
    targetAppURL: URL,
    stagingURL: URL,
    backupURL: URL,
    mountPointURL: URL?,
    scriptURL: URL,
    relaunchAfterSwap: Bool = true,
    waitTimeoutSeconds: Int = 30,
    moveExecutable: String = "/bin/mv"
  ) -> String {
    let maxTries = max(1, waitTimeoutSeconds * 10)
    let src = shellSingleQuote(sourceAppURL.path)
    let dst = shellSingleQuote(targetAppURL.path)
    let staging = shellSingleQuote(stagingURL.path)
    let backup = shellSingleQuote(backupURL.path)
    let mount = shellSingleQuote(mountPointURL?.path ?? "")
    let selfPath = shellSingleQuote(scriptURL.path)
    let mv = shellSingleQuote(moveExecutable)
    let relaunchLine = relaunchAfterSwap
      ? "/usr/bin/open -n \"$DST\" >/dev/null 2>&1 || true"
      : ":"

    return """
    #!/bin/sh
    set -u

    PID=\(pid)
    SRC=\(src)
    DST=\(dst)
    STAGING=\(staging)
    BACKUP=\(backup)
    MOUNT=\(mount)
    SELF=\(selfPath)
    MV=\(mv)

    cleanup_mount() {
      if [ -n "$MOUNT" ]; then
        /usr/bin/hdiutil detach "$MOUNT" -force >/dev/null 2>&1 || true
        /bin/rmdir "$MOUNT" >/dev/null 2>&1 || true
      fi
    }

    cleanup_self() {
      /bin/rm -f "$SELF" >/dev/null 2>&1 || true
    }

    TRIES=0
    MAX_TRIES=\(maxTries)
    while /bin/kill -0 "$PID" 2>/dev/null; do
      TRIES=$((TRIES + 1))
      if [ "$TRIES" -ge "$MAX_TRIES" ]; then
        /bin/rm -rf "$STAGING" "$BACKUP" >/dev/null 2>&1 || true
        cleanup_mount
        cleanup_self
        exit 1
      fi
      /bin/sleep 0.1
    done

    /bin/rm -rf "$STAGING" "$BACKUP"
    if ! /usr/bin/ditto "$SRC" "$STAGING"; then
      /bin/rm -rf "$STAGING" "$BACKUP"
      cleanup_mount
      cleanup_self
      exit 1
    fi

    HAD_DST=0
    if [ -e "$DST" ]; then
      HAD_DST=1
      if ! "$MV" "$DST" "$BACKUP"; then
        /bin/rm -rf "$STAGING"
        cleanup_mount
        cleanup_self
        exit 1
      fi
    fi

    if ! "$MV" "$STAGING" "$DST"; then
      if [ "$HAD_DST" -eq 1 ] && [ -e "$BACKUP" ]; then
        "$MV" "$BACKUP" "$DST" >/dev/null 2>&1 || true
      fi
      /bin/rm -rf "$STAGING"
      cleanup_mount
      cleanup_self
      exit 1
    fi

    /bin/rm -rf "$BACKUP" "$STAGING"
    cleanup_mount
    \(relaunchLine)
    cleanup_self
    exit 0
    """
  }

  private static func normalizedSHA1(_ value: String?) -> String? {
    guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
          !trimmed.isEmpty else {
      return nil
    }
    return trimmed
  }
}
