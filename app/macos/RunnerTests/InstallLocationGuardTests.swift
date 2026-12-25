import XCTest

final class InstallLocationGuardTests: XCTestCase {
  func testCanonicalApplicationsPathAllowedInRelease() {
    XCTAssertEqual(
      InstallLocationPolicy.evaluate(
        bundlePath: "/Applications/Keeva.app",
        isDebugBuild: false,
        isRunningTests: false
      ),
      .allow
    )
    XCTAssertEqual(
      InstallLocationPolicy.evaluate(
        bundlePath: "/Applications/Keeva.app/",
        isDebugBuild: false,
        isRunningTests: false
      ),
      .allow
    )
  }

  func testNonCanonicalPathsRejectedInRelease() {
    let rejected = [
      "/Volumes/Keeva/Keeva.app",
      "/private/var/folders/xx/T/AppTranslocation/ABCD/d/Keeva.app",
      "/Users/synthetic/Applications/Keeva.app",
      "/Users/synthetic/Downloads/Keeva.app",
      "/Users/synthetic/Desktop/Keeva.app",
      "/Applications/Subdir/Keeva.app",
      "/Applications/Keeva-Old.app",
    ]
    for path in rejected {
      XCTAssertEqual(
        InstallLocationPolicy.evaluate(
          bundlePath: path,
          isDebugBuild: false,
          isRunningTests: false
        ),
        .requireMoveToApplications,
        "Expected release rejection for \(path)"
      )
    }
  }

  func testDebugAndTestsBypassCanonicalLocationCheck() {
    XCTAssertEqual(
      InstallLocationPolicy.evaluate(
        bundlePath: "/tmp/build/Keeva.app",
        isDebugBuild: true,
        isRunningTests: false
      ),
      .allow
    )
    XCTAssertEqual(
      InstallLocationPolicy.evaluate(
        bundlePath: "/tmp/build/Keeva.app",
        isDebugBuild: false,
        isRunningTests: true
      ),
      .allow
    )
  }
}
