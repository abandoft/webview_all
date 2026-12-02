#ifndef WEBVIEW_ALL_LINUX_PLUGIN_PRIVATE_H_
#define WEBVIEW_ALL_LINUX_PLUGIN_PRIVATE_H_

#include "webview_all_linux/webview_all_linux_plugin.h"

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>
#include <webkit2/webkit2.h>

constexpr const gchar *kLinuxWebViewInstanceKey = "webview_all_linux_instance";

class DownloadPolicy;

struct _WebviewAllLinuxPlugin {
  GObject parent_instance;

  FlPluginRegistrar *registrar;
  FlMethodChannel *root_channel;
  GtkOverlay *overlay;
  GtkWidget *flutter_view;
  GtkWidget *flutter_input_widget;
  GHashTable *webviews;
  gint next_webview_id;
  guint input_region_update_source_id;
  gboolean disposing;
};

typedef struct {
  WebviewAllLinuxPlugin *plugin;
  gint id;
  WebKitUserContentManager *content_manager;
  WebKitWebView *web_view;
  void *browser_state;
  GCancellable *pending_load_request;
  GtkWidget *clip_container;
  GtkWidget *clip_host;
  FlMethodChannel *method_channel;
  FlEventChannel *event_channel;
  gboolean event_listening;
  gchar *last_emitted_uri;
  GHashTable *pending_nav_decisions;
  GHashTable *pending_auth_requests;
  GHashTable *pending_permission_requests;
  GHashTable *pending_script_dialogs;
  GHashTable *pending_tls_errors;
  GHashTable *pending_request_timeouts;
  GHashTable *js_channel_signal_ids;
  GHashTable *js_channels;
  GHashTable *js_channel_worlds;
  gboolean message_metadata_enabled;
  GHashTable *user_scripts;
  GPtrArray *user_script_order;
  gint next_request_id;
  gboolean console_enabled;
  gboolean scroll_enabled;
  gboolean java_script_alert_dialog_enabled;
  gboolean java_script_confirm_dialog_enabled;
  gboolean java_script_prompt_dialog_enabled;
  gboolean vertical_scrollbar_enabled;
  gboolean horizontal_scrollbar_enabled;
  gboolean zoom_enabled;
  DownloadPolicy *download_policy;
  gint media_playback_requires_user_gesture;
  const gchar *over_scroll_behavior;
  gint frame_x;
  gint frame_y;
  gint frame_width;
  gint frame_height;
  gint clip_x;
  gint clip_y;
  gint clip_width;
  gint clip_height;
  cairo_region_t *clip_region;
  gint64 frame_sequence;
  gboolean visible;
  double last_scroll_x;
  double last_scroll_y;
} LinuxWebView;

typedef struct {
  LinuxWebView *webview;
  gchar *name;
} JavaScriptChannelHandlerData;

typedef struct {
  GTlsCertificate *certificate;
  gchar *host;
  gchar *uri;
} PendingTlsError;

typedef struct {
  WebKitPolicyDecision *decision;
  gchar *uri;
  gboolean open_in_place;
} PendingNavigationDecision;

LinuxWebView *create_linux_webview(WebviewAllLinuxPlugin *self,
                                  GError **error = nullptr,
                                  gboolean incognito = FALSE,
                                  WebKitWebView *related = nullptr,
                                  const gchar* profile_name = nullptr);
void destroy_linux_webview(gpointer data);
void root_method_call_cb(FlMethodChannel *channel, FlMethodCall *method_call,
                         gpointer user_data);
GtkOverlay *ensure_overlay(WebviewAllLinuxPlugin *self);
void update_flutter_view_input_region(WebviewAllLinuxPlugin *self);
void schedule_flutter_view_input_region_update(WebviewAllLinuxPlugin *self);
void restore_flutter_view_input_region(WebviewAllLinuxPlugin *self);
void detach_linux_webview_host(WebviewAllLinuxPlugin *self);
void release_linux_webview_focus(LinuxWebView *webview);
void cancel_pending_request_timeout(LinuxWebView *webview, gint request_id);

#endif // WEBVIEW_ALL_LINUX_PLUGIN_PRIVATE_H_
