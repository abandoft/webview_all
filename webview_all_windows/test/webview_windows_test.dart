import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webview_all_windows/src/windows_webview_api.g.dart';
import 'package:webview_all_windows/src/windows_webview_constants.dart';
import 'package:webview_all_windows/src/windows_webview_native.dart'
    as native_webview;
import 'package:webview_all_windows/src/windows_webview_types.dart'
    as native_types;
import 'package:webview_all_windows/webview_all_windows.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    _activeMockTextureId = ++_lastMockTextureId;
    _mockWindowsWebViewCreation();
  });

  tearDown(() async {
    try {
      await WindowsWebViewCookieManager.resetSharedCookieController();
      await _disposeTestControllers();
    } finally {
      _clearWindowsWebViewCreationMock();
    }
  });

  test('secure declarations reach WebView2 environment creation', () async {
    final calls = <WindowsEnvironmentOptions>[];
    _mockWindowsWebViewCreation(onEnsureEnvironment: calls.add);
    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(
        customSchemes: ['legacy'],
        customSchemeConfigurations: [
          WebViewCustomScheme(scheme: 'localapp', isSecure: true),
        ],
      ),
    );
    final caps = await controller.getNetworkCapabilities();
    expect(caps.supportsSecureCustomSchemes, isTrue);
    expect(calls.single.customSchemes, ['legacy', 'localapp']);
    expect(calls.single.secureCustomSchemes, ['localapp']);
    expect(
      controller.resourceCapabilities.supportsStableResourceOrigin,
      isTrue,
    );
    expect(controller.resourceCapabilities.usesLoopbackServer, isFalse);
  });

  test('the delegate uses the scheme policy captured at creation', () async {
    final calls = <WindowsEnvironmentOptions>[];
    _mockWindowsWebViewCreation(onEnsureEnvironment: calls.add);
    final names = ['legacy'];
    final policies = [
      const WebViewCustomScheme(scheme: 'demo'),
      const WebViewCustomScheme(scheme: 'trusted', isSecure: true),
    ];
    final controller = _createWindowsController(
      WindowsWebViewControllerCreationParams(
        customSchemes: names,
        customSchemeConfigurations: policies,
        devToolsEnabled: true,
        downloadsEnabled: false,
      ),
    );
    await controller.getNetworkCapabilities();
    names.clear();
    policies[0] = const WebViewCustomScheme(scheme: 'demo', isSecure: true);
    policies.removeLast();
    final params = controller.params as WindowsWebViewControllerCreationParams;
    expect(params.devToolsEnabled, isTrue);
    expect(params.downloadsEnabled, isFalse);
    expect(calls.single.customSchemes, ['legacy', 'demo', 'trusted']);
    expect(calls.single.secureCustomSchemes, ['trusted']);
    final installed = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          MethodChannel('$windowsWebViewChannelPrefix/$_activeMockTextureId'),
          (call) async {
            if (call.method == 'configureNetworkBridge') installed.add(call);
            return true;
          },
        );
    expect(
      await controller.setCustomSchemeDelegate(
        WebViewResourceDelegate(onRequest: (_) => null),
      ),
      isTrue,
    );
    expect(installed.single.arguments['schemes'], calls.single.customSchemes);
    expect(
      installed.single.arguments['secureSchemes'],
      calls.single.secureCustomSchemes,
    );
  });

  test(
    'conflicting environment policy cannot enable a scheme handler',
    () async {
      _mockWindowsWebViewCreation(
        ensureEnvironmentFailureCode: 'environment_configuration_conflict',
      );
      final controller = _createWindowsController(
        const WindowsWebViewControllerCreationParams(
          customSchemeConfigurations: [
            WebViewCustomScheme(scheme: 'localapp', isSecure: true),
          ],
        ),
      );
      expect(
        (await controller.getNetworkCapabilities()).supportsSecureCustomSchemes,
        isFalse,
      );
      expect(
        await controller.setCustomSchemeDelegate(
          WebViewResourceDelegate(onRequest: (_) => null),
        ),
        isFalse,
      );
    },
  );

  test(
    'selective clearing uses only native category flags without a renderer',
    () async {
      var created = 0;
      final masks = <int>[];
      _mockWindowsWebViewCreation(
        beforeCreateWebView: () async {
          created++;
        },
      );
      const channel = MethodChannel('com.abandoft.webview_all_windows/data');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        masks.add(call.arguments as int);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final manager = WindowsWebViewDataManager(
        const PlatformWebViewDataManagerCreationParams(),
      );
      expect(
        (await manager.getCapabilities()).canClear({WebViewDataType.cookies}),
        isTrue,
      );
      final result = await manager.clearWebsiteData(
        dataTypes: {
          WebViewDataType.cookies,
          WebViewDataType.localStorage,
          WebViewDataType.sessionStorage,
        },
      );
      expect(masks, [0, 0x44]);
      expect(created, 0);
      expect(result.clearedDataTypes, {
        WebViewDataType.cookies,
        WebViewDataType.localStorage,
      });
      expect(result.unsupportedDataTypes, {WebViewDataType.sessionStorage});
    },
  );

  test('registerWith sets the Windows WebView platform implementation', () {
    final WebViewPlatform? previousInstance = WebViewPlatform.instance;
    addTearDown(() {
      if (previousInstance != null) {
        WebViewPlatform.instance = previousInstance;
      }
    });

    WindowsWebViewPlatform.registerWith();

    expect(WebViewPlatform.instance, isA<WindowsWebViewPlatform>());
  });

  test(
    'full-document capture bounds native dimensions and decodes PNG data',
    () async {
      final controller = _createNativeController();
      await controller.initialize();
      final calls = <MethodCall>[];
      var width = 500.2;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        MethodChannel('$windowsWebViewChannelPrefix/$_activeMockTextureId'),
        (call) async {
          calls.add(call);
          if (call.method == 'captureLayoutMetrics') {
            return jsonEncode({
              'cssContentSize': {'width': width, 'height': 1800.1},
            });
          }
          if (call.method == 'captureFullDocument') {
            return jsonEncode({
              'data': base64Encode([1, 2, 3]),
            });
          }
          throw MissingPluginException();
        },
      );
      expect(await controller.captureFullDocument(), [1, 2, 3]);
      expect(calls.last.arguments, {'width': 501.0, 'height': 1801.0});
      calls.clear();
      width = 16000000;
      await expectLater(controller.captureFullDocument(), throwsStateError);
      expect(calls.map((call) => call.method), ['captureLayoutMetrics']);
    },
  );

  test(
    'download delegate preserves native request and reports saved result',
    () async {
      final controller = _createWindowsController(
        const PlatformWebViewControllerCreationParams(),
      );
      final requests = <WebViewDownloadRequest>[];
      final progress = <WebViewDownloadProgress>[];
      final results = <WebViewDownloadResult>[];
      await controller.setDownloadDelegate(
        WebViewDownloadDelegate(
          onDownloadRequest: (request) {
            requests.add(request);
            return const WebViewDownloadDecision.saveToFile(
              r'C:\chosen\saved.txt',
            );
          },
          onDownloadProgress: progress.add,
          onDownloadResult: results.add,
        ),
      );
      expect(
        await _invokeWindowsWebViewMethod(
          'downloadRequested',
          <String, Object?>{
            'id': 'one',
            'url': 'blob:https://example.test/resource',
            'suggestedFilename': 'source.txt',
            'mimeType': 'text/plain',
            'contentDisposition': 'attachment',
            'contentLength': -1,
          },
        ),
        <String, Object?>{
          'action': 'saveToFile',
          'path': r'C:\chosen\saved.txt',
        },
      );
      expect(requests.single.contentLength, isNull);
      expect(requests.single.url, 'blob:https://example.test/resource');
      await _emitWindowsWebViewEvent(<String, Object?>{
        'type': 'downloadEvent',
        'value': <String, Object?>{
          'id': 'one',
          'managed': true,
          'kind': 2,
          'url': requests.single.url,
          'resultFilePath': '',
          'bytesReceived': 42,
          'totalBytesToReceive': -1,
        },
      });
      await _emitWindowsWebViewEvent(<String, Object?>{
        'type': 'downloadEvent',
        'value': <String, Object?>{
          'id': 'one',
          'managed': true,
          'kind': 1,
          'url': requests.single.url,
          'resultFilePath': r'C:\chosen\saved.txt',
          'bytesReceived': 42,
          'totalBytesToReceive': 42,
        },
      });
      expect(progress.single.bytesReceived, 42);
      expect(progress.single.totalBytes, isNull);
      expect(results.single.status, WebViewDownloadStatus.completed);
      expect(results.single.path, r'C:\chosen\saved.txt');
    },
  );

  test(
    'download handler failures cancel instead of replaying navigation',
    () async {
      final loaded = <String>[];
      _mockWindowsWebViewCreation(onLoadUrl: loaded.add);
      final controller = _createWindowsController(
        const PlatformWebViewControllerCreationParams(),
      );
      final results = <WebViewDownloadResult>[];
      await controller.setDownloadDelegate(
        WebViewDownloadDelegate(
          onDownloadRequest: (_) => throw StateError('host refused'),
          onDownloadResult: results.add,
        ),
      );
      final decision =
          await _invokeWindowsWebViewMethod(
                'downloadRequested',
                <String, Object?>{
                  'id': 'bad',
                  'url': 'https://example.test/attachment',
                },
              )
              as Map;
      expect(decision['action'], 'cancel');
      expect(decision['errorCode'], 'download_decision_failed');
      await _emitWindowsWebViewEvent(<String, Object?>{
        'type': 'downloadEvent',
        'value': <String, Object?>{
          'id': 'bad',
          'managed': true,
          'kind': 4,
          'url': 'https://example.test/attachment',
          'resultFilePath': '',
          'bytesReceived': 0,
          'totalBytesToReceive': -1,
          'errorCode': 'download_decision_failed',
          'description': 'host refused',
        },
      });
      expect(results.single.status, WebViewDownloadStatus.failed);
      expect(loaded, isEmpty);
    },
  );

  test(
    'removing delegate cancels pending native decisions without losing owner',
    () async {
      final controller = _createWindowsController(
        const PlatformWebViewControllerCreationParams(),
      );
      final ready = Completer<void>();
      final choice = Completer<WebViewDownloadDecision>();
      final results = <WebViewDownloadResult>[];
      await controller.setDownloadDelegate(
        WebViewDownloadDelegate(
          onDownloadRequest: (_) {
            ready.complete();
            return choice.future;
          },
          onDownloadResult: results.add,
        ),
      );
      final response = _invokeWindowsWebViewMethod(
        'downloadRequested',
        <String, Object?>{'id': 'pending', 'url': 'https://example.test/file'},
      );
      await ready.future;
      await controller.setDownloadDelegate(null);
      await _emitWindowsWebViewEvent(<String, Object?>{
        'type': 'downloadEvent',
        'value': <String, Object?>{
          'id': 'pending',
          'managed': true,
          'kind': 3,
          'url': 'https://example.test/file',
          'resultFilePath': '',
          'bytesReceived': 0,
          'totalBytesToReceive': -1,
        },
      });
      expect((await response as Map)['action'], 'cancel');
      expect(results.single.status, WebViewDownloadStatus.cancelled);
      choice.complete(const WebViewDownloadDecision.platformDefault());
    },
  );

  test(
    'dispose cancels a pending download without waiting for host UI',
    () async {
      final controller = _createWindowsController(
        const PlatformWebViewControllerCreationParams(),
      );
      final ready = Completer<void>();
      final choice = Completer<WebViewDownloadDecision>();
      final results = <WebViewDownloadResult>[];
      await controller.setDownloadDelegate(
        WebViewDownloadDelegate(
          onDownloadRequest: (_) {
            ready.complete();
            return choice.future;
          },
          onDownloadResult: results.add,
        ),
      );
      final response = _invokeWindowsWebViewMethod(
        'downloadRequested',
        <String, Object?>{'id': 'dispose', 'url': 'https://example.test/file'},
      );
      await ready.future;
      await controller.dispose();
      expect((await response as Map)['action'], 'cancel');
      expect(results.single.status, WebViewDownloadStatus.cancelled);
      choice.complete(const WebViewDownloadDecision.platformDefault());
    },
  );

  _widgetTest('synchronizes native focus without refocusing the page', (
    tester,
  ) async {
    final requests = <(bool, int)>[];
    _mockWindowsWebViewCreation(
      onSetFocus: (focused, reason) => requests.add((focused, reason)),
    );
    final controller = _createNativeController();
    await controller.initialize();
    final inputFocus = FocusNode();
    addTearDown(inputFocus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              TextField(focusNode: inputFocus, autofocus: true),
              Expanded(child: native_webview.Webview(controller)),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(inputFocus.hasFocus, isTrue);
    requests.clear();

    await _emitWindowsWebViewEvent(<String, Object?>{
      'type': 'focusChanged',
      'value': true,
    });
    await tester.pump();
    expect(inputFocus.hasFocus, isFalse);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Windows WebView');
    expect(requests, isEmpty);

    inputFocus.requestFocus();
    await tester.pump();
    expect(requests, <(bool, int)>[(false, 0)]);
  });

  for (final bool backwards in <bool>[false, true]) {
    _widgetTest(
      'traverses between Flutter and WebView (backwards: $backwards)',
      (tester) async {
        final requests = <(bool, int)>[];
        _mockWindowsWebViewCreation(
          onSetFocus: (focused, reason) => requests.add((focused, reason)),
        );
        final controller = _createNativeController();
        await controller.initialize();
        final before = FocusNode();
        final after = FocusNode();
        addTearDown(before.dispose);
        addTearDown(after.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: <Widget>[
                  TextField(focusNode: before, autofocus: !backwards),
                  Expanded(child: native_webview.Webview(controller)),
                  TextField(focusNode: after, autofocus: backwards),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (backwards) {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        }
        await tester.sendKeyDownEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'Windows WebView',
        );
        expect(requests.last, (true, backwards ? 2 : 1));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.tab);
        if (backwards) {
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        }
        // Windows parks Flutter focus while a native child owns keyboard input.
        FocusManager.instance.rootScope.requestScopeFocus();
        await tester.pump();
        final requestCount = requests.length;
        await _emitWindowsWebViewEvent(<String, Object?>{
          'type': 'focusChanged',
          'value': true,
        });
        await tester.pump();
        expect(
          FocusManager.instance.primaryFocus,
          FocusManager.instance.rootScope,
        );
        expect(requests, hasLength(requestCount));

        await _emitWindowsWebViewEvent(<String, Object?>{
          'type': 'moveFocusRequested',
          'value': backwards,
        });
        await tester.pump();
        expect((backwards ? before : after).hasFocus, isTrue);
        expect(requests.last, (false, 0));
      },
    );
  }

  _widgetTest(
    'hidden WebViews release focus and ignore delayed native focus events',
    (tester) async {
      final requests = <(bool, int)>[];
      _mockWindowsWebViewCreation(
        onSetFocus: (focused, reason) => requests.add((focused, reason)),
      );
      final controller = _createNativeController();
      await controller.initialize();
      final visible = ValueNotifier<bool>(true);
      addTearDown(visible.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: visible,
            builder: (context, value, child) =>
                Offstage(offstage: !value, child: child),
            child: native_webview.Webview(controller),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _emitWindowsWebViewEvent(<String, Object?>{
        'type': 'focusChanged',
        'value': true,
      });
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Windows WebView');

      visible.value = false;
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        isNot('Windows WebView'),
      );
      expect(requests.last.$1, isFalse);
      await _emitWindowsWebViewEvent(<String, Object?>{
        'type': 'focusChanged',
        'value': true,
      });
      await tester.pump();
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        isNot('Windows WebView'),
      );
      visible.value = true;
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        isNot('Windows WebView'),
      );
      requests.clear();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.tab);
      expect(requests, <(bool, int)>[(true, 1)]);

      requests.clear();
      await _emitWindowsWebViewEvent(<String, Object?>{
        'type': 'focusChanged',
        'value': true,
      });
      await _emitWindowsWebViewEvent(<String, Object?>{
        'type': 'moveFocusRequested',
        'value': false,
      });
      await tester.pump();
      // With no other focusable controls, Tab wraps inside this WebView.
      expect(requests, <(bool, int)>[(true, 1)]);
    },
  );

  test('creates Windows platform implementation objects', () {
    final platform = WindowsWebViewPlatform();
    final controller = platform.createPlatformWebViewController(
      const PlatformWebViewControllerCreationParams(),
    );
    expect(controller, isA<WindowsWebViewController>());
    _controllerDisposals.add(controller.dispose);
    expect(
      platform.createPlatformNavigationDelegate(
        const PlatformNavigationDelegateCreationParams(),
      ),
      isA<WindowsNavigationDelegate>(),
    );
    expect(
      platform.createPlatformWebViewWidget(
        PlatformWebViewWidgetCreationParams(
          controller: _createWindowsController(
            const PlatformWebViewControllerCreationParams(),
          ),
        ),
      ),
      isA<WindowsWebViewWidget>(),
    );
    expect(
      platform.createPlatformCookieManager(
        const PlatformWebViewCookieManagerCreationParams(),
      ),
      isA<WindowsWebViewCookieManager>(),
    );
    expect(
      platform.createPlatformWebViewDataManager(
        const PlatformWebViewDataManagerCreationParams(),
      ),
      isA<WindowsWebViewDataManager>(),
    );
  });

  test(
    'reports WebView2 website-data coverage without creating a renderer',
    () async {
      var clearCalls = 0;
      var createCalls = 0;
      WindowsEnvironmentOptions? environmentOptions;
      _mockWindowsWebViewCreation(
        beforeCreateWebView: () async => createCalls += 1,
        onEnsureEnvironment: (WindowsEnvironmentOptions options) {
          environmentOptions = options;
        },
        onClearAllWebsiteData: () {
          clearCalls += 1;
          return true;
        },
      );
      final WindowsWebViewDataManager manager = WindowsWebViewDataManager(
        const PlatformWebViewDataManagerCreationParams(),
      );

      final WebViewDataClearingResult result = await manager
          .clearAllWebsiteData();

      expect(result.isComplete, isFalse);
      expect(result.clearedDataTypes, <WebViewDataType>{
        WebViewDataType.cookies,
        WebViewDataType.cache,
        WebViewDataType.localStorage,
        WebViewDataType.indexedDb,
        WebViewDataType.webSql,
        WebViewDataType.cacheStorage,
      });
      expect(result.unsupportedDataTypes, <WebViewDataType>{
        WebViewDataType.sessionStorage,
        WebViewDataType.serviceWorkers,
      });
      expect(result.failures, isEmpty);
      expect(clearCalls, 1);
      expect(createCalls, 0);
      expect(environmentOptions, isNotNull);
      expect(environmentOptions!.userDataPath, isNull);
      expect(environmentOptions!.browserExePath, isNull);
      expect(environmentOptions!.additionalArguments, isNull);
    },
  );

  test('website-data manager forwards custom environment options', () async {
    WindowsEnvironmentOptions? environmentOptions;
    _mockWindowsWebViewCreation(
      onEnsureEnvironment: (WindowsEnvironmentOptions options) {
        environmentOptions = options;
      },
    );
    final WindowsWebViewDataManager manager = WindowsWebViewDataManager(
      const WindowsWebViewDataManagerCreationParams(
        userDataPath: r'C:\AppData\WebView2',
        browserExePath: r'C:\Runtime',
        additionalArguments: '--disable-features=Example',
      ),
    );

    await manager.clearAllWebsiteData();

    expect(environmentOptions?.userDataPath, r'C:\AppData\WebView2');
    expect(environmentOptions?.browserExePath, r'C:\Runtime');
    expect(
      environmentOptions?.additionalArguments,
      '--disable-features=Example',
    );
  });

  test('website-data configuration conflicts do not clear data', () async {
    var clearCalls = 0;
    var createCalls = 0;
    _mockWindowsWebViewCreation(
      beforeCreateWebView: () async => createCalls += 1,
      ensureEnvironmentFailureCode: 'environment_configuration_conflict',
      onClearAllWebsiteData: () {
        clearCalls += 1;
        return true;
      },
    );
    final manager = WindowsWebViewDataManager(
      const WindowsWebViewDataManagerCreationParams(
        userDataPath: r'C:\OtherProfile',
      ),
    );

    final result = await manager.clearAllWebsiteData();

    expect(clearCalls, 0);
    expect(createCalls, 0);
    expect(result.clearedDataTypes, isEmpty);
    expect(result.failures, hasLength(6));
    expect(
      result.failures.values,
      everyElement(contains('environment_configuration_conflict')),
    );
  });

  test(
    'origin-data queries use the configured environment before creating a view',
    () async {
      final calls = <String>[];
      WindowsEnvironmentOptions? environmentOptions;
      _mockWindowsWebViewCreation(
        onEnsureEnvironment: (options) {
          calls.add('ensure');
          environmentOptions = options;
        },
        beforeCreateWebView: () async => calls.add('create'),
        onDisposeWebView: () => calls.add('dispose'),
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final channel = MethodChannel(
        '$windowsWebViewChannelPrefix/$_activeMockTextureId',
      );
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'queryOriginData');
        expect(jsonDecode(call.arguments as String), {
          'origin': 'https://example.test',
        });
        calls.add('query');
        return jsonEncode({
          'usageBreakdown': [
            {'storageType': 'local_storage', 'usage': 42},
          ],
        });
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final manager = WindowsWebViewDataManager(
        const WindowsWebViewDataManagerCreationParams(
          userDataPath: r'C:\AppData\WebView2',
          browserExePath: r'C:\Runtime',
          additionalArguments: '--disable-features=Example',
        ),
      );

      final records = await manager.getWebsiteDataRecords(
        target: WebViewDataTarget.origin(Uri.parse('https://example.test')),
        dataTypes: {WebViewDataType.localStorage},
      );

      expect(calls, ['ensure', 'create', 'query', 'dispose']);
      expect(environmentOptions?.userDataPath, r'C:\AppData\WebView2');
      expect(environmentOptions?.browserExePath, r'C:\Runtime');
      expect(
        environmentOptions?.additionalArguments,
        '--disable-features=Example',
      );
      expect(records?.single.sizeBytes, 42);
    },
  );

  test(
    'origin-data configuration conflicts do not create or query a view',
    () async {
      var created = 0;
      _mockWindowsWebViewCreation(
        ensureEnvironmentFailureCode: 'environment_configuration_conflict',
        beforeCreateWebView: () async => created++,
      );
      final manager = WindowsWebViewDataManager(
        const WindowsWebViewDataManagerCreationParams(
          userDataPath: r'C:\OtherProfile',
        ),
      );

      final records = await manager.getWebsiteDataRecords(
        target: WebViewDataTarget.origin(Uri.parse('https://example.test')),
      );

      expect(created, 0);
      expect(records, isNull);
    },
  );

  test('website-data consumers wait for initialization failure', () async {
    final initialization = Completer<void>();
    final requested = Completer<void>();
    var ensureCalls = 0;
    var clearCalls = 0;
    _mockWindowsWebViewCreation(
      beforeEnsureEnvironment: () => initialization.future,
      onEnsureEnvironment: (_) {
        ensureCalls += 1;
        if (ensureCalls == 2) requested.complete();
      },
      ensureEnvironmentFailureCode: 'environment_creation_failed',
      onClearAllWebsiteData: () {
        clearCalls += 1;
        return true;
      },
    );
    final first = WindowsWebViewDataManager(
      const PlatformWebViewDataManagerCreationParams(),
    ).clearAllWebsiteData();
    final second = WindowsWebViewDataManager(
      const PlatformWebViewDataManagerCreationParams(),
    ).clearAllWebsiteData();
    await requested.future;
    expect(clearCalls, 0);

    initialization.complete();
    final results = await Future.wait(<Future<WebViewDataClearingResult>>[
      first,
      second,
    ]);

    expect(clearCalls, 0);
    for (final result in results) {
      expect(result.clearedDataTypes, isEmpty);
      expect(result.failures, hasLength(6));
      expect(
        result.failures.values,
        everyElement(contains('environment_creation_failed')),
      );
    }
  });

  test(
    'ordinary cookie managers share a live store without requesting default options',
    () async {
      var ensureCalls = 0;
      var createCalls = 0;
      var disposeCalls = 0;
      _mockWindowsWebViewCreation(
        beforeCreateWebView: () async => createCalls += 1,
        onEnsureEnvironment: (_) => ensureCalls += 1,
        onClearCookies: () => true,
        onDisposeWebView: () => disposeCalls += 1,
      );
      final manager = WindowsWebViewCookieManager(
        const PlatformWebViewCookieManagerCreationParams(),
      );

      expect(await manager.clearCookies(), isTrue);

      expect(ensureCalls, 0);
      expect(createCalls, 1);
      expect(disposeCalls, 0);
      final second = WindowsWebViewCookieManager(
        const PlatformWebViewCookieManagerCreationParams(),
      );
      await second.clearCookies();
      expect(createCalls, 1);
      await WindowsWebViewCookieManager.resetSharedCookieController();
      expect(disposeCalls, 1);
    },
  );

  test('failed ordinary cookie-store initialization can be retried', () async {
    var attempts = 0;
    _mockWindowsWebViewCreation(
      beforeCreateWebView: () async {
        if (++attempts == 1) throw PlatformException(code: 'creation_failed');
      },
    );
    final manager = WindowsWebViewCookieManager(
      const PlatformWebViewCookieManagerCreationParams(),
    );
    await expectLater(
      manager.clearCookies(),
      throwsA(isA<PlatformException>()),
    );
    await manager.clearCookies();
    expect(attempts, 2);
  });

  test(
    'reports website-data clearing as unsupported on old runtimes',
    () async {
      _mockWindowsWebViewCreation(onClearAllWebsiteData: () => false);
      final WindowsWebViewDataManager manager = WindowsWebViewDataManager(
        const PlatformWebViewDataManagerCreationParams(),
      );

      final WebViewDataClearingResult result = await manager
          .clearAllWebsiteData();

      expect(result.clearedDataTypes, isEmpty);
      expect(result.failures, isEmpty);
      expect(result.unsupportedDataTypes, WebViewDataType.values.toSet());
    },
  );

  test('keeps unsupported types distinct from clearing failures', () async {
    _mockWindowsWebViewCreation(
      clearAllWebsiteDataFailureCode: 'website_data_clearing_failed',
    );
    final WindowsWebViewDataManager manager = WindowsWebViewDataManager(
      const PlatformWebViewDataManagerCreationParams(),
    );

    final WebViewDataClearingResult result = await manager
        .clearAllWebsiteData();

    expect(result.clearedDataTypes, isEmpty);
    expect(result.unsupportedDataTypes, <WebViewDataType>{
      WebViewDataType.sessionStorage,
      WebViewDataType.serviceWorkers,
    });
    expect(result.failures.keys.toSet(), <WebViewDataType>{
      WebViewDataType.cookies,
      WebViewDataType.cache,
      WebViewDataType.localStorage,
      WebViewDataType.indexedDb,
      WebViewDataType.webSql,
      WebViewDataType.cacheStorage,
    });
  });

  test('invokes asynchronous JavaScript and correlates its result', () async {
    String? invocationScript;
    _mockWindowsWebViewCreation(
      onExecuteScript: (String script) {
        invocationScript = script;
        return 'null';
      },
    );
    final WindowsWebViewController controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );

    final Future<Object?> result = controller.callAsyncJavaScript(
      JavaScriptInvocationParams(
        functionBody: 'return value + 1;',
        arguments: const <String, Object?>{'value': 6},
      ),
    );
    await _flushAsyncEvents();
    final String identifier = RegExp(
      r'const __identifier="([^"]+)"',
    ).firstMatch(invocationScript!)!.group(1)!;
    expect(invocationScript, isNot(contains('AsyncFunction')));
    await _emitWindowsWebViewEvent(<String, Object?>{
      'type': 'webMessageReceived',
      'value': jsonEncode(<String, Object?>{
        '__windows_webview_all_type': 'asyncJavaScript',
        'identifier': 42,
        'success': true,
        'value': 'ignored',
      }),
    });
    await _emitWindowsWebViewEvent(<String, Object?>{
      'type': 'webMessageReceived',
      'value': jsonEncode(<String, Object?>{
        '__windows_webview_all_type': 'asyncJavaScript',
        'identifier': identifier,
        'success': true,
        'value': 7,
      }),
    });

    await expectLater(result, completion(7));
  });

  test(
    'a javaScript channel message names the document WebView2 reports, as the main frame',
    () async {
      _mockWindowsWebViewCreation();
      final WindowsWebViewController controller = _createWindowsController(
        const PlatformWebViewControllerCreationParams(),
      );
      final received = <JavaScriptMessage>[];
      await controller.addJavaScriptChannel(
        JavaScriptChannelParams(
          name: 'Bridge',
          onMessageReceived: received.add,
        ),
      );

      await _emitWindowsWebViewEvent(<String, Object?>{
        'type': 'webMessageReceived',
        'value': jsonEncode(<String, Object?>{
          '__windows_webview_all_type': 'javascriptChannel',
          'channelName': 'Bridge',
          'message': 'hi',
        }),
        'source': 'https://a.example/page',
      });
      await _flushAsyncEvents();

      expect(received, hasLength(1));
      expect(received.single.message, 'hi');
      expect(received.single.sourceUrl, 'https://a.example/page');
      expect(received.single.isMainFrame, isTrue);
    },
  );

  for (final Object? source in <Object?>[null, '', 42]) {
    test('a channel message with unavailable source ($source) is still from '
        'the main frame', () async {
      final WindowsWebViewController controller = _createWindowsController(
        const PlatformWebViewControllerCreationParams(),
      );
      final received = <JavaScriptMessage>[];
      await controller.addJavaScriptChannel(
        JavaScriptChannelParams(
          name: 'Bridge',
          onMessageReceived: received.add,
        ),
      );

      await _emitWindowsWebViewEvent(<String, Object?>{
        'type': 'webMessageReceived',
        'value': jsonEncode(<String, Object?>{
          '__windows_webview_all_type': 'javascriptChannel',
          'channelName': 'Bridge',
          'message': 'hi',
        }),
        if (source != null) 'source': source,
      });
      await _flushAsyncEvents();

      expect(received, hasLength(1));
      expect(received.single.message, 'hi');
      expect(received.single.sourceUrl, isNull);
      expect(received.single.isMainFrame, isTrue);
    });
  }

  test('channel sender metadata comes from the native event, not the payload '
      'or current URL', () async {
    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );
    final received = <JavaScriptMessage>[];
    await controller.addJavaScriptChannel(
      JavaScriptChannelParams(name: 'Bridge', onMessageReceived: received.add),
    );
    await _emitWindowsWebViewEvent(<String, Object?>{
      'type': 'urlChanged',
      'value': 'https://current.example/next',
    });
    for (final String? source in <String?>[
      'https://sender.example/old',
      null,
    ]) {
      await _emitWindowsWebViewEvent(<String, Object?>{
        'type': 'webMessageReceived',
        'value': jsonEncode(<String, Object?>{
          '__windows_webview_all_type': 'javascriptChannel',
          'channelName': 'Bridge',
          'message': 'hi',
          'source': 'https://forged.example/',
          'sourceUrl': 'https://forged.example/',
          'isMainFrame': false,
        }),
        if (source != null) 'source': source,
      });
    }
    await _flushAsyncEvents();

    expect(await controller.currentUrl(), 'https://current.example/next');
    expect(received.map((message) => message.sourceUrl), <String?>[
      'https://sender.example/old',
      null,
    ]);
    expect(received.every((message) => message.isMainFrame == true), isTrue);
  });

  test('registers and removes document-start user scripts', () async {
    final List<String> addedScripts = <String>[];
    final List<String> removedScripts = <String>[];
    _mockWindowsWebViewCreation(
      onAddScript: (String script) {
        addedScripts.add(script);
        return 'native-${addedScripts.length}';
      },
      onRemoveScript: removedScripts.add,
    );
    final WindowsWebViewController controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );

    expect(
      await controller.isUserScriptInjectionSupported(
        WebViewUserScriptInjectionTime.documentStart,
      ),
      isTrue,
    );
    final String identifier = await controller.addUserScript(
      const WebViewUserScript(source: 'window.provider = {};'),
    );
    await Future.wait<void>(<Future<void>>[
      controller.removeUserScript(identifier),
      controller.removeUserScript(identifier),
    ]);

    expect(addedScripts.single, contains('window.provider = {};'));
    expect(addedScripts.single, contains('globalThis.top !== globalThis'));
    expect(addedScripts.single, contains('}).call(globalThis);'));
    expect(removedScripts, <String>['native-1']);
  });

  test('native controller releases its WebView exactly once', () async {
    var disposeCallCount = 0;
    _mockWindowsWebViewCreation(
      onDisposeWebView: () {
        disposeCallCount++;
      },
    );
    final native_webview.WebviewController controller =
        _createNativeController();

    await controller.initialize();
    await controller.dispose();
    await controller.dispose();

    expect(disposeCallCount, 1);
  });

  test('platform controller releases its WebView exactly once', () async {
    var disposeCallCount = 0;
    _mockWindowsWebViewCreation(
      onDisposeWebView: () {
        disposeCallCount++;
      },
    );
    final WindowsWebViewController controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );

    await controller.currentUrl();
    await controller.dispose();
    await controller.dispose();

    expect(disposeCallCount, 1);
    await expectLater(controller.reload(), throwsStateError);
  });

  test('platform controller can be disposed while initializing', () async {
    final Completer<void> creationGate = Completer<void>();
    var disposeCallCount = 0;
    _mockWindowsWebViewCreation(
      beforeCreateWebView: () => creationGate.future,
      onDisposeWebView: () {
        disposeCallCount++;
      },
    );
    final WindowsWebViewController controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );

    final Future<void> disposeFuture = controller.dispose();
    creationGate.complete();
    await disposeFuture;

    expect(disposeCallCount, 1);
    await expectLater(controller.currentUrl(), throwsStateError);
  });

  test('native controller unregisters callbacks and closes streams', () async {
    final native_webview.WebviewController controller =
        _createNativeController();
    final List<Future<void>> streamDoneFutures = <Future<void>>[
      controller.url.drain<void>(),
      controller.loadingState.drain<void>(),
      controller.onDownloadEvent.drain<void>(),
      controller.onLoadError.drain<void>(),
      controller.httpResponseError.drain<void>(),
      controller.historyChanged.drain<void>(),
      controller.securityStateChanged.drain<void>(),
      controller.title.drain<void>(),
      controller.webMessage.drain<void>(),
      controller.webMessageWithSource.drain<void>(),
      controller.containsFullScreenElementChanged.drain<void>(),
    ];

    await controller.initialize();
    await controller.dispose();
    await Future.wait<void>(streamDoneFutures);

    final ByteData? response = await _sendWindowsWebViewMethod(
      'permissionRequested',
      <String, Object?>{
        'url': 'https://example.test/camera',
        'permissionKind': native_types.WebviewPermissionKind.camera.index,
        'isUserInitiated': true,
      },
    );
    expect(response, isNull);
  });

  for (final String? activeStream in <String?>[null, 'legacy', 'withSource']) {
    test('unread message streams do not buffer values or errors '
        '(active stream: $activeStream)', () async {
      final native_webview.WebviewController controller =
          _createNativeController();
      await controller.initialize();

      final legacyValues = <dynamic>[];
      final sourceValues = <({dynamic value, String? source})>[];
      final legacyErrors = <Object>[];
      final sourceErrors = <Object>[];
      StreamSubscription<dynamic>? legacySubscription;
      StreamSubscription<({dynamic value, String? source})>? sourceSubscription;
      if (activeStream == 'legacy') {
        legacySubscription = controller.webMessage.listen(
          legacyValues.add,
          onError: legacyErrors.add,
        );
      } else if (activeStream == 'withSource') {
        sourceSubscription = controller.webMessageWithSource.listen(
          sourceValues.add,
          onError: sourceErrors.add,
        );
      }

      await _emitWindowsWebViewEvent(<String, Object?>{
        'type': 'webMessageReceived',
        'value': 'not JSON',
      });
      for (var i = 0; i < 500; i++) {
        await _emitWindowsWebViewEvent(<String, Object?>{
          'type': 'webMessageReceived',
          'value': jsonEncode(i),
        });
      }
      await _flushAsyncEvents();

      legacySubscription ??= controller.webMessage.listen(
        legacyValues.add,
        onError: legacyErrors.add,
      );
      sourceSubscription ??= controller.webMessageWithSource.listen(
        sourceValues.add,
        onError: sourceErrors.add,
      );
      await _flushAsyncEvents();

      final expectedValues = List<int>.generate(500, (int index) => index);
      expect(legacyValues, activeStream == 'legacy' ? expectedValues : isEmpty);
      expect(
        sourceValues.map((event) => event.value),
        activeStream == 'withSource' ? expectedValues : isEmpty,
      );
      expect(
        legacyErrors,
        activeStream == 'legacy' ? <Matcher>[isA<FormatException>()] : isEmpty,
      );
      expect(
        sourceErrors,
        activeStream == 'withSource'
            ? <Matcher>[isA<FormatException>()]
            : isEmpty,
      );

      // A late listener still receives new messages after the discarded burst.
      await _emitWindowsWebViewEvent(<String, Object?>{
        'type': 'webMessageReceived',
        'value': '500',
        'source': 'https://sender.example/page',
      });
      await _flushAsyncEvents();
      expect(legacyValues.last, 500);
      expect(legacyValues, hasLength(activeStream == 'legacy' ? 501 : 1));
      expect(sourceValues.last, (
        value: 500,
        source: 'https://sender.example/page',
      ));
      expect(sourceValues, hasLength(activeStream == 'withSource' ? 501 : 1));

      await legacySubscription.cancel();
      await sourceSubscription.cancel();
    });
  }

  test('both message streams recover from a decoding error and tolerate '
      'invalid source metadata without duplicating messages', () async {
    final controller = _createNativeController();
    await controller.initialize();
    final legacyValues = <dynamic>[];
    final sourceValues = <({dynamic value, String? source})>[];
    final legacyErrors = <(Object, StackTrace)>[];
    final sourceErrors = <(Object, StackTrace)>[];
    final legacySubscription = controller.webMessage.listen(
      legacyValues.add,
      onError: (Object error, StackTrace stackTrace) {
        legacyErrors.add((error, stackTrace));
      },
    );
    final sourceSubscription = controller.webMessageWithSource.listen(
      sourceValues.add,
      onError: (Object error, StackTrace stackTrace) {
        sourceErrors.add((error, stackTrace));
      },
    );

    await _emitWindowsWebViewEvent(<String, Object?>{
      'type': 'webMessageReceived',
      'value': 'not JSON',
    });
    for (final Object? source in <Object?>[
      42,
      '',
      null,
      'https://sender.example/',
    ]) {
      await _emitWindowsWebViewEvent(<String, Object?>{
        'type': 'webMessageReceived',
        'value': jsonEncode(<String, Object?>{'text': 'hi'}),
        if (source != null) 'source': source,
      });
    }
    await _flushAsyncEvents();

    expect(legacyErrors, hasLength(1));
    expect(sourceErrors, hasLength(1));
    expect(legacyErrors.single.$1, isA<FormatException>());
    expect(sourceErrors.single.$1, same(legacyErrors.single.$1));
    expect(sourceErrors.single.$2, same(legacyErrors.single.$2));
    expect(legacyErrors.single.$2.toString(), isNotEmpty);
    expect(
      legacyValues,
      List<Map<String, Object?>>.filled(4, <String, Object?>{'text': 'hi'}),
    );
    expect(sourceValues.map((event) => event.value), legacyValues);
    expect(sourceValues.map((event) => event.source), <String?>[
      null,
      null,
      null,
      'https://sender.example/',
    ]);

    await legacySubscription.cancel();
    await sourceSubscription.cancel();
  });

  test('native controller can retry after an initialization failure', () async {
    _mockWindowsWebViewCreation(creationFailureCount: 1);
    final native_webview.WebviewController controller =
        _createNativeController();

    await expectLater(
      controller.initialize(),
      throwsA(
        isA<PlatformException>().having(
          (PlatformException error) => error.code,
          'code',
          'environment_creation_failed',
        ),
      ),
    );
    await controller.initialize();
    await controller.dispose();
  });

  _widgetTest('native surface attachment follows the widget lifecycle', (
    WidgetTester tester,
  ) async {
    final List<bool> attachmentStates = <bool>[];
    _mockWindowsWebViewCreation(onSetSurfaceAttached: attachmentStates.add);
    final native_webview.WebviewController controller =
        _createNativeController();
    await controller.initialize();

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 320,
          height: 240,
          child: native_webview.Webview(controller),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(attachmentStates, <bool>[true]);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(attachmentStates, <bool>[true, false]);
  });

  _widgetTest('native surface detaches when an ancestor stops painting', (
    WidgetTester tester,
  ) async {
    final List<bool> attachmentStates = <bool>[];
    _mockWindowsWebViewCreation(onSetSurfaceAttached: attachmentStates.add);
    final native_webview.WebviewController controller =
        _createNativeController();
    await controller.initialize();
    double opacity = 1;

    Widget buildWebView() {
      return Directionality(
        textDirection: TextDirection.ltr,
        child: Opacity(
          opacity: opacity,
          child: SizedBox(
            width: 320,
            height: 240,
            child: native_webview.Webview(controller),
          ),
        ),
      );
    }

    await tester.pumpWidget(buildWebView());
    await tester.pump();
    expect(attachmentStates, <bool>[true]);

    opacity = 0;
    await tester.pumpWidget(buildWebView());
    await tester.pump();
    expect(attachmentStates, <bool>[true, false]);

    opacity = 1;
    await tester.pumpWidget(buildWebView());
    await tester.pump();
    expect(attachmentStates, <bool>[true, false, true]);
  });

  for (final duration in <Duration>[
    Duration.zero,
    const Duration(milliseconds: 200),
  ]) {
    _widgetTest(
      'retained surface restores after a ${duration.inMilliseconds} ms fade',
      (WidgetTester tester) async {
        final attachmentStates = <bool>[];
        _mockWindowsWebViewCreation(onSetSurfaceAttached: attachmentStates.add);
        final controller = _createNativeController();
        await controller.initialize();
        final child = RepaintBoundary(
          child: SizedBox(
            width: 320,
            height: 240,
            child: native_webview.Webview(controller),
          ),
        );
        var opacity = 0.0;

        Widget buildWebView() => Directionality(
          textDirection: TextDirection.ltr,
          child: AnimatedOpacity(
            opacity: opacity,
            duration: duration,
            child: child,
          ),
        );

        await tester.pumpWidget(buildWebView());
        await tester.pumpAndSettle();
        expect(attachmentStates, isEmpty);

        opacity = 1;
        await tester.pumpWidget(buildWebView());
        await tester.pumpAndSettle();
        final expectedStates = <bool>[true];
        expect(attachmentStates, expectedStates);

        for (var cycle = 0; cycle < 2; cycle++) {
          opacity = 0;
          await tester.pumpWidget(buildWebView());
          await tester.pumpAndSettle();
          expectedStates.add(false);
          expect(attachmentStates, expectedStates);

          opacity = 1;
          await tester.pumpWidget(buildWebView());
          await tester.pumpAndSettle();
          expectedStates.add(true);
          expect(attachmentStates, expectedStates);
        }
        expect(tester.binding.hasScheduledFrame, isFalse);
        await tester.pump();
        expect(attachmentStates, expectedStates);

        opacity = 0;
        await tester.pumpWidget(buildWebView());
        await tester.pumpAndSettle();
        expectedStates.add(false);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(attachmentStates, expectedStates);
      },
    );
  }

  _widgetTest('native surface follows the application lifecycle', (
    WidgetTester tester,
  ) async {
    final List<bool> attachmentStates = <bool>[];
    _mockWindowsWebViewCreation(onSetSurfaceAttached: attachmentStates.add);
    final native_webview.WebviewController controller =
        _createNativeController();
    await controller.initialize();
    addTearDown(() {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 320,
          height: 240,
          child: native_webview.Webview(controller),
        ),
      ),
    );
    await tester.pump();
    expect(attachmentStates, <bool>[true]);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    expect(attachmentStates, <bool>[true, false]);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();
    expect(attachmentStates, <bool>[true, false, true]);
  });

  _widgetTest(
    'button events carry current coordinates after the view moves under the pointer',
    (tester) async {
      final buttons = <WindowsPointerButtonData>[];
      _mockWindowsWebViewCreation(onSetPointerButton: buttons.add);
      final controller = _createNativeController();
      await controller.initialize();
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      final offset = ValueNotifier<Offset>(const Offset(100, 80));
      addTearDown(offset.dispose);
      final child = SizedBox(
        width: 200,
        height: 100,
        child: native_webview.Webview(controller),
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ValueListenableBuilder<Offset>(
            valueListenable: offset,
            child: child,
            builder: (_, value, child) => Stack(
              children: [
                Positioned(left: value.dx, top: value.dy, child: child!),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(const Offset(140, 110));
      offset.value = const Offset(120, 95);
      await tester.pumpAndSettle();
      await mouse.down(const Offset(140, 110));
      await mouse.up();
      await mouse.removePointer();
      await tester.pump();
      expect(buttons, hasLength(2));
      expect(buttons.map((v) => v.isDown), [true, false]);
      for (final event in buttons) {
        expect(event.position!.x, 20);
        expect(event.position!.y, 15);
      }
    },
  );

  _widgetTest(
    'native origin follows retained ancestor movement without resizing',
    (tester) async {
      final sizes = <WindowsSizeData>[];
      _mockWindowsWebViewCreation(onSetSize: sizes.add);
      final controller = _createNativeController();
      await controller.initialize();
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      final offset = ValueNotifier<Offset>(Offset.zero);
      addTearDown(offset.dispose);
      final child = RepaintBoundary(
        child: SizedBox(
          width: 200,
          height: 80,
          child: native_webview.Webview(controller),
        ),
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            children: [
              Positioned(
                left: 25,
                top: 35,
                child: ValueListenableBuilder<Offset>(
                  valueListenable: offset,
                  child: child,
                  builder: (_, value, child) =>
                      Transform.translate(offset: value, child: child),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(sizes.last.origin!.x, 50);
      expect(sizes.last.origin!.y, 70);
      final width = sizes.last.width, height = sizes.last.height;
      final count = sizes.length;
      offset.value = const Offset(45, -10);
      await tester.pumpAndSettle();
      expect(sizes.last.origin!.x, 140);
      expect(sizes.last.origin!.y, 50);
      expect(sizes.last.width, width);
      expect(sizes.last.height, height);
      expect(sizes.length, count + 1);
      await tester.pump();
      await tester.pump();
      expect(sizes.length, count + 1);
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );

  _widgetTest('native geometry includes uniform visual scale and DPI', (
    tester,
  ) async {
    final sizes = <WindowsSizeData>[];
    _mockWindowsWebViewCreation(onSetSize: sizes.add);
    final controller = _createNativeController();
    await controller.initialize();
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: [
            Positioned(
              left: 30,
              top: 20,
              child: Transform.scale(
                scale: 1.5,
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 200,
                  height: 80,
                  child: native_webview.Webview(controller),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(sizes.last.origin!.x, 60);
    expect(sizes.last.origin!.y, 40);
    expect(sizes.last.width, 200);
    expect(sizes.last.height, 80);
    expect(sizes.last.scaleFactor, 3);
  });

  _widgetTest('zero scale parks a retained view until it becomes visible', (
    tester,
  ) async {
    final attachments = <bool>[];
    _mockWindowsWebViewCreation(onSetSurfaceAttached: attachments.add);
    final controller = _createNativeController();
    await controller.initialize();
    final scale = ValueNotifier<double>(1);
    addTearDown(scale.dispose);
    final child = SizedBox(
      width: 200,
      height: 80,
      child: native_webview.Webview(controller),
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ValueListenableBuilder<double>(
          valueListenable: scale,
          child: child,
          builder: (_, value, child) =>
              Transform.scale(scale: value, child: child),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(attachments, [true]);
    scale.value = 0;
    await tester.pumpAndSettle();
    expect(attachments, [true, false]);
    scale.value = 1;
    await tester.pumpAndSettle();
    expect(attachments, [true, false, true]);
  });

  _widgetTest('pending geometry cannot attach a disposed widget', (
    tester,
  ) async {
    final held = Completer<void>();
    final sizes = <WindowsSizeData>[], attachments = <bool>[];
    _mockWindowsWebViewCreation(
      onSetSize: (value) {
        sizes.add(value);
        return held.future;
      },
      onSetSurfaceAttached: attachments.add,
    );
    final controller = _createNativeController();
    await controller.initialize();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 200,
          height: 80,
          child: native_webview.Webview(controller),
        ),
      ),
    );
    await tester.pump();
    expect(sizes, hasLength(1));
    expect(attachments, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    held.complete();
    await tester.pump();
    await tester.pump();
    expect(attachments, isEmpty);
  });

  _widgetTest('native surface updates an explicit scale factor', (
    WidgetTester tester,
  ) async {
    final List<WindowsSizeData> sizes = <WindowsSizeData>[];
    _mockWindowsWebViewCreation(onSetSize: sizes.add);
    final native_webview.WebviewController controller =
        _createNativeController();
    await controller.initialize();

    Widget buildWebView(double scaleFactor) {
      return Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 320,
          height: 240,
          child: native_webview.Webview(controller, scaleFactor: scaleFactor),
        ),
      );
    }

    await tester.pumpWidget(buildWebView(1));
    await tester.pump();
    expect(sizes, isNotEmpty);
    expect(sizes.last.scaleFactor, 1);

    sizes.clear();
    await tester.pumpWidget(buildWebView(2));
    await tester.pump();
    expect(sizes, isNotEmpty);
    expect(sizes.last.scaleFactor, 2);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  _widgetTest('native surface follows device-pixel-ratio changes', (
    WidgetTester tester,
  ) async {
    final List<WindowsSizeData> sizes = <WindowsSizeData>[];
    _mockWindowsWebViewCreation(onSetSize: sizes.add);
    final native_webview.WebviewController controller =
        _createNativeController();
    await controller.initialize();
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 320,
          height: 240,
          child: native_webview.Webview(controller),
        ),
      ),
    );
    await tester.pump();
    expect(sizes, isNotEmpty);
    expect(sizes.last.scaleFactor, 1);

    sizes.clear();
    tester.view.devicePixelRatio = 2;
    await tester.pump();
    await tester.pump();
    expect(sizes, isNotEmpty);
    expect(sizes.last.scaleFactor, 2);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  _widgetTest('native rendering errors are latched and can be retried', (
    WidgetTester tester,
  ) async {
    var sizeCalls = 0;
    _mockWindowsWebViewCreation(
      setSizeFailureCount: 1,
      onSetSize: (WindowsSizeData size) => sizeCalls += 1,
    );
    final native_webview.WebviewController controller =
        _createNativeController();
    await controller.initialize();

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 320,
          height: 240,
          child: native_webview.Webview(controller),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('WebView rendering failed.'), findsOneWidget);
    expect(find.text('Refresh'), findsOneWidget);
    expect(find.byType(Texture), findsNothing);
    expect(sizeCalls, 1);

    await tester.pump();
    await tester.pump();
    expect(sizeCalls, 1);

    await tester.tap(find.text('Refresh'));
    await tester.pump();
    await tester.pump();

    expect(find.text('WebView rendering failed.'), findsNothing);
    expect(find.byType(Texture), findsOneWidget);
    expect(sizeCalls, 2);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  _widgetTest('initialization error offers install and refresh actions', (
    WidgetTester tester,
  ) async {
    var openDownloadPageCount = 0;
    _mockWindowsWebViewCreation(
      creationFailureCount: 1,
      creationFailureCode: 'webview2_runtime_unavailable',
      onOpenWebView2DownloadPage: () {
        openDownloadPageCount += 1;
      },
    );
    final WindowsWebViewController controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );
    final WindowsWebViewWidget platformWidget = WindowsWebViewWidget(
      PlatformWebViewWidgetCreationParams(controller: controller),
    );

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 800,
          height: 600,
          child: Builder(builder: platformWidget.build),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Install Webview2'), findsOneWidget);
    expect(find.text('Refresh'), findsOneWidget);

    await tester.tap(find.text('Install Webview2'));
    await tester.pump();
    expect(openDownloadPageCount, 1);

    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();

    expect(find.text('Install Webview2'), findsNothing);
    expect(find.text('Refresh'), findsNothing);
    expect(find.byType(Texture), findsOneWidget);
  });

  _widgetTest(
    'rendering error offers refresh without a runtime install action',
    (WidgetTester tester) async {
      _mockWindowsWebViewCreation(
        creationFailureCount: 1,
        creationFailureCode: 'graphics_capture_unavailable',
        creationFailureDetails: const <Object?, Object?>{
          'stage': 'graphics_capture',
          'hresult': '0x00000001',
          'remoteSession': true,
          'webView2RuntimeVersion': '1.0.0.0',
        },
      );
      final WindowsWebViewController controller = _createWindowsController(
        const PlatformWebViewControllerCreationParams(),
      );
      final WindowsWebViewWidget platformWidget = WindowsWebViewWidget(
        PlatformWebViewWidgetCreationParams(controller: controller),
      );

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(builder: platformWidget.build),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Install Webview2'), findsNothing);
      expect(find.text('Refresh'), findsOneWidget);
      expect(
        find.textContaining('graphics_capture_unavailable'),
        findsOneWidget,
      );
    },
  );

  test('Windows and generic setters send the same literal cookie', () async {
    final manager = WindowsWebViewCookieManager(
      const PlatformWebViewCookieManagerCreationParams(),
    );
    final writes = <WindowsCookieData>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final channel = _hostApiChannel('setCookie');
    messenger.setMockMessageHandler(channel, (message) async {
      writes.add(_decodePigeonArgs(message)[1]! as WindowsCookieData);
      return _encodePigeonSuccess();
    });
    addTearDown(() => messenger.setMockMessageHandler(channel, null));

    const cookie = WebViewCookie(
      name: 'id%26x',
      value: 'a%2Bb+Ren%E9==',
      domain: 'example.test',
      isSecure: true,
      sameSite: WebViewCookieSameSite.lax,
    );
    await manager.setCookie(cookie);
    await manager.setWindowsCookie(
      WindowsWebViewCookie(
        name: cookie.name,
        value: cookie.value,
        domain: cookie.domain,
        path: cookie.path,
        isSecure: true,
        sameSite: WindowsWebViewCookieSameSite.lax,
      ),
    );
    expect(writes, hasLength(2));
    for (final write in writes) {
      expect(write.name, cookie.name);
      expect(write.value, cookie.value);
      expect(write.isSecure, isTrue);
      expect(write.sameSite, WindowsWebViewCookieSameSite.lax.index);
    }
  });

  test(
    'deletes the exact stored name, domain and path through WebView2',
    () async {
      final manager = WindowsWebViewCookieManager(
        const PlatformWebViewCookieManagerCreationParams(),
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final deletion = _hostApiChannel('deleteCookiesWithNameDomainAndPath');
      final read = _hostApiChannel('getCookies');
      final calls = <List<Object?>>[];
      messenger.setMockMessageHandler(deletion, (message) async {
        calls.add(_decodePigeonArgs(message).sublist(1));
        return _encodePigeonSuccess();
      });
      messenger.setMockMessageHandler(
        read,
        (_) async =>
            WindowsWebViewHostApi.pigeonChannelCodec.encodeMessage([[]]),
      );
      addTearDown(() {
        messenger.setMockMessageHandler(deletion, null);
        messenger.setMockMessageHandler(read, null);
      });
      await manager.deleteCookie(
        name: 'id_中',
        domain: '.example.test',
        path: '/account',
      );
      expect(calls.single, ['id_中', '.example.test', '/account']);
    },
  );

  test('rejects invalid generic cookies before native cookie calls', () async {
    final WindowsWebViewCookieManager cookieManager =
        WindowsWebViewCookieManager(
          const PlatformWebViewCookieManagerCreationParams(),
        );

    const List<WebViewCookie> invalidCookies = <WebViewCookie>[
      WebViewCookie(name: 'id', value: 'bad;value', domain: 'example.com'),
      WebViewCookie(name: 'bad name', value: 'value', domain: '', path: '/'),
      WebViewCookie(
        name: 'session',
        value: 'value',
        domain: 'example.com;bad',
        path: '/',
      ),
      WebViewCookie(
        name: 'session',
        value: 'value',
        domain: '',
        path: 'relative',
      ),
      WebViewCookie(
        name: 'session',
        value: 'value',
        domain: '',
        path: '/bad;path',
      ),
    ];

    for (final WebViewCookie cookie in invalidCookies) {
      await expectLater(
        () => cookieManager.setCookie(cookie),
        throwsA(isA<ArgumentError>()),
      );
    }
  });

  test('rejects invalid Windows cookies before native cookie calls', () async {
    final WindowsWebViewCookieManager cookieManager =
        WindowsWebViewCookieManager(
          const PlatformWebViewCookieManagerCreationParams(),
        );

    const List<WindowsWebViewCookie> invalidCookies = <WindowsWebViewCookie>[
      WindowsWebViewCookie(
        name: 'id',
        value: 'bad;value',
        domain: 'example.com',
        path: '/',
      ),
      WindowsWebViewCookie(
        name: 'bad name',
        value: 'value',
        domain: '',
        path: '/',
      ),
      WindowsWebViewCookie(
        name: 'session',
        value: 'value',
        domain: 'example.com;bad',
        path: '/',
      ),
      WindowsWebViewCookie(
        name: 'session',
        value: 'value',
        domain: '',
        path: 'relative',
      ),
      WindowsWebViewCookie(
        name: 'session',
        value: 'value',
        domain: '',
        path: '/bad;path',
      ),
    ];

    for (final WindowsWebViewCookie cookie in invalidCookies) {
      await expectLater(
        () => cookieManager.setWindowsCookie(cookie),
        throwsA(isA<ArgumentError>()),
      );
    }
  });

  test('enables and dispatches JavaScript dialog callbacks', () async {
    final dialogCallbackFlags = <List<bool>>[];
    _mockWindowsWebViewCreation(
      onSetJavaScriptDialogCallbacksEnabled:
          ({required bool alert, required bool confirm, required bool prompt}) {
            dialogCallbackFlags.add(<bool>[alert, confirm, prompt]);
          },
    );

    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );
    final alertRequests = <JavaScriptAlertDialogRequest>[];
    final confirmRequests = <JavaScriptConfirmDialogRequest>[];
    final promptRequests = <JavaScriptTextInputDialogRequest>[];

    await controller.setOnJavaScriptAlertDialog((
      JavaScriptAlertDialogRequest request,
    ) async {
      alertRequests.add(request);
    });
    await controller.setOnJavaScriptConfirmDialog((
      JavaScriptConfirmDialogRequest request,
    ) async {
      confirmRequests.add(request);
      return false;
    });
    await controller.setOnJavaScriptTextInputDialog((
      JavaScriptTextInputDialogRequest request,
    ) async {
      promptRequests.add(request);
      return 'typed value';
    });

    expect(dialogCallbackFlags, <List<bool>>[
      <bool>[true, false, false],
      <bool>[true, true, false],
      <bool>[true, true, true],
    ]);

    final Object? alertResponse = await _invokeWindowsWebViewMethod(
      'javaScriptDialogRequested',
      <String, Object?>{
        'dialogType': 'alert',
        'message': 'hello alert',
        'url': 'https://example.test/alert',
      },
    );
    expect(alertResponse, <String, Object?>{'action': 'accept'});
    expect(alertRequests, hasLength(1));
    expect(alertRequests.single.message, 'hello alert');
    expect(alertRequests.single.url, 'https://example.test/alert');

    final Object? confirmResponse = await _invokeWindowsWebViewMethod(
      'javaScriptDialogRequested',
      <String, Object?>{
        'dialogType': 'confirm',
        'message': 'continue?',
        'url': 'https://example.test/confirm',
      },
    );
    expect(confirmResponse, <String, Object?>{'action': 'cancel'});
    expect(confirmRequests, hasLength(1));
    expect(confirmRequests.single.message, 'continue?');
    expect(confirmRequests.single.url, 'https://example.test/confirm');

    final Object? promptResponse = await _invokeWindowsWebViewMethod(
      'javaScriptDialogRequested',
      <String, Object?>{
        'dialogType': 'prompt',
        'message': 'name',
        'url': 'https://example.test/prompt',
        'defaultText': 'default value',
      },
    );
    expect(promptResponse, <String, Object?>{
      'action': 'confirm',
      'text': 'typed value',
    });
    expect(promptRequests, hasLength(1));
    expect(promptRequests.single.message, 'name');
    expect(promptRequests.single.url, 'https://example.test/prompt');
    expect(promptRequests.single.defaultText, 'default value');
  });

  test(
    'dispatches HTTP auth requests through the navigation delegate',
    () async {
      final controller = _createWindowsController(
        const PlatformWebViewControllerCreationParams(),
      );
      final delegate = WindowsNavigationDelegate(
        const PlatformNavigationDelegateCreationParams(),
      );
      final requests = <HttpAuthRequest>[];

      await delegate.setOnHttpAuthRequest((HttpAuthRequest request) {
        requests.add(request);
        request.onProceed(
          const WebViewCredential(user: 'test-user', password: 'test-password'),
        );
      });
      await controller.setPlatformNavigationDelegate(delegate);

      final Object? response = await _invokeWindowsWebViewMethod(
        'httpAuthRequested',
        <String, Object?>{
          'url': 'https://secure.example.test/private',
          'challenge': 'Basic realm="Restricted Area"',
        },
      );

      expect(response, <String, Object?>{
        'action': 'proceed',
        'user': 'test-user',
        'password': 'test-password',
      });
      expect(requests, hasLength(1));
      expect(requests.single.host, 'secure.example.test');
      expect(requests.single.realm, 'Restricted Area');
    },
  );

  test('cancels HTTP auth requests without a handler', () async {
    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );
    await controller.currentUrl();

    final Object? response = await _invokeWindowsWebViewMethod(
      'httpAuthRequested',
      <String, Object?>{
        'url': 'https://secure.example.test/private',
        'challenge': 'Basic realm="Restricted Area"',
      },
    );

    expect(response, <String, Object?>{'action': 'cancel'});
  });

  test('dispatches SSL auth errors through the navigation delegate', () async {
    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );
    final delegate = WindowsNavigationDelegate(
      const PlatformNavigationDelegateCreationParams(),
    );
    final errors = <PlatformSslAuthError>[];

    await delegate.setOnSSlAuthError((PlatformSslAuthError error) {
      errors.add(error);
      unawaited(error.proceed());
    });
    await controller.setPlatformNavigationDelegate(delegate);

    final Object? response = await _invokeWindowsWebViewMethod(
      'sslAuthError',
      <String, Object?>{
        'url': 'https://expired.example.test/',
        'errorStatus': 2,
      },
    );

    expect(response, <String, Object?>{'action': 'proceed'});
    expect(errors, hasLength(1));
    expect(errors.single.certificate, isNull);
    expect(
      errors.single.description,
      contains('https://expired.example.test/'),
    );
    expect(
      errors.single.description,
      contains('WebErrorStatusCertificateExpired'),
    );
  });

  test('cancels SSL auth errors without a handler', () async {
    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );
    await controller.currentUrl();

    final Object? response = await _invokeWindowsWebViewMethod(
      'sslAuthError',
      <String, Object?>{
        'url': 'https://expired.example.test/',
        'errorStatus': 2,
      },
    );

    expect(response, <String, Object?>{'action': 'cancel'});
  });

  test('loads requests with method headers and body', () async {
    final loadRequests = <WindowsLoadRequestData>[];
    _mockWindowsWebViewCreation(onLoadRequest: loadRequests.add);

    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );
    final body = Uint8List.fromList(<int>[1, 2, 3]);

    await controller.loadRequest(
      LoadRequestParams(
        uri: Uri.parse('https://example.test/form'),
        method: LoadRequestMethod.post,
        headers: const <String, String>{
          'X-Test': 'yes',
          'Content-Type': 'application/octet-stream',
        },
        body: body,
      ),
    );

    expect(loadRequests, hasLength(1));
    expect(loadRequests.single.url, 'https://example.test/form');
    expect(loadRequests.single.method, 'POST');
    expect(
      loadRequests.single.headers,
      'X-Test: yes\r\nContent-Type: application/octet-stream\r\n',
    );
    expect(loadRequests.single.body, orderedEquals(<int>[1, 2, 3]));
  });

  test('loads files with params through virtual host mapping', () async {
    final loadUrls = <String>[];
    final mappings = <WindowsVirtualHostMappingData>[];
    _mockWindowsWebViewCreation(
      onLoadUrl: loadUrls.add,
      onSetVirtualHostNameMapping: mappings.add,
    );
    final Directory tempDir = Directory.systemTemp.createTempSync(
      'webview_all_windows_test_',
    );
    addTearDown(() {
      tempDir.deleteSync(recursive: true);
    });
    final File file = File('${tempDir.path}/index.html')
      ..writeAsStringSync('<html></html>');

    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );

    await controller.loadFileWithParams(
      LoadFileParams(absoluteFilePath: file.path),
    );

    expect(mappings, hasLength(1));
    expect(mappings.single.hostName, startsWith('app-file-'));
    expect(mappings.single.hostName, endsWith('.webview.invalid'));
    expect(
      mappings.single.path,
      File(file.resolveSymbolicLinksSync()).parent.path,
    );
    expect(mappings.single.accessKind, 0);
    expect(loadUrls, hasLength(1));
    expect(Uri.parse(loadUrls.single).host, mappings.single.hostName);
    expect(Uri.parse(loadUrls.single).path, '/index.html');
  });

  test('rejects malformed request headers before native navigation', () async {
    final loadRequests = <WindowsLoadRequestData>[];
    _mockWindowsWebViewCreation(onLoadRequest: loadRequests.add);

    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );

    await expectLater(
      () => controller.loadRequest(
        LoadRequestParams(
          uri: Uri.parse('https://example.test/'),
          headers: const <String, String>{'X-Test\r\nBad': 'value'},
        ),
      ),
      throwsA(isA<ArgumentError>()),
    );
    expect(loadRequests, isEmpty);
  });

  test('dispatches HTTP response errors from Windows events', () async {
    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );
    final delegate = WindowsNavigationDelegate(
      const PlatformNavigationDelegateCreationParams(),
    );
    final errors = <HttpResponseError>[];

    await delegate.setOnHttpError(errors.add);
    await controller.setPlatformNavigationDelegate(delegate);
    await _emitWindowsWebViewEvent(<String, Object?>{
      'type': 'httpError',
      'value': <String, Object?>{
        'url': 'https://example.test/missing',
        'method': 'POST',
        'requestHeaders': <String, Object?>{'Accept': 'text/plain'},
        'statusCode': 404,
        'responseHeaders': <String, Object?>{'Content-Type': 'text/plain'},
        'reasonPhrase': 'Not Found',
      },
    });

    expect(errors, hasLength(1));
    expect(
      errors.single.request?.uri,
      Uri.parse('https://example.test/missing'),
    );
    expect(errors.single.request, isA<WindowsWebResourceRequest>());
    final WindowsWebResourceRequest request =
        errors.single.request! as WindowsWebResourceRequest;
    expect(request.method, 'POST');
    expect(request.headers, const <String, String>{'Accept': 'text/plain'});
    expect(
      errors.single.response?.uri,
      Uri.parse('https://example.test/missing'),
    );
    expect(errors.single.response, isA<WindowsWebResourceResponse>());
    final WindowsWebResourceResponse response =
        errors.single.response! as WindowsWebResourceResponse;
    expect(errors.single.response?.statusCode, 404);
    expect(response.headers, const <String, String>{
      'Content-Type': 'text/plain',
    });
    expect(response.reasonPhrase, 'Not Found');
    expect(response.mimeType, 'text/plain');
  });

  test('dispatches web resource errors from Windows events', () async {
    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );
    final delegate = WindowsNavigationDelegate(
      const PlatformNavigationDelegateCreationParams(),
    );
    final errors = <WebResourceError>[];

    await controller.currentUrl();
    await delegate.setOnWebResourceError(errors.add);
    await controller.setPlatformNavigationDelegate(delegate);
    await _emitWindowsWebViewEvent(<String, Object?>{
      'type': 'urlChanged',
      'value': 'https://example.test/slow',
    });
    await _emitWindowsWebViewEvent(<String, Object?>{
      'type': 'onLoadError',
      'value': native_types.WebErrorStatus.WebErrorStatusTimeout.index,
    });

    expect(errors, hasLength(1));
    expect(errors.single, isA<WindowsWebResourceError>());
    final WindowsWebResourceError error =
        errors.single as WindowsWebResourceError;
    expect(
      error.errorCode,
      native_types.WebErrorStatus.WebErrorStatusTimeout.index,
    );
    expect(error.description, 'WebErrorStatusTimeout');
    expect(error.errorType, WebResourceErrorType.timeout);
    expect(error.isForMainFrame, isTrue);
    expect(error.url, 'https://example.test/slow');
  });

  test(
    'dispatches console and scroll messages from Windows web messages',
    () async {
      final List<String> addedScripts = <String>[];
      final List<String> executedScripts = <String>[];
      _mockWindowsWebViewCreation(
        onAddScript: (String script) {
          addedScripts.add(script);
          return 'script-${addedScripts.length}';
        },
        onExecuteScript: (String script) {
          executedScripts.add(script);
          return 'null';
        },
      );

      final controller = _createWindowsController(
        const PlatformWebViewControllerCreationParams(),
      );
      final List<JavaScriptConsoleMessage> consoleMessages =
          <JavaScriptConsoleMessage>[];
      final List<ScrollPositionChange> scrollChanges = <ScrollPositionChange>[];

      await controller.setOnConsoleMessage(consoleMessages.add);
      await controller.setOnScrollPositionChange(scrollChanges.add);

      expect(addedScripts, hasLength(2));
      expect(addedScripts[0], contains('__flutterWindowsConsoleHookInstalled'));
      expect(addedScripts[0], contains('function stringifyArg'));
      expect(
        addedScripts[0],
        contains('return json === undefined ? String(arg) : json'),
      );
      expect(addedScripts[0], contains('catch (_)'));
      expect(addedScripts[1], contains('__flutterWindowsScrollHookInstalled'));
      expect(addedScripts[1], contains('new MutationObserver'));
      expect(
        addedScripts[1],
        contains('.observe(document, { childList: true })'),
      );
      expect(executedScripts, <String>[addedScripts[1]]);

      await controller.setOnScrollPositionChange(null);
      await controller.setOnScrollPositionChange(scrollChanges.add);
      expect(addedScripts, hasLength(2));
      expect(executedScripts, hasLength(1));

      await _emitWindowsWebViewEvent(<String, Object?>{
        'type': 'webMessageReceived',
        'value': jsonEncode(<String, Object?>{
          '__windows_webview_all_type': 'consoleMessage',
          'level': 'warning',
          'message': 'careful',
        }),
      });
      await _emitWindowsWebViewEvent(<String, Object?>{
        'type': 'webMessageReceived',
        'value': jsonEncode(<String, Object?>{
          '__windows_webview_all_type': 'consoleMessage',
          'level': 'debug',
          'message': 'details',
        }),
      });
      await _emitWindowsWebViewEvent(<String, Object?>{
        'type': 'webMessageReceived',
        'value': jsonEncode(<String, Object?>{
          '__windows_webview_all_type': 'scrollPositionChange',
          'x': 12.5,
          'y': 34,
        }),
      });
      await _flushAsyncEvents();

      expect(consoleMessages, hasLength(2));
      expect(consoleMessages[0].level, JavaScriptLogLevel.warning);
      expect(consoleMessages[0].message, 'careful');
      expect(consoleMessages[1].level, JavaScriptLogLevel.debug);
      expect(consoleMessages[1].message, 'details');
      expect(scrollChanges, hasLength(1));
      expect(scrollChanges.single.x, 12.5);
      expect(scrollChanges.single.y, 34);
    },
  );

  test('supports and applies scrollbar visibility settings', () async {
    final addedScripts = <String>[];
    final removedScriptIds = <String>[];
    final executedScripts = <String>[];
    _mockWindowsWebViewCreation(
      onAddScript: (String script) {
        addedScripts.add(script);
        return 'script-${addedScripts.length}';
      },
      onRemoveScript: removedScriptIds.add,
      onExecuteScript: (String script) {
        executedScripts.add(script);
        return 'null';
      },
    );

    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );

    expect(controller.supportsSetScrollBarsEnabled(), isTrue);

    await controller.setVerticalScrollBarEnabled(false);
    expect(addedScripts, hasLength(1));
    expect(addedScripts.single, contains('::-webkit-scrollbar:vertical'));
    expect(
      addedScripts.single,
      isNot(contains('::-webkit-scrollbar:horizontal')),
    );
    expect(executedScripts.single, addedScripts.single);

    await controller.setHorizontalScrollBarEnabled(false);
    expect(removedScriptIds, <String>['script-1']);
    expect(addedScripts, hasLength(2));
    expect(addedScripts.last, contains('::-webkit-scrollbar:vertical'));
    expect(addedScripts.last, contains('::-webkit-scrollbar:horizontal'));

    await controller.setVerticalScrollBarEnabled(true);
    expect(removedScriptIds, <String>['script-1', 'script-2']);
    expect(addedScripts, hasLength(3));
    expect(addedScripts.last, isNot(contains('::-webkit-scrollbar:vertical')));
    expect(addedScripts.last, contains('::-webkit-scrollbar:horizontal'));

    await controller.setHorizontalScrollBarEnabled(true);
    expect(removedScriptIds, <String>['script-1', 'script-2', 'script-3']);
    expect(addedScripts, hasLength(3));
    expect(executedScripts.last, contains('if (!css)'));
  });

  test('sets JavaScript execution mode through WebView2 settings', () async {
    final javaScriptEnabledValues = <bool>[];
    _mockWindowsWebViewCreation(
      onSetJavaScriptEnabled: javaScriptEnabledValues.add,
    );

    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );

    await controller.setJavaScriptMode(JavaScriptMode.disabled);
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);

    expect(javaScriptEnabledValues, <bool>[false, true]);
  });

  test(
    'sets, resets, and reads the user agent through WebView2 settings',
    () async {
      final userAgentValues = <String?>[];
      _mockWindowsWebViewCreation(
        onSetUserAgent: userAgentValues.add,
        onGetUserAgent: () => 'DefaultWebView2/1.0',
      );

      final controller = _createWindowsController(
        const PlatformWebViewControllerCreationParams(),
      );

      await controller.setUserAgent('CustomAgent/1.0');
      expect(await controller.getUserAgent(), 'CustomAgent/1.0');

      await controller.setUserAgent(null);
      expect(await controller.getUserAgent(), 'DefaultWebView2/1.0');
      expect(userAgentValues, <String?>['CustomAgent/1.0', null]);
    },
  );

  test('clears local storage through WebView2 profile data', () async {
    var clearLocalStorageCount = 0;
    final executedScripts = <String>[];
    _mockWindowsWebViewCreation(
      onClearLocalStorage: () {
        clearLocalStorageCount += 1;
      },
      onExecuteScript: (String script) {
        executedScripts.add(script);
        return 'null';
      },
    );

    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );

    await controller.clearLocalStorage();

    expect(clearLocalStorageCount, 1);
    expect(executedScripts, isEmpty);
  });

  test('sets zoom control mode through WebView2 settings', () async {
    final zoomControlEnabledValues = <bool>[];
    _mockWindowsWebViewCreation(
      onSetZoomControlEnabled: zoomControlEnabledValues.add,
    );

    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );

    await controller.enableZoom(false);
    await controller.enableZoom(true);

    expect(zoomControlEnabledValues, <bool>[false, true]);
  });

  test(
    'sets DevTools, accelerator keys and downloads through WebView2',
    () async {
      final devToolsValues = <bool>[];
      final acceleratorKeysValues = <bool>[];
      final downloadsValues = <bool>[];
      _mockWindowsWebViewCreation(
        onSetDevToolsEnabled: devToolsValues.add,
        onSetBrowserAcceleratorKeysEnabled: acceleratorKeysValues.add,
        onSetDownloadsEnabled: downloadsValues.add,
      );

      final controller = _createWindowsController(
        const PlatformWebViewControllerCreationParams(),
      );

      await controller.setDevToolsEnabled(false);
      await controller.setDevToolsEnabled(true);
      await controller.setDevToolsEnabled(false);
      await controller.setBrowserAcceleratorKeysEnabled(false);
      await controller.setDownloadsEnabled(false);
      await controller.setDownloadsEnabled(true);

      expect(devToolsValues, <bool>[false, true, false]);
      expect(acceleratorKeysValues, <bool>[false]);
      expect(downloadsValues, <bool>[false, true]);
    },
  );

  _widgetTest(
    'WebView2 settings are re-applied after a retried initialization',
    (WidgetTester tester) async {
      final devToolsValues = <bool>[];
      final acceleratorKeysValues = <bool>[];
      final downloadsValues = <bool>[];
      _mockWindowsWebViewCreation(
        creationFailureCount: 1,
        onSetDevToolsEnabled: devToolsValues.add,
        onSetBrowserAcceleratorKeysEnabled: acceleratorKeysValues.add,
        onSetDownloadsEnabled: downloadsValues.add,
      );
      final WindowsWebViewController controller = _createWindowsController(
        const PlatformWebViewControllerCreationParams(),
      );

      // The first environment fails, so the settings cannot reach WebView2 yet;
      // they must still hold once the widget's refresh creates a new one.
      for (final Future<void> Function() apply in <Future<void> Function()>[
        () => controller.setDevToolsEnabled(false),
        () => controller.setBrowserAcceleratorKeysEnabled(false),
        () => controller.setDownloadsEnabled(false),
      ]) {
        await expectLater(apply(), throwsA(isA<PlatformException>()));
      }
      expect(devToolsValues, isEmpty);

      final WindowsWebViewWidget platformWidget = WindowsWebViewWidget(
        PlatformWebViewWidgetCreationParams(controller: controller),
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 800,
            height: 600,
            child: Builder(builder: platformWidget.build),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Refresh'));
      await tester.pumpAndSettle();

      expect(devToolsValues, <bool>[false]);
      expect(acceleratorKeysValues, <bool>[false]);
      expect(downloadsValues, <bool>[false]);
    },
  );

  _widgetTest(
    'refresh recovers a setting failure without replacing native subscriptions',
    (WidgetTester tester) async {
      var creations = 0;
      _mockWindowsWebViewCreation(
        beforeCreateWebView: () async {
          creations++;
        },
        onSetDownloadsEnabled: (bool enabled) {
          if (!enabled) throw PlatformException(code: 'not_supported');
        },
      );
      final controller = _createWindowsController(
        const WindowsWebViewControllerCreationParams(downloadsEnabled: false),
      );
      final platformWidget = WindowsWebViewWidget(
        PlatformWebViewWidgetCreationParams(controller: controller),
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 800,
            height: 600,
            child: Builder(builder: platformWidget.build),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Refresh'), findsOneWidget);
      expect(find.text('Install Webview2'), findsNothing);
      await controller.setDownloadsEnabled(true);
      await tester.tap(find.text('Refresh'));
      await tester.pumpAndSettle();
      expect(find.text('Refresh'), findsNothing);
      expect(find.byType(native_webview.Webview), findsOneWidget);
      expect(creations, 1);
    },
  );

  for (final entry in <String, PlatformWebViewControllerCreationParams>{
    'generic': const PlatformWebViewControllerCreationParams(),
    'Windows': const WindowsWebViewControllerCreationParams(),
    'converted':
        const WindowsWebViewControllerCreationParams.fromPlatformWebViewControllerCreationParams(
          PlatformWebViewControllerCreationParams(),
        ),
  }.entries) {
    test(
      '${entry.key} params disable DevTools before loading without changing other defaults',
      () async {
        final events = <String>[];
        _mockWindowsWebViewCreation(
          onSetDevToolsEnabled: (bool value) => events.add('devTools:$value'),
          onSetBrowserAcceleratorKeysEnabled: (bool value) =>
              events.add('keys:$value'),
          onSetDownloadsEnabled: (bool value) => events.add('downloads:$value'),
          onLoadRequest: (_) => events.add('load'),
        );
        final controller = _createWindowsController(entry.value);
        final request = LoadRequestParams(
          uri: Uri.parse('https://example.test'),
        );
        await controller.loadRequest(request);
        await controller.loadRequest(request);
        expect(events, <String>['devTools:false', 'load', 'load']);
      },
    );
  }

  for (final entry in <String, WindowsWebViewControllerCreationParams>{
    'Windows': const WindowsWebViewControllerCreationParams(
      devToolsEnabled: true,
    ),
    'converted':
        const WindowsWebViewControllerCreationParams.fromPlatformWebViewControllerCreationParams(
          PlatformWebViewControllerCreationParams(),
          devToolsEnabled: true,
        ),
  }.entries) {
    test(
      '${entry.key} params explicitly enable DevTools before loading',
      () async {
        final events = <String>[];
        _mockWindowsWebViewCreation(
          onSetDevToolsEnabled: (bool value) => events.add('devTools:$value'),
          onLoadRequest: (_) => events.add('load'),
        );
        final controller = _createWindowsController(entry.value);
        await controller.loadRequest(
          LoadRequestParams(uri: Uri.parse('https://example.test')),
        );
        expect(events, <String>['devTools:true', 'load']);
      },
    );
  }

  test('opens DevTools explicitly without enabling user shortcuts', () async {
    final events = <String>[];
    _mockWindowsWebViewCreation(
      onSetDevToolsEnabled: (bool value) => events.add('devTools:$value'),
      onOpenDevTools: () => events.add('open'),
    );
    final controller = _createWindowsController(
      const WindowsWebViewControllerCreationParams(),
    );
    await controller.openDevTools();
    expect(events, <String>['devTools:false', 'open']);
  });

  test('applies creation settings before the first navigation', () async {
    final events = <String>[];
    _mockWindowsWebViewCreation(
      onSetDevToolsEnabled: (bool value) => events.add('devTools:$value'),
      onSetBrowserAcceleratorKeysEnabled: (bool value) =>
          events.add('keys:$value'),
      onSetDownloadsEnabled: (bool value) => events.add('downloads:$value'),
      onLoadRequest: (_) => events.add('load'),
    );
    final controller = _createWindowsController(
      const WindowsWebViewControllerCreationParams.fromPlatformWebViewControllerCreationParams(
        PlatformWebViewControllerCreationParams(),
        devToolsEnabled: false,
        browserAcceleratorKeysEnabled: false,
        downloadsEnabled: false,
      ),
    );
    await controller.loadRequest(
      LoadRequestParams(uri: Uri.parse('https://example.test')),
    );
    expect(events, <String>[
      'devTools:false',
      'keys:false',
      'downloads:false',
      'load',
    ]);
  });

  test('serializes changes while a native setting is in flight', () async {
    final values = <bool>[];
    final started = Completer<void>();
    final release = Completer<void>();
    _mockWindowsWebViewCreation(
      onSetDownloadsEnabled: (bool value) async {
        values.add(value);
        if (value) {
          started.complete();
          await release.future;
        }
      },
    );
    final controller = _createWindowsController(
      const WindowsWebViewControllerCreationParams(),
    );
    await controller.setDownloadsEnabled(false);
    final enabling = controller.setDownloadsEnabled(true);
    await started.future;
    final disabling = controller.setDownloadsEnabled(false);
    release.complete();
    await Future.wait<void>(<Future<void>>[enabling, disabling]);
    expect(values, <bool>[false, true, false]);
  });

  test(
    'failed settings block navigation but can be corrected without recreating the WebView',
    () async {
      var creations = 0;
      var loads = 0;
      _mockWindowsWebViewCreation(
        beforeCreateWebView: () async {
          creations++;
        },
        onSetDownloadsEnabled: (bool enabled) {
          if (!enabled) {
            throw PlatformException(
              code: 'not_supported',
              details: <String, Object?>{'hresult': '0x80004002'},
            );
          }
        },
        onLoadRequest: (_) {
          loads++;
        },
      );
      final controller = _createWindowsController(
        const WindowsWebViewControllerCreationParams(downloadsEnabled: false),
      );
      final request = LoadRequestParams(uri: Uri.parse('https://example.test'));
      await expectLater(
        controller.loadRequest(request),
        throwsA(
          isA<PlatformException>()
              .having((error) => error.code, 'code', 'not_supported')
              .having((error) => error.details, 'details', <String, Object?>{
                'hresult': '0x80004002',
              }),
        ),
      );
      expect(loads, 0);
      await controller.setDownloadsEnabled(true);
      await controller.loadRequest(request);
      expect(loads, 1);
      expect(creations, 1);
    },
  );

  test('a transient setting failure can be retried', () async {
    var attempts = 0;
    _mockWindowsWebViewCreation(
      onSetDevToolsEnabled: (_) {
        if (attempts++ == 0) {
          throw PlatformException(code: 'method_failed');
        }
      },
    );
    final controller = _createWindowsController(
      const WindowsWebViewControllerCreationParams(),
    );
    await expectLater(
      controller.setDevToolsEnabled(false),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'method_failed',
        ),
      ),
    );
    await controller.setDevToolsEnabled(false);
    expect(attempts, 2);
  });

  test(
    'disposing drains in-flight settings and rejects further changes',
    () async {
      final started = Completer<void>();
      final release = Completer<void>();
      var disposed = false;
      _mockWindowsWebViewCreation(
        onSetDownloadsEnabled: (_) async {
          started.complete();
          await release.future;
        },
        onDisposeWebView: () {
          disposed = true;
        },
      );
      final controller = _createWindowsController(
        const WindowsWebViewControllerCreationParams(),
      );
      final setting = controller.setDownloadsEnabled(false);
      final failure = expectLater(setting, throwsStateError);
      await started.future;
      final disposal = controller.dispose();
      expect(disposed, isFalse);
      release.complete();
      await failure;
      await disposal;
      expect(disposed, isTrue);
      await expectLater(controller.setDownloadsEnabled(true), throwsStateError);
      await expectLater(controller.setDevToolsEnabled(true), throwsStateError);
      await expectLater(
        controller.setBrowserAcceleratorKeysEnabled(true),
        throwsStateError,
      );
    },
  );

  test(
    'dispatches Windows permission requests and returns decisions',
    () async {
      final controller = _createWindowsController(
        const PlatformWebViewControllerCreationParams(),
      );
      final requests = <PlatformWebViewPermissionRequest>[];

      await controller.setOnPlatformPermissionRequest(requests.add);

      final Future<Object?> cameraResult =
          _invokeWindowsWebViewMethod('permissionRequested', <String, Object?>{
            'url': 'https://example.test/camera',
            'permissionKind': native_types.WebviewPermissionKind.camera.index,
            'isUserInitiated': true,
          });
      await _flushAsyncEvents();
      expect(requests, hasLength(1));
      expect(requests.single.types, <WebViewPermissionResourceType>{
        WebViewPermissionResourceType.camera,
      });

      await requests.single.grant();
      await requests.single.deny();
      expect(await cameraResult, isTrue);

      final Future<Object?> microphoneResult = _invokeWindowsWebViewMethod(
        'permissionRequested',
        <String, Object?>{
          'url': 'https://example.test/microphone',
          'permissionKind': native_types.WebviewPermissionKind.microphone.index,
          'isUserInitiated': true,
        },
      );
      await _flushAsyncEvents();
      expect(requests, hasLength(2));
      expect(requests.last.types, <WebViewPermissionResourceType>{
        WebViewPermissionResourceType.microphone,
      });

      await requests.last.deny();
      await requests.last.grant();
      expect(await microphoneResult, isFalse);
    },
  );

  test(
    'uses the default Windows decision for unsupported permissions',
    () async {
      final controller = _createWindowsController(
        const PlatformWebViewControllerCreationParams(),
      );
      var callbackCalled = false;

      await controller.setOnPlatformPermissionRequest((_) {
        callbackCalled = true;
      });

      final Object? unsupportedResult = await _invokeWindowsWebViewMethod(
        'permissionRequested',
        <String, Object?>{
          'url': 'https://example.test/geolocation',
          'permissionKind':
              native_types.WebviewPermissionKind.geoLocation.index,
          'isUserInitiated': true,
        },
      );
      final Object? invalidResult = await _invokeWindowsWebViewMethod(
        'permissionRequested',
        <String, Object?>{
          'url': 'https://example.test/invalid',
          'permissionKind': 999,
          'isUserInitiated': true,
        },
      );

      expect(callbackCalled, isFalse);
      expect(unsupportedResult, isNull);
      expect(invalidResult, isNull);
    },
  );

  _widgetTest('uses safe defaults when application decisions do not complete', (
    WidgetTester tester,
  ) async {
    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );
    final delegate = WindowsNavigationDelegate(
      const PlatformNavigationDelegateCreationParams(),
    );
    final Completer<void> pendingAlert = Completer<void>();
    final Completer<bool> pendingConfirm = Completer<bool>();
    final Completer<String> pendingPrompt = Completer<String>();

    await controller.setOnJavaScriptAlertDialog((_) => pendingAlert.future);
    await controller.setOnJavaScriptConfirmDialog((_) => pendingConfirm.future);
    await controller.setOnJavaScriptTextInputDialog(
      (_) => pendingPrompt.future,
    );
    await controller.setOnPlatformPermissionRequest((_) {});
    await delegate.setOnHttpAuthRequest((_) {});
    await delegate.setOnSSlAuthError((_) {});
    await controller.setPlatformNavigationDelegate(delegate);

    final Future<Object?> dialogResult = _invokeWindowsWebViewMethod(
      'javaScriptDialogRequested',
      <String, Object?>{
        'dialogType': 'alert',
        'message': 'waiting',
        'url': 'https://example.test/dialog',
      },
    );
    final Future<Object?> confirmResult = _invokeWindowsWebViewMethod(
      'javaScriptDialogRequested',
      <String, Object?>{
        'dialogType': 'confirm',
        'message': 'waiting',
        'url': 'https://example.test/dialog',
      },
    );
    final Future<Object?> promptResult = _invokeWindowsWebViewMethod(
      'javaScriptDialogRequested',
      <String, Object?>{
        'dialogType': 'prompt',
        'message': 'waiting',
        'url': 'https://example.test/dialog',
        'defaultText': 'default',
      },
    );
    final Future<Object?> permissionResult =
        _invokeWindowsWebViewMethod('permissionRequested', <String, Object?>{
          'url': 'https://example.test/camera',
          'permissionKind': native_types.WebviewPermissionKind.camera.index,
          'isUserInitiated': true,
        });
    final Future<Object?> httpAuthResult =
        _invokeWindowsWebViewMethod('httpAuthRequested', <String, Object?>{
          'url': 'https://secure.example.test/private',
          'challenge': 'Basic realm="Restricted Area"',
        });
    final Future<Object?> sslAuthResult = _invokeWindowsWebViewMethod(
      'sslAuthError',
      <String, Object?>{
        'url': 'https://expired.example.test/',
        'errorStatus': 2,
      },
    );

    await tester.pump();
    await tester.pump(const Duration(seconds: 30));

    expect(await dialogResult, isNull);
    expect(await confirmResult, isNull);
    expect(await promptResult, isNull);
    expect(await permissionResult, isFalse);
    expect(await httpAuthResult, <String, Object?>{'action': 'cancel'});
    expect(await sslAuthResult, <String, Object?>{'action': 'cancel'});
  });

  test('uses safe defaults when decision callbacks throw', () async {
    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );
    final delegate = WindowsNavigationDelegate(
      const PlatformNavigationDelegateCreationParams(),
    );
    final DebugPrintCallback previousDebugPrint = debugPrint;
    final List<String> messages = <String>[];
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) {
        messages.add(message);
      }
    };
    addTearDown(() {
      debugPrint = previousDebugPrint;
    });

    await controller.setOnJavaScriptAlertDialog((_) {
      throw StateError('alert failure\nsecond line');
    });
    await controller.setOnPlatformPermissionRequest((_) {
      throw StateError('permission failure\nsecond line');
    });
    await delegate.setOnHttpAuthRequest((_) {
      throw StateError('HTTP auth failure\nsecond line');
    });
    await delegate.setOnSSlAuthError((_) {
      throw StateError('SSL auth failure\nsecond line');
    });
    await controller.setPlatformNavigationDelegate(delegate);

    expect(
      await _invokeWindowsWebViewMethod(
        'javaScriptDialogRequested',
        <String, Object?>{
          'dialogType': 'alert',
          'message': 'failing',
          'url': 'https://example.test/dialog',
        },
      ),
      isNull,
    );
    expect(
      await _invokeWindowsWebViewMethod(
        'permissionRequested',
        <String, Object?>{
          'url': 'https://example.test/camera',
          'permissionKind': native_types.WebviewPermissionKind.camera.index,
          'isUserInitiated': true,
        },
      ),
      isFalse,
    );
    expect(
      await _invokeWindowsWebViewMethod('httpAuthRequested', <String, Object?>{
        'url': 'https://secure.example.test/private',
        'challenge': 'Basic realm="Restricted Area"',
      }),
      <String, Object?>{'action': 'cancel'},
    );
    expect(
      await _invokeWindowsWebViewMethod('sslAuthError', <String, Object?>{
        'url': 'https://expired.example.test/',
        'errorStatus': 2,
      }),
      <String, Object?>{'action': 'cancel'},
    );
    expect(messages, hasLength(4));
    expect(messages.every((String message) => !message.contains('\n')), true);
  });

  test(
    'contains callback failures and preserves completed decisions',
    () async {
      final controller = _createWindowsController(
        const PlatformWebViewControllerCreationParams(),
      );
      final delegate = WindowsNavigationDelegate(
        const PlatformNavigationDelegateCreationParams(),
      );
      final DebugPrintCallback previousDebugPrint = debugPrint;
      final List<String> messages = <String>[];
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) {
          messages.add(message);
        }
      };
      addTearDown(() {
        debugPrint = previousDebugPrint;
      });

      await controller.setOnJavaScriptAlertDialog((_) {
        throw StateError('alert failure\nsecond line');
      });
      await controller.setOnPlatformPermissionRequest((request) {
        request.grant();
        throw StateError('permission failure after decision\nsecond line');
      });
      await delegate.setOnHttpAuthRequest((HttpAuthRequest request) {
        request.onProceed(
          const WebViewCredential(user: 'user', password: 'password'),
        );
        throw StateError('HTTP auth failure after decision\nsecond line');
      });
      await delegate.setOnSSlAuthError((PlatformSslAuthError error) {
        unawaited(error.proceed());
        throw StateError('SSL auth failure after decision\nsecond line');
      });
      await controller.setPlatformNavigationDelegate(delegate);

      expect(
        await _invokeWindowsWebViewMethod(
          'javaScriptDialogRequested',
          <String, Object?>{
            'dialogType': 'alert',
            'message': 'failing',
            'url': 'https://example.test/dialog',
          },
        ),
        isNull,
      );
      expect(
        await _invokeWindowsWebViewMethod(
          'permissionRequested',
          <String, Object?>{
            'url': 'https://example.test/camera',
            'permissionKind': native_types.WebviewPermissionKind.camera.index,
            'isUserInitiated': true,
          },
        ),
        isTrue,
      );
      expect(
        await _invokeWindowsWebViewMethod(
          'httpAuthRequested',
          <String, Object?>{
            'url': 'https://secure.example.test/private',
            'challenge': 'Basic realm="Restricted Area"',
          },
        ),
        <String, Object?>{
          'action': 'proceed',
          'user': 'user',
          'password': 'password',
        },
      );
      expect(
        await _invokeWindowsWebViewMethod('sslAuthError', <String, Object?>{
          'url': 'https://expired.example.test/',
          'errorStatus': 2,
        }),
        <String, Object?>{'action': 'proceed'},
      );
      expect(messages, hasLength(4));
      expect(
        messages,
        containsAll(<Matcher>[
          contains('JavaScript alert callback failed'),
          contains('permission callback failed'),
          contains('HTTP authentication callback failed'),
          contains('SSL authentication callback failed'),
        ]),
      );
      expect(messages.every((String message) => !message.contains('\n')), true);
    },
  );

  test('applies overscroll mode stylesheet across page loads', () async {
    final addedScripts = <String>[];
    final removedScriptIds = <String>[];
    final executedScripts = <String>[];
    _mockWindowsWebViewCreation(
      onAddScript: (String script) {
        addedScripts.add(script);
        return 'script-${addedScripts.length}';
      },
      onRemoveScript: removedScriptIds.add,
      onExecuteScript: (String script) {
        executedScripts.add(script);
        return 'null';
      },
    );

    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );

    await controller.setOverScrollMode(WebViewOverScrollMode.never);
    expect(addedScripts, hasLength(1));
    expect(addedScripts.single, contains('__flutter_webview_all_overscroll'));
    expect(addedScripts.single, contains('const value = "none"'));
    expect(executedScripts.single, addedScripts.single);

    await controller.setOverScrollMode(WebViewOverScrollMode.ifContentScrolls);
    expect(removedScriptIds, <String>['script-1']);
    expect(addedScripts, hasLength(2));
    expect(addedScripts.last, contains('const value = "contain"'));
    expect(executedScripts.last, addedScripts.last);

    await controller.setOverScrollMode(WebViewOverScrollMode.always);
    expect(removedScriptIds, <String>['script-1', 'script-2']);
    expect(addedScripts, hasLength(2));
    expect(executedScripts.last, contains('const value = ""'));
    expect(executedScripts.last, contains('style.remove()'));
  });

  test('intercepts WebView-initiated navigation with safe decisions', () async {
    final callbackStates = <bool>[];
    _mockWindowsWebViewCreation(
      onSetNavigationRequestCallbacksEnabled: callbackStates.add,
    );
    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );
    final delegate = WindowsNavigationDelegate(
      const PlatformNavigationDelegateCreationParams(),
    );
    final requests = <NavigationRequest>[];

    await controller.setPlatformNavigationDelegate(delegate);
    expect(callbackStates, <bool>[false]);

    await delegate.setOnNavigationRequest((NavigationRequest request) {
      requests.add(request);
      return request.url.endsWith('/allowed')
          ? NavigationDecision.navigate
          : NavigationDecision.prevent;
    });
    await _flushAsyncEvents();
    expect(callbackStates, <bool>[false, true]);

    expect(
      await _invokeWindowsWebViewMethod(
        'navigationRequested',
        <String, Object?>{
          'url': 'https://example.test/allowed',
          'isUserInitiated': true,
          'isRedirected': false,
        },
      ),
      isTrue,
    );
    expect(
      await _invokeWindowsWebViewMethod(
        'navigationRequested',
        <String, Object?>{
          'url': 'https://example.test/blocked',
          'isUserInitiated': false,
          'isRedirected': true,
        },
      ),
      isFalse,
    );
    expect(requests.map((NavigationRequest request) => request.url), <String>[
      'https://example.test/allowed',
      'https://example.test/blocked',
    ]);
    expect(
      requests.every((NavigationRequest request) => request.isMainFrame),
      isTrue,
    );
  });

  test(
    'denies WebView navigation when the application callback fails',
    () async {
      final List<String> messages = <String>[];
      final DebugPrintCallback previousDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) {
          messages.add(message);
        }
      };
      addTearDown(() {
        debugPrint = previousDebugPrint;
      });

      final controller = _createWindowsController(
        const PlatformWebViewControllerCreationParams(),
      );
      final delegate = WindowsNavigationDelegate(
        const PlatformNavigationDelegateCreationParams(),
      );
      await delegate.setOnNavigationRequest((_) {
        throw StateError('navigation failed\nsecond line');
      });
      await controller.setPlatformNavigationDelegate(delegate);

      expect(
        await _invokeWindowsWebViewMethod(
          'navigationRequested',
          <String, Object?>{
            'url': 'https://example.test/failing',
            'isUserInitiated': true,
            'isRedirected': false,
          },
        ),
        isFalse,
      );
      expect(messages, hasLength(1));
      expect(messages.single, contains('navigation request failed'));
      expect(messages.single, isNot(contains('\n')));
    },
  );

  for (final nativeRequest in [false, true]) {
    test(
      'stop cancels pending ${nativeRequest ? 'native' : 'controller'} navigation policy',
      () async {
        final loaded = <WindowsLoadRequestData>[];
        _mockWindowsWebViewCreation(onLoadRequest: loaded.add);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMessageHandler(
          _hostApiChannel('stop'),
          (_) async => _encodePigeonSuccess(),
        );
        addTearDown(
          () => messenger.setMockMessageHandler(_hostApiChannel('stop'), null),
        );
        final controller = _createWindowsController(
          const PlatformWebViewControllerCreationParams(),
        );
        final started = Completer<void>();
        final decision = Completer<NavigationDecision>();
        final delegate = WindowsNavigationDelegate(
          const PlatformNavigationDelegateCreationParams(),
        );
        await delegate.setOnNavigationRequest((_) {
          started.complete();
          return decision.future;
        });
        await controller.setPlatformNavigationDelegate(delegate);
        final Future<Object?> pending = nativeRequest
            ? _invokeWindowsWebViewMethod(
                'navigationRequested',
                <String, Object?>{
                  'url': 'https://example.test/pending',
                  'isUserInitiated': true,
                  'isRedirected': false,
                },
              )
            : controller
                  .loadRequest(
                    LoadRequestParams(
                      uri: Uri.parse('https://example.test/pending'),
                    ),
                  )
                  .then<Object?>((_) => null);
        await started.future.timeout(const Duration(seconds: 2));
        await controller.stopLoading();
        final result = await pending.timeout(const Duration(seconds: 2));
        if (nativeRequest) expect(result, isFalse);
        decision.complete(NavigationDecision.navigate);
        await Future<void>.delayed(Duration.zero);
        expect(loaded, isEmpty);
      },
    );
  }

  test(
    'uses encoded JavaScript channel names in the current document',
    () async {
      final addedScripts = <String>[];
      final removedScripts = <String>[];
      final executedScripts = <String>[];
      _mockWindowsWebViewCreation(
        onAddScript: (String script) {
          addedScripts.add(script);
          return 'channel-script';
        },
        onRemoveScript: removedScripts.add,
        onExecuteScript: (String script) {
          executedScripts.add(script);
          return 'null';
        },
      );
      final controller = _createWindowsController(
        const PlatformWebViewControllerCreationParams(),
      );
      const String channelName = 'channel-name"\\line';

      await controller.addJavaScriptChannel(
        JavaScriptChannelParams(name: channelName, onMessageReceived: (_) {}),
      );

      expect(addedScripts, hasLength(1));
      expect(addedScripts.single, contains('window[channelName]'));
      expect(addedScripts.single, contains(jsonEncode(channelName)));
      expect(addedScripts.single, isNot(contains('window.$channelName')));
      expect(executedScripts.single, addedScripts.single);

      await controller.removeJavaScriptChannel(channelName);
      expect(removedScripts, <String>['channel-script']);
      expect(
        executedScripts.last,
        'delete window[${jsonEncode(channelName)}];',
      );
    },
  );

  test('HTML load failures reach Dart and allow a later load', () async {
    var attempts = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(_hostApiChannel('loadStringContent'), (_) async {
          if (attempts++ == 0) {
            return _encodePigeonError(
              PlatformException(
                code: 'method_failed',
                message: 'Loading HTML content failed (HRESULT: 0x80070057).',
                details: <String, Object?>{
                  'operation': 'NavigateToString',
                  'hresult': '0x80070057',
                },
              ),
            );
          }
          return _encodePigeonSuccess();
        });
    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );

    await expectLater(
      controller.loadHtmlString('<html>rejected</html>'),
      throwsA(
        isA<PlatformException>()
            .having((error) => error.code, 'code', 'method_failed')
            .having((error) => error.details, 'details', <String, Object?>{
              'operation': 'NavigateToString',
              'hresult': '0x80070057',
            }),
      ),
    );
    await controller.loadHtmlString('<html>accepted</html>');
    expect(attempts, 2);
  });

  test('escapes base URLs inserted into HTML', () async {
    final contents = <String>[];
    _mockWindowsWebViewCreation(onLoadStringContent: contents.add);
    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );

    await controller.loadHtmlString(
      '<html><head></head><body></body></html>',
      baseUrl: 'https://example.test/?q="x"&next=<value>',
    );

    expect(contents, hasLength(1));
    expect(
      contents.single,
      contains(
        '<base href="https://example.test/?q=&quot;x&quot;&amp;next=&lt;value&gt;">',
      ),
    );
  });

  test('keeps a stable virtual host for each local folder', () async {
    final mappings = <WindowsVirtualHostMappingData>[];
    final clearedHosts = <String>[];
    final loadUrls = <String>[];
    _mockWindowsWebViewCreation(
      onSetVirtualHostNameMapping: mappings.add,
      onClearVirtualHostNameMapping: clearedHosts.add,
      onLoadUrl: loadUrls.add,
    );
    final Directory tempDir = Directory.systemTemp.createTempSync(
      'webview_all_windows_mapping_test_',
    );
    addTearDown(() => tempDir.deleteSync(recursive: true));
    final File first = File('${tempDir.path}/first/index.html')
      ..createSync(recursive: true);
    final File second = File('${tempDir.path}/second/index.html')
      ..createSync(recursive: true);
    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );

    await controller.loadFile(first.path);
    await controller.loadFile(second.path);
    await controller.loadRequest(
      LoadRequestParams(uri: Uri.parse('https://example.test/remote')),
    );
    await controller.loadHtmlString('<p>Inline page</p>');
    await controller.loadFile(first.path);

    expect(mappings, hasLength(2));
    expect(mappings[0].hostName, isNot(mappings[1].hostName));
    expect(loadUrls.map((url) => Uri.parse(url).host), [
      mappings[0].hostName,
      mappings[1].hostName,
      mappings[0].hostName,
    ]);
    expect(clearedHosts, isEmpty);
  });

  test('does not retain virtual hosts for denied local loads', () async {
    final requestedHosts = <String>[];
    final mappings = <WindowsVirtualHostMappingData>[];
    final loadUrls = <String>[];
    _mockWindowsWebViewCreation(
      onSetVirtualHostNameMapping: mappings.add,
      onLoadUrl: loadUrls.add,
    );
    final directory = Directory.systemTemp.createTempSync(
      'webview_all_mapping_',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/index.html')..createSync();
    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );
    final delegate = WindowsNavigationDelegate(
      const PlatformNavigationDelegateCreationParams(),
    );
    var decision = NavigationDecision.prevent;
    await delegate.setOnNavigationRequest((request) {
      requestedHosts.add(Uri.parse(request.url).host);
      return decision;
    });
    await controller.setPlatformNavigationDelegate(delegate);

    await controller.loadFile(file.path);
    expect(mappings, isEmpty);
    expect(loadUrls, isEmpty);

    decision = NavigationDecision.navigate;
    await controller.loadFile(file.path);
    expect(requestedHosts, hasLength(2));
    expect(requestedHosts.first, isNot(requestedHosts.last));
    expect(mappings.single.hostName, requestedHosts.last);
    expect(Uri.parse(loadUrls.single).host, requestedHosts.last);
  });

  test('retries a failed virtual host registration with a new host', () async {
    final loadUrls = <String>[];
    final hosts = <String>[];
    _mockWindowsWebViewCreation(onLoadUrl: loadUrls.add);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(_hostApiChannel('setVirtualHostNameMapping'), (
          message,
        ) async {
          final args = _decodePigeonArgs(message);
          hosts.add((args[1]! as WindowsVirtualHostMappingData).hostName);
          if (hosts.length == 1) {
            return WindowsWebViewHostApi.pigeonChannelCodec.encodeMessage([
              'method_failed',
              'Mapping failed.',
              null,
            ]);
          }
          return _encodePigeonSuccess();
        });
    final directory = Directory.systemTemp.createTempSync(
      'webview_all_mapping_',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/index.html')..createSync();
    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );

    await expectLater(
      controller.loadFile(file.path),
      throwsA(isA<PlatformException>()),
    );
    expect(loadUrls, isEmpty);
    await controller.loadFile(file.path);

    expect(hosts, hasLength(2));
    expect(hosts.first, isNot(hosts.last));
    expect(Uri.parse(loadUrls.single).host, hosts.last);
  });

  test(
    'shares a pending mapping between local loads in the same folder',
    () async {
      final started = Completer<void>();
      final finish = Completer<void>();
      final nextRequested = Completer<void>();
      final loadUrls = <String>[];
      var mappingCount = 0;
      _mockWindowsWebViewCreation(
        onLoadUrl: loadUrls.add,
        onSetVirtualHostNameMapping: (_) async {
          mappingCount += 1;
          if (!started.isCompleted) started.complete();
          await finish.future;
        },
      );
      final directory = Directory.systemTemp.createTempSync(
        'webview_all_mapping_',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final first = File('${directory.path}/first.html')..createSync();
      final second = File('${directory.path}/second.html')..createSync();
      final controller = _createWindowsController(
        const PlatformWebViewControllerCreationParams(),
      );
      final delegate = WindowsNavigationDelegate(
        const PlatformNavigationDelegateCreationParams(),
      );
      await delegate.setOnNavigationRequest((request) {
        if (request.url.endsWith('/second.html')) nextRequested.complete();
        return NavigationDecision.navigate;
      });
      await controller.setPlatformNavigationDelegate(delegate);

      final firstLoad = controller.loadFile(first.path);
      await started.future;
      final secondLoad = controller.loadFile(second.path);
      await nextRequested.future;
      finish.complete();
      await Future.wait([firstLoad, secondLoad]);

      expect(mappingCount, 1);
      expect(Uri.parse(loadUrls.single).path, '/second.html');
    },
  );

  test('rejects relative file paths and traversing asset keys', () async {
    final controller = _createWindowsController(
      const PlatformWebViewControllerCreationParams(),
    );

    await expectLater(
      () => controller.loadFile('relative.html'),
      throwsArgumentError,
    );
    await expectLater(
      () => controller.loadFlutterAsset('../outside.html'),
      throwsArgumentError,
    );
  });
}

final _controllerDisposals = <Future<void> Function()>[];

void _widgetTest(
  String description,
  Future<void> Function(WidgetTester tester) callback,
) {
  testWidgets(description, (WidgetTester tester) async {
    try {
      await callback(tester);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      // Cancellation crosses the fake clock and the real EventChannel queue.
      // Keep both moving until cleanup completes, before removing the mocks.
      var completed = false;
      Object? cleanupError;
      StackTrace? cleanupStack;
      final cleanup = _disposeTestControllers().then(
        (_) => completed = true,
        onError: (Object error, StackTrace stack) {
          cleanupError = error;
          cleanupStack = stack;
          completed = true;
          return true;
        },
      );
      final elapsed = Stopwatch()..start();
      while (!completed && elapsed.elapsed < const Duration(seconds: 5)) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1)),
        );
      }
      expect(completed, isTrue, reason: 'Controller cleanup did not complete.');
      await cleanup;
      if (cleanupError != null) {
        Error.throwWithStackTrace(cleanupError!, cleanupStack!);
      }
    }
  });
}

Future<void> _disposeTestControllers() async {
  final disposals = _controllerDisposals.reversed.toList();
  _controllerDisposals.clear();
  await Future.wait<void>(
    disposals.map((dispose) => Future<void>.sync(dispose)),
  );
}

WindowsWebViewController _createWindowsController(
  PlatformWebViewControllerCreationParams params,
) {
  final controller = WindowsWebViewController(params);
  _controllerDisposals.add(controller.dispose);
  return controller;
}

native_webview.WebviewController _createNativeController() {
  final controller = native_webview.WebviewController();
  _controllerDisposals.add(controller.dispose);
  return controller;
}

void _mockWindowsWebViewCreation({
  int creationFailureCount = 0,
  String creationFailureCode = 'environment_creation_failed',
  Object? creationFailureDetails,
  Future<void> Function()? beforeCreateWebView,
  Future<void> Function()? beforeEnsureEnvironment,
  void Function(WindowsEnvironmentOptions options)? onEnsureEnvironment,
  String? ensureEnvironmentFailureCode,
  void Function()? onOpenWebView2DownloadPage,
  void Function(WindowsLoadRequestData request)? onLoadRequest,
  void Function(String url)? onLoadUrl,
  void Function(String content)? onLoadStringContent,
  FutureOr<void> Function(WindowsVirtualHostMappingData mapping)?
  onSetVirtualHostNameMapping,
  void Function(String hostName)? onClearVirtualHostNameMapping,
  String? Function(String script)? onAddScript,
  void Function(String scriptId)? onRemoveScript,
  String Function(String script)? onExecuteScript,
  void Function(String? userAgent)? onSetUserAgent,
  String? Function()? onGetUserAgent,
  void Function()? onClearLocalStorage,
  bool Function()? onClearAllWebsiteData,
  bool Function()? onClearCookies,
  String? clearAllWebsiteDataFailureCode,
  void Function(bool enabled)? onSetJavaScriptEnabled,
  void Function(bool enabled)? onSetZoomControlEnabled,
  FutureOr<void> Function(bool enabled)? onSetDevToolsEnabled,
  void Function()? onOpenDevTools,
  FutureOr<void> Function(bool enabled)? onSetBrowserAcceleratorKeysEnabled,
  FutureOr<void> Function(bool enabled)? onSetDownloadsEnabled,
  void Function(bool enabled)? onSetNavigationRequestCallbacksEnabled,
  FutureOr<void> Function(WindowsSizeData size)? onSetSize,
  int setSizeFailureCount = 0,
  void Function(bool attached)? onSetSurfaceAttached,
  void Function(bool focused, int reason)? onSetFocus,
  void Function(WindowsPointerButtonData button)? onSetPointerButton,
  void Function()? onDisposeWebView,
  void Function({
    required bool alert,
    required bool confirm,
    required bool prompt,
  })?
  onSetJavaScriptDialogCallbacksEnabled,
}) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  var remainingCreationFailures = creationFailureCount;
  var remainingSetSizeFailures = setSizeFailureCount;
  messenger.setMockMessageHandler(_hostApiChannel('ensureEnvironment'), (
    ByteData? message,
  ) async {
    final args = _decodePigeonArgs(message);
    onEnsureEnvironment?.call(args[0]! as WindowsEnvironmentOptions);
    await beforeEnsureEnvironment?.call();
    if (ensureEnvironmentFailureCode != null) {
      return WindowsWebViewHostApi.pigeonChannelCodec.encodeMessage(<Object?>[
        ensureEnvironmentFailureCode,
        'The shared WebView2 environment could not be ensured.',
        null,
      ]);
    }
    return _encodePigeonSuccess();
  });
  messenger.setMockMessageHandler(_hostApiChannel('createWebView'), (
    ByteData? message,
  ) async {
    await beforeCreateWebView?.call();
    if (remainingCreationFailures > 0) {
      remainingCreationFailures -= 1;
      return WindowsWebViewHostApi.pigeonChannelCodec.encodeMessage(<Object?>[
        creationFailureCode,
        'The WebView2 Runtime could not be initialized.',
        creationFailureDetails,
      ]);
    }
    return WindowsWebViewHostApi.pigeonChannelCodec.encodeMessage(<Object?>[
      WindowsCreateWebViewResult(textureId: _activeMockTextureId),
    ]);
  });
  messenger.setMockMessageHandler(_hostApiChannel('openWebView2DownloadPage'), (
    ByteData? message,
  ) async {
    onOpenWebView2DownloadPage?.call();
    return _encodePigeonSuccess();
  });
  messenger.setMockMessageHandler(_hostApiChannel('setPopupWindowPolicy'), (
    ByteData? message,
  ) async {
    return _encodePigeonSuccess();
  });
  messenger.setMockMessageHandler(
    _hostApiChannel('setNavigationRequestCallbacksEnabled'),
    (ByteData? message) async {
      final args = _decodePigeonArgs(message);
      onSetNavigationRequestCallbacksEnabled?.call(args[1]! as bool);
      return _encodePigeonSuccess();
    },
  );
  messenger.setMockMessageHandler(_hostApiChannel('loadRequest'), (
    ByteData? message,
  ) async {
    final args = _decodePigeonArgs(message);
    onLoadRequest?.call(args[1]! as WindowsLoadRequestData);
    return _encodePigeonSuccess();
  });
  messenger.setMockMessageHandler(_hostApiChannel('loadUrl'), (
    ByteData? message,
  ) async {
    final args = _decodePigeonArgs(message);
    onLoadUrl?.call(args[1]! as String);
    return _encodePigeonSuccess();
  });
  messenger.setMockMessageHandler(_hostApiChannel('loadStringContent'), (
    ByteData? message,
  ) async {
    final args = _decodePigeonArgs(message);
    onLoadStringContent?.call(args[1]! as String);
    return _encodePigeonSuccess();
  });
  messenger.setMockMessageHandler(
    _hostApiChannel('setVirtualHostNameMapping'),
    (ByteData? message) async {
      final args = _decodePigeonArgs(message);
      await onSetVirtualHostNameMapping?.call(
        args[1]! as WindowsVirtualHostMappingData,
      );
      return _encodePigeonSuccess();
    },
  );
  messenger.setMockMessageHandler(
    _hostApiChannel('clearVirtualHostNameMapping'),
    (ByteData? message) async {
      final args = _decodePigeonArgs(message);
      onClearVirtualHostNameMapping?.call(args[1]! as String);
      return _encodePigeonSuccess();
    },
  );
  messenger.setMockMessageHandler(
    _hostApiChannel('addScriptToExecuteOnDocumentCreated'),
    (ByteData? message) async {
      final args = _decodePigeonArgs(message);
      final scriptId = onAddScript?.call(args[1]! as String) ?? 'script-id';
      return WindowsWebViewHostApi.pigeonChannelCodec.encodeMessage(<Object?>[
        scriptId,
      ]);
    },
  );
  messenger.setMockMessageHandler(
    _hostApiChannel('removeScriptToExecuteOnDocumentCreated'),
    (ByteData? message) async {
      final args = _decodePigeonArgs(message);
      onRemoveScript?.call(args[1]! as String);
      return _encodePigeonSuccess();
    },
  );
  messenger.setMockMessageHandler(_hostApiChannel('executeScript'), (
    ByteData? message,
  ) async {
    final args = _decodePigeonArgs(message);
    final result = onExecuteScript?.call(args[1]! as String) ?? 'null';
    return WindowsWebViewHostApi.pigeonChannelCodec.encodeMessage(<Object?>[
      result,
    ]);
  });
  messenger.setMockMessageHandler(_hostApiChannel('setUserAgent'), (
    ByteData? message,
  ) async {
    final args = _decodePigeonArgs(message);
    onSetUserAgent?.call(args[1] as String?);
    return _encodePigeonSuccess();
  });
  messenger.setMockMessageHandler(_hostApiChannel('getUserAgent'), (
    ByteData? message,
  ) async {
    return WindowsWebViewHostApi.pigeonChannelCodec.encodeMessage(<Object?>[
      onGetUserAgent?.call(),
    ]);
  });
  messenger.setMockMessageHandler(_hostApiChannel('clearLocalStorage'), (
    ByteData? message,
  ) async {
    onClearLocalStorage?.call();
    return _encodePigeonSuccess();
  });
  messenger.setMockMessageHandler(_hostApiChannel('clearAllWebsiteData'), (
    ByteData? message,
  ) async {
    return WindowsWebViewHostApi.pigeonChannelCodec.encodeMessage(<Object?>[
      onClearAllWebsiteData?.call() ?? true,
    ]);
  });
  messenger.setMockMessageHandler(_hostApiChannel('clearCookies'), (
    ByteData? message,
  ) async {
    return WindowsWebViewHostApi.pigeonChannelCodec.encodeMessage(<Object?>[
      onClearCookies?.call() ?? false,
    ]);
  });
  messenger.setMockMessageHandler(
    _hostApiChannel('clearAllWebsiteDataForEnvironment'),
    (ByteData? message) async {
      if (clearAllWebsiteDataFailureCode != null) {
        return WindowsWebViewHostApi.pigeonChannelCodec.encodeMessage(<Object?>[
          clearAllWebsiteDataFailureCode,
          'Clearing WebView2 website data failed.',
          <String, Object?>{'stage': 'webview2_website_data'},
        ]);
      }
      return WindowsWebViewHostApi.pigeonChannelCodec.encodeMessage(<Object?>[
        onClearAllWebsiteData?.call() ?? true,
      ]);
    },
  );
  messenger.setMockMessageHandler(_hostApiChannel('setJavaScriptEnabled'), (
    ByteData? message,
  ) async {
    final args = _decodePigeonArgs(message);
    onSetJavaScriptEnabled?.call(args[1]! as bool);
    return _encodePigeonSuccess();
  });
  messenger.setMockMessageHandler(_hostApiChannel('setZoomControlEnabled'), (
    ByteData? message,
  ) async {
    final args = _decodePigeonArgs(message);
    onSetZoomControlEnabled?.call(args[1]! as bool);
    return _encodePigeonSuccess();
  });
  messenger.setMockMessageHandler(_hostApiChannel('openDevTools'), (
    ByteData? message,
  ) async {
    onOpenDevTools?.call();
    return _encodePigeonSuccess();
  });
  messenger.setMockMessageHandler(_hostApiChannel('setDevToolsEnabled'), (
    ByteData? message,
  ) async {
    final args = _decodePigeonArgs(message);
    try {
      await onSetDevToolsEnabled?.call(args[1]! as bool);
    } on PlatformException catch (error) {
      return _encodePigeonError(error);
    }
    return _encodePigeonSuccess();
  });
  messenger.setMockMessageHandler(
    _hostApiChannel('setBrowserAcceleratorKeysEnabled'),
    (ByteData? message) async {
      final args = _decodePigeonArgs(message);
      try {
        await onSetBrowserAcceleratorKeysEnabled?.call(args[1]! as bool);
      } on PlatformException catch (error) {
        return _encodePigeonError(error);
      }
      return _encodePigeonSuccess();
    },
  );
  messenger.setMockMessageHandler(_hostApiChannel('setDownloadsEnabled'), (
    ByteData? message,
  ) async {
    final args = _decodePigeonArgs(message);
    try {
      await onSetDownloadsEnabled?.call(args[1]! as bool);
    } on PlatformException catch (error) {
      return _encodePigeonError(error);
    }
    return _encodePigeonSuccess();
  });
  messenger.setMockMessageHandler(
    _hostApiChannel('setJavaScriptDialogCallbacksEnabled'),
    (ByteData? message) async {
      final args = _decodePigeonArgs(message);
      onSetJavaScriptDialogCallbacksEnabled?.call(
        alert: args[1]! as bool,
        confirm: args[2]! as bool,
        prompt: args[3]! as bool,
      );
      return _encodePigeonSuccess();
    },
  );
  messenger.setMockMessageHandler(_hostApiChannel('setSize'), (
    ByteData? message,
  ) async {
    final args = _decodePigeonArgs(message);
    await onSetSize?.call(args[1]! as WindowsSizeData);
    if (remainingSetSizeFailures > 0) {
      remainingSetSizeFailures -= 1;
      return WindowsWebViewHostApi.pigeonChannelCodec.encodeMessage(<Object?>[
        'graphics_capture_frame_handler_registration_failed',
        'Registering the graphics capture frame handler failed.',
        <String, Object?>{
          'stage': 'graphics_capture_frame_handler',
          'hresult': '0x80004005',
        },
      ]);
    }
    return _encodePigeonSuccess();
  });
  messenger.setMockMessageHandler(_hostApiChannel('setSurfaceAttached'), (
    ByteData? message,
  ) async {
    final args = _decodePigeonArgs(message);
    onSetSurfaceAttached?.call(args[1]! as bool);
    return _encodePigeonSuccess();
  });
  messenger.setMockMessageHandler(_hostApiChannel('disposeWebView'), (
    ByteData? message,
  ) async {
    onDisposeWebView?.call();
    return _encodePigeonSuccess();
  });
  messenger.setMockMessageHandler(_hostApiChannel('setFocus'), (
    ByteData? message,
  ) async {
    final args = _decodePigeonArgs(message);
    onSetFocus?.call(args[1]! as bool, args[2]! as int);
    return _encodePigeonSuccess();
  });

  messenger.setMockMessageHandler(
    _hostApiChannel('setCursorPos'),
    (message) async => _encodePigeonSuccess(),
  );
  messenger.setMockMessageHandler(_hostApiChannel('setPointerButton'), (
    message,
  ) async {
    final args = _decodePigeonArgs(message);
    onSetPointerButton?.call(args[1]! as WindowsPointerButtonData);
    return _encodePigeonSuccess();
  });
  messenger.setMockMethodCallHandler(
    MethodChannel('$windowsWebViewChannelPrefix/$_activeMockTextureId'),
    (MethodCall call) async => call.method == 'setDownloadDelegateEnabled'
        ? null
        : throw MissingPluginException(),
  );
  messenger.setMockMethodCallHandler(
    MethodChannel('$windowsWebViewChannelPrefix/$_activeMockTextureId/events'),
    (MethodCall methodCall) async => null,
  );
}

int _lastMockTextureId = 0;
int _activeMockTextureId = 0;

void _clearWindowsWebViewCreationMock() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMessageHandler(_hostApiChannel('ensureEnvironment'), null);
  messenger.setMockMessageHandler(_hostApiChannel('createWebView'), null);
  messenger.setMockMessageHandler(
    _hostApiChannel('openWebView2DownloadPage'),
    null,
  );
  messenger.setMockMessageHandler(
    _hostApiChannel('setPopupWindowPolicy'),
    null,
  );
  messenger.setMockMessageHandler(
    _hostApiChannel('setNavigationRequestCallbacksEnabled'),
    null,
  );
  messenger.setMockMessageHandler(_hostApiChannel('loadRequest'), null);
  messenger.setMockMessageHandler(_hostApiChannel('loadUrl'), null);
  messenger.setMockMessageHandler(_hostApiChannel('loadStringContent'), null);
  messenger.setMockMessageHandler(
    _hostApiChannel('setVirtualHostNameMapping'),
    null,
  );
  messenger.setMockMessageHandler(
    _hostApiChannel('clearVirtualHostNameMapping'),
    null,
  );
  messenger.setMockMessageHandler(
    _hostApiChannel('addScriptToExecuteOnDocumentCreated'),
    null,
  );
  messenger.setMockMessageHandler(
    _hostApiChannel('removeScriptToExecuteOnDocumentCreated'),
    null,
  );
  messenger.setMockMessageHandler(_hostApiChannel('executeScript'), null);
  messenger.setMockMessageHandler(_hostApiChannel('setUserAgent'), null);
  messenger.setMockMessageHandler(_hostApiChannel('getUserAgent'), null);
  messenger.setMockMessageHandler(_hostApiChannel('clearLocalStorage'), null);
  messenger.setMockMessageHandler(_hostApiChannel('clearAllWebsiteData'), null);
  messenger.setMockMessageHandler(_hostApiChannel('clearCookies'), null);
  messenger.setMockMessageHandler(
    _hostApiChannel('clearAllWebsiteDataForEnvironment'),
    null,
  );
  messenger.setMockMessageHandler(
    _hostApiChannel('setJavaScriptEnabled'),
    null,
  );
  messenger.setMockMessageHandler(
    _hostApiChannel('setZoomControlEnabled'),
    null,
  );
  messenger.setMockMessageHandler(_hostApiChannel('setDevToolsEnabled'), null);
  messenger.setMockMessageHandler(_hostApiChannel('openDevTools'), null);
  messenger.setMockMessageHandler(
    _hostApiChannel('setBrowserAcceleratorKeysEnabled'),
    null,
  );
  messenger.setMockMessageHandler(_hostApiChannel('setDownloadsEnabled'), null);
  messenger.setMockMessageHandler(
    _hostApiChannel('setJavaScriptDialogCallbacksEnabled'),
    null,
  );
  messenger.setMockMessageHandler(_hostApiChannel('setSize'), null);
  messenger.setMockMessageHandler(_hostApiChannel('setCursorPos'), null);
  messenger.setMockMessageHandler(_hostApiChannel('setPointerButton'), null);
  messenger.setMockMessageHandler(_hostApiChannel('setSurfaceAttached'), null);
  messenger.setMockMessageHandler(_hostApiChannel('setFocus'), null);
  messenger.setMockMessageHandler(_hostApiChannel('disposeWebView'), null);
  messenger.setMockMethodCallHandler(
    MethodChannel('$windowsWebViewChannelPrefix/$_activeMockTextureId'),
    null,
  );
  messenger.setMockMethodCallHandler(
    MethodChannel('$windowsWebViewChannelPrefix/$_activeMockTextureId/events'),
    null,
  );
}

String _hostApiChannel(String method) =>
    'com.abandoft.pigeon.webview_all_windows.WindowsWebViewHostApi.$method';

ByteData? _encodePigeonSuccess() {
  return WindowsWebViewHostApi.pigeonChannelCodec.encodeMessage(<Object?>[
    null,
  ]);
}

ByteData? _encodePigeonError(PlatformException error) {
  return WindowsWebViewHostApi.pigeonChannelCodec.encodeMessage(<Object?>[
    error.code,
    error.message,
    error.details,
  ]);
}

List<Object?> _decodePigeonArgs(ByteData? message) {
  return WindowsWebViewHostApi.pigeonChannelCodec.decodeMessage(message!)
      as List<Object?>;
}

Future<Object?> _invokeWindowsWebViewMethod(
  String method,
  Map<String, Object?> arguments,
) async {
  final ByteData? response = await _sendWindowsWebViewMethod(method, arguments);
  return const StandardMethodCodec().decodeEnvelope(response!);
}

Future<ByteData?> _sendWindowsWebViewMethod(
  String method,
  Map<String, Object?> arguments,
) async {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final completer = Completer<ByteData?>();
  await messenger.handlePlatformMessage(
    '$windowsWebViewChannelPrefix/$_activeMockTextureId',
    const StandardMethodCodec().encodeMethodCall(MethodCall(method, arguments)),
    completer.complete,
  );
  return completer.future;
}

Future<void> _emitWindowsWebViewEvent(Map<String, Object?> event) async {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final completer = Completer<ByteData?>();
  await messenger.handlePlatformMessage(
    '$windowsWebViewChannelPrefix/$_activeMockTextureId/events',
    const StandardMethodCodec().encodeSuccessEnvelope(event),
    completer.complete,
  );
  await completer.future;
}

Future<void> _flushAsyncEvents() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}
