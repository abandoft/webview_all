#include "webview/webview_internal.h"
#include "common/method_channel_utils.h"
#include "webview/scheme_response_pipe.h"
#include <libsoup/soup.h>
#include <memory>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>
#include <cstring>

namespace {
constexpr char kSchemes[] = "webview-all-custom-schemes";
constexpr char kResourceScheme[] = "webview-all-resource";
constexpr char kResourcePolicy[] = "webview-all-resource-policy";
using RegisteredSchemes = std::unordered_map<std::string, bool>;
constexpr char kRegistered[] = "webview-all-registered-schemes";
struct SchemePolicy;
struct SchemeRequest : public std::enable_shared_from_this<SchemeRequest> {
  std::weak_ptr<SchemePolicy> owner;
  WebKitURISchemeRequest* request;
  FlMethodChannel* channel;
  GCancellable* cancelled = g_cancellable_new();
  SchemeResponsePipe pipe;
  GInputStream* body = nullptr;
  std::vector<uint8_t> upload;
  std::string id;
  guint timer = 0;
  bool responded = false, done = false;
  SchemeRequest(WebKitURISchemeRequest* request, FlMethodChannel* channel)
      : request(WEBKIT_URI_SCHEME_REQUEST(g_object_ref(request))),
        channel(FL_METHOD_CHANNEL(g_object_ref(channel))) {
    auto* uuid = g_uuid_string_random();
    id = uuid;
    g_free(uuid);
  }
  ~SchemeRequest() {
    if (timer) g_source_remove(timer);
    g_clear_object(&body);
    g_object_unref(cancelled);
    g_object_unref(channel);
    g_clear_object(&request);
  }
  void cancel_dart() {
    g_autoptr(FlValue) args = fl_value_new_map();
    fl_value_set_string_take(args, "id", fl_value_new_string(id.c_str()));
    fl_method_channel_invoke_method(channel, "cancel", args, nullptr, nullptr,
                                    nullptr);
  }
  void complete(FlValue* response);
  void read_response();
  void finish(bool failed);
  void fail() { finish(true); }
  void open(bool body_available);
  void read_upload();
  void start(guint timeout);
};
struct SchemePolicy {
  FlBinaryMessenger* messenger;
  FlMethodChannel* channel = nullptr;
  std::string name;
  guint timeout = 30000;
  std::unordered_set<std::string> schemes;
  std::unordered_map<std::string, std::shared_ptr<SchemeRequest>> pending;
  bool enabled = false, closed = false;
  explicit SchemePolicy(FlBinaryMessenger* messenger)
      : messenger(FL_BINARY_MESSENGER(g_object_ref(messenger))) {}
  void cancel() {
    auto requests = pending;
    for (auto& entry : requests) entry.second->fail();
  }
  void close_channel(bool notify = true, bool clear_handler = true) {
    if (!channel) return;
    if (notify)
      fl_method_channel_invoke_method(channel, "closed", nullptr, nullptr,
                                      nullptr, nullptr);
    if (clear_handler)
      fl_binary_messenger_set_message_handler_on_channel(
          messenger, name.c_str(), nullptr, nullptr, nullptr);
    g_clear_object(&channel);
  }
  ~SchemePolicy() {
    cancel();
    close_channel();
    g_object_unref(messenger);
  }
};
void SchemeRequest::finish(bool failed) {
  if (done) return;
  done = true;
  if (timer) {
    g_source_remove(timer);
    timer = 0;
  }
  g_cancellable_cancel(cancelled);
  pipe.Close(failed);
  if (!responded) {
    g_autoptr(GError) error = g_error_new_literal(
        G_IO_ERROR, G_IO_ERROR_CANCELLED,
        "The custom scheme request was cancelled or failed.");
    webkit_uri_scheme_request_finish_error(request, error);
  }
  if (failed) cancel_dart();
  if (auto state = owner.lock()) state->pending.erase(id);
}

void SchemeRequest::read_response() {
  if (done) return;
  g_autoptr(FlValue) args = fl_value_new_map();
  fl_value_set_string_take(args, "id", fl_value_new_string(id.c_str()));
  fl_value_set_string_take(args, "length", fl_value_new_int(65536));
  fl_method_channel_invoke_method(
      channel, "read", args, cancelled,
      +[](GObject* object, GAsyncResult* result, gpointer data) {
        std::unique_ptr<std::shared_ptr<SchemeRequest>> holder(
            static_cast<std::shared_ptr<SchemeRequest>*>(data));
        auto request = *holder;
        g_autoptr(GError) error = nullptr;
        g_autoptr(FlMethodResponse) reply =
            fl_method_channel_invoke_method_finish(FL_METHOD_CHANNEL(object),
                                                   result, &error);
        if (request->done) return;
        if (error || !reply || !FL_IS_METHOD_SUCCESS_RESPONSE(reply)) {
          request->fail();
          return;
        }
        auto* value = fl_method_success_response_get_result(
            FL_METHOD_SUCCESS_RESPONSE(reply));
        if (!value || fl_value_get_type(value) == FL_VALUE_TYPE_NULL) {
          request->finish(false);
        } else if (fl_value_get_type(value) != FL_VALUE_TYPE_UINT8_LIST ||
                   !fl_value_get_length(value) ||
                   fl_value_get_length(value) > 65536) {
          request->fail();
        } else {
          request->pipe.Write(fl_value_get_uint8_list(value),
                              fl_value_get_length(value));
        }
      },
      new std::shared_ptr<SchemeRequest>(shared_from_this()));
}

void SchemeRequest::complete(FlValue* response) {
  if (done) return;
  const auto status = map_lookup_int(response, "statusCode", 500);
  const auto* mime = map_lookup_string(response, "mimeType");
  auto length = map_lookup_int(response, "contentLength", -1);
  const auto* method = webkit_uri_scheme_request_get_http_method(request);
  if (method && !strcmp(method, "HEAD")) length = 0;
  if (!mime ||
      !((status >= 200 && status < 300) || (status >= 400 && status < 600)) ||
      length < -1) {
    fail();
    return;
  }
  g_autoptr(GInputStream) stream = nullptr;
  if (length == 0) {
    stream = g_memory_input_stream_new();
  } else {
    stream = pipe.Open([weak = weak_from_this()](bool ready) {
      if (auto request = weak.lock()) {
        if (ready) {
          request->read_response();
        } else {
          request->fail();
        }
      }
    });
    if (!stream) {
      fail();
      return;
    }
  }
  auto* result = webkit_uri_scheme_response_new(stream, length);
  webkit_uri_scheme_response_set_status(result, status, "Resource");
  webkit_uri_scheme_response_set_content_type(result, mime);
  auto* headers = soup_message_headers_new(SOUP_MESSAGE_HEADERS_RESPONSE);
  auto* values = map_lookup(response, "headers");
  if (values && fl_value_get_type(values) == FL_VALUE_TYPE_MAP)
    for (size_t i = 0; i < fl_value_get_length(values); i++) {
      auto* key = fl_value_get_map_key(values, i);
      auto* value = fl_value_get_map_value(values, i);
      if (fl_value_get_type(key) == FL_VALUE_TYPE_STRING &&
          fl_value_get_type(value) == FL_VALUE_TYPE_STRING)
        soup_message_headers_append(headers, fl_value_get_string(key),
                                    fl_value_get_string(value));
    }
  // WebKit takes full ownership of headers and reads them asynchronously.
  webkit_uri_scheme_response_set_http_headers(result, headers);
  responded = true;
  if (timer) {
    g_source_remove(timer);
    timer = 0;
  }
  webkit_uri_scheme_request_finish_with_response(request, result);
  g_object_unref(result);
  g_clear_object(&request);
  if (length == 0) {
    finish(false);
  } else {
    read_response();
  }
}
void SchemeRequest::open(bool body_available) {
  if (done) return;
  auto state = owner.lock();
  if (!state || state->closed || !state->enabled) {
    fail();
    return;
  }
  g_autoptr(FlValue) args = fl_value_new_map();
  fl_value_set_string_take(args, "id", fl_value_new_string(id.c_str()));
  fl_value_set_string_take(
      args, "uri",
      fl_value_new_string(webkit_uri_scheme_request_get_uri(request)));
  const auto* method = webkit_uri_scheme_request_get_http_method(request);
  fl_value_set_string_take(args, "method",
                           fl_value_new_string(method ? method : "GET"));
  auto* headers = fl_value_new_map();
  if (auto* native = webkit_uri_scheme_request_get_http_headers(request)) {
    SoupMessageHeadersIter iter;
    soup_message_headers_iter_init(&iter, native);
    const gchar *name, *value;
    while (soup_message_headers_iter_next(&iter, &name, &value))
      fl_value_set_string_take(headers, name, fl_value_new_string(value));
  }
  fl_value_set_string_take(args, "headers", headers);
  fl_value_set_string_take(args, "bodyAvailable",
                           fl_value_new_bool(body_available));
  if (body_available)
    fl_value_set_string_take(
        args, "body", fl_value_new_uint8_list(upload.data(), upload.size()));
  fl_method_channel_invoke_method(
      channel, "open", args, cancelled,
      +[](GObject* object, GAsyncResult* result, gpointer data) {
        std::unique_ptr<std::shared_ptr<SchemeRequest>> holder(
            static_cast<std::shared_ptr<SchemeRequest>*>(data));
        auto request = *holder;
        GError* error = nullptr;
        g_autoptr(FlMethodResponse) reply =
            fl_method_channel_invoke_method_finish(FL_METHOD_CHANNEL(object),
                                                   result, &error);
        if (request->done) {
          g_clear_error(&error);
          return;
        }
        auto* response =
            error == nullptr && reply && FL_IS_METHOD_SUCCESS_RESPONSE(reply)
                ? fl_method_success_response_get_result(
                      FL_METHOD_SUCCESS_RESPONSE(reply))
                : nullptr;
        if (!response || fl_value_get_type(response) != FL_VALUE_TYPE_MAP) {
          request->fail();
          g_clear_error(&error);
          return;
        }
        request->complete(response);
      },
      new std::shared_ptr<SchemeRequest>(shared_from_this()));
}
void SchemeRequest::read_upload() {
  if (done) return;
  g_input_stream_read_bytes_async(
      body, 65536, G_PRIORITY_DEFAULT, cancelled,
      +[](GObject* object, GAsyncResult* result, gpointer data) {
        std::unique_ptr<std::shared_ptr<SchemeRequest>> holder(
            static_cast<std::shared_ptr<SchemeRequest>*>(data));
        auto request = *holder;
        GError* error = nullptr;
        auto* chunk = g_input_stream_read_bytes_finish(G_INPUT_STREAM(object),
                                                       result, &error);
        if (request->done) {
          if (chunk) g_bytes_unref(chunk);
          g_clear_error(&error);
          return;
        }
        if (!chunk) {
          request->upload.clear();
          request->open(false);
          g_clear_error(&error);
          return;
        }
        gsize size = 0;
        auto* bytes =
            static_cast<const uint8_t*>(g_bytes_get_data(chunk, &size));
        if (request->upload.size() + size > 4 * 1024 * 1024) {
          request->upload.clear();
          g_bytes_unref(chunk);
          request->open(false);
          return;
        }
        if (size)
          request->upload.insert(request->upload.end(), bytes, bytes + size);
        g_bytes_unref(chunk);
        if (!size)
          request->open(true);
        else
          request->read_upload();
      },
      new std::shared_ptr<SchemeRequest>(shared_from_this()));
}
void SchemeRequest::start(guint timeout) {
  timer = g_timeout_add_full(
      G_PRIORITY_DEFAULT, timeout,
      +[](gpointer data) -> gboolean {
        auto request = *static_cast<std::shared_ptr<SchemeRequest>*>(data);
        request->timer = 0;
        request->fail();
        return G_SOURCE_REMOVE;
      },
      new std::shared_ptr<SchemeRequest>(shared_from_this()),
      +[](gpointer data) {
        delete static_cast<std::shared_ptr<SchemeRequest>*>(data);
      });
#if WEBKIT_CHECK_VERSION(2, 40, 0)
  if (auto* input = webkit_uri_scheme_request_get_http_body(request)) {
    body = G_INPUT_STREAM(g_object_ref(input));
    read_upload();
    return;
  }
  open(true);
#else
  open(false);
#endif
}
void scheme_requested(WebKitURISchemeRequest* request, gpointer) {
  auto* view = webkit_uri_scheme_request_get_web_view(request);
  const auto* name = webkit_uri_scheme_request_get_scheme(request);
  const auto* key =
      g_strcmp0(name, kResourceScheme) == 0 ? kResourcePolicy : kSchemes;
  auto* pointer = view ? static_cast<std::shared_ptr<SchemePolicy>*>(
                             g_object_get_data(G_OBJECT(view), key))
                       : nullptr;
  auto state = pointer ? *pointer : nullptr;
  if (!state || state->closed || !state->enabled || !name ||
      !state->schemes.count(name) || state->pending.size() >= 64) {
    auto* error = g_error_new_literal(
        G_IO_ERROR, G_IO_ERROR_NOT_FOUND,
        "No custom scheme handler is configured for this view.");
    webkit_uri_scheme_request_finish_error(request, error);
    g_error_free(error);
    return;
  }
  auto pending =
      std::make_shared<SchemeRequest>(request, state->channel);
  pending->owner = state;
  state->pending[pending->id] = pending;
  pending->start(state->timeout);
}
}  // namespace

bool handle_scheme_method(LinuxWebView* view, FlMethodCall* call) {
  const auto* method = fl_method_call_get_name(call);
  if (!strcmp(method, "getNetworkCapabilities")) {
    auto* value = fl_value_new_map();
    fl_value_set_string_take(value, "customSchemeRequestBodies",
                             fl_value_new_bool(WEBKIT_CHECK_VERSION(2, 40, 0)));
    respond(call, success_response(value));
    return true;
  }
  const bool resource = !strcmp(method, "configureResourceScheme");
  if (!resource && strcmp(method, "configureCustomSchemes")) return false;
  const auto* key = resource ? kResourcePolicy : kSchemes;
  auto* args = fl_method_call_get_args(call);
  const auto* name = map_lookup_string(args, "channel");
  auto* holder = static_cast<std::shared_ptr<SchemePolicy>*>(
      g_object_get_data(G_OBJECT(view->web_view), key));
  auto previous = holder ? *holder : nullptr;
  if (!map_lookup_bool(args, "enabled", false)) {
    if (previous && (!name || previous->name != name)) {
      respond(call, success_response(fl_value_new_bool(false)));
      return true;
    }
    if (previous) {
      previous->closed = true;
      previous->cancel();
      previous->close_channel(false);
      g_object_set_data(G_OBJECT(view->web_view), key, nullptr);
    }
    respond(call, success_response(fl_value_new_bool(true)));
    return true;
  }
  auto* schemes = map_lookup(args, "schemes");
  if (!name ||
      (!resource &&
       (!schemes || fl_value_get_type(schemes) != FL_VALUE_TYPE_LIST ||
        fl_value_get_length(schemes) == 0 || fl_value_get_length(schemes) > 16))) {
    respond(call, success_response(fl_value_new_bool(false)));
    return true;
  }
  auto state = std::make_shared<SchemePolicy>(
      fl_plugin_registrar_get_messenger(view->plugin->registrar));
  state->name = name;
  std::unordered_set<std::string> secure;
  if (resource) {
    const auto timeout = map_lookup_int(args, "requestTimeoutMillis", 30000);
    if (timeout < 1 || timeout > 300000) {
      respond(call, success_response(fl_value_new_bool(false)));
      return true;
    }
    state->timeout = static_cast<guint>(timeout);
    state->schemes.insert(kResourceScheme);
    secure.insert(kResourceScheme);
  }
  for (size_t i = 0; !resource && i < fl_value_get_length(schemes); i++) {
    auto* value = fl_value_get_list_value(schemes, i);
    const auto* scheme = fl_value_get_type(value) == FL_VALUE_TYPE_STRING
                             ? fl_value_get_string(value)
                             : nullptr;
    if (!scheme ||
        !g_regex_match_simple("^[a-z][a-z0-9+.-]{0,31}$", scheme,
                              GRegexCompileFlags{}, GRegexMatchFlags{}) ||
        !strcmp(scheme, kResourceScheme) ||
        !strcmp(scheme, "http") || !strcmp(scheme, "https") ||
        !strcmp(scheme, "file") || !strcmp(scheme, "data") ||
        !strcmp(scheme, "about") || !strcmp(scheme, "javascript")) {
      respond(call, success_response(fl_value_new_bool(false)));
      return true;
    }
    state->schemes.insert(scheme);
  }
  if (auto* requested = map_lookup(args, "secureSchemes")) {
    if (resource || fl_value_get_type(requested) != FL_VALUE_TYPE_LIST ||
        fl_value_get_length(requested) > state->schemes.size()) {
      respond(call, success_response(fl_value_new_bool(false)));
      return true;
    }
    for (size_t i = 0; i < fl_value_get_length(requested); ++i) {
      auto* value = fl_value_get_list_value(requested, i);
      if (fl_value_get_type(value) != FL_VALUE_TYPE_STRING ||
          !state->schemes.count(fl_value_get_string(value))) {
        respond(call, success_response(fl_value_new_bool(false)));
        return true;
      }
      secure.insert(fl_value_get_string(value));
    }
  }
  auto* context = webkit_web_view_get_context(view->web_view);
  auto* registered = static_cast<RegisteredSchemes*>(
      g_object_get_data(G_OBJECT(context), kRegistered));
  if (!registered) {
    registered = new RegisteredSchemes();
    g_object_set_data_full(
        G_OBJECT(context), kRegistered, registered, +[](gpointer data) {
          delete static_cast<RegisteredSchemes*>(data);
        });
  }
  // Check the entire batch before modifying a shared WebKit context.
  for (const auto& scheme : state->schemes) {
    auto it = registered->find(scheme);
    if (it != registered->end() && it->second != (secure.count(scheme) != 0)) {
      respond(call, success_response(fl_value_new_bool(false)));
      return true;
    }
  }
  auto* security = webkit_web_context_get_security_manager(context);
  for (const auto& scheme : state->schemes) {
    const bool trusted = secure.count(scheme) != 0;
    if (!registered->emplace(scheme, trusted).second) continue;
    webkit_web_context_register_uri_scheme(
        context, scheme.c_str(), scheme_requested, nullptr, nullptr);
    webkit_security_manager_register_uri_scheme_as_cors_enabled(
        security, scheme.c_str());
    if (trusted) {
      webkit_security_manager_register_uri_scheme_as_secure(
          security, scheme.c_str());
    }
  }
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  state->channel =
      fl_method_channel_new(state->messenger, name, FL_METHOD_CODEC(codec));
  state->enabled = true;
  if (previous) {
    previous->closed = true;
    previous->cancel();
    previous->close_channel(previous->name != name, previous->name != name);
  }
  g_object_set_data_full(
      G_OBJECT(view->web_view), key,
      new std::shared_ptr<SchemePolicy>(state), +[](gpointer data) {
        delete static_cast<std::shared_ptr<SchemePolicy>*>(data);
      });
  respond(call, success_response(fl_value_new_bool(true)));
  return true;
}
void dispose_scheme_operations(LinuxWebView* view) {
  for (const char* key : {kSchemes, kResourcePolicy}) {
    auto* pointer = static_cast<std::shared_ptr<SchemePolicy>*>(
        g_object_get_data(G_OBJECT(view->web_view), key));
    if (!pointer) continue;
    auto state = *pointer;
    state->closed = true;
    state->cancel();
    state->close_channel();
    g_object_set_data(G_OBJECT(view->web_view), key, nullptr);
  }
}
