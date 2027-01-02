#include <windows.h>
#include <commctrl.h>
#include <winioctl.h>

#include <chrono>
#include <condition_variable>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <type_traits>
#include <vector>

#include "../../../crates/keeva_facade/include/keeva_host.h"
#include "autotype_host.h"
#include "clipboard_store.h"
#include "file_store.h"
#include "rust_host.h"
#include "screen_capture.h"
#include "secure_store.h"
#include "single_instance.h"
#include "tray_icon.h"
#include "utils.h"
#include "web_auth.h"
#include "win32_window.h"
#include "resource.h"

namespace {

using keeva::win::ApplicationSupportDirectory;
using keeva::win::ApplicationSupportDirectoryForExecutable;
using keeva::win::AtomicReplaceFile;
using keeva::win::ClearClipboardIfToken;
using keeva::win::ClipboardClearStatus;
using keeva::win::DefaultRecordDirectoryForExecutable;
using keeva::win::DescribePathReference;
using keeva::win::DecodePathReference;
using keeva::win::DroppedFileHandles;
using keeva::win::EncodePathReference;
using keeva::win::IsPortableDirectory;
using keeva::win::IsSafeExternalUrl;
using keeva::win::OpenHttpOrHttpsUrl;
using keeva::win::ProcessClipboardImageBytes;
using keeva::win::ReadBoundedFile;
using keeva::win::SaveGrantStore;
using keeva::win::WriteClipboardText;
using keeva::win::WriteExclusiveNewFile;

int g_failures = 0;

void Check(bool condition, const char* expr, int line) {
  if (!condition) {
    std::fprintf(stderr, "FAIL line %d: %s\n", line, expr);
    ++g_failures;
  }
}

#define CHECK(expr) Check((expr), #expr, __LINE__)

struct TempDir {
  std::wstring path;

  TempDir() {
    wchar_t base[MAX_PATH]{};
    const DWORD len = ::GetTempPathW(MAX_PATH, base);
    CHECK(len > 0 && len < MAX_PATH);
    path = std::wstring(base) + L"keeva_win_test_" + std::to_wstring(::GetCurrentProcessId()) +
           L"_" + std::to_wstring(::GetTickCount64());
    CHECK(::CreateDirectoryW(path.c_str(), nullptr) != FALSE);
  }

  ~TempDir() { CleanupRecursive(path); }

  std::wstring Child(const std::wstring& name) const { return path + L"\\" + name; }

 private:
  static void CleanupRecursive(const std::wstring& dir) {
    WIN32_FIND_DATAW fd{};
    const std::wstring pattern = dir + L"\\*";
    HANDLE find = ::FindFirstFileW(pattern.c_str(), &fd);
    if (find != INVALID_HANDLE_VALUE) {
      do {
        if (std::wcscmp(fd.cFileName, L".") == 0 || std::wcscmp(fd.cFileName, L"..") == 0) {
          continue;
        }
        const std::wstring item = dir + L"\\" + fd.cFileName;
        if ((fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0) {
          if ((fd.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
            ::SetFileAttributesW(item.c_str(), FILE_ATTRIBUTE_NORMAL);
            ::RemoveDirectoryW(item.c_str());
          } else {
            CleanupRecursive(item);
          }
        } else {
          ::SetFileAttributesW(item.c_str(), FILE_ATTRIBUTE_NORMAL);
          ::DeleteFileW(item.c_str());
        }
      } while (::FindNextFileW(find, &fd));
      ::FindClose(find);
    }
    ::RemoveDirectoryW(dir.c_str());
  }
};

std::vector<uint8_t> Bytes(const char* s) {
  return std::vector<uint8_t>(s, s + std::strlen(s));
}

void WriteRawFile(const std::wstring& path, const std::vector<uint8_t>& bytes) {
  HANDLE h = ::CreateFileW(
      path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  CHECK(h != INVALID_HANDLE_VALUE);
  DWORD written = 0;
  CHECK(::WriteFile(h, bytes.data(), static_cast<DWORD>(bytes.size()), &written, nullptr) != FALSE);
  CHECK(written == bytes.size());
  ::CloseHandle(h);
}

std::vector<uint8_t> MakeTiny2x2Dib() {
  BITMAPINFOHEADER bih{};
  bih.biSize = sizeof(BITMAPINFOHEADER);
  bih.biWidth = 2;
  bih.biHeight = 2;
  bih.biPlanes = 1;
  bih.biBitCount = 24;
  bih.biCompression = BI_RGB;
  // 2 pixels * 3 bytes = 6 bytes, padded to 4-byte stride = 8 bytes per row * 2 rows = 16 bytes.
  std::vector<uint8_t> dib(sizeof(BITMAPINFOHEADER) + 16, 0x7F);
  std::memcpy(dib.data(), &bih, sizeof(bih));
  return dib;
}

bool EndsWithString(const std::string& value, const std::string& suffix) {
  return value.size() >= suffix.size() &&
         value.compare(value.size() - suffix.size(), suffix.size(), suffix) == 0;
}

bool EndsWithWString(const std::wstring& value, const std::wstring& suffix) {
  return value.size() >= suffix.size() &&
         value.compare(value.size() - suffix.size(), suffix.size(), suffix) == 0;
}

bool CreateDirectoryJunctionForTest(const std::wstring& junction_path,
                                      const std::wstring& target_path) {
  if (!::CreateDirectoryW(junction_path.c_str(), nullptr)) {
    return false;
  }
  const std::wstring substitute_name = L"\\??\\" + target_path;
  const std::wstring& print_name = target_path;
  const size_t sub_bytes = substitute_name.size() * sizeof(wchar_t);
  const size_t print_bytes = print_name.size() * sizeof(wchar_t);
  const size_t data_bytes = sub_bytes + sizeof(wchar_t) + print_bytes + sizeof(wchar_t);

  struct MountPointReparseBuffer {
    ULONG ReparseTag;
    USHORT ReparseDataLength;
    USHORT Reserved;
    USHORT SubstituteNameOffset;
    USHORT SubstituteNameLength;
    USHORT PrintNameOffset;
    USHORT PrintNameLength;
    WCHAR PathBuffer[1];
  };

  constexpr size_t kHeaderSize = offsetof(MountPointReparseBuffer, ReparseDataLength) +
                                 sizeof(USHORT) * 2;
  const size_t payload_offset = offsetof(MountPointReparseBuffer, PathBuffer);
  const size_t buffer_size = payload_offset + data_bytes;
  if (buffer_size > MAXIMUM_REPARSE_DATA_BUFFER_SIZE) {
    ::RemoveDirectoryW(junction_path.c_str());
    return false;
  }
  std::vector<uint8_t> raw(buffer_size, 0);
  auto* reparse = reinterpret_cast<MountPointReparseBuffer*>(raw.data());
  reparse->ReparseTag = IO_REPARSE_TAG_MOUNT_POINT;
  reparse->ReparseDataLength = static_cast<USHORT>(buffer_size - kHeaderSize);
  reparse->SubstituteNameOffset = 0;
  reparse->SubstituteNameLength = static_cast<USHORT>(sub_bytes);
  reparse->PrintNameOffset = static_cast<USHORT>(sub_bytes + sizeof(wchar_t));
  reparse->PrintNameLength = static_cast<USHORT>(print_bytes);
  std::memcpy(reparse->PathBuffer, substitute_name.data(), sub_bytes);
  std::memcpy(reinterpret_cast<uint8_t*>(reparse->PathBuffer) + reparse->PrintNameOffset,
              print_name.data(), print_bytes);

  HANDLE handle = ::CreateFileW(
      junction_path.c_str(),
      GENERIC_WRITE,
      FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
      nullptr,
      OPEN_EXISTING,
      FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT,
      nullptr);
  if (handle == INVALID_HANDLE_VALUE) {
    ::RemoveDirectoryW(junction_path.c_str());
    return false;
  }
  DWORD bytes_returned = 0;
  const BOOL ok = ::DeviceIoControl(
      handle,
      FSCTL_SET_REPARSE_POINT,
      raw.data(),
      static_cast<DWORD>(raw.size()),
      nullptr,
      0,
      &bytes_returned,
      nullptr);
  ::CloseHandle(handle);
  if (!ok) {
    ::RemoveDirectoryW(junction_path.c_str());
    return false;
  }
  return true;
}

void TestApplicationSupportDirectory() {
  auto dir = ApplicationSupportDirectory();
  CHECK(dir.ok() && !dir.value->empty());
  CHECK(EndsWithString(*dir.value, "\\Keeva"));
  auto wide = Utf16FromUtf8(*dir.value);
  CHECK(wide.has_value());
  const DWORD attrs = ::GetFileAttributesW(wide->c_str());
  CHECK(attrs != INVALID_FILE_ATTRIBUTES && (attrs & FILE_ATTRIBUTE_DIRECTORY) != 0);
}

void TestReferenceRoundtripAndInvalid() {
  const std::wstring sample = L"D:\\\u5408\u6210\u5e93\\keeva-\u6d4b\u8bd5.kdbx";
  auto enc = EncodePathReference(sample);
  CHECK(enc.ok());
  auto dec = DecodePathReference(*enc.value);
  CHECK(dec.ok() && *dec.value == sample);
  CHECK(!DecodePathReference("").ok());
  CHECK(!DecodePathReference("!!!not-base64!!!").ok());
}

void TestReadFileBoundsReadonlyAndDirectory(const TempDir& dir) {
  const std::wstring file = dir.Child(L"read-\u6d4b\u8bd5.kdbx");
  WriteRawFile(file, Bytes("hello-world"));
  auto desc = DescribePathReference(file);
  CHECK(desc.ok());
  CHECK(desc.value->writable == true);

  auto read_ok = ReadBoundedFile(desc.value->reference, 11);
  CHECK(read_ok.ok());
  CHECK(read_ok.value->bytes == Bytes("hello-world"));
  CHECK(read_ok.value->identity.has_value());
  CHECK(read_ok.value->identity->scope == "win32-file-id");
  CHECK(read_ok.value->writable == true);

  auto too_large = ReadBoundedFile(desc.value->reference, 10);
  CHECK(!too_large.ok() && too_large.error->code == "tooLarge");

  CHECK(::SetFileAttributesW(file.c_str(), FILE_ATTRIBUTE_READONLY) != FALSE);
  auto ro = ReadBoundedFile(desc.value->reference, 11);
  CHECK(ro.ok() && ro.value->writable == false);
  auto ro_replace = AtomicReplaceFile(desc.value->reference, Bytes("new"));
  CHECK(!ro_replace.ok() && ro_replace.error->code == "permissionDenied");
  CHECK(::SetFileAttributesW(file.c_str(), FILE_ATTRIBUTE_NORMAL) != FALSE);

  auto dir_ref = EncodePathReference(dir.path);
  CHECK(dir_ref.ok());
  auto dir_read = ReadBoundedFile(*dir_ref.value, 100);
  CHECK(!dir_read.ok() && dir_read.error->code == "permissionDenied");
}

void TestWriteNewFileAndAtomicReplace(const TempDir& dir) {
  SaveGrantStore grants;
  const std::wstring existing = dir.Child(L"existing.kdbx");
  WriteRawFile(existing, Bytes("old"));
  CHECK(!grants.CreateGrant(existing).ok());

  const std::wstring target = dir.Child(L"\u65b0\u5efa-\u5e93.kdbx");
  auto grant = grants.CreateGrant(target);
  CHECK(grant.ok());
  CHECK(grant.value->destination_identity.has_value());
  CHECK(::GetFileAttributesW(target.c_str()) == INVALID_FILE_ATTRIBUTES);

  auto created = WriteExclusiveNewFile(grants, grant.value->token, Bytes("initial"));
  CHECK(created.ok());
  CHECK(created.value->identity.has_value());
  CHECK(created.value->reference.writable == true);
  CHECK(!WriteExclusiveNewFile(grants, grant.value->token, Bytes("again")).ok());

  auto read1 = ReadBoundedFile(created.value->reference.reference, 64);
  CHECK(read1.ok() && read1.value->bytes == Bytes("initial"));

  auto replaced = AtomicReplaceFile(created.value->reference.reference, Bytes("updated-payload"));
  CHECK(replaced.ok());
  CHECK(replaced.value->value != read1.value->identity->value);

  auto read2 = ReadBoundedFile(created.value->reference.reference, 64);
  CHECK(read2.ok() && read2.value->bytes == Bytes("updated-payload"));
  CHECK(read2.value->identity->value == replaced.value->value);

  const std::wstring discarded_path = dir.Child(L"discarded.kdbx");
  auto discard_grant = grants.CreateGrant(discarded_path);
  CHECK(discard_grant.ok());
  grants.DiscardGrant(discard_grant.value->token);
  CHECK(!WriteExclusiveNewFile(grants, discard_grant.value->token, Bytes("x")).ok());
  CHECK(::GetFileAttributesW(discarded_path.c_str()) == INVALID_FILE_ATTRIBUTES);

  auto missing_ref = EncodePathReference(dir.Child(L"does-not-exist.kdbx"));
  CHECK(missing_ref.ok());
  auto missing_replace = AtomicReplaceFile(*missing_ref.value, Bytes("x"));
  CHECK(!missing_replace.ok() && missing_replace.error->code == "notFound");

  auto dir_ref = EncodePathReference(dir.path);
  CHECK(dir_ref.ok());
  auto dir_replace = AtomicReplaceFile(*dir_ref.value, Bytes("x"));
  CHECK(!dir_replace.ok() && dir_replace.error->code == "permissionDenied");
}

void TestDropHandlesAndUrlValidation(const TempDir& dir) {
  DroppedFileHandles drops;
  CHECK(!drops.RegisterDrop(dir.path).ok());

  const std::wstring dropped_file = dir.Child(L"dropped.kdbx");
  WriteRawFile(dropped_file, Bytes("drop"));
  auto h1 = drops.RegisterDrop(dropped_file);
  CHECK(h1.ok());
  auto taken = drops.TakeDrop(*h1.value);
  CHECK(taken.ok() && *taken.value == dropped_file);
  CHECK(!drops.TakeDrop(*h1.value).ok());

  auto h2 = drops.RegisterDrop(dropped_file);
  CHECK(h2.ok());
  drops.DiscardDrop(*h2.value);
  CHECK(!drops.TakeDrop(*h2.value).ok());

  CHECK(IsSafeExternalUrl("https://example.invalid/path"));
  CHECK(IsSafeExternalUrl("http://localhost:8080/"));
  CHECK(IsSafeExternalUrl("HTTP://EXAMPLE.INVALID/a?b=c#d"));
  CHECK(IsSafeExternalUrl("https://[::1]:443/path"));
  CHECK(IsSafeExternalUrl("https://example.invalid/@user?to=a@b"));
  CHECK(IsSafeExternalUrl("https://example.invalid:1/"));
  CHECK(IsSafeExternalUrl("https://example.invalid:65535/"));
  std::string max_len_url = "https://example.invalid/";
  max_len_url.append(16 * 1024 - 24, 'a');
  CHECK(max_len_url.size() == size_t{16 * 1024});
  CHECK(IsSafeExternalUrl(max_len_url));
  CHECK(!IsSafeExternalUrl(max_len_url + "a"));

  CHECK(!IsSafeExternalUrl(""));
  CHECK(!IsSafeExternalUrl("https://"));
  CHECK(!IsSafeExternalUrl("http://"));
  CHECK(!IsSafeExternalUrl("file:///C:/Windows/System32/calc.exe"));
  CHECK(!IsSafeExternalUrl("javascript:alert(1)"));
  CHECK(!IsSafeExternalUrl("data:text/html,hi"));
  CHECK(!IsSafeExternalUrl("ftp://example.invalid/"));
  CHECK(!IsSafeExternalUrl("https:///missing-host"));
  CHECK(!IsSafeExternalUrl("https://:8443/missing-host"));
  CHECK(!IsSafeExternalUrl("https://[]/missing-ipv6"));
  CHECK(!IsSafeExternalUrl("https://user@example.invalid/"));
  CHECK(!IsSafeExternalUrl("https://user:pass@example.invalid/"));
  CHECK(!IsSafeExternalUrl("https://ex ample.invalid/"));
  CHECK(!IsSafeExternalUrl("https://example.invalid\t/path"));
  CHECK(!IsSafeExternalUrl("https://example.invalid\n"));
  CHECK(!IsSafeExternalUrl("https://example.invalid\\other.invalid"));
  CHECK(!IsSafeExternalUrl("https://example.invalid/a\\b"));
  CHECK(!IsSafeExternalUrl("https://example.invalid:0/"));
  CHECK(!IsSafeExternalUrl("https://example.invalid:00/"));
  CHECK(!IsSafeExternalUrl("https://example.invalid:65536/"));
  CHECK(!IsSafeExternalUrl("https://example.invalid:1:2/"));
  CHECK(!IsSafeExternalUrl("https://[::1]:0/"));
  CHECK(!IsSafeExternalUrl("https://[::1]:65536/"));
  CHECK(!IsSafeExternalUrl("https://[::1]extra/"));
  CHECK(!IsSafeExternalUrl("https://example.invalid:abc/"));
  std::string url_with_nul = "https://example.invalid/";
  url_with_nul.push_back('\0');
  url_with_nul.append("path");
  CHECK(!IsSafeExternalUrl(url_with_nul));
  std::string oversized_url = "https://example.invalid/";
  oversized_url.append(16 * 1024, 'a');
  CHECK(!IsSafeExternalUrl(oversized_url));

  CHECK(!OpenHttpOrHttpsUrl(""));
  CHECK(!OpenHttpOrHttpsUrl("file:///C:/Windows/System32/calc.exe"));
  CHECK(!OpenHttpOrHttpsUrl("javascript:alert(1)"));
  CHECK(!OpenHttpOrHttpsUrl("https://example.com\n"));
  CHECK(!OpenHttpOrHttpsUrl("https://user@example.invalid/"));
  CHECK(!OpenHttpOrHttpsUrl("https://user:pass@example.invalid/"));
  CHECK(!OpenHttpOrHttpsUrl("https://example.invalid:0/"));
  CHECK(!OpenHttpOrHttpsUrl("https://example.invalid:65536/"));
  CHECK(!OpenHttpOrHttpsUrl("https://example.invalid\\other.invalid"));
  CHECK(!OpenHttpOrHttpsUrl(oversized_url));
  CHECK(!OpenHttpOrHttpsUrl(url_with_nul));
}

void TestClipboardTextAndImages() {
  HWND clip_hwnd = ::CreateWindowExW(
      0, L"STATIC", L"", 0, 0, 0, 0, 0, HWND_MESSAGE, nullptr, nullptr, nullptr);
  CHECK(clip_hwnd != nullptr);

  auto tok1 = WriteClipboardText(clip_hwnd, "synthetic-secret-1", true);
  CHECK(tok1.ok());
  const UINT exclude_fmt = ::RegisterClipboardFormatW(L"ExcludeClipboardContentFromMonitorProcessing");
  const UINT history_fmt = ::RegisterClipboardFormatW(L"CanIncludeInClipboardHistory");
  const UINT cloud_fmt = ::RegisterClipboardFormatW(L"CanUploadToCloudClipboard");
  CHECK(exclude_fmt != 0 && ::IsClipboardFormatAvailable(exclude_fmt) != FALSE);
  CHECK(history_fmt != 0 && ::IsClipboardFormatAvailable(history_fmt) != FALSE);
  CHECK(cloud_fmt != 0 && ::IsClipboardFormatAvailable(cloud_fmt) != FALSE);

  auto tok2 = WriteClipboardText(clip_hwnd, "synthetic-secret-2", false);
  CHECK(tok2.ok() && *tok2.value != *tok1.value);
  CHECK(ClearClipboardIfToken(clip_hwnd, *tok1.value).status == ClipboardClearStatus::kOwnerChanged);
  const auto clear2 = ClearClipboardIfToken(clip_hwnd, *tok2.value);
  CHECK(clear2.status == ClipboardClearStatus::kCleared);
  CHECK(ClearClipboardIfToken(clip_hwnd, *tok2.value).status == ClipboardClearStatus::kOwnerChanged);
  CHECK(ClearClipboardIfToken(clip_hwnd, "not-a-number").status == ClipboardClearStatus::kFailed);
  if (clip_hwnd != nullptr) {
    ::DestroyWindow(clip_hwnd);
  }

  auto empty = ProcessClipboardImageBytes(std::nullopt, std::nullopt, 2048, 4096);
  CHECK(!empty.ok() && empty.error->code == "empty");

  auto dib = MakeTiny2x2Dib();
  auto png = ProcessClipboardImageBytes(std::nullopt, dib, 16, 4096);
  CHECK(png.ok() && png.value->size() >= 8 && (*png.value)[0] == 137 && (*png.value)[1] == 80);

  auto edge_limit = ProcessClipboardImageBytes(png.value, std::nullopt, 1, 4096);
  CHECK(!edge_limit.ok() && edge_limit.error->code == "tooLarge");

  auto byte_limit = ProcessClipboardImageBytes(png.value, std::nullopt, 16, 4);
  CHECK(!byte_limit.ok() && byte_limit.error->code == "tooLarge");

  auto bad_png = ProcessClipboardImageBytes(Bytes("not-a-png"), std::nullopt, 16, 4096);
  CHECK(!bad_png.ok() && bad_png.error->code == "failed");
}

void TestSingleInstanceGuard() {
  using keeva::win::ActivateExistingInstanceMessage;
  using keeva::win::SingleInstanceGuard;

  CHECK(ActivateExistingInstanceMessage() != 0);
  const std::wstring mutex_name =
      L"Local\\Keeva.Test.SingleInstance." + std::to_wstring(::GetCurrentProcessId());
  SingleInstanceGuard g1;
  SingleInstanceGuard g2;
  CHECK(g1.Acquire(mutex_name.c_str()));
  CHECK(!g2.Acquire(mutex_name.c_str()));
  g1.Release();
  CHECK(g2.Acquire(mutex_name.c_str()));
}

void TestIconResourceFrames(const char* path, const std::vector<int>& expected_sizes) {
  FILE* input = nullptr;
  CHECK(::fopen_s(&input, path, "rb") == 0);
  if (input == nullptr) {
    return;
  }
  std::fseek(input, 0, SEEK_END);
  const long length = std::ftell(input);
  std::rewind(input);
  std::vector<uint8_t> bytes(static_cast<size_t>(length));
  CHECK(std::fread(bytes.data(), 1, bytes.size(), input) == bytes.size());
  std::fclose(input);
  const auto u16 = [&bytes](size_t offset) {
    return static_cast<uint16_t>(bytes[offset] | bytes[offset + 1] << 8);
  };
  const auto u32 = [&bytes](size_t offset) {
    return static_cast<uint32_t>(bytes[offset]) |
           static_cast<uint32_t>(bytes[offset + 1]) << 8 |
           static_cast<uint32_t>(bytes[offset + 2]) << 16 |
           static_cast<uint32_t>(bytes[offset + 3]) << 24;
  };
  CHECK(bytes.size() >= 6 + expected_sizes.size() * 16);
  CHECK(u16(0) == 0 && u16(2) == 1);
  CHECK(u16(4) == expected_sizes.size());
  for (size_t i = 0; i < expected_sizes.size(); ++i) {
    const size_t entry = 6 + i * 16;
    const int size = expected_sizes[i];
    CHECK(bytes[entry] == (size == 256 ? 0 : size));
    CHECK(bytes[entry + 1] == bytes[entry]);
    CHECK(u16(entry + 4) == 1 && u16(entry + 6) == 32);
    const size_t frame_size = u32(entry + 8);
    const size_t offset = u32(entry + 12);
    CHECK(offset + frame_size <= bytes.size());
    if (offset + frame_size > bytes.size()) {
      continue;
    }
    if (size == 256) {
      const uint8_t signature[] = {137, 80, 78, 71, 13, 10, 26, 10};
      CHECK(std::memcmp(bytes.data() + offset, signature, sizeof(signature)) == 0);
    } else {
      const size_t stride = (size + 31) / 32 * 4;
      const size_t mask_offset = offset + 40 + size * size * 4;
      CHECK(u32(offset) == 40);
      CHECK(u32(offset + 4) == static_cast<uint32_t>(size));
      CHECK(u32(offset + 8) == static_cast<uint32_t>(size * 2));
      CHECK(u16(offset + 12) == 1 && u16(offset + 14) == 32);
      CHECK(u32(offset + 16) == BI_RGB);
      CHECK(frame_size == 40 + size * size * 4 + stride * size);
      bool has_visible = false;
      bool has_transparent = false;
      for (int y = 0; y < size; ++y) {
        for (int x = 0; x < size; ++x) {
          const uint8_t alpha = bytes[offset + 40 + (y * size + x) * 4 + 3];
          const bool mask = (bytes[mask_offset + y * stride + x / 8] & (0x80 >> (x % 8))) != 0;
          CHECK(mask == (alpha == 0));
          has_visible |= alpha != 0;
          has_transparent |= alpha == 0;
        }
      }
      CHECK(has_visible && has_transparent);
    }
    auto wide_path = ::Utf16FromUtf8(path);
    CHECK(wide_path.has_value());
    HICON loaded = static_cast<HICON>(::LoadImageW(
        nullptr, wide_path->c_str(), IMAGE_ICON, size, size, LR_LOADFROMFILE));
    CHECK(loaded != nullptr);
    if (loaded != nullptr) {
      ICONINFO info{};
      CHECK(::GetIconInfo(loaded, &info));
      BITMAP bitmap{};
      CHECK(::GetObjectW(info.hbmColor, sizeof(bitmap), &bitmap) == sizeof(bitmap));
      CHECK(bitmap.bmWidth == size && bitmap.bmHeight == size);
      ::DeleteObject(info.hbmColor);
      ::DeleteObject(info.hbmMask);
      ::DestroyIcon(loaded);
    }
  }
}

void TestWindowMinimizedSizingAndIcons() {
  class HostWindow : public Win32Window {
   public:
    int dpi_changes = 0;
    LRESULT Dispatch(UINT message, WPARAM wparam, LPARAM lparam) {
      return MessageHandler(GetHandle(), message, wparam, lparam);
    }
   protected:
    void OnDpiChanged() override { ++dpi_changes; }
  };
  HostWindow window;
  CHECK(window.Create(L"Synthetic host", {0, 0}, {400, 300}));
  if (window.GetHandle() == nullptr) {
    return;
  }
  CHECK(!window.IsVisible());
  CHECK(::SendMessageW(window.GetHandle(), WM_GETICON, ICON_BIG, 0) != 0);
  CHECK(::SendMessageW(window.GetHandle(), WM_GETICON, ICON_SMALL, 0) != 0);
  const LPARAM default_icon = reinterpret_cast<LPARAM>(::LoadIconW(nullptr, IDI_APPLICATION));
  CHECK(::SendMessageW(window.GetHandle(), WM_GETICON, ICON_BIG, 0) != default_icon);
  CHECK(::SendMessageW(window.GetHandle(), WM_GETICON, ICON_SMALL, 0) != default_icon);
  WNDCLASSEXW registered{};
  registered.cbSize = sizeof(registered);
  CHECK(::GetClassInfoExW(::GetModuleHandleW(nullptr),
                         keeva::win::kMainWindowClassName, &registered));
  CHECK(registered.hIcon != nullptr);
  CHECK(registered.hIconSm != nullptr);
  HWND child = ::CreateWindowExW(0, L"STATIC", L"", WS_CHILD, 0, 0, 120, 90,
                                window.GetHandle(), nullptr, ::GetModuleHandleW(nullptr), nullptr);
  CHECK(child != nullptr);
  window.SetChildContent(child);
  ::MoveWindow(child, 0, 0, 120, 90, FALSE);
  RECT before{};
  ::GetWindowRect(child, &before);
  CHECK(window.Dispatch(WM_SIZE, SIZE_MINIMIZED, 0) == 0);
  RECT after{};
  ::GetWindowRect(child, &after);
  CHECK(::EqualRect(&before, &after));
  RECT suggested{};
  ::GetWindowRect(window.GetHandle(), &suggested);
  const HICON old_icon = reinterpret_cast<HICON>(
      ::SendMessageW(window.GetHandle(), WM_GETICON, ICON_BIG, 0));
  window.Dispatch(WM_DPICHANGED, MAKELONG(96, 96), reinterpret_cast<LPARAM>(&suggested));
  CHECK(window.dpi_changes == 1);
  CHECK(::SendMessageW(window.GetHandle(), WM_GETICON, ICON_BIG, 0) != 0);
  ICONINFO released{};
  CHECK(!::GetIconInfo(old_icon, &released));
  const LONG_PTR style = ::GetWindowLongPtrW(window.GetHandle(), GWL_STYLE);
  ::SetWindowLongPtrW(window.GetHandle(), GWL_STYLE, style | WS_MINIMIZE);
  CHECK(::IsIconic(window.GetHandle()));
  NCCALCSIZE_PARAMS actual{};
  actual.rgrc[0] = suggested;
  NCCALCSIZE_PARAMS expected = actual;
  const LRESULT expected_result = ::DefWindowProcW(
      window.GetHandle(), WM_NCCALCSIZE, TRUE, reinterpret_cast<LPARAM>(&expected));
  const LRESULT actual_result = window.Dispatch(
      WM_NCCALCSIZE, TRUE, reinterpret_cast<LPARAM>(&actual));
  CHECK(actual_result == expected_result);
  CHECK(::EqualRect(&actual.rgrc[0], &expected.rgrc[0]));
  ::SetWindowLongPtrW(window.GetHandle(), GWL_STYLE, style);
  CHECK(!window.IsVisible());
  window.Destroy();
  CHECK(window.GetHandle() == nullptr);
  CHECK(!::IsWindow(child));
}

void TestWindowReentrantChildDestroyDuringOnDestroy() {
  class HostWindow : public Win32Window {
   public:
    int reentrant_messages = 0;

    void OwnChild(HWND child) {
      child_.reset(child);
      SetChildContent(child);
    }

   protected:
    void OnDestroy() override {
      destroying_ = true;
      RECT before{};
      CHECK(::GetWindowRect(child_.get(), &before));
      ::SendMessageW(GetHandle(), WM_SIZE, SIZE_RESTORED, 0);
      RECT after{};
      CHECK(::GetWindowRect(child_.get(), &after));
      CHECK(::EqualRect(&before, &after));
      child_.reset();
      destroying_ = false;
    }

    LRESULT MessageHandler(HWND hwnd, UINT message, WPARAM wparam,
                           LPARAM lparam) noexcept override {
      if (destroying_ && message == WM_PARENTNOTIFY && LOWORD(wparam) == WM_DESTROY) {
        ++reentrant_messages;
        CHECK(child_ == nullptr);
      }
      return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
    }

   private:
    struct ChildDeleter {
      void operator()(HWND child) const noexcept {
        CHECK(::DestroyWindow(child));
      }
    };
    std::unique_ptr<std::remove_pointer_t<HWND>, ChildDeleter> child_;
    bool destroying_ = false;
  };

  HostWindow window;
  CHECK(window.Create(L"Synthetic reentrant host", {0, 0}, {400, 300}));
  if (window.GetHandle() == nullptr) {
    return;
  }
  HWND child = ::CreateWindowExW(0, L"STATIC", L"", WS_CHILD, 0, 0, 120, 90,
                                window.GetHandle(), nullptr, ::GetModuleHandleW(nullptr), nullptr);
  CHECK(child != nullptr);
  if (child == nullptr) {
    window.Destroy();
    return;
  }
  window.OwnChild(child);
  CHECK(::MoveWindow(child, 0, 0, 120, 90, FALSE));
  CHECK(!window.IsVisible());
  window.Destroy();
  CHECK(window.reentrant_messages > 0);
  CHECK(window.GetHandle() == nullptr);
  CHECK(!::IsWindow(child));
}

void TestWindowActivatePreservesMaximizedAndClearsTopmost() {
  Win32Window window;
  CHECK(window.Create(L"Synthetic activate test", {40, 40}, {480, 320}));
  HWND hwnd = window.GetHandle();
  CHECK(hwnd != nullptr);
  if (hwnd == nullptr) {
    return;
  }

  // Hidden -> ActivateWindow makes it visible without leaving WS_EX_TOPMOST set.
  CHECK(!window.IsVisible());
  window.ActivateWindow();
  CHECK(window.IsVisible());
  CHECK(!window.IsMinimized());
  CHECK((::GetWindowLongPtrW(hwnd, GWL_EXSTYLE) & WS_EX_TOPMOST) == 0);

  // Maximized -> ActivateWindow must keep maximized geometry instead of SW_SHOWNORMAL.
  ::ShowWindow(hwnd, SW_MAXIMIZE);
  CHECK(::IsZoomed(hwnd) != FALSE);
  window.ActivateWindow();
  CHECK(::IsZoomed(hwnd) != FALSE);
  CHECK((::GetWindowLongPtrW(hwnd, GWL_EXSTYLE) & WS_EX_TOPMOST) == 0);

  // Hide while maximized -> ActivateWindow restores visibility and keeps maximized state.
  window.HideWindow();
  CHECK(!window.IsVisible());
  window.ActivateWindow();
  CHECK(window.IsVisible());
  CHECK(::IsZoomed(hwnd) != FALSE);
  CHECK((::GetWindowLongPtrW(hwnd, GWL_EXSTYLE) & WS_EX_TOPMOST) == 0);

  // Minimized -> ActivateWindow restores from iconic state.
  ::ShowWindow(hwnd, SW_MINIMIZE);
  CHECK(window.IsMinimized());
  window.ActivateWindow();
  CHECK(!window.IsMinimized());
  CHECK(window.IsVisible());
  CHECK((::GetWindowLongPtrW(hwnd, GWL_EXSTYLE) & WS_EX_TOPMOST) == 0);

  window.Destroy();
}

void TestWindowInactiveActivateDoesNotFocusChild() {
  struct FocusCounter {
    int set_focus_count = 0;
    static LRESULT CALLBACK SubclassProc(
        HWND hwnd, UINT msg, WPARAM wparam, LPARAM lparam,
        UINT_PTR subclass_id, DWORD_PTR ref_data) noexcept {
      auto* self = reinterpret_cast<FocusCounter*>(ref_data);
      if (msg == WM_SETFOCUS && self != nullptr) {
        ++self->set_focus_count;
      } else if (msg == WM_NCDESTROY) {
        ::RemoveWindowSubclass(hwnd, SubclassProc, subclass_id);
      }
      return ::DefSubclassProc(hwnd, msg, wparam, lparam);
    }
  };

  Win32Window window;
  CHECK(window.Create(L"Synthetic focus guard test", {60, 60}, {420, 280}));
  HWND hwnd = window.GetHandle();
  CHECK(hwnd != nullptr);
  if (hwnd == nullptr) {
    return;
  }
  HWND child = ::CreateWindowExW(
      0, L"STATIC", L"", WS_CHILD | WS_VISIBLE, 0, 0, 420, 280,
      hwnd, nullptr, ::GetModuleHandleW(nullptr), nullptr);
  CHECK(child != nullptr);
  if (child == nullptr) {
    window.Destroy();
    return;
  }

  FocusCounter counter;
  window.SetChildContent(child);
  CHECK(::SetWindowSubclass(
            child, FocusCounter::SubclassProc, 99,
            reinterpret_cast<DWORD_PTR>(&counter)) != FALSE);

  window.ActivateWindow();
  // Move focus to the parent first so any SetFocus(child) emits WM_SETFOCUS.
  ::SetFocus(hwnd);
  counter.set_focus_count = 0;

  // Deactivating must NOT steal focus back to child_content_.
  ::SendMessageW(hwnd, WM_ACTIVATE, MAKEWPARAM(WA_INACTIVE, FALSE), 0);
  CHECK(counter.set_focus_count == 0);

  // Activating while minimized (HIWORD != 0) must NOT focus child_content_.
  ::SendMessageW(hwnd, WM_ACTIVATE, MAKEWPARAM(WA_ACTIVE, TRUE), 0);
  CHECK(counter.set_focus_count == 0);

  // Active non-minimized WM_ACTIVATE restores focus to child_content_ when foreground.
  if (::GetForegroundWindow() == hwnd) {
    ::SendMessageW(hwnd, WM_ACTIVATE, MAKEWPARAM(WA_ACTIVE, FALSE), 0);
    CHECK(counter.set_focus_count > 0);
  }

  window.Destroy();
}

void TestTrayIconPresentation() {
  using keeva::win::EscapeMenuAmpersands;
  using keeva::win::FormatTrayTooltip;
  using keeva::win::TrayAction;
  using keeva::win::TrayItemPresentation;

  TrayItemPresentation valid{
      "Keeva - Demo",
      {
          TrayAction{"show", "Show", true, "ref-show"},
          TrayAction{"lock", "Lock", false, ""},
      },
  };
  valid.primary_reference = "opaque-primary";
  valid.actions[0].separator_before = true;
  valid.actions.push_back(TrayAction{"quit", "Quit", true, "ref-quit", true});
  CHECK(valid.IsValid());
  HMENU menu = keeva::win::CreateTrayPopupMenu(valid);
  CHECK(menu != nullptr);
  if (menu != nullptr) {
    CHECK(::GetMenuItemCount(menu) == 6);
    CHECK((::GetMenuState(menu, 1, MF_BYPOSITION) & MF_SEPARATOR) != 0);
    CHECK((::GetMenuState(menu, 2, MF_BYPOSITION) & MF_SEPARATOR) == 0);
    CHECK((::GetMenuState(menu, 4, MF_BYPOSITION) & MF_SEPARATOR) != 0);
    ::DestroyMenu(menu);
  }
  HMENU headerless = keeva::win::CreateTrayPopupMenu(
      TrayItemPresentation{"", {TrayAction{"one", "One", true, "opaque", true}}, ""});
  CHECK(headerless != nullptr);
  if (headerless != nullptr) {
    CHECK(::GetMenuItemCount(headerless) == 1);
    CHECK((::GetMenuState(headerless, 0, MF_BYPOSITION) & MF_SEPARATOR) == 0);
    ::DestroyMenu(headerless);
  }
  CHECK(valid.EnabledReferenceForIndex(0) == std::optional<std::string>("ref-show"));
  CHECK(!valid.EnabledReferenceForIndex(1).has_value());
  CHECK(!valid.EnabledReferenceForIndex(9).has_value());

  TrayItemPresentation invalid{
      "Keeva",
      {TrayAction{"broken", "Broken", true, ""}},
  };
  CHECK(!invalid.IsValid());

  CHECK(EscapeMenuAmpersands(L"Lock & Quit && More") == L"Lock && Quit &&&& More");
  CHECK(FormatTrayTooltip(L"") == L"Keeva");
  const std::wstring long_header(200, L'A');
  CHECK(FormatTrayTooltip(long_header).size() == 127);

  const auto icon_path = ::Utf16FromUtf8(KEEVA_WINDOWS_APP_ICON_PATH);
  CHECK(icon_path.has_value());
  HICON loaded_ico = static_cast<HICON>(::LoadImageW(
      nullptr, icon_path->c_str(), IMAGE_ICON,
      ::GetSystemMetrics(SM_CXSMICON), ::GetSystemMetrics(SM_CYSMICON), LR_LOADFROMFILE));
  CHECK(loaded_ico != nullptr);
  if (loaded_ico != nullptr) {
    ::DestroyIcon(loaded_ico);
  }

  HWND tray_hwnd = ::CreateWindowExW(
      0, L"STATIC", L"KeevaTrayTest", 0, 0, 0, 0, 0,
      nullptr, nullptr, ::GetModuleHandleW(nullptr), nullptr);
  CHECK(tray_hwnd != nullptr);
  if (tray_hwnd != nullptr) {
    keeva::win::TrayIconController tray;
    std::vector<std::string> selected;
    const auto on_select = [&selected](const std::string& reference) { selected.push_back(reference); };
    tray.Attach(tray_hwnd, WM_APP + 42, on_select, []() { return false; });
    CHECK(keeva::win::DispatchTrayPrimary(valid, WM_LBUTTONUP, false, on_select));
    CHECK(keeva::win::DispatchTrayPrimary(valid, WM_LBUTTONDBLCLK, false, on_select));
    CHECK(selected == std::vector<std::string>({"opaque-primary", "opaque-primary"}));
    CHECK(keeva::win::DispatchTrayPrimary(valid, WM_LBUTTONUP, true, on_select));
    CHECK(!keeva::win::DispatchTrayPrimary(valid, WM_RBUTTONUP, false, on_select));
    CHECK(!keeva::win::DispatchTrayPrimary(valid, WM_CONTEXTMENU, false, on_select));
    CHECK(selected.size() == 2);
    valid.primary_reference.clear();
    CHECK(keeva::win::DispatchTrayPrimary(valid, WM_LBUTTONUP, false, on_select));
    CHECK(selected.size() == 2);
    CHECK(!tray.SetPresentation(invalid));
    tray.OnDpiChanged();
    CHECK(tray.SetPresentation(std::nullopt));
    tray.HandleTrayMessage(WM_LBUTTONUP);
    CHECK(selected.size() == 2);
    tray.Remove();
    ::DestroyWindow(tray_hwnd);
  }
}

uint32_t ReadBigEndianU32(const std::vector<uint8_t>& bytes, size_t offset) {
  return (static_cast<uint32_t>(bytes[offset]) << 24) |
         (static_cast<uint32_t>(bytes[offset + 1]) << 16) |
         (static_cast<uint32_t>(bytes[offset + 2]) << 8) |
         static_cast<uint32_t>(bytes[offset + 3]);
}

void TestScreenCaptureEncoderAndDisplaySelection() {
  using keeva::win::ComputeBoundedDimensions;
  using keeva::win::DisplayMonitorInfo;
  using keeva::win::EncodeBoundedGrayscalePng;
  using keeva::win::SelectCaptureDisplay;

  CHECK(ComputeBoundedDimensions(800, 600, 1024) == std::make_pair(800, 600));
  CHECK(ComputeBoundedDimensions(3840, 2160, 1920) == std::make_pair(1920, 1080));
  CHECK(ComputeBoundedDimensions(1080, 2400, 1200) == std::make_pair(540, 1200));
  CHECK(ComputeBoundedDimensions(10000, 1, 100) == std::make_pair(100, 1));
  CHECK(!ComputeBoundedDimensions(0, 100, 100).has_value());
  CHECK(!ComputeBoundedDimensions(100, 100, 0).has_value());

  const HMONITOR mon1 = reinterpret_cast<HMONITOR>(static_cast<uintptr_t>(0x101));
  const HMONITOR mon2 = reinterpret_cast<HMONITOR>(static_cast<uintptr_t>(0x202));
  const std::vector<DisplayMonitorInfo> monitors{
      DisplayMonitorInfo{1, mon1, RECT{0, 0, 1920, 1080}, false},
      DisplayMonitorInfo{2, mon2, RECT{1920, 0, 3840, 1080}, true},
  };
  const auto explicit_hit = SelectCaptureDisplay(monitors, 1, mon2);
  CHECK(explicit_hit.has_value() && explicit_hit->id == 1);
  CHECK(!SelectCaptureDisplay(monitors, 99, mon2).has_value());
  const auto preferred_hit = SelectCaptureDisplay(monitors, std::nullopt, mon1);
  CHECK(preferred_hit.has_value() && preferred_hit->id == 1);
  const auto primary_hit = SelectCaptureDisplay(monitors, std::nullopt, nullptr);
  CHECK(primary_hit.has_value() && primary_hit->id == 2);
  CHECK(!SelectCaptureDisplay({}, std::nullopt, nullptr).has_value());

  constexpr int kWidth = 64;
  constexpr int kHeight = 32;
  std::vector<uint8_t> bgra(static_cast<size_t>(kWidth * kHeight * 4), 0);
  for (int y = 0; y < kHeight; ++y) {
    for (int x = 0; x < kWidth; ++x) {
      const size_t idx = static_cast<size_t>((y * kWidth + x) * 4);
      bgra[idx + 0] = static_cast<uint8_t>((x * 4) & 0xFF);
      bgra[idx + 1] = static_cast<uint8_t>((y * 8) & 0xFF);
      bgra[idx + 2] = static_cast<uint8_t>(((x + y) * 3) & 0xFF);
      bgra[idx + 3] = 255;
    }
  }

  const auto encoded = EncodeBoundedGrayscalePng(
      bgra.data(), kWidth, kHeight, kWidth * 4, 32, 65536);
  CHECK(encoded.ok());
  const auto& png = *encoded.value;
  CHECK(png.size() >= 26);
  CHECK(png[0] == 137 && png[1] == 80 && png[2] == 78 && png[3] == 71);
  CHECK(png[4] == 13 && png[5] == 10 && png[6] == 26 && png[7] == 10);
  CHECK(ReadBigEndianU32(png, 16) == 32);
  CHECK(ReadBigEndianU32(png, 20) == 16);
  CHECK(png[24] == 8);
  CHECK(png[25] == 0);

  const auto too_small = EncodeBoundedGrayscalePng(
      bgra.data(), kWidth, kHeight, kWidth * 4, 32, 16);
  CHECK(!too_small.ok() && too_small.error->code == "tooLarge");

  const auto bad_edge = EncodeBoundedGrayscalePng(
      bgra.data(), kWidth, kHeight, kWidth * 4, 0, 65536);
  CHECK(!bad_edge.ok() && bad_edge.error->code == "failed");

  const auto bad_ptr = EncodeBoundedGrayscalePng(
      nullptr, kWidth, kHeight, kWidth * 4, 32, 65536);
  CHECK(!bad_ptr.ok() && bad_ptr.error->code == "failed");
}

void TestWebAuthValidationAndLifecycle() {
  using keeva::win::ExtractCallbackUriFromArgs;
  using keeva::win::FilterOutCallbackUriArgs;
  using keeva::win::IsValidCustomCallbackScheme;
  using keeva::win::IsValidHttpsAuthUrl;
  using keeva::win::kCopyDataWebAuthCallbackMagic;
  using keeva::win::ParseWebAuthCopyData;
  using keeva::win::WebAuthController;
  using keeva::win::WebAuthOutcome;

  CHECK(IsValidCustomCallbackScheme("keeva"));
  CHECK(IsValidCustomCallbackScheme("keeva-auth+1.0"));
  CHECK(!IsValidCustomCallbackScheme(""));
  CHECK(!IsValidCustomCallbackScheme("1scheme"));
  CHECK(!IsValidCustomCallbackScheme("https"));
  CHECK(!IsValidCustomCallbackScheme("HTTP"));
  CHECK(!IsValidCustomCallbackScheme("javascript"));

  CHECK(IsValidHttpsAuthUrl("https://synthetic.invalid/oauth2/authorize?state=abc"));
  CHECK(IsValidHttpsAuthUrl("HTTPS://synthetic.invalid:8443/auth"));
  CHECK(!IsValidHttpsAuthUrl("http://synthetic.invalid/auth"));
  CHECK(!IsValidHttpsAuthUrl("https:///missing-host"));
  CHECK(!IsValidHttpsAuthUrl("https://:8443/missing-host"));
  CHECK(!IsValidHttpsAuthUrl("https://synthetic.invalid/a b"));

  const std::vector<std::string> argv{
      "--flag",
      "https://synthetic.invalid/ignored",
      "keeva://auth/dropbox?code=123&state=xyz",
      "--other",
  };
  CHECK(ExtractCallbackUriFromArgs(argv) ==
        std::optional<std::string>("keeva://auth/dropbox?code=123&state=xyz"));
  const auto filtered = FilterOutCallbackUriArgs(argv);
  CHECK(filtered.size() == 3);
  CHECK(filtered[0] == "--flag" && filtered[1] == "https://synthetic.invalid/ignored" &&
        filtered[2] == "--other");

  std::string valid_uri = "keeva://auth/dropbox?code=ok";
  COPYDATASTRUCT valid_cds{};
  valid_cds.dwData = kCopyDataWebAuthCallbackMagic;
  valid_cds.cbData = static_cast<DWORD>(valid_uri.size());
  valid_cds.lpData = valid_uri.data();
  std::string parsed_uri;
  CHECK(ParseWebAuthCopyData(&valid_cds, &parsed_uri) && parsed_uri == valid_uri);

  COPYDATASTRUCT wrong_magic = valid_cds;
  wrong_magic.dwData = 0x1234;
  CHECK(!ParseWebAuthCopyData(&wrong_magic, &parsed_uri));

  std::string http_uri = "https://synthetic.invalid/not-custom";
  COPYDATASTRUCT blocked_scheme = valid_cds;
  blocked_scheme.cbData = static_cast<DWORD>(http_uri.size());
  blocked_scheme.lpData = http_uri.data();
  CHECK(!ParseWebAuthCopyData(&blocked_scheme, &parsed_uri));

  int launch_calls = 0;
  bool next_launch_ok = true;
  int timer_starts = 0;
  int timer_stops = 0;
  WebAuthController controller([&](std::string_view) {
    ++launch_calls;
    return next_launch_ok;
  });
  controller.AttachTimers(
      [&](UINT) { ++timer_starts; },
      [&]() { ++timer_stops; });

  std::optional<WebAuthOutcome> invalid_res;
  controller.Start("http://synthetic.invalid", "keeva",
                   [&](WebAuthOutcome o) { invalid_res = std::move(o); });
  CHECK(invalid_res.has_value() && !invalid_res->ok && invalid_res->error_code == "invalid_request");
  CHECK(launch_calls == 0);

  std::optional<WebAuthOutcome> first_res;
  controller.Start("https://synthetic.invalid/auth", "keeva",
                   [&](WebAuthOutcome o) { first_res = std::move(o); });
  CHECK(controller.has_active() && launch_calls == 1 && timer_starts == 1);

  std::optional<WebAuthOutcome> concurrent_res;
  controller.Start("https://synthetic.invalid/auth2", "keeva",
                   [&](WebAuthOutcome o) { concurrent_res = std::move(o); });
  CHECK(concurrent_res.has_value() && !concurrent_res->ok && concurrent_res->error_code == "failed");

  CHECK(!controller.HandleCallbackUri("other://auth/dropbox?code=1"));
  CHECK(controller.has_active());
  CHECK(controller.HandleCallbackUri("KeEvA://auth/dropbox?code=synthetic"));
  CHECK(!controller.has_active() && timer_stops == 1);
  CHECK(first_res.has_value() && first_res->ok &&
        first_res->callback_url == "KeEvA://auth/dropbox?code=synthetic");
  CHECK(!controller.HandleCallbackUri("keeva://auth/dropbox?code=dup"));

  next_launch_ok = false;
  std::optional<WebAuthOutcome> fail_launch_res;
  controller.Start("https://synthetic.invalid/auth", "keeva",
                   [&](WebAuthOutcome o) { fail_launch_res = std::move(o); });
  CHECK(!controller.has_active() && fail_launch_res.has_value() &&
        !fail_launch_res->ok && fail_launch_res->error_code == "failed" && timer_stops == 2);

  next_launch_ok = true;
  std::optional<WebAuthOutcome> timeout_res;
  controller.Start("https://synthetic.invalid/auth", "keeva",
                   [&](WebAuthOutcome o) { timeout_res = std::move(o); });
  controller.OnTimeout();
  CHECK(!controller.has_active() && timeout_res.has_value() &&
        !timeout_res->ok && timeout_res->error_code == "failed" && timer_stops == 3);
  CHECK(!controller.HandleCallbackUri("keeva://auth/dropbox?code=late"));

  std::optional<WebAuthOutcome> cancel_res;
  controller.Start("https://synthetic.invalid/auth", "keeva",
                   [&](WebAuthOutcome o) { cancel_res = std::move(o); });
  controller.CancelActive();
  CHECK(!controller.has_active() && cancel_res.has_value() &&
        !cancel_res->ok && cancel_res->error_code == "cancelled" && timer_stops == 4);
  CHECK(!controller.HandleCallbackUri("keeva://auth/dropbox?code=late2"));
}

struct FakeWrapperState {
  bool available = true;
  bool fail_wrap = false;
  bool return_wrong_size = false;
  uint8_t xor_mask = 0xA5;
  std::optional<keeva::win::SystemError> unavailable_system_error;
  std::optional<keeva::win::SystemError> fail_system_error;
  std::string last_wrap_context;
  std::string last_unwrap_context;
  int is_available_calls = 0;
  int wrap_calls = 0;
  int unwrap_calls = 0;
};

class FakeKeyWrapper final : public keeva::win::KeyWrappingBackend {
 public:
  explicit FakeKeyWrapper(FakeWrapperState* state) : state_(state) {}

  keeva::win::FileResult<bool> CheckAvailability() override {
    ++state_->is_available_calls;
    if (!state_->available) {
      return keeva::win::FileResult<bool>::Err(
          "unavailable", state_->unavailable_system_error);
    }
    return keeva::win::FileResult<bool>::Ok(true);
  }

  bool IsAvailable() override { return CheckAvailability().ok(); }

  keeva::win::FileResult<std::vector<uint8_t>> WrapKey(
      const std::vector<uint8_t>& dek,
      std::string_view context = {}) override {
    if (!state_->available) {
      return keeva::win::FileResult<std::vector<uint8_t>>::Err(
          "unavailable", state_->unavailable_system_error);
    }
    if (state_->fail_wrap) {
      return keeva::win::FileResult<std::vector<uint8_t>>::Err(
          "failed", state_->fail_system_error);
    }
    ++state_->wrap_calls;
    state_->last_wrap_context = std::string(context);
    std::vector<uint8_t> wrapped = dek;
    for (uint8_t& b : wrapped) {
      b ^= state_->xor_mask;
    }
    return keeva::win::FileResult<std::vector<uint8_t>>::Ok(std::move(wrapped));
  }

  keeva::win::FileResult<std::vector<uint8_t>> UnwrapKey(
      const std::vector<uint8_t>& wrapped,
      std::string_view context = {}) override {
    if (!state_->available) {
      return keeva::win::FileResult<std::vector<uint8_t>>::Err(
          "unavailable", state_->unavailable_system_error);
    }
    ++state_->unwrap_calls;
    state_->last_unwrap_context = std::string(context);
    if (state_->return_wrong_size) {
      return keeva::win::FileResult<std::vector<uint8_t>>::Ok(std::vector<uint8_t>(16, 0x11));
    }
    std::vector<uint8_t> dek = wrapped;
    for (uint8_t& b : dek) {
      b ^= state_->xor_mask;
    }
    return keeva::win::FileResult<std::vector<uint8_t>>::Ok(std::move(dek));
  }

 private:
  FakeWrapperState* state_;
};

struct FakeHelloState {
  bool available = true;
  int is_available_calls = 0;
  keeva::win::HelloVerifyStatus next_status = keeva::win::HelloVerifyStatus::kVerified;
  int verify_calls = 0;
  int cancel_calls = 0;
  bool last_allow_background = false;
};

class FakeHelloVerifier final : public keeva::win::HelloVerifier {
 public:
  explicit FakeHelloVerifier(FakeHelloState* state) : state_(state) {}

  bool IsAvailable() override {
    ++state_->is_available_calls;
    return state_->available;
  }

  keeva::win::HelloVerifyStatus Verify(HWND, std::wstring_view) override {
    ++state_->verify_calls;
    state_->last_allow_background = false;
    return state_->next_status;
  }

  keeva::win::HelloVerifyStatus Verify(
      HWND,
      std::wstring_view,
      const std::atomic<uint64_t>* generation,
      uint64_t expected_generation,
      bool allow_background = false) override {
    if (generation != nullptr &&
        generation->load(std::memory_order_acquire) != expected_generation) {
      return keeva::win::HelloVerifyStatus::kCancelled;
    }
    ++state_->verify_calls;
    state_->last_allow_background = allow_background;
    return state_->next_status;
  }

  void CancelActive() override { ++state_->cancel_calls; }

 private:
  FakeHelloState* state_;
};

void TestSecureStoreDekRecordsAndPolicies(const TempDir& dir) {
  using keeva::win::HelloVerifyStatus;
  using keeva::win::WindowsSecureStore;

  const std::wstring key_dir = dir.path + L"\\keys";
  FakeWrapperState wrap_state;
  FakeWrapperState device_state;
  device_state.xor_mask = 0x5A;
  FakeHelloState hello_state;
  WindowsSecureStore store(
      key_dir,
      std::make_unique<FakeKeyWrapper>(&wrap_state),
      std::make_unique<FakeHelloVerifier>(&hello_state),
      std::make_unique<FakeKeyWrapper>(&device_state));

  CHECK(store.BiometricCapability() == "windowsHello");
  wrap_state.available = false;
  CHECK(store.BiometricCapability().empty());
  wrap_state.available = true;
  hello_state.available = false;
  CHECK(store.BiometricCapability().empty());
  hello_state.available = true;
  CHECK(store.BiometricCapability() == "windowsHello");

  const std::vector<uint8_t> dek1(32, 0x42);
  const std::vector<uint8_t> dek2(32, 0x7E);
  const std::vector<uint8_t> short_key(16, 0x01);
  auto bad_len = store.Put(nullptr, "conn-bad-len", short_key, "deviceUnlocked", "");
  CHECK(!bad_len.ok() && bad_len.error->code == "invalidArgument");

  CHECK(store.Put(nullptr, "conn-1", dek1, "deviceUnlocked", "").ok());
  CHECK(hello_state.verify_calls == 0);
  auto listed = store.List();
  CHECK(listed.ok() && listed.value->size() == 1 && (*listed.value)[0] == "conn-1");
  const int wrapper_probes_before_get = wrap_state.is_available_calls;
  const int hello_probes_before_get = hello_state.is_available_calls;
  auto got1 = store.Get(nullptr, "conn-1", "");
  CHECK(got1.ok() && *got1.value == dek1 && hello_state.verify_calls == 0);
  CHECK(wrap_state.is_available_calls == wrapper_probes_before_get);
  CHECK(hello_state.is_available_calls == hello_probes_before_get);

  CHECK(store.Put(nullptr, "conn-1", dek2, "deviceUnlocked", "").ok());
  auto got2 = store.Get(nullptr, "conn-1", "");
  CHECK(got2.ok() && *got2.value == dek2);
  CHECK(store.Delete("conn-1").ok());
  auto missing_get = store.Get(nullptr, "conn-1", "");
  CHECK(!missing_get.ok() && missing_get.error->code == "notFound");
  auto missing_del = store.Delete("conn-1");
  CHECK(missing_del.ok() && *missing_del.value);
  auto never_del = store.Delete("never-existed");
  CHECK(never_del.ok() && *never_del.value);

  store.CancelPendingAuth();
  CHECK(hello_state.cancel_calls == 1);

  const auto tpm_not_ready =
      keeva::win::HResultError(static_cast<HRESULT>(0x80090030));
  wrap_state.available = false;
  wrap_state.unavailable_system_error = tpm_not_ready;
  CHECK(store.Put(nullptr, "conn-no-tpm", dek1, "deviceUnlocked", "").ok());
  auto no_tpm_get = store.Get(nullptr, "conn-no-tpm", "");
  CHECK(no_tpm_get.ok() && *no_tpm_get.value == dek1);
  CHECK(store.Delete("conn-no-tpm").ok());
  const int verify_before_no_tpm_bio = hello_state.verify_calls;
  auto no_tpm_bio =
      store.Put(nullptr, "quick-no-tpm", dek1, "biometricProtected", "Enable Hello");
  CHECK(!no_tpm_bio.ok() && no_tpm_bio.error->code == "unavailable");
  CHECK(no_tpm_bio.error->system.has_value() &&
        no_tpm_bio.error->system->domain == "h_result" &&
        no_tpm_bio.error->system->code == static_cast<int32_t>(0x80090030));
  CHECK(hello_state.verify_calls == verify_before_no_tpm_bio);
  wrap_state.available = true;

  auto bad_policy = store.Put(nullptr, "quick-bad", dek1, "unsupportedPolicy", "Unlock");
  CHECK(!bad_policy.ok() && bad_policy.error->code == "unavailable");

  auto empty_prompt = store.Put(nullptr, "quick-1", dek1, "biometricProtected", "  \t ");
  CHECK(!empty_prompt.ok() && empty_prompt.error->code == "invalidArgument");

  hello_state.next_status = HelloVerifyStatus::kCancelled;
  auto cancelled_put = store.Put(nullptr, "quick-1", dek1, "biometricProtected", "Enable Hello");
  CHECK(!cancelled_put.ok() && cancelled_put.error->code == "cancelled");
  CHECK(!store.Get(nullptr, "quick-1", "Unlock").ok());

  hello_state.next_status = HelloVerifyStatus::kVerified;
  CHECK(store.Put(nullptr, "quick-1", dek1, "biometricProtected", "Enable Hello").ok());

  const int verify_before_list = hello_state.verify_calls;
  const int unwrap_before_list = wrap_state.unwrap_calls;
  auto list_after_put = store.List();
  CHECK(list_after_put.ok() && list_after_put.value->size() == 1 &&
        (*list_after_put.value)[0] == "quick-1");
  CHECK(hello_state.verify_calls == verify_before_list);
  CHECK(wrap_state.unwrap_calls == unwrap_before_list);

  // Corrupt records in the directory must be skipped cleanly by List().
  WriteRawFile(key_dir + L"\\corrupt_garbage.dek", Bytes("not-a-valid-record"));
  WriteRawFile(key_dir + L"\\corrupt_short.dek", {0x01, 0x00});
  WriteRawFile(key_dir + L"\\corrupt_policy.dek",
               {0x09, 0x01, 0x00, 0x00, 0x00, 0xAA, 0x01, 0x00, 0x00, 0x00, 'a'});
  auto list_with_corrupt = store.List();
  CHECK(list_with_corrupt.ok() && list_with_corrupt.value->size() == 1 &&
        (*list_with_corrupt.value)[0] == "quick-1");

  auto silent_get = store.Get(nullptr, "quick-1", "   ");
  CHECK(!silent_get.ok() && silent_get.error->code == "unavailable");
  CHECK(hello_state.verify_calls == verify_before_list);

  hello_state.next_status = HelloVerifyStatus::kNotForeground;
  auto not_fg_get = store.Get(nullptr, "quick-1", "Unlock");
  CHECK(!not_fg_get.ok() && not_fg_get.error->code == "notForeground");
  CHECK(wrap_state.unwrap_calls == unwrap_before_list);

  hello_state.next_status = HelloVerifyStatus::kCancelled;
  auto cancelled_get = store.Get(nullptr, "quick-1", "Unlock");
  CHECK(!cancelled_get.ok() && cancelled_get.error->code == "cancelled");
  CHECK(wrap_state.unwrap_calls == unwrap_before_list);

  // Stale auth generation captured before CancelPendingAuth must never invoke HelloVerifier::Verify.
  const uint64_t stale_gen = store.CurrentAuthGeneration();
  store.CancelPendingAuth();
  CHECK(store.CurrentAuthGeneration() != stale_gen);
  const int verify_before_stale = hello_state.verify_calls;
  auto stale_get = store.Get(nullptr, "quick-1", "Unlock", stale_gen);
  CHECK(!stale_get.ok() && stale_get.error->code == "cancelled");
  CHECK(hello_state.verify_calls == verify_before_stale);
  auto stale_put =
      store.Put(nullptr, "quick-1", dek1, "biometricProtected", "Enable Hello", stale_gen);
  CHECK(!stale_put.ok() && stale_put.error->code == "cancelled");
  CHECK(hello_state.verify_calls == verify_before_stale);

  hello_state.next_status = HelloVerifyStatus::kVerified;
  const int wrapper_probes_before_verified_get = wrap_state.is_available_calls;
  const int hello_probes_before_verified_get = hello_state.is_available_calls;
  auto verified_get = store.Get(nullptr, "quick-1", "Unlock");
  CHECK(verified_get.ok() && *verified_get.value == dek1);
  CHECK(wrap_state.is_available_calls == wrapper_probes_before_verified_get);
  CHECK(hello_state.is_available_calls == hello_probes_before_verified_get);

  // Wrong unwrapped DEK length must fail cleanly.
  wrap_state.return_wrong_size = true;
  auto wrong_size_get = store.Get(nullptr, "quick-1", "Unlock");
  CHECK(!wrong_size_get.ok() && wrong_size_get.error->code == "failed");
  wrap_state.return_wrong_size = false;

  const int unwrap_before_unavailable_hello = wrap_state.unwrap_calls;
  hello_state.next_status = HelloVerifyStatus::kUnavailable;
  auto unavailable_hello_get = store.Get(nullptr, "quick-1", "Unlock");
  CHECK(!unavailable_hello_get.ok() && unavailable_hello_get.error->code == "unavailable");
  CHECK(wrap_state.unwrap_calls == unwrap_before_unavailable_hello);
  hello_state.next_status = HelloVerifyStatus::kVerified;
  auto bg_get = store.Get(nullptr, "quick-1", "External Unlock", std::nullopt, true);
  CHECK(bg_get.ok() && *bg_get.value == dek1 && hello_state.last_allow_background);
  auto fg_get = store.Get(nullptr, "quick-1", "Foreground Unlock");
  CHECK(fg_get.ok() && *fg_get.value == dek1 && !hello_state.last_allow_background);

  wrap_state.available = false;
  auto unavailable_tpm_get = store.Get(nullptr, "quick-1", "Unlock");
  CHECK(!unavailable_tpm_get.ok() && unavailable_tpm_get.error->code == "unavailable");
  CHECK(unavailable_tpm_get.error->system.has_value() &&
        unavailable_tpm_get.error->system->domain == "h_result" &&
        unavailable_tpm_get.error->system->code == static_cast<int32_t>(0x80090030));
  wrap_state.available = true;

  // Verify thin record format (1-byte policy tag 0 for biometricProtected) and tamper rejection.
  WIN32_FIND_DATAW fd{};
  HANDLE find_h = ::FindFirstFileW((key_dir + L"\\*.dek").c_str(), &fd);
  CHECK(find_h != INVALID_HANDLE_VALUE);
  if (find_h != INVALID_HANDLE_VALUE) {
    std::wstring target_file;
    do {
      if (std::wstring(fd.cFileName).rfind(L"corrupt_", 0) != 0) {
        target_file = key_dir + L"\\" + fd.cFileName;
        break;
      }
    } while (::FindNextFileW(find_h, &fd) != FALSE);
    ::FindClose(find_h);
    CHECK(!target_file.empty());
    if (!target_file.empty()) {
      HANDLE fh = ::CreateFileW(
          target_file.c_str(), GENERIC_READ | GENERIC_WRITE, 0, nullptr,
          OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
      CHECK(fh != INVALID_HANDLE_VALUE);
      if (fh != INVALID_HANDLE_VALUE) {
        DWORD sz = ::GetFileSize(fh, nullptr);
        std::vector<uint8_t> raw(sz, 0);
        DWORD nr = 0;
        CHECK(::ReadFile(fh, raw.data(), sz, &nr, nullptr) && nr == sz);
        CHECK(raw.size() > 1 + 4 + 32 + 4 && raw[0] == 0);
        raw[0] = 99;
        ::SetFilePointer(fh, 0, nullptr, FILE_BEGIN);
        DWORD nw = 0;
        CHECK(::WriteFile(fh, raw.data(), sz, &nw, nullptr) && nw == sz);
        ::CloseHandle(fh);
        auto bad_tag = store.Get(nullptr, "quick-1", "");
        CHECK(!bad_tag.ok() && bad_tag.error->code == "failed");

        raw[0] = 0;
        raw.back() ^= 0xFF;
        fh = ::CreateFileW(
            target_file.c_str(), GENERIC_WRITE, 0, nullptr,
            OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
        CHECK(fh != INVALID_HANDLE_VALUE);
        if (fh != INVALID_HANDLE_VALUE) {
          CHECK(::WriteFile(fh, raw.data(), sz, &nw, nullptr) && nw == sz);
          ::CloseHandle(fh);
        }
        auto corrupt = store.Get(nullptr, "quick-1", "Unlock");
        CHECK(!corrupt.ok() && corrupt.error->code == "failed");
      }
    }
  }
}

std::vector<uint8_t> ReadRawFileBytes(const std::wstring& path) {
  HANDLE fh = ::CreateFileW(
      path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr,
      OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  CHECK(fh != INVALID_HANDLE_VALUE);
  if (fh == INVALID_HANDLE_VALUE) {
    return {};
  }
  const DWORD sz = ::GetFileSize(fh, nullptr);
  CHECK(sz != INVALID_FILE_SIZE);
  std::vector<uint8_t> raw(sz == INVALID_FILE_SIZE ? 0u : static_cast<size_t>(sz), 0);
  if (!raw.empty()) {
    DWORD nr = 0;
    CHECK(::ReadFile(fh, raw.data(), sz, &nr, nullptr) != FALSE && nr == sz);
  }
  ::CloseHandle(fh);
  return raw;
}

std::vector<std::wstring> ListDekFiles(const std::wstring& dir) {
  std::vector<std::wstring> files;
  WIN32_FIND_DATAW fd{};
  HANDLE find_h = ::FindFirstFileW((dir + L"\\*.dek").c_str(), &fd);
  if (find_h == INVALID_HANDLE_VALUE) {
    return files;
  }
  do {
    if ((fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) == 0) {
      files.push_back(dir + L"\\" + fd.cFileName);
    }
  } while (::FindNextFileW(find_h, &fd) != FALSE);
  ::FindClose(find_h);
  return files;
}

void TestSecureStorePolicyBackendRouting(const TempDir& dir) {
  using keeva::win::HelloVerifyStatus;
  using keeva::win::WindowsSecureStore;

  const std::vector<uint8_t> dek1(32, 0x33);
  const std::vector<uint8_t> dek2(32, 0x6C);
  const auto tpm_not_ready =
      keeva::win::HResultError(static_cast<HRESULT>(0x80090030));

  // 1. Strict 1-to-1 routing: deviceUnlocked uses DPAPI exclusively even when TPM is available,
  //    and biometricProtected uses TPM + Hello exclusively.
  {
    const std::wstring key_dir = dir.path + L"\\policy_routing_1";
    FakeWrapperState tpm_state;
    FakeWrapperState dpapi_state;
    dpapi_state.xor_mask = 0x5A;
    FakeHelloState hello_state;
    hello_state.next_status = HelloVerifyStatus::kVerified;
    WindowsSecureStore store(
        key_dir,
        std::make_unique<FakeKeyWrapper>(&tpm_state),
        std::make_unique<FakeHelloVerifier>(&hello_state),
        std::make_unique<FakeKeyWrapper>(&dpapi_state));

    CHECK(store.Put(nullptr, "conn-dpapi", dek1, "deviceUnlocked", "").ok());
    CHECK(tpm_state.wrap_calls == 0);
    CHECK(dpapi_state.wrap_calls == 1);
    CHECK(hello_state.verify_calls == 0);

    const auto files = ListDekFiles(key_dir);
    CHECK(files.size() == 1);
    if (files.size() == 1) {
      const auto raw = ReadRawFileBytes(files[0]);
      CHECK(raw.size() > 1 + 4 + 32 + 4 && raw[0] == 1);
    }

    auto got = store.Get(nullptr, "conn-dpapi", "");
    CHECK(got.ok() && *got.value == dek1);
    CHECK(dpapi_state.unwrap_calls == 1 && tpm_state.unwrap_calls == 0);
    CHECK(!dpapi_state.last_wrap_context.empty() &&
          dpapi_state.last_wrap_context == dpapi_state.last_unwrap_context);

    // Disabling TPM does not affect deviceUnlocked reads or writes.
    tpm_state.available = false;
    tpm_state.unavailable_system_error = tpm_not_ready;
    CHECK(store.BiometricCapability().empty());
    CHECK(store.Put(nullptr, "conn-dpapi", dek2, "deviceUnlocked", "").ok());
    CHECK(tpm_state.wrap_calls == 0);
    auto got2 = store.Get(nullptr, "conn-dpapi", "");
    CHECK(got2.ok() && *got2.value == dek2);
    CHECK(tpm_state.unwrap_calls == 0);

    // biometricProtected fails with unavailable + preserved HRESULT when TPM is unavailable.
    auto bio_put =
        store.Put(nullptr, "quick-no-tpm", dek1, "biometricProtected", "Enable Hello");
    CHECK(!bio_put.ok() && bio_put.error->code == "unavailable");
    CHECK(bio_put.error->system.has_value() &&
          bio_put.error->system->domain == "h_result" &&
          bio_put.error->system->code == static_cast<int32_t>(0x80090030));
    CHECK(hello_state.verify_calls == 0);
    CHECK(dpapi_state.wrap_calls == 2);

    // Re-enabling TPM routes biometricProtected exclusively through TPM + Hello.
    tpm_state.available = true;
    CHECK(store.BiometricCapability() == "windowsHello");
    CHECK(store.Put(nullptr, "quick-tpm", dek1, "biometricProtected", "Enable Hello").ok());
    CHECK(tpm_state.wrap_calls == 1);
    CHECK(dpapi_state.wrap_calls == 2);
    auto got_bio = store.Get(nullptr, "quick-tpm", "Unlock");
    CHECK(got_bio.ok() && *got_bio.value == dek1);
    CHECK(tpm_state.unwrap_calls == 1);
    CHECK(dpapi_state.unwrap_calls == 2);
  }

  // 2. Policy byte tamper (0 <-> 1) fails unwrap due to wrong backend and wrong context entropy.
  {
    const std::wstring key_dir = dir.path + L"\\policy_tamper";
    FakeWrapperState tpm_state;
    FakeWrapperState dpapi_state;
    dpapi_state.xor_mask = 0x5A;
    FakeHelloState hello_state;
    hello_state.next_status = HelloVerifyStatus::kVerified;
    WindowsSecureStore store(
        key_dir,
        std::make_unique<FakeKeyWrapper>(&tpm_state),
        std::make_unique<FakeHelloVerifier>(&hello_state),
        std::make_unique<FakeKeyWrapper>(&dpapi_state));

    CHECK(store.Put(nullptr, "acct-bio", dek1, "biometricProtected", "Enroll").ok());
    CHECK(store.Put(nullptr, "acct-dev", dek2, "deviceUnlocked", "").ok());
    for (const std::wstring& path : ListDekFiles(key_dir)) {
      auto raw = ReadRawFileBytes(path);
      CHECK(!raw.empty());
      if (raw.empty()) continue;
      raw[0] = raw[0] == 0 ? 1 : 0;
      WriteRawFile(path, raw);
    }
    auto downgrade_bio = store.Get(nullptr, "acct-bio", "");
    CHECK(!downgrade_bio.ok() || *downgrade_bio.value != dek1);
    CHECK(dpapi_state.unwrap_calls == 1);
    CHECK(dpapi_state.last_unwrap_context != tpm_state.last_wrap_context);
    auto upgrade_dev = store.Get(nullptr, "acct-dev", "Unlock");
    CHECK(!upgrade_dev.ok() || *upgrade_dev.value != dek2);
    CHECK(tpm_state.unwrap_calls == 1);
    CHECK(tpm_state.last_unwrap_context != dpapi_state.last_wrap_context);

    // Legacy v2 format tag (2) is rejected cleanly.
    const auto files = ListDekFiles(key_dir);
    CHECK(!files.empty());
    if (!files.empty()) {
      auto bad_v2 = ReadRawFileBytes(files[0]);
      if (!bad_v2.empty()) {
        bad_v2[0] = 2;
        WriteRawFile(files[0], bad_v2);
      }
      auto list_res = store.List();
      CHECK(list_res.ok() && list_res.value->size() == files.size() - 1);
    }
  }

  // 3. Real DPAPI (CreateDpapiKeyWrapper()) end-to-end test.
  {
    auto real_dpapi = keeva::win::CreateDpapiKeyWrapper();
    CHECK(real_dpapi && real_dpapi->IsAvailable());
    if (real_dpapi && real_dpapi->IsAvailable()) {
      auto wrapped = real_dpapi->WrapKey(dek1, "ctx-a");
      CHECK(wrapped.ok() && !wrapped.value->empty() && *wrapped.value != dek1);
      if (wrapped.ok()) {
        auto unwrapped = real_dpapi->UnwrapKey(*wrapped.value, "ctx-a");
        CHECK(unwrapped.ok() && *unwrapped.value == dek1);

        auto wrong_ctx = real_dpapi->UnwrapKey(*wrapped.value, "ctx-b");
        CHECK(!wrong_ctx.ok() && wrong_ctx.error->code == "failed" &&
              wrong_ctx.error->system.has_value());

        std::vector<uint8_t> tampered = *wrapped.value;
        tampered.back() ^= 0xFF;
        auto bad_ct = real_dpapi->UnwrapKey(tampered, "ctx-a");
        CHECK(!bad_ct.ok() && bad_ct.error->code == "failed" &&
              bad_ct.error->system.has_value());
      }
    }

    const std::wstring key_dir = dir.path + L"\\dpapi_real_e2e";
    FakeWrapperState tpm_state;
    tpm_state.available = false;
    tpm_state.unavailable_system_error = tpm_not_ready;
    FakeHelloState hello_state;
    WindowsSecureStore store(
        key_dir,
        std::make_unique<FakeKeyWrapper>(&tpm_state),
        std::make_unique<FakeHelloVerifier>(&hello_state),
        keeva::win::CreateDpapiKeyWrapper());

    CHECK(store.Put(nullptr, "real-conn", dek1, "deviceUnlocked", "").ok());
    auto listed = store.List();
    CHECK(listed.ok() && listed.value->size() == 1 && (*listed.value)[0] == "real-conn");
    auto got = store.Get(nullptr, "real-conn", "");
    CHECK(got.ok() && *got.value == dek1);
    CHECK(store.Delete("real-conn").ok());
    auto missing = store.Get(nullptr, "real-conn", "");
    CHECK(!missing.ok() && missing.error->code == "notFound");
  }
}

static_assert(KEEVA_OP_ERR_NOT_FOREGROUND == 14);
static_assert(KEEVA_KEYCHAIN_POLICY_BIOMETRIC_PROTECTED == 0);
static_assert(KEEVA_KEYCHAIN_POLICY_DEVICE_UNLOCKED == 1);
static_assert(KEEVA_CLOSE_KIND_WINDOW == 0 && KEEVA_CLOSE_KIND_TERMINATION == 1);
static_assert(KEEVA_CLOSE_SCOPE_WINDOW == 0 && KEEVA_CLOSE_SCOPE_PROCESS == 1);
static_assert(std::is_same_v<decltype(KeevaPlatformVTable::prompt_window_close),
                             void (*)(void*, const char*, const char*, uint32_t)>);
static_assert(std::is_same_v<decltype(KeevaPlatformVTable::complete_termination),
                             void (*)(void*)>);
static_assert(std::is_same_v<decltype(&keeva_host_begin_close_coordination),
                             void (*)(uint32_t)>);
static_assert(std::is_same_v<decltype(&keeva_host_load_window_bounds),
                             bool (*)(int32_t*, int32_t*, int32_t*, int32_t*, bool*)>);
static_assert(std::is_same_v<decltype(&keeva_host_save_window_bounds),
                             void (*)(int32_t, int32_t, int32_t, int32_t, bool)>);
static_assert(std::is_same_v<decltype(KeevaPlatformVTable::set_global_hotkey),
                             void (*)(void*, uint64_t, const char*)>);
static_assert(std::is_same_v<decltype(KeevaPlatformVTable::input_injection_capability),
                             void (*)(void*, uint64_t)>);
static_assert(std::is_same_v<decltype(KeevaPlatformVTable::perform_input_sequence),
                             void (*)(void*, uint64_t, const char*, const char*)>);
static_assert(std::is_same_v<decltype(KeevaPlatformVTable::open_input_injection_settings),
                             void (*)(void*, uint64_t)>);
static_assert(std::is_same_v<decltype(&keeva_host_trigger_global_hotkey),
                             void (*)(const char*)>);

void TestPortableApplicationSupportAndSecureStoreDirectories(const TempDir& dir) {
  using keeva::win::WindowsSecureStore;

  // 1. Empty exe directory is never portable.
  CHECK(!IsPortableDirectory(L""));

  // 2. Non-portable directory uses %LOCALAPPDATA%\Keeva and does not create user-data.
  const std::wstring installed_dir = dir.Child(L"installed_app");
  CHECK(::CreateDirectoryW(installed_dir.c_str(), nullptr) != FALSE);
  CHECK(!IsPortableDirectory(installed_dir));
  auto installed_support = ApplicationSupportDirectoryForExecutable(installed_dir);
  CHECK(installed_support.ok() && EndsWithString(*installed_support.value, "\\Keeva"));
  CHECK(::GetFileAttributesW((installed_dir + L"\\user-data").c_str()) ==
        INVALID_FILE_ATTRIBUTES);
  CHECK(EndsWithWString(DefaultRecordDirectoryForExecutable(installed_dir), L"\\Keeva\\keys"));

  // 3. Directory named .portable does not enable portable mode.
  const std::wstring dir_marker_app = dir.Child(L"dir_marker_app");
  CHECK(::CreateDirectoryW(dir_marker_app.c_str(), nullptr) != FALSE);
  CHECK(::CreateDirectoryW((dir_marker_app + L"\\.portable").c_str(), nullptr) != FALSE);
  CHECK(!IsPortableDirectory(dir_marker_app));
  auto dir_marker_support = ApplicationSupportDirectoryForExecutable(dir_marker_app);
  CHECK(dir_marker_support.ok() && EndsWithString(*dir_marker_support.value, "\\Keeva"));
  CHECK(::GetFileAttributesW((dir_marker_app + L"\\user-data").c_str()) ==
        INVALID_FILE_ATTRIBUTES);

  // 4. Regular-file .portable with spaces and Unicode uses <exe_dir>\user-data and user-data\keys.
  const std::wstring portable_dir = dir.Child(L"Keeva \u4fbf\u643a \u6d4b\u8bd5");
  CHECK(::CreateDirectoryW(portable_dir.c_str(), nullptr) != FALSE);
  WriteRawFile(portable_dir + L"\\.portable", Bytes("portable"));
  CHECK(IsPortableDirectory(portable_dir));

  const std::wstring expected_support_w = portable_dir + L"\\user-data";
  auto expected_support_u8 = Utf8FromUtf16(expected_support_w);
  CHECK(expected_support_u8.has_value());
  auto support1 = ApplicationSupportDirectoryForExecutable(portable_dir);
  CHECK(support1.ok() && *support1.value == *expected_support_u8);
  const DWORD created_attrs = ::GetFileAttributesW(expected_support_w.c_str());
  CHECK(created_attrs != INVALID_FILE_ATTRIBUTES &&
        (created_attrs & FILE_ATTRIBUTE_DIRECTORY) != 0);
  auto support2 = ApplicationSupportDirectoryForExecutable(portable_dir);
  CHECK(support2.ok() && *support2.value == *expected_support_u8);
  auto support_trailing = ApplicationSupportDirectoryForExecutable(portable_dir + L"\\");
  CHECK(support_trailing.ok() && *support_trailing.value == *expected_support_u8);

  const std::wstring expected_keys_w = portable_dir + L"\\user-data\\keys";
  CHECK(DefaultRecordDirectoryForExecutable(portable_dir) == expected_keys_w);
  CHECK(DefaultRecordDirectoryForExecutable(portable_dir + L"\\") == expected_keys_w);

  {
    FakeWrapperState tpm_state;
    FakeHelloState hello_state;
    WindowsSecureStore store(
        expected_keys_w,
        std::make_unique<FakeKeyWrapper>(&tpm_state),
        std::make_unique<FakeHelloVerifier>(&hello_state),
        keeva::win::CreateDpapiKeyWrapper());
    const std::vector<uint8_t> dek(32, 0x37);
    CHECK(store.Put(nullptr, "portable-acct", dek, "deviceUnlocked", "").ok());
    CHECK(ListDekFiles(expected_keys_w).size() == 1);
    auto got = store.Get(nullptr, "portable-acct", "");
    CHECK(got.ok() && *got.value == dek);
    CHECK(store.Delete("portable-acct").ok());
    CHECK(ListDekFiles(expected_keys_w).empty());
  }

  // 5. Regular file at user-data fails with permissionDenied instead of falling back.
  const std::wstring collision_dir = dir.Child(L"collision_app");
  CHECK(::CreateDirectoryW(collision_dir.c_str(), nullptr) != FALSE);
  WriteRawFile(collision_dir + L"\\.portable", Bytes("portable"));
  WriteRawFile(collision_dir + L"\\user-data", Bytes("not-a-dir"));
  auto collision_res = ApplicationSupportDirectoryForExecutable(collision_dir);
  CHECK(!collision_res.ok() && collision_res.error->code == "permissionDenied");

  // 6. Directory junctions at user-data or user-data\keys are rejected without writing to target.
  const std::wstring junction_target = dir.Child(L"junction_target");
  CHECK(::CreateDirectoryW(junction_target.c_str(), nullptr) != FALSE);

  const std::wstring junc_app = dir.Child(L"junction_app");
  CHECK(::CreateDirectoryW(junc_app.c_str(), nullptr) != FALSE);
  WriteRawFile(junc_app + L"\\.portable", Bytes("portable"));
  const std::wstring junc_user_data = junc_app + L"\\user-data";
  CHECK(CreateDirectoryJunctionForTest(junc_user_data, junction_target));
  auto junc_res = ApplicationSupportDirectoryForExecutable(junc_app);
  CHECK(!junc_res.ok() && junc_res.error->code == "permissionDenied");
  CHECK(ListDekFiles(junction_target).empty());
  ::RemoveDirectoryW(junc_user_data.c_str());

  const std::wstring junc_keys_app = dir.Child(L"junction_keys_app");
  CHECK(::CreateDirectoryW(junc_keys_app.c_str(), nullptr) != FALSE);
  WriteRawFile(junc_keys_app + L"\\.portable", Bytes("portable"));
  CHECK(::CreateDirectoryW((junc_keys_app + L"\\user-data").c_str(), nullptr) != FALSE);
  const std::wstring junc_keys_dir = DefaultRecordDirectoryForExecutable(junc_keys_app);
  CHECK(junc_keys_dir == junc_keys_app + L"\\user-data\\keys");
  CHECK(CreateDirectoryJunctionForTest(junc_keys_dir, junction_target));
  {
    FakeWrapperState tpm_state;
    FakeWrapperState dpapi_state;
    FakeHelloState hello_state;
    WindowsSecureStore store(
        junc_keys_dir,
        std::make_unique<FakeKeyWrapper>(&tpm_state),
        std::make_unique<FakeHelloVerifier>(&hello_state),
        std::make_unique<FakeKeyWrapper>(&dpapi_state));
    const std::vector<uint8_t> dek(32, 0x55);
    CHECK(!store.Put(nullptr, "junction-acct", dek, "deviceUnlocked", "").ok());
    CHECK(ListDekFiles(junction_target).empty());
  }
  ::RemoveDirectoryW(junc_keys_dir.c_str());
}

void TestWindowBoundsHooksAndWorkAreaClamping() {
  const RECT work{0, 0, 1920, 1040};
  const RECT clamped = ClampWindowRectToWorkArea(
      SavedWindowBounds{-2500, 1400, 3000, 2000, true}, work, 320, 240);
  CHECK(clamped.left == 0 && clamped.top == 0 &&
        clamped.right == 1920 && clamped.bottom == 1040);

  const RECT work2{100, 50, 1380, 770};
  const RECT shifted = ClampWindowRectToWorkArea(
      SavedWindowBounds{1200, 700, 400, 300, false}, work2, 320, 240);
  CHECK(shifted.left == 980 && shifted.top == 470 &&
        shifted.right == 1380 && shifted.bottom == 770);

  const RECT min_clamped = ClampWindowRectToWorkArea(
      SavedWindowBounds{150, 100, 100, 80, false}, work2, 320, 240);
  CHECK(min_clamped.left == 150 && min_clamped.top == 100 &&
        min_clamped.right == 470 && min_clamped.bottom == 340);

  class BoundsTestWindow : public Win32Window {
   public:
    std::optional<SavedWindowBounds> initial_bounds;
    mutable int load_calls = 0;
    mutable std::optional<SavedWindowBounds> saved_bounds;

   protected:
    std::optional<SavedWindowBounds> LoadWindowBounds() const override {
      ++load_calls;
      return initial_bounds;
    }
    void SaveWindowBounds(const SavedWindowBounds& bounds) const override {
      saved_bounds = bounds;
    }
  };

  BoundsTestWindow window;
  window.initial_bounds = SavedWindowBounds{-2500, 1400, 640, 480, true};
  CHECK(window.Create(L"Synthetic bounds test", {0, 0}, {400, 300}));
  CHECK(window.load_calls == 1);
  if (window.GetHandle() != nullptr) {
    RECT actual{};
    CHECK(::GetWindowRect(window.GetHandle(), &actual) != FALSE);
    MONITORINFO mi{};
    mi.cbSize = sizeof(mi);
    HMONITOR mon = ::MonitorFromWindow(window.GetHandle(), MONITOR_DEFAULTTONEAREST);
    if (::GetMonitorInfoW(mon, &mi)) {
      CHECK(actual.left >= mi.rcWork.left && actual.top >= mi.rcWork.top);
      CHECK(actual.right <= mi.rcWork.right && actual.bottom <= mi.rcWork.bottom);
    }
    window.Destroy();
    CHECK(window.saved_bounds.has_value());
    if (window.saved_bounds.has_value()) {
      CHECK(window.saved_bounds->width > 0 && window.saved_bounds->height > 0);
    }
  }
}

void TestResolveRootHelloOwner() {
  using keeva::win::ResolveRootHelloOwner;
  CHECK(ResolveRootHelloOwner(nullptr) == nullptr);
  const HWND invalid_hwnd = reinterpret_cast<HWND>(static_cast<uintptr_t>(0x12345678));
  CHECK(ResolveRootHelloOwner(invalid_hwnd) == nullptr);

  HWND parent = ::CreateWindowExW(
      0, L"STATIC", L"Keeva Hello Owner Parent", WS_OVERLAPPEDWINDOW,
      0, 0, 200, 120, nullptr, nullptr, ::GetModuleHandleW(nullptr), nullptr);
  CHECK(parent != nullptr);
  if (parent != nullptr) {
    CHECK(ResolveRootHelloOwner(parent) == parent);
    HWND child = ::CreateWindowExW(
        0, L"STATIC", L"Keeva Hello Owner Child", WS_CHILD,
        0, 0, 100, 60, parent, nullptr, ::GetModuleHandleW(nullptr), nullptr);
    CHECK(child != nullptr);
    if (child != nullptr) {
      CHECK(ResolveRootHelloOwner(child) == parent);
      ::DestroyWindow(child);
    }
    ::DestroyWindow(parent);
  }
}

void TestHelloForegroundAndRestorePolicies() {
  using keeva::win::CanPresentHelloPrompt;
  using keeva::win::HelloVerifyStatus;
  using keeva::win::ShouldRestoreHelloOwner;

  const DWORD self_pid = ::GetCurrentProcessId();
  CHECK(!CanPresentHelloPrompt(nullptr, nullptr, self_pid));
  CHECK(!ShouldRestoreHelloOwner(nullptr, HelloVerifyStatus::kVerified));

  HWND hidden_win = ::CreateWindowExW(
      0, L"STATIC", L"Keeva Hello Hidden Test", WS_OVERLAPPEDWINDOW,
      0, 0, 200, 120, nullptr, nullptr, ::GetModuleHandleW(nullptr), nullptr);
  CHECK(hidden_win != nullptr);
  if (hidden_win == nullptr) {
    return;
  }
  CHECK(!CanPresentHelloPrompt(hidden_win, hidden_win, self_pid));
  CHECK(!ShouldRestoreHelloOwner(hidden_win, HelloVerifyStatus::kVerified));
  CHECK(!ShouldRestoreHelloOwner(hidden_win, HelloVerifyStatus::kCancelled));

  ::ShowWindow(hidden_win, SW_SHOWNOACTIVATE);
  CHECK(CanPresentHelloPrompt(hidden_win, nullptr, self_pid));
  CHECK(CanPresentHelloPrompt(hidden_win, hidden_win, self_pid));

  HWND sibling_same_proc = ::CreateWindowExW(
      0, L"STATIC", L"Keeva Hello Sibling", WS_OVERLAPPEDWINDOW,
      0, 0, 200, 120, nullptr, nullptr, ::GetModuleHandleW(nullptr), nullptr);
  if (sibling_same_proc != nullptr) {
    CHECK(CanPresentHelloPrompt(hidden_win, sibling_same_proc, self_pid));
    CHECK(!CanPresentHelloPrompt(hidden_win, sibling_same_proc, self_pid + 1));
    ::DestroyWindow(sibling_same_proc);
  }

  CHECK(ShouldRestoreHelloOwner(hidden_win, HelloVerifyStatus::kVerified));
  CHECK(ShouldRestoreHelloOwner(hidden_win, HelloVerifyStatus::kCancelled));
  CHECK(ShouldRestoreHelloOwner(hidden_win, HelloVerifyStatus::kFailed));
  CHECK(!ShouldRestoreHelloOwner(hidden_win, HelloVerifyStatus::kUnavailable));
  CHECK(!ShouldRestoreHelloOwner(hidden_win, HelloVerifyStatus::kNotForeground));

  ::ShowWindow(hidden_win, SW_SHOWMINNOACTIVE);
  CHECK(!CanPresentHelloPrompt(hidden_win, hidden_win, self_pid));
  CHECK(!ShouldRestoreHelloOwner(hidden_win, HelloVerifyStatus::kVerified));
  CHECK(!ShouldRestoreHelloOwner(hidden_win, HelloVerifyStatus::kCancelled));

  ::DestroyWindow(hidden_win);
}

void TestInstallPackageValidationAndCommandLine() {
  using keeva::win::BuildWindowsInstallerCommandLine;
  using keeva::win::IsValidWindowsInstallerPath;
  using keeva::win::QuoteWindowsCommandLineArg;

  CHECK(IsValidWindowsInstallerPath(R"(C:\Users\demo\AppData\Local\Temp\KeevaSetup.exe)"));
  CHECK(IsValidWindowsInstallerPath(R"(D:/Updates/Keeva-1.1.2.EXE)"));
  CHECK(IsValidWindowsInstallerPath(R"(c:\dir with spaces\Keeva Setup (1.1.2).ExE)"));

  CHECK(!IsValidWindowsInstallerPath(""));
  CHECK(!IsValidWindowsInstallerPath(R"(\\server\share\KeevaSetup.exe)"));
  CHECK(!IsValidWindowsInstallerPath("//server/share/KeevaSetup.exe"));
  CHECK(!IsValidWindowsInstallerPath(R"(\\?\C:\Temp\KeevaSetup.exe)"));
  CHECK(!IsValidWindowsInstallerPath(R"(\\.\C:\Temp\KeevaSetup.exe)"));
  CHECK(!IsValidWindowsInstallerPath("KeevaSetup.exe"));
  CHECK(!IsValidWindowsInstallerPath(R"(relative\KeevaSetup.exe)"));
  CHECK(!IsValidWindowsInstallerPath(R"(C:KeevaSetup.exe)"));
  CHECK(!IsValidWindowsInstallerPath(R"(\KeevaSetup.exe)"));
  CHECK(!IsValidWindowsInstallerPath(R"(C:\Temp\.exe)"));
  CHECK(!IsValidWindowsInstallerPath(R"(C:\Temp\KeevaSetup.msi)"));
  CHECK(!IsValidWindowsInstallerPath(R"(C:\Temp\KeevaSetup.exe.txt)"));
  CHECK(!IsValidWindowsInstallerPath("C:\\Temp\\KeevaSetup.exe\n"));
  CHECK(!IsValidWindowsInstallerPath("C:\\Temp\\Keeva\tSetup.exe"));
  std::string path_with_nul = R"(C:\Temp\Keeva)";
  path_with_nul.push_back('\0');
  path_with_nul.append("Setup.exe");
  CHECK(!IsValidWindowsInstallerPath(path_with_nul));

  const std::string kSimpleSetupPath = R"(C:\Temp\KeevaSetup.exe)";
  const std::string kSimpleSetupQuoted = R"("C:\Temp\KeevaSetup.exe")";
  CHECK(QuoteWindowsCommandLineArg(kSimpleSetupPath) == kSimpleSetupQuoted);

  const std::string kTrailingSlashPath = R"(C:\Program Files\Keeva\)";
  const std::string kTrailingSlashQuoted = R"("C:\Program Files\Keeva\\")";
  CHECK(QuoteWindowsCommandLineArg(kTrailingSlashPath) == kTrailingSlashQuoted);

  const std::string kEmbeddedQuotePath = R"(C:\dir\"quoted\path\)";
  const std::string kEmbeddedQuoteQuoted = R"("C:\dir\\\"quoted\path\\")";
  CHECK(QuoteWindowsCommandLineArg(kEmbeddedQuotePath) == kEmbeddedQuoteQuoted);

  const std::string kSpacedSetupPath = R"(C:\Temp\Keeva Setup.exe)";
  const std::string kSpacedSetupCmd =
      R"("C:\Temp\Keeva Setup.exe" --silent --close-running --launch)";
  CHECK(BuildWindowsInstallerCommandLine(kSpacedSetupPath) == kSpacedSetupCmd);
}

void TestAutoTypeParsingAndMappings() {
  using namespace keeva::win;

  // Modifier bitmask mapping (Keeva bit order differs from Win32 MOD_* order).
  CHECK(!MapHotkeyModifiersToWin32(0).has_value());
  CHECK(!MapHotkeyModifiersToWin32(1u << 4).has_value());
  CHECK(!MapHotkeyModifiersToWin32(kHotkeyModCtrl | (1u << 7)).has_value());
  CHECK(MapHotkeyModifiersToWin32(kHotkeyModCtrl) ==
        std::optional<uint32_t>(autotype_win32::kModControl));
  CHECK(MapHotkeyModifiersToWin32(kHotkeyModAlt) ==
        std::optional<uint32_t>(autotype_win32::kModAlt));
  CHECK(MapHotkeyModifiersToWin32(kHotkeyModShift) ==
        std::optional<uint32_t>(autotype_win32::kModShift));
  CHECK(MapHotkeyModifiersToWin32(kHotkeyModMeta) ==
        std::optional<uint32_t>(autotype_win32::kModWin));
  CHECK(MapHotkeyModifiersToWin32(kHotkeyModCtrl | kHotkeyModAlt | kHotkeyModShift) ==
        std::optional<uint32_t>(autotype_win32::kModControl | autotype_win32::kModAlt |
                                autotype_win32::kModShift));

  // HotkeyKey wire names -> Win32 VK codes.
  for (char c = 'a'; c <= 'z'; ++c) {
    const std::string key(1, c);
    CHECK(MapHotkeyKeyToWin32Vk(key) ==
          std::optional<uint32_t>(static_cast<uint32_t>('A' + (c - 'a'))));
  }
  for (char d = '0'; d <= '9'; ++d) {
    const std::string key = std::string("digit") + d;
    CHECK(MapHotkeyKeyToWin32Vk(key) ==
          std::optional<uint32_t>(static_cast<uint32_t>('0' + (d - '0'))));
  }
  CHECK(MapHotkeyKeyToWin32Vk("backquote") == std::optional<uint32_t>(autotype_win32::kVkOem3));
  CHECK(MapHotkeyKeyToWin32Vk("space") == std::optional<uint32_t>(autotype_win32::kVkSpace));
  for (int n = 1; n <= 12; ++n) {
    const std::string key = "f" + std::to_string(n);
    CHECK(MapHotkeyKeyToWin32Vk(key) ==
          std::optional<uint32_t>(autotype_win32::kVkF1 + static_cast<uint32_t>(n - 1)));
  }
  CHECK(!MapHotkeyKeyToWin32Vk("").has_value());
  CHECK(!MapHotkeyKeyToWin32Vk("A").has_value());
  CHECK(!MapHotkeyKeyToWin32Vk("f0").has_value());
  CHECK(!MapHotkeyKeyToWin32Vk("f01").has_value());
  CHECK(!MapHotkeyKeyToWin32Vk("f13").has_value());
  CHECK(!MapHotkeyKeyToWin32Vk("digit10").has_value());
  CHECK(!MapHotkeyKeyToWin32Vk("enter").has_value());

  // ParseGlobalHotkeyJson.
  const auto hk1 = ParseGlobalHotkeyJson(R"({"modifiers": 3, "key": "a"})");
  CHECK(hk1.has_value() && hk1->keeva_modifiers == 3 &&
        hk1->win_modifiers == (autotype_win32::kModControl | autotype_win32::kModAlt) &&
        hk1->vk == static_cast<uint32_t>('A'));
  const auto hk2 = ParseGlobalHotkeyJson(R"({"key":"f12","modifiers":12,"extra":true})");
  CHECK(hk2.has_value() &&
        hk2->win_modifiers == (autotype_win32::kModShift | autotype_win32::kModWin) &&
        hk2->vk == (autotype_win32::kVkF1 + 11));
  CHECK(!ParseGlobalHotkeyJson("").has_value());
  CHECK(!ParseGlobalHotkeyJson("{}").has_value());
  CHECK(!ParseGlobalHotkeyJson(R"({"modifiers":0,"key":"a"})").has_value());
  CHECK(!ParseGlobalHotkeyJson(R"({"modifiers":16,"key":"a"})").has_value());
  CHECK(!ParseGlobalHotkeyJson(R"({"modifiers":-1,"key":"a"})").has_value());
  CHECK(!ParseGlobalHotkeyJson(R"({"modifiers":1.5,"key":"a"})").has_value());
  CHECK(!ParseGlobalHotkeyJson(R"({"modifiers":01,"key":"a"})").has_value());
  CHECK(!ParseGlobalHotkeyJson(R"({"modifiers":"1","key":"a"})").has_value());
  CHECK(!ParseGlobalHotkeyJson(R"({"modifiers":1,"key":"unknown"})").has_value());
  CHECK(!ParseGlobalHotkeyJson(R"({"modifiers":1})").has_value());
  CHECK(!ParseGlobalHotkeyJson(R"({"key":"a"})").has_value());
  CHECK(!ParseGlobalHotkeyJson(R"({"modifiers":1,"modifiers":2,"key":"a"})").has_value());
  CHECK(!ParseGlobalHotkeyJson(R"({"modifiers":1,"key":"a"} trailing)").has_value());

  // InputKey wire names -> Win32 VK codes and extended flag.
  CHECK(MapInputKeyToWin32Vk(*ParseInputKeyWireName("tab")) ==
        std::optional<uint32_t>(autotype_win32::kVkTab));
  CHECK(MapInputKeyToWin32Vk(*ParseInputKeyWireName("enter")) ==
        std::optional<uint32_t>(autotype_win32::kVkReturn));
  CHECK(MapInputKeyToWin32Vk(*ParseInputKeyWireName("space")) ==
        std::optional<uint32_t>(autotype_win32::kVkSpace));
  CHECK(MapInputKeyToWin32Vk(*ParseInputKeyWireName("backspace")) ==
        std::optional<uint32_t>(autotype_win32::kVkBack));
  CHECK(MapInputKeyToWin32Vk(*ParseInputKeyWireName("delete")) ==
        std::optional<uint32_t>(autotype_win32::kVkDelete));
  CHECK(MapInputKeyToWin32Vk(*ParseInputKeyWireName("escape")) ==
        std::optional<uint32_t>(autotype_win32::kVkEscape));
  CHECK(MapInputKeyToWin32Vk(*ParseInputKeyWireName("up")) ==
        std::optional<uint32_t>(autotype_win32::kVkUp));
  CHECK(MapInputKeyToWin32Vk(*ParseInputKeyWireName("down")) ==
        std::optional<uint32_t>(autotype_win32::kVkDown));
  CHECK(MapInputKeyToWin32Vk(*ParseInputKeyWireName("left")) ==
        std::optional<uint32_t>(autotype_win32::kVkLeft));
  CHECK(MapInputKeyToWin32Vk(*ParseInputKeyWireName("right")) ==
        std::optional<uint32_t>(autotype_win32::kVkRight));
  CHECK(MapInputKeyToWin32Vk(*ParseInputKeyWireName("home")) ==
        std::optional<uint32_t>(autotype_win32::kVkHome));
  CHECK(MapInputKeyToWin32Vk(*ParseInputKeyWireName("end")) ==
        std::optional<uint32_t>(autotype_win32::kVkEnd));
  CHECK(MapInputKeyToWin32Vk(*ParseInputKeyWireName("insert")) ==
        std::optional<uint32_t>(autotype_win32::kVkInsert));
  CHECK(MapInputKeyToWin32Vk(*ParseInputKeyWireName("pageUp")) ==
        std::optional<uint32_t>(autotype_win32::kVkPrior));
  CHECK(MapInputKeyToWin32Vk(*ParseInputKeyWireName("pageDown")) ==
        std::optional<uint32_t>(autotype_win32::kVkNext));
  CHECK(MapInputKeyToWin32Vk(*ParseInputKeyWireName("f1")) ==
        std::optional<uint32_t>(autotype_win32::kVkF1));
  CHECK(MapInputKeyToWin32Vk(*ParseInputKeyWireName("f16")) ==
        std::optional<uint32_t>(autotype_win32::kVkF16));
  const auto clear_key = ParseInputKeyWireName("clearField");
  CHECK(clear_key.has_value() && !MapInputKeyToWin32Vk(*clear_key).has_value());
  CHECK(!ParseInputKeyWireName("clearfield").has_value());
  CHECK(IsExtendedInputKey(AutoTypeInputKey::kDelete));
  CHECK(IsExtendedInputKey(AutoTypeInputKey::kInsert));
  CHECK(IsExtendedInputKey(AutoTypeInputKey::kPageUp));
  CHECK(IsExtendedInputKey(AutoTypeInputKey::kPageDown));
  CHECK(IsExtendedInputKey(AutoTypeInputKey::kHome));
  CHECK(!IsExtendedInputKey(AutoTypeInputKey::kTab));
  CHECK(!IsExtendedInputKey(AutoTypeInputKey::kEnter));

  // ParseInputStepsJson.
  AutoTypeSequence seq;
  uint32_t err_status = 0;
  CHECK(ParseInputStepsJson("[]", &seq, &err_status) && seq.steps.empty());
  const char* kStepsEscapedJson =
      R"([{"key":"clearField"},{"text":"u\"\\\n\u0041\uD83D\uDE00"},{"key":"tab"},{"delayMs":50},{"text":"p"},{"key":"enter"}])";
  CHECK(ParseInputStepsJson(kStepsEscapedJson, &seq, &err_status));
  CHECK(seq.steps.size() == 6);
  CHECK(seq.steps[0].kind == AutoTypeStepKind::kKey &&
        seq.steps[0].key == AutoTypeInputKey::kClearField);
  CHECK(seq.steps[1].kind == AutoTypeStepKind::kText &&
        seq.steps[1].text == "u\"\\\nA\xF0\x9F\x98\x80");
  CHECK(seq.steps[2].kind == AutoTypeStepKind::kKey && seq.steps[2].key == AutoTypeInputKey::kTab);
  CHECK(seq.steps[3].kind == AutoTypeStepKind::kDelayMs && seq.steps[3].delay_ms == 50);
  CHECK(seq.steps[4].kind == AutoTypeStepKind::kText && seq.steps[4].text == "p");
  CHECK(seq.steps[5].kind == AutoTypeStepKind::kKey &&
        seq.steps[5].key == AutoTypeInputKey::kEnter);

  CHECK(ParseInputStepsJson(
      R"([{"key":"left","modifiers":5},{"char":"a","modifiers":1},{"key":"f16"}])",
      &seq, &err_status));
  CHECK(seq.steps.size() == 3);
  CHECK(seq.steps[0].kind == AutoTypeStepKind::kKey &&
        seq.steps[0].key == AutoTypeInputKey::kLeft && seq.steps[0].modifiers == 5u);
  CHECK(seq.steps[1].kind == AutoTypeStepKind::kChar && seq.steps[1].codepoint == 'a' &&
        seq.steps[1].modifiers == 1u);
  CHECK(seq.steps[2].kind == AutoTypeStepKind::kKey &&
        seq.steps[2].key == AutoTypeInputKey::kF16 && seq.steps[2].modifiers == 0u);

  CHECK(!ParseInputStepsJson(R"([{"text":"secret"},{"key":"bogus"}])", &seq, &err_status));
  CHECK(err_status == KEEVA_OP_ERR_UNSUPPORTED && seq.steps.empty());

  CHECK(!ParseInputStepsJson(R"([{}])", &seq, &err_status) && err_status == KEEVA_OP_ERR_FAILED);
  CHECK(!ParseInputStepsJson(R"([{"text":"a","key":"tab"}])", &seq, &err_status) &&
        err_status == KEEVA_OP_ERR_FAILED);
  CHECK(!ParseInputStepsJson(R"([{"key":"tab","modifiers":0}])", &seq, &err_status) &&
        err_status == KEEVA_OP_ERR_FAILED);
  CHECK(!ParseInputStepsJson(R"([{"key":"tab","modifiers":16}])", &seq, &err_status) &&
        err_status == KEEVA_OP_ERR_FAILED);
  CHECK(!ParseInputStepsJson(R"([{"key":"clearField","modifiers":1}])", &seq, &err_status) &&
        err_status == KEEVA_OP_ERR_FAILED);
  CHECK(!ParseInputStepsJson(R"([{"char":"ab","modifiers":1}])", &seq, &err_status) &&
        err_status == KEEVA_OP_ERR_FAILED);
  CHECK(!ParseInputStepsJson(R"([{"char":"a"}])", &seq, &err_status) &&
        err_status == KEEVA_OP_ERR_FAILED);
  CHECK(!ParseInputStepsJson(R"([{"text":"a","modifiers":1}])", &seq, &err_status) &&
        err_status == KEEVA_OP_ERR_FAILED);
  CHECK(!ParseInputStepsJson(R"([{"delayMs":10,"modifiers":1}])", &seq, &err_status) &&
        err_status == KEEVA_OP_ERR_FAILED);
  CHECK(!ParseInputStepsJson(R"([{"delayMs":-5}])", &seq, &err_status) &&
        err_status == KEEVA_OP_ERR_FAILED);
  CHECK(!ParseInputStepsJson(R"([{"delayMs":1.5}])", &seq, &err_status) &&
        err_status == KEEVA_OP_ERR_FAILED);
  CHECK(!ParseInputStepsJson(R"([{"delayMs":999999999999}])", &seq, &err_status) &&
        err_status == KEEVA_OP_ERR_FAILED);
  CHECK(!ParseInputStepsJson(R"({"text":"not-array"})", &seq, &err_status) &&
        err_status == KEEVA_OP_ERR_FAILED);
  CHECK(!ParseInputStepsJson(R"([{"text":"a"}] trailing)", &seq, &err_status) &&
        err_status == KEEVA_OP_ERR_FAILED);

  // UTF-8 -> UTF-16 conversion including surrogate pair handling and rejection of invalid UTF-8.
  std::vector<uint16_t> units;
  CHECK(Utf8ToUtf16Units("", &units) && units.empty());
  CHECK(Utf8ToUtf16Units("A\xC3\xA9\xE4\xB8\xAD\xF0\x9F\x98\x80", &units));
  CHECK(units.size() == 5);
  CHECK(units[0] == 0x0041 && units[1] == 0x00E9 && units[2] == 0x4E2D &&
        units[3] == 0xD83D && units[4] == 0xDE00);
  CHECK(!Utf8ToUtf16Units("\xC0\xAF", &units) && units.empty());
  CHECK(!Utf8ToUtf16Units("\xE0\x80\xAF", &units) && units.empty());
  CHECK(!Utf8ToUtf16Units("\xED\xA0\x80", &units) && units.empty());
  CHECK(!Utf8ToUtf16Units("\xF4\x90\x80\x80", &units) && units.empty());
  CHECK(!Utf8ToUtf16Units("\xE4\xB8", &units) && units.empty());

  // Window handle decimal encoding/parsing.
  CHECK(FormatWindowHandleDecimal(123456u) == "123456");
  CHECK(ParseWindowHandleDecimal("123456") == std::optional<uintptr_t>(123456u));
  CHECK(!ParseWindowHandleDecimal("").has_value());
  CHECK(!ParseWindowHandleDecimal("0").has_value());
  CHECK(!ParseWindowHandleDecimal("-1").has_value());
  CHECK(!ParseWindowHandleDecimal("0x10").has_value());
  CHECK(!ParseWindowHandleDecimal("12a").has_value());
  CHECK(!ParseWindowHandleDecimal("999999999999999999999999999").has_value());

  // Executable basename and appName helpers.
  CHECK(ExtractExecutableBaseName(R"(C:\Program Files\Demo\Browser.exe)") == "Browser.exe");
  CHECK(ExtractExecutableBaseName("/opt/demo/app") == "app");
  CHECK(ExtractExecutableBaseName("keeva.exe") == "keeva.exe");
  CHECK(StripExeExtension("Browser.EXE") == "Browser");
  CHECK(StripExeExtension("app") == "app");
  CHECK(StripExeExtension(".exe") == ".exe");

  // Target JSON escaping and encoding.
  AutoTypeWindowTarget full_target{"42", "Login \"Demo\"\n\\Site\t\x01", "chrome.exe", "chrome"};
  const std::string kExpectedFullTargetJson =
      R"({"windowHandle":"42","windowTitle":"Login \"Demo\"\n\\Site\t\u0001","appId":"chrome.exe","appName":"chrome"})";
  CHECK(EncodeAutoTypeTargetJson(full_target) == kExpectedFullTargetJson);
  AutoTypeWindowTarget minimal_target{"99", "Untitled", std::nullopt, std::nullopt};
  CHECK(EncodeAutoTypeTargetJson(minimal_target) ==
        R"({"windowHandle":"99","windowTitle":"Untitled","appId":null,"appName":null})");

  // Secure wipe helpers.
  std::string secret = "synthetic-secret";
  AutoTypeWipeString(secret);
  CHECK(secret.empty());
  std::vector<uint16_t> secret_u16{0x0041, 0x0042};
  AutoTypeWipeUtf16(secret_u16);
  CHECK(secret_u16.empty());

  // UIPI integrity-level decision rules.
  using autotype_win32::kIntegrityHighRid;
  using autotype_win32::kIntegrityLowRid;
  using autotype_win32::kIntegrityMediumRid;
  using autotype_win32::kIntegritySystemRid;
  CHECK(EvaluateUipiAccess(kIntegrityMediumRid, kIntegrityMediumRid, false) ==
        UipiAccessDecision::kAllowed);
  CHECK(EvaluateUipiAccess(kIntegrityMediumRid, kIntegrityLowRid, false) ==
        UipiAccessDecision::kAllowed);
  CHECK(EvaluateUipiAccess(kIntegrityHighRid, kIntegrityMediumRid, false) ==
        UipiAccessDecision::kAllowed);
  CHECK(EvaluateUipiAccess(kIntegrityMediumRid, kIntegrityHighRid, false) ==
        UipiAccessDecision::kDenied);
  CHECK(EvaluateUipiAccess(kIntegrityMediumRid, kIntegritySystemRid, false) ==
        UipiAccessDecision::kDenied);
  CHECK(EvaluateUipiAccess(kIntegrityMediumRid, std::nullopt, true) ==
        UipiAccessDecision::kDenied);
  CHECK(EvaluateUipiAccess(kIntegrityMediumRid, kIntegrityHighRid, false, true) ==
        UipiAccessDecision::kAllowed);
  CHECK(EvaluateUipiAccess(kIntegrityMediumRid, std::nullopt, true, true) ==
        UipiAccessDecision::kAllowed);
  CHECK(EvaluateUipiAccess(std::nullopt, kIntegrityHighRid, false) ==
        UipiAccessDecision::kUnknown);
  CHECK(EvaluateUipiAccess(kIntegrityMediumRid, std::nullopt, false) ==
        UipiAccessDecision::kUnknown);
}

}  // namespace

int main() {
  TempDir dir;
  TestResolveRootHelloOwner();
  TestHelloForegroundAndRestorePolicies();
  TestApplicationSupportDirectory();
  TestPortableApplicationSupportAndSecureStoreDirectories(dir);
  TestReferenceRoundtripAndInvalid();
  TestReadFileBoundsReadonlyAndDirectory(dir);
  TestWriteNewFileAndAtomicReplace(dir);
  TestDropHandlesAndUrlValidation(dir);
  TestClipboardTextAndImages();
  TestSingleInstanceGuard();
  TestIconResourceFrames(KEEVA_WINDOWS_APP_ICON_PATH, {16, 24, 32, 48, 64, 256});
  TestIconResourceFrames(KEEVA_WINDOWS_TRAY_ICON_PATH, {16, 20, 24, 32, 48});
  TestWindowMinimizedSizingAndIcons();
  TestWindowReentrantChildDestroyDuringOnDestroy();
  TestWindowActivatePreservesMaximizedAndClearsTopmost();
  TestWindowInactiveActivateDoesNotFocusChild();
  {
    const HWND fake_child = reinterpret_cast<HWND>(static_cast<uintptr_t>(1));
    CHECK(!ShouldFocusChildOnActivate(MAKEWPARAM(WA_ACTIVE, 0), false, fake_child));
    CHECK(!ShouldFocusChildOnActivate(MAKEWPARAM(WA_CLICKACTIVE, 0), false, fake_child));
    CHECK(!ShouldFocusChildOnActivate(MAKEWPARAM(WA_INACTIVE, 0), true, fake_child));
    CHECK(!ShouldFocusChildOnActivate(MAKEWPARAM(WA_ACTIVE, 1), true, fake_child));
    CHECK(!ShouldFocusChildOnActivate(MAKEWPARAM(WA_ACTIVE, 0), true, nullptr));
    CHECK(ShouldFocusChildOnActivate(MAKEWPARAM(WA_ACTIVE, 0), true, fake_child));
  }
  TestTrayIconPresentation();
  TestScreenCaptureEncoderAndDisplaySelection();
  TestWebAuthValidationAndLifecycle();
  TestSecureStoreDekRecordsAndPolicies(dir);
  TestSecureStorePolicyBackendRouting(dir);
  // IPC framing, launch protocol, and peer verification tests moved to crates/keeva_native_host.
  TestWindowBoundsHooksAndWorkAreaClamping();
  TestInstallPackageValidationAndCommandLine();
  TestAutoTypeParsingAndMappings();
  if (g_failures > 0) {
    std::fprintf(stderr, "Total failures: %d\n", g_failures);
    return 1;
  }
  std::printf("All Windows host unit tests passed.\n");
  return 0;
}
