// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
// Keep Flutter's built-in fullscreen route available on Flutter 3.35.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' show MaterialPageRoute;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

import 'android_ssl_auth_error.dart';
import 'android_webview_cookie_manager.dart';
import 'android_webview_data_manager.dart';
import 'android_webkit.g.dart' as android_webview;
import 'android_webkit_constants.dart';
import 'platform_views_service_proxy.dart';
import 'weak_reference_utils.dart';

const String _androidWebViewPlatformViewType =
    'com.abandoft.webview_all_android/webview';

final Expando<int> _androidNavigationPolicyEpoch = Expando<int>();

void _invalidateAndroidNavigationPolicy(LoadRequestCallback request) {
  _androidNavigationPolicyEpoch[request] =
      (_androidNavigationPolicyEpoch[request] ?? 0) + 1;
}

final Expando<Set<VoidCallback>> _androidNavigationStartCallbacks =
    Expando<Set<VoidCallback>>();

String _createAndroidOpaqueIdentifier(String prefix) {
  final Random random = Random.secure();
  final String token = List<String>.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    growable: false,
  ).join();
  return '${prefix}_$token';
}

void _reportAndroidCallbackError(String callbackName, Object error) {
  debugPrint(
    'webview_all_android: $callbackName failed: '
    '${error.toString().replaceAll(RegExp(r'[\r\n]+'), ' ')}',
  );
}

void _runAndroidAsyncCallbackSafely(
  String callbackName,
  Future<void> Function() callback,
) {
  Future<void> future;
  try {
    future = callback();
  } catch (error) {
    _reportAndroidCallbackError(callbackName, error);
    return;
  }
  unawaited(
    future.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {
        _reportAndroidCallbackError(callbackName, error);
      },
    ),
  );
}

/// Native Android HTTP-cache policies. These do not delete existing cache data.
enum AndroidWebViewCacheMode {
  /// Uses the normal HTTP caching policy, including expiry checks.
  defaultMode,

  /// Uses cached resources when present, even when expired.
  cacheElseNetwork,

  /// Loads from the network without using cached resources.
  noCache,

  /// Uses cached resources only; cache misses fail without a network request.
  cacheOnly,
}

/// Defines different types of sources causing window insets.
///
/// See https://developer.android.com/reference/androidx/core/view/WindowInsetsCompat.Type
enum AndroidWebViewInsets {
  /// All system bars.
  ///
  /// Includes [statusBars], [captionBar] as well as [navigationBars], but not
  /// [ime].
  systemBars,

  /// An inset type representing the area that used by DisplayCutout.
  displayCutout,

  /// An inset type representing the window of a caption bar.
  captionBar,

  /// An inset type representing the window of an InputMethod.
  ime,

  /// An inset type representing the area of a window where mandatory system
  /// gestures have priority and may consume some or all touch input, e.g. due
  /// to the a system bar occupying it, or it being reserved for touch-only
  /// gestures.
  mandatorySystemGestures,

  /// An inset type representing any system bars for navigation.
  navigationBars,

  /// An inset type representing any system bars for displaying status.
  statusBars,

  /// An inset type representing the area of a window where system gestures
  /// have priority and may consume some or all touch input, e.g. due to the a
  /// system bar occupying it, or it being reserved for touch-only gestures.
  systemGestures,

  /// An insets type representing how much tappable elements must at least be
  /// inset to remain both tappable and visually unobstructed by persistent
  /// system windows.
  tappableElement,
}

/// Object specifying parameters for loading a local file in a
/// [AndroidWebViewController].
@immutable
base class AndroidLoadFileParams extends LoadFileParams {
  /// Constructs a [AndroidLoadFileParams], the subclass of a [LoadFileParams].
  AndroidLoadFileParams({
    required String absoluteFilePath,
    this.headers = const <String, String>{},
  }) : super(
         absoluteFilePath: absoluteFilePath.startsWith('file://')
             ? absoluteFilePath
             : Uri.file(absoluteFilePath).toString(),
       );

  /// Constructs a [AndroidLoadFileParams] using a [LoadFileParams].
  factory AndroidLoadFileParams.fromLoadFileParams(
    LoadFileParams params, {
    Map<String, String> headers = const <String, String>{},
  }) {
    return AndroidLoadFileParams(
      absoluteFilePath: params.absoluteFilePath,
      headers: headers,
    );
  }

  /// Additional HTTP headers to be included when loading the local file.
  ///
  /// If not provided at initialization time, doesn't add any additional headers.
  ///
  /// On Android, WebView supports adding headers when loading local or remote
  /// content. This can be useful for scenarios like authentication,
  /// content-type overrides, or custom request context.
  final Map<String, String> headers;
}

/// Object specifying creation parameters for creating a [AndroidWebViewController].
///
/// When adding additional fields make sure they can be null or have a default
/// value to avoid breaking changes. See [PlatformWebViewControllerCreationParams] for
/// more information.
@immutable
class AndroidWebViewControllerCreationParams
    extends PlatformWebViewControllerCreationParams {
  /// Creates a new [AndroidWebViewControllerCreationParams] instance.
  AndroidWebViewControllerCreationParams({
    WebViewSessionMode sessionMode = WebViewSessionMode.shared,
    WebViewMediaPlaybackPolicy? mediaPlaybackPolicy,
    String? profileName,
    List<String> customSchemes = const [],
    List<WebViewCustomScheme> customSchemeConfigurations = const [],
    @visibleForTesting android_webview.WebStorage? androidWebStorage,
  }) : androidWebStorage =
           androidWebStorage ??
           (profileName == null
               ? android_webview.WebStorage.instance
               : android_webview.WebStorage.forProfile(name: profileName)),
       super(
         sessionMode: sessionMode,
         mediaPlaybackPolicy: mediaPlaybackPolicy,
         profileName: profileName,
         customSchemes: customSchemes,
         customSchemeConfigurations: customSchemeConfigurations,
       ) {
    if (sessionMode == WebViewSessionMode.isolatedIncognito) {
      debugPrint(
        'webview_all_android: independent private stores are unavailable; incognito supports limited per-view handling without data isolation.',
      );
      throw UnsupportedError(
        'Independent private stores are not supported on Android.',
      );
    }
  }

  /// Creates a [AndroidWebViewControllerCreationParams] instance based on [PlatformWebViewControllerCreationParams].
  factory AndroidWebViewControllerCreationParams.fromPlatformWebViewControllerCreationParams(
    // Recommended placeholder to prevent being broken by platform interface.
    // ignore: avoid_unused_constructor_parameters
    PlatformWebViewControllerCreationParams params, {
    @visibleForTesting android_webview.WebStorage? androidWebStorage,
  }) {
    return AndroidWebViewControllerCreationParams(
      sessionMode: params.sessionMode,
      profileName: params.profileName,
      customSchemes: params.legacyCustomSchemes,
      customSchemeConfigurations: params.customSchemeConfigurations,
      mediaPlaybackPolicy: params.mediaPlaybackPolicy,
      androidWebStorage: androidWebStorage,
    );
  }

  /// Manages the JavaScript storage APIs provided by the [android_webview.WebView].
  @visibleForTesting
  final android_webview.WebStorage androidWebStorage;
}

/// Android-specific resources that can require permissions.
class AndroidWebViewPermissionResourceType
    extends WebViewPermissionResourceType {
  const AndroidWebViewPermissionResourceType._(super.name);

  /// A resource that will allow sysex messages to be sent to or received from
  /// MIDI devices.
  static const AndroidWebViewPermissionResourceType midiSysex =
      AndroidWebViewPermissionResourceType._('midiSysex');

  /// A resource that belongs to a protected media identifier.
  static const AndroidWebViewPermissionResourceType protectedMediaId =
      AndroidWebViewPermissionResourceType._('protectedMediaId');
}

/// Implementation of the [PlatformWebViewController] with the Android WebView API.
class AndroidWebViewController extends PlatformWebViewController
    with WebViewResourceControllerMixin, WebViewNetworkControllerMixin {
  late final LoadRequestCallback _navigationLoadRequest = loadRequest;

  static const _browserChannel = MethodChannel(
    'com.abandoft.webview_all_android/browser',
  );

  @override
  Future<bool> clearNavigationHistory() =>
      browserOperation('clearNavigationHistory', false, () async {
        if (_offscreenCloseFuture != null) return false;
        await _webView.getUrl();
        return await _browserChannel.invokeMethod<bool>(
              'clearNavigationHistory',
              {'webViewId': webViewIdentifier},
            ) ??
            false;
      });

  @override
  Future<WebViewNetworkCapabilities>
  getNetworkCapabilities() async => const WebViewNetworkCapabilities(
    contentRules: true,
    httpInterception: true,
    customSchemes: true,
    streamingResponses: true,
    limitation:
        'Android rejects custom-scheme fetch/XHR before interception; use getResourceUri for JavaScript fetch. Native navigation/subresources expose URL/method/headers/main-frame status, without request bodies or reliable native resource types. Interception does not cover redirects, blob/javascript URLs or service-worker requests.',
  );
  @override
  Future<bool> configureContentRules(List<Map<String, Object?>> rules) async {
    if (_offscreenCloseFuture != null) return false;
    await _webView.getUrl();
    return await _browserChannel.invokeMethod<bool>('setContentRules', {
          'webViewId': webViewIdentifier,
          'rules': rules,
        }) ??
        false;
  }

  @override
  Future<bool> configureNetworkBridge(
    Map<String, Object?> configuration,
  ) async {
    if (_offscreenCloseFuture != null) return false;
    await _webView.getUrl();
    return await _browserChannel.invokeMethod<bool>('configureNetworkBridge', {
          'webViewId': webViewIdentifier,
          ...configuration,
        }) ??
        false;
  }

  @override
  Future<PlatformWebViewController?> createRelatedController() =>
      browserOperation<PlatformWebViewController?>(
        'createRelatedController',
        null,
        () async {
          if (_offscreenCloseFuture != null) return null;
          final child = AndroidWebViewController(params);
          try {
            await child._webView.getUrl();
            await child.prepareSession();
            return child;
          } catch (_) {
            await child.closeWebViewSession();
            rethrow;
          }
        },
      );

  @override
  Future<WebViewNavigationState?> saveNavigationState() =>
      browserOperation<WebViewNavigationState?>(
        'saveNavigationState',
        null,
        () async {
          if (_offscreenCloseFuture != null) return null;
          await _webView.getUrl();
          final id = await _browserChannel.invokeMethod<String>(
            'saveNavigationState',
            {'webViewId': webViewIdentifier},
          );
          return id == null
              ? null
              : WebViewNavigationState(
                  platform: 'android',
                  identifier: id,
                  onDispose: () => _browserChannel.invokeMethod<void>(
                    'releaseNavigationState',
                    {'stateId': id},
                  ),
                );
        },
      );

  @override
  Future<bool> restoreNavigationState(
    WebViewNavigationState state,
  ) => browserOperation('restoreNavigationState', false, () async {
    if (_offscreenCloseFuture != null ||
        !acceptsNavigationState(state, 'android')) {
      return false;
    }
    if (!_freshWindowTarget) {
      debugPrint(
        'webview_all_android: navigation state requires a fresh WebView before its first navigation. Create a related session in the same profile; the current page was retained.',
      );
      return false;
    }
    await _webView.getUrl();
    prepareJavaScriptForNavigation();
    final restored =
        await _browserChannel.invokeMethod<bool>('restoreNavigationState', {
          'webViewId': webViewIdentifier,
          'stateId': state.identifier,
        }) ??
        false;
    if (restored) _freshWindowTarget = false;
    return restored;
  });

  static final _browserControllers =
      <int, WeakReference<AndroidWebViewController>>{};
  static bool _browserReceiverInstalled = false;
  FutureOr<void> Function(WebViewNewWindowRequest<PlatformWebViewController>)?
  _newWindowDelegate;
  VoidCallback? _onWindowCloseRequested;
  bool _freshWindowTarget = true;
  WebViewPopupWindowPolicy _popupPolicy =
      WebViewPopupWindowPolicy.platformDefault;
  Future<void> Function()? _exitCustomView;
  WeakReference<BuildContext>? _fullscreenBuildContext;
  bool _usingUnifiedFullscreen = false;
  Future<bool> _supportsProcessFailures() async {
    try {
      return await _browserChannel.invokeMethod<bool>(
            'supportsProcessFailures',
          ) ==
          true;
    } catch (error) {
      debugPrint(
        'webview_all_android: renderer process notifications are unavailable: $error',
      );
      return false;
    }
  }

  void _finishCustomView() {
    if (_exitCustomView == null && !_usingUnifiedFullscreen) return;
    _exitCustomView = null;
    if (_usingUnifiedFullscreen) {
      _usingUnifiedFullscreen = false;
      unawaited(notifyFullscreenExited());
    } else {
      try {
        _onHideCustomWidgetCallback?.call();
      } catch (error) {
        debugPrint(
          'webview_all_android: hiding the fullscreen view failed: $error',
        );
      }
    }
  }

  @override
  void finishFullscreenOnProcessFailure() {
    _finishCustomView();
    super.finishFullscreenOnProcessFailure();
  }

  @override
  Future<void> setFullscreenDelegate(WebViewFullscreenDelegate? delegate) =>
      updateFullscreenDelegate(delegate);

  @override
  Future<bool> exitFullscreen() async {
    final exit = _exitCustomView;
    if (exit == null) return false;
    try {
      await exit();
      _finishCustomView();
      return true;
    } catch (error) {
      debugPrint('webview_all_android: exiting fullscreen failed: $error');
      return false;
    }
  }

  @override
  Future<void> setOnProcessFailed(
    FutureOr<void> Function(WebViewProcessFailure)? callback,
  ) async {
    if (_javaScriptSessionError != null) return;
    if (!await _supportsProcessFailures()) {
      debugPrint(
        'webview_all_android: renderer process notifications require Android 8 (API 26). The callback was not installed.',
      );
      return;
    }
    if (_javaScriptSessionError == null) {
      updateProcessFailureCallback(callback);
    }
  }

  void _observeBrowserEvents() {
    final identifier = android_webview.PigeonInstanceManager.instance
        .getIdentifier(_webView);
    if (identifier == null) return;
    _browserControllers.removeWhere((_, reference) => reference.target == null);
    _browserControllers[identifier] = WeakReference(this);
    if (_browserReceiverInstalled) return;
    _browserReceiverInstalled = true;
    _browserChannel.setMethodCallHandler((call) async {
      final args = Map<Object?, Object?>.from(call.arguments as Map);
      final owner =
          _browserControllers[(args['webViewId'] as num?)?.toInt()]?.target;
      if (call.method == 'processFailed') {
        await owner?._handleRendererExit(args['didCrash'] as bool?);
        return;
      }
      if (call.method == 'windowCloseRequested') {
        if (owner?._javaScriptSessionError == null) {
          try {
            owner?._onWindowCloseRequested?.call();
          } catch (error) {
            debugPrint(
              'webview_all_android: window-close callback failed: $error',
            );
          }
        }
        return;
      }
      if (call.method != 'newWindowRequested') return;
      final id = args['requestId'];
      final request = WebViewNewWindowRequest<PlatformWebViewController>(
        isUserGesture: args['isUserGesture'] as bool?,
        isDialog: args['isDialog'] as bool?,
        onCreateController: () async {
          if (owner == null || owner._javaScriptSessionError != null) {
            return null;
          }
          final child = AndroidWebViewController(owner.params);
          try {
            await child._webView.getUrl();
          } catch (_) {
            try {
              await child.closeWebViewSession();
            } catch (_) {}
            rethrow;
          }
          return child;
        },
        onAttach: (child) async {
          if (owner == null ||
              owner._javaScriptSessionError != null ||
              owner._popupPolicy == WebViewPopupWindowPolicy.deny ||
              child is! AndroidWebViewController ||
              child == owner ||
              child.params.sessionMode != owner.params.sessionMode ||
              !child._freshWindowTarget) {
            await _browserChannel.invokeMethod('rejectNewWindow', {
              'requestId': id,
            });
            debugPrint(
              'webview_all_android: a child must be a fresh Android controller in the opener\'s session mode.',
            );
            return false;
          }
          child._freshWindowTarget = false;
          await child._webView.getUrl();
          return await _browserChannel.invokeMethod<bool>('attachNewWindow', {
                'requestId': id,
                'childWebViewId': child.webViewIdentifier,
              }) ??
              false;
        },
        onReject: () => _browserChannel.invokeMethod<void>('rejectNewWindow', {
          'requestId': id,
        }),
      );
      await dispatchWebViewNewWindowRequest(
        owner?._javaScriptSessionError == null
            ? owner?._newWindowDelegate
            : null,
        request,
      );
    });
  }

  Future<void> _handleRendererExit(bool? didCrash) async {
    if (_javaScriptSessionError != null) return;
    _endJavaScriptSession('The Android WebView renderer exited.');
    unawaited(_closeRequestBridges());
    await notifyProcessFailed(
      WebViewProcessFailure(
        kind: WebViewProcessFailureKind.rendererExited,
        recovery: WebViewProcessRecovery.recreate,
        didCrash: didCrash,
        description:
            'Android removed the failed renderer. Create a new controller; this WebView cannot be reused.',
      ),
    );
  }

  @override
  Future<void> setNewWindowDelegate(
    FutureOr<void> Function(WebViewNewWindowRequest<PlatformWebViewController>)?
    delegate,
  ) async {
    if (_javaScriptSessionError != null) return;
    await _webView.getUrl();
    if (_javaScriptSessionError != null) return;
    final previous = _newWindowDelegate;
    _newWindowDelegate = delegate;
    try {
      await _browserChannel.invokeMethod<void>('setNewWindowDelegateEnabled', {
        'webViewId': webViewIdentifier,
        'enabled':
            delegate != null && _popupPolicy != WebViewPopupWindowPolicy.deny,
      });
    } catch (error) {
      _newWindowDelegate = previous;
      debugPrint(
        'webview_all_android: new-window delegation is unavailable: $error',
      );
    }
  }

  @override
  Future<void> setOnWindowCloseRequested(VoidCallback? callback) async {
    if (_javaScriptSessionError != null) return;
    await _webView.getUrl();
    if (_javaScriptSessionError != null) return;
    _onWindowCloseRequested = callback;
    await _browserChannel.invokeMethod<void>('observeWindowClose', {
      'webViewId': webViewIdentifier,
    });
  }

  @override
  Future<Uint8List?> createArchive({required WebViewArchiveFormat format}) {
    if (format != WebViewArchiveFormat.mhtml) {
      return super.createArchive(format: format);
    }
    return capturePageData('Page archive', () async {
      if (_offscreenCloseFuture != null) return null;
      await _webView.getUrl();
      return _browserChannel.invokeMethod<Uint8List>('createArchive', {
        'webViewId': webViewIdentifier,
        'format': format.name,
      });
    });
  }

  @override
  Future<WebViewPrintJob?> printPage({String jobName = 'Web page'}) async {
    if (_offscreenCloseFuture != null) return null;
    await _webView.getUrl();
    return startNativePrint(
      jobName,
      (method, args) => _browserChannel.invokeMethod<Object?>(method, {
        ...args,
        'webViewId': webViewIdentifier,
      }),
    );
  }

  @override
  Future<Uint8List?> takeScreenshot({
    WebViewScreenshotOptions options = const WebViewScreenshotOptions(),
  }) => captureScreenshot(
    options,
    () => _offscreenCloseFuture != null
        ? Future<Uint8List?>.value()
        : _browserChannel.invokeMethod<Uint8List>('takeScreenshot', {
            'webViewId': webViewIdentifier,
          }),
  );

  @override
  Future<Uint8List?> createPdf({WebViewPdfOptions? options}) async {
    debugPrint(
      'webview_all_android: direct PDF byte export is unavailable through public WebView APIs; Android printing requires the system print flow.',
    );
    return null;
  }

  @override
  Future<WebViewBrowserCapabilities> getBrowserCapabilities() async =>
      WebViewBrowserCapabilities(
        newWindowDelegate: true,
        windowCloseRequests: true,
        fullscreenEvents: true,
        fullscreenCustomContent: true,
        processFailureEvents: await _supportsProcessFailures(),
        clearHistory: true,
        navigationState: true,
        navigationStateRequiresNewView: true,
        viewportScreenshot: true,
        archiveFormats: const {WebViewArchiveFormat.mhtml},

        printing: true,
        printJobState: true,
        printCancellation: true,
        screenshotRegion: true,
        screenshotScale: true,
        stopLoading: true,
        mediaPlaybackPolicyAtCreation: true,
        navigationHistory: true,
        historyNavigation: true,
        findText: true,
        findMatchCount: true,
        fileSelector: true,
        mediaPlaybackRequiresUserGesture: true,
        popupWindowPolicies: {
          WebViewPopupWindowPolicy.platformDefault,
          WebViewPopupWindowPolicy.deny,
          WebViewPopupWindowPolicy.sameView,
        },
        limitation: 'Android text search is case-insensitive and wraps around.',
      );

  @override
  Future<void> stopLoading() {
    _invalidateAndroidNavigationPolicy(_navigationLoadRequest);
    return _webView.stopLoading();
  }

  @override
  Future<WebViewNavigationHistory> getNavigationHistory() async =>
      WebViewNavigationHistory.fromMap(await _webView.getNavigationHistory());

  @override
  Future<bool> goToHistoryIndex(int index) => _webView.goToHistoryIndex(index);

  @override
  Future<WebViewFindResult?> findText(
    String text, {
    bool forward = true,
    bool caseSensitive = false,
    bool wrapAround = true,
  }) async {
    if (caseSensitive || !wrapAround) {
      debugPrint(
        'webview_all_android: native text search supports case-insensitive matching with wrapping only; the requested search was skipped.',
      );
      return null;
    }
    if (text.isEmpty) {
      await clearFindMatches();
      return const WebViewFindResult(matchFound: false, matchCount: 0);
    }
    return serializeTextSearch(() async {
      final result = await _webView
          .findText(text, forward)
          .timeout(
            const Duration(seconds: 10),
            onTimeout: () async {
              await _webView.clearFindMatches();
              debugPrint(
                'webview_all_android: text search did not complete within 10 seconds.',
              );
              return null;
            },
          );
      return result == null ? null : WebViewFindResult.fromMap(result);
    });
  }

  @override
  Future<void> clearFindMatches() =>
      serializeTextSearch(() => _webView.clearFindMatches());

  @override
  Future<void> setPopupPolicy(WebViewPopupWindowPolicy policy) async {
    _popupPolicy = policy;
    await _webChromeClient.setPopupWindowPolicy(policy.index);
    if (_newWindowDelegate != null && _offscreenCloseFuture == null) {
      await _browserChannel.invokeMethod<void>('setNewWindowDelegateEnabled', {
        'webViewId': webViewIdentifier,
        'enabled': policy != WebViewPopupWindowPolicy.deny,
      });
    }
  }

  @override
  Future<void> setFileSelector(WebViewFileSelector? selector) =>
      setOnShowFileSelector(
        selector == null
            ? null
            : (params) => invokeWebViewFileSelector(
                selector,
                WebViewFileSelectorParams(
                  mode: WebViewFileSelectorMode.values[params.mode.index],
                  acceptTypes: params.acceptTypes,
                  isCaptureEnabled: params.isCaptureEnabled,
                  filenameHint: params.filenameHint,
                ),
              ),
      );

  @override
  String get resourceUrlScheme => 'https';

  @override
  Future<void> configureResourceBridge(
    String channel,
    String host,
    bool enabled,
  ) async {
    if (_javaScriptSessionError != null) {
      throw StateError('The Android WebView was closed.');
    }
    final timeoutMillis = resourceDelegateTimeout.inMilliseconds;
    await _webView.getUrl();
    if (_javaScriptSessionError != null) {
      throw StateError('The Android WebView was closed.');
    }
    await const MethodChannel(
      'com.abandoft.webview_all/resources',
    ).invokeMethod<void>('configure', <String, Object?>{
      'webViewId': webViewIdentifier,
      'channel': channel,
      'host': host,
      'enabled': enabled,
      'requestTimeoutMillis': timeoutMillis,
    });
  }

  /// Creates a new [AndroidWebViewController].
  AndroidWebViewController(PlatformWebViewControllerCreationParams params)
    : super.implementation(
        params is AndroidWebViewControllerCreationParams
            ? params
            : AndroidWebViewControllerCreationParams.fromPlatformWebViewControllerCreationParams(
                params,
              ),
      ) {
    if (params.sessionMode == WebViewSessionMode.incognito) {
      _limitedIncognitoReady = _webView.enableLimitedIncognito();
    }
    if (params.mediaPlaybackPolicy case final policy?) {
      _webView.settings.setMediaPlaybackRequiresUserGesture(
        policy == WebViewMediaPlaybackPolicy.requireUserGesture,
      );
    }
    _webView.settings.setDomStorageEnabled(true);
    _webView.settings.setJavaScriptCanOpenWindowsAutomatically(true);
    _webView.settings.setSupportMultipleWindows(true);
    _webView.settings.setLoadWithOverviewMode(true);
    _webView.settings.setUseWideViewPort(false);
    _webView.settings.setDisplayZoomControls(false);
    _webView.settings.setBuiltInZoomControls(true);

    _webView.setWebChromeClient(_webChromeClient);
    final WeakReference<AndroidWebViewController> weakThis =
        WeakReference<AndroidWebViewController>(this);
    _asyncJavaScriptBridgeReady = _webView.addJavaScriptChannel(
      android_webview.JavaScriptChannel(
        channelName: _asyncJavaScriptChannelName,
        postMessage:
            (_, String message, String? sourceOrigin, bool? isMainFrame) {
              weakThis.target?._handleAsyncJavaScriptMessage(message);
            },
      ),
    );
    _observeBrowserEvents();
  }

  Future<void>? _limitedIncognitoReady;

  @override
  Future<void> prepareSession() async {
    await _webView.getUrl();
    await _limitedIncognitoReady;
  }

  static const String _asyncJavaScriptChannelName =
      '__webview_all_async_javascript';

  AndroidWebViewControllerCreationParams get _androidWebViewParams =>
      params as AndroidWebViewControllerCreationParams;

  /// The native [android_webview.WebView] being controlled.
  late final android_webview.WebView _webView = android_webview.WebView(
    profileName: params.profileName,
    customSchemes: params.customSchemes,
    onScrollChanged: withWeakReferenceTo(this, (
      WeakReference<AndroidWebViewController> weakReference,
    ) {
      return (_, int left, int top, int oldLeft, int oldTop) async {
        final void Function(ScrollPositionChange)? callback =
            weakReference.target?._onScrollPositionChangedCallback;
        callback?.call(ScrollPositionChange(left.toDouble(), top.toDouble()));
      };
    }),
  );

  late final android_webview.WebChromeClient
  _webChromeClient = android_webview.WebChromeClient(
    onReceivedTitle: withWeakReferenceTo(this, (weakThis) {
      return (_, android_webview.WebView webView, String title) {
        final target = weakThis.target;
        if (target == null || target._offscreenCloseFuture != null) return;
        target._currentNavigationDelegate?._onTitleChange?.call(title);
      };
    }),
    onProgressChanged: withWeakReferenceTo(this, (
      WeakReference<AndroidWebViewController> weakReference,
    ) {
      return (_, android_webview.WebView webView, int progress) {
        if (weakReference.target?._currentNavigationDelegate?._onProgress !=
            null) {
          weakReference.target!._currentNavigationDelegate!._onProgress!(
            progress,
          );
        }
      };
    }),
    onGeolocationPermissionsShowPrompt: withWeakReferenceTo(this, (
      WeakReference<AndroidWebViewController> weakReference,
    ) {
      return (
        _,
        String origin,
        android_webview.GeolocationPermissionsCallback callback,
      ) async {
        final OnGeolocationPermissionsShowPrompt? onShowPrompt =
            weakReference.target?._onGeolocationPermissionsShowPrompt;
        if (onShowPrompt != null) {
          final GeolocationPermissionsResponse response = await onShowPrompt(
            GeolocationPermissionsRequestParams(origin: origin),
          );
          return callback.invoke(origin, response.allow, response.retain);
        } else {
          // default don't allow
          return callback.invoke(origin, false, false);
        }
      };
    }),
    onGeolocationPermissionsHidePrompt: withWeakReferenceTo(this, (
      WeakReference<AndroidWebViewController> weakReference,
    ) {
      return (android_webview.WebChromeClient instance) {
        final OnGeolocationPermissionsHidePrompt? onHidePrompt =
            weakReference.target?._onGeolocationPermissionsHidePrompt;
        if (onHidePrompt != null) {
          onHidePrompt();
        }
      };
    }),
    onShowCustomView: withWeakReferenceTo(this, (
      WeakReference<AndroidWebViewController> weakReference,
    ) {
      return (
        _,
        android_webview.View view,
        android_webview.CustomViewCallback callback,
      ) {
        final AndroidWebViewController? webViewController =
            weakReference.target;
        if (webViewController == null ||
            webViewController._offscreenCloseFuture != null ||
            webViewController._exitCustomView != null) {
          unawaited(
            callback.onCustomViewHidden().catchError((Object error) {
              debugPrint(
                'webview_all_android: releasing the unused fullscreen view failed: $error',
              );
            }),
          );
          return;
        }
        var hidden = false;
        Future<void> exit() async {
          if (hidden) return;
          hidden = true;
          await callback.onCustomViewHidden();
        }

        void exitSafely() {
          unawaited(
            exit().catchError((Object error) {
              debugPrint(
                'webview_all_android: releasing the fullscreen view failed: $error',
              );
            }),
          );
        }

        webViewController._exitCustomView = exit;
        final content = AndroidCustomViewWidget.private(
          controller: webViewController,
          customView: view,
        );
        webViewController._usingUnifiedFullscreen =
            webViewController.hasFullscreenDelegate;
        if (webViewController._usingUnifiedFullscreen) {
          unawaited(
            webViewController.notifyFullscreenEntered(content: content),
          );
          return;
        }
        final OnShowCustomWidgetCallback? onShowCallback =
            webViewController._onShowCustomWidgetCallback;
        if (onShowCallback == null) {
          exitSafely();
          webViewController._exitCustomView = null;
          return;
        }
        try {
          onShowCallback(content, exitSafely);
        } catch (error) {
          debugPrint(
            'webview_all_android: the custom fullscreen callback failed: $error',
          );
          exitSafely();
        }
      };
    }),
    onHideCustomView: withWeakReferenceTo(this, (
      WeakReference<AndroidWebViewController> weakReference,
    ) {
      return (android_webview.WebChromeClient instance) {
        final owner = weakReference.target;
        if (owner == null) return;
        owner._finishCustomView();
      };
    }),
    onShowFileChooser: withWeakReferenceTo(this, (
      WeakReference<AndroidWebViewController> weakReference,
    ) {
      return (
        _,
        android_webview.WebView webView,
        android_webview.FileChooserParams params,
      ) async {
        if (weakReference.target?._onShowFileSelectorCallback != null) {
          return weakReference.target!._onShowFileSelectorCallback!(
            FileSelectorParams._fromFileChooserParams(params),
          );
        }
        return <String>[];
      };
    }),
    onConsoleMessage: withWeakReferenceTo(this, (
      WeakReference<AndroidWebViewController> weakReference,
    ) {
      return (
        android_webview.WebChromeClient webChromeClient,
        android_webview.ConsoleMessage consoleMessage,
      ) async {
        final void Function(JavaScriptConsoleMessage)? callback =
            weakReference.target?._onConsoleLogCallback;
        if (callback != null) {
          JavaScriptLogLevel logLevel;
          switch (consoleMessage.level) {
            // Android maps `console.debug` to `MessageLevel.TIP`, it seems
            // `MessageLevel.DEBUG` if not being used.
            case android_webview.ConsoleMessageLevel.debug:
            case android_webview.ConsoleMessageLevel.tip:
              logLevel = JavaScriptLogLevel.debug;
            case android_webview.ConsoleMessageLevel.error:
              logLevel = JavaScriptLogLevel.error;
            case android_webview.ConsoleMessageLevel.warning:
              logLevel = JavaScriptLogLevel.warning;
            case android_webview.ConsoleMessageLevel.unknown:
            case android_webview.ConsoleMessageLevel.log:
              logLevel = JavaScriptLogLevel.log;
          }

          callback(
            JavaScriptConsoleMessage(
              level: logLevel,
              message: consoleMessage.message,
            ),
          );
        }
      };
    }),
    onPermissionRequest: withWeakReferenceTo(this, (
      WeakReference<AndroidWebViewController> weakReference,
    ) {
      return (_, android_webview.PermissionRequest request) async {
        final void Function(PlatformWebViewPermissionRequest)? callback =
            weakReference.target?._onPermissionRequestCallback;
        if (callback == null) {
          return request.deny();
        } else {
          final Set<WebViewPermissionResourceType> types = request
              .resources
              .nonNulls
              .map<WebViewPermissionResourceType?>((String type) {
                switch (type) {
                  case PermissionRequestConstants.videoCapture:
                    return WebViewPermissionResourceType.camera;
                  case PermissionRequestConstants.audioCapture:
                    return WebViewPermissionResourceType.microphone;
                  case PermissionRequestConstants.midiSysex:
                    return AndroidWebViewPermissionResourceType.midiSysex;
                  case PermissionRequestConstants.protectedMediaId:
                    return AndroidWebViewPermissionResourceType
                        .protectedMediaId;
                }

                // Type not supported.
                return null;
              })
              .whereType<WebViewPermissionResourceType>()
              .toSet();

          // If the request didn't contain any permissions recognized by the
          // implementation, deny by default.
          if (types.isEmpty) {
            return request.deny();
          }

          callback(
            AndroidWebViewPermissionRequest._(types: types, request: request),
          );
        }
      };
    }),
    onJsAlert: withWeakReferenceTo(this, (
      WeakReference<AndroidWebViewController> weakReference,
    ) {
      return (_, __, String url, String message) async {
        final Future<void> Function(JavaScriptAlertDialogRequest)? callback =
            weakReference.target?._onJavaScriptAlert;
        if (callback != null) {
          final request = JavaScriptAlertDialogRequest(
            message: message,
            url: url,
          );

          await callback.call(request);
        }
        return;
      };
    }),
    onJsConfirm: withWeakReferenceTo(this, (
      WeakReference<AndroidWebViewController> weakReference,
    ) {
      return (_, __, String url, String message) async {
        final Future<bool> Function(JavaScriptConfirmDialogRequest)? callback =
            weakReference.target?._onJavaScriptConfirm;
        if (callback != null) {
          final request = JavaScriptConfirmDialogRequest(
            message: message,
            url: url,
          );
          final bool result = await callback.call(request);
          return result;
        }
        return false;
      };
    }),
    onJsPrompt: withWeakReferenceTo(this, (
      WeakReference<AndroidWebViewController> weakReference,
    ) {
      return (_, __, String url, String message, String defaultValue) async {
        final Future<String> Function(JavaScriptTextInputDialogRequest)?
        callback = weakReference.target?._onJavaScriptPrompt;
        if (callback != null) {
          final request = JavaScriptTextInputDialogRequest(
            message: message,
            url: url,
            defaultText: defaultValue,
          );
          final String result = await callback.call(request);
          return result;
        }
        return '';
      };
    }),
  );

  /// The native [android_webview.FlutterAssetManager] allows managing assets.
  late final android_webview.FlutterAssetManager _flutterAssetManager =
      android_webview.FlutterAssetManager.instance;

  final Map<String, AndroidJavaScriptChannelParams> _javaScriptChannelParams =
      <String, AndroidJavaScriptChannelParams>{};
  final Map<String, Completer<Object?>> _pendingAsyncJavaScriptInvocations =
      <String, Completer<Object?>>{};
  final Set<Completer<String?>> _pendingJavaScriptEvaluations =
      <Completer<String?>>{};
  final Set<String> _userScriptIdentifiers = <String>{};
  late final Future<void> _asyncJavaScriptBridgeReady;
  final Completer<void> _javaScriptSessionEnded = Completer<void>();
  late final Future<void> _navigationBridgeReady = Future.any<void>([
    _asyncJavaScriptBridgeReady,
    _javaScriptSessionEnded.future,
  ]);
  JavaScriptExecutionException? _javaScriptSessionError;
  late final VoidCallback _navigationStartCallback = withWeakReferenceTo(this, (
    WeakReference<AndroidWebViewController> weakReference,
  ) {
    return () {
      final controller = weakReference.target;
      controller?._cancelPendingAsyncJavaScriptInvocations();
      controller?.cancelJavaScriptHandlerCalls();
    };
  });
  int _nextAsyncJavaScriptInvocationIdentifier = 0;
  int _nextUserScriptIdentifier = 0;
  Future<void>? _offscreenCloseFuture;

  AndroidNavigationDelegate? _currentNavigationDelegate;
  WebViewDownloadDelegate? _downloadDelegate;
  int _nextDownloadId = 0;
  int _downloadDelegateGeneration = 0;
  Completer<void> _downloadDelegateCancelled = Completer<void>();

  late final android_webview.DownloadListener _controllerDownloadListener =
      android_webview.DownloadListener(
        onDownloadStart: withWeakReferenceTo(this, (weakThis) {
          return (
            _,
            String url,
            String userAgent,
            String disposition,
            String mimeType,
            int length,
          ) {
            final target = weakThis.target;
            if (target == null) return;
            unawaited(
              target._handleDownload(
                url,
                userAgent,
                disposition,
                mimeType,
                length,
              ),
            );
          };
        }),
      );

  @override
  Future<void> setDownloadDelegate(WebViewDownloadDelegate? delegate) async {
    if (_offscreenCloseFuture != null) {
      throw StateError('The Android WebView controller was closed.');
    }
    final previous = _downloadDelegate;
    final generation = ++_downloadDelegateGeneration;
    _downloadDelegateCancelled.complete();
    _downloadDelegateCancelled = Completer<void>();
    _downloadDelegate = delegate;
    try {
      await _webView.setDownloadListener(
        delegate == null
            ? _currentNavigationDelegate?.androidDownloadListener
            : _controllerDownloadListener,
      );
    } catch (_) {
      if (generation == _downloadDelegateGeneration) {
        _downloadDelegate = previous;
      }
      rethrow;
    }
  }

  Future<void> _handleDownload(
    String url,
    String userAgent,
    String disposition,
    String mimeType,
    int length,
  ) async {
    final delegate = _downloadDelegate;
    if (delegate == null) {
      _currentNavigationDelegate?._handleNavigation(url, isForMainFrame: true);
      return;
    }
    final generation = _downloadDelegateGeneration;
    final id = 'android-${++_nextDownloadId}';
    try {
      final decision = await delegate.decide(
        WebViewDownloadRequest(
          id: id,
          url: url,
          suggestedFilename: webViewDownloadSuggestedFilename(
            url: url,
            contentDisposition: disposition,
          ),
          userAgent: userAgent.isEmpty ? null : userAgent,
          contentDisposition: disposition.isEmpty ? null : disposition,
          mimeType: mimeType.isEmpty ? null : mimeType,
          contentLength: length < 0 ? null : length,
          supportedActions: const <WebViewDownloadAction>{
            WebViewDownloadAction.cancel,
            WebViewDownloadAction.handledExternally,
          },
        ),
        cancelled: _downloadDelegateCancelled.future,
      );
      delegate.notifyResult(
        WebViewDownloadResult(
          id: id,
          status:
              generation != _downloadDelegateGeneration ||
                  _offscreenCloseFuture != null ||
                  decision.action == WebViewDownloadAction.cancel
              ? WebViewDownloadStatus.cancelled
              : WebViewDownloadStatus.handedOff,
        ),
      );
    } catch (error) {
      final cancelled =
          generation != _downloadDelegateGeneration ||
          _offscreenCloseFuture != null;
      delegate.notifyResult(
        WebViewDownloadResult(
          id: id,
          status: cancelled
              ? WebViewDownloadStatus.cancelled
              : WebViewDownloadStatus.failed,
          errorCode: cancelled ? null : 'download_decision_failed',
          description: cancelled ? null : error.toString(),
        ),
      );
    }
  }

  Future<List<String>> Function(FileSelectorParams)?
  _onShowFileSelectorCallback;

  OnGeolocationPermissionsShowPrompt? _onGeolocationPermissionsShowPrompt;

  OnGeolocationPermissionsHidePrompt? _onGeolocationPermissionsHidePrompt;

  OnShowCustomWidgetCallback? _onShowCustomWidgetCallback;

  OnHideCustomWidgetCallback? _onHideCustomWidgetCallback;

  void Function(PlatformWebViewPermissionRequest)? _onPermissionRequestCallback;

  void Function(JavaScriptConsoleMessage consoleMessage)? _onConsoleLogCallback;

  Future<void> Function(JavaScriptAlertDialogRequest request)?
  _onJavaScriptAlert;
  Future<bool> Function(JavaScriptConfirmDialogRequest request)?
  _onJavaScriptConfirm;
  Future<String> Function(JavaScriptTextInputDialogRequest request)?
  _onJavaScriptPrompt;

  void Function(ScrollPositionChange scrollPositionChange)?
  _onScrollPositionChangedCallback;

  /// Sets the file access permission for the web view.
  ///
  /// The default value is true for apps targeting API 29 and below, and false
  /// when targeting API 30 and above.
  Future<void> setAllowFileAccess(bool allow) =>
      _webView.settings.setAllowFileAccess(allow);

  /// Whether to enable the platform's webview content debugging tools.
  ///
  /// Defaults to false.
  static Future<void> enableDebugging(bool enabled) {
    return android_webview.WebView.setWebContentsDebuggingEnabled(enabled);
  }

  /// Identifier used to retrieve the underlying native `WebView`.
  ///
  /// This is typically used by other plugins to retrieve the native `WebView`
  /// from an `InstanceManager`.
  ///
  /// See Java method `WebViewFlutterAndroidExternalApi.getWebView`.
  int get webViewIdentifier =>
      android_webview.PigeonInstanceManager.instance.getIdentifier(_webView)!;

  @override
  Future<void> loadFile(String absoluteFilePath) {
    return loadFileWithParams(
      AndroidLoadFileParams(absoluteFilePath: absoluteFilePath),
    );
  }

  @override
  Future<void> loadFileWithParams(LoadFileParams params) async {
    _freshWindowTarget = false;
    switch (params) {
      case final AndroidLoadFileParams params:
        await _prepareForNavigation();
        await Future.wait(<Future<void>>[
          _webView.settings.setAllowFileAccess(true),
          _webView.loadUrl(params.absoluteFilePath, params.headers),
        ]);

      default:
        await loadFileWithParams(
          AndroidLoadFileParams.fromLoadFileParams(params),
        );
    }
  }

  @override
  Future<void> loadFlutterAsset(String key) async {
    _freshWindowTarget = false;
    final String assetFilePath = await _flutterAssetManager
        .getAssetFilePathByName(key);
    final List<String> pathElements = assetFilePath.split('/');
    final String fileName = pathElements.removeLast();
    final List<String?> paths = await _flutterAssetManager.list(
      pathElements.join('/'),
    );

    if (!paths.contains(fileName)) {
      throw ArgumentError('Asset for key "$key" not found.', 'key');
    }

    await _prepareForNavigation();
    return _webView.loadUrl(
      Uri.file('/android_asset/$assetFilePath').toString(),
      <String, String>{},
    );
  }

  @override
  Future<void> loadHtmlString(String html, {String? baseUrl}) async {
    _freshWindowTarget = false;
    await _prepareForNavigation();
    return _webView.loadDataWithBaseUrl(baseUrl, html, 'text/html', null, null);
  }

  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    _freshWindowTarget = false;
    if (!params.uri.hasScheme) {
      throw ArgumentError('WebViewRequest#uri is required to have a scheme.');
    }
    switch (params.method) {
      case LoadRequestMethod.get:
        await _prepareForNavigation();
        return _webView.loadUrl(params.uri.toString(), params.headers);
      case LoadRequestMethod.post:
        if (params.headers.isNotEmpty) {
          throw UnsupportedError(
            'Custom request headers for POST requests are not supported by '
            'the Android WebView postUrl API. The request was not sent.',
          );
        }
        await _prepareForNavigation();
        return _webView.postUrl(
          params.uri.toString(),
          params.body ?? Uint8List(0),
        );
    }
    // The enum comes from a different package, which could get a new value at
    // any time, so a fallback case is necessary. Since there is no reasonable
    // default behavior, throw to alert the client that they need an updated
    // version. This is deliberately outside the switch rather than a `default`
    // so that the linter will flag the switch as needing an update.
    // ignore: dead_code
    throw UnimplementedError(
      'This version of `AndroidWebViewController` currently has no '
      'implementation for HTTP method ${params.method.serialize()} in '
      'loadRequest.',
    );
  }

  @override
  Future<String?> currentUrl() => _webView.getUrl();

  @override
  Future<bool> canGoBack() => _webView.canGoBack();

  @override
  Future<bool> canGoForward() => _webView.canGoForward();

  @override
  Future<void> goBack() async {
    await _prepareForNavigation();
    return _webView.goBack();
  }

  @override
  Future<void> goForward() async {
    await _prepareForNavigation();
    return _webView.goForward();
  }

  @override
  Future<void> reload() async {
    await _prepareForNavigation();
    return _webView.reload();
  }

  @override
  Future<void> clearCache() => _webView.clearCache(true);

  @override
  Future<void> clearLocalStorage() =>
      _androidWebViewParams.androidWebStorage.deleteAllData();

  @override
  Future<void> setPlatformNavigationDelegate(
    covariant AndroidNavigationDelegate handler,
  ) async {
    _invalidateAndroidNavigationPolicy(_navigationLoadRequest);
    final AndroidNavigationDelegate? previousDelegate =
        _currentNavigationDelegate;
    if (previousDelegate != null) {
      _androidNavigationStartCallbacks[previousDelegate]?.remove(
        _navigationStartCallback,
      );
    }
    _currentNavigationDelegate = handler;
    (_androidNavigationStartCallbacks[handler] ??= <VoidCallback>{}).add(
      _navigationStartCallback,
    );
    await Future.wait(<Future<void>>[
      handler.setOnLoadRequest(_navigationLoadRequest),
      _webView.setWebViewClient(handler.androidWebViewClient),
      _webView.setDownloadListener(
        _downloadDelegate == null
            ? handler.androidDownloadListener
            : _controllerDownloadListener,
      ),
    ]);
  }

  @override
  Future<void> runJavaScript(String javaScript) async {
    await _evaluateJavaScript(javaScript);
  }

  @override
  Future<Object> runJavaScriptReturningResult(String javaScript) async {
    final String? result = await _evaluateJavaScript(javaScript);

    if (result == null) {
      return '';
    } else if (result == 'true') {
      return true;
    } else if (result == 'false') {
      return false;
    }

    return num.tryParse(result) ?? result;
  }

  @override
  Future<Object?> callAsyncJavaScript(JavaScriptInvocationParams params) async {
    _checkJavaScriptSession();
    final String identifier = _createAndroidOpaqueIdentifier(
      'async_${++_nextAsyncJavaScriptInvocationIdentifier}',
    );
    final Completer<Object?> completer = Completer<Object?>();
    _pendingAsyncJavaScriptInvocations[identifier] = completer;

    final execution = params.world.isPage
        ? _asyncJavaScriptBridgeReady.then((_) async {
            if (!_pendingAsyncJavaScriptInvocations.containsKey(identifier)) {
              return null;
            }
            await _webView.evaluateJavascript(
              _buildAsyncJavaScriptInvocation(identifier, params),
            );
            return completer.future;
          })
        : invokeAsyncJavaScriptInWorld(params);
    final completion = Future.any<Object?>([completer.future, execution]);
    try {
      return await (params.world.isPage
          ? completion.timeout(params.timeout)
          : completion);
    } finally {
      _pendingAsyncJavaScriptInvocations.remove(identifier);
    }
  }

  @override
  PlatformWebViewCookieManager createSessionCookieManager() =>
      AndroidWebViewCookieManager(
        const PlatformWebViewCookieManagerCreationParams(),
        cookieManager: params.profileName == null
            ? null
            : android_webview.CookieManager.forProfile(
                name: params.profileName!,
              ),
      );

  @override
  PlatformWebViewDataManager createSessionDataManager() =>
      AndroidWebViewDataManager(
        const PlatformWebViewDataManagerCreationParams(),
        webStorage: params.profileName == null
            ? null
            : android_webview.WebStorage.forProfile(name: params.profileName!),
        cookieManager: params.profileName == null
            ? null
            : android_webview.CookieManager.forProfile(
                name: params.profileName!,
              ),
        webViewFactory: params.profileName == null
            ? null
            : () => android_webview.WebView(profileName: params.profileName),
      );

  @override
  Future<bool> isOffscreenWebViewSupported() async => true;

  @override
  Future<void> closeOffscreenWebView() {
    return _offscreenCloseFuture ??= _closeOffscreenWebView();
  }

  Future<void>? _networkBridgesCloseFuture;

  Future<void> _closeRequestBridges() {
    // Network disposal detaches the bridges, so preserve its pending cleanup.
    final network = _networkBridgesCloseFuture ??= disposeNetworkBridges();
    final resources = disposeResourceBridge();
    return Future.wait<void>([
      if (network != null) network,
      if (resources != null) resources,
    ]);
  }

  Future<void> _closeOffscreenWebView() async {
    _endJavaScriptSession('The offscreen WebView session was closed.');
    if (_exitCustomView != null) await exitFullscreen();
    disposeBrowserLifecycleCallbacks();
    _fullscreenBuildContext = null;
    _onShowCustomWidgetCallback = null;
    _onHideCustomWidgetCallback = null;
    final identifier = android_webview.PigeonInstanceManager.instance
        .getIdentifier(_webView);
    if (identifier != null) {
      _browserControllers.remove(identifier);
    }
    _newWindowDelegate = null;
    _onWindowCloseRequested = null;
    disposeJavaScriptHandlers();
    await _closeRequestBridges();
    _downloadDelegateGeneration++;
    _downloadDelegateCancelled.complete();
    _downloadDelegate = null;
    final AndroidNavigationDelegate? previousDelegate =
        _currentNavigationDelegate;
    if (previousDelegate != null) {
      _androidNavigationStartCallbacks[previousDelegate]?.remove(
        _navigationStartCallback,
      );
    }
    _currentNavigationDelegate = null;
    // The initialization messages were already sent on the platform thread.
    // Releasing the native view does not depend on their replies.
    unawaited(_limitedIncognitoReady?.catchError((Object _) {}));
    unawaited(_asyncJavaScriptBridgeReady.catchError((Object _) {}));
    try {
      await _webView.destroy();
    } finally {
      android_webview.PigeonInstanceManager.instance.removeWeakReference(
        _webView,
      );
    }
  }

  @override
  Future<WebViewJavaScriptCapabilities> getJavaScriptCapabilities({
    WebViewJavaScriptWorld world = WebViewJavaScriptWorld.page,
  }) async {
    _checkJavaScriptSession();
    final start = await _webView.isDocumentStartJavaScriptSupported();
    _checkJavaScriptSession();
    final isolated = await _webView.isJavaScriptWorldSupported();
    _checkJavaScriptSession();
    final metadata = await _webView.isJavaScriptMessageMetadataSupported();
    return WebViewJavaScriptCapabilities(
      supportsPromiseHandlers: world.isPage ? start : isolated,
      supportsIsolatedWorlds: isolated,
      supportsTrustedOrigins: world.isPage ? metadata : isolated,
      supportsTrustedFrameInformation: world.isPage ? metadata : isolated,
      documentEndIsEmulated: !isolated,
      userScriptInjectionTimes: (world.isPage ? start : isolated)
          ? const {
              WebViewUserScriptInjectionTime.documentStart,
              WebViewUserScriptInjectionTime.documentEnd,
            }
          : const {},
      limitation:
          'Availability depends on Android System WebView. Handlers currently run in the main document; register isolated worlds before loading it.',
    );
  }

  @override
  Future<bool> isUserScriptInjectionSupported(
    WebViewUserScriptInjectionTime time,
  ) => _webView.isDocumentStartJavaScriptSupported();

  @override
  Future<String> addUserScript(WebViewUserScript userScript) async {
    final identifier = 'webview_all_${++_nextUserScriptIdentifier}';
    final source = buildUserScriptSource(
      userScript,
      platformHandlesMainFrameOnly: false,
    );
    if (userScript.world.isPage &&
        userScript.injectionTime ==
            WebViewUserScriptInjectionTime.documentStart) {
      if (!await _webView.isDocumentStartJavaScriptSupported()) {
        throw UnsupportedError(
          'Document-start scripts are unavailable in this Android System WebView.',
        );
      }
      await _webView.addDocumentStartJavaScript(identifier, source);
    } else {
      await _webView.addUserJavaScript(
        identifier,
        source,
        userScript.injectionTime == WebViewUserScriptInjectionTime.documentEnd,
        userScript.world.name,
      );
    }
    _userScriptIdentifiers.add(identifier);
    return identifier;
  }

  @override
  Future<Object?> evaluateJavaScriptInWorld(
    String source,
    WebViewJavaScriptWorld world,
  ) async {
    final raw = await _evaluateJavaScript(source, worldName: world.name);
    return raw == null ? null : jsonDecode(raw);
  }

  @override
  Future<void> addJavaScriptChannelInWorld(
    JavaScriptChannelParams params,
    WebViewJavaScriptWorld world,
  ) async {
    if (world.isPage) return addJavaScriptChannel(params);
    final nativeParams =
        AndroidJavaScriptChannelParams.fromJavaScriptChannelParams(params);
    await _webView.addJavaScriptChannelInWorld(
      nativeParams._javaScriptChannel,
      world.name!,
    );
    _javaScriptChannelParams[params.name] = nativeParams;
  }

  @override
  Future<void> removeUserScript(String identifier) async {
    if (!_userScriptIdentifiers.contains(identifier)) {
      return;
    }
    await _webView.removeDocumentStartJavaScript(identifier);
    _userScriptIdentifiers.remove(identifier);
  }

  @override
  Future<void> removeAllUserScripts() async {
    for (final identifier in _userScriptIdentifiers.toList()) {
      if (!isJavaScriptBridgeScript(identifier)) {
        await removeUserScript(identifier);
      }
    }
  }

  @override
  Future<void> addJavaScriptChannel(
    JavaScriptChannelParams javaScriptChannelParams,
  ) {
    if (javaScriptChannelParams.name.isEmpty) {
      throw ArgumentError.value(
        javaScriptChannelParams.name,
        'javaScriptChannelParams.name',
        'JavaScript channel names must not be empty.',
      );
    }
    if (javaScriptChannelParams.name == _asyncJavaScriptChannelName) {
      throw ArgumentError.value(
        javaScriptChannelParams.name,
        'javaScriptChannelParams.name',
        'This JavaScript channel name is reserved by webview_all.',
      );
    }
    final AndroidJavaScriptChannelParams androidJavaScriptParams =
        javaScriptChannelParams is AndroidJavaScriptChannelParams
        ? javaScriptChannelParams
        : AndroidJavaScriptChannelParams.fromJavaScriptChannelParams(
            javaScriptChannelParams,
          );

    return _addJavaScriptChannel(androidJavaScriptParams);
  }

  Future<void> _addJavaScriptChannel(
    AndroidJavaScriptChannelParams androidJavaScriptParams,
  ) async {
    // When JavaScript channel with the same name exists make sure to remove it
    // before registering the new channel.
    if (_javaScriptChannelParams.containsKey(androidJavaScriptParams.name)) {
      await _webView.removeJavaScriptChannel(androidJavaScriptParams.name);
    }

    _javaScriptChannelParams[androidJavaScriptParams.name] =
        androidJavaScriptParams;

    return _webView.addJavaScriptChannel(
      androidJavaScriptParams._javaScriptChannel,
    );
  }

  @override
  Future<void> removeJavaScriptChannel(String javaScriptChannelName) async {
    if (javaScriptChannelName == _asyncJavaScriptChannelName) {
      throw ArgumentError.value(
        javaScriptChannelName,
        'javaScriptChannelName',
        'This JavaScript channel name is reserved by webview_all.',
      );
    }
    final AndroidJavaScriptChannelParams? javaScriptChannelParams =
        _javaScriptChannelParams[javaScriptChannelName];
    if (javaScriptChannelParams == null) {
      return;
    }

    _javaScriptChannelParams.remove(javaScriptChannelName);
    return _webView.removeJavaScriptChannel(javaScriptChannelParams.name);
  }

  Future<void> _prepareForNavigation() async {
    _checkJavaScriptSession();
    _invalidateAndroidNavigationPolicy(_navigationLoadRequest);
    prepareJavaScriptForNavigation();
    _cancelPendingAsyncJavaScriptInvocations();
    await _navigationBridgeReady;
    _checkJavaScriptSession();
  }

  void _checkJavaScriptSession() {
    if (_javaScriptSessionError case final error?) throw error;
  }

  Future<String?> _evaluateJavaScript(
    String source, {
    String? worldName,
  }) async {
    _checkJavaScriptSession();
    final interrupted = Completer<String?>();
    _pendingJavaScriptEvaluations.add(interrupted);
    try {
      return await Future.any<String?>([
        interrupted.future,
        worldName == null
            ? _webView.evaluateJavascript(source)
            : _webView.evaluateJavaScriptInWorld(source, worldName),
      ]);
    } finally {
      _pendingJavaScriptEvaluations.remove(interrupted);
    }
  }

  void _endJavaScriptSession(String message) {
    if (_javaScriptSessionError != null) return;
    final error = JavaScriptExecutionException(
      name: 'AbortError',
      message: message,
    );
    _javaScriptSessionError = error;
    _javaScriptSessionEnded.complete();
    _cancelPendingAsyncJavaScriptInvocations(error);
    for (final evaluation in _pendingJavaScriptEvaluations) {
      evaluation.completeError(error);
    }
    _pendingJavaScriptEvaluations.clear();
  }

  void _cancelPendingAsyncJavaScriptInvocations([
    JavaScriptExecutionException exception = const JavaScriptExecutionException(
      name: 'NavigationError',
      message: 'The page navigated before JavaScript completed.',
    ),
  ]) {
    final List<Completer<Object?>> pending = _pendingAsyncJavaScriptInvocations
        .values
        .toList(growable: false);
    _pendingAsyncJavaScriptInvocations.clear();
    for (final Completer<Object?> completer in pending) {
      if (!completer.isCompleted) {
        completer.completeError(exception);
      }
    }
  }

  void _handleAsyncJavaScriptMessage(String message) {
    Object? decoded;
    try {
      decoded = jsonDecode(message);
    } on FormatException {
      return;
    }
    if (decoded is! Map<String, dynamic>) {
      return;
    }
    final Object? rawIdentifier = decoded['identifier'];
    if (rawIdentifier is! String) {
      return;
    }
    final String identifier = rawIdentifier;
    final Completer<Object?>? completer = _pendingAsyncJavaScriptInvocations
        .remove(identifier);
    if (completer == null || completer.isCompleted) {
      return;
    }
    if (decoded['success'] == true) {
      completer.complete(decoded['value']);
      return;
    }
    completer.completeError(
      JavaScriptExecutionException(
        name: decoded['name']?.toString(),
        message:
            decoded['message']?.toString() ?? 'JavaScript execution failed.',
        javaScriptStackTrace: decoded['stack']?.toString(),
      ),
    );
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
  const __post=(payload)=>window.$_asyncJavaScriptChannelName.postMessage(JSON.stringify(payload));
  const __postError=(error)=>__post({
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
        __post({identifier:__identifier,success:true,value:encoded===undefined?null:JSON.parse(encoded)});
      } catch(error) {
        __postError(error);
      }
    },__postError);
})();
''';
  }

  @override
  Future<String?> getTitle() => _webView.getTitle();

  @override
  Future<void> scrollTo(int x, int y) => _webView.scrollTo(x, y);

  @override
  Future<void> scrollBy(int x, int y) => _webView.scrollBy(x, y);

  @override
  Future<Offset> getScrollPosition() async {
    final android_webview.WebViewPoint point = await _webView
        .getScrollPosition();
    return Offset(point.x.toDouble(), point.y.toDouble());
  }

  @override
  Future<void> enableZoom(bool enabled) =>
      _webView.settings.setSupportZoom(enabled);

  @override
  Future<void> setBackgroundColor(Color color) =>
      _webView.setBackgroundColor(color.toARGB32());

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) => _webView
      .settings
      .setJavaScriptEnabled(javaScriptMode == JavaScriptMode.unrestricted);

  @override
  Future<void> setUserAgent(String? userAgent) =>
      _webView.settings.setUserAgentString(userAgent);

  @override
  Future<void> setOnScrollPositionChange(
    void Function(ScrollPositionChange scrollPositionChange)?
    onScrollPositionChange,
  ) async {
    _onScrollPositionChangedCallback = onScrollPositionChange;
  }

  /// Sets the restrictions that apply on automatic media playback.
  @override
  Future<void> setMediaPlaybackRequiresUserGesture(bool require) {
    return _webView.settings.setMediaPlaybackRequiresUserGesture(require);
  }

  /// Sets the text zoom of the page in percent.
  ///
  /// The default is 100.
  Future<void> setTextZoom(int textZoom) =>
      _webView.settings.setTextZoom(textZoom);

  Future<void> _prepareViewSetting() async {
    if (_offscreenCloseFuture != null) {
      throw StateError('This Android WebView controller has been closed.');
    }
    await prepareSession();
    if (_offscreenCloseFuture != null) {
      throw StateError('This Android WebView controller has been closed.');
    }
  }

  /// Allows Android to darken pages that do not define their own dark styling.
  ///
  /// Requires target SDK 33+ and ALGORITHMIC_DARKENING support in the installed
  /// WebView. The app's native theme and the page still determine appearance;
  /// this does not force a dark theme or inject CSS. Unsupported configurations
  /// warn and return false.
  Future<bool> setAlgorithmicDarkeningAllowed(
    bool allowed,
  ) => browserOperation('setAlgorithmicDarkeningAllowed', false, () async {
    await _prepareViewSetting();
    final applied =
        await android_webview.WebSettingsCompat.setAlgorithmicDarkeningAllowed(
          _webView.settings,
          allowed,
        );
    if (!applied) {
      debugPrint(
        'webview_all_android: algorithmic darkening was not applied. '
        'It requires app target SDK >= 33 and ALGORITHMIC_DARKENING support '
        'in the installed WebView; see the native log for details.',
      );
    }
    return applied;
  });

  /// Enables localStorage and sessionStorage for this view. Defaults to true.
  ///
  /// Apply before loading a document. This does not erase data or create an
  /// isolated store. Failures warn and return false.
  Future<bool> setDomStorageEnabled(bool enabled) =>
      browserOperation('setDomStorageEnabled', false, () async {
        await _prepareViewSetting();
        await _webView.settings.setDomStorageEnabled(enabled);
        return true;
      });

  /// Sets Android's request cache policy, without clearing shared cache data.
  ///
  /// Limited incognito views retain [AndroidWebViewCacheMode.noCache]; other
  /// modes are rejected with a warning. Service workers can maintain their own
  /// caches and are not controlled by this setting.
  Future<bool> setCacheMode(AndroidWebViewCacheMode mode) =>
      browserOperation('setCacheMode', false, () async {
        if (params.sessionMode == WebViewSessionMode.incognito &&
            mode != AndroidWebViewCacheMode.noCache) {
          debugPrint(
            'webview_all_android: limited incognito retains noCache; '
            '${mode.name} was not applied. Use an ordinary session to enable '
            'cached requests.',
          );
          return false;
        }
        await _prepareViewSetting();
        final nativeMode = switch (mode) {
          AndroidWebViewCacheMode.defaultMode => -1,
          AndroidWebViewCacheMode.cacheElseNetwork => 1,
          AndroidWebViewCacheMode.noCache => 2,
          AndroidWebViewCacheMode.cacheOnly => 3,
        };
        await _webView.settings.setCacheMode(nativeMode);
        return true;
      });

  /// Sets whether the WebView should enable support for the "viewport" HTML
  /// meta tag or should use a wide viewport.
  ///
  /// The default is false.
  Future<void> setUseWideViewPort(bool use) =>
      _webView.settings.setUseWideViewPort(use);

  /// Enables or disables content URL access.
  ///
  /// The default is true.
  Future<void> setAllowContentAccess(bool enabled) =>
      _webView.settings.setAllowContentAccess(enabled);

  /// Sets whether Geolocation is enabled.
  ///
  /// The default is true.
  Future<void> setGeolocationEnabled(bool enabled) =>
      _webView.settings.setGeolocationEnabled(enabled);

  /// Sets the callback that is invoked when the client should show a file
  /// selector.
  Future<void> setOnShowFileSelector(
    Future<List<String>> Function(FileSelectorParams params)?
    onShowFileSelector,
  ) {
    _onShowFileSelectorCallback = onShowFileSelector;
    return _webChromeClient.setSynchronousReturnValueForOnShowFileChooser(
      onShowFileSelector != null,
    );
  }

  /// Sets a callback that notifies the host application that web content is
  /// requesting permission to access the specified resources.
  @override
  Future<void> setOnPlatformPermissionRequest(
    void Function(PlatformWebViewPermissionRequest request) onPermissionRequest,
  ) async {
    _onPermissionRequestCallback = onPermissionRequest;
  }

  /// Sets the callback that is invoked when the client request handle geolocation permissions.
  ///
  /// Param [onShowPrompt] notifies the host application that web content from the specified origin is attempting to use the Geolocation API,
  /// but no permission state is currently set for that origin.
  ///
  /// The host application should invoke the specified callback with the desired permission state.
  /// See GeolocationPermissions for details.
  ///
  /// This method is only called for requests originating from secure origins such as https.
  /// On non-secure origins geolocation requests are automatically denied.
  ///
  /// Param [onHidePrompt] notifies the host application that a request for Geolocation permissions,
  /// made with a previous call to onGeolocationPermissionsShowPrompt() has been canceled.
  /// Any related UI should therefore be hidden.
  ///
  /// See https://developer.android.com/reference/android/webkit/WebChromeClient#onGeolocationPermissionsShowPrompt(java.lang.String,%20android.webkit.GeolocationPermissions.Callback)
  ///
  /// See https://developer.android.com/reference/android/webkit/WebChromeClient#onGeolocationPermissionsHidePrompt()
  Future<void> setGeolocationPermissionsPromptCallbacks({
    OnGeolocationPermissionsShowPrompt? onShowPrompt,
    OnGeolocationPermissionsHidePrompt? onHidePrompt,
  }) async {
    _onGeolocationPermissionsShowPrompt = onShowPrompt;
    _onGeolocationPermissionsHidePrompt = onHidePrompt;
  }

  /// Sets the callbacks that are invoked when the host application wants to
  /// show or hide a custom widget.
  ///
  /// The most common use case these methods are invoked a video element wants
  /// to be displayed in fullscreen.
  ///
  /// The [onShowCustomWidget] notifies the host application that web content
  /// from the specified origin wants to be displayed in a custom widget. After
  /// this call, web content will no longer be rendered in the `WebViewWidget`,
  /// but will instead be rendered in the custom widget. The application may
  /// explicitly exit fullscreen mode by invoking `onCustomWidgetHidden` in the
  /// [onShowCustomWidget] callback (ex. when the user presses the back
  /// button). However, this is generally not necessary as the web page will
  /// often show its own UI to close out of fullscreen. Regardless of how the
  /// WebView exits fullscreen mode, WebView will invoke [onHideCustomWidget],
  /// signaling for the application to remove the custom widget. If this value
  /// is `null` when passed to an `AndroidWebViewWidget`, a default handler
  /// will be set.
  ///
  /// The [onHideCustomWidget] notifies the host application that the custom
  /// widget must be hidden. After this call, web content will render in the
  /// original `WebViewWidget` again.
  Future<void> setCustomWidgetCallbacks({
    required OnShowCustomWidgetCallback? onShowCustomWidget,
    required OnHideCustomWidgetCallback? onHideCustomWidget,
  }) async {
    if (_exitCustomView != null && !_usingUnifiedFullscreen) {
      await exitFullscreen();
    }
    _onShowCustomWidgetCallback = onShowCustomWidget;
    _onHideCustomWidgetCallback = onHideCustomWidget;
  }

  /// Sets a callback that notifies the host application of any log messages
  /// written to the JavaScript console.
  @override
  Future<void> setOnConsoleMessage(
    void Function(JavaScriptConsoleMessage consoleMessage) onConsoleMessage,
  ) async {
    _onConsoleLogCallback = onConsoleMessage;

    return _webChromeClient.setSynchronousReturnValueForOnConsoleMessage(
      _onConsoleLogCallback != null,
    );
  }

  @override
  Future<String?> getUserAgent() => _webView.settings.getUserAgentString();

  @override
  Future<void> setOnJavaScriptAlertDialog(
    Future<void> Function(JavaScriptAlertDialogRequest request)
    onJavaScriptAlertDialog,
  ) async {
    _onJavaScriptAlert = onJavaScriptAlertDialog;
    return _webChromeClient.setSynchronousReturnValueForOnJsAlert(true);
  }

  @override
  Future<void> setOnJavaScriptConfirmDialog(
    Future<bool> Function(JavaScriptConfirmDialogRequest request)
    onJavaScriptConfirmDialog,
  ) async {
    _onJavaScriptConfirm = onJavaScriptConfirmDialog;
    return _webChromeClient.setSynchronousReturnValueForOnJsConfirm(true);
  }

  @override
  Future<void> setOnJavaScriptTextInputDialog(
    Future<String> Function(JavaScriptTextInputDialogRequest request)
    onJavaScriptTextInputDialog,
  ) async {
    _onJavaScriptPrompt = onJavaScriptTextInputDialog;
    return _webChromeClient.setSynchronousReturnValueForOnJsPrompt(true);
  }

  @override
  Future<void> setVerticalScrollBarEnabled(bool enabled) =>
      _webView.setVerticalScrollBarEnabled(enabled);

  @override
  Future<void> setHorizontalScrollBarEnabled(bool enabled) =>
      _webView.setHorizontalScrollBarEnabled(enabled);

  @override
  bool supportsSetScrollBarsEnabled() => true;

  @override
  Future<void> setOverScrollMode(WebViewOverScrollMode mode) {
    return switch (mode) {
      WebViewOverScrollMode.always => _webView.setOverScrollMode(
        android_webview.OverScrollMode.always,
      ),
      WebViewOverScrollMode.ifContentScrolls => _webView.setOverScrollMode(
        android_webview.OverScrollMode.ifContentScrolls,
      ),
      WebViewOverScrollMode.never => _webView.setOverScrollMode(
        android_webview.OverScrollMode.never,
      ),
      // This prevents future additions from causing a breaking change.
      // ignore: unreachable_switch_case
      _ => throw UnsupportedError('Android does not support $mode.'),
    };
  }

  /// Configures the WebView's behavior when handling mixed content.
  Future<void> setMixedContentMode(MixedContentMode mode) {
    final android_webview.MixedContentMode androidMode = switch (mode) {
      MixedContentMode.alwaysAllow =>
        android_webview.MixedContentMode.alwaysAllow,
      MixedContentMode.compatibilityMode =>
        android_webview.MixedContentMode.compatibilityMode,
      MixedContentMode.neverAllow =>
        android_webview.MixedContentMode.neverAllow,
    };
    return _webView.settings.setMixedContentMode(androidMode);
  }

  /// Checks if a WebView feature is supported on the current device.
  ///
  /// This method uses [android_webview.WebViewFeature.isFeatureSupported] to check
  /// if the specified WebView feature is available on the current device and WebView version.
  ///
  /// See [WebViewFeatureType] for available feature constants.
  Future<bool> isWebViewFeatureSupported(WebViewFeatureType featureType) {
    final String feature = switch (featureType) {
      WebViewFeatureType.paymentRequest =>
        WebViewFeatureConstants.paymentRequest,
      WebViewFeatureType.webAuthentication =>
        WebViewFeatureConstants.webAuthentication,
    };
    return android_webview.WebViewFeature.isFeatureSupported(feature);
  }

  /// Sets the Web Authentication support level for this WebView.
  ///
  /// This controls whether WebAuthn APIs, including passkeys, can be used by
  /// web content. WebAuthn is disabled by default. Check
  /// [isWebViewFeatureSupported] with [WebViewFeatureType.webAuthentication]
  /// before calling this method; AndroidX throws when the installed WebView
  /// does not support the feature.
  ///
  /// See https://developer.android.com/reference/androidx/webkit/WebSettingsCompat#setWebAuthenticationSupport.
  Future<void> setWebAuthenticationSupport(WebAuthenticationSupport support) {
    return android_webview.WebSettingsCompat.setWebAuthenticationSupport(
      _webView.settings,
      support.value,
    );
  }

  /// Sets whether the WebView should enable the Payment Request API.
  ///
  /// This method uses [android_webview.WebSettingsCompat.setPaymentRequestEnabled]
  /// to enable or disable the Payment Request API for the WebView.
  ///
  /// Before calling this method, you should check if the feature is supported using
  /// [isWebViewFeatureSupported] with [WebViewFeatureType.paymentRequest].
  ///
  /// This feature requires adding queries to the AndroidManifest.xml to allow WebView to query the device for the user's payment applications:
  /// See https://developer.android.com/reference/androidx/webkit/WebSettingsCompat#setPaymentRequestEnabled(android.webkit.WebSettings,boolean).
  Future<void> setPaymentRequestEnabled(bool enabled) {
    return android_webview.WebSettingsCompat.setPaymentRequestEnabled(
      _webView.settings,
      enabled,
    );
  }

  /// Sets the insets that the native View should prevent the web contents from
  /// receiving.
  Future<void> setInsetsForWebContentToIgnore(
    List<AndroidWebViewInsets> insets,
  ) async {
    return _webView.setInsetListenerToSetInsetsToZero(
      insets
          .map(
            (AndroidWebViewInsets inset) => switch (inset) {
              AndroidWebViewInsets.systemBars =>
                android_webview.WindowInsetsType.systemBars,
              AndroidWebViewInsets.displayCutout =>
                android_webview.WindowInsetsType.displayCutout,
              AndroidWebViewInsets.captionBar =>
                android_webview.WindowInsetsType.captionBar,
              AndroidWebViewInsets.ime => android_webview.WindowInsetsType.ime,
              AndroidWebViewInsets.mandatorySystemGestures =>
                android_webview.WindowInsetsType.mandatorySystemGestures,
              AndroidWebViewInsets.navigationBars =>
                android_webview.WindowInsetsType.navigationBars,
              AndroidWebViewInsets.statusBars =>
                android_webview.WindowInsetsType.statusBars,
              AndroidWebViewInsets.systemGestures =>
                android_webview.WindowInsetsType.systemGestures,
              AndroidWebViewInsets.tappableElement =>
                android_webview.WindowInsetsType.tappableElement,
            },
          )
          .toSet()
          .toList(),
    );
  }
}

/// Android implementation of [PlatformWebViewPermissionRequest].
class AndroidWebViewPermissionRequest extends PlatformWebViewPermissionRequest {
  const AndroidWebViewPermissionRequest._({
    required super.types,
    required android_webview.PermissionRequest request,
  }) : _request = request;

  final android_webview.PermissionRequest _request;

  @override
  Future<void> grant() {
    return _request.grant(
      types.map<String>((WebViewPermissionResourceType type) {
        switch (type) {
          case WebViewPermissionResourceType.camera:
            return PermissionRequestConstants.videoCapture;
          case WebViewPermissionResourceType.microphone:
            return PermissionRequestConstants.audioCapture;
          case AndroidWebViewPermissionResourceType.midiSysex:
            return PermissionRequestConstants.midiSysex;
          case AndroidWebViewPermissionResourceType.protectedMediaId:
            return PermissionRequestConstants.protectedMediaId;
        }

        throw UnsupportedError(
          'Resource of type `${type.name}` is not supported.',
        );
      }).toList(),
    );
  }

  @override
  Future<void> deny() {
    return _request.deny();
  }
}

/// Signature for the `setGeolocationPermissionsPromptCallbacks` callback responsible for request the Geolocation API.
typedef OnGeolocationPermissionsShowPrompt =
    Future<GeolocationPermissionsResponse> Function(
      GeolocationPermissionsRequestParams request,
    );

/// Signature for the `setGeolocationPermissionsPromptCallbacks` callback responsible for request the Geolocation API is cancel.
typedef OnGeolocationPermissionsHidePrompt = void Function();

/// Signature for the `setCustomWidgetCallbacks` callback responsible for showing the custom view.
typedef OnShowCustomWidgetCallback =
    void Function(Widget widget, void Function() onCustomWidgetHidden);

/// Signature for the `setCustomWidgetCallbacks` callback responsible for hiding the custom view.
typedef OnHideCustomWidgetCallback = void Function();

/// A request params used by the host application to set the Geolocation permission state for an origin.
@immutable
class GeolocationPermissionsRequestParams {
  /// [origin]: The origin for which permissions are set.
  const GeolocationPermissionsRequestParams({required this.origin});

  /// [origin]: The origin for which permissions are set.
  final String origin;
}

/// A response used by the host application to set the Geolocation permission state for an origin.
@immutable
class GeolocationPermissionsResponse {
  /// [allow]: Whether or not the origin should be allowed to use the Geolocation API.
  ///
  /// [retain]: Whether the permission should be retained beyond the lifetime of
  /// a page currently being displayed by a WebView.
  const GeolocationPermissionsResponse({
    required this.allow,
    required this.retain,
  });

  /// Whether or not the origin should be allowed to use the Geolocation API.
  final bool allow;

  /// Whether the permission should be retained beyond the lifetime of
  /// a page currently being displayed by a WebView.
  final bool retain;
}

/// Mode of how to select files for a file chooser.
enum FileSelectorMode {
  /// Open single file and requires that the file exists before allowing the
  /// user to pick it.
  open,

  /// Similar to [open] but allows multiple files to be selected.
  openMultiple,

  /// Allows picking a nonexistent file and saving it.
  save,
}

/// Mode for controlling mixed content handling.

/// See [AndroidWebViewController.setMixedContentMode].
enum MixedContentMode {
  /// The WebView will allow a secure origin to load content from any other
  /// origin, even if that origin is insecure.
  ///
  /// This is the least secure mode of operation, and where possible apps should
  /// not set this mode.
  alwaysAllow,

  /// The WebView will attempt to be compatible with the approach of a modern
  /// web browser with regard to mixed content.
  ///
  /// The types of content are allowed or blocked may change release to release
  /// of the underlying Android WebView, and are not explicitly defined. This
  /// mode is intended to be used by apps that are not in control of the content
  /// that they render but desire to operate in a reasonably secure environment.
  compatibilityMode,

  /// The WebView will not allow a secure origin to load content from an
  /// insecure origin.
  ///
  /// This is the preferred and most secure mode of operation, and apps are
  /// strongly advised to use this mode.
  ///
  /// This is the default mode.
  neverAllow,
}

/// WebView support library feature types used to query for support on the device.
///
/// See https://developer.android.com/reference/androidx/webkit/WebViewFeature#constants_1.
enum WebViewFeatureType {
  /// Feature for isFeatureSupported.
  ///
  /// This feature covers [WebSettingsCompat.setPaymentRequestEnabled].
  paymentRequest,

  /// Feature for [AndroidWebViewController.setWebAuthenticationSupport].
  webAuthentication,
}

/// The Web Authentication support available to web content on Android.
///
/// See [AndroidWebViewController.setWebAuthenticationSupport].
enum WebAuthenticationSupport {
  /// Disables WebAuthn requests. This is the AndroidX WebKit default.
  none(0),

  /// Allows WebAuthn for relying parties associated with the embedding app.
  ///
  /// The app and relying party must be associated through Digital Asset Links.
  forApp(1),

  /// Allows WebAuthn for any website.
  ///
  /// This is intended only for privileged browser apps that are approved by
  /// the credential provider to act for third-party relying parties. Ordinary
  /// applications should use [forApp].
  forBrowser(2);

  const WebAuthenticationSupport(this.value);

  /// The value expected by AndroidX WebKit.
  final int value;
}

/// Parameters received when the `WebView` should show a file selector.
@immutable
class FileSelectorParams {
  /// Constructs a [FileSelectorParams].
  const FileSelectorParams({
    required this.isCaptureEnabled,
    required this.acceptTypes,
    this.filenameHint,
    required this.mode,
  });

  factory FileSelectorParams._fromFileChooserParams(
    android_webview.FileChooserParams params,
  ) {
    final FileSelectorMode mode;
    switch (params.mode) {
      case android_webview.FileChooserMode.open:
        mode = FileSelectorMode.open;
      case android_webview.FileChooserMode.openMultiple:
        mode = FileSelectorMode.openMultiple;
      case android_webview.FileChooserMode.save:
        mode = FileSelectorMode.save;
      case android_webview.FileChooserMode.unknown:
        // A future Android WebView mode must not crash the file chooser flow.
        // Single-file open is the most restrictive compatible fallback.
        debugPrint(
          'webview_all_android: received an unknown file chooser mode; '
          'falling back to FileSelectorMode.open.',
        );
        mode = FileSelectorMode.open;
    }

    return FileSelectorParams(
      isCaptureEnabled: params.isCaptureEnabled,
      acceptTypes: params.acceptTypes.nonNulls.toList(),
      mode: mode,
      filenameHint: params.filenameHint,
    );
  }

  /// Preference for a live media captured value (e.g. Camera, Microphone).
  final bool isCaptureEnabled;

  /// A list of acceptable MIME types.
  final List<String> acceptTypes;

  /// The file name of a default selection if specified, or null.
  final String? filenameHint;

  /// Mode of how to select files for a file selector.
  final FileSelectorMode mode;
}

/// An implementation of [JavaScriptChannelParams] with the Android WebView API.
///
/// See [AndroidWebViewController.addJavaScriptChannel].
@immutable
class AndroidJavaScriptChannelParams extends JavaScriptChannelParams {
  /// Constructs a [AndroidJavaScriptChannelParams].
  AndroidJavaScriptChannelParams({
    required super.name,
    required super.onMessageReceived,
  }) : assert(name.isNotEmpty),
       _javaScriptChannel = android_webview.JavaScriptChannel(
         channelName: name,
         postMessage: withWeakReferenceTo(onMessageReceived, (
           WeakReference<void Function(JavaScriptMessage)> weakReference,
         ) {
           return (_, String message, String? sourceOrigin, bool? isMainFrame) {
             if (weakReference.target != null) {
               weakReference.target!(
                 JavaScriptMessage(
                   message: message,
                   sourceOrigin: sourceOrigin,
                   isMainFrame: isMainFrame,
                 ),
               );
             }
           };
         }),
       );

  /// Constructs a [AndroidJavaScriptChannelParams] using a
  /// [JavaScriptChannelParams].
  AndroidJavaScriptChannelParams.fromJavaScriptChannelParams(
    JavaScriptChannelParams params,
  ) : this(name: params.name, onMessageReceived: params.onMessageReceived);

  final android_webview.JavaScriptChannel _javaScriptChannel;
}

/// Object specifying creation parameters for creating a [AndroidWebViewWidget].
///
/// When adding additional fields make sure they can be null or have a default
/// value to avoid breaking changes. See [PlatformWebViewWidgetCreationParams] for
/// more information.
@immutable
class AndroidWebViewWidgetCreationParams
    extends PlatformWebViewWidgetCreationParams {
  /// Creates [AndroidWebWidgetCreationParams].
  const AndroidWebViewWidgetCreationParams({
    super.key,
    required super.controller,
    super.layoutDirection,
    super.gestureRecognizers,
    this.displayWithHybridComposition = false,
    @visibleForTesting
    this.platformViewsServiceProxy = const PlatformViewsServiceProxy(),
  });

  /// Constructs a [WebKitWebViewWidgetCreationParams] using a
  /// [PlatformWebViewWidgetCreationParams].
  AndroidWebViewWidgetCreationParams.fromPlatformWebViewWidgetCreationParams(
    PlatformWebViewWidgetCreationParams params, {
    bool displayWithHybridComposition = false,
    @visibleForTesting
    PlatformViewsServiceProxy platformViewsServiceProxy =
        const PlatformViewsServiceProxy(),
  }) : this(
         key: params.key,
         controller: params.controller,
         layoutDirection: params.layoutDirection,
         gestureRecognizers: params.gestureRecognizers,
         displayWithHybridComposition: displayWithHybridComposition,
         platformViewsServiceProxy: platformViewsServiceProxy,
       );

  /// Proxy that provides access to the platform views service.
  ///
  /// This service allows creating and controlling platform-specific views.
  @visibleForTesting
  final PlatformViewsServiceProxy platformViewsServiceProxy;

  /// Whether the [WebView] will be displayed using the Hybrid Composition
  /// PlatformView implementation.
  ///
  /// For most use cases, this flag should be set to false. Hybrid Composition
  /// can have performance costs but doesn't have the limitation of rendering to
  /// an Android SurfaceTexture. See
  /// * https://docs.flutter.dev/platform-integration/android/platform-views#performance
  /// * https://github.com/flutter/flutter/issues/104889
  /// * https://github.com/flutter/flutter/issues/116954
  ///
  /// Defaults to false.
  final bool displayWithHybridComposition;

  @override
  int get hashCode => Object.hash(
    controller,
    layoutDirection,
    displayWithHybridComposition,
    platformViewsServiceProxy,
  );

  @override
  bool operator ==(Object other) {
    return other is AndroidWebViewWidgetCreationParams &&
        controller == other.controller &&
        layoutDirection == other.layoutDirection &&
        displayWithHybridComposition == other.displayWithHybridComposition &&
        platformViewsServiceProxy == other.platformViewsServiceProxy;
  }
}

/// An implementation of [PlatformWebViewWidget] with the Android WebView API.
class AndroidWebViewWidget extends PlatformWebViewWidget {
  /// Constructs a [WebKitWebViewWidget].
  AndroidWebViewWidget(PlatformWebViewWidgetCreationParams params)
    : super.implementation(
        params is AndroidWebViewWidgetCreationParams
            ? params
            : AndroidWebViewWidgetCreationParams.fromPlatformWebViewWidgetCreationParams(
                params,
              ),
      );

  AndroidWebViewWidgetCreationParams get _androidParams =>
      params as AndroidWebViewWidgetCreationParams;

  @override
  Widget build(BuildContext context) {
    _trySetDefaultOnShowCustomWidgetCallbacks(context);
    return PlatformViewLink(
      // Setting a default key using `params` ensures the `PlatformViewLink`
      // recreates the PlatformView when changes are made.
      key:
          _androidParams.key ??
          ValueKey<AndroidWebViewWidgetCreationParams>(
            params as AndroidWebViewWidgetCreationParams,
          ),
      viewType: _androidWebViewPlatformViewType,
      surfaceFactory:
          (BuildContext context, PlatformViewController controller) {
            return AndroidViewSurface(
              controller: controller as AndroidViewController,
              gestureRecognizers: _androidParams.gestureRecognizers,
              hitTestBehavior: PlatformViewHitTestBehavior.opaque,
            );
          },
      onCreatePlatformView: (PlatformViewCreationParams params) {
        return _initAndroidView(
            params,
            displayWithHybridComposition:
                _androidParams.displayWithHybridComposition,
            platformViewsServiceProxy: _androidParams.platformViewsServiceProxy,
            view: (_androidParams.controller as AndroidWebViewController)
                ._webView,
            layoutDirection: _androidParams.layoutDirection,
          )
          ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
          ..create();
      },
    );
  }

  // Attempt to handle custom views with a default implementation if it has not
  // been set.
  void _trySetDefaultOnShowCustomWidgetCallbacks(BuildContext context) {
    final controller = _androidParams.controller as AndroidWebViewController;
    controller._fullscreenBuildContext = WeakReference(context);

    if (controller._onShowCustomWidgetCallback == null) {
      Route<void>? fullscreenRoute;
      NavigatorState? fullscreenNavigator;
      final owner = WeakReference(controller);
      controller.setCustomWidgetCallbacks(
        onShowCustomWidget:
            (Widget widget, OnHideCustomWidgetCallback callback) {
              final currentContext =
                  owner.target?._fullscreenBuildContext?.target;
              if (currentContext == null || !currentContext.mounted) {
                callback();
                return;
              }
              final navigator = Navigator.of(currentContext);
              final route = MaterialPageRoute<void>(
                builder: (BuildContext context) => widget,
                fullscreenDialog: true,
              );
              fullscreenRoute = route;
              fullscreenNavigator = navigator;
              unawaited(navigator.push(route).whenComplete(callback));
            },
        onHideCustomWidget: () {
          final route = fullscreenRoute;
          final navigator = fullscreenNavigator;
          fullscreenRoute = null;
          fullscreenNavigator = null;
          if (route != null && route.isActive && navigator?.mounted == true) {
            navigator!.removeRoute(route);
          }
        },
      );
    }
  }
}

/// Represents a Flutter implementation of the Android [View](https://developer.android.com/reference/android/view/View)
/// that is created by the host platform when web content needs to be displayed
/// in fullscreen mode.
///
/// The [AndroidCustomViewWidget] cannot be manually instantiated and is
/// provided to the host application through the callbacks specified using the
/// [AndroidWebViewController.setCustomWidgetCallbacks] method.
///
/// The [AndroidCustomViewWidget] is initialized internally and should only be
/// exposed as a [Widget] externally. The type [AndroidCustomViewWidget] is
/// visible for testing purposes only and should never be called externally.
@visibleForTesting
class AndroidCustomViewWidget extends StatelessWidget {
  /// Creates a [AndroidCustomViewWidget].
  ///
  /// The [AndroidCustomViewWidget] should only be instantiated internally.
  /// This constructor is visible for testing purposes only and should
  /// never be called externally.
  @visibleForTesting
  const AndroidCustomViewWidget.private({
    super.key,
    required this.controller,
    required this.customView,
    @visibleForTesting
    this.platformViewsServiceProxy = const PlatformViewsServiceProxy(),
  });

  /// The reference to the Android native view that should be shown.
  final android_webview.View customView;

  /// The [PlatformWebViewController] that allows controlling the native web
  /// view.
  final PlatformWebViewController controller;

  /// Proxy that provides access to the platform views service.
  ///
  /// This service allows creating and controlling platform-specific views.
  @visibleForTesting
  final PlatformViewsServiceProxy platformViewsServiceProxy;

  @override
  Widget build(BuildContext context) {
    return PlatformViewLink(
      key: key,
      viewType: _androidWebViewPlatformViewType,
      surfaceFactory:
          (BuildContext context, PlatformViewController controller) {
            return AndroidViewSurface(
              controller: controller as AndroidViewController,
              hitTestBehavior: PlatformViewHitTestBehavior.opaque,
              gestureRecognizers:
                  const <Factory<OneSequenceGestureRecognizer>>{},
            );
          },
      onCreatePlatformView: (PlatformViewCreationParams params) {
        return _initAndroidView(
            params,
            displayWithHybridComposition: false,
            platformViewsServiceProxy: platformViewsServiceProxy,
            view: customView,
          )
          ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
          ..create();
      },
    );
  }
}

AndroidViewController _initAndroidView(
  PlatformViewCreationParams params, {
  required bool displayWithHybridComposition,
  required PlatformViewsServiceProxy platformViewsServiceProxy,
  required android_webview.View view,
  TextDirection layoutDirection = TextDirection.ltr,
}) {
  final int identifier = android_webview.PigeonInstanceManager.instance
      .getIdentifier(view)!;

  if (displayWithHybridComposition) {
    return platformViewsServiceProxy.initExpensiveAndroidView(
      id: params.id,
      viewType: _androidWebViewPlatformViewType,
      layoutDirection: layoutDirection,
      creationParams: identifier,
      creationParamsCodec: const StandardMessageCodec(),
      onFocus: () => params.onFocusChanged(true),
    );
  } else {
    return platformViewsServiceProxy.initSurfaceAndroidView(
      id: params.id,
      viewType: _androidWebViewPlatformViewType,
      layoutDirection: layoutDirection,
      creationParams: identifier,
      creationParamsCodec: const StandardMessageCodec(),
      onFocus: () => params.onFocusChanged(true),
    );
  }
}

/// Signature for the `loadRequest` callback responsible for loading the [url]
/// after a navigation request has been approved.
typedef LoadRequestCallback = Future<void> Function(LoadRequestParams params);

/// Error returned in `WebView.onWebResourceError` when a web resource loading error has occurred.
@immutable
class AndroidWebResourceError extends WebResourceError {
  /// Creates a new [AndroidWebResourceError].
  AndroidWebResourceError._({
    required super.errorCode,
    required super.description,
    super.isForMainFrame,
    super.url,
  }) : // This deprecated alias is kept for source compatibility.
       // ignore: deprecated_member_use_from_same_package
       failingUrl = url,
       super(errorType: _errorCodeToErrorType(errorCode));

  /// Gets the URL for which the failing resource request was made.
  @Deprecated('Please use `url`.')
  final String? failingUrl;

  static WebResourceErrorType? _errorCodeToErrorType(int errorCode) {
    switch (errorCode) {
      case WebViewClientConstants.errorAuthentication:
        return WebResourceErrorType.authentication;
      case WebViewClientConstants.errorBadUrl:
        return WebResourceErrorType.badUrl;
      case WebViewClientConstants.errorConnect:
        return WebResourceErrorType.connect;
      case WebViewClientConstants.errorFailedSslHandshake:
        return WebResourceErrorType.failedSslHandshake;
      case WebViewClientConstants.errorFile:
        return WebResourceErrorType.file;
      case WebViewClientConstants.errorFileNotFound:
        return WebResourceErrorType.fileNotFound;
      case WebViewClientConstants.errorHostLookup:
        return WebResourceErrorType.hostLookup;
      case WebViewClientConstants.errorIO:
        return WebResourceErrorType.io;
      case WebViewClientConstants.errorProxyAuthentication:
        return WebResourceErrorType.proxyAuthentication;
      case WebViewClientConstants.errorRedirectLoop:
        return WebResourceErrorType.redirectLoop;
      case WebViewClientConstants.errorTimeout:
        return WebResourceErrorType.timeout;
      case WebViewClientConstants.errorTooManyRequests:
        return WebResourceErrorType.tooManyRequests;
      case WebViewClientConstants.errorUnknown:
        return WebResourceErrorType.unknown;
      case WebViewClientConstants.errorUnsafeResource:
        return WebResourceErrorType.unsafeResource;
      case WebViewClientConstants.errorUnsupportedAuthScheme:
        return WebResourceErrorType.unsupportedAuthScheme;
      case WebViewClientConstants.errorUnsupportedScheme:
        return WebResourceErrorType.unsupportedScheme;
    }

    throw ArgumentError(
      'Could not find a WebResourceErrorType for errorCode: $errorCode',
    );
  }
}

/// Object specifying creation parameters for creating a [AndroidNavigationDelegate].
///
/// When adding additional fields make sure they can be null or have a default
/// value to avoid breaking changes. See [PlatformNavigationDelegateCreationParams] for
/// more information.
@immutable
class AndroidNavigationDelegateCreationParams
    extends PlatformNavigationDelegateCreationParams {
  /// Creates a new [AndroidNavigationDelegateCreationParams] instance.
  const AndroidNavigationDelegateCreationParams._() : super();

  /// Creates a [AndroidNavigationDelegateCreationParams] instance based on [PlatformNavigationDelegateCreationParams].
  factory AndroidNavigationDelegateCreationParams.fromPlatformNavigationDelegateCreationParams(
    // Recommended placeholder to prevent being broken by platform interface.
    // ignore: avoid_unused_constructor_parameters
    PlatformNavigationDelegateCreationParams params,
  ) {
    return const AndroidNavigationDelegateCreationParams._();
  }
}

/// Android details of the change to a web view's url.
class AndroidUrlChange extends UrlChange {
  /// Constructs an [AndroidUrlChange].
  const AndroidUrlChange({required super.url, required this.isReload});

  /// Whether the url is being reloaded.
  final bool isReload;
}

/// A place to register callback methods responsible to handle navigation events
/// triggered by the [android_webview.WebView].
class AndroidNavigationDelegate extends PlatformNavigationDelegate {
  /// Creates a new [AndroidNavigationDelegate].
  AndroidNavigationDelegate(PlatformNavigationDelegateCreationParams params)
    : super.implementation(
        params is AndroidNavigationDelegateCreationParams
            ? params
            : AndroidNavigationDelegateCreationParams.fromPlatformNavigationDelegateCreationParams(
                params,
              ),
      ) {
    final weakThis = WeakReference<AndroidNavigationDelegate>(this);

    _webViewClient = android_webview.WebViewClient(
      onPageFinished: (_, android_webview.WebView webView, String url) {
        final PageEventCallback? callback = weakThis.target?._onPageFinished;
        if (callback != null) {
          callback(url);
        }
      },
      onPageStarted: (_, android_webview.WebView webView, String url) {
        final loadRequest = weakThis.target?._onLoadRequest;
        if (loadRequest != null) {
          _invalidateAndroidNavigationPolicy(loadRequest);
        }
        final AndroidNavigationDelegate? delegate = weakThis.target;
        if (delegate != null) {
          for (final VoidCallback callback in List<VoidCallback>.of(
            _androidNavigationStartCallbacks[delegate] ??
                const <VoidCallback>{},
          )) {
            callback();
          }
        }
        final PageEventCallback? callback = weakThis.target?._onPageStarted;
        if (callback != null) {
          callback(url);
        }
      },
      onReceivedHttpError:
          (
            _,
            android_webview.WebView webView,
            android_webview.WebResourceRequest request,
            android_webview.WebResourceResponse response,
          ) {
            if (weakThis.target?._onHttpError != null) {
              weakThis.target!._onHttpError!(
                HttpResponseError(
                  request: WebResourceRequest(uri: Uri.parse(request.url)),
                  response: WebResourceResponse(
                    uri: null,
                    statusCode: response.statusCode,
                  ),
                ),
              );
            }
          },
      onReceivedRequestError:
          (
            _,
            android_webview.WebView webView,
            android_webview.WebResourceRequest request,
            android_webview.WebResourceError error,
          ) {
            final WebResourceErrorCallback? callback =
                weakThis.target?._onWebResourceError;
            if (callback != null) {
              callback(
                AndroidWebResourceError._(
                  errorCode: error.errorCode,
                  description: error.description,
                  url: request.url,
                  isForMainFrame: request.isForMainFrame,
                ),
              );
            }
          },
      onReceivedRequestErrorCompat:
          (
            _,
            android_webview.WebView webView,
            android_webview.WebResourceRequest request,
            android_webview.WebResourceErrorCompat error,
          ) {
            final WebResourceErrorCallback? callback =
                weakThis.target?._onWebResourceError;
            if (callback != null) {
              callback(
                AndroidWebResourceError._(
                  errorCode: error.errorCode,
                  description: error.description,
                  url: request.url,
                  isForMainFrame: request.isForMainFrame,
                ),
              );
            }
          },
      requestLoading:
          (
            _,
            android_webview.WebView webView,
            android_webview.WebResourceRequest request,
          ) {
            weakThis.target?._handleNavigation(
              request.url,
              headers:
                  request.requestHeaders?.map<String, String>((
                    String? key,
                    String? value,
                  ) {
                    return MapEntry<String, String>(key!, value!);
                  }) ??
                  <String, String>{},
              isForMainFrame: request.isForMainFrame,
            );
          },
      urlLoading: (_, android_webview.WebView webView, String url) {
        weakThis.target?._handleNavigation(url, isForMainFrame: true);
      },
      doUpdateVisitedHistory:
          (_, android_webview.WebView webView, String url, bool isReload) {
            final UrlChangeCallback? callback = weakThis.target?._onUrlChange;
            if (callback != null) {
              callback(AndroidUrlChange(url: url, isReload: isReload));
            }
          },
      onReceivedHttpAuthRequest:
          (
            _,
            android_webview.WebView webView,
            android_webview.HttpAuthHandler httpAuthHandler,
            String host,
            String realm,
          ) {
            final void Function(HttpAuthRequest)? callback =
                weakThis.target?._onHttpAuthRequest;
            if (callback != null) {
              callback(
                HttpAuthRequest(
                  onProceed: (WebViewCredential credential) {
                    httpAuthHandler.proceed(
                      credential.user,
                      credential.password,
                    );
                  },
                  onCancel: () {
                    httpAuthHandler.cancel();
                  },
                  host: host,
                  realm: realm,
                ),
              );
            } else {
              httpAuthHandler.cancel();
            }
          },
      onFormResubmission:
          (_, __, android_webview.AndroidMessage dontResend, ___) {
            dontResend.sendToTarget();
          },
      onReceivedClientCertRequest:
          (_, __, android_webview.ClientCertRequest request) {
            request.cancel();
          },
      onReceivedSslError:
          (
            _,
            __,
            android_webview.SslErrorHandler handler,
            android_webview.SslError error,
          ) async {
            final void Function(PlatformSslAuthError)? callback =
                weakThis.target?._onSslAuthError;

            if (callback != null) {
              final AndroidSslAuthError authError =
                  await AndroidSslAuthError.fromNativeCallback(
                    error: error,
                    handler: handler,
                  );

              callback(authError);
            } else {
              await handler.cancel();
            }
          },
    );

    _downloadListener = android_webview.DownloadListener(
      onDownloadStart:
          (
            _,
            String url,
            String userAgent,
            String contentDisposition,
            String mimetype,
            int contentLength,
          ) {
            if (weakThis.target != null) {
              weakThis.target?._handleNavigation(url, isForMainFrame: true);
            }
          },
    );
  }

  late final android_webview.WebChromeClient _webChromeClient =
      android_webview.WebChromeClient(
        onJsConfirm: (_, __, ___, ____) async => false,
        onShowFileChooser: (_, __, ___) async => <String>[],
      );

  /// Gets the native [android_webview.WebChromeClient] that is bridged by this [AndroidNavigationDelegate].
  ///
  /// Used by the [AndroidWebViewController] to set the `android_webview.WebView.setWebChromeClient`.
  @Deprecated(
    'This value is not used by `AndroidWebViewController` and has no effect on the `WebView`.',
  )
  android_webview.WebChromeClient get androidWebChromeClient =>
      _webChromeClient;

  late final android_webview.WebViewClient _webViewClient;

  /// Gets the native [android_webview.WebViewClient] that is bridged by this [AndroidNavigationDelegate].
  ///
  /// Used by the [AndroidWebViewController] to set the `android_webview.WebView.setWebViewClient`.
  android_webview.WebViewClient get androidWebViewClient => _webViewClient;

  late final android_webview.DownloadListener _downloadListener;

  /// Gets the native [android_webview.DownloadListener] that is bridged by this [AndroidNavigationDelegate].
  ///
  /// Used by the [AndroidWebViewController] to set the `android_webview.WebView.setDownloadListener`.
  android_webview.DownloadListener get androidDownloadListener =>
      _downloadListener;

  PageEventCallback? _onPageFinished;
  PageEventCallback? _onPageStarted;
  HttpResponseErrorCallback? _onHttpError;
  ProgressCallback? _onProgress;
  WebResourceErrorCallback? _onWebResourceError;
  NavigationRequestCallback? _onNavigationRequest;
  LoadRequestCallback? _onLoadRequest;
  UrlChangeCallback? _onUrlChange;
  TitleChangeCallback? _onTitleChange;
  HttpAuthRequestCallback? _onHttpAuthRequest;
  SslAuthErrorCallback? _onSslAuthError;

  void _handleNavigation(
    String url, {
    required bool isForMainFrame,
    Map<String, String> headers = const <String, String>{},
  }) {
    final LoadRequestCallback? onLoadRequest = _onLoadRequest;
    final NavigationRequestCallback? onNavigationRequest = _onNavigationRequest;

    // The client is only allowed to stop navigations that target the main frame because
    // overridden URLs are passed to `loadUrl` and `loadUrl` cannot load a subframe.
    if (!isForMainFrame ||
        onNavigationRequest == null ||
        onLoadRequest == null) {
      return;
    }

    final policyEpoch =
        (_androidNavigationPolicyEpoch[onLoadRequest] ?? 0) +
        (isForMainFrame ? 1 : 0);
    if (isForMainFrame) {
      _androidNavigationPolicyEpoch[onLoadRequest] = policyEpoch;
    }
    FutureOr<NavigationDecision> returnValue;
    try {
      returnValue = onNavigationRequest(
        NavigationRequest(url: url, isMainFrame: isForMainFrame),
      );
    } catch (error) {
      _reportAndroidCallbackError('navigation request callback', error);
      return;
    }

    void handleDecision(NavigationDecision decision) {
      if (policyEpoch != (_androidNavigationPolicyEpoch[onLoadRequest] ?? 0)) {
        return;
      }
      if (decision == NavigationDecision.navigate) {
        _runAndroidAsyncCallbackSafely(
          'approved navigation load',
          () => onLoadRequest(
            LoadRequestParams(uri: Uri.parse(url), headers: headers),
          ),
        );
      }
    }

    if (returnValue is NavigationDecision) {
      handleDecision(returnValue);
    } else {
      unawaited(
        returnValue.then<void>(
          handleDecision,
          onError: (Object error, StackTrace stackTrace) {
            _reportAndroidCallbackError('navigation request callback', error);
          },
        ),
      );
    }
  }

  /// Invoked when loading the url after a navigation request is approved.
  Future<void> setOnLoadRequest(LoadRequestCallback onLoadRequest) async {
    _onLoadRequest = onLoadRequest;
  }

  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback onNavigationRequest,
  ) async {
    _onNavigationRequest = onNavigationRequest;
    return _webViewClient.setSynchronousReturnValueForShouldOverrideUrlLoading(
      true,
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
