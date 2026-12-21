import 'dart:async';

import 'package:flutter/foundation.dart';

/// Resource response features available on the current platform.
@immutable
class WebViewResourceCapabilities {
  const WebViewResourceCapabilities({
    this.supportsResources = false,
    this.supportsStreaming = false,
    this.supportsStableResourceOrigin = false,
    this.usesLoopbackServer = false,
  });

  /// Whether application resources can be loaded through controller-issued URLs.
  final bool supportsResources;

  /// Whether a response can be delivered before its stream has finished.
  ///
  /// Windows supports files and bytes, but not incremental stream responses.
  final bool supportsStreaming;

  /// Whether [WebViewResourceDelegate.originId] can produce repeatable URLs.
  /// The website data store and engine still control persistence.
  final bool supportsStableResourceOrigin;

  /// Whether the selected transport uses a loopback HTTP server. Before
  /// configuration this describes the default transport. Recheck after setup.
  final bool usesLoopbackServer;
}

/// A request for an application resource URL issued by a WebView controller.
///
/// Ordinary network requests are handled by the WebView and do not reach this
/// callback. Header names are lowercase. Use [path] to route resources.
@immutable
class WebViewResourceRequest {
  WebViewResourceRequest({
    required this.uri,
    required this.method,
    required Map<String, String> headers,
    String? path,
    this.isForMainFrame,
    Uint8List? body,
    this.bodyAvailable = false,
  }) : headers = Map<String, String>.unmodifiable(headers),
       path = path ?? Uri.decodeComponent(uri.path),
       body = body == null ? null : Uint8List.fromList(body);

  final Uri uri;

  /// Decoded resource path, including its leading slash.
  ///
  /// This is relative to the controller's resource URL base.
  final String path;

  final String method;
  final Map<String, String> headers;

  /// Native metadata is null where the engine cannot identify a main frame.
  final bool? isForMainFrame;

  /// Null with bodyAvailable=false means unavailable, rather than an empty POST.
  final Uint8List? body;
  final bool bodyAvailable;
}

/// An application-supplied resource. This does not modify HTTP error callbacks.
///
/// File and byte responses support HEAD and single byte-range requests
/// automatically. Stream producers that support seeking must inspect request
/// headers and return the requested portion with status 206 and Content-Range.
/// The caller is responsible for authorizing any file it returns.
///
/// Android limits known-length resources to 2,147,483,647 bytes and cannot
/// reliably serve the full response after an If-Range mismatch. Unsupported
/// requests log a diagnostic and return 501.
@immutable
class WebViewResourceResponse {
  WebViewResourceResponse.bytes(
    Uint8List data, {
    required this.mimeType,
    this.statusCode = 200,
    Map<String, String> headers = const <String, String>{},
  }) : bytes = data,
       filePath = null,
       stream = null,
       contentLength = data.length,
       headers = Map<String, String>.unmodifiable(headers);

  /// Reads an absolute file path without loading the entire file into memory.
  WebViewResourceResponse.file(
    String absoluteFilePath, {
    required this.mimeType,
    this.statusCode = 200,
    Map<String, String> headers = const <String, String>{},
  }) : bytes = null,
       filePath = absoluteFilePath,
       stream = null,
       contentLength = null,
       headers = Map<String, String>.unmodifiable(headers);

  /// Delivers data incrementally on supported platforms.
  ///
  /// The subscription is cancelled when no longer needed. Prefer file responses
  /// for media that must seek. Windows logs a diagnostic and fails this resource;
  /// use [WebViewResourceResponse.file] or [WebViewResourceResponse.bytes] there.
  WebViewResourceResponse.stream(
    Stream<List<int>> data, {
    required this.mimeType,
    this.contentLength,
    this.statusCode = 200,
    Map<String, String> headers = const <String, String>{},
  }) : bytes = null,
       filePath = null,
       stream = data,
       headers = Map<String, String>.unmodifiable(headers);

  final String mimeType;

  /// Final response status. Supported ranges are 200–299 and 400–599.
  /// Redirect responses are not supported.
  final int statusCode;
  final Map<String, String> headers;
  final int? contentLength;
  final Uint8List? bytes;
  final String? filePath;
  final Stream<List<int>>? stream;
}

/// Supplies resources for URLs returned by a controller's getResourceUri.
///
/// Returning null produces a 404 for that resource. Other URLs retain normal
/// WebView behavior. Replacing or removing the delegate cancels pending work.
@immutable
class WebViewResourceDelegate {
  const WebViewResourceDelegate({
    required this.onRequest,
    this.requestTimeout,
    this.originId,
  });

  /// Opts into a stable origin for trusted application pages. Use 1–48
  /// lowercase ASCII letters, digits or internal hyphens. Leave null for a
  /// random controller-scoped URL. Only applies to setResourceDelegate.
  ///
  /// Pages sharing an ID and persistent profile may access each other's
  /// website data. Use different IDs for unrelated content. The ID is public.
  final String? originId;

  /// Maximum wait for the application resource callback and for each body read.
  ///
  /// Applies to resources installed with `setResourceDelegate`. The default is
  /// 30 seconds. Use a whole number of milliseconds from 1 through 300000.
  /// A progressing stream may take longer overall. Cancellation and cleanup
  /// have a separate deadline.
  final Duration? requestTimeout;

  final FutureOr<WebViewResourceResponse?> Function(
    WebViewResourceRequest request,
  )
  onRequest;
}
