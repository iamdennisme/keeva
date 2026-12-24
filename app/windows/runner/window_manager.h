#ifndef RUNNER_WINDOW_MANAGER_H_
#define RUNNER_WINDOW_MANAGER_H_

#include <functional>
#include <optional>
#include <string>

class FlutterWindow;

namespace keeva::win {

class WindowManager {
 public:
  WindowManager() = default;
  ~WindowManager();

  WindowManager(const WindowManager&) = delete;
  WindowManager& operator=(const WindowManager&) = delete;

  void Shutdown();

  void SetMainWindow(FlutterWindow* main_window);
  void OnMainWindowDestroyed(FlutterWindow* window);

  void PromptWindowClose(
      const std::string& request_id,
      const std::string& window_id,
      const std::string& scope,
      std::function<void(std::optional<bool> approved, std::optional<std::string> error_code)> reply);
  void CompleteTermination(
      std::function<void(std::optional<std::string> error_code)> reply);

 private:
  void FinishTermination();

  FlutterWindow* main_window_ = nullptr;
  bool termination_draining_ = false;
  std::function<void(std::optional<std::string> error_code)> termination_reply_;
};

}  // namespace keeva::win

#endif  // RUNNER_WINDOW_MANAGER_H_
