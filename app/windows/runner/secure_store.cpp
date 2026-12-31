#include "secure_store.h"

#include <asyncinfo.h>
#include <bcrypt.h>
#include <ncrypt.h>
#include <roapi.h>
#include <sddl.h>
#include <shlobj.h>
#include <userconsentverifierinterop.h>
#include <windows.security.credentials.ui.h>
#include <wincrypt.h>
#include <winstring.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <cstdio>
#include <cwchar>
#include <set>
#include <utility>

#include "utils.h"
#include "win_com.h"

namespace keeva::win {

namespace {

// Thin wrapped-DEK record layout (little-endian; Rust owns payload encryption):
//   Legacy v1 (byte[0] in {0, 1}, implicitly kBackendTpmCng):
//     [0]            uint8_t  policy_tag   (0 = biometricProtected, 1 = deviceUnlocked)
//     [1..5]         uint32_t wrapped_len  (1..kMaxWrappedDekBytes)
//     [5..5+W]       uint8_t  wrapped_dek[W]
//     [5+W..9+W]     uint32_t account_len  (1..kMaxAccountBytes)
//     [9+W..9+W+A]   uint8_t  account_utf8[A]
//   v2 (byte[0] == 2):
//     [0]            uint8_t  format_tag   (2)
//     [1]            uint8_t  policy_tag   (0 = biometricProtected, 1 = deviceUnlocked)
//     [2]            uint8_t  backend_tag  (0 = tpmCng, 1 = dpapi; dpapi forbids biometricProtected)
//     [3..7]         uint32_t wrapped_len  (1..kMaxWrappedDekBytes)
//     [7..7+W]       uint8_t  wrapped_dek[W]
//     [7+W..11+W]    uint32_t account_len  (1..kMaxAccountBytes)
//     [11+W..11+W+A] uint8_t  account_utf8[A]
constexpr uint8_t kPolicyBiometricProtected = 0;
constexpr uint8_t kPolicyDeviceUnlocked = 1;
constexpr uint8_t kRecordFormatV2 = 2;
constexpr uint8_t kBackendTpmCng = 0;
constexpr uint8_t kBackendDpapi = 1;
constexpr size_t kDekBytes = 32;
constexpr size_t kMaxAccountBytes = 512;
constexpr size_t kMaxWrappedDekBytes = 16ULL * 1024ULL;
constexpr size_t kMaxRecordFileBytes = 64ULL * 1024ULL;
constexpr wchar_t kTpmKekName[] = L"Keeva.DekKek.v1";

std::atomic<uint64_t> g_temp_counter{0};

struct ByteBufferWiper {
  std::vector<uint8_t>* buf = nullptr;
  ~ByteBufferWiper() {
    if (buf != nullptr) {
      SecureWipe(*buf);
    }
  }
};

struct BCryptAlgGuard {
  BCRYPT_ALG_HANDLE handle = nullptr;
  ~BCryptAlgGuard() {
    if (handle != nullptr) {
      ::BCryptCloseAlgorithmProvider(handle, 0);
    }
  }
};

struct BCryptHashGuard {
  BCRYPT_HASH_HANDLE handle = nullptr;
  ~BCryptHashGuard() {
    if (handle != nullptr) {
      ::BCryptDestroyHash(handle);
    }
  }
};

struct NCryptObjectGuard {
  NCRYPT_HANDLE handle = 0;
  ~NCryptObjectGuard() {
    if (handle != 0) {
      ::NCryptFreeObject(handle);
    }
  }
};

struct HandleGuard {
  HANDLE handle = INVALID_HANDLE_VALUE;
  ~HandleGuard() {
    if (handle != INVALID_HANDLE_VALUE && handle != nullptr) {
      ::CloseHandle(handle);
    }
  }
};

struct LocalFreeGuard {
  void* ptr = nullptr;
  ~LocalFreeGuard() {
    if (ptr != nullptr) {
      ::LocalFree(ptr);
    }
  }
};

struct DpapiBlobGuard {
  DATA_BLOB blob{};
  bool wipe_on_free = false;
  ~DpapiBlobGuard() {
    if (blob.pbData != nullptr) {
      if (wipe_on_free && blob.cbData > 0) {
        ::SecureZeroMemory(blob.pbData, blob.cbData);
      }
      ::LocalFree(blob.pbData);
    }
  }
};

std::string BuildWrapContext(uint8_t policy_byte, std::string_view account) {
  std::string ctx;
  ctx.reserve(19 + account.size());
  ctx.append("Keeva.DekWrap.v1:");
  ctx.push_back(static_cast<char>('0' + policy_byte));
  ctx.push_back(':');
  ctx.append(account);
  return ctx;
}

struct HStringGuard {
  HSTRING handle = nullptr;
  ~HStringGuard() {
    if (handle != nullptr) {
      ::WindowsDeleteString(handle);
    }
  }
};

struct RoInitScope {
  HRESULT hr = E_FAIL;
  RoInitScope() { hr = ::RoInitialize(RO_INIT_MULTITHREADED); }
  ~RoInitScope() {
    if (hr == S_OK || hr == S_FALSE) {
      ::RoUninitialize();
    }
  }
  bool ok() const { return SUCCEEDED(hr) || hr == RPC_E_CHANGED_MODE; }
};

std::string TrimAsciiAndSpace(std::string_view input) {
  size_t start = 0;
  while (start < input.size() && static_cast<unsigned char>(input[start]) <= 0x20) {
    ++start;
  }
  size_t end = input.size();
  while (end > start && static_cast<unsigned char>(input[end - 1]) <= 0x20) {
    --end;
  }
  return std::string(input.substr(start, end - start));
}

bool IsValidAccount(std::string_view account) {
  if (account.empty() || account.size() > kMaxAccountBytes) {
    return false;
  }
  for (const char ch : account) {
    if (ch == '\0') {
      return false;
    }
  }
  return true;
}

void AppendU32Le(std::vector<uint8_t>& out, uint32_t value) {
  out.push_back(static_cast<uint8_t>(value & 0xFF));
  out.push_back(static_cast<uint8_t>((value >> 8) & 0xFF));
  out.push_back(static_cast<uint8_t>((value >> 16) & 0xFF));
  out.push_back(static_cast<uint8_t>((value >> 24) & 0xFF));
}

bool ReadU32Le(const std::vector<uint8_t>& data, size_t* offset, uint32_t* out_value) {
  if (*offset > data.size() || data.size() - *offset < 4) {
    return false;
  }
  const size_t pos = *offset;
  *out_value = static_cast<uint32_t>(data[pos]) |
               (static_cast<uint32_t>(data[pos + 1]) << 8) |
               (static_cast<uint32_t>(data[pos + 2]) << 16) |
               (static_cast<uint32_t>(data[pos + 3]) << 24);
  *offset += 4;
  return true;
}

std::wstring DefaultRecordDirectory() {
  PWSTR raw_local = nullptr;
  const HRESULT hr = ::SHGetKnownFolderPath(FOLDERID_LocalAppData, KF_FLAG_CREATE, nullptr, &raw_local);
  CoTaskMemGuard mem_guard(raw_local);
  if (FAILED(hr) || raw_local == nullptr) {
    return L"Keeva\\keys";
  }
  return std::wstring(raw_local) + L"\\Keeva\\keys";
}

void LogCorruptRecord(const wchar_t* filename, const char* reason) {
  std::wstring msg = L"Keeva SecureStore: skipping corrupt record ";
  if (filename != nullptr) {
    msg.append(filename);
  }
  msg.append(L" (");
  if (auto reason_w = Utf16FromUtf8(reason); reason_w.has_value()) {
    msg.append(*reason_w);
  }
  msg.append(L")\n");
  ::OutputDebugStringW(msg.c_str());
}

FileResult<std::wstring> Sha256HexWide(std::string_view input) {
  BCryptAlgGuard alg;
  NTSTATUS status = ::BCryptOpenAlgorithmProvider(
      &alg.handle, BCRYPT_SHA256_ALGORITHM, nullptr, 0);
  if (status < 0) {
    return FileResult<std::wstring>::Err("failed", HResultError(status));
  }
  BCryptHashGuard hash;
  status = ::BCryptCreateHash(alg.handle, &hash.handle, nullptr, 0, nullptr, 0, 0);
  if (status < 0) {
    return FileResult<std::wstring>::Err("failed", HResultError(status));
  }
  if (!input.empty()) {
    status = ::BCryptHashData(
        hash.handle,
        reinterpret_cast<PUCHAR>(const_cast<char*>(input.data())),
        static_cast<ULONG>(input.size()),
        0);
    if (status < 0) {
      return FileResult<std::wstring>::Err("failed", HResultError(status));
    }
  }
  std::array<uint8_t, 32> digest{};
  status = ::BCryptFinishHash(hash.handle, digest.data(), static_cast<ULONG>(digest.size()), 0);
  if (status < 0) {
    return FileResult<std::wstring>::Err("failed", HResultError(status));
  }
  static constexpr wchar_t kHexDigits[] = L"0123456789abcdef";
  std::wstring out;
  out.reserve(digest.size() * 2);
  for (const uint8_t byte : digest) {
    out.push_back(kHexDigits[(byte >> 4) & 0x0F]);
    out.push_back(kHexDigits[byte & 0x0F]);
  }
  return FileResult<std::wstring>::Ok(std::move(out));
}

FileResult<std::wstring> CurrentUserSidString() {
  HANDLE token_raw = nullptr;
  if (!::OpenProcessToken(::GetCurrentProcess(), TOKEN_QUERY, &token_raw)) {
    return FileResult<std::wstring>::Err("failed", Win32Error(::GetLastError()));
  }
  HandleGuard token{token_raw};

  DWORD needed = 0;
  ::GetTokenInformation(token.handle, TokenUser, nullptr, 0, &needed);
  if (needed == 0) {
    return FileResult<std::wstring>::Err("failed", Win32Error(::GetLastError()));
  }
  std::vector<uint8_t> buffer(needed, 0);
  if (!::GetTokenInformation(token.handle, TokenUser, buffer.data(), needed, &needed)) {
    return FileResult<std::wstring>::Err("failed", Win32Error(::GetLastError()));
  }
  const auto* user = reinterpret_cast<const TOKEN_USER*>(buffer.data());
  LPWSTR sid_str = nullptr;
  if (!::ConvertSidToStringSidW(user->User.Sid, &sid_str) || sid_str == nullptr) {
    return FileResult<std::wstring>::Err("failed", Win32Error(::GetLastError()));
  }
  LocalFreeGuard sid_guard{sid_str};
  return FileResult<std::wstring>::Ok(std::wstring(sid_str));
}

bool CreateDirectoryHierarchy(const std::wstring& dir) {
  if (dir.empty()) {
    return false;
  }
  const int res = ::SHCreateDirectoryExW(nullptr, dir.c_str(), nullptr);
  return res == ERROR_SUCCESS || res == ERROR_ALREADY_EXISTS || res == ERROR_FILE_EXISTS;
}

FileResult<bool> EnsureUserOnlyDirectory(const std::wstring& dir) {
  if (!CreateDirectoryHierarchy(dir)) {
    return FileResult<bool>::Err("failed", Win32Error(::GetLastError()));
  }
  auto sid = CurrentUserSidString();
  if (!sid.ok()) {
    return FileResult<bool>::Err("failed", sid.error->system);
  }
  const std::wstring sddl =
      L"D:P(A;OICI;GA;;;" + *sid.value + L")(A;OICI;GA;;;SY)";
  PSECURITY_DESCRIPTOR raw_sd = nullptr;
  if (!::ConvertStringSecurityDescriptorToSecurityDescriptorW(
          sddl.c_str(), SDDL_REVISION_1, &raw_sd, nullptr)) {
    return FileResult<bool>::Err("failed", Win32Error(::GetLastError()));
  }
  LocalFreeGuard sd_guard{raw_sd};

  BOOL dacl_present = FALSE;
  BOOL dacl_defaulted = FALSE;
  PACL dacl = nullptr;
  if (!::GetSecurityDescriptorDacl(raw_sd, &dacl_present, &dacl, &dacl_defaulted) ||
      !dacl_present || dacl == nullptr) {
    return FileResult<bool>::Err("failed", Win32Error(::GetLastError()));
  }
  const BOOL applied = ::SetFileSecurityW(dir.c_str(), DACL_SECURITY_INFORMATION | PROTECTED_DACL_SECURITY_INFORMATION, raw_sd);
  if (!applied) {
    // Non-fatal if filesystem (e.g. FAT) lacks ACLs, but still allow NTFS/ReFS success.
    const DWORD err = ::GetLastError();
    if (err != ERROR_NOT_SUPPORTED && err != ERROR_INVALID_FUNCTION) {
      return FileResult<bool>::Err("failed", Win32Error(err));
    }
  }
  return FileResult<bool>::Ok(true);
}

FileResult<bool> AtomicWriteBytes(
    const std::wstring& dir,
    const std::wstring& target_path,
    const std::vector<uint8_t>& data) {
  auto dir_res = EnsureUserOnlyDirectory(dir);
  if (!dir_res.ok()) {
    return dir_res;
  }
  const uint64_t seq = g_temp_counter.fetch_add(1, std::memory_order_relaxed);
  const std::wstring temp_path =
      target_path + L".tmp." + std::to_wstring(::GetCurrentProcessId()) + L"." +
      std::to_wstring(seq);

  HANDLE raw_file = ::CreateFileW(
      temp_path.c_str(),
      GENERIC_WRITE,
      0,
      nullptr,
      CREATE_ALWAYS,
      FILE_ATTRIBUTE_NORMAL,
      nullptr);
  if (raw_file == INVALID_HANDLE_VALUE) {
    return FileResult<bool>::Err("failed", Win32Error(::GetLastError()));
  }
  {
    HandleGuard file{raw_file};
    size_t written_total = 0;
    while (written_total < data.size()) {
      const size_t chunk = std::min<size_t>(data.size() - written_total, 1024 * 1024);
      DWORD written = 0;
      if (!::WriteFile(file.handle, data.data() + written_total, static_cast<DWORD>(chunk),
                       &written, nullptr) ||
          written != chunk) {
        const DWORD err = ::GetLastError();
        file.handle = INVALID_HANDLE_VALUE;
        ::CloseHandle(raw_file);
        ::DeleteFileW(temp_path.c_str());
        return FileResult<bool>::Err("failed", Win32Error(err));
      }
      written_total += written;
    }
    ::FlushFileBuffers(file.handle);
  }
  if (!::MoveFileExW(
          temp_path.c_str(),
          target_path.c_str(),
          MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) {
    const DWORD err = ::GetLastError();
    ::DeleteFileW(temp_path.c_str());
    return FileResult<bool>::Err("failed", Win32Error(err));
  }
  return FileResult<bool>::Ok(true);
}

FileResult<std::vector<uint8_t>> ReadRecordFile(const std::wstring& path) {
  HANDLE raw = ::CreateFileW(
      path.c_str(),
      GENERIC_READ,
      FILE_SHARE_READ,
      nullptr,
      OPEN_EXISTING,
      FILE_ATTRIBUTE_NORMAL,
      nullptr);
  if (raw == INVALID_HANDLE_VALUE) {
    const DWORD err = ::GetLastError();
    if (err == ERROR_FILE_NOT_FOUND || err == ERROR_PATH_NOT_FOUND) {
      return FileResult<std::vector<uint8_t>>::Err("notFound");
    }
    return FileResult<std::vector<uint8_t>>::Err("failed", Win32Error(err));
  }
  HandleGuard file{raw};
  LARGE_INTEGER size{};
  if (!::GetFileSizeEx(file.handle, &size)) {
    return FileResult<std::vector<uint8_t>>::Err("failed", Win32Error(::GetLastError()));
  }
  if (size.QuadPart < 0 || static_cast<uint64_t>(size.QuadPart) > kMaxRecordFileBytes) {
    return FileResult<std::vector<uint8_t>>::Err("failed");
  }
  std::vector<uint8_t> out(static_cast<size_t>(size.QuadPart), 0);
  size_t read_total = 0;
  while (read_total < out.size()) {
    const size_t chunk = std::min<size_t>(out.size() - read_total, 1024 * 1024);
    DWORD read_now = 0;
    if (!::ReadFile(file.handle, out.data() + read_total, static_cast<DWORD>(chunk),
                    &read_now, nullptr) ||
        read_now == 0) {
      SecureWipe(out);
      return FileResult<std::vector<uint8_t>>::Err("failed", Win32Error(::GetLastError()));
    }
    read_total += read_now;
  }
  return FileResult<std::vector<uint8_t>>::Ok(std::move(out));
}

bool ParseDekRecord(
    const std::vector<uint8_t>& file_bytes,
    uint8_t* out_policy_byte,
    uint8_t* out_backend_tag,
    std::vector<uint8_t>* out_wrapped_dek,
    std::string* out_account) {
  if (file_bytes.empty()) {
    return false;
  }
  size_t offset = 0;
  uint8_t policy_byte = 0;
  uint8_t backend_tag = kBackendTpmCng;
  const uint8_t first = file_bytes[offset++];
  if (first == kPolicyBiometricProtected || first == kPolicyDeviceUnlocked) {
    if (file_bytes.size() < 1 + 4 + 4) {
      return false;
    }
    policy_byte = first;
    backend_tag = kBackendTpmCng;
  } else if (first == kRecordFormatV2) {
    if (file_bytes.size() < 3 + 4 + 4) {
      return false;
    }
    policy_byte = file_bytes[offset++];
    backend_tag = file_bytes[offset++];
    if (policy_byte != kPolicyBiometricProtected && policy_byte != kPolicyDeviceUnlocked) {
      return false;
    }
    if (backend_tag != kBackendTpmCng && backend_tag != kBackendDpapi) {
      return false;
    }
    if (policy_byte == kPolicyBiometricProtected && backend_tag == kBackendDpapi) {
      return false;
    }
  } else {
    return false;
  }
  uint32_t wrapped_len = 0;
  if (!ReadU32Le(file_bytes, &offset, &wrapped_len) || wrapped_len == 0 ||
      wrapped_len > kMaxWrappedDekBytes || wrapped_len > file_bytes.size() - offset) {
    return false;
  }
  const size_t wrapped_offset = offset;
  offset += wrapped_len;

  uint32_t account_len = 0;
  if (!ReadU32Le(file_bytes, &offset, &account_len) || account_len == 0 ||
      account_len > kMaxAccountBytes || account_len != file_bytes.size() - offset) {
    return false;
  }
  std::string account(
      reinterpret_cast<const char*>(file_bytes.data() + offset), account_len);
  if (!IsValidAccount(account)) {
    return false;
  }
  if (out_policy_byte != nullptr) {
    *out_policy_byte = policy_byte;
  }
  if (out_backend_tag != nullptr) {
    *out_backend_tag = backend_tag;
  }
  if (out_wrapped_dek != nullptr) {
    out_wrapped_dek->assign(
        file_bytes.begin() + static_cast<ptrdiff_t>(wrapped_offset),
        file_bytes.begin() + static_cast<ptrdiff_t>(wrapped_offset + wrapped_len));
  }
  if (out_account != nullptr) {
    *out_account = std::move(account);
  }
  return true;
}

class TpmCngKeyWrapper : public KeyWrappingBackend {
 public:
  FileResult<bool> CheckAvailability() override {
    NCryptObjectGuard provider;
    const SECURITY_STATUS status =
        ::NCryptOpenStorageProvider(&provider.handle, MS_PLATFORM_CRYPTO_PROVIDER, 0);
    if (status != ERROR_SUCCESS || provider.handle == 0) {
      return FileResult<bool>::Err("unavailable", HResultError(status));
    }
    return FileResult<bool>::Ok(true);
  }

  bool IsAvailable() override { return CheckAvailability().ok(); }

  FileResult<std::vector<uint8_t>> WrapKey(
      const std::vector<uint8_t>& dek,
      std::string_view context = {}) override {
    (void)context;
    if (dek.empty()) {
      return FileResult<std::vector<uint8_t>>::Err("failed");
    }
    NCryptObjectGuard provider;
    SECURITY_STATUS status =
        ::NCryptOpenStorageProvider(&provider.handle, MS_PLATFORM_CRYPTO_PROVIDER, 0);
    if (status != ERROR_SUCCESS || provider.handle == 0) {
      return FileResult<std::vector<uint8_t>>::Err("unavailable", HResultError(status));
    }

    NCryptObjectGuard key;
    status = ::NCryptOpenKey(provider.handle, &key.handle, kTpmKekName, 0, 0);
    if (status != ERROR_SUCCESS) {
      status = ::NCryptCreatePersistedKey(
          provider.handle, &key.handle, BCRYPT_RSA_ALGORITHM, kTpmKekName, 0, 0);
      if (status != ERROR_SUCCESS) {
        return FileResult<std::vector<uint8_t>>::Err("unavailable", HResultError(status));
      }
      DWORD key_bits = 2048;
      status = ::NCryptSetProperty(
          key.handle,
          NCRYPT_LENGTH_PROPERTY,
          reinterpret_cast<PBYTE>(&key_bits),
          sizeof(key_bits),
          0);
      if (status == ERROR_SUCCESS) {
        DWORD usage = NCRYPT_ALLOW_DECRYPT_FLAG;
        status = ::NCryptSetProperty(
            key.handle,
            NCRYPT_KEY_USAGE_PROPERTY,
            reinterpret_cast<PBYTE>(&usage),
            sizeof(usage),
            0);
      }
      if (status == ERROR_SUCCESS) {
        status = ::NCryptFinalizeKey(key.handle, 0);
      }
      if (status != ERROR_SUCCESS) {
        return FileResult<std::vector<uint8_t>>::Err("unavailable", HResultError(status));
      }
    }

    BCRYPT_OAEP_PADDING_INFO oaep{};
    oaep.pszAlgId = BCRYPT_SHA256_ALGORITHM;
    DWORD wrapped_len = 0;
    status = ::NCryptEncrypt(
        key.handle,
        const_cast<PBYTE>(dek.data()),
        static_cast<DWORD>(dek.size()),
        &oaep,
        nullptr,
        0,
        &wrapped_len,
        NCRYPT_PAD_OAEP_FLAG);
    if (status != ERROR_SUCCESS || wrapped_len == 0) {
      return FileResult<std::vector<uint8_t>>::Err("unavailable", HResultError(status));
    }
    std::vector<uint8_t> wrapped(wrapped_len, 0);
    DWORD actual_len = 0;
    status = ::NCryptEncrypt(
        key.handle,
        const_cast<PBYTE>(dek.data()),
        static_cast<DWORD>(dek.size()),
        &oaep,
        wrapped.data(),
        wrapped_len,
        &actual_len,
        NCRYPT_PAD_OAEP_FLAG);
    if (status != ERROR_SUCCESS) {
      return FileResult<std::vector<uint8_t>>::Err("unavailable", HResultError(status));
    }
    wrapped.resize(actual_len);
    return FileResult<std::vector<uint8_t>>::Ok(std::move(wrapped));
  }

  FileResult<std::vector<uint8_t>> UnwrapKey(
      const std::vector<uint8_t>& wrapped,
      std::string_view context = {}) override {
    (void)context;
    if (wrapped.empty()) {
      return FileResult<std::vector<uint8_t>>::Err("failed");
    }
    NCryptObjectGuard provider;
    SECURITY_STATUS status =
        ::NCryptOpenStorageProvider(&provider.handle, MS_PLATFORM_CRYPTO_PROVIDER, 0);
    if (status != ERROR_SUCCESS || provider.handle == 0) {
      return FileResult<std::vector<uint8_t>>::Err("unavailable", HResultError(status));
    }
    NCryptObjectGuard key;
    status = ::NCryptOpenKey(provider.handle, &key.handle, kTpmKekName, 0, 0);
    if (status != ERROR_SUCCESS || key.handle == 0) {
      return FileResult<std::vector<uint8_t>>::Err("failed", HResultError(status));
    }

    BCRYPT_OAEP_PADDING_INFO oaep{};
    oaep.pszAlgId = BCRYPT_SHA256_ALGORITHM;
    DWORD out_len = 0;
    status = ::NCryptDecrypt(
        key.handle,
        const_cast<PBYTE>(wrapped.data()),
        static_cast<DWORD>(wrapped.size()),
        &oaep,
        nullptr,
        0,
        &out_len,
        NCRYPT_PAD_OAEP_FLAG);
    if (status != ERROR_SUCCESS || out_len == 0) {
      return FileResult<std::vector<uint8_t>>::Err("failed", HResultError(status));
    }
    std::vector<uint8_t> dek(out_len, 0);
    DWORD actual_len = 0;
    status = ::NCryptDecrypt(
        key.handle,
        const_cast<PBYTE>(wrapped.data()),
        static_cast<DWORD>(wrapped.size()),
        &oaep,
        dek.data(),
        out_len,
        &actual_len,
        NCRYPT_PAD_OAEP_FLAG);
    if (status != ERROR_SUCCESS) {
      SecureWipe(dek);
      return FileResult<std::vector<uint8_t>>::Err("failed", HResultError(status));
    }
    dek.resize(actual_len);
    return FileResult<std::vector<uint8_t>>::Ok(std::move(dek));
  }
};

class DpapiKeyWrapper final : public KeyWrappingBackend {
 public:
  bool IsAvailable() override { return true; }

  FileResult<std::vector<uint8_t>> WrapKey(
      const std::vector<uint8_t>& dek,
      std::string_view context = {}) override {
    if (dek.empty() || dek.size() > kMaxWrappedDekBytes ||
        context.size() > kMaxAccountBytes + 64) {
      return FileResult<std::vector<uint8_t>>::Err("failed");
    }
    DATA_BLOB in_blob{};
    in_blob.cbData = static_cast<DWORD>(dek.size());
    in_blob.pbData = const_cast<BYTE*>(dek.data());

    DATA_BLOB entropy_blob{};
    DATA_BLOB* entropy_ptr = nullptr;
    if (!context.empty()) {
      entropy_blob.cbData = static_cast<DWORD>(context.size());
      entropy_blob.pbData = reinterpret_cast<BYTE*>(const_cast<char*>(context.data()));
      entropy_ptr = &entropy_blob;
    }

    DpapiBlobGuard out_guard{};
    if (!::CryptProtectData(
            &in_blob,
            nullptr,
            entropy_ptr,
            nullptr,
            nullptr,
            CRYPTPROTECT_UI_FORBIDDEN,
            &out_guard.blob)) {
      return FileResult<std::vector<uint8_t>>::Err("failed", Win32Error(::GetLastError()));
    }
    if (out_guard.blob.pbData == nullptr || out_guard.blob.cbData == 0 ||
        out_guard.blob.cbData > kMaxWrappedDekBytes) {
      return FileResult<std::vector<uint8_t>>::Err("failed");
    }
    std::vector<uint8_t> wrapped(
        out_guard.blob.pbData, out_guard.blob.pbData + out_guard.blob.cbData);
    return FileResult<std::vector<uint8_t>>::Ok(std::move(wrapped));
  }

  FileResult<std::vector<uint8_t>> UnwrapKey(
      const std::vector<uint8_t>& wrapped,
      std::string_view context = {}) override {
    if (wrapped.empty() || wrapped.size() > kMaxWrappedDekBytes ||
        context.size() > kMaxAccountBytes + 64) {
      return FileResult<std::vector<uint8_t>>::Err("failed");
    }
    DATA_BLOB in_blob{};
    in_blob.cbData = static_cast<DWORD>(wrapped.size());
    in_blob.pbData = const_cast<BYTE*>(wrapped.data());

    DATA_BLOB entropy_blob{};
    DATA_BLOB* entropy_ptr = nullptr;
    if (!context.empty()) {
      entropy_blob.cbData = static_cast<DWORD>(context.size());
      entropy_blob.pbData = reinterpret_cast<BYTE*>(const_cast<char*>(context.data()));
      entropy_ptr = &entropy_blob;
    }

    DpapiBlobGuard out_guard{};
    out_guard.wipe_on_free = true;
    if (!::CryptUnprotectData(
            &in_blob,
            nullptr,
            entropy_ptr,
            nullptr,
            nullptr,
            CRYPTPROTECT_UI_FORBIDDEN,
            &out_guard.blob)) {
      return FileResult<std::vector<uint8_t>>::Err("failed", Win32Error(::GetLastError()));
    }
    if (out_guard.blob.pbData == nullptr || out_guard.blob.cbData == 0 ||
        out_guard.blob.cbData > kMaxWrappedDekBytes) {
      return FileResult<std::vector<uint8_t>>::Err("failed");
    }
    std::vector<uint8_t> dek(
        out_guard.blob.pbData, out_guard.blob.pbData + out_guard.blob.cbData);
    return FileResult<std::vector<uint8_t>>::Ok(std::move(dek));
  }
};

template <typename TOp, typename THandler>
class AsyncOperationWaiter final : public THandler {
 public:
  AsyncOperationWaiter() {
    event_ = ::CreateEventW(nullptr, TRUE, FALSE, nullptr);
  }
  ~AsyncOperationWaiter() {
    if (event_ != nullptr) {
      ::CloseHandle(event_);
    }
  }

  AsyncOperationWaiter(const AsyncOperationWaiter&) = delete;
  AsyncOperationWaiter& operator=(const AsyncOperationWaiter&) = delete;

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) noexcept override {
    if (ppv == nullptr) {
      return E_POINTER;
    }
    if (riid == __uuidof(IUnknown) || riid == __uuidof(THandler)) {
      *ppv = static_cast<THandler*>(this);
      AddRef();
      return S_OK;
    }
    *ppv = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() noexcept override {
    return refs_.fetch_add(1, std::memory_order_relaxed) + 1;
  }

  ULONG STDMETHODCALLTYPE Release() noexcept override {
    const ULONG next = refs_.fetch_sub(1, std::memory_order_acq_rel) - 1;
    if (next == 0) {
      delete this;
    }
    return next;
  }

  HRESULT STDMETHODCALLTYPE Invoke(TOp*, AsyncStatus) noexcept override {
    if (event_ != nullptr) {
      ::SetEvent(event_);
    }
    return S_OK;
  }

  bool Wait(HANDLE cancel_event = nullptr, bool* cancelled = nullptr) const {
    if (cancelled != nullptr) {
      *cancelled = false;
    }
    if (event_ == nullptr) {
      return false;
    }
    if (cancel_event == nullptr) {
      return ::WaitForSingleObject(event_, INFINITE) == WAIT_OBJECT_0;
    }
    HANDLE handles[2] = {event_, cancel_event};
    const DWORD wait_res = ::WaitForMultipleObjects(2, handles, FALSE, INFINITE);
    if (wait_res == WAIT_OBJECT_0) {
      return true;
    }
    if (wait_res == WAIT_OBJECT_0 + 1 && cancelled != nullptr) {
      *cancelled = true;
    }
    return false;
  }

 private:
  std::atomic<ULONG> refs_{1};
  HANDLE event_ = nullptr;
};

using HelloAsyncOp =
    __FIAsyncOperation_1_Windows__CSecurity__CCredentials__CUI__CUserConsentVerificationResult;
using HelloAsyncHandler =
    __FIAsyncOperationCompletedHandler_1_Windows__CSecurity__CCredentials__CUI__CUserConsentVerificationResult;

class HelloResultWaiter final : public HelloAsyncHandler {
 public:
  HelloResultWaiter() : event_(::CreateEventW(nullptr, TRUE, FALSE, nullptr)) {}
  ~HelloResultWaiter() {
    if (event_ != nullptr) {
      ::CloseHandle(event_);
    }
  }

  HelloResultWaiter(const HelloResultWaiter&) = delete;
  HelloResultWaiter& operator=(const HelloResultWaiter&) = delete;

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) noexcept override {
    if (ppv == nullptr) {
      return E_POINTER;
    }
    if (riid == __uuidof(IUnknown) || riid == __uuidof(HelloAsyncHandler)) {
      *ppv = static_cast<HelloAsyncHandler*>(this);
      AddRef();
      return S_OK;
    }
    *ppv = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() noexcept override {
    return refs_.fetch_add(1, std::memory_order_relaxed) + 1;
  }

  ULONG STDMETHODCALLTYPE Release() noexcept override {
    const ULONG next = refs_.fetch_sub(1, std::memory_order_acq_rel) - 1;
    if (next == 0) {
      delete this;
    }
    return next;
  }

  HRESULT STDMETHODCALLTYPE Invoke(HelloAsyncOp* op, AsyncStatus status) noexcept override {
    if (op != nullptr && status == AsyncStatus::Completed) {
      ABI::Windows::Security::Credentials::UI::UserConsentVerificationResult result =
          ABI::Windows::Security::Credentials::UI::UserConsentVerificationResult_DeviceNotPresent;
      const HRESULT hr = op->GetResults(&result);
      result_hr_.store(hr, std::memory_order_relaxed);
      result_.store(static_cast<int32_t>(result), std::memory_order_relaxed);
      has_result_.store(true, std::memory_order_release);
    }
    if (event_ != nullptr) {
      ::SetEvent(event_);
    }
    return S_OK;
  }

  bool Wait(HANDLE cancel_event, bool* cancelled) const {
    if (cancelled != nullptr) {
      *cancelled = false;
    }
    if (event_ == nullptr) {
      return false;
    }
    if (cancel_event == nullptr) {
      return ::WaitForSingleObject(event_, INFINITE) == WAIT_OBJECT_0;
    }
    HANDLE handles[2] = {event_, cancel_event};
    const DWORD wait_res = ::WaitForMultipleObjects(2, handles, FALSE, INFINITE);
    if (wait_res == WAIT_OBJECT_0) {
      return true;
    }
    if (wait_res == WAIT_OBJECT_0 + 1 && cancelled != nullptr) {
      *cancelled = true;
    }
    return false;
  }

  bool has_result() const { return has_result_.load(std::memory_order_acquire); }
  HRESULT result_hr() const { return result_hr_.load(std::memory_order_relaxed); }
  ABI::Windows::Security::Credentials::UI::UserConsentVerificationResult result() const {
    return static_cast<ABI::Windows::Security::Credentials::UI::UserConsentVerificationResult>(
        result_.load(std::memory_order_relaxed));
  }

 private:
  std::atomic<ULONG> refs_{1};
  HANDLE event_ = nullptr;
  std::atomic<bool> has_result_{false};
  std::atomic<HRESULT> result_hr_{E_FAIL};
  std::atomic<int32_t> result_{
      static_cast<int32_t>(
          ABI::Windows::Security::Credentials::UI::UserConsentVerificationResult_DeviceNotPresent)};
};

struct HelloComReleaseGuard {
  IAsyncInfo* async_info = nullptr;
  HelloAsyncOp* op = nullptr;
  ~HelloComReleaseGuard() {
    if (async_info != nullptr) {
      async_info->Release();
    }
    if (op != nullptr) {
      op->Release();
    }
  }
};

struct HelloStartState {
  HANDLE started_event = nullptr;
  HANDLE cancel_event = nullptr;
  std::atomic<bool> started{false};
  std::atomic<bool> has_early_status{false};
  std::atomic<HelloVerifyStatus> early_status{HelloVerifyStatus::kFailed};
  std::atomic<bool> attached_waiter{false};
  std::atomic<HWND> effective_owner{nullptr};
  std::atomic<HWND> transient_anchor{nullptr};
  std::mutex com_mutex;
  std::shared_ptr<HelloComReleaseGuard> com_guard;

  HelloStartState()
      : started_event(::CreateEventW(nullptr, TRUE, FALSE, nullptr)),
        cancel_event(::CreateEventW(nullptr, TRUE, FALSE, nullptr)) {}
  ~HelloStartState() {
    if (started_event != nullptr) {
      ::CloseHandle(started_event);
    }
    if (cancel_event != nullptr) {
      ::CloseHandle(cancel_event);
    }
  }
};

struct HelloStartSignalGuard {
  std::shared_ptr<HelloStartState> state;
  explicit HelloStartSignalGuard(std::shared_ptr<HelloStartState> s) : state(std::move(s)) {}
  HelloStartSignalGuard(const HelloStartSignalGuard&) = delete;
  HelloStartSignalGuard& operator=(const HelloStartSignalGuard&) = delete;
  HelloStartSignalGuard(HelloStartSignalGuard&& other) noexcept
      : state(std::move(other.state)) {
    other.state.reset();
  }
  HelloStartSignalGuard& operator=(HelloStartSignalGuard&&) = delete;
  ~HelloStartSignalGuard() {
    if (state && state->started_event != nullptr) {
      ::SetEvent(state->started_event);
    }
  }
};

bool IsTaskbarShellWindow(HWND hwnd) {
  if (hwnd == nullptr) {
    return false;
  }
  wchar_t class_name[64]{};
  if (::GetClassNameW(hwnd, class_name, static_cast<int>(std::size(class_name))) <= 0) {
    return false;
  }
  return std::wcscmp(class_name, L"Shell_TrayWnd") == 0 ||
         std::wcscmp(class_name, L"Shell_SecondaryTrayWnd") == 0 ||
         std::wcscmp(class_name, L"NotifyIconOverflowWindow") == 0 ||
         std::wcscmp(class_name, L"TopLevelWindowForOverflowXamlIsland") == 0;
}

void ForceWindowToForeground(HWND root) {
  if (root == nullptr || !::IsWindow(root) || !::IsWindowVisible(root) || ::IsIconic(root)) {
    return;
  }
  if (::GetForegroundWindow() == root) {
    ::BringWindowToTop(root);
    return;
  }
  if (!::SetForegroundWindow(root)) {
    const HWND fg = ::GetForegroundWindow();
    const DWORD cur_thread = ::GetCurrentThreadId();
    const DWORD fg_thread =
        fg != nullptr ? ::GetWindowThreadProcessId(fg, nullptr) : 0;
    bool attached = false;
    if (fg != nullptr && fg_thread != 0 && fg_thread != cur_thread &&
        !::IsHungAppWindow(fg)) {
      attached = ::AttachThreadInput(fg_thread, cur_thread, TRUE) != FALSE;
    }
    ::BringWindowToTop(root);
    ::SetForegroundWindow(root);
    ::SetActiveWindow(root);
    if (attached) {
      ::AttachThreadInput(fg_thread, cur_thread, FALSE);
    }
  }
  if (::GetForegroundWindow() != root) {
    ::SetWindowPos(
        root, HWND_TOPMOST, 0, 0, 0, 0,
        SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
    ::SetWindowPos(
        root, HWND_NOTOPMOST, 0, 0, 0, 0,
        SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
    ::SetForegroundWindow(root);
  }
}

HWND PrepareHelloOwnerForForeground(HWND owner) {
  HWND root = ResolveRootHelloOwner(owner);
  if (root == nullptr) {
    return nullptr;
  }
  const HWND fg = ::GetForegroundWindow();
  if (!CanPresentHelloPrompt(root, fg, ::GetCurrentProcessId())) {
    return nullptr;
  }
  if (fg != root) {
    ForceWindowToForeground(root);
  }
  // Allow the out-of-process Windows Security broker (CredentialUIBroker.exe)
  // to bring the Windows Hello prompt to the foreground.
  ::AllowSetForegroundWindow(ASFW_ANY);
  return root;
}

HWND CreateTransientHelloAnchor() {
  HMONITOR monitor = nullptr;
  if (HWND fg = ::GetForegroundWindow(); fg != nullptr && ::IsWindow(fg)) {
    monitor = ::MonitorFromWindow(fg, MONITOR_DEFAULTTONEAREST);
  }
  if (monitor == nullptr) {
    POINT cursor{};
    if (::GetCursorPos(&cursor)) {
      monitor = ::MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST);
    }
  }
  int center_x = ::GetSystemMetrics(SM_CXSCREEN) / 2;
  int center_y = ::GetSystemMetrics(SM_CYSCREEN) / 2;
  if (monitor != nullptr) {
    MONITORINFO info{};
    info.cbSize = sizeof(info);
    if (::GetMonitorInfoW(monitor, &info)) {
      center_x = info.rcWork.left + (info.rcWork.right - info.rcWork.left) / 2;
      center_y = info.rcWork.top + (info.rcWork.bottom - info.rcWork.top) / 2;
    }
  }
  HWND anchor = ::CreateWindowExW(
      WS_EX_TOOLWINDOW | WS_EX_LAYERED,
      L"STATIC",
      L"Keeva",
      WS_POPUP,
      center_x,
      center_y,
      1,
      1,
      nullptr,
      nullptr,
      ::GetModuleHandleW(nullptr),
      nullptr);
  if (anchor == nullptr) {
    return nullptr;
  }
  ::SetLayeredWindowAttributes(anchor, 0, 0, LWA_ALPHA);
  ::ShowWindow(anchor, SW_SHOW);
  const BOOL fg_ok = ::SetForegroundWindow(anchor);
  const BOOL allow_ok = ::AllowSetForegroundWindow(ASFW_ANY);
  if (fg_ok == FALSE && ::GetForegroundWindow() != anchor && allow_ok == FALSE) {
    ::DestroyWindow(anchor);
    return nullptr;
  }
  return anchor;
}

void LogHelloInteropFailure(HRESULT hr) {
  wchar_t buf[160]{};
  swprintf_s(
      buf,
      L"Keeva: RequestVerificationForWindowAsync failed (hr=0x%08X).\n",
      static_cast<unsigned int>(hr));
  ::OutputDebugStringW(buf);
}

class WinRtHelloVerifier final : public HelloVerifier {
 public:
  WinRtHelloVerifier(UiThreadPostFn post_to_ui, OwnerHwndResolverFn resolve_owner)
      : post_to_ui_(std::move(post_to_ui)), resolve_owner_(std::move(resolve_owner)) {}

  void CancelActive() override {
    std::vector<IAsyncInfo*> to_cancel;
    {
      std::lock_guard<std::mutex> lock(active_mutex_);
      for (auto& entry : active_ops_) {
        if (entry.cancel_event != nullptr) {
          ::SetEvent(entry.cancel_event);
        }
        if (entry.async_info != nullptr) {
          entry.async_info->AddRef();
          to_cancel.push_back(entry.async_info);
        }
      }
    }
    for (IAsyncInfo* info : to_cancel) {
      info->Cancel();
      info->Release();
    }
  }
  bool IsAvailable() override {
    RoInitScope ro;
    if (!ro.ok()) {
      return false;
    }
    ComPtr<ABI::Windows::Security::Credentials::UI::IUserConsentVerifierStatics> statics;
    if (!ActivateVerifierStatics(&statics.ptr)) {
      return false;
    }
    ComPtr<__FIAsyncOperation_1_Windows__CSecurity__CCredentials__CUI__CUserConsentVerifierAvailability>
        op;
    HRESULT hr = statics.ptr->CheckAvailabilityAsync(&op.ptr);
    if (FAILED(hr) || op.ptr == nullptr) {
      return false;
    }
    auto* waiter = new AsyncOperationWaiter<
        __FIAsyncOperation_1_Windows__CSecurity__CCredentials__CUI__CUserConsentVerifierAvailability,
        __FIAsyncOperationCompletedHandler_1_Windows__CSecurity__CCredentials__CUI__CUserConsentVerifierAvailability>();
    ComPtr<__FIAsyncOperationCompletedHandler_1_Windows__CSecurity__CCredentials__CUI__CUserConsentVerifierAvailability>
        waiter_guard;
    waiter_guard.ptr = waiter;
    hr = op.ptr->put_Completed(waiter);
    if (FAILED(hr) || !waiter->Wait()) {
      return false;
    }
    ABI::Windows::Security::Credentials::UI::UserConsentVerifierAvailability avail =
        ABI::Windows::Security::Credentials::UI::UserConsentVerifierAvailability_DeviceNotPresent;
    hr = op.ptr->GetResults(&avail);
    return SUCCEEDED(hr) &&
           avail == ABI::Windows::Security::Credentials::UI::UserConsentVerifierAvailability_Available;
  }

  HelloVerifyStatus Verify(HWND owner, std::wstring_view prompt) override {
    return Verify(owner, prompt, nullptr, 0, false);
  }

  HelloVerifyStatus Verify(
      HWND owner,
      std::wstring_view prompt,
      const std::atomic<uint64_t>* generation,
      uint64_t expected_generation,
      bool allow_background = false) override {
    if (generation != nullptr &&
        generation->load(std::memory_order_acquire) != expected_generation) {
      return HelloVerifyStatus::kCancelled;
    }

    auto state = std::make_shared<HelloStartState>();
    if (state->started_event == nullptr || state->cancel_event == nullptr) {
      return HelloVerifyStatus::kFailed;
    }
    auto* waiter = new HelloResultWaiter();
    ComPtr<HelloResultWaiter> waiter_guard;
    waiter_guard.ptr = waiter;

    {
      std::lock_guard<std::mutex> lock(active_mutex_);
      if (generation != nullptr &&
          generation->load(std::memory_order_acquire) != expected_generation) {
        return HelloVerifyStatus::kCancelled;
      }
      active_ops_.push_back(ActiveVerify{state->cancel_event, nullptr});
    }

    auto unregister_active = [this, state]() {
      std::shared_ptr<HelloComReleaseGuard> guard_to_release;
      {
        std::lock_guard<std::mutex> lock(state->com_mutex);
        guard_to_release = std::move(state->com_guard);
      }
      IAsyncInfo* registered_info = nullptr;
      {
        std::lock_guard<std::mutex> lock(active_mutex_);
        for (auto it = active_ops_.begin(); it != active_ops_.end(); ++it) {
          if (it->cancel_event == state->cancel_event) {
            registered_info = it->async_info;
            active_ops_.erase(it);
            break;
          }
        }
      }
      const HWND anchor_to_destroy =
          state->transient_anchor.exchange(nullptr, std::memory_order_acq_rel);
      if (registered_info != nullptr || guard_to_release || anchor_to_destroy != nullptr) {
        auto release_fn = [registered_info, guard_to_release, anchor_to_destroy]() mutable {
          if (registered_info != nullptr) {
            registered_info->Release();
          }
          guard_to_release.reset();
          if (anchor_to_destroy != nullptr && ::IsWindow(anchor_to_destroy)) {
            ::DestroyWindow(anchor_to_destroy);
          }
        };
        if (!post_to_ui_ || !post_to_ui_(std::move(release_fn))) {
          if (registered_info != nullptr) {
            registered_info->Release();
          }
          guard_to_release.reset();
          if (anchor_to_destroy != nullptr && ::IsWindow(anchor_to_destroy)) {
            ::DestroyWindow(anchor_to_destroy);
          }
        }
      }
    };

    const std::wstring prompt_copy(prompt);
  std::shared_ptr<HelloResultWaiter> waiter_owner;
  waiter->AddRef();
  waiter_owner.reset(waiter, [](HelloResultWaiter* ptr) {
    if (ptr != nullptr) {
      ptr->Release();
    }
  });
  auto start_signal = std::make_shared<HelloStartSignalGuard>(state);
  auto start_task = [this, state, waiter_owner, owner, prompt_copy, generation,
                     expected_generation, allow_background, start_signal]() {
    HelloResultWaiter* waiter = waiter_owner.get();
    auto set_early = [&state](HelloVerifyStatus status) {
        state->early_status.store(status, std::memory_order_relaxed);
        state->has_early_status.store(true, std::memory_order_release);
      };
      if (::WaitForSingleObject(state->cancel_event, 0) == WAIT_OBJECT_0 ||
          (generation != nullptr &&
           generation->load(std::memory_order_acquire) != expected_generation)) {
        set_early(HelloVerifyStatus::kCancelled);
        return;
      }

      RoInitScope ro;
      if (!ro.ok()) {
        set_early(HelloVerifyStatus::kUnavailable);
        return;
      }

      HStringGuard hprompt;
      HRESULT hr = ::WindowsCreateString(
          prompt_copy.data(), static_cast<UINT32>(prompt_copy.size()), &hprompt.handle);
      if (FAILED(hr) || hprompt.handle == nullptr) {
        set_early(HelloVerifyStatus::kFailed);
        return;
      }

      HWND effective_owner = owner;
      if (resolve_owner_) {
        if (HWND active_owner = resolve_owner_(); active_owner != nullptr) {
          effective_owner = active_owner;
        }
      }
      effective_owner = PrepareHelloOwnerForForeground(effective_owner);
      if (effective_owner != nullptr) {
        state->effective_owner.store(effective_owner, std::memory_order_release);
      } else if (allow_background) {
        HWND anchor = CreateTransientHelloAnchor();
        if (anchor == nullptr) {
          set_early(HelloVerifyStatus::kNotForeground);
          return;
        }
        state->transient_anchor.store(anchor, std::memory_order_release);
        effective_owner = anchor;
      } else {
        set_early(HelloVerifyStatus::kNotForeground);
        return;
      }

      ComPtr<HelloAsyncOp> op;
      ComPtr<IUserConsentVerifierInterop> interop;
      HStringGuard class_name;
      const wchar_t* raw_name =
          RuntimeClass_Windows_Security_Credentials_UI_UserConsentVerifier;
      hr = ::WindowsCreateString(
          raw_name, static_cast<UINT32>(std::wcslen(raw_name)), &class_name.handle);
      if (SUCCEEDED(hr) && class_name.handle != nullptr) {
        hr = ::RoGetActivationFactory(class_name.handle, IID_PPV_ARGS(&interop.ptr));
        if (SUCCEEDED(hr) && interop.ptr != nullptr) {
          hr = interop.ptr->RequestVerificationForWindowAsync(
              effective_owner, hprompt.handle, IID_PPV_ARGS(&op.ptr));
          if (FAILED(hr) || op.ptr == nullptr) {
            LogHelloInteropFailure(hr);
          }
        } else {
          LogHelloInteropFailure(hr);
        }
      }
      if (FAILED(hr) || op.ptr == nullptr) {
        set_early(HelloVerifyStatus::kFailed);
        return;
      }

      ComPtr<IAsyncInfo> async_info;
      op.ptr->QueryInterface(IID_PPV_ARGS(&async_info.ptr));

      auto guard = std::make_shared<HelloComReleaseGuard>();
      guard->op = op.ptr;
      op.ptr = nullptr;
      guard->async_info = async_info.ptr;
      async_info.ptr = nullptr;

      bool cancelled_now = false;
      {
        std::lock_guard<std::mutex> lock(active_mutex_);
        if (::WaitForSingleObject(state->cancel_event, 0) == WAIT_OBJECT_0 ||
            (generation != nullptr &&
             generation->load(std::memory_order_acquire) != expected_generation)) {
          cancelled_now = true;
        } else {
          bool found = false;
          for (auto& entry : active_ops_) {
            if (entry.cancel_event == state->cancel_event) {
              if (guard->async_info != nullptr) {
                guard->async_info->AddRef();
                entry.async_info = guard->async_info;
              }
              found = true;
              break;
            }
          }
          if (!found) {
            cancelled_now = true;
          }
        }
      }
      if (cancelled_now) {
        if (guard->async_info != nullptr) {
          guard->async_info->Cancel();
        }
        set_early(HelloVerifyStatus::kCancelled);
        return;
      }

      {
        std::lock_guard<std::mutex> lock(state->com_mutex);
        state->com_guard = guard;
      }
      hr = guard->op->put_Completed(waiter);
      if (FAILED(hr)) {
        if (guard->async_info != nullptr) {
          guard->async_info->Cancel();
        }
        set_early(HelloVerifyStatus::kFailed);
        return;
      }
      state->attached_waiter.store(true, std::memory_order_release);
      state->started.store(true, std::memory_order_release);
    };

    if (post_to_ui_) {
      if (!post_to_ui_(std::move(start_task))) {
        start_signal.reset();
        unregister_active();
        return HelloVerifyStatus::kCancelled;
      }
      start_signal.reset();
      HANDLE wait_handles[2] = {state->started_event, state->cancel_event};
      const DWORD start_wait = ::WaitForMultipleObjects(2, wait_handles, FALSE, INFINITE);
      if (start_wait == WAIT_OBJECT_0 + 1) {
        unregister_active();
        return HelloVerifyStatus::kCancelled;
      }
      if (start_wait != WAIT_OBJECT_0) {
        unregister_active();
        return HelloVerifyStatus::kFailed;
      }
    } else {
      start_signal.reset();
      start_task();
    }

    if (state->has_early_status.load(std::memory_order_acquire)) {
      const HelloVerifyStatus early = state->early_status.load(std::memory_order_relaxed);
      unregister_active();
      return early;
    }
    if (!state->started.load(std::memory_order_acquire) ||
        !state->attached_waiter.load(std::memory_order_acquire)) {
      unregister_active();
      return HelloVerifyStatus::kCancelled;
    }

    bool cancelled = false;
    const bool completed = waiter->Wait(state->cancel_event, &cancelled);
    unregister_active();
    if (cancelled) {
      return HelloVerifyStatus::kCancelled;
    }
    if (!completed || !waiter->has_result() || FAILED(waiter->result_hr())) {
      return HelloVerifyStatus::kFailed;
    }
    const auto result = waiter->result();
    using ABI::Windows::Security::Credentials::UI::UserConsentVerificationResult;
    HelloVerifyStatus status = HelloVerifyStatus::kFailed;
    switch (result) {
      case UserConsentVerificationResult::UserConsentVerificationResult_Verified:
        status = HelloVerifyStatus::kVerified;
        break;
      case UserConsentVerificationResult::UserConsentVerificationResult_Canceled:
        status = HelloVerifyStatus::kCancelled;
        break;
      case UserConsentVerificationResult::UserConsentVerificationResult_DeviceNotPresent:
      case UserConsentVerificationResult::UserConsentVerificationResult_NotConfiguredForUser:
      case UserConsentVerificationResult::UserConsentVerificationResult_DisabledByPolicy:
      case UserConsentVerificationResult::UserConsentVerificationResult_DeviceBusy:
        status = HelloVerifyStatus::kUnavailable;
        break;
      case UserConsentVerificationResult::UserConsentVerificationResult_RetriesExhausted:
      default:
        status = HelloVerifyStatus::kFailed;
        break;
    }

    // Symmetrically re-assert foreground on the owner window after CredentialUIBroker
    // closes (verified, cancelled, or failed) so Windows does not drop Keeva behind
    // other windows, while skipping restore if the auth generation was invalidated.
    const bool generation_current =
        generation == nullptr ||
        generation->load(std::memory_order_acquire) == expected_generation;
    const HWND owner_to_restore = state->effective_owner.load(std::memory_order_acquire);
    if (generation_current && ShouldRestoreHelloOwner(owner_to_restore, status)) {
      auto restore = [owner_to_restore, generation, expected_generation, status]() {
        const bool still_current =
            generation == nullptr ||
            generation->load(std::memory_order_acquire) == expected_generation;
        if (still_current && ShouldRestoreHelloOwner(owner_to_restore, status)) {
          ForceWindowToForeground(owner_to_restore);
        }
      };
      if (post_to_ui_) {
        post_to_ui_(std::move(restore));
      } else {
        restore();
      }
    }
    return status;
  }

 private:
  struct ActiveVerify {
    HANDLE cancel_event = nullptr;
    IAsyncInfo* async_info = nullptr;
  };

  UiThreadPostFn post_to_ui_;
  OwnerHwndResolverFn resolve_owner_;
  std::mutex active_mutex_;
  std::vector<ActiveVerify> active_ops_;

  static bool ActivateVerifierStatics(
      ABI::Windows::Security::Credentials::UI::IUserConsentVerifierStatics** out) {
    HStringGuard class_name;
    const wchar_t* raw_name =
        RuntimeClass_Windows_Security_Credentials_UI_UserConsentVerifier;
    HRESULT hr = ::WindowsCreateString(
        raw_name, static_cast<UINT32>(std::wcslen(raw_name)), &class_name.handle);
    if (FAILED(hr) || class_name.handle == nullptr) {
      return false;
    }
    hr = ::RoGetActivationFactory(class_name.handle, IID_PPV_ARGS(out));
    return SUCCEEDED(hr) && *out != nullptr;
  }
};

FileResult<bool> MapHelloStatusToResult(HelloVerifyStatus status) {
  switch (status) {
    case HelloVerifyStatus::kVerified:
      return FileResult<bool>::Ok(true);
    case HelloVerifyStatus::kCancelled:
      return FileResult<bool>::Err("cancelled");
    case HelloVerifyStatus::kNotForeground:
      return FileResult<bool>::Err("notForeground");
    case HelloVerifyStatus::kUnavailable:
      return FileResult<bool>::Err("unavailable");
    case HelloVerifyStatus::kFailed:
      return FileResult<bool>::Err("failed");
  }
  return FileResult<bool>::Err("failed");
}

}  // namespace

HWND ResolveRootHelloOwner(HWND owner) {
  if (owner == nullptr || !::IsWindow(owner)) {
    return nullptr;
  }
  HWND root = ::GetAncestor(owner, GA_ROOT);
  return (root != nullptr && ::IsWindow(root)) ? root : owner;
}

bool IsForegroundWindowEligibleForHello(HWND root, HWND fg, DWORD current_pid) {
  if (root == nullptr) {
    return false;
  }
  if (fg == nullptr || fg == root || IsTaskbarShellWindow(fg)) {
    return true;
  }
  DWORD fg_pid = 0;
  ::GetWindowThreadProcessId(fg, &fg_pid);
  return fg_pid == current_pid;
}

bool CanPresentHelloPrompt(HWND root, HWND fg, DWORD current_pid) {
  if (root == nullptr || !::IsWindow(root) || !::IsWindowVisible(root) || ::IsIconic(root)) {
    return false;
  }
  return IsForegroundWindowEligibleForHello(root, fg, current_pid);
}

bool ShouldRestoreHelloOwner(HWND root, HelloVerifyStatus status) {
  if (status != HelloVerifyStatus::kVerified &&
      status != HelloVerifyStatus::kCancelled &&
      status != HelloVerifyStatus::kFailed) {
    return false;
  }
  return root != nullptr && ::IsWindow(root) && ::IsWindowVisible(root) && !::IsIconic(root);
}

std::unique_ptr<KeyWrappingBackend> CreateTpmKeyWrapper() {
  return std::make_unique<TpmCngKeyWrapper>();
}

std::unique_ptr<KeyWrappingBackend> CreateDpapiKeyWrapper() {
  return std::make_unique<DpapiKeyWrapper>();
}

std::unique_ptr<HelloVerifier> CreateWinRtHelloVerifier(
    UiThreadPostFn post_to_ui,
    OwnerHwndResolverFn resolve_owner) {
  return std::make_unique<WinRtHelloVerifier>(
      std::move(post_to_ui), std::move(resolve_owner));
}

WindowsSecureStore::WindowsSecureStore(
    std::wstring directory,
    std::unique_ptr<KeyWrappingBackend> wrapper,
    std::unique_ptr<HelloVerifier> hello,
    std::unique_ptr<KeyWrappingBackend> fallback_wrapper)
    : directory_(std::move(directory)),
      wrapper_(std::move(wrapper)),
      fallback_wrapper_(std::move(fallback_wrapper)),
      hello_(std::move(hello)) {}

std::shared_ptr<WindowsSecureStore> WindowsSecureStore::CreateDefault(
    UiThreadPostFn post_to_ui,
    OwnerHwndResolverFn resolve_owner) {
  return std::make_shared<WindowsSecureStore>(
      DefaultRecordDirectory(),
      CreateTpmKeyWrapper(),
      CreateWinRtHelloVerifier(std::move(post_to_ui), std::move(resolve_owner)),
      CreateDpapiKeyWrapper());
}

std::wstring WindowsSecureStore::RecordPathForAccount(std::string_view account) const {
  auto hashed = Sha256HexWide(account);
  if (!hashed.ok()) {
    return {};
  }
  return directory_ + L"\\" + *hashed.value + L".dek";
}

std::string WindowsSecureStore::BiometricCapability() {
  if (!wrapper_ || !hello_) {
    return "";
  }
  if (wrapper_->IsAvailable() && hello_->IsAvailable()) {
    return "windowsHello";
  }
  return "";
}

FileResult<bool> WindowsSecureStore::Put(
    HWND owner,
    std::string_view account,
    const std::vector<uint8_t>& bytes,
    std::string_view policy,
    std::string_view prompt,
    std::optional<uint64_t> expected_auth_generation) {
  if (!IsValidAccount(account)) {
    return FileResult<bool>::Err("invalidArgument");
  }
  if (bytes.size() != kDekBytes) {
    return FileResult<bool>::Err("invalidArgument");
  }
  uint8_t policy_byte = 0;
  if (policy == "biometricProtected") {
    policy_byte = kPolicyBiometricProtected;
  } else if (policy == "deviceUnlocked") {
    policy_byte = kPolicyDeviceUnlocked;
  } else {
    return FileResult<bool>::Err("unavailable");
  }

  const std::string trimmed_prompt = TrimAsciiAndSpace(prompt);
  if (policy_byte == kPolicyBiometricProtected && trimmed_prompt.empty()) {
    return FileResult<bool>::Err("invalidArgument");
  }
  const std::string wrap_context = BuildWrapContext(policy_byte, account);
  auto wrapped = FileResult<std::vector<uint8_t>>::Err("unavailable");
  uint8_t backend_tag = kBackendTpmCng;
  if (policy_byte == kPolicyBiometricProtected) {
    if (!wrapper_) {
      return FileResult<bool>::Err("unavailable");
    }
    auto avail = wrapper_->CheckAvailability();
    if (!avail.ok()) {
      return avail;
    }
    if (!hello_ || !hello_->IsAvailable()) {
      return FileResult<bool>::Err("unavailable");
    }
    auto wide_prompt = Utf16FromUtf8(trimmed_prompt);
    if (!wide_prompt.has_value()) {
      return FileResult<bool>::Err("invalidArgument");
    }
    const uint64_t expected_gen = expected_auth_generation.value_or(
        auth_generation_.load(std::memory_order_acquire));
    const std::atomic<uint64_t>* gen_ptr =
        expected_auth_generation.has_value() ? &auth_generation_ : nullptr;
    if (gen_ptr != nullptr &&
        gen_ptr->load(std::memory_order_acquire) != expected_gen) {
      return FileResult<bool>::Err("cancelled");
    }
    auto verified = MapHelloStatusToResult(
        hello_->Verify(owner, *wide_prompt, gen_ptr, expected_gen));
    if (!verified.ok()) {
      return verified;
    }
    wrapped = wrapper_->WrapKey(bytes, wrap_context);
    backend_tag = kBackendTpmCng;
  } else {
    auto primary = wrapper_ ? wrapper_->WrapKey(bytes, wrap_context)
                            : FileResult<std::vector<uint8_t>>::Err("unavailable");
    if (primary.ok()) {
      wrapped = std::move(primary);
      backend_tag = kBackendTpmCng;
    } else if (primary.error->code == "unavailable" && fallback_wrapper_) {
      auto fallback = fallback_wrapper_->WrapKey(bytes, wrap_context);
      if (fallback.ok()) {
        wrapped = std::move(fallback);
        backend_tag = kBackendDpapi;
      } else {
        if (!fallback.error->system.has_value() && primary.error->system.has_value()) {
          fallback.error->system = primary.error->system;
        }
        return FileResult<bool>::Err(fallback.error->code, fallback.error->system);
      }
    } else {
      return FileResult<bool>::Err(primary.error->code, primary.error->system);
    }
  }
  if (!wrapped.ok()) {
    return FileResult<bool>::Err(wrapped.error->code, wrapped.error->system);
  }
  if (wrapped.value->empty() || wrapped.value->size() > kMaxWrappedDekBytes) {
    return FileResult<bool>::Err("failed");
  }

  std::vector<uint8_t> record;
  ByteBufferWiper record_wiper{&record};
  if (backend_tag == kBackendTpmCng) {
    record.reserve(1 + 4 + wrapped.value->size() + 4 + account.size());
    record.push_back(policy_byte);
  } else {
    record.reserve(3 + 4 + wrapped.value->size() + 4 + account.size());
    record.push_back(kRecordFormatV2);
    record.push_back(policy_byte);
    record.push_back(backend_tag);
  }
  AppendU32Le(record, static_cast<uint32_t>(wrapped.value->size()));
  record.insert(record.end(), wrapped.value->begin(), wrapped.value->end());
  AppendU32Le(record, static_cast<uint32_t>(account.size()));
  record.insert(record.end(), account.begin(), account.end());

  const std::wstring target_path = RecordPathForAccount(account);
  if (target_path.empty()) {
    return FileResult<bool>::Err("failed");
  }
  std::lock_guard<std::mutex> lock(io_mutex_);
  return AtomicWriteBytes(directory_, target_path, record);
}

FileResult<std::vector<uint8_t>> WindowsSecureStore::Get(
    HWND owner,
    std::string_view account,
    std::string_view prompt,
    std::optional<uint64_t> expected_auth_generation,
    bool allow_background) {
  if (!IsValidAccount(account)) {
    return FileResult<std::vector<uint8_t>>::Err("invalidArgument");
  }
  const std::wstring target_path = RecordPathForAccount(account);
  if (target_path.empty()) {
    return FileResult<std::vector<uint8_t>>::Err("failed");
  }
  FileResult<std::vector<uint8_t>> raw_res = FileResult<std::vector<uint8_t>>::Err("failed");
  {
    std::lock_guard<std::mutex> lock(io_mutex_);
    raw_res = ReadRecordFile(target_path);
  }
  if (!raw_res.ok()) {
    return raw_res;
  }
  ByteBufferWiper raw_wiper{&*raw_res.value};
  const auto& raw = *raw_res.value;

  uint8_t policy_byte = 0;
  uint8_t backend_tag = kBackendTpmCng;
  std::vector<uint8_t> wrapped_dek;
  std::string record_account;
  if (!ParseDekRecord(raw, &policy_byte, &backend_tag, &wrapped_dek, &record_account) ||
      record_account != account) {
    return FileResult<std::vector<uint8_t>>::Err("failed");
  }

  if (policy_byte == kPolicyBiometricProtected) {
    const std::string trimmed_prompt = TrimAsciiAndSpace(prompt);
    if (trimmed_prompt.empty()) {
      return FileResult<std::vector<uint8_t>>::Err("unavailable");
    }
    if (!hello_) {
      return FileResult<std::vector<uint8_t>>::Err("unavailable");
    }
    auto wide_prompt = Utf16FromUtf8(trimmed_prompt);
    if (!wide_prompt.has_value()) {
      return FileResult<std::vector<uint8_t>>::Err("invalidArgument");
    }
    const uint64_t expected_gen = expected_auth_generation.value_or(
        auth_generation_.load(std::memory_order_acquire));
    const std::atomic<uint64_t>* gen_ptr =
        expected_auth_generation.has_value() ? &auth_generation_ : nullptr;
    if (gen_ptr != nullptr &&
        gen_ptr->load(std::memory_order_acquire) != expected_gen) {
      return FileResult<std::vector<uint8_t>>::Err("cancelled");
    }
    auto verified = MapHelloStatusToResult(
        hello_->Verify(owner, *wide_prompt, gen_ptr, expected_gen, allow_background));
    if (!verified.ok()) {
      return FileResult<std::vector<uint8_t>>::Err(verified.error->code, verified.error->system);
    }
  }

  const std::string wrap_context = BuildWrapContext(policy_byte, account);
  FileResult<std::vector<uint8_t>> dek = FileResult<std::vector<uint8_t>>::Err("failed");
  if (backend_tag == kBackendTpmCng) {
    if (!wrapper_) {
      return FileResult<std::vector<uint8_t>>::Err("unavailable");
    }
    dek = wrapper_->UnwrapKey(wrapped_dek, wrap_context);
  } else if (backend_tag == kBackendDpapi) {
    if (policy_byte != kPolicyDeviceUnlocked) {
      return FileResult<std::vector<uint8_t>>::Err("failed");
    }
    if (!fallback_wrapper_) {
      return FileResult<std::vector<uint8_t>>::Err("unavailable");
    }
    dek = fallback_wrapper_->UnwrapKey(wrapped_dek, wrap_context);
  } else {
    return FileResult<std::vector<uint8_t>>::Err("failed");
  }
  if (!dek.ok()) {
    return FileResult<std::vector<uint8_t>>::Err(dek.error->code, dek.error->system);
  }
  if (dek.value->size() != kDekBytes) {
    SecureWipe(*dek.value);
    return FileResult<std::vector<uint8_t>>::Err("failed");
  }
  return dek;
}

FileResult<bool> WindowsSecureStore::Delete(std::string_view account) {
  if (!IsValidAccount(account)) {
    return FileResult<bool>::Err("invalidArgument");
  }
  const std::wstring target_path = RecordPathForAccount(account);
  if (target_path.empty()) {
    return FileResult<bool>::Err("failed");
  }
  std::lock_guard<std::mutex> lock(io_mutex_);
  if (!::DeleteFileW(target_path.c_str())) {
    const DWORD err = ::GetLastError();
    if (err == ERROR_FILE_NOT_FOUND || err == ERROR_PATH_NOT_FOUND) {
      return FileResult<bool>::Ok(true);
    }
    return FileResult<bool>::Err("failed", Win32Error(err));
  }
  return FileResult<bool>::Ok(true);
}

uint64_t WindowsSecureStore::CurrentAuthGeneration() const {
  return auth_generation_.load(std::memory_order_acquire);
}

void WindowsSecureStore::CancelPendingAuth() {
  auth_generation_.fetch_add(1, std::memory_order_acq_rel);
  if (hello_) {
    hello_->CancelActive();
  }
}

FileResult<std::vector<std::string>> WindowsSecureStore::List() {
  std::lock_guard<std::mutex> lock(io_mutex_);
  const DWORD attrs = ::GetFileAttributesW(directory_.c_str());
  if (attrs == INVALID_FILE_ATTRIBUTES) {
    const DWORD err = ::GetLastError();
    if (err == ERROR_FILE_NOT_FOUND || err == ERROR_PATH_NOT_FOUND) {
      return FileResult<std::vector<std::string>>::Ok({});
    }
    return FileResult<std::vector<std::string>>::Err("failed", Win32Error(err));
  }
  if ((attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
    return FileResult<std::vector<std::string>>::Err("failed");
  }

  const std::wstring pattern = directory_ + L"\\*.dek";
  WIN32_FIND_DATAW find_data{};
  HANDLE raw_find = ::FindFirstFileW(pattern.c_str(), &find_data);
  if (raw_find == INVALID_HANDLE_VALUE) {
    const DWORD err = ::GetLastError();
    if (err == ERROR_FILE_NOT_FOUND) {
      return FileResult<std::vector<std::string>>::Ok({});
    }
    return FileResult<std::vector<std::string>>::Err("failed", Win32Error(err));
  }

  std::set<std::string> accounts;
  do {
    if ((find_data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0) {
      continue;
    }
    const std::wstring path = directory_ + L"\\" + find_data.cFileName;
    auto file_res = ReadRecordFile(path);
    if (!file_res.ok()) {
      LogCorruptRecord(find_data.cFileName, "read failed");
      continue;
    }
    ByteBufferWiper wiper{&*file_res.value};
    std::string account;
    if (ParseDekRecord(*file_res.value, nullptr, nullptr, nullptr, &account)) {
      accounts.insert(std::move(account));
    } else {
      LogCorruptRecord(find_data.cFileName, "invalid record");
    }
  } while (::FindNextFileW(raw_find, &find_data) != FALSE);
  ::FindClose(raw_find);

  return FileResult<std::vector<std::string>>::Ok(
      std::vector<std::string>(accounts.begin(), accounts.end()));
}

}  // namespace keeva::win
