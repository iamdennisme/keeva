#ifndef RUNNER_AUTOTYPE_HOST_H_
#define RUNNER_AUTOTYPE_HOST_H_

#include <atomic>
#include <cstddef>
#include <cstdint>
#include <functional>
#include <mutex>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace keeva::linux_host {

inline constexpr uint32_t kHotkeyModCtrl = 1u << 0;
inline constexpr uint32_t kHotkeyModAlt = 1u << 1;
inline constexpr uint32_t kHotkeyModShift = 1u << 2;
inline constexpr uint32_t kHotkeyModMeta = 1u << 3;
inline constexpr uint32_t kHotkeyModMask =
    kHotkeyModCtrl | kHotkeyModAlt | kHotkeyModShift | kHotkeyModMeta;

enum class AutoTypeKey {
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

enum class AutoTypeStatus {
  kOk,
  kAlreadyExists,
  kPermissionDenied,
  kNotForeground,
  kCancelled,
  kUnsupported,
  kFailed,
};

struct ParsedHotkey {
  uint32_t modifiers = 0;
  std::string key;
  uint32_t keysym = 0;
};

struct AutoTypeStep {
  AutoTypeStepKind kind = AutoTypeStepKind::kDelayMs;
  std::string text;
  AutoTypeKey key = AutoTypeKey::kTab;
  uint32_t modifiers = 0;
  uint32_t codepoint = 0;
  uint32_t delay_ms = 0;

  AutoTypeStep() = default;
  AutoTypeStep(const AutoTypeStep&) = delete;
  AutoTypeStep& operator=(const AutoTypeStep&) = delete;
  AutoTypeStep(AutoTypeStep&& other) noexcept;
  AutoTypeStep& operator=(AutoTypeStep&& other) noexcept;
  ~AutoTypeStep();
};

struct AutoTypeTargetInfo {
  std::string window_handle;
  std::string window_title;
  std::optional<std::string> app_id;
  std::optional<std::string> app_name;
};

void AutoTypeWipeBytes(void* data, size_t size);
void AutoTypeWipeString(std::string& value);
void WipeAutoTypeSteps(std::vector<AutoTypeStep>& steps);

std::optional<uint32_t> HotkeyKeyToX11Keysym(std::string_view wire_name);
std::optional<AutoTypeKey> ParseInputKeyWireName(std::string_view wire_name);
std::optional<uint32_t> InputKeyToX11Keysym(AutoTypeKey key);

bool ParseHotkeyJson(std::string_view json, ParsedHotkey* out);
bool ParseInputStepsJson(std::string_view json, std::vector<AutoTypeStep>* out);

bool DecodeUtf8Codepoints(std::string_view utf8, std::vector<uint32_t>* out);
uint32_t UnicodeCodepointToX11Keysym(uint32_t codepoint);

std::string AutoTypeJsonEscape(std::string_view text);
std::string EncodeAutoTypeTargetJson(const AutoTypeTargetInfo& target);

std::string FormatX11WindowHandle(unsigned long xid);
bool ParseX11WindowHandle(std::string_view handle, unsigned long* out);

struct X11KeyLookup {
  uint8_t keycode = 0;
  bool need_shift = false;
  bool need_altgr = false;
  bool found = false;
};

bool IsX11CapsLockAffectedKeysym(uint32_t sym);
bool AdjustShiftForCapsLock(
    uint32_t sym, bool base_need_shift, bool need_altgr, bool caps_lock_on);
X11KeyLookup FindKeysymInTable(
    const uint32_t* table,
    int min_kc,
    int max_kc,
    int syms_per_kc,
    uint32_t sym,
    bool has_altgr,
    const std::vector<uint8_t>& excluded_keycodes);

class X11ScratchKeymapPool {
 public:
  static constexpr size_t kMaxScratchSlots = 16;

  struct AcquireResult {
    uint8_t keycode = 0;
    bool needs_remap = false;
    bool evicted_prior = false;
    bool ok = false;
  };

  void ReconcileWithTable(
      const uint32_t* table, int min_kc, int max_kc, int syms_per_kc);
  AcquireResult Acquire(uint32_t sym);
  void CommitMapping(uint8_t keycode, uint32_t sym);
  std::vector<uint8_t> ExcludedKeycodes() const;
  std::vector<std::pair<uint8_t, std::vector<uint32_t>>> TakeRestoreEntries();

 private:
  struct Slot {
    uint8_t keycode = 0;
    uint32_t mapped_sym = 0;
    uint64_t last_used = 0;
    std::vector<uint32_t> original_syms;
    bool modified = false;
  };

  std::vector<Slot> slots_;
  uint64_t clock_ = 0;
};

class LinuxAutoTypeHost {
 public:
  using HotkeyCallback = std::function<void(const std::string& target_json)>;

  LinuxAutoTypeHost();
  ~LinuxAutoTypeHost();

  LinuxAutoTypeHost(const LinuxAutoTypeHost&) = delete;
  LinuxAutoTypeHost& operator=(const LinuxAutoTypeHost&) = delete;

  void SetHotkeyCallback(HotkeyCallback callback);

  // Must be called on the GTK main thread. Caches X11 vs Wayland backend state.
  void CacheSessionKind();

  // Must be called on the GTK main thread. Returns "ready" or "unsupported".
  std::string QueryCapability();

  // Must be called on the GTK main thread. std::nullopt unregisters the active hotkey.
  AutoTypeStatus SetGlobalHotkey(const std::optional<std::string>& hotkey_json);

  // Safe to run on a worker thread. Uses a dedicated X11 Display connection.
  AutoTypeStatus PerformInputSequence(
      const std::string& window_handle,
      const std::string& steps_json);

  // Requests cancellation of any in-flight PerformInputSequence call. Thread-safe.
  void CancelActive();

  // Unregisters any active hotkey and releases runtime handles. Call on the GTK main thread.
  void Shutdown();

 private:
  struct Impl;
  Impl* impl_ = nullptr;
  std::atomic<uint64_t> cancel_epoch_{0};
  std::atomic<bool> shutting_down_{false};
  std::atomic<int> is_x11_{-1};
  std::mutex callback_mutex_;
  HotkeyCallback on_hotkey_triggered_;
};

}  // namespace keeva::linux_host

#endif  // RUNNER_AUTOTYPE_HOST_H_
