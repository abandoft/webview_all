import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter/gestures.dart';
// Keep the rendering recovery button available on Flutter 3.35.
// ignore: deprecated_member_use
import 'package:flutter/material.dart'
    show FilledButton, Material, MaterialType;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'windows_cursor.dart';
import 'windows_webview_cookie.dart';
import 'windows_webview_types.dart';
import 'windows_webview_api.g.dart';
import 'windows_webview_constants.dart';

String _singleLineNativeLogValue(Object value) {
  return value.toString().replaceAll(RegExp(r'[\r\n]+'), ' ');
}

class HistoryChanged {
  final bool canGoBack;
  final bool canGoForward;
  const HistoryChanged(this.canGoBack, this.canGoForward);
}

class WebviewDownloadEvent {
  final WebviewDownloadEventKind kind;
  final String url;
  final String resultFilePath;
  final int bytesReceived;
  final int totalBytesToReceive;
  final String id;
  final String? errorCode;
  final String? description;
  final bool managed;
  const WebviewDownloadEvent(
    this.kind,
    this.url,
    this.resultFilePath,
    this.bytesReceived,
    this.totalBytesToReceive, {
    this.id = '',
    this.errorCode,
    this.description,
    this.managed = false,
  });
}

class WebviewHttpResponseError {
  final String url;
  final String? method;
  final Map<String, String> requestHeaders;
  final int statusCode;
  final Map<String, String> responseHeaders;
  final String? reasonPhrase;

  const WebviewHttpResponseError(
    this.url,
    this.statusCode, {
    this.method,
    this.requestHeaders = const <String, String>{},
    this.responseHeaders = const <String, String>{},
    this.reasonPhrase,
  });
}

Map<String, String> _stringMapFromEvent(Object? value) {
  final Map<String, String> result = <String, String>{};
  if (value case final Map<dynamic, dynamic> rawHeaders) {
    for (final MapEntry<dynamic, dynamic> header in rawHeaders.entries) {
      result['${header.key}'] = '${header.value}';
    }
  }
  return result;
}

typedef PermissionRequestedDelegate =
    FutureOr<WebviewPermissionDecision> Function(
      String url,
      WebviewPermissionKind permissionKind,
      bool isUserInitiated,
    );

typedef NavigationRequestedDelegate =
    FutureOr<bool> Function(
      String url,
      bool isUserInitiated,
      bool isRedirected,
    );

typedef DownloadRequestedDelegate =
    Future<Map<String, Object?>> Function(Map<dynamic, dynamic> request);

typedef JavaScriptDialogRequestedDelegate =
    FutureOr<Map<String, Object?>?> Function(
      String dialogType,
      String url,
      String message,
      String? defaultText,
    );

typedef HttpAuthRequestedDelegate =
    FutureOr<Map<String, Object?>?> Function(String url, String challenge);

typedef SslAuthErrorRequestedDelegate =
    FutureOr<Map<String, Object?>?> Function(String url, int errorStatus);

typedef ScriptID = String;

/// Attempts to translate a button constant such as [kPrimaryMouseButton]
/// to a [PointerButton]
PointerButton getButton(int value) {
  switch (value) {
    case kPrimaryMouseButton:
      return PointerButton.primary;
    case kSecondaryMouseButton:
      return PointerButton.secondary;
    case kTertiaryButton:
      return PointerButton.tertiary;
    default:
      return PointerButton.none;
  }
}

final WindowsWebViewHostApi _hostApi = WindowsWebViewHostApi();

enum _FocusEvent { gained, lost, next, previous }

// Matches COREWEBVIEW2_MOVE_FOCUS_REASON.
enum _FocusReason { programmatic, next, previous }

class WebviewValue {
  const WebviewValue({required this.isInitialized});

  final bool isInitialized;

  WebviewValue copyWith({bool? isInitialized}) {
    return WebviewValue(isInitialized: isInitialized ?? this.isInitialized);
  }

  WebviewValue.uninitialized() : this(isInitialized: false);
}

/// Controls a WebView and provides streams for various change events.
class WebviewController extends ValueNotifier<WebviewValue> {
  /// Explicitly initializes the underlying WebView environment
  /// using  an optional [browserExePath], an optional [userDataPath]
  /// and optional Chromium command line arguments [additionalArguments].
  ///
  /// The environment is shared between WebviewController instances attached to
  /// the same Flutter engine and can be initialized only once. Initialization
  /// must take place before any WebviewController is created/initialized.
  ///
  /// Throws [PlatformException] if the environment was initialized before.
  static Future<void> initializeEnvironment({
    String? userDataPath,
    String? browserExePath,
    String? additionalArguments,
    List<String>? customSchemes,
    List<String>? secureCustomSchemes,
  }) async {
    return _hostApi.initializeEnvironment(
      WindowsEnvironmentOptions(
        userDataPath: userDataPath,
        browserExePath: browserExePath,
        additionalArguments: additionalArguments,
        customSchemes: customSchemes,
        secureCustomSchemes: secureCustomSchemes,
      ),
    );
  }

  /// Initializes the shared environment or validates an existing one.
  ///
  /// With all options null, inherits an active environment or waits for pending
  /// initialization. If neither exists, initializes the platform defaults.
  ///
  /// Any non-null option, including an empty string, requests a complete
  /// configuration, resolving omitted or empty values to platform defaults.
  /// Equivalent configurations succeed; conflicts fail without replacing the
  /// environment. Waiters receive the same initialization failure if it fails.
  static Future<void> ensureEnvironment({
    String? userDataPath,
    String? browserExePath,
    String? additionalArguments,
    List<String>? customSchemes,
    List<String>? secureCustomSchemes,
  }) async {
    return _hostApi.ensureEnvironment(
      WindowsEnvironmentOptions(
        userDataPath: userDataPath,
        browserExePath: browserExePath,
        additionalArguments: additionalArguments,
        customSchemes: customSchemes,
        secureCustomSchemes: secureCustomSchemes,
      ),
    );
  }

  /// Get the browser version info including channel name if it is not the
  /// WebView2 Runtime.
  /// Returns [null] if the webview2 runtime is not installed.
  static Future<String?> getWebViewVersion() async {
    return _hostApi.getWebViewVersion();
  }

  /// Opens Microsoft's WebView2 Runtime download page in the default browser.
  static Future<void> openWebView2DownloadPage() {
    return _hostApi.openWebView2DownloadPage();
  }

  static Future<bool> clearAllWebsiteDataForEnvironment() {
    return _hostApi.clearAllWebsiteDataForEnvironment();
  }

  Future<void>? _initializationFuture;
  Future<void>? _disposeFuture;
  int _textureId = 0;
  bool _isDisposed = false;
  bool _nativeWebViewCreated = false;
  bool _methodCallHandlerRegistered = false;
  bool _streamsClosed = false;
  final _focusEvents = StreamController<_FocusEvent>.broadcast();
  int _surfaceAttachmentCount = 0;
  int _surfaceAttachmentGeneration = 0;
  final ValueNotifier<Object?> _renderingError = ValueNotifier<Object?>(null);

  Future<void> get ready =>
      _initializationFuture ??
      Future<void>.error(
        StateError('The Windows WebView has not been initialized.'),
      );

  PermissionRequestedDelegate? _permissionRequested;
  NavigationRequestedDelegate? _navigationRequested;
  JavaScriptDialogRequestedDelegate? _javaScriptDialogRequested;
  HttpAuthRequestedDelegate? _httpAuthRequested;
  SslAuthErrorRequestedDelegate? _sslAuthErrorRequested;
  DownloadRequestedDelegate? _downloadRequested;
  int _downloadDelegateGeneration = 0;

  Future<void> configureResources(
    String channel,
    String host,
    bool enabled, {
    int requestTimeoutMillis = 30000,
  }) async {
    if (_isDisposed) throw StateError('The Windows WebView was disposed.');
    await ready;
    await _methodChannel
        .invokeMethod<void>('configureResources', <String, Object?>{
          'channel': channel,
          'host': host,
          'enabled': enabled,
          'requestTimeoutMillis': requestTimeoutMillis,
        });
  }

  Future<void> setDownloadRequestedDelegate(
    DownloadRequestedDelegate? delegate,
  ) async {
    if (_isDisposed) throw StateError('The Windows WebView is disposed.');
    final previous = _downloadRequested;
    final generation = ++_downloadDelegateGeneration;
    _downloadRequested = delegate;
    try {
      await ready;
      await _methodChannel.invokeMethod<void>(
        'setDownloadDelegateEnabled',
        delegate != null,
      );
    } catch (_) {
      if (!_isDisposed && generation == _downloadDelegateGeneration) {
        _downloadRequested = previous;
      }
      rethrow;
    }
  }

  void setPermissionRequestedDelegate(
    PermissionRequestedDelegate? permissionRequested,
  ) {
    _permissionRequested = permissionRequested;
  }

  void setNavigationRequestedDelegate(
    NavigationRequestedDelegate? navigationRequested,
  ) {
    _navigationRequested = navigationRequested;
  }

  void setJavaScriptDialogRequestedDelegate(
    JavaScriptDialogRequestedDelegate? javaScriptDialogRequested,
  ) {
    _javaScriptDialogRequested = javaScriptDialogRequested;
  }

  void setHttpAuthRequestedDelegate(
    HttpAuthRequestedDelegate? httpAuthRequested,
  ) {
    _httpAuthRequested = httpAuthRequested;
  }

  void setSslAuthErrorRequestedDelegate(
    SslAuthErrorRequestedDelegate? sslAuthErrorRequested,
  ) {
    _sslAuthErrorRequested = sslAuthErrorRequested;
  }

  late MethodChannel _methodChannel;
  static const _browserChannel = MethodChannel(
    'com.abandoft.webview_all_windows/browser',
  );
  Future<bool> attachNewWindow(
    String requestId,
    WebviewController? child,
  ) async {
    if (_isDisposed) return false;
    if (child != null) await child.ready;
    return await _browserChannel.invokeMethod<bool>('attachNewWindow', {
          'parentId': _textureId,
          'childId': child?._textureId,
          'requestId': requestId,
        }) ??
        false;
  }

  Future<bool> supportsNewWindows() async {
    await ready;
    return await _methodChannel.invokeMethod<bool>('supportsNewWindows') ??
        false;
  }

  Future<void> setNewWindowDelegateEnabled(bool enabled) async {
    await ready;
    await _methodChannel.invokeMethod<void>(
      'setNewWindowDelegateEnabled',
      enabled,
    );
  }

  final newWindowRequests = StreamController<Map<Object?, Object?>>.broadcast();
  final windowCloseRequests = StreamController<void>.broadcast();

  static const MethodChannel _dataChannel = MethodChannel(
    'com.abandoft.webview_all_windows/data',
  );

  static Future<bool> clearWebsiteDataForEnvironment(int kinds) async =>
      await _dataChannel.invokeMethod<bool>('clearWebsiteData', kinds) ?? false;

  Future<bool> clearWebsiteData(int kinds) async {
    await ready;
    if (_isDisposed) return false;
    return await _methodChannel.invokeMethod<bool>('clearWebsiteData', kinds) ??
        false;
  }

  Future<bool> supportsPdf() async {
    await ready;
    return await _methodChannel.invokeMethod<bool>('supportsPdf') ?? false;
  }

  Future<bool> clearNavigationHistory() async {
    await ready;
    if (_isDisposed) return false;
    return await _methodChannel.invokeMethod<bool>('clearNavigationHistory') ??
        false;
  }

  Future<bool?> browserFlag(String method, [bool? value]) async {
    await ready;
    if (_isDisposed) return false;
    return _methodChannel.invokeMethod<bool>(method, value);
  }

  Future<Uint8List?> captureArchive() async {
    await ready;
    if (_isDisposed) return null;
    final raw = await _methodChannel.invokeMethod<String>('createArchive');
    if (raw == null) return null;
    final decoded = jsonDecode(raw) as Map;
    final data = decoded['data'];
    if (data is! String || data.isEmpty) return null;
    final bytes = Uint8List.fromList(utf8.encode(data));
    if (bytes.length > 64 * 1024 * 1024) {
      throw StateError('The archive exceeds the output limit.');
    }
    return bytes;
  }

  Future<String?> originDataOperation(String method, String parameters) async {
    await ready;
    if (_isDisposed) return null;
    return _methodChannel.invokeMethod<String>(method, parameters);
  }

  Future<Object?> invokeBrowserOperation(
    String method,
    Map<String, Object?> arguments,
  ) async {
    await ready;
    if (_isDisposed) return null;
    return _methodChannel.invokeMethod<Object?>(method, arguments);
  }

  Future<Uint8List?> captureFullDocument() async {
    await ready;
    if (_isDisposed) return null;
    final metricsJson = await _methodChannel.invokeMethod<String>(
      'captureLayoutMetrics',
    );
    if (metricsJson == null || _isDisposed) return null;
    final metrics = jsonDecode(metricsJson) as Map<String, Object?>;
    final size = metrics['cssContentSize'] as Map<String, Object?>?;
    if (size == null) {
      throw StateError('The Runtime cannot report CSS document bounds.');
    }
    final width = (size['width'] as num).toDouble().ceilToDouble();
    final height = (size['height'] as num).toDouble().ceilToDouble();
    if (!width.isFinite ||
        !height.isFinite ||
        width <= 0 ||
        height <= 0 ||
        width * height > 16 * 1024 * 1024) {
      throw StateError(
        'The document exceeds the 16 Mi pixel screenshot limit.',
      );
    }
    final result = await _methodChannel.invokeMethod<String>(
      'captureFullDocument',
      {'width': width, 'height': height},
    );
    if (result == null || _isDisposed) return null;
    final data =
        (jsonDecode(result) as Map<String, Object?>)['data'] as String?;
    if (data == null || data.length > 90 * 1024 * 1024) {
      throw StateError('The native screenshot exceeds the output limit.');
    }
    final bytes = base64Decode(data);
    if (bytes.length > 64 * 1024 * 1024) {
      throw StateError(
        'The native screenshot exceeds the 64 MiB output limit.',
      );
    }
    return bytes;
  }

  Future<Uint8List?> capturePage({
    required bool pdf,
    Map<String, Object?>? options,
  }) async {
    await ready;
    if (_isDisposed) return null;
    return _methodChannel.invokeMethod<Uint8List>(
      pdf ? 'createPdf' : 'takeScreenshot',
      options,
    );
  }

  Future<bool> supportsFind() async {
    await ready;
    return await _methodChannel.invokeMethod<bool>('supportsFind') ?? false;
  }

  Future<Map<String, Object?>> getNavigationHistoryData() async {
    await ready;
    final data = await _methodChannel.invokeMethod<String>(
      'getNavigationHistory',
    );
    return Map<String, Object?>.from(jsonDecode(data!) as Map);
  }

  Future<bool> navigateToHistoryEntry(int id) async {
    await ready;
    return await _methodChannel.invokeMethod<bool>(
          'navigateToHistoryEntry',
          id,
        ) ??
        false;
  }

  Future<Map<Object?, Object?>?> findText(
    String text,
    bool forward,
    bool caseSensitive,
  ) async {
    await ready;
    return _methodChannel.invokeMapMethod<Object?, Object?>('findText', {
      'text': text,
      'forward': forward,
      'caseSensitive': caseSensitive,
    });
  }

  Future<void> clearFindMatches() async {
    await ready;
    await _methodChannel.invokeMethod<void>('clearFindMatches');
  }

  late EventChannel _eventChannel;
  StreamSubscription? _eventStreamSubscription;

  final StreamController<String> _urlStreamController =
      StreamController<String>();

  /// A stream reflecting the current URL.
  Stream<String> get url => _urlStreamController.stream;

  final StreamController<LoadingState> _loadingStateStreamController =
      StreamController<LoadingState>.broadcast();

  final StreamController<WebviewDownloadEvent> _downloadEventStreamController =
      StreamController<WebviewDownloadEvent>.broadcast();

  final StreamController<WebErrorStatus> _onLoadErrorStreamController =
      StreamController<WebErrorStatus>();

  final StreamController<WebviewHttpResponseError>
  _httpResponseErrorStreamController =
      StreamController<WebviewHttpResponseError>();

  /// A stream reflecting the current loading state.
  Stream<LoadingState> get loadingState => _loadingStateStreamController.stream;

  Stream<WebviewDownloadEvent> get onDownloadEvent =>
      _downloadEventStreamController.stream;

  /// A stream reflecting the navigation error when navigation completed with an error.
  Stream<WebErrorStatus> get onLoadError => _onLoadErrorStreamController.stream;

  /// A stream reflecting HTTP response status errors.
  Stream<WebviewHttpResponseError> get httpResponseError =>
      _httpResponseErrorStreamController.stream;

  final StreamController<HistoryChanged> _historyChangedStreamController =
      StreamController<HistoryChanged>();

  /// A stream reflecting the current history state.
  Stream<HistoryChanged> get historyChanged =>
      _historyChangedStreamController.stream;

  final StreamController<String> _securityStateChangedStreamController =
      StreamController<String>();

  /// A stream reflecting the current security state.
  Stream<String> get securityStateChanged =>
      _securityStateChangedStreamController.stream;

  final StreamController<String> _titleStreamController =
      StreamController<String>();

  /// A stream reflecting the current document title.
  Stream<String> get title => _titleStreamController.stream;

  final StreamController<SystemMouseCursor> _cursorStreamController =
      StreamController<SystemMouseCursor>.broadcast();

  /// A stream reflecting the current cursor style.
  Stream<SystemMouseCursor> get _cursor => _cursorStreamController.stream;

  final StreamController<dynamic> _webMessageStreamController =
      StreamController<dynamic>();

  /// Decoded web messages received while this stream has a listener.
  ///
  /// This is a single-subscription stream. Messages and decoding errors received
  /// before listening or after cancellation are discarded rather than buffered.
  Stream<dynamic> get webMessage => _webMessageStreamController.stream;

  final StreamController<({dynamic value, String? source})>
  _webMessageWithSourceStreamController =
      StreamController<({dynamic value, String? source})>();

  /// The decoded web message alongside the sending document's URL, when the
  /// platform reports it.
  ///
  /// This is a single-subscription stream with the same live delivery behavior
  /// as [webMessage]. Missing, empty or non-string sources are reported as null.
  Stream<({dynamic value, String? source})> get webMessageWithSource =>
      _webMessageWithSourceStreamController.stream;

  final StreamController<bool>
  _containsFullScreenElementChangedStreamController =
      StreamController<bool>.broadcast();

  /// A stream reflecting whether the document currently contains full-screen elements.
  Stream<bool> get containsFullScreenElementChanged =>
      _containsFullScreenElementChangedStreamController.stream;
  final processFailures = StreamController<int>.broadcast();

  WebviewController({
    this.incognito = false,
    this.profileName,
    this.customSchemes = const [],
    this.secureCustomSchemes = const [],
  }) : super(WebviewValue.uninitialized());

  final bool incognito;
  final String? profileName;
  final List<String> customSchemes;
  final List<String> secureCustomSchemes;
  bool _customSchemesReady = false;
  Future<bool> supportsCustomSchemes() async {
    await ready;
    return _customSchemesReady;
  }

  static Future<bool> isIncognitoSupported() => _hostApi.isIncognitoSupported();

  /// Initializes the underlying platform view.
  Future<void> initialize() {
    if (_isDisposed) {
      return Future<void>.error(
        StateError('This Windows WebView controller has been disposed.'),
      );
    }
    return _initializationFuture ??= _initialize();
  }

  Future<void> _initialize() async {
    try {
      if (customSchemes.isNotEmpty) {
        try {
          await ensureEnvironment(
            customSchemes: customSchemes,
            secureCustomSchemes: secureCustomSchemes,
          );
          _customSchemesReady = true;
        } catch (error) {
          debugPrint(
            'webview_all_windows: custom schemes must be declared before WebView2 environment initialization. Scheme handling is unavailable for this controller; ordinary browsing retains the selected profile. $error',
          );
        }
      }
      final reply = await (profileName != null
          ? _hostApi.createProfileWebView(profileName!, incognito)
          : incognito
          ? _hostApi.createPrivateWebView()
          : _hostApi.createWebView());
      _textureId = reply.textureId;
      _nativeWebViewCreated = true;
      _methodChannel = MethodChannel(
        '$windowsWebViewChannelPrefix/$_textureId',
      );
      _eventChannel = EventChannel(
        '$windowsWebViewChannelPrefix/$_textureId/events',
      );
      _eventStreamSubscription = _eventChannel.receiveBroadcastStream().listen((
        event,
      ) {
        final map = event as Map<dynamic, dynamic>;
        switch (map['type']) {
          case 'urlChanged':
            _urlStreamController.add(map['value']);
            break;
          case 'onLoadError':
            final value = WebErrorStatus.values[map['value']];
            _onLoadErrorStreamController.add(value);
            break;
          case 'httpError':
            final value =
                map['value'] as Map<dynamic, dynamic>? ??
                const <dynamic, dynamic>{};
            _httpResponseErrorStreamController.add(
              WebviewHttpResponseError(
                '${value['url'] ?? ''}',
                (value['statusCode'] as num?)?.toInt() ?? 0,
                method: value['method'] as String?,
                requestHeaders: _stringMapFromEvent(value['requestHeaders']),
                responseHeaders: _stringMapFromEvent(value['responseHeaders']),
                reasonPhrase: value['reasonPhrase'] as String?,
              ),
            );
            break;
          case 'loadingStateChanged':
            final value = LoadingState.values[map['value']];
            _loadingStateStreamController.add(value);
            break;
          case 'downloadEvent':
            final value = WebviewDownloadEvent(
              WebviewDownloadEventKind.values[map['value']['kind']],
              map['value']['url'],
              map['value']['resultFilePath'],
              map['value']['bytesReceived'],
              map['value']['totalBytesToReceive'],
              id: map['value']['id'] as String? ?? '',
              errorCode: map['value']['errorCode'] as String?,
              description: map['value']['description'] as String?,
              managed: map['value']['managed'] == true,
            );
            _downloadEventStreamController.add(value);
            break;
          case 'historyChanged':
            final value = HistoryChanged(
              map['value']['canGoBack'],
              map['value']['canGoForward'],
            );
            _historyChangedStreamController.add(value);
            break;
          case 'securityStateChanged':
            _securityStateChangedStreamController.add(map['value']);
            break;
          case 'titleChanged':
            _titleStreamController.add(map['value']);
            break;
          case 'cursorChanged':
            _cursorStreamController.add(getCursorByName(map['value']));
            break;
          case 'focusChanged':
            _focusEvents.add(
              map['value'] == true ? _FocusEvent.gained : _FocusEvent.lost,
            );
            break;
          case 'moveFocusRequested':
            _focusEvents.add(
              map['value'] == true ? _FocusEvent.previous : _FocusEvent.next,
            );
            break;
          case 'webMessageReceived':
            final Object? message;
            try {
              message = json.decode(map['value'] as String);
            } catch (error, stackTrace) {
              if (_webMessageStreamController.hasListener) {
                _webMessageStreamController.addError(error, stackTrace);
              }
              if (_webMessageWithSourceStreamController.hasListener) {
                _webMessageWithSourceStreamController.addError(
                  error,
                  stackTrace,
                );
              }
              break;
            }
            // Each stream is optional. Do not retain messages in an unread
            // single-subscription stream, regardless of which API is in use.
            if (_webMessageStreamController.hasListener) {
              _webMessageStreamController.add(message);
            }
            if (_webMessageWithSourceStreamController.hasListener) {
              final Object? source = map['source'];
              _webMessageWithSourceStreamController.add((
                value: message,
                source: source is String && source.isNotEmpty ? source : null,
              ));
            }
            break;
          case 'newWindowRequested':
            newWindowRequests.add(
              Map<Object?, Object?>.from(map['value'] as Map),
            );
            break;
          case 'windowCloseRequested':
            windowCloseRequests.add(null);
            break;
          case 'containsFullScreenElementChanged':
            _containsFullScreenElementChangedStreamController.add(map['value']);
            break;
          case 'processFailed':
            processFailures.add((map['value'] as num).toInt());
            break;
        }
      });

      _methodChannel.setMethodCallHandler((call) {
        if (call.method == 'downloadRequested') {
          return _downloadRequested?.call(
                call.arguments as Map<dynamic, dynamic>,
              ) ??
              Future<Map<String, Object?>>.value(<String, Object?>{
                'action': 'cancel',
              });
        }
        if (call.method == 'permissionRequested') {
          return _onPermissionRequested(
            call.arguments as Map<dynamic, dynamic>,
          );
        }
        if (call.method == 'javaScriptDialogRequested') {
          return _onJavaScriptDialogRequested(
            call.arguments as Map<dynamic, dynamic>,
          );
        }
        if (call.method == 'httpAuthRequested') {
          return _onHttpAuthRequested(call.arguments as Map<dynamic, dynamic>);
        }
        if (call.method == 'sslAuthError') {
          return _onSslAuthError(call.arguments as Map<dynamic, dynamic>);
        }
        if (call.method == 'navigationRequested') {
          return _onNavigationRequested(
            call.arguments as Map<dynamic, dynamic>,
          );
        }

        throw MissingPluginException('Unknown method ${call.method}');
      });
      _methodCallHandlerRegistered = true;

      if (_isDisposed) {
        throw StateError(
          'This Windows WebView controller was disposed while initializing.',
        );
      }
      value = value.copyWith(isInitialized: true);
      if (_surfaceAttachmentCount > 0) {
        _scheduleSurfaceAttachmentUpdate();
      }
    } catch (error, stackTrace) {
      try {
        await _releaseNativeBindings();
      } catch (cleanupError) {
        debugPrint(
          'webview_all_windows: failed to clean up after a WebView2 initialization error: ${_singleLineNativeLogValue(cleanupError)}',
        );
      } finally {
        _initializationFuture = null;
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  Future<bool?> _onPermissionRequested(Map<dynamic, dynamic> args) async {
    if (_permissionRequested == null) {
      return null;
    }

    final url = args['url'] as String?;
    final permissionKindIndex = args['permissionKind'] as int?;
    final isUserInitiated = args['isUserInitiated'] as bool?;

    if (url != null && permissionKindIndex != null && isUserInitiated != null) {
      final WebviewPermissionKind? permissionKind =
          _webviewPermissionKindFromIndex(permissionKindIndex);
      if (permissionKind == null) {
        return null;
      }
      final decision = await _permissionRequested!(
        url,
        permissionKind,
        isUserInitiated,
      );

      switch (decision) {
        case WebviewPermissionDecision.allow:
          return true;
        case WebviewPermissionDecision.deny:
          return false;
        default:
          return null;
      }
    }

    return null;
  }

  Future<bool> _onNavigationRequested(Map<dynamic, dynamic> args) async {
    final callback = _navigationRequested;
    final url = args['url'] as String?;
    final isUserInitiated = args['isUserInitiated'] as bool?;
    final isRedirected = args['isRedirected'] as bool?;
    if (callback == null ||
        url == null ||
        isUserInitiated == null ||
        isRedirected == null) {
      return false;
    }
    return callback(url, isUserInitiated, isRedirected);
  }

  WebviewPermissionKind? _webviewPermissionKindFromIndex(int index) {
    if (index < 0 || index >= WebviewPermissionKind.values.length) {
      return null;
    }
    return WebviewPermissionKind.values[index];
  }

  Future<Map<String, Object?>?> _onJavaScriptDialogRequested(
    Map<dynamic, dynamic> args,
  ) async {
    final callback = _javaScriptDialogRequested;
    if (callback == null) {
      return null;
    }

    final dialogType = args['dialogType'] as String?;
    final url = args['url'] as String?;
    final message = args['message'] as String?;
    if (dialogType == null || url == null || message == null) {
      return null;
    }

    return callback(dialogType, url, message, args['defaultText'] as String?);
  }

  Future<Map<String, Object?>?> _onHttpAuthRequested(
    Map<dynamic, dynamic> args,
  ) async {
    final callback = _httpAuthRequested;
    if (callback == null) {
      return null;
    }

    final url = args['url'] as String?;
    final challenge = args['challenge'] as String?;
    if (url == null || challenge == null) {
      return null;
    }

    return callback(url, challenge);
  }

  Future<Map<String, Object?>?> _onSslAuthError(
    Map<dynamic, dynamic> args,
  ) async {
    final callback = _sslAuthErrorRequested;
    if (callback == null) {
      return null;
    }

    final url = args['url'] as String?;
    final errorStatus = args['errorStatus'] as int?;
    if (url == null || errorStatus == null) {
      return null;
    }

    return callback(url, errorStatus);
  }

  @override
  Future<void> dispose() {
    final Future<void>? existingFuture = _disposeFuture;
    if (existingFuture != null) {
      return existingFuture;
    }
    _isDisposed = true;
    _renderingError.dispose();
    super.dispose();
    return _disposeFuture = _dispose();
  }

  Future<void> _dispose() async {
    Object? disposalError;
    StackTrace? disposalStackTrace;
    try {
      await _initializationFuture;
    } catch (error, stackTrace) {
      disposalError = error;
      disposalStackTrace = stackTrace;
    }
    try {
      await _releaseNativeBindings();
    } catch (error, stackTrace) {
      disposalError ??= error;
      disposalStackTrace ??= stackTrace;
    }
    _permissionRequested = null;
    _navigationRequested = null;
    _javaScriptDialogRequested = null;
    _httpAuthRequested = null;
    _sslAuthErrorRequested = null;
    _downloadRequested = null;
    _closeStreams();
    if (disposalError != null) {
      Error.throwWithStackTrace(
        disposalError,
        disposalStackTrace ?? StackTrace.current,
      );
    }
  }

  Future<void> _releaseNativeBindings() async {
    Object? cleanupError;
    StackTrace? cleanupStackTrace;

    if (_methodCallHandlerRegistered) {
      try {
        _methodChannel.setMethodCallHandler(null);
      } catch (error, stackTrace) {
        cleanupError = error;
        cleanupStackTrace = stackTrace;
      } finally {
        _methodCallHandlerRegistered = false;
      }
    }
    try {
      await _eventStreamSubscription?.cancel();
    } catch (error, stackTrace) {
      cleanupError ??= error;
      cleanupStackTrace ??= stackTrace;
    } finally {
      _eventStreamSubscription = null;
    }

    if (_nativeWebViewCreated) {
      try {
        await _hostApi.disposeWebView(_textureId);
      } catch (error, stackTrace) {
        cleanupError ??= error;
        cleanupStackTrace ??= stackTrace;
      } finally {
        _nativeWebViewCreated = false;
        _textureId = 0;
        if (!_isDisposed) {
          value = value.copyWith(isInitialized: false);
        }
      }
    }

    if (cleanupError != null) {
      Error.throwWithStackTrace(
        cleanupError,
        cleanupStackTrace ?? StackTrace.current,
      );
    }
  }

  void _closeStreams() {
    if (_streamsClosed) {
      return;
    }
    _streamsClosed = true;
    unawaited(_urlStreamController.close());
    unawaited(_loadingStateStreamController.close());
    unawaited(_downloadEventStreamController.close());
    unawaited(_onLoadErrorStreamController.close());
    unawaited(_httpResponseErrorStreamController.close());
    unawaited(_historyChangedStreamController.close());
    unawaited(_securityStateChangedStreamController.close());
    unawaited(_titleStreamController.close());
    unawaited(_cursorStreamController.close());
    unawaited(newWindowRequests.close());
    unawaited(windowCloseRequests.close());
    unawaited(processFailures.close());
    unawaited(_focusEvents.close());
    unawaited(_webMessageStreamController.close());
    unawaited(_webMessageWithSourceStreamController.close());
    unawaited(_containsFullScreenElementChangedStreamController.close());
  }

  /// Loads the given [url].
  Future<void> loadUrl(String url) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.loadUrl(_textureId, url);
  }

  /// Loads a request with the supplied HTTP method, headers, and optional body.
  Future<void> loadRequest({
    required String url,
    required String method,
    required String headers,
    Uint8List? body,
  }) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.loadRequest(
      _textureId,
      WindowsLoadRequestData(
        url: url,
        method: method,
        headers: headers,
        body: body,
      ),
    );
  }

  /// Loads a document from the given string.
  Future<void> loadStringContent(String content) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.loadStringContent(_textureId, content);
  }

  /// Reloads the current document.
  Future<void> reload() async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.reload(_textureId);
  }

  /// Stops all navigations and pending resource fetches.
  Future<void> stop() async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.stop(_textureId);
  }

  /// Navigates the WebView to the previous page in the navigation history.
  Future<void> goBack() async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.goBack(_textureId);
  }

  /// Navigates the WebView to the next page in the navigation history.
  Future<void> goForward() async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.goForward(_textureId);
  }

  /// Adds the provided JavaScript [script] to a list of scripts that should be run after the global
  /// object has been created, but before the HTML document has been parsed and before any
  /// other script included by the HTML document is run.
  ///
  /// Returns a [ScriptID] on success which can be used for [removeScriptToExecuteOnDocumentCreated].
  ///
  /// see https://docs.microsoft.com/en-us/microsoft-edge/webview2/reference/win32/icorewebview2?view=webview2-1.0.1264.42#addscripttoexecuteondocumentcreated
  Future<ScriptID?> addScriptToExecuteOnDocumentCreated(String script) async {
    if (_isDisposed) {
      return null;
    }
    assert(value.isInitialized);
    return _hostApi.addScriptToExecuteOnDocumentCreated(_textureId, script);
  }

  /// Removes the script identified by [scriptId] from the list of registered scripts.
  ///
  /// see https://docs.microsoft.com/en-us/microsoft-edge/webview2/reference/win32/icorewebview2?view=webview2-1.0.1264.42#removescripttoexecuteondocumentcreated
  Future<void> removeScriptToExecuteOnDocumentCreated(ScriptID scriptId) async {
    if (_isDisposed) {
      return null;
    }
    assert(value.isInitialized);
    return _hostApi.removeScriptToExecuteOnDocumentCreated(
      _textureId,
      scriptId,
    );
  }

  /// Runs the JavaScript [script] in the current top-level document rendered in
  /// the WebView and returns its result.
  ///
  /// see https://docs.microsoft.com/en-us/microsoft-edge/webview2/reference/win32/icorewebview2?view=webview2-1.0.1264.42#executescript
  Future<dynamic> executeScript(String script) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);

    final data = await _hostApi.executeScript(_textureId, script);
    return jsonDecode(data);
  }

  /// Posts the given JSON-formatted message to the current document.
  Future<void> postWebMessage(String message) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.postWebMessage(_textureId, message);
  }

  /// Sets the user agent value.
  ///
  /// Passing null resets the WebView to the WebView2 default user agent.
  Future<void> setUserAgent(String? userAgent) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.setUserAgent(_textureId, userAgent);
  }

  /// Returns the current user agent value from WebView2.
  Future<String?> getUserAgent() async {
    if (_isDisposed) {
      return null;
    }
    assert(value.isInitialized);
    return _hostApi.getUserAgent(_textureId);
  }

  /// Sets whether JavaScript execution is enabled.
  Future<void> setJavaScriptEnabled(bool enabled) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.setJavaScriptEnabled(_textureId, enabled);
  }

  Future<void> setNavigationRequestCallbacksEnabled(bool enabled) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.setNavigationRequestCallbacksEnabled(_textureId, enabled);
  }

  /// Clears browser cookies.
  Future<void> clearCookies() async {
    await clearCookiesWithResult();
  }

  /// Clears browser cookies and returns whether any cookies were deleted.
  Future<bool> clearCookiesWithResult() async {
    if (_isDisposed) {
      return false;
    }
    assert(value.isInitialized);
    return _hostApi.clearCookies(_textureId);
  }

  /// Sets a browser cookie.
  Future<void> setCookie({
    required String name,
    required String value,
    required String domain,
    required String path,
    DateTime? expires,
    bool? isHttpOnly,
    bool? isSecure,
    int? sameSite,
  }) async {
    if (_isDisposed) {
      return;
    }
    assert(this.value.isInitialized);
    return _hostApi.setCookie(
      _textureId,
      WindowsCookieData(
        name: name,
        value: value,
        domain: domain,
        path: path,
        expires: expires == null ? null : expires.millisecondsSinceEpoch / 1000,
        isHttpOnly: isHttpOnly,
        isSecure: isSecure,
        sameSite: sameSite,
      ),
    );
  }

  /// Returns the cookies visible for [url].
  Future<List<WindowsWebViewCookie>> getCookies(String url) async {
    if (_isDisposed) {
      return <WindowsWebViewCookie>[];
    }
    assert(value.isInitialized);
    final result = await _hostApi.getCookies(_textureId, url);

    return result.whereType<WindowsCookieData>().map((
      WindowsCookieData cookie,
    ) {
      return WindowsWebViewCookie(
        name: cookie.name,
        value: cookie.value,
        domain: cookie.domain,
        path: cookie.path,
        expires: cookie.expires == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                (cookie.expires! * 1000).round(),
              ),
        isHttpOnly: cookie.isHttpOnly,
        isSecure: cookie.isSecure,
        sameSite: cookie.sameSite == null
            ? null
            : WindowsWebViewCookieSameSite.values[cookie.sameSite!],
        isSession: cookie.isSession,
      );
    }).toList();
  }

  /// Deletes a browser cookie.
  Future<void> deleteCookie(WindowsWebViewCookie cookie) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.deleteCookie(
      _textureId,
      WindowsCookieData(
        name: cookie.name,
        value: cookie.value,
        domain: cookie.domain,
        path: cookie.path,
        expires: cookie.expires == null
            ? null
            : cookie.expires!.millisecondsSinceEpoch / 1000,
        isHttpOnly: cookie.isHttpOnly,
        isSecure: cookie.isSecure,
        sameSite: cookie.sameSite?.index,
        isSession: cookie.isSession,
      ),
    );
  }

  /// Deletes cookies matching [name] and [url].
  Future<void> deleteCookiesWithNameAndUrl(String name, String url) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.deleteCookiesWithNameAndUrl(_textureId, name, url);
  }

  /// Deletes cookies matching [name], [domain], and [path].
  Future<void> deleteCookiesWithNameDomainAndPath(
    String name,
    String domain,
    String path,
  ) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.deleteCookiesWithNameDomainAndPath(
      _textureId,
      name,
      domain,
      path,
    );
  }

  /// Clears browser cache.
  Future<void> clearCache() async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.clearCache(_textureId);
  }

  /// Clears DOM storage for the current WebView profile.
  Future<void> clearLocalStorage() async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.clearLocalStorage(_textureId);
  }

  /// Clears cookies, cache, and DOM-accessible website data for this profile.
  Future<bool> clearAllWebsiteData() async {
    if (_isDisposed) {
      return false;
    }
    assert(value.isInitialized);
    return _hostApi.clearAllWebsiteData(_textureId);
  }

  /// Toggles ignoring cache for each request. If true, cache will not be used.
  Future<void> setCacheDisabled(bool disabled) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.setCacheDisabled(_textureId, disabled);
  }

  /// Opens the Browser DevTools in a separate window
  Future<void> openDevTools() async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.openDevTools(_textureId);
  }

  /// Sets the background color to the provided [color].
  ///
  /// Due to a limitation of the underlying WebView implementation,
  /// semi-transparent values are not supported.
  /// Any non-zero alpha value will be considered as opaque (0xff).
  Future<void> setBackgroundColor(Color color) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.setBackgroundColor(
      _textureId,
      color.toARGB32().toSigned(32),
    );
  }

  /// Sets whether user-initiated zooming is enabled.
  Future<void> setZoomControlEnabled(bool enabled) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.setZoomControlEnabled(_textureId, enabled);
  }

  /// Sets whether users can open DevTools through menus and keyboard shortcuts.
  /// Does not prevent explicit calls to [openDevTools].
  Future<void> setDevToolsEnabled(bool enabled) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.setDevToolsEnabled(_textureId, enabled);
  }

  /// Sets whether browser-specific accelerator keys (F5, Ctrl+P, Ctrl+F, ...) are enabled.
  Future<void> setBrowserAcceleratorKeysEnabled(bool enabled) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.setBrowserAcceleratorKeysEnabled(_textureId, enabled);
  }

  /// Sets whether new downloads may save files. Existing downloads are unchanged.
  Future<void> setDownloadsEnabled(bool enabled) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.setDownloadsEnabled(_textureId, enabled);
  }

  /// Sets the zoom factor.
  Future<void> setZoomFactor(double zoomFactor) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.setZoomFactor(_textureId, zoomFactor);
  }

  /// Sets the [WebviewPopupWindowPolicy].
  Future<void> setPopupWindowPolicy(
    WebviewPopupWindowPolicy popupPolicy,
  ) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.setPopupWindowPolicy(_textureId, popupPolicy.index);
  }

  /// Enables native JavaScript dialog interception for the selected dialog
  /// kinds.
  Future<void> setJavaScriptDialogCallbacksEnabled({
    required bool alert,
    required bool confirm,
    required bool prompt,
  }) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.setJavaScriptDialogCallbacksEnabled(
      _textureId,
      alert,
      confirm,
      prompt,
    );
  }

  /// Suspends the web view.
  Future<void> suspend() async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.suspend(_textureId);
  }

  /// Resumes the web view.
  Future<void> resume() async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.resume(_textureId);
  }

  /// Adds a Virtual Host Name Mapping.
  ///
  /// Please refer to
  /// [Microsofts](https://docs.microsoft.com/en-us/microsoft-edge/webview2/reference/win32/icorewebview2_3#setvirtualhostnametofoldermapping)
  /// documentation for more details.
  Future<void> addVirtualHostNameMapping(
    String hostName,
    String folderPath,
    WebviewHostResourceAccessKind accessKind,
  ) async {
    if (_isDisposed) {
      return;
    }

    return _hostApi.setVirtualHostNameMapping(
      _textureId,
      WindowsVirtualHostMappingData(
        hostName: hostName,
        path: folderPath,
        accessKind: accessKind.index,
      ),
    );
  }

  /// Removes a Virtual Host Name Mapping.
  ///
  /// Please refer to
  /// [Microsofts](https://docs.microsoft.com/en-us/microsoft-edge/webview2/reference/win32/icorewebview2_3#clearvirtualhostnametofoldermapping)
  /// documentation for more details.
  Future<void> removeVirtualHostNameMapping(String hostName) async {
    if (_isDisposed) {
      return;
    }
    return _hostApi.clearVirtualHostNameMapping(_textureId, hostName);
  }

  /// Limits the number of frames per second to the given value.
  Future<void> setFpsLimit([int? maxFps = 0]) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.setFpsLimit(_textureId, maxFps ?? 0);
  }

  Future<void> _setFocus(
    bool focused, [
    _FocusReason reason = _FocusReason.programmatic,
  ]) async {
    if (_isDisposed || !value.isInitialized) {
      return;
    }
    try {
      await _hostApi.setFocus(_textureId, focused, reason.index);
    } catch (error) {
      if (!_isDisposed) {
        debugPrint(
          'webview_all_windows: failed to update input focus: ${_singleLineNativeLogValue(error)}',
        );
      }
    }
  }

  /// Sends a Pointer (Touch) update
  Future<void> _setPointerUpdate(
    WebviewPointerEventKind kind,
    int pointer,
    Offset position,
    double size,
    double pressure,
  ) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.setPointerUpdate(
      _textureId,
      WindowsPointerUpdateData(
        pointer: pointer,
        event: kind.index,
        x: position.dx,
        y: position.dy,
        size: size,
        pressure: pressure,
      ),
    );
  }

  /// Moves the virtual cursor to [position].
  Future<void> _setCursorPos(Offset position) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.setCursorPos(
      _textureId,
      WindowsPointData(x: position.dx, y: position.dy),
    );
  }

  /// Indicates whether the specified [button] is currently down.
  Future<void> _setPointerButtonState(
    PointerButton button,
    bool isDown, {
    Offset? position,
  }) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.setPointerButton(
      _textureId,
      WindowsPointerButtonData(
        button: button.index,
        isDown: isDown,
        position: position?.isFinite == true
            ? WindowsPointData(x: position!.dx, y: position.dy)
            : null,
      ),
    );
  }

  /// Sets the horizontal and vertical scroll delta.
  Future<void> _setScrollDelta(double dx, double dy) async {
    if (_isDisposed) {
      return;
    }
    assert(value.isInitialized);
    return _hostApi.setScrollDelta(_textureId, WindowsPointData(x: dx, y: dy));
  }

  /// Sets the surface size to the provided [size].
  Future<void> _setSize(Size size, double scaleFactor, {Offset? origin}) async {
    if (_isDisposed || _renderingError.value != null) {
      return;
    }
    assert(value.isInitialized);
    try {
      await _hostApi.setSize(
        _textureId,
        WindowsSizeData(
          width: size.width,
          height: size.height,
          scaleFactor: scaleFactor,
          origin: origin == null
              ? null
              : WindowsPointData(x: origin.dx, y: origin.dy),
        ),
      );
    } catch (error) {
      _recordRenderingError(error);
    }
  }

  void _attachSurface() {
    if (_isDisposed) {
      return;
    }
    _surfaceAttachmentCount += 1;
    _scheduleSurfaceAttachmentUpdate();
  }

  void _detachSurface() {
    if (_surfaceAttachmentCount == 0) {
      return;
    }
    _surfaceAttachmentCount -= 1;
    _scheduleSurfaceAttachmentUpdate();
  }

  void _scheduleSurfaceAttachmentUpdate() {
    final int generation = ++_surfaceAttachmentGeneration;
    final bool attached = _surfaceAttachmentCount > 0;
    unawaited(_updateSurfaceAttachment(generation, attached));
  }

  Future<void> _updateSurfaceAttachment(int generation, bool attached) async {
    try {
      await ready;
      if (_isDisposed ||
          !_nativeWebViewCreated ||
          generation != _surfaceAttachmentGeneration ||
          (attached && _renderingError.value != null)) {
        return;
      }
      await _hostApi.setSurfaceAttached(_textureId, attached);
    } catch (error) {
      if (!_isDisposed && generation == _surfaceAttachmentGeneration) {
        _recordRenderingError(error);
      }
    }
  }

  void _recordRenderingError(Object error) {
    if (!_isDisposed && _renderingError.value == null) {
      _renderingError.value = error;
    }
  }

  Future<void> _retryRendering() async {
    if (_isDisposed) {
      return;
    }
    _renderingError.value = null;
    final int generation = ++_surfaceAttachmentGeneration;
    await _updateSurfaceAttachment(generation, _surfaceAttachmentCount > 0);
  }
}

class Webview extends StatefulWidget {
  final WebviewController controller;
  final double? width;
  final double? height;

  /// An optional scale factor. Defaults to [FlutterView.devicePixelRatio] for
  /// rendering in native resolution.
  /// Setting this to 1.0 will disable high-DPI support.
  /// This should only be needed to mimic old behavior before high-DPI support
  /// was available.
  final double? scaleFactor;

  /// The [FilterQuality] used for scaling the texture's contents.
  /// Defaults to [FilterQuality.none] as this renders in native resolution
  /// unless specifying a [scaleFactor].
  final FilterQuality filterQuality;

  const Webview(
    this.controller, {
    this.width,
    this.height,
    this.scaleFactor,
    this.filterQuality = FilterQuality.none,
  });

  @override
  _WebviewState createState() => _WebviewState();
}

typedef _WindowsSurfaceGeometry = ({
  Size size,
  double scaleFactor,
  Offset? origin,
});

class _WebviewState extends State<Webview> with WidgetsBindingObserver {
  final GlobalKey _key = GlobalKey();
  final FocusNode _focusNode = FocusNode(
    debugLabel: 'Windows WebView',
    canRequestFocus: false,
  );
  final _downButtons = <int, PointerButton>{};

  PointerDeviceKind _pointerKind = PointerDeviceKind.unknown;

  MouseCursor _cursor = SystemMouseCursors.basic;

  WebviewController get _controller => widget.controller;

  StreamSubscription? _cursorSubscription;
  StreamSubscription<_FocusEvent>? _focusSubscription;
  bool _nativeFocused = false;
  int _surfaceSizeGeneration = 0;
  bool _applicationVisible = true;
  bool _surfacePainted = false;
  bool _surfaceAttached = false;
  bool _visibilityCheckScheduled = false;
  bool _surfaceSizeReportScheduled = false;
  bool _surfaceGeometryReady = false;
  bool _updatingSurfaceGeometry = false;
  bool _reportSurfaceAgain = false;
  bool _reportedGeometryLimitation = false;
  _WindowsSurfaceGeometry? _lastSurfaceGeometry;
  bool _renderingRetryInProgress = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _applicationVisible = _isApplicationVisible(
      WidgetsBinding.instance.lifecycleState,
    );
    _subscribeToCursor();
    _subscribeToFocus();
    _controller._renderingError.addListener(_handleRenderingErrorChanged);
    _scheduleSurfaceSizeReport();
    _scheduleVisibilityCheck();
  }

  void _handleRenderingErrorChanged() {
    if (mounted) {
      _syncSurfaceAttachment();
      setState(() {});
    }
  }

  void _subscribeToCursor() {
    _cursorSubscription = _controller._cursor.listen((
      SystemMouseCursor cursor,
    ) {
      if (mounted) {
        setState(() {
          _cursor = cursor;
        });
      }
    });
  }

  void _handleFocusChanged(bool focused) {
    // Moving into a native child clears Flutter's view focus. That is not a
    // request to return keyboard input to Flutter.
    if (!focused &&
        FocusManager.instance.primaryFocus == FocusManager.instance.rootScope) {
      return;
    }
    if (focused && _nativeFocused) {
      return;
    }
    if (!focused) {
      _nativeFocused = false;
    }
    final keys = HardwareKeyboard.instance.logicalKeysPressed;
    final reason = keys.contains(LogicalKeyboardKey.tab)
        ? (HardwareKeyboard.instance.isShiftPressed
              ? _FocusReason.previous
              : _FocusReason.next)
        : _FocusReason.programmatic;
    unawaited(_controller._setFocus(focused, reason));
  }

  void _subscribeToFocus() {
    _focusSubscription = _controller._focusEvents.stream.listen((event) {
      if (event == _FocusEvent.lost) {
        _nativeFocused = false;
      }
      if (!mounted || !_focusNode.canRequestFocus) {
        return;
      }
      switch (event) {
        case _FocusEvent.gained:
          _nativeFocused = true;
          // A focused native child parks Flutter focus at the root scope.
          // Requesting Flutter focus there would steal it back from WebView2.
          if (FocusManager.instance.primaryFocus !=
              FocusManager.instance.rootScope) {
            _focusNode.requestFocus();
          }
        case _FocusEvent.lost:
          // Keep Flutter focus across native dialogs and application deactivation.
          break;
        case _FocusEvent.next:
        case _FocusEvent.previous:
          if (!_focusNode.hasFocus && !_nativeFocused) {
            return;
          }
          _focusNode.requestFocus();
          FocusManager.instance.applyFocusChangesIfNeeded();
          if (event == _FocusEvent.previous) {
            _focusNode.previousFocus();
          } else {
            _focusNode.nextFocus();
          }
          scheduleMicrotask(() {
            // When this is the only focusable control, traversal wraps back to it.
            if (mounted && _focusNode.hasFocus) {
              unawaited(
                _controller._setFocus(
                  true,
                  event == _FocusEvent.previous
                      ? _FocusReason.previous
                      : _FocusReason.next,
                ),
              );
            }
          });
      }
    });
  }

  @override
  void didUpdateWidget(Webview oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool controllerChanged = oldWidget.controller != widget.controller;

    if (controllerChanged) {
      _nativeFocused = false;
      unawaited(oldWidget.controller._setFocus(false));
      _focusNode.unfocus();
      unawaited(_focusSubscription?.cancel());
      _subscribeToFocus();
      oldWidget.controller._renderingError.removeListener(
        _handleRenderingErrorChanged,
      );
      if (_surfaceAttached) {
        oldWidget.controller._detachSurface();
        _surfaceAttached = false;
      }
      _surfaceGeometryReady = false;
      _lastSurfaceGeometry = null;
      _focusNode.canRequestFocus = false;
      unawaited(_cursorSubscription?.cancel());
      _cursorSubscription = null;
      _surfaceSizeGeneration += 1;
      _subscribeToCursor();
      _controller._renderingError.addListener(_handleRenderingErrorChanged);
    }

    if (controllerChanged ||
        oldWidget.width != widget.width ||
        oldWidget.height != widget.height ||
        oldWidget.scaleFactor != widget.scaleFactor) {
      _scheduleSurfaceSizeReport();
    }
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    _scheduleSurfaceSizeReport();
    context.findRenderObject()?.markNeedsPaint();
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    final bool applicationVisible = _isApplicationVisible(state);
    if (_applicationVisible == applicationVisible) {
      return;
    }
    _applicationVisible = applicationVisible;
    if (applicationVisible) {
      _surfacePainted = false;
      context.findRenderObject()?.markNeedsPaint();
      WidgetsBinding.instance.ensureVisualUpdate();
      _scheduleVisibilityCheck();
    }
    _syncSurfaceAttachment();
  }

  static bool _isApplicationVisible(AppLifecycleState? state) {
    return state == null ||
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
  }

  void _handleSurfacePainted(bool painted) {
    if (_surfacePainted == painted) {
      return;
    }
    _surfacePainted = painted;
    _syncSurfaceAttachment();
  }

  void _syncSurfaceAttachment() {
    final bool shouldAttach =
        _surfacePainted &&
        _applicationVisible &&
        _surfaceGeometryReady &&
        _controller._renderingError.value == null;
    _focusNode.canRequestFocus =
        shouldAttach && _controller.value.isInitialized;
    if (!shouldAttach) {
      _nativeFocused = false;
    }
    if (_surfaceAttached == shouldAttach) {
      return;
    }
    _surfaceAttached = shouldAttach;
    if (shouldAttach) {
      _controller._attachSurface();
    } else {
      _controller._detachSurface();
    }
  }

  void _scheduleVisibilityCheck() {
    if (_visibilityCheckScheduled || !mounted || !_applicationVisible) {
      return;
    }
    _visibilityCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      _visibilityCheckScheduled = false;
      if (!mounted || !_applicationVisible) {
        return;
      }
      final RenderObject? renderObject = context.findRenderObject();
      if (renderObject is _WindowsSurfaceRenderBox) {
        _handleSurfacePainted(
          renderObject.attached && renderObject.isEffectivelyPainted,
        );
        unawaited(_reportSurfaceSize());
      }
      // Retained layers can become visible again without repainting the child.
      _scheduleVisibilityCheck();
    });
  }

  @override
  Widget build(BuildContext context) {
    return _WindowsSurfaceObserver(
      onPaintedChanged: _handleSurfacePainted,
      child: (widget.height != null && widget.width != null)
          ? SizedBox(
              key: _key,
              width: widget.width,
              height: widget.height,
              child: _buildInner(),
            )
          : SizedBox.expand(key: _key, child: _buildInner()),
    );
  }

  Widget _buildInner() {
    if (_controller.value.isInitialized &&
        _controller._renderingError.value != null) {
      return Material(
        type: MaterialType.transparency,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text('WebView rendering failed.'),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _renderingRetryInProgress ? null : _retryRendering,
                child: const Text('Refresh'),
              ),
            ],
          ),
        ),
      );
    }
    return Focus.withExternalFocusNode(
      focusNode: _focusNode,
      onFocusChange: _handleFocusChanged,
      child: NotificationListener<SizeChangedLayoutNotification>(
        onNotification: (notification) {
          _scheduleSurfaceSizeReport();
          return true;
        },
        child: SizeChangedLayoutNotifier(
          child: _controller.value.isInitialized
              ? Listener(
                  onPointerHover: (ev) {
                    // ev.kind is for whatever reason not set to touch
                    // even on touch input
                    if (_pointerKind == PointerDeviceKind.touch) {
                      // Ignoring hover events on touch for now
                      return;
                    }
                    _controller._setCursorPos(ev.localPosition);
                  },
                  onPointerDown: (ev) {
                    _pointerKind = ev.kind;
                    if (ev.kind == PointerDeviceKind.touch) {
                      _controller._setPointerUpdate(
                        WebviewPointerEventKind.down,
                        ev.pointer,
                        ev.localPosition,
                        ev.size,
                        ev.pressure,
                      );
                      return;
                    }
                    final button = getButton(ev.buttons);
                    _downButtons[ev.pointer] = button;
                    _controller._setPointerButtonState(
                      button,
                      true,
                      position: ev.localPosition,
                    );
                  },
                  onPointerUp: (ev) {
                    _pointerKind = ev.kind;
                    if (ev.kind == PointerDeviceKind.touch) {
                      _controller._setPointerUpdate(
                        WebviewPointerEventKind.up,
                        ev.pointer,
                        ev.localPosition,
                        ev.size,
                        ev.pressure,
                      );
                      return;
                    }
                    final button = _downButtons.remove(ev.pointer);
                    if (button != null) {
                      _controller._setPointerButtonState(
                        button,
                        false,
                        position: ev.localPosition,
                      );
                    }
                  },
                  onPointerCancel: (ev) {
                    _pointerKind = ev.kind;
                    final button = _downButtons.remove(ev.pointer);
                    if (button != null) {
                      _controller._setPointerButtonState(button, false);
                    }
                  },
                  onPointerMove: (ev) {
                    _pointerKind = ev.kind;
                    if (ev.kind == PointerDeviceKind.touch) {
                      _controller._setPointerUpdate(
                        WebviewPointerEventKind.update,
                        ev.pointer,
                        ev.localPosition,
                        ev.size,
                        ev.pressure,
                      );
                    } else {
                      _controller._setCursorPos(ev.localPosition);
                    }
                  },
                  onPointerSignal: (signal) {
                    if (signal is PointerScrollEvent) {
                      _controller._setScrollDelta(
                        -signal.scrollDelta.dx,
                        -signal.scrollDelta.dy,
                      );
                    }
                  },
                  onPointerPanZoomUpdate: (signal) {
                    if (signal.panDelta.dx.abs() > signal.panDelta.dy.abs()) {
                      _controller._setScrollDelta(-signal.panDelta.dx, 0);
                    } else {
                      _controller._setScrollDelta(0, signal.panDelta.dy);
                    }
                  },
                  child: MouseRegion(
                    cursor: _cursor,
                    child: Texture(
                      textureId: _controller._textureId,
                      filterQuality: widget.filterQuality,
                    ),
                  ),
                )
              : const SizedBox(),
        ),
      ),
    );
  }

  Future<void> _retryRendering() async {
    setState(() {
      _renderingRetryInProgress = true;
    });
    _surfaceGeometryReady = false;
    _syncSurfaceAttachment();
    await _controller._retryRendering();
    if (mounted && _controller._renderingError.value == null) {
      _lastSurfaceGeometry = null;
      await _reportSurfaceSize();
    }
    if (mounted) {
      setState(() {
        _renderingRetryInProgress = false;
      });
    }
  }

  void _scheduleSurfaceSizeReport() {
    if (_surfaceSizeReportScheduled) {
      return;
    }
    _surfaceSizeReportScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      _surfaceSizeReportScheduled = false;
      if (mounted) {
        unawaited(_reportSurfaceSize());
      }
    });
  }

  _WindowsSurfaceGeometry? _readSurfaceGeometry() {
    final box = _key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize || box.size.isEmpty) {
      return null;
    }
    RenderObject root = box;
    while (root.parent != null) {
      root = root.parent!;
    }
    if (root is! RenderView || root.child == null) return null;
    // Exclude RenderView's DPR transform, then convert to physical HWND pixels.
    final transform = box.getTransformTo(root.child!);
    final values = transform.storage;
    if (MatrixUtils.transformRect(transform, Offset.zero & box.size).isEmpty) {
      return null;
    }
    final dpr = root.configuration.devicePixelRatio;
    final origin = MatrixUtils.transformPoint(transform, Offset.zero) * dpr;
    final planar =
        values.every((value) => value.isFinite) &&
        values[0] > 0 &&
        values[5] > 0 &&
        (values[0] - values[5]).abs() <= 1e-6 * (values[0] + values[5]) &&
        (values[10] - 1).abs() < 1e-6 &&
        (values[15] - 1).abs() < 1e-6 &&
        const [
          1,
          2,
          3,
          4,
          6,
          7,
          8,
          9,
          11,
          14,
        ].every((index) => values[index].abs() < 1e-6);
    final rasterScale = widget.scaleFactor ?? dpr;
    if ((!planar || (rasterScale - dpr).abs() > 1e-6) &&
        !_reportedGeometryLimitation) {
      _reportedGeometryLimitation = true;
      debugPrint(
        'webview_all_windows: rotation, perspective, non-uniform transforms or a custom scaleFactor that differs from the view DPI can make native input and popup positions approximate. Rendering continues; translation and positive uniform scaling use the actual view coordinates.',
      );
    }
    return (
      size: box.size,
      scaleFactor: rasterScale * (planar ? values[0] : 1),
      origin: origin.isFinite ? origin : null,
    );
  }

  Future<void> _reportSurfaceSize() async {
    if (_updatingSurfaceGeometry) {
      _reportSurfaceAgain = true;
      return;
    }
    _updatingSurfaceGeometry = true;
    try {
      do {
        _reportSurfaceAgain = false;
        final controller = _controller;
        final generation = _surfaceSizeGeneration;
        await controller.ready;
        if (!mounted) return;
        if (controller != _controller || generation != _surfaceSizeGeneration) {
          _reportSurfaceAgain = true;
          continue;
        }
        if (controller._renderingError.value != null) return;
        final geometry = _readSurfaceGeometry();
        if (geometry == null) {
          _surfaceGeometryReady = false;
          _syncSurfaceAttachment();
          return;
        }
        if (geometry != _lastSurfaceGeometry) {
          await controller._setSize(
            geometry.size,
            geometry.scaleFactor,
            origin: geometry.origin,
          );
          if (!mounted) return;
          if (controller != _controller ||
              generation != _surfaceSizeGeneration) {
            _reportSurfaceAgain = true;
            continue;
          }
          if (controller._renderingError.value != null) return;
          _lastSurfaceGeometry = geometry;
        }
        _surfaceGeometryReady = true;
        _syncSurfaceAttachment();
      } while (_reportSurfaceAgain && mounted);
    } catch (_) {
      // Controller initialization/disposal reports its own native failure.
    } finally {
      _updatingSurfaceGeometry = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_focusNode.hasFocus) {
      unawaited(_controller._setFocus(false));
    }
    unawaited(_focusSubscription?.cancel());
    _focusNode.dispose();
    _surfaceSizeReportScheduled = false;
    _surfaceSizeGeneration += 1;
    if (_surfaceAttached) {
      _surfaceAttached = false;
      _controller._detachSurface();
    }
    _controller._renderingError.removeListener(_handleRenderingErrorChanged);
    unawaited(_cursorSubscription?.cancel());
    _cursorSubscription = null;
    super.dispose();
  }
}

class _WindowsSurfaceObserver extends SingleChildRenderObjectWidget {
  const _WindowsSurfaceObserver({
    required this.onPaintedChanged,
    required super.child,
  });

  final ValueChanged<bool> onPaintedChanged;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _WindowsSurfaceRenderBox(onPaintedChanged);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _WindowsSurfaceRenderBox renderObject,
  ) {
    renderObject.onPaintedChanged = onPaintedChanged;
  }
}

class _WindowsSurfaceRenderBox extends RenderProxyBox {
  _WindowsSurfaceRenderBox(this._onPaintedChanged);

  ValueChanged<bool> _onPaintedChanged;

  set onPaintedChanged(ValueChanged<bool> value) {
    _onPaintedChanged = value;
  }

  bool get isEffectivelyPainted {
    RenderObject child = this;
    RenderObject? ancestor = parent;
    while (ancestor != null) {
      if (!ancestor.paintsChild(child)) {
        return false;
      }
      child = ancestor;
      ancestor = ancestor.parent;
    }
    return true;
  }

  @override
  void detach() {
    _onPaintedChanged(false);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    _onPaintedChanged(attached && isEffectivelyPainted);
  }
}
