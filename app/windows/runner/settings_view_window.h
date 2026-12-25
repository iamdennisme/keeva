#ifndef RUNNER_SETTINGS_VIEW_WINDOW_H_
#define RUNNER_SETTINGS_VIEW_WINDOW_H_

#include <flutter_windows.h>

#include <cstdint>
#include <functional>
#include <optional>

#include "view_controller_ptr.h"
#include "win32_window.h"

class SettingsViewWindow : public Win32Window {
 public:
  SettingsViewWindow(
      FlutterDesktopEngineRef engine,
      std::function<void()> on_close_requested,
      std::function<void()> on_chrome_insets_changed);
  ~SettingsViewWindow() override;

  SettingsViewWindow(const SettingsViewWindow&) = delete;
  SettingsViewWindow& operator=(const SettingsViewWindow&) = delete;

  std::optional<int64_t> view_id() const { return view_id_; }
  void ForceRedraw();
  void DetachAndClose();

 protected:
  bool OnCreate() override;
  void OnDestroy() override;
  void OnChromeInsetsChanged() override;
  LRESULT MessageHandler(HWND window,
                         UINT const message,
                         WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  FlutterDesktopEngineRef engine_ = nullptr;
  keeva::win::ViewControllerPtr controller_;
  std::optional<int64_t> view_id_;
  std::function<void()> on_close_requested_;
  std::function<void()> on_chrome_insets_changed_;
};

#endif  // RUNNER_SETTINGS_VIEW_WINDOW_H_
