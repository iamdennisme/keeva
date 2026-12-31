#include <fcntl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <cerrno>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <type_traits>
#include <vector>

#include "../../../crates/keeva_facade/include/keeva_host.h"
#include "autotype_host.h"
#include "clipboard_store.h"
#include "file_store.h"
#include "rust_host.h"
#include "screen_capture.h"
#include "secure_store.h"
#include "theme_policy.h"
#include "tray_icon.h"
#include "utils.h"
#include "web_auth.h"
#include "window_chrome.h"
#include "window_chrome_geometry.h"

namespace {

using namespace keeva::linux_host;

int g_failures = 0;

void Check(bool condition, const char* expr, int line) {
  if (!condition) {
    std::fprintf(stderr, "FAIL line %d: %s\n", line, expr);
    ++g_failures;
  }
}

#define CHECK(expr) Check((expr), #expr, __LINE__)

struct TempDir {
  std::string path;

  TempDir() {
    static std::atomic<uint64_t> counter{1};
    path = "/tmp/keeva_linux_test_" + std::to_string(::getpid()) + "_" +
           std::to_string(counter.fetch_add(1));
    CHECK(::mkdir(path.c_str(), 0700) == 0);
  }

  ~TempDir() {
    Cleanup(path);
  }

  std::string Child(const std::string& name) const {
    return path + "/" + name;
  }

 private:
  static void Cleanup(const std::string& target) {
    // Simple non-recursive cleanup for our flat test temp dirs.
    std::string cmd = "rm -rf '" + target + "'";
    const int rc = ::system(cmd.c_str());
    (void)rc;
  }
};

class MockSecretBackend final : public SecretStoreBackend {
 public:
  std::map<std::string, std::string> store;
  std::vector<std::string> extra_list_entries;
  bool fail_unavailable = false;

  FileResult<bool> Put(std::string_view account, std::string_view encoded_secret) override {
    if (fail_unavailable) return FileResult<bool>::Err("unavailable");
    store[std::string(account)] = std::string(encoded_secret);
    return FileResult<bool>::Ok(true);
  }

  FileResult<std::string> Get(std::string_view account) override {
    if (fail_unavailable) return FileResult<std::string>::Err("unavailable");
    auto it = store.find(std::string(account));
    if (it == store.end()) return FileResult<std::string>::Err("notFound");
    return FileResult<std::string>::Ok(it->second);
  }

  FileResult<bool> Delete(std::string_view account) override {
    if (fail_unavailable) return FileResult<bool>::Err("unavailable");
    store.erase(std::string(account));
    return FileResult<bool>::Ok(true);
  }

  FileResult<std::vector<std::string>> List() override {
    if (fail_unavailable) return FileResult<std::vector<std::string>>::Err("unavailable");
    std::vector<std::string> keys;
    for (const auto& [k, _] : store) {
      keys.push_back(k);
    }
    for (const auto& k : extra_list_entries) {
      keys.push_back(k);
    }
    return FileResult<std::vector<std::string>>::Ok(std::move(keys));
  }
};

void TestUtilsAndBase64() {
  std::string secret = "synthetic-secret-value";
  SecureWipe(secret);
  CHECK(secret.empty());

  const std::vector<uint8_t> raw = {0x00, 0x01, 0x7F, 0x80, 0xFE, 0xFF, 0x42};
  const std::string encoded = Base64Encode(raw);
  auto decoded = Base64Decode(encoded);
  CHECK(decoded.has_value());
  CHECK(*decoded == raw);
  CHECK(!Base64Decode("bad!").has_value());
  CHECK(!Base64Decode("abc").has_value());
  CHECK(Base64Decode("")->empty());

  TempDir tmp;
  const std::string priv = tmp.Child("private_dir");
  auto ensured = EnsurePrivateDirectory(priv);
  CHECK(ensured.ok());
  struct stat st{};
  CHECK(::lstat(priv.c_str(), &st) == 0);
  CHECK((st.st_mode & 0777) == 0700);

  // Symlink directory must be rejected (Linux returns ENOTDIR for O_DIRECTORY|O_NOFOLLOW).
  const std::string sym = tmp.Child("sym_dir");
  CHECK(::symlink(priv.c_str(), sym.c_str()) == 0);
  auto sym_res = EnsurePrivateDirectory(sym);
  CHECK(!sym_res.ok());
  CHECK(sym_res.error->code == "permissionDenied");
}

void TestFileStore() {
  TempDir tmp;
  SaveGrantStore grants;
  const std::string target = tmp.Child("sample.bin");

  auto grant = grants.CreateGrant(target);
  CHECK(grant.ok());
  CHECK(grant.value->display_name == "sample.bin");
  CHECK(grant.value->directory == tmp.path);
  CHECK(grant.value->destination_identity.has_value());
  CHECK(grant.value->destination_identity->scope == "linux-dest");
  CHECK(!grant.value->destination_identity->value.empty());

  auto same_target_grant = grants.CreateGrant(tmp.path + "/./sample.bin");
  CHECK(same_target_grant.ok());
  CHECK(same_target_grant.value->destination_identity.has_value());
  CHECK(same_target_grant.value->destination_identity->value ==
        grant.value->destination_identity->value);
  grants.DiscardGrant(same_target_grant.value->token);

  auto other_target_grant = grants.CreateGrant(tmp.Child("other.bin"));
  CHECK(other_target_grant.ok());
  CHECK(other_target_grant.value->destination_identity.has_value());
  CHECK(other_target_grant.value->destination_identity->value !=
        grant.value->destination_identity->value);
  grants.DiscardGrant(other_target_grant.value->token);

  const std::vector<uint8_t> v1 = {'v', '1', '-', 'd', 'a', 't', 'a'};
  auto created = WriteExclusiveNewFile(grants, grant.value->token, v1);
  CHECK(created.ok());
  CHECK(created.value->identity.has_value());
  CHECK(created.value->identity->scope == "linux-inode");

  // Reusing consumed grant must fail with notFound.
  auto reused = WriteExclusiveNewFile(grants, grant.value->token, v1);
  CHECK(!reused.ok());
  CHECK(reused.error->code == "notFound");

  // Creating grant for existing path must fail with alreadyExists.
  auto dup_grant = grants.CreateGrant(target);
  CHECK(!dup_grant.ok());
  CHECK(dup_grant.error->code == "alreadyExists");

  // Bounded read success and tooLarge rejection.
  auto read_ok = ReadBoundedFile(target, 64);
  CHECK(read_ok.ok());
  CHECK(read_ok.value->bytes == v1);
  CHECK(read_ok.value->identity.has_value());
  auto read_small = ReadBoundedFile(target, 3);
  CHECK(!read_small.ok());
  CHECK(read_small.error->code == "tooLarge");

  // Symlink read rejection.
  const std::string sym_file = tmp.Child("sym.bin");
  CHECK(::symlink(target.c_str(), sym_file.c_str()) == 0);
  auto read_sym = ReadBoundedFile(sym_file, 64);
  CHECK(!read_sym.ok());
  CHECK(read_sym.error->code == "permissionDenied");

  // Atomic replace changes inode identity and updates bytes.
  const std::vector<uint8_t> v2 = {'v', '2', '-', 'r', 'e', 'p', 'l', 'a', 'c', 'e', 'd'};
  auto replaced = AtomicReplaceFile(target, v2);
  CHECK(replaced.ok());
  CHECK(replaced.value->scope == "linux-inode");
  CHECK(replaced.value->value != created.value->identity->value);
  auto read_v2 = ReadBoundedFile(target, 64);
  CHECK(read_v2.ok());
  CHECK(read_v2.value->bytes == v2);

  // Read-only (0400) file must refuse atomic replace with permissionDenied.
  const std::string ro_target = tmp.Child("readonly.bin");
  auto ro_grant = grants.CreateGrant(ro_target);
  CHECK(ro_grant.ok());
  CHECK(WriteExclusiveNewFile(grants, ro_grant.value->token, v1).ok());
  CHECK(::chmod(ro_target.c_str(), 0400) == 0);
  auto ro_replace = AtomicReplaceFile(ro_target, v2);
  CHECK(!ro_replace.ok());
  CHECK(ro_replace.error->code == "permissionDenied");
  auto ro_read = ReadBoundedFile(ro_target, 64);
  CHECK(ro_read.ok() && ro_read.value->bytes == v1);
  CHECK(::chmod(ro_target.c_str(), 0600) == 0);

  // Dropped file handles reject symlinks and are single-use.
  DroppedFileHandles drops;
  CHECK(!drops.RegisterDrop(sym_file).ok());
  auto drop_h = drops.RegisterDrop(target);
  CHECK(drop_h.ok());
  auto taken = drops.TakeDrop(*drop_h.value);
  CHECK(taken.ok() && *taken.value == target);
  CHECK(!drops.TakeDrop(*drop_h.value).ok());

  // DroppedRegularFiles skips symlink and returns all regular files in order.
  const std::string target2 = tmp.Child("sample2.bin");
  auto grant2 = grants.CreateGrant(target2);
  CHECK(grant2.ok());
  CHECK(WriteExclusiveNewFile(grants, grant2.value->token, v2).ok());
  auto dropped = DroppedRegularFiles({sym_file, target, tmp.path, target2});
  CHECK(dropped.size() == 2 && dropped[0] == target && dropped[1] == target2);
}

void TestSecureStore() {
  auto mock = std::make_unique<MockSecretBackend>();
  auto* raw_mock = mock.get();
  LinuxSecureStore store(std::move(mock));

  CHECK(store.BiometricCapability().empty());

  const std::vector<uint8_t> secret = {1, 2, 3, 4, 5, 250, 255};
  // Unsupported policies must fail closed as unavailable.
  CHECK(store.Put("acct1", secret, "biometricProtected").error->code == "unavailable");
  CHECK(store.Put("acct1", secret, "unknownPolicy").error->code == "unavailable");

  CHECK(store.Put("acct1", secret, "deviceUnlocked").ok());
  auto got = store.Get("acct1");
  CHECK(got.ok() && *got.value == secret);

  // Corrupt base64 fails cleanly.
  raw_mock->store["corrupt"] = "not!valid!base64";
  CHECK(store.Get("corrupt").error->code == "failed");
  raw_mock->store.erase("corrupt");

  // List skips empty and corrupt account entries.
  raw_mock->extra_list_entries = {"", "bad\x01name", "has\nnewline", std::string(513, 'a')};
  auto list = store.List();
  CHECK(list.ok() && list.value->size() == 1 && (*list.value)[0] == "acct1");
  raw_mock->extra_list_entries.clear();

  // Delete is idempotent for missing items.
  CHECK(store.Delete("acct1").ok());
  CHECK(store.Delete("acct1").ok());
  CHECK(store.Delete("never-existed").ok());
  CHECK(store.Get("acct1").error->code == "notFound");

  raw_mock->fail_unavailable = true;
  CHECK(store.Put("acct2", secret, "deviceUnlocked").error->code == "unavailable");
  CHECK(store.List().error->code == "unavailable");

  // Real LibsecretBackend returns unavailable (never crashes or silently leaks) without D-Bus.
  auto real_store = LinuxSecureStore::CreateDefault();
  CHECK(real_store->BiometricCapability().empty());
  auto real_list = real_store->List();
  CHECK(!real_list.ok() || real_list.value.has_value());
}

void TestClipboardAndScreenPng() {
  ClipboardOwnershipTracker tracker;
  const std::string t1 = tracker.RecordWrite("synthetic-secret-1", true);
  CHECK(!t1.empty());
  CHECK(tracker.IsOwnedConcealed(1));
  CHECK(tracker.ReadOwnedText(1).value_or("") == "synthetic-secret-1");

  bool clear_os = false;
  CHECK(tracker.CheckAndClearToken("not-a-number", &clear_os) == ClipboardClearStatus::kFailed);
  CHECK(!clear_os);
  CHECK(tracker.CheckAndClearToken("999", &clear_os) == ClipboardClearStatus::kOwnerChanged);
  CHECK(!clear_os);
  CHECK(tracker.CheckAndClearToken(t1, &clear_os) == ClipboardClearStatus::kCleared);
  CHECK(clear_os);
  CHECK(tracker.CheckAndClearToken(t1, &clear_os) == ClipboardClearStatus::kOwnerChanged);
  CHECK(!clear_os);

  const std::string t2 = tracker.RecordWrite("synthetic-secret-2", false);
  CHECK(!tracker.IsOwnedConcealed(2));
  tracker.OnExternalClear(2);
  CHECK(tracker.CheckAndClearToken(t2, &clear_os) == ClipboardClearStatus::kOwnerChanged);
  CHECK(!clear_os);

  // PNG encoding (RGBA & grayscale) + overflow guard.
  std::vector<uint8_t> rgba(4 * 4 * 4, 180);
  auto png = EncodeBoundedPng(rgba.data(), 4, 4, 16, true, false, 64, 4096);
  CHECK(png.ok());
  CHECK(png.value->size() > 8 && (*png.value)[0] == 137 && (*png.value)[1] == 'P');
  auto gray = EncodeBoundedGrayscalePng(rgba.data(), 4, 4, 16, true, 64, 4096);
  CHECK(gray.ok());
  CHECK(gray.value->size() > 8 && (*gray.value)[0] == 137 && (*gray.value)[1] == 'P');
  auto tiny = EncodeBoundedGrayscalePng(rgba.data(), 4, 4, 16, true, 64, 10);
  CHECK(!tiny.ok() && tiny.error->code == "tooLarge");

  auto roundtrip = ProcessClipboardImageBytes(*png.value, 64, 4096);
  CHECK(roundtrip.ok() && roundtrip.value->size() > 8);

  // Oversize encoded PNG must return tooLarge (both direct and via ProcessClipboardImageBytes).
  auto png_too_large = EncodeBoundedPng(rgba.data(), 4, 4, 16, true, false, 64, 10);
  CHECK(!png_too_large.ok() && png_too_large.error->code == "tooLarge");
  auto proc_too_large = ProcessClipboardImageBytes(*png.value, 64, 10);
  CHECK(!proc_too_large.ok() && proc_too_large.error->code == "tooLarge");

  // Off-main-thread CapturedClipboardImage encoding and safe buffer wipe on teardown.
  CapturedClipboardImage captured;
  captured.width = 4;
  captured.height = 4;
  captured.stride_bytes = 16;
  captured.has_alpha = true;
  captured.pixels = rgba;
  auto cap_png = EncodeCapturedClipboardImage(captured, false, 64, 4096);
  CHECK(cap_png.ok() && cap_png.value->size() > 8);
  auto cap_too_large = EncodeCapturedClipboardImage(captured, false, 64, 10);
  CHECK(!cap_too_large.ok() && cap_too_large.error->code == "tooLarge");

  // ClipboardPayload lifetime: detaching state clears secret and prevents UAF after owner drop.
  auto state = std::make_shared<ClipboardState>();
  std::string payload_token;
  uint64_t payload_gen = 0;
  {
    std::lock_guard<std::mutex> lock(state->mutex);
    payload_token = state->tracker.RecordWrite("synthetic-payload-secret", true);
    payload_gen = state->tracker.current_generation();
  }
  auto* payload = new ClipboardPayload{state, payload_gen};
  CHECK(payload->IsConcealed());
  CHECK(payload->ReadText().value_or("") == "synthetic-payload-secret");
  state->Detach();
  state.reset();  // Simulate LinuxClipboardStore destruction before clear_func fires.
  CHECK(!payload->IsConcealed());
  CHECK(!payload->ReadText().has_value());
  payload->NotifyExternalClear();
  delete payload;
  CHECK(!payload_token.empty());

  auto dims = ComputeBoundedDimensions(2000, 1000, 500);
  CHECK(dims.has_value() && dims->first == 500 && dims->second == 250);
  CHECK(!ComputeBoundedDimensions(0, 100, 500).has_value());
}

void TestWebAuthAndTray() {
  CHECK(IsValidCustomCallbackScheme("keeva"));
  CHECK(!IsValidCustomCallbackScheme("https"));
  CHECK(!IsValidCustomCallbackScheme("javascript"));
  CHECK(IsValidHttpsAuthUrl("https://auth.synthetic.invalid/oauth"));
  CHECK(!IsValidHttpsAuthUrl("http://auth.synthetic.invalid/oauth"));

  CHECK(IsValidHttpOrHttpsUrl("https://example.com"));
  CHECK(IsValidHttpOrHttpsUrl("http://example.com:8080/path?q=1#frag"));
  CHECK(IsValidHttpOrHttpsUrl("HTTPS://EXAMPLE.COM/login"));
  CHECK(IsValidHttpOrHttpsUrl("http://[::1]:8080/api"));
  CHECK(IsValidHttpOrHttpsUrl("https://example.invalid/@user?next=a@b#sec"));
  CHECK(IsValidHttpOrHttpsUrl("https://example.com:1/path"));
  CHECK(IsValidHttpOrHttpsUrl("https://example.com:65535/path"));
  std::string max_len_url = "https://example.invalid/";
  max_len_url.append(16 * 1024 - 24, 'a');
  CHECK(max_len_url.size() == size_t{16 * 1024});
  CHECK(IsValidHttpOrHttpsUrl(max_len_url));
  CHECK(!IsValidHttpOrHttpsUrl(max_len_url + "a"));
  CHECK(!IsValidHttpOrHttpsUrl("https://user:pass@example.com/path"));
  CHECK(!IsValidHttpOrHttpsUrl("https://user@example.com/path"));
  CHECK(!IsValidHttpOrHttpsUrl("https://example.com/a\\b"));
  CHECK(!IsValidHttpOrHttpsUrl("https://example.com:0/path"));
  CHECK(!IsValidHttpOrHttpsUrl("https://example.com:00/path"));
  CHECK(!IsValidHttpOrHttpsUrl("https://example.com:65536/path"));
  CHECK(!IsValidHttpOrHttpsUrl("https://[::1]:0/path"));
  CHECK(!IsValidHttpOrHttpsUrl("https://[::1]:65536/path"));
  CHECK(!IsValidHttpOrHttpsUrl("https://[::1]extra/path"));
  CHECK(!IsValidHttpOrHttpsUrl("https://example.com:1:2/path"));
  CHECK(!IsValidHttpOrHttpsUrl(""));
  CHECK(!IsValidHttpOrHttpsUrl("file:///etc/passwd"));
  CHECK(!IsValidHttpOrHttpsUrl("javascript:alert(1)"));
  CHECK(!IsValidHttpOrHttpsUrl("data:text/html,<script>"));
  CHECK(!IsValidHttpOrHttpsUrl("ftp://example.com"));
  CHECK(!IsValidHttpOrHttpsUrl("https://"));
  CHECK(!IsValidHttpOrHttpsUrl("http://"));
  CHECK(!IsValidHttpOrHttpsUrl("https:///path"));
  CHECK(!IsValidHttpOrHttpsUrl("https://:8080/path"));
  CHECK(!IsValidHttpOrHttpsUrl("https://?query"));
  CHECK(!IsValidHttpOrHttpsUrl("https://#frag"));
  CHECK(!IsValidHttpOrHttpsUrl("https://user@/path"));
  CHECK(!IsValidHttpOrHttpsUrl("https://user@:8080/path"));
  CHECK(!IsValidHttpOrHttpsUrl("https://[]/path"));
  CHECK(!IsValidHttpOrHttpsUrl("https://[::1/path"));
  CHECK(!IsValidHttpOrHttpsUrl("https://evil.com\\@good.com"));
  CHECK(!IsValidHttpOrHttpsUrl("https://example.com:abc/path"));
  CHECK(!IsValidHttpOrHttpsUrl("https://a:b:c/path"));
  CHECK(!IsValidHttpOrHttpsUrl("https://exa mple.com/path"));
  CHECK(!IsValidHttpOrHttpsUrl("https://example.com\t/path"));
  CHECK(!IsValidHttpOrHttpsUrl("https://example.com\r\n/path"));
  CHECK(!IsValidHttpOrHttpsUrl(std::string_view("https://example.com\0ignored", 27)));

  const std::vector<std::string> args = {"--flag", "keeva://auth/dropbox?code=123"};
  CHECK(ExtractCallbackUriFromArgs(args).value_or("") == "keeva://auth/dropbox?code=123");
  const auto filtered = FilterOutCallbackUriArgs(args);
  CHECK(filtered.size() == 1 && filtered[0] == "--flag");

  WebAuthOutcome last_outcome;
  bool timer_started = false;
  bool timer_stopped = false;
  WebAuthController ctrl([](std::string_view) { return true; });
  ctrl.AttachTimers(
      [&](uint32_t) { timer_started = true; },
      [&]() { timer_stopped = true; });
  ctrl.Start("https://auth.synthetic.invalid/start", "keeva",
             [&](WebAuthOutcome o) { last_outcome = std::move(o); });
  CHECK(timer_started && ctrl.has_active());
  CHECK(!ctrl.HandleCallbackUri("other://callback"));
  CHECK(ctrl.HandleCallbackUri("keeva://auth/dropbox?code=ok"));
  CHECK(timer_stopped && !ctrl.has_active());
  CHECK(last_outcome.ok && last_outcome.callback_uri == "keeva://auth/dropbox?code=ok");

  CHECK(EscapeGtkMenuMnemonic("Save_As") == "Save__As");
  CHECK(FormatTrayLabel("") == "Keeva");
  TrayItemPresentation pres;
  pres.actions.push_back(TrayAction{"a1", "Open", true, "ref-1", false});
  CHECK(pres.IsValid());
  CHECK(pres.EnabledReferenceForIndex(0).value_or("") == "ref-1");
  pres.actions.push_back(TrayAction{"a2", "Bad", true, "", false});
  CHECK(!pres.IsValid());
  // Calling IsAppIndicatorAvailable must not crash regardless of desktop environment.
  (void)TrayIconController::IsAppIndicatorAvailable();
  TrayIconController tray;
  CHECK(tray.SetPresentation(std::nullopt));
  tray.Remove();
}

void TestChromeGeometryAndThemePolicy() {
  const auto normal = ComputeImmersiveInsets(1120.0, false);
  CHECK(normal.extends_into_titlebar);
  CHECK(!normal.is_maximized);
  CHECK(normal.top_inset == 38.0);
  CHECK(normal.control_width == 118.0);
  CHECK(normal.control_height == 38.0);
  CHECK(normal.control_x == 1002.0);
  CHECK(normal.control_y == 0.0);

  const auto narrow = ComputeImmersiveInsets(80.0, false);
  CHECK(narrow.control_width == 80.0);
  CHECK(narrow.control_x == 0.0);

  // Caption control rect is excluded from resize edges.
  CHECK(!HitTestResizeEdge(1119.0, 0.0, 1120.0, 760.0, false, normal).has_value());
  CHECK(!HitTestResizeEdge(1010.0, 1.0, 1120.0, 760.0, false, normal).has_value());
  // Corners and borders hit expected edges.
  CHECK(HitTestResizeEdge(1.0, 1.0, 1120.0, 760.0, false, normal) == ResizeEdge::kNorthWest);
  CHECK(HitTestResizeEdge(500.0, 1.0, 1120.0, 760.0, false, normal) == ResizeEdge::kNorth);
  CHECK(HitTestResizeEdge(2.0, 300.0, 1120.0, 760.0, false, normal) == ResizeEdge::kWest);
  CHECK(HitTestResizeEdge(1118.0, 300.0, 1120.0, 760.0, false, normal) == ResizeEdge::kEast);
  CHECK(HitTestResizeEdge(2.0, 758.0, 1120.0, 760.0, false, normal) == ResizeEdge::kSouthWest);
  CHECK(HitTestResizeEdge(1118.0, 758.0, 1120.0, 760.0, false, normal) == ResizeEdge::kSouthEast);
  CHECK(HitTestResizeEdge(500.0, 758.0, 1120.0, 760.0, false, normal) == ResizeEdge::kSouth);
  // Interior and maximized window never resize.
  CHECK(!HitTestResizeEdge(500.0, 300.0, 1120.0, 760.0, false, normal).has_value());
  CHECK(!HitTestResizeEdge(1.0, 1.0, 1120.0, 760.0, true, normal).has_value());

  // Portal color-scheme takes precedence over theme suffix.
  CHECK(ResolveLinuxDarkPreference(1u, "prefer-light", false, "Breeze"));
  CHECK(!ResolveLinuxDarkPreference(2u, "prefer-dark", true, "Breeze-Dark"));
  // KDE Plasma dark mode with non-suffixed "Breeze" GTK theme.
  CHECK(ResolveLinuxDarkPreference(std::nullopt, "prefer-dark", true, "Breeze"));
  CHECK(ResolveLinuxDarkPreference(0u, std::nullopt, true, "Breeze"));
  CHECK(ResolveLinuxDarkPreference(std::nullopt, std::nullopt, std::nullopt, "Adwaita-dark"));
  CHECK(!ResolveLinuxDarkPreference(std::nullopt, std::nullopt, false, "Breeze"));

  const std::string dark_json = BuildFlutterSettingsJson(1.25, true, true);
  CHECK(dark_json ==
        "{\"textScaleFactor\":1.25,\"alwaysUse24HourFormat\":true,\"platformBrightness\":\"dark\"}");
  const std::string light_json = BuildFlutterSettingsJson(0.0, false, false);
  CHECK(light_json ==
        "{\"textScaleFactor\":0.5,\"alwaysUse24HourFormat\":false,\"platformBrightness\":\"light\"}");
}

void TestWindowBoundsAndHostAbi() {
  // Compile-time verification against crates/keeva_facade/include/keeva_host.h.
  static_assert(KEEVA_CLOSE_SCOPE_WINDOW == 0);
  static_assert(KEEVA_CLOSE_SCOPE_PROCESS == 1);
  static_assert(KEEVA_KEYCHAIN_POLICY_BIOMETRIC_PROTECTED == 0);
  static_assert(KEEVA_KEYCHAIN_POLICY_DEVICE_UNLOCKED == 1);
  static_assert(std::is_same_v<decltype(&keeva_host_begin_close_coordination), void (*)(uint32_t)>);
  static_assert(std::is_same_v<
                decltype(&keeva_host_load_window_bounds),
                bool (*)(int32_t*, int32_t*, int32_t*, int32_t*, bool*)>);
  static_assert(std::is_same_v<
                decltype(&keeva_host_save_window_bounds),
                void (*)(int32_t, int32_t, int32_t, int32_t, bool)>);
  static_assert(std::is_same_v<
                decltype(KeevaPlatformVTable::complete_termination),
                void (*)(void*)>);

  const WorkAreaRect monitor{0, 28, 1920, 1052};
  const WindowBounds inside{120, 80, 1280, 820, true};
  CHECK(ClampWindowBoundsToWorkArea(inside, monitor) == inside);

  const WindowBounds tiny{100, 100, 100, 120, false};
  const WindowBounds tiny_clamped = ClampWindowBoundsToWorkArea(tiny, monitor);
  CHECK(tiny_clamped.width == kMinWindowWidth);
  CHECK(tiny_clamped.height == kMinWindowHeight);
  CHECK(tiny_clamped.x == 100 && tiny_clamped.y == 100);
  CHECK(!tiny_clamped.maximized);

  const WindowBounds huge{500, 500, 3000, 2000, false};
  const WindowBounds huge_clamped = ClampWindowBoundsToWorkArea(huge, monitor);
  CHECK(huge_clamped.width == 1920 && huge_clamped.height == 1052);
  CHECK(huge_clamped.x == 0 && huge_clamped.y == 28);

  const WindowBounds offscreen{-200, 2000, 1120, 760, false};
  const WindowBounds offscreen_clamped = ClampWindowBoundsToWorkArea(offscreen, monitor);
  CHECK(offscreen_clamped.x == 0);
  CHECK(offscreen_clamped.y == 28 + 1052 - 760);

  const WindowBounds no_area{50, 60, 100, 100, true};
  const WindowBounds no_area_clamped = ClampWindowBoundsToWorkArea(no_area, std::nullopt);
  CHECK(no_area_clamped.width == kMinWindowWidth);
  CHECK(no_area_clamped.height == kMinWindowHeight);
  CHECK(no_area_clamped.x == 50 && no_area_clamped.y == 60 && no_area_clamped.maximized);

  const WorkAreaRect small_monitor{10, 20, 200, 150};
  const WindowBounds small_clamped = ClampWindowBoundsToWorkArea(inside, small_monitor);
  CHECK(small_clamped.x == 10 && small_clamped.y == 20);
  CHECK(small_clamped.width == 200 && small_clamped.height == 150);
}

struct ShadowExtent {
  double left = 0.0;
  double right = 0.0;
  double top = 0.0;
  double bottom = 0.0;

  bool operator==(const ShadowExtent& other) const {
    return left == other.left && right == other.right &&
           top == other.top && bottom == other.bottom;
  }
};

std::string ExtractRuleBoxShadow(const std::string& css, const std::vector<std::string>& selectors) {
  for (const auto& selector : selectors) {
    const size_t pos = css.find(selector);
    if (pos == std::string::npos) continue;
    const size_t brace_open = css.find('{', pos + selector.size());
    if (brace_open == std::string::npos) continue;
    const size_t brace_close = css.find('}', brace_open + 1);
    if (brace_close == std::string::npos) continue;
    const std::string body = css.substr(brace_open + 1, brace_close - brace_open - 1);
    const std::string key = "box-shadow:";
    const size_t key_pos = body.find(key);
    if (key_pos == std::string::npos) continue;
    const size_t semi = body.find(';', key_pos + key.size());
    if (semi == std::string::npos) continue;
    return body.substr(key_pos + key.size(), semi - (key_pos + key.size()));
  }
  return {};
}

ShadowExtent ParseBoxShadowExtent(const std::string& decl) {
  ShadowExtent extent;
  std::vector<std::string> layers;
  std::string current;
  int paren_depth = 0;
  for (char ch : decl) {
    if (ch == '(') ++paren_depth;
    else if (ch == ')' && paren_depth > 0) --paren_depth;
    if (ch == ',' && paren_depth == 0) {
      layers.push_back(current);
      current.clear();
    } else {
      current.push_back(ch);
    }
  }
  if (!current.empty()) layers.push_back(current);

  for (const auto& layer : layers) {
    std::vector<double> lengths;
    size_t i = 0;
    while (i < layer.size()) {
      if (layer[i] == '(') {
        int depth = 1;
        ++i;
        while (i < layer.size() && depth > 0) {
          if (layer[i] == '(') ++depth;
          else if (layer[i] == ')') --depth;
          ++i;
        }
        continue;
      }
      if ((layer[i] == '-' || layer[i] == '+' || (layer[i] >= '0' && layer[i] <= '9')) &&
          (i == 0 || layer[i - 1] == ' ' || layer[i - 1] == '\t' || layer[i - 1] == '\n')) {
        char* end = nullptr;
        const double val = std::strtod(layer.c_str() + i, &end);
        if (end != layer.c_str() + i) {
          const size_t next = static_cast<size_t>(end - layer.c_str());
          if (next + 2 <= layer.size() && layer[next] == 'p' && layer[next + 1] == 'x') {
            lengths.push_back(val);
            i = next + 2;
            continue;
          }
          if (val == 0.0) {
            lengths.push_back(0.0);
            i = next;
            continue;
          }
        }
      }
      ++i;
    }
    if (lengths.size() < 2) continue;
    const double dx = lengths[0];
    const double dy = lengths[1];
    const double blur = lengths.size() >= 3 ? lengths[2] : 0.0;
    const double spread = lengths.size() >= 4 ? lengths[3] : 0.0;
    extent.left = std::max(extent.left, blur + spread - dx);
    extent.right = std::max(extent.right, blur + spread + dx);
    extent.top = std::max(extent.top, blur + spread - dy);
    extent.bottom = std::max(extent.bottom, blur + spread + dy);
  }
  return extent;
}

void TestCsdBackdropShadowExtents() {
  g_autoptr(GtkCssProvider) provider = gtk_css_provider_new();
  g_autoptr(GError) err = nullptr;
  const gboolean ok = gtk_css_provider_load_from_data(provider, LinuxCsdStylesheet(), -1, &err);
  CHECK(ok == TRUE && err == nullptr);
  g_autofree gchar* raw_css = gtk_css_provider_to_string(provider);
  CHECK(raw_css != nullptr);
  const std::string css = raw_css != nullptr ? raw_css : "";

  const std::string active_shadow =
      ExtractRuleBoxShadow(css, {"window.keeva-csd decoration"});
  const std::string backdrop_shadow = ExtractRuleBoxShadow(
      css, {"window:backdrop.keeva-csd decoration", "window.keeva-csd:backdrop decoration"});
  CHECK(!active_shadow.empty());
  CHECK(!backdrop_shadow.empty());

  const ShadowExtent active_extent = ParseBoxShadowExtent(active_shadow);
  const ShadowExtent backdrop_extent = ParseBoxShadowExtent(backdrop_shadow);
  const bool active_nonzero =
      active_extent.left > 0.0 || active_extent.right > 0.0 ||
      active_extent.top > 0.0 || active_extent.bottom > 0.0;
  CHECK(active_nonzero);
  if (!(backdrop_extent == active_extent)) {
    std::fprintf(
        stderr,
        "CSD shadow extent mismatch: active=(%.1f,%.1f,%.1f,%.1f) backdrop=(%.1f,%.1f,%.1f,%.1f)\n",
        active_extent.left, active_extent.right, active_extent.top, active_extent.bottom,
        backdrop_extent.left, backdrop_extent.right, backdrop_extent.top, backdrop_extent.bottom);
  }
  CHECK(backdrop_extent == active_extent);

  if (gtk_init_check(nullptr, nullptr) == TRUE) {
    struct FocusAllocState {
      int last_x = -1;
      int last_y = -1;
      int last_w = 0;
      int last_h = 0;
      int changes = 0;
      GtkWindow* main_win = nullptr;
      GtkWindow* other_win = nullptr;
      GMainLoop* loop = nullptr;
    } state;

    GtkWidget* main_widget = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    state.main_win = GTK_WINDOW(main_widget);
    gtk_window_set_title(state.main_win, "keeva-test-main");
    gtk_window_set_default_size(state.main_win, 1120, 760);
    ConfigureFramelessWindow(state.main_win);
    GtkWidget* child = gtk_drawing_area_new();
    gtk_container_add(GTK_CONTAINER(state.main_win), child);
    g_signal_connect(
        child,
        "size-allocate",
        G_CALLBACK(+[](GtkWidget*, GtkAllocation* a, gpointer d) {
          auto* s = static_cast<FocusAllocState*>(d);
          if (s->last_w != 0 &&
              (a->width != s->last_w || a->height != s->last_h ||
               a->x != s->last_x || a->y != s->last_y)) {
            ++s->changes;
          }
          s->last_x = a->x;
          s->last_y = a->y;
          s->last_w = a->width;
          s->last_h = a->height;
        }),
        &state);
    gtk_widget_show(child);
    gtk_widget_show(main_widget);

    state.loop = g_main_loop_new(nullptr, FALSE);
    g_timeout_add(
        180,
        +[](gpointer d) -> gboolean {
          auto* s = static_cast<FocusAllocState*>(d);
          s->other_win = GTK_WINDOW(gtk_window_new(GTK_WINDOW_TOPLEVEL));
          gtk_window_set_default_size(s->other_win, 300, 200);
          gtk_widget_show(GTK_WIDGET(s->other_win));
          gtk_window_present(s->other_win);
          return G_SOURCE_REMOVE;
        },
        &state);
    g_timeout_add(
        380,
        +[](gpointer d) -> gboolean {
          auto* s = static_cast<FocusAllocState*>(d);
          if (s->other_win != nullptr) {
            gtk_widget_destroy(GTK_WIDGET(s->other_win));
            s->other_win = nullptr;
          }
          gtk_window_present(s->main_win);
          return G_SOURCE_REMOVE;
        },
        &state);
    g_timeout_add(
        600,
        +[](gpointer d) -> gboolean {
          auto* s = static_cast<FocusAllocState*>(d);
          g_main_loop_quit(s->loop);
          return G_SOURCE_REMOVE;
        },
        &state);
    g_main_loop_run(state.loop);
    g_main_loop_unref(state.loop);
    if (state.other_win != nullptr) {
      gtk_widget_destroy(GTK_WIDGET(state.other_win));
    }
    gtk_widget_destroy(main_widget);
    while (gtk_events_pending()) gtk_main_iteration();
    CHECK(state.last_w == 1120 && state.last_h == 760);
    if (state.changes != 0) {
      std::fprintf(stderr, "Unexpected child allocation changes across focus transition: %d\n",
                   state.changes);
    }
    CHECK(state.changes == 0);
  }
}

}  // namespace

void TestAutoTypeHelpers() {
  // Wipe helper clears buffer contents.
  std::string secret = "synthetic-autotype-secret";
  AutoTypeWipeString(secret);
  CHECK(secret.empty());

  // HotkeyKey -> X11 keysym mapping.
  CHECK(HotkeyKeyToX11Keysym("a").value_or(0) == 0x0061u);
  CHECK(HotkeyKeyToX11Keysym("z").value_or(0) == 0x007au);
  CHECK(HotkeyKeyToX11Keysym("digit0").value_or(0) == 0x0030u);
  CHECK(HotkeyKeyToX11Keysym("digit9").value_or(0) == 0x0039u);
  CHECK(HotkeyKeyToX11Keysym("backquote").value_or(0) == 0x0060u);
  CHECK(HotkeyKeyToX11Keysym("space").value_or(0) == 0x0020u);
  CHECK(HotkeyKeyToX11Keysym("f1").value_or(0) == 0xffbeu);
  CHECK(HotkeyKeyToX11Keysym("f12").value_or(0) == 0xffc9u);
  CHECK(!HotkeyKeyToX11Keysym("f0").has_value());
  CHECK(!HotkeyKeyToX11Keysym("f01").has_value());
  CHECK(!HotkeyKeyToX11Keysym("f13").has_value());
  CHECK(!HotkeyKeyToX11Keysym("A").has_value());
  CHECK(!HotkeyKeyToX11Keysym("enter").has_value());

  // InputKey -> X11 keysym mapping.
  CHECK(ParseInputKeyWireName("tab") == AutoTypeKey::kTab);
  CHECK(InputKeyToX11Keysym(AutoTypeKey::kTab).value_or(0) == 0xff09u);
  CHECK(InputKeyToX11Keysym(AutoTypeKey::kEnter).value_or(0) == 0xff0du);
  CHECK(InputKeyToX11Keysym(AutoTypeKey::kSpace).value_or(0) == 0x0020u);
  CHECK(InputKeyToX11Keysym(AutoTypeKey::kBackspace).value_or(0) == 0xff08u);
  CHECK(InputKeyToX11Keysym(AutoTypeKey::kDelete).value_or(0) == 0xffffu);
  CHECK(InputKeyToX11Keysym(AutoTypeKey::kEscape).value_or(0) == 0xff1bu);
  CHECK(InputKeyToX11Keysym(AutoTypeKey::kUp).value_or(0) == 0xff52u);
  CHECK(InputKeyToX11Keysym(AutoTypeKey::kDown).value_or(0) == 0xff54u);
  CHECK(InputKeyToX11Keysym(AutoTypeKey::kLeft).value_or(0) == 0xff51u);
  CHECK(InputKeyToX11Keysym(AutoTypeKey::kRight).value_or(0) == 0xff53u);
  CHECK(InputKeyToX11Keysym(AutoTypeKey::kHome).value_or(0) == 0xff50u);
  CHECK(InputKeyToX11Keysym(AutoTypeKey::kEnd).value_or(0) == 0xff57u);
  CHECK(ParseInputKeyWireName("insert") == AutoTypeKey::kInsert);
  CHECK(InputKeyToX11Keysym(AutoTypeKey::kInsert).value_or(0) == 0xff63u);
  CHECK(ParseInputKeyWireName("pageUp") == AutoTypeKey::kPageUp);
  CHECK(InputKeyToX11Keysym(AutoTypeKey::kPageUp).value_or(0) == 0xff55u);
  CHECK(ParseInputKeyWireName("pageDown") == AutoTypeKey::kPageDown);
  CHECK(InputKeyToX11Keysym(AutoTypeKey::kPageDown).value_or(0) == 0xff56u);
  CHECK(ParseInputKeyWireName("f1") == AutoTypeKey::kF1);
  CHECK(InputKeyToX11Keysym(AutoTypeKey::kF1).value_or(0) == 0xffbeu);
  CHECK(ParseInputKeyWireName("f16") == AutoTypeKey::kF16);
  CHECK(InputKeyToX11Keysym(AutoTypeKey::kF16).value_or(0) == 0xffcdu);
  CHECK(ParseInputKeyWireName("clearField") == AutoTypeKey::kClearField);
  CHECK(!InputKeyToX11Keysym(AutoTypeKey::kClearField).has_value());
  CHECK(!ParseInputKeyWireName("unknownKey").has_value());

  // Hotkey JSON parsing & validation.
  ParsedHotkey hk;
  CHECK(ParseHotkeyJson(R"({"modifiers":3,"key":"a"})", &hk));
  CHECK(hk.modifiers == (kHotkeyModCtrl | kHotkeyModAlt));
  CHECK(hk.key == "a");
  CHECK(hk.keysym == 0x0061u);
  CHECK(ParseHotkeyJson(R"({"key":"f10","modifiers":12})", &hk));
  CHECK(hk.modifiers == (kHotkeyModShift | kHotkeyModMeta));
  CHECK(hk.keysym == 0xffc7u);
  CHECK(!ParseHotkeyJson(R"({"modifiers":0,"key":"a"})", &hk));
  CHECK(!ParseHotkeyJson(R"({"modifiers":16,"key":"a"})", &hk));
  CHECK(!ParseHotkeyJson(R"({"modifiers":1,"key":"bad"})", &hk));
  CHECK(!ParseHotkeyJson(R"({"modifiers":1})", &hk));
  CHECK(!ParseHotkeyJson(R"({"key":"a"})", &hk));
  CHECK(!ParseHotkeyJson(R"({"modifiers":1,"key":"a","extra":true})", &hk));
  CHECK(!ParseHotkeyJson(R"({"modifiers":1,"key":"a"} trailing)", &hk));

  // Steps JSON parsing & validation (including surrogate pairs).
  std::vector<AutoTypeStep> steps;
  CHECK(ParseInputStepsJson(
      R"([{"key":"clearField"},{"text":"user\t\u00e9\ud83d\ude00"},{"key":"enter"},{"delayMs":50}])",
      &steps));
  CHECK(steps.size() == 4);
  CHECK(steps[0].kind == AutoTypeStepKind::kKey && steps[0].key == AutoTypeKey::kClearField);
  CHECK(steps[1].kind == AutoTypeStepKind::kText);
  CHECK(steps[1].text == "user\t\xC3\xA9\xF0\x9F\x98\x80");
  CHECK(steps[2].kind == AutoTypeStepKind::kKey && steps[2].key == AutoTypeKey::kEnter);
  CHECK(steps[3].kind == AutoTypeStepKind::kDelayMs && steps[3].delay_ms == 50u);
  WipeAutoTypeSteps(steps);
  CHECK(steps.empty());

  CHECK(ParseInputStepsJson("[]", &steps));
  CHECK(steps.empty());
  CHECK(ParseInputStepsJson(
      R"([{"key":"left","modifiers":5},{"char":"a","modifiers":1},{"key":"f16"}])", &steps));
  CHECK(steps.size() == 3);
  CHECK(steps[0].kind == AutoTypeStepKind::kKey && steps[0].key == AutoTypeKey::kLeft &&
        steps[0].modifiers == 5u);
  CHECK(steps[1].kind == AutoTypeStepKind::kChar && steps[1].codepoint == 'a' &&
        steps[1].modifiers == 1u);
  CHECK(steps[2].kind == AutoTypeStepKind::kKey && steps[2].key == AutoTypeKey::kF16 &&
        steps[2].modifiers == 0u);
  CHECK(!ParseInputStepsJson(R"([{"text":"ok","delayMs":1}])", &steps));
  CHECK(!ParseInputStepsJson(R"([{"key":"invalid"}])", &steps));
  CHECK(!ParseInputStepsJson(R"([{"key":"tab","modifiers":0}])", &steps));
  CHECK(!ParseInputStepsJson(R"([{"key":"tab","modifiers":16}])", &steps));
  CHECK(!ParseInputStepsJson(R"([{"key":"clearField","modifiers":1}])", &steps));
  CHECK(!ParseInputStepsJson(R"([{"char":"ab","modifiers":1}])", &steps));
  CHECK(!ParseInputStepsJson(R"([{"char":"a"}])", &steps));
  CHECK(!ParseInputStepsJson(R"([{"text":"a","modifiers":1}])", &steps));
  CHECK(!ParseInputStepsJson(R"([{"delayMs":10,"modifiers":1}])", &steps));
  CHECK(!ParseInputStepsJson(R"([{"delayMs":-1}])", &steps));
  CHECK(!ParseInputStepsJson(R"([{"text":"unterminated])", &steps));
  CHECK(!ParseInputStepsJson(R"([{}])", &steps));

  // UTF-8 decoding and Unicode keysym mapping.
  std::vector<uint32_t> cps;
  CHECK(DecodeUtf8Codepoints("A\xC3\xA9\xE4\xB8\xAD\xF0\x9F\x98\x80", &cps));
  CHECK(cps.size() == 4);
  CHECK(cps[0] == 0x41u && cps[1] == 0xE9u && cps[2] == 0x4E2Du && cps[3] == 0x1F600u);
  CHECK(UnicodeCodepointToX11Keysym(cps[0]) == 0x41u);
  CHECK(UnicodeCodepointToX11Keysym(cps[1]) == 0xE9u);
  CHECK(UnicodeCodepointToX11Keysym(cps[2]) == 0x01004E2Du);
  CHECK(UnicodeCodepointToX11Keysym(cps[3]) == 0x0101F600u);
  CHECK(UnicodeCodepointToX11Keysym('\t') == 0xff09u);
  CHECK(UnicodeCodepointToX11Keysym('\n') == 0xff0du);
  CHECK(UnicodeCodepointToX11Keysym(0x01u) == 0u);
  CHECK(!DecodeUtf8Codepoints("\xC0\xAF", &cps));       // overlong
  CHECK(!DecodeUtf8Codepoints("\xED\xA0\x80", &cps));   // surrogate
  CHECK(!DecodeUtf8Codepoints("\xF4\x90\x80\x80", &cps));  // > U+10FFFF
  CHECK(!DecodeUtf8Codepoints("\xE4\xB8", &cps));       // truncated

  // JSON escaping and target encoding.
  CHECK(AutoTypeJsonEscape("a\"b\\c\n\x01") == "\"a\\\"b\\\\c\\n\\u0001\"");
  AutoTypeTargetInfo target;
  target.window_handle = FormatX11WindowHandle(0x2a00042UL);
  target.window_title = "Login \"Demo\"\n";
  target.app_id = "firefox";
  target.app_name = std::nullopt;
  CHECK(target.window_handle == "0x2a00042");
  unsigned long parsed_xid = 0;
  CHECK(ParseX11WindowHandle("0x2a00042", &parsed_xid) && parsed_xid == 0x2a00042UL);
  CHECK(ParseX11WindowHandle("0XFF", &parsed_xid) && parsed_xid == 0xFFUL);
  CHECK(!ParseX11WindowHandle("0x0", &parsed_xid));
  CHECK(!ParseX11WindowHandle("1234", &parsed_xid));
  CHECK(!ParseX11WindowHandle("0x", &parsed_xid));
  CHECK(!ParseX11WindowHandle("0xzz", &parsed_xid));
  CHECK(EncodeAutoTypeTargetJson(target) ==
        R"({"windowHandle":"0x2a00042","windowTitle":"Login \"Demo\"\n","appId":"firefox","appName":null})");

  // ABI vtable verification.
  static_assert(std::is_same_v<
                decltype(KeevaPlatformVTable::set_global_hotkey),
                void (*)(void*, uint64_t, const char*)>);
  static_assert(std::is_same_v<
                decltype(KeevaPlatformVTable::input_injection_capability),
                void (*)(void*, uint64_t)>);
  static_assert(std::is_same_v<
                decltype(KeevaPlatformVTable::perform_input_sequence),
                void (*)(void*, uint64_t, const char*, const char*)>);
  static_assert(std::is_same_v<
                decltype(KeevaPlatformVTable::open_input_injection_settings),
                void (*)(void*, uint64_t)>);
  static_assert(std::is_same_v<
                decltype(&keeva_host_trigger_global_hotkey),
                void (*)(const char*)>);

  // Non-X11 fallback behavior check (always true on non-Linux / headless test without X11).
  LinuxAutoTypeHost host;
  CHECK(host.SetGlobalHotkey(std::nullopt) == AutoTypeStatus::kOk);

  // CapsLock compensation rules.
  CHECK(IsX11CapsLockAffectedKeysym('a'));
  CHECK(IsX11CapsLockAffectedKeysym('Z'));
  CHECK(IsX11CapsLockAffectedKeysym(0xE9u));  // é
  CHECK(IsX11CapsLockAffectedKeysym(0xC0u));  // À
  CHECK(!IsX11CapsLockAffectedKeysym(0xD7u)); // ×
  CHECK(!IsX11CapsLockAffectedKeysym(0xF7u)); // ÷
  CHECK(!IsX11CapsLockAffectedKeysym('5'));
  CHECK(!IsX11CapsLockAffectedKeysym('@'));
  CHECK(AdjustShiftForCapsLock('a', false, false, true));
  CHECK(!AdjustShiftForCapsLock('A', true, false, true));
  CHECK(!AdjustShiftForCapsLock('a', false, false, false));
  CHECK(!AdjustShiftForCapsLock('@', false, true, true));
  CHECK(!AdjustShiftForCapsLock('5', false, false, true));

  // Keysym lookup across columns 0..3 (including AltGr and Shift+AltGr) and exclusions.
  const int min_kc = 8;
  const int max_kc = 10;
  const int syms_per_kc = 4;
  std::vector<uint32_t> table = {
      'a', 0, '@', '{',   // kc 8
      '1', '!', 0, '}',   // kc 9
      0, 0, 0, 0,         // kc 10 (unused)
  };
  auto l0 = FindKeysymInTable(table.data(), min_kc, max_kc, syms_per_kc, 'a', true, {});
  CHECK(l0.found && l0.keycode == 8 && !l0.need_shift && !l0.need_altgr);
  auto l1 = FindKeysymInTable(table.data(), min_kc, max_kc, syms_per_kc, '!', true, {});
  CHECK(l1.found && l1.keycode == 9 && l1.need_shift && !l1.need_altgr);
  auto l2 = FindKeysymInTable(table.data(), min_kc, max_kc, syms_per_kc, '@', true, {});
  CHECK(l2.found && l2.keycode == 8 && !l2.need_shift && l2.need_altgr);
  auto l3 = FindKeysymInTable(table.data(), min_kc, max_kc, syms_per_kc, '{', true, {});
  CHECK(l3.found && l3.keycode == 8 && l3.need_shift && l3.need_altgr);
  CHECK(!FindKeysymInTable(table.data(), min_kc, max_kc, syms_per_kc, '@', false, {}).found);
  auto l_upper = FindKeysymInTable(table.data(), min_kc, max_kc, syms_per_kc, 'A', true, {});
  CHECK(l_upper.found && l_upper.keycode == 8 && l_upper.need_shift && !l_upper.need_altgr);
  CHECK(!FindKeysymInTable(table.data(), min_kc, max_kc, syms_per_kc, 'a', true, {8}).found);

  // Persistent scratch keymap pool: reconcile, reuse, LRU eviction, layout reclaim, restore.
  X11ScratchKeymapPool pool;
  const int p_min = 8;
  const int p_max = 25; // 18 unused keycodes -> capped at 16 slots
  const int p_spkc = 2;
  std::vector<uint32_t> p_table(static_cast<size_t>((p_max - p_min + 1) * p_spkc), 0u);
  pool.ReconcileWithTable(p_table.data(), p_min, p_max, p_spkc);
  uint8_t first_kc = 0;
  for (uint32_t i = 0; i < 16; ++i) {
    auto acq = pool.Acquire(0x01004E00u + i);
    CHECK(acq.ok && acq.needs_remap && !acq.evicted_prior);
    if (i == 0) first_kc = acq.keycode;
    pool.CommitMapping(acq.keycode, 0x01004E00u + i);
    p_table[static_cast<size_t>(acq.keycode - p_min) * p_spkc] = 0x01004E00u + i;
  }
  CHECK(pool.ExcludedKeycodes().size() == 16);
  auto reused = pool.Acquire(0x01004E00u);
  CHECK(reused.ok && !reused.needs_remap && !reused.evicted_prior && reused.keycode == first_kc);
  // Evicting now should pick the LRU (0x01004E01u, since 0x01004E00u was just reused).
  auto evict = pool.Acquire(0x01004E99u);
  CHECK(evict.ok && evict.needs_remap && evict.evicted_prior && evict.keycode != first_kc);
  pool.CommitMapping(evict.keycode, 0x01004E99u);
  p_table[static_cast<size_t>(evict.keycode - p_min) * p_spkc] = 0x01004E99u;
  // Simulate layout switch claiming `first_kc` for another keysym.
  p_table[static_cast<size_t>(first_kc - p_min) * p_spkc] = 'q';
  pool.ReconcileWithTable(p_table.data(), p_min, p_max, p_spkc);
  auto excluded_after = pool.ExcludedKeycodes();
  CHECK(std::find(excluded_after.begin(), excluded_after.end(), first_kc) == excluded_after.end());
  auto restore = pool.TakeRestoreEntries();
  CHECK(restore.size() == excluded_after.size());
  CHECK(pool.ExcludedKeycodes().empty());
}

int main() {
  TestUtilsAndBase64();
  TestFileStore();
  TestSecureStore();
  TestClipboardAndScreenPng();
  TestWebAuthAndTray();
  // IPC framing, launch protocol, and peer verification tests moved to crates/keeva_native_host.
  TestChromeGeometryAndThemePolicy();
  TestWindowBoundsAndHostAbi();
  TestCsdBackdropShadowExtents();
  TestAutoTypeHelpers();
  if (g_failures != 0) {
    std::fprintf(stderr, "Linux host tests failed: %d failure(s)\n", g_failures);
    return 1;
  }
  std::printf("Linux host tests passed.\n");
  return 0;
}
