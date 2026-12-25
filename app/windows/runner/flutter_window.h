#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter_windows.h>

#include <cstdint>
#include <memory>
#include <optional>
#include <string>
#include <string_view>

#include "platform_channel.h"
#include "settings_view_window.h"
#include "view_controller_ptr.h"
#include "win32_window.h"

namespace keeva::win {
class AppHost;
}

class FlutterWindow : public Win32Window, public keeva::win::PlatformWindowHost {
 public:
  FlutterWindow(
      const flutter::DartProject& project,
      std::wstring data_dir,
      keeva::win::AppHost* app_host);
  virtual ~FlutterWindow();

  keeva::win::PlatformChannel* channel() const { return platform_channel_.get(); }
  void SuppressNextFrameShow();
  void CompleteApprovedClose() { AllowCloseAndDestroy(); }

  HWND GetWindowHandle() const override;
  HWND ActiveDialogOwnerHandle() const;
  void ActivateWindow(std::string_view window_id) override;
  void StartWindowDrag(std::string_view window_id) override;
  void PerformTitlebarDoubleClick(std::string_view window_id) override;
  bool PerformWindowControl(std::string_view window_id, std::string_view action) override;
  WindowChromeInsets GetWindowChromeInsets(std::string_view window_id) const override;
  void ApplyWindowPresentation(
      std::string_view window_id,
      const std::optional<std::wstring>& title,
      std::optional<double> min_width,
      std::optional<double> min_height,
      std::optional<uint32_t> background_argb) override;
  void RequestClose(std::string_view window_id) override;
  void NotifyUiAttached(const std::string& window_id, bool attached) override;
  std::optional<int64_t> MainViewId() const override;
  std::optional<int64_t> OpenSettingsView(
      const std::optional<std::string>& argument) override;
  bool CloseSettingsView() override;

 protected:
  bool OnCreate() override;
  void OnDestroy() override;
  void OnChromeInsetsChanged() override;
  void OnDpiChanged() override;
  std::optional<SavedWindowBounds> LoadWindowBounds() const override;
  void SaveWindowBounds(const SavedWindowBounds& bounds) const override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void HandleFileDrop(HDROP drop);
  Win32Window* TargetWindow(std::string_view window_id) const;

  flutter::DartProject project_;
  std::wstring data_dir_;
  keeva::win::AppHost* app_host_ = nullptr;
  struct FrameShowState {
    FlutterWindow* owner;
    bool alive = true;
  };
  FlutterDesktopEngineRef engine_ = nullptr;
  keeva::win::ViewControllerPtr controller_;
  std::optional<int64_t> main_view_id_;
  std::unique_ptr<SettingsViewWindow> settings_window_;
  std::shared_ptr<FrameShowState> frame_show_state_ =
      std::make_shared<FrameShowState>(FrameShowState{this});
  std::unique_ptr<std::shared_ptr<FrameShowState>> frame_callback_context_;
  std::unique_ptr<keeva::win::PlatformChannel> platform_channel_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
