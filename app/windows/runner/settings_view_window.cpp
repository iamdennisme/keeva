#include "settings_view_window.h"

#include <algorithm>
#include <utility>

namespace {

struct FlutterDesktopViewControllerProperties {
  int width;
  int height;
};

using CreateViewControllerFn = FlutterDesktopViewControllerRef (*)(
    FlutterDesktopEngineRef,
    const FlutterDesktopViewControllerProperties*);

CreateViewControllerFn ResolveCreateViewController() {
  HMODULE module = ::GetModuleHandleW(L"flutter_windows.dll");
  if (module == nullptr) {
    return nullptr;
  }
  return reinterpret_cast<CreateViewControllerFn>(
      ::GetProcAddress(module, "FlutterDesktopEngineCreateViewController"));
}

}  // namespace

SettingsViewWindow::SettingsViewWindow(
    FlutterDesktopEngineRef engine,
    std::function<void()> on_close_requested,
    std::function<void()> on_chrome_insets_changed)
    : engine_(engine),
      on_close_requested_(std::move(on_close_requested)),
      on_chrome_insets_changed_(std::move(on_chrome_insets_changed)) {}

SettingsViewWindow::~SettingsViewWindow() {
  DetachAndClose();
}

bool SettingsViewWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }
  if (engine_ == nullptr) {
    return false;
  }
  CreateViewControllerFn create_fn = ResolveCreateViewController();
  if (create_fn == nullptr) {
    return false;
  }
  const RECT frame = GetClientArea();
  FlutterDesktopViewControllerProperties properties{};
  properties.width = std::max<int>(1, static_cast<int>(frame.right - frame.left));
  properties.height = std::max<int>(1, static_cast<int>(frame.bottom - frame.top));
  controller_.reset(create_fn(engine_, &properties));
  if (controller_ == nullptr) {
    return false;
  }
  const auto view = FlutterDesktopViewControllerGetView(controller_.get());
  if (view == nullptr) {
    controller_.reset();
    return false;
  }
  view_id_ = static_cast<int64_t>(FlutterDesktopViewControllerGetViewId(controller_.get()));
  SetChildContent(FlutterDesktopViewGetHWND(view));
  return true;
}

void SettingsViewWindow::OnDestroy() {
  on_close_requested_ = nullptr;
  on_chrome_insets_changed_ = nullptr;
  controller_.reset();
  view_id_.reset();
  engine_ = nullptr;
  Win32Window::OnDestroy();
}

void SettingsViewWindow::OnChromeInsetsChanged() {
  auto callback = on_chrome_insets_changed_;
  if (callback) {
    callback();
  }
}

void SettingsViewWindow::ForceRedraw() {
  if (controller_ != nullptr) {
    FlutterDesktopViewControllerForceRedraw(controller_.get());
  }
}

void SettingsViewWindow::DetachAndClose() {
  on_close_requested_ = nullptr;
  on_chrome_insets_changed_ = nullptr;
  if (GetHandle() != nullptr) {
    AllowCloseAndDestroy();
  }
  controller_.reset();
  view_id_.reset();
  engine_ = nullptr;
}

LRESULT SettingsViewWindow::MessageHandler(HWND hwnd,
                                           UINT const message,
                                           WPARAM const wparam,
                                           LPARAM const lparam) noexcept {
  if (message == WM_DESTROY) {
    return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
  }
  if (message == WM_CLOSE && !closing_approved()) {
    auto callback = on_close_requested_;
    if (callback) {
      callback();
    }
    return 0;
  }
  LRESULT result = 0;
  if (controller_ != nullptr &&
      FlutterDesktopViewControllerHandleTopLevelWindowProc(
          controller_.get(), hwnd, message, wparam, lparam, &result) &&
      message != WM_DPICHANGED && message != WM_NCCALCSIZE &&
      !(message == WM_SIZE && wparam == SIZE_MINIMIZED)) {
    return result;
  }
  if (message == WM_FONTCHANGE && engine_ != nullptr) {
    FlutterDesktopEngineReloadSystemFonts(engine_);
  }
  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
