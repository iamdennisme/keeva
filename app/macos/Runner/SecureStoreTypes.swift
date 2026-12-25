import CryptoKit
import Darwin
import Foundation
import LocalAuthentication
import Security

enum KeychainBackendResult<T> {
  case success(T)
  case missingEntitlement
  case failure(SecureStore.Failure)
}

protocol KeychainBackend {
  func put(
    service: String,
    account: String,
    data: Data,
    policy: SecureStore.Policy,
    context: BiometricAuthContext?
  ) -> KeychainBackendResult<Void>

  func get(
    service: String,
    account: String,
    interactive: Bool,
    prompt: String,
    context: BiometricAuthContext?
  ) -> KeychainBackendResult<Data>

  func delete(service: String, account: String) -> KeychainBackendResult<Void>

  func list(service: String) -> KeychainBackendResult<[String]>
}

struct SystemKeychainOps {
  var add: (CFDictionary) -> OSStatus = { SecItemAdd($0, nil) }
  var copyMatching: (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus = {
    SecItemCopyMatching($0, $1)
  }
  var delete: (CFDictionary) -> OSStatus = { SecItemDelete($0) }
}

/// Thin macOS Data Protection Keychain backend storing only the opaque DEK bytes.
final class DataProtectionKeychainBackend: KeychainBackend {
  private static let dataProtectionEntitlementKeys = [
    "keychain-access-groups",
    "com.apple.application-identifier",
    "com.apple.security.application-groups",
  ]

  private let ops: SystemKeychainOps
  private let entitled: Bool

  convenience init() {
    self.init(
      ops: SystemKeychainOps(),
      entitled: Self.processHasDataProtectionEntitlement()
    )
  }

  init(ops: SystemKeychainOps, entitled: Bool = true) {
    self.ops = ops
    self.entitled = entitled
  }

  static func processHasDataProtectionEntitlement() -> Bool {
    guard let task = SecTaskCreateFromSelf(nil) else { return false }
    for key in dataProtectionEntitlementKeys {
      guard let value = SecTaskCopyValueForEntitlement(task, key as CFString, nil) else {
        continue
      }
      if hasNonEmptyEntitlementValue(value) {
        return true
      }
    }
    return false
  }

  private static func hasNonEmptyEntitlementValue(_ value: CFTypeRef) -> Bool {
    let typeID = CFGetTypeID(value)
    if typeID == CFStringGetTypeID(), let string = value as? String {
      return !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    if typeID == CFArrayGetTypeID(), let array = value as? [Any] {
      return array.contains { element in
        guard let string = element as? String else { return false }
        return !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      }
    }
    return false
  }

  static func makeAddQuery(
    service: String,
    account: String,
    data: Data,
    policy: SecureStore.Policy,
    context: LAContext?
  ) throws -> [String: Any] {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecUseDataProtectionKeychain as String: true,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecValueData as String: data,
    ]
    switch policy {
    case .biometricProtected:
      var cfError: Unmanaged<CFError>?
      guard let accessControl = SecAccessControlCreateWithFlags(
        kCFAllocatorDefault,
        kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
        SecAccessControlCreateFlags.biometryCurrentSet,
        &cfError
      ) else {
        let nsError = cfError?.takeRetainedValue() as Error? as NSError?
        let detail = nsError.flatMap { PlatformSystemErrorDetail.fromNSError($0) }
        throw SecureStore.Failure(.unavailable, systemError: detail)
      }
      query[kSecAttrAccessControl as String] = accessControl
      if let context {
        query[kSecUseAuthenticationContext as String] = context
      }
    case .deviceUnlocked:
      query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    }
    return query
  }

  static func makeCopyQuery(
    service: String,
    account: String,
    context: LAContext?
  ) -> [String: Any] {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecUseDataProtectionKeychain as String: true,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    if let context {
      query[kSecUseAuthenticationContext as String] = context
    }
    return query
  }

  static func makeDeleteQuery(service: String, account: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecUseDataProtectionKeychain as String: true,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
  }

  static func makeListQuery(service: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecUseDataProtectionKeychain as String: true,
      kSecAttrService as String: service,
      kSecReturnAttributes as String: true,
      kSecMatchLimit as String: kSecMatchLimitAll,
    ]
  }

  func put(
    service: String,
    account: String,
    data: Data,
    policy: SecureStore.Policy,
    context: BiometricAuthContext?
  ) -> KeychainBackendResult<Void> {
    guard entitled else { return .missingEntitlement }
    let query: [String: Any]
    do {
      query = try Self.makeAddQuery(
        service: service,
        account: account,
        data: data,
        policy: policy,
        context: context?.nativeContext
      )
    } catch let failure as SecureStore.Failure {
      return .failure(failure)
    } catch {
      return .failure(.unavailable)
    }

    var status = ops.add(query as CFDictionary)
    if status == errSecDuplicateItem {
      let deleteStatus = ops.delete(Self.makeDeleteQuery(service: service, account: account) as CFDictionary)
      if deleteStatus != errSecSuccess && deleteStatus != errSecItemNotFound {
        return Self.mapVoidStatus(deleteStatus)
      }
      status = ops.add(query as CFDictionary)
    }
    return Self.mapVoidStatus(status)
  }

  func get(
    service: String,
    account: String,
    interactive: Bool,
    prompt: String,
    context: BiometricAuthContext?
  ) -> KeychainBackendResult<Data> {
    guard entitled else { return .missingEntitlement }
    let laContext = context?.nativeContext
    if let laContext {
      laContext.interactionNotAllowed = !interactive
      if interactive {
        laContext.localizedReason = prompt
      }
    }
    let query = Self.makeCopyQuery(
      service: service,
      account: account,
      context: laContext
    )
    var item: CFTypeRef?
    let status = ops.copyMatching(query as CFDictionary, &item)
    if status == errSecMissingEntitlement {
      return .missingEntitlement
    }
    guard status == errSecSuccess else {
      return .failure(SecureStore.Failure(status))
    }
    guard let data = item as? Data, !data.isEmpty else {
      NSLog("SecureStore keychain get returned unexpected or empty payload")
      return .failure(.failed)
    }
    return .success(data.withUnsafeBytes { Data($0) })
  }

  func delete(service: String, account: String) -> KeychainBackendResult<Void> {
    guard entitled else { return .missingEntitlement }
    let status = ops.delete(Self.makeDeleteQuery(service: service, account: account) as CFDictionary)
    if status == errSecItemNotFound {
      return .success(())
    }
    return Self.mapVoidStatus(status)
  }

  func list(service: String) -> KeychainBackendResult<[String]> {
    guard entitled else { return .missingEntitlement }
    var item: CFTypeRef?
    let status = ops.copyMatching(Self.makeListQuery(service: service) as CFDictionary, &item)
    if status == errSecMissingEntitlement {
      return .missingEntitlement
    }
    if status == errSecItemNotFound {
      return .success([])
    }
    guard status == errSecSuccess else {
      return .failure(SecureStore.Failure(status))
    }
    guard let entries = item as? [[String: Any]] else {
      NSLog("SecureStore keychain list skipped unexpected attribute container")
      return .success([])
    }
    var accounts = Set<String>()
    for entry in entries {
      guard let account = entry[kSecAttrAccount as String] as? String, !account.isEmpty else {
        NSLog("SecureStore keychain list skipped item with missing or empty account attribute")
        continue
      }
      accounts.insert(account)
    }
    return .success(accounts.sorted())
  }

  private static func mapVoidStatus(_ status: OSStatus) -> KeychainBackendResult<Void> {
    if status == errSecSuccess { return .success(()) }
    if status == errSecMissingEntitlement { return .missingEntitlement }
    return .failure(SecureStore.Failure(status))
  }
}

/// Standard macOS Login Keychain backend (without `kSecUseDataProtectionKeychain`) used as the
/// non-plaintext fallback for `.deviceUnlocked` DEKs in Release builds lacking DPK entitlements.
final class FileBasedKeychainBackend: KeychainBackend {
  private let ops: SystemKeychainOps

  init(ops: SystemKeychainOps = SystemKeychainOps()) {
    self.ops = ops
  }

  static func makeAddQuery(
    service: String,
    account: String,
    data: Data
  ) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecValueData as String: data,
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
  }

  static func makeCopyQuery(service: String, account: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
  }

  static func makeDeleteQuery(service: String, account: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
  }

  static func makeListQuery(service: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecReturnAttributes as String: true,
      kSecMatchLimit as String: kSecMatchLimitAll,
    ]
  }

  func put(
    service: String,
    account: String,
    data: Data,
    policy: SecureStore.Policy,
    context: BiometricAuthContext?
  ) -> KeychainBackendResult<Void> {
    guard policy == .deviceUnlocked else {
      return .failure(.unavailable)
    }
    let query = Self.makeAddQuery(service: service, account: account, data: data)
    var status = ops.add(query as CFDictionary)
    if status == errSecDuplicateItem {
      let deleteStatus = ops.delete(Self.makeDeleteQuery(service: service, account: account) as CFDictionary)
      if deleteStatus != errSecSuccess && deleteStatus != errSecItemNotFound {
        return .failure(SecureStore.Failure(deleteStatus))
      }
      status = ops.add(query as CFDictionary)
    }
    return status == errSecSuccess ? .success(()) : .failure(SecureStore.Failure(status))
  }

  func get(
    service: String,
    account: String,
    interactive: Bool,
    prompt: String,
    context: BiometricAuthContext?
  ) -> KeychainBackendResult<Data> {
    let query = Self.makeCopyQuery(service: service, account: account)
    var item: CFTypeRef?
    let status = ops.copyMatching(query as CFDictionary, &item)
    guard status == errSecSuccess else {
      return .failure(SecureStore.Failure(status))
    }
    guard let data = item as? Data, !data.isEmpty else {
      NSLog("SecureStore login keychain get returned unexpected or empty payload")
      return .failure(.failed)
    }
    return .success(data.withUnsafeBytes { Data($0) })
  }

  func delete(service: String, account: String) -> KeychainBackendResult<Void> {
    let status = ops.delete(Self.makeDeleteQuery(service: service, account: account) as CFDictionary)
    if status == errSecSuccess || status == errSecItemNotFound {
      return .success(())
    }
    return .failure(SecureStore.Failure(status))
  }

  func list(service: String) -> KeychainBackendResult<[String]> {
    var item: CFTypeRef?
    let status = ops.copyMatching(Self.makeListQuery(service: service) as CFDictionary, &item)
    if status == errSecItemNotFound {
      return .success([])
    }
    guard status == errSecSuccess else {
      return .failure(SecureStore.Failure(status))
    }
    guard let entries = item as? [[String: Any]] else {
      NSLog("SecureStore login keychain list skipped unexpected attribute container")
      return .success([])
    }
    var accounts = Set<String>()
    for entry in entries {
      guard let account = entry[kSecAttrAccount as String] as? String, !account.isEmpty else {
        NSLog("SecureStore login keychain list skipped item with missing or empty account attribute")
        continue
      }
      accounts.insert(account)
    }
    return .success(accounts.sorted())
  }
}

/// Process-scoped RAM storage for biometric-protected DEKs when Keychain entitlements are unavailable.
final class InMemoryBiometricStorage {
  struct Entry {
    var domainState: Data
    var data: Data
  }

  static let shared = InMemoryBiometricStorage()

  private let lock = NSLock()
  private var entries: [String: [String: Entry]] = [:]

  init() {}

  func get(service: String, account: String) -> Entry? {
    lock.withLock {
      guard let entry = entries[service]?[account] else { return nil }
      return Entry(
        domainState: entry.domainState.withUnsafeBytes { Data($0) },
        data: entry.data.withUnsafeBytes { Data($0) }
      )
    }
  }

  func contains(service: String, account: String) -> Bool {
    lock.withLock { entries[service]?[account] != nil }
  }

  func set(_ data: Data, domainState: Data, service: String, account: String) {
    let copiedData = data.withUnsafeBytes { Data($0) }
    let copiedDomain = domainState.withUnsafeBytes { Data($0) }
    lock.withLock {
      var bucket = entries[service] ?? [:]
      if var existing = bucket.removeValue(forKey: account) {
        existing.data.resetBytes(in: existing.data.indices)
        existing.domainState.resetBytes(in: existing.domainState.indices)
      }
      bucket[account] = Entry(domainState: copiedDomain, data: copiedData)
      entries[service] = bucket
    }
  }

  func delete(service: String, account: String) {
    lock.withLock {
      guard var bucket = entries[service] else { return }
      if var existing = bucket.removeValue(forKey: account) {
        existing.data.resetBytes(in: existing.data.indices)
        existing.domainState.resetBytes(in: existing.domainState.indices)
      }
      if bucket.isEmpty {
        entries.removeValue(forKey: service)
      } else {
        entries[service] = bucket
      }
    }
  }

  func list(service: String) -> [String] {
    lock.withLock {
      guard let bucket = entries[service] else { return [] }
      return bucket.keys.sorted()
    }
  }

  func clearAll() {
    lock.withLock {
      for service in Array(entries.keys) {
        guard var bucket = entries.removeValue(forKey: service) else { continue }
        for account in Array(bucket.keys) {
          if var entry = bucket.removeValue(forKey: account) {
            entry.data.resetBytes(in: entry.data.indices)
            entry.domainState.resetBytes(in: entry.domainState.indices)
          }
        }
      }
    }
  }
}

protocol BiometricAuthContext: AnyObject {
  var interactionNotAllowed: Bool { get set }
  var evaluatedPolicyDomainState: Data? { get }
  var biometryType: LABiometryType { get }
  var nativeContext: LAContext? { get }
  func canEvaluateBiometrics() throws
  func evaluateBiometrics(localizedReason: String) async throws -> Bool
  func invalidate()
}

extension BiometricAuthContext {
  var nativeContext: LAContext? { nil }
}

final class LABiometricAuthContext: BiometricAuthContext {
  private let context: LAContext

  init(context: LAContext = LAContext()) {
    self.context = context
  }

  var interactionNotAllowed: Bool {
    get { context.interactionNotAllowed }
    set { context.interactionNotAllowed = newValue }
  }

  var evaluatedPolicyDomainState: Data? {
    context.domainState.biometry.stateHash
  }

  var biometryType: LABiometryType {
    context.biometryType
  }

  var nativeContext: LAContext? {
    context
  }

  func canEvaluateBiometrics() throws {
    var authError: NSError?
    guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &authError) else {
      let detail: PlatformSystemErrorDetail?
      if let laError = authError as? LAError {
        detail = Int32(exactly: laError.errorCode).map {
          PlatformSystemErrorDetail(domain: .localAuthentication, code: $0)
        }
      } else {
        detail = authError.flatMap { PlatformSystemErrorDetail.fromNSError($0) }
      }
      throw SecureStore.Failure(.unavailable, systemError: detail)
    }
  }

  func evaluateBiometrics(localizedReason: String) async throws -> Bool {
    try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: localizedReason)
  }

  func invalidate() {
    context.invalidate()
  }
}

/// Simple POSIX-safe raw-key file store used only when Data Protection Keychain returns -34018.
/// Stores opaque DEK bytes (already protecting Rust's KVSE\x01 AES-256-GCM envelope) with 0700/0600 modes.
final class RawKeyFileStore {
  private struct StoredRecord: Codable {
    let account: String
    let dek: String
  }

  private static let fileExtension = ".key"
  private static let maxRecordBytes = 128 * 1024

  private let baseDirectoryURL: URL
  private let serviceDirectoryURL: URL
  private let lock = NSLock()

  init(
    service: String,
    baseDirectoryURL: URL = RawKeyFileStore.defaultBaseDirectoryURL()
  ) {
    self.baseDirectoryURL = baseDirectoryURL
    self.serviceDirectoryURL = baseDirectoryURL.appendingPathComponent(
      Self.sha256Hex(service),
      isDirectory: true
    )
  }

  static func defaultBaseDirectoryURL() -> URL {
    let support = (try? FileManager.default.url(
      for: .applicationSupportDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: false
    )) ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
      .appendingPathComponent("Library", isDirectory: true)
      .appendingPathComponent("Application Support", isDirectory: true)
    return support
      .appendingPathComponent("keeva", isDirectory: true)
      .appendingPathComponent("secure_store", isDirectory: true)
  }

  func write(account: String, data: Data) throws {
    guard !account.isEmpty, !data.isEmpty, data.count <= SecureStore.maxKeyBytes else {
      throw SecureStore.Failure.failed
    }
    let record = StoredRecord(account: account, dek: data.base64EncodedString())
    var encoded = try JSONEncoder().encode(record)
    defer { encoded.resetBytes(in: encoded.indices) }
    guard encoded.count <= Self.maxRecordBytes else {
      throw SecureStore.Failure.failed
    }
    try lock.withLock {
      let dirFD = try ensureServiceDirectoryFD()
      defer { Darwin.close(dirFD) }
      try writeFileAtomically(encoded, named: Self.filename(for: account), in: dirFD)
    }
  }

  func read(account: String) throws -> Data? {
    guard !account.isEmpty else { return nil }
    return try lock.withLock {
      guard let dirFD = try openExistingServiceDirectoryFD() else { return nil }
      defer { Darwin.close(dirFD) }
      let name = Self.filename(for: account)
      guard var raw = try readRegularFile(named: name, in: dirFD, maxBytes: Self.maxRecordBytes) else {
        return nil
      }
      defer { raw.resetBytes(in: raw.indices) }
      guard let record = Self.decodeRecord(raw, expectedFilename: name),
            record.account == account,
            let dek = Data(base64Encoded: record.dek),
            !dek.isEmpty,
            dek.count <= SecureStore.maxKeyBytes else {
        NSLog("SecureStore fallback skipped corrupt key record for %@", name)
        throw SecureStore.Failure.unavailable
      }
      return dek
    }
  }

  func delete(account: String) throws {
    guard !account.isEmpty else { return }
    try lock.withLock {
      guard let dirFD = try openExistingServiceDirectoryFD() else { return }
      defer { Darwin.close(dirFD) }
      let status = unlinkat(dirFD, Self.filename(for: account), 0)
      if status != 0 && errno != ENOENT {
        throw SecureStore.Failure.failed
      }
    }
  }

  func list() throws -> [String] {
    try lock.withLock {
      guard let dirFD = try openExistingServiceDirectoryFD() else { return [] }
      defer { Darwin.close(dirFD) }
      let dupFD = dup(dirFD)
      guard dupFD >= 0 else { throw SecureStore.Failure.failed }
      guard let dir = fdopendir(dupFD) else {
        Darwin.close(dupFD)
        throw SecureStore.Failure.failed
      }
      defer { closedir(dir) }

      var accounts = Set<String>()
      while let entry = readdir(dir) {
        let name = withUnsafePointer(to: entry.pointee.d_name) { ptr in
          ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) {
            String(cString: $0)
          }
        }
        guard name.hasSuffix(Self.fileExtension), !name.hasPrefix(".") else { continue }
        guard var raw = try? readRegularFile(named: name, in: dirFD, maxBytes: Self.maxRecordBytes) else {
          NSLog("SecureStore fallback list skipped unreadable file %@", name)
          continue
        }
        defer { raw.resetBytes(in: raw.indices) }
        guard let record = Self.decodeRecord(raw, expectedFilename: name) else {
          NSLog("SecureStore fallback list skipped corrupt file %@", name)
          continue
        }
        accounts.insert(record.account)
      }
      return accounts.sorted()
    }
  }

  private static func decodeRecord(_ data: Data, expectedFilename: String) -> StoredRecord? {
    guard let record = try? JSONDecoder().decode(StoredRecord.self, from: data),
          !record.account.isEmpty,
          filename(for: record.account) == expectedFilename,
          let dek = Data(base64Encoded: record.dek),
          !dek.isEmpty,
          dek.count <= SecureStore.maxKeyBytes else {
      return nil
    }
    return record
  }

  private func ensureServiceDirectoryFD() throws -> Int32 {
    try ensureDirectory(baseDirectoryURL)
    try ensureDirectory(serviceDirectoryURL)
    guard let fd = try openExistingServiceDirectoryFD() else {
      throw SecureStore.Failure.failed
    }
    return fd
  }

  private func ensureDirectory(_ url: URL) throws {
    let parent = url.deletingLastPathComponent()
    if !FileManager.default.fileExists(atPath: parent.path) {
      do {
        try FileManager.default.createDirectory(
          at: parent,
          withIntermediateDirectories: true,
          attributes: [.posixPermissions: 0o700]
        )
      } catch {
        throw SecureStore.Failure.failed
      }
    }
    let created = url.withUnsafeFileSystemRepresentation { path -> Int32 in
      guard let path else {
        errno = EINVAL
        return -1
      }
      return mkdir(path, 0o700)
    }
    if created != 0 && errno != EEXIST {
      throw SecureStore.Failure.failed
    }
  }

  private func openExistingServiceDirectoryFD() throws -> Int32? {
    let fd = serviceDirectoryURL.withUnsafeFileSystemRepresentation { path -> Int32 in
      guard let path else {
        errno = EINVAL
        return -1
      }
      return Darwin.open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    }
    if fd < 0 {
      if errno == ENOENT { return nil }
      throw SecureStore.Failure.failed
    }
    var info = stat()
    guard fstat(fd, &info) == 0,
          (info.st_mode & S_IFMT) == S_IFDIR,
          info.st_uid == geteuid() else {
      Darwin.close(fd)
      throw SecureStore.Failure.failed
    }
    if (info.st_mode & 0o777) != 0o700 {
      guard fchmod(fd, 0o700) == 0 else {
        Darwin.close(fd)
        throw SecureStore.Failure.failed
      }
    }
    return fd
  }

  private func readRegularFile(named name: String, in dirFD: Int32, maxBytes: Int) throws -> Data? {
    let fd = openat(dirFD, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
    if fd < 0 {
      if errno == ENOENT { return nil }
      throw SecureStore.Failure.failed
    }
    defer { Darwin.close(fd) }
    var info = stat()
    guard fstat(fd, &info) == 0,
          (info.st_mode & S_IFMT) == S_IFREG,
          info.st_size >= 0,
          info.st_size <= maxBytes else {
      throw SecureStore.Failure.unavailable
    }
    var data = Data()
    data.reserveCapacity(Int(info.st_size))
    var buffer = [UInt8](repeating: 0, count: 4096)
    defer {
      buffer.withUnsafeMutableBytes { ptr in
        if let base = ptr.baseAddress {
          _ = Darwin.memset_s(base, ptr.count, 0, ptr.count)
        }
      }
    }
    while true {
      let remaining = maxBytes - data.count
      let limit = min(buffer.count, remaining + 1)
      let count = Darwin.read(fd, &buffer, limit)
      if count < 0 {
        if errno == EINTR { continue }
        throw SecureStore.Failure.failed
      }
      if count == 0 { break }
      guard count <= remaining else { throw SecureStore.Failure.unavailable }
      data.append(contentsOf: buffer.prefix(count))
    }
    return data
  }

  private func writeFileAtomically(_ bytes: Data, named target: String, in dirFD: Int32) throws {
    let temp = ".\(target).\(UUID().uuidString).tmp"
    let fd = openat(dirFD, temp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard fd >= 0 else { throw SecureStore.Failure.failed }
    var moved = false
    var closed = false
    defer {
      if !closed { _ = Darwin.close(fd) }
      if !moved { _ = unlinkat(dirFD, temp, 0) }
    }
    try Self.writeAll(bytes, to: fd)
    guard fchmod(fd, 0o600) == 0 else { throw SecureStore.Failure.failed }
    try Self.syncFD(fd)
    guard Darwin.close(fd) == 0 else { throw SecureStore.Failure.failed }
    closed = true
    guard renameat(dirFD, temp, dirFD, target) == 0 else { throw SecureStore.Failure.failed }
    moved = true
    try Self.syncFD(dirFD)
  }

  private static func writeAll(_ bytes: Data, to fd: Int32) throws {
    try bytes.withUnsafeBytes { raw in
      guard let base = raw.baseAddress else { return }
      var offset = 0
      while offset < raw.count {
        let written = Darwin.write(fd, base.advanced(by: offset), raw.count - offset)
        if written < 0 {
          if errno == EINTR { continue }
          throw SecureStore.Failure.failed
        }
        guard written > 0 else { throw SecureStore.Failure.failed }
        offset += written
      }
    }
  }

  private static func syncFD(_ fd: Int32) throws {
    if fcntl(fd, F_FULLFSYNC, 0) == 0 { return }
    guard errno == ENOTSUP else { throw SecureStore.Failure.failed }
    guard fsync(fd) == 0 else { throw SecureStore.Failure.failed }
  }

  static func filename(for account: String) -> String {
    sha256Hex(account) + fileExtension
  }

  static func sha256Hex(_ input: String) -> String {
    SHA256.hash(data: Data(input.utf8))
      .map { String(format: "%02x", $0) }
      .joined()
  }
}

extension SecureStore {
  static let maxKeyBytes = 1024

  enum Policy: UInt8, Equatable {
    case biometricProtected = 0
    case deviceUnlocked = 1

    init?(name: String) {
      switch name {
      case "biometricProtected": self = .biometricProtected
      case "deviceUnlocked": self = .deviceUnlocked
      default: return nil
      }
    }
  }

  struct Failure: Error, Equatable {
    enum Kind: String, Equatable {
      case cancelled, notFound, unavailable, failed
    }

    let kind: Kind
    let systemError: PlatformSystemErrorDetail?

    var rawValue: String { kind.rawValue }
    var details: [String: Any]? { systemError?.detailsDictionary }

    static let cancelled = Failure(.cancelled)
    static let notFound = Failure(.notFound)
    static let unavailable = Failure(.unavailable)
    static let failed = Failure(.failed)

    init(_ kind: Kind, systemError: PlatformSystemErrorDetail? = nil) {
      self.kind = kind
      self.systemError = systemError
    }

    init(_ status: OSStatus) {
      let kind: Kind
      switch status {
      case errSecUserCanceled: kind = .cancelled
      case errSecItemNotFound: kind = .notFound
      case errSecNotAvailable, errSecInteractionNotAllowed, errSecMissingEntitlement,
           errSecUnimplemented, errSecNoAccessForItem: kind = .unavailable
      default: kind = .failed
      }
      self.kind = kind
      self.systemError = PlatformSystemErrorDetail(domain: .osStatus, code: status)
    }

    init(laError: LAError) {
      let kind: Kind
      switch laError.code {
      case .userCancel, .appCancel, .systemCancel, .userFallback: kind = .cancelled
      case .biometryNotAvailable, .biometryNotEnrolled, .biometryLockout,
           .biometryDisconnected, .biometryNotPaired,
           .passcodeNotSet, .notInteractive: kind = .unavailable
      default: kind = .failed
      }
      self.kind = kind
      self.systemError = Int32(exactly: laError.errorCode).map {
        PlatformSystemErrorDetail(domain: .localAuthentication, code: $0)
      }
    }
  }
}
