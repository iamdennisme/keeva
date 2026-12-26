#include "my_application.h"

#include <flutter_linux/flutter_linux.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <memory>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

#include "clipboard_store.h"
#include "file_store.h"
#include "flutter/generated_plugin_registrant.h"
#include "platform_channel.h"
#include "rust_host.h"
#include "secure_store.h"
#include "system_events.h"
#include "theme_sync.h"
#include "tray_icon.h"
#include "utils.h"
#include "web_auth.h"
#include "window_chrome.h"
#include "window_manager.h"

static void activate_main_window_from_host(MyApplication* self);
static void hide_main_window_from_host(MyApplication* self);
static void disconnect_main_window_signals(MyApplication* self);
static void save_main_window_bounds(MyApplication* self);

namespace {

using keeva::linux_host::ApplicationSupportDirectory;
using keeva::linux_host::BeginWindowMoveDrag;
using keeva::linux_host::ClampWindowBoundsToWorkArea;
using keeva::linux_host::ComputeGtkWindowChromeInsets;
using keeva::linux_host::ConfigureFramelessWindow;
using keeva::linux_host::kDefaultWindowHeight;
using keeva::linux_host::kDefaultWindowWidth;
using keeva::linux_host::kMinWindowHeight;
using keeva::linux_host::kMinWindowWidth;
using keeva::linux_host::WindowBounds;
using keeva::linux_host::WorkAreaRect;
using keeva::linux_host::DroppedFileHandles;
using keeva::linux_host::DroppedRegularFiles;
using keeva::linux_host::ExtractCallbackUriFromArgs;
using keeva::linux_host::FilterOutCallbackUriArgs;
using keeva::linux_host::LinuxClipboardStore;
using keeva::linux_host::LinuxSecureStore;
using keeva::linux_host::LinuxThemeSync;
using keeva::linux_host::PlatformChannel;
using keeva::linux_host::PlatformWindowHost;
using keeva::linux_host::RegisterChromeWindow;
using keeva::linux_host::RustHost;
using keeva::linux_host::RustHostServices;
using keeva::linux_host::SaveGrantStore;
using keeva::linux_host::SecureWipe;
using keeva::linux_host::SystemEventMonitor;
using keeva::linux_host::TrayIconController;
using keeva::linux_host::UnregisterChromeWindow;
using keeva::linux_host::WebAuthController;
using keeva::linux_host::WindowChromeInsets;
using keeva::linux_host::WindowManager;

std::string NormalizeLocaleTag(std::string_view raw) {
  std::string out(raw);
  if (const size_t dot = out.find('.'); dot != std::string::npos) {
    out.resize(dot);
  }
  if (const size_t at = out.find('@'); at != std::string::npos) {
    out.resize(at);
  }
  std::replace(out.begin(), out.end(), '_', '-');
  if (out.empty() || out == "C" || out == "POSIX") {
    return "";
  }
  return out;
}

}  // namespace

std::string ResolveOsLocale() {
  for (const char* var : {"LC_ALL", "LC_MESSAGES", "LANG"}) {
    if (const char* val = ::getenv(var)) {
      auto normalized = NormalizeLocaleTag(val);
      if (!normalized.empty()) {
        return normalized;
      }
    }
  }
  const gchar* const* langs = g_get_language_names();
  if (langs != nullptr) {
    for (const gchar* const* it = langs; *it != nullptr; ++it) {
      auto normalized = NormalizeLocaleTag(*it);
      if (!normalized.empty()) {
        return normalized;
      }
    }
  }
  return "en";
}

namespace {

std::optional<WorkAreaRect> QueryMonitorWorkAreaForPoint(int32_t x, int32_t y) {
#if GTK_CHECK_VERSION(3, 22, 0)
  GdkDisplay* display = gdk_display_get_default();
  if (display == nullptr) {
    return std::nullopt;
  }
  GdkMonitor* monitor = gdk_display_get_monitor_at_point(display, x, y);
  if (monitor == nullptr) {
    monitor = gdk_display_get_primary_monitor(display);
  }
  if (monitor == nullptr && gdk_display_get_n_monitors(display) > 0) {
    monitor = gdk_display_get_monitor(display, 0);
  }
  if (monitor == nullptr) {
    return std::nullopt;
  }
  GdkRectangle rect{};
  gdk_monitor_get_workarea(monitor, &rect);
  if (rect.width <= 0 || rect.height <= 0) {
    return std::nullopt;
  }
  return WorkAreaRect{rect.x, rect.y, rect.width, rect.height};
#else
  (void)x;
  (void)y;
  return std::nullopt;
#endif
}

struct AppServices {
  std::shared_ptr<DroppedFileHandles> drops = std::make_shared<DroppedFileHandles>();
  std::shared_ptr<SaveGrantStore> grants = std::make_shared<SaveGrantStore>();
  std::shared_ptr<LinuxSecureStore> secure_store = LinuxSecureStore::CreateDefault();
  std::unique_ptr<LinuxClipboardStore> clipboard = std::make_unique<LinuxClipboardStore>();
  TrayIconController tray;
  WebAuthController web_auth;
  SystemEventMonitor system_events;
  WindowManager window_manager;
  RustHost rust_host;
  guint web_auth_timer_id = 0;

  void StopWebAuthTimer() {
    if (web_auth_timer_id != 0) {
      g_source_remove(web_auth_timer_id);
      web_auth_timer_id = 0;
    }
  }

  static gboolean OnWebAuthTimeout(gpointer user_data) {
    auto* self = static_cast<AppServices*>(user_data);
    if (self != nullptr) {
      self->web_auth_timer_id = 0;
      self->web_auth.OnTimeout();
    }
    return G_SOURCE_REMOVE;
  }
};

enum class MainEngineState { kHeadless, kRunning, kDraining };

class LinuxMainHost final : public PlatformWindowHost {
 public:
  LinuxMainHost(MyApplication* app, AppServices* services)
      : app_(app), services_(services) {}

  GtkWindow* GetWindow() const override { return window_; }
  FlEngine* GetEngine() const override { return engine_; }
  FlView* GetView() const { return view_; }

  void SetHandles(GtkWindow* window, FlEngine* engine, FlView* view) {
    window_ = window;
    engine_ = engine;
    view_ = view;
  }

  void ActivateMainWindow() override {
    activate_main_window_from_host(app_);
  }

  void ActivateWindow(std::string_view window_id) override;

  void HideMainWindow() override {
    hide_main_window_from_host(app_);
  }

  void HideAllWindowsForCapture() override;

  WindowChromeInsets GetWindowChromeInsets(std::string_view window_id) const override;

  void StartWindowDrag(std::string_view window_id) override;

  void PerformTitlebarDoubleClick(std::string_view window_id) override {
    PerformWindowControl(window_id, "maximize");
  }

  bool PerformWindowControl(std::string_view window_id, std::string_view action) override;

  void RestoreWindowsAfterCapture() override;

  void ApplyWindowPresentation(
      std::string_view window_id,
      const std::optional<std::string>& title,
      std::optional<double> min_width,
      std::optional<double> min_height,
      std::optional<uint32_t> background_argb) override;

  void RequestCloseWindow(std::string_view window_id) override;

  void CompleteApprovedClose() override;

  std::optional<int64_t> GetMainViewId() const override;

  std::optional<int64_t> OpenSettingsView(
      const std::optional<std::string>& argument) override;

  bool CloseSettingsView() override;

  WindowManager* GetWindowManager() const override {
    return services_ != nullptr ? &services_->window_manager : nullptr;
  }

  bool closing_approved() const { return closing_approved_; }

 private:
  GtkWindow* TargetWindow(std::string_view window_id) const;
  FlView* TargetView(std::string_view window_id) const;

  MyApplication* app_ = nullptr;
  AppServices* services_ = nullptr;
  GtkWindow* window_ = nullptr;
  FlEngine* engine_ = nullptr;
  FlView* view_ = nullptr;
  bool main_was_visible_ = false;
  bool settings_was_visible_ = false;
  bool closing_approved_ = false;
};

}  // namespace

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  AppServices* services;
  LinuxMainHost* host;
  PlatformChannel* platform_channel;
  LinuxThemeSync* theme_sync;
  GtkWindow* main_window;
  FlView* main_view;
  MainEngineState main_engine_state;
  guint64 main_engine_generation;
  gboolean pending_main_activate;
  gboolean termination_draining;
  gulong main_drag_signal_id;
  gulong main_delete_signal_id;
  gulong main_active_signal_id;
  gulong main_state_signal_id;
  gulong main_configure_signal_id;
  gulong main_size_allocate_signal_id;
  gint last_normal_x;
  gint last_normal_y;
  gint last_normal_width;
  gint last_normal_height;
  gboolean has_last_normal_bounds;
  WindowChromeInsets last_main_insets;
  gboolean has_last_main_insets;
  GtkWindow* settings_window;
  FlView* settings_view;
  gboolean has_settings_view_id;
  gint64 settings_view_id;
  gulong settings_delete_signal_id;
  gulong settings_state_signal_id;
  gulong settings_configure_signal_id;
  gulong settings_size_allocate_signal_id;
  WindowChromeInsets last_settings_insets;
  gboolean has_last_settings_insets;
  gboolean app_held;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static void release_app_hold(MyApplication* self) {
  if (self != nullptr && self->app_held) {
    self->app_held = FALSE;
    g_application_release(G_APPLICATION(self));
  }
}

static void disconnect_main_window_signals(MyApplication* self) {
  if (self == nullptr) {
    return;
  }
  if (self->main_window != nullptr) {
    for (gulong* id : {
             &self->main_drag_signal_id,
             &self->main_delete_signal_id,
             &self->main_active_signal_id,
             &self->main_state_signal_id,
             &self->main_configure_signal_id,
         }) {
      if (*id != 0) {
        g_signal_handler_disconnect(self->main_window, *id);
        *id = 0;
      }
    }
  }
  if (self->main_view != nullptr && self->main_size_allocate_signal_id != 0) {
    g_signal_handler_disconnect(self->main_view, self->main_size_allocate_signal_id);
    self->main_size_allocate_signal_id = 0;
  }
}

static void save_main_window_bounds(MyApplication* self) {
  if (self == nullptr ||
      self->services == nullptr ||
      self->main_window == nullptr ||
      self->main_engine_state != MainEngineState::kRunning) {
    return;
  }
  const bool maximized = gtk_window_is_maximized(self->main_window) == TRUE;
  gint x = self->last_normal_x;
  gint y = self->last_normal_y;
  gint w = self->last_normal_width;
  gint h = self->last_normal_height;
  if (!maximized || !self->has_last_normal_bounds) {
    gint cur_x = 0;
    gint cur_y = 0;
    gint cur_w = 0;
    gint cur_h = 0;
    gtk_window_get_position(self->main_window, &cur_x, &cur_y);
    gtk_window_get_size(self->main_window, &cur_w, &cur_h);
    if (cur_w > 0 && cur_h > 0) {
      x = cur_x;
      y = cur_y;
      w = cur_w;
      h = cur_h;
      if (!maximized) {
        self->last_normal_x = cur_x;
        self->last_normal_y = cur_y;
        self->last_normal_width = cur_w;
        self->last_normal_height = cur_h;
        self->has_last_normal_bounds = TRUE;
      }
    }
  }
  if (w >= kMinWindowWidth && h >= kMinWindowHeight) {
    self->services->rust_host.SaveWindowBounds(
        static_cast<int32_t>(x),
        static_cast<int32_t>(y),
        static_cast<int32_t>(w),
        static_cast<int32_t>(h),
        maximized);
  }
}

static void disconnect_settings_window_signals(MyApplication* self) {
  if (self == nullptr) {
    return;
  }
  if (self->settings_window != nullptr) {
    for (gulong* id : {
             &self->settings_delete_signal_id,
             &self->settings_state_signal_id,
             &self->settings_configure_signal_id,
         }) {
      if (*id != 0) {
        g_signal_handler_disconnect(self->settings_window, *id);
        *id = 0;
      }
    }
  }
  if (self->settings_view != nullptr && self->settings_size_allocate_signal_id != 0) {
    g_signal_handler_disconnect(self->settings_view, self->settings_size_allocate_signal_id);
    self->settings_size_allocate_signal_id = 0;
  }
}

static void emit_settings_insets_if_changed(MyApplication* self) {
  if (self == nullptr || self->platform_channel == nullptr || self->settings_window == nullptr) {
    return;
  }
  const WindowChromeInsets next =
      ComputeGtkWindowChromeInsets(self->settings_window, GTK_WIDGET(self->settings_view));
  if (!self->has_last_settings_insets || !(self->last_settings_insets == next)) {
    self->last_settings_insets = next;
    self->has_last_settings_insets = TRUE;
    self->platform_channel->EmitWindowInsetsChanged("settings", next);
  }
}

static gboolean on_settings_delete_event(GtkWidget*, GdkEvent*, gpointer user_data) {
  auto* self = MY_APPLICATION(user_data);
  if (self != nullptr && self->platform_channel != nullptr) {
    self->platform_channel->EmitSettingsViewEvent("settingsViewCloseRequested");
  }
  return TRUE;
}

static gboolean on_settings_state_event(
    GtkWidget*, GdkEventWindowState* event, gpointer user_data) {
  auto* self = MY_APPLICATION(user_data);
  if (event != nullptr && (event->changed_mask & GDK_WINDOW_STATE_MAXIMIZED) != 0) {
    emit_settings_insets_if_changed(self);
  }
  return FALSE;
}

static gboolean on_settings_configure_event(
    GtkWidget*, GdkEventConfigure*, gpointer user_data) {
  emit_settings_insets_if_changed(MY_APPLICATION(user_data));
  return FALSE;
}

static void on_settings_view_size_allocate(GtkWidget*, GtkAllocation*, gpointer user_data) {
  emit_settings_insets_if_changed(MY_APPLICATION(user_data));
}

static bool close_settings_view_from_host(MyApplication* self) {
  if (self == nullptr || self->settings_window == nullptr) {
    return true;
  }
  disconnect_settings_window_signals(self);
  GtkWindow* win = self->settings_window;
  UnregisterChromeWindow(win);
  self->settings_window = nullptr;
  self->settings_view = nullptr;
  self->has_settings_view_id = FALSE;
  self->settings_view_id = 0;
  self->has_last_settings_insets = FALSE;
  gtk_widget_destroy(GTK_WIDGET(win));
  if (self->platform_channel != nullptr) {
    self->platform_channel->EmitSettingsViewEvent("settingsViewClosed");
  }
  return true;
}

static std::optional<int64_t> open_settings_view_from_host(
    MyApplication* self, const std::optional<std::string>& argument) {
  if (self == nullptr ||
      self->termination_draining ||
      self->main_engine_state != MainEngineState::kRunning ||
      self->main_window == nullptr ||
      self->main_view == nullptr) {
    return std::nullopt;
  }
  if (self->settings_window != nullptr && self->has_settings_view_id) {
    gtk_window_deiconify(self->settings_window);
    gtk_widget_show(GTK_WIDGET(self->settings_window));
    gtk_window_present(self->settings_window);
    if (argument.has_value() && self->platform_channel != nullptr) {
      FlValue* payload = fl_value_new_map();
      fl_value_set_string_take(payload, "argument", fl_value_new_string(argument->c_str()));
      self->platform_channel->EmitSettingsViewEvent("settingsViewArgument", payload);
    }
    return self->settings_view_id;
  }

  FlEngine* engine = fl_view_get_engine(self->main_view);
  if (engine == nullptr) {
    return std::nullopt;
  }

  constexpr gint kSettingsWidth = 780;
  constexpr gint kSettingsHeight = 580;
  constexpr gint kSettingsMinWidth = 640;
  constexpr gint kSettingsMinHeight = 460;

  GtkWindow* window = GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(self)));
  const char* settings_title = IsChineseLocale(ResolveOsLocale()) ? "设置" : "Settings";
  gtk_window_set_title(window, settings_title);
  gtk_window_set_default_size(window, kSettingsWidth, kSettingsHeight);
  GdkGeometry geom{};
  geom.min_width = kSettingsMinWidth;
  geom.min_height = kSettingsMinHeight;
  gtk_window_set_geometry_hints(window, nullptr, &geom, GDK_HINT_MIN_SIZE);

  gint mx = 0;
  gint my = 0;
  gint mw = 0;
  gint mh = 0;
  gtk_window_get_position(self->main_window, &mx, &my);
  gtk_window_get_size(self->main_window, &mw, &mh);
  if (mw > 0 && mh > 0) {
    gtk_window_move(
        window,
        mx + (mw - kSettingsWidth) / 2,
        my + (mh - kSettingsHeight) / 2);
  }

  ConfigureFramelessWindow(window);
  gtk_window_set_icon_name(window, "tech.taicheng.keeva");

  FlView* view = fl_view_new_for_engine(engine);
  if (view == nullptr) {
    gtk_widget_destroy(GTK_WIDGET(window));
    return std::nullopt;
  }
  constexpr GdkRGBA kTransparent{0.0, 0.0, 0.0, 0.0};
  fl_view_set_background_color(view, &kTransparent);
  const int64_t view_id = fl_view_get_id(view);
  if (view_id < 0) {
    gtk_widget_destroy(GTK_WIDGET(view));
    gtk_widget_destroy(GTK_WIDGET(window));
    return std::nullopt;
  }

  self->settings_delete_signal_id =
      g_signal_connect(window, "delete-event", G_CALLBACK(on_settings_delete_event), self);
  self->settings_state_signal_id =
      g_signal_connect(window, "window-state-event", G_CALLBACK(on_settings_state_event), self);
  self->settings_configure_signal_id =
      g_signal_connect(window, "configure-event", G_CALLBACK(on_settings_configure_event), self);
  self->settings_size_allocate_signal_id = g_signal_connect(
      GTK_WIDGET(view), "size-allocate", G_CALLBACK(on_settings_view_size_allocate), self);
  RegisterChromeWindow(window, GTK_WIDGET(view));

  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));
  gtk_widget_show(GTK_WIDGET(window));
  gtk_widget_grab_focus(GTK_WIDGET(view));

  self->settings_window = window;
  self->settings_view = view;
  self->has_settings_view_id = TRUE;
  self->settings_view_id = view_id;
  self->has_last_settings_insets = FALSE;

  if (self->platform_channel != nullptr) {
    FlValue* payload = fl_value_new_map();
    fl_value_set_string_take(payload, "viewId", fl_value_new_int(view_id));
    if (argument.has_value()) {
      fl_value_set_string_take(payload, "argument", fl_value_new_string(argument->c_str()));
    }
    self->platform_channel->EmitSettingsViewEvent("settingsViewOpened", payload);
  }
  emit_settings_insets_if_changed(self);
  return view_id;
}

GtkWindow* LinuxMainHost::TargetWindow(std::string_view window_id) const {
  if (window_id == "settings") {
    return app_ != nullptr ? app_->settings_window : nullptr;
  }
  return window_;
}

FlView* LinuxMainHost::TargetView(std::string_view window_id) const {
  if (window_id == "settings") {
    return app_ != nullptr ? app_->settings_view : nullptr;
  }
  return view_;
}

void LinuxMainHost::ActivateWindow(std::string_view window_id) {
  if (window_id == "settings") {
    if (GtkWindow* target = TargetWindow("settings")) {
      gtk_window_deiconify(target);
      gtk_widget_show(GTK_WIDGET(target));
      gtk_window_present(target);
    }
    return;
  }
  activate_main_window_from_host(app_);
}

void LinuxMainHost::HideAllWindowsForCapture() {
  if (window_ != nullptr) {
    main_was_visible_ = gtk_widget_get_visible(GTK_WIDGET(window_)) == TRUE;
    if (main_was_visible_) {
      gtk_widget_hide(GTK_WIDGET(window_));
    }
  }
  if (GtkWindow* settings = TargetWindow("settings")) {
    settings_was_visible_ = gtk_widget_get_visible(GTK_WIDGET(settings)) == TRUE;
    if (settings_was_visible_) {
      gtk_widget_hide(GTK_WIDGET(settings));
    }
  } else {
    settings_was_visible_ = false;
  }
  if (GdkDisplay* display = gdk_display_get_default()) {
    gdk_display_flush(display);
  }
}

void LinuxMainHost::RestoreWindowsAfterCapture() {
  if (main_was_visible_ && window_ != nullptr) {
    gtk_widget_show(GTK_WIDGET(window_));
    gtk_window_present(window_);
  }
  if (settings_was_visible_) {
    if (GtkWindow* settings = TargetWindow("settings")) {
      gtk_widget_show(GTK_WIDGET(settings));
      gtk_window_present(settings);
    }
  }
  main_was_visible_ = false;
  settings_was_visible_ = false;
}

WindowChromeInsets LinuxMainHost::GetWindowChromeInsets(std::string_view window_id) const {
  GtkWindow* target = TargetWindow(window_id);
  FlView* target_view = TargetView(window_id);
  return ComputeGtkWindowChromeInsets(target, GTK_WIDGET(target_view));
}

void LinuxMainHost::StartWindowDrag(std::string_view window_id) {
  BeginWindowMoveDrag(TargetWindow(window_id));
}

bool LinuxMainHost::PerformWindowControl(std::string_view window_id, std::string_view action) {
  GtkWindow* target = TargetWindow(window_id);
  if (target == nullptr) {
    return false;
  }
  if (action == "minimize") {
    gtk_window_iconify(target);
    return true;
  }
  if (action == "maximize") {
    if (gtk_window_is_maximized(target) == TRUE) {
      gtk_window_unmaximize(target);
    } else {
      gtk_window_maximize(target);
    }
    return true;
  }
  if (action == "close") {
    RequestCloseWindow(window_id);
    return true;
  }
  return false;
}

void LinuxMainHost::ApplyWindowPresentation(
    std::string_view window_id,
    const std::optional<std::string>& title,
    std::optional<double> min_width,
    std::optional<double> min_height,
    std::optional<uint32_t> background_argb) {
  GtkWindow* target = TargetWindow(window_id);
  FlView* target_view = TargetView(window_id);
  if (target != nullptr && title.has_value()) {
    gtk_window_set_title(target, title->c_str());
  }
  if (target != nullptr && min_width.has_value() && min_height.has_value()) {
    GdkGeometry geom{};
    geom.min_width = std::max(1, static_cast<int>(std::lround(*min_width)));
    geom.min_height = std::max(1, static_cast<int>(std::lround(*min_height)));
    gtk_window_set_geometry_hints(target, nullptr, &geom, GDK_HINT_MIN_SIZE);
  }
  if (target_view != nullptr && background_argb.has_value()) {
    constexpr GdkRGBA kTransparent{0.0, 0.0, 0.0, 0.0};
    fl_view_set_background_color(target_view, &kTransparent);
  }
}

void LinuxMainHost::RequestCloseWindow(std::string_view window_id) {
  if (window_id == "settings") {
    if (app_ != nullptr && app_->platform_channel != nullptr) {
      app_->platform_channel->EmitSettingsViewEvent("settingsViewCloseRequested");
    }
    return;
  }
  if (services_ != nullptr) {
    services_->window_manager.BeginMainCloseCoordination(KEEVA_CLOSE_KIND_WINDOW);
  }
}

std::optional<int64_t> LinuxMainHost::GetMainViewId() const {
  if (view_ == nullptr) {
    return std::nullopt;
  }
  const int64_t id = fl_view_get_id(view_);
  return id >= 0 ? std::optional<int64_t>(id) : std::nullopt;
}

std::optional<int64_t> LinuxMainHost::OpenSettingsView(
    const std::optional<std::string>& argument) {
  return open_settings_view_from_host(app_, argument);
}

bool LinuxMainHost::CloseSettingsView() {
  return close_settings_view_from_host(app_);
}

void LinuxMainHost::CompleteApprovedClose() {
  closing_approved_ = true;
  save_main_window_bounds(app_);
  if (app_ != nullptr) {
    app_->termination_draining = TRUE;
    app_->pending_main_activate = FALSE;
  }
  release_app_hold(app_);
  g_application_quit(G_APPLICATION(app_));
}

static void ensure_services_started(MyApplication* self) {
  if (self->services != nullptr) {
    return;
  }
  self->services = new AppServices();
  self->host = new LinuxMainHost(self, self->services);

  g_application_hold(G_APPLICATION(self));
  self->app_held = TRUE;

  auto* services = self->services;
  services->tray.Attach(
      [services](const std::string& reference) {
        services->rust_host.ExecuteStatusAction(reference);
      },
      [services]() {
        return services->rust_host.IsUiBlockedForModal() ||
               services->window_manager.IsTerminationDraining();
      });

  services->web_auth.AttachTimers(
      [services](uint32_t timeout_ms) {
        services->StopWebAuthTimer();
        services->web_auth_timer_id =
            g_timeout_add(timeout_ms, AppServices::OnWebAuthTimeout, services);
      },
      [services]() { services->StopWebAuthTimer(); });

  services->system_events.Start([services](std::string_view event_name) {
    services->rust_host.ReportSystemEvent(event_name);
  });

  RustHostServices host_services;
  host_services.window_host = self->host;
  host_services.window_manager = &services->window_manager;
  host_services.tray = &services->tray;
  host_services.web_auth = &services->web_auth;
  host_services.clipboard = services->clipboard.get();
  host_services.secure_store = services->secure_store;
  host_services.drops = services->drops;
  host_services.grants = services->grants;

  auto support_res = ApplicationSupportDirectory();
  const std::string support_dir = support_res.ok() ? *support_res.value : std::string();
  const std::string locale = ResolveOsLocale();
  if (!services->rust_host.LoadAndInit(host_services, support_dir, locale)) {
    g_warning("Failed to initialize Keeva Rust host runtime.");
  }
}

static gboolean on_main_delete_event(GtkWidget*, GdkEvent*, gpointer user_data) {
  auto* self = MY_APPLICATION(user_data);
  if (self->host != nullptr && self->host->closing_approved()) {
    return FALSE;
  }
  save_main_window_bounds(self);
  if (self->services != nullptr) {
    self->services->window_manager.BeginMainCloseCoordination(KEEVA_CLOSE_KIND_WINDOW);
  }
  return TRUE;
}

static void on_main_active_changed(GObject* obj, GParamSpec*, gpointer user_data) {
  auto* self = MY_APPLICATION(user_data);
  if (self->services == nullptr) {
    return;
  }
  const gboolean active = gtk_window_is_active(GTK_WINDOW(obj));
  if (active && !gtk_widget_get_visible(GTK_WIDGET(obj))) {
    return;
  }
  self->services->rust_host.ReportSystemEvent(active ? "appActivated" : "appDeactivated");
}

static void emit_main_insets_if_changed(MyApplication* self) {
  if (self == nullptr || self->platform_channel == nullptr || self->main_window == nullptr) {
    return;
  }
  const WindowChromeInsets next = self->host != nullptr
      ? self->host->GetWindowChromeInsets("main")
      : ComputeGtkWindowChromeInsets(self->main_window);
  if (!self->has_last_main_insets || !(self->last_main_insets == next)) {
    self->last_main_insets = next;
    self->has_last_main_insets = TRUE;
    self->platform_channel->EmitWindowInsetsChanged("main", next);
  }
}

static gboolean on_main_window_state_event(
    GtkWidget*, GdkEventWindowState* event, gpointer user_data) {
  auto* self = MY_APPLICATION(user_data);
  if (event != nullptr && (event->changed_mask & GDK_WINDOW_STATE_MAXIMIZED) != 0) {
    emit_main_insets_if_changed(self);
  }
  return FALSE;
}

static gboolean on_main_configure_event(
    GtkWidget* widget, GdkEventConfigure*, gpointer user_data) {
  auto* self = MY_APPLICATION(user_data);
  if (self == nullptr || widget == nullptr) {
    return FALSE;
  }
  GtkWindow* window = GTK_WINDOW(widget);
  if (gtk_widget_get_visible(widget) == TRUE && gtk_window_is_maximized(window) == FALSE) {
    gint x = 0;
    gint y = 0;
    gint w = 0;
    gint h = 0;
    gtk_window_get_position(window, &x, &y);
    gtk_window_get_size(window, &w, &h);
    if (w >= kMinWindowWidth && h >= kMinWindowHeight) {
      self->last_normal_x = x;
      self->last_normal_y = y;
      self->last_normal_width = w;
      self->last_normal_height = h;
      self->has_last_normal_bounds = TRUE;
    }
  }
  return FALSE;
}

static void on_main_view_size_allocate(GtkWidget*, GtkAllocation*, gpointer user_data) {
  emit_main_insets_if_changed(MY_APPLICATION(user_data));
}

static void on_drag_data_received(
    GtkWidget*,
    GdkDragContext* context,
    gint,
    gint,
    GtkSelectionData* selection_data,
    guint,
    guint time,
    gpointer user_data) {
  auto* self = MY_APPLICATION(user_data);
  gchar** uris = gtk_selection_data_get_uris(selection_data);
  bool accepted = false;
  if (uris != nullptr && self->services != nullptr && self->services->drops) {
    std::vector<std::string> paths;
    for (gchar** it = uris; *it != nullptr; ++it) {
      gchar* filename = g_filename_from_uri(*it, nullptr, nullptr);
      if (filename != nullptr) {
        paths.emplace_back(filename);
        g_free(filename);
      }
    }
    g_strfreev(uris);
    const auto dropped_paths = DroppedRegularFiles(paths);
    for (const auto& path : dropped_paths) {
      auto handle = self->services->drops->RegisterDrop(path);
      if (!handle.ok()) {
        continue;
      }
      accepted = true;
      if (self->platform_channel != nullptr && self->platform_channel->IsEventListening()) {
        self->platform_channel->EmitFileDropped(*handle.value);
      } else {
        self->services->rust_host.FileDropped(*handle.value);
      }
    }
  } else if (uris != nullptr) {
    g_strfreev(uris);
  }
  gtk_drag_finish(context, accepted ? TRUE : FALSE, FALSE, time);
}

static void my_application_activate(GApplication* application);

struct MainTeardownTask {
  MyApplication* app;
  guint64 generation;
};

static gboolean finish_main_window_teardown(gpointer user_data) {
  std::unique_ptr<MainTeardownTask> task(static_cast<MainTeardownTask*>(user_data));
  MyApplication* self = task->app;
  if (self == nullptr ||
      self->main_engine_state != MainEngineState::kDraining ||
      self->main_engine_generation != task->generation) {
    return G_SOURCE_REMOVE;
  }
  close_settings_view_from_host(self);
  if (self->theme_sync != nullptr) {
    self->theme_sync->Stop();
    delete self->theme_sync;
    self->theme_sync = nullptr;
  }
  GtkWindow* window = self->main_window;
  if (window != nullptr) {
    UnregisterChromeWindow(window);
  }
  disconnect_main_window_signals(self);
  if (self->platform_channel != nullptr) {
    self->platform_channel->Shutdown();
    delete self->platform_channel;
    self->platform_channel = nullptr;
  }
  if (self->host != nullptr) {
    self->host->SetHandles(nullptr, nullptr, nullptr);
  }
  if (self->services != nullptr) {
    self->services->window_manager.SetMainHost(
        self->host, nullptr, &self->services->rust_host);
  }
  self->main_window = nullptr;
  self->main_view = nullptr;
  self->has_last_main_insets = FALSE;
  if (window != nullptr) {
    gtk_widget_destroy(GTK_WIDGET(window));
  }
  self->main_engine_state = MainEngineState::kHeadless;
  if (self->pending_main_activate && !self->termination_draining) {
    self->pending_main_activate = FALSE;
    my_application_activate(G_APPLICATION(self));
  }
  return G_SOURCE_REMOVE;
}

static void activate_main_window_from_host(MyApplication* self) {
  if (self == nullptr || self->termination_draining) {
    return;
  }
  if (self->main_engine_state == MainEngineState::kRunning && self->main_window != nullptr) {
    gtk_window_deiconify(self->main_window);
    gtk_widget_show(GTK_WIDGET(self->main_window));
    gtk_window_present(self->main_window);
    return;
  }
  if (self->main_engine_state == MainEngineState::kDraining) {
    self->pending_main_activate = TRUE;
    return;
  }
  my_application_activate(G_APPLICATION(self));
}

static void hide_main_window_from_host(MyApplication* self) {
  if (self == nullptr ||
      self->main_engine_state != MainEngineState::kRunning ||
      self->main_window == nullptr) {
    if (self != nullptr) {
      self->pending_main_activate = FALSE;
    }
    return;
  }
  save_main_window_bounds(self);
  close_settings_view_from_host(self);
  self->pending_main_activate = FALSE;
  self->main_engine_state = MainEngineState::kDraining;
  const guint64 closing_gen = self->main_engine_generation;
  if (self->services != nullptr) {
    self->services->web_auth.CancelActive();
    self->services->StopWebAuthTimer();
    self->services->rust_host.SetUiAttached("main", false);
  }
  gtk_widget_hide(GTK_WIDGET(self->main_window));

  auto schedule_destroy = [self, closing_gen]() {
    g_idle_add(finish_main_window_teardown, new MainTeardownTask{self, closing_gen});
  };
  if (self->platform_channel != nullptr) {
    self->platform_channel->BeginWindowDrain("main", schedule_destroy);
  } else {
    schedule_destroy();
  }
}

static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  ensure_services_started(self);

  if (self->termination_draining) {
    return;
  }
  if (self->main_engine_state == MainEngineState::kRunning && self->main_window != nullptr) {
    gtk_window_deiconify(self->main_window);
    gtk_widget_show(GTK_WIDGET(self->main_window));
    gtk_window_present(self->main_window);
    return;
  }
  if (self->main_engine_state == MainEngineState::kDraining) {
    self->pending_main_activate = TRUE;
    return;
  }

  GtkWindow* window = GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  gtk_window_set_title(window, "Keeva");
  int32_t saved_x = 0;
  int32_t saved_y = 0;
  int32_t saved_w = kDefaultWindowWidth;
  int32_t saved_h = kDefaultWindowHeight;
  bool saved_max = false;
  if (self->services->rust_host.LoadWindowBounds(
          &saved_x, &saved_y, &saved_w, &saved_h, &saved_max)) {
    const WindowBounds raw{saved_x, saved_y, saved_w, saved_h, saved_max};
    const auto clamped =
        ClampWindowBoundsToWorkArea(raw, QueryMonitorWorkAreaForPoint(saved_x, saved_y));
    gtk_window_set_default_size(window, clamped.width, clamped.height);
    gtk_window_move(window, clamped.x, clamped.y);
    self->last_normal_x = clamped.x;
    self->last_normal_y = clamped.y;
    self->last_normal_width = clamped.width;
    self->last_normal_height = clamped.height;
    self->has_last_normal_bounds = TRUE;
    if (clamped.maximized) {
      gtk_window_maximize(window);
    }
  } else {
    gtk_window_set_default_size(window, kDefaultWindowWidth, kDefaultWindowHeight);
    self->has_last_normal_bounds = FALSE;
  }
  ConfigureFramelessWindow(window);
  gtk_window_set_icon_name(window, "tech.taicheng.keeva");

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(project, self->dart_entrypoint_arguments);
  fl_dart_project_set_enable_impeller(project, FALSE);

  FlView* view = fl_view_new(project);
  constexpr GdkRGBA kTransparent{0.0, 0.0, 0.0, 0.0};
  fl_view_set_background_color(view, &kTransparent);
  FlEngine* engine = fl_view_get_engine(view);
  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  auto* services = self->services;
  self->platform_channel = new PlatformChannel(
      fl_engine_get_binary_messenger(engine),
      self->host,
      "main",
      [services](const std::string& window_id, bool attached) {
        services->rust_host.SetUiAttached(window_id, attached);
      });
  self->host->SetHandles(window, engine, view);
  services->window_manager.SetMainHost(
      self->host, self->platform_channel, &services->rust_host);

  GtkTargetEntry drop_targets[] = {{const_cast<gchar*>("text/uri-list"), 0, 0}};
  gtk_drag_dest_set(GTK_WIDGET(window), GTK_DEST_DEFAULT_ALL, drop_targets, 1, GDK_ACTION_COPY);
  self->main_drag_signal_id =
      g_signal_connect(window, "drag-data-received", G_CALLBACK(on_drag_data_received), self);
  self->main_delete_signal_id =
      g_signal_connect(window, "delete-event", G_CALLBACK(on_main_delete_event), self);
  self->main_active_signal_id =
      g_signal_connect(window, "notify::is-active", G_CALLBACK(on_main_active_changed), self);
  self->main_state_signal_id =
      g_signal_connect(window, "window-state-event", G_CALLBACK(on_main_window_state_event), self);
  self->main_configure_signal_id =
      g_signal_connect(window, "configure-event", G_CALLBACK(on_main_configure_event), self);
  self->main_size_allocate_signal_id =
      g_signal_connect(GTK_WIDGET(view), "size-allocate", G_CALLBACK(on_main_view_size_allocate), self);
  RegisterChromeWindow(window, GTK_WIDGET(view));

  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));
  gtk_widget_show(GTK_WIDGET(window));
  gtk_widget_grab_focus(GTK_WIDGET(view));

  self->last_main_insets = ComputeGtkWindowChromeInsets(window, GTK_WIDGET(view));
  self->has_last_main_insets = TRUE;
  self->theme_sync = new LinuxThemeSync();
  self->theme_sync->Start(fl_engine_get_binary_messenger(engine), view);

  self->main_window = window;
  self->main_view = view;
  ++self->main_engine_generation;
  self->main_engine_state = MainEngineState::kRunning;
  self->pending_main_activate = FALSE;
}

static gint my_application_command_line(
    GApplication* application, GApplicationCommandLine* command_line) {
  MyApplication* self = MY_APPLICATION(application);
  gint argc = 0;
  gchar** argv = g_application_command_line_get_arguments(command_line, &argc);
  std::vector<std::string> raw_args;
  if (argv != nullptr) {
    for (gint i = 1; i < argc; ++i) {
      if (argv[i] != nullptr) {
        raw_args.emplace_back(argv[i]);
      }
    }
    g_strfreev(argv);
  }

  auto callback_uri = ExtractCallbackUriFromArgs(raw_args);
  auto filtered = FilterOutCallbackUriArgs(raw_args);
  for (auto& arg : raw_args) {
    SecureWipe(arg);
  }
  raw_args.clear();

  if (self->services != nullptr) {
    if (callback_uri.has_value()) {
      self->services->web_auth.HandleCallbackUri(std::move(*callback_uri));
    }
    activate_main_window_from_host(self);
    return 0;
  }

  if (callback_uri.has_value()) {
    SecureWipe(*callback_uri);
  }
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  self->dart_entrypoint_arguments = g_new0(char*, filtered.size() + 1);
  for (size_t i = 0; i < filtered.size(); ++i) {
    self->dart_entrypoint_arguments[i] = g_strdup(filtered[i].c_str());
  }
  g_application_activate(application);
  return 0;
}

static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  save_main_window_bounds(self);
  close_settings_view_from_host(self);
  if (self->theme_sync != nullptr) {
    self->theme_sync->Stop();
    delete self->theme_sync;
    self->theme_sync = nullptr;
  }
  if (self->main_window != nullptr) {
    disconnect_main_window_signals(self);
    UnregisterChromeWindow(self->main_window);
  }
  self->main_engine_state = MainEngineState::kHeadless;
  self->pending_main_activate = FALSE;
  self->termination_draining = TRUE;
  self->main_view = nullptr;
  if (self->services != nullptr) {
    self->services->system_events.Stop();
    self->services->StopWebAuthTimer();
    self->services->web_auth.CancelActive();
    self->services->tray.Remove();
    self->services->window_manager.OnMainWindowDestroyed();
  }
  if (self->platform_channel != nullptr) {
    self->platform_channel->Shutdown();
    delete self->platform_channel;
    self->platform_channel = nullptr;
  }
  if (self->host != nullptr) {
    self->host->SetHandles(nullptr, nullptr, nullptr);
  }
  release_app_hold(self);
  self->main_window = nullptr;
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
  if (self->services != nullptr) {
    self->services->rust_host.Shutdown();
    delete self->services;
    self->services = nullptr;
  }
  delete self->host;
  self->host = nullptr;
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->command_line = my_application_command_line;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication*) {}

MyApplication* my_application_new() {
  return MY_APPLICATION(g_object_new(
      my_application_get_type(),
      "application-id", "tech.taicheng.keeva",
      "flags", G_APPLICATION_HANDLES_COMMAND_LINE,
      nullptr));
}
