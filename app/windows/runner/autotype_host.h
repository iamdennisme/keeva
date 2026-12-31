#ifndef RUNNER_AUTOTYPE_HOST_H_
#define RUNNER_AUTOTYPE_HOST_H_

#ifdef _WIN32
#include <windows.h>
#endif

#include <atomic>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <limits>
#include <optional>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

#include "../../../crates/keeva_facade/include/keeva_host.h"

namespace keeva::win {

// Keeva wire modifier bitmask (matches crates/keeva_platform/src/types.rs).
inline constexpr uint32_t kHotkeyModCtrl = 1u << 0;
inline constexpr uint32_t kHotkeyModAlt = 1u << 1;
inline constexpr uint32_t kHotkeyModShift = 1u << 2;
inline constexpr uint32_t kHotkeyModMeta = 1u << 3;
inline constexpr uint32_t kHotkeyModMask =
    kHotkeyModCtrl | kHotkeyModAlt | kHotkeyModShift | kHotkeyModMeta;

// Win32 modifier flags and virtual-key codes (verified via static_assert on _WIN32).
namespace autotype_win32 {

inline constexpr uint32_t kModAlt = 0x0001u;
inline constexpr uint32_t kModControl = 0x0002u;
inline constexpr uint32_t kModShift = 0x0004u;
inline constexpr uint32_t kModWin = 0x0008u;
inline constexpr uint32_t kModNoRepeat = 0x4000u;

inline constexpr uint32_t kVkBack = 0x08u;
inline constexpr uint32_t kVkTab = 0x09u;
inline constexpr uint32_t kVkReturn = 0x0Du;
inline constexpr uint32_t kVkShift = 0x10u;
inline constexpr uint32_t kVkControl = 0x11u;
inline constexpr uint32_t kVkMenu = 0x12u;
inline constexpr uint32_t kVkEscape = 0x1Bu;
inline constexpr uint32_t kVkSpace = 0x20u;
inline constexpr uint32_t kVkPrior = 0x21u;
inline constexpr uint32_t kVkNext = 0x22u;
inline constexpr uint32_t kVkEnd = 0x23u;
inline constexpr uint32_t kVkHome = 0x24u;
inline constexpr uint32_t kVkLeft = 0x25u;
inline constexpr uint32_t kVkUp = 0x26u;
inline constexpr uint32_t kVkRight = 0x27u;
inline constexpr uint32_t kVkDown = 0x28u;
inline constexpr uint32_t kVkInsert = 0x2Du;
inline constexpr uint32_t kVkDelete = 0x2Eu;
inline constexpr uint32_t kVkLWin = 0x5Bu;
inline constexpr uint32_t kVkRWin = 0x5Cu;
inline constexpr uint32_t kVkF1 = 0x70u;
inline constexpr uint32_t kVkF16 = 0x7Fu;
inline constexpr uint32_t kVkOem3 = 0xC0u;

inline constexpr uint32_t kIntegrityUntrustedRid = 0x00000000u;
inline constexpr uint32_t kIntegrityLowRid = 0x00001000u;
inline constexpr uint32_t kIntegrityMediumRid = 0x00002000u;
inline constexpr uint32_t kIntegrityHighRid = 0x00003000u;
inline constexpr uint32_t kIntegritySystemRid = 0x00004000u;

#ifdef _WIN32
static_assert(kModAlt == MOD_ALT);
static_assert(kModControl == MOD_CONTROL);
static_assert(kModShift == MOD_SHIFT);
static_assert(kModWin == MOD_WIN);
static_assert(kModNoRepeat == MOD_NOREPEAT);
static_assert(kVkBack == VK_BACK);
static_assert(kVkTab == VK_TAB);
static_assert(kVkReturn == VK_RETURN);
static_assert(kVkShift == VK_SHIFT);
static_assert(kVkControl == VK_CONTROL);
static_assert(kVkMenu == VK_MENU);
static_assert(kVkEscape == VK_ESCAPE);
static_assert(kVkSpace == VK_SPACE);
static_assert(kVkPrior == VK_PRIOR);
static_assert(kVkNext == VK_NEXT);
static_assert(kVkEnd == VK_END);
static_assert(kVkHome == VK_HOME);
static_assert(kVkLeft == VK_LEFT);
static_assert(kVkUp == VK_UP);
static_assert(kVkRight == VK_RIGHT);
static_assert(kVkDown == VK_DOWN);
static_assert(kVkInsert == VK_INSERT);
static_assert(kVkDelete == VK_DELETE);
static_assert(kVkLWin == VK_LWIN);
static_assert(kVkRWin == VK_RWIN);
static_assert(kVkF1 == VK_F1);
static_assert(kVkF16 == VK_F16);
static_assert(kVkOem3 == VK_OEM_3);
static_assert(kIntegrityUntrustedRid == SECURITY_MANDATORY_UNTRUSTED_RID);
static_assert(kIntegrityLowRid == SECURITY_MANDATORY_LOW_RID);
static_assert(kIntegrityMediumRid == SECURITY_MANDATORY_MEDIUM_RID);
static_assert(kIntegrityHighRid == SECURITY_MANDATORY_HIGH_RID);
static_assert(kIntegritySystemRid == SECURITY_MANDATORY_SYSTEM_RID);
#endif

}  // namespace autotype_win32

enum class UipiAccessDecision {
  kAllowed,
  kDenied,
  kUnknown,
};

inline UipiAccessDecision EvaluateUipiAccess(std::optional<uint32_t> self_rid,
                                             std::optional<uint32_t> target_rid,
                                             bool target_open_access_denied,
                                             bool self_has_ui_access = false) noexcept {
  if (self_has_ui_access) {
    return UipiAccessDecision::kAllowed;
  }
  if (target_open_access_denied) {
    return UipiAccessDecision::kDenied;
  }
  if (!self_rid.has_value() || !target_rid.has_value()) {
    return UipiAccessDecision::kUnknown;
  }
  return (*target_rid > *self_rid) ? UipiAccessDecision::kDenied
                                   : UipiAccessDecision::kAllowed;
}

inline constexpr int kGlobalHotkeyId = 1003;

// Zeroes memory in a way the compiler will not optimize away.
inline void AutoTypeWipeMemory(void* ptr, size_t len) noexcept {
  if (ptr == nullptr || len == 0) {
    return;
  }
#ifdef _WIN32
  ::SecureZeroMemory(ptr, len);
#else
  volatile uint8_t* bytes = static_cast<volatile uint8_t*>(ptr);
  for (size_t i = 0; i < len; ++i) {
    bytes[i] = 0;
  }
#endif
}

inline void AutoTypeWipeString(std::string& text) noexcept {
  if (!text.empty()) {
    AutoTypeWipeMemory(text.data(), text.size());
    text.clear();
  }
}

inline void AutoTypeWipeUtf16(std::vector<uint16_t>& units) noexcept {
  if (!units.empty()) {
    AutoTypeWipeMemory(units.data(), units.size() * sizeof(uint16_t));
    units.clear();
  }
}

struct AutoTypeWipeStringBox {
  std::string value;

  AutoTypeWipeStringBox() = default;
  explicit AutoTypeWipeStringBox(std::string_view src) : value(src) {}
  AutoTypeWipeStringBox(const AutoTypeWipeStringBox&) = delete;
  AutoTypeWipeStringBox& operator=(const AutoTypeWipeStringBox&) = delete;
  ~AutoTypeWipeStringBox() { AutoTypeWipeString(value); }
};

struct AutoTypeWipeUtf16Guard {
  std::vector<uint16_t>& units;
  ~AutoTypeWipeUtf16Guard() { AutoTypeWipeUtf16(units); }
};

struct ParsedGlobalHotkey {
  uint32_t keeva_modifiers = 0;
  uint32_t win_modifiers = 0;
  uint32_t vk = 0;
};

enum class AutoTypeInputKey {
  kTab,
  kEnter,
  kSpace,
  kBackspace,
  kDelete,
  kInsert,
  kEscape,
  kUp,
  kDown,
  kLeft,
  kRight,
  kHome,
  kEnd,
  kPageUp,
  kPageDown,
  kF1,
  kF2,
  kF3,
  kF4,
  kF5,
  kF6,
  kF7,
  kF8,
  kF9,
  kF10,
  kF11,
  kF12,
  kF13,
  kF14,
  kF15,
  kF16,
  kClearField,
};

enum class AutoTypeStepKind {
  kText,
  kKey,
  kChar,
  kDelayMs,
};

struct AutoTypeStep {
  AutoTypeStepKind kind = AutoTypeStepKind::kDelayMs;
  std::string text;
  AutoTypeInputKey key = AutoTypeInputKey::kTab;
  uint32_t modifiers = 0;
  uint32_t codepoint = 0;
  uint32_t delay_ms = 0;

  AutoTypeStep() = default;
  AutoTypeStep(const AutoTypeStep&) = delete;
  AutoTypeStep& operator=(const AutoTypeStep&) = delete;

  AutoTypeStep(AutoTypeStep&& other) noexcept
      : kind(other.kind),
        text(std::move(other.text)),
        key(other.key),
        modifiers(other.modifiers),
        codepoint(other.codepoint),
        delay_ms(other.delay_ms) {
    other.text.clear();
    other.modifiers = 0;
    other.codepoint = 0;
    other.delay_ms = 0;
  }

  AutoTypeStep& operator=(AutoTypeStep&& other) noexcept {
    if (this != &other) {
      Wipe();
      kind = other.kind;
      text = std::move(other.text);
      key = other.key;
      modifiers = other.modifiers;
      codepoint = other.codepoint;
      delay_ms = other.delay_ms;
      other.text.clear();
      other.modifiers = 0;
      other.codepoint = 0;
      other.delay_ms = 0;
    }
    return *this;
  }

  ~AutoTypeStep() { Wipe(); }

  void Wipe() noexcept {
    AutoTypeWipeString(text);
    modifiers = 0;
    codepoint = 0;
    delay_ms = 0;
  }
};

struct AutoTypeSequence {
  std::vector<AutoTypeStep> steps;

  AutoTypeSequence() = default;
  AutoTypeSequence(const AutoTypeSequence&) = delete;
  AutoTypeSequence& operator=(const AutoTypeSequence&) = delete;
  AutoTypeSequence(AutoTypeSequence&&) noexcept = default;
  AutoTypeSequence& operator=(AutoTypeSequence&&) noexcept = default;

  ~AutoTypeSequence() { Wipe(); }

  void Wipe() noexcept {
    for (auto& step : steps) {
      step.Wipe();
    }
    steps.clear();
  }
};

struct AutoTypeWindowTarget {
  std::string window_handle;
  std::string window_title;
  std::optional<std::string> app_id;
  std::optional<std::string> app_name;
};

struct AutoTypeOpResult {
  uint32_t status = KEEVA_OP_OK;
  const char* sys_domain = nullptr;
  int32_t sys_code = 0;

  static AutoTypeOpResult Ok() noexcept { return AutoTypeOpResult{}; }
  static AutoTypeOpResult Err(uint32_t st, const char* dom = nullptr, int32_t code = 0) noexcept {
    return AutoTypeOpResult{st, dom, code};
  }
};

inline std::optional<uint32_t> MapHotkeyModifiersToWin32(uint32_t keeva_mods) noexcept {
  if (keeva_mods == 0 || (keeva_mods & ~kHotkeyModMask) != 0) {
    return std::nullopt;
  }
  uint32_t win_mods = 0;
  if ((keeva_mods & kHotkeyModCtrl) != 0) {
    win_mods |= autotype_win32::kModControl;
  }
  if ((keeva_mods & kHotkeyModAlt) != 0) {
    win_mods |= autotype_win32::kModAlt;
  }
  if ((keeva_mods & kHotkeyModShift) != 0) {
    win_mods |= autotype_win32::kModShift;
  }
  if ((keeva_mods & kHotkeyModMeta) != 0) {
    win_mods |= autotype_win32::kModWin;
  }
  return win_mods;
}

inline std::optional<uint32_t> MapHotkeyKeyToWin32Vk(std::string_view wire_name) noexcept {
  if (wire_name.size() == 1) {
    const char ch = wire_name[0];
    if (ch >= 'a' && ch <= 'z') {
      return static_cast<uint32_t>('A' + (ch - 'a'));
    }
    return std::nullopt;
  }
  if (wire_name.size() == 6 && wire_name.compare(0, 5, "digit") == 0) {
    const char ch = wire_name[5];
    if (ch >= '0' && ch <= '9') {
      return static_cast<uint32_t>('0' + (ch - '0'));
    }
    return std::nullopt;
  }
  if (wire_name == "backquote") {
    return autotype_win32::kVkOem3;
  }
  if (wire_name == "space") {
    return autotype_win32::kVkSpace;
  }
  if ((wire_name.size() == 2 || wire_name.size() == 3) && wire_name[0] == 'f') {
    int num = 0;
    for (size_t i = 1; i < wire_name.size(); ++i) {
      const char ch = wire_name[i];
      if (ch < '0' || ch > '9') {
        return std::nullopt;
      }
      num = num * 10 + (ch - '0');
    }
    if (wire_name.size() == 3 && wire_name[1] == '0') {
      return std::nullopt;
    }
    if (num >= 1 && num <= 12) {
      return autotype_win32::kVkF1 + static_cast<uint32_t>(num - 1);
    }
  }
  return std::nullopt;
}

inline std::optional<AutoTypeInputKey> ParseInputKeyWireName(std::string_view wire_name) noexcept {
  if (wire_name == "tab") return AutoTypeInputKey::kTab;
  if (wire_name == "enter") return AutoTypeInputKey::kEnter;
  if (wire_name == "space") return AutoTypeInputKey::kSpace;
  if (wire_name == "backspace") return AutoTypeInputKey::kBackspace;
  if (wire_name == "delete") return AutoTypeInputKey::kDelete;
  if (wire_name == "insert") return AutoTypeInputKey::kInsert;
  if (wire_name == "escape") return AutoTypeInputKey::kEscape;
  if (wire_name == "up") return AutoTypeInputKey::kUp;
  if (wire_name == "down") return AutoTypeInputKey::kDown;
  if (wire_name == "left") return AutoTypeInputKey::kLeft;
  if (wire_name == "right") return AutoTypeInputKey::kRight;
  if (wire_name == "home") return AutoTypeInputKey::kHome;
  if (wire_name == "end") return AutoTypeInputKey::kEnd;
  if (wire_name == "pageUp") return AutoTypeInputKey::kPageUp;
  if (wire_name == "pageDown") return AutoTypeInputKey::kPageDown;
  if (wire_name == "f1") return AutoTypeInputKey::kF1;
  if (wire_name == "f2") return AutoTypeInputKey::kF2;
  if (wire_name == "f3") return AutoTypeInputKey::kF3;
  if (wire_name == "f4") return AutoTypeInputKey::kF4;
  if (wire_name == "f5") return AutoTypeInputKey::kF5;
  if (wire_name == "f6") return AutoTypeInputKey::kF6;
  if (wire_name == "f7") return AutoTypeInputKey::kF7;
  if (wire_name == "f8") return AutoTypeInputKey::kF8;
  if (wire_name == "f9") return AutoTypeInputKey::kF9;
  if (wire_name == "f10") return AutoTypeInputKey::kF10;
  if (wire_name == "f11") return AutoTypeInputKey::kF11;
  if (wire_name == "f12") return AutoTypeInputKey::kF12;
  if (wire_name == "f13") return AutoTypeInputKey::kF13;
  if (wire_name == "f14") return AutoTypeInputKey::kF14;
  if (wire_name == "f15") return AutoTypeInputKey::kF15;
  if (wire_name == "f16") return AutoTypeInputKey::kF16;
  if (wire_name == "clearField") return AutoTypeInputKey::kClearField;
  return std::nullopt;
}

inline std::optional<uint32_t> MapInputKeyToWin32Vk(AutoTypeInputKey key) noexcept {
  switch (key) {
    case AutoTypeInputKey::kTab:
      return autotype_win32::kVkTab;
    case AutoTypeInputKey::kEnter:
      return autotype_win32::kVkReturn;
    case AutoTypeInputKey::kSpace:
      return autotype_win32::kVkSpace;
    case AutoTypeInputKey::kBackspace:
      return autotype_win32::kVkBack;
    case AutoTypeInputKey::kDelete:
      return autotype_win32::kVkDelete;
    case AutoTypeInputKey::kInsert:
      return autotype_win32::kVkInsert;
    case AutoTypeInputKey::kEscape:
      return autotype_win32::kVkEscape;
    case AutoTypeInputKey::kUp:
      return autotype_win32::kVkUp;
    case AutoTypeInputKey::kDown:
      return autotype_win32::kVkDown;
    case AutoTypeInputKey::kLeft:
      return autotype_win32::kVkLeft;
    case AutoTypeInputKey::kRight:
      return autotype_win32::kVkRight;
    case AutoTypeInputKey::kHome:
      return autotype_win32::kVkHome;
    case AutoTypeInputKey::kEnd:
      return autotype_win32::kVkEnd;
    case AutoTypeInputKey::kPageUp:
      return autotype_win32::kVkPrior;
    case AutoTypeInputKey::kPageDown:
      return autotype_win32::kVkNext;
    case AutoTypeInputKey::kF1:
      return autotype_win32::kVkF1;
    case AutoTypeInputKey::kF2:
      return autotype_win32::kVkF1 + 1u;
    case AutoTypeInputKey::kF3:
      return autotype_win32::kVkF1 + 2u;
    case AutoTypeInputKey::kF4:
      return autotype_win32::kVkF1 + 3u;
    case AutoTypeInputKey::kF5:
      return autotype_win32::kVkF1 + 4u;
    case AutoTypeInputKey::kF6:
      return autotype_win32::kVkF1 + 5u;
    case AutoTypeInputKey::kF7:
      return autotype_win32::kVkF1 + 6u;
    case AutoTypeInputKey::kF8:
      return autotype_win32::kVkF1 + 7u;
    case AutoTypeInputKey::kF9:
      return autotype_win32::kVkF1 + 8u;
    case AutoTypeInputKey::kF10:
      return autotype_win32::kVkF1 + 9u;
    case AutoTypeInputKey::kF11:
      return autotype_win32::kVkF1 + 10u;
    case AutoTypeInputKey::kF12:
      return autotype_win32::kVkF1 + 11u;
    case AutoTypeInputKey::kF13:
      return autotype_win32::kVkF1 + 12u;
    case AutoTypeInputKey::kF14:
      return autotype_win32::kVkF1 + 13u;
    case AutoTypeInputKey::kF15:
      return autotype_win32::kVkF1 + 14u;
    case AutoTypeInputKey::kF16:
      return autotype_win32::kVkF1 + 15u;
    case AutoTypeInputKey::kClearField:
      return std::nullopt;
  }
  return std::nullopt;
}

inline bool IsExtendedInputKey(AutoTypeInputKey key) noexcept {
  switch (key) {
    case AutoTypeInputKey::kDelete:
    case AutoTypeInputKey::kInsert:
    case AutoTypeInputKey::kUp:
    case AutoTypeInputKey::kDown:
    case AutoTypeInputKey::kLeft:
    case AutoTypeInputKey::kRight:
    case AutoTypeInputKey::kHome:
    case AutoTypeInputKey::kEnd:
    case AutoTypeInputKey::kPageUp:
    case AutoTypeInputKey::kPageDown:
      return true;
    default:
      return false;
  }
}

inline std::string AutoTypeJsonEscape(std::string_view text) {
  std::string out;
  out.reserve(text.size() + 8);
  for (const char raw_ch : text) {
    const unsigned char ch = static_cast<unsigned char>(raw_ch);
    switch (ch) {
      case '"':
        out.append("\\\"");
        break;
      case '\\':
        out.append("\\\\");
        break;
      case '\b':
        out.append("\\b");
        break;
      case '\f':
        out.append("\\f");
        break;
      case '\n':
        out.append("\\n");
        break;
      case '\r':
        out.append("\\r");
        break;
      case '\t':
        out.append("\\t");
        break;
      default:
        if (ch < 0x20) {
          char buf[7]{};
          std::snprintf(buf, sizeof(buf), "\\u%04x", static_cast<unsigned int>(ch));
          out.append(buf);
        } else {
          out.push_back(static_cast<char>(ch));
        }
        break;
    }
  }
  return out;
}

inline std::string EncodeAutoTypeTargetJson(const AutoTypeWindowTarget& target) {
  std::string out = "{\"windowHandle\":\"";
  out.append(AutoTypeJsonEscape(target.window_handle));
  out.append("\",\"windowTitle\":\"");
  out.append(AutoTypeJsonEscape(target.window_title));
  out.append("\",\"appId\":");
  if (target.app_id.has_value() && !target.app_id->empty()) {
    out.push_back('"');
    out.append(AutoTypeJsonEscape(*target.app_id));
    out.push_back('"');
  } else {
    out.append("null");
  }
  out.append(",\"appName\":");
  if (target.app_name.has_value() && !target.app_name->empty()) {
    out.push_back('"');
    out.append(AutoTypeJsonEscape(*target.app_name));
    out.push_back('"');
  } else {
    out.append("null");
  }
  out.push_back('}');
  return out;
}

inline std::string FormatWindowHandleDecimal(uintptr_t handle) {
  return std::to_string(handle);
}

inline std::optional<uintptr_t> ParseWindowHandleDecimal(std::string_view text) noexcept {
  if (text.empty()) {
    return std::nullopt;
  }
  constexpr uintptr_t kMax = std::numeric_limits<uintptr_t>::max();
  uintptr_t value = 0;
  for (const char ch : text) {
    if (ch < '0' || ch > '9') {
      return std::nullopt;
    }
    const uintptr_t digit = static_cast<uintptr_t>(ch - '0');
    if (value > (kMax - digit) / 10) {
      return std::nullopt;
    }
    value = value * 10 + digit;
  }
  if (value == 0) {
    return std::nullopt;
  }
  return value;
}

inline std::string ExtractExecutableBaseName(std::string_view path) {
  const size_t slash = path.find_last_of("\\/");
  if (slash == std::string_view::npos) {
    return std::string(path);
  }
  return std::string(path.substr(slash + 1));
}

inline std::string StripExeExtension(std::string_view filename) {
  if (filename.size() > 4) {
    const std::string_view ext = filename.substr(filename.size() - 4);
    const auto lower = [](char c) -> char {
      return (c >= 'A' && c <= 'Z') ? static_cast<char>(c - 'A' + 'a') : c;
    };
    if (ext[0] == '.' && lower(ext[1]) == 'e' && lower(ext[2]) == 'x' && lower(ext[3]) == 'e') {
      return std::string(filename.substr(0, filename.size() - 4));
    }
  }
  return std::string(filename);
}

// Strict UTF-8 decoder emitting UTF-16 code units (uint16_t) suitable for Win32 KEYEVENTF_UNICODE.
// Rejects overlong encodings, lone surrogates, truncated sequences, and code points > U+10FFFF.
// Wipes *out on failure.
inline bool Utf8ToUtf16Units(std::string_view utf8, std::vector<uint16_t>* out) {
  if (out == nullptr) {
    return false;
  }
  AutoTypeWipeUtf16(*out);
  out->reserve(utf8.size());
  size_t i = 0;
  while (i < utf8.size()) {
    const uint8_t b0 = static_cast<uint8_t>(utf8[i]);
    uint32_t cp = 0;
    if (b0 < 0x80) {
      cp = b0;
      i += 1;
    } else if ((b0 & 0xE0) == 0xC0) {
      if (i + 1 >= utf8.size()) {
        AutoTypeWipeUtf16(*out);
        return false;
      }
      const uint8_t b1 = static_cast<uint8_t>(utf8[i + 1]);
      if ((b1 & 0xC0) != 0x80) {
        AutoTypeWipeUtf16(*out);
        return false;
      }
      cp = (static_cast<uint32_t>(b0 & 0x1F) << 6) | static_cast<uint32_t>(b1 & 0x3F);
      if (cp < 0x80) {
        AutoTypeWipeUtf16(*out);
        return false;
      }
      i += 2;
    } else if ((b0 & 0xF0) == 0xE0) {
      if (i + 2 >= utf8.size()) {
        AutoTypeWipeUtf16(*out);
        return false;
      }
      const uint8_t b1 = static_cast<uint8_t>(utf8[i + 1]);
      const uint8_t b2 = static_cast<uint8_t>(utf8[i + 2]);
      if ((b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80) {
        AutoTypeWipeUtf16(*out);
        return false;
      }
      cp = (static_cast<uint32_t>(b0 & 0x0F) << 12) | (static_cast<uint32_t>(b1 & 0x3F) << 6) |
           static_cast<uint32_t>(b2 & 0x3F);
      if (cp < 0x800 || (cp >= 0xD800 && cp <= 0xDFFF)) {
        AutoTypeWipeUtf16(*out);
        return false;
      }
      i += 3;
    } else if ((b0 & 0xF8) == 0xF0) {
      if (i + 3 >= utf8.size()) {
        AutoTypeWipeUtf16(*out);
        return false;
      }
      const uint8_t b1 = static_cast<uint8_t>(utf8[i + 1]);
      const uint8_t b2 = static_cast<uint8_t>(utf8[i + 2]);
      const uint8_t b3 = static_cast<uint8_t>(utf8[i + 3]);
      if ((b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80 || (b3 & 0xC0) != 0x80) {
        AutoTypeWipeUtf16(*out);
        return false;
      }
      cp = (static_cast<uint32_t>(b0 & 0x07) << 18) | (static_cast<uint32_t>(b1 & 0x3F) << 12) |
           (static_cast<uint32_t>(b2 & 0x3F) << 6) | static_cast<uint32_t>(b3 & 0x3F);
      if (cp < 0x10000 || cp > 0x10FFFF) {
        AutoTypeWipeUtf16(*out);
        return false;
      }
      i += 4;
    } else {
      AutoTypeWipeUtf16(*out);
      return false;
    }

    if (cp <= 0xFFFF) {
      out->push_back(static_cast<uint16_t>(cp));
    } else {
      const uint32_t adjusted = cp - 0x10000;
      out->push_back(static_cast<uint16_t>(0xD800 + (adjusted >> 10)));
      out->push_back(static_cast<uint16_t>(0xDC00 + (adjusted & 0x3FF)));
    }
  }
  return true;
}

namespace autotype_detail {

inline void AppendUtf8CodePoint(std::string& out, uint32_t cp) {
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

class AutoTypeJsonReader {
 public:
  explicit AutoTypeJsonReader(std::string_view input) : input_(input) {}

  void SkipWs() noexcept {
    while (pos_ < input_.size()) {
      const char ch = input_[pos_];
      if (ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n') {
        ++pos_;
      } else {
        break;
      }
    }
  }

  bool AtEnd() noexcept {
    SkipWs();
    return pos_ >= input_.size();
  }

  bool Consume(char expected) noexcept {
    SkipWs();
    if (pos_ < input_.size() && input_[pos_] == expected) {
      ++pos_;
      return true;
    }
    return false;
  }

  bool ConsumeLiteral(std::string_view literal) noexcept {
    SkipWs();
    if (input_.substr(pos_, literal.size()) == literal) {
      pos_ += literal.size();
      return true;
    }
    return false;
  }

  bool ParseString(std::string* out) {
    if (out == nullptr) {
      return false;
    }
    AutoTypeWipeString(*out);
    SkipWs();
    if (pos_ >= input_.size() || input_[pos_] != '"') {
      return false;
    }
    ++pos_;
    while (pos_ < input_.size()) {
      const char ch = input_[pos_++];
      if (ch == '"') {
        return true;
      }
      if (ch == '\\') {
        if (pos_ >= input_.size()) {
          AutoTypeWipeString(*out);
          return false;
        }
        const char esc = input_[pos_++];
        switch (esc) {
          case '"':
            out->push_back('"');
            break;
          case '\\':
            out->push_back('\\');
            break;
          case '/':
            out->push_back('/');
            break;
          case 'b':
            out->push_back('\b');
            break;
          case 'f':
            out->push_back('\f');
            break;
          case 'n':
            out->push_back('\n');
            break;
          case 'r':
            out->push_back('\r');
            break;
          case 't':
            out->push_back('\t');
            break;
          case 'u': {
            uint32_t code = 0;
            if (!ParseHex4(&code)) {
              AutoTypeWipeString(*out);
              return false;
            }
            if (code >= 0xD800 && code <= 0xDBFF) {
              if (pos_ + 2 > input_.size() || input_[pos_] != '\\' || input_[pos_ + 1] != 'u') {
                AutoTypeWipeString(*out);
                return false;
              }
              pos_ += 2;
              uint32_t low = 0;
              if (!ParseHex4(&low) || low < 0xDC00 || low > 0xDFFF) {
                AutoTypeWipeString(*out);
                return false;
              }
              code = 0x10000 + (((code - 0xD800) << 10) | (low - 0xDC00));
            } else if (code >= 0xDC00 && code <= 0xDFFF) {
              AutoTypeWipeString(*out);
              return false;
            }
            AppendUtf8CodePoint(*out, code);
            break;
          }
          default:
            AutoTypeWipeString(*out);
            return false;
        }
      } else if (static_cast<unsigned char>(ch) < 0x20) {
        AutoTypeWipeString(*out);
        return false;
      } else {
        out->push_back(ch);
      }
    }
    AutoTypeWipeString(*out);
    return false;
  }

  std::optional<uint32_t> ParseU32() noexcept {
    SkipWs();
    if (pos_ >= input_.size()) {
      return std::nullopt;
    }
    const char first = input_[pos_];
    if (first < '0' || first > '9') {
      return std::nullopt;
    }
    if (first == '0' && pos_ + 1 < input_.size() && input_[pos_ + 1] >= '0' &&
        input_[pos_ + 1] <= '9') {
      return std::nullopt;
    }
    constexpr uint32_t kMax = std::numeric_limits<uint32_t>::max();
    uint32_t value = 0;
    while (pos_ < input_.size()) {
      const char ch = input_[pos_];
      if (ch < '0' || ch > '9') {
        break;
      }
      const uint32_t digit = static_cast<uint32_t>(ch - '0');
      if (value > (kMax - digit) / 10) {
        return std::nullopt;
      }
      value = value * 10 + digit;
      ++pos_;
    }
    if (pos_ < input_.size()) {
      const char next = input_[pos_];
      if (next == '.' || next == 'e' || next == 'E') {
        return std::nullopt;
      }
    }
    return value;
  }

  bool SkipValue() {
    SkipWs();
    if (pos_ >= input_.size()) {
      return false;
    }
    const char ch = input_[pos_];
    if (ch == '"') {
      std::string scratch;
      const bool ok = ParseString(&scratch);
      AutoTypeWipeString(scratch);
      return ok;
    }
    if (ch == 't') return ConsumeLiteral("true");
    if (ch == 'f') return ConsumeLiteral("false");
    if (ch == 'n') return ConsumeLiteral("null");
    if (ch == '[') {
      ++pos_;
      if (Consume(']')) return true;
      for (;;) {
        if (!SkipValue()) return false;
        if (Consume(']')) return true;
        if (!Consume(',')) return false;
      }
    }
    if (ch == '{') {
      ++pos_;
      if (Consume('}')) return true;
      std::string key_scratch;
      for (;;) {
        if (!ParseString(&key_scratch) || !Consume(':') || !SkipValue()) {
          AutoTypeWipeString(key_scratch);
          return false;
        }
        AutoTypeWipeString(key_scratch);
        if (Consume('}')) return true;
        if (!Consume(',')) return false;
      }
    }
    if (ch == '-' || (ch >= '0' && ch <= '9')) {
      ++pos_;
      while (pos_ < input_.size()) {
        const char c = input_[pos_];
        if ((c >= '0' && c <= '9') || c == '.' || c == 'e' || c == 'E' || c == '+' || c == '-') {
          ++pos_;
        } else {
          break;
        }
      }
      return true;
    }
    return false;
  }

 private:
  bool ParseHex4(uint32_t* out) noexcept {
    if (pos_ + 4 > input_.size()) {
      return false;
    }
    uint32_t val = 0;
    for (int i = 0; i < 4; ++i) {
      const char c = input_[pos_++];
      val <<= 4;
      if (c >= '0' && c <= '9') {
        val |= static_cast<uint32_t>(c - '0');
      } else if (c >= 'a' && c <= 'f') {
        val |= static_cast<uint32_t>(10 + (c - 'a'));
      } else if (c >= 'A' && c <= 'F') {
        val |= static_cast<uint32_t>(10 + (c - 'A'));
      } else {
        return false;
      }
    }
    *out = val;
    return true;
  }

  std::string_view input_;
  size_t pos_ = 0;
};

}  // namespace autotype_detail

inline std::optional<ParsedGlobalHotkey> ParseGlobalHotkeyJson(std::string_view json) {
  autotype_detail::AutoTypeJsonReader reader(json);
  if (!reader.Consume('{') || reader.Consume('}')) {
    return std::nullopt;
  }
  bool has_modifiers = false;
  bool has_key = false;
  uint32_t modifiers = 0;
  std::string key_name;
  std::string field_name;

  for (;;) {
    if (!reader.ParseString(&field_name) || !reader.Consume(':')) {
      return std::nullopt;
    }
    if (field_name == "modifiers") {
      if (has_modifiers) {
        return std::nullopt;
      }
      auto mods = reader.ParseU32();
      if (!mods.has_value()) {
        return std::nullopt;
      }
      modifiers = *mods;
      has_modifiers = true;
    } else if (field_name == "key") {
      if (has_key || !reader.ParseString(&key_name)) {
        return std::nullopt;
      }
      has_key = true;
    } else if (!reader.SkipValue()) {
      return std::nullopt;
    }
    if (reader.Consume('}')) {
      break;
    }
    if (!reader.Consume(',')) {
      return std::nullopt;
    }
  }
  if (!reader.AtEnd() || !has_modifiers || !has_key) {
    return std::nullopt;
  }
  auto win_mods = MapHotkeyModifiersToWin32(modifiers);
  auto vk = MapHotkeyKeyToWin32Vk(key_name);
  if (!win_mods.has_value() || !vk.has_value()) {
    return std::nullopt;
  }
  return ParsedGlobalHotkey{modifiers, *win_mods, *vk};
}

// Parses steps JSON array into a wipeable AutoTypeSequence.
// On failure, wipes *out and optionally sets *out_error_status to KEEVA_OP_ERR_UNSUPPORTED
// (unknown key) or KEEVA_OP_ERR_FAILED (malformed JSON).
inline bool ParseInputStepsJson(std::string_view json, AutoTypeSequence* out,
                                uint32_t* out_error_status = nullptr) {
  auto fail = [&](uint32_t status) -> bool {
    if (out != nullptr) {
      out->Wipe();
    }
    if (out_error_status != nullptr) {
      *out_error_status = status;
    }
    return false;
  };
  if (out == nullptr) {
    return fail(KEEVA_OP_ERR_FAILED);
  }
  out->Wipe();

  autotype_detail::AutoTypeJsonReader reader(json);
  if (!reader.Consume('[')) {
    return fail(KEEVA_OP_ERR_FAILED);
  }
  if (reader.Consume(']')) {
    return reader.AtEnd() ? true : fail(KEEVA_OP_ERR_FAILED);
  }

  std::string field_name;
  std::string value_str;
  for (;;) {
    if (!reader.Consume('{') || reader.Consume('}')) {
      return fail(KEEVA_OP_ERR_FAILED);
    }
    bool has_primary = false;
    bool has_modifiers = false;
    AutoTypeStep step;
    for (;;) {
      if (!reader.ParseString(&field_name) || !reader.Consume(':')) {
        return fail(KEEVA_OP_ERR_FAILED);
      }
      if (field_name == "text") {
        if (!reader.ParseString(&value_str) || has_primary) {
          AutoTypeWipeString(value_str);
          return fail(KEEVA_OP_ERR_FAILED);
        }
        has_primary = true;
        step.kind = AutoTypeStepKind::kText;
        step.text = std::move(value_str);
        value_str.clear();
      } else if (field_name == "key") {
        if (!reader.ParseString(&value_str) || has_primary) {
          AutoTypeWipeString(value_str);
          return fail(KEEVA_OP_ERR_FAILED);
        }
        auto parsed_key = ParseInputKeyWireName(value_str);
        AutoTypeWipeString(value_str);
        if (!parsed_key.has_value()) {
          return fail(KEEVA_OP_ERR_UNSUPPORTED);
        }
        has_primary = true;
        step.kind = AutoTypeStepKind::kKey;
        step.key = *parsed_key;
      } else if (field_name == "char") {
        if (!reader.ParseString(&value_str) || has_primary) {
          AutoTypeWipeString(value_str);
          return fail(KEEVA_OP_ERR_FAILED);
        }
        std::vector<uint16_t> units;
        AutoTypeWipeUtf16Guard guard{units};
        const bool decoded = Utf8ToUtf16Units(value_str, &units);
        AutoTypeWipeString(value_str);
        if (!decoded) {
          return fail(KEEVA_OP_ERR_FAILED);
        }
        uint32_t cp = 0;
        if (units.size() == 1) {
          cp = units[0];
        } else if (units.size() == 2 && units[0] >= 0xD800 && units[0] <= 0xDBFF &&
                   units[1] >= 0xDC00 && units[1] <= 0xDFFF) {
          cp = 0x10000u + ((static_cast<uint32_t>(units[0] - 0xD800) << 10) |
                           static_cast<uint32_t>(units[1] - 0xDC00));
        } else {
          return fail(KEEVA_OP_ERR_FAILED);
        }
        has_primary = true;
        step.kind = AutoTypeStepKind::kChar;
        step.codepoint = cp;
      } else if (field_name == "modifiers") {
        auto mods = reader.ParseU32();
        if (!mods.has_value() || has_modifiers) {
          return fail(KEEVA_OP_ERR_FAILED);
        }
        if (*mods == 0 || (*mods & ~kHotkeyModMask) != 0) {
          return fail(KEEVA_OP_ERR_FAILED);
        }
        has_modifiers = true;
        step.modifiers = *mods;
      } else if (field_name == "delayMs") {
        auto ms = reader.ParseU32();
        if (!ms.has_value() || has_primary) {
          return fail(KEEVA_OP_ERR_FAILED);
        }
        has_primary = true;
        step.kind = AutoTypeStepKind::kDelayMs;
        step.delay_ms = *ms;
      } else if (!reader.SkipValue()) {
        return fail(KEEVA_OP_ERR_FAILED);
      }
      if (reader.Consume('}')) {
        break;
      }
      if (!reader.Consume(',')) {
        return fail(KEEVA_OP_ERR_FAILED);
      }
    }
    if (!has_primary) {
      return fail(KEEVA_OP_ERR_FAILED);
    }
    if (step.kind == AutoTypeStepKind::kChar && !has_modifiers) {
      return fail(KEEVA_OP_ERR_FAILED);
    }
    if (has_modifiers &&
        (step.kind == AutoTypeStepKind::kText || step.kind == AutoTypeStepKind::kDelayMs ||
         (step.kind == AutoTypeStepKind::kKey && step.key == AutoTypeInputKey::kClearField))) {
      return fail(KEEVA_OP_ERR_FAILED);
    }
    out->steps.push_back(std::move(step));
    if (reader.Consume(']')) {
      break;
    }
    if (!reader.Consume(',')) {
      return fail(KEEVA_OP_ERR_FAILED);
    }
  }
  if (!reader.AtEnd()) {
    return fail(KEEVA_OP_ERR_FAILED);
  }
  return true;
}

#ifdef _WIN32

class AutoTypeHost {
 public:
  AutoTypeHost() = default;
  ~AutoTypeHost() = default;

  AutoTypeHost(const AutoTypeHost&) = delete;
  AutoTypeHost& operator=(const AutoTypeHost&) = delete;

  // Must be called on the thread that owns hwnd.
  AutoTypeOpResult ApplyGlobalHotkey(HWND hwnd, std::string_view hotkey_json);
  // Must be called on the thread that owns hwnd.
  void Unregister(HWND hwnd) noexcept;

  // Signals any in-flight input injection sequence to stop promptly.
  void CancelPending() noexcept { cancel_epoch_.fetch_add(1, std::memory_order_acq_rel); }

  // Marks the host as shutting down so no new sequences start.
  void BeginShutdown() noexcept {
    shutting_down_.store(true, std::memory_order_release);
    CancelPending();
  }

  // Captures the current foreground window target JSON, or nullopt if none or own process.
  std::optional<std::string> CaptureForegroundTargetJson() const;

  // Executes an input injection sequence synchronously on a worker thread.
  AutoTypeOpResult PerformInputSequence(std::string_view window_handle,
                                        std::string_view steps_json) const;

 private:
  bool hotkey_registered_ = false;
  uint32_t registered_win_mods_ = 0;
  uint32_t registered_vk_ = 0;
  std::atomic<uint64_t> cancel_epoch_{0};
  std::atomic<bool> shutting_down_{false};
};

#endif  // _WIN32

}  // namespace keeva::win

#endif  // RUNNER_AUTOTYPE_HOST_H_
