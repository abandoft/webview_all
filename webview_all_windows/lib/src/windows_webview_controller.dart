// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

// Keep the WebView2 recovery controls available on Flutter 3.35.
// ignore: deprecated_member_use
import 'package:flutter/material.dart'
    show FilledButton, Material, MaterialType, OutlinedButton;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as path;
import 'package:webview_platform_interface/webview_platform_interface.dart';

import 'windows_webview_cookie_manager.dart';
import 'windows_webview_data_manager.dart';

import 'windows_webview_types.dart' as native_types;
import 'windows_webview_native.dart' as native_webview;

const Duration _pendingWebView2RequestTimeout = Duration(seconds: 30);

String _singleLineWindowsLogValue(Object value) {
  return value.toString().replaceAll(RegExp(r'[\r\n]+'), ' ');
}

String _createWindowsVirtualHost(String prefix) {
  final Random random = Random.secure();
  final String token = List<String>.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    growable: false,
  ).join();
  return '$prefix-$token.webview.invalid';
}

class _LocalFolderMapping {
  _LocalFolderMapping(this.host);

  final String host;
  Future<void>? registration;
}

Future<void> _disposeFinalizedWindowsWebView(
  native_webview.WebviewController controller,
) async {
  try {
    await controller.dispose();
  } catch (_) {
    // The Flutter engine can already be detached when a finalizer runs.
    return;
  }
}

/// Windows-specific policy for popup windows.
enum WindowsPopupWindowPolicy {
  /// Allow popups to open separate windows.
  allow,

  /// Suppress popup windows.
  deny,

  /// Open popup content in the current window.
  sameWindow,
}

/// Creation parameters for [WindowsWebViewController].
@immutable
class WindowsWebViewControllerCreationParams
    extends PlatformWebViewControllerCreationParams {
  /// Creates a new [WindowsWebViewControllerCreationParams].
  const WindowsWebViewControllerCreationParams({
    super.sessionMode,
    super.mediaPlaybackPolicy,
    super.profileName,
    super.customSchemes,
    super.customSchemeConfigurations,
    this.popupWindowPolicy = WindowsPopupWindowPolicy.sameWindow,
    this.devToolsEnabled = false,
    this.browserAcceleratorKeysEnabled,
    this.downloadsEnabled,
  });

  /// Creates a [WindowsWebViewControllerCreationParams] from generic params.
  const WindowsWebViewControllerCreationParams.fromPlatformWebViewControllerCreationParams(
    PlatformWebViewControllerCreationParams params, {
    this.popupWindowPolicy = WindowsPopupWindowPolicy.sameWindow,
    this.devToolsEnabled = false,
    this.browserAcceleratorKeysEnabled,
    this.downloadsEnabled,
  }) : super.fromPlatformWebViewControllerCreationParams(params);

  // WebView2 fixes the scheme policy when it creates the environment. Keep
  // that same policy for subsequent delegate changes and related WebViews.
  factory WindowsWebViewControllerCreationParams._snapshot(
    PlatformWebViewControllerCreationParams params,
  ) {
    final windows = params is WindowsWebViewControllerCreationParams
        ? params
        : null;
    return WindowsWebViewControllerCreationParams(
      sessionMode: params.sessionMode,
      mediaPlaybackPolicy: params.mediaPlaybackPolicy,
      profileName: params.profileName,
      customSchemes: params.legacyCustomSchemes,
      customSchemeConfigurations: params.customSchemeConfigurations,
      popupWindowPolicy:
          windows?.popupWindowPolicy ?? WindowsPopupWindowPolicy.sameWindow,
      devToolsEnabled: windows?.devToolsEnabled ?? false,
      browserAcceleratorKeysEnabled: windows?.browserAcceleratorKeysEnabled,
      downloadsEnabled: windows?.downloadsEnabled,
    );
  }

  /// How popup windows should be handled.
  final WindowsPopupWindowPolicy popupWindowPolicy;

  /// Whether users can open DevTools through menus and keyboard shortcuts.
  ///
  /// Disabled by default in all build modes. Set to true to enable user access.
  /// Does not prevent the app from explicitly calling
  /// [WindowsWebViewController.openDevTools].
  final bool devToolsEnabled;

  /// Whether browser shortcuts such as reload, print and find are enabled.
  ///
  /// Null preserves the WebView2 default (enabled). Editing shortcuts remain
  /// available. Disabling requires ICoreWebView2Settings3.
  final bool? browserAcceleratorKeysEnabled;

  /// Whether this WebView can start downloads. Null preserves the default
  /// (enabled). Disabling downloads requires ICoreWebView2_4.
  final bool? downloadsEnabled;
}

/// Windows-specific creation parameters for [WindowsWebViewWidget].
@immutable
class WindowsWebViewWidgetCreationParams
    extends PlatformWebViewWidgetCreationParams {
  /// Creates a new [WindowsWebViewWidgetCreationParams].
  const WindowsWebViewWidgetCreationParams({
    super.key,
    required super.controller,
    super.layoutDirection,
    super.gestureRecognizers,
    this.scaleFactor,
    this.filterQuality = FilterQuality.none,
  });

  /// Creates a [WindowsWebViewWidgetCreationParams] from generic params.
  WindowsWebViewWidgetCreationParams.fromPlatformWebViewWidgetCreationParams(
    PlatformWebViewWidgetCreationParams params, {
    double? scaleFactor,
    FilterQuality filterQuality = FilterQuality.none,
  }) : this(
         key: params.key,
         controller: params.controller,
         layoutDirection: params.layoutDirection,
         gestureRecognizers: params.gestureRecognizers,
         scaleFactor: scaleFactor,
         filterQuality: filterQuality,
       );

  /// Optional rasterization scale factor.
  final double? scaleFactor;

  /// Filter quality for the underlying texture.
  final FilterQuality filterQuality;
}

/// Creation parameters for [WindowsNavigationDelegate].
@immutable
class WindowsNavigationDelegateCreationParams
    extends PlatformNavigationDelegateCreationParams {
  /// Creates a new [WindowsNavigationDelegateCreationParams].
  const WindowsNavigationDelegateCreationParams();

  /// Creates a [WindowsNavigationDelegateCreationParams] from generic params.
  const WindowsNavigationDelegateCreationParams.fromPlatformNavigationDelegateCreationParams(
    PlatformNavigationDelegateCreationParams params,
  );
}

/// A WebView2-backed implementation of [PlatformWebViewController].
class WindowsWebViewController extends PlatformWebViewController
    with WebViewResourceControllerMixin, WebViewNetworkControllerMixin {
  @override
  Future<bool> setPageZoom(double factor) async {
    if (!acceptsPageZoom(factor)) return false;
    return browserOperation('setPageZoom', false, () async {
      await setZoomFactor(factor);
      return true;
    });
  }

  @override
  Future<WebViewBrowserCapabilities> getBrowserCapabilities() async {
    await _ensureInitialized();
    final find = await _webviewController.supportsFind();
    final pdf = await _webviewController.supportsPdf();
    final newWindows = await _webviewController.supportsNewWindows();
    return WebViewBrowserCapabilities(
      stopLoading: true,
      pageZoom: true,
      newWindowDelegate: newWindows,
      windowCloseRequests: true,
      fullscreenEvents: true,
      processFailureEvents: true,
      clearHistory: true,
      viewportScreenshot: true,
      archiveFormats: const {WebViewArchiveFormat.mhtml},
      contextMenuControl: true,
      audioMuting:
          await _webviewController.browserFlag('supportsAudioMuting') ?? false,
      printing: pdf, // Both operations require ICoreWebView2_16.
      fullDocumentScreenshot: true,
      screenshotRegion: true,
      screenshotScale: true,
      pdfExport: pdf,
      pdfPageLayout: pdf,
      navigationHistory: true,
      historyNavigation: true,
      findText: find,
      findCaseSensitive: find,
      findMatchCount: find,
      popupWindowPolicies: const {
        WebViewPopupWindowPolicy.platformDefault,
        WebViewPopupWindowPolicy.deny,
        WebViewPopupWindowPolicy.sameView,
      },
      limitation:
          'Native text search requires a Runtime with the WebView2 Find API and always wraps around. Custom file selection and per-view autoplay gesture configuration are unavailable.',
    );
  }

  FutureOr<void> Function(WebViewNewWindowRequest<PlatformWebViewController>)?
  _newWindowDelegate;
  VoidCallback? _onWindowCloseRequested;
  bool _nativeFullscreen = false;

  @override
  bool get nativeNetworkBodies => true;
  @override
  Future<WebViewNetworkCapabilities> getNetworkCapabilities() async {
    await _ensureInitialized();
    final custom =
        params.customSchemes.isEmpty ||
        await _webviewController.supportsCustomSchemes();
    return WebViewNetworkCapabilities(
      contentRules: true,
      resourceTypes: {
        WebViewNetworkResourceType.document,
        WebViewNetworkResourceType.image,
        WebViewNetworkResourceType.styleSheet,
        WebViewNetworkResourceType.script,
        WebViewNetworkResourceType.font,
        WebViewNetworkResourceType.media,
        WebViewNetworkResourceType.raw,
        WebViewNetworkResourceType.ping,
        WebViewNetworkResourceType.other,
      },
      httpInterception: true,
      customSchemes: custom,
      customSchemeFetch: custom,
      supportsSecureCustomSchemes: custom,
      customSchemeRequestBodies: true,
      requestBodies: true,
      limitation:
          'Custom schemes use scheme://host/path and must be declared before environment creation. WebView2 only exposes bodies that can be cloned within the 4 MiB limit. Main-frame status is unavailable. Responses accept files or bytes; native request interception does not guarantee coverage of service workers, WebSocket traffic or redirect chains.',
    );
  }

  @override
  Future<bool> configureContentRules(List<Map<String, Object?>> rules) async {
    if (_isDisposed) return false;
    await _ensureInitialized();
    return await _webviewController.invokeBrowserOperation('setContentRules', {
          'rules': rules,
        }) ==
        true;
  }

  @override
  Future<bool> configureNetworkBridge(
    Map<String, Object?> configuration,
  ) async {
    if (_isDisposed) return false;
    await _ensureInitialized();
    return await _webviewController.invokeBrowserOperation(
          'configureNetworkBridge',
          configuration,
        ) ==
        true;
  }

  @override
  Future<PlatformWebViewController?> createRelatedController() =>
      browserOperation<PlatformWebViewController?>(
        'createRelatedController',
        null,
        () async {
          if (_isDisposed) return null;
          await _ensureInitialized();
          final child = WindowsWebViewController(
            params,
            sharedProfileName: _webviewController.profileName,
          );
          try {
            await child._ensureInitialized();
            return child;
          } catch (_) {
            await child.closeWebViewSession();
            rethrow;
          }
        },
      );

  @override
  Future<bool> clearNavigationHistory() =>
      browserOperation('clearNavigationHistory', false, () async {
        if (_isDisposed) return false;
        await _ensureInitialized();
        return _webviewController.clearNavigationHistory();
      });

  @override
  Future<void> setFullscreenDelegate(
    WebViewFullscreenDelegate? delegate,
  ) async {
    await _ensureInitialized();
    await updateFullscreenDelegate(delegate);
    if (_nativeFullscreen && delegate != null) await notifyFullscreenEntered();
  }

  @override
  Future<bool> exitFullscreen() async {
    if (_isDisposed || !_nativeFullscreen) return false;
    return exitDocumentFullscreen();
  }

  @override
  Future<void> setOnProcessFailed(
    FutureOr<void> Function(WebViewProcessFailure)? callback,
  ) async {
    await _ensureInitialized();
    updateProcessFailureCallback(callback);
  }

  @override
  Future<void> setNewWindowDelegate(
    FutureOr<void> Function(WebViewNewWindowRequest<PlatformWebViewController>)?
    delegate,
  ) async {
    await _ensureInitialized();
    if (delegate != null && !await _webviewController.supportsNewWindows()) {
      debugPrint(
        'webview_all_windows: native child-window attachment requires a Runtime with profile APIs; the requested delegate was not installed.',
      );
      return;
    }
    final previous = _newWindowDelegate;
    _newWindowDelegate = delegate;
    try {
      await _webviewController.setNewWindowDelegateEnabled(delegate != null);
    } catch (error) {
      _newWindowDelegate = previous;
      debugPrint(
        'webview_all_windows: new-window delegation is unavailable: $error',
      );
    }
  }

  @override
  Future<void> setOnWindowCloseRequested(VoidCallback? callback) async {
    await _ensureInitialized();
    _onWindowCloseRequested = callback;
  }

  Future<void> _handleNewWindowRequest(Map<Object?, Object?> args) async {
    final id = args['requestId']! as String;
    final request = WebViewNewWindowRequest<PlatformWebViewController>(
      url: (args['url'] as String?)?.isNotEmpty == true
          ? Uri.tryParse(args['url']! as String)
          : null,
      isUserGesture: args['isUserGesture'] as bool?,
      onCreateController: () async {
        if (_isDisposed) return null;
        final child = WindowsWebViewController(
          params,
          sharedProfileName: _webviewController.profileName,
        );
        try {
          await child._ensureInitialized();
        } catch (_) {
          try {
            await child.closeWebViewSession();
          } catch (_) {}
          rethrow;
        }
        return child;
      },
      onAttach: (child) async {
        if (_isDisposed ||
            child is! WindowsWebViewController ||
            child == this ||
            child._isDisposed) {
          await _webviewController.attachNewWindow(id, null);
          return false;
        }
        await child._ensureInitialized();
        final accepted = await _webviewController.attachNewWindow(
          id,
          child._webviewController,
        );
        if (!accepted) {
          debugPrint(
            'webview_all_windows: child-window attachment was rejected; use a fresh controller with the same profile and privacy mode before the request expires.',
          );
        }
        return accepted;
      },
      onReject: () async {
        await _webviewController.attachNewWindow(id, null);
      },
    );
    await dispatchWebViewNewWindowRequest(
      _isDisposed ? null : _newWindowDelegate,
      request,
    );
  }

  @override
  Future<bool> setAudioMuted(
    bool muted,
  ) => browserOperation('setAudioMuted', false, () async {
    await _ensureInitialized();
    final accepted =
        await _webviewController.browserFlag('setAudioMuted', muted) ?? false;
    if (!accepted) {
      debugPrint(
        'webview_all_windows: setAudioMuted is unavailable in this engine or the native view is closed.',
      );
    }
    return accepted;
  });

  @override
  Future<bool> setContextMenuEnabled(
    bool enabled,
  ) => browserOperation('setContextMenuEnabled', false, () async {
    await _ensureInitialized();
    final accepted =
        await _webviewController.browserFlag(
          'setContextMenuEnabled',
          enabled,
        ) ??
        false;
    if (!accepted) {
      debugPrint(
        'webview_all_windows: setContextMenuEnabled is unavailable in this engine or the native view is closed.',
      );
    }
    return accepted;
  });

  @override
  Future<Uint8List?> createArchive({required WebViewArchiveFormat format}) {
    if (format != WebViewArchiveFormat.mhtml) {
      return super.createArchive(format: format);
    }
    return capturePageData('Page archive', () async {
      if (_isDisposed) return null;
      await _ensureInitialized();
      return _webviewController.captureArchive();
    });
  }

  @override
  Future<WebViewPrintJob?> printPage({String jobName = 'Web page'}) async {
    if (_isDisposed) return null;
    await _ensureInitialized();
    return startNativePrint(
      jobName,
      (method, args) => _webviewController.invokeBrowserOperation(method, args),
    );
  }

  @override
  Future<Uint8List?> takeScreenshot({
    WebViewScreenshotOptions options = const WebViewScreenshotOptions(),
  }) => captureScreenshot(options, () async {
    await _ensureInitialized();
    return options.fullDocument
        ? _webviewController.captureFullDocument()
        : _webviewController.capturePage(pdf: false);
  });

  @override
  Future<Uint8List?> createPdf({WebViewPdfOptions? options}) =>
      capturePageData('createPdf', () async {
        await _ensureInitialized();
        if (options != null && !options.isValid) {
          throw ArgumentError('Invalid PDF paper size or margins.');
        }
        return _webviewController.capturePage(
          pdf: true,
          options: options?.toMap(),
        );
      });

  @override
  Future<void> stopLoading() async {
    await _ensureInitialized();
    _cancelNavigationPolicy();
    await _webviewController.stop();
  }

  @override
  Future<WebViewNavigationHistory> getNavigationHistory() async {
    await _ensureInitialized();
    final data = await _webviewController.getNavigationHistoryData();
    return WebViewNavigationHistory(
      currentIndex: (data['currentIndex'] as num?)?.toInt() ?? -1,
      items: (data['entries'] as List<Object?>? ?? []).whereType<Map>().map(
        (entry) => WebViewHistoryItem(
          url: entry['url'] as String,
          title: entry['title'] as String?,
          originalUrl: entry['userTypedURL'] as String?,
        ),
      ),
    );
  }

  @override
  Future<bool> goToHistoryIndex(int index) async {
    await _ensureInitialized();
    final data = await _webviewController.getNavigationHistoryData();
    final entries = data['entries'] as List<Object?>? ?? [];
    if (index < 0 || index >= entries.length) return false;
    if ((data['currentIndex'] as num?)?.toInt() == index) return true;
    _cancelNavigationPolicy();
    final entry = entries[index] as Map;
    try {
      return await _webviewController.navigateToHistoryEntry(
        (entry['id'] as num).toInt(),
      );
    } on PlatformException catch (error) {
      debugPrint(
        'webview_all_windows: the history entry is no longer available: ${error.message}',
      );
      return false;
    }
  }

  @override
  Future<WebViewFindResult?> findText(
    String text, {
    bool forward = true,
    bool caseSensitive = false,
    bool wrapAround = true,
  }) async {
    await _ensureInitialized();
    if (!wrapAround || !await _webviewController.supportsFind()) {
      debugPrint(
        'webview_all_windows: native text search requires a Runtime with the Find API and wrapAround: true; the requested search was skipped.',
      );
      return null;
    }
    if (text.isEmpty) {
      await clearFindMatches();
      return const WebViewFindResult(matchFound: false, matchCount: 0);
    }
    return serializeTextSearch(() async {
      final result = await _webviewController.findText(
        text,
        forward,
        caseSensitive,
      );
      return result == null ? null : WebViewFindResult.fromMap(result);
    });
  }

  @override
  Future<void> clearFindMatches() async {
    await _ensureInitialized();
    await serializeTextSearch(() => _webviewController.clearFindMatches());
  }

  @override
  Future<void> setPopupPolicy(WebViewPopupWindowPolicy policy) async {
    await _ensureInitialized();
    await _webviewController.setPopupWindowPolicy(switch (policy) {
      WebViewPopupWindowPolicy.deny =>
        native_types.WebviewPopupWindowPolicy.deny,
      WebViewPopupWindowPolicy.sameView =>
        native_types.WebviewPopupWindowPolicy.sameWindow,
      WebViewPopupWindowPolicy.platformDefault =>
        switch (_windowsParams.popupWindowPolicy) {
          WindowsPopupWindowPolicy.allow =>
            native_types.WebviewPopupWindowPolicy.allow,
          WindowsPopupWindowPolicy.deny =>
            native_types.WebviewPopupWindowPolicy.deny,
          WindowsPopupWindowPolicy.sameWindow =>
            native_types.WebviewPopupWindowPolicy.sameWindow,
        },
    });
  }

  @override
  String get resourceUrlScheme => 'https';
  @override
  bool get supportsStreamingResources => false;
  @override
  bool get nativeResourceBodies => true;

  @override
  Future<void> configureResourceBridge(
    String channel,
    String host,
    bool enabled,
  ) async {
    _throwIfDisposed();
    final timeoutMillis = resourceDelegateTimeout.inMilliseconds;
    await _ensureInitialized();
    await _webviewController.configureResources(
      channel,
      host,
      enabled,
      requestTimeoutMillis: timeoutMillis,
    );
  }

  /// Creates a [WindowsWebViewController].
  WindowsWebViewController(
    PlatformWebViewControllerCreationParams params, {
    String? sharedProfileName,
  }) : this._(
         WindowsWebViewControllerCreationParams._snapshot(params),
         sharedProfileName: sharedProfileName,
       );

  WindowsWebViewController._(
    WindowsWebViewControllerCreationParams params, {
    String? sharedProfileName,
  }) : _webviewController = native_webview.WebviewController(
         customSchemes: params.customSchemes,
         secureCustomSchemes: params.secureCustomSchemes,
         incognito: params.sessionMode != WebViewSessionMode.shared,
         profileName:
             sharedProfileName ??
             params.profileName ??
             (params.sessionMode == WebViewSessionMode.shared
                 ? null
                 : 'private_' +
                       List.generate(
                         16,
                         (_) => Random.secure()
                             .nextInt(256)
                             .toRadixString(16)
                             .padLeft(2, '0'),
                       ).join()),
       ),
       super.implementation(params) {
    if (params.mediaPlaybackPolicy != null) {
      debugPrint(
        'webview_all_windows: per-view autoplay gesture configuration is unavailable; the engine retains its normal media playback policy.',
      );
    }
    final WeakReference<WindowsWebViewController> weakThis =
        WeakReference<WindowsWebViewController>(this);
    _setInitializationFuture(_initialize(weakThis));
    _finalizer.attach(this, _webviewController, detach: this);
  }

  @override
  Future<void> prepareSession() => _ensureInitialized();

  @override
  PlatformWebViewCookieManager createSessionCookieManager() =>
      WindowsWebViewCookieManager.forController(_webviewController);

  @override
  PlatformWebViewDataManager createSessionDataManager() =>
      WindowsWebViewDataManager.forController(_webviewController);

  static final Finalizer<native_webview.WebviewController> _finalizer =
      Finalizer<native_webview.WebviewController>((
        native_webview.WebviewController controller,
      ) {
        unawaited(_disposeFinalizedWindowsWebView(controller));
      });

  final native_webview.WebviewController _webviewController;
  final Map<String, JavaScriptChannelParams> _javaScriptChannelParams =
      <String, JavaScriptChannelParams>{};
  final Map<String, String> _javaScriptChannelScriptIds = <String, String>{};
  final Map<String, String> _userScriptIds = <String, String>{};
  final Map<String, Completer<Object?>> _pendingAsyncJavaScriptInvocations =
      <String, Completer<Object?>>{};
  final _localFolderMappings = <(String, String), _LocalFolderMapping>{};
  final List<StreamSubscription<dynamic>> _subscriptions =
      <StreamSubscription<dynamic>>[];

  Future<void>? _initializationFuture;
  Future<void>? _disposeFuture;
  Completer<void> _navigationPolicyCancelled = Completer<void>();

  void _cancelNavigationPolicy() {
    if (!_navigationPolicyCancelled.isCompleted) {
      _navigationPolicyCancelled.complete();
    }
    _navigationPolicyCancelled = Completer<void>();
  }

  bool _isDisposed = false;
  WebViewDownloadDelegate? _downloadDelegate;
  int _downloadDelegateGeneration = 0;
  final Map<String, WebViewDownloadDelegate> _downloadDelegates = {};
  final Map<String, Completer<void>> _downloadDecisionCancellations = {};
  WindowsNavigationDelegate? _currentNavigationDelegate;
  Future<void> Function(bool enabled)? _navigationRequestListener;
  String? _currentUrl;
  String? _pageStartedUrl;
  String? _title;
  String? _userAgent;
  late final _WebView2Setting<bool> _devToolsEnabled = _WebView2Setting<bool>((
    bool enabled,
  ) {
    _throwIfDisposed();
    return _webviewController.setDevToolsEnabled(enabled);
  }, _windowsParams.devToolsEnabled);
  late final _WebView2Setting<bool> _browserAcceleratorKeysEnabled =
      _WebView2Setting<bool>((bool enabled) {
        _throwIfDisposed();
        return _webviewController.setBrowserAcceleratorKeysEnabled(enabled);
      }, _windowsParams.browserAcceleratorKeysEnabled);
  late final _WebView2Setting<bool> _downloadsEnabled = _WebView2Setting<bool>((
    bool enabled,
  ) {
    _throwIfDisposed();
    return _webviewController.setDownloadsEnabled(enabled);
  }, _windowsParams.downloadsEnabled);

  Iterable<_WebView2Setting<bool>> get _settings => <_WebView2Setting<bool>>[
    _devToolsEnabled,
    _browserAcceleratorKeysEnabled,
    _downloadsEnabled,
  ];
  bool _canGoBack = false;
  bool _canGoForward = false;
  bool _verticalScrollBarEnabled = true;
  bool _horizontalScrollBarEnabled = true;
  WebViewOverScrollMode _overScrollMode = WebViewOverScrollMode.always;
  bool _scrollBridgeInstalled = false;
  String? _consoleBridgeScriptId;
  String? _scrollBarStyleScriptId;
  String? _overScrollStyleScriptId;
  int _nextAsyncJavaScriptInvocationIdentifier = 0;
  int _nextUserScriptIdentifier = 0;

  void Function(JavaScriptConsoleMessage)? _onConsoleMessageCallback;
  Future<void> Function(JavaScriptAlertDialogRequest)?
  _onJavaScriptAlertDialogCallback;
  Future<bool> Function(JavaScriptConfirmDialogRequest)?
  _onJavaScriptConfirmDialogCallback;
  Future<String> Function(JavaScriptTextInputDialogRequest)?
  _onJavaScriptTextInputDialogCallback;
  void Function(ScrollPositionChange)? _onScrollPositionChangeCallback;
  void Function(PlatformWebViewPermissionRequest)?
  _onPlatformPermissionRequestCallback;

  WindowsWebViewControllerCreationParams get _windowsParams =>
      params as WindowsWebViewControllerCreationParams;

  static const String _channelMessageType = '__windows_webview_all_type';
  static const String _javaScriptChannelMessageType = 'javascriptChannel';
  static const String _consoleMessageType = 'consoleMessage';
  static const String _scrollMessageType = 'scrollPositionChange';
  static const String _asyncJavaScriptMessageType = 'asyncJavaScript';

  Future<T> _awaitPendingRequest<T>(
    Future<T> Function() decision, {
    required T fallback,
    required String requestName,
  }) async {
    try {
      return await decision().timeout(
        _pendingWebView2RequestTimeout,
        onTimeout: () {
          debugPrint(
            'webview_all_windows: $requestName did not complete within '
            '${_pendingWebView2RequestTimeout.inSeconds} seconds; the safe '
            'default was used.',
          );
          return fallback;
        },
      );
    } catch (error) {
      debugPrint(
        'webview_all_windows: $requestName failed; the safe default was used: '
        '${_singleLineWindowsLogValue(error)}',
      );
      return fallback;
    }
  }

  /// Explicitly initializes the shared WebView2 environment.
  ///
  /// This strict API fails after any environment has already been created.
  /// Prefer [ensureEnvironment] when independently initialized components may
  /// request the same configuration.
  static Future<void> initializeEnvironment({
    String? userDataPath,
    String? browserExePath,
    String? additionalArguments,
    List<WebViewCustomScheme> customSchemeConfigurations = const [],
  }) {
    final params = PlatformWebViewControllerCreationParams(
      customSchemeConfigurations: customSchemeConfigurations,
    );
    return native_webview.WebviewController.initializeEnvironment(
      customSchemes: customSchemeConfigurations.isEmpty
          ? null
          : params.customSchemes,
      secureCustomSchemes: params.secureCustomSchemes,
      userDataPath: userDataPath,
      browserExePath: browserExePath,
      additionalArguments: additionalArguments,
    );
  }

  /// Initializes the shared WebView2 environment idempotently.
  ///
  /// The environment is shared by WebViews attached to the same Flutter engine.
  /// With all options null, reuses the active environment or waits for its
  /// initialization, including custom options chosen by another component.
  /// Creates an environment with platform defaults if none exists.
  ///
  /// Supplying any option, including an empty string, requests a complete
  /// configuration, with omitted or empty options resolved to platform defaults.
  /// Equivalent configurations reuse the environment; conflicting ones fail
  /// without replacing it. Configure custom options before the first session
  /// capability query, WebView, cookie operation, or website-data clearing operation.
  static Future<void> ensureEnvironment({
    String? userDataPath,
    String? browserExePath,
    String? additionalArguments,
    List<WebViewCustomScheme> customSchemeConfigurations = const [],
  }) {
    final params = PlatformWebViewControllerCreationParams(
      customSchemeConfigurations: customSchemeConfigurations,
    );
    return native_webview.WebviewController.ensureEnvironment(
      customSchemes: customSchemeConfigurations.isEmpty
          ? null
          : params.customSchemes,
      secureCustomSchemes: params.secureCustomSchemes,
      userDataPath: userDataPath,
      browserExePath: browserExePath,
      additionalArguments: additionalArguments,
    );
  }

  /// Returns the installed WebView2 runtime version, if available.
  static Future<String?> getWebViewVersion() {
    return native_webview.WebviewController.getWebViewVersion();
  }

  Future<void> _initialize(
    WeakReference<WindowsWebViewController> weakThis,
  ) async {
    await _webviewController.initialize();
    _throwIfDisposed();
    _webviewController.setNavigationRequestedDelegate((
      String url,
      bool isUserInitiated,
      bool isRedirected,
    ) async {
      final approval = await weakThis.target?._approveNavigation(url);
      return approval != null && !approval.isCompleted;
    });
    _webviewController.setJavaScriptDialogRequestedDelegate((
      String dialogType,
      String url,
      String message,
      String? defaultText,
    ) {
      return weakThis.target?._handleJavaScriptDialogRequested(
        dialogType,
        url,
        message,
        defaultText,
      );
    });
    _webviewController.setHttpAuthRequestedDelegate((
      String url,
      String challenge,
    ) {
      return weakThis.target?._handleHttpAuthRequested(url, challenge);
    });
    _webviewController.setSslAuthErrorRequestedDelegate((
      String url,
      int errorStatus,
    ) {
      return weakThis.target?._handleSslAuthError(url, errorStatus);
    });
    await _webviewController.setPopupWindowPolicy(
      switch (_windowsParams.popupWindowPolicy) {
        WindowsPopupWindowPolicy.allow =>
          native_types.WebviewPopupWindowPolicy.allow,
        WindowsPopupWindowPolicy.deny =>
          native_types.WebviewPopupWindowPolicy.deny,
        WindowsPopupWindowPolicy.sameWindow =>
          native_types.WebviewPopupWindowPolicy.sameWindow,
      },
    );
    _throwIfDisposed();
    _subscriptions.addAll(<StreamSubscription<dynamic>>[
      _webviewController.containsFullScreenElementChanged.listen((active) {
        final owner = weakThis.target;
        if (owner == null || owner._isDisposed) return;
        owner._nativeFullscreen = active;
        unawaited(
          active
              ? owner.notifyFullscreenEntered()
              : owner.notifyFullscreenExited(),
        );
      }),
      _webviewController.processFailures.stream.listen((code) {
        final owner = weakThis.target;
        if (owner == null || owner._isDisposed) return;
        final mainFrameLost = code == 0 || code == 1;
        if (mainFrameLost) {
          owner._nativeFullscreen = false;
          owner._cancelPendingAsyncJavaScriptInvocations(
            const JavaScriptExecutionException(
              name: 'ProcessError',
              message: 'The renderer process exited.',
            ),
          );
        }
        unawaited(
          owner.notifyProcessFailed(
            WebViewProcessFailure(
              kind: switch (code) {
                0 => WebViewProcessFailureKind.browserExited,
                1 => WebViewProcessFailureKind.rendererExited,
                2 => WebViewProcessFailureKind.rendererUnresponsive,
                _ => WebViewProcessFailureKind.other,
              },
              recovery: code == 0
                  ? WebViewProcessRecovery.recreate
                  : code == 1
                  ? WebViewProcessRecovery.reload
                  : WebViewProcessRecovery.none,
              nativeCode: code,
              description: 'WebView2 reported process failure kind $code.',
            ),
          ),
        );
      }),
      _webviewController.newWindowRequests.stream.listen((args) {
        final owner = weakThis.target;
        if (owner != null) unawaited(owner._handleNewWindowRequest(args));
      }),
      _webviewController.windowCloseRequests.stream.listen((_) {
        final owner = weakThis.target;
        if (owner == null || owner._isDisposed) return;
        try {
          owner._onWindowCloseRequested?.call();
        } catch (error) {
          debugPrint(
            'webview_all_windows: window-close callback failed: $error',
          );
        }
      }),
      _webviewController.onDownloadEvent.listen((event) {
        weakThis.target?._handleDownloadEvent(event);
      }),
      _webviewController.url.listen((String url) {
        weakThis.target?._handleUrlChanged(url);
      }),
      _webviewController.title.listen((String title) {
        final target = weakThis.target;
        if (target == null || target._isDisposed) return;
        target._title = title;
        target._currentNavigationDelegate?._onTitleChange?.call(title);
      }),
      _webviewController.historyChanged.listen((
        native_webview.HistoryChanged value,
      ) {
        final WindowsWebViewController? target = weakThis.target;
        target?._canGoBack = value.canGoBack;
        target?._canGoForward = value.canGoForward;
      }),
      _webviewController.loadingState.listen((native_types.LoadingState state) {
        weakThis.target?._handleLoadingStateChanged(state);
      }),
      _webviewController.onLoadError.listen((
        native_types.WebErrorStatus status,
      ) {
        weakThis.target?._handleLoadError(status);
      }),
      _webviewController.httpResponseError.listen((
        native_webview.WebviewHttpResponseError error,
      ) {
        weakThis.target?._handleHttpResponseError(error);
      }),
      _webviewController.webMessageWithSource.listen((
        ({dynamic value, String? source}) event,
      ) {
        weakThis.target?._handleWebMessage(event.value, event.source);
      }),
    ]);
  }

  Future<void> _ensureInitialized() async {
    _throwIfDisposed();
    await _initializationFuture!;
    _throwIfDisposed();
    await _applySettings();
  }

  @override
  Future<void> setDownloadDelegate(WebViewDownloadDelegate? delegate) async {
    _throwIfDisposed();
    await _ensureInitialized();
    final previous = _downloadDelegate;
    final generation = ++_downloadDelegateGeneration;
    _downloadDelegate = delegate;
    final weakThis = WeakReference<WindowsWebViewController>(this);
    try {
      await _webviewController.setDownloadRequestedDelegate(
        delegate == null
            ? null
            : (arguments) =>
                  weakThis.target?._handleDownloadRequest(arguments) ??
                  Future<Map<String, Object?>>.value(
                    const WebViewDownloadDecision.cancel().toMap(),
                  ),
      );
      _throwIfDisposed();
    } catch (_) {
      if (!_isDisposed && generation == _downloadDelegateGeneration) {
        _downloadDelegate = previous;
      }
      rethrow;
    }
  }

  Future<Map<String, Object?>> _handleDownloadRequest(
    Map<dynamic, dynamic> args,
  ) async {
    final delegate = _downloadDelegate;
    final id = args['id'] as String?;
    if (_isDisposed ||
        delegate == null ||
        id == null ||
        _downloadDelegates.containsKey(id)) {
      return const WebViewDownloadDecision.cancel().toMap();
    }
    String? text(String key) {
      final value = args[key];
      return value is String && value.isNotEmpty ? value : null;
    }

    final length = (args['contentLength'] as num?)?.toInt();
    final request = WebViewDownloadRequest(
      id: id,
      url: text('url') ?? '',
      suggestedFilename: text('suggestedFilename'),
      mimeType: text('mimeType'),
      contentDisposition: text('contentDisposition'),
      contentLength: length != null && length >= 0 ? length : null,
      supportedActions: WebViewDownloadAction.values.toSet(),
    );
    final cancelled = Completer<void>();
    _downloadDelegates[id] = delegate;
    _downloadDecisionCancellations[id] = cancelled;
    try {
      final decision = await delegate.decide(
        request,
        cancelled: cancelled.future,
      );
      if (_isDisposed || !_downloadDelegates.containsKey(id)) {
        return const WebViewDownloadDecision.cancel().toMap();
      }
      if (decision.action == WebViewDownloadAction.saveToFile &&
          !path.windows.isAbsolute(decision.path!)) {
        throw ArgumentError.value(
          decision.path,
          'path',
          'An absolute Windows file path is required.',
        );
      }
      return decision.toMap();
    } catch (error) {
      if (cancelled.isCompleted) {
        return const WebViewDownloadDecision.cancel().toMap();
      }
      return <String, Object?>{
        'action': 'cancel',
        'errorCode': 'download_decision_failed',
        'description': error.toString(),
      };
    } finally {
      _downloadDecisionCancellations.remove(id);
    }
  }

  void _handleDownloadEvent(native_webview.WebviewDownloadEvent event) {
    if (_isDisposed || !event.managed) return;
    final delegate = _downloadDelegates[event.id] ?? _downloadDelegate;
    if (delegate == null) return;
    switch (event.kind) {
      case native_types.WebviewDownloadEventKind.downloadStarted:
        return;
      case native_types.WebviewDownloadEventKind.downloadProgress:
        delegate.notifyProgress(
          WebViewDownloadProgress(
            id: event.id,
            bytesReceived: event.bytesReceived,
            totalBytes: event.totalBytesToReceive >= 0
                ? event.totalBytesToReceive
                : null,
          ),
        );
        return;
      case native_types.WebviewDownloadEventKind.downloadCompleted:
      case native_types.WebviewDownloadEventKind.downloadCancelled:
      case native_types.WebviewDownloadEventKind.downloadFailed:
      case native_types.WebviewDownloadEventKind.downloadHandedOff:
        _downloadDelegates.remove(event.id);
        final pending = _downloadDecisionCancellations.remove(event.id);
        if (pending != null && !pending.isCompleted) pending.complete();
        delegate.notifyResult(
          WebViewDownloadResult(
            id: event.id,
            status: switch (event.kind) {
              native_types.WebviewDownloadEventKind.downloadCompleted =>
                WebViewDownloadStatus.completed,
              native_types.WebviewDownloadEventKind.downloadCancelled =>
                WebViewDownloadStatus.cancelled,
              native_types.WebviewDownloadEventKind.downloadHandedOff =>
                WebViewDownloadStatus.handedOff,
              _ => WebViewDownloadStatus.failed,
            },
            path:
                event.kind ==
                        native_types
                            .WebviewDownloadEventKind
                            .downloadCompleted &&
                    event.resultFilePath.isNotEmpty
                ? event.resultFilePath
                : null,
            errorCode: event.errorCode?.isEmpty ?? true
                ? null
                : event.errorCode,
            description: event.description?.isEmpty ?? true
                ? null
                : event.description,
          ),
        );
    }
  }

  Future<void> _applySettings() async {
    for (final _WebView2Setting<bool> setting in _settings) {
      _throwIfDisposed();
      await setting.apply();
    }
    _throwIfDisposed();
  }

  Future<void> _retryInitialization() async {
    _throwIfDisposed();
    final Future<void> previous = _initializationFuture!;
    try {
      await previous;
    } catch (_) {
      _throwIfDisposed();
      if (identical(_initializationFuture, previous)) {
        _setInitializationFuture(_prepareRetry());
      }
      await _initializationFuture!;
    }
    // A setting failure leaves the native view and its subscriptions intact.
    await _applySettings();
  }

  void _setInitializationFuture(Future<void> future) {
    _initializationFuture = future;
    unawaited(future.catchError((Object _) {}));
  }

  Future<void> _prepareRetry() async {
    final List<StreamSubscription<dynamic>> subscriptions =
        List<StreamSubscription<dynamic>>.of(_subscriptions);
    _subscriptions.clear();
    await Future.wait<void>(
      subscriptions.map(
        (StreamSubscription<dynamic> subscription) => subscription.cancel(),
      ),
    );
    _throwIfDisposed();
    await _initialize(WeakReference<WindowsWebViewController>(this));
  }

  StateError _disposedStateError() {
    return StateError('This Windows WebView controller has been disposed.');
  }

  void _throwIfDisposed() {
    if (_isDisposed) {
      throw _disposedStateError();
    }
  }

  /// Permanently releases this controller and its native WebView2 resources.
  ///
  /// Removing a WebView widget does not call this method because controllers
  /// can be detached and mounted again. Call this when the controller will no
  /// longer be used. A disposed controller cannot be reused.
  ///
  /// Repeated calls return the same cleanup operation.
  Future<void> dispose() {
    final Future<void>? existingFuture = _disposeFuture;
    if (existingFuture != null) {
      return existingFuture;
    }

    _isDisposed = true;
    _newWindowDelegate = null;
    _onWindowCloseRequested = null;
    _cancelNavigationPolicy();
    for (final entry in _downloadDelegates.entries.toList()) {
      entry.value.notifyResult(
        WebViewDownloadResult(
          id: entry.key,
          status: WebViewDownloadStatus.cancelled,
        ),
      );
    }
    _downloadDelegates.clear();
    for (final pending in _downloadDecisionCancellations.values) {
      if (!pending.isCompleted) pending.complete();
    }
    _downloadDecisionCancellations.clear();
    _downloadDelegate = null;
    _cancelPendingAsyncJavaScriptInvocations(
      const JavaScriptExecutionException(
        name: 'AbortError',
        message:
            'The WebView controller was disposed before JavaScript completed.',
      ),
    );
    _finalizer.detach(this);
    final Future<void> Function(bool enabled)? listener =
        _navigationRequestListener;
    if (listener != null) {
      _currentNavigationDelegate?._removeNavigationRequestListener(listener);
    }
    _navigationRequestListener = null;
    _currentNavigationDelegate = null;
    return _disposeFuture = _dispose();
  }

  Future<void> _dispose() async {
    disposeBrowserLifecycleCallbacks();
    disposeJavaScriptHandlers();
    final networkDisposal = disposeNetworkBridges();
    if (networkDisposal != null) await networkDisposal;
    final resourceDisposal = disposeResourceBridge();
    if (resourceDisposal != null) await resourceDisposal;
    // Initialization errors are reported by the operation that initialized the
    // controller. Disposal still has to release every resource created before
    // that failure, without reporting the same initialization error again.
    try {
      await _initializationFuture;
    } catch (_) {
      // Continue with cleanup.
    }

    await Future.wait<void>(
      _settings.map((_WebView2Setting<bool> setting) => setting.settled),
    );

    Object? cleanupError;
    StackTrace? cleanupStackTrace;
    final List<StreamSubscription<dynamic>> subscriptions =
        List<StreamSubscription<dynamic>>.of(_subscriptions);
    _subscriptions.clear();
    try {
      await Future.wait<void>(
        subscriptions.map(
          (StreamSubscription<dynamic> subscription) => subscription.cancel(),
        ),
        eagerError: false,
      );
    } catch (error, stackTrace) {
      cleanupError = error;
      cleanupStackTrace = stackTrace;
    }

    _webviewController.setNavigationRequestedDelegate(null);
    _webviewController.setJavaScriptDialogRequestedDelegate(null);
    _webviewController.setHttpAuthRequestedDelegate(null);
    _webviewController.setSslAuthErrorRequestedDelegate(null);
    _webviewController.setPermissionRequestedDelegate(null);
    try {
      await _webviewController.dispose();
    } catch (error, stackTrace) {
      cleanupError ??= error;
      cleanupStackTrace ??= stackTrace;
    }

    _javaScriptChannelParams.clear();
    _javaScriptChannelScriptIds.clear();
    _userScriptIds.clear();
    _localFolderMappings.clear();
    _onConsoleMessageCallback = null;
    _onJavaScriptAlertDialogCallback = null;
    _onJavaScriptConfirmDialogCallback = null;
    _onJavaScriptTextInputDialogCallback = null;
    _onScrollPositionChangeCallback = null;
    _onPlatformPermissionRequestCallback = null;
    _consoleBridgeScriptId = null;
    _scrollBarStyleScriptId = null;
    _overScrollStyleScriptId = null;

    if (cleanupError != null) {
      Error.throwWithStackTrace(
        cleanupError,
        cleanupStackTrace ?? StackTrace.current,
      );
    }
  }

  Future<void> _openWebView2DownloadPage() {
    return native_webview.WebviewController.openWebView2DownloadPage();
  }

  void _handleUrlChanged(String url) {
    _currentUrl = url;
    _pageStartedUrl ??= url;
    _currentNavigationDelegate?._onUrlChange?.call(UrlChange(url: url));
  }

  void _handleLoadingStateChanged(native_types.LoadingState state) {
    switch (state) {
      case native_types.LoadingState.none:
        break;
      case native_types.LoadingState.loading:
        _cancelPendingAsyncJavaScriptInvocations(
          const JavaScriptExecutionException(
            name: 'NavigationError',
            message: 'The page navigated before JavaScript completed.',
          ),
        );
        final url = _currentUrl ?? _pageStartedUrl ?? '';
        _pageStartedUrl = url;
        _currentNavigationDelegate?._onProgress?.call(0);
        _currentNavigationDelegate?._onPageStarted?.call(url);
        break;
      case native_types.LoadingState.navigationCompleted:
        final url = _currentUrl ?? _pageStartedUrl ?? '';
        _currentNavigationDelegate?._onProgress?.call(100);
        _currentNavigationDelegate?._onPageFinished?.call(url);
        _pageStartedUrl = null;
        break;
    }
  }

  void _handleLoadError(native_types.WebErrorStatus status) {
    _currentNavigationDelegate?._onWebResourceError?.call(
      WindowsWebResourceError(status, url: _currentUrl, isForMainFrame: true),
    );
  }

  void _handleHttpResponseError(native_webview.WebviewHttpResponseError error) {
    final Uri? uri = Uri.tryParse(error.url);
    _currentNavigationDelegate?._onHttpError?.call(
      HttpResponseError(
        request: uri == null
            ? null
            : WindowsWebResourceRequest._(
                uri: uri,
                method: error.method,
                headers: error.requestHeaders,
              ),
        response: WindowsWebResourceResponse._(
          uri: uri,
          statusCode: error.statusCode,
          headers: error.responseHeaders,
          reasonPhrase: error.reasonPhrase,
          mimeType: _mimeTypeFromResponseHeaders(error.responseHeaders),
        ),
      ),
    );
  }

  void _handleWebMessage(dynamic message, String? source) {
    if (message is! Map) {
      return;
    }

    final type = message[_channelMessageType] as String?;
    switch (type) {
      case _javaScriptChannelMessageType:
        final channelName = message['channelName'] as String?;
        final params = channelName == null
            ? null
            : _javaScriptChannelParams[channelName];
        if (params != null) {
          params.onMessageReceived(
            JavaScriptMessage(
              message: '${message['message'] ?? ''}',
              sourceUrl: source,
              // This WebMessageReceived event only reports the top-level
              // document, even if WebView2 could not provide its URL.
              isMainFrame: true,
            ),
          );
        }
        break;
      case _consoleMessageType:
        final callback = _onConsoleMessageCallback;
        if (callback != null) {
          callback(
            JavaScriptConsoleMessage(
              level: _parseJavaScriptLogLevel(message['level'] as String?),
              message: '${message['message'] ?? ''}',
            ),
          );
        }
        break;
      case _scrollMessageType:
        final callback = _onScrollPositionChangeCallback;
        if (callback != null) {
          callback(
            ScrollPositionChange(
              (message['x'] as num?)?.toDouble() ?? 0.0,
              (message['y'] as num?)?.toDouble() ?? 0.0,
            ),
          );
        }
        break;
      case _asyncJavaScriptMessageType:
        _handleAsyncJavaScriptMessage(message);
        break;
      default:
        break;
    }
  }

  void _handleAsyncJavaScriptMessage(Map<dynamic, dynamic> message) {
    final Object? rawIdentifier = message['identifier'];
    if (rawIdentifier is! String) {
      return;
    }
    final String identifier = rawIdentifier;
    final Completer<Object?>? completer = _pendingAsyncJavaScriptInvocations
        .remove(identifier);
    if (completer == null || completer.isCompleted) {
      return;
    }
    if (message['success'] == true) {
      completer.complete(message['value']);
      return;
    }
    completer.completeError(
      JavaScriptExecutionException(
        name: message['name']?.toString(),
        message:
            message['message']?.toString() ?? 'JavaScript execution failed.',
        javaScriptStackTrace: message['stack']?.toString(),
      ),
    );
  }

  void _cancelPendingAsyncJavaScriptInvocations(Object error) {
    cancelJavaScriptHandlerCalls();
    final List<Completer<Object?>> pending = _pendingAsyncJavaScriptInvocations
        .values
        .toList(growable: false);
    _pendingAsyncJavaScriptInvocations.clear();
    for (final Completer<Object?> completer in pending) {
      if (!completer.isCompleted) {
        completer.completeError(error);
      }
    }
  }

  Future<Map<String, Object?>?> _handleJavaScriptDialogRequested(
    String dialogType,
    String url,
    String message,
    String? defaultText,
  ) async {
    switch (dialogType) {
      case 'alert':
        final callback = _onJavaScriptAlertDialogCallback;
        if (callback == null) {
          return null;
        }
        return _awaitPendingRequest<Map<String, Object?>?>(
          () =>
              callback(
                JavaScriptAlertDialogRequest(message: message, url: url),
              ).then<Map<String, Object?>?>(
                (_) => <String, Object?>{'action': 'accept'},
              ),
          fallback: null,
          requestName: 'JavaScript alert callback',
        );
      case 'confirm':
        final callback = _onJavaScriptConfirmDialogCallback;
        if (callback == null) {
          return null;
        }
        return _awaitPendingRequest<Map<String, Object?>?>(
          () =>
              callback(
                JavaScriptConfirmDialogRequest(message: message, url: url),
              ).then<Map<String, Object?>?>(
                (bool confirmed) => <String, Object?>{
                  'action': confirmed ? 'confirm' : 'cancel',
                },
              ),
          fallback: null,
          requestName: 'JavaScript confirm callback',
        );
      case 'prompt':
        final callback = _onJavaScriptTextInputDialogCallback;
        if (callback == null) {
          return null;
        }
        return _awaitPendingRequest<Map<String, Object?>?>(
          () =>
              callback(
                JavaScriptTextInputDialogRequest(
                  message: message,
                  url: url,
                  defaultText: defaultText,
                ),
              ).then<Map<String, Object?>?>(
                (String text) => <String, Object?>{
                  'action': 'confirm',
                  'text': text,
                },
              ),
          fallback: null,
          requestName: 'JavaScript prompt callback',
        );
    }

    return null;
  }

  Future<Map<String, Object?>?> _handleHttpAuthRequested(
    String url,
    String challenge,
  ) async {
    final callback = _currentNavigationDelegate?._onHttpAuthRequest;
    if (callback == null) {
      return <String, Object?>{'action': 'cancel'};
    }

    final completer = Completer<Map<String, Object?>>();
    final Uri? uri = Uri.tryParse(url);
    try {
      callback(
        HttpAuthRequest(
          host: uri?.host ?? url,
          realm: _parseHttpAuthRealm(challenge),
          onProceed: (WebViewCredential credential) {
            if (completer.isCompleted) {
              return;
            }
            completer.complete(<String, Object?>{
              'action': 'proceed',
              'user': credential.user,
              'password': credential.password,
            });
          },
          onCancel: () {
            if (!completer.isCompleted) {
              completer.complete(<String, Object?>{'action': 'cancel'});
            }
          },
        ),
      );
    } catch (error) {
      if (completer.isCompleted) {
        debugPrint(
          'webview_all_windows: HTTP authentication callback failed after '
          'completing its decision; the completed decision was preserved: '
          '${_singleLineWindowsLogValue(error)}',
        );
        return completer.future;
      }
      debugPrint(
        'webview_all_windows: HTTP authentication callback failed; the request '
        'was canceled: ${_singleLineWindowsLogValue(error)}',
      );
      return <String, Object?>{'action': 'cancel'};
    }
    return _awaitPendingRequest<Map<String, Object?>>(
      () => completer.future,
      fallback: <String, Object?>{'action': 'cancel'},
      requestName: 'HTTP authentication callback',
    );
  }

  String? _parseHttpAuthRealm(String challenge) {
    final match = RegExp(
      r'realm=(?:"([^"]*)"|([^,\s]+))',
      caseSensitive: false,
    ).firstMatch(challenge);
    return match?.group(1) ?? match?.group(2);
  }

  String? _mimeTypeFromResponseHeaders(Map<String, String> headers) {
    for (final MapEntry<String, String> header in headers.entries) {
      if (header.key.toLowerCase() != 'content-type') {
        continue;
      }
      final String mimeType = header.value
          .split(';')
          .first
          .trim()
          .toLowerCase();
      return mimeType.isEmpty ? null : mimeType;
    }
    return null;
  }

  Future<Map<String, Object?>?> _handleSslAuthError(
    String url,
    int errorStatus,
  ) async {
    final callback = _currentNavigationDelegate?._onSslAuthError;
    if (callback == null) {
      return <String, Object?>{'action': 'cancel'};
    }

    final completer = Completer<Map<String, Object?>>();
    final status = _webErrorStatusFromIndex(errorStatus);
    try {
      callback(
        WindowsPlatformSslAuthError(
          description: _sslAuthErrorDescription(url, status),
          onProceed: () async {
            if (!completer.isCompleted) {
              completer.complete(<String, Object?>{'action': 'proceed'});
            }
          },
          onCancel: () async {
            if (!completer.isCompleted) {
              completer.complete(<String, Object?>{'action': 'cancel'});
            }
          },
        ),
      );
    } catch (error) {
      if (completer.isCompleted) {
        debugPrint(
          'webview_all_windows: SSL authentication callback failed after '
          'completing its decision; the completed decision was preserved: '
          '${_singleLineWindowsLogValue(error)}',
        );
        return completer.future;
      }
      debugPrint(
        'webview_all_windows: SSL authentication callback failed; the request '
        'was canceled: ${_singleLineWindowsLogValue(error)}',
      );
      return <String, Object?>{'action': 'cancel'};
    }
    return _awaitPendingRequest<Map<String, Object?>>(
      () => completer.future,
      fallback: <String, Object?>{'action': 'cancel'},
      requestName: 'SSL authentication callback',
    );
  }

  native_types.WebErrorStatus _webErrorStatusFromIndex(int index) {
    if (index < 0 || index >= native_types.WebErrorStatus.values.length) {
      return native_types.WebErrorStatus.WebErrorStatusUnknown;
    }
    return native_types.WebErrorStatus.values[index];
  }

  String _sslAuthErrorDescription(
    String url,
    native_types.WebErrorStatus status,
  ) {
    return 'SSL certificate error for $url: ${status.name}.';
  }

  Future<void> _updateJavaScriptDialogCallbacksEnabled() {
    return _webviewController.setJavaScriptDialogCallbacksEnabled(
      alert: _onJavaScriptAlertDialogCallback != null,
      confirm: _onJavaScriptConfirmDialogCallback != null,
      prompt: _onJavaScriptTextInputDialogCallback != null,
    );
  }

  JavaScriptLogLevel _parseJavaScriptLogLevel(String? level) {
    switch (level) {
      case 'debug':
        return JavaScriptLogLevel.debug;
      case 'error':
        return JavaScriptLogLevel.error;
      case 'info':
        return JavaScriptLogLevel.info;
      case 'warning':
        return JavaScriptLogLevel.warning;
      default:
        return JavaScriptLogLevel.log;
    }
  }

  @override
  Future<void> loadFile(String absoluteFilePath) async {
    await _ensureInitialized();
    if (!path.isAbsolute(absoluteFilePath)) {
      throw ArgumentError.value(
        absoluteFilePath,
        'absoluteFilePath',
        'File path must be absolute.',
      );
    }
    final file = File(absoluteFilePath);
    if (!file.existsSync()) {
      throw ArgumentError.value(
        absoluteFilePath,
        'absoluteFilePath',
        'File does not exist.',
      );
    }

    final String resolvedFilePath = file.resolveSymbolicLinksSync();
    await _loadLocalPage('app-file', path.dirname(resolvedFilePath), <String>[
      path.basename(resolvedFilePath),
    ]);
  }

  @override
  Future<void> loadFileWithParams(LoadFileParams params) {
    return loadFile(params.absoluteFilePath);
  }

  @override
  Future<void> loadFlutterAsset(String key) async {
    await _ensureInitialized();
    final List<String> assetSegments = _validateFlutterAssetKey(key);
    final String assetRootPath = _flutterAssetsRootPath();
    final assetPath = path.joinAll(<String>[assetRootPath, ...assetSegments]);
    final file = File(assetPath);
    if (!file.existsSync()) {
      throw ArgumentError.value(key, 'key', 'Asset for key "$key" not found.');
    }

    final String resolvedRootPath = Directory(
      assetRootPath,
    ).resolveSymbolicLinksSync();
    final String resolvedAssetPath = file.resolveSymbolicLinksSync();
    if (!path.isWithin(resolvedRootPath, resolvedAssetPath)) {
      throw ArgumentError.value(
        key,
        'key',
        'Asset path resolves outside the Flutter asset bundle.',
      );
    }

    await _loadLocalPage('flutter-assets', resolvedRootPath, assetSegments);
  }

  @override
  Future<void> loadHtmlString(String html, {String? baseUrl}) async {
    await _ensureInitialized();
    _cancelNavigationPolicy();
    final content = baseUrl == null ? html : _injectBaseUrl(html, baseUrl);
    await _webviewController.loadStringContent(content);
  }

  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    await _ensureInitialized();
    if (!params.uri.hasScheme) {
      throw ArgumentError(
        'LoadRequestParams#uri is required to have a scheme.',
      );
    }

    final approval = await _approveNavigation(params.uri.toString());
    if (approval == null || approval.isCompleted) {
      return;
    }

    await _webviewController.loadRequest(
      url: params.uri.toString(),
      method: params.method.serialize().toUpperCase(),
      headers: _serializeRequestHeaders(params.headers),
      body: params.body,
    );
  }

  @override
  Future<String?> currentUrl() async {
    await _ensureInitialized();
    return _currentUrl;
  }

  @override
  Future<bool> canGoBack() async {
    await _ensureInitialized();
    return _canGoBack;
  }

  @override
  Future<bool> canGoForward() async {
    await _ensureInitialized();
    return _canGoForward;
  }

  @override
  Future<void> goBack() async {
    await _ensureInitialized();
    _cancelNavigationPolicy();
    await _webviewController.goBack();
  }

  @override
  Future<void> goForward() async {
    await _ensureInitialized();
    _cancelNavigationPolicy();
    await _webviewController.goForward();
  }

  @override
  Future<void> reload() async {
    await _ensureInitialized();
    _cancelNavigationPolicy();
    await _webviewController.reload();
  }

  @override
  Future<void> clearCache() async {
    await _ensureInitialized();
    await _webviewController.clearCache();
  }

  @override
  Future<void> clearLocalStorage() async {
    await _ensureInitialized();
    await _webviewController.clearLocalStorage();
  }

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {
    await _ensureInitialized();
    final WindowsNavigationDelegate delegate =
        handler as WindowsNavigationDelegate;
    final Future<void> Function(bool enabled)? previousListener =
        _navigationRequestListener;
    if (previousListener != null) {
      _currentNavigationDelegate?._removeNavigationRequestListener(
        previousListener,
      );
    }

    _currentNavigationDelegate = delegate;
    final WeakReference<WindowsWebViewController> weakThis =
        WeakReference<WindowsWebViewController>(this);
    final Future<void> Function(bool enabled) listener = (bool enabled) async {
      final WindowsWebViewController? target = weakThis.target;
      if (target == null) {
        return;
      }
      try {
        await target._webviewController.setNavigationRequestCallbacksEnabled(
          enabled,
        );
      } catch (error) {
        debugPrint(
          'webview_all_windows: failed to update navigation request '
          'callbacks: ${_singleLineWindowsLogValue(error)}',
        );
        rethrow;
      }
    };
    _navigationRequestListener = listener;
    delegate._addNavigationRequestListener(listener);
    await _webviewController.setNavigationRequestCallbacksEnabled(
      delegate._onNavigationRequest != null,
    );
  }

  @override
  Future<void> runJavaScript(String javaScript) async {
    await _ensureInitialized();
    await _webviewController.executeScript(javaScript);
  }

  @override
  Future<Object> runJavaScriptReturningResult(String javaScript) async {
    await _ensureInitialized();
    final dynamic result = await _webviewController.executeScript(javaScript);
    if (result == null) {
      throw ArgumentError(
        'The JavaScript returned `null` or `undefined`, which is unsupported.',
      );
    }
    return result as Object;
  }

  @override
  Future<Object?> callAsyncJavaScript(JavaScriptInvocationParams params) async {
    if (!params.world.isPage) return invokeAsyncJavaScriptInWorld(params);
    await _ensureInitialized();
    final String identifier = _createWindowsVirtualHost(
      'async-${++_nextAsyncJavaScriptInvocationIdentifier}',
    );
    final Completer<Object?> completer = Completer<Object?>();
    _pendingAsyncJavaScriptInvocations[identifier] = completer;

    final Future<Object?> completion = completer.future.timeout(
      params.timeout,
      onTimeout: () {
        _pendingAsyncJavaScriptInvocations.remove(identifier);
        throw TimeoutException(
          'The asynchronous JavaScript invocation timed out.',
          params.timeout,
        );
      },
    );
    try {
      final List<Object?> values = await Future.wait<Object?>(<Future<Object?>>[
        _webviewController.executeScript(
          _buildAsyncJavaScriptInvocation(identifier, params),
        ),
        completion,
      ], eagerError: true);
      return values[1];
    } catch (error, stackTrace) {
      _pendingAsyncJavaScriptInvocations.remove(identifier);
      if (!completer.isCompleted) {
        completer.completeError(error, stackTrace);
      }
      rethrow;
    }
  }

  @override
  Future<bool> isOffscreenWebViewSupported() async => true;

  @override
  Future<void> closeOffscreenWebView() => dispose();

  @override
  Future<WebViewJavaScriptCapabilities> getJavaScriptCapabilities({
    WebViewJavaScriptWorld world = WebViewJavaScriptWorld.page,
  }) async => const WebViewJavaScriptCapabilities(
    supportsPromiseHandlers: true,
    userScriptInjectionTimes: {
      WebViewUserScriptInjectionTime.documentStart,
      WebViewUserScriptInjectionTime.documentEnd,
    },
    supportsTrustedFrameInformation: true,
    documentEndIsEmulated: true,
    limitation:
        'Windows supports main-document handlers. Isolated worlds and verified security origins are unavailable.',
  );

  @override
  Future<bool> isUserScriptInjectionSupported(
    WebViewUserScriptInjectionTime injectionTime,
  ) async {
    await _ensureInitialized();
    return true;
  }

  @override
  Future<String> addUserScript(WebViewUserScript userScript) async {
    if (!userScript.world.isPage) {
      throw UnsupportedError(
        'Isolated user scripts are unavailable on this platform. Use tryAddUserScript to skip unsupported scripts with a warning.',
      );
    }

    await _ensureInitialized();
    final String identifier = 'webview_all_${++_nextUserScriptIdentifier}';
    final String scoped = buildUserScriptSource(
      userScript,
      platformHandlesMainFrameOnly: false,
    );
    final String source =
        userScript.injectionTime == WebViewUserScriptInjectionTime.documentEnd
        ? buildDocumentEndScript(scoped)
        : scoped;
    final String? nativeIdentifier = await _webviewController
        .addScriptToExecuteOnDocumentCreated(source);
    if (nativeIdentifier == null) {
      throw StateError('WebView2 did not return a user-script identifier.');
    }
    _userScriptIds[identifier] = nativeIdentifier;
    return identifier;
  }

  @override
  Future<void> removeUserScript(String identifier) async {
    await _ensureInitialized();
    final String? nativeIdentifier = _userScriptIds.remove(identifier);
    if (nativeIdentifier != null) {
      try {
        await _webviewController.removeScriptToExecuteOnDocumentCreated(
          nativeIdentifier,
        );
      } catch (_) {
        _userScriptIds[identifier] = nativeIdentifier;
        rethrow;
      }
    }
  }

  @override
  Future<void> removeAllUserScripts() async {
    for (final identifier in _userScriptIds.keys.toList()) {
      if (!isJavaScriptBridgeScript(identifier)) {
        await removeUserScript(identifier);
      }
    }
  }

  String _buildAsyncJavaScriptInvocation(
    String identifier,
    JavaScriptInvocationParams params,
  ) {
    final String argumentNames = params.arguments.keys.join(',');
    final String argumentValues = params.arguments.keys
        .map((String name) => '__arguments[${jsonEncode(name)}]')
        .join(',');
    return '''
(()=>{
  const __identifier=${jsonEncode(identifier)};
  const __arguments=JSON.parse(${jsonEncode(jsonEncode(params.arguments))});
  const __post=(payload)=>window.chrome.webview.postMessage(payload);
  const __postError=(error)=>__post({
    ${jsonEncode(_channelMessageType)}:${jsonEncode(_asyncJavaScriptMessageType)},
    identifier:__identifier,
    success:false,
    name:error&&error.name?String(error.name):null,
    message:error&&error.message?String(error.message):String(error),
    stack:error&&error.stack?String(error.stack):null
  });
  Promise.resolve()
    .then(()=>(async function($argumentNames){
${params.functionBody}
    })($argumentValues))
    .then((value)=>{
      try {
        const encoded=JSON.stringify(value);
        __post({
          ${jsonEncode(_channelMessageType)}:${jsonEncode(_asyncJavaScriptMessageType)},
          identifier:__identifier,
          success:true,
          value:encoded===undefined?null:JSON.parse(encoded)
        });
      } catch(error) {
        __postError(error);
      }
    },__postError);
})();
''';
  }

  @override
  Future<void> addJavaScriptChannel(
    JavaScriptChannelParams javaScriptChannelParams,
  ) async {
    await _ensureInitialized();
    final name = javaScriptChannelParams.name;
    if (name.isEmpty) {
      throw ArgumentError.value(
        name,
        'javaScriptChannelParams.name',
        'JavaScript channel name must not be empty.',
      );
    }
    if (_javaScriptChannelParams.containsKey(name)) {
      throw ArgumentError(
        'A JavaScriptChannel with name `$name` already exists.',
      );
    }

    _javaScriptChannelParams[name] = javaScriptChannelParams;
    final String encodedName = jsonEncode(name);
    final String script =
        '''
      (function() {
      const channelName = $encodedName;
      window[channelName] = {
        postMessage: function(message) {
          window.chrome.webview.postMessage({
            ${jsonEncode(_channelMessageType)}: ${jsonEncode(_javaScriptChannelMessageType)},
            "channelName": channelName,
            "message": String(message)
          });
        }
      };
      })();
    ''';
    final scriptId = await _webviewController
        .addScriptToExecuteOnDocumentCreated(script);
    if (scriptId != null) {
      _javaScriptChannelScriptIds[name] = scriptId;
    }
    await _executeScriptBestEffort('JavaScript channel "$name"', script);
  }

  @override
  Future<void> removeJavaScriptChannel(String javaScriptChannelName) async {
    await _ensureInitialized();
    _javaScriptChannelParams.remove(javaScriptChannelName);
    final scriptId = _javaScriptChannelScriptIds.remove(javaScriptChannelName);
    if (scriptId != null) {
      await _webviewController.removeScriptToExecuteOnDocumentCreated(scriptId);
    }
    await _executeScriptBestEffort(
      'JavaScript channel "$javaScriptChannelName" removal',
      'delete window[${jsonEncode(javaScriptChannelName)}];',
    );
  }

  @override
  Future<String?> getTitle() async {
    await _ensureInitialized();
    return _title;
  }

  @override
  Future<void> scrollTo(int x, int y) async {
    await runJavaScript('window.scrollTo($x, $y);');
  }

  @override
  Future<void> scrollBy(int x, int y) async {
    await runJavaScript('window.scrollBy($x, $y);');
  }

  @override
  Future<void> setVerticalScrollBarEnabled(bool enabled) async {
    await _ensureInitialized();
    if (_verticalScrollBarEnabled == enabled) {
      return;
    }

    _verticalScrollBarEnabled = enabled;
    await _updateScrollBarStyle();
  }

  @override
  Future<void> setHorizontalScrollBarEnabled(bool enabled) async {
    await _ensureInitialized();
    if (_horizontalScrollBarEnabled == enabled) {
      return;
    }

    _horizontalScrollBarEnabled = enabled;
    await _updateScrollBarStyle();
  }

  @override
  bool supportsSetScrollBarsEnabled() {
    return true;
  }

  @override
  Future<Offset> getScrollPosition() async {
    final value = await runJavaScriptReturningResult(
      '({x: window.scrollX || window.pageXOffset || 0, '
      'y: window.scrollY || window.pageYOffset || 0})',
    );
    final position = value as Map<Object?, Object?>;
    return Offset(
      (position['x'] as num?)?.toDouble() ?? 0,
      (position['y'] as num?)?.toDouble() ?? 0,
    );
  }

  @override
  Future<void> enableZoom(bool enabled) async {
    await _ensureInitialized();
    await _webviewController.setZoomControlEnabled(enabled);
  }

  /// Sets whether users can open DevTools through menus and keyboard shortcuts.
  ///
  /// Disabled by default. Does not close existing DevTools or prevent the app
  /// from calling [openDevTools]. Changes apply on the next top-level navigation.
  Future<void> setDevToolsEnabled(bool enabled) async {
    _throwIfDisposed();
    _devToolsEnabled.request(enabled);
    await _ensureInitialized();
  }

  /// Sets whether browser-specific accelerator keys are enabled.
  ///
  /// When disabled, WebView2 stops acting on browser-specific keys such as
  /// F5 (reload), Ctrl+P (print), Ctrl+F (find) and Ctrl+Shift+I (DevTools).
  /// Enabled by default. Disabling requires `ICoreWebView2Settings3`; on a
  /// Runtime without it this throws a [PlatformException].
  /// Changes apply on the next top-level navigation. Text-editing shortcuts
  /// remain enabled; disabled browser shortcuts are not forwarded to Flutter.
  Future<void> setBrowserAcceleratorKeysEnabled(bool enabled) async {
    _throwIfDisposed();
    _browserAcceleratorKeysEnabled.request(enabled);
    await _ensureInitialized();
  }

  /// Sets whether the page may start downloads.
  ///
  /// When disabled, new downloads are cancelled without saving the downloaded
  /// file or showing the download UI. Existing downloads are not cancelled.
  /// Enabled by default. Disabling requires `ICoreWebView2_4`; an unavailable
  /// download handler causes a [PlatformException], not a silent success.
  Future<void> setDownloadsEnabled(bool enabled) async {
    _throwIfDisposed();
    _downloadsEnabled.request(enabled);
    await _ensureInitialized();
  }

  @override
  Future<void> setBackgroundColor(Color color) async {
    await _ensureInitialized();
    await _webviewController.setBackgroundColor(color);
  }

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {
    await _ensureInitialized();
    await _webviewController.setJavaScriptEnabled(
      javaScriptMode == JavaScriptMode.unrestricted,
    );
  }

  @override
  Future<void> setUserAgent(String? userAgent) async {
    await _ensureInitialized();
    _userAgent = userAgent;
    await _webviewController.setUserAgent(userAgent);
  }

  @override
  Future<void> setOnPlatformPermissionRequest(
    void Function(PlatformWebViewPermissionRequest request) onPermissionRequest,
  ) async {
    await _ensureInitialized();
    _onPlatformPermissionRequestCallback = onPermissionRequest;
    final WeakReference<WindowsWebViewController> weakThis =
        WeakReference<WindowsWebViewController>(this);
    _webviewController.setPermissionRequestedDelegate((
      String url,
      native_types.WebviewPermissionKind permissionKind,
      bool isUserInitiated,
    ) async {
      final WindowsWebViewController? target = weakThis.target;
      if (target == null) {
        return native_types.WebviewPermissionDecision.none;
      }
      final Set<WebViewPermissionResourceType> types = target
          ._toPermissionTypes(permissionKind);
      if (types.isEmpty) {
        return native_types.WebviewPermissionDecision.none;
      }
      final request = _WindowsWebViewPermissionRequest(types: types);
      try {
        target._onPlatformPermissionRequestCallback?.call(request);
      } catch (error) {
        if (request.decision.isCompleted) {
          debugPrint(
            'webview_all_windows: permission callback failed after completing '
            'its decision; the completed decision was preserved: '
            '${_singleLineWindowsLogValue(error)}',
          );
          return target
              ._awaitPendingRequest<native_types.WebviewPermissionDecision>(
                () => request.decision.future,
                fallback: native_types.WebviewPermissionDecision.deny,
                requestName: 'permission callback',
              );
        }
        debugPrint(
          'webview_all_windows: permission callback failed; the safe default '
          'was used: ${_singleLineWindowsLogValue(error)}',
        );
        return native_types.WebviewPermissionDecision.deny;
      }
      return target
          ._awaitPendingRequest<native_types.WebviewPermissionDecision>(
            () => request.decision.future,
            fallback: native_types.WebviewPermissionDecision.deny,
            requestName: 'permission callback',
          );
    });
  }

  @override
  Future<String?> getUserAgent() async {
    await _ensureInitialized();
    return _userAgent ?? await _webviewController.getUserAgent();
  }

  @override
  Future<void> setOnConsoleMessage(
    void Function(JavaScriptConsoleMessage consoleMessage) onConsoleMessage,
  ) async {
    await _ensureInitialized();
    _onConsoleMessageCallback = onConsoleMessage;
    if (_consoleBridgeScriptId != null) {
      return;
    }

    final script =
        '''
      (function() {
        if (window.__flutterWindowsConsoleHookInstalled) {
          return;
        }
        window.__flutterWindowsConsoleHookInstalled = true;
        function stringifyArg(arg) {
          if (typeof arg === 'string') {
            return arg;
          }
          try {
            const json = JSON.stringify(arg);
            return json === undefined ? String(arg) : json;
          } catch (_) {
            return String(arg);
          }
        }
        function emit(level, args) {
          window.chrome.webview.postMessage({
            "$_channelMessageType": "$_consoleMessageType",
            "level": level,
            "message": Array.from(args).map(stringifyArg).join(' ')
          });
        }
        ['log', 'info', 'warn', 'error', 'debug'].forEach(function(level) {
          const original = console[level];
          console[level] = function() {
            emit(level === 'warn' ? 'warning' : level, arguments);
            if (original) {
              original.apply(console, arguments);
            }
          };
        });
      })();
    ''';
    _consoleBridgeScriptId = await _webviewController
        .addScriptToExecuteOnDocumentCreated(script);
  }

  @override
  Future<void> setOnScrollPositionChange(
    void Function(ScrollPositionChange scrollPositionChange)?
    onScrollPositionChange,
  ) async {
    await _ensureInitialized();
    _onScrollPositionChangeCallback = onScrollPositionChange;
    if (_scrollBridgeInstalled || onScrollPositionChange == null) {
      return;
    }

    _scrollBridgeInstalled = true;
    final script =
        '''
      (function() {
        if (window.__flutterWindowsScrollHookInstalled) {
          return;
        }
        window.__flutterWindowsScrollHookInstalled = true;
        let lastX = window.scrollX || window.pageXOffset || 0;
        let lastY = window.scrollY || window.pageYOffset || 0;
        function emitScroll() {
          const x = window.scrollX || window.pageXOffset || 0;
          const y = window.scrollY || window.pageYOffset || 0;
          lastX = x;
          lastY = y;
          window.chrome.webview.postMessage({
            "$_channelMessageType": "$_scrollMessageType",
            "x": x,
            "y": y
          });
        }
        function restoreScrollListener() {
          // Reusing the callback also makes repeated attachment idempotent.
          window.addEventListener('scroll', emitScroll, { passive: true });
        }
        restoreScrollListener();
        // document.open() clears window listeners, but retains the Document
        // and its observers. Only watch top-level document replacements.
        new MutationObserver(function() {
          restoreScrollListener();
          if ((window.scrollX || window.pageXOffset || 0) !== lastX ||
              (window.scrollY || window.pageYOffset || 0) !== lastY) {
            emitScroll();
          }
        }).observe(document, { childList: true });
      })();
      ''';
    await _webviewController.addScriptToExecuteOnDocumentCreated(script);
    await _executeScriptBestEffort('scroll position listener', script);
  }

  @override
  Future<void> setOnJavaScriptAlertDialog(
    Future<void> Function(JavaScriptAlertDialogRequest request)
    onJavaScriptAlertDialog,
  ) async {
    await _ensureInitialized();
    _onJavaScriptAlertDialogCallback = onJavaScriptAlertDialog;
    await _updateJavaScriptDialogCallbacksEnabled();
  }

  @override
  Future<void> setOnJavaScriptConfirmDialog(
    Future<bool> Function(JavaScriptConfirmDialogRequest request)
    onJavaScriptConfirmDialog,
  ) async {
    await _ensureInitialized();
    _onJavaScriptConfirmDialogCallback = onJavaScriptConfirmDialog;
    await _updateJavaScriptDialogCallbacksEnabled();
  }

  @override
  Future<void> setOnJavaScriptTextInputDialog(
    Future<String> Function(JavaScriptTextInputDialogRequest request)
    onJavaScriptTextInputDialog,
  ) async {
    await _ensureInitialized();
    _onJavaScriptTextInputDialogCallback = onJavaScriptTextInputDialog;
    await _updateJavaScriptDialogCallbacksEnabled();
  }

  @override
  Future<void> setOverScrollMode(WebViewOverScrollMode mode) async {
    await _ensureInitialized();
    if (_overScrollMode == mode) {
      return;
    }

    _overScrollMode = mode;
    await _updateOverScrollStyle();
  }

  /// Opens the browser devtools for this WebView.
  Future<void> openDevTools() async {
    await _ensureInitialized();
    await _webviewController.openDevTools();
  }

  /// Suspends the WebView.
  Future<void> suspend() async {
    await _ensureInitialized();
    await _webviewController.suspend();
  }

  /// Resumes a suspended WebView.
  Future<void> resume() async {
    await _ensureInitialized();
    await _webviewController.resume();
  }

  /// Sets the popup policy for this WebView.
  Future<void> setPopupWindowPolicy(WindowsPopupWindowPolicy policy) async {
    await _ensureInitialized();
    await _webviewController.setPopupWindowPolicy(switch (policy) {
      WindowsPopupWindowPolicy.allow =>
        native_types.WebviewPopupWindowPolicy.allow,
      WindowsPopupWindowPolicy.deny =>
        native_types.WebviewPopupWindowPolicy.deny,
      WindowsPopupWindowPolicy.sameWindow =>
        native_types.WebviewPopupWindowPolicy.sameWindow,
    });
  }

  /// Sets the WebView2 zoom factor.
  Future<void> setZoomFactor(double zoomFactor) async {
    await _ensureInitialized();
    await _webviewController.setZoomFactor(zoomFactor);
  }

  /// Toggles whether the network cache is ignored for requests.
  Future<void> setCacheDisabled(bool disabled) async {
    await _ensureInitialized();
    await _webviewController.setCacheDisabled(disabled);
  }

  Future<void> _loadLocalPage(
    String hostPrefix,
    String folderPath,
    List<String> pathSegments,
  ) async {
    final normalizedPath = path.normalize(folderPath);
    // Each folder keeps its own origin for links and history entries during
    // this WebView session, including after navigating to a remote page.
    final key = (hostPrefix, normalizedPath);
    final mapping =
        _localFolderMappings[key] ??
        _LocalFolderMapping(_createWindowsVirtualHost(hostPrefix));
    final url = Uri(
      scheme: 'https',
      host: mapping.host,
      pathSegments: pathSegments,
    ).toString();
    final approval = await _approveNavigation(url);
    if (approval == null || approval.isCompleted) {
      return;
    }

    // Cache a new mapping only after navigation is approved.
    _localFolderMappings[key] = mapping;
    final registration = mapping.registration ??= _webviewController
        .addVirtualHostNameMapping(
          mapping.host,
          normalizedPath,
          native_types.WebviewHostResourceAccessKind.deny,
        );
    try {
      await registration;
    } catch (_) {
      if (identical(mapping.registration, registration)) {
        mapping.registration = null;
        _localFolderMappings.remove(key);
      }
      rethrow;
    }
    if (!approval.isCompleted) {
      await _webviewController.loadUrl(url);
    }
  }

  Future<Completer<void>?> _approveNavigation(String url) async {
    _cancelNavigationPolicy();
    final cancellation = _navigationPolicyCancelled;
    final callback = _currentNavigationDelegate?._onNavigationRequest;
    final bool shouldNavigate = callback == null
        ? true
        : await Future.any<bool>([
            cancellation.future.then((_) => false),
            _awaitPendingRequest<bool>(
              () async {
                final NavigationDecision decision = await callback(
                  NavigationRequest(url: url, isMainFrame: true),
                );
                return decision == NavigationDecision.navigate;
              },
              fallback: false,
              requestName: 'navigation request',
            ),
          ]);
    return shouldNavigate && !cancellation.isCompleted && !_isDisposed
        ? cancellation
        : null;
  }

  Future<void> _executeScriptBestEffort(String operation, String script) async {
    try {
      await _webviewController.executeScript(script);
    } catch (error) {
      debugPrint(
        'webview_all_windows: failed to apply $operation to the current '
        'document: ${_singleLineWindowsLogValue(error)}',
      );
    }
  }

  List<String> _validateFlutterAssetKey(String key) {
    final List<String> segments = key.split(RegExp(r'[/\\]'));
    if (key.isEmpty ||
        path.isAbsolute(key) ||
        segments.any(
          (String segment) =>
              segment.isEmpty || segment == '.' || segment == '..',
        )) {
      throw ArgumentError.value(
        key,
        'key',
        'Asset key must be a non-empty relative path without traversal.',
      );
    }
    return segments;
  }

  String _flutterAssetsRootPath() {
    return path.joinAll(<String>[
      path.dirname(Platform.resolvedExecutable),
      'data',
      'flutter_assets',
    ]);
  }

  String _escapeHtmlAttribute(String value) {
    return const HtmlEscape(HtmlEscapeMode.attribute).convert(value);
  }

  String _injectBaseUrl(String html, String baseUrl) {
    final baseTag = '<base href="${_escapeHtmlAttribute(baseUrl)}">';
    final headExp = RegExp(r'<head[^>]*>', caseSensitive: false);
    final match = headExp.firstMatch(html);
    if (match != null) {
      return html.replaceRange(match.end, match.end, baseTag);
    }
    return '<head>$baseTag</head>$html';
  }

  Set<WebViewPermissionResourceType> _toPermissionTypes(
    native_types.WebviewPermissionKind permissionKind,
  ) {
    switch (permissionKind) {
      case native_types.WebviewPermissionKind.camera:
        return <WebViewPermissionResourceType>{
          WebViewPermissionResourceType.camera,
        };
      case native_types.WebviewPermissionKind.microphone:
        return <WebViewPermissionResourceType>{
          WebViewPermissionResourceType.microphone,
        };
      case native_types.WebviewPermissionKind.otherSensors:
      case native_types.WebviewPermissionKind.clipboardRead:
      case native_types.WebviewPermissionKind.geoLocation:
      case native_types.WebviewPermissionKind.notifications:
      case native_types.WebviewPermissionKind.unknown:
        return const <WebViewPermissionResourceType>{};
    }
  }

  String _serializeRequestHeaders(Map<String, String> headers) {
    final buffer = StringBuffer();
    for (final MapEntry<String, String> header in headers.entries) {
      if (header.key.isEmpty ||
          header.key.contains('\r') ||
          header.key.contains('\n') ||
          header.value.contains('\r') ||
          header.value.contains('\n')) {
        throw ArgumentError.value(
          headers,
          'headers',
          'HTTP request headers must not be empty or contain CR/LF.',
        );
      }
      buffer.write(header.key);
      buffer.write(': ');
      buffer.write(header.value);
      buffer.write('\r\n');
    }
    return buffer.toString();
  }

  Future<void> _updateScrollBarStyle() async {
    if (_scrollBarStyleScriptId != null) {
      await _webviewController.removeScriptToExecuteOnDocumentCreated(
        _scrollBarStyleScriptId!,
      );
      _scrollBarStyleScriptId = null;
    }

    final script = _scrollBarStyleScript();
    if (!_verticalScrollBarEnabled || !_horizontalScrollBarEnabled) {
      _scrollBarStyleScriptId = await _webviewController
          .addScriptToExecuteOnDocumentCreated(script);
    }
    await _webviewController.executeScript(script);
  }

  String _scrollBarStyleScript() {
    final css = StringBuffer();
    if (!_verticalScrollBarEnabled) {
      css.writeln('*::-webkit-scrollbar:vertical { width: 0 !important; }');
    }
    if (!_horizontalScrollBarEnabled) {
      css.writeln('*::-webkit-scrollbar:horizontal { height: 0 !important; }');
    }

    return '''
      (function() {
        const styleId = '__flutter_webview_all_scrollbars';
        const css = ${jsonEncode(css.toString())};
        let style = document.getElementById(styleId);
        if (!css) {
          if (style) {
            style.remove();
          }
          return;
        }
        if (!style) {
          style = document.createElement('style');
          style.id = styleId;
          (document.head || document.documentElement).appendChild(style);
        }
        style.textContent = css;
      })();
      ''';
  }

  Future<void> _updateOverScrollStyle() async {
    if (_overScrollStyleScriptId != null) {
      await _webviewController.removeScriptToExecuteOnDocumentCreated(
        _overScrollStyleScriptId!,
      );
      _overScrollStyleScriptId = null;
    }

    final script = _overScrollStyleScript();
    if (_overScrollMode != WebViewOverScrollMode.always) {
      _overScrollStyleScriptId = await _webviewController
          .addScriptToExecuteOnDocumentCreated(script);
    }
    await _webviewController.executeScript(script);
  }

  String _overScrollStyleScript() {
    final String value = switch (_overScrollMode) {
      WebViewOverScrollMode.always => '',
      WebViewOverScrollMode.ifContentScrolls => 'contain',
      WebViewOverScrollMode.never => 'none',
    };

    return '''
      (function() {
        const styleId = '__flutter_webview_all_overscroll';
        const value = ${jsonEncode(value)};
        let style = document.getElementById(styleId);
        if (!value) {
          if (style) {
            style.remove();
          }
          return;
        }
        if (!style) {
          style = document.createElement('style');
          style.id = styleId;
          (document.head || document.documentElement).appendChild(style);
        }
        style.textContent =
            'html, body { overscroll-behavior: ' + value + ' !important; }';
      })();
      ''';
  }
}

/// WebView widget implementation for Windows.
class WindowsWebViewWidget extends PlatformWebViewWidget {
  /// Creates a [WindowsWebViewWidget].
  WindowsWebViewWidget(PlatformWebViewWidgetCreationParams params)
    : super.implementation(
        params is WindowsWebViewWidgetCreationParams
            ? params
            : WindowsWebViewWidgetCreationParams.fromPlatformWebViewWidgetCreationParams(
                params,
              ),
      );

  WindowsWebViewWidgetCreationParams get _windowsParams =>
      params as WindowsWebViewWidgetCreationParams;

  @override
  Widget build(BuildContext context) {
    final controller = params.controller as WindowsWebViewController;
    return _WindowsWebView(
      key: params.key,
      controller: controller,
      scaleFactor: _windowsParams.scaleFactor,
      filterQuality: _windowsParams.filterQuality,
    );
  }
}

class _WindowsWebView extends StatefulWidget {
  const _WindowsWebView({
    super.key,
    required this.controller,
    required this.scaleFactor,
    required this.filterQuality,
  });

  final WindowsWebViewController controller;
  final double? scaleFactor;
  final FilterQuality filterQuality;

  @override
  State<_WindowsWebView> createState() => _WindowsWebViewState();
}

class _WindowsWebViewState extends State<_WindowsWebView> {
  late Future<void> _initializationFuture;

  @override
  void initState() {
    super.initState();
    _initializationFuture = widget.controller._ensureInitialized();
  }

  @override
  void didUpdateWidget(_WindowsWebView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _initializationFuture = widget.controller._ensureInitialized();
    }
  }

  void _retry() {
    setState(() {
      _initializationFuture = widget.controller._retryInitialization();
    });
  }

  Future<void> _openWebView2DownloadPage() async {
    try {
      await widget.controller._openWebView2DownloadPage();
    } catch (error) {
      debugPrint(
        'webview_all_windows: failed to open the WebView2 download page: $error',
      );
    }
  }

  bool _shouldOfferWebView2Install(Object? error) {
    return error is PlatformException &&
        error.code == 'webview2_runtime_unavailable';
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _initializationFuture,
      builder: (BuildContext context, AsyncSnapshot<void> snapshot) {
        if (snapshot.hasError) {
          final bool offerWebView2Install = _shouldOfferWebView2Install(
            snapshot.error,
          );
          return Material(
            type: MaterialType.transparency,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      'WebView2 failed to initialize: ${snapshot.error}',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 12,
                      runSpacing: 12,
                      children: <Widget>[
                        if (offerWebView2Install)
                          FilledButton(
                            onPressed: () {
                              unawaited(_openWebView2DownloadPage());
                            },
                            child: const Text('Install Webview2'),
                          ),
                        OutlinedButton(
                          onPressed: _retry,
                          child: const Text('Refresh'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        if (snapshot.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }

        return native_webview.Webview(
          widget.controller._webviewController,
          scaleFactor: widget.scaleFactor,
          filterQuality: widget.filterQuality,
        );
      },
    );
  }
}

/// Windows implementation of [PlatformNavigationDelegate].
class WindowsNavigationDelegate extends PlatformNavigationDelegate {
  /// Creates a [WindowsNavigationDelegate].
  WindowsNavigationDelegate(PlatformNavigationDelegateCreationParams params)
    : super.implementation(
        params is WindowsNavigationDelegateCreationParams
            ? params
            : WindowsNavigationDelegateCreationParams.fromPlatformNavigationDelegateCreationParams(
                params,
              ),
      );

  PageEventCallback? _onPageFinished;
  PageEventCallback? _onPageStarted;
  ProgressCallback? _onProgress;
  WebResourceErrorCallback? _onWebResourceError;
  HttpResponseErrorCallback? _onHttpError;
  HttpAuthRequestCallback? _onHttpAuthRequest;
  SslAuthErrorCallback? _onSslAuthError;
  NavigationRequestCallback? _onNavigationRequest;
  UrlChangeCallback? _onUrlChange;
  TitleChangeCallback? _onTitleChange;
  final Set<Future<void> Function(bool enabled)> _navigationRequestListeners =
      <Future<void> Function(bool enabled)>{};

  void _addNavigationRequestListener(
    Future<void> Function(bool enabled) listener,
  ) {
    _navigationRequestListeners.add(listener);
  }

  void _removeNavigationRequestListener(
    Future<void> Function(bool enabled) listener,
  ) {
    _navigationRequestListeners.remove(listener);
  }

  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback onNavigationRequest,
  ) async {
    _onNavigationRequest = onNavigationRequest;
    await Future.wait<void>(
      _navigationRequestListeners.toList().map(
        (Future<void> Function(bool enabled) listener) => listener(true),
      ),
    );
  }

  @override
  Future<void> setOnPageStarted(PageEventCallback onPageStarted) async {
    _onPageStarted = onPageStarted;
  }

  @override
  Future<void> setOnPageFinished(PageEventCallback onPageFinished) async {
    _onPageFinished = onPageFinished;
  }

  @override
  Future<void> setOnHttpError(HttpResponseErrorCallback onHttpError) async {
    _onHttpError = onHttpError;
  }

  @override
  Future<void> setOnProgress(ProgressCallback onProgress) async {
    _onProgress = onProgress;
  }

  @override
  Future<void> setOnWebResourceError(
    WebResourceErrorCallback onWebResourceError,
  ) async {
    _onWebResourceError = onWebResourceError;
  }

  @override
  Future<void> setOnTitleChange(TitleChangeCallback onTitleChange) async {
    _onTitleChange = onTitleChange;
  }

  @override
  Future<void> setOnUrlChange(UrlChangeCallback onUrlChange) async {
    _onUrlChange = onUrlChange;
  }

  @override
  Future<void> setOnHttpAuthRequest(
    HttpAuthRequestCallback onHttpAuthRequest,
  ) async {
    _onHttpAuthRequest = onHttpAuthRequest;
  }

  @override
  Future<void> setOnSSlAuthError(SslAuthErrorCallback onSslAuthError) async {
    _onSslAuthError = onSslAuthError;
  }
}

/// Windows implementation of [PlatformSslAuthError].
class WindowsPlatformSslAuthError extends PlatformSslAuthError {
  /// Creates a [WindowsPlatformSslAuthError].
  WindowsPlatformSslAuthError({
    required String description,
    required Future<void> Function() onProceed,
    required Future<void> Function() onCancel,
  }) : _onProceed = onProceed,
       _onCancel = onCancel,
       super(certificate: null, description: description);

  final Future<void> Function() _onProceed;
  final Future<void> Function() _onCancel;

  @override
  Future<void> proceed() {
    return _onProceed();
  }

  @override
  Future<void> cancel() {
    return _onCancel();
  }
}

/// Windows implementation of [WebResourceRequest].
class WindowsWebResourceRequest extends WebResourceRequest {
  /// Creates a [WindowsWebResourceRequest].
  const WindowsWebResourceRequest._({
    required super.uri,
    this.method,
    this.headers = const <String, String>{},
  });

  /// The HTTP method reported by WebView2, when available.
  final String? method;

  /// The HTTP request headers reported by WebView2.
  final Map<String, String> headers;
}

/// Windows implementation of [WebResourceResponse].
class WindowsWebResourceResponse extends WebResourceResponse {
  /// Creates a [WindowsWebResourceResponse].
  const WindowsWebResourceResponse._({
    required super.uri,
    required super.statusCode,
    required super.headers,
    this.reasonPhrase,
    this.mimeType,
  });

  /// The HTTP reason phrase reported by WebView2, when available.
  final String? reasonPhrase;

  /// The response MIME type parsed from WebView2 headers, when available.
  final String? mimeType;
}

/// Windows error mapping for WebView2 load failures.
class WindowsWebResourceError extends WebResourceError {
  /// Creates a [WindowsWebResourceError].
  WindowsWebResourceError(
    native_types.WebErrorStatus status, {
    super.url,
    super.isForMainFrame,
  }) : super(
         errorCode: status.index,
         description: status.name,
         errorType: _toErrorType(status),
       );

  static WebResourceErrorType? _toErrorType(
    native_types.WebErrorStatus status,
  ) {
    switch (status) {
      case native_types.WebErrorStatus.WebErrorStatusTimeout:
        return WebResourceErrorType.timeout;
      case native_types.WebErrorStatus.WebErrorStatusCannotConnect:
      case native_types.WebErrorStatus.WebErrorStatusConnectionAborted:
      case native_types.WebErrorStatus.WebErrorStatusConnectionReset:
      case native_types.WebErrorStatus.WebErrorStatusServerUnreachable:
        return WebResourceErrorType.connect;
      case native_types.WebErrorStatus.WebErrorStatusDisconnected:
        return WebResourceErrorType.io;
      case native_types.WebErrorStatus.WebErrorStatusHostNameNotResolved:
        return WebResourceErrorType.hostLookup;
      case native_types.WebErrorStatus.WebErrorStatusOperationCanceled:
        return WebResourceErrorType.unknown;
      case native_types.WebErrorStatus.WebErrorStatusRedirectFailed:
        return WebResourceErrorType.redirectLoop;
      case native_types
          .WebErrorStatus
          .WebErrorStatusValidAuthenticationCredentialsRequired:
        return WebResourceErrorType.authentication;
      case native_types
          .WebErrorStatus
          .WebErrorStatusValidProxyAuthenticationRequired:
        return WebResourceErrorType.proxyAuthentication;
      case native_types
          .WebErrorStatus
          .WebErrorStatusCertificateCommonNameIsIncorrect:
      case native_types.WebErrorStatus.WebErrorStatusCertificateExpired:
      case native_types
          .WebErrorStatus
          .WebErrorStatusClientCertificateContainsErrors:
      case native_types.WebErrorStatus.WebErrorStatusCertificateRevoked:
      case native_types.WebErrorStatus.WebErrorStatusCertificateIsInvalid:
        return WebResourceErrorType.failedSslHandshake;
      case native_types
          .WebErrorStatus
          .WebErrorStatusErrorHTTPInvalidServerResponse:
      case native_types.WebErrorStatus.WebErrorStatusUnexpectedError:
      case native_types.WebErrorStatus.WebErrorStatusUnknown:
        return WebResourceErrorType.unknown;
    }
  }
}

class _WindowsWebViewPermissionRequest
    extends PlatformWebViewPermissionRequest {
  _WindowsWebViewPermissionRequest({required super.types});

  final Completer<native_types.WebviewPermissionDecision> decision =
      Completer<native_types.WebviewPermissionDecision>();

  @override
  Future<void> grant() async {
    if (!decision.isCompleted) {
      decision.complete(native_types.WebviewPermissionDecision.allow);
    }
  }

  @override
  Future<void> deny() async {
    if (!decision.isCompleted) {
      decision.complete(native_types.WebviewPermissionDecision.deny);
    }
  }
}

/// A WebView2 setting owned by [WindowsWebViewController].
///
/// Retains requested values across initialization failures. Native creation and
/// settings application have separate futures so a failed setting can be
/// corrected without leaving the controller's initialization future failed.
final class _WebView2Setting<T extends Object> {
  _WebView2Setting(this._push, this._requested);

  final Future<void> Function(T value) _push;
  T? _requested;
  T? _applied;
  Future<void>? _tail;

  Future<void> get settled async {
    await _tail;
  }

  void request(T value) => _requested = value;

  /// Sends the requested value unless the native WebView already has it.
  Future<void> apply() {
    if (_tail == null && _requested == _applied) {
      return Future<void>.value();
    }
    final Future<void>? previous = _tail;
    final Future<void> result = () async {
      await previous;
      while (_requested != null && _requested != _applied) {
        final T value = _requested!;
        await _push(value);
        _applied = value;
      }
    }();
    // Report failures to this caller without poisoning subsequent requests.
    final Future<void> tail = result.catchError((Object _) {});
    _tail = tail;
    unawaited(
      tail.then((_) {
        if (identical(_tail, tail)) {
          _tail = null;
        }
      }),
    );
    return result;
  }
}
