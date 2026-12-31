#include "autotype_host.h"

#include <algorithm>
#include <array>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <limits>
#include <thread>
#include <utility>

#ifdef __linux__
#include <dlfcn.h>
#include <gdk/gdk.h>
#include <unistd.h>
#endif

namespace keeva::linux_host {

namespace {

// Standard X11 KeySym constants (from X11/keysymdef.h) to avoid X11 dev header dependency.
constexpr uint32_t kXkBackSpace = 0xff08u;
constexpr uint32_t kXkTab = 0xff09u;
constexpr uint32_t kXkReturn = 0xff0du;
constexpr uint32_t kXkEscape = 0xff1bu;
constexpr uint32_t kXkHome = 0xff50u;
constexpr uint32_t kXkLeft = 0xff51u;
constexpr uint32_t kXkUp = 0xff52u;
constexpr uint32_t kXkRight = 0xff53u;
constexpr uint32_t kXkDown = 0xff54u;
constexpr uint32_t kXkPageUp = 0xff55u;
constexpr uint32_t kXkPageDown = 0xff56u;
constexpr uint32_t kXkEnd = 0xff57u;
constexpr uint32_t kXkInsert = 0xff63u;
constexpr uint32_t kXkDelete = 0xffffu;
constexpr uint32_t kXkF1 = 0xffbeu;
constexpr uint32_t kXkSpace = 0x0020u;
constexpr uint32_t kXkGrave = 0x0060u;

void AppendUtf8(std::string* out, uint32_t cp) {
  if (cp <= 0x7Fu) {
    out->push_back(static_cast<char>(cp));
  } else if (cp <= 0x7FFu) {
    out->push_back(static_cast<char>(0xC0u | (cp >> 6)));
    out->push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
  } else if (cp <= 0xFFFFu) {
    out->push_back(static_cast<char>(0xE0u | (cp >> 12)));
    out->push_back(static_cast<char>(0x80u | ((cp >> 6) & 0x3Fu)));
    out->push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
  } else if (cp <= 0x10FFFFu) {
    out->push_back(static_cast<char>(0xF0u | (cp >> 18)));
    out->push_back(static_cast<char>(0x80u | ((cp >> 12) & 0x3Fu)));
    out->push_back(static_cast<char>(0x80u | ((cp >> 6) & 0x3Fu)));
    out->push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
  }
}

class JsonParser {
 public:
  explicit JsonParser(std::string_view input) : input_(input) {}

  void SkipWs() {
    while (pos_ < input_.size()) {
      const char ch = input_[pos_];
      if (ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n') {
        ++pos_;
      } else {
        break;
      }
    }
  }

  bool AtEnd() {
    SkipWs();
    return pos_ >= input_.size();
  }

  bool Consume(char expected) {
    SkipWs();
    if (pos_ < input_.size() && input_[pos_] == expected) {
      ++pos_;
      return true;
    }
    return false;
  }

  bool ParseUint32(uint32_t* out) {
    SkipWs();
    if (pos_ >= input_.size() || input_[pos_] < '0' || input_[pos_] > '9') {
      return false;
    }
    const size_t start = pos_;
    uint64_t acc = 0;
    while (pos_ < input_.size() && input_[pos_] >= '0' && input_[pos_] <= '9') {
      acc = acc * 10u + static_cast<uint64_t>(input_[pos_] - '0');
      if (acc > std::numeric_limits<uint32_t>::max()) {
        return false;
      }
      ++pos_;
    }
    if (pos_ - start > 1 && input_[start] == '0') {
      return false;
    }
    if (pos_ < input_.size()) {
      const char next = input_[pos_];
      if (next == '.' || next == 'e' || next == 'E') {
        return false;
      }
    }
    *out = static_cast<uint32_t>(acc);
    return true;
  }

  bool ParseString(std::string* out) {
    SkipWs();
    if (pos_ >= input_.size() || input_[pos_] != '"') {
      return false;
    }
    ++pos_;
    AutoTypeWipeString(*out);
    while (pos_ < input_.size()) {
      const char ch = input_[pos_++];
      if (ch == '"') {
        return true;
      }
      if (static_cast<unsigned char>(ch) < 0x20u) {
        AutoTypeWipeString(*out);
        return false;
      }
      if (ch != '\\') {
        out->push_back(ch);
        continue;
      }
      if (pos_ >= input_.size()) {
        AutoTypeWipeString(*out);
        return false;
      }
      const char esc = input_[pos_++];
      switch (esc) {
        case '"': out->push_back('"'); break;
        case '\\': out->push_back('\\'); break;
        case '/': out->push_back('/'); break;
        case 'b': out->push_back('\b'); break;
        case 'f': out->push_back('\f'); break;
        case 'n': out->push_back('\n'); break;
        case 'r': out->push_back('\r'); break;
        case 't': out->push_back('\t'); break;
        case 'u': {
          uint32_t hi = 0;
          if (!ParseHex4(&hi)) {
            AutoTypeWipeString(*out);
            return false;
          }
          if (hi >= 0xD800u && hi <= 0xDBFFu) {
            if (pos_ + 2 > input_.size() || input_[pos_] != '\\' || input_[pos_ + 1] != 'u') {
              AutoTypeWipeString(*out);
              return false;
            }
            pos_ += 2;
            uint32_t lo = 0;
            if (!ParseHex4(&lo) || lo < 0xDC00u || lo > 0xDFFFu) {
              AutoTypeWipeString(*out);
              return false;
            }
            const uint32_t cp = 0x10000u + (((hi - 0xD800u) << 10) | (lo - 0xDC00u));
            AppendUtf8(out, cp);
          } else if (hi >= 0xDC00u && hi <= 0xDFFFu) {
            AutoTypeWipeString(*out);
            return false;
          } else {
            AppendUtf8(out, hi);
          }
          break;
        }
        default:
          AutoTypeWipeString(*out);
          return false;
      }
    }
    AutoTypeWipeString(*out);
    return false;
  }

 private:
  bool ParseHex4(uint32_t* out) {
    if (pos_ + 4 > input_.size()) {
      return false;
    }
    uint32_t acc = 0;
    for (int i = 0; i < 4; ++i) {
      const char c = input_[pos_++];
      acc <<= 4;
      if (c >= '0' && c <= '9') acc |= static_cast<uint32_t>(c - '0');
      else if (c >= 'a' && c <= 'f') acc |= static_cast<uint32_t>(c - 'a' + 10);
      else if (c >= 'A' && c <= 'F') acc |= static_cast<uint32_t>(c - 'A' + 10);
      else return false;
    }
    *out = acc;
    return true;
  }

  std::string_view input_;
  size_t pos_ = 0;
};

#ifdef __linux__

// Minimal X11 ABI declarations so we never require X11/Xtst dev packages or link flags.
struct XDisplay;
using XWindow = unsigned long;
using XAtom = unsigned long;
using XTime = unsigned long;
using XKeySym = unsigned long;
using XKeyCode = unsigned char;
using XBool = int;
using XStatus = int;

constexpr int kXKeyPress = 2;
constexpr int kXClientMessage = 33;
constexpr int kXBadAccess = 10;
constexpr int kXSuccess = 0;
constexpr unsigned long kXNone = 0UL;
constexpr unsigned long kXCurrentTime = 0UL;
constexpr XAtom kXaWindow = 33UL;
constexpr XAtom kXaCardinal = 6UL;
constexpr XAtom kXaString = 31UL;
constexpr long kXAnyPropertyType = 0L;
constexpr int kXGrabModeAsync = 1;
constexpr long kXSubstructureRedirectMask = 1L << 20;
constexpr long kXSubstructureNotifyMask = 1L << 19;

constexpr unsigned int kXShiftMask = 1u << 0;
constexpr unsigned int kXLockMask = 1u << 1;
constexpr unsigned int kXControlMask = 1u << 2;
constexpr unsigned int kXMod1Mask = 1u << 3;
constexpr unsigned int kXMod2Mask = 1u << 4;
constexpr unsigned int kXMod4Mask = 1u << 6;
constexpr unsigned int kXHotkeyStateMask =
    kXShiftMask | kXControlMask | kXMod1Mask | kXMod4Mask;

constexpr uint32_t kXkControlL = 0xffe3u;
constexpr uint32_t kXkControlR = 0xffe4u;
constexpr uint32_t kXkShiftL = 0xffe1u;
constexpr uint32_t kXkShiftR = 0xffe2u;
constexpr uint32_t kXkAltL = 0xffe9u;
constexpr uint32_t kXkAltR = 0xffeau;
constexpr uint32_t kXkSuperL = 0xffebu;
constexpr uint32_t kXkSuperR = 0xffecu;
constexpr uint32_t kXkMetaL = 0xffe7u;
constexpr uint32_t kXkMetaR = 0xffe8u;
constexpr uint32_t kXkIsoLevel3Shift = 0xfe03u;
constexpr uint32_t kXkModeSwitch = 0xff7eu;

struct XKeyEventAbi {
  int type;
  unsigned long serial;
  XBool send_event;
  XDisplay* display;
  XWindow window;
  XWindow root;
  XWindow subwindow;
  XTime time;
  int x;
  int y;
  int x_root;
  int y_root;
  unsigned int state;
  unsigned int keycode;
  XBool same_screen;
};

struct XClientMessageEventAbi {
  int type;
  unsigned long serial;
  XBool send_event;
  XDisplay* display;
  XWindow window;
  XAtom message_type;
  int format;
  union {
    char b[20];
    short s[10];
    long l[5];
  } data;
};

union XEventAbi {
  int type;
  XKeyEventAbi xkey;
  XClientMessageEventAbi xclient;
  long pad[24];
};

using XOpenDisplayFn = XDisplay* (*)(const char*);
using XCloseDisplayFn = int (*)(XDisplay*);
using XDefaultRootWindowFn = XWindow (*)(XDisplay*);
using XInternAtomFn = XAtom (*)(XDisplay*, const char*, XBool);
using XGetWindowPropertyFn = int (*)(
    XDisplay*, XWindow, XAtom, long, long, XBool, XAtom,
    XAtom*, int*, unsigned long*, unsigned long*, unsigned char**);
using XFreeFn = int (*)(void*);
using XGrabKeyFn = int (*)(XDisplay*, int, unsigned int, XWindow, XBool, int, int);
using XUngrabKeyFn = int (*)(XDisplay*, int, unsigned int, XWindow);
using XKeysymToKeycodeFn = XKeyCode (*)(XDisplay*, XKeySym);
using XDisplayKeycodesFn = int (*)(XDisplay*, int*, int*);
using XGetKeyboardMappingFn = XKeySym* (*)(XDisplay*, XKeyCode, int, int*);
using XChangeKeyboardMappingFn = int (*)(XDisplay*, int, int, XKeySym*, int);
using XQueryKeymapFn = int (*)(XDisplay*, char[32]);
using XQueryPointerFn = XBool (*)(
    XDisplay*, XWindow, XWindow*, XWindow*, int*, int*, int*, int*, unsigned int*);
using XSyncFn = int (*)(XDisplay*, XBool);
using XFlushFn = int (*)(XDisplay*);
using XSendEventFn = XStatus (*)(XDisplay*, XWindow, XBool, long, XEventAbi*);
using XTestFakeKeyEventFn = int (*)(XDisplay*, unsigned int, XBool, unsigned long);
using GdkX11DisplayGetXDisplayFn = XDisplay* (*)(GdkDisplay*);
using GdkX11DisplayErrorTrapPushFn = void (*)(GdkDisplay*);
using GdkX11DisplayErrorTrapPopFn = int (*)(GdkDisplay*);

struct X11Api {
  void* x11_handle = nullptr;
  void* xtst_handle = nullptr;
  bool loaded = false;

  XOpenDisplayFn open_display = nullptr;
  XCloseDisplayFn close_display = nullptr;
  XDefaultRootWindowFn default_root_window = nullptr;
  XInternAtomFn intern_atom = nullptr;
  XGetWindowPropertyFn get_window_property = nullptr;
  XFreeFn xfree = nullptr;
  XGrabKeyFn grab_key = nullptr;
  XUngrabKeyFn ungrab_key = nullptr;
  XKeysymToKeycodeFn keysym_to_keycode = nullptr;
  XDisplayKeycodesFn display_keycodes = nullptr;
  XGetKeyboardMappingFn get_keyboard_mapping = nullptr;
  XChangeKeyboardMappingFn change_keyboard_mapping = nullptr;
  XQueryKeymapFn query_keymap = nullptr;
  XQueryPointerFn query_pointer = nullptr;
  XSyncFn sync = nullptr;
  XFlushFn flush = nullptr;
  XSendEventFn send_event = nullptr;
  XTestFakeKeyEventFn fake_key_event = nullptr;
  GdkX11DisplayGetXDisplayFn gdk_get_xdisplay = nullptr;
  GdkX11DisplayErrorTrapPushFn gdk_error_trap_push = nullptr;
  GdkX11DisplayErrorTrapPopFn gdk_error_trap_pop = nullptr;

  template <typename Fn>
  static bool LoadSym(void* handle, const char* name, Fn* out) {
    void* sym = ::dlsym(handle, name);
    if (sym == nullptr) {
      return false;
    }
    *out = reinterpret_cast<Fn>(sym);
    return true;
  }

  bool EnsureLoaded() {
    if (loaded) {
      return true;
    }
    x11_handle = ::dlopen("libX11.so.6", RTLD_LAZY | RTLD_LOCAL);
    xtst_handle = ::dlopen("libXtst.so.6", RTLD_LAZY | RTLD_LOCAL);
    if (x11_handle == nullptr || xtst_handle == nullptr) {
      Unload();
      return false;
    }
    const bool ok =
        LoadSym(x11_handle, "XOpenDisplay", &open_display) &&
        LoadSym(x11_handle, "XCloseDisplay", &close_display) &&
        LoadSym(x11_handle, "XDefaultRootWindow", &default_root_window) &&
        LoadSym(x11_handle, "XInternAtom", &intern_atom) &&
        LoadSym(x11_handle, "XGetWindowProperty", &get_window_property) &&
        LoadSym(x11_handle, "XFree", &xfree) &&
        LoadSym(x11_handle, "XGrabKey", &grab_key) &&
        LoadSym(x11_handle, "XUngrabKey", &ungrab_key) &&
        LoadSym(x11_handle, "XKeysymToKeycode", &keysym_to_keycode) &&
        LoadSym(x11_handle, "XDisplayKeycodes", &display_keycodes) &&
        LoadSym(x11_handle, "XGetKeyboardMapping", &get_keyboard_mapping) &&
        LoadSym(x11_handle, "XChangeKeyboardMapping", &change_keyboard_mapping) &&
        LoadSym(x11_handle, "XQueryKeymap", &query_keymap) &&
        LoadSym(x11_handle, "XQueryPointer", &query_pointer) &&
        LoadSym(x11_handle, "XSync", &sync) &&
        LoadSym(x11_handle, "XFlush", &flush) &&
        LoadSym(x11_handle, "XSendEvent", &send_event) &&
        LoadSym(xtst_handle, "XTestFakeKeyEvent", &fake_key_event) &&
        LoadSym(RTLD_DEFAULT, "gdk_x11_display_get_xdisplay", &gdk_get_xdisplay) &&
        LoadSym(RTLD_DEFAULT, "gdk_x11_display_error_trap_push", &gdk_error_trap_push) &&
        LoadSym(RTLD_DEFAULT, "gdk_x11_display_error_trap_pop", &gdk_error_trap_pop);
    if (!ok) {
      Unload();
      return false;
    }
    loaded = true;
    return true;
  }

  void Unload() {
    loaded = false;
    open_display = nullptr;
    close_display = nullptr;
    default_root_window = nullptr;
    intern_atom = nullptr;
    get_window_property = nullptr;
    xfree = nullptr;
    grab_key = nullptr;
    ungrab_key = nullptr;
    keysym_to_keycode = nullptr;
    display_keycodes = nullptr;
    get_keyboard_mapping = nullptr;
    change_keyboard_mapping = nullptr;
    query_keymap = nullptr;
    query_pointer = nullptr;
    sync = nullptr;
    flush = nullptr;
    send_event = nullptr;
    fake_key_event = nullptr;
    gdk_get_xdisplay = nullptr;
    gdk_error_trap_push = nullptr;
    gdk_error_trap_pop = nullptr;
    if (xtst_handle != nullptr) {
      ::dlclose(xtst_handle);
      xtst_handle = nullptr;
    }
    if (x11_handle != nullptr) {
      ::dlclose(x11_handle);
      x11_handle = nullptr;
    }
  }
};

// Must only be used on the GTK main thread; coordinates with GTK/GDK's own error trap stack.
class ScopedGdkXErrorTrap {
 public:
  ScopedGdkXErrorTrap(const X11Api& api, GdkDisplay* gdk_dpy)
      : api_(api), gdk_dpy_(gdk_dpy) {
    if (gdk_dpy_ != nullptr && api_.gdk_error_trap_push != nullptr &&
        api_.gdk_error_trap_pop != nullptr) {
      api_.gdk_error_trap_push(gdk_dpy_);
      active_ = true;
    }
  }

  ~ScopedGdkXErrorTrap() { Pop(); }

  ScopedGdkXErrorTrap(const ScopedGdkXErrorTrap&) = delete;
  ScopedGdkXErrorTrap& operator=(const ScopedGdkXErrorTrap&) = delete;

  int Pop() {
    if (!active_) {
      return 0;
    }
    active_ = false;
    return api_.gdk_error_trap_pop(gdk_dpy_);
  }

 private:
  const X11Api& api_;
  GdkDisplay* gdk_dpy_;
  bool active_ = false;
};

bool IsGdkX11Session() {
  GdkDisplay* display = gdk_display_get_default();
  if (display == nullptr) {
    return false;
  }
  const char* type_name = g_type_name(G_OBJECT_TYPE(display));
  return type_name != nullptr && std::strcmp(type_name, "GdkX11Display") == 0;
}

unsigned int HotkeyModsToX11(uint32_t mods) {
  unsigned int mask = 0;
  if ((mods & kHotkeyModCtrl) != 0) mask |= kXControlMask;
  if ((mods & kHotkeyModAlt) != 0) mask |= kXMod1Mask;
  if ((mods & kHotkeyModShift) != 0) mask |= kXShiftMask;
  if ((mods & kHotkeyModMeta) != 0) mask |= kXMod4Mask;
  return mask;
}

std::array<unsigned int, 4> LockMaskVariants() {
  return {0u, kXMod2Mask, kXLockMask, kXMod2Mask | kXLockMask};
}

std::optional<XWindow> QueryActiveWindow(const X11Api& api, XDisplay* dpy, XWindow root) {
  XAtom prop = api.intern_atom(dpy, "_NET_ACTIVE_WINDOW", 1);
  if (prop == kXNone) {
    return std::nullopt;
  }
  XAtom actual_type = kXNone;
  int actual_format = 0;
  unsigned long nitems = 0;
  unsigned long bytes_after = 0;
  unsigned char* data = nullptr;
  const int rc = api.get_window_property(
      dpy, root, prop, 0, 1, 0, kXaWindow,
      &actual_type, &actual_format, &nitems, &bytes_after, &data);
  if (rc != kXSuccess || data == nullptr) {
    if (data != nullptr) api.xfree(data);
    return std::nullopt;
  }
  std::optional<XWindow> result;
  if (actual_type == kXaWindow && actual_format == 32 && nitems >= 1) {
    XWindow win = *reinterpret_cast<XWindow*>(data);
    if (win != kXNone) {
      result = win;
    }
  }
  api.xfree(data);
  return result;
}

std::optional<unsigned long> QueryWindowPid(const X11Api& api, XDisplay* dpy, XWindow win) {
  XAtom prop = api.intern_atom(dpy, "_NET_WM_PID", 1);
  if (prop == kXNone) {
    return std::nullopt;
  }
  XAtom actual_type = kXNone;
  int actual_format = 0;
  unsigned long nitems = 0;
  unsigned long bytes_after = 0;
  unsigned char* data = nullptr;
  const int rc = api.get_window_property(
      dpy, win, prop, 0, 1, 0, kXaCardinal,
      &actual_type, &actual_format, &nitems, &bytes_after, &data);
  if (rc != kXSuccess || data == nullptr) {
    if (data != nullptr) api.xfree(data);
    return std::nullopt;
  }
  std::optional<unsigned long> pid;
  if (actual_type == kXaCardinal && actual_format == 32 && nitems >= 1) {
    pid = *reinterpret_cast<unsigned long*>(data);
  }
  api.xfree(data);
  return pid;
}

std::string QueryStringProperty(
    const X11Api& api, XDisplay* dpy, XWindow win, const char* atom_name, XAtom req_type) {
  XAtom prop = api.intern_atom(dpy, atom_name, 1);
  if (prop == kXNone) {
    return {};
  }
  XAtom actual_type = kXNone;
  int actual_format = 0;
  unsigned long nitems = 0;
  unsigned long bytes_after = 0;
  unsigned char* data = nullptr;
  const int rc = api.get_window_property(
      dpy, win, prop, 0, 1024, 0, req_type,
      &actual_type, &actual_format, &nitems, &bytes_after, &data);
  if (rc != kXSuccess || data == nullptr) {
    if (data != nullptr) api.xfree(data);
    return {};
  }
  std::string out;
  if (actual_format == 8 && nitems > 0) {
    out.assign(reinterpret_cast<const char*>(data), static_cast<size_t>(nitems));
  }
  api.xfree(data);
  return out;
}

AutoTypeTargetInfo QueryTargetInfo(const X11Api& api, XDisplay* dpy, XWindow win) {
  AutoTypeTargetInfo info;
  info.window_handle = FormatX11WindowHandle(win);

  XAtom utf8_atom = api.intern_atom(dpy, "UTF8_STRING", 1);
  if (utf8_atom != kXNone) {
    info.window_title = QueryStringProperty(api, dpy, win, "_NET_WM_NAME", utf8_atom);
  }
  if (info.window_title.empty()) {
    info.window_title = QueryStringProperty(api, dpy, win, "WM_NAME", kXAnyPropertyType);
  }
  const size_t nul_title = info.window_title.find('\0');
  if (nul_title != std::string::npos) {
    info.window_title.resize(nul_title);
  }

  std::string wm_class = QueryStringProperty(api, dpy, win, "WM_CLASS", kXaString);
  if (!wm_class.empty()) {
    const size_t first_nul = wm_class.find('\0');
    const std::string instance = wm_class.substr(0, first_nul);
    std::string class_name;
    if (first_nul != std::string::npos && first_nul + 1 < wm_class.size()) {
      const size_t second_nul = wm_class.find('\0', first_nul + 1);
      class_name = wm_class.substr(
          first_nul + 1,
          second_nul == std::string::npos ? std::string::npos : second_nul - first_nul - 1);
    }
    if (!instance.empty()) {
      info.app_id = instance;
    } else if (!class_name.empty()) {
      info.app_id = class_name;
    }
    if (!class_name.empty()) {
      info.app_name = class_name;
    } else if (!instance.empty()) {
      info.app_name = instance;
    }
  }
  return info;
}

bool IsKeyPressedInKeymap(const char keymap[32], XKeyCode keycode) {
  const unsigned int byte_idx = static_cast<unsigned int>(keycode) >> 3;
  const unsigned int bit_idx = static_cast<unsigned int>(keycode) & 7u;
  return byte_idx < 32u && (static_cast<unsigned char>(keymap[byte_idx]) & (1u << bit_idx)) != 0;
}

bool AnyPhysicalModifierHeld(const X11Api& api, XDisplay* dpy) {
  char keymap[32]{};
  api.query_keymap(dpy, keymap);
  constexpr std::array<uint32_t, 10> kModifierSyms = {
      kXkControlL, kXkControlR, kXkShiftL, kXkShiftR,
      kXkAltL, kXkAltR, kXkSuperL, kXkSuperR,
      kXkMetaL, kXkMetaR,
  };
  for (uint32_t sym : kModifierSyms) {
    const XKeyCode kc = api.keysym_to_keycode(dpy, sym);
    if (kc != 0 && IsKeyPressedInKeymap(keymap, kc)) {
      return true;
    }
  }
  return false;
}

void RequestActivateWindow(const X11Api& api, XDisplay* dpy, XWindow root, XWindow target) {
  XAtom net_active = api.intern_atom(dpy, "_NET_ACTIVE_WINDOW", 0);
  if (net_active == kXNone) {
    return;
  }
  XEventAbi ev{};
  ev.xclient.type = kXClientMessage;
  ev.xclient.send_event = 1;
  ev.xclient.display = dpy;
  ev.xclient.window = target;
  ev.xclient.message_type = net_active;
  ev.xclient.format = 32;
  ev.xclient.data.l[0] = 1;  // source indication: application
  ev.xclient.data.l[1] = static_cast<long>(kXCurrentTime);
  ev.xclient.data.l[2] = 0;
  api.send_event(
      dpy, root, 0, kXSubstructureRedirectMask | kXSubstructureNotifyMask, &ev);
  api.flush(dpy);
}

bool QueryCapsLockActive(const X11Api& api, XDisplay* dpy, XWindow root) {
  XWindow root_ret = kXNone;
  XWindow child_ret = kXNone;
  int root_x = 0;
  int root_y = 0;
  int win_x = 0;
  int win_y = 0;
  unsigned int mask = 0;
  if (api.query_pointer(dpy, root, &root_ret, &child_ret, &root_x, &root_y, &win_x, &win_y, &mask) ==
      0) {
    return false;
  }
  return (mask & kXLockMask) != 0;
}

bool LoadKeyboardMappingTable(
    const X11Api& api,
    XDisplay* dpy,
    int* out_min_kc,
    int* out_max_kc,
    int* out_syms_per_kc,
    std::vector<uint32_t>* out_table) {
  out_table->clear();
  *out_min_kc = 0;
  *out_max_kc = 0;
  *out_syms_per_kc = 0;
  api.display_keycodes(dpy, out_min_kc, out_max_kc);
  if (*out_min_kc < 0 || *out_max_kc < *out_min_kc) {
    return false;
  }
  const int count = *out_max_kc - *out_min_kc + 1;
  XKeySym* raw =
      api.get_keyboard_mapping(dpy, static_cast<XKeyCode>(*out_min_kc), count, out_syms_per_kc);
  if (raw == nullptr || *out_syms_per_kc <= 0) {
    if (raw != nullptr) api.xfree(raw);
    *out_syms_per_kc = 0;
    return false;
  }
  const size_t total = static_cast<size_t>(count) * static_cast<size_t>(*out_syms_per_kc);
  out_table->reserve(total);
  for (size_t i = 0; i < total; ++i) {
    out_table->push_back(
        raw[i] <= static_cast<XKeySym>(std::numeric_limits<uint32_t>::max())
            ? static_cast<uint32_t>(raw[i])
            : 0u);
  }
  api.xfree(raw);
  return true;
}

void EmitKeyTap(
    const X11Api& api,
    XDisplay* dpy,
    XKeyCode kc,
    XKeyCode shift_kc,
    XKeyCode altgr_kc,
    bool with_shift,
    bool with_altgr) {
  const bool use_altgr = with_altgr && altgr_kc != 0;
  if (use_altgr) {
    api.fake_key_event(dpy, altgr_kc, 1, 0);
  }
  if (with_shift) {
    api.fake_key_event(dpy, shift_kc, 1, 0);
  }
  api.fake_key_event(dpy, kc, 1, 0);
  api.fake_key_event(dpy, kc, 0, 0);
  if (with_shift) {
    api.fake_key_event(dpy, shift_kc, 0, 0);
  }
  if (use_altgr) {
    api.fake_key_event(dpy, altgr_kc, 0, 0);
  }
  api.flush(dpy);
}

bool EmitModifiedKeyTap(
    const X11Api& api,
    XDisplay* dpy,
    XKeyCode kc,
    uint32_t modifiers,
    XKeyCode ctrl_kc,
    XKeyCode alt_kc,
    XKeyCode shift_kc,
    XKeyCode meta_kc,
    XKeyCode altgr_kc,
    bool need_shift,
    bool need_altgr) {
  std::array<XKeyCode, 5> pressed{};
  size_t count = 0;
  auto push_mod = [&](XKeyCode mod_kc) -> bool {
    if (mod_kc == 0) {
      return false;
    }
    for (size_t i = 0; i < count; ++i) {
      if (pressed[i] == mod_kc) {
        return true;
      }
    }
    if (count < pressed.size()) {
      pressed[count++] = mod_kc;
    }
    return true;
  };
  if ((modifiers & kHotkeyModCtrl) != 0 && !push_mod(ctrl_kc)) return false;
  if ((modifiers & kHotkeyModAlt) != 0 && !push_mod(alt_kc)) return false;
  if ((modifiers & kHotkeyModMeta) != 0 && !push_mod(meta_kc)) return false;
  if (need_altgr && !push_mod(altgr_kc)) return false;
  if (((modifiers & kHotkeyModShift) != 0 || need_shift) && !push_mod(shift_kc)) return false;

  for (size_t i = 0; i < count; ++i) {
    api.fake_key_event(dpy, pressed[i], 1, 0);
  }
  api.fake_key_event(dpy, kc, 1, 0);
  api.fake_key_event(dpy, kc, 0, 0);
  for (size_t i = count; i > 0; --i) {
    api.fake_key_event(dpy, pressed[i - 1], 0, 0);
  }
  api.flush(dpy);
  return true;
}

#endif  // __linux__

}  // namespace

AutoTypeStep::AutoTypeStep(AutoTypeStep&& other) noexcept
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

AutoTypeStep& AutoTypeStep::operator=(AutoTypeStep&& other) noexcept {
  if (this != &other) {
    AutoTypeWipeString(text);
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

AutoTypeStep::~AutoTypeStep() {
  AutoTypeWipeString(text);
  modifiers = 0;
  codepoint = 0;
  delay_ms = 0;
}

void AutoTypeWipeBytes(void* data, size_t size) {
  if (data == nullptr || size == 0) {
    return;
  }
#if defined(__GLIBC__) && (__GLIBC__ > 2 || (__GLIBC__ == 2 && __GLIBC_MINOR__ >= 25))
  ::explicit_bzero(data, size);
#else
  volatile uint8_t* ptr = static_cast<volatile uint8_t*>(data);
  while (size-- > 0) {
    *ptr++ = 0;
  }
#endif
}

void AutoTypeWipeString(std::string& value) {
  if (!value.empty()) {
    AutoTypeWipeBytes(value.data(), value.size());
    value.clear();
  }
}

void WipeAutoTypeSteps(std::vector<AutoTypeStep>& steps) {
  for (auto& step : steps) {
    AutoTypeWipeString(step.text);
  }
  steps.clear();
}

std::optional<uint32_t> HotkeyKeyToX11Keysym(std::string_view wire_name) {
  if (wire_name.size() == 1 && wire_name[0] >= 'a' && wire_name[0] <= 'z') {
    return static_cast<uint32_t>(wire_name[0]);
  }
  if (wire_name.size() == 6 && wire_name.substr(0, 5) == "digit" &&
      wire_name[5] >= '0' && wire_name[5] <= '9') {
    return static_cast<uint32_t>(wire_name[5]);
  }
  if (wire_name == "backquote") return kXkGrave;
  if (wire_name == "space") return kXkSpace;
  if (wire_name.size() >= 2 && wire_name.size() <= 3 && wire_name[0] == 'f') {
    uint32_t n = 0;
    for (size_t i = 1; i < wire_name.size(); ++i) {
      if (wire_name[i] < '0' || wire_name[i] > '9') return std::nullopt;
      n = n * 10u + static_cast<uint32_t>(wire_name[i] - '0');
    }
    if (n >= 1u && n <= 12u && !(wire_name.size() == 3 && wire_name[1] == '0')) {
      return kXkF1 + (n - 1u);
    }
  }
  return std::nullopt;
}

std::optional<AutoTypeKey> ParseInputKeyWireName(std::string_view wire_name) {
  if (wire_name == "tab") return AutoTypeKey::kTab;
  if (wire_name == "enter") return AutoTypeKey::kEnter;
  if (wire_name == "space") return AutoTypeKey::kSpace;
  if (wire_name == "backspace") return AutoTypeKey::kBackspace;
  if (wire_name == "delete") return AutoTypeKey::kDelete;
  if (wire_name == "insert") return AutoTypeKey::kInsert;
  if (wire_name == "escape") return AutoTypeKey::kEscape;
  if (wire_name == "up") return AutoTypeKey::kUp;
  if (wire_name == "down") return AutoTypeKey::kDown;
  if (wire_name == "left") return AutoTypeKey::kLeft;
  if (wire_name == "right") return AutoTypeKey::kRight;
  if (wire_name == "home") return AutoTypeKey::kHome;
  if (wire_name == "end") return AutoTypeKey::kEnd;
  if (wire_name == "pageUp") return AutoTypeKey::kPageUp;
  if (wire_name == "pageDown") return AutoTypeKey::kPageDown;
  if (wire_name == "f1") return AutoTypeKey::kF1;
  if (wire_name == "f2") return AutoTypeKey::kF2;
  if (wire_name == "f3") return AutoTypeKey::kF3;
  if (wire_name == "f4") return AutoTypeKey::kF4;
  if (wire_name == "f5") return AutoTypeKey::kF5;
  if (wire_name == "f6") return AutoTypeKey::kF6;
  if (wire_name == "f7") return AutoTypeKey::kF7;
  if (wire_name == "f8") return AutoTypeKey::kF8;
  if (wire_name == "f9") return AutoTypeKey::kF9;
  if (wire_name == "f10") return AutoTypeKey::kF10;
  if (wire_name == "f11") return AutoTypeKey::kF11;
  if (wire_name == "f12") return AutoTypeKey::kF12;
  if (wire_name == "f13") return AutoTypeKey::kF13;
  if (wire_name == "f14") return AutoTypeKey::kF14;
  if (wire_name == "f15") return AutoTypeKey::kF15;
  if (wire_name == "f16") return AutoTypeKey::kF16;
  if (wire_name == "clearField") return AutoTypeKey::kClearField;
  return std::nullopt;
}

std::optional<uint32_t> InputKeyToX11Keysym(AutoTypeKey key) {
  switch (key) {
    case AutoTypeKey::kTab: return kXkTab;
    case AutoTypeKey::kEnter: return kXkReturn;
    case AutoTypeKey::kSpace: return kXkSpace;
    case AutoTypeKey::kBackspace: return kXkBackSpace;
    case AutoTypeKey::kDelete: return kXkDelete;
    case AutoTypeKey::kInsert: return kXkInsert;
    case AutoTypeKey::kEscape: return kXkEscape;
    case AutoTypeKey::kUp: return kXkUp;
    case AutoTypeKey::kDown: return kXkDown;
    case AutoTypeKey::kLeft: return kXkLeft;
    case AutoTypeKey::kRight: return kXkRight;
    case AutoTypeKey::kHome: return kXkHome;
    case AutoTypeKey::kEnd: return kXkEnd;
    case AutoTypeKey::kPageUp: return kXkPageUp;
    case AutoTypeKey::kPageDown: return kXkPageDown;
    case AutoTypeKey::kF1: return kXkF1;
    case AutoTypeKey::kF2: return kXkF1 + 1u;
    case AutoTypeKey::kF3: return kXkF1 + 2u;
    case AutoTypeKey::kF4: return kXkF1 + 3u;
    case AutoTypeKey::kF5: return kXkF1 + 4u;
    case AutoTypeKey::kF6: return kXkF1 + 5u;
    case AutoTypeKey::kF7: return kXkF1 + 6u;
    case AutoTypeKey::kF8: return kXkF1 + 7u;
    case AutoTypeKey::kF9: return kXkF1 + 8u;
    case AutoTypeKey::kF10: return kXkF1 + 9u;
    case AutoTypeKey::kF11: return kXkF1 + 10u;
    case AutoTypeKey::kF12: return kXkF1 + 11u;
    case AutoTypeKey::kF13: return kXkF1 + 12u;
    case AutoTypeKey::kF14: return kXkF1 + 13u;
    case AutoTypeKey::kF15: return kXkF1 + 14u;
    case AutoTypeKey::kF16: return kXkF1 + 15u;
    case AutoTypeKey::kClearField: return std::nullopt;
  }
  return std::nullopt;
}

bool ParseHotkeyJson(std::string_view json, ParsedHotkey* out) {
  if (out == nullptr) {
    return false;
  }
  JsonParser p(json);
  if (!p.Consume('{')) {
    return false;
  }
  bool has_modifiers = false;
  bool has_key = false;
  ParsedHotkey parsed;
  std::string field;
  if (p.Consume('}')) {
    return false;
  }
  while (true) {
    if (!p.ParseString(&field) || !p.Consume(':')) {
      return false;
    }
    if (field == "modifiers") {
      if (has_modifiers || !p.ParseUint32(&parsed.modifiers)) {
        return false;
      }
      has_modifiers = true;
    } else if (field == "key") {
      if (has_key || !p.ParseString(&parsed.key)) {
        return false;
      }
      has_key = true;
    } else {
      return false;
    }
    if (p.Consume('}')) {
      break;
    }
    if (!p.Consume(',')) {
      return false;
    }
  }
  if (!p.AtEnd() || !has_modifiers || !has_key) {
    return false;
  }
  if (parsed.modifiers == 0 || (parsed.modifiers & ~kHotkeyModMask) != 0) {
    return false;
  }
  auto sym = HotkeyKeyToX11Keysym(parsed.key);
  if (!sym.has_value()) {
    return false;
  }
  parsed.keysym = *sym;
  *out = std::move(parsed);
  return true;
}

bool ParseInputStepsJson(std::string_view json, std::vector<AutoTypeStep>* out) {
  if (out == nullptr) {
    return false;
  }
  WipeAutoTypeSteps(*out);
  JsonParser p(json);
  if (!p.Consume('[')) {
    return false;
  }
  if (p.Consume(']')) {
    return p.AtEnd();
  }
  std::string field;
  std::string key_name;
  auto fail = [&]() {
    AutoTypeWipeString(field);
    AutoTypeWipeString(key_name);
    WipeAutoTypeSteps(*out);
    return false;
  };
  while (true) {
    if (!p.Consume('{')) {
      return fail();
    }
    AutoTypeStep step;
    bool has_primary = false;
    bool has_modifiers = false;
    if (p.Consume('}')) {
      return fail();
    }
    while (true) {
      if (!p.ParseString(&field) || !p.Consume(':')) {
        return fail();
      }
      if (field == "text") {
        if (has_primary || !p.ParseString(&step.text)) {
          return fail();
        }
        step.kind = AutoTypeStepKind::kText;
        has_primary = true;
      } else if (field == "key") {
        if (has_primary || !p.ParseString(&key_name)) {
          return fail();
        }
        auto parsed_key = ParseInputKeyWireName(key_name);
        AutoTypeWipeString(key_name);
        if (!parsed_key.has_value()) {
          return fail();
        }
        step.kind = AutoTypeStepKind::kKey;
        step.key = *parsed_key;
        has_primary = true;
      } else if (field == "char") {
        if (has_primary || !p.ParseString(&key_name)) {
          return fail();
        }
        std::vector<uint32_t> cps;
        const bool ok = DecodeUtf8Codepoints(key_name, &cps) && cps.size() == 1;
        AutoTypeWipeString(key_name);
        if (!ok) {
          return fail();
        }
        step.kind = AutoTypeStepKind::kChar;
        step.codepoint = cps[0];
        AutoTypeWipeBytes(cps.data(), cps.size() * sizeof(uint32_t));
        has_primary = true;
      } else if (field == "modifiers") {
        if (has_modifiers || !p.ParseUint32(&step.modifiers)) {
          return fail();
        }
        if (step.modifiers == 0 || (step.modifiers & ~kHotkeyModMask) != 0) {
          return fail();
        }
        has_modifiers = true;
      } else if (field == "delayMs") {
        if (has_primary || !p.ParseUint32(&step.delay_ms)) {
          return fail();
        }
        step.kind = AutoTypeStepKind::kDelayMs;
        has_primary = true;
      } else {
        return fail();
      }
      if (p.Consume('}')) {
        break;
      }
      if (!p.Consume(',')) {
        return fail();
      }
    }
    if (!has_primary) {
      return fail();
    }
    if (step.kind == AutoTypeStepKind::kChar && !has_modifiers) {
      return fail();
    }
    if (has_modifiers &&
        (step.kind == AutoTypeStepKind::kText || step.kind == AutoTypeStepKind::kDelayMs ||
         (step.kind == AutoTypeStepKind::kKey && step.key == AutoTypeKey::kClearField))) {
      return fail();
    }
    out->push_back(std::move(step));
    if (p.Consume(']')) {
      break;
    }
    if (!p.Consume(',')) {
      return fail();
    }
  }
  AutoTypeWipeString(field);
  AutoTypeWipeString(key_name);
  if (!p.AtEnd()) {
    WipeAutoTypeSteps(*out);
    return false;
  }
  return true;
}

bool DecodeUtf8Codepoints(std::string_view utf8, std::vector<uint32_t>* out) {
  if (out == nullptr) {
    return false;
  }
  out->clear();
  size_t i = 0;
  while (i < utf8.size()) {
    const unsigned char b0 = static_cast<unsigned char>(utf8[i]);
    if (b0 < 0x80u) {
      out->push_back(b0);
      ++i;
      continue;
    }
    if ((b0 & 0xE0u) == 0xC0u) {
      if (i + 2 > utf8.size()) {
        out->clear();
        return false;
      }
      const unsigned char b1 = static_cast<unsigned char>(utf8[i + 1]);
      if ((b1 & 0xC0u) != 0x80u) {
        out->clear();
        return false;
      }
      const uint32_t cp = ((b0 & 0x1Fu) << 6) | (b1 & 0x3Fu);
      if (cp < 0x80u) {
        out->clear();
        return false;
      }
      out->push_back(cp);
      i += 2;
      continue;
    }
    if ((b0 & 0xF0u) == 0xE0u) {
      if (i + 3 > utf8.size()) {
        out->clear();
        return false;
      }
      const unsigned char b1 = static_cast<unsigned char>(utf8[i + 1]);
      const unsigned char b2 = static_cast<unsigned char>(utf8[i + 2]);
      if ((b1 & 0xC0u) != 0x80u || (b2 & 0xC0u) != 0x80u) {
        out->clear();
        return false;
      }
      const uint32_t cp = ((b0 & 0x0Fu) << 12) | ((b1 & 0x3Fu) << 6) | (b2 & 0x3Fu);
      if (cp < 0x800u || (cp >= 0xD800u && cp <= 0xDFFFu)) {
        out->clear();
        return false;
      }
      out->push_back(cp);
      i += 3;
      continue;
    }
    if ((b0 & 0xF8u) == 0xF0u) {
      if (i + 4 > utf8.size()) {
        out->clear();
        return false;
      }
      const unsigned char b1 = static_cast<unsigned char>(utf8[i + 1]);
      const unsigned char b2 = static_cast<unsigned char>(utf8[i + 2]);
      const unsigned char b3 = static_cast<unsigned char>(utf8[i + 3]);
      if ((b1 & 0xC0u) != 0x80u || (b2 & 0xC0u) != 0x80u || (b3 & 0xC0u) != 0x80u) {
        out->clear();
        return false;
      }
      const uint32_t cp =
          ((b0 & 0x07u) << 18) | ((b1 & 0x3Fu) << 12) | ((b2 & 0x3Fu) << 6) | (b3 & 0x3Fu);
      if (cp < 0x10000u || cp > 0x10FFFFu) {
        out->clear();
        return false;
      }
      out->push_back(cp);
      i += 4;
      continue;
    }
    out->clear();
    return false;
  }
  return true;
}

uint32_t UnicodeCodepointToX11Keysym(uint32_t codepoint) {
  if (codepoint == '\t') return kXkTab;
  if (codepoint == '\n' || codepoint == '\r') return kXkReturn;
  if (codepoint >= 0x20u && codepoint <= 0xFFu) return codepoint;
  if (codepoint >= 0x100u && codepoint <= 0x10FFFFu) return 0x01000000u | codepoint;
  return 0u;
}

std::string AutoTypeJsonEscape(std::string_view text) {
  std::string out;
  out.reserve(text.size() + 2);
  out.push_back('"');
  for (unsigned char ch : text) {
    switch (ch) {
      case '"': out.append("\\\""); break;
      case '\\': out.append("\\\\"); break;
      case '\b': out.append("\\b"); break;
      case '\f': out.append("\\f"); break;
      case '\n': out.append("\\n"); break;
      case '\r': out.append("\\r"); break;
      case '\t': out.append("\\t"); break;
      default:
        if (ch < 0x20u) {
          char buf[8];
          std::snprintf(buf, sizeof(buf), "\\u%04x", ch);
          out.append(buf);
        } else {
          out.push_back(static_cast<char>(ch));
        }
        break;
    }
  }
  out.push_back('"');
  return out;
}

std::string EncodeAutoTypeTargetJson(const AutoTypeTargetInfo& target) {
  std::string out;
  out.reserve(128);
  out.append("{\"windowHandle\":");
  out.append(AutoTypeJsonEscape(target.window_handle));
  out.append(",\"windowTitle\":");
  out.append(AutoTypeJsonEscape(target.window_title));
  out.append(",\"appId\":");
  if (target.app_id.has_value()) {
    out.append(AutoTypeJsonEscape(*target.app_id));
  } else {
    out.append("null");
  }
  out.append(",\"appName\":");
  if (target.app_name.has_value()) {
    out.append(AutoTypeJsonEscape(*target.app_name));
  } else {
    out.append("null");
  }
  out.push_back('}');
  return out;
}

std::string FormatX11WindowHandle(unsigned long xid) {
  char buf[32];
  std::snprintf(buf, sizeof(buf), "0x%lx", xid);
  return std::string(buf);
}

bool ParseX11WindowHandle(std::string_view handle, unsigned long* out) {
  if (out == nullptr || handle.size() < 3 || handle[0] != '0' ||
      (handle[1] != 'x' && handle[1] != 'X')) {
    return false;
  }
  unsigned long acc = 0;
  for (size_t i = 2; i < handle.size(); ++i) {
    const char c = handle[i];
    unsigned long digit = 0;
    if (c >= '0' && c <= '9') digit = static_cast<unsigned long>(c - '0');
    else if (c >= 'a' && c <= 'f') digit = static_cast<unsigned long>(c - 'a' + 10);
    else if (c >= 'A' && c <= 'F') digit = static_cast<unsigned long>(c - 'A' + 10);
    else return false;
    if (acc > (std::numeric_limits<unsigned long>::max() - digit) / 16UL) {
      return false;
    }
    acc = acc * 16UL + digit;
  }
  if (acc == 0UL) {
    return false;
  }
  *out = acc;
  return true;
}

bool IsX11CapsLockAffectedKeysym(uint32_t sym) {
  return (sym >= 'a' && sym <= 'z') || (sym >= 'A' && sym <= 'Z') ||
         (sym >= 0xC0u && sym <= 0xD6u) || (sym >= 0xD8u && sym <= 0xDEu) ||
         (sym >= 0xE0u && sym <= 0xF6u) || (sym >= 0xF8u && sym <= 0xFEu);
}

bool AdjustShiftForCapsLock(
    uint32_t sym, bool base_need_shift, bool need_altgr, bool caps_lock_on) {
  if (caps_lock_on && !need_altgr && IsX11CapsLockAffectedKeysym(sym)) {
    return !base_need_shift;
  }
  return base_need_shift;
}

X11KeyLookup FindKeysymInTable(
    const uint32_t* table,
    int min_kc,
    int max_kc,
    int syms_per_kc,
    uint32_t sym,
    bool has_altgr,
    const std::vector<uint8_t>& excluded_keycodes) {
  X11KeyLookup result;
  if (table == nullptr || min_kc < 0 || max_kc < min_kc || syms_per_kc <= 0 || sym == 0u) {
    return result;
  }
  const int count = max_kc - min_kc + 1;
  auto is_excluded = [&](uint8_t kc) {
    return std::find(excluded_keycodes.begin(), excluded_keycodes.end(), kc) !=
           excluded_keycodes.end();
  };
  auto scan_column = [&](int col, uint32_t target, bool need_shift, bool need_altgr) {
    if (col >= syms_per_kc) {
      return false;
    }
    for (int i = 0; i < count; ++i) {
      const int kc_int = min_kc + i;
      if (kc_int < 0 || kc_int > 255) {
        continue;
      }
      const uint8_t kc = static_cast<uint8_t>(kc_int);
      if (is_excluded(kc)) {
        continue;
      }
      const size_t base = static_cast<size_t>(i) * static_cast<size_t>(syms_per_kc);
      if (table[base + static_cast<size_t>(col)] == target) {
        result.keycode = kc;
        result.need_shift = need_shift;
        result.need_altgr = need_altgr;
        result.found = true;
        return true;
      }
    }
    return false;
  };
  if (scan_column(0, sym, false, false)) return result;
  if (scan_column(1, sym, true, false)) return result;
  if (has_altgr && scan_column(2, sym, false, true)) return result;
  if (has_altgr && scan_column(3, sym, true, true)) return result;
  if (sym >= 'A' && sym <= 'Z') {
    const uint32_t lower = sym + ('a' - 'A');
    if (scan_column(0, lower, true, false)) return result;
  }
  return result;
}

void X11ScratchKeymapPool::ReconcileWithTable(
    const uint32_t* table, int min_kc, int max_kc, int syms_per_kc) {
  if (table == nullptr || min_kc < 0 || max_kc < min_kc || syms_per_kc <= 0) {
    return;
  }
  const int count = max_kc - min_kc + 1;
  auto row_all_zero = [&](size_t base) {
    for (int j = 0; j < syms_per_kc; ++j) {
      if (table[base + static_cast<size_t>(j)] != 0u) {
        return false;
      }
    }
    return true;
  };
  auto row_matches_mapped = [&](size_t base, uint32_t sym) {
    if (table[base] != sym) {
      return false;
    }
    for (int j = 1; j < syms_per_kc; ++j) {
      if (table[base + static_cast<size_t>(j)] != 0u) {
        return false;
      }
    }
    return true;
  };

  slots_.erase(
      std::remove_if(slots_.begin(), slots_.end(), [&](Slot& slot) {
        const int kc = static_cast<int>(slot.keycode);
        if (kc < min_kc || kc > max_kc) {
          return true;
        }
        const size_t base = static_cast<size_t>(kc - min_kc) * static_cast<size_t>(syms_per_kc);
        if (row_all_zero(base)) {
          slot.mapped_sym = 0;
          slot.modified = false;
          slot.original_syms.assign(
              table + static_cast<ptrdiff_t>(base),
              table + static_cast<ptrdiff_t>(base + static_cast<size_t>(syms_per_kc)));
          return false;
        }
        if (slot.modified && slot.mapped_sym != 0u && row_matches_mapped(base, slot.mapped_sym)) {
          return false;
        }
        // Another layout change or client claimed this keycode; drop it from the pool.
        return true;
      }),
      slots_.end());

  if (slots_.size() >= kMaxScratchSlots) {
    return;
  }
  for (int i = count - 1; i >= 0 && slots_.size() < kMaxScratchSlots; --i) {
    const int kc_int = min_kc + i;
    if (kc_int <= 0 || kc_int > 255) {
      continue;
    }
    const uint8_t kc = static_cast<uint8_t>(kc_int);
    const bool already_tracked = std::any_of(
        slots_.begin(), slots_.end(), [&](const Slot& s) { return s.keycode == kc; });
    if (already_tracked) {
      continue;
    }
    const size_t base = static_cast<size_t>(i) * static_cast<size_t>(syms_per_kc);
    if (!row_all_zero(base)) {
      continue;
    }
    Slot slot;
    slot.keycode = kc;
    slot.original_syms.assign(
        table + static_cast<ptrdiff_t>(base),
        table + static_cast<ptrdiff_t>(base + static_cast<size_t>(syms_per_kc)));
    slots_.push_back(std::move(slot));
  }
}

X11ScratchKeymapPool::AcquireResult X11ScratchKeymapPool::Acquire(uint32_t sym) {
  AcquireResult result;
  if (sym == 0u || slots_.empty()) {
    return result;
  }
  for (Slot& slot : slots_) {
    if (slot.modified && slot.mapped_sym == sym) {
      slot.last_used = ++clock_;
      result.keycode = slot.keycode;
      result.needs_remap = false;
      result.evicted_prior = false;
      result.ok = true;
      return result;
    }
  }
  for (Slot& slot : slots_) {
    if (!slot.modified || slot.mapped_sym == 0u) {
      result.keycode = slot.keycode;
      result.needs_remap = true;
      result.evicted_prior = false;
      result.ok = true;
      return result;
    }
  }
  auto lru = std::min_element(
      slots_.begin(), slots_.end(),
      [](const Slot& a, const Slot& b) { return a.last_used < b.last_used; });
  result.keycode = lru->keycode;
  result.needs_remap = true;
  result.evicted_prior = true;
  result.ok = true;
  return result;
}

void X11ScratchKeymapPool::CommitMapping(uint8_t keycode, uint32_t sym) {
  for (Slot& slot : slots_) {
    if (slot.keycode == keycode) {
      slot.mapped_sym = sym;
      slot.last_used = ++clock_;
      slot.modified = (sym != 0u);
      return;
    }
  }
}

std::vector<uint8_t> X11ScratchKeymapPool::ExcludedKeycodes() const {
  std::vector<uint8_t> excluded;
  for (const Slot& slot : slots_) {
    if (slot.modified) {
      excluded.push_back(slot.keycode);
    }
  }
  return excluded;
}

std::vector<std::pair<uint8_t, std::vector<uint32_t>>>
X11ScratchKeymapPool::TakeRestoreEntries() {
  std::vector<std::pair<uint8_t, std::vector<uint32_t>>> entries;
  for (Slot& slot : slots_) {
    if (slot.modified && !slot.original_syms.empty()) {
      entries.emplace_back(slot.keycode, std::move(slot.original_syms));
    }
  }
  slots_.clear();
  return entries;
}

#ifdef __linux__

struct LinuxAutoTypeHost::Impl {
  LinuxAutoTypeHost* owner = nullptr;
  X11Api api;
  GdkDisplay* main_gdk_display = nullptr;
  XDisplay* main_display = nullptr;
  GdkWindow* root_gdk_window = nullptr;
  XWindow root_xid = kXNone;
  bool filter_installed = false;
  bool has_grab = false;
  XKeyCode grabbed_keycode = 0;
  unsigned int grabbed_mods = 0;
  std::mutex scratch_mutex;
  X11ScratchKeymapPool scratch_pool;

  explicit Impl(LinuxAutoTypeHost* self) : owner(self) {}

  bool EnsureMainDisplay() {
    if (!IsGdkX11Session() || !api.EnsureLoaded()) {
      return false;
    }
    GdkDisplay* gdk_dpy = gdk_display_get_default();
    if (gdk_dpy == nullptr) {
      return false;
    }
    main_gdk_display = gdk_dpy;
    main_display = api.gdk_get_xdisplay(gdk_dpy);
    if (main_display == nullptr) {
      return false;
    }
    root_xid = api.default_root_window(main_display);
    GdkScreen* screen = gdk_display_get_default_screen(gdk_dpy);
    root_gdk_window = screen != nullptr ? gdk_screen_get_root_window(screen) : nullptr;
    return root_xid != kXNone && root_gdk_window != nullptr;
  }

  void UngrabLocked() {
    if (!has_grab || main_display == nullptr || root_xid == kXNone) {
      has_grab = false;
      return;
    }
    {
      ScopedGdkXErrorTrap trap(api, main_gdk_display);
      for (unsigned int lock_mask : LockMaskVariants()) {
        api.ungrab_key(main_display, grabbed_keycode, grabbed_mods | lock_mask, root_xid);
      }
    }
    has_grab = false;
    grabbed_keycode = 0;
    grabbed_mods = 0;
  }

  void RestoreScratchKeymapOnMain() {
    std::vector<std::pair<uint8_t, std::vector<uint32_t>>> entries;
    {
      std::lock_guard<std::mutex> lock(scratch_mutex);
      entries = scratch_pool.TakeRestoreEntries();
    }
    if (entries.empty() || main_display == nullptr || !api.loaded) {
      return;
    }
    int min_kc = 0;
    int max_kc = 0;
    int syms_per_kc = 0;
    std::vector<uint32_t> table;
    if (!LoadKeyboardMappingTable(api, main_display, &min_kc, &max_kc, &syms_per_kc, &table) ||
        syms_per_kc <= 0) {
      return;
    }
    ScopedGdkXErrorTrap trap(api, main_gdk_display);
    for (const auto& [kc_byte, orig] : entries) {
      const int kc = static_cast<int>(kc_byte);
      if (kc < min_kc || kc > max_kc) {
        continue;
      }
      std::vector<XKeySym> row(static_cast<size_t>(syms_per_kc), kXNone);
      const size_t copy_len = std::min(orig.size(), row.size());
      for (size_t i = 0; i < copy_len; ++i) {
        row[i] = static_cast<XKeySym>(orig[i]);
      }
      api.change_keyboard_mapping(main_display, kc, syms_per_kc, row.data(), 1);
    }
    api.flush(main_display);
  }

  void RemoveFilter() {
    if (filter_installed && root_gdk_window != nullptr) {
      gdk_window_remove_filter(root_gdk_window, &Impl::OnGdkFilter, this);
      filter_installed = false;
    }
  }

  static GdkFilterReturn OnGdkFilter(GdkXEvent* xevent, GdkEvent*, gpointer data) {
    auto* self = static_cast<Impl*>(data);
    if (self == nullptr || !self->has_grab || xevent == nullptr || self->main_display == nullptr) {
      return GDK_FILTER_CONTINUE;
    }
    const auto* ev = static_cast<const XEventAbi*>(xevent);
    if (ev->type != kXKeyPress) {
      return GDK_FILTER_CONTINUE;
    }
    if (static_cast<XKeyCode>(ev->xkey.keycode) != self->grabbed_keycode ||
        (ev->xkey.state & kXHotkeyStateMask) != self->grabbed_mods) {
      return GDK_FILTER_CONTINUE;
    }
    auto active = QueryActiveWindow(self->api, self->main_display, self->root_xid);
    if (!active.has_value()) {
      return GDK_FILTER_REMOVE;
    }
    auto pid = QueryWindowPid(self->api, self->main_display, *active);
    if (pid.has_value() && *pid == static_cast<unsigned long>(::getpid())) {
      return GDK_FILTER_REMOVE;
    }
    const AutoTypeTargetInfo target = QueryTargetInfo(self->api, self->main_display, *active);
    const std::string json = EncodeAutoTypeTargetJson(target);
    HotkeyCallback cb;
    {
      std::lock_guard<std::mutex> lock(self->owner->callback_mutex_);
      cb = self->owner->on_hotkey_triggered_;
    }
    if (cb) {
      cb(json);
    }
    return GDK_FILTER_REMOVE;
  }
};

LinuxAutoTypeHost::LinuxAutoTypeHost() : impl_(new Impl(this)) {}

LinuxAutoTypeHost::~LinuxAutoTypeHost() {
  Shutdown();
  delete impl_;
  impl_ = nullptr;
}

void LinuxAutoTypeHost::SetHotkeyCallback(HotkeyCallback callback) {
  std::lock_guard<std::mutex> lock(callback_mutex_);
  on_hotkey_triggered_ = std::move(callback);
}

void LinuxAutoTypeHost::CacheSessionKind() {
  is_x11_.store(IsGdkX11Session() ? 1 : 0);
}

std::string LinuxAutoTypeHost::QueryCapability() {
  CacheSessionKind();
  if (is_x11_.load() != 1 || !impl_->api.EnsureLoaded()) {
    return "unsupported";
  }
  return "ready";
}

AutoTypeStatus LinuxAutoTypeHost::SetGlobalHotkey(const std::optional<std::string>& hotkey_json) {
  CacheSessionKind();
  if (!hotkey_json.has_value() || hotkey_json->empty()) {
    CancelActive();
    impl_->UngrabLocked();
    impl_->RemoveFilter();
    return AutoTypeStatus::kOk;
  }
  if (!impl_->EnsureMainDisplay()) {
    return AutoTypeStatus::kUnsupported;
  }
  ParsedHotkey parsed;
  if (!ParseHotkeyJson(*hotkey_json, &parsed)) {
    return AutoTypeStatus::kFailed;
  }
  const XKeyCode kc = impl_->api.keysym_to_keycode(impl_->main_display, parsed.keysym);
  if (kc == 0) {
    return AutoTypeStatus::kFailed;
  }
  const unsigned int x_mods = HotkeyModsToX11(parsed.modifiers);

  // Save previous grab in case re-registration conflicts.
  const bool had_prev = impl_->has_grab;
  const XKeyCode prev_kc = impl_->grabbed_keycode;
  const unsigned int prev_mods = impl_->grabbed_mods;
  if (had_prev && prev_kc == kc && prev_mods == x_mods) {
    return AutoTypeStatus::kOk;
  }
  if (had_prev) {
    impl_->UngrabLocked();
  }

  int error_code = 0;
  for (unsigned int lock_mask : LockMaskVariants()) {
    ScopedGdkXErrorTrap trap(impl_->api, impl_->main_gdk_display);
    impl_->api.grab_key(
        impl_->main_display, kc, x_mods | lock_mask, impl_->root_xid,
        0, kXGrabModeAsync, kXGrabModeAsync);
    error_code = trap.Pop();
    if (error_code != 0) {
      break;
    }
  }
  if (error_code != 0) {
    ScopedGdkXErrorTrap trap(impl_->api, impl_->main_gdk_display);
    for (unsigned int lock_mask : LockMaskVariants()) {
      impl_->api.ungrab_key(
          impl_->main_display, kc, x_mods | lock_mask, impl_->root_xid);
    }
  }

  if (error_code != 0) {
    if (had_prev) {
      bool restored = true;
      for (unsigned int lock_mask : LockMaskVariants()) {
        ScopedGdkXErrorTrap trap(impl_->api, impl_->main_gdk_display);
        impl_->api.grab_key(
            impl_->main_display, prev_kc, prev_mods | lock_mask, impl_->root_xid,
            0, kXGrabModeAsync, kXGrabModeAsync);
        if (trap.Pop() != 0) {
          restored = false;
          break;
        }
      }
      if (restored) {
        impl_->has_grab = true;
        impl_->grabbed_keycode = prev_kc;
        impl_->grabbed_mods = prev_mods;
      }
    }
    return error_code == kXBadAccess ? AutoTypeStatus::kAlreadyExists : AutoTypeStatus::kFailed;
  }

  impl_->has_grab = true;
  impl_->grabbed_keycode = kc;
  impl_->grabbed_mods = x_mods;
  if (!impl_->filter_installed) {
    gdk_window_add_filter(impl_->root_gdk_window, &Impl::OnGdkFilter, impl_);
    impl_->filter_installed = true;
  }
  return AutoTypeStatus::kOk;
}

AutoTypeStatus LinuxAutoTypeHost::PerformInputSequence(
    const std::string& window_handle,
    const std::string& steps_json) {
  const uint64_t expected_epoch = cancel_epoch_.load(std::memory_order_acquire);
  auto is_cancelled = [&]() -> bool {
    return shutting_down_.load(std::memory_order_acquire) ||
           cancel_epoch_.load(std::memory_order_acquire) != expected_epoch;
  };
  if (is_cancelled()) {
    return AutoTypeStatus::kCancelled;
  }
  if (is_x11_.load() != 1) {
    return AutoTypeStatus::kUnsupported;
  }
  X11Api api;
  if (!api.EnsureLoaded()) {
    return AutoTypeStatus::kUnsupported;
  }
  struct ApiCleanup {
    X11Api& api;
    ~ApiCleanup() { api.Unload(); }
  } api_cleanup{api};

  unsigned long target_win = 0;
  if (!ParseX11WindowHandle(window_handle, &target_win)) {
    return AutoTypeStatus::kFailed;
  }

  std::vector<AutoTypeStep> steps;
  struct StepsCleanup {
    std::vector<AutoTypeStep>& steps;
    ~StepsCleanup() { WipeAutoTypeSteps(steps); }
  } steps_cleanup{steps};
  if (!ParseInputStepsJson(steps_json, &steps)) {
    return AutoTypeStatus::kFailed;
  }

  XDisplay* dpy = api.open_display(nullptr);
  if (dpy == nullptr) {
    return AutoTypeStatus::kUnsupported;
  }
  struct DisplayCleanup {
    X11Api& api;
    XDisplay* dpy;
    ~DisplayCleanup() {
      if (dpy != nullptr) {
        api.close_display(dpy);
      }
    }
  } dpy_cleanup{api, dpy};

  const XWindow root = api.default_root_window(dpy);
  const auto target_pid = QueryWindowPid(api, dpy, target_win);
  if (target_pid.has_value() && *target_pid == static_cast<unsigned long>(::getpid())) {
    return AutoTypeStatus::kNotForeground;
  }
  const XKeyCode shift_kc = api.keysym_to_keycode(dpy, kXkShiftL);
  const XKeyCode ctrl_kc = api.keysym_to_keycode(dpy, kXkControlL);
  const XKeyCode alt_kc = api.keysym_to_keycode(dpy, kXkAltL);
  XKeyCode meta_kc = api.keysym_to_keycode(dpy, kXkSuperL);
  if (meta_kc == 0) {
    meta_kc = api.keysym_to_keycode(dpy, kXkMetaL);
  }
  XKeyCode altgr_kc = api.keysym_to_keycode(dpy, kXkIsoLevel3Shift);
  if (altgr_kc == 0) {
    altgr_kc = api.keysym_to_keycode(dpy, kXkModeSwitch);
  }
  if (shift_kc == 0 || ctrl_kc == 0) {
    return AutoTypeStatus::kFailed;
  }

  // Wait up to 1500ms for physical modifier keys to be released after hotkey press.
  const auto release_deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(1500);
  while (AnyPhysicalModifierHeld(api, dpy)) {
    if (is_cancelled()) {
      return AutoTypeStatus::kCancelled;
    }
    if (std::chrono::steady_clock::now() >= release_deadline) {
      return AutoTypeStatus::kFailed;
    }
    std::this_thread::sleep_for(std::chrono::milliseconds(20));
  }

  // Verify focus matches target window; attempt one activation request if not yet focused.
  auto active = QueryActiveWindow(api, dpy, root);
  if (!active.has_value() || *active != target_win) {
    RequestActivateWindow(api, dpy, root, target_win);
    const auto focus_deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(250);
    while (std::chrono::steady_clock::now() < focus_deadline) {
      if (is_cancelled()) {
        return AutoTypeStatus::kCancelled;
      }
      std::this_thread::sleep_for(std::chrono::milliseconds(20));
      active = QueryActiveWindow(api, dpy, root);
      if (active.has_value() && *active == target_win) {
        break;
      }
    }
  }
  if (!active.has_value() || *active != target_win) {
    return AutoTypeStatus::kNotForeground;
  }

  int min_kc = 0;
  int max_kc = 0;
  int syms_per_kc = 0;
  std::vector<uint32_t> table;
  const bool has_table = LoadKeyboardMappingTable(api, dpy, &min_kc, &max_kc, &syms_per_kc, &table);
  auto check_focus_and_cancel = [&]() -> std::optional<AutoTypeStatus> {
    if (is_cancelled()) {
      return AutoTypeStatus::kCancelled;
    }
    auto current = QueryActiveWindow(api, dpy, root);
    if (!current.has_value() || *current != target_win) {
      return AutoTypeStatus::kNotForeground;
    }
    return std::nullopt;
  };
  auto sleep_checked = [&](uint32_t ms) -> std::optional<AutoTypeStatus> {
    uint32_t remaining = ms;
    while (remaining > 0) {
      if (auto abort = check_focus_and_cancel()) {
        return abort;
      }
      const uint32_t slice = std::min<uint32_t>(remaining, 20u);
      std::this_thread::sleep_for(std::chrono::milliseconds(slice));
      remaining -= slice;
    }
    return std::nullopt;
  };

  std::vector<uint8_t> excluded_keycodes;
  if (has_table && impl_ != nullptr) {
    std::lock_guard<std::mutex> lock(impl_->scratch_mutex);
    impl_->scratch_pool.ReconcileWithTable(table.data(), min_kc, max_kc, syms_per_kc);
    excluded_keycodes = impl_->scratch_pool.ExcludedKeycodes();
  }

  auto map_scratch_sym = [&](uint32_t sym, XKeyCode* out_kc, bool* out_remapped) -> std::optional<AutoTypeStatus> {
    if (!has_table || syms_per_kc <= 0 || impl_ == nullptr) {
      return AutoTypeStatus::kFailed;
    }
    X11ScratchKeymapPool::AcquireResult acq;
    {
      std::lock_guard<std::mutex> lock(impl_->scratch_mutex);
      acq = impl_->scratch_pool.Acquire(sym);
    }
    if (!acq.ok) {
      return AutoTypeStatus::kFailed;
    }
    if (acq.needs_remap) {
      const int kc_int = static_cast<int>(acq.keycode);
      if (kc_int < min_kc || kc_int > max_kc) {
        return AutoTypeStatus::kFailed;
      }
      if (acq.evicted_prior) {
        // Give async clients time to process the prior key tap before reusing the keycode.
        if (auto abort = sleep_checked(50u)) {
          return abort;
        }
      }
      std::vector<XKeySym> row(static_cast<size_t>(syms_per_kc), kXNone);
      row[0] = static_cast<XKeySym>(sym);
      api.change_keyboard_mapping(dpy, kc_int, syms_per_kc, row.data(), 1);
      {
        std::lock_guard<std::mutex> lock(impl_->scratch_mutex);
        impl_->scratch_pool.CommitMapping(acq.keycode, sym);
        excluded_keycodes = impl_->scratch_pool.ExcludedKeycodes();
      }
      *out_remapped = true;
    }
    *out_kc = static_cast<XKeyCode>(acq.keycode);
    return std::nullopt;
  };

  // Pre-allocate persistent scratch slots for up to kMaxScratchSlots unique unmapped keysyms.
  if (has_table && impl_ != nullptr) {
    std::vector<uint32_t> pending_syms;
    for (const AutoTypeStep& step : steps) {
      if (step.kind != AutoTypeStepKind::kText) {
        continue;
      }
      std::vector<uint32_t> codepoints;
      if (!DecodeUtf8Codepoints(step.text, &codepoints)) {
        return AutoTypeStatus::kFailed;
      }
      for (uint32_t cp : codepoints) {
        const uint32_t sym = UnicodeCodepointToX11Keysym(cp);
        if (sym == 0u) {
          continue;
        }
        const X11KeyLookup lookup = FindKeysymInTable(
            table.data(), min_kc, max_kc, syms_per_kc, sym, altgr_kc != 0, excluded_keycodes);
        if (lookup.found) {
          continue;
        }
        if (std::find(pending_syms.begin(), pending_syms.end(), sym) == pending_syms.end() &&
            pending_syms.size() < X11ScratchKeymapPool::kMaxScratchSlots) {
          pending_syms.push_back(sym);
        }
      }
      if (!codepoints.empty()) {
        AutoTypeWipeBytes(codepoints.data(), codepoints.size() * sizeof(uint32_t));
        codepoints.clear();
      }
    }
    bool remapped_any = false;
    for (uint32_t sym : pending_syms) {
      XKeyCode kc = 0;
      if (auto err = map_scratch_sym(sym, &kc, &remapped_any)) {
        return *err;
      }
    }
    if (remapped_any) {
      api.sync(dpy, 0);
      if (auto abort = sleep_checked(50u)) {
        return *abort;
      }
    }
  }

  for (const AutoTypeStep& step : steps) {
    if (auto abort = check_focus_and_cancel()) {
      return *abort;
    }
    if (step.kind == AutoTypeStepKind::kDelayMs) {
      if (auto abort = sleep_checked(step.delay_ms)) {
        return *abort;
      }
      continue;
    }
    if (step.kind == AutoTypeStepKind::kKey) {
      if (step.key == AutoTypeKey::kClearField) {
        const XKeyCode a_kc = api.keysym_to_keycode(dpy, static_cast<XKeySym>('a'));
        const XKeyCode bs_kc = api.keysym_to_keycode(dpy, kXkBackSpace);
        if (a_kc == 0 || bs_kc == 0) {
          return AutoTypeStatus::kFailed;
        }
        api.fake_key_event(dpy, ctrl_kc, 1, 0);
        api.fake_key_event(dpy, a_kc, 1, 0);
        api.fake_key_event(dpy, a_kc, 0, 0);
        api.fake_key_event(dpy, ctrl_kc, 0, 0);
        api.flush(dpy);
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
        if (auto abort = check_focus_and_cancel()) {
          return *abort;
        }
        EmitKeyTap(api, dpy, bs_kc, shift_kc, altgr_kc, false, false);
        std::this_thread::sleep_for(std::chrono::milliseconds(5));
        continue;
      }
      const auto sym = InputKeyToX11Keysym(step.key);
      if (!sym.has_value()) {
        return AutoTypeStatus::kFailed;
      }
      X11KeyLookup lookup;
      if (has_table) {
        lookup = FindKeysymInTable(
            table.data(), min_kc, max_kc, syms_per_kc, *sym, altgr_kc != 0, excluded_keycodes);
      }
      if (!lookup.found) {
        lookup.keycode = api.keysym_to_keycode(dpy, *sym);
        lookup.need_shift = false;
        lookup.need_altgr = false;
      }
      if (lookup.keycode == 0) {
        return AutoTypeStatus::kFailed;
      }
      if (step.modifiers != 0) {
        if (!EmitModifiedKeyTap(
                api, dpy, lookup.keycode, step.modifiers, ctrl_kc, alt_kc, shift_kc, meta_kc,
                altgr_kc, lookup.need_shift, lookup.need_altgr)) {
          return AutoTypeStatus::kFailed;
        }
      } else {
        EmitKeyTap(
            api, dpy, lookup.keycode, shift_kc, altgr_kc, lookup.need_shift, lookup.need_altgr);
      }
      std::this_thread::sleep_for(std::chrono::milliseconds(5));
      continue;
    }
    if (step.kind == AutoTypeStepKind::kChar) {
      const uint32_t sym = UnicodeCodepointToX11Keysym(step.codepoint);
      if (sym == 0u) {
        return AutoTypeStatus::kFailed;
      }
      X11KeyLookup lookup;
      if (has_table) {
        lookup = FindKeysymInTable(
            table.data(), min_kc, max_kc, syms_per_kc, sym, altgr_kc != 0, excluded_keycodes);
      }
      if (!lookup.found) {
        lookup.keycode = api.keysym_to_keycode(dpy, sym);
        lookup.need_shift = false;
        lookup.need_altgr = false;
      }
      if (lookup.keycode == 0) {
        return AutoTypeStatus::kFailed;
      }
      if (!EmitModifiedKeyTap(
              api, dpy, lookup.keycode, step.modifiers, ctrl_kc, alt_kc, shift_kc, meta_kc,
              altgr_kc, lookup.need_shift, lookup.need_altgr)) {
        return AutoTypeStatus::kFailed;
      }
      std::this_thread::sleep_for(std::chrono::milliseconds(5));
      continue;
    }
    if (step.kind == AutoTypeStepKind::kText) {
      std::vector<uint32_t> codepoints;
      if (!DecodeUtf8Codepoints(step.text, &codepoints)) {
        return AutoTypeStatus::kFailed;
      }
      struct CpCleanup {
        std::vector<uint32_t>& cps;
        ~CpCleanup() {
          if (!cps.empty()) {
            AutoTypeWipeBytes(cps.data(), cps.size() * sizeof(uint32_t));
            cps.clear();
          }
        }
      } cp_cleanup{codepoints};

      const bool caps_lock = QueryCapsLockActive(api, dpy, root);
      for (uint32_t cp : codepoints) {
        if (auto abort = check_focus_and_cancel()) {
          return *abort;
        }
        const uint32_t sym = UnicodeCodepointToX11Keysym(cp);
        if (sym == 0u) {
          return AutoTypeStatus::kFailed;
        }
        X11KeyLookup lookup;
        if (has_table) {
          lookup = FindKeysymInTable(
              table.data(), min_kc, max_kc, syms_per_kc, sym, altgr_kc != 0, excluded_keycodes);
        }
        if (lookup.found) {
          const bool effective_shift =
              AdjustShiftForCapsLock(sym, lookup.need_shift, lookup.need_altgr, caps_lock);
          EmitKeyTap(
              api, dpy, lookup.keycode, shift_kc, altgr_kc, effective_shift, lookup.need_altgr);
        } else {
          XKeyCode scratch_kc = 0;
          bool remapped = false;
          if (auto err = map_scratch_sym(sym, &scratch_kc, &remapped)) {
            return *err;
          }
          if (remapped) {
            api.sync(dpy, 0);
            if (auto abort = sleep_checked(50u)) {
              return *abort;
            }
          }
          const bool effective_shift = AdjustShiftForCapsLock(sym, false, false, caps_lock);
          EmitKeyTap(api, dpy, scratch_kc, shift_kc, altgr_kc, effective_shift, false);
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(2));
      }
    }
  }
  return AutoTypeStatus::kOk;
}

void LinuxAutoTypeHost::CancelActive() {
  cancel_epoch_.fetch_add(1, std::memory_order_acq_rel);
}

void LinuxAutoTypeHost::Shutdown() {
  shutting_down_.store(true, std::memory_order_release);
  CancelActive();
  {
    std::lock_guard<std::mutex> lock(callback_mutex_);
    on_hotkey_triggered_ = nullptr;
  }
  if (impl_ != nullptr) {
    impl_->RestoreScratchKeymapOnMain();
    impl_->UngrabLocked();
    impl_->RemoveFilter();
    impl_->api.Unload();
  }
}

#else

struct LinuxAutoTypeHost::Impl {};

LinuxAutoTypeHost::LinuxAutoTypeHost() {
  (void)impl_;
}
LinuxAutoTypeHost::~LinuxAutoTypeHost() = default;

void LinuxAutoTypeHost::SetHotkeyCallback(HotkeyCallback callback) {
  std::lock_guard<std::mutex> lock(callback_mutex_);
  on_hotkey_triggered_ = std::move(callback);
}

void LinuxAutoTypeHost::CacheSessionKind() {
  is_x11_.store(0);
}

std::string LinuxAutoTypeHost::QueryCapability() {
  CacheSessionKind();
  return "unsupported";
}

AutoTypeStatus LinuxAutoTypeHost::SetGlobalHotkey(const std::optional<std::string>& hotkey_json) {
  if (!hotkey_json.has_value() || hotkey_json->empty()) {
    return AutoTypeStatus::kOk;
  }
  return AutoTypeStatus::kUnsupported;
}

AutoTypeStatus LinuxAutoTypeHost::PerformInputSequence(
    const std::string&,
    const std::string&) {
  return AutoTypeStatus::kUnsupported;
}

void LinuxAutoTypeHost::CancelActive() {
  cancel_epoch_.fetch_add(1, std::memory_order_acq_rel);
}

void LinuxAutoTypeHost::Shutdown() {
  shutting_down_.store(true, std::memory_order_release);
  CancelActive();
  std::lock_guard<std::mutex> lock(callback_mutex_);
  on_hotkey_triggered_ = nullptr;
}

#endif  // __linux__

}  // namespace keeva::linux_host
