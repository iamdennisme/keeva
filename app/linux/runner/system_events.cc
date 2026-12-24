#include "system_events.h"

#include <utility>

namespace keeva::linux_host {

namespace {

struct AsyncCallContext {
  std::shared_ptr<SystemEventMonitor::CallbackState> state;
};

void DestroyAsyncCallContext(gpointer user_data) {
  delete static_cast<AsyncCallContext*>(user_data);
}

void DispatchEventFromContext(gpointer user_data, std::string_view event_name) {
  auto* ctx = static_cast<AsyncCallContext*>(user_data);
  if (ctx == nullptr || !ctx->state || !ctx->state->alive) {
    return;
  }
  SystemEventMonitor::Callback cb = ctx->state->on_event;
  if (cb) {
    cb(event_name);
  }
}

void SleepSignalAdapter(
    GDBusConnection*,
    const gchar*,
    const gchar*,
    const gchar*,
    const gchar*,
    GVariant* parameters,
    gpointer user_data) {
  if (parameters == nullptr) {
    return;
  }
  gboolean going_to_sleep = FALSE;
  g_variant_get(parameters, "(b)", &going_to_sleep);
  DispatchEventFromContext(user_data, going_to_sleep ? "willSleep" : "didWake");
}

void LockSignalAdapter(
    GDBusConnection*,
    const gchar*,
    const gchar*,
    const gchar*,
    const gchar*,
    GVariant*,
    gpointer user_data) {
  DispatchEventFromContext(user_data, "screenLocked");
}

void ScreenSaverSignalAdapter(
    GDBusConnection*,
    const gchar*,
    const gchar*,
    const gchar*,
    const gchar*,
    GVariant* parameters,
    gpointer user_data) {
  if (parameters == nullptr) {
    return;
  }
  gboolean active = FALSE;
  g_variant_get(parameters, "(b)", &active);
  if (active) {
    DispatchEventFromContext(user_data, "screenLocked");
  }
}

}  // namespace

SystemEventMonitor::~SystemEventMonitor() {
  Stop();
}

void SystemEventMonitor::Start(Callback on_event) {
  Stop();
  if (!on_event) {
    return;
  }

  state_ = std::make_shared<CallbackState>();
  state_->owner = this;
  state_->alive = true;
  state_->on_event = std::move(on_event);
  cancellable_ = g_cancellable_new();
  g_bus_get(G_BUS_TYPE_SYSTEM, cancellable_, OnSystemBusReady, new AsyncCallContext{state_});
  g_bus_get(G_BUS_TYPE_SESSION, cancellable_, OnSessionBusReady, new AsyncCallContext{state_});
}

void SystemEventMonitor::OnSystemBusReady(GObject*, GAsyncResult* res, gpointer user_data) {
  std::unique_ptr<AsyncCallContext> ctx(static_cast<AsyncCallContext*>(user_data));
  g_autoptr(GError) err = nullptr;
  GDBusConnection* bus = g_bus_get_finish(res, &err);
  if (ctx == nullptr || !ctx->state || !ctx->state->alive || ctx->state->owner == nullptr ||
      bus == nullptr || err != nullptr) {
    if (bus != nullptr) {
      g_object_unref(bus);
    }
    return;
  }
  SystemEventMonitor* self = ctx->state->owner;
  self->system_bus_ = bus;
  self->system_subs_.push_back(g_dbus_connection_signal_subscribe(
      self->system_bus_,
      "org.freedesktop.login1",
      "org.freedesktop.login1.Manager",
      "PrepareForSleep",
      "/org/freedesktop/login1",
      nullptr,
      G_DBUS_SIGNAL_FLAGS_NONE,
      SleepSignalAdapter,
      new AsyncCallContext{ctx->state},
      DestroyAsyncCallContext));
  self->system_subs_.push_back(g_dbus_connection_signal_subscribe(
      self->system_bus_,
      "org.freedesktop.login1",
      "org.freedesktop.login1.Session",
      "Lock",
      nullptr,
      nullptr,
      G_DBUS_SIGNAL_FLAGS_NONE,
      LockSignalAdapter,
      new AsyncCallContext{ctx->state},
      DestroyAsyncCallContext));
}

void SystemEventMonitor::OnSessionBusReady(GObject*, GAsyncResult* res, gpointer user_data) {
  std::unique_ptr<AsyncCallContext> ctx(static_cast<AsyncCallContext*>(user_data));
  g_autoptr(GError) err = nullptr;
  GDBusConnection* bus = g_bus_get_finish(res, &err);
  if (ctx == nullptr || !ctx->state || !ctx->state->alive || ctx->state->owner == nullptr ||
      bus == nullptr || err != nullptr) {
    if (bus != nullptr) {
      g_object_unref(bus);
    }
    return;
  }
  SystemEventMonitor* self = ctx->state->owner;
  self->session_bus_ = bus;
  self->session_subs_.push_back(g_dbus_connection_signal_subscribe(
      self->session_bus_,
      "org.freedesktop.ScreenSaver",
      "org.freedesktop.ScreenSaver",
      "ActiveChanged",
      "/ScreenSaver",
      nullptr,
      G_DBUS_SIGNAL_FLAGS_NONE,
      ScreenSaverSignalAdapter,
      new AsyncCallContext{ctx->state},
      DestroyAsyncCallContext));
  self->session_subs_.push_back(g_dbus_connection_signal_subscribe(
      self->session_bus_,
      "org.gnome.ScreenSaver",
      "org.gnome.ScreenSaver",
      "ActiveChanged",
      "/org/gnome/ScreenSaver",
      nullptr,
      G_DBUS_SIGNAL_FLAGS_NONE,
      ScreenSaverSignalAdapter,
      new AsyncCallContext{ctx->state},
      DestroyAsyncCallContext));
}

void SystemEventMonitor::Stop() {
  if (state_) {
    state_->alive = false;
    state_->owner = nullptr;
    state_->on_event = nullptr;
    state_.reset();
  }
  if (cancellable_ != nullptr) {
    g_cancellable_cancel(cancellable_);
    g_object_unref(cancellable_);
    cancellable_ = nullptr;
  }
  if (system_bus_ != nullptr) {
    for (unsigned int id : system_subs_) {
      if (id != 0) {
        g_dbus_connection_signal_unsubscribe(system_bus_, id);
      }
    }
    system_subs_.clear();
    g_object_unref(system_bus_);
    system_bus_ = nullptr;
  }
  if (session_bus_ != nullptr) {
    for (unsigned int id : session_subs_) {
      if (id != 0) {
        g_dbus_connection_signal_unsubscribe(session_bus_, id);
      }
    }
    session_subs_.clear();
    g_object_unref(session_bus_);
    session_bus_ = nullptr;
  }
}

}  // namespace keeva::linux_host
