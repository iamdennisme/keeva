#include "window_manager.h"

#include <utility>

#include "flutter_window.h"
#include "platform_channel.h"

namespace keeva::win {

WindowManager::~WindowManager() {
  Shutdown();
}

void WindowManager::Shutdown() {
  termination_reply_ = nullptr;
  main_window_ = nullptr;
}

void WindowManager::SetMainWindow(FlutterWindow* main_window) {
  main_window_ = main_window;
}

void WindowManager::OnMainWindowDestroyed(FlutterWindow* window) {
  if (main_window_ == window) {
    main_window_ = nullptr;
  }
}

void WindowManager::PromptWindowClose(
    const std::string& request_id,
    const std::string& window_id,
    const std::string& scope,
    std::function<void(std::optional<bool> approved, std::optional<std::string> error_code)> reply) {
  if (!reply) {
    return;
  }
  if (termination_draining_) {
    reply(std::nullopt, "failed");
    return;
  }
  if (window_id != "main") {
    reply(std::nullopt, "notFound");
    return;
  }
  if (main_window_ == nullptr || main_window_->channel() == nullptr) {
    reply(true, std::nullopt);
    return;
  }
  if (scope != "window" && scope != "process") {
    reply(std::nullopt, "invalidArgument");
    return;
  }
  main_window_->channel()->InvokeRequestClose(request_id, scope, [reply](bool approved) {
    reply(approved, std::nullopt);
  });
}

void WindowManager::FinishTermination() {
  if (termination_reply_) {
    auto reply = std::move(termination_reply_);
    reply(std::nullopt);
  }
}

void WindowManager::CompleteTermination(
    std::function<void(std::optional<std::string> error_code)> reply) {
  if (!reply) {
    return;
  }
  if (termination_draining_) {
    reply("failed");
    return;
  }
  termination_draining_ = true;
  termination_reply_ = std::move(reply);
  if (main_window_ != nullptr && main_window_->channel() != nullptr) {
    main_window_->channel()->BeginWindowWillCloseDrain([this]() { FinishTermination(); });
  } else {
    FinishTermination();
  }
}

}  // namespace keeva::win
