#include "clipboard_store.h"

#include <gdk-pixbuf/gdk-pixbuf.h>
#include <gtk/gtk.h>
#include <png.h>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <limits>
#include <utility>

namespace keeva::linux_host {

namespace {

constexpr uint64_t kMaxRawImageBytes = 64ULL * 1024ULL * 1024ULL;
constexpr uint32_t kTargetText = 1;
constexpr uint32_t kTargetPasswordHint = 2;

std::optional<uint64_t> ParseToken(std::string_view token) {
  if (token.empty() || token.size() > 20) {
    return std::nullopt;
  }
  uint64_t acc = 0;
  for (unsigned char ch : token) {
    if (ch < '0' || ch > '9') {
      return std::nullopt;
    }
    const uint64_t digit = static_cast<uint64_t>(ch - '0');
    if (acc > (std::numeric_limits<uint64_t>::max() - digit) / 10) {
      return std::nullopt;
    }
    acc = acc * 10 + digit;
  }
  return acc > 0 ? std::optional<uint64_t>(acc) : std::nullopt;
}

std::pair<int, int> FitWithinEdge(int width, int height, int64_t max_edge_px) {
  if (width <= 0 || height <= 0 || max_edge_px <= 0) {
    return {0, 0};
  }
  const int max_dim = std::max(width, height);
  if (max_dim <= max_edge_px) {
    return {width, height};
  }
  const double scale = static_cast<double>(max_edge_px) / static_cast<double>(max_dim);
  const int dst_w = std::max(1, static_cast<int>(std::lround(width * scale)));
  const int dst_h = std::max(1, static_cast<int>(std::lround(height * scale)));
  return {dst_w, dst_h};
}

struct PngWriteState {
  std::vector<uint8_t>* out = nullptr;
  int64_t max_bytes = 0;
  bool* overflow = nullptr;
};

struct PngEncodeContext {
  const uint8_t* pixels = nullptr;
  int width = 0;
  int height = 0;
  int stride_bytes = 0;
  int channels = 0;
  bool has_alpha = false;
  bool grayscale = false;
  int64_t max_bytes = 0;
  bool overflow = false;
  std::vector<uint8_t> out;
  std::vector<uint8_t> gray_row;
  PngWriteState write_state;
  png_structp png_ptr = nullptr;
  png_infop info_ptr = nullptr;
};

void PngWriteCallback(png_structp png_ptr, png_bytep data, png_size_t length) {
  auto* state = static_cast<PngWriteState*>(png_get_io_ptr(png_ptr));
  if (state == nullptr || state->out == nullptr || state->overflow == nullptr || *state->overflow) {
    return;
  }
  const size_t limit = static_cast<size_t>(state->max_bytes);
  if (length > limit || state->out->size() > limit - length) {
    *state->overflow = true;
    png_error(png_ptr, "tooLarge");
    return;
  }
  state->out->insert(state->out->end(), data, data + length);
}

void PngFlushCallback(png_structp) {}

void PngErrorCallback(png_structp png_ptr, png_const_charp) {
  longjmp(png_jmpbuf(png_ptr), 1);
}

void PngWarningCallback(png_structp, png_const_charp) {}

void WritePngRows(PngEncodeContext* ctx) {
  png_set_write_fn(ctx->png_ptr, &ctx->write_state, PngWriteCallback, PngFlushCallback);
  const int color_type = ctx->grayscale
                             ? PNG_COLOR_TYPE_GRAY
                             : (ctx->has_alpha ? PNG_COLOR_TYPE_RGB_ALPHA : PNG_COLOR_TYPE_RGB);
  png_set_IHDR(
      ctx->png_ptr,
      ctx->info_ptr,
      static_cast<png_uint_32>(ctx->width),
      static_cast<png_uint_32>(ctx->height),
      8,
      color_type,
      PNG_INTERLACE_NONE,
      PNG_COMPRESSION_TYPE_DEFAULT,
      PNG_FILTER_TYPE_DEFAULT);
  png_write_info(ctx->png_ptr, ctx->info_ptr);

  if (ctx->grayscale) {
    ctx->gray_row.resize(static_cast<size_t>(ctx->width));
    for (int y = 0; y < ctx->height; ++y) {
      const uint8_t* src =
          ctx->pixels + static_cast<size_t>(y) * static_cast<size_t>(ctx->stride_bytes);
      for (int x = 0; x < ctx->width; ++x) {
        const uint8_t r = src[x * ctx->channels];
        const uint8_t g = src[x * ctx->channels + 1];
        const uint8_t b = src[x * ctx->channels + 2];
        ctx->gray_row[static_cast<size_t>(x)] =
            static_cast<uint8_t>((77 * r + 150 * g + 29 * b) >> 8);
      }
      png_write_row(ctx->png_ptr, ctx->gray_row.data());
    }
  } else {
    for (int y = 0; y < ctx->height; ++y) {
      const uint8_t* row =
          ctx->pixels + static_cast<size_t>(y) * static_cast<size_t>(ctx->stride_bytes);
      png_write_row(ctx->png_ptr, const_cast<png_bytep>(row));
    }
  }
  png_write_end(ctx->png_ptr, ctx->info_ptr);
}

bool RunPngEncodeSetjmp(PngEncodeContext* ctx) {
  if (setjmp(png_jmpbuf(ctx->png_ptr)) != 0) {
    return false;
  }
  WritePngRows(ctx);
  return true;
}

void OnClipboardGet(
    GtkClipboard*,
    GtkSelectionData* selection_data,
    guint info,
    gpointer user_data) {
  auto* payload = static_cast<ClipboardPayload*>(user_data);
  if (payload == nullptr) {
    return;
  }
  if (info == kTargetPasswordHint) {
    if (payload->IsConcealed()) {
      const char kSecret[] = "secret";
      gtk_selection_data_set(
          selection_data,
          gdk_atom_intern_static_string("x-kde-passwordManagerHint"),
          8,
          reinterpret_cast<const guchar*>(kSecret),
          static_cast<gint>(sizeof(kSecret) - 1));
    }
    return;
  }
  auto text = payload->ReadText();
  if (text.has_value()) {
    gtk_selection_data_set_text(selection_data, text->c_str(), static_cast<gint>(text->size()));
    SecureWipe(*text);
  }
}

void OnClipboardClear(GtkClipboard*, gpointer user_data) {
  auto* payload = static_cast<ClipboardPayload*>(user_data);
  if (payload == nullptr) {
    return;
  }
  payload->NotifyExternalClear();
  delete payload;
}

FileResult<std::vector<uint8_t>> EncodePixbufBoundedPng(
    GdkPixbuf* pixbuf,
    bool grayscale,
    int64_t max_edge_px,
    int64_t max_bytes) {
  if (pixbuf == nullptr || max_edge_px <= 0 || max_bytes <= 0) {
    return FileResult<std::vector<uint8_t>>::Err("failed");
  }
  const int src_w = gdk_pixbuf_get_width(pixbuf);
  const int src_h = gdk_pixbuf_get_height(pixbuf);
  auto [dst_w, dst_h] = FitWithinEdge(src_w, src_h, max_edge_px);
  if (dst_w <= 0 || dst_h <= 0) {
    return FileResult<std::vector<uint8_t>>::Err("failed");
  }
  GdkPixbuf* working = pixbuf;
  bool unref_working = false;
  if (dst_w != src_w || dst_h != src_h) {
    working = gdk_pixbuf_scale_simple(pixbuf, dst_w, dst_h, GDK_INTERP_BILINEAR);
    if (working == nullptr) {
      return FileResult<std::vector<uint8_t>>::Err("failed");
    }
    unref_working = true;
  }
  const guchar* pixels = gdk_pixbuf_get_pixels(working);
  const int stride = gdk_pixbuf_get_rowstride(working);
  const bool has_alpha = gdk_pixbuf_get_has_alpha(working) == TRUE;
  auto res = EncodeBoundedPng(
      pixels, dst_w, dst_h, stride, has_alpha, grayscale, max_edge_px, max_bytes);
  if (unref_working) {
    guchar* mutable_pixels = gdk_pixbuf_get_pixels(working);
    const gsize total = gdk_pixbuf_get_byte_length(working);
    if (mutable_pixels != nullptr && total > 0) {
      SecureWipeBytes(mutable_pixels, static_cast<size_t>(total));
    }
    g_object_unref(working);
  }
  return res;
}

}  // namespace

ClipboardOwnershipTracker::~ClipboardOwnershipTracker() {
  WipeOwned();
}

void ClipboardOwnershipTracker::WipeOwned() {
  SecureWipe(text_);
  owns_clipboard_ = false;
  concealed_ = false;
}

std::string ClipboardOwnershipTracker::RecordWrite(std::string text, bool concealed) {
  WipeOwned();
  ++current_generation_;
  text_ = std::move(text);
  concealed_ = concealed;
  owns_clipboard_ = true;
  return std::to_string(current_generation_);
}

void ClipboardOwnershipTracker::OnExternalClear(uint64_t generation) {
  if (generation == current_generation_) {
    WipeOwned();
  }
}

ClipboardClearStatus ClipboardOwnershipTracker::CheckAndClearToken(
    std::string_view token, bool* should_clear_os) {
  if (should_clear_os != nullptr) {
    *should_clear_os = false;
  }
  const auto parsed = ParseToken(token);
  if (!parsed.has_value()) {
    return ClipboardClearStatus::kFailed;
  }
  if (!owns_clipboard_ || *parsed != current_generation_) {
    return ClipboardClearStatus::kOwnerChanged;
  }
  WipeOwned();
  if (should_clear_os != nullptr) {
    *should_clear_os = true;
  }
  return ClipboardClearStatus::kCleared;
}

std::optional<std::string> ClipboardOwnershipTracker::ReadOwnedText(uint64_t generation) const {
  if (!owns_clipboard_ || generation != current_generation_) {
    return std::nullopt;
  }
  return text_;
}

bool ClipboardOwnershipTracker::IsOwnedConcealed(uint64_t generation) const {
  return owns_clipboard_ && generation == current_generation_ && concealed_;
}

void ClipboardState::Detach() {
  std::lock_guard<std::mutex> lock(mutex);
  alive = false;
  tracker.OnExternalClear(tracker.current_generation());
}

bool ClipboardPayload::IsConcealed() const {
  if (!state) {
    return false;
  }
  std::lock_guard<std::mutex> lock(state->mutex);
  return state->alive && state->tracker.IsOwnedConcealed(generation);
}

std::optional<std::string> ClipboardPayload::ReadText() const {
  if (!state) {
    return std::nullopt;
  }
  std::lock_guard<std::mutex> lock(state->mutex);
  if (!state->alive) {
    return std::nullopt;
  }
  return state->tracker.ReadOwnedText(generation);
}

void ClipboardPayload::NotifyExternalClear() const {
  if (!state) {
    return;
  }
  std::lock_guard<std::mutex> lock(state->mutex);
  if (state->alive) {
    state->tracker.OnExternalClear(generation);
  }
}

CapturedClipboardImage::~CapturedClipboardImage() {
  SecureWipe(pixels);
}

LinuxClipboardStore::LinuxClipboardStore()
    : state_(std::make_shared<ClipboardState>()) {}

LinuxClipboardStore::~LinuxClipboardStore() {
  DetachCallbacks();
}

void LinuxClipboardStore::DetachCallbacks() {
  if (state_) {
    state_->Detach();
  }
}

FileResult<std::string> LinuxClipboardStore::WriteText(std::string text, bool concealed) {
  if (!state_) {
    SecureWipe(text);
    return FileResult<std::string>::Err("unavailable");
  }
  {
    std::lock_guard<std::mutex> lock(state_->mutex);
    if (!state_->alive) {
      SecureWipe(text);
      return FileResult<std::string>::Err("unavailable");
    }
  }
  GtkClipboard* clipboard = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
  if (clipboard == nullptr) {
    SecureWipe(text);
    return FileResult<std::string>::Err("unavailable");
  }
  std::string token;
  uint64_t generation = 0;
  {
    std::lock_guard<std::mutex> lock(state_->mutex);
    if (!state_->alive) {
      SecureWipe(text);
      return FileResult<std::string>::Err("unavailable");
    }
    token = state_->tracker.RecordWrite(std::move(text), concealed);
    generation = state_->tracker.current_generation();
  }
  auto* payload = new ClipboardPayload{state_, generation};

  GtkTargetEntry targets[4];
  gint n_targets = 0;
  targets[n_targets++] = {const_cast<gchar*>("UTF8_STRING"), 0, kTargetText};
  targets[n_targets++] = {const_cast<gchar*>("text/plain;charset=utf-8"), 0, kTargetText};
  targets[n_targets++] = {const_cast<gchar*>("TEXT"), 0, kTargetText};
  if (concealed) {
    targets[n_targets++] = {const_cast<gchar*>("x-kde-passwordManagerHint"), 0, kTargetPasswordHint};
  }
  const gboolean ok = gtk_clipboard_set_with_data(
      clipboard, targets, n_targets, OnClipboardGet, OnClipboardClear, payload);
  if (ok != TRUE) {
    {
      std::lock_guard<std::mutex> lock(state_->mutex);
      bool unused = false;
      state_->tracker.CheckAndClearToken(token, &unused);
    }
    delete payload;
    return FileResult<std::string>::Err("io");
  }
  return FileResult<std::string>::Ok(std::move(token));
}

ClipboardClearStatus LinuxClipboardStore::ClearIfToken(std::string_view token) {
  if (!state_) {
    return ClipboardClearStatus::kFailed;
  }
  bool should_clear_os = false;
  ClipboardClearStatus status = ClipboardClearStatus::kFailed;
  {
    std::lock_guard<std::mutex> lock(state_->mutex);
    if (!state_->alive) {
      return ClipboardClearStatus::kOwnerChanged;
    }
    status = state_->tracker.CheckAndClearToken(token, &should_clear_os);
  }
  if (should_clear_os) {
    GtkClipboard* clipboard = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
    if (clipboard != nullptr) {
      gtk_clipboard_clear(clipboard);
    }
  }
  return status;
}

FileResult<CapturedClipboardImage> LinuxClipboardStore::CaptureImage(
    int64_t max_edge_px, int64_t max_bytes) {
  if (max_edge_px <= 0 || max_bytes <= 0) {
    return FileResult<CapturedClipboardImage>::Err("failed");
  }
  GtkClipboard* clipboard = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
  if (clipboard == nullptr) {
    return FileResult<CapturedClipboardImage>::Err("unavailable");
  }
  GdkPixbuf* pixbuf = gtk_clipboard_wait_for_image(clipboard);
  if (pixbuf == nullptr) {
    return FileResult<CapturedClipboardImage>::Err("empty");
  }
  const int width = gdk_pixbuf_get_width(pixbuf);
  const int height = gdk_pixbuf_get_height(pixbuf);
  const int src_stride = gdk_pixbuf_get_rowstride(pixbuf);
  const int bits_per_sample = gdk_pixbuf_get_bits_per_sample(pixbuf);
  const int n_channels = gdk_pixbuf_get_n_channels(pixbuf);
  const bool has_alpha = gdk_pixbuf_get_has_alpha(pixbuf) == TRUE;
  const guchar* src_pixels = gdk_pixbuf_get_pixels(pixbuf);
  const gsize byte_len = gdk_pixbuf_get_byte_length(pixbuf);
  const int expected_channels = has_alpha ? 4 : 3;

  auto wipe_and_unref = [&]() {
    guchar* mutable_pixels = gdk_pixbuf_get_pixels(pixbuf);
    if (mutable_pixels != nullptr && byte_len > 0) {
      SecureWipeBytes(mutable_pixels, static_cast<size_t>(byte_len));
    }
    g_object_unref(pixbuf);
  };

  if (src_pixels == nullptr || width <= 0 || height <= 0 || src_stride <= 0 ||
      gdk_pixbuf_get_colorspace(pixbuf) != GDK_COLORSPACE_RGB ||
      bits_per_sample != 8 || n_channels != expected_channels) {
    wipe_and_unref();
    return FileResult<CapturedClipboardImage>::Err("failed");
  }
  const size_t row_bytes = static_cast<size_t>(width) * static_cast<size_t>(n_channels);
  if (row_bytes == 0 || static_cast<size_t>(src_stride) < row_bytes ||
      row_bytes > static_cast<size_t>(std::numeric_limits<int>::max()) ||
      static_cast<uint64_t>(row_bytes) > kMaxRawImageBytes / static_cast<uint64_t>(height)) {
    wipe_and_unref();
    return FileResult<CapturedClipboardImage>::Err("tooLarge");
  }
  const size_t required_src =
      static_cast<size_t>(src_stride) * static_cast<size_t>(height - 1) + row_bytes;
  if (required_src > static_cast<size_t>(byte_len)) {
    wipe_and_unref();
    return FileResult<CapturedClipboardImage>::Err("failed");
  }

  CapturedClipboardImage captured;
  captured.width = width;
  captured.height = height;
  captured.stride_bytes = static_cast<int>(row_bytes);
  captured.has_alpha = has_alpha;
  captured.pixels.resize(row_bytes * static_cast<size_t>(height));
  for (int y = 0; y < height; ++y) {
    std::memcpy(
        captured.pixels.data() + static_cast<size_t>(y) * row_bytes,
        src_pixels + static_cast<size_t>(y) * static_cast<size_t>(src_stride),
        row_bytes);
  }
  wipe_and_unref();
  return FileResult<CapturedClipboardImage>::Ok(std::move(captured));
}

FileResult<std::vector<uint8_t>> LinuxClipboardStore::ReadImagePng(
    int64_t max_edge_px, int64_t max_bytes) {
  auto captured = CaptureImage(max_edge_px, max_bytes);
  if (!captured.ok()) {
    return FileResult<std::vector<uint8_t>>{std::nullopt, captured.error};
  }
  auto res = EncodeCapturedClipboardImage(*captured.value, false, max_edge_px, max_bytes);
  SecureWipe(captured.value->pixels);
  return res;
}

FileResult<std::vector<uint8_t>> EncodeCapturedClipboardImage(
    const CapturedClipboardImage& image,
    bool grayscale,
    int64_t max_edge_px,
    int64_t max_bytes) {
  if (image.pixels.empty() || image.width <= 0 || image.height <= 0 ||
      image.stride_bytes <= 0 || max_edge_px <= 0 || max_bytes <= 0) {
    return FileResult<std::vector<uint8_t>>::Err("failed");
  }
  const int channels = image.has_alpha ? 4 : 3;
  const size_t row_bytes = static_cast<size_t>(image.width) * static_cast<size_t>(channels);
  if (static_cast<size_t>(image.stride_bytes) < row_bytes) {
    return FileResult<std::vector<uint8_t>>::Err("failed");
  }
  const size_t min_bytes =
      static_cast<size_t>(image.stride_bytes) * static_cast<size_t>(image.height - 1) + row_bytes;
  if (image.pixels.size() < min_bytes) {
    return FileResult<std::vector<uint8_t>>::Err("failed");
  }
  auto [dst_w, dst_h] = FitWithinEdge(image.width, image.height, max_edge_px);
  if (dst_w <= 0 || dst_h <= 0) {
    return FileResult<std::vector<uint8_t>>::Err("failed");
  }
  if (dst_w == image.width && dst_h == image.height) {
    return EncodeBoundedPng(
        image.pixels.data(),
        image.width,
        image.height,
        image.stride_bytes,
        image.has_alpha,
        grayscale,
        max_edge_px,
        max_bytes);
  }
  GdkPixbuf* src = gdk_pixbuf_new_from_data(
      image.pixels.data(),
      GDK_COLORSPACE_RGB,
      image.has_alpha ? TRUE : FALSE,
      8,
      image.width,
      image.height,
      image.stride_bytes,
      nullptr,
      nullptr);
  if (src == nullptr) {
    return FileResult<std::vector<uint8_t>>::Err("failed");
  }
  auto res = EncodePixbufBoundedPng(src, grayscale, max_edge_px, max_bytes);
  g_object_unref(src);
  return res;
}

FileResult<std::vector<uint8_t>> EncodeBoundedPng(
    const uint8_t* pixels,
    int width,
    int height,
    int stride_bytes,
    bool has_alpha,
    bool grayscale,
    int64_t max_edge_px,
    int64_t max_bytes) {
  if (pixels == nullptr || width <= 0 || height <= 0 || stride_bytes <= 0 ||
      max_edge_px <= 0 || max_bytes <= 0) {
    return FileResult<std::vector<uint8_t>>::Err("failed");
  }
  if (std::max(width, height) > max_edge_px) {
    return FileResult<std::vector<uint8_t>>::Err("tooLarge");
  }
  auto ctx = std::make_unique<PngEncodeContext>();
  ctx->pixels = pixels;
  ctx->width = width;
  ctx->height = height;
  ctx->stride_bytes = stride_bytes;
  ctx->channels = has_alpha ? 4 : 3;
  ctx->has_alpha = has_alpha;
  ctx->grayscale = grayscale;
  ctx->max_bytes = max_bytes;
  ctx->write_state = PngWriteState{&ctx->out, max_bytes, &ctx->overflow};

  ctx->png_ptr = png_create_write_struct(
      PNG_LIBPNG_VER_STRING, nullptr, PngErrorCallback, PngWarningCallback);
  if (ctx->png_ptr == nullptr) {
    return FileResult<std::vector<uint8_t>>::Err("failed");
  }
  ctx->info_ptr = png_create_info_struct(ctx->png_ptr);
  if (ctx->info_ptr == nullptr) {
    png_destroy_write_struct(&ctx->png_ptr, nullptr);
    return FileResult<std::vector<uint8_t>>::Err("failed");
  }

  const bool ok = RunPngEncodeSetjmp(ctx.get());
  SecureWipe(ctx->gray_row);
  png_destroy_write_struct(&ctx->png_ptr, &ctx->info_ptr);
  if (!ok || ctx->overflow || static_cast<int64_t>(ctx->out.size()) > max_bytes) {
    const bool too_large =
        ctx->overflow || (ok && static_cast<int64_t>(ctx->out.size()) > max_bytes);
    SecureWipe(ctx->out);
    return FileResult<std::vector<uint8_t>>::Err(too_large ? "tooLarge" : "failed");
  }
  return FileResult<std::vector<uint8_t>>::Ok(std::move(ctx->out));
}

FileResult<std::vector<uint8_t>> ProcessClipboardImageBytes(
    const std::vector<uint8_t>& raw_bytes,
    int64_t max_edge_px,
    int64_t max_bytes) {
  if (raw_bytes.empty()) {
    return FileResult<std::vector<uint8_t>>::Err("empty");
  }
  if (raw_bytes.size() > kMaxRawImageBytes) {
    return FileResult<std::vector<uint8_t>>::Err("tooLarge");
  }
  GError* err = nullptr;
  GdkPixbufLoader* loader = gdk_pixbuf_loader_new();
  if (loader == nullptr) {
    return FileResult<std::vector<uint8_t>>::Err("failed");
  }
  const gboolean wrote = gdk_pixbuf_loader_write(loader, raw_bytes.data(), raw_bytes.size(), &err);
  if (err != nullptr) {
    g_error_free(err);
    err = nullptr;
  }
  const gboolean closed = gdk_pixbuf_loader_close(loader, &err);
  if (err != nullptr) {
    g_error_free(err);
  }
  if (wrote != TRUE || closed != TRUE) {
    g_object_unref(loader);
    return FileResult<std::vector<uint8_t>>::Err("failed");
  }
  GdkPixbuf* pixbuf = gdk_pixbuf_loader_get_pixbuf(loader);
  if (pixbuf == nullptr) {
    g_object_unref(loader);
    return FileResult<std::vector<uint8_t>>::Err("failed");
  }
  auto res = EncodePixbufBoundedPng(pixbuf, false, max_edge_px, max_bytes);
  guchar* pixels = gdk_pixbuf_get_pixels(pixbuf);
  const gsize total = gdk_pixbuf_get_byte_length(pixbuf);
  if (pixels != nullptr && total > 0) {
    SecureWipeBytes(pixels, static_cast<size_t>(total));
  }
  g_object_unref(loader);
  return res;
}

}  // namespace keeva::linux_host
