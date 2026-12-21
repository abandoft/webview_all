#include "webview/scheme_response_pipe.h"

#include <gio/gio.h>

#include <vector>

namespace {
void TestInterruptedResponse() {
  SchemeResponsePipe pipe;
  bool wrote = false;
  g_autoptr(GInputStream) reader = pipe.Open([&](bool ok) {
    g_assert_true(ok);
    wrote = true;
  });
  g_assert_nonnull(reader);
  const uint8_t data[] = {1, 2, 3};
  pipe.Write(data, sizeof(data));
  while (!wrote) g_main_context_iteration(nullptr, TRUE);
  pipe.Close(true);

  // Drain buffered bytes first. A failed producer must never signal clean EOF,
  // even when WebKit has no Content-Length to check against.
  uint8_t buffer[32];
  g_autoptr(GError) error = nullptr;
  g_assert_cmpint(
      g_input_stream_read(reader, buffer, sizeof(buffer), nullptr, &error), ==,
      3);
  g_assert_no_error(error);
  g_assert_cmpmem(buffer, 3, data, sizeof(data));
  g_assert_cmpint(
      g_input_stream_read(reader, buffer, sizeof(buffer), nullptr, &error), ==,
      -1);
  g_assert_error(error, G_IO_ERROR, G_IO_ERROR_FAILED);
  g_clear_error(&error);
  g_assert_cmpint(g_pollable_input_stream_read_nonblocking(
                      G_POLLABLE_INPUT_STREAM(reader), buffer, sizeof(buffer),
                      nullptr, &error),
                  ==, -1);
  g_assert_error(error, G_IO_ERROR, G_IO_ERROR_FAILED);
}

void TestPendingRead(bool failed) {
  SchemeResponsePipe pipe;
  g_autoptr(GInputStream) stream =
      pipe.Open([](bool) { g_assert_not_reached(); });
  g_assert_nonnull(stream);
  GAsyncResult* result = nullptr;
  g_input_stream_read_bytes_async(
      stream, 16, G_PRIORITY_DEFAULT, nullptr,
      +[](GObject*, GAsyncResult* read, gpointer data) {
        *static_cast<GAsyncResult**>(data) = G_ASYNC_RESULT(g_object_ref(read));
      },
      &result);
  pipe.Close(failed);
  while (!result) g_main_context_iteration(nullptr, TRUE);
  g_autoptr(GError) error = nullptr;
  g_autoptr(GBytes) bytes =
      g_input_stream_read_bytes_finish(stream, result, &error);
  g_object_unref(result);
  if (failed) {
    g_assert_null(bytes);
    g_assert_error(error, G_IO_ERROR, G_IO_ERROR_FAILED);
  } else {
    g_assert_no_error(error);
    g_assert_nonnull(bytes);
    g_assert_cmpuint(g_bytes_get_size(bytes), ==, 0);
  }
}
}  // namespace

int main() {
  TestInterruptedResponse();
  TestPendingRead(false);
  TestPendingRead(true);

  // Stall the reader first, then drain small pieces. The producer must
  // suspend when its socket fills and resume without dropping bytes.
  SchemeResponsePipe pipe;
  const size_t chunks = 64;
  std::vector<uint8_t> chunk(65536);
  size_t sent = 0;
  g_autoptr(GInputStream) input = pipe.Open([&](bool ok) {
    g_assert_true(ok);
    if (++sent == chunks) {
      pipe.Close();
    } else {
      chunk.assign(chunk.size(), sent);
      pipe.Write(chunk.data(), chunk.size());
    }
  });
  g_assert_nonnull(input);
  pipe.Write(chunk.data(), chunk.size());
  while (g_main_context_iteration(nullptr, FALSE)) {
  }
  g_assert_cmpuint(sent, <, chunks);
  auto* reader = G_POLLABLE_INPUT_STREAM(input);
  size_t received = 0;
  while (true) {
    uint8_t bytes[4011];
    g_autoptr(GError) error = nullptr;
    const auto count = g_pollable_input_stream_read_nonblocking(
        reader, bytes, sizeof(bytes), nullptr, &error);
    if (g_error_matches(error, G_IO_ERROR, G_IO_ERROR_WOULD_BLOCK)) {
      g_main_context_iteration(nullptr, TRUE);
      continue;
    }
    g_assert_no_error(error);
    if (count == 0) break;
    for (gssize i = 0; i < count; ++i) {
      g_assert_cmpuint(bytes[i], ==, received / chunk.size());
      ++received;
    }
  }
  g_assert_cmpuint(received, ==, chunks * chunk.size());

  // Closing a page must stop an idle stream before the next Dart event.
  SchemeResponsePipe idle;
  bool cancelled = false;
  g_autoptr(GInputStream) other = idle.Open([&](bool ok) {
    g_assert_false(ok);
    cancelled = true;
    idle.Close();
  });
  g_assert_nonnull(other);
  g_input_stream_close(other, nullptr, nullptr);
  while (!cancelled) g_main_context_iteration(nullptr, TRUE);
  return 0;
}
