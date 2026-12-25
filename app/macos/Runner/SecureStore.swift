import Foundation
import LocalAuthentication
import Security

/// Thin DEK store backed by Data Protection Keychain.
/// On -34018: Release uses Login Keychain + RAM biometric storage; Debug allows raw key files.
final class SecureStore {
  static var defaultAllowPlaintextFileFallback: Bool {
    #if DEBUG
    return true
    #else
    return false
    #endif
  }

  private let service: String
  private let backend: KeychainBackend
  private let fallbackBackend: KeychainBackend
  private let allowPlaintextFileFallback: Bool
  private let fileStore: RawKeyFileStore
  private let biometricStorage: InMemoryBiometricStorage
  private let makeContext: () -> BiometricAuthContext
  private let lock = NSLock()
  private var contexts: [ObjectIdentifier: BiometricAuthContext] = [:]
  private var authGeneration: UInt64 = 0
  private var closing = false
  private var dpkUnavailable = false

  init(
    service: String,
    makeContext: @escaping () -> BiometricAuthContext = { LABiometricAuthContext() },
    backend: KeychainBackend = DataProtectionKeychainBackend(),
    fallbackBackend: KeychainBackend = FileBasedKeychainBackend(),
    storageDirectory: URL = RawKeyFileStore.defaultBaseDirectoryURL(),
    biometricStorage: InMemoryBiometricStorage = .shared,
    allowPlaintextFileFallback: Bool = SecureStore.defaultAllowPlaintextFileFallback
  ) {
    self.service = service
    self.makeContext = makeContext
    self.backend = backend
    self.fallbackBackend = fallbackBackend
    self.allowPlaintextFileFallback = allowPlaintextFileFallback
    self.biometricStorage = biometricStorage
    self.fileStore = RawKeyFileStore(
      service: service,
      baseDirectoryURL: storageDirectory
    )
  }

  func currentAuthGeneration() -> UInt64 {
    lock.withLock { authGeneration }
  }

  private func isDPKUnavailable() -> Bool {
    lock.withLock { dpkUnavailable }
  }

  private func markDPKUnavailable() {
    lock.withLock { dpkUnavailable = true }
  }

  func cancelAuthentication(closingStore: Bool = false) {
    lock.lock()
    authGeneration &+= 1
    if closingStore { closing = true }
    let pending = Array(contexts.values)
    contexts.removeAll()
    lock.unlock()
    for context in pending { context.invalidate() }
  }

  private func withContext<T>(
    expectedGeneration: UInt64? = nil,
    _ operation: (BiometricAuthContext) async throws -> T
  ) async throws -> T {
    let context = makeContext()
    let id = ObjectIdentifier(context)
    try lock.withLock {
      guard !closing else { throw Failure.cancelled }
      if let expectedGeneration, authGeneration != expectedGeneration {
        throw Failure.cancelled
      }
      contexts[id] = context
    }
    defer { _ = lock.withLock { contexts.removeValue(forKey: id) } }
    context.interactionNotAllowed = true
    return try await operation(context)
  }

  private func ensureContextActive(_ context: BiometricAuthContext) throws {
    let active = lock.withLock { !closing && contexts[ObjectIdentifier(context)] != nil }
    guard active else { throw Failure.cancelled }
  }

  private func preflightBiometrics(using context: BiometricAuthContext) throws {
    do {
      try context.canEvaluateBiometrics()
    } catch let failure as Failure {
      throw failure
    } catch let error as LAError {
      let detail = Int32(exactly: error.errorCode).map {
        PlatformSystemErrorDetail(domain: .localAuthentication, code: $0)
      }
      throw Failure(.unavailable, systemError: detail)
    } catch {
      throw Failure(.unavailable, systemError: PlatformSystemErrorDetail.fromNSError(error as NSError))
    }
  }

  private func authenticateBiometrics(
    using context: BiometricAuthContext,
    prompt: String
  ) async throws -> Data {
    guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw Failure(errSecInteractionNotAllowed)
    }
    try preflightBiometrics(using: context)
    context.interactionNotAllowed = false
    do {
      guard try await context.evaluateBiometrics(localizedReason: prompt)
      else { throw Failure.failed }
    } catch let error as LAError {
      if lock.withLock({ closing || contexts[ObjectIdentifier(context)] == nil }) {
        throw Failure(.cancelled, systemError: Int32(exactly: error.errorCode).map {
          PlatformSystemErrorDetail(domain: .localAuthentication, code: $0)
        })
      }
      throw Failure(laError: error)
    } catch let failure as Failure {
      throw failure
    } catch {
      if lock.withLock({ closing || contexts[ObjectIdentifier(context)] == nil }) {
        throw Failure(.cancelled, systemError: PlatformSystemErrorDetail.fromNSError(error as NSError))
      }
      throw Failure(.failed, systemError: PlatformSystemErrorDetail.fromNSError(error as NSError))
    }
    try ensureContextActive(context)
    guard let authenticatedDomainState = context.evaluatedPolicyDomainState,
          !authenticatedDomainState.isEmpty else {
      throw Failure.unavailable
    }
    return authenticatedDomainState
  }

  func put(
    _ account: String,
    _ bytes: Data,
    policy policyName: String,
    prompt: String = "",
    authGeneration expectedGeneration: UInt64? = nil
  ) async throws {
    guard !account.isEmpty, !bytes.isEmpty, bytes.count <= Self.maxKeyBytes else {
      throw Failure.failed
    }
    guard let policy = Policy(name: policyName) else {
      throw Failure.unavailable
    }

    var secret = bytes.withUnsafeBytes { Data($0) }
    defer {
      if !secret.isEmpty { secret.resetBytes(in: secret.indices) }
    }

    switch policy {
    case .deviceUnlocked:
      let primaryResult: KeychainBackendResult<Void> = isDPKUnavailable()
        ? .missingEntitlement
        : backend.put(
          service: service,
          account: account,
          data: secret,
          policy: .deviceUnlocked,
          context: nil
        )
      switch primaryResult {
      case .success:
        biometricStorage.delete(service: service, account: account)
        try? fileStore.delete(account: account)
      case .missingEntitlement:
        markDPKUnavailable()
        if allowPlaintextFileFallback {
          try fileStore.write(account: account, data: secret)
          biometricStorage.delete(service: service, account: account)
        } else {
          switch fallbackBackend.put(
            service: service,
            account: account,
            data: secret,
            policy: .deviceUnlocked,
            context: nil
          ) {
          case .success:
            biometricStorage.delete(service: service, account: account)
            try? fileStore.delete(account: account)
          case .missingEntitlement:
            throw Failure(errSecMissingEntitlement)
          case .failure(let failure):
            throw failure
          }
        }
      case .failure(let failure):
        throw failure
      }

    case .biometricProtected:
      guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw Failure(errSecInteractionNotAllowed)
      }
      try await withContext(expectedGeneration: expectedGeneration) { context in
        let domainState = try await authenticateBiometrics(using: context, prompt: prompt)
        try ensureContextActive(context)
        let primaryResult: KeychainBackendResult<Void> = isDPKUnavailable()
          ? .missingEntitlement
          : backend.put(
            service: service,
            account: account,
            data: secret,
            policy: .biometricProtected,
            context: context
          )
        switch primaryResult {
        case .success:
          biometricStorage.delete(service: service, account: account)
          try? fileStore.delete(account: account)
        case .missingEntitlement:
          markDPKUnavailable()
          try ensureContextActive(context)
          biometricStorage.set(secret, domainState: domainState, service: service, account: account)
          try? fileStore.delete(account: account)
          if !allowPlaintextFileFallback {
            _ = fallbackBackend.delete(service: service, account: account)
          }
        case .failure(let failure):
          throw failure
        }
      }
    }
  }

  func get(
    _ account: String,
    prompt: String,
    authGeneration expectedGeneration: UInt64? = nil
  ) async throws -> Data {
    let interactive = !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    return try await withContext(expectedGeneration: expectedGeneration) { context in
      let primaryResult: KeychainBackendResult<Data> = isDPKUnavailable()
        ? .missingEntitlement
        : backend.get(
          service: service,
          account: account,
          interactive: interactive,
          prompt: prompt,
          context: context
        )
      switch primaryResult {
      case .success(let data):
        guard !data.isEmpty else { throw Failure.failed }
        return data
      case .missingEntitlement:
        markDPKUnavailable()
        break
      case .failure(let failure) where failure.kind == .notFound:
        throw failure
      case .failure(let failure):
        if lock.withLock({ closing || contexts[ObjectIdentifier(context)] == nil }) {
          throw Failure(.cancelled, systemError: failure.systemError)
        }
        if interactive, failure.kind != .unavailable {
          try preflightBiometrics(using: makeContext())
        }
        throw failure
      }

      if biometricStorage.contains(service: service, account: account) {
        let authenticatedDomainState = try await authenticateBiometrics(using: context, prompt: prompt)
        guard var entry = biometricStorage.get(service: service, account: account) else {
          throw Failure.notFound
        }
        defer {
          entry.domainState.resetBytes(in: entry.domainState.indices)
          entry.data.resetBytes(in: entry.data.indices)
        }
        if entry.domainState != authenticatedDomainState {
          try? delete(account)
          throw Failure.notFound
        }
        return entry.data.withUnsafeBytes { Data($0) }
      }

      if allowPlaintextFileFallback {
        if var raw = try fileStore.read(account: account) {
          defer { raw.resetBytes(in: raw.indices) }
          return raw.withUnsafeBytes { Data($0) }
        }
        throw Failure.notFound
      }

      switch fallbackBackend.get(
        service: service,
        account: account,
        interactive: interactive,
        prompt: prompt,
        context: context
      ) {
      case .success(let data):
        guard !data.isEmpty else { throw Failure.failed }
        return data
      case .missingEntitlement:
        throw Failure(errSecMissingEntitlement)
      case .failure(let failure):
        if failure.kind != .notFound && lock.withLock({ closing || contexts[ObjectIdentifier(context)] == nil }) {
          throw Failure(.cancelled, systemError: failure.systemError)
        }
        throw failure
      }
    }
  }

  func delete(_ account: String) throws {
    guard !account.isEmpty else { return }
    var primaryMissingEntitlement = false
    let primaryResult: KeychainBackendResult<Void> = isDPKUnavailable()
      ? .missingEntitlement
      : backend.delete(service: service, account: account)
    switch primaryResult {
    case .success:
      break
    case .missingEntitlement:
      markDPKUnavailable()
      primaryMissingEntitlement = true
    case .failure(let failure) where failure.kind == .notFound:
      break
    case .failure(let failure):
      throw failure
    }
    biometricStorage.delete(service: service, account: account)
    try fileStore.delete(account: account)
    if primaryMissingEntitlement && !allowPlaintextFileFallback {
      switch fallbackBackend.delete(service: service, account: account) {
      case .success:
        break
      case .failure(let failure) where failure.kind == .notFound:
        break
      case .missingEntitlement:
        throw Failure(errSecMissingEntitlement)
      case .failure(let failure):
        throw failure
      }
    }
  }

  func list() throws -> [String] {
    let primaryResult: KeychainBackendResult<[String]> = isDPKUnavailable()
      ? .missingEntitlement
      : backend.list(service: service)
    switch primaryResult {
    case .success(let primary):
      return Set(primary).sorted()
    case .missingEntitlement:
      markDPKUnavailable()
      break
    case .failure(let failure):
      throw failure
    }
    var accounts = Set<String>(biometricStorage.list(service: service))
    if allowPlaintextFileFallback {
      accounts.formUnion(try fileStore.list())
    } else {
      switch fallbackBackend.list(service: service) {
      case .success(let fallback):
        accounts.formUnion(fallback)
      case .missingEntitlement:
        throw Failure(errSecMissingEntitlement)
      case .failure(let failure):
        throw failure
      }
    }
    return accounts.sorted()
  }
}
