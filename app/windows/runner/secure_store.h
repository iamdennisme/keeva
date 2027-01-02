#ifndef RUNNER_SECURE_STORE_H_
#define RUNNER_SECURE_STORE_H_

#include <windows.h>

#include <atomic>
#include <cstdint>
#include <functional>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

#include "file_store.h"

namespace keeva::win {

enum class HelloVerifyStatus {
  kVerified,
  kCancelled,
  kNotForeground,
  kUnavailable,
  kFailed,
};

class KeyWrappingBackend {
 public:
  virtual ~KeyWrappingBackend() = default;
  virtual bool IsAvailable() = 0;
  virtual FileResult<bool> CheckAvailability() {
    return IsAvailable() ? FileResult<bool>::Ok(true)
                         : FileResult<bool>::Err("unavailable");
  }
  virtual FileResult<std::vector<uint8_t>> WrapKey(
      const std::vector<uint8_t>& dek,
      std::string_view context = {}) = 0;
  virtual FileResult<std::vector<uint8_t>> UnwrapKey(
      const std::vector<uint8_t>& wrapped,
      std::string_view context = {}) = 0;
};

class HelloVerifier {
 public:
  virtual ~HelloVerifier() = default;
  virtual bool IsAvailable() = 0;
  virtual HelloVerifyStatus Verify(HWND owner, std::wstring_view prompt) = 0;
  virtual HelloVerifyStatus Verify(
      HWND owner,
      std::wstring_view prompt,
      const std::atomic<uint64_t>* generation,
      uint64_t expected_generation,
      bool allow_background = false) {
    (void)allow_background;
    if (generation != nullptr &&
        generation->load(std::memory_order_acquire) != expected_generation) {
      return HelloVerifyStatus::kCancelled;
    }
    return Verify(owner, prompt);
  }
  virtual void CancelActive() {}
};

using UiThreadPostFn = std::function<bool(std::function<void()>)>;
using OwnerHwndResolverFn = std::function<HWND()>;

// Resolves the root top-level HWND suitable for owning a Windows Hello prompt.
HWND ResolveRootHelloOwner(HWND owner);

// Pure policy predicates for presenting and restoring focus around Windows Hello.
bool IsForegroundWindowEligibleForHello(HWND root, HWND fg, DWORD current_pid);
bool CanPresentHelloPrompt(HWND root, HWND fg, DWORD current_pid);
bool ShouldRestoreHelloOwner(HWND root, HelloVerifyStatus status);

std::unique_ptr<KeyWrappingBackend> CreateTpmKeyWrapper();
std::unique_ptr<KeyWrappingBackend> CreateDpapiKeyWrapper();
std::unique_ptr<HelloVerifier> CreateWinRtHelloVerifier(
    UiThreadPostFn post_to_ui = nullptr,
    OwnerHwndResolverFn resolve_owner = nullptr);

std::wstring DefaultRecordDirectoryForExecutable(std::wstring_view exe_dir);

class WindowsSecureStore {
 public:
  WindowsSecureStore(
      std::wstring directory,
      std::unique_ptr<KeyWrappingBackend> biometric_wrapper,
      std::unique_ptr<HelloVerifier> hello,
      std::unique_ptr<KeyWrappingBackend> device_unlocked_wrapper);

  static std::shared_ptr<WindowsSecureStore> CreateDefault(
      UiThreadPostFn post_to_ui = nullptr,
      OwnerHwndResolverFn resolve_owner = nullptr);

  std::string BiometricCapability();
  uint64_t CurrentAuthGeneration() const;
  FileResult<bool> Put(
      HWND owner,
      std::string_view account,
      const std::vector<uint8_t>& bytes,
      std::string_view policy,
      std::string_view prompt,
      std::optional<uint64_t> expected_auth_generation = std::nullopt);
  FileResult<std::vector<uint8_t>> Get(
      HWND owner,
      std::string_view account,
      std::string_view prompt,
      std::optional<uint64_t> expected_auth_generation = std::nullopt,
      bool allow_background = false);
  FileResult<bool> Delete(std::string_view account);
  FileResult<std::vector<std::string>> List();
  void CancelPendingAuth();

 private:
  std::wstring RecordPathForAccount(std::string_view account) const;

  std::wstring directory_;
  std::unique_ptr<KeyWrappingBackend> biometric_wrapper_;
  std::unique_ptr<KeyWrappingBackend> device_unlocked_wrapper_;
  std::unique_ptr<HelloVerifier> hello_;
  std::mutex io_mutex_;
  std::atomic<uint64_t> auth_generation_{0};
};

}  // namespace keeva::win

#endif  // RUNNER_SECURE_STORE_H_
