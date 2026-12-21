#ifndef WEBVIEW_ALL_LINUX_SCHEME_RESPONSE_PIPE_H_
#define WEBVIEW_ALL_LINUX_SCHEME_RESPONSE_PIPE_H_

#include <gio/gio.h>

#include <cstdint>
#include <functional>
#include <vector>

// Give WebKit a blocking GInputStream without ever blocking the GTK thread.
// The anonymous pair has no address or listener. We ask Dart for another
// chunk only once the previous one has drained into the bounded socket buffer.
class SchemeResponsePipe {
 public:
  SchemeResponsePipe();
  SchemeResponsePipe(const SchemeResponsePipe&) = delete;
  SchemeResponsePipe& operator=(const SchemeResponsePipe&) = delete;
  ~SchemeResponsePipe();

  GInputStream* Open(std::function<void(bool)> ready);
  void Write(const uint8_t* data, size_t size);
  void Close(bool failed = false);

 private:
  void Watch(bool writable);

  // WebKit dropping the last reader must still cancel idle Dart producers.
  GWeakRef reader_;
  int writer_ = -1;
  guint watch_ = 0;
  std::function<void(bool)> ready_;
  std::vector<uint8_t> chunk_;
  size_t offset_ = 0;
};

#endif  // WEBVIEW_ALL_LINUX_SCHEME_RESPONSE_PIPE_H_
