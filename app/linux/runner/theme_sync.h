#ifndef RUNNER_THEME_SYNC_H_
#define RUNNER_THEME_SYNC_H_

#include <flutter_linux/flutter_linux.h>
#include <gio/gio.h>
#include <gtk/gtk.h>

#include <cstdint>
#include <memory>
#include <optional>

namespace keeva::linux_host {

class LinuxThemeSync {
 public:
  LinuxThemeSync() = default;
  ~LinuxThemeSync();

  LinuxThemeSync(const LinuxThemeSync&) = delete;
  LinuxThemeSync& operator=(const LinuxThemeSync&) = delete;

  void Start(FlBinaryMessenger* messenger, FlView* view);
  void Stop();
  void SyncNow();

  struct CallbackState {
    LinuxThemeSync* owner = nullptr;
    bool alive = true;
  };

 private:
  static gboolean OnIdleSync(gpointer user_data);
  static gboolean OnRetryTimer(gpointer user_data);
  static void OnFirstFrame(FlView* view, gpointer user_data);
  static void OnSessionBusReady(GObject* source_object, GAsyncResult* res, gpointer user_data);
  static void OnPortalColorSchemeReady(
      GObject* source_object, GAsyncResult* res, gpointer user_data);
  static void OnPortalSettingChanged(
      GDBusConnection* connection,
      const gchar* sender_name,
      const gchar* object_path,
      const gchar* interface_name,
      const gchar* signal_name,
      GVariant* parameters,
      gpointer user_data);
  static void OnGtkPreferDarkChanged(GObject* settings, GParamSpec* pspec, gpointer user_data);
  static void OnGSettingsChanged(GSettings* settings, const gchar* key, gpointer user_data);

  void ReadPortalColorSchemeAsync();

  FlBinaryMessenger* messenger_ = nullptr;
  FlView* view_ = nullptr;
  GDBusConnection* bus_ = nullptr;
  GCancellable* cancellable_ = nullptr;
  GSettings* interface_settings_ = nullptr;
  GtkSettings* gtk_settings_ = nullptr;
  std::shared_ptr<CallbackState> state_;
  std::optional<uint32_t> portal_color_scheme_;
  guint idle_id_ = 0;
  guint retry_timer_id_ = 0;
  guint dbus_sub_id_ = 0;
  gulong first_frame_handler_id_ = 0;
  gulong gtk_notify_handler_id_ = 0;
  gulong gsettings_handler_id_ = 0;
  bool has_color_scheme_key_ = false;
  bool has_gtk_theme_key_ = false;
  bool has_text_scaling_factor_key_ = false;
  bool has_clock_format_key_ = false;
};

}  // namespace keeva::linux_host

#endif  // RUNNER_THEME_SYNC_H_
