#include "platform_channel.h"

#include <utility>

#include "../../../crates/keeva_facade/include/keeva_host.h"
#include "my_application.h"
#include "window_manager.h"

namespace keeva::linux_host {

namespace {

constexpr guint kDrainTimeoutMs = 1500;

FlValue* LookupArg(FlValue* map, const char* key) {
  if (map == nullptr || fl_value_get_type(map) != FL_VALUE_TYPE_MAP) {
    return nullptr;
  }
  return fl_value_lookup_string(map, key);
}

std::optional<std::string> GetStringArg(FlValue* map, const char* key) {
  FlValue* val = LookupArg(map, key);
  if (val != nullptr && fl_value_get_type(val) == FL_VALUE_TYPE_STRING) {
    return std::string(fl_value_get_string(val));
  }
  return std::nullopt;
}

std::optional<int64_t> GetIntArg(FlValue* map, const char* key) {
  FlValue* val = LookupArg(map, key);
  if (val != nullptr && fl_value_get_type(val) == FL_VALUE_TYPE_INT) {
    return fl_value_get_int(val);
  }
  return std::nullopt;
}

std::optional<double> GetDoubleArg(FlValue* map, const char* key) {
  FlValue* val = LookupArg(map, key);
  if (val == nullptr) {
    return std::nullopt;
  }
  const auto type = fl_value_get_type(val);
  if (type == FL_VALUE_TYPE_FLOAT) {
    return fl_value_get_float(val);
  }
  if (type == FL_VALUE_TYPE_INT) {
    return static_cast<double>(fl_value_get_int(val));
  }
  return std::nullopt;
}

FlValue* EncodeWindowInsets(const WindowChromeInsets& insets) {
  FlValue* map = fl_value_new_map();
  FlValue* control_rects = fl_value_new_list();
  if (insets.control_width > 0.0 && insets.control_height > 0.0) {
    FlValue* rect = fl_value_new_map();
    fl_value_set_string_take(rect, "x", fl_value_new_float(insets.control_x));
    fl_value_set_string_take(rect, "y", fl_value_new_float(insets.control_y));
    fl_value_set_string_take(rect, "width", fl_value_new_float(insets.control_width));
    fl_value_set_string_take(rect, "height", fl_value_new_float(insets.control_height));
    fl_value_append_take(control_rects, rect);
  }
  fl_value_set_string_take(map, "topInset", fl_value_new_float(insets.top_inset));
  fl_value_set_string_take(
      map, "extendsIntoTitlebar", fl_value_new_bool(insets.extends_into_titlebar));
  fl_value_set_string_take(map, "isMaximized", fl_value_new_bool(insets.is_maximized));
  fl_value_set_string_take(map, "controlRects", control_rects);
  return map;
}

void RespondSuccess(FlMethodCall* call, FlValue* result) {
  g_autoptr(GError) err = nullptr;
  fl_method_call_respond_success(call, result, &err);
  if (result != nullptr) {
    fl_value_unref(result);
  }
}

void RespondErrorCode(FlMethodCall* call, const char* code, FlValue* details = nullptr) {
  g_autoptr(GError) err = nullptr;
  fl_method_call_respond_error(call, code, "", details, &err);
  if (details != nullptr) {
    fl_value_unref(details);
  }
}

bool IsCallbackAlive(const std::shared_ptr<ChannelCallbackState>& state) {
  if (!state) {
    return false;
  }
  std::lock_guard<std::mutex> lock(state->mutex);
  return state->alive;
}

struct BoolReplyContext {
  std::shared_ptr<ChannelCallbackState> state;
  std::function<void(bool)> on_reply;
};

void OnBoolMethodReply(GObject* source, GAsyncResult* res, gpointer user_data) {
  std::unique_ptr<BoolReplyContext> ctx(static_cast<BoolReplyContext*>(user_data));
  g_autoptr(GError) err = nullptr;
  g_autoptr(FlMethodResponse) response =
      fl_method_channel_invoke_method_finish(FL_METHOD_CHANNEL(source), res, &err);
  bool approved = false;
  if (response != nullptr && err == nullptr) {
    FlValue* value = fl_method_response_get_result(response, &err);
    if (value != nullptr && fl_value_get_type(value) == FL_VALUE_TYPE_BOOL) {
      approved = fl_value_get_bool(value) == TRUE;
    }
  }
  if (ctx && ctx->on_reply && IsCallbackAlive(ctx->state)) {
    ctx->on_reply(approved);
  }
}

struct DrainReplyContext {
  std::shared_ptr<ChannelCallbackState> state;
  std::shared_ptr<bool> settled;
  std::function<void()> on_done;
};

void OnDrainMethodReply(GObject* source, GAsyncResult* res, gpointer user_data) {
  std::unique_ptr<DrainReplyContext> ctx(static_cast<DrainReplyContext*>(user_data));
  g_autoptr(GError) err = nullptr;
  g_autoptr(FlMethodResponse) response =
      fl_method_channel_invoke_method_finish(FL_METHOD_CHANNEL(source), res, &err);
  (void)response;
  if (ctx && ctx->settled && !(*ctx->settled) && IsCallbackAlive(ctx->state)) {
    *ctx->settled = true;
    if (ctx->on_done) {
      ctx->on_done();
    }
  }
}

struct WindowDrainTimerContext {
  std::shared_ptr<ChannelCallbackState> state;
  PlatformChannel* owner = nullptr;
  std::shared_ptr<bool> settled;
};

gboolean OnWindowDrainTimeout(gpointer user_data) {
  auto* ctx = static_cast<WindowDrainTimerContext*>(user_data);
  if (ctx != nullptr && ctx->settled && !(*ctx->settled) && IsCallbackAlive(ctx->state) &&
      ctx->owner != nullptr) {
    *ctx->settled = true;
    ctx->owner->CancelWindowDrain(/*remove_timer=*/false);
  }
  return G_SOURCE_REMOVE;
}

void DestroyWindowDrainTimer(gpointer user_data) {
  delete static_cast<WindowDrainTimerContext*>(user_data);
}

struct SettingsViewMethodContext {
  std::shared_ptr<ChannelCallbackState> state;
  PlatformWindowHost* host = nullptr;
  FlMethodCall* call = nullptr;
  bool is_open = false;
  std::optional<std::string> argument;
};

gboolean OnSettingsViewMethodIdle(gpointer user_data) {
  auto* ctx = static_cast<SettingsViewMethodContext*>(user_data);
  if (ctx != nullptr && IsCallbackAlive(ctx->state) && ctx->host != nullptr &&
      ctx->call != nullptr) {
    if (ctx->is_open) {
      const auto view_id = ctx->host->OpenSettingsView(ctx->argument);
      RespondSuccess(ctx->call, view_id.has_value() ? fl_value_new_int(*view_id) : nullptr);
    } else {
      ctx->host->CloseSettingsView();
      RespondSuccess(ctx->call, nullptr);
    }
  }
  return G_SOURCE_REMOVE;
}

void DestroySettingsViewMethodContext(gpointer user_data) {
  auto* ctx = static_cast<SettingsViewMethodContext*>(user_data);
  if (ctx != nullptr) {
    if (ctx->call != nullptr) {
      g_object_unref(ctx->call);
    }
    delete ctx;
  }
}

}  // namespace

PlatformChannel::PlatformChannel(
    FlBinaryMessenger* messenger,
    PlatformWindowHost* host,
    std::string default_window_id,
    UiAttachedCallback on_ui_attached)
    : host_(host),
      default_window_id_(std::move(default_window_id)),
      on_ui_attached_(std::move(on_ui_attached)),
      callback_state_(std::make_shared<ChannelCallbackState>()) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  methods_ = fl_method_channel_new(messenger, "keeva/ui", FL_METHOD_CODEC(codec));
  events_ = fl_event_channel_new(messenger, "keeva/ui/events", FL_METHOD_CODEC(codec));

  fl_method_channel_set_method_call_handler(methods_, OnMethodCall, this, nullptr);
  fl_event_channel_set_stream_handlers(events_, OnEventListen, OnEventCancel, this, nullptr);
}

PlatformChannel::~PlatformChannel() {
  Shutdown();
}

void PlatformChannel::Shutdown() {
  if (pending_drain_.has_value()) {
    if (pending_drain_->timer_id != 0) {
      g_source_remove(pending_drain_->timer_id);
    }
    if (pending_drain_->settled) {
      *pending_drain_->settled = true;
    }
    pending_drain_.reset();
  }

  {
    std::lock_guard<std::mutex> lock(callback_state_->mutex);
    callback_state_->alive = false;
  }

  NotifyUiAttached(false);

  if (methods_ != nullptr) {
    fl_method_channel_set_method_call_handler(methods_, nullptr, nullptr, nullptr);
    g_object_unref(methods_);
    methods_ = nullptr;
  }
  if (events_ != nullptr) {
    fl_event_channel_set_stream_handlers(events_, nullptr, nullptr, nullptr, nullptr);
    g_object_unref(events_);
    events_ = nullptr;
  }
  event_listening_ = false;
}

void PlatformChannel::NotifyUiAttached(bool attached) {
  if (attached == ui_attached_reported_) {
    return;
  }
  ui_attached_reported_ = attached;
  if (on_ui_attached_) {
    on_ui_attached_(default_window_id_, attached);
  }
}

void PlatformChannel::OnMethodCall(FlMethodChannel*, FlMethodCall* call, gpointer user_data) {
  auto* self = static_cast<PlatformChannel*>(user_data);
  if (self == nullptr) {
    return;
  }
  const char* name = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  self->DispatchMethod(name != nullptr ? std::string(name) : std::string(), args, call);
}

FlMethodErrorResponse* PlatformChannel::OnEventListen(
    FlEventChannel*, FlValue*, gpointer user_data) {
  auto* self = static_cast<PlatformChannel*>(user_data);
  if (self == nullptr) {
    return nullptr;
  }
  self->event_listening_ = true;
  self->NotifyUiAttached(true);
  return nullptr;
}

FlMethodErrorResponse* PlatformChannel::OnEventCancel(
    FlEventChannel*, FlValue*, gpointer user_data) {
  auto* self = static_cast<PlatformChannel*>(user_data);
  if (self != nullptr) {
    self->event_listening_ = false;
    self->NotifyUiAttached(false);
  }
  return nullptr;
}

bool PlatformChannel::EmitRawEvent(FlValue* value) {
  if (!event_listening_ || events_ == nullptr || value == nullptr) {
    if (value != nullptr) {
      fl_value_unref(value);
    }
    return false;
  }
  g_autoptr(GError) err = nullptr;
  const gboolean ok = fl_event_channel_send(events_, value, nullptr, &err);
  fl_value_unref(value);
  return ok == TRUE;
}

bool PlatformChannel::EmitEventMap(const char* event_name, FlValue* map) {
  if (map == nullptr) {
    map = fl_value_new_map();
  }
  fl_value_set_string_take(map, "event", fl_value_new_string(event_name));
  return EmitRawEvent(map);
}

void PlatformChannel::EmitWindowInsetsChanged(
    const std::string& window_id, const WindowChromeInsets& insets) {
  FlValue* map = fl_value_new_map();
  fl_value_set_string_take(map, "windowId", fl_value_new_string(window_id.c_str()));
  fl_value_set_string_take(map, "insets", EncodeWindowInsets(insets));
  EmitEventMap("windowInsetsChanged", map);
}

void PlatformChannel::EmitSettingsViewEvent(const char* event_name, FlValue* payload) {
  EmitEventMap(event_name, payload);
}

void PlatformChannel::EmitFileDropped(const std::string& handle) {
  FlValue* map = fl_value_new_map();
  fl_value_set_string_take(map, "handle", fl_value_new_string(handle.c_str()));
  EmitEventMap("fileDropped", map);
}

void PlatformChannel::InvokeRequestClose(
    const std::string& request_id,
    const std::string& scope,
    std::function<void(bool)> on_reply,
    std::optional<std::string> window_id) {
  if (methods_ == nullptr) {
    if (on_reply) on_reply(false);
    return;
  }
  FlValue* args = fl_value_new_map();
  fl_value_set_string_take(args, "id", fl_value_new_string(request_id.c_str()));
  fl_value_set_string_take(args, "scope", fl_value_new_string(scope.c_str()));
  if (window_id.has_value()) {
    fl_value_set_string_take(args, "windowId", fl_value_new_string(window_id->c_str()));
  }
  auto* ctx = new BoolReplyContext{callback_state_, std::move(on_reply)};
  fl_method_channel_invoke_method(
      methods_, "requestClose", args, nullptr, OnBoolMethodReply, ctx);
  fl_value_unref(args);
}

void PlatformChannel::BeginWindowDrain(
    const std::string& window_id, std::function<void()> finish) {
  if (methods_ == nullptr) {
    if (finish) finish();
    return;
  }
  if (pending_drain_.has_value()) {
    if (finish) {
      pending_drain_->completions.push_back(std::move(finish));
    }
    return;
  }
  auto settled = std::make_shared<bool>(false);
  WindowDrain drain;
  drain.settled = settled;
  if (finish) {
    drain.completions.push_back(std::move(finish));
  }
  auto* timer_ctx = new WindowDrainTimerContext{callback_state_, this, settled};
  drain.timer_id = g_timeout_add_full(
      G_PRIORITY_DEFAULT, kDrainTimeoutMs, OnWindowDrainTimeout, timer_ctx, DestroyWindowDrainTimer);
  pending_drain_ = std::move(drain);

  FlValue* args = fl_value_new_map();
  fl_value_set_string_take(args, "windowId", fl_value_new_string(window_id.c_str()));
  auto* ctx = new DrainReplyContext{
      callback_state_,
      settled,
      [this]() { CancelWindowDrain(/*remove_timer=*/true); }};
  fl_method_channel_invoke_method(
      methods_, "windowWillClose", args, nullptr, OnDrainMethodReply, ctx);
  fl_value_unref(args);
}

void PlatformChannel::CancelWindowDrain(bool remove_timer) {
  if (!pending_drain_.has_value()) {
    return;
  }
  WindowDrain drain = std::move(*pending_drain_);
  pending_drain_.reset();
  if (remove_timer && drain.timer_id != 0) {
    g_source_remove(drain.timer_id);
  }
  if (drain.settled) {
    *drain.settled = true;
  }
  auto state = callback_state_;
  for (auto& complete : drain.completions) {
    if (!IsCallbackAlive(state)) {
      break;
    }
    if (complete) {
      complete();
    }
  }
}

void PlatformChannel::DispatchMethod(
    const std::string& method, FlValue* args, FlMethodCall* call) {
  std::string target_window_id = default_window_id_;
  if (FlValue* raw_id = LookupArg(args, "windowId")) {
    if (fl_value_get_type(raw_id) != FL_VALUE_TYPE_NULL) {
      if (fl_value_get_type(raw_id) != FL_VALUE_TYPE_STRING) {
        RespondErrorCode(call, "invalidArgument");
        return;
      }
      const char* id_str = fl_value_get_string(raw_id);
      if (id_str == nullptr || id_str[0] == '\0') {
        RespondErrorCode(call, "invalidArgument");
        return;
      }
      target_window_id = id_str;
    }
  }
  const bool known_target =
      (target_window_id == default_window_id_ || target_window_id == "settings");

  if (method == "closeWindow") {
    if (!known_target) {
      RespondErrorCode(call, "notFound");
      return;
    }
    if (host_ != nullptr) {
      host_->RequestCloseWindow(target_window_id);
    }
    RespondSuccess(call, nullptr);
  } else if (method == "activateWindow") {
    if (!known_target) {
      RespondErrorCode(call, "notFound");
      return;
    }
    if (host_ != nullptr) host_->ActivateWindow(target_window_id);
    RespondSuccess(call, nullptr);
  } else if (method == "windowInsets") {
    if (!known_target) {
      RespondErrorCode(call, "notFound");
      return;
    }
    WindowChromeInsets insets;
    if (host_ != nullptr) {
      insets = host_->GetWindowChromeInsets(target_window_id);
    }
    RespondSuccess(call, EncodeWindowInsets(insets));
  } else if (method == "startWindowDrag") {
    if (!known_target) {
      RespondErrorCode(call, "notFound");
      return;
    }
    if (host_ != nullptr) {
      host_->StartWindowDrag(target_window_id);
    }
    RespondSuccess(call, nullptr);
  } else if (method == "performTitlebarDoubleClick") {
    if (!known_target) {
      RespondErrorCode(call, "notFound");
      return;
    }
    if (host_ != nullptr) {
      host_->PerformTitlebarDoubleClick(target_window_id);
    }
    RespondSuccess(call, nullptr);
  } else if (method == "performWindowControl") {
    if (!known_target) {
      RespondErrorCode(call, "notFound");
      return;
    }
    auto action = GetStringArg(args, "action").value_or("");
    if (host_ == nullptr || !host_->PerformWindowControl(target_window_id, action)) {
      RespondErrorCode(call, "invalidArgument");
      return;
    }
    RespondSuccess(call, nullptr);
  } else if (method == "setSecureInputActive") {
    RespondErrorCode(call, "unsupported");
  } else if (method == "setMenuItems") {
    RespondErrorCode(call, "unsupported");
  } else if (method == "setWindowPresentation") {
    if (!known_target) {
      RespondErrorCode(call, "notFound");
      return;
    }
    auto title = GetStringArg(args, "title");
    auto min_w = GetDoubleArg(args, "minWidth");
    auto min_h = GetDoubleArg(args, "minHeight");
    auto bg_raw = GetIntArg(args, "backgroundArgb");
    std::optional<uint32_t> bg =
        bg_raw.has_value() ? std::optional<uint32_t>(static_cast<uint32_t>(*bg_raw)) : std::nullopt;
    if (host_ != nullptr) {
      host_->ApplyWindowPresentation(target_window_id, title, min_w, min_h, bg);
    }
    RespondSuccess(call, nullptr);
  } else if (method == "mainViewId") {
    const auto view_id = host_ != nullptr ? host_->GetMainViewId() : std::nullopt;
    RespondSuccess(call, view_id.has_value() ? fl_value_new_int(*view_id) : nullptr);
  } else if (method == "openSettingsView") {
    auto* ctx = new SettingsViewMethodContext{
        callback_state_,
        host_,
        FL_METHOD_CALL(g_object_ref(call)),
        /*is_open=*/true,
        GetStringArg(args, "argument"),
    };
    g_idle_add_full(
        G_PRIORITY_DEFAULT_IDLE, OnSettingsViewMethodIdle, ctx, DestroySettingsViewMethodContext);
  } else if (method == "closeSettingsView") {
    auto* ctx = new SettingsViewMethodContext{
        callback_state_,
        host_,
        FL_METHOD_CALL(g_object_ref(call)),
        /*is_open=*/false,
        std::nullopt,
    };
    g_idle_add_full(
        G_PRIORITY_DEFAULT_IDLE, OnSettingsViewMethodIdle, ctx, DestroySettingsViewMethodContext);
  } else if (method == "pickDirectory") {
    const auto initial_dir = GetStringArg(args, "initialDirectory");
    const bool is_zh = IsChineseLocale(ResolveOsLocale());
    GtkWidget* dialog = gtk_file_chooser_dialog_new(
        is_zh ? "选择文件夹" : "Choose Folder",
        nullptr,
        GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER,
        is_zh ? "取消" : "Cancel",
        GTK_RESPONSE_CANCEL,
        is_zh ? "选择" : "Select",
        GTK_RESPONSE_ACCEPT,
        nullptr);
    if (initial_dir.has_value() && !initial_dir->empty()) {
      gtk_file_chooser_set_current_folder(GTK_FILE_CHOOSER(dialog), initial_dir->c_str());
    }
    g_autoptr(FlValue) response = nullptr;
    if (gtk_dialog_run(GTK_DIALOG(dialog)) == GTK_RESPONSE_ACCEPT) {
      g_autofree gchar* folder = gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(dialog));
      if (folder != nullptr) {
        response = fl_value_new_string(folder);
      }
    }
    gtk_widget_destroy(dialog);
    RespondSuccess(call, g_steal_pointer(&response));
  } else {
    g_autoptr(GError) err = nullptr;
    fl_method_call_respond_not_implemented(call, &err);
  }
}

}  // namespace keeva::linux_host
