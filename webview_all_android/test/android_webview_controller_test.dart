// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:webview_all_android/src/android_webkit.g.dart'
    as android_webview;
import 'package:webview_all_android/src/android_webkit_constants.dart';
import 'package:webview_all_android/src/platform_views_service_proxy.dart';
import 'package:webview_all_android/webview_all_android.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

import 'android_navigation_delegate_test.dart';
import 'android_webview_controller_test.mocks.dart';

class _LegacySchemeParams extends PlatformWebViewControllerCreationParams {
  @override
  List<String> get customSchemes => const ['demo'];
}

@GenerateNiceMocks(<MockSpec<Object>>[
  MockSpec<AndroidNavigationDelegate>(),
  MockSpec<AndroidWebViewController>(),
  MockSpec<AndroidWebViewWidgetCreationParams>(),
  MockSpec<ExpensiveAndroidViewController>(),
  MockSpec<android_webview.FlutterAssetManager>(),
  MockSpec<android_webview.GeolocationPermissionsCallback>(),
  MockSpec<android_webview.JavaScriptChannel>(),
  MockSpec<android_webview.PermissionRequest>(),
  MockSpec<PlatformViewsServiceProxy>(),
  MockSpec<SurfaceAndroidViewController>(),
  MockSpec<android_webview.WebChromeClient>(),
  MockSpec<android_webview.WebSettings>(),
  MockSpec<android_webview.WebView>(),
  MockSpec<android_webview.WebViewClient>(),
  MockSpec<android_webview.WebStorage>(),
])
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AndroidWebViewController createControllerWithMocks({
    android_webview.FlutterAssetManager? mockFlutterAssetManager,
    android_webview.JavaScriptChannel? mockJavaScriptChannel,
    android_webview.WebChromeClient Function({
      void Function(
        android_webview.WebChromeClient,
        android_webview.WebView,
        String,
      )?
      onReceivedTitle,
      void Function(
        android_webview.WebChromeClient,
        android_webview.WebView,
        int,
      )?
      onProgressChanged,
      required Future<List<String>> Function(
        android_webview.WebChromeClient,
        android_webview.WebView,
        android_webview.FileChooserParams,
      )
      onShowFileChooser,
      void Function(
        android_webview.WebChromeClient,
        android_webview.PermissionRequest,
      )?
      onPermissionRequest,
      void Function(
        android_webview.WebChromeClient,
        android_webview.View,
        android_webview.CustomViewCallback,
      )?
      onShowCustomView,
      void Function(android_webview.WebChromeClient)? onHideCustomView,
      void Function(
        android_webview.WebChromeClient,
        String,
        android_webview.GeolocationPermissionsCallback,
      )?
      onGeolocationPermissionsShowPrompt,
      void Function(android_webview.WebChromeClient)?
      onGeolocationPermissionsHidePrompt,
      void Function(
        android_webview.WebChromeClient,
        android_webview.ConsoleMessage,
      )?
      onConsoleMessage,
      Future<void> Function(
        android_webview.WebChromeClient,
        android_webview.WebView,
        String,
        String,
      )?
      onJsAlert,
      required Future<bool> Function(
        android_webview.WebChromeClient,
        android_webview.WebView,
        String,
        String,
      )
      onJsConfirm,
      Future<String?> Function(
        android_webview.WebChromeClient,
        android_webview.WebView,
        String,
        String,
        String,
      )?
      onJsPrompt,
    })?
    createWebChromeClient,
    android_webview.WebView? mockWebView,
    android_webview.WebViewClient? mockWebViewClient,
    android_webview.WebStorage? mockWebStorage,
    android_webview.WebSettings? mockSettings,
    Future<bool> Function(String)? isWebViewFeatureSupported,
    Future<void> Function(android_webview.WebSettings, bool)?
    setPaymentRequestEnabled,
    Future<void> Function(android_webview.WebSettings, int)?
    setWebAuthenticationSupport,
    void Function(
      String channelName,
      void Function(android_webview.JavaScriptChannel, String, String?, bool?)
      postMessage,
    )?
    onJavaScriptChannelCreated,
  }) {
    final android_webview.WebView nonNullMockWebView =
        mockWebView ?? MockWebView();

    android_webview.PigeonOverrides.webChromeClient_new =
        createWebChromeClient ??
        ({
          void Function(
            android_webview.WebChromeClient,
            android_webview.WebView,
            int,
          )?
          onProgressChanged,
          void Function(
            android_webview.WebChromeClient,
            android_webview.WebView,
            String,
          )?
          onReceivedTitle,
          Future<List<String>> Function(
            android_webview.WebChromeClient,
            android_webview.WebView,
            android_webview.FileChooserParams,
          )?
          onShowFileChooser,
          void Function(
            android_webview.WebChromeClient,
            android_webview.PermissionRequest,
          )?
          onPermissionRequest,
          void Function(
            android_webview.WebChromeClient,
            android_webview.View,
            android_webview.CustomViewCallback,
          )?
          onShowCustomView,
          void Function(android_webview.WebChromeClient)? onHideCustomView,
          void Function(
            android_webview.WebChromeClient,
            String,
            android_webview.GeolocationPermissionsCallback,
          )?
          onGeolocationPermissionsShowPrompt,
          void Function(android_webview.WebChromeClient)?
          onGeolocationPermissionsHidePrompt,
          void Function(
            android_webview.WebChromeClient,
            android_webview.ConsoleMessage,
          )?
          onConsoleMessage,
          Future<void> Function(
            android_webview.WebChromeClient,
            android_webview.WebView,
            String,
            String,
          )?
          onJsAlert,
          Future<bool> Function(
            android_webview.WebChromeClient,
            android_webview.WebView,
            String,
            String,
          )?
          onJsConfirm,
          Future<String?> Function(
            android_webview.WebChromeClient,
            android_webview.WebView,
            String,
            String,
            String,
          )?
          onJsPrompt,
        }) => MockWebChromeClient();
    android_webview.PigeonOverrides.webView_new =
        ({
          String? profileName,
          List<String>? customSchemes,
          dynamic Function(
            android_webview.WebView,
            int left,
            int top,
            int oldLeft,
            int oldTop,
          )?
          onScrollChanged,
        }) => nonNullMockWebView;
    android_webview.PigeonOverrides.webViewClient_new =
        ({
          void Function(
            android_webview.WebViewClient,
            android_webview.WebView,
            String,
          )?
          onPageStarted,
          void Function(
            android_webview.WebViewClient,
            android_webview.WebView,
            String,
          )?
          onPageFinished,
          void Function(
            android_webview.WebViewClient,
            android_webview.WebView,
            android_webview.WebResourceRequest,
            android_webview.WebResourceResponse,
          )?
          onReceivedHttpError,
          void Function(
            android_webview.WebViewClient,
            android_webview.WebView,
            android_webview.WebResourceRequest,
            android_webview.WebResourceError,
          )?
          onReceivedRequestError,
          void Function(
            android_webview.WebViewClient,
            android_webview.WebView,
            android_webview.WebResourceRequest,
            android_webview.WebResourceErrorCompat,
          )?
          onReceivedRequestErrorCompat,
          void Function(
            android_webview.WebViewClient,
            android_webview.WebView,
            int,
            String,
            String,
          )?
          onReceivedError,
          void Function(
            android_webview.WebViewClient,
            android_webview.WebView,
            android_webview.WebResourceRequest,
          )?
          requestLoading,
          void Function(
            android_webview.WebViewClient,
            android_webview.WebView,
            String,
          )?
          urlLoading,
          void Function(
            android_webview.WebViewClient,
            android_webview.WebView,
            String,
            bool,
          )?
          doUpdateVisitedHistory,
          void Function(
            android_webview.WebViewClient,
            android_webview.WebView,
            android_webview.HttpAuthHandler,
            String,
            String,
          )?
          onReceivedHttpAuthRequest,
          void Function(
            android_webview.WebViewClient,
            android_webview.WebView,
            android_webview.AndroidMessage,
            android_webview.AndroidMessage,
          )?
          onFormResubmission,
          void Function(
            android_webview.WebViewClient,
            android_webview.WebView,
            String,
          )?
          onLoadResource,
          void Function(
            android_webview.WebViewClient,
            android_webview.WebView,
            String,
          )?
          onPageCommitVisible,
          void Function(
            android_webview.WebViewClient,
            android_webview.WebView,
            android_webview.ClientCertRequest,
          )?
          onReceivedClientCertRequest,
          void Function(
            android_webview.WebViewClient,
            android_webview.WebView,
            String,
            String,
            String,
          )?
          onReceivedLoginRequest,
          void Function(
            android_webview.WebViewClient,
            android_webview.WebView,
            android_webview.SslErrorHandler,
            android_webview.SslError,
          )?
          onReceivedSslError,
          void Function(
            android_webview.WebViewClient,
            android_webview.WebView,
            double,
            double,
          )?
          onScaleChanged,
        }) => mockWebViewClient ?? MockWebViewClient();
    android_webview.PigeonOverrides.flutterAssetManager_instance =
        mockFlutterAssetManager ?? MockFlutterAssetManager();
    android_webview.PigeonOverrides.javaScriptChannel_new =
        ({
          required String channelName,
          required void Function(
            android_webview.JavaScriptChannel,
            String,
            String?,
            bool?,
          )
          postMessage,
        }) {
          onJavaScriptChannelCreated?.call(channelName, postMessage);
          return mockJavaScriptChannel ?? MockJavaScriptChannel();
        };
    android_webview.PigeonOverrides.webViewFeature_isFeatureSupported =
        isWebViewFeatureSupported ?? (_) async => false;
    android_webview.PigeonOverrides.webSettingsCompat_setPaymentRequestEnabled =
        setPaymentRequestEnabled ?? (_, __) async {};
    android_webview
            .PigeonOverrides
            .webSettingsCompat_setWebAuthenticationSupport =
        setWebAuthenticationSupport ?? (_, __) async {};

    final creationParams = AndroidWebViewControllerCreationParams(
      androidWebStorage: mockWebStorage ?? MockWebStorage(),
    );

    when(
      nonNullMockWebView.settings,
    ).thenReturn(mockSettings ?? MockWebSettings());

    return AndroidWebViewController(creationParams);
  }

  setUp(() {
    android_webview.PigeonOverrides.pigeon_reset();
  });

  test('Android preserves legacy getters and explicit scheme declarations', () {
    AndroidWebViewControllerCreationParams convert(
      PlatformWebViewControllerCreationParams params,
    ) =>
        AndroidWebViewControllerCreationParams.fromPlatformWebViewControllerCreationParams(
          params,
          androidWebStorage: MockWebStorage(),
        );

    expect(convert(_LegacySchemeParams()).customSchemes, ['demo']);
    const legacy = PlatformWebViewControllerCreationParams(
      customSchemes: ['demo', 'InvalidName'],
    );
    expect(convert(legacy).customSchemes, legacy.customSchemes);
    final mixed = convert(
      const PlatformWebViewControllerCreationParams(
        customSchemes: ['demo'],
        customSchemeConfigurations: [
          WebViewCustomScheme(scheme: 'localapp', isSecure: true),
        ],
      ),
    );
    expect(mixed.customSchemes, ['demo', 'localapp']);
    expect(mixed.secureCustomSchemes, ['localapp']);
  });

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const browserChannel = MethodChannel(
    'com.abandoft.webview_all_android/browser',
  );
  const codec = StandardMethodCodec();

  Future<void> reportRendererExit(int identifier) =>
      messenger.handlePlatformMessage(
        browserChannel.name,
        codec.encodeMethodCall(
          MethodCall('processFailed', {
            'webViewId': identifier,
            'didCrash': false,
          }),
        ),
        (_) {},
      );

  group('AndroidWebViewController', () {
    AndroidJavaScriptChannelParams
    createAndroidJavaScriptChannelParamsWithMocks({
      String? name,
      MockJavaScriptChannel? mockJavaScriptChannel,
    }) {
      android_webview.PigeonOverrides.javaScriptChannel_new =
          ({
            required String channelName,
            required void Function(
              android_webview.JavaScriptChannel,
              String,
              String?,
              bool?,
            )
            postMessage,
          }) => mockJavaScriptChannel ?? MockJavaScriptChannel();
      return AndroidJavaScriptChannelParams(
        name: name ?? 'test',
        onMessageReceived: (JavaScriptMessage message) {},
      );
    }

    test('Initializing WebView settings on controller creation', () async {
      final mockWebView = MockWebView();
      final mockWebSettings = MockWebSettings();
      createControllerWithMocks(
        mockWebView: mockWebView,
        mockSettings: mockWebSettings,
      );

      verify(mockWebSettings.setBuiltInZoomControls(true)).called(1);
      verify(mockWebSettings.setDisplayZoomControls(false)).called(1);
      verify(mockWebSettings.setDomStorageEnabled(true)).called(1);
      verify(
        mockWebSettings.setJavaScriptCanOpenWindowsAutomatically(true),
      ).called(1);
      verify(mockWebSettings.setLoadWithOverviewMode(true)).called(1);
      verify(mockWebSettings.setSupportMultipleWindows(true)).called(1);
      verify(mockWebSettings.setUseWideViewPort(false)).called(1);
    });

    group('loadFile', () {
      test('Without file prefix', () async {
        final mockWebView = MockWebView();
        final mockWebSettings = MockWebSettings();
        final AndroidWebViewController controller = createControllerWithMocks(
          mockWebView: mockWebView,
          mockSettings: mockWebSettings,
        );

        await controller.loadFile('/path/to/file.html');

        verify(mockWebSettings.setAllowFileAccess(true)).called(1);
        verify(
          mockWebView.loadUrl('file:///path/to/file.html', <String, String>{}),
        ).called(1);
      });

      test('Without file prefix and characters to be escaped', () async {
        final mockWebView = MockWebView();
        final mockWebSettings = MockWebSettings();
        final AndroidWebViewController controller = createControllerWithMocks(
          mockWebView: mockWebView,
          mockSettings: mockWebSettings,
        );

        await controller.loadFile('/path/to/?_<_>_.html');

        verify(mockWebSettings.setAllowFileAccess(true)).called(1);
        verify(
          mockWebView.loadUrl(
            'file:///path/to/%3F_%3C_%3E_.html',
            <String, String>{},
          ),
        ).called(1);
      });

      test('With file prefix', () async {
        final mockWebView = MockWebView();
        final mockWebSettings = MockWebSettings();
        final AndroidWebViewController controller = createControllerWithMocks(
          mockWebView: mockWebView,
        );

        when(mockWebView.settings).thenReturn(mockWebSettings);

        await controller.loadFile('file:///path/to/file.html');

        verify(mockWebSettings.setAllowFileAccess(true)).called(1);
        verify(
          mockWebView.loadUrl('file:///path/to/file.html', <String, String>{}),
        ).called(1);
      });
    });

    group('loadFileWithParams', () {
      group('Using LoadFileParams model', () {
        test('Without file prefix', () async {
          final mockWebView = MockWebView();
          final mockWebSettings = MockWebSettings();
          final AndroidWebViewController controller = createControllerWithMocks(
            mockWebView: mockWebView,
            mockSettings: mockWebSettings,
          );

          await controller.loadFileWithParams(
            const LoadFileParams(absoluteFilePath: '/path/to/file.html'),
          );

          verify(mockWebSettings.setAllowFileAccess(true)).called(1);
          verify(
            mockWebView.loadUrl(
              'file:///path/to/file.html',
              <String, String>{},
            ),
          ).called(1);
        });

        test('Without file prefix and characters to be escaped', () async {
          final mockWebView = MockWebView();
          final mockWebSettings = MockWebSettings();
          final AndroidWebViewController controller = createControllerWithMocks(
            mockWebView: mockWebView,
            mockSettings: mockWebSettings,
          );

          await controller.loadFileWithParams(
            const LoadFileParams(absoluteFilePath: '/path/to/?_<_>_.html'),
          );

          verify(mockWebSettings.setAllowFileAccess(true)).called(1);
          verify(
            mockWebView.loadUrl(
              'file:///path/to/%3F_%3C_%3E_.html',
              <String, String>{},
            ),
          ).called(1);
        });

        test('With file prefix', () async {
          final mockWebView = MockWebView();
          final mockWebSettings = MockWebSettings();
          final AndroidWebViewController controller = createControllerWithMocks(
            mockWebView: mockWebView,
            mockSettings: mockWebSettings,
          );

          await controller.loadFileWithParams(
            const LoadFileParams(absoluteFilePath: 'file:///path/to/file.html'),
          );

          verify(mockWebSettings.setAllowFileAccess(true)).called(1);
          verify(
            mockWebView.loadUrl(
              'file:///path/to/file.html',
              <String, String>{},
            ),
          ).called(1);
        });
      });

      group('Using WebKitLoadFileParams model', () {
        test('Without file prefix', () async {
          final mockWebView = MockWebView();
          final mockWebSettings = MockWebSettings();
          final AndroidWebViewController controller = createControllerWithMocks(
            mockWebView: mockWebView,
            mockSettings: mockWebSettings,
          );

          await controller.loadFileWithParams(
            AndroidLoadFileParams(absoluteFilePath: '/path/to/file.html'),
          );

          verify(mockWebSettings.setAllowFileAccess(true)).called(1);
          verify(
            mockWebView.loadUrl(
              'file:///path/to/file.html',
              <String, String>{},
            ),
          ).called(1);
        });

        test('Without file prefix and characters to be escaped', () async {
          final mockWebView = MockWebView();
          final mockWebSettings = MockWebSettings();
          final AndroidWebViewController controller = createControllerWithMocks(
            mockWebView: mockWebView,
            mockSettings: mockWebSettings,
          );

          await controller.loadFileWithParams(
            AndroidLoadFileParams(absoluteFilePath: '/path/to/?_<_>_.html'),
          );

          verify(mockWebSettings.setAllowFileAccess(true)).called(1);
          verify(
            mockWebView.loadUrl(
              'file:///path/to/%3F_%3C_%3E_.html',
              <String, String>{},
            ),
          ).called(1);
        });

        test('With file prefix', () async {
          final mockWebView = MockWebView();
          final mockWebSettings = MockWebSettings();
          final AndroidWebViewController controller = createControllerWithMocks(
            mockWebView: mockWebView,
            mockSettings: mockWebSettings,
          );

          await controller.loadFileWithParams(
            AndroidLoadFileParams(
              absoluteFilePath: 'file:///path/to/file.html',
            ),
          );

          verify(mockWebSettings.setAllowFileAccess(true)).called(1);
          verify(
            mockWebView.loadUrl(
              'file:///path/to/file.html',
              <String, String>{},
            ),
          ).called(1);
        });

        test('With additional headers', () async {
          final mockWebView = MockWebView();
          final mockWebSettings = MockWebSettings();
          final AndroidWebViewController controller = createControllerWithMocks(
            mockWebView: mockWebView,
            mockSettings: mockWebSettings,
          );

          await controller.loadFileWithParams(
            AndroidLoadFileParams(
              absoluteFilePath: 'file:///path/to/file.html',
              headers: const <String, String>{
                'Authorization': 'Bearer test_token',
                'Cache-Control': 'no-cache',
                'X-Custom-Header': 'test-value',
              },
            ),
          );

          verify(mockWebSettings.setAllowFileAccess(true)).called(1);
          verify(
            mockWebView
                .loadUrl('file:///path/to/file.html', const <String, String>{
                  'Authorization': 'Bearer test_token',
                  'Cache-Control': 'no-cache',
                  'X-Custom-Header': 'test-value',
                }),
          ).called(1);
        });
      });
    });

    test('loadFlutterAsset when asset does not exist', () async {
      final mockWebView = MockWebView();
      final mockAssetManager = MockFlutterAssetManager();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockFlutterAssetManager: mockAssetManager,
        mockWebView: mockWebView,
      );

      when(
        mockAssetManager.getAssetFilePathByName('mock_key'),
      ).thenAnswer((_) => Future<String>.value(''));
      when(
        mockAssetManager.list(''),
      ).thenAnswer((_) => Future<List<String>>.value(<String>[]));

      try {
        await controller.loadFlutterAsset('mock_key');
        fail('Expected an `ArgumentError`.');
      } on ArgumentError catch (e) {
        expect(e.message, 'Asset for key "mock_key" not found.');
        expect(e.name, 'key');
      } on Error {
        fail('Expect an `ArgumentError`.');
      }

      verify(mockAssetManager.getAssetFilePathByName('mock_key')).called(1);
      verify(mockAssetManager.list('')).called(1);
      verifyNever(mockWebView.loadUrl(any, any));
    });

    test('loadFlutterAsset when asset does exists', () async {
      final mockWebView = MockWebView();
      final mockAssetManager = MockFlutterAssetManager();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockFlutterAssetManager: mockAssetManager,
        mockWebView: mockWebView,
      );

      when(
        mockAssetManager.getAssetFilePathByName('mock_key'),
      ).thenAnswer((_) => Future<String>.value('www/mock_file.html'));
      when(mockAssetManager.list('www')).thenAnswer(
        (_) => Future<List<String>>.value(<String>['mock_file.html']),
      );

      await controller.loadFlutterAsset('mock_key');

      verify(mockAssetManager.getAssetFilePathByName('mock_key')).called(1);
      verify(mockAssetManager.list('www')).called(1);
      verify(
        mockWebView.loadUrl(
          'file:///android_asset/www/mock_file.html',
          <String, String>{},
        ),
      );
    });

    test(
      'loadFlutterAsset when asset name contains characters that should be escaped',
      () async {
        final mockWebView = MockWebView();
        final mockAssetManager = MockFlutterAssetManager();
        final AndroidWebViewController controller = createControllerWithMocks(
          mockFlutterAssetManager: mockAssetManager,
          mockWebView: mockWebView,
        );

        when(
          mockAssetManager.getAssetFilePathByName('mock_key'),
        ).thenAnswer((_) => Future<String>.value('www/?_<_>_.html'));
        when(mockAssetManager.list('www')).thenAnswer(
          (_) => Future<List<String>>.value(<String>['?_<_>_.html']),
        );

        await controller.loadFlutterAsset('mock_key');

        verify(mockAssetManager.getAssetFilePathByName('mock_key')).called(1);
        verify(mockAssetManager.list('www')).called(1);
        verify(
          mockWebView.loadUrl(
            'file:///android_asset/www/%3F_%3C_%3E_.html',
            <String, String>{},
          ),
        );
      },
    );

    test('loadHtmlString without baseUrl', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      await controller.loadHtmlString('<p>Hello Test!</p>');

      verify(
        mockWebView.loadDataWithBaseUrl(
          null,
          '<p>Hello Test!</p>',
          'text/html',
          null,
          null,
        ),
      ).called(1);
    });

    test('loadHtmlString with baseUrl', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      await controller.loadHtmlString(
        '<p>Hello Test!</p>',
        baseUrl: 'https://flutter.dev',
      );

      verify(
        mockWebView.loadDataWithBaseUrl(
          'https://flutter.dev',
          '<p>Hello Test!</p>',
          'text/html',
          null,
          null,
        ),
      ).called(1);
    });

    test('loadRequest without URI scheme', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );
      final requestParams = LoadRequestParams(uri: Uri.parse('flutter.dev'));

      try {
        await controller.loadRequest(requestParams);
        fail('Expect an `ArgumentError`.');
      } on ArgumentError catch (e) {
        expect(e.message, 'WebViewRequest#uri is required to have a scheme.');
      } on Error {
        fail('Expect a `ArgumentError`.');
      }

      verifyNever(mockWebView.loadUrl(any, any));
      verifyNever(mockWebView.postUrl(any, any));
    });

    test('loadRequest using the GET method', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );
      final requestParams = LoadRequestParams(
        uri: Uri.parse('https://flutter.dev'),
        headers: const <String, String>{'X-Test': 'Testing'},
      );

      await controller.loadRequest(requestParams);

      verify(
        mockWebView.loadUrl('https://flutter.dev', <String, String>{
          'X-Test': 'Testing',
        }),
      );
      verifyNever(mockWebView.postUrl(any, any));
    });

    test('loadRequest using the POST method without body', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );
      final requestParams = LoadRequestParams(
        uri: Uri.parse('https://flutter.dev'),
        method: LoadRequestMethod.post,
      );

      await controller.loadRequest(requestParams);

      verify(mockWebView.postUrl('https://flutter.dev', Uint8List(0)));
      verifyNever(mockWebView.loadUrl(any, any));
    });

    test('loadRequest using the POST method with body', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );
      final requestParams = LoadRequestParams(
        uri: Uri.parse('https://flutter.dev'),
        method: LoadRequestMethod.post,
        body: Uint8List.fromList('{"message": "Hello World!"}'.codeUnits),
      );

      await controller.loadRequest(requestParams);

      verify(
        mockWebView.postUrl(
          'https://flutter.dev',
          Uint8List.fromList('{"message": "Hello World!"}'.codeUnits),
        ),
      );
      verifyNever(mockWebView.loadUrl(any, any));
    });

    test('loadRequest rejects POST headers instead of dropping them', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );
      final requestParams = LoadRequestParams(
        uri: Uri.parse('https://flutter.dev'),
        method: LoadRequestMethod.post,
        headers: const <String, String>{'Authorization': 'secret'},
      );

      await expectLater(
        () => controller.loadRequest(requestParams),
        throwsA(
          isA<UnsupportedError>().having(
            (UnsupportedError error) => error.message,
            'message',
            contains('request was not sent'),
          ),
        ),
      );

      verifyNever(mockWebView.postUrl(any, any));
      verifyNever(mockWebView.loadUrl(any, any));
    });

    test('currentUrl', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      await controller.currentUrl();

      verify(mockWebView.getUrl()).called(1);
    });

    test('canGoBack', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      await controller.canGoBack();

      verify(mockWebView.canGoBack()).called(1);
    });

    test('canGoForward', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      await controller.canGoForward();

      verify(mockWebView.canGoForward()).called(1);
    });

    test('goBack', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      await controller.goBack();

      verify(mockWebView.goBack()).called(1);
    });

    test('goForward', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      await controller.goForward();

      verify(mockWebView.goForward()).called(1);
    });

    test('reload', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      await controller.reload();

      verify(mockWebView.reload()).called(1);
    });

    test('clearCache', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      await controller.clearCache();

      verify(mockWebView.clearCache(true)).called(1);
    });

    test('clearLocalStorage', () async {
      final mockWebStorage = MockWebStorage();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebStorage: mockWebStorage,
      );

      await controller.clearLocalStorage();

      verify(mockWebStorage.deleteAllData()).called(1);
    });

    test('setPlatformNavigationDelegate', () async {
      final mockNavigationDelegate = MockAndroidNavigationDelegate();
      final mockWebView = MockWebView();
      final mockWebChromeClient = MockWebChromeClient();
      final mockWebViewClient = MockWebViewClient();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      when(
        mockNavigationDelegate.androidWebChromeClient,
      ).thenReturn(mockWebChromeClient);
      when(
        mockNavigationDelegate.androidWebViewClient,
      ).thenReturn(mockWebViewClient);

      await controller.setPlatformNavigationDelegate(mockNavigationDelegate);

      verify(mockWebView.setWebViewClient(mockWebViewClient));
      verifyNever(mockWebView.setWebChromeClient(mockWebChromeClient));
    });

    test(
      'download delegate receives metadata and does not repeat the URL request',
      () async {
        android_webview.PigeonOverrides.downloadListener_new =
            TestDownloadListener.new;
        final webView = MockWebView();
        final controller = createControllerWithMocks(mockWebView: webView);
        final completion = Completer<WebViewDownloadResult>();
        late WebViewDownloadRequest request;
        await controller.setDownloadDelegate(
          WebViewDownloadDelegate(
            onDownloadRequest: (value) {
              request = value;
              return const WebViewDownloadDecision.handledExternally();
            },
            onDownloadResult: completion.complete,
          ),
        );
        final listener =
            verify(webView.setDownloadListener(captureAny)).captured.single
                as android_webview.DownloadListener;
        listener.onDownloadStart(
          listener,
          'https://example.test/report',
          'UA',
          "attachment; filename*=UTF-8''report%20one.txt",
          'text/plain',
          -1,
        );
        expect(
          (await completion.future).status,
          WebViewDownloadStatus.handedOff,
        );
        expect(request.suggestedFilename, 'report one.txt');
        expect(request.contentDisposition, contains('filename*'));
        expect(request.contentLength, isNull);
        expect(request.userAgent, 'UA');
        expect(request.supportedActions, {
          WebViewDownloadAction.cancel,
          WebViewDownloadAction.handledExternally,
        });
        verifyNever(webView.loadUrl(any, any));
      },
    );

    test(
      'unsupported download decisions fail without loading the URL',
      () async {
        android_webview.PigeonOverrides.downloadListener_new =
            TestDownloadListener.new;
        final webView = MockWebView();
        final controller = createControllerWithMocks(mockWebView: webView);
        final completion = Completer<WebViewDownloadResult>();
        await controller.setDownloadDelegate(
          WebViewDownloadDelegate(
            onDownloadRequest: (_) =>
                const WebViewDownloadDecision.platformDefault(),
            onDownloadResult: completion.complete,
          ),
        );
        final listener =
            verify(webView.setDownloadListener(captureAny)).captured.single
                as android_webview.DownloadListener;
        listener.onDownloadStart(
          listener,
          'https://example.test/report',
          '',
          '',
          '',
          0,
        );
        expect((await completion.future).status, WebViewDownloadStatus.failed);
        verifyNever(webView.loadUrl(any, any));
      },
    );

    test('removing a download delegate cancels pending decisions', () async {
      android_webview.PigeonOverrides.downloadListener_new =
          TestDownloadListener.new;
      final webView = MockWebView();
      final controller = createControllerWithMocks(mockWebView: webView);
      final decision = Completer<WebViewDownloadDecision>();
      final result = Completer<WebViewDownloadResult>();
      await controller.setDownloadDelegate(
        WebViewDownloadDelegate(
          onDownloadRequest: (_) => decision.future,
          onDownloadResult: result.complete,
        ),
      );
      final listener =
          verify(webView.setDownloadListener(captureAny)).captured.single
              as android_webview.DownloadListener;
      listener.onDownloadStart(
        listener,
        'https://example.test/file',
        '',
        '',
        '',
        1,
      );
      await controller.setDownloadDelegate(null);
      expect((await result.future).status, WebViewDownloadStatus.cancelled);
      verify(webView.setDownloadListener(null)).called(1);
      decision.complete(const WebViewDownloadDecision.handledExternally());
    });

    test('onProgress', () {
      android_webview.PigeonOverrides.webViewClient_new = TestWebViewClient.new;
      android_webview.PigeonOverrides.webChromeClient_new =
          TestWebChromeClient.new;
      android_webview.PigeonOverrides.downloadListener_new =
          TestDownloadListener.new;

      final androidNavigationDelegate = AndroidNavigationDelegate(
        AndroidNavigationDelegateCreationParams.fromPlatformNavigationDelegateCreationParams(
          const PlatformNavigationDelegateCreationParams(),
        ),
      );

      late final int callbackProgress;
      androidNavigationDelegate.setOnProgress(
        (int progress) => callbackProgress = progress,
      );

      final AndroidWebViewController controller = createControllerWithMocks(
        createWebChromeClient: CapturingWebChromeClient.new,
      );
      controller.setPlatformNavigationDelegate(androidNavigationDelegate);

      CapturingWebChromeClient.lastCreatedDelegate.onProgressChanged!(
        TestWebChromeClient(
          onJsConfirm: (_, __, ___, ____) async => false,
          onShowFileChooser: (_, __, ___) async => <String>[],
        ),
        MockWebView(),
        42,
      );

      expect(callbackProgress, 42);
    });

    test('onProgress does not cause LateInitializationError', () {
      // ignore: unused_local_variable
      final AndroidWebViewController controller = createControllerWithMocks(
        createWebChromeClient: CapturingWebChromeClient.new,
      );

      // Should not cause LateInitializationError
      CapturingWebChromeClient.lastCreatedDelegate.onProgressChanged!(
        TestWebChromeClient(
          onJsConfirm: (_, __, ___, ____) async => false,
          onShowFileChooser: (_, __, ___) async => <String>[],
        ),
        MockWebView(),
        42,
      );
    });

    test('setOnShowFileSelector', () async {
      late final Future<List<String>> Function(
        android_webview.WebChromeClient,
        android_webview.WebView webView,
        android_webview.FileChooserParams params,
      )
      onShowFileChooserCallback;
      final mockWebChromeClient = MockWebChromeClient();
      final AndroidWebViewController controller = createControllerWithMocks(
        createWebChromeClient:
            ({
              dynamic onProgressChanged,
              dynamic onReceivedTitle,
              Future<List<String>> Function(
                android_webview.WebChromeClient,
                android_webview.WebView webView,
                android_webview.FileChooserParams params,
              )?
              onShowFileChooser,
              dynamic onGeolocationPermissionsShowPrompt,
              dynamic onGeolocationPermissionsHidePrompt,
              dynamic onPermissionRequest,
              dynamic onShowCustomView,
              dynamic onHideCustomView,
              dynamic onConsoleMessage,
              dynamic onJsAlert,
              dynamic onJsConfirm,
              dynamic onJsPrompt,
            }) {
              onShowFileChooserCallback = onShowFileChooser!;
              return mockWebChromeClient;
            },
      );

      FileSelectorParams? fileSelectorParams;
      await controller.setOnShowFileSelector((FileSelectorParams params) async {
        fileSelectorParams = params;
        return <String>[];
      });

      verify(
        mockWebChromeClient.setSynchronousReturnValueForOnShowFileChooser(true),
      );

      await onShowFileChooserCallback(
        MockWebChromeClient(),
        MockWebView(),
        android_webview.FileChooserParams.pigeon_detached(
          isCaptureEnabled: false,
          acceptTypes: const <String>['png'],
          filenameHint: 'filenameHint',
          mode: android_webview.FileChooserMode.open,
        ),
      );

      expect(fileSelectorParams!.isCaptureEnabled, isFalse);
      expect(fileSelectorParams!.acceptTypes, <String>['png']);
      expect(fileSelectorParams!.filenameHint, 'filenameHint');
      expect(fileSelectorParams!.mode, FileSelectorMode.open);

      await onShowFileChooserCallback(
        MockWebChromeClient(),
        MockWebView(),
        android_webview.FileChooserParams.pigeon_detached(
          isCaptureEnabled: false,
          acceptTypes: const <String>[],
          mode: android_webview.FileChooserMode.unknown,
        ),
      );

      expect(fileSelectorParams!.mode, FileSelectorMode.open);
    });

    test('setGeolocationPermissionsPromptCallbacks', () async {
      late final Future<void> Function(
        android_webview.WebChromeClient,
        String origin,
        android_webview.GeolocationPermissionsCallback callback,
      )
      onGeoPermissionHandle;
      late final void Function(android_webview.WebChromeClient instance)
      onGeoPermissionHidePromptHandle;

      final mockWebChromeClient = MockWebChromeClient();
      final AndroidWebViewController controller = createControllerWithMocks(
        createWebChromeClient:
            ({
              dynamic onProgressChanged,
              dynamic onReceivedTitle,
              dynamic onShowFileChooser,
              void Function(
                android_webview.WebChromeClient,
                String origin,
                android_webview.GeolocationPermissionsCallback callback,
              )?
              onGeolocationPermissionsShowPrompt,
              void Function(android_webview.WebChromeClient instance)?
              onGeolocationPermissionsHidePrompt,
              dynamic onPermissionRequest,
              dynamic onShowCustomView,
              dynamic onHideCustomView,
              dynamic onConsoleMessage,
              dynamic onJsAlert,
              dynamic onJsConfirm,
              dynamic onJsPrompt,
            }) {
              onGeoPermissionHandle =
                  onGeolocationPermissionsShowPrompt!
                      as Future<void> Function(
                        android_webview.WebChromeClient,
                        String origin,
                        android_webview.GeolocationPermissionsCallback callback,
                      );
              onGeoPermissionHidePromptHandle =
                  onGeolocationPermissionsHidePrompt!;
              return mockWebChromeClient;
            },
      );

      var testValue = 'origin';
      const allowOrigin = 'https://www.allow.com';
      var isAllow = false;

      late final GeolocationPermissionsResponse response;
      await controller.setGeolocationPermissionsPromptCallbacks(
        onShowPrompt: (GeolocationPermissionsRequestParams request) async {
          isAllow = request.origin == allowOrigin;
          response = GeolocationPermissionsResponse(
            allow: isAllow,
            retain: isAllow,
          );
          return response;
        },
        onHidePrompt: () {
          testValue = 'changed';
        },
      );

      final android_webview.GeolocationPermissionsCallback mockCallback =
          MockGeolocationPermissionsCallback();
      await onGeoPermissionHandle(
        MockWebChromeClient(),
        allowOrigin,
        mockCallback,
      );

      expect(isAllow, true);
      verify(mockCallback.invoke(allowOrigin, isAllow, isAllow));

      onGeoPermissionHidePromptHandle(mockWebChromeClient);
      expect(testValue, 'changed');
    });

    (AndroidWebViewController, android_webview.WebChromeClient)
    createControllerWithCustomView(MockWebView view) {
      late final android_webview.WebChromeClient chromeClient;
      final controller = createControllerWithMocks(
        mockWebView: view,
        createWebChromeClient:
            ({
              onProgressChanged,
              onReceivedTitle,
              required onShowFileChooser,
              onGeolocationPermissionsShowPrompt,
              onGeolocationPermissionsHidePrompt,
              onPermissionRequest,
              onJsAlert,
              required onJsConfirm,
              onJsPrompt,
              onShowCustomView,
              onHideCustomView,
              onConsoleMessage,
            }) =>
                chromeClient = android_webview.WebChromeClient.pigeon_detached(
                  onShowFileChooser: onShowFileChooser,
                  onJsConfirm: onJsConfirm,
                  onShowCustomView: onShowCustomView,
                  onHideCustomView: onHideCustomView,
                ),
      );
      return (controller, chromeClient);
    }

    test('setCustomViewCallbacks', () async {
      final (controller, chromeClient) = createControllerWithCustomView(
        MockWebView(),
      );
      final testView = android_webview.View.pigeon_detached();
      var showCustomViewCalled = false;
      var hideCustomViewCalled = false;

      await controller.setCustomWidgetCallbacks(
        onShowCustomWidget:
            (Widget widget, OnHideCustomWidgetCallback callback) async {
              showCustomViewCalled = true;
            },
        onHideCustomWidget: () {
          hideCustomViewCalled = true;
        },
      );

      chromeClient.onShowCustomView!(
        chromeClient,
        testView,
        android_webview.CustomViewCallback.pigeon_detached(),
      );

      expect(showCustomViewCalled, true);

      chromeClient.onHideCustomView!(chromeClient);
      expect(hideCustomViewCalled, true);

      WebViewFullscreenRequest? fullscreen;
      var exited = 0;
      await controller.setFullscreenDelegate(
        WebViewFullscreenDelegate(
          onEnter: (request) {
            fullscreen = request;
          },
          onExit: () {
            exited++;
          },
        ),
      );
      final nativeExit = _FullscreenExitCallback();
      chromeClient.onShowCustomView!(chromeClient, testView, nativeExit);
      expect(fullscreen?.content, isA<AndroidCustomViewWidget>());
      expect(await fullscreen!.exit(), isTrue);
      expect(await fullscreen!.exit(), isTrue);
      expect(nativeExit.hidden, 1);
      chromeClient.onHideCustomView!(chromeClient);
      chromeClient.onHideCustomView!(chromeClient);
      await Future<void>.delayed(Duration.zero);
      expect(exited, 1);
      expect(await controller.exitFullscreen(), isFalse);
    });

    for (final unified in [true, false]) {
      test('renderer exit is reported when the '
          '${unified ? 'fullscreen delegate' : 'custom view callback'} '
          'closes the session', () async {
        final view = MockWebView();
        final identifier = android_webview.PigeonInstanceManager.instance
            .addDartCreatedInstance(view);
        final (controller, chromeClient) = createControllerWithCustomView(view);
        messenger.setMockMethodCallHandler(browserChannel, (_) async => true);
        final callbacks = <String>[];
        Future<void> closeFromFullscreen() {
          callbacks.add('fullscreen');
          return controller.closeWebViewSession();
        }

        if (unified) {
          await controller.setFullscreenDelegate(
            WebViewFullscreenDelegate(
              onEnter: (_) {},
              onExit: closeFromFullscreen,
            ),
          );
        } else {
          await controller.setCustomWidgetCallbacks(
            onShowCustomWidget: (_, _) {},
            onHideCustomWidget: () => unawaited(closeFromFullscreen()),
          );
        }
        await controller.setOnProcessFailed((failure) async {
          expect(failure.kind, WebViewProcessFailureKind.rendererExited);
          callbacks.add('renderer');
          await controller.closeWebViewSession();
        });
        final nativeExit = _FullscreenExitCallback();
        chromeClient.onShowCustomView!(
          chromeClient,
          android_webview.View.pigeon_detached(),
          nativeExit,
        );

        await reportRendererExit(
          identifier,
        ).timeout(const Duration(seconds: 1));
        await reportRendererExit(identifier);
        expect(callbacks, ['fullscreen', 'renderer']);
        expect(nativeExit.hidden, 0);
        verify(view.destroy()).called(1);
      });
    }

    test('setOnPlatformPermissionRequest', () async {
      late final void Function(
        android_webview.WebChromeClient instance,
        android_webview.PermissionRequest request,
      )
      onPermissionRequestCallback;

      final mockWebChromeClient = MockWebChromeClient();
      final AndroidWebViewController controller = createControllerWithMocks(
        createWebChromeClient:
            ({
              dynamic onProgressChanged,
              dynamic onReceivedTitle,
              dynamic onShowFileChooser,
              dynamic onGeolocationPermissionsShowPrompt,
              dynamic onGeolocationPermissionsHidePrompt,
              void Function(
                android_webview.WebChromeClient instance,
                android_webview.PermissionRequest request,
              )?
              onPermissionRequest,
              dynamic onShowCustomView,
              dynamic onHideCustomView,
              dynamic onConsoleMessage,
              dynamic onJsAlert,
              dynamic onJsConfirm,
              dynamic onJsPrompt,
            }) {
              onPermissionRequestCallback = onPermissionRequest!;
              return mockWebChromeClient;
            },
      );

      late final PlatformWebViewPermissionRequest permissionRequest;
      await controller.setOnPlatformPermissionRequest((
        PlatformWebViewPermissionRequest request,
      ) async {
        permissionRequest = request;
        await request.grant();
      });

      final permissionTypes = <String>[PermissionRequestConstants.audioCapture];

      final mockPermissionRequest = MockPermissionRequest();
      when(mockPermissionRequest.resources).thenReturn(permissionTypes);

      onPermissionRequestCallback(
        android_webview.WebChromeClient.pigeon_detached(
          onJsConfirm: (_, __, ___, ____) async => false,
          onShowFileChooser: (_, __, ___) async => <String>[],
        ),
        mockPermissionRequest,
      );

      expect(permissionRequest.types, <WebViewPermissionResourceType>[
        WebViewPermissionResourceType.microphone,
      ]);
      verify(mockPermissionRequest.grant(permissionTypes));
    });

    test(
      'setOnPlatformPermissionRequest callback not invoked when type is not recognized',
      () async {
        late final void Function(
          android_webview.WebChromeClient instance,
          android_webview.PermissionRequest request,
        )
        onPermissionRequestCallback;

        final mockWebChromeClient = MockWebChromeClient();
        final AndroidWebViewController controller = createControllerWithMocks(
          createWebChromeClient:
              ({
                dynamic onProgressChanged,
                dynamic onReceivedTitle,
                dynamic onShowFileChooser,
                dynamic onGeolocationPermissionsShowPrompt,
                dynamic onGeolocationPermissionsHidePrompt,
                void Function(
                  android_webview.WebChromeClient instance,
                  android_webview.PermissionRequest request,
                )?
                onPermissionRequest,
                dynamic onShowCustomView,
                dynamic onHideCustomView,
                dynamic onConsoleMessage,
                dynamic onJsAlert,
                dynamic onJsConfirm,
                dynamic onJsPrompt,
              }) {
                onPermissionRequestCallback = onPermissionRequest!;
                return mockWebChromeClient;
              },
        );

        var callbackCalled = false;
        await controller.setOnPlatformPermissionRequest((
          PlatformWebViewPermissionRequest request,
        ) async {
          callbackCalled = true;
        });

        final mockPermissionRequest = MockPermissionRequest();
        when(
          mockPermissionRequest.resources,
        ).thenReturn(<String>['unknownType']);

        onPermissionRequestCallback(
          android_webview.WebChromeClient.pigeon_detached(
            onJsConfirm: (_, __, ___, ____) async => false,
            onShowFileChooser: (_, __, ___) async => <String>[],
          ),
          mockPermissionRequest,
        );

        expect(callbackCalled, isFalse);
      },
    );

    group('JavaScript Dialog', () {
      test('setOnJavaScriptAlertDialog', () async {
        late final Future<void> Function(
          android_webview.WebChromeClient,
          android_webview.WebView,
          String url,
          String message,
        )
        onJsAlertCallback;

        final mockWebChromeClient = MockWebChromeClient();

        final AndroidWebViewController controller = createControllerWithMocks(
          createWebChromeClient:
              ({
                dynamic onProgressChanged,
                dynamic onReceivedTitle,
                dynamic onShowFileChooser,
                dynamic onGeolocationPermissionsShowPrompt,
                dynamic onGeolocationPermissionsHidePrompt,
                dynamic onPermissionRequest,
                dynamic onShowCustomView,
                dynamic onHideCustomView,
                Future<void> Function(
                  android_webview.WebChromeClient,
                  android_webview.WebView,
                  String url,
                  String message,
                )?
                onJsAlert,
                dynamic onJsConfirm,
                dynamic onJsPrompt,
                dynamic onConsoleMessage,
              }) {
                onJsAlertCallback = onJsAlert!;
                return mockWebChromeClient;
              },
        );

        late final String message;
        await controller.setOnJavaScriptAlertDialog((
          JavaScriptAlertDialogRequest request,
        ) async {
          message = request.message;
          return;
        });

        const callbackMessage = 'Message';
        await onJsAlertCallback(
          MockWebChromeClient(),
          MockWebView(),
          '',
          callbackMessage,
        );
        expect(message, callbackMessage);
      });

      test('setOnJavaScriptConfirmDialog', () async {
        late final Future<bool> Function(
          android_webview.WebChromeClient,
          android_webview.WebView,
          String url,
          String message,
        )
        onJsConfirmCallback;

        final mockWebChromeClient = MockWebChromeClient();

        final AndroidWebViewController controller = createControllerWithMocks(
          createWebChromeClient:
              ({
                dynamic onProgressChanged,
                dynamic onReceivedTitle,
                dynamic onShowFileChooser,
                dynamic onGeolocationPermissionsShowPrompt,
                dynamic onGeolocationPermissionsHidePrompt,
                dynamic onPermissionRequest,
                dynamic onShowCustomView,
                dynamic onHideCustomView,
                dynamic onJsAlert,
                Future<bool> Function(
                  android_webview.WebChromeClient,
                  android_webview.WebView,
                  String url,
                  String message,
                )?
                onJsConfirm,
                dynamic onJsPrompt,
                dynamic onConsoleMessage,
              }) {
                onJsConfirmCallback = onJsConfirm!;
                return mockWebChromeClient;
              },
        );

        late final String message;
        const callbackReturnValue = true;
        await controller.setOnJavaScriptConfirmDialog((
          JavaScriptConfirmDialogRequest request,
        ) async {
          message = request.message;
          return callbackReturnValue;
        });

        const callbackMessage = 'Message';
        final bool returnValue = await onJsConfirmCallback(
          MockWebChromeClient(),
          MockWebView(),
          '',
          callbackMessage,
        );

        expect(message, callbackMessage);
        expect(returnValue, callbackReturnValue);
      });

      test('setOnJavaScriptTextInputDialog', () async {
        late final Future<String?> Function(
          android_webview.WebChromeClient,
          android_webview.WebView,
          String url,
          String message,
          String defaultValue,
        )
        onJsPromptCallback;
        final mockWebChromeClient = MockWebChromeClient();

        final AndroidWebViewController controller = createControllerWithMocks(
          createWebChromeClient:
              ({
                dynamic onProgressChanged,
                dynamic onReceivedTitle,
                dynamic onShowFileChooser,
                dynamic onGeolocationPermissionsShowPrompt,
                dynamic onGeolocationPermissionsHidePrompt,
                dynamic onPermissionRequest,
                dynamic onShowCustomView,
                dynamic onHideCustomView,
                dynamic onJsAlert,
                dynamic onJsConfirm,
                Future<String?> Function(
                  android_webview.WebChromeClient,
                  android_webview.WebView,
                  String url,
                  String message,
                  String defaultText,
                )?
                onJsPrompt,
                dynamic onConsoleMessage,
              }) {
                onJsPromptCallback = onJsPrompt!;
                return mockWebChromeClient;
              },
        );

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

        final String? returnValue = await onJsPromptCallback(
          MockWebChromeClient(),
          MockWebView(),
          '',
          callbackMessage,
          callbackDefaultText,
        );

        expect(message, callbackMessage);
        expect(defaultText, callbackDefaultText);
        expect(returnValue, callbackReturnValue);
      });
    });

    test('setOnConsoleLogCallback', () async {
      late final void Function(
        android_webview.WebChromeClient instance,
        android_webview.ConsoleMessage message,
      )
      onConsoleMessageCallback;

      final mockWebChromeClient = MockWebChromeClient();
      final AndroidWebViewController controller = createControllerWithMocks(
        createWebChromeClient:
            ({
              dynamic onProgressChanged,
              dynamic onReceivedTitle,
              dynamic onShowFileChooser,
              dynamic onGeolocationPermissionsShowPrompt,
              dynamic onGeolocationPermissionsHidePrompt,
              dynamic onPermissionRequest,
              dynamic onShowCustomView,
              dynamic onHideCustomView,
              dynamic onJsAlert,
              dynamic onJsConfirm,
              dynamic onJsPrompt,
              void Function(
                android_webview.WebChromeClient,
                android_webview.ConsoleMessage,
              )?
              onConsoleMessage,
            }) {
              onConsoleMessageCallback = onConsoleMessage!;
              return mockWebChromeClient;
            },
      );

      final logs = <String, JavaScriptLogLevel>{};
      await controller.setOnConsoleMessage((
        JavaScriptConsoleMessage message,
      ) async {
        logs[message.message] = message.level;
      });

      onConsoleMessageCallback(
        mockWebChromeClient,
        android_webview.ConsoleMessage.pigeon_detached(
          lineNumber: 42,
          message: 'Debug message',
          level: android_webview.ConsoleMessageLevel.debug,
          sourceId: 'source',
        ),
      );
      onConsoleMessageCallback(
        mockWebChromeClient,
        android_webview.ConsoleMessage.pigeon_detached(
          lineNumber: 42,
          message: 'Error message',
          level: android_webview.ConsoleMessageLevel.error,
          sourceId: 'source',
        ),
      );
      onConsoleMessageCallback(
        mockWebChromeClient,
        android_webview.ConsoleMessage.pigeon_detached(
          lineNumber: 42,
          message: 'Log message',
          level: android_webview.ConsoleMessageLevel.log,
          sourceId: 'source',
        ),
      );
      onConsoleMessageCallback(
        mockWebChromeClient,
        android_webview.ConsoleMessage.pigeon_detached(
          lineNumber: 42,
          message: 'Tip message',
          level: android_webview.ConsoleMessageLevel.tip,
          sourceId: 'source',
        ),
      );
      onConsoleMessageCallback(
        mockWebChromeClient,
        android_webview.ConsoleMessage.pigeon_detached(
          lineNumber: 42,
          message: 'Warning message',
          level: android_webview.ConsoleMessageLevel.warning,
          sourceId: 'source',
        ),
      );
      onConsoleMessageCallback(
        mockWebChromeClient,
        android_webview.ConsoleMessage.pigeon_detached(
          lineNumber: 42,
          message: 'Unknown message',
          level: android_webview.ConsoleMessageLevel.unknown,
          sourceId: 'source',
        ),
      );

      expect(logs.length, 6);
      expect(logs['Debug message'], JavaScriptLogLevel.debug);
      expect(logs['Error message'], JavaScriptLogLevel.error);
      expect(logs['Log message'], JavaScriptLogLevel.log);
      expect(logs['Tip message'], JavaScriptLogLevel.debug);
      expect(logs['Warning message'], JavaScriptLogLevel.warning);
      expect(logs['Unknown message'], JavaScriptLogLevel.log);
    });

    test('runJavaScript', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      await controller.runJavaScript('alert("This is a test.");');

      verify(
        mockWebView.evaluateJavascript('alert("This is a test.");'),
      ).called(1);
    });

    test('runJavaScriptReturningResult with return value', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      when(
        mockWebView.evaluateJavascript('return "Hello" + " World!";'),
      ).thenAnswer((_) => Future<String>.value('Hello World!'));

      final message =
          await controller.runJavaScriptReturningResult(
                'return "Hello" + " World!";',
              )
              as String;

      expect(message, 'Hello World!');
    });

    test('runJavaScriptReturningResult returning null', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      when(
        mockWebView.evaluateJavascript('alert("This is a test.");'),
      ).thenAnswer((_) => Future<String?>.value());

      final message =
          await controller.runJavaScriptReturningResult(
                'alert("This is a test.");',
              )
              as String;

      expect(message, '');
    });

    test('runJavaScriptReturningResult parses num', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      when(
        mockWebView.evaluateJavascript('alert("This is a test.");'),
      ).thenAnswer((_) => Future<String?>.value('3.14'));

      final message =
          await controller.runJavaScriptReturningResult(
                'alert("This is a test.");',
              )
              as num;

      expect(message, 3.14);
    });

    test('runJavaScriptReturningResult parses true', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      when(
        mockWebView.evaluateJavascript('alert("This is a test.");'),
      ).thenAnswer((_) => Future<String?>.value('true'));

      final message =
          await controller.runJavaScriptReturningResult(
                'alert("This is a test.");',
              )
              as bool;

      expect(message, true);
    });

    test('runJavaScriptReturningResult parses false', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      when(
        mockWebView.evaluateJavascript('alert("This is a test.");'),
      ).thenAnswer((_) => Future<String?>.value('false'));

      final message =
          await controller.runJavaScriptReturningResult(
                'alert("This is a test.");',
              )
              as bool;

      expect(message, false);
    });

    test('callAsyncJavaScript correlates a serialized result', () async {
      final MockWebView mockWebView = MockWebView();
      void Function(android_webview.JavaScriptChannel, String, String?, bool?)?
      postMessage;
      String? invocationScript;
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
        onJavaScriptChannelCreated:
            (
              String channelName,
              void Function(
                android_webview.JavaScriptChannel,
                String,
                String?,
                bool?,
              )
              callback,
            ) {
              if (channelName == '__webview_all_async_javascript') {
                postMessage = callback;
              }
            },
      );
      when(mockWebView.evaluateJavascript(any)).thenAnswer((Invocation call) {
        invocationScript = call.positionalArguments.single as String;
        return Future<String?>.value();
      });

      final Future<Object?> result = controller.callAsyncJavaScript(
        JavaScriptInvocationParams(
          functionBody: 'return value + 1;',
          arguments: const <String, Object?>{'value': 6},
        ),
      );
      await Future<void>.delayed(Duration.zero);
      final String identifier = RegExp(
        r'const __identifier="([^"]+)"',
      ).firstMatch(invocationScript!)!.group(1)!;
      expect(invocationScript, isNot(contains('AsyncFunction')));
      postMessage!(
        MockJavaScriptChannel(),
        jsonEncode(<String, Object?>{
          'identifier': 42,
          'success': true,
          'value': 'ignored',
        }),
        null,
        null,
      );
      postMessage!(
        MockJavaScriptChannel(),
        jsonEncode(<String, Object?>{
          'identifier': identifier,
          'success': true,
          'value': 7,
        }),
        'https://sender.example',
        true,
      );

      await expectLater(result, completion(7));
    });

    test('registers and removes document-start user scripts', () async {
      final MockWebView mockWebView = MockWebView();
      when(
        mockWebView.isDocumentStartJavaScriptSupported(),
      ).thenAnswer((_) async => true);
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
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
      await controller.removeUserScript(identifier);

      final String source =
          verify(
                mockWebView.addDocumentStartJavaScript(identifier, captureAny),
              ).captured.single
              as String;
      expect(source, contains('globalThis.top !== globalThis'));
      expect(source, contains('window.provider = {};'));
      expect(source, contains('}).call(globalThis);'));
      verify(mockWebView.removeDocumentStartJavaScript(identifier)).called(1);
    });

    test(
      'renderer exit cancels ordinary and asynchronous JavaScript without an application callback',
      () async {
        final webView = MockWebView();
        final bridgeReady = Completer<void>();
        final nativeResult = Completer<String?>();
        when(
          webView.addJavaScriptChannel(any),
        ).thenAnswer((_) => bridgeReady.future);
        when(
          webView.evaluateJavascript(any),
        ).thenAnswer((_) => nativeResult.future);
        final identifier = android_webview.PigeonInstanceManager.instance
            .addDartCreatedInstance(webView);
        final controller = createControllerWithMocks(mockWebView: webView);
        final params = JavaScriptInvocationParams(functionBody: 'return 1;');
        final result = controller.callAsyncJavaScript(params);
        final aborted = isA<JavaScriptExecutionException>().having(
          (error) => error.name,
          'name',
          'AbortError',
        );
        final assertion = expectLater(result, throwsA(aborted));
        final ordinary = expectLater(
          controller.runJavaScript('void 0;'),
          throwsA(aborted),
        );
        final returningResult = expectLater(
          controller.runJavaScriptReturningResult('1 + 1'),
          throwsA(aborted),
        );

        await reportRendererExit(identifier);

        await Future.wait([
          assertion,
          ordinary,
          returningResult,
        ]).timeout(const Duration(seconds: 1));
        await expectLater(
          controller.callAsyncJavaScript(params),
          throwsA(aborted),
        );
        await expectLater(
          controller.runJavaScript('void 1;'),
          throwsA(aborted),
        );
        await expectLater(
          controller.runJavaScriptReturningResult('2 + 2'),
          throwsA(aborted),
        );
        await controller.closeOffscreenWebView();
        bridgeReady.complete();
        nativeResult.completeError(
          StateError('The native evaluation was interrupted.'),
        );
        await Future<void>.delayed(Duration.zero);
        verify(webView.evaluateJavascript('void 0;')).called(1);
        verify(webView.evaluateJavascript('1 + 1')).called(1);
        verifyNever(webView.evaluateJavascript(any));
        verify(webView.destroy()).called(1);
      },
    );

    for (final rendererExited in [true, false]) {
      test('navigation waiting for the JavaScript bridge aborts when the '
          '${rendererExited ? 'renderer exits' : 'session closes'}', () async {
        final view = MockWebView();
        final ready = Completer<void>();
        when(view.addJavaScriptChannel(any)).thenAnswer((_) => ready.future);
        final identifier = android_webview.PigeonInstanceManager.instance
            .addDartCreatedInstance(view);
        final controller = createControllerWithMocks(mockWebView: view);
        final aborted = expectLater(
          controller.loadRequest(
            LoadRequestParams(uri: Uri.https('example.test', '/pending')),
          ),
          throwsA(
            isA<JavaScriptExecutionException>().having(
              (error) => error.name,
              'name',
              'AbortError',
            ),
          ),
        );

        try {
          if (rendererExited) {
            await reportRendererExit(identifier);
          } else {
            await controller.closeOffscreenWebView();
          }
          await aborted.timeout(const Duration(seconds: 1));
        } finally {
          ready.complete();
          await controller.closeOffscreenWebView();
        }
        await Future<void>.delayed(Duration.zero);
        verifyNever(view.loadUrl(any, any));
      });
    }

    for (final source in [
      'renderer exit',
      'native resource closure',
      'explicit session closure',
    ]) {
      test(
        'resource cancellation can await session closure after $source',
        () async {
          const configChannel = MethodChannel(
            'com.abandoft.webview_all/resources',
          );
          final view = MockWebView();
          final identifier = android_webview.PigeonInstanceManager.instance
              .addDartCreatedInstance(view);
          final controller = createControllerWithMocks(mockWebView: view);
          final closedFromCancellation = Completer<void>();
          final stream = StreamController<List<int>>(
            onCancel: () {
              final closing = controller.closeWebViewSession().timeout(
                const Duration(seconds: 1),
              );
              closedFromCancellation.complete(closing);
              return closing;
            },
          );
          addTearDown(() async {
            await controller.closeWebViewSession();
            await stream.close();
          });
          late String resourceChannel;
          messenger.setMockMethodCallHandler(configChannel, (call) async {
            final arguments = call.arguments as Map<Object?, Object?>;
            resourceChannel = arguments['channel'] as String;
            return null;
          });
          messenger.setMockMethodCallHandler(browserChannel, (_) async => true);
          await controller.setResourceDelegate(
            WebViewResourceDelegate(
              onRequest: (_) => WebViewResourceResponse.stream(
                stream.stream,
                mimeType: 'application/octet-stream',
              ),
            ),
          );
          final uri = controller.getResourceUri('pending.bin')!;
          Uri? uriDuringNotification;
          WebViewProcessFailure? reportedFailure;
          await controller.setOnProcessFailed((event) {
            uriDuringNotification = controller.getResourceUri('pending.bin');
            reportedFailure = event;
          });
          final opened = Completer<ByteData?>();
          await messenger.handlePlatformMessage(
            resourceChannel,
            codec.encodeMethodCall(
              MethodCall('open', {'id': 'one', 'uri': uri.toString()}),
            ),
            opened.complete,
          );
          final response =
              codec.decodeEnvelope((await opened.future)!)
                  as Map<Object?, Object?>;
          expect(response['statusCode'], 200);

          final eventDelivery = switch (source) {
            'renderer exit' => reportRendererExit(identifier),
            'native resource closure' => messenger.handlePlatformMessage(
              resourceChannel,
              codec.encodeMethodCall(const MethodCall('closed')),
              (_) {},
            ),
            _ => controller.closeWebViewSession(),
          };
          await Future.wait<void>([
            eventDelivery,
            closedFromCancellation.future,
          ]).timeout(const Duration(seconds: 2));
          if (source == 'renderer exit') {
            expect(
              reportedFailure?.kind,
              WebViewProcessFailureKind.rendererExited,
            );
            expect(uriDuringNotification, isNull);
          }
          verify(view.destroy()).called(1);
        },
      );
    }

    test('closes an offscreen WebView exactly once', () async {
      final MockWebView mockWebView = MockWebView();
      final MockWebSettings mockSettings = MockWebSettings();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
        mockSettings: mockSettings,
      );

      await controller.closeOffscreenWebView();
      await controller.closeOffscreenWebView();

      verify(mockWebView.destroy()).called(1);
      clearInteractions(mockWebView);
      clearInteractions(mockSettings);
      expect(await controller.setDomStorageEnabled(false), isFalse);
      expect(await controller.setAlgorithmicDarkeningAllowed(true), isFalse);
      expect(
        await controller.setCacheMode(AndroidWebViewCacheMode.noCache),
        isFalse,
      );
      verifyZeroInteractions(mockWebView);
      verifyZeroInteractions(mockSettings);
    });

    test(
      'view settings stop if initialization finishes after closing',
      () async {
        final mockWebView = MockWebView();
        final mockSettings = MockWebSettings();
        final ready = Completer<String?>();
        when(mockWebView.getUrl()).thenAnswer((_) => ready.future);
        final controller = createControllerWithMocks(
          mockWebView: mockWebView,
          mockSettings: mockSettings,
        );
        final setting = controller.setDomStorageEnabled(false);
        await Future<void>.delayed(Duration.zero);
        verify(mockWebView.getUrl()).called(1);
        await controller.closeOffscreenWebView();
        clearInteractions(mockSettings);
        ready.complete(null);
        expect(await setting, isFalse);
        verifyZeroInteractions(mockSettings);
      },
    );

    test('addJavaScriptChannel', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );
      final AndroidJavaScriptChannelParams paramsWithMock =
          createAndroidJavaScriptChannelParamsWithMocks(name: 'test');
      await controller.addJavaScriptChannel(paramsWithMock);
      verify(mockWebView.addJavaScriptChannel(any)).called(2);
    });

    test('channel sender information comes from the native callback', () async {
      late void Function(
        android_webview.JavaScriptChannel,
        String,
        String?,
        bool?,
      )
      postMessage;
      final controller = createControllerWithMocks(
        onJavaScriptChannelCreated: (String name, callback) {
          if (name == 'Bridge') {
            postMessage = callback;
          }
        },
      );
      final received = <JavaScriptMessage>[];
      await controller.addJavaScriptChannel(
        JavaScriptChannelParams(
          name: 'Bridge',
          onMessageReceived: received.add,
        ),
      );
      const payload =
          '{"sourceOrigin":"https://forged.example",'
          '"sourceUrl":"https://forged.example/page","isMainFrame":true}';
      for (final metadata in <(String?, bool?)>[
        ('https://sender.example', false),
        ('null', true),
        (null, null),
      ]) {
        postMessage(MockJavaScriptChannel(), payload, metadata.$1, metadata.$2);
      }

      expect(received.map((message) => message.message), <String>[
        payload,
        payload,
        payload,
      ]);
      expect(received.map((message) => message.sourceOrigin), <String?>[
        'https://sender.example',
        'null',
        null,
      ]);
      expect(received.map((message) => message.isMainFrame), <bool?>[
        false,
        true,
        null,
      ]);
      expect(received.every((message) => message.sourceUrl == null), isTrue);
    });

    test(
      'replacing a channel waits for native removal before adding it',
      () async {
        final webView = MockWebView();
        final controller = createControllerWithMocks(mockWebView: webView);
        final params = createAndroidJavaScriptChannelParamsWithMocks(
          name: 'test',
        );
        await controller.addJavaScriptChannel(params);
        clearInteractions(webView);
        final removal = Completer<void>();
        when(
          webView.removeJavaScriptChannel('test'),
        ).thenAnswer((_) => removal.future);

        final replacement = controller.addJavaScriptChannel(params);
        await Future<void>.delayed(Duration.zero);
        verify(webView.removeJavaScriptChannel('test')).called(1);
        verifyNever(webView.addJavaScriptChannel(any));

        removal.complete();
        await replacement;
        verify(webView.addJavaScriptChannel(any)).called(1);
      },
    );

    test('addJavaScriptChannel rejects an empty name', () async {
      final AndroidWebViewController controller = createControllerWithMocks();

      expect(
        () => controller.addJavaScriptChannel(
          JavaScriptChannelParams(name: '', onMessageReceived: (_) {}),
        ),
        throwsArgumentError,
      );
    });

    test(
      'addJavaScriptChannel add channel with same name should remove existing channel',
      () async {
        final mockWebView = MockWebView();
        final AndroidWebViewController controller = createControllerWithMocks(
          mockWebView: mockWebView,
        );
        final AndroidJavaScriptChannelParams paramsWithMock =
            createAndroidJavaScriptChannelParamsWithMocks(name: 'test');
        await controller.addJavaScriptChannel(paramsWithMock);
        verify(mockWebView.addJavaScriptChannel(any)).called(2);
        clearInteractions(mockWebView);

        await controller.addJavaScriptChannel(paramsWithMock);
        verifyInOrder(<Object>[
          mockWebView.removeJavaScriptChannel('test'),
          mockWebView.addJavaScriptChannel(any),
        ]);
      },
    );

    test('removeJavaScriptChannel when channel is not registered', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      await controller.removeJavaScriptChannel('test');
      verifyNever(mockWebView.removeJavaScriptChannel(any));
    });

    test('removeJavaScriptChannel when channel exists', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );
      final AndroidJavaScriptChannelParams paramsWithMock =
          createAndroidJavaScriptChannelParamsWithMocks(name: 'test');

      // Make sure channel exists before removing it.
      await controller.addJavaScriptChannel(paramsWithMock);
      verify(mockWebView.addJavaScriptChannel(any)).called(2);
      clearInteractions(mockWebView);

      await controller.removeJavaScriptChannel('test');
      verify(mockWebView.removeJavaScriptChannel('test')).called(1);
    });

    test('getTitle', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      await controller.getTitle();

      verify(mockWebView.getTitle()).called(1);
    });

    test('scrollTo', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      await controller.scrollTo(4, 2);

      verify(mockWebView.scrollTo(4, 2)).called(1);
    });

    test('scrollBy', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      await controller.scrollBy(4, 2);

      verify(mockWebView.scrollBy(4, 2)).called(1);
    });

    test('verticalScrollBarEnabled', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      await controller.setVerticalScrollBarEnabled(false);

      verify(mockWebView.setVerticalScrollBarEnabled(false)).called(1);
    });

    test('horizontalScrollBarEnabled', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      await controller.setHorizontalScrollBarEnabled(false);

      verify(mockWebView.setHorizontalScrollBarEnabled(false)).called(1);
    });

    test('getScrollPosition', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );
      when(mockWebView.getScrollPosition()).thenAnswer(
        (_) => Future<android_webview.WebViewPoint>.value(
          android_webview.WebViewPoint.pigeon_detached(x: 4, y: 2),
        ),
      );

      final Offset position = await controller.getScrollPosition();

      verify(mockWebView.getScrollPosition()).called(1);
      expect(position.dx, 4);
      expect(position.dy, 2);
    });

    test('enableZoom', () async {
      final mockWebView = MockWebView();
      final mockSettings = MockWebSettings();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
        mockSettings: mockSettings,
      );

      clearInteractions(mockWebView);

      await controller.enableZoom(true);

      verify(mockWebView.settings).called(1);
      verify(mockSettings.setSupportZoom(true)).called(1);
    });

    test('setBackgroundColor', () async {
      final mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      await controller.setBackgroundColor(Colors.blue);

      verify(mockWebView.setBackgroundColor(Colors.blue.toARGB32())).called(1);
    });

    test('setJavaScriptMode', () async {
      final mockWebView = MockWebView();
      final mockSettings = MockWebSettings();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
        mockSettings: mockSettings,
      );

      clearInteractions(mockWebView);

      await controller.setJavaScriptMode(JavaScriptMode.disabled);

      verify(mockWebView.settings).called(1);
      verify(mockSettings.setJavaScriptEnabled(false)).called(1);
    });

    test('setUserAgent', () async {
      final mockWebView = MockWebView();
      final mockSettings = MockWebSettings();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
        mockSettings: mockSettings,
      );

      clearInteractions(mockWebView);

      await controller.setUserAgent('Test Framework');

      verify(mockWebView.settings).called(1);
      verify(mockSettings.setUserAgentString('Test Framework')).called(1);
    });

    test('getUserAgent', () async {
      final mockSettings = MockWebSettings();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockSettings: mockSettings,
      );

      const userAgent = 'str';

      when(
        mockSettings.getUserAgentString(),
      ).thenAnswer((_) => Future<String>.value(userAgent));

      expect(await controller.getUserAgent(), userAgent);
    });

    test('setAllowFileAccess', () async {
      final mockWebView = MockWebView();
      final mockSettings = MockWebSettings();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
        mockSettings: mockSettings,
      );

      clearInteractions(mockWebView);

      await controller.setAllowFileAccess(true);

      verify(mockWebView.settings).called(1);
      verify(mockSettings.setAllowFileAccess(true)).called(1);
    });
  });

  test('setMediaPlaybackRequiresUserGesture', () async {
    final mockWebView = MockWebView();
    final mockSettings = MockWebSettings();
    final AndroidWebViewController controller = createControllerWithMocks(
      mockWebView: mockWebView,
      mockSettings: mockSettings,
    );

    await controller.setMediaPlaybackRequiresUserGesture(true);

    verify(mockSettings.setMediaPlaybackRequiresUserGesture(true)).called(1);
  });

  test('setUseWideViewPort', () async {
    final mockWebView = MockWebView();
    final mockSettings = MockWebSettings();
    final AndroidWebViewController controller = createControllerWithMocks(
      mockWebView: mockWebView,
      mockSettings: mockSettings,
    );

    clearInteractions(mockWebView);

    await controller.setUseWideViewPort(true);

    verify(mockWebView.settings).called(1);
    verify(mockSettings.setUseWideViewPort(true)).called(1);
  });

  test('setAllowContentAccess', () async {
    final mockWebView = MockWebView();
    final mockSettings = MockWebSettings();
    final AndroidWebViewController controller = createControllerWithMocks(
      mockWebView: mockWebView,
      mockSettings: mockSettings,
    );

    clearInteractions(mockWebView);

    await controller.setAllowContentAccess(false);

    verify(mockWebView.settings).called(1);
    verify(mockSettings.setAllowContentAccess(false)).called(1);
  });

  test('setGeolocationEnabled', () async {
    final mockWebView = MockWebView();
    final mockSettings = MockWebSettings();
    final AndroidWebViewController controller = createControllerWithMocks(
      mockWebView: mockWebView,
      mockSettings: mockSettings,
    );

    clearInteractions(mockWebView);

    await controller.setGeolocationEnabled(false);

    verify(mockWebView.settings).called(1);
    verify(mockSettings.setGeolocationEnabled(false)).called(1);
  });

  test('setTextZoom', () async {
    final mockWebView = MockWebView();
    final mockSettings = MockWebSettings();
    final AndroidWebViewController controller = createControllerWithMocks(
      mockWebView: mockWebView,
      mockSettings: mockSettings,
    );

    clearInteractions(mockWebView);

    await controller.setTextZoom(100);

    verify(mockWebView.settings).called(1);
    verify(mockSettings.setTextZoom(100)).called(1);
  });

  test('setMixedContentMode', () async {
    final mockWebView = MockWebView();
    final mockSettings = MockWebSettings();
    final AndroidWebViewController controller = createControllerWithMocks(
      mockWebView: mockWebView,
      mockSettings: mockSettings,
    );

    await controller.setMixedContentMode(MixedContentMode.compatibilityMode);

    verify(
      mockSettings.setMixedContentMode(
        android_webview.MixedContentMode.compatibilityMode,
      ),
    ).called(1);
  });

  test('setOverScrollMode', () async {
    final mockWebView = MockWebView();
    final AndroidWebViewController controller = createControllerWithMocks(
      mockWebView: mockWebView,
    );

    await controller.setOverScrollMode(WebViewOverScrollMode.always);

    verify(
      mockWebView.setOverScrollMode(android_webview.OverScrollMode.always),
    ).called(1);
  });

  test('webViewIdentifier', () {
    final mockWebView = MockWebView();

    final int identifier = android_webview.PigeonInstanceManager.instance
        .addDartCreatedInstance(mockWebView);

    final AndroidWebViewController controller = createControllerWithMocks(
      mockWebView: mockWebView,
    );

    expect(controller.webViewIdentifier, identifier);
  });

  test('isWebViewFeatureSupported', () async {
    String? captured;
    const expectedIsWebViewFeatureEnabled = true;

    final AndroidWebViewController controller = createControllerWithMocks(
      isWebViewFeatureSupported: (String feature) async {
        captured = feature;
        return expectedIsWebViewFeatureEnabled;
      },
    );

    final bool result = await controller.isWebViewFeatureSupported(
      WebViewFeatureType.paymentRequest,
    );

    expect(WebViewFeatureConstants.paymentRequest, captured);
    expect(expectedIsWebViewFeatureEnabled, result);
  });

  test('isWebViewFeatureSupported for Web Authentication', () async {
    String? captured;
    const bool expectedIsWebViewFeatureEnabled = true;

    final AndroidWebViewController controller = createControllerWithMocks(
      isWebViewFeatureSupported: (String feature) async {
        captured = feature;
        return expectedIsWebViewFeatureEnabled;
      },
    );

    final bool result = await controller.isWebViewFeatureSupported(
      WebViewFeatureType.webAuthentication,
    );

    expect(WebViewFeatureConstants.webAuthentication, captured);
    expect(expectedIsWebViewFeatureEnabled, result);
  });

  test('setPaymentRequestEnabled', () async {
    android_webview.WebSettings? capturedSettings;
    bool? capturedEnabled;
    const expectedEnabled = true;

    final mockWebView = MockWebView();
    final mockSettings = MockWebSettings();
    final AndroidWebViewController controller = createControllerWithMocks(
      mockWebView: mockWebView,
      mockSettings: mockSettings,
      setPaymentRequestEnabled:
          (android_webview.WebSettings settings, bool enabled) async {
            capturedSettings = settings;
            capturedEnabled = enabled;
          },
    );

    await controller.setPaymentRequestEnabled(expectedEnabled);

    expect(mockSettings, capturedSettings);
    expect(expectedEnabled, capturedEnabled);
  });

  test('setWebAuthenticationSupport maps every support level', () async {
    android_webview.WebSettings? capturedSettings;
    int? capturedSupport;

    final MockWebView mockWebView = MockWebView();
    final MockWebSettings mockSettings = MockWebSettings();
    final AndroidWebViewController controller = createControllerWithMocks(
      mockWebView: mockWebView,
      mockSettings: mockSettings,
      setWebAuthenticationSupport:
          (android_webview.WebSettings settings, int support) async {
            capturedSettings = settings;
            capturedSupport = support;
          },
    );

    for (final WebAuthenticationSupport support
        in WebAuthenticationSupport.values) {
      await controller.setWebAuthenticationSupport(support);

      expect(capturedSettings, mockSettings);
      expect(capturedSupport, support.value);
    }
  });

  test('setWebAuthenticationSupport propagates platform errors', () async {
    final UnsupportedError expectedError = UnsupportedError(
      'WEB_AUTHENTICATION is not supported',
    );
    final AndroidWebViewController controller = createControllerWithMocks(
      setWebAuthenticationSupport: (_, __) async => throw expectedError,
    );

    await expectLater(
      controller.setWebAuthenticationSupport(WebAuthenticationSupport.forApp),
      throwsA(same(expectedError)),
    );
  });

  test('setInsetsForWebContentToIgnore', () async {
    final mockWebView = MockWebView();
    final AndroidWebViewController controller = createControllerWithMocks(
      mockWebView: mockWebView,
    );

    for (final AndroidWebViewInsets inset in AndroidWebViewInsets.values) {
      await controller.setInsetsForWebContentToIgnore(<AndroidWebViewInsets>[
        inset,
      ]);

      verify(
        mockWebView.setInsetListenerToSetInsetsToZero(
          <android_webview.WindowInsetsType>[
            android_webview.WindowInsetsType.values.firstWhere((
              android_webview.WindowInsetsType nativeInset,
            ) {
              return nativeInset.name == inset.name;
            }),
          ],
        ),
      ).called(1);
    }
  });

  group('AndroidWebViewWidget', () {
    testWidgets('Builds Android view using supplied parameters', (
      WidgetTester tester,
    ) async {
      final android_webview.WebView mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      android_webview.PigeonInstanceManager.instance.addDartCreatedInstance(
        mockWebView,
      );

      final webViewWidget = AndroidWebViewWidget(
        AndroidWebViewWidgetCreationParams(
          key: const Key('test_web_view'),
          controller: controller,
        ),
      );

      await tester.pumpWidget(
        Builder(
          builder: (BuildContext context) => webViewWidget.build(context),
        ),
      );

      expect(find.byType(PlatformViewLink), findsOneWidget);
      expect(find.byKey(const Key('test_web_view')), findsOneWidget);
    });

    testWidgets('displayWithHybridComposition is false', (
      WidgetTester tester,
    ) async {
      final android_webview.WebView mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      android_webview.PigeonInstanceManager.instance.addDartCreatedInstance(
        mockWebView,
      );

      final mockPlatformViewsService = MockPlatformViewsServiceProxy();

      when(
        mockPlatformViewsService.initSurfaceAndroidView(
          id: anyNamed('id'),
          viewType: 'com.abandoft.webview_all_android/webview',
          layoutDirection: anyNamed('layoutDirection'),
          creationParams: anyNamed('creationParams'),
          creationParamsCodec: anyNamed('creationParamsCodec'),
          onFocus: anyNamed('onFocus'),
        ),
      ).thenReturn(MockSurfaceAndroidViewController());

      final webViewWidget = AndroidWebViewWidget(
        AndroidWebViewWidgetCreationParams(
          key: const Key('test_web_view'),
          controller: controller,
          platformViewsServiceProxy: mockPlatformViewsService,
        ),
      );

      await tester.pumpWidget(
        Builder(
          builder: (BuildContext context) => webViewWidget.build(context),
        ),
      );
      await tester.pumpAndSettle();

      verify(
        mockPlatformViewsService.initSurfaceAndroidView(
          id: anyNamed('id'),
          viewType: 'com.abandoft.webview_all_android/webview',
          layoutDirection: anyNamed('layoutDirection'),
          creationParams: anyNamed('creationParams'),
          creationParamsCodec: anyNamed('creationParamsCodec'),
          onFocus: anyNamed('onFocus'),
        ),
      );
    });

    testWidgets('displayWithHybridComposition is true', (
      WidgetTester tester,
    ) async {
      final android_webview.WebView mockWebView = MockWebView();
      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      android_webview.PigeonInstanceManager.instance.addDartCreatedInstance(
        mockWebView,
      );

      final mockPlatformViewsService = MockPlatformViewsServiceProxy();

      when(
        mockPlatformViewsService.initExpensiveAndroidView(
          id: anyNamed('id'),
          viewType: 'com.abandoft.webview_all_android/webview',
          layoutDirection: anyNamed('layoutDirection'),
          creationParams: anyNamed('creationParams'),
          creationParamsCodec: anyNamed('creationParamsCodec'),
          onFocus: anyNamed('onFocus'),
        ),
      ).thenReturn(MockExpensiveAndroidViewController());

      final webViewWidget = AndroidWebViewWidget(
        AndroidWebViewWidgetCreationParams(
          key: const Key('test_web_view'),
          controller: controller,
          platformViewsServiceProxy: mockPlatformViewsService,
          displayWithHybridComposition: true,
        ),
      );

      await tester.pumpWidget(
        Builder(
          builder: (BuildContext context) => webViewWidget.build(context),
        ),
      );
      await tester.pumpAndSettle();

      verify(
        mockPlatformViewsService.initExpensiveAndroidView(
          id: anyNamed('id'),
          viewType: 'com.abandoft.webview_all_android/webview',
          layoutDirection: anyNamed('layoutDirection'),
          creationParams: anyNamed('creationParams'),
          creationParamsCodec: anyNamed('creationParamsCodec'),
          onFocus: anyNamed('onFocus'),
        ),
      );
    });

    for (final bool hybridComposition in <bool>[false, true]) {
      testWidgets(
        'synchronizes native and Flutter focus (hybrid: $hybridComposition)',
        (WidgetTester tester) async {
          final mockWebView = MockWebView();
          final controller = createControllerWithMocks(
            mockWebView: mockWebView,
          );
          android_webview.PigeonInstanceManager.instance.addDartCreatedInstance(
            mockWebView,
          );
          final service = MockPlatformViewsServiceProxy();
          final AndroidViewController nativeController = hybridComposition
              ? MockExpensiveAndroidViewController()
              : MockSurfaceAndroidViewController();
          PlatformViewCreatedCallback? viewCreated;
          VoidCallback? onFocus;
          if (hybridComposition) {
            when(
              (nativeController as MockExpensiveAndroidViewController)
                  .addOnPlatformViewCreatedListener(any),
            ).thenAnswer((invocation) {
              viewCreated =
                  invocation.positionalArguments.single
                      as PlatformViewCreatedCallback;
            });
            when(
              service.initExpensiveAndroidView(
                id: anyNamed('id'),
                viewType: anyNamed('viewType'),
                layoutDirection: anyNamed('layoutDirection'),
                creationParams: anyNamed('creationParams'),
                creationParamsCodec: anyNamed('creationParamsCodec'),
                onFocus: anyNamed('onFocus'),
              ),
            ).thenAnswer((invocation) {
              onFocus = invocation.namedArguments[#onFocus] as VoidCallback?;
              return nativeController as ExpensiveAndroidViewController;
            });
          } else {
            when(
              (nativeController as MockSurfaceAndroidViewController)
                  .addOnPlatformViewCreatedListener(any),
            ).thenAnswer((invocation) {
              viewCreated =
                  invocation.positionalArguments.single
                      as PlatformViewCreatedCallback;
            });
            when(
              service.initSurfaceAndroidView(
                id: anyNamed('id'),
                viewType: anyNamed('viewType'),
                layoutDirection: anyNamed('layoutDirection'),
                creationParams: anyNamed('creationParams'),
                creationParamsCodec: anyNamed('creationParamsCodec'),
                onFocus: anyNamed('onFocus'),
              ),
            ).thenAnswer((invocation) {
              onFocus = invocation.namedArguments[#onFocus] as VoidCallback?;
              return nativeController as SurfaceAndroidViewController;
            });
          }
          final inputFocus = FocusNode();
          addTearDown(inputFocus.dispose);
          final webView = AndroidWebViewWidget(
            AndroidWebViewWidgetCreationParams(
              controller: controller,
              platformViewsServiceProxy: service,
              displayWithHybridComposition: hybridComposition,
            ),
          );
          await tester.pumpWidget(
            MaterialApp(
              home: Material(
                child: Column(
                  children: <Widget>[
                    TextField(focusNode: inputFocus, autofocus: true),
                    Expanded(child: Builder(builder: webView.build)),
                  ],
                ),
              ),
            ),
          );
          viewCreated!(nativeController.viewId);
          await tester.pump();
          expect(inputFocus.hasFocus, isTrue);

          expect(onFocus, isNotNull);
          onFocus!();
          await tester.pump();
          expect(inputFocus.hasFocus, isFalse);
          expect(
            FocusManager.instance.primaryFocus?.debugLabel,
            startsWith('PlatformView('),
          );

          inputFocus.requestFocus();
          await tester.pump();
          expect(inputFocus.hasFocus, isTrue);
          verify(nativeController.clearFocus()).called(1);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }

    testWidgets('default handling of custom views', (
      WidgetTester tester,
    ) async {
      final mockWebChromeClient = MockWebChromeClient();

      void Function(
        android_webview.WebChromeClient instance,
        android_webview.View view,
        android_webview.CustomViewCallback callback,
      )?
      onShowCustomViewCallback;
      void Function(android_webview.WebChromeClient)? onHideCustomViewCallback;
      final navigatorKey = GlobalKey<NavigatorState>();

      final android_webview.WebView mockWebView = MockWebView();
      android_webview.PigeonInstanceManager.instance.addDartCreatedInstance(
        mockWebView,
      );

      final AndroidWebViewController controller = createControllerWithMocks(
        createWebChromeClient:
            ({
              dynamic onProgressChanged,
              dynamic onReceivedTitle,
              dynamic onShowFileChooser,
              dynamic onGeolocationPermissionsShowPrompt,
              dynamic onGeolocationPermissionsHidePrompt,
              dynamic onPermissionRequest,
              void Function(
                android_webview.WebChromeClient instance,
                android_webview.View view,
                android_webview.CustomViewCallback callback,
              )?
              onShowCustomView,
              dynamic onHideCustomView,
              dynamic onConsoleMessage,
              dynamic onJsAlert,
              dynamic onJsConfirm,
              dynamic onJsPrompt,
            }) {
              onShowCustomViewCallback = onShowCustomView;
              onHideCustomViewCallback = onHideCustomView;
              return mockWebChromeClient;
            },
        mockWebView: mockWebView,
      );

      final mockPlatformViewsService = MockPlatformViewsServiceProxy();

      when(
        mockPlatformViewsService.initSurfaceAndroidView(
          id: anyNamed('id'),
          viewType: anyNamed('viewType'),
          layoutDirection: anyNamed('layoutDirection'),
          creationParams: anyNamed('creationParams'),
          creationParamsCodec: anyNamed('creationParamsCodec'),
          onFocus: anyNamed('onFocus'),
        ),
      ).thenReturn(MockSurfaceAndroidViewController());

      final webViewWidget = AndroidWebViewWidget(
        AndroidWebViewWidgetCreationParams(
          key: const Key('test_web_view'),
          controller: controller,
          platformViewsServiceProxy: mockPlatformViewsService,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: Builder(
            builder: (BuildContext context) => webViewWidget.build(context),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final nativeExit = _FullscreenExitCallback();
      onShowCustomViewCallback!(MockWebChromeClient(), mockWebView, nativeExit);
      await tester.pumpAndSettle();

      expect(find.byType(AndroidCustomViewWidget), findsOneWidget);
      unawaited(
        navigatorKey.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Unrelated route')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      onHideCustomViewCallback!(mockWebChromeClient);
      await tester.pumpAndSettle();
      expect(find.text('Unrelated route'), findsOneWidget);
      expect(find.byType(AndroidCustomViewWidget), findsNothing);
      expect(nativeExit.hidden, 1);
      navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      final backExit = _FullscreenExitCallback();
      onShowCustomViewCallback!(mockWebChromeClient, mockWebView, backExit);
      await tester.pumpAndSettle();
      navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(backExit.hidden, 1);
      onHideCustomViewCallback!(mockWebChromeClient);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: Builder(builder: (context) => webViewWidget.build(context)),
        ),
      );
      await tester.pumpAndSettle();
      final remountedExit = _FullscreenExitCallback();
      onShowCustomViewCallback!(
        mockWebChromeClient,
        mockWebView,
        remountedExit,
      );
      await tester.pumpAndSettle();
      expect(find.byType(AndroidCustomViewWidget), findsOneWidget);
      navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(remountedExit.hidden, 1);
      onHideCustomViewCallback!(mockWebChromeClient);
    });

    testWidgets('PlatformView is recreated when the controller changes', (
      WidgetTester tester,
    ) async {
      final android_webview.WebView mockWebView = MockWebView();
      android_webview.PigeonInstanceManager.instance.addDartCreatedInstance(
        mockWebView,
      );

      final mockPlatformViewsService = MockPlatformViewsServiceProxy();

      when(
        mockPlatformViewsService.initSurfaceAndroidView(
          id: anyNamed('id'),
          viewType: anyNamed('viewType'),
          layoutDirection: anyNamed('layoutDirection'),
          creationParams: anyNamed('creationParams'),
          creationParamsCodec: anyNamed('creationParamsCodec'),
          onFocus: anyNamed('onFocus'),
        ),
      ).thenReturn(MockSurfaceAndroidViewController());

      await tester.pumpWidget(
        Builder(
          builder: (BuildContext context) {
            return AndroidWebViewWidget(
              AndroidWebViewWidgetCreationParams(
                controller: createControllerWithMocks(mockWebView: mockWebView),
                platformViewsServiceProxy: mockPlatformViewsService,
              ),
            ).build(context);
          },
        ),
      );
      await tester.pumpAndSettle();

      verify(
        mockPlatformViewsService.initSurfaceAndroidView(
          id: anyNamed('id'),
          viewType: anyNamed('viewType'),
          layoutDirection: anyNamed('layoutDirection'),
          creationParams: anyNamed('creationParams'),
          creationParamsCodec: anyNamed('creationParamsCodec'),
          onFocus: anyNamed('onFocus'),
        ),
      );

      await tester.pumpWidget(
        Builder(
          builder: (BuildContext context) {
            return AndroidWebViewWidget(
              AndroidWebViewWidgetCreationParams(
                controller: createControllerWithMocks(mockWebView: mockWebView),
                platformViewsServiceProxy: mockPlatformViewsService,
              ),
            ).build(context);
          },
        ),
      );
      await tester.pumpAndSettle();

      verify(
        mockPlatformViewsService.initSurfaceAndroidView(
          id: anyNamed('id'),
          viewType: anyNamed('viewType'),
          layoutDirection: anyNamed('layoutDirection'),
          creationParams: anyNamed('creationParams'),
          creationParamsCodec: anyNamed('creationParamsCodec'),
          onFocus: anyNamed('onFocus'),
        ),
      );
    });

    testWidgets(
      'PlatformView does not rebuild when creation params stay the same',
      (WidgetTester tester) async {
        final android_webview.WebView mockWebView = MockWebView();
        android_webview.PigeonInstanceManager.instance.addDartCreatedInstance(
          mockWebView,
        );

        final mockPlatformViewsService = MockPlatformViewsServiceProxy();

        final AndroidWebViewController controller = createControllerWithMocks(
          mockWebView: mockWebView,
        );

        when(
          mockPlatformViewsService.initSurfaceAndroidView(
            id: anyNamed('id'),
            viewType: anyNamed('viewType'),
            layoutDirection: anyNamed('layoutDirection'),
            creationParams: anyNamed('creationParams'),
            creationParamsCodec: anyNamed('creationParamsCodec'),
            onFocus: anyNamed('onFocus'),
          ),
        ).thenReturn(MockSurfaceAndroidViewController());

        await tester.pumpWidget(
          Builder(
            builder: (BuildContext context) {
              return AndroidWebViewWidget(
                AndroidWebViewWidgetCreationParams(
                  controller: controller,
                  platformViewsServiceProxy: mockPlatformViewsService,
                ),
              ).build(context);
            },
          ),
        );
        await tester.pumpAndSettle();

        verify(
          mockPlatformViewsService.initSurfaceAndroidView(
            id: anyNamed('id'),
            viewType: anyNamed('viewType'),
            layoutDirection: anyNamed('layoutDirection'),
            creationParams: anyNamed('creationParams'),
            creationParamsCodec: anyNamed('creationParamsCodec'),
            onFocus: anyNamed('onFocus'),
          ),
        );

        await tester.pumpWidget(
          Builder(
            builder: (BuildContext context) {
              return AndroidWebViewWidget(
                AndroidWebViewWidgetCreationParams(
                  controller: controller,
                  platformViewsServiceProxy: mockPlatformViewsService,
                ),
              ).build(context);
            },
          ),
        );
        await tester.pumpAndSettle();

        verifyNever(
          mockPlatformViewsService.initSurfaceAndroidView(
            id: anyNamed('id'),
            viewType: anyNamed('viewType'),
            layoutDirection: anyNamed('layoutDirection'),
            creationParams: anyNamed('creationParams'),
            creationParamsCodec: anyNamed('creationParamsCodec'),
            onFocus: anyNamed('onFocus'),
          ),
        );
      },
    );
  });

  group('AndroidCustomViewWidget', () {
    testWidgets('Builds Android custom view using supplied parameters', (
      WidgetTester tester,
    ) async {
      final android_webview.WebView mockWebView = MockWebView();
      android_webview.PigeonInstanceManager.instance.addDartCreatedInstance(
        mockWebView,
      );

      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      final customViewWidget = AndroidCustomViewWidget.private(
        key: const Key('test_custom_view'),
        customView: mockWebView,
        controller: controller,
      );

      await tester.pumpWidget(
        Builder(
          builder: (BuildContext context) => customViewWidget.build(context),
        ),
      );

      expect(find.byType(PlatformViewLink), findsOneWidget);
      expect(find.byKey(const Key('test_custom_view')), findsOneWidget);
    });

    testWidgets('displayWithHybridComposition should be false', (
      WidgetTester tester,
    ) async {
      final android_webview.WebView mockWebView = MockWebView();
      android_webview.PigeonInstanceManager.instance.addDartCreatedInstance(
        mockWebView,
      );

      final AndroidWebViewController controller = createControllerWithMocks(
        mockWebView: mockWebView,
      );

      final mockPlatformViewsService = MockPlatformViewsServiceProxy();

      when(
        mockPlatformViewsService.initSurfaceAndroidView(
          id: anyNamed('id'),
          viewType: anyNamed('viewType'),
          layoutDirection: anyNamed('layoutDirection'),
          creationParams: anyNamed('creationParams'),
          creationParamsCodec: anyNamed('creationParamsCodec'),
          onFocus: anyNamed('onFocus'),
        ),
      ).thenReturn(MockSurfaceAndroidViewController());

      final customViewWidget = AndroidCustomViewWidget.private(
        controller: controller,
        customView: mockWebView,
        platformViewsServiceProxy: mockPlatformViewsService,
      );

      await tester.pumpWidget(
        Builder(
          builder: (BuildContext context) => customViewWidget.build(context),
        ),
      );
      await tester.pumpAndSettle();

      verify(
        mockPlatformViewsService.initSurfaceAndroidView(
          id: anyNamed('id'),
          viewType: anyNamed('viewType'),
          layoutDirection: anyNamed('layoutDirection'),
          creationParams: anyNamed('creationParams'),
          creationParamsCodec: anyNamed('creationParamsCodec'),
          onFocus: anyNamed('onFocus'),
        ),
      );
    });
  });
}

class _FullscreenExitCallback extends android_webview.CustomViewCallback {
  _FullscreenExitCallback() : super.pigeon_detached();
  final _hidden = [0];
  int get hidden => _hidden.single;
  @override
  Future<void> onCustomViewHidden() async {
    _hidden[0]++;
  }
}

class TestWebViewClient extends android_webview.WebViewClient {
  TestWebViewClient({
    super.onPageStarted,
    super.onPageFinished,
    super.onReceivedHttpError,
    super.onReceivedRequestError,
    super.onReceivedRequestErrorCompat,
    super.requestLoading,
    super.urlLoading,
    super.doUpdateVisitedHistory,
    super.onReceivedHttpAuthRequest,
    super.onFormResubmission,
    super.onLoadResource,
    super.onPageCommitVisible,
    super.onReceivedClientCertRequest,
    super.onReceivedLoginRequest,
    super.onReceivedSslError,
    super.onScaleChanged,
  }) : super.pigeon_detached();
}

class TestWebChromeClient extends android_webview.WebChromeClient {
  TestWebChromeClient({
    super.onReceivedTitle,
    super.onProgressChanged,
    required super.onShowFileChooser,
    super.onPermissionRequest,
    super.onShowCustomView,
    super.onHideCustomView,
    super.onGeolocationPermissionsShowPrompt,
    super.onGeolocationPermissionsHidePrompt,
    super.onConsoleMessage,
    super.onJsAlert,
    required super.onJsConfirm,
    super.onJsPrompt,
  }) : super.pigeon_detached();
}

class TestDownloadListener extends android_webview.DownloadListener {
  TestDownloadListener({required super.onDownloadStart})
    : super.pigeon_detached();
}
