#include "webview/webview_bridge.h"

#include <flutter/event_stream_handler_functions.h>
#include <flutter/method_result_functions.h>

#include <cmath>
#include <limits>
#include <map>
#include <memory>
#include <optional>
#include <string>

namespace webview_all_windows {
namespace {
constexpr auto kEventType = "type";
constexpr auto kEventValue = "value";

constexpr auto kChannelPrefix = "com.abandoft.webview_all_windows.webview";

static const std::string &GetCursorName(const HCURSOR cursor) {
  // The cursor names correspond to the Flutter Engine names:
  // in shell/platform/windows/flutter_window_win32.cc
  static const std::string kDefaultCursorName = "basic";
  static const std::pair<std::string, const wchar_t *> mappings[] = {
      {"allScroll", IDC_SIZEALL},
      {kDefaultCursorName, IDC_ARROW},
      {"click", IDC_HAND},
      {"forbidden", IDC_NO},
      {"help", IDC_HELP},
      {"move", IDC_SIZEALL},
      {"none", nullptr},
      {"noDrop", IDC_NO},
      {"precise", IDC_CROSS},
      {"progress", IDC_APPSTARTING},
      {"text", IDC_IBEAM},
      {"resizeColumn", IDC_SIZEWE},
      {"resizeDown", IDC_SIZENS},
      {"resizeDownLeft", IDC_SIZENESW},
      {"resizeDownRight", IDC_SIZENWSE},
      {"resizeLeft", IDC_SIZEWE},
      {"resizeLeftRight", IDC_SIZEWE},
      {"resizeRight", IDC_SIZEWE},
      {"resizeRow", IDC_SIZENS},
      {"resizeUp", IDC_SIZENS},
      {"resizeUpDown", IDC_SIZENS},
      {"resizeUpLeft", IDC_SIZENWSE},
      {"resizeUpRight", IDC_SIZENESW},
      {"resizeUpLeftDownRight", IDC_SIZENWSE},
      {"resizeUpRightDownLeft", IDC_SIZENESW},
      {"wait", IDC_WAIT},
  };

  static std::map<HCURSOR, std::string> cursors;
  static bool initialized = false;

  if (!initialized) {
    initialized = true;
    for (const auto &pair : mappings) {
      HCURSOR cursor_handle = LoadCursor(nullptr, pair.second);
      if (cursor_handle) {
        cursors[cursor_handle] = pair.first;
      }
    }
  }

  const auto it = cursors.find(cursor);
  if (it != cursors.end()) {
    return it->second;
  }
  return kDefaultCursorName;
}

static std::string JavaScriptDialogKindName(WebviewJavaScriptDialogKind kind) {
  switch (kind) {
  case WebviewJavaScriptDialogKind::Alert:
    return "alert";
  case WebviewJavaScriptDialogKind::Confirm:
    return "confirm";
  case WebviewJavaScriptDialogKind::Prompt:
    return "prompt";
  case WebviewJavaScriptDialogKind::BeforeUnload:
    return "beforeUnload";
  }
  return "alert";
}

flutter::EncodableMap
HeadersToEncodableMap(const std::map<std::string, std::string> &headers) {
  flutter::EncodableMap result;
  for (const auto &[name, value] : headers) {
    result[flutter::EncodableValue(name)] = flutter::EncodableValue(value);
  }
  return result;
}

WindowsRenderingError RenderingError(const std::string &code,
                                     const std::string &stage,
                                     const std::string &message,
                                     HRESULT hresult) {
  return WindowsRenderingError{code, stage, message, hresult};
}

} // namespace

WebviewBridge::WebviewBridge(flutter::BinaryMessenger *messenger,
                             flutter::TextureRegistrar *texture_registrar,
                             GraphicsContext *graphics_context,
                             std::unique_ptr<Webview> webview,
                             std::function<bool()> messenger_available)
    : messenger_available_(std::move(messenger_available)),
      webview_(std::move(webview)), texture_registrar_(texture_registrar) {
  texture_bridge_ =
      std::make_shared<TextureBridgeGpu>(graphics_context, webview_->surface());
  if (!texture_bridge_->IsValid()) {
    initialization_error_ = texture_bridge_->initialization_error();
    return;
  }

  flutter_texture_ =
      std::make_shared<flutter::TextureVariant>(flutter::GpuSurfaceTexture(
          kFlutterDesktopGpuSurfaceTypeDxgiSharedHandle,
          [bridge = texture_bridge_](size_t width, size_t height) {
            return bridge->GetSurfaceDescriptor(width, height);
          }));

  texture_id_ = texture_registrar->RegisterTexture(flutter_texture_.get());
  if (texture_id_ < 0) {
    initialization_error_ = RenderingError(
        "flutter_texture_registration_failed", "flutter_texture_registration",
        "Registering the Flutter texture failed.", E_FAIL);
    flutter_texture_.reset();
    texture_bridge_.reset();
    return;
  }
  texture_bridge_->SetOnFrameAvailable([texture_registrar, id = texture_id_]() {
    texture_registrar->MarkTextureFrameAvailable(id);
  });

  const std::string channel_name =
      std::string(kChannelPrefix) + "/" + std::to_string(texture_id_);
  method_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, channel_name,
          &flutter::StandardMethodCodec::GetInstance());
  method_channel_->SetMethodCallHandler(
      [this, messenger](
          const flutter::MethodCall<flutter::EncodableValue> &call,
          std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
              result) {
        if (call.method_name() == "configureNetworkBridge" || call.method_name() == "setContentRules") {
          const auto* args = call.arguments() ? std::get_if<flutter::EncodableMap>(call.arguments()) : nullptr;
          if (!args) { result->Error("invalid_argument", "Native network configuration is required."); return; }
          HRESULT hr = E_INVALIDARG;
          if (call.method_name() == "configureNetworkBridge") {
            hr = webview_->ConfigureNetworkBridge(
                messenger, messenger_available_, *args);
          } else {
            auto it = args->find(flutter::EncodableValue("rules"));
            const auto* rules = it == args->end() ? nullptr : std::get_if<flutter::EncodableList>(&it->second);
            if (rules) hr = webview_->ConfigureContentRules(*rules);
          }
          if (FAILED(hr)) result->Error("network_configuration", "The Runtime rejected native network control.");
          else result->Success(flutter::EncodableValue(true));
          return;
        }
        if (call.method_name() == "clearNavigationHistory") {
          auto reply = std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>(std::move(result));
          webview_->CallBrowserProtocol("Page.resetNavigationHistory", "{}",
              [reply, can_reply = messenger_available_](bool succeeded, const std::string& data) {
                if (can_reply()) reply->Success(flutter::EncodableValue(succeeded && data.find("\"error\"") == std::string::npos));
              });
          return;
        }
        if (call.method_name() == "clearWebsiteData") {
          int64_t kinds = -1;
          if (call.arguments()) {
            if (const auto *value = std::get_if<int32_t>(call.arguments()))
              kinds = *value;
            else if (const auto *value64 =
                         std::get_if<int64_t>(call.arguments()))
              kinds = *value64;
          }
          if (kinds < 0 || (kinds & ~0x15eLL) != 0) {
            result->Error("invalid_argument",
                          "Invalid website data categories.");
            return;
          }
          auto reply =
              std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>(
                  std::move(result));
          webview_->ClearWebsiteData(
              static_cast<uint64_t>(kinds),
              [reply, can_reply = messenger_available_](
                  bool supported, bool succeeded) {
                if (!can_reply()) return;
                if (supported && !succeeded)
                  reply->Error("data_clearing_failed",
                               "Clearing selected website data failed.");
                else
                  reply->Success(flutter::EncodableValue(supported));
              });
          return;
        }
        if (call.method_name() == "supportsNewWindows") {
          result->Success(
              flutter::EncodableValue(webview_->SupportsNewWindows()));
          return;
        }
        if (call.method_name() == "setNewWindowDelegateEnabled") {
          const auto *enabled =
              call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
          if (!enabled) {
            result->Error("invalid_argument", "A boolean is required.");
            return;
          }
          webview_->SetNewWindowDelegateEnabled(*enabled);
          result->Success();
          return;
        }
        if (call.method_name() == "supportsPdf") {
          result->Success(flutter::EncodableValue(webview_->SupportsPdf()));
          return;
        }
        if (call.method_name() == "supportsAudioMuting") {
          result->Success(flutter::EncodableValue(webview_->SupportsAudioMuting())); return;
        }
        if (call.method_name() == "setAudioMuted" || call.method_name() == "setContextMenuEnabled") {
          auto* enabled = call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
          result->Success(flutter::EncodableValue(enabled && (call.method_name() == "setAudioMuted" ? webview_->SetAudioMuted(*enabled) : webview_->SetNativeContextMenus(*enabled)))); return;
        }
        if (call.method_name() == "createArchive") {
          auto reply = std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>(std::move(result));
          webview_->CallBrowserProtocol("Page.captureSnapshot", "{\"format\":\"mhtml\"}",
            [reply, can_reply = messenger_available_](bool success, const std::string& data) {
              if (!can_reply()) return;
              if (success && !data.empty() && data.size() <= 64 * 1024 * 1024) reply->Success(flutter::EncodableValue(data));
              else reply->Error("archive_failed", "The native MHTML export failed or exceeds the 64 MiB limit.");
            });
          return;
        }
        if (call.method_name() == "printPage") {
          if (!webview_->ShowPrintUI()) result->Error("print_unavailable", "The WebView2 Runtime could not open its system print dialog.");
          else result->Success(flutter::EncodableValue(flutter::EncodableMap{
            {flutter::EncodableValue("state"), flutter::EncodableValue("presented")}}));
          return;
        }
        if (call.method_name() == "captureLayoutMetrics" || call.method_name() == "captureFullDocument") {
          std::string parameters = "{}";
          if (call.method_name() == "captureFullDocument") {
            const auto* values = call.arguments() ? std::get_if<flutter::EncodableMap>(call.arguments()) : nullptr;
            const auto number = [values](const char* key) {
              if (values) {
                const auto found = values->find(flutter::EncodableValue(key));
                if (found != values->end()) {
                  if (const auto* v = std::get_if<double>(&found->second)) return *v;
                  if (const auto* v = std::get_if<int32_t>(&found->second)) return static_cast<double>(*v);
                  if (const auto* v = std::get_if<int64_t>(&found->second)) return static_cast<double>(*v);
                }
              }
              return std::numeric_limits<double>::quiet_NaN();
            };
            const double width = std::ceil(number("width"));
            const double height = std::ceil(number("height"));
            if (!std::isfinite(width) || !std::isfinite(height) || width <= 0 || height <= 0 || width * height > 16 * 1024 * 1024) {
              result->Error("invalid_argument", "The document must fit within the 16 Mi pixel screenshot limit."); return;
            }
            parameters = "{\"format\":\"png\",\"fromSurface\":true,\"captureBeyondViewport\":true,\"clip\":{\"x\":0,\"y\":0,\"width\":" +
              std::to_string(static_cast<int64_t>(width)) + ",\"height\":" + std::to_string(static_cast<int64_t>(height)) + ",\"scale\":1}}";
          }
          auto reply = std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>(std::move(result));
          webview_->CallBrowserProtocol(call.method_name() == "captureLayoutMetrics" ? "Page.getLayoutMetrics" : "Page.captureScreenshot",
            parameters, [reply, can_reply = messenger_available_](bool success, const std::string& data) {
              if (!can_reply()) return;
              if (!success || data.size() > 90 * 1024 * 1024) reply->Error("capture_failed", "Native full-document capture failed or exceeded its output limit.");
              else reply->Success(flutter::EncodableValue(data));
            }); return;
        }
        if (call.method_name() == "takeScreenshot" ||
            call.method_name() == "createPdf") {
          std::optional<Webview::PdfOptions> options;
          if (call.method_name() == "createPdf" && call.arguments() &&
              !std::holds_alternative<std::monostate>(*call.arguments())) {
            const auto* values = std::get_if<flutter::EncodableMap>(call.arguments());
            auto number = [values](const char* name) {
              if (!values) return std::numeric_limits<double>::quiet_NaN();
              auto it = values->find(flutter::EncodableValue(name));
              if (it == values->end()) return std::numeric_limits<double>::quiet_NaN();
              if (auto v = std::get_if<double>(&it->second)) return *v;
              return std::numeric_limits<double>::quiet_NaN();
            };
            bool landscape = false;
            if (values) {
              auto it = values->find(flutter::EncodableValue("landscape"));
              if (it != values->end()) if (auto v = std::get_if<bool>(&it->second)) landscape = *v;
            }
            Webview::PdfOptions parsed{number("paperWidth"), number("paperHeight"), number("marginTop"), number("marginBottom"), number("marginLeft"), number("marginRight"), landscape};
            bool valid = true;
            for (double v : {parsed.width, parsed.height, parsed.top, parsed.bottom, parsed.left, parsed.right}) valid &= std::isfinite(v) && v >= 0 && v <= 14400;
            const double width = landscape ? parsed.height : parsed.width;
            const double height = landscape ? parsed.width : parsed.height;
            if (!valid || width <= parsed.left + parsed.right || height <= parsed.top + parsed.bottom) {
              result->Error("invalid_argument", "Invalid PDF paper size or margins."); return;
            }
            options = parsed;
          }
          auto reply =
              std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>(
                  std::move(result));
          webview_->CapturePage(
              call.method_name() == "createPdf",
              [reply, can_reply = messenger_available_](
                  std::vector<uint8_t> bytes, const std::string &error) {
                if (!can_reply()) return;
                if (error.empty())
                  reply->Success(flutter::EncodableValue(std::move(bytes)));
                else
                  reply->Error("capture_failed", error);
              }, options);
          return;
        }
        if (call.method_name() == "supportsFind") {
          result->Success(flutter::EncodableValue(webview_->SupportsFind()));
          return;
        }
        if (call.method_name() == "queryOriginData" || call.method_name() == "clearOriginData") {
          const auto* parameters = call.arguments() ? std::get_if<std::string>(call.arguments()) : nullptr;
          if (!parameters || parameters->size() > 8192) {
            result->Error("invalid_argument", "Origin storage parameters are required."); return;
          }
          auto reply = std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>(std::move(result));
          webview_->CallBrowserProtocol(call.method_name() == "queryOriginData" ? "Storage.getUsageAndQuota" : "Storage.clearDataForOrigin", *parameters,
            [reply, can_reply = messenger_available_](bool success, const std::string& data) {
              if (!can_reply()) return;
              if (success) reply->Success(flutter::EncodableValue(data));
              else reply->Error("website_data_error", "The Runtime could not access the requested origin storage.");
            });
          return;
        }
        if (call.method_name() == "clearFindMatches") {
          webview_->ClearFind();
          result->Success();
          return;
        }
        if (call.method_name() == "getNavigationHistory" ||
            call.method_name() == "navigateToHistoryEntry") {
          const bool navigate = call.method_name() == "navigateToHistoryEntry";
          int64_t entry = -1;
          if (navigate) {
            if (call.arguments()) {
              if (const auto *int32_value =
                      std::get_if<int32_t>(call.arguments()))
                entry = *int32_value;
              else if (const auto *int64_value =
                           std::get_if<int64_t>(call.arguments()))
                entry = *int64_value;
            }
            if (entry < 0) {
              result->Error("invalid_argument",
                            "A native history entry id is required.");
              return;
            }
          }
          auto reply =
              std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>(
                  std::move(result));
          auto completion = [reply, navigate, can_reply = messenger_available_](
                                bool success, const std::string &data) {
            if (!can_reply()) return;
            if (!success)
              reply->Error("browser_operation_failed",
                           "The native history operation failed.");
            else if (navigate)
              reply->Success(flutter::EncodableValue(true));
            else
              reply->Success(flutter::EncodableValue(data));
          };
          if (navigate)
            webview_->NavigateToHistoryEntry(entry, std::move(completion));
          else
            webview_->CallBrowserProtocol("Page.getNavigationHistory", "{}",
                                          std::move(completion));
          return;
        }
        if (call.method_name() == "findText") {
          const auto *args =
              call.arguments()
                  ? std::get_if<flutter::EncodableMap>(call.arguments())
                  : nullptr;
          if (!args) {
            result->Error("invalid_argument",
                          "Text search options are required.");
            return;
          }
          const auto text = args->find(flutter::EncodableValue("text"));
          const auto forward = args->find(flutter::EncodableValue("forward"));
          const auto sensitive =
              args->find(flutter::EncodableValue("caseSensitive"));
          if (text == args->end() ||
              !std::holds_alternative<std::string>(text->second) ||
              forward == args->end() ||
              !std::holds_alternative<bool>(forward->second) ||
              sensitive == args->end() ||
              !std::holds_alternative<bool>(sensitive->second)) {
            result->Error("invalid_argument", "Invalid text search options.");
            return;
          }
          auto reply =
              std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>(
                  std::move(result));
          webview_->FindText(
              std::get<std::string>(text->second),
              std::get<bool>(forward->second),
              std::get<bool>(sensitive->second),
              [reply, can_reply = messenger_available_](
                  bool available, int count, int active) {
                if (!can_reply()) return;
                if (!available) {
                  reply->Success();
                  return;
                }
                flutter::EncodableMap data{{"matchFound", count > 0},
                                           {"matchCount", count}};
                if (active >= 0)
                  data[flutter::EncodableValue("activeMatchIndex")] =
                      flutter::EncodableValue(active);
                reply->Success(flutter::EncodableValue(data));
              });
          return;
        }
        if (call.method_name() == "configureResources") {
          const auto *args =
              call.arguments()
                  ? std::get_if<flutter::EncodableMap>(call.arguments())
                  : nullptr;
          if (!args) {
            result->Error("invalid_argument",
                          "Expected resource configuration.");
            return;
          }
          const auto name = args->find(flutter::EncodableValue("channel"));
          const auto host = args->find(flutter::EncodableValue("host"));
          const auto enabled = args->find(flutter::EncodableValue("enabled"));
          if (name == args->end() || host == args->end() ||
              enabled == args->end() ||
              !std::holds_alternative<std::string>(name->second) ||
              !std::holds_alternative<std::string>(host->second) ||
              !std::holds_alternative<bool>(enabled->second)) {
            result->Error("invalid_argument",
                          "Invalid resource configuration.");
            return;
          }
          int64_t timeout_millis = 30000;
          const auto timeout =
              args->find(flutter::EncodableValue("requestTimeoutMillis"));
          if (timeout != args->end()) {
            if (const auto *value32 = std::get_if<int32_t>(&timeout->second)) {
              timeout_millis = *value32;
            } else if (const auto *value64 =
                           std::get_if<int64_t>(&timeout->second)) {
              timeout_millis = *value64;
            } else {
              timeout_millis = 0;
            }
          }
          if (timeout_millis < 1 || timeout_millis > 300000) {
            result->Error("invalid_argument",
                          "Invalid resource request timeout.");
            return;
          }
          const HRESULT hr = webview_->ConfigureResources(
              messenger, messenger_available_,
              std::get<std::string>(name->second),
              std::get<std::string>(host->second),
              std::get<bool>(enabled->second), static_cast<UINT>(timeout_millis));
          if (FAILED(hr))
            result->Error("resource_configuration_failed",
                          "The resource handler could not be configured.");
          else
            result->Success();
          return;
        }
        if (call.method_name() != "setDownloadDelegateEnabled") {
          result->NotImplemented();
          return;
        }
        const auto enabled = call.arguments() == nullptr
                                 ? nullptr
                                 : std::get_if<bool>(call.arguments());
        if (enabled == nullptr) {
          result->Error("invalid_argument",
                        "Expected a download delegate flag.");
          return;
        }
        const HRESULT hr = webview_->SetDownloadDelegateEnabled(*enabled);
        if (FAILED(hr)) {
          result->Error(
              hr == E_NOINTERFACE ? "not_supported" : "method_failed",
              "The native download delegate could not be configured.");
        } else {
          result->Success();
        }
      });

  const std::string event_channel_name = channel_name + "/events";
  event_channel_ =
      std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
          messenger, event_channel_name,
          &flutter::StandardMethodCodec::GetInstance());

  auto handler = std::make_unique<
      flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
      [this](const flutter::EncodableValue *arguments,
             std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>
                 &&events) {
        event_sink_ = std::move(events);
        RegisterEventHandlers();
        return nullptr;
      },
      [this](const flutter::EncodableValue *arguments) {
        event_sink_ = nullptr;
        return nullptr;
      });

  event_channel_->SetStreamHandler(std::move(handler));
}

WebviewBridge::~WebviewBridge() {
  // During engine shutdown Flutter discards the handlers with its dispatcher.
  if (messenger_available_()) {
    if (method_channel_) {
      method_channel_->SetMethodCallHandler(nullptr);
    }
    if (event_channel_) {
      event_channel_->SetStreamHandler(nullptr);
    }
  }
  event_sink_.reset();
  event_channel_.reset();
  method_channel_.reset();
  if (texture_bridge_) {
    texture_bridge_->Stop();
  }
  if (texture_id_ >= 0) {
    // The raster thread may still use the texture and its surface callback.
    texture_registrar_->UnregisterTexture(
        texture_id_, [texture = std::move(flutter_texture_)] {});
  }
  webview_.reset();
}

void WebviewBridge::RegisterEventHandlers() {
  webview_->OnNewWindowRequested(
      [this](const std::string &id, const std::string &url, bool gesture) {
        EmitEvent(flutter::EncodableValue(flutter::EncodableMap{
            {flutter::EncodableValue(kEventType),
             flutter::EncodableValue("newWindowRequested")},
            {flutter::EncodableValue(kEventValue),
             flutter::EncodableValue(flutter::EncodableMap{
                 {"requestId", id}, {"url", url}, {"isUserGesture", gesture}})},
        }));
      });
  webview_->OnWindowCloseRequested([this]() {
    EmitEvent(flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue(kEventType),
         flutter::EncodableValue("windowCloseRequested")},
    }));
  });

  webview_->OnUrlChanged([this](const std::string &url) {
    const auto event = flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue(kEventType),
         flutter::EncodableValue("urlChanged")},
        {flutter::EncodableValue(kEventValue), flutter::EncodableValue(url)},
    });
    EmitEvent(event);
  });

  webview_->OnLoadError([this](COREWEBVIEW2_WEB_ERROR_STATUS web_status) {
    const auto event = flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue(kEventType),
         flutter::EncodableValue("onLoadError")},
        {flutter::EncodableValue(kEventValue),
         flutter::EncodableValue(static_cast<int>(web_status))},
    });
    EmitEvent(event);
  });

  webview_->OnHttpResponseError(
      [this](const WebviewHttpResponseError &http_error) {
        flutter::EncodableMap value = {
            {flutter::EncodableValue("url"),
             flutter::EncodableValue(http_error.url)},
            {flutter::EncodableValue("method"),
             flutter::EncodableValue(http_error.method)},
            {flutter::EncodableValue("requestHeaders"),
             flutter::EncodableValue(
                 HeadersToEncodableMap(http_error.request_headers))},
            {flutter::EncodableValue("statusCode"),
             flutter::EncodableValue(http_error.status_code)},
            {flutter::EncodableValue("responseHeaders"),
             flutter::EncodableValue(
                 HeadersToEncodableMap(http_error.response_headers))},
        };
        if (http_error.reason_phrase.has_value()) {
          value[flutter::EncodableValue("reasonPhrase")] =
              flutter::EncodableValue(http_error.reason_phrase.value());
        }

        const auto event = flutter::EncodableValue(flutter::EncodableMap{
            {flutter::EncodableValue(kEventType),
             flutter::EncodableValue("httpError")},
            {flutter::EncodableValue(kEventValue),
             flutter::EncodableValue(value)},
        });
        EmitEvent(event);
      });

  webview_->OnLoadingStateChanged([this](WebviewLoadingState state) {
    const auto event = flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue(kEventType),
         flutter::EncodableValue("loadingStateChanged")},
        {flutter::EncodableValue(kEventValue),
         flutter::EncodableValue(static_cast<int>(state))},
    });
    EmitEvent(event);
  });

  webview_->OnDownloadEvent([this](WebviewDownloadEvent webviewDownloadEvent) {
    const auto event = flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue(kEventType),
         flutter::EncodableValue("downloadEvent")},
        {flutter::EncodableValue(kEventValue),
         flutter::EncodableValue(flutter::EncodableMap{
             {flutter::EncodableValue("kind"),
              flutter::EncodableValue(
                  static_cast<int>(webviewDownloadEvent.kind))},
             {flutter::EncodableValue("url"),
              flutter::EncodableValue(webviewDownloadEvent.url)},
             {flutter::EncodableValue("resultFilePath"),
              flutter::EncodableValue(webviewDownloadEvent.resultFilePath)},
             {flutter::EncodableValue("bytesReceived"),
              flutter::EncodableValue(webviewDownloadEvent.bytesReceived)},
             {flutter::EncodableValue("totalBytesToReceive"),
              flutter::EncodableValue(
                  webviewDownloadEvent.totalBytesToReceive)},
             {flutter::EncodableValue("id"),
              flutter::EncodableValue(webviewDownloadEvent.id)},
             {flutter::EncodableValue("errorCode"),
              flutter::EncodableValue(webviewDownloadEvent.error_code)},
             {flutter::EncodableValue("description"),
              flutter::EncodableValue(webviewDownloadEvent.description)},
             {flutter::EncodableValue("managed"),
              flutter::EncodableValue(webviewDownloadEvent.managed)},
         })}});
    EmitEvent(event);
  });

  webview_->OnDownloadRequested(
      [this](const WebviewDownloadRequest &request,
             Webview::DownloadRequestedCompleter completer) {
        OnDownloadRequested(request, std::move(completer));
      });

  webview_->OnHistoryChanged([this](WebviewHistoryChanged historyChanged) {
    const auto event = flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue(kEventType),
         flutter::EncodableValue("historyChanged")},
        {flutter::EncodableValue(kEventValue),
         flutter::EncodableValue(flutter::EncodableMap{
             {flutter::EncodableValue("canGoBack"),
              flutter::EncodableValue(
                  static_cast<bool>(historyChanged.can_go_back))},
             {flutter::EncodableValue("canGoForward"),
              flutter::EncodableValue(
                  static_cast<bool>(historyChanged.can_go_forward))},
         })},
    });
    EmitEvent(event);
  });

  webview_->OnDevtoolsProtocolEvent([this](const std::string &json) {
    const auto event = flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue(kEventType),
         flutter::EncodableValue("securityStateChanged")},
        {flutter::EncodableValue(kEventValue), flutter::EncodableValue(json)}});
    EmitEvent(event);
  });

  webview_->OnDocumentTitleChanged([this](const std::string &title) {
    const auto event = flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue(kEventType),
         flutter::EncodableValue("titleChanged")},
        {flutter::EncodableValue(kEventValue), flutter::EncodableValue(title)},
    });
    EmitEvent(event);
  });

  webview_->OnCursorChanged([this](const HCURSOR cursor) {
    const auto &name = GetCursorName(cursor);
    const auto event = flutter::EncodableValue(
        flutter::EncodableMap{{flutter::EncodableValue(kEventType),
                               flutter::EncodableValue("cursorChanged")},
                              {flutter::EncodableValue(kEventValue), name}});
    EmitEvent(event);
  });

  webview_->OnWebMessageReceived([this](const std::string &message,
                                      const std::string &source) {
    flutter::EncodableMap event_map{
        {flutter::EncodableValue(kEventType),
         flutter::EncodableValue("webMessageReceived")},
        {flutter::EncodableValue(kEventValue), message}};
    if (!source.empty()) {
      event_map[flutter::EncodableValue("source")] =
          flutter::EncodableValue(source);
    }
    EmitEvent(flutter::EncodableValue(event_map));
  });

  webview_->OnFocusChanged([this](bool focused) {
    EmitEvent(flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue(kEventType),
         flutter::EncodableValue("focusChanged")},
        {flutter::EncodableValue(kEventValue),
         flutter::EncodableValue(focused)},
    }));
  });
  webview_->OnMoveFocusRequested([this](bool previous) {
    if (!event_sink_ || !surface_attached_) {
      return false;
    }
    EmitEvent(flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue(kEventType),
         flutter::EncodableValue("moveFocusRequested")},
        {flutter::EncodableValue(kEventValue),
         flutter::EncodableValue(previous)},
    }));
    return true;
  });

  webview_->OnPermissionRequested(
      [this](const std::string &url, WebviewPermissionKind kind,
             bool is_user_initiated,
             Webview::WebviewPermissionRequestedCompleter completer) {
        OnPermissionRequested(url, kind, is_user_initiated, completer);
      });

  webview_->OnNavigationRequested(
      [this](const std::string &url, bool is_user_initiated, bool is_redirected,
             Webview::WebviewNavigationRequestedCompleter completer) {
        OnNavigationRequested(url, is_user_initiated, is_redirected,
                              std::move(completer));
      });

  webview_->OnHttpAuthRequested(
      [this](const WebviewHttpAuthRequest &request,
             Webview::WebviewHttpAuthRequestedCompleter completer) {
        OnHttpAuthRequested(request, completer);
      });

  webview_->OnSslAuthError(
      [this](const WebviewSslAuthError &error,
             Webview::WebviewSslAuthErrorCompleter completer) {
        OnSslAuthError(error, completer);
      });

  webview_->OnJavaScriptDialogRequested(
      [this](const WebviewJavaScriptDialogRequest &request,
             Webview::WebviewJavaScriptDialogCompleter completer) {
        OnJavaScriptDialogRequested(request, completer);
      });

  webview_->OnContainsFullScreenElementChanged(
      [this](bool contains_fullscreen_element) {
        const auto event = flutter::EncodableValue(flutter::EncodableMap{
            {flutter::EncodableValue(kEventType),
             flutter::EncodableValue("containsFullScreenElementChanged")},
            {flutter::EncodableValue(kEventValue),
             contains_fullscreen_element}});
        EmitEvent(event);
      });
  webview_->OnProcessFailed([this](int kind) {
    EmitEvent(flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue(kEventType), flutter::EncodableValue("processFailed")},
        {flutter::EncodableValue(kEventValue), flutter::EncodableValue(kind)}}));
  });
}

void WebviewBridge::OnDownloadRequested(
    const WebviewDownloadRequest &request,
    Webview::DownloadRequestedCompleter completer) {
  auto arguments =
      std::make_unique<flutter::EncodableValue>(flutter::EncodableMap{
          {"id", request.id},
          {"url", request.url},
          {"suggestedFilename", request.suggested_filename},
          {"mimeType", request.mime_type},
          {"contentDisposition", request.content_disposition},
          {"contentLength", request.content_length},
      });
  method_channel_->InvokeMethod(
      "downloadRequested", std::move(arguments),
      std::make_unique<flutter::MethodResultFunctions<flutter::EncodableValue>>(
          [completer](const flutter::EncodableValue *value) {
            WebviewDownloadDecision decision;
            const auto map = value == nullptr
                                 ? nullptr
                                 : std::get_if<flutter::EncodableMap>(value);
            if (map == nullptr) {
              decision.error_code = "invalid_download_decision";
              completer(decision);
              return;
            }
            const auto read = [map](const char *key) {
              const auto found = map->find(flutter::EncodableValue(key));
              if (found == map->end())
                return std::string();
              const auto text = std::get_if<std::string>(&found->second);
              return text ? *text : std::string();
            };
            decision.action = read("action");
            decision.path = read("path");
            decision.error_code = read("errorCode");
            decision.description = read("description");
            completer(decision);
          },
          [completer](const std::string &code, const std::string &message,
                      const flutter::EncodableValue *) {
            completer({"cancel", "", code, message});
          },
          [completer]() {
            completer({"cancel", "", "download_delegate_unavailable",
                       "The download delegate is unavailable."});
          }));
}

void WebviewBridge::OnNavigationRequested(
    const std::string &url, bool is_user_initiated, bool is_redirected,
    Webview::WebviewNavigationRequestedCompleter completer) {
  auto args = std::make_unique<flutter::EncodableValue>(flutter::EncodableMap{
      {"url", url},
      {"isUserInitiated", is_user_initiated},
      {"isRedirected", is_redirected},
  });

  method_channel_->InvokeMethod(
      "navigationRequested", std::move(args),
      std::make_unique<flutter::MethodResultFunctions<flutter::EncodableValue>>(
          [completer](const flutter::EncodableValue *result) {
            const bool *allow =
                result == nullptr ? nullptr : std::get_if<bool>(result);
            completer(allow != nullptr && *allow);
          },
          [completer](const std::string &error_code,
                      const std::string &error_message,
                      const flutter::EncodableValue *error_details) {
            completer(false);
          },
          [completer]() { completer(false); }));
}

void WebviewBridge::OnPermissionRequested(
    const std::string &url, WebviewPermissionKind permissionKind,
    bool isUserInitiated,
    Webview::WebviewPermissionRequestedCompleter completer) {
  auto args = std::make_unique<flutter::EncodableValue>(flutter::EncodableMap{
      {"url", url},
      {"isUserInitiated", isUserInitiated},
      {"permissionKind", static_cast<int>(permissionKind)}});

  method_channel_->InvokeMethod(
      "permissionRequested", std::move(args),
      std::make_unique<flutter::MethodResultFunctions<flutter::EncodableValue>>(
          [completer](const flutter::EncodableValue *result) {
            auto allow = std::get_if<bool>(result);
            if (allow != nullptr) {
              return completer(*allow ? WebviewPermissionState::Allow
                                      : WebviewPermissionState::Deny);
            }
            completer(WebviewPermissionState::Default);
          },
          [completer](const std::string &error_code,
                      const std::string &error_message,
                      const flutter::EncodableValue *error_details) {
            completer(WebviewPermissionState::Default);
          },
          [completer]() { completer(WebviewPermissionState::Default); }));
}

void WebviewBridge::OnHttpAuthRequested(
    const WebviewHttpAuthRequest &request,
    Webview::WebviewHttpAuthRequestedCompleter completer) {
  auto args = std::make_unique<flutter::EncodableValue>(flutter::EncodableMap{
      {"url", request.url},
      {"challenge", request.challenge},
  });

  method_channel_->InvokeMethod(
      "httpAuthRequested", std::move(args),
      std::make_unique<flutter::MethodResultFunctions<flutter::EncodableValue>>(
          [completer](const flutter::EncodableValue *result) {
            const auto response =
                result == nullptr ? nullptr
                                  : std::get_if<flutter::EncodableMap>(result);
            if (response == nullptr) {
              completer(false, "", "");
              return;
            }

            bool accepted = false;
            auto action_it = response->find(flutter::EncodableValue("action"));
            if (action_it != response->end()) {
              const auto action = std::get_if<std::string>(&action_it->second);
              accepted = action != nullptr && *action == "proceed";
            }

            std::string user;
            auto user_it = response->find(flutter::EncodableValue("user"));
            if (user_it != response->end()) {
              if (const auto response_user =
                      std::get_if<std::string>(&user_it->second)) {
                user = *response_user;
              }
            }

            std::string password;
            auto password_it =
                response->find(flutter::EncodableValue("password"));
            if (password_it != response->end()) {
              if (const auto response_password =
                      std::get_if<std::string>(&password_it->second)) {
                password = *response_password;
              }
            }

            completer(accepted, user, password);
          },
          [completer](const std::string &error_code,
                      const std::string &error_message,
                      const flutter::EncodableValue *error_details) {
            completer(false, "", "");
          },
          [completer]() { completer(false, "", ""); }));
}

void WebviewBridge::OnSslAuthError(
    const WebviewSslAuthError &error,
    Webview::WebviewSslAuthErrorCompleter completer) {
  auto args = std::make_unique<flutter::EncodableValue>(flutter::EncodableMap{
      {"url", error.url},
      {"errorStatus", static_cast<int>(error.status)},
  });

  method_channel_->InvokeMethod(
      "sslAuthError", std::move(args),
      std::make_unique<flutter::MethodResultFunctions<flutter::EncodableValue>>(
          [completer](const flutter::EncodableValue *result) {
            const auto response =
                result == nullptr ? nullptr
                                  : std::get_if<flutter::EncodableMap>(result);
            if (response == nullptr) {
              completer(false);
              return;
            }

            bool proceed = false;
            auto action_it = response->find(flutter::EncodableValue("action"));
            if (action_it != response->end()) {
              const auto action = std::get_if<std::string>(&action_it->second);
              proceed = action != nullptr && *action == "proceed";
            }
            completer(proceed);
          },
          [completer](const std::string &error_code,
                      const std::string &error_message,
                      const flutter::EncodableValue *error_details) {
            completer(false);
          },
          [completer]() { completer(false); }));
}

void WebviewBridge::OnJavaScriptDialogRequested(
    const WebviewJavaScriptDialogRequest &request,
    Webview::WebviewJavaScriptDialogCompleter completer) {
  flutter::EncodableMap dialog_request{
      {"dialogType", JavaScriptDialogKindName(request.kind)},
      {"url", request.url},
      {"message", request.message},
  };
  if (request.default_text) {
    dialog_request[flutter::EncodableValue("defaultText")] =
        flutter::EncodableValue(*request.default_text);
  }

  auto args =
      std::make_unique<flutter::EncodableValue>(std::move(dialog_request));
  method_channel_->InvokeMethod(
      "javaScriptDialogRequested", std::move(args),
      std::make_unique<flutter::MethodResultFunctions<flutter::EncodableValue>>(
          [completer](const flutter::EncodableValue *result) {
            const auto response =
                result == nullptr ? nullptr
                                  : std::get_if<flutter::EncodableMap>(result);
            if (response == nullptr) {
              completer(false, std::nullopt);
              return;
            }

            bool accepted = false;
            auto action_it = response->find(flutter::EncodableValue("action"));
            if (action_it != response->end()) {
              const auto action = std::get_if<std::string>(&action_it->second);
              accepted = action != nullptr &&
                         (*action == "accept" || *action == "confirm");
            }

            std::optional<std::string> text;
            auto text_it = response->find(flutter::EncodableValue("text"));
            if (text_it != response->end()) {
              const auto response_text =
                  std::get_if<std::string>(&text_it->second);
              if (response_text != nullptr) {
                text = *response_text;
              }
            }

            completer(accepted, text);
          },
          [completer](const std::string &error_code,
                      const std::string &error_message,
                      const flutter::EncodableValue *error_details) {
            completer(false, std::nullopt);
          },
          [completer]() { completer(false, std::nullopt); }));
}

void WebviewBridge::SetCursorPos(double x, double y) {
  webview_->SetCursorPos(x, y);
}

void WebviewBridge::SetPointerUpdate(int64_t pointer, int64_t event, double x,
                                     double y, double size, double pressure) {
  webview_->SetPointerUpdate(static_cast<int32_t>(pointer),
                             static_cast<WebviewPointerEventKind>(event), x, y,
                             size, pressure);
}

void WebviewBridge::SetScrollDelta(double dx, double dy) {
  webview_->SetScrollDelta(dx, dy);
}

void WebviewBridge::SetPointerButtonState(int64_t button, bool is_down) {
  webview_->SetPointerButtonState(static_cast<WebviewPointerButton>(button),
                                  is_down);
}

std::optional<WindowsRenderingError>
WebviewBridge::SetSize(double width, double height, double scale_factor,
                       std::optional<SurfaceOrigin> origin) {
  if (!std::isfinite(width) || !std::isfinite(height) ||
      !std::isfinite(scale_factor) || width <= 0 || height <= 0 ||
      scale_factor <= 0 ||
      width >= static_cast<double>((std::numeric_limits<size_t>::max)()) ||
      height >= static_cast<double>((std::numeric_limits<size_t>::max)()) ||
      (origin && (!std::isfinite(origin->x) || !std::isfinite(origin->y))) ||
      scale_factor >=
          static_cast<double>((std::numeric_limits<float>::max)())) {
    return RenderingError("invalid_surface_size", "webview_surface_size",
                          "The WebView surface size is invalid.", E_INVALIDARG);
  }

  const bool resize = !surface_size_set_ || width != surface_width_ ||
                      height != surface_height_ || scale_factor != surface_scale_;
  const HRESULT surface_result = webview_->SetSurfaceSize(
      width, height, static_cast<float>(scale_factor), origin);
  if (FAILED(surface_result)) {
    return RenderingError("webview_surface_update_failed", "webview_surface",
                          "Updating the WebView surface failed.",
                          surface_result);
  }
  if (resize) {
    if (auto error = texture_bridge_->Resize()) {
      surface_size_set_ = false;
      webview_->SetVisible(false);
      return error;
    }
    surface_width_ = width;
    surface_height_ = height;
    surface_scale_ = scale_factor;
  }
  surface_size_set_ = true;
  return resize ? UpdateRenderingState() : std::nullopt;
}

std::optional<WindowsRenderingError>
WebviewBridge::SetSurfaceAttached(bool attached) {
  surface_attached_ = attached;
  return UpdateRenderingState();
}

void WebviewBridge::NotifyParentWindowPositionChanged() {
  webview_->NotifyParentWindowPositionChanged();
}

HRESULT WebviewBridge::SetFocus(bool focused, int64_t reason) {
  if (reason < COREWEBVIEW2_MOVE_FOCUS_REASON_PROGRAMMATIC ||
      reason > COREWEBVIEW2_MOVE_FOCUS_REASON_PREVIOUS) {
    return E_INVALIDARG;
  }
  if (focused && (!surface_attached_ || suspended_)) {
    return S_FALSE;
  }
  return webview_->SetFocus(
      focused, static_cast<COREWEBVIEW2_MOVE_FOCUS_REASON>(reason));
}

std::optional<WindowsRenderingError> WebviewBridge::UpdateRenderingState() {
  const bool should_render =
      surface_attached_ && surface_size_set_ && !suspended_;
  if (!should_render) {
    texture_bridge_->Stop();
    const HRESULT result = webview_->SetVisible(false);
    if (FAILED(result)) {
      return RenderingError("webview_visibility_update_failed",
                            "webview_visibility",
                            "Hiding the WebView surface failed.", result);
    }
    return std::nullopt;
  }

  const HRESULT visibility_result = webview_->SetVisible(true);
  if (FAILED(visibility_result)) {
    return RenderingError(
        "webview_visibility_update_failed", "webview_visibility",
        "Showing the WebView surface failed.", visibility_result);
  }
  if (auto error = texture_bridge_->Start()) {
    texture_bridge_->Stop();
    webview_->SetVisible(false);
    return error;
  }
  return std::nullopt;
}

void WebviewBridge::LoadUrl(const std::string &url) { webview_->LoadUrl(url); }

bool WebviewBridge::LoadRequest(const std::string &url,
                                const std::string &method,
                                const std::string &headers,
                                const std::vector<uint8_t> *body) {
  return webview_->LoadRequest(url, method, headers, body);
}

HRESULT WebviewBridge::LoadStringContent(const std::string &content) {
  return webview_->LoadStringContent(content);
}

bool WebviewBridge::Reload() { return webview_->Reload(); }

bool WebviewBridge::Stop() { return webview_->Stop(); }

bool WebviewBridge::GoBack() { return webview_->GoBack(); }

bool WebviewBridge::GoForward() { return webview_->GoForward(); }

bool WebviewBridge::Suspend() {
  suspended_ = true;
  texture_bridge_->Stop();
  if (webview_->Suspend()) {
    return true;
  }
  suspended_ = false;
  UpdateRenderingState();
  return false;
}

bool WebviewBridge::Resume() {
  if (!webview_->Resume()) {
    return false;
  }
  suspended_ = false;
  return !UpdateRenderingState().has_value();
}

HRESULT WebviewBridge::SetVirtualHostNameMapping(const std::string &host_name,
                                               const std::string &path,
                                               int64_t access_kind) {
  return webview_->SetVirtualHostNameMapping(
      host_name, path, static_cast<WebviewHostResourceAccessKind>(access_kind));
}

HRESULT WebviewBridge::ClearVirtualHostNameMapping(const std::string &host_name) {
  return webview_->ClearVirtualHostNameMapping(host_name);
}

void WebviewBridge::AddScriptToExecuteOnDocumentCreated(
    const std::string &script,
    std::function<void(bool success, const std::string &script_id)> result) {
  webview_->AddScriptToExecuteOnDocumentCreated(script, std::move(result));
}

bool WebviewBridge::RemoveScriptToExecuteOnDocumentCreated(
    const std::string &script_id) {
  return webview_->RemoveScriptToExecuteOnDocumentCreated(script_id);
}

void WebviewBridge::ExecuteScript(
    const std::string &script,
    std::function<void(bool success, const std::string &json_result)> result) {
  webview_->ExecuteScript(script, std::move(result));
}

bool WebviewBridge::PostWebMessage(const std::string &message) {
  return webview_->PostWebMessage(message);
}

bool WebviewBridge::SetUserAgent(const std::string *user_agent) {
  return webview_->SetUserAgent(user_agent);
}

std::optional<std::string> WebviewBridge::GetUserAgent() {
  return webview_->GetUserAgent();
}

bool WebviewBridge::SetJavaScriptEnabled(bool enabled) {
  return webview_->SetJavaScriptEnabled(enabled);
}

bool WebviewBridge::SetZoomControlEnabled(bool enabled) {
  return webview_->SetZoomControlEnabled(enabled);
}

HRESULT WebviewBridge::SetDevToolsEnabled(bool enabled) {
  return webview_->SetDevToolsEnabled(enabled);
}

HRESULT WebviewBridge::SetBrowserAcceleratorKeysEnabled(bool enabled) {
  return webview_->SetBrowserAcceleratorKeysEnabled(enabled);
}

HRESULT WebviewBridge::SetDownloadsEnabled(bool enabled) {
  return webview_->SetDownloadsEnabled(enabled);
}

bool WebviewBridge::SetBackgroundColor(int64_t color) {
  return webview_->SetBackgroundColor(static_cast<int32_t>(color));
}

bool WebviewBridge::SetZoomFactor(double zoom_factor) {
  return webview_->SetZoomFactor(zoom_factor);
}

bool WebviewBridge::OpenDevTools() { return webview_->OpenDevTools(); }

void WebviewBridge::SetJavaScriptDialogCallbacksEnabled(bool alert,
                                                        bool confirm,
                                                        bool prompt) {
  webview_->SetJavaScriptDialogCallbacksEnabled(alert, confirm, prompt);
}

void WebviewBridge::ClearCookies(
    std::function<void(bool success, bool had_cookies)> result) {
  webview_->ClearCookies(std::move(result));
}

bool WebviewBridge::SetCookie(const WebviewCookie &cookie) {
  return webview_->SetCookie(cookie);
}

void WebviewBridge::GetCookies(
    const std::string &url,
    std::function<void(bool success, std::vector<WebviewCookie> cookies)>
        result) {
  webview_->GetCookies(url, std::move(result));
}

bool WebviewBridge::DeleteCookie(const WebviewCookie &cookie) {
  return webview_->DeleteCookie(cookie);
}

bool WebviewBridge::DeleteCookiesWithNameAndUrl(const std::string &name,
                                                const std::string &url) {
  return webview_->DeleteCookiesWithNameAndUrl(name, url);
}

bool WebviewBridge::DeleteCookiesWithNameDomainAndPath(
    const std::string &name, const std::string &domain,
    const std::string &path) {
  return webview_->DeleteCookiesWithNameDomainAndPath(name, domain, path);
}

bool WebviewBridge::ClearCache() { return webview_->ClearCache(); }

void WebviewBridge::ClearLocalStorage(
    Webview::OperationCompletedCallback callback) {
  webview_->ClearLocalStorage(std::move(callback));
}

void WebviewBridge::ClearAllWebsiteData(
    Webview::WebsiteDataClearedCallback callback) {
  webview_->ClearAllWebsiteData(std::move(callback));
}

bool WebviewBridge::SetCacheDisabled(bool disabled) {
  return webview_->SetCacheDisabled(disabled);
}

void WebviewBridge::SetPopupWindowPolicy(int64_t policy) {
  switch (policy) {
  case 1:
    webview_->SetPopupWindowPolicy(WebviewPopupWindowPolicy::Deny);
    break;
  case 2:
    webview_->SetPopupWindowPolicy(WebviewPopupWindowPolicy::ShowInSameWindow);
    break;
  default:
    webview_->SetPopupWindowPolicy(WebviewPopupWindowPolicy::Allow);
    break;
  }
}

void WebviewBridge::SetNavigationRequestCallbacksEnabled(bool enabled) {
  webview_->SetNavigationRequestCallbacksEnabled(enabled);
}

void WebviewBridge::SetFpsLimit(int64_t max_fps) {
  if (max_fps == 0) {
    texture_bridge_->SetFpsLimit(std::nullopt);
    return;
  }
  texture_bridge_->SetFpsLimit(
      std::make_optional<int>(static_cast<int>(max_fps)));
}

} // namespace webview_all_windows
