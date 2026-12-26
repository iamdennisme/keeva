#include "flutter_window.h"

#include <shellapi.h>

#include <utility>
#include <vector>

#include <flutter/plugin_registrar_windows.h>

#include "flutter/generated_plugin_registrant.h"
#include "rust_host.h"

namespace {

const wchar_t* InitialSettingsTitle() {
  const std::string locale = keeva::win::DetectOsLocale();
  const bool is_zh = locale.size() >= 2 &&
                     (locale[0] == 'z' || locale[0] == 'Z') &&
                     (locale[1] == 'h' || locale[1] == 'H') &&
                     (locale.size() == 2 || locale[2] == '-' || locale[2] == '_');
  return is_zh ? L"设置" : L"Settings";
}

class EnginePluginRegistry : public flutter::PluginRegistry {
 public:
  explicit EnginePluginRegistry(FlutterDesktopEngineRef engine) : engine_(engine) {}
  FlutterDesktopPluginRegistrarRef GetRegistrarForPlugin(const std::string& name) override {
    return FlutterDesktopEngineGetPluginRegistrar(engine_, name.c_str());
  }

 private:
  FlutterDesktopEngineRef engine_;
};

}  // namespace

FlutterWindow::FlutterWindow(
    const flutter::DartProject& project,
    std::wstring data_dir,
    keeva::win::AppHost* app_host)
    : project_(project),
      data_dir_(std::move(data_dir)),
      app_host_(app_host) {}

FlutterWindow::~FlutterWindow() {
  Destroy();
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  const std::wstring assets_path = data_dir_ + L"\\flutter_assets";
  const std::wstring icu_data_path = data_dir_ + L"\\icudtl.dat";
  const std::wstring aot_library_path = data_dir_ + L"\\app.so";
  FlutterDesktopEngineProperties properties{};
  properties.assets_path = assets_path.c_str();
  properties.icu_data_path = icu_data_path.c_str();
  properties.aot_library_path = aot_library_path.c_str();
  properties.dart_entrypoint = project_.dart_entrypoint().c_str();
  properties.gpu_preference = static_cast<FlutterDesktopGpuPreference>(project_.gpu_preference());
  properties.ui_thread_policy =
      static_cast<FlutterDesktopUIThreadPolicy>(project_.ui_thread_policy());
  properties.accessibility_mode =
      static_cast<FlutterDesktopAccessibilityMode>(project_.accessibility_mode());
  properties.impeller_switch =
      static_cast<FlutterDesktopImpellerSwitch>(project_.impeller_switch());
  properties.enable_flutter_gpu = project_.enable_flutter_gpu();
  std::vector<const char*> arguments;
  for (const auto& argument : project_.dart_entrypoint_arguments()) {
    arguments.push_back(argument.c_str());
  }
  properties.dart_entrypoint_argc = static_cast<int>(arguments.size());
  properties.dart_entrypoint_argv = arguments.empty() ? nullptr : arguments.data();

  engine_ = FlutterDesktopEngineCreate(&properties);
  if (engine_ == nullptr) {
    return false;
  }
  const RECT frame = GetClientArea();
  controller_.reset(FlutterDesktopViewControllerCreate(
      frame.right - frame.left, frame.bottom - frame.top, engine_));
  if (controller_ == nullptr) {
    engine_ = nullptr;
    return false;
  }
  const auto view = FlutterDesktopViewControllerGetView(controller_.get());
  if (view == nullptr) {
    engine_ = nullptr;
    controller_.reset();
    return false;
  }
  main_view_id_ = static_cast<int64_t>(FlutterDesktopViewControllerGetViewId(controller_.get()));
  EnginePluginRegistry registry(engine_);
  RegisterPlugins(&registry);
  const auto registrar_ref = registry.GetRegistrarForPlugin("KeevaUi");
  if (registrar_ref == nullptr) {
    engine_ = nullptr;
    controller_.reset();
    return false;
  }
  auto* registrar = flutter::PluginRegistrarManager::GetInstance()
                        ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar_ref);
  platform_channel_ =
      std::make_unique<keeva::win::PlatformChannel>(registrar->messenger(), "main", this);
  SetChildContent(FlutterDesktopViewGetHWND(view));

  const HWND hwnd = GetHandle();
  if (hwnd != nullptr) {
    ::DragAcceptFiles(hwnd, TRUE);
  }
  if (app_host_ != nullptr) {
    app_host_->SetMainWindow(this);
  }

  frame_show_state_->alive = true;
  frame_callback_context_ = std::make_unique<std::shared_ptr<FrameShowState>>(frame_show_state_);
  FlutterDesktopEngineSetNextFrameCallback(
      engine_,
      [](void* data) {
        const auto state = *static_cast<std::shared_ptr<FrameShowState>*>(data);
        if (state->alive && !state->owner->closing_approved()) {
          state->alive = false;
          if (!state->owner->IsVisible()) {
            state->owner->ActivateWindow("main");
          }
        }
      },
      frame_callback_context_.get());
  FlutterDesktopViewControllerForceRedraw(controller_.get());

  return true;
}

void FlutterWindow::OnDestroy() {
  frame_show_state_->alive = false;
  CloseSettingsView();
  const HWND hwnd = GetHandle();
  if (hwnd != nullptr) {
    ::KillTimer(hwnd, keeva::win::kWindowDrainTimerId);
  }
  if (platform_channel_) {
    platform_channel_->Shutdown();
  }
  if (app_host_ != nullptr) {
    app_host_->OnMainWindowDestroyed(this);
  }
  platform_channel_.reset();
  main_view_id_.reset();
  engine_ = nullptr;
  controller_.reset();
  frame_callback_context_.reset();

  Win32Window::OnDestroy();
}

void FlutterWindow::SuppressNextFrameShow() {
  frame_show_state_->alive = false;
}

HWND FlutterWindow::GetWindowHandle() const {
  return GetHandle();
}

Win32Window* FlutterWindow::TargetWindow(std::string_view window_id) const {
  if (window_id == "settings") {
    return settings_window_.get();
  }
  return const_cast<FlutterWindow*>(this);
}

HWND FlutterWindow::ActiveDialogOwnerHandle() const {
  if (settings_window_ && settings_window_->IsVisible()) {
    const HWND settings_hwnd = settings_window_->GetHandle();
    if (settings_hwnd != nullptr && ::GetForegroundWindow() == settings_hwnd) {
      return settings_hwnd;
    }
  }
  if (IsVisible()) {
    return GetHandle();
  }
  if (settings_window_ && settings_window_->IsVisible()) {
    return settings_window_->GetHandle();
  }
  return nullptr;
}

void FlutterWindow::ActivateWindow(std::string_view window_id) {
  if (Win32Window* target = TargetWindow(window_id)) {
    target->ActivateWindow();
  }
}

void FlutterWindow::StartWindowDrag(std::string_view window_id) {
  if (Win32Window* target = TargetWindow(window_id)) {
    target->StartWindowDrag();
  }
}

void FlutterWindow::PerformTitlebarDoubleClick(std::string_view window_id) {
  if (Win32Window* target = TargetWindow(window_id)) {
    target->PerformTitlebarDoubleClick();
  }
}

bool FlutterWindow::PerformWindowControl(std::string_view window_id, std::string_view action) {
  if (Win32Window* target = TargetWindow(window_id)) {
    return target->PerformWindowControl(action);
  }
  return false;
}

WindowChromeInsets FlutterWindow::GetWindowChromeInsets(std::string_view window_id) const {
  if (Win32Window* target = TargetWindow(window_id)) {
    return target->ComputeChromeInsets();
  }
  return WindowChromeInsets{};
}

void FlutterWindow::OnChromeInsetsChanged() {
  if (platform_channel_) {
    platform_channel_->EmitWindowInsetsIfChanged("main");
  }
}

void FlutterWindow::OnDpiChanged() {
  if (app_host_ != nullptr) {
    app_host_->OnDpiChanged();
  }
}

void FlutterWindow::ApplyWindowPresentation(
    std::string_view window_id,
    const std::optional<std::wstring>& title,
    std::optional<double> min_width,
    std::optional<double> min_height,
    std::optional<uint32_t> background_argb) {
  if (Win32Window* target = TargetWindow(window_id)) {
    target->ApplyPresentation(title, min_width, min_height, background_argb);
  }
}

void FlutterWindow::RequestClose(std::string_view window_id) {
  if (window_id == "settings") {
    if (platform_channel_) {
      platform_channel_->EmitSettingsViewEvent({
          {flutter::EncodableValue("event"),
           flutter::EncodableValue("settingsViewCloseRequested")},
      });
    }
    return;
  }
  if (app_host_ != nullptr) {
    app_host_->BeginCloseCoordination(KEEVA_CLOSE_KIND_WINDOW);
  }
}

std::optional<int64_t> FlutterWindow::MainViewId() const {
  return main_view_id_;
}

std::optional<int64_t> FlutterWindow::OpenSettingsView(
    const std::optional<std::string>& argument) {
  if (engine_ == nullptr || closing_approved()) {
    return std::nullopt;
  }
  if (settings_window_) {
    if (const auto id = settings_window_->view_id(); id.has_value()) {
      settings_window_->ActivateWindow();
      if (argument.has_value() && platform_channel_) {
        platform_channel_->EmitSettingsViewEvent({
            {flutter::EncodableValue("event"), flutter::EncodableValue("settingsViewArgument")},
            {flutter::EncodableValue("argument"), flutter::EncodableValue(*argument)},
        });
      }
      return id;
    }
    CloseSettingsView();
  }

  auto window = std::make_unique<SettingsViewWindow>(
      engine_,
      [this]() { RequestClose("settings"); },
      [this]() {
        if (platform_channel_) {
          platform_channel_->EmitWindowInsetsIfChanged("settings");
        }
      });
  HMONITOR preferred = GetHandle() != nullptr
                           ? ::MonitorFromWindow(GetHandle(), MONITOR_DEFAULTTONEAREST)
                           : nullptr;
  Win32Window::Point origin(120, 120);
  Win32Window::Size size(780, 580);
  const wchar_t* settings_title = InitialSettingsTitle();
  if (!window->Create(settings_title, origin, size, preferred)) {
    return std::nullopt;
  }
  const auto view_id = window->view_id();
  if (!view_id.has_value()) {
    window->DetachAndClose();
    return std::nullopt;
  }
  window->SetQuitOnClose(false);
  window->ApplyPresentation(settings_title, 640.0, 460.0, std::nullopt);
  settings_window_ = std::move(window);
  settings_window_->Show();
  settings_window_->ActivateWindow();
  settings_window_->ForceRedraw();

  if (platform_channel_) {
    flutter::EncodableMap payload{
        {flutter::EncodableValue("event"), flutter::EncodableValue("settingsViewOpened")},
        {flutter::EncodableValue("viewId"), flutter::EncodableValue(*view_id)},
    };
    if (argument.has_value()) {
      payload.emplace(flutter::EncodableValue("argument"), flutter::EncodableValue(*argument));
    }
    platform_channel_->EmitSettingsViewEvent(std::move(payload));
    platform_channel_->EmitWindowInsetsIfChanged("settings");
  }
  return view_id;
}

bool FlutterWindow::CloseSettingsView() {
  if (!settings_window_) {
    return true;
  }
  auto existing = std::move(settings_window_);
  existing->DetachAndClose();
  existing.reset();
  if (platform_channel_) {
    platform_channel_->EmitSettingsViewEvent({
        {flutter::EncodableValue("event"), flutter::EncodableValue("settingsViewClosed")},
    });
  }
  return true;
}

std::optional<SavedWindowBounds> FlutterWindow::LoadWindowBounds() const {
  if (app_host_ == nullptr) {
    return std::nullopt;
  }
  return app_host_->LoadWindowBounds();
}

void FlutterWindow::SaveWindowBounds(const SavedWindowBounds& bounds) const {
  if (app_host_ != nullptr) {
    app_host_->SaveWindowBounds(bounds);
  }
}

void FlutterWindow::NotifyUiAttached(const std::string& window_id, bool attached) {
  if (app_host_ != nullptr) {
    app_host_->SetUiAttached(window_id, attached);
  }
}

void FlutterWindow::HandleFileDrop(HDROP drop) {
  if (drop == nullptr) {
    return;
  }
  const UINT count = ::DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
  for (UINT i = 0; i < count; ++i) {
    const UINT len = ::DragQueryFileW(drop, i, nullptr, 0);
    if (len == 0) {
      continue;
    }
    std::wstring path(len + 1, L'\0');
    if (::DragQueryFileW(drop, i, path.data(), len + 1) == len) {
      path.resize(len);
      if (app_host_ != nullptr) {
        app_host_->HandleFileDrop(std::move(path), platform_channel_.get());
      }
    }
  }
  ::DragFinish(drop);
}

LRESULT FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  if (message == WM_DESTROY) {
    return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
  }
  if (message == WM_CLOSE && !closing_approved()) {
    if (app_host_ != nullptr) {
      app_host_->BeginCloseCoordination(KEEVA_CLOSE_KIND_WINDOW);
    }
    return 0;
  }
  if (message == WM_ACTIVATEAPP && app_host_ != nullptr) {
    app_host_->ReportSystemEvent(wparam != FALSE ? KEEVA_SYS_EVENT_APP_ACTIVATED
                                                 : KEEVA_SYS_EVENT_APP_DEACTIVATED);
  } else if (message == WM_SIZE && wparam == SIZE_MINIMIZED && app_host_ != nullptr) {
    app_host_->ReportSystemEvent(KEEVA_SYS_EVENT_APP_DEACTIVATED);
  }
  LRESULT result = 0;
  if (controller_ != nullptr &&
      FlutterDesktopViewControllerHandleTopLevelWindowProc(
          controller_.get(), hwnd, message, wparam, lparam, &result) &&
      message != WM_DPICHANGED && message != WM_NCCALCSIZE &&
      !(message == WM_SIZE && wparam == SIZE_MINIMIZED)) {
    return result;
  }

  switch (message) {
    case keeva::win::kWmChannelCallback:
      if (platform_channel_) {
        platform_channel_->DrainPostedCallbacks();
      }
      return 0;

    case keeva::win::kWmApprovedClose:
      CompleteApprovedClose();
      return 0;

    case WM_TIMER:
      if (wparam == keeva::win::kWindowDrainTimerId && platform_channel_) {
        platform_channel_->OnDrainTimeout();
        return 0;
      }
      break;

    case WM_QUERYENDSESSION:
      if (app_host_ != nullptr) {
        app_host_->HandleQueryEndSession();
      }
      return TRUE;

    case WM_ENDSESSION:
      return 0;

    case WM_DROPFILES:
      HandleFileDrop(reinterpret_cast<HDROP>(wparam));
      return 0;

    case WM_FONTCHANGE:
      if (engine_ != nullptr) {
        FlutterDesktopEngineReloadSystemFonts(engine_);
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
