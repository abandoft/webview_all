// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'package:webview_platform_interface/webview_platform_interface.dart';

/// Manages cookies pertaining to all WebViews.
///
/// ## Platform-Specific Features
/// This class contains an underlying implementation provided by the current
/// platform. Once a platform implementation is imported, the examples below
/// can be followed to use features provided by a platform's implementation.
///
/// {@macro webview_flutter.WebViewCookieManager.fromPlatformCreationParams}
///
/// Below is an example of accessing the platform-specific implementation for
/// iOS and Android:
///
/// ```dart
/// final WebViewCookieManager cookieManager = WebViewCookieManager();
///
/// if (WebViewPlatform.instance is WebKitWebViewPlatform) {
///   final WebKitWebViewCookieManager webKitManager =
///       cookieManager.platform as WebKitWebViewCookieManager;
/// } else if (WebViewPlatform.instance is AndroidWebViewPlatform) {
///   final AndroidWebViewCookieManager androidManager =
///       cookieManager.platform as AndroidWebViewCookieManager;
/// }
/// ```
class WebViewCookieManager {
  /// Queries readable cookie attributes and individual-deletion support.
  Future<WebViewCookieCapabilities> getCapabilities() =>
      platform.getCapabilities();

  /// Deletes a cookie by its stored name, domain and path.
  ///
  /// Use the exact name, including any literal percent escapes.
  /// Stored names such as `id_中` and `a@b` can be deleted even though
  /// [setCookie] rejects them.
  ///
  /// Returns true when the operation completes, including when no cookie
  /// existed, or false when unsupported. URL-only read APIs cannot recover
  /// the stored domain/path; keep the identity used when creating the cookie.
  Future<bool> deleteCookie({
    required String name,
    required String domain,
    String path = '/',
  }) => platform.deleteCookie(name: name, domain: domain, path: path);

  /// Constructs a [WebViewCookieManager].
  ///
  /// See [WebViewCookieManager.fromPlatformCreationParams] for setting
  /// parameters for a specific platform.
  WebViewCookieManager()
    : this.fromPlatformCreationParams(
        const PlatformWebViewCookieManagerCreationParams(),
      );

  /// Constructs a [WebViewCookieManager] from creation params for a specific
  /// platform.
  ///
  /// {@template webview_flutter.WebViewCookieManager.fromPlatformCreationParams}
  /// Below is an example of setting platform-specific creation parameters for
  /// iOS and Android:
  ///
  /// ```dart
  /// PlatformWebViewCookieManagerCreationParams params =
  ///     const PlatformWebViewCookieManagerCreationParams();
  ///
  /// if (WebViewPlatform.instance is WebKitWebViewPlatform) {
  ///   params = WebKitWebViewCookieManagerCreationParams
  ///       .fromPlatformWebViewCookieManagerCreationParams(
  ///     params,
  ///   );
  /// } else if (WebViewPlatform.instance is AndroidWebViewPlatform) {
  ///   params = AndroidWebViewCookieManagerCreationParams
  ///       .fromPlatformWebViewCookieManagerCreationParams(
  ///     params,
  ///   );
  /// }
  ///
  /// final WebViewCookieManager webViewCookieManager =
  ///     WebViewCookieManager.fromPlatformCreationParams(
  ///   params,
  /// );
  /// ```
  /// {@endtemplate}
  WebViewCookieManager.fromPlatformCreationParams(
    PlatformWebViewCookieManagerCreationParams params,
  ) : this.fromPlatform(PlatformWebViewCookieManager(params));

  /// Constructs a [WebViewCookieManager] from a specific platform
  /// implementation.
  WebViewCookieManager.fromPlatform(this.platform);

  /// Implementation of [PlatformWebViewCookieManager] for the current platform.
  final PlatformWebViewCookieManager platform;

  /// Clears cookies in this manager's store.
  /// Default managers use ordinary shared storage; session managers use the selected store.
  ///
  /// Returns true if cookies were present before clearing, else false.
  Future<bool> clearCookies() => platform.clearCookies();

  /// Sets a cookie in this manager's store.
  ///
  /// The plugin passes the name and value through without URL encoding.
  /// Invalid cookie syntax throws [ArgumentError]. Encode application data
  /// before calling this method if required by the site.
  ///
  /// Optional security and expiry attributes follow the platform store policy.
  /// Inspect [getCapabilities] before depending on metadata returned by reads.
  Future<void> setCookie(WebViewCookie cookie) => platform.setCookie(cookie);

  /// Gets cookies visible for [domain] from this manager's store.
  ///
  /// Names and values retain any percent escapes present in the store.
  /// For example, `a%2Bb` and `a+b` are distinct values.
  ///
  /// Each platform can have different url requirements. Please check individual
  /// platform implementation for details.
  Future<List<WebViewCookie>> getCookies({required Uri domain}) {
    return platform.getCookies(domain);
  }
}
