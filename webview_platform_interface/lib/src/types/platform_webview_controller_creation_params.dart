// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'package:flutter/foundation.dart';

import 'webview_session.dart';
import 'webview_browser.dart';
import 'webview_network.dart';

/// Object specifying creation parameters for creating a [PlatformWebViewController].
///
/// Platform specific implementations can add additional fields by extending
/// this class.
///
/// This example demonstrates how to extend the [PlatformWebViewControllerCreationParams] to
/// provide additional platform specific parameters.
///
/// When extending [PlatformWebViewControllerCreationParams] additional parameters
/// should always accept `null` or have a default value to prevent breaking
/// changes.
///
/// ```dart
/// class WKWebViewControllerCreationParams
///     extends PlatformWebViewControllerCreationParams {
///   WKWebViewControllerCreationParams._(
///     PlatformWebViewControllerCreationParams params, {
///     this.domain,
///   }) : super.fromPlatformWebViewControllerCreationParams(params);
///
///   factory WKWebViewControllerCreationParams.fromPlatformWebViewControllerCreationParams(
///     PlatformWebViewControllerCreationParams params, {
///     String? domain,
///   }) {
///     return WKWebViewControllerCreationParams._(params, domain: domain);
///   }
///
///   final String? domain;
/// }
/// ```
@immutable
class PlatformWebViewControllerCreationParams {
  /// Used by the platform implementation to create a new [PlatformWebViewController].
  const PlatformWebViewControllerCreationParams({
    WebViewSessionMode sessionMode = WebViewSessionMode.shared,
    WebViewMediaPlaybackPolicy? mediaPlaybackPolicy,
    String? profileName,
    List<String> customSchemes = const [],
    List<WebViewCustomScheme> customSchemeConfigurations = const [],
  }) : _sessionMode = sessionMode,
       _mediaPlaybackPolicy = mediaPlaybackPolicy,
       _profileName = profileName,
       _customSchemes = customSchemes,
       _customSchemeConfigurations = customSchemeConfigurations,
       _sourceParams = null;

  /// Preserves generic policies in const platform-specific converters.
  const PlatformWebViewControllerCreationParams.fromPlatformWebViewControllerCreationParams(
    PlatformWebViewControllerCreationParams params, {
    WebViewSessionMode? sessionMode,
    WebViewMediaPlaybackPolicy? mediaPlaybackPolicy,
    String? profileName,
    List<String>? customSchemes,
    List<WebViewCustomScheme>? customSchemeConfigurations,
  }) : _sessionMode = sessionMode,
       _mediaPlaybackPolicy = mediaPlaybackPolicy,
       _profileName = profileName,
       _customSchemes = customSchemes,
       _customSchemeConfigurations = customSchemeConfigurations,
       _sourceParams = params;

  final WebViewSessionMode? _sessionMode;
  final WebViewMediaPlaybackPolicy? _mediaPlaybackPolicy;
  final String? _profileName;
  final List<String>? _customSchemes;
  final List<WebViewCustomScheme>? _customSchemeConfigurations;

  bool get _inheritsSchemes =>
      _customSchemes == null && _customSchemeConfigurations == null;

  /// All declared names, including those supplied through the structured API.
  List<String> get customSchemes {
    if (_inheritsSchemes) {
      return List.unmodifiable(_sourceParams!.customSchemes);
    }
    final names = _customSchemes ?? const <String>[];
    final configurations = customSchemeConfigurations;
    if (configurations.isEmpty) return List.unmodifiable(names);
    final policies = <String, bool>{for (final name in names) name: false};
    for (final entry in configurations) {
      final previous = policies[entry.scheme];
      if (!isValidCustomWebViewScheme(entry.scheme) ||
          (previous != null && previous != entry.isSecure)) {
        throw ArgumentError.value(
          entry.scheme,
          'customSchemeConfigurations',
          'Invalid, reserved or conflicting scheme declaration.',
        );
      }
      policies[entry.scheme] = entry.isSecure;
    }
    return List.unmodifiable(policies.keys);
  }

  /// Explicit declarations only. Legacy names keep their original validation.
  List<WebViewCustomScheme> get customSchemeConfigurations => List.unmodifiable(
    _inheritsSchemes
        ? _sourceParams!.customSchemeConfigurations
        : _customSchemeConfigurations ?? const [],
  );

  /// Names to copy alongside [customSchemeConfigurations] in platform adapters.
  /// Read the public getter so older parameter subclasses keep their overrides.
  List<String> get legacyCustomSchemes {
    final explicit = customSchemeConfigurations.map((e) => e.scheme).toSet();
    return List.unmodifiable(customSchemes.where((s) => !explicit.contains(s)));
  }

  /// Subset requesting explicit secure registration in the native engine.
  List<String> get secureCustomSchemes => List.unmodifiable(
    customSchemeConfigurations
        .where((item) => item.isSecure)
        .map((item) => item.scheme)
        .toSet(),
  );

  /// A persistent named store. Query namedProfiles support before requesting it;
  /// private modes never silently become persistent named profiles.
  String? get profileName => _profileName ?? _sourceParams?.profileName;
  final PlatformWebViewControllerCreationParams? _sourceParams;

  /// Immutable website-data policy. Unsupported modes must never fall back to
  /// an ordinary profile, because that could expose existing login state.
  WebViewSessionMode get sessionMode =>
      _sessionMode ?? _sourceParams!.sessionMode;

  /// Applied before view creation where supported. Null retains engine defaults.
  WebViewMediaPlaybackPolicy? get mediaPlaybackPolicy =>
      _mediaPlaybackPolicy ?? _sourceParams?.mediaPlaybackPolicy;
}
