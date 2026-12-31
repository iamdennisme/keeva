#include "autotype_host.h"

#ifdef _WIN32

#include <chrono>
#include <thread>

#include "utils.h"

namespace keeva::win {

namespace {

constexpr auto kModifierWaitTimeout = std::chrono::milliseconds(1500);
constexpr auto kForegroundWaitTimeout = std::chrono::milliseconds(500);
constexpr auto kPollInterval = std::chrono::milliseconds(15);
constexpr uint32_t kDelaySliceMs = 25;

bool AnyPhysicalModifierDown() noexcept {
  constexpr int kModifierVks[] = {VK_CONTROL, VK_MENU, VK_SHIFT, VK_LWIN, VK_RWIN};
  for (const int vk : kModifierVks) {
    if ((::GetAsyncKeyState(vk) & 0x8000) != 0) {
      return true;
    }
  }
  return false;
}

bool IsCancelled(const std::atomic<uint64_t>& cancel_epoch,
                 const std::atomic<bool>& shutting_down,
                 uint64_t expected_epoch) noexcept {
  return shutting_down.load(std::memory_order_acquire) ||
         cancel_epoch.load(std::memory_order_acquire) != expected_epoch;
}

bool WaitForModifiersReleased(const std::atomic<uint64_t>& cancel_epoch,
                              const std::atomic<bool>& shutting_down,
                              uint64_t expected_epoch,
                              bool* out_cancelled) noexcept {
  const auto deadline = std::chrono::steady_clock::now() + kModifierWaitTimeout;
  while (AnyPhysicalModifierDown()) {
    if (IsCancelled(cancel_epoch, shutting_down, expected_epoch)) {
      *out_cancelled = true;
      return false;
    }
    if (std::chrono::steady_clock::now() >= deadline) {
      *out_cancelled = false;
      return false;
    }
    std::this_thread::sleep_for(kPollInterval);
  }
  *out_cancelled = false;
  return true;
}

bool EnsureForeground(HWND target_hwnd,
                      const std::atomic<uint64_t>& cancel_epoch,
                      const std::atomic<bool>& shutting_down,
                      uint64_t expected_epoch,
                      bool* out_cancelled) noexcept {
  if (!::IsWindow(target_hwnd)) {
    *out_cancelled = false;
    return false;
  }
  if (::GetForegroundWindow() == target_hwnd) {
    *out_cancelled = false;
    return true;
  }
  ::SetForegroundWindow(target_hwnd);
  const auto deadline = std::chrono::steady_clock::now() + kForegroundWaitTimeout;
  while (std::chrono::steady_clock::now() < deadline) {
    if (IsCancelled(cancel_epoch, shutting_down, expected_epoch)) {
      *out_cancelled = true;
      return false;
    }
    if (!::IsWindow(target_hwnd)) {
      *out_cancelled = false;
      return false;
    }
    if (::GetForegroundWindow() == target_hwnd) {
      *out_cancelled = false;
      return true;
    }
    std::this_thread::sleep_for(kPollInterval);
  }
  *out_cancelled = false;
  return ::GetForegroundWindow() == target_hwnd;
}

std::string ReadWindowTitleUtf8(HWND hwnd) {
  const int len = ::GetWindowTextLengthW(hwnd);
  if (len <= 0) {
    return std::string();
  }
  std::wstring buf(static_cast<size_t>(len) + 1, L'\0');
  const int copied = ::GetWindowTextW(hwnd, buf.data(), static_cast<int>(buf.size()));
  if (copied <= 0) {
    return std::string();
  }
  buf.resize(static_cast<size_t>(copied));
  auto utf8 = Utf8FromUtf16(buf);
  return utf8.has_value() ? std::move(*utf8) : std::string();
}

std::optional<std::string> ReadProcessImagePathUtf8(DWORD pid) {
  HANDLE proc = ::OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (proc == nullptr) {
    return std::nullopt;
  }
  std::wstring buf(MAX_PATH, L'\0');
  std::optional<std::string> result;
  for (;;) {
    DWORD size = static_cast<DWORD>(buf.size());
    if (::QueryFullProcessImageNameW(proc, 0, buf.data(), &size) != FALSE) {
      buf.resize(size);
      result = Utf8FromUtf16(buf);
      break;
    }
    const DWORD err = ::GetLastError();
    if (err != ERROR_INSUFFICIENT_BUFFER || buf.size() >= 32768) {
      break;
    }
    buf.resize(buf.size() * 2, L'\0');
  }
  ::CloseHandle(proc);
  return result;
}

std::optional<uint32_t> ReadTokenIntegrityRid(HANDLE token) noexcept {
  alignas(TOKEN_MANDATORY_LABEL) uint8_t buf[256]{};
  DWORD required = 0;
  if (::GetTokenInformation(token, TokenIntegrityLevel, buf, sizeof(buf), &required) == FALSE) {
    return std::nullopt;
  }
  const auto* label = reinterpret_cast<const TOKEN_MANDATORY_LABEL*>(buf);
  if (label->Label.Sid == nullptr || ::IsValidSid(label->Label.Sid) == FALSE) {
    return std::nullopt;
  }
  const PUCHAR count_ptr = ::GetSidSubAuthorityCount(label->Label.Sid);
  if (count_ptr == nullptr || *count_ptr == 0) {
    return std::nullopt;
  }
  const PDWORD rid_ptr =
      ::GetSidSubAuthority(label->Label.Sid, static_cast<DWORD>(*count_ptr - 1));
  if (rid_ptr == nullptr) {
    return std::nullopt;
  }
  return static_cast<uint32_t>(*rid_ptr);
}

AutoTypeOpResult CheckTargetUipiPermission(HWND target_hwnd) noexcept {
  DWORD target_pid = 0;
  ::GetWindowThreadProcessId(target_hwnd, &target_pid);
  if (target_pid == 0 || target_pid == ::GetCurrentProcessId()) {
    return AutoTypeOpResult::Err(KEEVA_OP_ERR_NOT_FOREGROUND);
  }

  std::optional<uint32_t> self_rid;
  bool self_ui_access = false;
  HANDLE self_token = nullptr;
  if (::OpenProcessToken(::GetCurrentProcess(), TOKEN_QUERY, &self_token) != FALSE) {
    self_rid = ReadTokenIntegrityRid(self_token);
    DWORD ui_access = 0;
    DWORD ui_access_len = sizeof(ui_access);
    if (::GetTokenInformation(self_token, TokenUIAccess, &ui_access, ui_access_len,
                              &ui_access_len) != FALSE &&
        ui_access != 0) {
      self_ui_access = true;
    }
    ::CloseHandle(self_token);
  }

  std::optional<uint32_t> target_rid;
  bool target_access_denied = false;
  HANDLE target_proc = ::OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, target_pid);
  if (target_proc == nullptr) {
    if (::GetLastError() == ERROR_ACCESS_DENIED) {
      target_access_denied = true;
    }
  } else {
    HANDLE target_token = nullptr;
    if (::OpenProcessToken(target_proc, TOKEN_QUERY, &target_token) != FALSE) {
      target_rid = ReadTokenIntegrityRid(target_token);
      ::CloseHandle(target_token);
    } else if (::GetLastError() == ERROR_ACCESS_DENIED) {
      target_access_denied = true;
    }
    ::CloseHandle(target_proc);
  }

  if (EvaluateUipiAccess(self_rid, target_rid, target_access_denied, self_ui_access) ==
      UipiAccessDecision::kDenied) {
    return AutoTypeOpResult::Err(KEEVA_OP_ERR_PERMISSION_DENIED, "win32",
                                 static_cast<int32_t>(ERROR_ACCESS_DENIED));
  }
  return AutoTypeOpResult::Ok();
}

INPUT MakeVkInput(WORD vk, DWORD flags) noexcept {
  INPUT input{};
  input.type = INPUT_KEYBOARD;
  input.ki.wVk = vk;
  input.ki.dwFlags = flags;
  return input;
}

INPUT MakeUnicodeInput(WORD code_unit, DWORD flags) noexcept {
  INPUT input{};
  input.type = INPUT_KEYBOARD;
  input.ki.wScan = code_unit;
  input.ki.dwFlags = KEYEVENTF_UNICODE | flags;
  return input;
}

AutoTypeOpResult SendInputsChecked(HWND target_hwnd, INPUT* inputs, UINT count) noexcept {
  const UINT sent = ::SendInput(count, inputs, sizeof(INPUT));
  const DWORD err = (sent != count) ? ::GetLastError() : ERROR_SUCCESS;
  AutoTypeWipeMemory(inputs, static_cast<size_t>(count) * sizeof(INPUT));
  if (sent == count) {
    return AutoTypeOpResult::Ok();
  }
  if (err == ERROR_ACCESS_DENIED) {
    return AutoTypeOpResult::Err(KEEVA_OP_ERR_PERMISSION_DENIED, "win32",
                                 static_cast<int32_t>(err));
  }
  if (::GetForegroundWindow() != target_hwnd) {
    return AutoTypeOpResult::Err(KEEVA_OP_ERR_NOT_FOREGROUND);
  }
  return AutoTypeOpResult::Err(KEEVA_OP_ERR_FAILED, "win32", static_cast<int32_t>(err));
}

AutoTypeOpResult SendTextStep(HWND target_hwnd, std::string_view utf8_text,
                              const std::atomic<uint64_t>& cancel_epoch,
                              const std::atomic<bool>& shutting_down,
                              uint64_t expected_epoch) {
  std::vector<uint16_t> units;
  AutoTypeWipeUtf16Guard guard{units};
  if (!Utf8ToUtf16Units(utf8_text, &units)) {
    return AutoTypeOpResult::Err(KEEVA_OP_ERR_FAILED);
  }

  size_t i = 0;
  while (i < units.size()) {
    if (IsCancelled(cancel_epoch, shutting_down, expected_epoch)) {
      return AutoTypeOpResult::Err(KEEVA_OP_ERR_CANCELLED);
    }
    if (!::IsWindow(target_hwnd) || ::GetForegroundWindow() != target_hwnd) {
      return AutoTypeOpResult::Err(KEEVA_OP_ERR_NOT_FOREGROUND);
    }
    const WORD unit = units[i];
    const bool is_surrogate_pair = unit >= 0xD800 && unit <= 0xDBFF && (i + 1) < units.size() &&
                                   units[i + 1] >= 0xDC00 && units[i + 1] <= 0xDFFF;
    if (is_surrogate_pair) {
      const WORD low = units[i + 1];
      INPUT inputs[4] = {
          MakeUnicodeInput(unit, 0),
          MakeUnicodeInput(low, 0),
          MakeUnicodeInput(unit, KEYEVENTF_KEYUP),
          MakeUnicodeInput(low, KEYEVENTF_KEYUP),
      };
      const AutoTypeOpResult res = SendInputsChecked(target_hwnd, inputs, 4);
      if (res.status != KEEVA_OP_OK) {
        return res;
      }
      i += 2;
    } else {
      INPUT inputs[2] = {
          MakeUnicodeInput(unit, 0),
          MakeUnicodeInput(unit, KEYEVENTF_KEYUP),
      };
      const AutoTypeOpResult res = SendInputsChecked(target_hwnd, inputs, 2);
      if (res.status != KEEVA_OP_OK) {
        return res;
      }
      i += 1;
    }
  }
  return AutoTypeOpResult::Ok();
}

AutoTypeOpResult SendModifiedVk(HWND target_hwnd, WORD vk, DWORD ext_flags,
                                  uint32_t modifiers) noexcept {
  INPUT inputs[10]{};
  UINT count = 0;
  WORD pressed_mods[4]{};
  UINT mod_count = 0;
  if ((modifiers & kHotkeyModCtrl) != 0) pressed_mods[mod_count++] = VK_CONTROL;
  if ((modifiers & kHotkeyModAlt) != 0) pressed_mods[mod_count++] = VK_MENU;
  if ((modifiers & kHotkeyModShift) != 0) pressed_mods[mod_count++] = VK_SHIFT;
  if ((modifiers & kHotkeyModMeta) != 0) pressed_mods[mod_count++] = VK_LWIN;
  for (UINT i = 0; i < mod_count; ++i) {
    inputs[count++] = MakeVkInput(pressed_mods[i], 0);
  }
  inputs[count++] = MakeVkInput(vk, ext_flags);
  inputs[count++] = MakeVkInput(vk, ext_flags | KEYEVENTF_KEYUP);
  for (UINT i = mod_count; i > 0; --i) {
    inputs[count++] = MakeVkInput(pressed_mods[i - 1], KEYEVENTF_KEYUP);
  }
  return SendInputsChecked(target_hwnd, inputs, count);
}

AutoTypeOpResult SendKeyStep(HWND target_hwnd, AutoTypeInputKey key, uint32_t modifiers) noexcept {
  if (key == AutoTypeInputKey::kClearField) {
    if (modifiers != 0) {
      return AutoTypeOpResult::Err(KEEVA_OP_ERR_UNSUPPORTED);
    }
    INPUT inputs[6] = {
        MakeVkInput(VK_CONTROL, 0),
        MakeVkInput('A', 0),
        MakeVkInput('A', KEYEVENTF_KEYUP),
        MakeVkInput(VK_CONTROL, KEYEVENTF_KEYUP),
        MakeVkInput(VK_BACK, 0),
        MakeVkInput(VK_BACK, KEYEVENTF_KEYUP),
    };
    return SendInputsChecked(target_hwnd, inputs, 6);
  }
  const auto vk = MapInputKeyToWin32Vk(key);
  if (!vk.has_value()) {
    return AutoTypeOpResult::Err(KEEVA_OP_ERR_UNSUPPORTED);
  }
  const DWORD ext = IsExtendedInputKey(key) ? KEYEVENTF_EXTENDEDKEY : 0;
  return SendModifiedVk(target_hwnd, static_cast<WORD>(*vk), ext, modifiers);
}

AutoTypeOpResult SendModifiedCharStep(HWND target_hwnd, uint32_t codepoint,
                                      uint32_t modifiers) noexcept {
  if (codepoint > 0xFFFFu) {
    return AutoTypeOpResult::Err(KEEVA_OP_ERR_UNSUPPORTED);
  }
  const DWORD thread_id = ::GetWindowThreadProcessId(target_hwnd, nullptr);
  const HKL layout = ::GetKeyboardLayout(thread_id);
  const SHORT scan = ::VkKeyScanExW(static_cast<WCHAR>(codepoint), layout);
  WORD vk = 0;
  uint32_t effective_mods = modifiers;
  if (scan != -1) {
    vk = static_cast<WORD>(LOBYTE(scan));
    const BYTE shift_state = HIBYTE(scan);
    if ((shift_state & 1) != 0) effective_mods |= kHotkeyModShift;
    if ((shift_state & 2) != 0) effective_mods |= kHotkeyModCtrl;
    if ((shift_state & 4) != 0) effective_mods |= kHotkeyModAlt;
  } else if (codepoint >= 'a' && codepoint <= 'z') {
    vk = static_cast<WORD>('A' + (codepoint - 'a'));
  } else if (codepoint >= 'A' && codepoint <= 'Z') {
    vk = static_cast<WORD>(codepoint);
    effective_mods |= kHotkeyModShift;
  } else if (codepoint >= '0' && codepoint <= '9') {
    vk = static_cast<WORD>(codepoint);
  } else {
    return AutoTypeOpResult::Err(KEEVA_OP_ERR_UNSUPPORTED);
  }
  return SendModifiedVk(target_hwnd, vk, 0, effective_mods);
}

AutoTypeOpResult SleepInterruptible(HWND target_hwnd,
                                    uint32_t delay_ms,
                                    const std::atomic<uint64_t>& cancel_epoch,
                                    const std::atomic<bool>& shutting_down,
                                    uint64_t expected_epoch) noexcept {
  uint32_t remaining = delay_ms;
  while (remaining > 0) {
    if (IsCancelled(cancel_epoch, shutting_down, expected_epoch)) {
      return AutoTypeOpResult::Err(KEEVA_OP_ERR_CANCELLED);
    }
    if (!::IsWindow(target_hwnd) || ::GetForegroundWindow() != target_hwnd) {
      return AutoTypeOpResult::Err(KEEVA_OP_ERR_NOT_FOREGROUND);
    }
    const uint32_t slice = remaining < kDelaySliceMs ? remaining : kDelaySliceMs;
    std::this_thread::sleep_for(std::chrono::milliseconds(slice));
    remaining -= slice;
  }
  return AutoTypeOpResult::Ok();
}

}  // namespace

AutoTypeOpResult AutoTypeHost::ApplyGlobalHotkey(HWND hwnd, std::string_view hotkey_json) {
  if (hwnd == nullptr) {
    return AutoTypeOpResult::Err(KEEVA_OP_ERR_FAILED);
  }
  if (hotkey_json.empty()) {
    CancelPending();
    Unregister(hwnd);
    return AutoTypeOpResult::Ok();
  }
  auto parsed = ParseGlobalHotkeyJson(hotkey_json);
  if (!parsed.has_value()) {
    return AutoTypeOpResult::Err(KEEVA_OP_ERR_UNSUPPORTED);
  }

  const bool had_prev = hotkey_registered_;
  const uint32_t prev_mods = registered_win_mods_;
  const uint32_t prev_vk = registered_vk_;
  if (hotkey_registered_) {
    ::UnregisterHotKey(hwnd, kGlobalHotkeyId);
    hotkey_registered_ = false;
  }

  const UINT win_mods = static_cast<UINT>(parsed->win_modifiers | autotype_win32::kModNoRepeat);
  if (::RegisterHotKey(hwnd, kGlobalHotkeyId, win_mods, static_cast<UINT>(parsed->vk)) == FALSE) {
    const DWORD err = ::GetLastError();
    if (had_prev) {
      const UINT restore_mods = static_cast<UINT>(prev_mods | autotype_win32::kModNoRepeat);
      if (::RegisterHotKey(hwnd, kGlobalHotkeyId, restore_mods, static_cast<UINT>(prev_vk)) !=
          FALSE) {
        hotkey_registered_ = true;
      } else {
        registered_win_mods_ = 0;
        registered_vk_ = 0;
      }
    } else {
      registered_win_mods_ = 0;
      registered_vk_ = 0;
    }
    const uint32_t status =
        (err == ERROR_HOTKEY_ALREADY_REGISTERED) ? KEEVA_OP_ERR_ALREADY_EXISTS : KEEVA_OP_ERR_FAILED;
    return AutoTypeOpResult::Err(status, "win32", static_cast<int32_t>(err));
  }

  hotkey_registered_ = true;
  registered_win_mods_ = parsed->win_modifiers;
  registered_vk_ = parsed->vk;
  return AutoTypeOpResult::Ok();
}

void AutoTypeHost::Unregister(HWND hwnd) noexcept {
  if (!hotkey_registered_) {
    return;
  }
  if (hwnd != nullptr) {
    ::UnregisterHotKey(hwnd, kGlobalHotkeyId);
  }
  hotkey_registered_ = false;
  registered_win_mods_ = 0;
  registered_vk_ = 0;
}

std::optional<std::string> AutoTypeHost::CaptureForegroundTargetJson() const {
  HWND hwnd = ::GetForegroundWindow();
  if (hwnd == nullptr || !::IsWindow(hwnd)) {
    return std::nullopt;
  }
  DWORD pid = 0;
  ::GetWindowThreadProcessId(hwnd, &pid);
  if (pid == 0 || pid == ::GetCurrentProcessId()) {
    return std::nullopt;
  }

  AutoTypeWindowTarget target;
  target.window_handle = FormatWindowHandleDecimal(reinterpret_cast<uintptr_t>(hwnd));
  target.window_title = ReadWindowTitleUtf8(hwnd);
  if (auto image_path = ReadProcessImagePathUtf8(pid);
      image_path.has_value() && !image_path->empty()) {
    std::string base = ExtractExecutableBaseName(*image_path);
    if (!base.empty()) {
      target.app_name = StripExeExtension(base);
      target.app_id = std::move(base);
    }
  }
  return EncodeAutoTypeTargetJson(target);
}

AutoTypeOpResult AutoTypeHost::PerformInputSequence(std::string_view window_handle,
                                                    std::string_view steps_json) const {
  const auto parsed_handle = ParseWindowHandleDecimal(window_handle);
  if (!parsed_handle.has_value()) {
    return AutoTypeOpResult::Err(KEEVA_OP_ERR_FAILED);
  }
  HWND target_hwnd = reinterpret_cast<HWND>(*parsed_handle);
  if (!::IsWindow(target_hwnd)) {
    return AutoTypeOpResult::Err(KEEVA_OP_ERR_NOT_FOREGROUND);
  }

  AutoTypeSequence sequence;
  uint32_t parse_status = KEEVA_OP_ERR_FAILED;
  if (!ParseInputStepsJson(steps_json, &sequence, &parse_status)) {
    return AutoTypeOpResult::Err(parse_status);
  }
  const uint64_t expected_epoch = cancel_epoch_.load(std::memory_order_acquire);
  if (IsCancelled(cancel_epoch_, shutting_down_, expected_epoch)) {
    return AutoTypeOpResult::Err(KEEVA_OP_ERR_CANCELLED);
  }

  bool was_cancelled = false;
  if (!WaitForModifiersReleased(cancel_epoch_, shutting_down_, expected_epoch, &was_cancelled)) {
    return AutoTypeOpResult::Err(was_cancelled ? KEEVA_OP_ERR_CANCELLED : KEEVA_OP_ERR_FAILED);
  }
  if (!EnsureForeground(target_hwnd, cancel_epoch_, shutting_down_, expected_epoch,
                        &was_cancelled)) {
    return AutoTypeOpResult::Err(was_cancelled ? KEEVA_OP_ERR_CANCELLED
                                               : KEEVA_OP_ERR_NOT_FOREGROUND);
  }
  const AutoTypeOpResult uipi = CheckTargetUipiPermission(target_hwnd);
  if (uipi.status != KEEVA_OP_OK) {
    return uipi;
  }

  for (const auto& step : sequence.steps) {
    if (IsCancelled(cancel_epoch_, shutting_down_, expected_epoch)) {
      return AutoTypeOpResult::Err(KEEVA_OP_ERR_CANCELLED);
    }
    if (!::IsWindow(target_hwnd) || ::GetForegroundWindow() != target_hwnd) {
      return AutoTypeOpResult::Err(KEEVA_OP_ERR_NOT_FOREGROUND);
    }
    AutoTypeOpResult res = AutoTypeOpResult::Ok();
    switch (step.kind) {
      case AutoTypeStepKind::kText:
        res = SendTextStep(target_hwnd, step.text, cancel_epoch_, shutting_down_, expected_epoch);
        break;
      case AutoTypeStepKind::kKey:
        res = SendKeyStep(target_hwnd, step.key, step.modifiers);
        break;
      case AutoTypeStepKind::kChar:
        res = SendModifiedCharStep(target_hwnd, step.codepoint, step.modifiers);
        break;
      case AutoTypeStepKind::kDelayMs:
        res = SleepInterruptible(target_hwnd, step.delay_ms, cancel_epoch_, shutting_down_,
                                 expected_epoch);
        break;
    }
    if (res.status != KEEVA_OP_OK) {
      return res;
    }
  }
  return AutoTypeOpResult::Ok();
}

}  // namespace keeva::win

#endif  // _WIN32
