#ifndef RUNNER_WINDOW_MANAGER_H_
#define RUNNER_WINDOW_MANAGER_H_

#include <cstdint>
#include <string>

#include "platform_channel.h"

namespace keeva::linux_host {

class RustHost;

class WindowManager {
 public:
  WindowManager();
  ~WindowManager();

  WindowManager(const WindowManager&) = delete;
  WindowManager& operator=(const WindowManager&) = delete;

  void SetMainHost(PlatformWindowHost* host, PlatformChannel* channel, RustHost* rust_host);
  void OnMainWindowDestroyed();

  bool IsTerminationDraining() const { return termination_draining_; }

  void BeginMainCloseCoordination(uint32_t kind);
  void PromptWindowClose(
      const std::string& request_id,
      const std::string& window_id,
      uint32_t scope_code);
  void CompleteTermination();

 private:
  PlatformWindowHost* main_host_ = nullptr;
  PlatformChannel* main_channel_ = nullptr;
  RustHost* rust_host_ = nullptr;
  bool termination_draining_ = false;
};

}  // namespace keeva::linux_host

#endif  // RUNNER_WINDOW_MANAGER_H_
