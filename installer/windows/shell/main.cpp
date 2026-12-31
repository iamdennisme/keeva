#include <windows.h>
#include <windowsx.h>
#include <d2d1.h>
#include <dwrite.h>
#include <dwmapi.h>
#include <objbase.h>
#include <shellapi.h>
#include <shobjidl.h>
#include <wrl/client.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <memory>
#include <string>
#include <thread>
#include <vector>

using Microsoft::WRL::ComPtr;

extern "C" {
struct InstallerHandle;
using InstallerProgressFn = void (*)(void* user_data, const char* json_utf8);
InstallerHandle* keeva_installer_create(int argc, const char* const* argv);
char* keeva_installer_initial_state_json(const InstallerHandle* handle);
char* keeva_installer_handle_message(InstallerHandle* handle, const char* json_utf8);
char* keeva_installer_handle_message_with_progress(InstallerHandle* handle,
                                                   const char* json_utf8,
                                                   InstallerProgressFn on_progress,
                                                   void* user_data);
int keeva_installer_run_silent(InstallerHandle* handle);
void keeva_installer_free_string(char* ptr);
void keeva_installer_destroy(InstallerHandle* handle);
}

namespace {

constexpr float kWindowWidthDip = 380.0f;
constexpr float kBaseHeightDip = 276.0f;
constexpr float kOptionsExtraHeightDip = 214.0f;
constexpr float kDirErrorExtraHeightDip = 42.0f;
constexpr int kPathEditControlId = 2001;
constexpr DWORD kDwmwaUseImmersiveDarkMode = 20;
constexpr DWORD kDwmwaWindowCornerPreference = 33;
constexpr DWORD kDwmwcpRound = 2;
constexpr UINT kMsgInstallerState = WM_APP + 1;
constexpr UINT kMsgInstallerClose = WM_APP + 2;

struct InstallerStrings {
  const wchar_t* locale_name;
  const wchar_t* install_title;
  const wchar_t* install_now;
  const wchar_t* custom_options;
  const wchar_t* install_scope;
  const wchar_t* scope_user;
  const wchar_t* scope_all;
  const wchar_t* install_location;
  const wchar_t* browse;
  const wchar_t* desktop_shortcut;
  const wchar_t* upgrade_title;
  const wchar_t* upgrade_now;
  const wchar_t* conflict_title;
  const wchar_t* conflict_body_uninstall;
  const wchar_t* conflict_body_install;
  const wchar_t* cancel;
  const wchar_t* close_and_continue;
  const wchar_t* progress_upgrade;
  const wchar_t* progress_uninstall;
  const wchar_t* progress_install;
  const wchar_t* done_upgrade;
  const wchar_t* done_uninstall;
  const wchar_t* done_install;
  const wchar_t* done;
  const wchar_t* open_keeva;
  const wchar_t* uninstall_title;
  const wchar_t* uninstall_body;
  const wchar_t* uninstall_btn;
};

constexpr InstallerStrings kStringsEn{
    L"en-US",
    L"Install Keeva",
    L"Install Now",
    L"Custom options",
    L"Install scope",
    L"Just for me",
    L"All users",
    L"Install location",
    L"Browse\u2026",
    L"Create desktop shortcut",
    L"Update Keeva",
    L"Update Now",
    L"Keeva is running",
    L"Close it to continue uninstalling.",
    L"Close it to continue installing.",
    L"Cancel",
    L"Close and continue",
    L"Updating Keeva",
    L"Uninstalling Keeva",
    L"Installing Keeva",
    L"Update complete",
    L"Uninstall complete",
    L"Install complete",
    L"Done",
    L"Open Keeva",
    L"Uninstall Keeva",
    L"Removes only the app. Your vaults are unaffected.",
    L"Uninstall",
};

constexpr InstallerStrings kStringsZh{
    L"zh-CN",
    L"安装 Keeva",
    L"立即安装",
    L"自定义选项",
    L"安装范围",
    L"仅为我安装",
    L"所有用户",
    L"安装位置",
    L"浏览…",
    L"创建桌面快捷方式",
    L"更新 Keeva",
    L"立即更新",
    L"Keeva 正在运行",
    L"关闭后即可继续卸载",
    L"关闭后即可继续安装",
    L"取消",
    L"关闭并继续",
    L"正在更新 Keeva",
    L"正在卸载 Keeva",
    L"正在安装 Keeva",
    L"更新完成",
    L"卸载完成",
    L"安装完成",
    L"完成",
    L"打开 Keeva",
    L"卸载 Keeva",
    L"仅移除应用程序，你的密码库文件不受影响",
    L"卸载",
};

const InstallerStrings& LocalizedStrings() {
  static const bool is_zh = PRIMARYLANGID(GetUserDefaultUILanguage()) == LANG_CHINESE;
  return is_zh ? kStringsZh : kStringsEn;
}

// Minimal UTF-8 JSON value + parser (handles objects, strings with \uXXXX escapes, numbers, bools, null).
struct JsonValue {
  enum class Kind { Null, Bool, Number, String, Array, Object };
  Kind kind = Kind::Null;
  bool bool_val = false;
  double num_val = 0.0;
  std::string str_val;
  std::map<std::string, JsonValue> obj_val;

  const JsonValue* Get(const char* key) const {
    if (kind != Kind::Object) return nullptr;
    auto it = obj_val.find(key);
    return it == obj_val.end() ? nullptr : &it->second;
  }
  std::string AsString(const std::string& fallback = {}) const {
    return kind == Kind::String ? str_val : fallback;
  }
  bool AsBool(bool fallback = false) const {
    return kind == Kind::Bool ? bool_val : fallback;
  }
  double AsNumber(double fallback = 0.0) const {
    return kind == Kind::Number ? num_val : fallback;
  }
};

void AppendUtf8CodePoint(std::string& out, uint32_t cp) {
  if (cp <= 0x7F) {
    out.push_back(static_cast<char>(cp));
  } else if (cp <= 0x7FF) {
    out.push_back(static_cast<char>(0xC0 | ((cp >> 6) & 0x1F)));
    out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
  } else if (cp <= 0xFFFF) {
    out.push_back(static_cast<char>(0xE0 | ((cp >> 12) & 0x0F)));
    out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
    out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
  } else if (cp <= 0x10FFFF) {
    out.push_back(static_cast<char>(0xF0 | ((cp >> 18) & 0x07)));
    out.push_back(static_cast<char>(0x80 | ((cp >> 12) & 0x3F)));
    out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
    out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
  }
}

class JsonParser {
 public:
  explicit JsonParser(const std::string& src) : s_(src) {}

  bool Parse(JsonValue& out) {
    SkipWs();
    if (!ParseValue(out)) return false;
    SkipWs();
    return pos_ == s_.size();
  }

 private:
  const std::string& s_;
  size_t pos_ = 0;

  void SkipWs() {
    while (pos_ < s_.size() && (s_[pos_] == ' ' || s_[pos_] == '\t' || s_[pos_] == '\r' || s_[pos_] == '\n')) {
      ++pos_;
    }
  }
  bool Match(const char* lit) {
    const size_t n = std::strlen(lit);
    if (pos_ + n <= s_.size() && std::memcmp(s_.data() + pos_, lit, n) == 0) {
      pos_ += n;
      return true;
    }
    return false;
  }
  bool ParseHex4(uint32_t& out) {
    if (pos_ + 4 > s_.size()) return false;
    uint32_t v = 0;
    for (int i = 0; i < 4; ++i) {
      char c = s_[pos_++];
      v <<= 4;
      if (c >= '0' && c <= '9') v |= static_cast<uint32_t>(c - '0');
      else if (c >= 'a' && c <= 'f') v |= static_cast<uint32_t>(10 + c - 'a');
      else if (c >= 'A' && c <= 'F') v |= static_cast<uint32_t>(10 + c - 'A');
      else return false;
    }
    out = v;
    return true;
  }
  bool ParseString(std::string& out) {
    if (pos_ >= s_.size() || s_[pos_] != '"') return false;
    ++pos_;
    out.clear();
    while (pos_ < s_.size()) {
      char c = s_[pos_++];
      if (c == '"') return true;
      if (c == '\\') {
        if (pos_ >= s_.size()) return false;
        char esc = s_[pos_++];
        switch (esc) {
          case '"': out.push_back('"'); break;
          case '\\': out.push_back('\\'); break;
          case '/': out.push_back('/'); break;
          case 'b': out.push_back('\b'); break;
          case 'f': out.push_back('\f'); break;
          case 'n': out.push_back('\n'); break;
          case 'r': out.push_back('\r'); break;
          case 't': out.push_back('\t'); break;
          case 'u': {
            uint32_t cp = 0;
            if (!ParseHex4(cp)) return false;
            if (cp >= 0xD800 && cp <= 0xDBFF) {
              if (pos_ + 2 > s_.size() || s_[pos_] != '\\' || s_[pos_ + 1] != 'u') return false;
              pos_ += 2;
              uint32_t low = 0;
              if (!ParseHex4(low) || low < 0xDC00 || low > 0xDFFF) return false;
              cp = 0x10000 + (((cp - 0xD800) << 10) | (low - 0xDC00));
            } else if (cp >= 0xDC00 && cp <= 0xDFFF) {
              return false;
            }
            AppendUtf8CodePoint(out, cp);
            break;
          }
          default: return false;
        }
      } else {
        out.push_back(c);
      }
    }
    return false;
  }
  bool ParseNumber(double& out) {
    const char* start = s_.c_str() + pos_;
    char* end = nullptr;
    out = std::strtod(start, &end);
    if (end == start || !std::isfinite(out)) return false;
    pos_ = static_cast<size_t>(end - s_.c_str());
    return true;
  }
  bool ParseArray() {
    ++pos_;
    SkipWs();
    if (pos_ < s_.size() && s_[pos_] == ']') { ++pos_; return true; }
    for (;;) {
      SkipWs();
      JsonValue v;
      if (!ParseValue(v)) return false;
      SkipWs();
      if (pos_ >= s_.size()) return false;
      if (s_[pos_] == ']') { ++pos_; return true; }
      if (s_[pos_] != ',') return false;
      ++pos_;
    }
  }
  bool ParseObject(std::map<std::string, JsonValue>& out) {
    ++pos_;
    out.clear();
    SkipWs();
    if (pos_ < s_.size() && s_[pos_] == '}') { ++pos_; return true; }
    for (;;) {
      SkipWs();
      std::string key;
      if (!ParseString(key)) return false;
      SkipWs();
      if (pos_ >= s_.size() || s_[pos_] != ':') return false;
      ++pos_;
      SkipWs();
      JsonValue v;
      if (!ParseValue(v)) return false;
      out.emplace(std::move(key), std::move(v));
      SkipWs();
      if (pos_ >= s_.size()) return false;
      if (s_[pos_] == '}') { ++pos_; return true; }
      if (s_[pos_] != ',') return false;
      ++pos_;
    }
  }
  bool ParseValue(JsonValue& out) {
    if (pos_ >= s_.size()) return false;
    char c = s_[pos_];
    if (c == '{') { out.kind = JsonValue::Kind::Object; return ParseObject(out.obj_val); }
    if (c == '[') { out.kind = JsonValue::Kind::Array; return ParseArray(); }
    if (c == '"') { out.kind = JsonValue::Kind::String; return ParseString(out.str_val); }
    if (Match("true")) { out.kind = JsonValue::Kind::Bool; out.bool_val = true; return true; }
    if (Match("false")) { out.kind = JsonValue::Kind::Bool; out.bool_val = false; return true; }
    if (Match("null")) { out.kind = JsonValue::Kind::Null; return true; }
    out.kind = JsonValue::Kind::Number;
    return ParseNumber(out.num_val);
  }
};

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return {};
  const int len = WideCharToMultiByte(CP_UTF8, 0, wide.c_str(), -1, nullptr, 0, nullptr, nullptr);
  if (len <= 1) return {};
  std::string out(static_cast<size_t>(len - 1), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.c_str(), -1, out.data(), len, nullptr, nullptr);
  return out;
}

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return {};
  const int len = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, nullptr, 0);
  if (len <= 1) return {};
  std::wstring out(static_cast<size_t>(len - 1), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, out.data(), len);
  return out;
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

D2D1_COLOR_F Hex(uint32_t rgb, float alpha = 1.0f) {
  return D2D1::ColorF(
      ((rgb >> 16) & 0xFF) / 255.0f,
      ((rgb >> 8) & 0xFF) / 255.0f,
      (rgb & 0xFF) / 255.0f,
      alpha);
}

D2D1_COLOR_F Lighten(D2D1_COLOR_F c, float amount) {
  return D2D1::ColorF(
      std::min(1.0f, c.r + (1.0f - c.r) * amount),
      std::min(1.0f, c.g + (1.0f - c.g) * amount),
      std::min(1.0f, c.b + (1.0f - c.b) * amount),
      c.a);
}

D2D1_COLOR_F Darken(D2D1_COLOR_F c, float amount) {
  return D2D1::ColorF(c.r * (1.0f - amount), c.g * (1.0f - amount), c.b * (1.0f - amount), c.a);
}

struct Palette {
  D2D1_COLOR_F surface;
  D2D1_COLOR_F container;
  D2D1_COLOR_F container_high;
  D2D1_COLOR_F hover;
  D2D1_COLOR_F text;
  D2D1_COLOR_F muted;
  D2D1_COLOR_F outline;
  D2D1_COLOR_F primary;
  D2D1_COLOR_F on_primary;
  D2D1_COLOR_F teal_c;
  D2D1_COLOR_F on_teal_c;
  D2D1_COLOR_F error;
  D2D1_COLOR_F on_error;
  D2D1_COLOR_F wash;
  D2D1_COLOR_F track_idle;
  D2D1_COLOR_F close_hover;
  D2D1_COLOR_F seg_active;
  D2D1_COLOR_F icon_shadow;
  D2D1_COLOR_F icon_rim;
  D2D1_COLOR_F thumb_off;
  D2D1_COLOR_F thumb_on;
};

Palette GetPalette(bool dark) {
  if (dark) {
    return Palette{
        Hex(0x1F2229),               // surface
        Hex(0x17191F),               // container
        Hex(0x292D37),               // container-high
        Hex(0x242832),               // hover
        Hex(0xDCDFE8),               // on-surface
        Hex(0x959CAB),               // on-surface-variant
        Hex(0x303542),               // outline
        Hex(0x74A3E8),               // primary
        Hex(0x0C2247),               // on-primary
        Hex(0x1A3C3A),               // teal-c
        Hex(0xB8E6E0),               // on-teal-c
        Hex(0xFFB3BD),               // error
        Hex(0x410013),               // on-error
        Hex(0x74A3E8, 0.065f),       // wash
        Hex(0xF0F2F7, 0.16f),        // track-idle
        Hex(0xFFFFFF, 0.08f),        // close-hover
        Hex(0x292D37),               // seg-active
        Hex(0x000000, 0.50f),        // icon-shadow
        Hex(0xFFFFFF, 0.20f),        // icon-rim
        Hex(0xFFFFFF, 1.0f),         // thumb-off
        Hex(0x0C2247, 1.0f),         // thumb-on
    };
  }
  return Palette{
      Hex(0xFFFFFF),                 // surface
      Hex(0xF5F6F8),                 // container
      Hex(0xECEDF1),                 // container-high
      Hex(0xF0F2F5),                 // hover
      Hex(0x16181D),                 // on-surface
      Hex(0x5E6573),                 // on-surface-variant
      Hex(0xE4E6EC),                 // outline
      Hex(0x195DDD),                 // primary
      Hex(0xFFFFFF),                 // on-primary
      Hex(0xCCF4EE),                 // teal-c
      Hex(0x004742),                 // on-teal-c
      Hex(0xB02A3C),                 // error
      Hex(0xFFFFFF),                 // on-error
      Hex(0x195DDD, 0.04f),          // wash
      Hex(0x16181D, 0.14f),          // track-idle
      Hex(0x16181D, 0.06f),          // close-hover
      Hex(0xFFFFFF),                 // seg-active
      Hex(0x0A0E16, 0.18f),          // icon-shadow
      Hex(0xFFFFFF, 0.10f),          // icon-rim
      Hex(0xFFFFFF, 1.0f),           // thumb-off
      Hex(0xFFFFFF, 1.0f),           // thumb-on
  };
}

enum class Screen { Install, Upgrade, Conflict, Progress, Done, Uninstall, Error };
enum class DoneKind { Install, Upgrade, Uninstall };
enum class ControlId {
  None,
  Close,
  InstallBtn,
  ToggleOptions,
  ScopeUser,
  ScopeAll,
  PathBox,
  Browse,
  ShortcutSwitch,
  UpgradeBtn,
  ConflictCancel,
  ConflictContinue,
  DoneLaunch,
  DoneFinish,
  UninstallCancel,
  UninstallBtn,
  ErrorClose,
};

struct HitTarget {
  ControlId id = ControlId::None;
  D2D1_RECT_F rect{};
};

struct UiState {
  Screen screen = Screen::Install;
  std::string version;
  std::string previous_version;
  bool all_users = false;
  std::string install_dir;
  std::string dir_error;
  bool desktop_shortcut = false;
  int progress = 0;
  std::string stage;
  DoneKind done_kind = DoneKind::Install;
  std::string error_title;
  std::string error_message;
};

void ApplyStateJson(UiState& st, const std::string& json) {
  JsonValue root;
  if (!JsonParser(json).Parse(root)) return;
  const JsonValue* s = root.Get("state");
  if (!s) s = &root;
  if (s->kind != JsonValue::Kind::Object) return;

  if (const auto* v = s->Get("screen")) {
    const std::string name = v->AsString();
    if (name == "install") st.screen = Screen::Install;
    else if (name == "upgrade") st.screen = Screen::Upgrade;
    else if (name == "conflict") st.screen = Screen::Conflict;
    else if (name == "progress") st.screen = Screen::Progress;
    else if (name == "done") st.screen = Screen::Done;
    else if (name == "uninstall") st.screen = Screen::Uninstall;
    else if (name == "error") st.screen = Screen::Error;
  }
  if (const auto* v = s->Get("version")) st.version = v->AsString(st.version);
  if (const auto* v = s->Get("previousVersion")) {
    st.previous_version = v->kind == JsonValue::Kind::String ? v->str_val : std::string();
  }
  if (const auto* v = s->Get("scope")) st.all_users = (v->AsString() == "allUsers");
  if (const auto* v = s->Get("installDir")) st.install_dir = v->AsString();
  if (const auto* v = s->Get("dirError")) st.dir_error = v->AsString();
  if (const auto* v = s->Get("desktopShortcut")) st.desktop_shortcut = v->AsBool();
  if (const auto* v = s->Get("progress")) {
    st.progress = std::clamp(static_cast<int>(std::lround(v->AsNumber())), 0, 100);
  }
  if (const auto* v = s->Get("stage")) st.stage = v->AsString();
  if (const auto* v = s->Get("doneKind")) {
    const std::string dk = v->AsString();
    if (dk == "upgrade") st.done_kind = DoneKind::Upgrade;
    else if (dk == "uninstall") st.done_kind = DoneKind::Uninstall;
    else st.done_kind = DoneKind::Install;
  }
  if (const auto* v = s->Get("errorTitle")) st.error_title = v->AsString();
  if (const auto* v = s->Get("errorMessage")) st.error_message = v->AsString();
}

struct AppContext {
  HWND hwnd = nullptr;
  HWND path_edit = nullptr;
  HFONT path_edit_font = nullptr;
  HBRUSH path_edit_bg_brush = nullptr;
  bool path_edit_focused = false;
  bool updating_path_edit = false;
  InstallerHandle* engine = nullptr;
  UINT dpi = 96;
  bool dark = false;
  bool options_open = false;
  bool tracking_mouse = false;
  ControlId hover_id = ControlId::None;
  ControlId press_id = ControlId::None;
  UiState state;
  std::vector<HitTarget> hits;
  std::atomic<bool> busy{false};
  std::thread worker;

  ComPtr<ID2D1Factory> d2d_factory;
  ComPtr<ID2D1HwndRenderTarget> rt;
  ComPtr<ID2D1SolidColorBrush> brush;
  ComPtr<IDWriteFactory> dw_factory;
  std::wstring font_family;
  ComPtr<IDWriteTextFormat> fmt_title;
  ComPtr<IDWriteTextFormat> fmt_body;
  ComPtr<IDWriteTextFormat> fmt_btn;
  ComPtr<IDWriteTextFormat> fmt_btn_regular;
  ComPtr<IDWriteTextFormat> fmt_small;
  ComPtr<IDWriteTextFormat> fmt_small_med;
  ComPtr<IDWriteTextFormat> fmt_small_left;
  ComPtr<IDWriteTextFormat> fmt_small_right;
  ComPtr<IDWriteTextFormat> fmt_small_error;
  ComPtr<IDWriteTextFormat> fmt_mono;
  ComPtr<IDWriteTextFormat> fmt_error_msg;

  // Cached Keeva K4 vector geometries in 1024x1024 coordinate space.
  ComPtr<ID2D1PathGeometry> geo_leg;
  ComPtr<ID2D1PathGeometry> geo_pillar;
  ComPtr<ID2D1PathGeometry> geo_ribbon;
};

AppContext* g_ctx = nullptr;

float DesiredHeightDip(const AppContext& ctx) {
  if (ctx.state.screen == Screen::Install && ctx.options_open) {
    const float err_extra = ctx.state.dir_error.empty() ? 0.0f : kDirErrorExtraHeightDip;
    return kBaseHeightDip + kOptionsExtraHeightDip + err_extra;
  }
  return kBaseHeightDip;
}

D2D1_RECT_F PathBoxDipRect(const AppContext& ctx) {
  const float mark_top = ctx.options_open ? 28.0f : 38.0f;
  const float card_left = 28.0f;
  const float card_right = kWindowWidthDip - 28.0f;
  const float card_top = mark_top + 230.0f;
  const float lx = card_left + 14.0f;
  const float rx = card_right - 14.0f;
  const float browse_left = rx - 74.0f;
  const float y = card_top + 104.0f;
  return D2D1::RectF(lx, y, browse_left - 8.0f, y + 30.0f);
}

COLORREF ColorRefFromD2D(D2D1_COLOR_F c) {
  auto ch = [](float v) -> BYTE {
    return static_cast<BYTE>(std::clamp(static_cast<int>(std::lround(v * 255.0f)), 0, 255));
  };
  return RGB(ch(c.r), ch(c.g), ch(c.b));
}

void UpdatePathEditBrush(AppContext& ctx) {
  if (ctx.path_edit_bg_brush) {
    DeleteObject(ctx.path_edit_bg_brush);
    ctx.path_edit_bg_brush = nullptr;
  }
  const Palette pal = GetPalette(ctx.dark);
  ctx.path_edit_bg_brush = CreateSolidBrush(ColorRefFromD2D(pal.surface));
}

void UpdatePathEditFont(AppContext& ctx) {
  if (!ctx.path_edit) return;
  const int height = -MulDiv(12, static_cast<int>(ctx.dpi), 96);
  HFONT next = CreateFontW(height, 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
                           OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY,
                           FIXED_PITCH | FF_MODERN, L"Consolas");
  if (!next) return;
  SendMessageW(ctx.path_edit, WM_SETFONT, reinterpret_cast<WPARAM>(next), TRUE);
  if (ctx.path_edit_font) {
    DeleteObject(ctx.path_edit_font);
  }
  ctx.path_edit_font = next;
}

std::wstring ReadPathEditText(HWND edit) {
  if (!edit) return {};
  const int len = GetWindowTextLengthW(edit);
  if (len <= 0) return {};
  std::wstring buf(static_cast<size_t>(len) + 1, L'\0');
  const int copied = GetWindowTextW(edit, buf.data(), len + 1);
  if (copied <= 0) return {};
  buf.resize(static_cast<size_t>(copied));
  return buf;
}

void SyncPathEdit(AppContext& ctx, bool sync_text = true) {
  if (!ctx.path_edit) return;
  if (ctx.state.screen == Screen::Install && ctx.options_open) {
    const D2D1_RECT_F box = PathBoxDipRect(ctx);
    const float inner_h_dip = 18.0f;
    const float inner_top = (box.top + box.bottom - inner_h_dip) * 0.5f;
    const int x = MulDiv(static_cast<int>(std::lround(box.left + 8.0f)), static_cast<int>(ctx.dpi), 96);
    const int y = MulDiv(static_cast<int>(std::lround(inner_top)), static_cast<int>(ctx.dpi), 96);
    const int w = std::max(1, MulDiv(static_cast<int>(std::lround((box.right - box.left) - 16.0f)),
                                     static_cast<int>(ctx.dpi), 96));
    const int h = std::max(1, MulDiv(static_cast<int>(std::lround(inner_h_dip)),
                                     static_cast<int>(ctx.dpi), 96));
    SetWindowPos(ctx.path_edit, nullptr, x, y, w, h, SWP_NOZORDER | SWP_NOACTIVATE | SWP_SHOWWINDOW);
    EnableWindow(ctx.path_edit, ctx.busy.load() ? FALSE : TRUE);
    if (sync_text) {
      const std::wstring desired = Utf8ToWide(ctx.state.install_dir);
      if (ReadPathEditText(ctx.path_edit) != desired) {
        ctx.updating_path_edit = true;
        SetWindowTextW(ctx.path_edit, desired.c_str());
        ctx.updating_path_edit = false;
      }
    }
  } else {
    ShowWindow(ctx.path_edit, SW_HIDE);
  }
}

void ApplyWindowTheme(AppContext& ctx) {
  ctx.dark = IsSystemDarkMode();
  const BOOL dark_attr = ctx.dark ? TRUE : FALSE;
  DwmSetWindowAttribute(ctx.hwnd, kDwmwaUseImmersiveDarkMode, &dark_attr, sizeof(dark_attr));
  const DWORD corner = kDwmwcpRound;
  DwmSetWindowAttribute(ctx.hwnd, kDwmwaWindowCornerPreference, &corner, sizeof(corner));
  UpdatePathEditBrush(ctx);
}

void SyncWindowSize(AppContext& ctx) {
  const float h_dip = DesiredHeightDip(ctx);
  const int w = MulDiv(static_cast<int>(kWindowWidthDip), static_cast<int>(ctx.dpi), 96);
  const int h = MulDiv(static_cast<int>(h_dip), static_cast<int>(ctx.dpi), 96);
  RECT rect{};
  GetWindowRect(ctx.hwnd, &rect);
  const int cur_w = rect.right - rect.left;
  const int cur_h = rect.bottom - rect.top;
  if (cur_w == w && cur_h == h) return;
  const int cx = (rect.left + rect.right) / 2;
  const int cy = (rect.top + rect.bottom) / 2;
  SetWindowPos(ctx.hwnd, nullptr, cx - w / 2, cy - h / 2, w, h, SWP_NOZORDER | SWP_NOACTIVATE);
  if (ctx.rt) {
    ctx.rt->Resize(D2D1::SizeU(static_cast<UINT32>(w), static_cast<UINT32>(h)));
  }
}

std::wstring PickFontFamily(IDWriteFactory* dw) {
  ComPtr<IDWriteFontCollection> coll;
  if (SUCCEEDED(dw->GetSystemFontCollection(&coll))) {
    const wchar_t* candidates[] = {L"MiSans", L"Segoe UI Variable Text", L"Microsoft YaHei UI", L"Segoe UI"};
    for (const wchar_t* name : candidates) {
      UINT32 idx = 0;
      BOOL exists = FALSE;
      if (SUCCEEDED(coll->FindFamilyName(name, &idx, &exists)) && exists) {
        return name;
      }
    }
  }
  return L"Microsoft YaHei UI";
}

void BuildKeevaMarkGeometries(AppContext& ctx) {
  auto make_geo = [&](ComPtr<ID2D1PathGeometry>& out, auto&& build) {
    ComPtr<ID2D1PathGeometry> geo;
    if (FAILED(ctx.d2d_factory->CreatePathGeometry(&geo))) return;
    ComPtr<ID2D1GeometrySink> sink;
    if (FAILED(geo->Open(&sink))) return;
    build(sink.Get());
    if (SUCCEEDED(sink->Close())) {
      out = std::move(geo);
    }
  };
  // Exact Keeva K4 paths from design/keeva_icon.svg (with translate(8, 0)).
  make_geo(ctx.geo_leg, [](ID2D1GeometrySink* s) {
    s->BeginFigure(D2D1::Point2F(462, 462), D2D1_FIGURE_BEGIN_FILLED);
    s->AddBezier(D2D1::BezierSegment(D2D1::Point2F(548, 536), D2D1::Point2F(640, 620), D2D1::Point2F(724, 708)));
    s->AddBezier(D2D1::BezierSegment(D2D1::Point2F(750, 734), D2D1::Point2F(740, 768), D2D1::Point2F(706, 768)));
    s->AddLine(D2D1::Point2F(642, 768));
    s->AddBezier(D2D1::BezierSegment(D2D1::Point2F(618, 768), D2D1::Point2F(600, 756), D2D1::Point2F(584, 738)));
    s->AddBezier(D2D1::BezierSegment(D2D1::Point2F(522, 668), D2D1::Point2F(464, 600), D2D1::Point2F(412, 544)));
    s->AddLine(D2D1::Point2F(412, 462));
    s->EndFigure(D2D1_FIGURE_END_CLOSED);
  });
  make_geo(ctx.geo_pillar, [](ID2D1GeometrySink* s) {
    s->BeginFigure(D2D1::Point2F(298, 294), D2D1_FIGURE_BEGIN_FILLED);
    s->AddBezier(D2D1::BezierSegment(D2D1::Point2F(298, 268), D2D1::Point2F(320, 256), D2D1::Point2F(348, 256)));
    s->AddLine(D2D1::Point2F(400, 256));
    s->AddBezier(D2D1::BezierSegment(D2D1::Point2F(420, 256), D2D1::Point2F(432, 270), D2D1::Point2F(432, 290)));
    s->AddLine(D2D1::Point2F(432, 734));
    s->AddBezier(D2D1::BezierSegment(D2D1::Point2F(432, 754), D2D1::Point2F(420, 768), D2D1::Point2F(400, 768)));
    s->AddLine(D2D1::Point2F(348, 768));
    s->AddBezier(D2D1::BezierSegment(D2D1::Point2F(320, 768), D2D1::Point2F(298, 756), D2D1::Point2F(298, 730)));
    s->EndFigure(D2D1_FIGURE_END_CLOSED);
  });
  make_geo(ctx.geo_ribbon, [](ID2D1GeometrySink* s) {
    s->BeginFigure(D2D1::Point2F(738, 258), D2D1_FIGURE_BEGIN_FILLED);
    s->AddBezier(D2D1::BezierSegment(D2D1::Point2F(684, 250), D2D1::Point2F(626, 274), D2D1::Point2F(570, 326)));
    s->AddBezier(D2D1::BezierSegment(D2D1::Point2F(512, 380), D2D1::Point2F(458, 444), D2D1::Point2F(406, 504)));
    s->AddBezier(D2D1::BezierSegment(D2D1::Point2F(370, 546), D2D1::Point2F(334, 584), D2D1::Point2F(302, 616)));
    s->AddBezier(D2D1::BezierSegment(D2D1::Point2F(356, 624), D2D1::Point2F(414, 600), D2D1::Point2F(470, 548)));
    s->AddBezier(D2D1::BezierSegment(D2D1::Point2F(528, 494), D2D1::Point2F(582, 430), D2D1::Point2F(634, 370)));
    s->AddBezier(D2D1::BezierSegment(D2D1::Point2F(670, 328), D2D1::Point2F(706, 290), D2D1::Point2F(738, 258)));
    s->EndFigure(D2D1_FIGURE_END_CLOSED);
  });
}

bool InitGraphics(AppContext& ctx) {
  if (FAILED(D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, ctx.d2d_factory.GetAddressOf()))) {
    return false;
  }
  if (FAILED(DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, __uuidof(IDWriteFactory),
                                 reinterpret_cast<IUnknown**>(ctx.dw_factory.GetAddressOf())))) {
    return false;
  }
  ctx.font_family = PickFontFamily(ctx.dw_factory.Get());

  const InstallerStrings& str = LocalizedStrings();
  auto make_fmt = [&](ComPtr<IDWriteTextFormat>& out, const wchar_t* family,
                      DWRITE_FONT_WEIGHT weight, float size,
                      DWRITE_TEXT_ALIGNMENT align,
                      DWRITE_PARAGRAPH_ALIGNMENT valign = DWRITE_PARAGRAPH_ALIGNMENT_CENTER,
                      bool wrap = false, bool ellipsis = false) -> bool {
    if (FAILED(ctx.dw_factory->CreateTextFormat(
            family, nullptr, weight, DWRITE_FONT_STYLE_NORMAL,
            DWRITE_FONT_STRETCH_NORMAL, size, str.locale_name, out.GetAddressOf()))) {
      return false;
    }
    out->SetTextAlignment(align);
    out->SetParagraphAlignment(valign);
    out->SetWordWrapping(wrap ? DWRITE_WORD_WRAPPING_WRAP : DWRITE_WORD_WRAPPING_NO_WRAP);
    if (ellipsis) {
      DWRITE_TRIMMING trimming{DWRITE_TRIMMING_GRANULARITY_CHARACTER, 0, 0};
      ComPtr<IDWriteInlineObject> sign;
      if (SUCCEEDED(ctx.dw_factory->CreateEllipsisTrimmingSign(out.Get(), sign.GetAddressOf()))) {
        out->SetTrimming(&trimming, sign.Get());
      }
    }
    return true;
  };
  const wchar_t* ff = ctx.font_family.c_str();
  if (!make_fmt(ctx.fmt_title, ff, DWRITE_FONT_WEIGHT_SEMI_BOLD, 20.0f, DWRITE_TEXT_ALIGNMENT_CENTER) ||
      !make_fmt(ctx.fmt_body, ff, DWRITE_FONT_WEIGHT_NORMAL, 12.0f, DWRITE_TEXT_ALIGNMENT_CENTER) ||
      !make_fmt(ctx.fmt_btn, ff, DWRITE_FONT_WEIGHT_MEDIUM, 14.0f, DWRITE_TEXT_ALIGNMENT_CENTER) ||
      !make_fmt(ctx.fmt_btn_regular, ff, DWRITE_FONT_WEIGHT_NORMAL, 14.0f, DWRITE_TEXT_ALIGNMENT_CENTER) ||
      !make_fmt(ctx.fmt_small, ff, DWRITE_FONT_WEIGHT_NORMAL, 12.0f, DWRITE_TEXT_ALIGNMENT_CENTER) ||
      !make_fmt(ctx.fmt_small_med, ff, DWRITE_FONT_WEIGHT_MEDIUM, 12.0f, DWRITE_TEXT_ALIGNMENT_CENTER) ||
      !make_fmt(ctx.fmt_small_left, ff, DWRITE_FONT_WEIGHT_MEDIUM, 12.0f, DWRITE_TEXT_ALIGNMENT_LEADING) ||
      !make_fmt(ctx.fmt_small_right, ff, DWRITE_FONT_WEIGHT_NORMAL, 12.0f, DWRITE_TEXT_ALIGNMENT_TRAILING) ||
      !make_fmt(ctx.fmt_small_error, ff, DWRITE_FONT_WEIGHT_NORMAL, 11.0f,
                DWRITE_TEXT_ALIGNMENT_LEADING, DWRITE_PARAGRAPH_ALIGNMENT_NEAR, true, false) ||
      !make_fmt(ctx.fmt_mono, L"Consolas", DWRITE_FONT_WEIGHT_NORMAL, 12.0f,
                DWRITE_TEXT_ALIGNMENT_LEADING, DWRITE_PARAGRAPH_ALIGNMENT_CENTER, false, true) ||
      !make_fmt(ctx.fmt_error_msg, ff, DWRITE_FONT_WEIGHT_NORMAL, 12.0f,
                DWRITE_TEXT_ALIGNMENT_CENTER, DWRITE_PARAGRAPH_ALIGNMENT_NEAR, true, false)) {
    return false;
  }

  BuildKeevaMarkGeometries(ctx);
  return true;
}

bool EnsureRenderTarget(AppContext& ctx) {
  if (ctx.rt) return true;
  RECT client{};
  GetClientRect(ctx.hwnd, &client);
  D2D1_SIZE_U size = D2D1::SizeU(
      static_cast<UINT32>(std::max<LONG>(1, client.right - client.left)),
      static_cast<UINT32>(std::max<LONG>(1, client.bottom - client.top)));
  D2D1_RENDER_TARGET_PROPERTIES props = D2D1::RenderTargetProperties(
      D2D1_RENDER_TARGET_TYPE_DEFAULT,
      D2D1::PixelFormat(DXGI_FORMAT_UNKNOWN, D2D1_ALPHA_MODE_IGNORE),
      static_cast<float>(ctx.dpi), static_cast<float>(ctx.dpi));
  if (FAILED(ctx.d2d_factory->CreateHwndRenderTarget(
          props, D2D1::HwndRenderTargetProperties(ctx.hwnd, size), ctx.rt.GetAddressOf()))) {
    return false;
  }
  ctx.rt->SetAntialiasMode(D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
  ctx.rt->SetTextAntialiasMode(D2D1_TEXT_ANTIALIAS_MODE_CLEARTYPE);
  if (FAILED(ctx.rt->CreateSolidColorBrush(Hex(0xFFFFFF), ctx.brush.GetAddressOf())) || !ctx.brush) {
    ctx.rt.Reset();
    return false;
  }
  return true;
}

void DrawTextBox(AppContext& ctx, const std::wstring& text, IDWriteTextFormat* fmt,
                 D2D1_RECT_F rect, D2D1_COLOR_F color) {
  if (!fmt || text.empty()) return;
  ctx.brush->SetColor(color);
  ctx.rt->DrawText(text.c_str(), static_cast<UINT32>(text.size()), fmt, rect, ctx.brush.Get(),
                   D2D1_DRAW_TEXT_OPTIONS_CLIP);
}

void DrawKeevaMark(AppContext& ctx, float cx, float top, float size, const Palette& pal) {
  const float x = cx - size * 0.5f;
  const float r = size * (224.0f / 1024.0f);
  // Subtle soft drop shadow below squircle.
  for (int i = 0; i < 3; ++i) {
    const float expand = 1.5f + i * 2.2f;
    const float dy = 2.0f + i * 2.0f;
    const float alpha = pal.icon_shadow.a * (0.45f - i * 0.12f);
    D2D1_ROUNDED_RECT sr = D2D1::RoundedRect(
        D2D1::RectF(x - expand * 0.5f, top + dy - expand * 0.2f,
                    x + size + expand * 0.5f, top + size + dy + expand * 0.35f),
        r + expand * 0.35f, r + expand * 0.35f);
    ctx.brush->SetColor(D2D1::ColorF(pal.icon_shadow.r, pal.icon_shadow.g, pal.icon_shadow.b, alpha));
    ctx.rt->FillRoundedRectangle(sr, ctx.brush.Get());
  }

  D2D1_MATRIX_3X2_F old_tx;
  ctx.rt->GetTransform(&old_tx);
  const float scale = size / 1024.0f;
  ctx.rt->SetTransform(D2D1::Matrix3x2F::Scale(scale, scale) * D2D1::Matrix3x2F::Translation(x, top) * old_tx);

  // Squircle background clipped with rounded geometry.
  D2D1_ROUNDED_RECT clip_rr = D2D1::RoundedRect(D2D1::RectF(0, 0, 1024, 1024), 224, 224);
  ComPtr<ID2D1RoundedRectangleGeometry> clip_geo;
  if (SUCCEEDED(ctx.d2d_factory->CreateRoundedRectangleGeometry(clip_rr, clip_geo.GetAddressOf()))) {
    ComPtr<ID2D1Layer> layer;
    if (SUCCEEDED(ctx.rt->CreateLayer(layer.GetAddressOf()))) {
      ctx.rt->PushLayer(D2D1::LayerParameters(D2D1::InfiniteRect(), clip_geo.Get()), layer.Get());

      D2D1_GRADIENT_STOP bg_stops[3] = {
          {0.0f, Hex(0x202027)}, {0.46f, Hex(0x0C0C10)}, {1.0f, Hex(0x050507)}};
      ComPtr<ID2D1GradientStopCollection> bg_sc;
      ComPtr<ID2D1LinearGradientBrush> bg_brush;
      if (SUCCEEDED(ctx.rt->CreateGradientStopCollection(bg_stops, 3, bg_sc.GetAddressOf())) &&
          SUCCEEDED(ctx.rt->CreateLinearGradientBrush(
              D2D1::LinearGradientBrushProperties(D2D1::Point2F(120, 0), D2D1::Point2F(904, 1024)),
              bg_sc.Get(), bg_brush.GetAddressOf()))) {
        ctx.rt->FillRectangle(D2D1::RectF(0, 0, 1024, 1024), bg_brush.Get());
      }

      D2D1_GRADIENT_STOP rad_stops[3] = {
          {0.0f, Hex(0xFFFFFF, 0.14f)}, {0.52f, Hex(0x9A9EAD, 0.04f)}, {1.0f, Hex(0x000000, 0.0f)}};
      ComPtr<ID2D1GradientStopCollection> rad_sc;
      ComPtr<ID2D1RadialGradientBrush> rad_brush;
      if (SUCCEEDED(ctx.rt->CreateGradientStopCollection(rad_stops, 3, rad_sc.GetAddressOf())) &&
          SUCCEEDED(ctx.rt->CreateRadialGradientBrush(
              D2D1::RadialGradientBrushProperties(D2D1::Point2F(300, 240), D2D1::Point2F(0, 0), 680, 680),
              rad_sc.Get(), rad_brush.GetAddressOf()))) {
        ctx.rt->FillRectangle(D2D1::RectF(0, 0, 1024, 1024), rad_brush.Get());
      }

      // Lower leg.
      if (ctx.geo_leg) {
        D2D1_GRADIENT_STOP stops[3] = {
            {0.0f, Hex(0x9FA4B2)}, {0.58f, Hex(0xE4E6EE)}, {1.0f, Hex(0xB8BCC8)}};
        ComPtr<ID2D1GradientStopCollection> sc;
        ComPtr<ID2D1LinearGradientBrush> b;
        if (SUCCEEDED(ctx.rt->CreateGradientStopCollection(stops, 3, sc.GetAddressOf())) &&
            SUCCEEDED(ctx.rt->CreateLinearGradientBrush(
                D2D1::LinearGradientBrushProperties(D2D1::Point2F(420, 260), D2D1::Point2F(740, 764)),
                sc.Get(), b.GetAddressOf()))) {
          ctx.rt->FillGeometry(ctx.geo_leg.Get(), b.Get());
        }
      }
      // Left pillar.
      if (ctx.geo_pillar) {
        D2D1_GRADIENT_STOP stops[3] = {
            {0.0f, Hex(0xB8BCC8)}, {0.42f, Hex(0xE4E6EE)}, {1.0f, Hex(0x9FA4B2)}};
        ComPtr<ID2D1GradientStopCollection> sc;
        ComPtr<ID2D1LinearGradientBrush> b;
        if (SUCCEEDED(ctx.rt->CreateGradientStopCollection(stops, 3, sc.GetAddressOf())) &&
            SUCCEEDED(ctx.rt->CreateLinearGradientBrush(
                D2D1::LinearGradientBrushProperties(D2D1::Point2F(270, 260), D2D1::Point2F(420, 764)),
                sc.Get(), b.GetAddressOf()))) {
          ctx.rt->FillGeometry(ctx.geo_pillar.Get(), b.Get());
        }
      }
      // Diagonal S-ribbon.
      if (ctx.geo_ribbon) {
        D2D1_GRADIENT_STOP stops[3] = {
            {0.0f, Hex(0xFFFFFF)}, {0.5f, Hex(0xF1F2F6)}, {1.0f, Hex(0xFFFFFF)}};
        ComPtr<ID2D1GradientStopCollection> sc;
        ComPtr<ID2D1LinearGradientBrush> b;
        if (SUCCEEDED(ctx.rt->CreateGradientStopCollection(stops, 3, sc.GetAddressOf())) &&
            SUCCEEDED(ctx.rt->CreateLinearGradientBrush(
                D2D1::LinearGradientBrushProperties(D2D1::Point2F(300, 256), D2D1::Point2F(728, 768)),
                sc.Get(), b.GetAddressOf()))) {
          ctx.rt->FillGeometry(ctx.geo_ribbon.Get(), b.Get());
        }
      }

      // Concentric rim.
      ctx.brush->SetColor(pal.icon_rim);
      ctx.rt->DrawRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(8, 8, 1016, 1016), 216, 216),
                                   ctx.brush.Get(), 16.0f);
      ctx.rt->PopLayer();
    }
  }
  ctx.rt->SetTransform(old_tx);
}

void DrawCloseIcon(AppContext& ctx, float cx, float cy, D2D1_COLOR_F color) {
  ctx.brush->SetColor(color);
  const float d = 4.2f;
  ctx.rt->DrawLine(D2D1::Point2F(cx - d, cy - d), D2D1::Point2F(cx + d, cy + d), ctx.brush.Get(), 1.3f);
  ctx.rt->DrawLine(D2D1::Point2F(cx + d, cy - d), D2D1::Point2F(cx - d, cy + d), ctx.brush.Get(), 1.3f);
}

void DrawChevron(AppContext& ctx, float cx, float cy, bool open, D2D1_COLOR_F color) {
  ctx.brush->SetColor(color);
  const float dir = open ? -1.0f : 1.0f;
  ctx.rt->DrawLine(D2D1::Point2F(cx - 3.6f, cy - 1.6f * dir), D2D1::Point2F(cx, cy + 2.0f * dir), ctx.brush.Get(), 1.35f);
  ctx.rt->DrawLine(D2D1::Point2F(cx, cy + 2.0f * dir), D2D1::Point2F(cx + 3.6f, cy - 1.6f * dir), ctx.brush.Get(), 1.35f);
}

void DrawShield(AppContext& ctx, float cx, float cy, D2D1_COLOR_F color) {
  ComPtr<ID2D1PathGeometry> geo;
  if (FAILED(ctx.d2d_factory->CreatePathGeometry(&geo))) return;
  ComPtr<ID2D1GeometrySink> s;
  if (FAILED(geo->Open(&s))) return;
  s->BeginFigure(D2D1::Point2F(cx, cy - 5.6f), D2D1_FIGURE_BEGIN_FILLED);
  s->AddLine(D2D1::Point2F(cx + 4.4f, cy - 3.8f));
  s->AddLine(D2D1::Point2F(cx + 4.4f, cy - 0.3f));
  s->AddBezier(D2D1::BezierSegment(D2D1::Point2F(cx + 4.4f, cy + 2.6f), D2D1::Point2F(cx + 2.5f, cy + 4.7f), D2D1::Point2F(cx, cy + 5.7f)));
  s->AddBezier(D2D1::BezierSegment(D2D1::Point2F(cx - 2.5f, cy + 4.7f), D2D1::Point2F(cx - 4.4f, cy + 2.6f), D2D1::Point2F(cx - 4.4f, cy - 0.3f)));
  s->AddLine(D2D1::Point2F(cx - 4.4f, cy - 3.8f));
  s->EndFigure(D2D1_FIGURE_END_CLOSED);
  s->Close();
  ctx.brush->SetColor(color);
  ctx.rt->DrawGeometry(geo.Get(), ctx.brush.Get(), 1.35f);
}

void DrawFilledPillButton(AppContext& ctx, ControlId id, D2D1_RECT_F rect,
                          const std::wstring& label, D2D1_COLOR_F bg, D2D1_COLOR_F fg,
                          bool with_shield) {
  const bool hover = (ctx.hover_id == id);
  const bool press = (ctx.press_id == id);
  D2D1_RECT_F r = rect;
  if (press) {
    r.left += 1.0f; r.right -= 1.0f; r.top += 0.5f; r.bottom -= 0.5f;
  }
  const float rad = (r.bottom - r.top) * 0.5f;
  // Subtle elevation shadow.
  D2D1_ROUNDED_RECT sr = D2D1::RoundedRect(D2D1::RectF(r.left, r.top + 2.0f, r.right, r.bottom + 2.0f), rad, rad);
  ctx.brush->SetColor(D2D1::ColorF(0, 0, 0, ctx.dark ? 0.28f : 0.14f));
  ctx.rt->FillRoundedRectangle(sr, ctx.brush.Get());

  D2D1_COLOR_F fill = press ? Darken(bg, 0.06f) : (hover ? Lighten(bg, 0.08f) : bg);
  ctx.brush->SetColor(fill);
  ctx.rt->FillRoundedRectangle(D2D1::RoundedRect(r, rad, rad), ctx.brush.Get());

  if (with_shield) {
    const float mid_x = (r.left + r.right) * 0.5f;
    const float mid_y = (r.top + r.bottom) * 0.5f;
    DrawShield(ctx, mid_x - 35.0f, mid_y, fg);
    DrawTextBox(ctx, label, ctx.fmt_btn.Get(), D2D1::RectF(r.left + 12.0f, r.top, r.right, r.bottom), fg);
  } else {
    DrawTextBox(ctx, label, ctx.fmt_btn.Get(), r, fg);
  }
  ctx.hits.push_back(HitTarget{id, rect});
}

void DrawSecondaryPillButton(AppContext& ctx, ControlId id, D2D1_RECT_F rect,
                             const std::wstring& label, const Palette& pal) {
  const bool hover = (ctx.hover_id == id);
  const bool press = (ctx.press_id == id);
  D2D1_RECT_F r = rect;
  if (press) { r.left += 1.0f; r.right -= 1.0f; r.top += 0.5f; r.bottom -= 0.5f; }
  const float rad = (r.bottom - r.top) * 0.5f;
  ctx.brush->SetColor(hover || press ? pal.hover : pal.surface);
  ctx.rt->FillRoundedRectangle(D2D1::RoundedRect(r, rad, rad), ctx.brush.Get());
  ctx.brush->SetColor(pal.outline);
  ctx.rt->DrawRoundedRectangle(D2D1::RoundedRect(r, rad, rad), ctx.brush.Get(), 1.0f);
  DrawTextBox(ctx, label, ctx.fmt_btn_regular.Get(), r, pal.text);
  ctx.hits.push_back(HitTarget{id, rect});
}

void Render(AppContext& ctx) {
  if (!EnsureRenderTarget(ctx)) return;
  ctx.hits.clear();
  const Palette pal = GetPalette(ctx.dark);
  const float w = kWindowWidthDip;
  const float h = DesiredHeightDip(ctx);
  const float cx = w * 0.5f;

  ctx.rt->BeginDraw();
  ctx.rt->Clear(pal.surface);

  // Subtle ambient radial wash at the top.
  {
    D2D1_GRADIENT_STOP stops[2] = {{0.0f, pal.wash}, {1.0f, D2D1::ColorF(pal.wash.r, pal.wash.g, pal.wash.b, 0.0f)}};
    ComPtr<ID2D1GradientStopCollection> sc;
    ComPtr<ID2D1RadialGradientBrush> rb;
    if (SUCCEEDED(ctx.rt->CreateGradientStopCollection(stops, 2, sc.GetAddressOf())) &&
        SUCCEEDED(ctx.rt->CreateRadialGradientBrush(
            D2D1::RadialGradientBrushProperties(D2D1::Point2F(cx, -18.0f), D2D1::Point2F(0, 0), 210.0f, 150.0f),
            sc.Get(), rb.GetAddressOf()))) {
      ctx.rt->FillRectangle(D2D1::RectF(0, 0, w, 190.0f), rb.Get());
    }
  }

  // Close button top-right.
  const D2D1_RECT_F close_rect = D2D1::RectF(w - 38.0f, 10.0f, w - 10.0f, 38.0f);
  if (ctx.hover_id == ControlId::Close && !ctx.busy.load()) {
    ctx.brush->SetColor(pal.close_hover);
    ctx.rt->FillRoundedRectangle(D2D1::RoundedRect(close_rect, 7.0f, 7.0f), ctx.brush.Get());
  }
  const D2D1_COLOR_F close_fg = ctx.busy.load()
      ? D2D1::ColorF(pal.muted.r, pal.muted.g, pal.muted.b, 0.35f)
      : (ctx.hover_id == ControlId::Close ? pal.text : pal.muted);
  DrawCloseIcon(ctx, (close_rect.left + close_rect.right) * 0.5f, (close_rect.top + close_rect.bottom) * 0.5f, close_fg);
  if (!ctx.busy.load()) {
    ctx.hits.push_back(HitTarget{ControlId::Close, close_rect});
  }

  const std::wstring ver_w = L"v" + Utf8ToWide(ctx.state.version);
  const InstallerStrings& str = LocalizedStrings();

  switch (ctx.state.screen) {
    case Screen::Install: {
      const float mark_top = ctx.options_open ? 28.0f : 38.0f;
      DrawKeevaMark(ctx, cx, mark_top, 60.0f, pal);
      DrawTextBox(ctx, str.install_title, ctx.fmt_title.Get(),
                  D2D1::RectF(20, mark_top + 74.0f, w - 20, mark_top + 100.0f), pal.text);
      DrawTextBox(ctx, ver_w, ctx.fmt_small.Get(),
                  D2D1::RectF(20, mark_top + 104.0f, w - 20, mark_top + 120.0f), pal.muted);

      const D2D1_RECT_F btn = D2D1::RectF(cx - 78.0f, mark_top + 144.0f, cx + 78.0f, mark_top + 182.0f);
      DrawFilledPillButton(ctx, ControlId::InstallBtn, btn, str.install_now,
                           pal.primary, pal.on_primary, ctx.state.all_users);

      const D2D1_RECT_F tog = D2D1::RectF(cx - 72.0f, mark_top + 194.0f, cx + 72.0f, mark_top + 216.0f);
      const D2D1_COLOR_F tog_fg = (ctx.hover_id == ControlId::ToggleOptions) ? pal.text : pal.muted;
      DrawTextBox(ctx, str.custom_options, ctx.fmt_small.Get(),
                  D2D1::RectF(tog.left, tog.top, tog.right - 12.0f, tog.bottom), tog_fg);
      DrawChevron(ctx, tog.right - 10.0f, (tog.top + tog.bottom) * 0.5f, ctx.options_open, tog_fg);
      ctx.hits.push_back(HitTarget{ControlId::ToggleOptions, tog});

      if (ctx.options_open) {
        const float dir_err_extra = ctx.state.dir_error.empty() ? 0.0f : kDirErrorExtraHeightDip;
        const D2D1_RECT_F card = D2D1::RectF(
            28.0f, mark_top + 230.0f, w - 28.0f, mark_top + 432.0f + dir_err_extra);
        ctx.brush->SetColor(pal.container);
        ctx.rt->FillRoundedRectangle(D2D1::RoundedRect(card, 12.0f, 12.0f), ctx.brush.Get());
        ctx.brush->SetColor(pal.outline);
        ctx.rt->DrawRoundedRectangle(D2D1::RoundedRect(card, 12.0f, 12.0f), ctx.brush.Get(), 1.0f);

        const float lx = card.left + 14.0f;
        const float rx = card.right - 14.0f;
        float y = card.top + 14.0f;

        // Scope selector.
        DrawTextBox(ctx, str.install_scope, ctx.fmt_small_left.Get(), D2D1::RectF(lx, y, rx, y + 18.0f), pal.muted);
        y += 22.0f;
        const D2D1_RECT_F seg = D2D1::RectF(lx, y, rx, y + 32.0f);
        ctx.brush->SetColor(pal.container_high);
        ctx.rt->FillRoundedRectangle(D2D1::RoundedRect(seg, 9.0f, 9.0f), ctx.brush.Get());
        const float mid = (seg.left + seg.right) * 0.5f;
        const D2D1_RECT_F seg_user = D2D1::RectF(seg.left + 2.0f, seg.top + 2.0f, mid - 1.0f, seg.bottom - 2.0f);
        const D2D1_RECT_F seg_all = D2D1::RectF(mid + 1.0f, seg.top + 2.0f, seg.right - 2.0f, seg.bottom - 2.0f);
        const D2D1_RECT_F active_seg = ctx.state.all_users ? seg_all : seg_user;
        ctx.brush->SetColor(pal.seg_active);
        ctx.rt->FillRoundedRectangle(D2D1::RoundedRect(active_seg, 7.0f, 7.0f), ctx.brush.Get());
        DrawTextBox(ctx, str.scope_user, ctx.fmt_small_med.Get(), seg_user, !ctx.state.all_users ? pal.text : pal.muted);
        DrawTextBox(ctx, str.scope_all, ctx.fmt_small_med.Get(), seg_all, ctx.state.all_users ? pal.text : pal.muted);
        ctx.hits.push_back(HitTarget{ControlId::ScopeUser, seg_user});
        ctx.hits.push_back(HitTarget{ControlId::ScopeAll, seg_all});
        y += 46.0f;

        // Location row.
        DrawTextBox(ctx, str.install_location, ctx.fmt_small_left.Get(), D2D1::RectF(lx, y, rx, y + 18.0f), pal.muted);
        y += 22.0f;
        const D2D1_RECT_F browse_btn = D2D1::RectF(rx - 74.0f, y, rx, y + 30.0f);
        const D2D1_RECT_F path_box = PathBoxDipRect(ctx);
        ctx.brush->SetColor(pal.surface);
        ctx.rt->FillRoundedRectangle(D2D1::RoundedRect(path_box, 8.0f, 8.0f), ctx.brush.Get());
        const D2D1_COLOR_F path_border = !ctx.state.dir_error.empty()
                                             ? pal.error
                                             : (ctx.path_edit_focused ? pal.primary : pal.outline);
        ctx.brush->SetColor(path_border);
        ctx.rt->DrawRoundedRectangle(D2D1::RoundedRect(path_box, 8.0f, 8.0f), ctx.brush.Get(), 1.0f);
        if (!ctx.path_edit) {
          DrawTextBox(ctx, Utf8ToWide(ctx.state.install_dir), ctx.fmt_mono.Get(),
                      D2D1::RectF(path_box.left + 8.0f, path_box.top, path_box.right - 8.0f, path_box.bottom), pal.text);
        }
        ctx.hits.push_back(HitTarget{ControlId::PathBox, path_box});

        ctx.brush->SetColor(ctx.hover_id == ControlId::Browse ? pal.hover : pal.surface);
        ctx.rt->FillRoundedRectangle(D2D1::RoundedRect(browse_btn, 8.0f, 8.0f), ctx.brush.Get());
        ctx.brush->SetColor(pal.outline);
        ctx.rt->DrawRoundedRectangle(D2D1::RoundedRect(browse_btn, 8.0f, 8.0f), ctx.brush.Get(), 1.0f);
        DrawTextBox(ctx, str.browse, ctx.fmt_small_med.Get(), browse_btn, pal.text);
        ctx.hits.push_back(HitTarget{ControlId::Browse, browse_btn});
        if (!ctx.state.dir_error.empty()) {
          DrawTextBox(ctx, Utf8ToWide(ctx.state.dir_error), ctx.fmt_small_error.Get(),
                      D2D1::RectF(lx, y + 34.0f, rx, y + 74.0f), pal.error);
        }
        y += 46.0f + dir_err_extra;

        // Desktop shortcut switch.
        DrawTextBox(ctx, str.desktop_shortcut, ctx.fmt_small_left.Get(), D2D1::RectF(lx, y, rx - 48.0f, y + 26.0f), pal.text);
        const D2D1_RECT_F sw = D2D1::RectF(rx - 38.0f, y + 2.0f, rx, y + 24.0f);
        ctx.brush->SetColor(ctx.state.desktop_shortcut ? pal.primary : pal.track_idle);
        ctx.rt->FillRoundedRectangle(D2D1::RoundedRect(sw, 11.0f, 11.0f), ctx.brush.Get());
        const float tx = ctx.state.desktop_shortcut ? (sw.right - 11.0f) : (sw.left + 11.0f);
        const float ty = (sw.top + sw.bottom) * 0.5f;
        ctx.brush->SetColor(ctx.state.desktop_shortcut ? pal.thumb_on : pal.thumb_off);
        ctx.rt->FillEllipse(D2D1::Ellipse(D2D1::Point2F(tx, ty), 9.0f, 9.0f), ctx.brush.Get());
        ctx.hits.push_back(HitTarget{ControlId::ShortcutSwitch, sw});
      }
      break;
    }

    case Screen::Upgrade: {
      DrawKeevaMark(ctx, cx, 46.0f, 60.0f, pal);
      DrawTextBox(ctx, str.upgrade_title, ctx.fmt_title.Get(), D2D1::RectF(20, 120, w - 20, 146), pal.text);
      std::wstring label = ver_w;
      if (!ctx.state.previous_version.empty() && ctx.state.previous_version != ctx.state.version) {
        label = L"v" + Utf8ToWide(ctx.state.previous_version) + L" \u2192 " + ver_w;
      }
      DrawTextBox(ctx, label, ctx.fmt_small.Get(), D2D1::RectF(20, 150, w - 20, 166), pal.muted);
      DrawFilledPillButton(ctx, ControlId::UpgradeBtn,
                           D2D1::RectF(cx - 78.0f, 192.0f, cx + 78.0f, 230.0f),
                           str.upgrade_now, pal.primary, pal.on_primary, false);
      break;
    }

    case Screen::Conflict: {
      DrawKeevaMark(ctx, cx, 42.0f, 60.0f, pal);
      DrawTextBox(ctx, str.conflict_title, ctx.fmt_title.Get(), D2D1::RectF(20, 116, w - 20, 142), pal.text);
      const wchar_t* conflict_body = ctx.state.done_kind == DoneKind::Uninstall
                                         ? str.conflict_body_uninstall
                                         : str.conflict_body_install;
      DrawTextBox(ctx, conflict_body, ctx.fmt_body.Get(), D2D1::RectF(20, 148, w - 20, 166), pal.muted);
      DrawSecondaryPillButton(ctx, ControlId::ConflictCancel,
                              D2D1::RectF(cx - 146.0f, 194.0f, cx - 50.0f, 232.0f), str.cancel, pal);
      DrawFilledPillButton(ctx, ControlId::ConflictContinue,
                           D2D1::RectF(cx - 40.0f, 194.0f, cx + 146.0f, 232.0f),
                           str.close_and_continue, pal.primary, pal.on_primary, false);
      break;
    }

    case Screen::Progress: {
      DrawKeevaMark(ctx, cx, 50.0f, 60.0f, pal);
      const wchar_t* title = ctx.state.done_kind == DoneKind::Upgrade ? str.progress_upgrade
                           : ctx.state.done_kind == DoneKind::Uninstall ? str.progress_uninstall
                           : str.progress_install;
      DrawTextBox(ctx, title, ctx.fmt_title.Get(), D2D1::RectF(20, 124, w - 20, 150), pal.text);

      const float track_w = 276.0f;
      const D2D1_RECT_F track = D2D1::RectF(cx - track_w * 0.5f, 180.0f, cx + track_w * 0.5f, 184.0f);
      ctx.brush->SetColor(pal.container_high);
      ctx.rt->FillRoundedRectangle(D2D1::RoundedRect(track, 2.0f, 2.0f), ctx.brush.Get());
      const float frac = static_cast<float>(std::clamp(ctx.state.progress, 0, 100)) / 100.0f;
      if (frac > 0.0f) {
        const float fill_w = std::max(4.0f, track_w * frac);
        D2D1_RECT_F fill = D2D1::RectF(track.left, track.top, track.left + fill_w, track.bottom);
        ctx.brush->SetColor(pal.primary);
        ctx.rt->FillRoundedRectangle(D2D1::RoundedRect(fill, 2.0f, 2.0f), ctx.brush.Get());
      }
      DrawTextBox(ctx, Utf8ToWide(ctx.state.stage), ctx.fmt_small_left.Get(),
                  D2D1::RectF(track.left, 194.0f, track.right - 44.0f, 212.0f), pal.muted);
      wchar_t pct_buf[16]{};
      std::swprintf(pct_buf, 16, L"%d%%", ctx.state.progress);
      DrawTextBox(ctx, pct_buf, ctx.fmt_small_right.Get(),
                  D2D1::RectF(track.right - 44.0f, 194.0f, track.right, 212.0f), pal.text);
      break;
    }

    case Screen::Done: {
      // Teal badge with crisp checkmark.
      const float bcx = cx;
      const float bcy = 82.0f;
      ctx.brush->SetColor(pal.teal_c);
      ctx.rt->FillEllipse(D2D1::Ellipse(D2D1::Point2F(bcx, bcy), 26.0f, 26.0f), ctx.brush.Get());
      ComPtr<ID2D1PathGeometry> chk;
      if (SUCCEEDED(ctx.d2d_factory->CreatePathGeometry(&chk))) {
        ComPtr<ID2D1GeometrySink> s;
        if (SUCCEEDED(chk->Open(&s))) {
          s->BeginFigure(D2D1::Point2F(bcx - 8.5f, bcy + 0.5f), D2D1_FIGURE_BEGIN_HOLLOW);
          s->AddLine(D2D1::Point2F(bcx - 2.5f, bcy + 6.5f));
          s->AddLine(D2D1::Point2F(bcx + 9.0f, bcy - 6.0f));
          s->EndFigure(D2D1_FIGURE_END_OPEN);
          s->Close();
          ctx.brush->SetColor(pal.on_teal_c);
          ComPtr<ID2D1StrokeStyle> ss;
          D2D1_STROKE_STYLE_PROPERTIES ssp = D2D1::StrokeStyleProperties(
              D2D1_CAP_STYLE_ROUND, D2D1_CAP_STYLE_ROUND, D2D1_CAP_STYLE_ROUND, D2D1_LINE_JOIN_ROUND);
          ctx.d2d_factory->CreateStrokeStyle(ssp, nullptr, 0, ss.GetAddressOf());
          ctx.rt->DrawGeometry(chk.Get(), ctx.brush.Get(), 2.4f, ss.Get());
        }
      }
      const wchar_t* title = ctx.state.done_kind == DoneKind::Upgrade ? str.done_upgrade
                           : ctx.state.done_kind == DoneKind::Uninstall ? str.done_uninstall
                           : str.done_install;
      DrawTextBox(ctx, title, ctx.fmt_title.Get(), D2D1::RectF(20, 126, w - 20, 152), pal.text);
      if (ctx.state.done_kind == DoneKind::Uninstall) {
        DrawFilledPillButton(ctx, ControlId::DoneFinish,
                             D2D1::RectF(cx - 78.0f, 186.0f, cx + 78.0f, 224.0f),
                             str.done, pal.primary, pal.on_primary, false);
      } else {
        DrawFilledPillButton(ctx, ControlId::DoneLaunch,
                             D2D1::RectF(cx - 78.0f, 186.0f, cx + 78.0f, 224.0f),
                             str.open_keeva, pal.primary, pal.on_primary, false);
      }
      break;
    }

    case Screen::Uninstall: {
      DrawKeevaMark(ctx, cx, 42.0f, 60.0f, pal);
      DrawTextBox(ctx, str.uninstall_title, ctx.fmt_title.Get(), D2D1::RectF(20, 116, w - 20, 142), pal.text);
      DrawTextBox(ctx, str.uninstall_body, ctx.fmt_body.Get(),
                  D2D1::RectF(20, 148, w - 20, 166), pal.muted);
      DrawSecondaryPillButton(ctx, ControlId::UninstallCancel,
                              D2D1::RectF(cx - 108.0f, 194.0f, cx - 12.0f, 232.0f), str.cancel, pal);
      DrawFilledPillButton(ctx, ControlId::UninstallBtn,
                           D2D1::RectF(cx - 2.0f, 194.0f, cx + 108.0f, 232.0f),
                           str.uninstall_btn, pal.error, pal.on_error, false);
      break;
    }

    case Screen::Error: {
      DrawKeevaMark(ctx, cx, 38.0f, 60.0f, pal);
      DrawTextBox(ctx, Utf8ToWide(ctx.state.error_title), ctx.fmt_title.Get(),
                  D2D1::RectF(20, 112, w - 20, 138), pal.text);
      DrawTextBox(ctx, Utf8ToWide(ctx.state.error_message), ctx.fmt_error_msg.Get(),
                  D2D1::RectF(42, 144, w - 42, 192), pal.muted);
      DrawFilledPillButton(ctx, ControlId::ErrorClose,
                           D2D1::RectF(cx - 78.0f, 198.0f, cx + 78.0f, 236.0f),
                           str.done, pal.primary, pal.on_primary, false);
      break;
    }
  }

  // Crisp subtle inner border for clean definition over any desktop background.
  ctx.brush->SetColor(pal.outline);
  ctx.rt->DrawRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(0.5f, 0.5f, w - 0.5f, h - 0.5f), 8.0f, 8.0f),
                               ctx.brush.Get(), 1.0f);

  if (ctx.rt->EndDraw() == D2DERR_RECREATE_TARGET) {
    ctx.brush.Reset();
    ctx.rt.Reset();
  }
}

enum class ResponseKind { Other, State, CloseWindow };

ResponseKind ParseResponseKind(const std::string& json) {
  JsonValue root;
  JsonParser parser(json);
  if (!parser.Parse(root)) return ResponseKind::Other;
  const JsonValue* type = root.Get("type");
  if (!type) return ResponseKind::Other;
  const std::string t = type->AsString();
  if (t == "closeWindow") return ResponseKind::CloseWindow;
  if (t == "state") return ResponseKind::State;
  return ResponseKind::Other;
}

D2D1_POINT_2F DipFromLParam(const AppContext& ctx, LPARAM lparam) {
  const float scale = 96.0f / static_cast<float>(ctx.dpi);
  return D2D1::Point2F(GET_X_LPARAM(lparam) * scale, GET_Y_LPARAM(lparam) * scale);
}

ControlId HitTestDip(const AppContext& ctx, float x, float y) {
  if (ctx.busy.load()) return ControlId::None;
  for (auto it = ctx.hits.rbegin(); it != ctx.hits.rend(); ++it) {
    const auto& r = it->rect;
    if (x >= r.left && x <= r.right && y >= r.top && y <= r.bottom) {
      return it->id;
    }
  }
  return ControlId::None;
}

void PostProgressToWindow(void* user_data, const char* json_utf8) {
  if (!user_data || !json_utf8) return;
  HWND hwnd = reinterpret_cast<HWND>(user_data);
  auto* copy = new std::string(json_utf8);
  if (!PostMessageW(hwnd, kMsgInstallerState, 0, reinterpret_cast<LPARAM>(copy))) {
    delete copy;
  }
}

void StartAsyncCommand(AppContext& ctx, std::string json_cmd) {
  if (ctx.busy.exchange(true)) return;
  if (ctx.worker.joinable()) ctx.worker.join();
  HWND hwnd = ctx.hwnd;
  InstallerHandle* engine = ctx.engine;
  ctx.worker = std::thread([&ctx, hwnd, engine, json_cmd = std::move(json_cmd)]() {
    const HRESULT hr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    char* raw = keeva_installer_handle_message_with_progress(
        engine, json_cmd.c_str(), &PostProgressToWindow, reinterpret_cast<void*>(hwnd));
    if (raw) {
      std::string response(raw);
      keeva_installer_free_string(raw);
      const ResponseKind kind = ParseResponseKind(response);
      if (kind == ResponseKind::CloseWindow) {
        PostMessageW(hwnd, kMsgInstallerClose, 0, 0);
      } else if (kind == ResponseKind::State) {
        auto* copy = new std::string(std::move(response));
        if (!PostMessageW(hwnd, kMsgInstallerState, 0, reinterpret_cast<LPARAM>(copy))) {
          delete copy;
        }
      }
    }
    ctx.busy.store(false);
    if (SUCCEEDED(hr)) CoUninitialize();
  });
}

void SendSyncCommand(AppContext& ctx, const std::string& json_cmd, bool sync_edit_text = true) {
  if (ctx.busy.load()) return;
  char* raw = keeva_installer_handle_message(ctx.engine, json_cmd.c_str());
  if (!raw) return;
  std::string response(raw);
  keeva_installer_free_string(raw);
  const ResponseKind kind = ParseResponseKind(response);
  if (kind == ResponseKind::CloseWindow) {
    DestroyWindow(ctx.hwnd);
    return;
  }
  if (kind == ResponseKind::State) {
    ApplyStateJson(ctx.state, response);
    if (ctx.state.screen == Screen::Install && !ctx.state.dir_error.empty()) {
      ctx.options_open = true;
    }
    SyncWindowSize(ctx);
    SyncPathEdit(ctx, sync_edit_text);
    InvalidateRect(ctx.hwnd, nullptr, FALSE);
  }
}

void OpenFolderPicker(AppContext& ctx) {
  ComPtr<IFileOpenDialog> dialog;
  if (FAILED(CoCreateInstance(CLSID_FileOpenDialog, nullptr, CLSCTX_ALL, IID_PPV_ARGS(&dialog)))) {
    return;
  }
  DWORD options = 0;
  if (SUCCEEDED(dialog->GetOptions(&options))) {
    dialog->SetOptions(options | FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM);
  }
  if (SUCCEEDED(dialog->Show(ctx.hwnd))) {
    ComPtr<IShellItem> item;
    if (SUCCEEDED(dialog->GetResult(&item))) {
      PWSTR path = nullptr;
      if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &path)) && path) {
        const std::string utf8 = WideToUtf8(path);
        CoTaskMemFree(path);
        SendSyncCommand(
            ctx,
            std::string("{\"type\":\"setDir\",\"path\":\"") + JsonEscape(utf8) +
                "\",\"appendAppDir\":true}");
      }
    }
  }
}

void HandleClick(AppContext& ctx, ControlId id) {
  switch (id) {
    case ControlId::Close:
    case ControlId::ConflictCancel:
    case ControlId::DoneFinish:
    case ControlId::UninstallCancel:
    case ControlId::ErrorClose:
      SendSyncCommand(ctx, "{\"type\":\"close\"}");
      break;
    case ControlId::ToggleOptions:
      ctx.options_open = !ctx.options_open;
      SyncWindowSize(ctx);
      SyncPathEdit(ctx);
      InvalidateRect(ctx.hwnd, nullptr, FALSE);
      break;
    case ControlId::ScopeUser:
      SendSyncCommand(ctx, "{\"type\":\"setScope\",\"scope\":\"currentUser\"}");
      break;
    case ControlId::ScopeAll:
      SendSyncCommand(ctx, "{\"type\":\"setScope\",\"scope\":\"allUsers\"}");
      break;
    case ControlId::PathBox:
      if (ctx.path_edit) {
        SetFocus(ctx.path_edit);
      }
      break;
    case ControlId::Browse:
      OpenFolderPicker(ctx);
      break;
    case ControlId::ShortcutSwitch:
      SendSyncCommand(ctx, ctx.state.desktop_shortcut
                               ? "{\"type\":\"setShortcut\",\"enabled\":false}"
                               : "{\"type\":\"setShortcut\",\"enabled\":true}");
      break;
    case ControlId::InstallBtn:
      if (ctx.state.screen == Screen::Install && ctx.path_edit && ctx.options_open) {
        const std::string utf8 = WideToUtf8(ReadPathEditText(ctx.path_edit));
        SendSyncCommand(ctx, std::string("{\"type\":\"setDir\",\"path\":\"") + JsonEscape(utf8) + "\"}");
        if (!ctx.state.dir_error.empty()) {
          ctx.options_open = true;
          SyncWindowSize(ctx);
          SyncPathEdit(ctx);
          SetFocus(ctx.path_edit);
          InvalidateRect(ctx.hwnd, nullptr, FALSE);
          break;
        }
      }
      StartAsyncCommand(ctx, "{\"type\":\"startInstall\"}");
      SyncPathEdit(ctx);
      break;
    case ControlId::UpgradeBtn:
      StartAsyncCommand(ctx, "{\"type\":\"startInstall\"}");
      SyncPathEdit(ctx);
      break;
    case ControlId::ConflictContinue:
      StartAsyncCommand(ctx, "{\"type\":\"closeAndContinue\"}");
      SyncPathEdit(ctx);
      break;
    case ControlId::UninstallBtn:
      StartAsyncCommand(ctx, "{\"type\":\"startUninstall\"}");
      SyncPathEdit(ctx);
      break;
    case ControlId::DoneLaunch:
      SendSyncCommand(ctx, "{\"type\":\"launchAndClose\"}");
      break;
    case ControlId::None:
      break;
  }
}

LRESULT CALLBACK WindowProc(HWND hwnd, UINT msg, WPARAM wparam, LPARAM lparam) {
  switch (msg) {
    case kMsgInstallerState: {
      std::unique_ptr<std::string> payload(reinterpret_cast<std::string*>(lparam));
      if (g_ctx && payload) {
        ApplyStateJson(g_ctx->state, *payload);
        if (g_ctx->state.screen == Screen::Install && !g_ctx->state.dir_error.empty()) {
          g_ctx->options_open = true;
        }
        SyncWindowSize(*g_ctx);
        SyncPathEdit(*g_ctx);
        InvalidateRect(hwnd, nullptr, FALSE);
      }
      return 0;
    }
    case WM_CTLCOLOREDIT:
    case WM_CTLCOLORSTATIC: {
      if (g_ctx && reinterpret_cast<HWND>(lparam) == g_ctx->path_edit) {
        HDC hdc = reinterpret_cast<HDC>(wparam);
        const Palette pal = GetPalette(g_ctx->dark);
        SetTextColor(hdc, ColorRefFromD2D(msg == WM_CTLCOLORSTATIC ? pal.muted : pal.text));
        SetBkColor(hdc, ColorRefFromD2D(pal.surface));
        return reinterpret_cast<LRESULT>(g_ctx->path_edit_bg_brush);
      }
      break;
    }
    case WM_COMMAND: {
      if (g_ctx && LOWORD(wparam) == kPathEditControlId) {
        const WORD code = HIWORD(wparam);
        if (code == EN_SETFOCUS) {
          g_ctx->path_edit_focused = true;
          InvalidateRect(hwnd, nullptr, FALSE);
        } else if (code == EN_KILLFOCUS) {
          g_ctx->path_edit_focused = false;
          InvalidateRect(hwnd, nullptr, FALSE);
        } else if (code == EN_CHANGE && !g_ctx->updating_path_edit && !g_ctx->busy.load()) {
          const std::string utf8 = WideToUtf8(ReadPathEditText(g_ctx->path_edit));
          SendSyncCommand(*g_ctx,
                          std::string("{\"type\":\"setDir\",\"path\":\"") + JsonEscape(utf8) + "\"}",
                          false);
        }
        return 0;
      }
      break;
    }
    case kMsgInstallerClose:
      DestroyWindow(hwnd);
      return 0;
    case WM_CLOSE:
      if (g_ctx && g_ctx->busy.load()) return 0;
      DestroyWindow(hwnd);
      return 0;
    case WM_ERASEBKGND: {
      HDC hdc = reinterpret_cast<HDC>(wparam);
      RECT rect{};
      GetClientRect(hwnd, &rect);
      const bool dark = g_ctx ? g_ctx->dark : IsSystemDarkMode();
      const COLORREF bg = dark ? RGB(31, 34, 41) : RGB(255, 255, 255);
      HBRUSH brush = CreateSolidBrush(bg);
      FillRect(hdc, &rect, brush);
      DeleteObject(brush);
      return 1;
    }
    case WM_PAINT: {
      PAINTSTRUCT ps{};
      BeginPaint(hwnd, &ps);
      if (g_ctx) Render(*g_ctx);
      EndPaint(hwnd, &ps);
      return 0;
    }
    case WM_MOUSEMOVE: {
      if (!g_ctx) return 0;
      if (!g_ctx->tracking_mouse) {
        TRACKMOUSEEVENT tme{sizeof(tme), TME_LEAVE, hwnd, 0};
        TrackMouseEvent(&tme);
        g_ctx->tracking_mouse = true;
      }
      const D2D1_POINT_2F pt = DipFromLParam(*g_ctx, lparam);
      const ControlId hit = HitTestDip(*g_ctx, pt.x, pt.y);
      if (hit != g_ctx->hover_id) {
        g_ctx->hover_id = hit;
        InvalidateRect(hwnd, nullptr, FALSE);
      }
      return 0;
    }
    case WM_CAPTURECHANGED:
      if (g_ctx && g_ctx->press_id != ControlId::None) {
        g_ctx->press_id = ControlId::None;
        InvalidateRect(hwnd, nullptr, FALSE);
      }
      return 0;
    case WM_MOUSELEAVE:
      if (g_ctx) {
        g_ctx->tracking_mouse = false;
        if (g_ctx->hover_id != ControlId::None || g_ctx->press_id != ControlId::None) {
          g_ctx->hover_id = ControlId::None;
          g_ctx->press_id = ControlId::None;
          InvalidateRect(hwnd, nullptr, FALSE);
        }
      }
      return 0;
    case WM_SETCURSOR:
      if (g_ctx && LOWORD(lparam) == HTCLIENT) {
        const wchar_t* cursor = g_ctx->hover_id == ControlId::PathBox
                                    ? IDC_IBEAM
                                    : (g_ctx->hover_id != ControlId::None ? IDC_HAND : IDC_ARROW);
        SetCursor(LoadCursorW(nullptr, cursor));
        return TRUE;
      }
      break;
    case WM_LBUTTONDOWN: {
      if (!g_ctx) return 0;
      const D2D1_POINT_2F pt = DipFromLParam(*g_ctx, lparam);
      const ControlId hit = HitTestDip(*g_ctx, pt.x, pt.y);
      if (hit != ControlId::None) {
        g_ctx->press_id = hit;
        SetCapture(hwnd);
        InvalidateRect(hwnd, nullptr, FALSE);
      } else {
        ReleaseCapture();
        SendMessageW(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
      }
      return 0;
    }
    case WM_LBUTTONUP: {
      if (!g_ctx) return 0;
      const ControlId pressed = g_ctx->press_id;
      if (pressed != ControlId::None) {
        g_ctx->press_id = ControlId::None;
        ReleaseCapture();
        const D2D1_POINT_2F pt = DipFromLParam(*g_ctx, lparam);
        const ControlId hit = HitTestDip(*g_ctx, pt.x, pt.y);
        InvalidateRect(hwnd, nullptr, FALSE);
        if (hit == pressed) {
          HandleClick(*g_ctx, hit);
        }
      }
      return 0;
    }
    case WM_SIZE:
      if (g_ctx && g_ctx->rt) {
        g_ctx->rt->Resize(D2D1::SizeU(LOWORD(lparam), HIWORD(lparam)));
        InvalidateRect(hwnd, nullptr, FALSE);
      }
      return 0;
    case WM_DPICHANGED:
      if (g_ctx) {
        g_ctx->dpi = HIWORD(wparam);
        const auto* suggested = reinterpret_cast<const RECT*>(lparam);
        SetWindowPos(hwnd, nullptr, suggested->left, suggested->top,
                     suggested->right - suggested->left, suggested->bottom - suggested->top,
                     SWP_NOZORDER | SWP_NOACTIVATE);
        if (g_ctx->rt) {
          g_ctx->rt->SetDpi(static_cast<float>(g_ctx->dpi), static_cast<float>(g_ctx->dpi));
        }
        UpdatePathEditFont(*g_ctx);
        SyncPathEdit(*g_ctx);
        InvalidateRect(hwnd, nullptr, FALSE);
      }
      return 0;
    case WM_SETTINGCHANGE:
      if (g_ctx) {
        ApplyWindowTheme(*g_ctx);
        if (g_ctx->path_edit) {
          InvalidateRect(g_ctx->path_edit, nullptr, TRUE);
        }
        InvalidateRect(hwnd, nullptr, FALSE);
      }
      return 0;
    case WM_DESTROY:
      if (g_ctx) {
        if (g_ctx->path_edit_font) {
          DeleteObject(g_ctx->path_edit_font);
          g_ctx->path_edit_font = nullptr;
        }
        if (g_ctx->path_edit_bg_brush) {
          DeleteObject(g_ctx->path_edit_bg_brush);
          g_ctx->path_edit_bg_brush = nullptr;
        }
      }
      PostQuitMessage(0);
      return 0;
    default:
      break;
  }
  return DefWindowProcW(hwnd, msg, wparam, lparam);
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
  if (!engine) return 1;
  if (silent) {
    const int rc = keeva_installer_run_silent(engine);
    keeva_installer_destroy(engine);
    return rc;
  }

  const HRESULT com_hr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  const bool com_init = SUCCEEDED(com_hr);

  AppContext ctx;
  ctx.engine = engine;
  ctx.dpi = GetDpiForSystem();
  if (char* init_json = keeva_installer_initial_state_json(engine)) {
    ApplyStateJson(ctx.state, init_json);
    keeva_installer_free_string(init_json);
  }
  if (!InitGraphics(ctx)) {
    keeva_installer_destroy(engine);
    if (com_init) CoUninitialize();
    return 1;
  }

  WNDCLASSEXW wc{};
  wc.cbSize = sizeof(wc);
  wc.lpfnWndProc = WindowProc;
  wc.hInstance = instance;
  wc.lpszClassName = L"KeevaInstallerWindow";
  wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
  wc.hIcon = LoadIconW(instance, MAKEINTRESOURCEW(101));
  wc.hIconSm = LoadIconW(instance, MAKEINTRESOURCEW(101));
  RegisterClassExW(&wc);

  const int win_w = MulDiv(static_cast<int>(kWindowWidthDip), static_cast<int>(ctx.dpi), 96);
  const int win_h = MulDiv(static_cast<int>(DesiredHeightDip(ctx)), static_cast<int>(ctx.dpi), 96);
  const int screen_w = GetSystemMetrics(SM_CXSCREEN);
  const int screen_h = GetSystemMetrics(SM_CYSCREEN);

  // Create hidden and cloaked until Direct2D has already painted the first
  // complete frame so Windows never flashes an empty or transparent box.
  HWND hwnd = CreateWindowExW(
      0, wc.lpszClassName, L"Keeva",
      WS_POPUP | WS_MINIMIZEBOX | WS_CLIPCHILDREN,
      (screen_w - win_w) / 2, (screen_h - win_h) / 2,
      win_w, win_h, nullptr, nullptr, instance, nullptr);
  if (!hwnd) {
    keeva_installer_destroy(engine);
    if (com_init) CoUninitialize();
    return 1;
  }
  ctx.hwnd = hwnd;
  ctx.path_edit = CreateWindowExW(
      0, L"EDIT", L"", WS_CHILD | ES_LEFT | ES_AUTOHSCROLL, 0, 0, 0, 0, hwnd,
      reinterpret_cast<HMENU>(static_cast<INT_PTR>(kPathEditControlId)), instance, nullptr);
  g_ctx = &ctx;
  const BOOL cloak_on = TRUE;
  DwmSetWindowAttribute(hwnd, DWMWA_CLOAK, &cloak_on, sizeof(cloak_on));
  ApplyWindowTheme(ctx);
  UpdatePathEditFont(ctx);
  SyncPathEdit(ctx);
  if (EnsureRenderTarget(ctx)) {
    Render(ctx);
  }
  ShowWindow(hwnd, SW_SHOW);
  UpdateWindow(hwnd);
  DwmFlush();
  const BOOL cloak_off = FALSE;
  DwmSetWindowAttribute(hwnd, DWMWA_CLOAK, &cloak_off, sizeof(cloak_off));
  SetForegroundWindow(hwnd);

  // Trigger Ready on background thread so elevated relaunch auto-starts cleanly.
  StartAsyncCommand(ctx, "{\"type\":\"ready\"}");

  MSG msg{};
  while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
    TranslateMessage(&msg);
    DispatchMessageW(&msg);
  }

  if (ctx.worker.joinable()) ctx.worker.join();
  g_ctx = nullptr;
  ctx.brush.Reset();
  ctx.rt.Reset();
  keeva_installer_destroy(engine);
  if (com_init) CoUninitialize();
  return 0;
}
