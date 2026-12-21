// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';
import 'package:webview_all_wkwebview/src/common/web_kit.g.dart';
import 'package:webview_all_wkwebview/src/common/webkit_constants.dart';
import 'package:webview_all_wkwebview/webview_all_wkwebview.dart';

import 'webkit_webview_controller_test.mocks.dart';

class _LegacySchemeParams extends PlatformWebViewControllerCreationParams {
  @override
  List<String> get customSchemes => const ['demo'];
}

class _SchemeConfiguration extends WKWebViewConfiguration {
  _SchemeConfiguration() : super.pigeon_detached();

  final List<List<String>> calls = [];

  @override
  Future<void> setCustomSchemes(List<String> schemes) async {
    calls.add(schemes);
  }

  @override
  Future<void> setAllowsInlineMediaPlayback(bool allow) async {}

  @override
  Future<void> setMediaTypesRequiringUserActionForPlayback(
    AudiovisualMediaType type,
  ) async {}
}

@GenerateNiceMocks(<MockSpec<Object>>[
  MockSpec<UIScrollView>(),
  MockSpec<UIScrollViewDelegate>(),
  MockSpec<URL>(),
  MockSpec<URLRequest>(),
  MockSpec<WKPreferences>(),
  MockSpec<WKScriptMessageHandler>(),
  MockSpec<WKUserContentController>(),
  MockSpec<WKUserScript>(),
  MockSpec<WKWebView>(),
  MockSpec<WKWebViewConfiguration>(),
  MockSpec<WKWebpagePreferences>(),
  MockSpec<UIViewWKWebView>(),
  MockSpec<NSViewWKWebView>(),
  MockSpec<WKWebsiteDataStore>(),
])
void main() {
  WidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    PigeonOverrides.pigeon_reset();
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  group('WebKitWebViewController', () {
    WebKitWebViewController createControllerWithMocks({
      MockUIScrollView? mockScrollView,
      UIScrollViewDelegate? scrollViewDelegate,
      MockWKPreferences? mockPreferences,
      WKUIDelegate? uiDelegate,
      MockWKUserContentController? mockUserContentController,
      MockWKWebsiteDataStore? mockWebsiteDataStore,
      MockUIViewWKWebView Function(
        WKWebViewConfiguration configuration, {
        void Function(
          NSObject,
          String? keyPath,
          NSObject? object,
          Map<KeyValueChangeKey, Object?>? change,
        )?
        observeValue,
      })?
      createMockWebView,
      MockNSViewWKWebView Function(
        WKWebViewConfiguration configuration, {
        void Function(
          NSObject,
          String? keyPath,
          NSObject? object,
          Map<KeyValueChangeKey, Object?>? change,
        )?
        observeValue,
      })?
      createMockMacWebView,
      MockWKWebViewConfiguration? mockWebViewConfiguration,
      MockURLRequest Function({required String url, dynamic observeValue})?
      createURLRequest,
      MockWKWebpagePreferences? mockWebpagePreferences,
      bool? javaScriptCanOpenWindowsAutomatically,
    }) {
      final MockWKWebViewConfiguration nonNullMockWebViewConfiguration =
          mockWebViewConfiguration ?? MockWKWebViewConfiguration();
      late final MockUIViewWKWebView nonNullMockWebView;
      late final MockNSViewWKWebView nonNullMockMacWebView;

      PigeonOverrides.wKWebViewConfiguration_new =
          ({
            void Function(
              NSObject pigeonInstance,
              String? keyPath,
              NSObject? object,
              Map<KeyValueChangeKey, Object?>? change,
            )?
            observeValue,
          }) {
            return nonNullMockWebViewConfiguration;
          };
      PigeonOverrides.uIViewWKWebView_new =
          ({
            required WKWebViewConfiguration initialConfiguration,
            void Function(
              NSObject,
              String?,
              NSObject?,
              Map<KeyValueChangeKey, Object?>?,
            )?
            observeValue,
          }) {
            nonNullMockWebView = createMockWebView == null
                ? MockUIViewWKWebView()
                : createMockWebView(
                    nonNullMockWebViewConfiguration,
                    observeValue: observeValue,
                  );
            return nonNullMockWebView;
          };
      PigeonOverrides.nSViewWKWebView_new =
          ({
            required WKWebViewConfiguration initialConfiguration,
            void Function(
              NSObject,
              String?,
              NSObject?,
              Map<KeyValueChangeKey, Object?>?,
            )?
            observeValue,
          }) {
            nonNullMockMacWebView = createMockMacWebView == null
                ? MockNSViewWKWebView()
                : createMockMacWebView(
                    nonNullMockWebViewConfiguration,
                    observeValue: observeValue,
                  );
            return nonNullMockMacWebView;
          };
      PigeonOverrides.wKUIDelegate_new =
          ({
            Future<List<String>?> Function(WKUIDelegate, bool, bool)?
            onFileSelector,
            void Function(
              WKUIDelegate,
              WKWebView,
              WKWebViewConfiguration,
              WKNavigationAction,
            )?
            onCreateWebView,
            required Future<PermissionDecision> Function(
              WKUIDelegate,
              WKWebView,
              WKSecurityOrigin,
              WKFrameInfo,
              MediaCaptureType,
            )
            requestMediaCapturePermission,
            Future<void> Function(WKUIDelegate, WKWebView, String, WKFrameInfo)?
            runJavaScriptAlertPanel,
            required Future<bool> Function(
              WKUIDelegate,
              WKWebView,
              String,
              WKFrameInfo,
            )
            runJavaScriptConfirmPanel,
            Future<String?> Function(
              WKUIDelegate,
              WKWebView,
              String,
              String?,
              WKFrameInfo,
            )?
            runJavaScriptTextInputPanel,
            dynamic observeValue,
          }) {
            return uiDelegate ??
                CapturingUIDelegate(
                  onCreateWebView: onCreateWebView,
                  onFileSelector: onFileSelector,
                  requestMediaCapturePermission: requestMediaCapturePermission,
                  runJavaScriptAlertPanel: runJavaScriptAlertPanel,
                  runJavaScriptConfirmPanel: runJavaScriptConfirmPanel,
                  runJavaScriptTextInputPanel: runJavaScriptTextInputPanel,
                );
          };
      PigeonOverrides.wKScriptMessageHandler_new =
          ({
            required void Function(
              WKScriptMessageHandler,
              WKUserContentController,
              WKScriptMessage,
            )
            didReceiveScriptMessage,
            dynamic observeValue,
          }) {
            return WKScriptMessageHandler.pigeon_detached(
              didReceiveScriptMessage: didReceiveScriptMessage,
            );
          };
      PigeonOverrides.uIScrollViewDelegate_new =
          ({
            void Function(UIScrollViewDelegate, UIScrollView, double, double)?
            scrollViewDidScroll,
            dynamic observeValue,
          }) {
            return scrollViewDelegate ??
                CapturingUIScrollViewDelegate(
                  scrollViewDidScroll: scrollViewDidScroll,
                );
          };
      PigeonOverrides.uRLRequest_new =
          createURLRequest ??
          ({required String url, dynamic observeValue}) => MockURLRequest();
      PigeonOverrides.wKUserScript_new =
          ({
            required String source,
            required UserScriptInjectionTime injectionTime,
            required bool isForMainFrameOnly,
            dynamic observeValue,
          }) {
            return WKUserScript.pigeon_detached(
              source: source,
              injectionTime: injectionTime,
              isForMainFrameOnly: isForMainFrameOnly,
            );
          };
      final PlatformWebViewControllerCreationParams controllerCreationParams =
          WebKitWebViewControllerCreationParams(
            javaScriptCanOpenWindowsAutomatically:
                javaScriptCanOpenWindowsAutomatically,
          );

      final controller = WebKitWebViewController(controllerCreationParams);

      if (defaultTargetPlatform == TargetPlatform.macOS) {
        when(
          nonNullMockMacWebView.configuration,
        ).thenReturn(nonNullMockWebViewConfiguration);
      } else {
        when(
          nonNullMockWebView.scrollView,
        ).thenReturn(mockScrollView ?? MockUIScrollView());
        when(
          nonNullMockWebView.configuration,
        ).thenReturn(nonNullMockWebViewConfiguration);
      }

      when(nonNullMockWebViewConfiguration.getPreferences()).thenAnswer(
        (_) => Future<MockWKPreferences>.value(
          mockPreferences ?? MockWKPreferences(),
        ),
      );
      when(
        nonNullMockWebViewConfiguration.getDefaultWebpagePreferences(),
      ).thenAnswer(
        (_) async => mockWebpagePreferences ?? MockWKWebpagePreferences(),
      );
      when(
        nonNullMockWebViewConfiguration.getUserContentController(),
      ).thenAnswer(
        (_) => Future<MockWKUserContentController>.value(
          mockUserContentController ?? MockWKUserContentController(),
        ),
      );
      when(nonNullMockWebViewConfiguration.getWebsiteDataStore()).thenAnswer(
        (_) => Future<MockWKWebsiteDataStore>.value(
          mockWebsiteDataStore ?? MockWKWebsiteDataStore(),
        ),
      );

      return controller;
    }

    group('WebKitWebViewControllerCreationParams', () {
      test('forwards legacy and structured names to the native configuration', () {
        final config = _SchemeConfiguration();
        PigeonOverrides.wKWebViewConfiguration_new = ({dynamic observeValue}) =>
            config;
        WebKitWebViewControllerCreationParams.fromPlatformWebViewControllerCreationParams(
          _LegacySchemeParams(),
        );
        WebKitWebViewControllerCreationParams.fromPlatformWebViewControllerCreationParams(
          const PlatformWebViewControllerCreationParams(
            customSchemes: ['demo', 'InvalidName'],
          ),
        );
        WebKitWebViewControllerCreationParams.fromPlatformWebViewControllerCreationParams(
          const PlatformWebViewControllerCreationParams(
            customSchemes: ['legacy'],
            customSchemeConfigurations: [WebViewCustomScheme(scheme: 'app')],
          ),
        );
        expect(config.calls, [
          ['demo'],
          ['demo', 'InvalidName'],
          ['legacy', 'app'],
        ]);
      });

      test('allowsInlineMediaPlayback', () {
        final mockConfiguration = MockWKWebViewConfiguration();

        PigeonOverrides.wKWebViewConfiguration_new = ({dynamic observeValue}) =>
            mockConfiguration;
        WebKitWebViewControllerCreationParams(allowsInlineMediaPlayback: true);

        verify(mockConfiguration.setAllowsInlineMediaPlayback(true));
      });

      test('limitsNavigationsToAppBoundDomains', () {
        final mockConfiguration = MockWKWebViewConfiguration();
        when(
          mockConfiguration.setLimitsNavigationsToAppBoundDomains(true),
        ).thenAnswer((_) async => true);

        PigeonOverrides.wKWebViewConfiguration_new = ({dynamic observeValue}) =>
            mockConfiguration;
        WebKitWebViewControllerCreationParams(
          limitsNavigationsToAppBoundDomains: true,
        );

        verify(mockConfiguration.setLimitsNavigationsToAppBoundDomains(true));
      });

      test(
        'limitsNavigationsToAppBoundDomains logs on unsupported macOS',
        () async {
          debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
          final mockConfiguration = MockWKWebViewConfiguration();
          when(
            mockConfiguration.setLimitsNavigationsToAppBoundDomains(true),
          ).thenAnswer((_) async => false);
          PigeonOverrides.wKWebViewConfiguration_new =
              ({dynamic observeValue}) => mockConfiguration;
          final DebugPrintCallback previousDebugPrint = debugPrint;
          final List<String?> logs = <String?>[];
          debugPrint = (String? message, {int? wrapWidth}) {
            logs.add(message);
          };
          addTearDown(() {
            debugPrint = previousDebugPrint;
          });

          WebKitWebViewControllerCreationParams(
            limitsNavigationsToAppBoundDomains: true,
          );
          await pumpEventQueue();

          expect(
            logs,
            contains(contains('limitsNavigationsToAppBoundDomains')),
          );
          expect(logs, contains(contains('macOS 11.0 or later')));
        },
      );

      test(
        'limitsNavigationsToAppBoundDomains contains native failures',
        () async {
          final mockConfiguration = MockWKWebViewConfiguration();
          when(
            mockConfiguration.setLimitsNavigationsToAppBoundDomains(true),
          ).thenAnswer(
            (_) => Future<bool>.error(
              StateError('configuration failure\nsecond line'),
            ),
          );
          PigeonOverrides.wKWebViewConfiguration_new =
              ({dynamic observeValue}) => mockConfiguration;
          final DebugPrintCallback previousDebugPrint = debugPrint;
          final List<String> logs = <String>[];
          debugPrint = (String? message, {int? wrapWidth}) {
            if (message != null) {
              logs.add(message);
            }
          };
          addTearDown(() {
            debugPrint = previousDebugPrint;
          });

          WebKitWebViewControllerCreationParams(
            limitsNavigationsToAppBoundDomains: true,
          );
          await pumpEventQueue();

          expect(logs, hasLength(1));
          expect(logs.single, contains('failed to configure'));
          expect(logs.single, isNot(contains('\n')));
        },
      );

      test(
        'limitsNavigationsToAppBoundDomains is not called if it uses default value (false)',
        () {
          final mockConfiguration = MockWKWebViewConfiguration();

          PigeonOverrides.wKWebViewConfiguration_new =
              ({dynamic observeValue}) => mockConfiguration;
          WebKitWebViewControllerCreationParams();

          verifyNever(
            mockConfiguration.setLimitsNavigationsToAppBoundDomains(any),
          );
        },
      );

      test('mediaTypesRequiringUserAction', () {
        final mockConfiguration = MockWKWebViewConfiguration();

        PigeonOverrides.wKWebViewConfiguration_new = ({dynamic observeValue}) =>
            mockConfiguration;
        WebKitWebViewControllerCreationParams(
          mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{
            PlaybackMediaTypes.video,
          },
        );

        verify(
          mockConfiguration.setMediaTypesRequiringUserActionForPlayback(
            AudiovisualMediaType.video,
          ),
        );
      });

      test(
        'mediaTypesRequiringUserAction defaults to include audio and video',
        () {
          final mockConfiguration = MockWKWebViewConfiguration();

          PigeonOverrides.wKWebViewConfiguration_new =
              ({dynamic observeValue}) => mockConfiguration;
          WebKitWebViewControllerCreationParams();

          verify(
            mockConfiguration.setMediaTypesRequiringUserActionForPlayback(
              AudiovisualMediaType.all,
            ),
          );
        },
      );

      test(
        'mediaTypesRequiringUserAction sets value to none if set is empty',
        () {
          final mockConfiguration = MockWKWebViewConfiguration();

          PigeonOverrides.wKWebViewConfiguration_new =
              ({dynamic observeValue}) => mockConfiguration;
          WebKitWebViewControllerCreationParams(
            mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
          );

          verify(
            mockConfiguration.setMediaTypesRequiringUserActionForPlayback(
              AudiovisualMediaType.none,
            ),
          );
        },
      );
    });

    test('generic media policy configures Apple before view creation', () {
      createControllerWithMocks();
      const generic = PlatformWebViewControllerCreationParams(
        mediaPlaybackPolicy: WebViewMediaPlaybackPolicy.allowWithoutUserGesture,
      );
      final params =
          WebKitWebViewControllerCreationParams.fromPlatformWebViewControllerCreationParams(
            generic,
          );
      expect(params.mediaTypesRequiringUserAction, isEmpty);
      expect(params.mediaPlaybackPolicy, generic.mediaPlaybackPolicy);
      final explicit =
          WebKitWebViewControllerCreationParams.fromPlatformWebViewControllerCreationParams(
            generic,
            mediaTypesRequiringUserAction: {PlaybackMediaTypes.audio},
          );
      expect(explicit.mediaTypesRequiringUserAction, {
        PlaybackMediaTypes.audio,
      });
    });

    test(
      'file selectors receive hints, cancel errors and restore defaults',
      () async {
        final native = FileSelectorWebView();
        final controller = createControllerWithMocks(
          createMockWebView: (_, {dynamic observeValue}) => native,
        );
        WebViewFileSelectorParams? received;
        await controller.setFileSelector((params) async {
          received = params;
          return ['/one', '/two'];
        });
        expect(native.fileSelectorEnabled, isTrue);
        final delegate = CapturingUIDelegate.lastCreatedDelegate;
        expect(await delegate.onFileSelector!(delegate, true, true), [
          '/one',
          '/two',
        ]);
        expect(received!.mode, WebViewFileSelectorMode.openMultiple);
        expect(received!.allowsDirectories, isTrue);
        expect(received!.isCaptureEnabled, isNull);
        await controller.setFileSelector(
          (_) async => throw StateError('picker failed'),
        );
        expect(await delegate.onFileSelector!(delegate, false, false), isEmpty);
        await controller.setFileSelector(null);
        expect(native.fileSelectorEnabled, isFalse);
        expect(await delegate.onFileSelector!(delegate, false, false), isEmpty);
      },
    );

    test('loadFile', () async {
      final mockWebView = MockUIViewWKWebView();

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      await controller.loadFile('/path/to/file.html');
      verify(mockWebView.loadFileUrl('/path/to/file.html', '/path/to'));
    });

    group('loadFileWithParams', () {
      test('Using LoadFileParams model', () async {
        final mockWebView = MockUIViewWKWebView();

        final WebKitWebViewController controller = createControllerWithMocks(
          createMockWebView: (_, {dynamic observeValue}) => mockWebView,
        );

        await controller.loadFileWithParams(
          const LoadFileParams(absoluteFilePath: '/path/to/file.html'),
        );
        verify(mockWebView.loadFileUrl('/path/to/file.html', '/path/to'));
      });

      test('Using WebKitLoadFileParams with custom readAccessPath', () async {
        final mockWebView = MockUIViewWKWebView();

        final WebKitWebViewController controller = createControllerWithMocks(
          createMockWebView: (_, {dynamic observeValue}) => mockWebView,
        );

        await controller.loadFileWithParams(
          WebKitLoadFileParams(
            absoluteFilePath: '/path/to/file.html',
            readAccessPath: '/path/to/resources/',
          ),
        );
        verify(
          mockWebView.loadFileUrl('/path/to/file.html', '/path/to/resources/'),
        );
      });
    });

    test('loadFlutterAsset', () async {
      final mockWebView = MockUIViewWKWebView();

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      await controller.loadFlutterAsset('test_assets/index.html');
      verify(mockWebView.loadFlutterAsset('test_assets/index.html'));
    });

    test('loadHtmlString', () async {
      final mockWebView = MockUIViewWKWebView();

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      const htmlString = '<html lang=""><body>Test data.</body></html>';
      await controller.loadHtmlString(htmlString, baseUrl: 'baseUrl');

      verify(
        mockWebView.loadHtmlString(
          '<html lang=""><body>Test data.</body></html>',
          'baseUrl',
        ),
      );
    });

    group('loadRequest', () {
      test('Throws ArgumentError for empty scheme', () async {
        final mockWebView = MockUIViewWKWebView();

        final WebKitWebViewController controller = createControllerWithMocks(
          createMockWebView: (_, {dynamic observeValue}) => mockWebView,
        );

        expect(
          () async => controller.loadRequest(
            LoadRequestParams(uri: Uri.parse('www.google.com')),
          ),
          throwsA(isA<ArgumentError>()),
        );
      });

      test('GET without headers', () async {
        final mockWebView = MockUIViewWKWebView();
        final mockRequest = MockURLRequest();

        final WebKitWebViewController controller = createControllerWithMocks(
          createMockWebView: (_, {dynamic observeValue}) => mockWebView,
          createURLRequest: ({required String url, dynamic observeValue}) {
            expect(url, 'https://www.google.com');
            return mockRequest;
          },
        );

        await controller.loadRequest(
          LoadRequestParams(uri: Uri.parse('https://www.google.com')),
        );

        final request =
            verify(mockWebView.load(captureAny)).captured.single as URLRequest;
        verify(request.setAllHttpHeaderFields(<String, String>{}));
        verify(request.setHttpMethod('get'));
      });

      test('GET with headers', () async {
        final mockWebView = MockUIViewWKWebView();

        final WebKitWebViewController controller = createControllerWithMocks(
          createMockWebView: (_, {dynamic observeValue}) => mockWebView,
        );

        await controller.loadRequest(
          LoadRequestParams(
            uri: Uri.parse('https://www.google.com'),
            headers: const <String, String>{'a': 'header'},
          ),
        );

        final request =
            verify(mockWebView.load(captureAny)).captured.single as URLRequest;
        verify(request.setAllHttpHeaderFields(<String, String>{'a': 'header'}));
        verify(request.setHttpMethod('get'));
      });

      test('POST without body', () async {
        final mockWebView = MockUIViewWKWebView();

        final WebKitWebViewController controller = createControllerWithMocks(
          createMockWebView: (_, {dynamic observeValue}) => mockWebView,
        );

        await controller.loadRequest(
          LoadRequestParams(
            uri: Uri.parse('https://www.google.com'),
            method: LoadRequestMethod.post,
          ),
        );

        final request =
            verify(mockWebView.load(captureAny)).captured.single as URLRequest;
        verify(request.setHttpMethod('post'));
      });

      test('POST with body', () async {
        final mockWebView = MockUIViewWKWebView();

        final WebKitWebViewController controller = createControllerWithMocks(
          createMockWebView: (_, {dynamic observeValue}) => mockWebView,
        );

        await controller.loadRequest(
          LoadRequestParams(
            uri: Uri.parse('https://www.google.com'),
            method: LoadRequestMethod.post,
            body: Uint8List.fromList('Test Body'.codeUnits),
          ),
        );

        final request =
            verify(mockWebView.load(captureAny)).captured.single as URLRequest;
        verify(request.setHttpMethod('post'));
        verify(request.setHttpBody(Uint8List.fromList('Test Body'.codeUnits)));
      });
    });

    test('canGoBack', () {
      final mockWebView = MockUIViewWKWebView();

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      when(
        mockWebView.canGoBack(),
      ).thenAnswer((_) => Future<bool>.value(false));
      expect(controller.canGoBack(), completion(false));
    });

    test('canGoForward', () {
      final mockWebView = MockUIViewWKWebView();

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      when(
        mockWebView.canGoForward(),
      ).thenAnswer((_) => Future<bool>.value(true));
      expect(controller.canGoForward(), completion(true));
    });

    test('goBack', () async {
      final mockWebView = MockUIViewWKWebView();

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      await controller.goBack();
      verify(mockWebView.goBack());
    });

    test('goForward', () async {
      final mockWebView = MockUIViewWKWebView();

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      await controller.goForward();
      verify(mockWebView.goForward());
    });

    test('reload', () async {
      final mockWebView = MockUIViewWKWebView();

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      await controller.reload();
      verify(mockWebView.reload());
    });

    test('setAllowsBackForwardNavigationGestures', () async {
      final mockWebView = MockUIViewWKWebView();

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      await controller.setAllowsBackForwardNavigationGestures(true);
      verify(mockWebView.setAllowsBackForwardNavigationGestures(true));
    });

    test('runJavaScriptReturningResult', () {
      final mockWebView = MockUIViewWKWebView();

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      final result = Object();
      when(
        mockWebView.evaluateJavaScript('runJavaScript'),
      ).thenAnswer((_) => Future<Object>.value(result));
      expect(
        controller.runJavaScriptReturningResult('runJavaScript'),
        completion(result),
      );
    });

    test('runJavaScriptReturningResult throws error on null return value', () {
      final mockWebView = MockUIViewWKWebView();

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      when(
        mockWebView.evaluateJavaScript('runJavaScript'),
      ).thenAnswer((_) => Future<String?>.value());
      expect(
        () => controller.runJavaScriptReturningResult('runJavaScript'),
        throwsArgumentError,
      );
    });

    test('callAsyncJavaScript forwards function body and arguments', () async {
      final MockUIViewWKWebView mockWebView = MockUIViewWKWebView();
      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );
      String? nativeFunctionBody;
      when(
        mockWebView.callAsyncJavaScript(any, <String, Object?>{'value': 6}),
      ).thenAnswer((Invocation call) async {
        nativeFunctionBody = call.positionalArguments.first as String;
        return '{"value":"7"}';
      });

      final Object? result = await controller.callAsyncJavaScript(
        JavaScriptInvocationParams(
          functionBody: 'return value + 1;',
          arguments: const <String, Object?>{'value': 6},
        ),
      );

      expect(result, 7);
      expect(nativeFunctionBody, contains('return value + 1;'));
      expect(nativeFunctionBody, contains('JSON.stringify(__webviewAllValue)'));
      verify(
        mockWebView.callAsyncJavaScript(any, <String, Object?>{'value': 6}),
      ).called(1);
    });

    test('callAsyncJavaScript normalizes structured native results', () async {
      final MockUIViewWKWebView mockWebView = MockUIViewWKWebView();
      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );
      when(
        mockWebView.callAsyncJavaScript(any, const <String, Object?>{}),
      ).thenAnswer(
        (_) async => r'{"value":"{\"items\":[1,true,null],\"name\":\"test\"}"}',
      );

      final Object? result = await controller.callAsyncJavaScript(
        JavaScriptInvocationParams(functionBody: 'return {};'),
      );

      expect(result, <String, Object?>{
        'items': <Object?>[1, true, null],
        'name': 'test',
      });
    });

    test('callAsyncJavaScript rejects malformed native results', () async {
      final MockUIViewWKWebView mockWebView = MockUIViewWKWebView();
      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );
      when(
        mockWebView.callAsyncJavaScript(any, const <String, Object?>{}),
      ).thenAnswer((_) async => 7);

      await expectLater(
        controller.callAsyncJavaScript(
          JavaScriptInvocationParams(functionBody: 'return 7;'),
        ),
        throwsA(
          isA<JavaScriptExecutionException>().having(
            (JavaScriptExecutionException error) => error.name,
            'name',
            'SerializationError',
          ),
        ),
      );
    });

    test('callAsyncJavaScript preserves JavaScript error details', () async {
      final MockUIViewWKWebView mockWebView = MockUIViewWKWebView();
      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );
      when(
        mockWebView.callAsyncJavaScript(any, const <String, Object?>{}),
      ).thenThrow(
        PlatformException(
          code: 'FWFJavaScriptException',
          message: 'fallback',
          details: const <String, Object?>{
            'name': 'TypeError',
            'message': 'invalid value',
            'stack': 'function@page.js:1',
          },
        ),
      );

      final Future<Object?> invocation = controller.callAsyncJavaScript(
        JavaScriptInvocationParams(functionBody: 'throw new TypeError();'),
      );

      await expectLater(
        invocation,
        throwsA(
          isA<JavaScriptExecutionException>()
              .having(
                (JavaScriptExecutionException error) => error.name,
                'name',
                'TypeError',
              )
              .having(
                (JavaScriptExecutionException error) => error.message,
                'message',
                'invalid value',
              )
              .having(
                (JavaScriptExecutionException error) =>
                    error.javaScriptStackTrace,
                'javaScriptStackTrace',
                'function@page.js:1',
              ),
        ),
      );
    });

    test(
      'legacy async JavaScript expires and isolates its result slot',
      () async {
        final MockUIViewWKWebView mockWebView = MockUIViewWKWebView();
        final WebKitWebViewController controller = createControllerWithMocks(
          createMockWebView: (_, {dynamic observeValue}) => mockWebView,
        );
        final List<String> evaluatedScripts = <String>[];
        when(
          mockWebView.callAsyncJavaScript(any, const <String, Object?>{
            'value': 6,
          }),
        ).thenThrow(
          PlatformException(code: 'FWFCallAsyncJavaScriptUnavailable'),
        );
        when(mockWebView.evaluateJavaScript(any)).thenAnswer((Invocation call) {
          final String script = call.positionalArguments.single as String;
          evaluatedScripts.add(script);
          if (script.contains('const slot = values && values[')) {
            return Future<Object?>.value('{"state":"fulfilled","value":"7"}');
          }
          return Future<Object?>.value();
        });

        final Object? result = await controller.callAsyncJavaScript(
          JavaScriptInvocationParams(
            functionBody: 'return value + 1;',
            arguments: const <String, Object?>{'value': 6},
          ),
        );

        expect(result, 7);
        final String setupScript = evaluatedScripts.first;
        expect(setupScript, contains('const slot = {result: null};'));
        expect(setupScript, contains('results['));
        expect(setupScript, contains('] !== slot'));
        expect(setupScript, contains('setTimeout(release,'));
        expect(
          evaluatedScripts,
          contains(contains('delete window.__webviewAllAsyncResults[')),
        );
      },
    );

    test('registers and removes document-start user scripts', () async {
      final MockWKUserContentController userContentController =
          MockWKUserContentController();
      final WebKitWebViewController controller = createControllerWithMocks(
        mockUserContentController: userContentController,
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
      final WKUserScript script =
          verify(
                userContentController.addUserScript(captureAny),
              ).captured.single
              as WKUserScript;
      expect(script.source, contains('window.provider = {};'));
      expect(script.source, contains('}).call(globalThis);'));
      expect(script.source, isNot(contains('globalThis.top !== globalThis')));
      expect(script.injectionTime, UserScriptInjectionTime.atDocumentStart);
      expect(script.isForMainFrameOnly, isTrue);

      clearInteractions(userContentController);
      await controller.removeUserScript(identifier);
      verify(userContentController.removeAllUserScripts()).called(1);
      verifyNever(userContentController.addUserScript(any));
    });

    test('closes an offscreen WebView exactly once', () async {
      final MockUIViewWKWebView mockWebView = MockUIViewWKWebView();
      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      await controller.closeOffscreenWebView();
      await controller.closeOffscreenWebView();

      verify(mockWebView.dispose()).called(1);
      verify(
        mockWebView.removeObserver(mockWebView, 'estimatedProgress'),
      ).called(1);
      verify(mockWebView.removeObserver(mockWebView, 'URL')).called(1);
      verify(mockWebView.removeObserver(mockWebView, 'canGoBack')).called(1);
      clearInteractions(mockWebView);
      expect(await controller.setPageZoom(2), isFalse);
      verifyZeroInteractions(mockWebView);
    });

    test('runJavaScript', () {
      final mockWebView = MockUIViewWKWebView();

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      when(
        mockWebView.evaluateJavaScript('runJavaScript'),
      ).thenAnswer((_) => Future<String>.value('returnString'));
      expect(controller.runJavaScript('runJavaScript'), completes);
    });

    test(
      'runJavaScript ignores exception with unsupported javaScript type',
      () {
        final mockWebView = MockUIViewWKWebView();

        final WebKitWebViewController controller = createControllerWithMocks(
          createMockWebView: (_, {dynamic observeValue}) => mockWebView,
        );

        when(mockWebView.evaluateJavaScript('runJavaScript')).thenThrow(
          PlatformException(
            code: '',
            details: NSError.pigeon_detached(
              code: WKErrorCode.javaScriptResultTypeIsUnsupported,
              domain: '',
              userInfo: const <String, Object?>{},
            ),
          ),
        );
        expect(controller.runJavaScript('runJavaScript'), completes);
      },
    );

    test('getTitle', () async {
      final mockWebView = MockUIViewWKWebView();

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      when(
        mockWebView.getTitle(),
      ).thenAnswer((_) => Future<String>.value('Web Title'));
      expect(controller.getTitle(), completion('Web Title'));
    });

    test('currentUrl', () {
      final mockWebView = MockUIViewWKWebView();

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      when(
        mockWebView.getUrl(),
      ).thenAnswer((_) => Future<String>.value('myUrl.com'));
      expect(controller.currentUrl(), completion('myUrl.com'));
    });

    test('scrollTo', () async {
      final mockScrollView = MockUIScrollView();

      final WebKitWebViewController controller = createControllerWithMocks(
        mockScrollView: mockScrollView,
      );

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

      await controller.scrollTo(2, 4);
      verify(mockScrollView.setContentOffset(2.0, 4.0));

      debugDefaultTargetPlatformOverride = null;
    });

    test('scrollBy', () async {
      final mockScrollView = MockUIScrollView();

      final WebKitWebViewController controller = createControllerWithMocks(
        mockScrollView: mockScrollView,
      );

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

      await controller.scrollBy(2, 4);
      verify(mockScrollView.scrollBy(2.0, 4.0));

      debugDefaultTargetPlatformOverride = null;
    });

    test('getScrollPosition', () {
      final mockScrollView = MockUIScrollView();

      final WebKitWebViewController controller = createControllerWithMocks(
        mockScrollView: mockScrollView,
      );

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

      when(
        mockScrollView.getContentOffset(),
      ).thenAnswer((_) => Future<List<double>>.value(<double>[8.0, 16.0]));
      expect(
        controller.getScrollPosition(),
        completion(const Offset(8.0, 16.0)),
      );

      debugDefaultTargetPlatformOverride = null;
    });

    test('setVerticalScrollBarEnabled', () async {
      final mockScrollView = MockUIScrollView();

      final WebKitWebViewController controller = createControllerWithMocks(
        mockScrollView: mockScrollView,
      );

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

      await controller.setVerticalScrollBarEnabled(true);
      verify(mockScrollView.setShowsVerticalScrollIndicator(true));

      debugDefaultTargetPlatformOverride = null;
    });

    test('setHorizontalScrollBarEnabled', () async {
      final mockScrollView = MockUIScrollView();

      final WebKitWebViewController controller = createControllerWithMocks(
        mockScrollView: mockScrollView,
      );

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

      await controller.setHorizontalScrollBarEnabled(false);
      verify(mockScrollView.setShowsHorizontalScrollIndicator(false));

      debugDefaultTargetPlatformOverride = null;
    });

    test('supportsSetScrollBarsEnabled returns true for iOS', () {
      final mockScrollView = MockUIScrollView();

      final WebKitWebViewController controller = createControllerWithMocks(
        mockScrollView: mockScrollView,
      );

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

      expect(controller.supportsSetScrollBarsEnabled(), true);

      debugDefaultTargetPlatformOverride = null;
    });

    test('supportsSetScrollBarsEnabled returns false for macOS', () {
      final mockScrollView = MockUIScrollView();

      final WebKitWebViewController controller = createControllerWithMocks(
        mockScrollView: mockScrollView,
      );

      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;

      expect(controller.supportsSetScrollBarsEnabled(), false);

      debugDefaultTargetPlatformOverride = null;
    });

    test('unsupported macOS scrolling APIs log and safely return', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final WebKitWebViewController controller = createControllerWithMocks();
      final DebugPrintCallback previousDebugPrint = debugPrint;
      final List<String> logs = <String>[];
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) {
          logs.add(message);
        }
      };
      addTearDown(() {
        debugPrint = previousDebugPrint;
      });

      await controller.scrollTo(2, 4);
      await controller.scrollBy(2, 4);
      expect(await controller.getScrollPosition(), Offset.zero);
      await controller.setVerticalScrollBarEnabled(true);
      await controller.setHorizontalScrollBarEnabled(true);
      await controller.setOverScrollMode(WebViewOverScrollMode.never);
      await controller.setOnScrollPositionChange(null);

      for (final String method in <String>[
        'scrollTo',
        'scrollBy',
        'getScrollPosition',
        'setVerticalScrollBarEnabled',
        'setHorizontalScrollBarEnabled',
        'setOverScrollMode',
        'setOnScrollPositionChange',
      ]) {
        expect(logs, contains(contains(method)));
      }
      expect(
        logs,
        contains(contains('not available through public macOS WKWebView APIs')),
      );
      expect(logs, contains(contains('Returning Offset.zero')));
    });

    test('disable zoom', () async {
      final mockUserContentController = MockWKUserContentController();

      final WebKitWebViewController controller = createControllerWithMocks(
        mockUserContentController: mockUserContentController,
      );

      await controller.enableZoom(false);

      final zoomScript =
          verify(
                mockUserContentController.addUserScript(captureAny),
              ).captured.first
              as WKUserScript;
      expect(zoomScript.isForMainFrameOnly, isTrue);
      expect(zoomScript.injectionTime, UserScriptInjectionTime.atDocumentEnd);
      expect(
        zoomScript.source,
        "var meta = document.createElement('meta');\n"
        "meta.name = 'viewport';\n"
        "meta.content = 'width=device-width, initial-scale=1.0, maximum-scale=1.0, "
        "user-scalable=no';\n"
        "var head = document.getElementsByTagName('head')[0];head.appendChild(meta);",
      );
    });

    test('setBackgroundColor', () async {
      final mockWebView = MockUIViewWKWebView();
      final mockScrollView = MockUIScrollView();

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
        mockScrollView: mockScrollView,
      );

      final transparentUiColor = UIColor.pigeon_detached();
      final redUiColor = UIColor.pigeon_detached();
      PigeonOverrides.uIColor_new =
          ({
            required double red,
            required double green,
            required double blue,
            required double alpha,
            dynamic observeValue,
          }) {
            if (red == Colors.transparent.r &&
                green == Colors.transparent.g &&
                blue == Colors.transparent.b &&
                alpha == Colors.transparent.a) {
              return transparentUiColor;
            } else if (red == Colors.red.r &&
                green == Colors.red.g &&
                blue == Colors.red.b &&
                alpha == Colors.red.a) {
              return redUiColor;
            }

            return UIColor.pigeon_detached();
          };

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

      await controller.setBackgroundColor(Colors.red);

      // UIScrollView.setBackgroundColor must be called last.
      verifyInOrder(<Object>[
        mockWebView.setOpaque(false),
        mockWebView.setBackgroundColor(transparentUiColor),
        mockScrollView.setBackgroundColor(redUiColor),
      ]);

      debugDefaultTargetPlatformOverride = null;
    });

    test('macOS uses native background color and magnification APIs', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final MockNSViewWKWebView mockWebView = MockNSViewWKWebView();
      when(
        mockWebView.setUnderPageBackgroundColor(
          Colors.red.r,
          Colors.red.g,
          Colors.red.b,
          Colors.red.a,
        ),
      ).thenAnswer((_) async => true);
      final WebKitWebViewController controller = createControllerWithMocks(
        createMockMacWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      await controller.setBackgroundColor(Colors.red);
      await controller.enableZoom(false);

      verify(
        mockWebView.setUnderPageBackgroundColor(
          Colors.red.r,
          Colors.red.g,
          Colors.red.b,
          Colors.red.a,
        ),
      );
      verify(mockWebView.setAllowsMagnification(false));
    });

    test('macOS logs when background color needs a newer version', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final MockNSViewWKWebView mockWebView = MockNSViewWKWebView();
      when(
        mockWebView.setUnderPageBackgroundColor(any, any, any, any),
      ).thenAnswer((_) async => false);
      final WebKitWebViewController controller = createControllerWithMocks(
        createMockMacWebView: (_, {dynamic observeValue}) => mockWebView,
      );
      final DebugPrintCallback previousDebugPrint = debugPrint;
      final List<String?> logs = <String?>[];
      debugPrint = (String? message, {int? wrapWidth}) {
        logs.add(message);
      };
      addTearDown(() {
        debugPrint = previousDebugPrint;
      });

      await controller.setBackgroundColor(Colors.red);

      expect(logs, contains(contains('setBackgroundColor')));
      expect(logs, contains(contains('macOS 12.0 or later')));
    });

    test('userAgent', () async {
      final mockWebView = MockUIViewWKWebView();

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      await controller.setUserAgent('MyUserAgent');
      verify(mockWebView.setCustomUserAgent('MyUserAgent'));
    });

    test('enable JavaScript', () async {
      final mockWebpagePreferences = MockWKWebpagePreferences();

      final WebKitWebViewController controller = createControllerWithMocks(
        mockWebpagePreferences: mockWebpagePreferences,
      );

      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);

      verify(mockWebpagePreferences.setAllowsContentJavaScript(true));
    });

    test('disable JavaScript', () async {
      final mockWebpagePreferences = MockWKWebpagePreferences();

      final WebKitWebViewController controller = createControllerWithMocks(
        mockWebpagePreferences: mockWebpagePreferences,
      );

      await controller.setJavaScriptMode(JavaScriptMode.disabled);

      verify(mockWebpagePreferences.setAllowsContentJavaScript(false));
    });

    for (final String errorCode in <String>[
      'PigeonUnsupportedOperationError',
      'FWFUnsupportedVersionError',
    ]) {
      test(
        'enable JavaScript falls back to WKPreferences for $errorCode',
        () async {
          final mockPreferences = MockWKPreferences();
          final mockWebpagePreferences = MockWKWebpagePreferences();
          when(
            mockWebpagePreferences.setAllowsContentJavaScript(any),
          ).thenThrow(PlatformException(code: errorCode));

          final WebKitWebViewController controller = createControllerWithMocks(
            mockPreferences: mockPreferences,
            mockWebpagePreferences: mockWebpagePreferences,
          );

          await controller.setJavaScriptMode(JavaScriptMode.unrestricted);

          verify(mockPreferences.setJavaScriptEnabled(true));
        },
      );
    }

    test('setJavaScriptMode rethrows unrelated platform failures', () async {
      final mockWebpagePreferences = MockWKWebpagePreferences();
      when(
        mockWebpagePreferences.setAllowsContentJavaScript(any),
      ).thenThrow(PlatformException(code: 'WebKitFailure'));

      final WebKitWebViewController controller = createControllerWithMocks(
        mockWebpagePreferences: mockWebpagePreferences,
      );

      await expectLater(
        controller.setJavaScriptMode(JavaScriptMode.unrestricted),
        throwsA(
          isA<PlatformException>().having(
            (PlatformException exception) => exception.code,
            'code',
            'WebKitFailure',
          ),
        ),
      );
    });

    test(
      'setJavaScriptMode sets javaScriptCanOpenWindowsAutomatically from creation params',
      () async {
        final mockPreferences = MockWKPreferences();
        final mockWebpagePreferences = MockWKWebpagePreferences();

        final WebKitWebViewController controller = createControllerWithMocks(
          mockPreferences: mockPreferences,
          mockWebpagePreferences: mockWebpagePreferences,
          javaScriptCanOpenWindowsAutomatically: true,
        );

        await controller.setJavaScriptMode(JavaScriptMode.unrestricted);

        verify(mockPreferences.setJavaScriptCanOpenWindowsAutomatically(true));
      },
    );

    test(
      'setJavaScriptMode does not set javaScriptCanOpenWindowsAutomatically when null',
      () async {
        final mockPreferences = MockWKPreferences();
        final mockWebpagePreferences = MockWKWebpagePreferences();

        final WebKitWebViewController controller = createControllerWithMocks(
          mockPreferences: mockPreferences,
          mockWebpagePreferences: mockWebpagePreferences,
        );

        await controller.setJavaScriptMode(JavaScriptMode.unrestricted);

        verifyNever(
          mockPreferences.setJavaScriptCanOpenWindowsAutomatically(any),
        );
      },
    );

    test('clearCache', () {
      final mockWebsiteDataStore = MockWKWebsiteDataStore();

      final WebKitWebViewController controller = createControllerWithMocks(
        mockWebsiteDataStore: mockWebsiteDataStore,
      );
      when(
        mockWebsiteDataStore.removeDataOfTypes(<WebsiteDataType>[
          WebsiteDataType.memoryCache,
          WebsiteDataType.diskCache,
          WebsiteDataType.offlineWebApplicationCache,
        ], 0),
      ).thenAnswer((_) => Future<bool>.value(false));

      expect(controller.clearCache(), completes);
    });

    test('clearLocalStorage', () {
      final mockWebsiteDataStore = MockWKWebsiteDataStore();

      final WebKitWebViewController controller = createControllerWithMocks(
        mockWebsiteDataStore: mockWebsiteDataStore,
      );
      when(
        mockWebsiteDataStore.removeDataOfTypes(<WebsiteDataType>[
          WebsiteDataType.localStorage,
        ], 0),
      ).thenAnswer((_) => Future<bool>.value(false));

      expect(controller.clearLocalStorage(), completes);
    });

    test('addJavaScriptChannel', () async {
      PigeonOverrides.wKScriptMessageHandler_new =
          ({
            required void Function(
              WKScriptMessageHandler,
              WKUserContentController,
              WKScriptMessage,
            )
            didReceiveScriptMessage,
            dynamic observeValue,
          }) {
            return WKScriptMessageHandler.pigeon_detached(
              didReceiveScriptMessage: didReceiveScriptMessage,
            );
          };

      final javaScriptChannelParams = WebKitJavaScriptChannelParams(
        name: 'name',
        onMessageReceived: (JavaScriptMessage message) {},
      );

      final mockUserContentController = MockWKUserContentController();

      final WebKitWebViewController controller = createControllerWithMocks(
        mockUserContentController: mockUserContentController,
      );

      await controller.addJavaScriptChannel(javaScriptChannelParams);
      verify(
        mockUserContentController.addScriptMessageHandler(
          argThat(isA<WKScriptMessageHandler>()),
          'name',
        ),
      );

      final userScript =
          verify(
                mockUserContentController.addUserScript(captureAny),
              ).captured.single
              as WKUserScript;
      expect(
        userScript.source,
        'window["name"] = window.webkit.messageHandlers["name"];',
      );
      expect(userScript.injectionTime, UserScriptInjectionTime.atDocumentStart);
    });

    test('addJavaScriptChannel safely encodes arbitrary names', () async {
      PigeonOverrides.wKScriptMessageHandler_new =
          ({
            required void Function(
              WKScriptMessageHandler,
              WKUserContentController,
              WKScriptMessage,
            )
            didReceiveScriptMessage,
            dynamic observeValue,
          }) {
            return WKScriptMessageHandler.pigeon_detached(
              didReceiveScriptMessage: didReceiveScriptMessage,
            );
          };
      final mockUserContentController = MockWKUserContentController();
      final WebKitWebViewController controller = createControllerWithMocks(
        mockUserContentController: mockUserContentController,
      );

      await controller.addJavaScriptChannel(
        JavaScriptChannelParams(
          name: 'channel-name',
          onMessageReceived: (_) {},
        ),
      );

      final WKUserScript userScript =
          verify(
                mockUserContentController.addUserScript(captureAny),
              ).captured.single
              as WKUserScript;
      expect(
        userScript.source,
        'window["channel-name"] = '
        'window.webkit.messageHandlers["channel-name"];',
      );
    });

    test('addJavaScriptChannel rejects an empty name', () async {
      final WebKitWebViewController controller = createControllerWithMocks();

      await expectLater(
        controller.addJavaScriptChannel(
          JavaScriptChannelParams(name: '', onMessageReceived: (_) {}),
        ),
        throwsArgumentError,
      );
    });

    test('addJavaScriptChannel rejects a concurrent duplicate name', () async {
      PigeonOverrides.wKScriptMessageHandler_new =
          ({
            required void Function(
              WKScriptMessageHandler,
              WKUserContentController,
              WKScriptMessage,
            )
            didReceiveScriptMessage,
            dynamic observeValue,
          }) {
            return WKScriptMessageHandler.pigeon_detached(
              didReceiveScriptMessage: didReceiveScriptMessage,
            );
          };

      final mockUserContentController = MockWKUserContentController();
      final WebKitWebViewController controller = createControllerWithMocks(
        mockUserContentController: mockUserContentController,
      );

      const nonUniqueName = 'name';
      final javaScriptChannelParams = WebKitJavaScriptChannelParams(
        name: nonUniqueName,
        onMessageReceived: (JavaScriptMessage message) {},
      );
      final Future<void> firstRegistration = controller.addJavaScriptChannel(
        javaScriptChannelParams,
      );
      final Future<void> duplicateRegistration = controller
          .addJavaScriptChannel(
            JavaScriptChannelParams(
              name: nonUniqueName,
              onMessageReceived: (_) {},
            ),
          );

      await firstRegistration;
      await expectLater(duplicateRegistration, throwsArgumentError);
    });

    group('JavaScript channel worlds', () {
      setUp(() {
        PigeonOverrides.wKScriptMessageHandler_new =
            ({required didReceiveScriptMessage, dynamic observeValue}) =>
                WKScriptMessageHandler.pigeon_detached(
                  didReceiveScriptMessage: didReceiveScriptMessage,
                );
      });

      test('removed isolated channel name can be reused in the page', () async {
        final native = WorldAwareUserContentController();
        final controller = createControllerWithMocks(
          mockUserContentController: native,
        );
        final params = JavaScriptChannelParams(
          name: 'Bridge',
          onMessageReceived: (_) {},
        );

        await controller.addJavaScriptChannelInWorld(
          params,
          const WebViewJavaScriptWorld.isolated('one'),
        );
        await controller.removeJavaScriptChannel(params.name);
        await controller.addJavaScriptChannel(params);

        expect(native.worldChannels, isEmpty);
        verify(native.addScriptMessageHandler(any, params.name)).called(1);
      });

      test('duplicate registration preserves the installed world', () async {
        final native = WorldAwareUserContentController();
        final controller = createControllerWithMocks(
          mockUserContentController: native,
        );
        final params = JavaScriptChannelParams(
          name: 'Bridge',
          onMessageReceived: (_) {},
        );

        await controller.addJavaScriptChannelInWorld(
          params,
          const WebViewJavaScriptWorld.isolated('one'),
        );
        await expectLater(
          controller.addJavaScriptChannelInWorld(
            params,
            const WebViewJavaScriptWorld.isolated('two'),
          ),
          throwsArgumentError,
        );
        await controller.addUserScript(
          const WebViewUserScript(source: 'globalThis.ready = true;'),
        );

        expect(native.worldChannels, {'webview_all.one:Bridge'});
        verifyNever(native.addScriptMessageHandler(any, params.name));
        await controller.removeJavaScriptChannel(params.name);
        expect(native.worldChannels, isEmpty);
      });

      test(
        'concurrent duplicate cannot change the first channel world',
        () async {
          final native = WorldAwareUserContentController();
          final controller = createControllerWithMocks(
            mockUserContentController: native,
          );
          final params = JavaScriptChannelParams(
            name: 'Bridge',
            onMessageReceived: (_) {},
          );

          final first = controller.addJavaScriptChannelInWorld(
            params,
            const WebViewJavaScriptWorld.isolated('one'),
          );
          final duplicate = expectLater(
            controller.addJavaScriptChannelInWorld(
              params,
              const WebViewJavaScriptWorld.isolated('two'),
            ),
            throwsArgumentError,
          );
          await first;
          await duplicate;

          expect(native.worldChannels, {'webview_all.one:Bridge'});
          await controller.removeJavaScriptChannel(params.name);
          expect(native.worldChannels, isEmpty);
        },
      );
    });

    test('removeJavaScriptChannel', () async {
      PigeonOverrides.wKScriptMessageHandler_new =
          ({
            required void Function(
              WKScriptMessageHandler,
              WKUserContentController,
              WKScriptMessage,
            )
            didReceiveScriptMessage,
            dynamic observeValue,
          }) {
            return WKScriptMessageHandler.pigeon_detached(
              didReceiveScriptMessage: didReceiveScriptMessage,
            );
          };

      final javaScriptChannelParams = WebKitJavaScriptChannelParams(
        name: 'name',
        onMessageReceived: (JavaScriptMessage message) {},
      );

      final mockUserContentController = MockWKUserContentController();

      final WebKitWebViewController controller = createControllerWithMocks(
        mockUserContentController: mockUserContentController,
      );

      await controller.addJavaScriptChannel(javaScriptChannelParams);
      reset(mockUserContentController);

      await controller.removeJavaScriptChannel('name');

      verify(mockUserContentController.removeAllUserScripts());
      verify(mockUserContentController.removeScriptMessageHandler('name'));

      verifyNoMoreInteractions(mockUserContentController);
    });

    test(
      'removeJavaScriptChannel waits for native scripts and handlers to be removed',
      () async {
        PigeonOverrides.wKScriptMessageHandler_new =
            ({
              required void Function(
                WKScriptMessageHandler,
                WKUserContentController,
                WKScriptMessage,
              )
              didReceiveScriptMessage,
              dynamic observeValue,
            }) {
              return WKScriptMessageHandler.pigeon_detached(
                didReceiveScriptMessage: didReceiveScriptMessage,
              );
            };

        final MockWKUserContentController mockUserContentController =
            MockWKUserContentController();
        final WebKitWebViewController controller = createControllerWithMocks(
          mockUserContentController: mockUserContentController,
        );
        final WebKitJavaScriptChannelParams javaScriptChannelParams =
            WebKitJavaScriptChannelParams(
              name: 'name',
              onMessageReceived: (JavaScriptMessage message) {},
            );
        final Completer<void> nativeRemoval = Completer<void>();
        final Completer<void> handlerRemoval = Completer<void>();

        await controller.addJavaScriptChannel(javaScriptChannelParams);
        reset(mockUserContentController);
        when(
          mockUserContentController.removeAllUserScripts(),
        ).thenAnswer((_) => nativeRemoval.future);
        when(
          mockUserContentController.removeScriptMessageHandler('name'),
        ).thenAnswer((_) => handlerRemoval.future);

        final Future<void> removal = controller.removeJavaScriptChannel('name');
        var removalCompleted = false;
        unawaited(
          removal.whenComplete(() {
            removalCompleted = true;
          }),
        );
        await Future<void>.delayed(Duration.zero);

        verify(mockUserContentController.removeAllUserScripts());
        verifyNever(
          mockUserContentController.removeScriptMessageHandler('name'),
        );

        nativeRemoval.complete();
        await Future<void>.delayed(Duration.zero);

        verify(mockUserContentController.removeScriptMessageHandler('name'));
        expect(removalCompleted, isFalse);

        handlerRemoval.complete();
        await removal;
        expect(removalCompleted, isTrue);
      },
    );

    test('removeJavaScriptChannel multiple times', () async {
      PigeonOverrides.wKScriptMessageHandler_new =
          ({
            required void Function(
              WKScriptMessageHandler,
              WKUserContentController,
              WKScriptMessage,
            )
            didReceiveScriptMessage,
            dynamic observeValue,
          }) {
            return WKScriptMessageHandler.pigeon_detached(
              didReceiveScriptMessage: didReceiveScriptMessage,
            );
          };

      final javaScriptChannelParams1 = WebKitJavaScriptChannelParams(
        name: 'name1',
        onMessageReceived: (JavaScriptMessage message) {},
      );

      final javaScriptChannelParams2 = WebKitJavaScriptChannelParams(
        name: 'name2',
        onMessageReceived: (JavaScriptMessage message) {},
      );

      final mockUserContentController = MockWKUserContentController();

      final WebKitWebViewController controller = createControllerWithMocks(
        mockUserContentController: mockUserContentController,
      );

      await controller.addJavaScriptChannel(javaScriptChannelParams1);
      await controller.addJavaScriptChannel(javaScriptChannelParams2);
      reset(mockUserContentController);

      await controller.removeJavaScriptChannel('name1');

      verify(mockUserContentController.removeAllUserScripts());
      verify(mockUserContentController.removeScriptMessageHandler('name1'));
      verify(mockUserContentController.removeScriptMessageHandler('name2'));

      verify(
        mockUserContentController.addScriptMessageHandler(
          argThat(isA<WKScriptMessageHandler>()),
          'name2',
        ),
      );

      final userScript =
          verify(
                mockUserContentController.addUserScript(captureAny),
              ).captured.single
              as WKUserScript;
      expect(
        userScript.source,
        'window["name2"] = window.webkit.messageHandlers["name2"];',
      );
      expect(userScript.injectionTime, UserScriptInjectionTime.atDocumentStart);

      await controller.removeJavaScriptChannel('name2');
      verify(mockUserContentController.removeAllUserScripts());
      verify(mockUserContentController.removeScriptMessageHandler('name2'));
      verifyNoMoreInteractions(mockUserContentController);
    });

    test('removeJavaScriptChannel with zoom disabled', () async {
      PigeonOverrides.wKScriptMessageHandler_new =
          ({
            required void Function(
              WKScriptMessageHandler,
              WKUserContentController,
              WKScriptMessage,
            )
            didReceiveScriptMessage,
            dynamic observeValue,
          }) {
            return WKScriptMessageHandler.pigeon_detached(
              didReceiveScriptMessage: didReceiveScriptMessage,
            );
          };

      final javaScriptChannelParams = WebKitJavaScriptChannelParams(
        name: 'name',
        onMessageReceived: (JavaScriptMessage message) {},
      );

      final mockUserContentController = MockWKUserContentController();

      final WebKitWebViewController controller = createControllerWithMocks(
        mockUserContentController: mockUserContentController,
      );

      await controller.enableZoom(false);
      await controller.addJavaScriptChannel(javaScriptChannelParams);
      clearInteractions(mockUserContentController);
      await controller.removeJavaScriptChannel('name');

      final zoomScript =
          verify(
                mockUserContentController.addUserScript(captureAny),
              ).captured.first
              as WKUserScript;
      expect(zoomScript.isForMainFrameOnly, isTrue);
      expect(zoomScript.injectionTime, UserScriptInjectionTime.atDocumentEnd);
      expect(
        zoomScript.source,
        "var meta = document.createElement('meta');\n"
        "meta.name = 'viewport';\n"
        "meta.content = 'width=device-width, initial-scale=1.0, maximum-scale=1.0, "
        "user-scalable=no';\n"
        "var head = document.getElementsByTagName('head')[0];head.appendChild(meta);",
      );
    });

    test('getUserAgent', () {
      final mockWebView = MockUIViewWKWebView();

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      const userAgent = 'str';

      when(
        mockWebView.getCustomUserAgent(),
      ).thenAnswer((_) => Future<String?>.value(userAgent));
      expect(controller.getUserAgent(), completion(userAgent));
    });

    test('setPlatformNavigationDelegate', () {
      final mockWebView = MockUIViewWKWebView();

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      PigeonOverrides.wKNavigationDelegate_new =
          CapturingNavigationDelegate.new;
      PigeonOverrides.wKUIDelegate_new = CapturingUIDelegate.new;
      final navigationDelegate = WebKitNavigationDelegate(
        const WebKitNavigationDelegateCreationParams(),
      );

      controller.setPlatformNavigationDelegate(navigationDelegate);

      verify(
        mockWebView.setNavigationDelegate(
          CapturingNavigationDelegate.lastCreatedDelegate,
        ),
      );
    });

    test('setPlatformNavigationDelegate onProgress', () async {
      final mockWebView = MockUIViewWKWebView();

      late final void Function(
        NSObject,
        String? keyPath,
        NSObject? object,
        Map<KeyValueChangeKey, Object>? change,
      )
      webViewObserveValue;

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView:
            (
              WKWebViewConfiguration configuration, {
              void Function(
                NSObject,
                String? keyPath,
                NSObject? object,
                Map<KeyValueChangeKey, Object>? change,
              )?
              observeValue,
            }) {
              webViewObserveValue = observeValue!;
              return mockWebView;
            },
      );

      verify(
        mockWebView.addObserver(
          mockWebView,
          'estimatedProgress',
          <KeyValueObservingOptions>[KeyValueObservingOptions.newValue],
        ),
      );

      PigeonOverrides.wKNavigationDelegate_new =
          CapturingNavigationDelegate.new;
      final navigationDelegate = WebKitNavigationDelegate(
        const WebKitNavigationDelegateCreationParams(),
      );

      late final int callbackProgress;
      await navigationDelegate.setOnProgress(
        (int progress) => callbackProgress = progress,
      );

      await controller.setPlatformNavigationDelegate(navigationDelegate);

      webViewObserveValue(
        mockWebView,
        'estimatedProgress',
        mockWebView,
        <KeyValueChangeKey, Object>{KeyValueChangeKey.newValue: 0.0},
      );

      expect(callbackProgress, 0);
    });

    test('Requests to open a new window loads request in same window', () {
      // Reset last created delegate.
      CapturingUIDelegate.lastCreatedDelegate = CapturingUIDelegate(
        requestMediaCapturePermission: (_, __, ___, ____, _____) async {
          return PermissionDecision.deny;
        },
        runJavaScriptConfirmPanel: (_, __, ___, ____) async {
          return false;
        },
      );

      // Create a new WebKitWebViewController that sets
      // CapturingUIDelegate.lastCreatedDelegate.
      createControllerWithMocks();

      final mockWebView = MockUIViewWKWebView();
      final mockRequest = MockURLRequest();

      CapturingUIDelegate.lastCreatedDelegate.onCreateWebView!(
        CapturingUIDelegate.lastCreatedDelegate,
        mockWebView,
        MockWKWebViewConfiguration(),
        WKNavigationAction.pigeon_detached(
          request: mockRequest,
          targetFrame: _frameInfo(
            isMainFrame: false,
            request: MockURLRequest(),
          ),
          navigationType: NavigationType.linkActivated,
        ),
      );

      verify(mockWebView.load(mockRequest));
    });

    test(
      'setPlatformNavigationDelegate onProgress can be changed by the WebKitNavigationDelegate',
      () async {
        final mockWebView = MockUIViewWKWebView();

        late final void Function(
          NSObject,
          String? keyPath,
          NSObject? object,
          Map<KeyValueChangeKey, Object>? change,
        )
        webViewObserveValue;

        final WebKitWebViewController controller = createControllerWithMocks(
          createMockWebView:
              (
                WKWebViewConfiguration configuration, {
                void Function(
                  NSObject,
                  String? keyPath,
                  NSObject? object,
                  Map<KeyValueChangeKey, Object>? change,
                )?
                observeValue,
              }) {
                webViewObserveValue = observeValue!;
                return mockWebView;
              },
        );

        PigeonOverrides.wKNavigationDelegate_new =
            CapturingNavigationDelegate.new;
        final navigationDelegate = WebKitNavigationDelegate(
          const WebKitNavigationDelegateCreationParams(),
        );

        // First value of onProgress does nothing.
        await navigationDelegate.setOnProgress((_) {});
        await controller.setPlatformNavigationDelegate(navigationDelegate);

        // Second value of onProgress sets `callbackProgress`.
        late final int callbackProgress;
        await navigationDelegate.setOnProgress(
          (int progress) => callbackProgress = progress,
        );

        webViewObserveValue(
          mockWebView,
          'estimatedProgress',
          mockWebView,
          <KeyValueChangeKey, Object>{KeyValueChangeKey.newValue: 0.0},
        );

        expect(callbackProgress, 0);
      },
    );

    test('setPlatformNavigationDelegate onUrlChange', () async {
      final mockWebView = MockUIViewWKWebView();

      late final void Function(
        NSObject,
        String? keyPath,
        NSObject? object,
        Map<KeyValueChangeKey, Object>? change,
      )
      webViewObserveValue;

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView:
            (
              WKWebViewConfiguration configuration, {
              void Function(
                NSObject,
                String? keyPath,
                NSObject? object,
                Map<KeyValueChangeKey, Object>? change,
              )?
              observeValue,
            }) {
              webViewObserveValue = observeValue!;
              return mockWebView;
            },
      );

      verify(
        mockWebView.addObserver(mockWebView, 'URL', <KeyValueObservingOptions>[
          KeyValueObservingOptions.newValue,
        ]),
      );

      PigeonOverrides.wKNavigationDelegate_new =
          CapturingNavigationDelegate.new;
      final navigationDelegate = WebKitNavigationDelegate(
        const WebKitNavigationDelegateCreationParams(),
      );

      final urlChangeCompleter = Completer<UrlChange>();
      await navigationDelegate.setOnUrlChange(
        (UrlChange change) => urlChangeCompleter.complete(change),
      );

      await controller.setPlatformNavigationDelegate(navigationDelegate);

      final mockUrl = MockURL();
      when(mockUrl.getAbsoluteString()).thenAnswer((_) {
        return Future<String>.value('https://www.google.com');
      });
      webViewObserveValue(
        mockWebView,
        'URL',
        mockWebView,
        <KeyValueChangeKey, Object>{KeyValueChangeKey.newValue: mockUrl},
      );

      final UrlChange urlChange = await urlChangeCompleter.future;
      expect(urlChange.url, 'https://www.google.com');
    });

    test('setPlatformNavigationDelegate onUrlChange to null NSUrl', () async {
      final mockWebView = MockUIViewWKWebView();

      late final void Function(
        NSObject,
        String? keyPath,
        NSObject? object,
        Map<KeyValueChangeKey, Object?>? change,
      )
      webViewObserveValue;

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView:
            (
              WKWebViewConfiguration configuration, {
              void Function(
                NSObject,
                String? keyPath,
                NSObject? object,
                Map<KeyValueChangeKey, Object?>? change,
              )?
              observeValue,
            }) {
              webViewObserveValue = observeValue!;
              return mockWebView;
            },
      );

      PigeonOverrides.wKNavigationDelegate_new =
          CapturingNavigationDelegate.new;
      final navigationDelegate = WebKitNavigationDelegate(
        const WebKitNavigationDelegateCreationParams(),
      );

      final urlChangeCompleter = Completer<UrlChange>();
      await navigationDelegate.setOnUrlChange(
        (UrlChange change) => urlChangeCompleter.complete(change),
      );

      await controller.setPlatformNavigationDelegate(navigationDelegate);

      webViewObserveValue(
        mockWebView,
        'URL',
        mockWebView,
        <KeyValueChangeKey, Object?>{KeyValueChangeKey.newValue: null},
      );

      final UrlChange urlChange = await urlChangeCompleter.future;
      expect(urlChange.url, null);
    });

    test('setOverScrollMode', () async {
      final mockScrollView = MockUIScrollView();

      final WebKitWebViewController controller = createControllerWithMocks(
        mockScrollView: mockScrollView,
      );

      await controller.setOverScrollMode(WebViewOverScrollMode.always);
      verify(mockScrollView.setBounces(true));
      verify(mockScrollView.setAlwaysBounceVertical(true));
      verify(mockScrollView.setAlwaysBounceHorizontal(true));

      clearInteractions(mockScrollView);
      await controller.setOverScrollMode(
        WebViewOverScrollMode.ifContentScrolls,
      );
      verify(mockScrollView.setBounces(true));
      verify(mockScrollView.setAlwaysBounceVertical(false));
      verify(mockScrollView.setAlwaysBounceHorizontal(false));

      clearInteractions(mockScrollView);
      await controller.setOverScrollMode(WebViewOverScrollMode.never);
      verify(mockScrollView.setBounces(false));
    });

    test('webViewIdentifier', () {
      final PigeonInstanceManager instanceManager =
          PigeonInstanceManager.instance;

      final mockWebView = MockUIViewWKWebView();
      when(mockWebView.pigeon_copy()).thenReturn(MockUIViewWKWebView());
      instanceManager.addHostCreatedInstance(mockWebView, 5000);

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      expect(
        controller.webViewIdentifier,
        instanceManager.getIdentifier(mockWebView),
      );
    });

    test('setOnPermissionRequest', () async {
      final WebKitWebViewController controller = createControllerWithMocks();

      late final PlatformWebViewPermissionRequest permissionRequest;
      await controller.setOnPlatformPermissionRequest((
        PlatformWebViewPermissionRequest request,
      ) async {
        permissionRequest = request;
        await request.grant();
      });

      final Future<PermissionDecision> Function(
        WKUIDelegate instance,
        WKWebView webView,
        WKSecurityOrigin origin,
        WKFrameInfo frame,
        MediaCaptureType type,
      )
      onPermissionRequestCallback =
          CapturingUIDelegate.lastCreatedDelegate.requestMediaCapturePermission;

      final PermissionDecision decision = await onPermissionRequestCallback(
        CapturingUIDelegate.lastCreatedDelegate,
        MockWKWebView(),
        WKSecurityOrigin.pigeon_detached(
          host: '',
          port: 0,
          securityProtocol: '',
        ),
        _frameInfo(isMainFrame: false, request: MockURLRequest()),
        MediaCaptureType.microphone,
      );

      expect(permissionRequest.types, <WebViewPermissionResourceType>[
        WebViewPermissionResourceType.microphone,
      ]);
      expect(decision, PermissionDecision.grant);
    });

    group('JavaScript Dialog', () {
      test('setOnJavaScriptAlertPanel', () async {
        final WebKitWebViewController controller = createControllerWithMocks();
        late final String message;
        await controller.setOnJavaScriptAlertDialog((
          JavaScriptAlertDialogRequest request,
        ) async {
          message = request.message;
          return;
        });

        const callbackMessage = 'Message';
        final Future<void> Function(
          WKUIDelegate,
          WKWebView,
          String message,
          WKFrameInfo frame,
        )
        onJavaScriptAlertPanel =
            CapturingUIDelegate.lastCreatedDelegate.runJavaScriptAlertPanel!;

        final mockRequest = MockURLRequest();
        when(
          mockRequest.getUrl(),
        ).thenAnswer((_) => Future<String>.value('https://google.com'));

        await onJavaScriptAlertPanel(
          CapturingUIDelegate.lastCreatedDelegate,
          MockWKWebView(),
          callbackMessage,
          _frameInfo(isMainFrame: false, request: mockRequest),
        );

        expect(message, callbackMessage);
      });

      test('setOnJavaScriptConfirmPanel', () async {
        final WebKitWebViewController controller = createControllerWithMocks();
        late final String message;
        const callbackReturnValue = true;
        await controller.setOnJavaScriptConfirmDialog((
          JavaScriptConfirmDialogRequest request,
        ) async {
          message = request.message;
          return callbackReturnValue;
        });

        const callbackMessage = 'Message';
        final Future<bool> Function(
          WKUIDelegate,
          WKWebView,
          String message,
          WKFrameInfo frame,
        )
        onJavaScriptConfirmPanel =
            CapturingUIDelegate.lastCreatedDelegate.runJavaScriptConfirmPanel;

        final mockRequest = MockURLRequest();
        when(
          mockRequest.getUrl(),
        ).thenAnswer((_) => Future<String>.value('https://google.com'));

        final bool returnValue = await onJavaScriptConfirmPanel(
          CapturingUIDelegate.lastCreatedDelegate,
          MockWKWebView(),
          callbackMessage,
          _frameInfo(isMainFrame: false, request: mockRequest),
        );

        expect(message, callbackMessage);
        expect(returnValue, callbackReturnValue);
      });

      test('setOnJavaScriptTextInputPanel', () async {
        final WebKitWebViewController controller = createControllerWithMocks();
        late final String message;
        late final String? defaultText;
        const callbackReturnValue = 'Return Value';
        await controller.setOnJavaScriptTextInputDialog((
          JavaScriptTextInputDialogRequest request,
        ) async {
          message = request.message;
          defaultText = request.defaultText;
          return callbackReturnValue;
        });

        const callbackMessage = 'Message';
        const callbackDefaultText = 'Default Text';
        final Future<String?> Function(
          WKUIDelegate,
          WKWebView,
          String prompt,
          String? defaultText,
          WKFrameInfo frame,
        )
        onJavaScriptTextInputPanel = CapturingUIDelegate
            .lastCreatedDelegate
            .runJavaScriptTextInputPanel!;

        final mockRequest = MockURLRequest();
        when(
          mockRequest.getUrl(),
        ).thenAnswer((_) => Future<String>.value('https://google.com'));

        final String? returnValue = await onJavaScriptTextInputPanel(
          CapturingUIDelegate.lastCreatedDelegate,
          MockWKWebView(),
          callbackMessage,
          callbackDefaultText,
          _frameInfo(isMainFrame: false, request: mockRequest),
        );

        expect(message, callbackMessage);
        expect(defaultText, callbackDefaultText);
        expect(returnValue, callbackReturnValue);
      });
    });

    test('inspectable', () async {
      final mockWebView = MockUIViewWKWebView();
      when(mockWebView.setInspectable(true)).thenAnswer((_) async => true);

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      await controller.setInspectable(true);
      verify(mockWebView.setInspectable(true));
    });

    test(
      'macOS logs instead of throwing when inspectable is unavailable',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        final MockNSViewWKWebView mockWebView = MockNSViewWKWebView();
        when(mockWebView.setInspectable(true)).thenAnswer((_) async => false);
        final WebKitWebViewController controller = createControllerWithMocks(
          createMockMacWebView: (_, {dynamic observeValue}) => mockWebView,
        );
        final DebugPrintCallback previousDebugPrint = debugPrint;
        final List<String?> logs = <String?>[];
        debugPrint = (String? message, {int? wrapWidth}) {
          logs.add(message);
        };
        addTearDown(() {
          debugPrint = previousDebugPrint;
        });

        await controller.setInspectable(true);

        expect(logs, contains(contains('setInspectable')));
        expect(logs, contains(contains('macOS 13.3 or later')));
      },
    );

    test('setAllowsLinkPreview', () async {
      final mockWebView = MockUIViewWKWebView();

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView: (_, {dynamic observeValue}) => mockWebView,
      );

      await controller.setAllowsLinkPreview(true);
      verify(mockWebView.setAllowsLinkPreview(true));
    });

    group('Console logging', () {
      test(
        'setConsoleLogCallback should inject the correct JavaScript',
        () async {
          final mockUserContentController = MockWKUserContentController();
          final WebKitWebViewController controller = createControllerWithMocks(
            mockUserContentController: mockUserContentController,
          );

          await controller.setOnConsoleMessage(
            (JavaScriptConsoleMessage message) {},
          );

          final List<dynamic> capturedScripts = verify(
            mockUserContentController.addUserScript(captureAny),
          ).captured.toList();
          final messageHandlerScript = capturedScripts[0] as WKUserScript;
          final overrideConsoleScript = capturedScripts[1] as WKUserScript;

          expect(messageHandlerScript.isForMainFrameOnly, isFalse);
          expect(
            messageHandlerScript.injectionTime,
            UserScriptInjectionTime.atDocumentStart,
          );
          expect(
            messageHandlerScript.source,
            'window["fltConsoleMessage"] = '
            'window.webkit.messageHandlers["fltConsoleMessage"];',
          );

          expect(overrideConsoleScript.isForMainFrameOnly, isTrue);
          expect(
            overrideConsoleScript.injectionTime,
            UserScriptInjectionTime.atDocumentStart,
          );
          expect(
            overrideConsoleScript.source,
            contains('if (window._flutter_webview_plugin_overrides)'),
          );
          expect(
            overrideConsoleScript.source,
            contains("['log', 'info', 'warn', 'error', 'debug']"),
          );
          expect(
            overrideConsoleScript.source,
            contains('original.apply(console, arguments)'),
          );
          expect(
            overrideConsoleScript.source,
            contains('overrides.log("error", [e.message'),
          );
          expect(
            overrideConsoleScript.source,
            contains('window.addEventListener("error", overrides.onError)'),
          );
          expect(
            overrideConsoleScript.source,
            contains('new MutationObserver(restoreErrorListener)'),
          );
          expect(
            overrideConsoleScript.source,
            contains('.observe(document, { childList: true })'),
          );
        },
      );

      test('setConsoleLogCallback should parse levels correctly', () async {
        final mockUserContentController = MockWKUserContentController();
        final WebKitWebViewController controller = createControllerWithMocks(
          mockUserContentController: mockUserContentController,
        );

        final logs = <JavaScriptLogLevel, String>{};
        await controller.setOnConsoleMessage(
          (JavaScriptConsoleMessage message) =>
              logs[message.level] = message.message,
        );

        final List<dynamic> capturedParameters = verify(
          mockUserContentController.addScriptMessageHandler(captureAny, any),
        ).captured.toList();
        final scriptMessageHandler =
            capturedParameters[0] as WKScriptMessageHandler;

        scriptMessageHandler.didReceiveScriptMessage(
          scriptMessageHandler,
          mockUserContentController,
          WKScriptMessage.pigeon_detached(
            frameInfo: _frameInfo(isMainFrame: true),
            name: 'test',
            body: '{"level": "debug", "message": "Debug message"}',
          ),
        );
        scriptMessageHandler.didReceiveScriptMessage(
          scriptMessageHandler,
          mockUserContentController,
          WKScriptMessage.pigeon_detached(
            frameInfo: _frameInfo(isMainFrame: true),
            name: 'test',
            body: '{"level": "error", "message": "Error message"}',
          ),
        );
        scriptMessageHandler.didReceiveScriptMessage(
          scriptMessageHandler,
          mockUserContentController,
          WKScriptMessage.pigeon_detached(
            frameInfo: _frameInfo(isMainFrame: true),
            name: 'test',
            body: '{"level": "info", "message": "Info message"}',
          ),
        );
        scriptMessageHandler.didReceiveScriptMessage(
          scriptMessageHandler,
          mockUserContentController,
          WKScriptMessage.pigeon_detached(
            frameInfo: _frameInfo(isMainFrame: true),
            name: 'test',
            body: '{"level": "log", "message": "Log message"}',
          ),
        );
        scriptMessageHandler.didReceiveScriptMessage(
          scriptMessageHandler,
          mockUserContentController,
          WKScriptMessage.pigeon_detached(
            frameInfo: _frameInfo(isMainFrame: true),
            name: 'test',
            body: '{"level": "warning", "message": "Warning message"}',
          ),
        );

        expect(logs.length, 5);
        expect(logs[JavaScriptLogLevel.debug], 'Debug message');
        expect(logs[JavaScriptLogLevel.error], 'Error message');
        expect(logs[JavaScriptLogLevel.info], 'Info message');
        expect(logs[JavaScriptLogLevel.log], 'Log message');
        expect(logs[JavaScriptLogLevel.warning], 'Warning message');
      });

      test('setOnConsoleMessage called twice does not throw', () async {
        final mockUserContentController = MockWKUserContentController();
        final WebKitWebViewController controller = createControllerWithMocks(
          mockUserContentController: mockUserContentController,
        );

        await Future.wait(<Future<void>>[
          controller.setOnConsoleMessage((JavaScriptConsoleMessage message) {}),
          controller.setOnConsoleMessage((JavaScriptConsoleMessage message) {}),
        ]);

        verifyNever(
          mockUserContentController.removeScriptMessageHandler(
            'fltConsoleMessage',
          ),
        );
      });
    });

    test('setOnCanGoBackChange', () async {
      final mockWebView = MockUIViewWKWebView();

      late final void Function(
        NSObject,
        String? keyPath,
        NSObject? object,
        Map<KeyValueChangeKey, Object>? change,
      )
      webViewObserveValue;

      final WebKitWebViewController controller = createControllerWithMocks(
        createMockWebView:
            (
              WKWebViewConfiguration configuration, {
              void Function(
                NSObject,
                String? keyPath,
                NSObject? object,
                Map<KeyValueChangeKey, Object>? change,
              )?
              observeValue,
            }) {
              webViewObserveValue = observeValue!;
              return mockWebView;
            },
      );

      verify(
        mockWebView.addObserver(
          mockWebView,
          'canGoBack',
          <KeyValueObservingOptions>[KeyValueObservingOptions.newValue],
        ),
      );

      late final bool callbackCanGoBack;

      await controller.setOnCanGoBackChange(
        (bool canGoBack) => callbackCanGoBack = canGoBack,
      );

      webViewObserveValue(
        mockWebView,
        'canGoBack',
        mockWebView,
        <KeyValueChangeKey, Object>{KeyValueChangeKey.newValue: true},
      );

      expect(callbackCanGoBack, true);
    });

    test('setOnScrollPositionChange', () async {
      final WebKitWebViewController controller = createControllerWithMocks();

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

      final changeCompleter = Completer<ScrollPositionChange>();
      await controller.setOnScrollPositionChange((ScrollPositionChange change) {
        changeCompleter.complete(change);
      });

      final void Function(
        UIScrollViewDelegate,
        UIScrollView scrollView,
        double,
        double,
      )
      onScrollViewDidScroll = CapturingUIScrollViewDelegate
          .lastCreatedDelegate
          .scrollViewDidScroll!;

      final mockUIScrollView = MockUIScrollView();
      onScrollViewDidScroll(
        CapturingUIScrollViewDelegate.lastCreatedDelegate,
        mockUIScrollView,
        1.0,
        2.0,
      );

      final ScrollPositionChange change = await changeCompleter.future;
      expect(change.x, 1.0);
      expect(change.y, 2.0);

      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('WebKitJavaScriptChannelParams', () {
    JavaScriptMessage receiveMessage(WKFrameInfo frame, {Object? body = 'hi'}) {
      late WKScriptMessageHandler handler;
      PigeonOverrides.wKScriptMessageHandler_new =
          ({required didReceiveScriptMessage, dynamic observeValue}) {
            handler = WKScriptMessageHandler.pigeon_detached(
              didReceiveScriptMessage: didReceiveScriptMessage,
            );
            return handler;
          };
      late JavaScriptMessage received;
      WebKitJavaScriptChannelParams(
        name: 'Bridge',
        onMessageReceived: (JavaScriptMessage message) => received = message,
      );
      handler.didReceiveScriptMessage(
        handler,
        MockWKUserContentController(),
        WKScriptMessage.pigeon_detached(
          name: 'Bridge',
          body: body,
          frameInfo: frame,
        ),
      );
      return received;
    }

    test(
      'uses the sending frame metadata instead of message payload fields',
      () {
        final JavaScriptMessage message = receiveMessage(
          _frameInfo(
            isMainFrame: false,
            requestUrl: 'https://frame.example:8443/document',
            securityOrigin: WKSecurityOrigin.pigeon_detached(
              host: 'frame.example',
              port: 8443,
              securityProtocol: 'https',
            ),
          ),
          body: <String, Object>{
            'sourceUrl': 'https://forged.example/',
            'sourceOrigin': 'https://forged.example',
            'isMainFrame': true,
          },
        );
        expect(message.sourceUrl, 'https://frame.example:8443/document');
        expect(message.sourceOrigin, 'https://frame.example:8443');
        expect(message.isMainFrame, isFalse);
      },
    );

    for (final (label, scheme, host, port, url, expected)
        in <(String, String, String, int, String?, String?)>[
          (
            'default HTTPS',
            'https',
            'example.com',
            0,
            'https://example.com/path',
            'https://example.com',
          ),
          (
            'explicit HTTPS default port',
            'https',
            'example.com',
            443,
            null,
            'https://example.com',
          ),
          (
            'explicit HTTP default port',
            'http',
            'example.com',
            80,
            null,
            'http://example.com',
          ),
          (
            'IPv6',
            'http',
            '[::1]',
            8080,
            'http://[::1]:8080/path',
            'http://[::1]:8080',
          ),
          (
            'IPv6 default port',
            'http',
            '[::1]',
            0,
            'http://[::1]/path',
            'http://[::1]',
          ),
          (
            'case and default port normalization',
            'HTTPS',
            'EXAMPLE.COM',
            0,
            'https://example.com:443/path',
            'https://example.com',
          ),
          (
            'opaque sandbox with a served URL',
            '',
            '',
            0,
            'https://trusted.example/frame',
            'null',
          ),
          (
            'inherited origin',
            'https',
            'parent.example',
            8443,
            'about:srcdoc',
            'https://parent.example:8443',
          ),
          (
            'ambiguous inherited default port',
            'https',
            'parent.example',
            0,
            'about:srcdoc',
            null,
          ),
          (
            'nil request',
            'https',
            'example.com',
            8443,
            null,
            'https://example.com:8443',
          ),
          (
            'explicit zero port',
            'https',
            'example.com',
            0,
            'https://example.com:0/path',
            'https://example.com:0',
          ),
          (
            'mismatched native URL',
            'https',
            'example.com',
            0,
            'https://other.example/path',
            null,
          ),
          (
            'unavailable scheme serialization',
            'file',
            '',
            0,
            'file:///tmp/document.html',
            null,
          ),
          (
            'invalid port',
            'https',
            'example.com',
            65536,
            'https://example.com/path',
            null,
          ),
        ]) {
      test('serializes $label from WKSecurityOrigin', () {
        final JavaScriptMessage message = receiveMessage(
          _frameInfo(
            isMainFrame: true,
            requestUrl: url,
            securityOrigin: WKSecurityOrigin.pigeon_detached(
              host: host,
              port: port,
              securityProtocol: scheme,
            ),
          ),
        );
        expect(message.sourceUrl, url);
        expect(message.sourceOrigin, expected);
        expect(message.isMainFrame, isTrue);
      });
    }

    test('preserves a null body with unavailable request metadata', () {
      final JavaScriptMessage message = receiveMessage(
        _frameInfo(isMainFrame: false),
        body: null,
      );
      expect(message.message, '(null)');
      expect(message.sourceUrl, isNull);
      expect(message.sourceOrigin, 'null');
      expect(message.isMainFrame, isFalse);
    });

    test('onMessageReceived', () async {
      late final WKScriptMessageHandler messageHandler;

      PigeonOverrides.wKScriptMessageHandler_new =
          ({
            required void Function(
              WKScriptMessageHandler,
              WKUserContentController userContentController,
              WKScriptMessage message,
            )
            didReceiveScriptMessage,
            dynamic observeValue,
          }) {
            messageHandler = WKScriptMessageHandler.pigeon_detached(
              didReceiveScriptMessage: didReceiveScriptMessage,
            );
            return messageHandler;
          };

      late final String callbackMessage;
      WebKitJavaScriptChannelParams(
        name: 'name',
        onMessageReceived: (JavaScriptMessage message) {
          callbackMessage = message.message;
        },
      );

      messageHandler.didReceiveScriptMessage(
        messageHandler,
        MockWKUserContentController(),
        WKScriptMessage.pigeon_detached(
          name: 'name',
          body: 'myMessage',
          frameInfo: _frameInfo(isMainFrame: true),
        ),
      );

      expect(callbackMessage, 'myMessage');
    });
  });
}

WKFrameInfo _frameInfo({
  required bool isMainFrame,
  URLRequest? request,
  String? requestUrl,
  WKSecurityOrigin? securityOrigin,
}) => WKFrameInfo.pigeon_detached(
  isMainFrame: isMainFrame,
  request: request,
  requestUrl: requestUrl,
  securityOrigin:
      securityOrigin ??
      WKSecurityOrigin.pigeon_detached(host: '', port: 0, securityProtocol: ''),
);

// Records the last created instance of itself.
class CapturingNavigationDelegate extends WKNavigationDelegate {
  CapturingNavigationDelegate({
    super.didFinishNavigation,
    super.didStartProvisionalNavigation,
    required super.decidePolicyForNavigationResponse,
    super.didFailNavigation,
    super.didFailProvisionalNavigation,
    required super.decidePolicyForNavigationAction,
    super.webViewWebContentProcessDidTerminate,
    required super.didReceiveAuthenticationChallenge,
    super.observeValue,
  }) : super.pigeon_detached() {
    lastCreatedDelegate = this;
  }
  static CapturingNavigationDelegate lastCreatedDelegate =
      CapturingNavigationDelegate(
        decidePolicyForNavigationAction: (_, __, ___) async {
          return NavigationActionPolicy.cancel;
        },
        decidePolicyForNavigationResponse: (_, __, ___) async {
          return NavigationResponsePolicy.cancel;
        },
        didReceiveAuthenticationChallenge: (_, __, ___) async {
          return AuthenticationChallengeResponse.pigeon_detached(
            disposition:
                UrlSessionAuthChallengeDisposition.performDefaultHandling,
          );
        },
      );
}

// Records the last created instance of itself.
class CapturingUIDelegate extends WKUIDelegate {
  CapturingUIDelegate({
    super.onFileSelector,
    super.onCreateWebView,
    required super.requestMediaCapturePermission,
    super.runJavaScriptAlertPanel,
    required super.runJavaScriptConfirmPanel,
    super.runJavaScriptTextInputPanel,
    super.observeValue,
  }) : super.pigeon_detached() {
    lastCreatedDelegate = this;
  }
  static CapturingUIDelegate lastCreatedDelegate = CapturingUIDelegate(
    requestMediaCapturePermission: (_, __, ___, ____, _____) async {
      return PermissionDecision.deny;
    },
    runJavaScriptConfirmPanel: (_, __, ___, ____) async {
      return false;
    },
  );
}

// Mockito keeps mutable interaction state on its otherwise immutable proxy.
// ignore: must_be_immutable
class WorldAwareUserContentController extends MockWKUserContentController {
  final Set<String> worldChannels = {};

  @override
  Future<void> addScriptMessageHandlerInWorld(
    WKScriptMessageHandler handler,
    String name,
    String worldName,
  ) async {
    if (!worldChannels.add('$worldName:$name')) {
      throw StateError('Duplicate native handler in $worldName: $name');
    }
  }

  @override
  Future<void> removeScriptMessageHandlerInWorld(
    String name,
    String worldName,
  ) async {
    worldChannels.remove('$worldName:$name');
  }

  @override
  Future<void> addUserScriptInWorld(
    String source,
    UserScriptInjectionTime injectionTime,
    bool mainFrameOnly,
    String worldName,
  ) async {}
}

class CapturingUIScrollViewDelegate extends UIScrollViewDelegate {
  CapturingUIScrollViewDelegate({super.scrollViewDidScroll, super.observeValue})
    : super.pigeon_detached() {
    lastCreatedDelegate = this;
  }

  static CapturingUIScrollViewDelegate lastCreatedDelegate =
      CapturingUIScrollViewDelegate();
}

// Mockito's proxy base records mutable interaction state.
// ignore: must_be_immutable
class FileSelectorWebView extends MockUIViewWKWebView {
  bool fileSelectorEnabled = false;
  @override
  Future<bool> isFileSelectorSupported() async => true;
  @override
  Future<void> setFileSelectorEnabled(bool enabled) async {
    fileSelectorEnabled = enabled;
  }
}
