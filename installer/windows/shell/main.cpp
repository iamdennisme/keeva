#include <windows.h>
#include <dwmapi.h>
#include <objbase.h>
#include <shobjidl.h>
#include <shellapi.h>
#include <wrl.h>
#include "WebView2.h"

#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

using Microsoft::WRL::Callback;
using Microsoft::WRL::ComPtr;

extern "C" {
struct InstallerHandle;
InstallerHandle* keeva_installer_create(int argc, const char* const* argv);
char* keeva_installer_initial_html(const InstallerHandle* handle);
char* keeva_installer_initial_state_json(const InstallerHandle* handle);
char* keeva_installer_handle_message(InstallerHandle* handle, const char* json_utf8);
int keeva_installer_run_silent(InstallerHandle* handle);
void keeva_installer_free_string(char* ptr);
void keeva_installer_destroy(InstallerHandle* handle);
}

namespace {

constexpr int kWindowWidth = 380;
constexpr int kBaseWindowHeight = 276;
constexpr DWORD kDwmwaUseImmersiveDarkMode = 20;
constexpr DWORD kDwmwaWindowCornerPreference = 33;
constexpr DWORD kDwmwcpRound = 2;

struct AppContext {
  HWND hwnd = nullptr;
  InstallerHandle* engine = nullptr;
  ComPtr<ICoreWebView2Controller> controller;
  ComPtr<ICoreWebView2> webview;
  UINT dpi = 96;
};

AppContext* g_ctx = nullptr;

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return {};
  const int len = WideCharToMultiByte(CP_UTF8, 0, wide.c_str(), -1, nullptr, 0, nullptr, nullptr);
  if (len <= 1) return {};
  std::string out(static_cast<size_t>(len - 1), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.c_str(), -1, out.data(), len, nullptr, nullptr);
  return out;
}

std::wstring Utf8ToWide(const char* utf8) {
  if (!utf8 || !*utf8) return {};
  const int len = MultiByteToWideChar(CP_UTF8, 0, utf8, -1, nullptr, 0);
  if (len <= 1) return {};
  std::wstring out(static_cast<size_t>(len - 1), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8, -1, out.data(), len);
  return out;
}

bool IsSystemDarkMode() {
  DWORD value = 1;
  DWORD size = sizeof(value);
  const LSTATUS status = RegGetValueW(
      HKEY_CURRENT_USER,
      L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
      L"AppsUseLightTheme",
      RRF_RT_REG_DWORD,
      nullptr,
      &value,
      &size);
  return status == ERROR_SUCCESS && value == 0;
}

void ApplyWindowTheme(HWND hwnd, ICoreWebView2Controller* controller) {
  const BOOL dark = IsSystemDarkMode() ? TRUE : FALSE;
  DwmSetWindowAttribute(hwnd, kDwmwaUseImmersiveDarkMode, &dark, sizeof(dark));
  if (controller) {
    ComPtr<ICoreWebView2Controller2> c2;
    if (SUCCEEDED(controller->QueryInterface(IID_PPV_ARGS(&c2)))) {
      COREWEBVIEW2_COLOR bg = dark ? COREWEBVIEW2_COLOR{255, 24, 26, 32}
                                   : COREWEBVIEW2_COLOR{255, 255, 255, 255};
      c2->put_DefaultBackgroundColor(bg);
    }
  }
}

void ResizeWindowClient(AppContext* ctx, int logical_height) {
  if (!ctx || !ctx->hwnd) return;
  const int clamped = logical_height < kBaseWindowHeight ? kBaseWindowHeight : logical_height;
  const int w = MulDiv(kWindowWidth, static_cast<int>(ctx->dpi), 96);
  const int h = MulDiv(clamped, static_cast<int>(ctx->dpi), 96);
  RECT rect{};
  GetWindowRect(ctx->hwnd, &rect);
  const int cx = (rect.left + rect.right) / 2;
  const int cy = (rect.top + rect.bottom) / 2;
  SetWindowPos(ctx->hwnd, nullptr, cx - w / 2, cy - h / 2, w, h, SWP_NOZORDER | SWP_NOACTIVATE);
  if (ctx->controller) {
    RECT client{};
    GetClientRect(ctx->hwnd, &client);
    ctx->controller->put_Bounds(client);
  }
}

std::string JsonEscape(const std::string& s) {
  std::string out;
  out.reserve(s.size() + 8);
  for (unsigned char c : s) {
    switch (c) {
      case '"': out += "\\\""; break;
      case '\\': out += "\\\\"; break;
      case '\b': out += "\\b"; break;
      case '\f': out += "\\f"; break;
      case '\n': out += "\\n"; break;
      case '\r': out += "\\r"; break;
      case '\t': out += "\\t"; break;
      default:
        if (c < 0x20) {
          char buf[8]{};
          std::snprintf(buf, sizeof(buf), "\\u%04x", c);
          out += buf;
        } else {
          out.push_back(static_cast<char>(c));
        }
        break;
    }
  }
  return out;
}

bool ContainsJsonToken(const std::string& json, const char* needle) {
  return json.find(needle) != std::string::npos;
}

int ParseHeight(const std::string& json) {
  const auto pos = json.find("\"height\":");
  if (pos == std::string::npos) return kBaseWindowHeight;
  return std::atoi(json.c_str() + pos + 9);
}

void PostJson(AppContext* ctx, const std::string& json) {
  if (!ctx || !ctx->webview) return;
  const std::wstring w = Utf8ToWide(json.c_str());
  ctx->webview->PostWebMessageAsJson(w.c_str());
}

void OpenFolderPicker(AppContext* ctx) {
  ComPtr<IFileOpenDialog> dialog;
  if (FAILED(CoCreateInstance(CLSID_FileOpenDialog, nullptr, CLSCTX_ALL, IID_PPV_ARGS(&dialog)))) {
    return;
  }
  DWORD options = 0;
  if (SUCCEEDED(dialog->GetOptions(&options))) {
    dialog->SetOptions(options | FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM);
  }
  if (SUCCEEDED(dialog->Show(ctx->hwnd))) {
    ComPtr<IShellItem> item;
    if (SUCCEEDED(dialog->GetResult(&item))) {
      PWSTR path = nullptr;
      if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &path)) && path) {
        const std::string utf8 = WideToUtf8(path);
        CoTaskMemFree(path);
        PostJson(ctx, std::string("{\"type\":\"folderPicked\",\"path\":\"") + JsonEscape(utf8) + "\"}");
      }
    }
  }
}

void HandleWebMessage(AppContext* ctx, const std::string& msg) {
  if (ContainsJsonToken(msg, "\"type\":\"drag\"")) {
    ReleaseCapture();
    SendMessageW(ctx->hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
    return;
  }
  if (ContainsJsonToken(msg, "\"type\":\"browse\"")) {
    OpenFolderPicker(ctx);
    return;
  }
  if (ContainsJsonToken(msg, "\"type\":\"resize\"")) {
    ResizeWindowClient(ctx, ParseHeight(msg));
    return;
  }
  char* raw = keeva_installer_handle_message(ctx->engine, msg.c_str());
  if (!raw) return;
  std::string response(raw);
  keeva_installer_free_string(raw);
  if (ContainsJsonToken(response, "\"type\":\"closeWindow\"")) {
    DestroyWindow(ctx->hwnd);
    return;
  }
  if (ContainsJsonToken(response, "\"type\":\"state\"")) {
    PostJson(ctx, response);
  }
}

LRESULT CALLBACK WindowProc(HWND hwnd, UINT msg, WPARAM wparam, LPARAM lparam) {
  switch (msg) {
    case WM_SIZE:
      if (g_ctx && g_ctx->controller) {
        RECT bounds{};
        GetClientRect(hwnd, &bounds);
        g_ctx->controller->put_Bounds(bounds);
      }
      return 0;
    case WM_DPICHANGED:
      if (g_ctx) {
        g_ctx->dpi = HIWORD(wparam);
        const auto* suggested = reinterpret_cast<const RECT*>(lparam);
        SetWindowPos(hwnd, nullptr, suggested->left, suggested->top,
                     suggested->right - suggested->left, suggested->bottom - suggested->top,
                     SWP_NOZORDER | SWP_NOACTIVATE);
      }
      return 0;
    case WM_SETTINGCHANGE:
      if (g_ctx) {
        ApplyWindowTheme(hwnd, g_ctx->controller.Get());
      }
      return 0;
    case WM_DESTROY:
      PostQuitMessage(0);
      return 0;
    default:
      return DefWindowProcW(hwnd, msg, wparam, lparam);
  }
}

}  // namespace

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, PWSTR, int) {
  int argc = 0;
  LPWSTR* wargv = CommandLineToArgvW(GetCommandLineW(), &argc);
  std::vector<std::string> utf8_args;
  std::vector<const char*> c_args;
  bool silent = false;
  if (wargv) {
    utf8_args.reserve(static_cast<size_t>(argc));
    for (int i = 0; i < argc; ++i) {
      std::string s = WideToUtf8(wargv[i]);
      if (s == "--silent") silent = true;
      utf8_args.push_back(std::move(s));
    }
    LocalFree(wargv);
  }
  c_args.reserve(utf8_args.size());
  for (const auto& s : utf8_args) {
    c_args.push_back(s.c_str());
  }

  InstallerHandle* engine = keeva_installer_create(static_cast<int>(c_args.size()), c_args.data());
  if (!engine) {
    return 1;
  }
  if (silent) {
    const int rc = keeva_installer_run_silent(engine);
    keeva_installer_destroy(engine);
    return rc;
  }

  (void)CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  WNDCLASSEXW wc{};
  wc.cbSize = sizeof(wc);
  wc.lpfnWndProc = WindowProc;
  wc.hInstance = instance;
  wc.lpszClassName = L"KeevaInstallerWindow";
  wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
  wc.hIcon = LoadIconW(instance, MAKEINTRESOURCEW(101));
  wc.hIconSm = LoadIconW(instance, MAKEINTRESOURCEW(101));
  RegisterClassExW(&wc);

  const UINT dpi = GetDpiForSystem();
  const int win_w = MulDiv(kWindowWidth, static_cast<int>(dpi), 96);
  const int win_h = MulDiv(kBaseWindowHeight, static_cast<int>(dpi), 96);
  const int screen_w = GetSystemMetrics(SM_CXSCREEN);
  const int screen_h = GetSystemMetrics(SM_CYSCREEN);

  HWND hwnd = CreateWindowExW(
      0,
      wc.lpszClassName,
      L"Keeva",
      WS_POPUP | WS_VISIBLE | WS_MINIMIZEBOX,
      (screen_w - win_w) / 2,
      (screen_h - win_h) / 2,
      win_w,
      win_h,
      nullptr,
      nullptr,
      instance,
      nullptr);
  if (!hwnd) {
    keeva_installer_destroy(engine);
    CoUninitialize();
    return 1;
  }

  const DWORD corner = kDwmwcpRound;
  DwmSetWindowAttribute(hwnd, kDwmwaWindowCornerPreference, &corner, sizeof(corner));
  ApplyWindowTheme(hwnd, nullptr);

  AppContext ctx;
  ctx.hwnd = hwnd;
  ctx.engine = engine;
  ctx.dpi = dpi;
  g_ctx = &ctx;

  wchar_t temp_dir[MAX_PATH]{};
  GetTempPathW(MAX_PATH, temp_dir);
  std::wstring user_data = std::wstring(temp_dir) + L"KeevaInstallerWebView2";

  CreateCoreWebView2EnvironmentWithOptions(
      nullptr,
      user_data.c_str(),
      nullptr,
      Callback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>(
          [&ctx](HRESULT result, ICoreWebView2Environment* env) -> HRESULT {
            if (FAILED(result) || !env) {
              DestroyWindow(ctx.hwnd);
              return result;
            }
            return env->CreateCoreWebView2Controller(
                ctx.hwnd,
                Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>(
                    [&ctx](HRESULT ctrl_res, ICoreWebView2Controller* controller) -> HRESULT {
                      if (FAILED(ctrl_res) || !controller) {
                        DestroyWindow(ctx.hwnd);
                        return ctrl_res;
                      }
                      ctx.controller = controller;
                      controller->get_CoreWebView2(&ctx.webview);
                      ApplyWindowTheme(ctx.hwnd, controller);

                      ComPtr<ICoreWebView2Settings> settings;
                      if (SUCCEEDED(ctx.webview->get_Settings(&settings))) {
                        settings->put_AreDefaultContextMenusEnabled(FALSE);
                        settings->put_AreDevToolsEnabled(FALSE);
                        settings->put_IsStatusBarEnabled(FALSE);
                        settings->put_IsZoomControlEnabled(FALSE);
                      }

                      RECT bounds{};
                      GetClientRect(ctx.hwnd, &bounds);
                      controller->put_Bounds(bounds);

                      EventRegistrationToken token{};
                      ctx.webview->add_WebMessageReceived(
                          Callback<ICoreWebView2WebMessageReceivedEventHandler>(
                              [&ctx](ICoreWebView2*, ICoreWebView2WebMessageReceivedEventArgs* args) -> HRESULT {
                                LPWSTR raw = nullptr;
                                if (SUCCEEDED(args->TryGetWebMessageAsString(&raw)) && raw) {
                                  HandleWebMessage(&ctx, WideToUtf8(raw));
                                  CoTaskMemFree(raw);
                                }
                                return S_OK;
                              })
                              .Get(),
                          &token);

                      char* html_ptr = keeva_installer_initial_html(ctx.engine);
                      if (html_ptr) {
                        ctx.webview->NavigateToString(Utf8ToWide(html_ptr).c_str());
                        keeva_installer_free_string(html_ptr);
                      }
                      return S_OK;
                    })
                    .Get());
          })
          .Get());

  MSG msg{};
  while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
    TranslateMessage(&msg);
    DispatchMessageW(&msg);
  }

  g_ctx = nullptr;
  keeva_installer_destroy(engine);
  CoUninitialize();
  return 0;
}
