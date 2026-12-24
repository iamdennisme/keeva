#ifndef RUNNER_SYSTEM_EVENTS_H_
#define RUNNER_SYSTEM_EVENTS_H_

#include <gio/gio.h>

#include <functional>
#include <memory>
#include <string_view>
#include <vector>

namespace keeva::linux_host {

class SystemEventMonitor {
 public:
  using Callback = std::function<void(std::string_view event_name)>;

  SystemEventMonitor() = default;
  ~SystemEventMonitor();

  SystemEventMonitor(const SystemEventMonitor&) = delete;
  SystemEventMonitor& operator=(const SystemEventMonitor&) = delete;

  void Start(Callback on_event);
  void Stop();

  struct CallbackState {
    SystemEventMonitor* owner = nullptr;
    bool alive = true;
    Callback on_event;
  };

 private:
  static void OnSystemBusReady(GObject* source_object, GAsyncResult* res, gpointer user_data);
  static void OnSessionBusReady(GObject* source_object, GAsyncResult* res, gpointer user_data);

  std::shared_ptr<CallbackState> state_;
  GCancellable* cancellable_ = nullptr;
  GDBusConnection* system_bus_ = nullptr;
  GDBusConnection* session_bus_ = nullptr;
  std::vector<unsigned int> system_subs_;
  std::vector<unsigned int> session_subs_;
};

}  // namespace keeva::linux_host

#endif  // RUNNER_SYSTEM_EVENTS_H_
