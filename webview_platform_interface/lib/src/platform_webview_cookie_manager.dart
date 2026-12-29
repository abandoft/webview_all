// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'package:flutter/foundation.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'types/types.dart';
import 'webview_platform.dart' show WebViewPlatform;

/// Interface for a platform implementation of a cookie manager.
///
/// Platform implementations should extend this class rather than implement it
/// as `webview_all` does not consider newly added methods to be breaking
/// changes. Extending this class (using `extends`) ensures that the subclass
/// will get the default implementation, while platform implementations that
/// `implements` this interface will be broken by newly added
/// [PlatformWebViewCookieManager] methods.
abstract class PlatformWebViewCookieManager extends PlatformInterface {
  Future<WebViewCookieCapabilities> getCapabilities() async =>
      const WebViewCookieCapabilities();

  /// Deletes a cookie by its exact stored name, domain and path.
  ///
  /// Preserve the leading dot for domain cookies. A URL-only read may
  /// not identify the stored domain and path. Existing names can fall
  /// outside the syntax accepted by [setCookie].
  /// Completion does not confirm that the cookie previously existed.
  Future<bool> deleteCookie({
    required String name,
    required String domain,
    String path = '/',
  }) async {
    debugPrint(
      'webview_all: deleting an individual cookie is unavailable on this platform.',
    );
    return false;
  }

  /// Creates a new [PlatformWebViewCookieManager]
  factory PlatformWebViewCookieManager(
    PlatformWebViewCookieManagerCreationParams params,
  ) {
    assert(
      WebViewPlatform.instance != null,
      'A platform implementation for `webview_all` has not been set. Please '
      'ensure that an implementation of `WebViewPlatform` has been set to '
      '`WebViewPlatform.instance` before use. For unit testing, '
      '`WebViewPlatform.instance` can be set with your own test implementation.',
    );
    final PlatformWebViewCookieManager cookieManagerDelegate = WebViewPlatform
        .instance!
        .createPlatformCookieManager(params);
    PlatformInterface.verify(cookieManagerDelegate, _token);
    return cookieManagerDelegate;
  }

  /// Used by the platform implementation to create a new
  /// [PlatformWebViewCookieManager].
  ///
  /// Should only be used by platform implementations because they can't extend
  /// a class that only contains a factory constructor.
  @protected
  PlatformWebViewCookieManager.implementation(this.params)
    : super(token: _token);

  static final Object _token = Object();

  /// The parameters used to initialize the [PlatformWebViewCookieManager].
  final PlatformWebViewCookieManagerCreationParams params;

  /// Clears all cookies for all [WebView] instances.
  ///
  /// Returns true if cookies were present before clearing, else false.
  Future<bool> clearCookies() {
    throw UnimplementedError(
      'clearCookies is not implemented on the current platform',
    );
  }

  /// Sets a cookie for all [WebView] instances.
  Future<void> setCookie(WebViewCookie cookie) {
    throw UnimplementedError(
      'setCookie is not implemented on the current platform',
    );
  }

  // RFC 6265 section 5.2 limits whitespace around cookie fields to SP and HTAB.
  static final _cookieWhitespace = RegExp(r'^[ \t]+|[ \t]+$');

  /// Parses one Cookie pair or the first field of a Set-Cookie header.
  /// Only the first equals sign separates the name and value. Percent
  /// sequences are literal, even when they would be invalid UTF-8 in a URL.
  @protected
  ({String name, String value})? parseCookiePair(String field) {
    final separator = field.indexOf('=');
    if (separator <= 0) return null;
    final name = field
        .substring(0, separator)
        .replaceAll(_cookieWhitespace, '');
    if (name.isEmpty) return null;
    return (
      name: name,
      value: field.substring(separator + 1).replaceAll(_cookieWhitespace, ''),
    );
  }

  /// Parses a Cookie header from a store that does not report attributes.
  /// Keep duplicate names in store order and skip individual malformed fields.
  @protected
  List<WebViewCookie> parseCookieHeader(String? header, Uri url) {
    if (header == null || header.isEmpty) return [];
    return [
      for (final field in header.split(';'))
        if (parseCookiePair(field) case final pair?)
          WebViewCookie(name: pair.name, value: pair.value, domain: url.host),
    ];
  }

  /// Returns a list of existing cookies for the specified domain from all
  /// [WebView] instances of the application.
  Future<List<WebViewCookie>> getCookies(Uri url) {
    throw UnimplementedError(
      'getCookies is not implemented on the current platform',
    );
  }
}
