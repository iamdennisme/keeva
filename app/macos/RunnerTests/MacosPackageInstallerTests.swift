import Foundation
import XCTest

private final class FakeMacosPackageInstallOps: MacosPackageInstallOps {
  var fileCheck: MacosPackageFileCheck = .regularFile
  var candidateIsRealDirectory = true
  var mountPointURL: URL = URL(fileURLWithPath: "/tmp/keeva-test-mount")
  var mountSucceeds = true
  var certsByPath: [String: String] = [:]
  var appBundleURL: URL = URL(fileURLWithPath: "/Applications/Keeva.app", isDirectory: true)
  var pid: Int32 = 4242
  var writable = true
  var openInFinderSucceeds = true
  var throwOnLaunch = false

  private(set) var events: [String] = []
  private(set) var mountedDMGURL: URL?
  private(set) var unmountedURLs: [URL] = []
  private(set) var removedURLs: [URL] = []
  private(set) var writtenScripts: [(url: URL, content: String)] = []
  private(set) var launchedScripts: [URL] = []
  private(set) var openedInFinder: [URL] = []

  func checkPackageFile(at url: URL) -> MacosPackageFileCheck {
    fileCheck
  }

  func isRealDirectory(at url: URL) -> Bool {
    candidateIsRealDirectory
  }

  func createMountPoint() throws -> URL {
    events.append("createMountPoint")
    return mountPointURL
  }

  func mountDMG(at dmgURL: URL, mountPoint: URL) -> Bool {
    events.append("mountDMG")
    mountedDMGURL = dmgURL
    return mountSucceeds
  }

  func unmountDMG(at mountPoint: URL) {
    events.append("unmountDMG")
    unmountedURLs.append(mountPoint)
  }

  func removeItemIfExists(at url: URL) {
    removedURLs.append(url)
  }

  func leafCertificateSHA1(at url: URL) -> String? {
    certsByPath[url.path]
  }

  func currentAppBundleURL() -> URL {
    appBundleURL
  }

  func currentProcessIdentifier() -> Int32 {
    pid
  }

  func isWritable(directory url: URL) -> Bool {
    writable
  }

  func writeExecutableScript(_ script: String, to url: URL) throws {
    events.append("writeScript")
    writtenScripts.append((url: url, content: script))
  }

  func launchDetachedScript(at scriptURL: URL) throws {
    events.append("launchScript")
    if throwOnLaunch {
      throw NSError(domain: NSPOSIXErrorDomain, code: Int(ENOEXEC))
    }
    launchedScripts.append(scriptURL)
  }

  func openInFinder(_ dmgURL: URL) -> Bool {
    events.append("openInFinder")
    openedInFinder.append(dmgURL)
    return openInFinderSucceeds
  }
}

final class MacosPackageInstallerTests: XCTestCase {
  private let validCert = "0123456789abcdef0123456789abcdef01234567"
  private let otherCert = "fedcba9876543210fedcba9876543210fedcba98"
  private let dmgPath = "/Users/synthetic/Downloads/Keeva-2.0.0.dmg"

  private func makeConfiguredOps(
    currentCert: String? = "0123456789abcdef0123456789abcdef01234567",
    appCert: String? = "0123456789abcdef0123456789abcdef01234567",
    helperCert: String? = "0123456789abcdef0123456789abcdef01234567",
    writable: Bool = true
  ) -> FakeMacosPackageInstallOps {
    let ops = FakeMacosPackageInstallOps()
    ops.writable = writable
    let candidateApp = ops.mountPointURL.appendingPathComponent("Keeva.app", isDirectory: true)
    let candidateHelper = candidateApp.appendingPathComponent("Contents/Helpers/KeevaNativeMessagingHost")
    if let currentCert { ops.certsByPath[ops.appBundleURL.path] = currentCert }
    if let appCert { ops.certsByPath[candidateApp.path] = appCert }
    if let helperCert { ops.certsByPath[candidateHelper.path] = helperCert }
    return ops
  }

  func testRejectsUnsupportedKindAndInvalidPaths() {
    let ops = makeConfiguredOps()
    let installer = MacosPackageInstaller(ops: ops)

    XCTAssertEqual(installer.install(packagePath: dmgPath, kind: "windows_installer"), .failure(.unsupported))
    XCTAssertEqual(installer.install(packagePath: "", kind: "macos_dmg"), .failure(.invalidReference))
    XCTAssertEqual(installer.install(packagePath: "/tmp/Keeva.pkg", kind: "macos_dmg"), .failure(.invalidReference))
    XCTAssertEqual(installer.install(packagePath: "/tmp/Keeva\n.dmg", kind: "macos_dmg"), .failure(.invalidReference))
    XCTAssertEqual(installer.install(packagePath: "/tmp/Keeva\0.dmg", kind: "macos_dmg"), .failure(.invalidReference))
    XCTAssertEqual(installer.install(packagePath: "relative.dmg", kind: "macos_dmg"), .failure(.invalidReference))
    XCTAssertEqual(installer.install(packagePath: "-nobrowse.dmg", kind: "macos_dmg"), .failure(.invalidReference))
    XCTAssertEqual(installer.install(packagePath: "/tmp/../evil.dmg", kind: "macos_dmg"), .failure(.invalidReference))
    XCTAssertEqual(installer.install(packagePath: "//tmp/Keeva.dmg", kind: "macos_dmg"), .failure(.invalidReference))

    ops.fileCheck = .notFound
    XCTAssertEqual(installer.install(packagePath: dmgPath, kind: "macos_dmg"), .failure(.notFound))

    ops.fileCheck = .invalid
    XCTAssertEqual(installer.install(packagePath: dmgPath, kind: "macos_dmg"), .failure(.invalidReference))
    XCTAssertTrue(ops.events.isEmpty)

    ops.fileCheck = .regularFile
    ops.candidateIsRealDirectory = false
    XCTAssertEqual(installer.install(packagePath: dmgPath, kind: "macos_dmg"), .failure(.invalidReference))
    XCTAssertEqual(ops.unmountedURLs, [ops.mountPointURL])
    XCTAssertTrue(ops.launchedScripts.isEmpty)
  }

  func testMatchingLeafCertsAndWritableTargetLaunchesSwapScriptWithoutUnmounting() throws {
    let ops = makeConfiguredOps(
      currentCert: validCert.uppercased(),
      appCert: validCert,
      helperCert: validCert,
      writable: true
    )
    let tempDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("keeva-installer-test-\(UUID().uuidString)", isDirectory: true)
    let installer = MacosPackageInstaller(ops: ops, temporaryDirectory: tempDir)

    let result = installer.install(packagePath: dmgPath, kind: "macos_dmg")
    XCTAssertEqual(result, .success(.launched(needsTermination: true)))
    XCTAssertTrue(ops.unmountedURLs.isEmpty, "DMG must remain mounted until swap script finishes")
    XCTAssertTrue(ops.openedInFinder.isEmpty)
    XCTAssertEqual(ops.launchedScripts.count, 1)
    XCTAssertEqual(ops.writtenScripts.count, 1)

    let script = try XCTUnwrap(ops.writtenScripts.first?.content)
    XCTAssertTrue(script.contains("PID=4242"))
    XCTAssertTrue(script.contains("/usr/bin/ditto"))
    XCTAssertTrue(script.contains("/usr/bin/hdiutil detach"))
    XCTAssertTrue(script.contains("/usr/bin/open -n"))

    let payload = try XCTUnwrap(try result.get().jsonPayload)
    let decoded = try XCTUnwrap(JSONSerialization.jsonObject(with: payload) as? [String: Any])
    XCTAssertEqual(decoded["status"] as? String, "launched")
    XCTAssertEqual(decoded["needs_termination"] as? Bool, true)
  }

  func testMismatchedAppCertUnmountsAndNeverOpensFinder() {
    let ops = makeConfiguredOps(currentCert: validCert, appCert: otherCert, helperCert: validCert)
    let installer = MacosPackageInstaller(ops: ops)

    let result = installer.install(packagePath: dmgPath, kind: "macos_dmg")
    XCTAssertEqual(result, .failure(.invalidReference))
    XCTAssertEqual(ops.unmountedURLs, [ops.mountPointURL])
    XCTAssertTrue(ops.openedInFinder.isEmpty)
    XCTAssertTrue(ops.launchedScripts.isEmpty)
  }

  func testMismatchedHelperCertUnmountsAndNeverOpensFinder() {
    let ops = makeConfiguredOps(currentCert: validCert, appCert: validCert, helperCert: otherCert)
    let installer = MacosPackageInstaller(ops: ops)

    let result = installer.install(packagePath: dmgPath, kind: "macos_dmg")
    XCTAssertEqual(result, .failure(.invalidReference))
    XCTAssertEqual(ops.unmountedURLs, [ops.mountPointURL])
    XCTAssertTrue(ops.openedInFinder.isEmpty)
    XCTAssertTrue(ops.launchedScripts.isEmpty)
  }

  func testMissingCertOnCurrentAppOrCandidateUnmountsAndNeverOpensFinder() {
    let cases: [(String, String?, String?, String?)] = [
      ("missing current app cert", nil, validCert, validCert),
      ("missing candidate app cert", validCert, nil, validCert),
      ("missing candidate helper cert", validCert, validCert, nil),
    ]

    for (label, current, app, helper) in cases {
      let ops = makeConfiguredOps(currentCert: current, appCert: app, helperCert: helper)
      let installer = MacosPackageInstaller(ops: ops)

      let result = installer.install(packagePath: dmgPath, kind: "macos_dmg")
      XCTAssertEqual(result, .failure(.invalidReference), label)
      XCTAssertEqual(ops.unmountedURLs, [ops.mountPointURL], label)
      XCTAssertTrue(ops.openedInFinder.isEmpty, label)
      XCTAssertTrue(ops.launchedScripts.isEmpty, label)
    }
  }

  func testUnwritableTargetWithValidCertsUnmountsAndOpensFinderFallback() throws {
    let ops = makeConfiguredOps(currentCert: validCert, appCert: validCert, helperCert: validCert, writable: false)
    let installer = MacosPackageInstaller(ops: ops)

    let result = installer.install(packagePath: dmgPath, kind: "macos_dmg")
    XCTAssertEqual(result, .success(.fallbackOpened(hint: MacosPackageInstaller.fallbackHint)))
    XCTAssertEqual(ops.unmountedURLs, [ops.mountPointURL])
    XCTAssertEqual(ops.openedInFinder, [URL(fileURLWithPath: dmgPath)])
    XCTAssertTrue(ops.launchedScripts.isEmpty)

    let unmountIndex = try XCTUnwrap(ops.events.firstIndex(of: "unmountDMG"))
    let openIndex = try XCTUnwrap(ops.events.firstIndex(of: "openInFinder"))
    XCTAssertLessThan(unmountIndex, openIndex, "DMG must be unmounted before opening in Finder")

    let payload = try XCTUnwrap(try result.get().jsonPayload)
    let decoded = try XCTUnwrap(JSONSerialization.jsonObject(with: payload) as? [String: Any])
    XCTAssertEqual(decoded["status"] as? String, "fallback_opened")
    XCTAssertEqual(decoded["hint"] as? String, MacosPackageInstaller.fallbackHint)
  }

  func testGeneratedSwapScriptSwapsBundlesAndCleansUp() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("keeva-swap-ok-\(UUID().uuidString)", isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }

    // Use a directory name containing a space and single quote to prove shellSingleQuote safety.
    let appsDir = root.appendingPathComponent("Test 'Apps'", isDirectory: true)
    let sourceDir = root.appendingPathComponent("Mounted 'DMG'", isDirectory: true)
    let targetApp = appsDir.appendingPathComponent("Keeva.app", isDirectory: true)
    let sourceApp = sourceDir.appendingPathComponent("Keeva.app", isDirectory: true)
    let stagingApp = appsDir.appendingPathComponent(".Keeva.app.staging-1", isDirectory: true)
    let backupApp = appsDir.appendingPathComponent(".Keeva.app.backup-1", isDirectory: true)
    let scriptURL = root.appendingPathComponent("swap.sh")

    try fm.createDirectory(at: targetApp.appendingPathComponent("Contents"), withIntermediateDirectories: true)
    try fm.createDirectory(at: sourceApp.appendingPathComponent("Contents"), withIntermediateDirectories: true)
    try Data("old-version".utf8).write(to: targetApp.appendingPathComponent("Contents/version.txt"))
    try Data("new-version".utf8).write(to: sourceApp.appendingPathComponent("Contents/version.txt"))

    let exitedPID = try spawnAndWaitForExitedPID()
    let script = MacosPackageInstaller.buildSwapScript(
      pid: exitedPID,
      sourceAppURL: sourceApp,
      targetAppURL: targetApp,
      stagingURL: stagingApp,
      backupURL: backupApp,
      mountPointURL: nil,
      scriptURL: scriptURL,
      relaunchAfterSwap: false
    )
    try Data(script.utf8).write(to: scriptURL)
    try fm.setAttributes([.posixPermissions: NSNumber(value: 0o700)], ofItemAtPath: scriptURL.path)

    let status = try runShellScript(scriptURL)
    XCTAssertEqual(status, 0)
    let updated = try String(contentsOf: targetApp.appendingPathComponent("Contents/version.txt"), encoding: .utf8)
    XCTAssertEqual(updated, "new-version")
    XCTAssertFalse(fm.fileExists(atPath: stagingApp.path))
    XCTAssertFalse(fm.fileExists(atPath: backupApp.path))
    XCTAssertFalse(fm.fileExists(atPath: scriptURL.path))
  }

  func testGeneratedSwapScriptRollsBackWhenSwapMoveFails() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("keeva-swap-rollback-\(UUID().uuidString)", isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }

    let appsDir = root.appendingPathComponent("Apps", isDirectory: true)
    let sourceDir = root.appendingPathComponent("Mount", isDirectory: true)
    let targetApp = appsDir.appendingPathComponent("Keeva.app", isDirectory: true)
    let sourceApp = sourceDir.appendingPathComponent("Keeva.app", isDirectory: true)
    let stagingApp = appsDir.appendingPathComponent(".Keeva.app.staging-2", isDirectory: true)
    let backupApp = appsDir.appendingPathComponent(".Keeva.app.backup-2", isDirectory: true)
    let scriptURL = root.appendingPathComponent("swap-rollback.sh")
    let fakeMVURL = root.appendingPathComponent("fake-mv.sh")

    try fm.createDirectory(at: targetApp.appendingPathComponent("Contents"), withIntermediateDirectories: true)
    try fm.createDirectory(at: sourceApp.appendingPathComponent("Contents"), withIntermediateDirectories: true)
    try Data("original-version".utf8).write(to: targetApp.appendingPathComponent("Contents/version.txt"))
    try Data("broken-new-version".utf8).write(to: sourceApp.appendingPathComponent("Contents/version.txt"))

    // Succeed on DST->BACKUP and rollback BACKUP->DST, fail only on STAGING->DST.
    let fakeMV = """
    #!/bin/sh
    if [ "$1" = \(MacosPackageInstaller.shellSingleQuote(stagingApp.path)) ] && [ "$2" = \(MacosPackageInstaller.shellSingleQuote(targetApp.path)) ]; then
      exit 1
    fi
    exec /bin/mv "$@"
    """
    try Data(fakeMV.utf8).write(to: fakeMVURL)
    try fm.setAttributes([.posixPermissions: NSNumber(value: 0o700)], ofItemAtPath: fakeMVURL.path)

    let exitedPID = try spawnAndWaitForExitedPID()
    let script = MacosPackageInstaller.buildSwapScript(
      pid: exitedPID,
      sourceAppURL: sourceApp,
      targetAppURL: targetApp,
      stagingURL: stagingApp,
      backupURL: backupApp,
      mountPointURL: nil,
      scriptURL: scriptURL,
      relaunchAfterSwap: false,
      moveExecutable: fakeMVURL.path
    )
    try Data(script.utf8).write(to: scriptURL)
    try fm.setAttributes([.posixPermissions: NSNumber(value: 0o700)], ofItemAtPath: scriptURL.path)

    let status = try runShellScript(scriptURL)
    XCTAssertEqual(status, 1)
    let restored = try String(contentsOf: targetApp.appendingPathComponent("Contents/version.txt"), encoding: .utf8)
    XCTAssertEqual(restored, "original-version")
    XCTAssertFalse(fm.fileExists(atPath: stagingApp.path))
    XCTAssertFalse(fm.fileExists(atPath: backupApp.path))
    XCTAssertFalse(fm.fileExists(atPath: scriptURL.path))
  }

  private func spawnAndWaitForExitedPID() throws -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/true")
    try process.run()
    let pid = process.processIdentifier
    process.waitUntilExit()
    return pid
  }

  private func runShellScript(_ scriptURL: URL) throws -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = [scriptURL.path]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    return process.terminationStatus
  }
}
