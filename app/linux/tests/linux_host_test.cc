#include <fcntl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <unistd.h>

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
#include "clipboard_store.h"
#include "file_store.h"
#include "rust_host.h"
#include "screen_capture.h"
#include "secure_store.h"
#include "theme_policy.h"
#include "tray_icon.h"
#include "utils.h"
#include "web_auth.h"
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

void TestInstallPackageHelpers() {
  // Single-quote POSIX shell escaping.
  CHECK(ShellSingleQuote("/tmp/keeva.deb") == "'/tmp/keeva.deb'");
  CHECK(ShellSingleQuote("/tmp/it's a test.deb") == "'/tmp/it'\\''s a test.deb'");
  CHECK(ShellSingleQuote("/tmp/$(rm -rf /).tar.gz") == "'/tmp/$(rm -rf /).tar.gz'");
  CHECK(ShellSingleQuote("") == "''");

  // Package path validation.
  CHECK(ValidateLinuxPackagePath("/tmp/Keeva-1.2.0.tar.gz", "linux_tar_gz") ==
        LinuxPackageValidationError::kNone);
  CHECK(ValidateLinuxPackagePath("/tmp/keeva_1.2.0_amd64.deb", "linux_deb") ==
        LinuxPackageValidationError::kNone);
  CHECK(ValidateLinuxPackagePath("/tmp/keeva.dmg", "macos_dmg") ==
        LinuxPackageValidationError::kUnsupportedKind);
  CHECK(ValidateLinuxPackagePath("/tmp/keeva.deb", "") ==
        LinuxPackageValidationError::kUnsupportedKind);
  CHECK(ValidateLinuxPackagePath("", "linux_tar_gz") ==
        LinuxPackageValidationError::kInvalidPath);
  CHECK(ValidateLinuxPackagePath("relative/keeva.tar.gz", "linux_tar_gz") ==
        LinuxPackageValidationError::kInvalidPath);
  CHECK(ValidateLinuxPackagePath("//tmp/keeva.tar.gz", "linux_tar_gz") ==
        LinuxPackageValidationError::kInvalidPath);
  CHECK(ValidateLinuxPackagePath("/tmp/../keeva.tar.gz", "linux_tar_gz") ==
        LinuxPackageValidationError::kInvalidPath);
  CHECK(ValidateLinuxPackagePath("/tmp/keeva.deb", "linux_tar_gz") ==
        LinuxPackageValidationError::kInvalidPath);
  CHECK(ValidateLinuxPackagePath("/tmp/keeva.tar.gz", "linux_deb") ==
        LinuxPackageValidationError::kInvalidPath);
  CHECK(ValidateLinuxPackagePath("/tmp/bad\nname.deb", "linux_deb") ==
        LinuxPackageValidationError::kInvalidPath);
  CHECK(ValidateLinuxPackagePath(std::string_view("/tmp/bad\0.tar.gz", 16), "linux_tar_gz") ==
        LinuxPackageValidationError::kInvalidPath);
  CHECK(ValidateLinuxPackagePath("/tmp/del\x7f.deb", "linux_deb") ==
        LinuxPackageValidationError::kInvalidPath);

  // .deb install hint generation.
  CHECK(BuildLinuxDebInstallHint("/tmp/keeva_1.2.0.deb") ==
        "sudo apt install '/tmp/keeva_1.2.0.deb'");
  CHECK(BuildLinuxDebInstallHint("/tmp/user's build.deb") ==
        "sudo apt install '/tmp/user'\\''s build.deb'");

  // .tar.gz detached updater script generation.
  const std::string script =
      BuildLinuxTarGzUpdaterScript("/tmp/Keeva's-1.2.0.tar.gz", 4242);
  CHECK(script.rfind("#!/bin/sh\nset -eu\n", 0) == 0);
  CHECK(script.find("PID=4242\n") != std::string::npos);
  CHECK(script.find("ARCHIVE='/tmp/Keeva'\\''s-1.2.0.tar.gz'\n") != std::string::npos);
  CHECK(script.find("kill -0 \"$PID\"") != std::string::npos);
  CHECK(script.find("WORK=\"$(mktemp -d)\"") != std::string::npos);
  CHECK(script.find("[ ! -f \"$ARCHIVE\" ] || [ -L \"$ARCHIVE\" ]") != std::string::npos);
  CHECK(script.find("tar -xzf \"$ARCHIVE\" -C \"$WORK\"") != std::string::npos);
  CHECK(script.find("\"$WORK\"/Keeva-*/install.sh") != std::string::npos);
  CHECK(script.find("[ -f \"$candidate\" ] && [ ! -L \"$candidate\" ]") != std::string::npos);
  CHECK(script.find("bash \"$INSTALL_SH\"") != std::string::npos);
  CHECK(script.find("${XDG_DATA_HOME:-$HOME/.local/share}/keeva-app/keeva") != std::string::npos);
  CHECK(script.find("nohup \"$BIN\" >/dev/null 2>&1 </dev/null &") != std::string::npos);
  CHECK(script.find("rm -rf -- \"$WORK\"") != std::string::npos);
  CHECK(script.find("rm -f -- \"$SELF\"") != std::string::npos);
}

}  // namespace

int main() {
  TestUtilsAndBase64();
  TestFileStore();
  TestSecureStore();
  TestClipboardAndScreenPng();
  TestWebAuthAndTray();
  // IPC framing, launch protocol, and peer verification tests moved to crates/keeva_native_host.
  TestChromeGeometryAndThemePolicy();
  TestWindowBoundsAndHostAbi();
  TestInstallPackageHelpers();
  if (g_failures != 0) {
    std::fprintf(stderr, "Linux host tests failed: %d failure(s)\n", g_failures);
    return 1;
  }
  std::printf("Linux host tests passed.\n");
  return 0;
}
