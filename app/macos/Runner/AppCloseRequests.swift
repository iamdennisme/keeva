import Foundation

/// Used on the main queue for the result and timeout of the same native request.
final class CloseReplyOnce {
  private var completion: ((Bool) -> Void)?

  init(_ completion: @escaping (Bool) -> Void) {
    self.completion = completion
  }

  func finish(_ allowed: Bool, beforeReply: () -> Void = {}) {
    guard let completion else { return }
    self.completion = nil
    beforeReply()
    completion(allowed)
  }
}

struct ClosePrepareCoordinator {
  typealias TimeoutScheduler = (@escaping () -> Void) -> () -> Void

  private let scheduleTimeout: TimeoutScheduler

  init(scheduleTimeout: @escaping TimeoutScheduler = Self.defaultTimeoutScheduler) {
    self.scheduleTimeout = scheduleTimeout
  }

  static var defaultTimeoutScheduler: TimeoutScheduler {
    { timeout in
      let item = DispatchWorkItem(block: timeout)
      DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: item)
      return { item.cancel() }
    }
  }

  func prepare(
    windowOnly: Bool,
    invoke: (_ method: String, _ callback: @escaping (Bool) -> Void) -> Void,
    cleanup: @escaping (_ approved: Bool) -> Void
  ) {
    let reply = CloseReplyOnce(cleanup)
    let cancelTimeout = scheduleTimeout {
      reply.finish(false)
    }
    invoke(windowOnly ? "windowWillClose" : "applicationWillTerminate") { allowed in
      cancelTimeout()
      reply.finish(allowed)
    }
  }
}
