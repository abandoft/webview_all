#include "webview/scheme_response_pipe.h"

#include <gio/gunixinputstream.h>
#include <glib-unix.h>
#include <sys/socket.h>
#include <unistd.h>

#include <cerrno>
#include <utility>

namespace {
// WebKit already owns the response after its headers have been sent. Report
// failures through the stream so an unknown-length body cannot end silently.
struct WebviewAllSchemeInputStream {
  GUnixInputStream parent;
  gint failed;
};
using WebviewAllSchemeInputStreamClass = GUnixInputStreamClass;
G_DEFINE_TYPE(WebviewAllSchemeInputStream, scheme_input_stream,
              G_TYPE_UNIX_INPUT_STREAM)

void scheme_input_stream_init(WebviewAllSchemeInputStream* self) {
  self->failed = FALSE;
}

void scheme_input_stream_class_init(WebviewAllSchemeInputStreamClass* klass) {
  G_INPUT_STREAM_CLASS(klass)->read_fn =
      +[](GInputStream* stream, void* buffer, gsize count,
          GCancellable* cancellable, GError** error) -> gssize {
    auto* parent = G_INPUT_STREAM_CLASS(scheme_input_stream_parent_class);
    const auto result =
        parent->read_fn(stream, buffer, count, cancellable, error);
    auto* self = reinterpret_cast<WebviewAllSchemeInputStream*>(stream);
    if (result == 0 && count && g_atomic_int_get(&self->failed)) {
      g_set_error_literal(error, G_IO_ERROR, G_IO_ERROR_FAILED,
                          "The application resource stream was interrupted.");
      return -1;
    }
    return result;
  };
}
}  // namespace

SchemeResponsePipe::SchemeResponsePipe() { g_weak_ref_init(&reader_, nullptr); }

SchemeResponsePipe::~SchemeResponsePipe() {
  Close(true);
  g_weak_ref_clear(&reader_);
}

GInputStream* SchemeResponsePipe::Open(std::function<void(bool)> ready) {
  int fds[2];
  int type = SOCK_STREAM;
#ifdef SOCK_CLOEXEC
  type |= SOCK_CLOEXEC;
#endif
  if (socketpair(AF_UNIX, type, 0, fds) != 0) return nullptr;
  if (!g_unix_set_fd_nonblocking(fds[1], TRUE, nullptr)) {
    close(fds[0]);
    close(fds[1]);
    return nullptr;
  }
  writer_ = fds[1];
  ready_ = std::move(ready);
  Watch(false);
  auto* reader = G_INPUT_STREAM(g_object_new(
      scheme_input_stream_get_type(), "fd", fds[0], "close-fd", TRUE, nullptr));
  g_weak_ref_set(&reader_, reader);
  return reader;
}

void SchemeResponsePipe::Write(const uint8_t* data, size_t size) {
  chunk_.assign(data, data + size);
  offset_ = 0;
  Watch(true);
}

void SchemeResponsePipe::Close(bool failed) {
  if (writer_ < 0) return;
  if (failed) {
    auto* reader =
        static_cast<WebviewAllSchemeInputStream*>(g_weak_ref_get(&reader_));
    if (reader) {
      // Publish failure before the writer closes and wakes a pending read.
      g_atomic_int_set(&reader->failed, TRUE);
      g_object_unref(reader);
    }
  }
  if (watch_) g_source_remove(watch_);
  watch_ = 0;
  close(writer_);
  writer_ = -1;
}

void SchemeResponsePipe::Watch(bool writable) {
  constexpr int kClosed = G_IO_IN | G_IO_HUP | G_IO_ERR | G_IO_NVAL;
  if (watch_) g_source_remove(watch_);
  // Watch for the reader closing even while a Dart stream is idle.
  watch_ = g_unix_fd_add(
      writer_,
      static_cast<GIOCondition>(kClosed |
                                (writable ? static_cast<int>(G_IO_OUT) : 0)),
      +[](int fd, GIOCondition events, gpointer data) -> gboolean {
        auto* self = static_cast<SchemeResponsePipe*>(data);
        bool ok = !(events & kClosed);
        if (ok) {
          auto count = send(fd, self->chunk_.data() + self->offset_,
                            self->chunk_.size() - self->offset_, MSG_NOSIGNAL);
          if (count < 0 &&
              (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK)) {
            return G_SOURCE_CONTINUE;
          }
          ok = count > 0;
          if (ok) {
            self->offset_ += count;
            if (self->offset_ < self->chunk_.size()) return G_SOURCE_CONTINUE;
          }
        }
        self->watch_ = 0;
        if (ok) self->Watch(false);
        // A disconnect can release the owning request in the callback.
        auto ready = self->ready_;
        ready(ok);
        return G_SOURCE_REMOVE;
      },
      this);
}
