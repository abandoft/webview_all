// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'package:flutter/foundation.dart';

enum WebViewCookieSameSite { none, lax, strict }

enum WebViewCookieAttribute {
  domain,
  path,
  expires,
  secure,
  httpOnly,
  sameSite,
  session,
}

@immutable
class WebViewCookieCapabilities {
  const WebViewCookieCapabilities({
    this.setHttpOnly = false,
    this.deleteByIdentity = false,
    this.readableAttributes = const {},
    this.limitation,
  });

  final bool setHttpOnly;
  final bool deleteByIdentity;

  /// Metadata exposed by native reads. Other fields may be null or, for
  /// domain/path, compatibility placeholders derived from the query URL.
  final Set<WebViewCookieAttribute> readableAttributes;
  final String? limitation;
}

/// A cookie in the website-data store selected by its cookie manager.
@immutable
class WebViewCookie {
  /// Creates a cookie, optionally specifying expiry and security attributes.
  const WebViewCookie({
    required this.name,
    required this.value,
    required this.domain,
    this.path = '/',
    this.expires,
    this.isSecure,
    this.isHttpOnly,
    this.sameSite,
    this.isSession,
  });

  /// The exact stored name. Writes require a non-empty HTTP token.
  /// For example, `id%26x` and `id&x` identify different cookies.
  final String name;

  /// The stored value, including any percent escapes or surrounding quotes.
  ///
  /// Writes must follow [RFC 6265 section 4.1.1](https://www.rfc-editor.org/rfc/rfc6265#section-4.1.1).
  /// Apply any application-specific encoding before setting the cookie.
  final String value;

  /// The domain-value of the cookie.
  ///
  /// Its value should match "domain-value" in RFC6265bis:
  /// https://datatracker.ietf.org/doc/html/draft-ietf-httpbis-rfc6265bis-02#section-4.1.1
  final String domain;

  /// The path-value of the cookie, set to `/` by default.
  ///
  /// Its value should match "path-value" in RFC6265bis:
  /// https://datatracker.ietf.org/doc/html/draft-ietf-httpbis-rfc6265bis-02#section-4.1.1
  final String path;

  /// UTC expiration instant; null leaves the native default when setting.
  /// A null value from a read may mean the platform cannot report this field.
  final DateTime? expires;
  final bool? isSecure;
  final bool? isHttpOnly;
  final WebViewCookieSameSite? sameSite;

  /// Read-only metadata; null when the platform cannot report it.
  final bool? isSession;

  // RFC 6265 section 4.1.1: HTTP token and cookie-octet, respectively.
  static final _invalidName = RegExp(r"[^!#$%&'*+.^_`|~0-9A-Za-z-]");
  static final _invalidValue = RegExp(r'[^\x21-\x7E]|[",;\\]');

  /// Checks cookie syntax before sending attributes to an engine.
  void validate({bool allowEmptyDomain = false}) {
    if (name.isEmpty || _invalidName.hasMatch(name)) {
      throw ArgumentError.value(name, 'cookie.name', 'Invalid cookie name.');
    }
    // Quotes may enclose the entire value. Retain them when serializing.
    final quoted =
        value.length >= 2 && value.startsWith('"') && value.endsWith('"');
    if (_invalidValue.hasMatch(
      quoted ? value.substring(1, value.length - 1) : value,
    )) {
      throw ArgumentError(
        'Invalid cookie value. Expected an RFC 6265 cookie-value.',
      );
    }
    _validateScope(allowEmptyDomain: allowEmptyDomain);
    if (sameSite == WebViewCookieSameSite.none && isSecure != true) {
      throw ArgumentError('SameSite=None requires isSecure: true.');
    }
  }

  void _validateScope({required bool allowEmptyDomain}) {
    if (RegExp(r'[\x00-\x20\x7F;/]').hasMatch(domain)) {
      throw ArgumentError.value(domain, 'cookie.domain');
    }
    if (RegExp(r'[\x00-\x1F\x7F;]').hasMatch(path)) {
      throw ArgumentError.value(path, 'cookie.path');
    }
    if ((!allowEmptyDomain && domain.isEmpty) ||
        (path.isNotEmpty && !path.startsWith('/'))) {
      throw ArgumentError('Invalid cookie domain or path.');
    }
  }

  /// An HTTPS URL suitable for native cookie stores accepting a URL.
  Uri get url =>
      _legacyUrl ??
      Uri(
        scheme: 'https',
        host: domain.replaceFirst(RegExp(r'^\.'), ''),
        path: path.isEmpty ? '/' : path,
      );

  Uri? get _legacyUrl {
    final uri = Uri.tryParse(domain);
    return uri != null &&
            (uri.scheme == 'https' || uri.scheme == 'http') &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty
        ? uri
        : null;
  }

  /// Normalizes the legacy URL domain accepted by Android and OHOS stores.
  WebViewCookie get forUrlStore {
    final uri = _legacyUrl;
    if (uri == null) return this;
    return WebViewCookie(
      name: name,
      value: value,
      domain: uri.host,
      path: path,
      expires: expires,
      isSecure: isSecure,
      isHttpOnly: isHttpOnly,
      sameSite: sameSite,
      isSession: isSession,
    );
  }

  /// Serializes a validated Set-Cookie header with the literal name and value.
  ///
  /// [encodeName] is ignored. Supply the exact stored name.
  String toSetCookieHeader({
    bool includeDomain = true,
    // webview_all_web 1.5.6 passes this argument and can resolve this interface.
    @Deprecated('Cookie names are written verbatim. Omit this argument.')
    bool encodeName = false,
  }) {
    validate(allowEmptyDomain: !includeDomain);
    return _serializeHeader(includeDomain: includeDomain);
  }

  String _serializeHeader({required bool includeDomain}) {
    final buffer = StringBuffer(
      '$name=$value; path=${path.isEmpty ? '/' : path}',
    );
    if (includeDomain) buffer.write('; domain=$domain');
    if (expires case final instant?) {
      final utc = instant.toUtc();
      const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      const months = [
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ];
      String two(int value) => value.toString().padLeft(2, '0');
      buffer.write(
        '; expires=${weekdays[utc.weekday - 1]}, ${two(utc.day)} ${months[utc.month - 1]} ${utc.year.toString().padLeft(4, '0')} ${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)} GMT',
      );
    }
    if (isSecure == true) buffer.write('; Secure');
    if (isHttpOnly == true) buffer.write('; HttpOnly');
    if (sameSite case final policy?) buffer.write('; SameSite=${policy.name}');
    return buffer.toString();
  }

  @override
  String toString() {
    return 'WebViewCookie{name: $name, value: $value, domain: $domain, path: $path}';
  }
}

/// Helpers for platform cookie stores.
extension WebViewCookieStore on WebViewCookie {
  /// Serializes a write for Android and OHOS stores that also take a URL.
  String toUrlStoreHeader() {
    final normalized = forUrlStore;
    normalized.validate();
    return normalized._serializeHeader(
      includeDomain:
          identical(normalized, this) &&
          !(name.startsWith('__Host-') && !domain.startsWith('.')),
    );
  }

  // Engines accept more names than HTTP tokens. Reject delimiters, controls
  // and surrounding spaces that could change the identity during parsing.
  static final _invalidStoredName = RegExp(r'^ | $|[\x00-\x1F\x7F-\x9F;=]');

  /// Checks only the stored identity, independently of the write rules.
  void validateForDeletion({bool allowEmptyDomain = false}) {
    if (name.isEmpty || _invalidStoredName.hasMatch(name)) {
      throw ArgumentError.value(name, 'cookie.name', 'Invalid cookie name.');
    }
    _validateScope(allowEmptyDomain: allowEmptyDomain);
  }

  /// Expires just this identity. Only a leading dot denotes a domain cookie.
  String toExpiredCookieHeader({bool allowEmptyDomain = false}) {
    validateForDeletion(allowEmptyDomain: allowEmptyDomain);
    return WebViewCookie(
      name: name,
      value: '',
      domain: domain,
      path: path,
      expires: DateTime.utc(1970),
      isSecure:
          name.startsWith('__Secure-') ||
          name.startsWith('__Host-') ||
          name.startsWith('__Http-'),
      isHttpOnly: name.startsWith('__Http-') || name.startsWith('__Host-Http-'),
    )._serializeHeader(includeDomain: domain.startsWith('.'));
  }
}
