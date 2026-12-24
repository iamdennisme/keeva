#include "window_manager.h"

#include "rust_host.h"

namespace keeva::linux_host {

namespace {

const char* CloseScopeWire(uint32_t scope_code) {
  switch (scope_code) {
    case KEEVA_CLOSE_SCOPE_WINDOW:
      return "window";
    case KEEVA_CLOSE_SCOPE_PROCESS:
      return "process";
    default:
      return "window";
  }
}

}  // namespace

WindowManager::WindowManager() = default;

WindowManager::~WindowManager() {
  OnMainWindowDestroyed();
}

void WindowManager::SetMainHost(
    PlatformWindowHost* host, PlatformChannel* channel, RustHost* rust_host) {
  main_host_ = host;
  main_channel_ = channel;
  rust_host_ = rust_host;
}

void WindowManager::OnMainWindowDestroyed() {
  main_host_ = nullptr;
  main_channel_ = nullptr;
  rust_host_ = nullptr;
}

void WindowManager::BeginMainCloseCoordination(uint32_t kind) {
  if (rust_host_ == nullptr || termination_draining_) {
    return;
  }
  rust_host_->BeginCloseCoordination(kind);
}

void WindowManager::PromptWindowClose(
    const std::string& request_id,
    const std::string& window_id,
    uint32_t scope_code) {
  const char* scope = CloseScopeWire(scope_code);
  if (window_id != "main" || main_channel_ == nullptr) {
    if (rust_host_ != nullptr) {
      rust_host_->ReportWindowCloseResult(request_id, true);
    }
    return;
  }
  main_channel_->InvokeRequestClose(
      request_id, scope,
      [this, request_id](bool approved) {
        if (rust_host_ != nullptr) {
          rust_host_->ReportWindowCloseResult(request_id, approved);
        }
      });
}

void WindowManager::CompleteTermination() {
  if (termination_draining_) {
    return;
  }
  termination_draining_ = true;
  if (main_channel_ != nullptr) {
    main_channel_->BeginWindowDrain("main", [this]() {
      if (main_host_ != nullptr) {
        main_host_->CompleteApprovedClose();
      }
    });
    return;
  }
  if (main_host_ != nullptr) {
    main_host_->CompleteApprovedClose();
  }
}

}  // namespace keeva::linux_host
