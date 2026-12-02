// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// This test is run using `flutter drive` by the CI (see /script/tool/README.md
// in this repository for details on driving that tooling manually), but can
// also be run using `flutter test` directly during development.

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:webview_all/webview_all.dart';
import 'package:webview_all_android/webview_all_android.dart';
import 'package:webview_all_android/src/android_webkit.g.dart' as android_types;
import 'package:webview_all_linux/webview_all_linux.dart';
import 'package:webview_all_wkwebview/webview_all_wkwebview.dart';
import 'package:webview_all_windows/webview_all_windows.dart';
import 'package:webview_all_windows/src/windows_webview_native.dart'
    as native_windows;
import 'package:webview_all_windows/src/windows_webview_types.dart'
    as windows_types;

import 'input_focus_test.dart' show runInputFocusTests;

Future<void> main() async {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  runInputFocusTests();

  final HttpServer server = await HttpServer.bind(
    InternetAddress.loopbackIPv4,
    0,
  );
  unawaited(
    server.forEach((HttpRequest request) async {
      if (request.uri.path == '/hello.txt') {
        request.response.writeln('Hello, world.');
      } else if (request.uri.path == '/secondary.txt') {
        request.response.writeln('How are you today?');
      } else if (request.uri.path == '/headers') {
        request.response.writeln('${request.headers}');
      } else if (request.uri.path == '/empty-post') {
        final int length = await request.fold<int>(
          0,
          (length, bytes) => length + bytes.length,
        );
        request.response.writeln('${request.method} $length');
      } else if (request.uri.path == '/favicon.ico') {
        request.response.statusCode = HttpStatus.notFound;
      } else if (request.uri.path == '/channel-sender/first.html' ||
          request.uri.path == '/channel-sender/second.html') {
        request.response.headers.contentType = ContentType.html;
        request.response.write('<!DOCTYPE html><html><body></body></html>');
      } else if (request.uri.path == '/channel-sender/metadata.html') {
        request.response.headers.contentType = ContentType.html;
        request.response.write('''
<!DOCTYPE html><html><body><script>
Bridge.postMessage('inline');
</script></body></html>
''');
      } else if (request.uri.path == '/channel-sender/frame-host.html') {
        request.response.headers.contentType = ContentType.html;
        request.response.write('''
<!DOCTYPE html>
<html><body>
<script>
window.addEventListener('message', function(event) {
  const frame = document.getElementById('sender-frame');
  if (event.source === frame.contentWindow &&
      event.origin === location.origin && event.data === 'frame-posted') {
    Bridge.postMessage('frame-ready');
  }
});
</script>
<iframe id="sender-frame" src="/channel-sender/frame.html"></iframe>
</body></html>
''');
      } else if (request.uri.path == '/channel-sender/frame.html') {
        request.response.headers.contentType = ContentType.html;
        request.response.write('''
<!DOCTYPE html>
<html><body><script>
Bridge.postMessage('frame-channel');
window.chrome.webview.postMessage({
  __windows_webview_all_type: 'javascriptChannel',
  channelName: 'Bridge', message: 'frame-direct'
});
window.frameSentMessages = true;
parent.postMessage('frame-posted', location.origin);
</script></body></html>
''');
      } else if (request.uri.path.startsWith('/webview_all_download_')) {
        request.response.headers.contentType = ContentType.text;
        request.response.headers.set(
          'Content-Disposition',
          'attachment; filename="${request.uri.pathSegments.last}"',
        );
        request.response.write('webview_all');
      } else if (request.uri.path == '/http-basic-authentication') {
        final List<String>? authHeader =
            request.headers[HttpHeaders.authorizationHeader];
        if (authHeader != null) {
          final String encodedCredential = authHeader.first.split(' ')[1];
          final credential = String.fromCharCodes(
            base64Decode(encodedCredential),
          );
          if (credential == 'user:password') {
            request.response.writeln('Authorized');
          } else {
            request.response.headers.add(
              HttpHeaders.wwwAuthenticateHeader,
              'Basic realm="Test realm"',
            );
            request.response.statusCode = HttpStatus.unauthorized;
          }
        } else {
          request.response.headers.add(
            HttpHeaders.wwwAuthenticateHeader,
            'Basic realm="Test realm"',
          );
          request.response.statusCode = HttpStatus.unauthorized;
        }
      } else {
        fail('unexpected request: ${request.method} ${request.uri}');
      }
      await request.response.close();
    }),
  );
  final prefixUrl = 'http://${server.address.address}:${server.port}';
  final primaryUrl = '$prefixUrl/hello.txt';
  final secondaryUrl = '$prefixUrl/secondary.txt';
  final headersUrl = '$prefixUrl/headers';
  final basicAuthUrl = '$prefixUrl/http-basic-authentication';

  testWidgets('Windows environment configuration is concurrency-safe', (
    WidgetTester tester,
  ) async {
    if (!Platform.isWindows) {
      return;
    }

    await Future.wait(<Future<void>>[
      WindowsWebViewController.ensureEnvironment(),
      WindowsWebViewController.ensureEnvironment(),
    ]);
    await WindowsWebViewController.ensureEnvironment();
    await expectLater(
      WindowsWebViewController.ensureEnvironment(
        userDataPath:
            '${Directory.systemTemp.path}\\webview-all-conflict-probe',
      ),
      throwsA(
        isA<PlatformException>().having(
          (PlatformException error) => error.code,
          'code',
          'environment_configuration_conflict',
        ),
      ),
    );
  });

  testWidgets('website data can be cleared without a controller', (
    WidgetTester tester,
  ) async {
    final WebViewDataClearingResult result = await WebViewDataManager()
        .clearAllWebsiteData();
    final Set<WebViewDataType> classified = <WebViewDataType>{
      ...result.clearedDataTypes,
      ...result.unsupportedDataTypes,
      ...result.failures.keys,
    };

    expect(classified, WebViewDataType.values.toSet());
    expect(result.failures, isEmpty);
    expect(
      result.clearedDataTypes.intersection(result.unsupportedDataTypes),
      isEmpty,
    );
    expect(
      result.clearedDataTypes.intersection(result.failures.keys.toSet()),
      isEmpty,
    );
    expect(
      result.unsupportedDataTypes.intersection(result.failures.keys.toSet()),
      isEmpty,
    );
    if (Platform.isIOS || Platform.isMacOS || Platform.isLinux) {
      expect(result.isComplete, isTrue);
    }
  });

  testWidgets('controller supports native offscreen workflows', (
    WidgetTester tester,
  ) async {
    if (WebViewPlatform.instance?.supportsOffscreenWebViews != true) {
      return;
    }
    final OffscreenWebViewSession session =
        await OffscreenWebViewSession.create();
    final WebViewController controller = session.controller;
    expect(await controller.isOffscreenWebViewSupported(), isTrue);
    final Completer<void> loaded = Completer<void>();
    String? userScriptIdentifier;
    addTearDown(() async {
      try {
        if (userScriptIdentifier != null) {
          await controller.removeUserScript(userScriptIdentifier);
        }
      } finally {
        await session.close();
      }
    });

    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setNavigationDelegate(
      NavigationDelegate(
        onPageFinished: (_) {
          if (!loaded.isCompleted) {
            loaded.complete();
          }
        },
      ),
    );

    final bool supportsDocumentStart = await controller
        .isUserScriptInjectionSupported(
          WebViewUserScriptInjectionTime.documentStart,
        );
    if (supportsDocumentStart) {
      userScriptIdentifier = await controller.addUserScript(
        const WebViewUserScript(
          source: 'globalThis.__webviewAllProvider = "ready";',
        ),
      );
    }

    await controller.loadHtmlString('''
<!doctype html>
<html>
  <head>
    <script>
      window.__webviewAllPageSawProvider =
          window.__webviewAllProvider === 'ready';
    </script>
  </head>
  <body>offscreen test</body>
</html>
''', baseUrl: 'https://webview-all.test/');
    await loaded.future.timeout(const Duration(seconds: 30));

    final Object? result = await controller.callAsyncJavaScript(
      '''
await new Promise((resolve) => setTimeout(resolve, delay));
return {
  sum: left + right,
  providerSeen: window.__webviewAllPageSawProvider === true
};
''',
      arguments: const <String, Object?>{'left': 19, 'right': 23, 'delay': 10},
      timeout: const Duration(seconds: 10),
    );

    expect(result, isA<Map<Object?, Object?>>());
    final Map<Object?, Object?> values = result! as Map<Object?, Object?>;
    expect(values['sum'], 42);
    expect(values['providerSeen'], supportsDocumentStart);

    await expectLater(
      controller.callAsyncJavaScript(
        'throw new TypeError("expected failure");',
        timeout: const Duration(seconds: 10),
      ),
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
              contains('expected failure'),
            ),
      ),
    );
  });

  testWidgets('Windows controller can refuse downloads', (
    WidgetTester tester,
  ) async {
    if (!Platform.isWindows) {
      return;
    }

    final String stamp = DateTime.now().microsecondsSinceEpoch.toString();
    final files = <String>{};
    final controllers = List<WebViewController>.generate(
      2,
      (_) => WebViewController.fromPlatformCreationParams(
        const WindowsWebViewControllerCreationParams(
          devToolsEnabled: false,
          browserAcceleratorKeysEnabled: false,
        ),
      ),
    );
    final windows = controllers
        .map((controller) => controller.platform as WindowsWebViewController)
        .toList();
    final subscriptions =
        <StreamSubscription<native_windows.WebviewDownloadEvent>>[];
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      for (final controller in windows) {
        await controller.dispose();
      }
      for (final subscription in subscriptions) {
        await subscription.cancel();
      }
      for (final String path in files) {
        final file = File(path);
        if (file.existsSync()) {
          file.deleteSync();
        }
      }
    });

    for (final controller in controllers) {
      await controller.currentUrl();
    }
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: controllers
              .map(
                (controller) =>
                    Expanded(child: WebViewWidget(controller: controller)),
              )
              .toList(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final native = tester
        .widgetList<native_windows.Webview>(find.byType(native_windows.Webview))
        .map((widget) => widget.controller)
        .toList();
    expect(native, hasLength(2));
    for (final controller in native) {
      subscriptions.add(
        controller.onDownloadEvent.listen((event) {
          if (event.resultFilePath.isNotEmpty &&
              File(event.resultFilePath).uri.pathSegments.last.startsWith(
                'webview_all_download_$stamp',
              )) {
            files.add(event.resultFilePath);
          }
        }),
      );
    }

    Future<void> download({
      required int index,
      required bool enabled,
      required String suffix,
    }) async {
      final name = 'webview_all_download_${stamp}_$suffix.txt';
      final url = '$prefixUrl/$name';
      final result = native[index].onDownloadEvent
          .firstWhere(
            (event) =>
                event.url == url &&
                (event.kind ==
                        windows_types
                            .WebviewDownloadEventKind
                            .downloadCompleted ||
                    event.kind ==
                        windows_types
                            .WebviewDownloadEventKind
                            .downloadCancelled),
          )
          .timeout(const Duration(seconds: 20));
      await controllers[index].loadRequest(Uri.parse(url));
      final event = await result;
      expect(
        event.kind,
        enabled
            ? windows_types.WebviewDownloadEventKind.downloadCompleted
            : windows_types.WebviewDownloadEventKind.downloadCancelled,
      );
      final file = File(event.resultFilePath);
      expect(file.uri.pathSegments.last, name);
      expect(file.existsSync(), enabled);
      if (enabled) {
        expect(file.readAsStringSync(), 'webview_all');
      }
    }

    await download(index: 0, enabled: true, suffix: 'default');
    await windows[0].setDownloadsEnabled(false);
    await download(index: 0, enabled: false, suffix: 'disabled');
    await download(index: 1, enabled: true, suffix: 'independent');
    await windows[0].setDownloadsEnabled(true);
    await download(index: 0, enabled: true, suffix: 'enabled');
  });

  testWidgets('Windows controller releases its renderer process', (
    WidgetTester tester,
  ) async {
    if (!Platform.isWindows) {
      return;
    }

    final int rendererCountBefore = await _countWindowsRendererProcesses();
    final Completer<void> pageFinished = Completer<void>();
    final WebViewController controller = WebViewController();
    final WindowsWebViewController windowsController =
        controller.platform as WindowsWebViewController;
    var disposed = false;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      if (!disposed) {
        await windowsController.dispose();
      }
    });
    await controller.setNavigationDelegate(
      NavigationDelegate(
        onPageFinished: (_) {
          if (!pageFinished.isCompleted) {
            pageFinished.complete();
          }
        },
      ),
    );
    await controller.loadHtmlString('''
<!DOCTYPE html>
<html><head><title>Windows lifecycle test</title></head>
<body>Windows lifecycle test</body></html>
''');

    await tester.pumpWidget(WebViewWidget(controller: controller));
    await pageFinished.future.timeout(const Duration(seconds: 15));
    final int rendererCountWhileMounted =
        await _countWindowsRendererProcesses();
    expect(
      rendererCountWhileMounted,
      greaterThan(rendererCountBefore),
      reason: 'Creating a Windows WebView did not start a renderer process.',
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await windowsController.dispose();
    disposed = true;

    await _waitForWindowsRendererProcessCount(
      (int count) => count <= rendererCountBefore,
      reason:
          'Disposing the Windows controller did not restore the renderer '
          'process count from $rendererCountWhileMounted to '
          '$rendererCountBefore.',
    );
    await expectLater(controller.currentUrl(), throwsStateError);
  });

  testWidgets('Windows HTML loading reports native failures and recovers', (
    WidgetTester tester,
  ) async {
    final controller = WebViewController();
    final recovered = Completer<void>();
    try {
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.addJavaScriptChannel(
        'HtmlLoadResult',
        onMessageReceived: (JavaScriptMessage message) {
          if (message.message == 'recovered' && !recovered.isCompleted) {
            recovered.complete();
          }
        },
      );
      await tester.pumpWidget(WebViewWidget(controller: controller));

      final oversizedHtml =
          '<!DOCTYPE html><html><body><!--${'x' * (3 * 1024 * 1024)}--></body></html>';
      await expectLater(
        controller.loadHtmlString(oversizedHtml),
        throwsA(
          isA<PlatformException>()
              .having((error) => error.code, 'code', 'method_failed')
              .having((error) => error.details, 'details', <String, Object?>{
                'operation': 'NavigateToString',
                'hresult': '0x80070057',
              }),
        ),
      );

      await controller.loadHtmlString('''
<!DOCTYPE html><html><head><title>Recovered HTML</title></head><body>
<script>HtmlLoadResult.postMessage('recovered');</script>
</body></html>
''');
      await recovered.future.timeout(const Duration(seconds: 15));
      expect(await controller.getTitle(), 'Recovered HTML');
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await (controller.platform as WindowsWebViewController).dispose();
    }
  }, skip: !Platform.isWindows);

  testWidgets('loadRequest', (WidgetTester tester) async {
    final pageFinished = Completer<void>();

    final controller = WebViewController();
    await controller.setNavigationDelegate(
      NavigationDelegate(onPageFinished: (_) => pageFinished.complete()),
    );
    await controller.loadRequest(Uri.parse(primaryUrl));

    await tester.pumpWidget(WebViewWidget(controller: controller));
    await pageFinished.future;

    final String? currentUrl = await controller.currentUrl();
    expect(currentUrl, primaryUrl);
  });

  testWidgets('Windows loads empty POST requests', (tester) async {
    final controller = WebViewController();
    addTearDown(controller.platform.closeWebViewSession);
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    var loaded = Completer<void>();
    Uri? pendingUrl;
    await controller.setNavigationDelegate(
      NavigationDelegate(
        onPageFinished: (url) {
          if (url == pendingUrl.toString() && !loaded.isCompleted) {
            loaded.complete();
          }
        },
      ),
    );
    await tester.pumpWidget(WebViewWidget(controller: controller));

    for (final Uint8List? body in [null, Uint8List(0)]) {
      pendingUrl = Uri.parse('$prefixUrl/empty-post?provided=${body != null}');
      loaded = Completer<void>();
      await controller.loadRequest(
        pendingUrl,
        method: LoadRequestMethod.post,
        body: body,
      );
      await loaded.future.timeout(const Duration(seconds: 15));
      expect(
        await controller.runJavaScriptReturningResult(
          'document.body.innerText.trim()',
        ),
        'POST 0',
      );
    }
  }, skip: !Platform.isWindows);

  testWidgets('Windows switches between local files and other pages', (
    tester,
  ) async {
    const firstTitle = 'First local file';
    const secondTitle = 'Second local file';
    final directory = await Directory.systemTemp.createTemp('webview_file');
    addTearDown(() => directory.delete(recursive: true));
    final first = File('${directory.path}/one/index.html');
    final second = File('${directory.path}/two/index.html');
    await first.create(recursive: true);
    await second.create(recursive: true);
    await first.writeAsString('<title>$firstTitle</title>');
    await second.writeAsString('<title>$secondTitle</title>');
    final controller = WebViewController();
    addTearDown(controller.platform.closeWebViewSession);
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    var loaded = Completer<String>();
    await controller.setNavigationDelegate(
      NavigationDelegate(
        onPageFinished: (url) {
          if (!loaded.isCompleted) loaded.complete(url);
        },
      ),
    );
    await tester.pumpWidget(WebViewWidget(controller: controller));

    Future<String> navigate(Future<void> Function() load) async {
      loaded = Completer<String>();
      await load();
      return loaded.future.timeout(const Duration(seconds: 15));
    }

    Future<void> navigateToTitle(
      Future<void> Function() load,
      String title,
    ) async {
      await navigate(load);
      expect(
        await controller.runJavaScriptReturningResult('document.title'),
        title,
      );
    }

    await navigateToTitle(() => controller.loadFile(first.path), firstTitle);
    await navigateToTitle(() => controller.loadFile(second.path), secondTitle);
    expect(
      await navigate(() => controller.loadRequest(Uri.parse(primaryUrl))),
      primaryUrl,
    );
    await navigateToTitle(controller.goBack, secondTitle);
    await controller.runJavaScript('document.title = "Before reload"');
    await navigateToTitle(controller.reload, secondTitle);
    await navigateToTitle(controller.goBack, firstTitle);
    await navigateToTitle(controller.goForward, secondTitle);
    expect(await navigate(controller.goForward), primaryUrl);
    await navigateToTitle(() => controller.loadFile(first.path), firstTitle);
    await navigateToTitle(
      () => controller.loadHtmlString('<title>Inline HTML</title>'),
      'Inline HTML',
    );
  }, skip: !Platform.isWindows);

  testWidgets('Linux only reports actual URL changes', (tester) async {
    final controller = WebViewController();
    addTearDown(controller.platform.closeWebViewSession);
    final urls = <String?>[];
    var loaded = Completer<void>();
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setNavigationDelegate(
      NavigationDelegate(
        onUrlChange: (change) => urls.add(change.url),
        onPageFinished: (_) {
          if (!loaded.isCompleted) loaded.complete();
        },
      ),
    );
    await tester.pumpWidget(WebViewWidget(controller: controller));
    await controller.loadRequest(Uri.parse(primaryUrl));
    await loaded.future.timeout(const Duration(seconds: 15));
    expect(urls, [primaryUrl]);

    loaded = Completer<void>();
    await controller.reload();
    await loaded.future.timeout(const Duration(seconds: 15));
    expect(urls, [primaryUrl]);

    await controller.runJavaScript(
      'history.pushState({}, "", ${jsonEncode(secondaryUrl)})',
    );
    await _waitForCondition(
      () => urls.contains(secondaryUrl),
      reason: 'The same-document URL change was not reported.',
    );
    expect(urls, [primaryUrl, secondaryUrl]);
  }, skip: !Platform.isLinux);

  testWidgets('Linux delivers alert, confirm, and prompt replies', (
    tester,
  ) async {
    final controller = WebViewController();
    addTearDown(controller.platform.closeWebViewSession);
    final loaded = Completer<void>();
    final alerts = <String>[];
    final defaults = <String?>[];
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setOnJavaScriptAlertDialog((request) async {
      alerts.add(request.message);
    });
    await controller.setOnJavaScriptConfirmDialog((_) async => true);
    await controller.setOnJavaScriptTextInputDialog((request) async {
      defaults.add(request.defaultText);
      return 'answer';
    });
    await controller.setNavigationDelegate(
      NavigationDelegate(onPageFinished: (_) => loaded.complete()),
    );
    await tester.pumpWidget(WebViewWidget(controller: controller));
    await controller.loadHtmlString('<!doctype html><title>Dialogs</title>');
    await loaded.future.timeout(const Duration(seconds: 15));

    // Treat GLib criticals as failures while exercising the WebKit dialogs.
    final setFatalLogMask = DynamicLibrary.open('libglib-2.0.so.0')
        .lookupFunction<UnsignedInt Function(UnsignedInt), int Function(int)>(
          'g_log_set_always_fatal',
        );
    const errorLogLevel = 1 << 2;
    const criticalLogLevel = 1 << 3;
    final previousLogMask = setFatalLogMask(errorLogLevel | criticalLogLevel);
    addTearDown(() => setFatalLogMask(previousLogMask));

    await controller.runJavaScript('alert("hello")');
    expect(alerts, ['hello']);
    expect(
      await controller.runJavaScriptReturningResult('confirm("ok?")'),
      true,
    );
    expect(
      await controller.runJavaScriptReturningResult(
        'prompt("value?", "default")',
      ),
      'answer',
    );
    expect(defaults, ['default']);
  }, skip: !Platform.isLinux);

  testWidgets('Linux native view receives system pointer and keyboard input', (
    WidgetTester tester,
  ) async {
    if (!Platform.isLinux) {
      return;
    }

    final bool hasXdotool = await _hasExecutable('xdotool');
    if (!hasXdotool) {
      if (Platform.environment['CI'] == 'true') {
        fail('xdotool is required for the Linux native input test.');
      }
      return;
    }

    final Completer<void> pageFinished = Completer<void>();
    final Completer<void> pointerDown = Completer<void>();
    final Completer<void> flutterPointerDown = Completer<void>();
    final controller = WebViewController();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await (controller.platform as LinuxWebViewController).dispose();
    });
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.addJavaScriptChannel(
      'LinuxPointerTest',
      onMessageReceived: (JavaScriptMessage message) {
        if (message.message == 'pointer-down' && !pointerDown.isCompleted) {
          pointerDown.complete();
        }
      },
    );
    await controller.setNavigationDelegate(
      NavigationDelegate(
        onPageFinished: (_) {
          if (!pageFinished.isCompleted) {
            pageFinished.complete();
          }
        },
      ),
    );

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: <Widget>[
            Expanded(
              child: SizedBox.expand(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (!flutterPointerDown.isCompleted) {
                      flutterPointerDown.complete();
                    }
                  },
                  child: const Center(child: Text('Flutter input target')),
                ),
              ),
            ),
            Expanded(child: WebViewWidget(controller: controller)),
          ],
        ),
      ),
    );
    await controller.loadHtmlString('''
<!DOCTYPE html>
<html>
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <style>
    html, body { margin: 0; min-height: 3000px; }
    #target {
      position: fixed;
      left: calc(50% - 140px);
      top: calc(50% - 35px);
      width: 280px;
      height: 70px;
      font-size: 20px;
    }
  </style>
</head>
<body>
  <input id="target" onmousedown="LinuxPointerTest.postMessage('pointer-down')">
</body>
</html>
''');
    await pageFinished.future.timeout(const Duration(seconds: 10));
    await _waitForJavaScriptPredicate(
      controller,
      'document.getElementById("target") !== null',
      (Object value) => value == true,
    );

    // Settle the window's initial layout before using system coordinates.
    await tester.pumpAndSettle();
    final _X11Window window = await _findCurrentX11Window();
    await _runXdotool(<String>['windowfocus', window.id]);
    await _moveX11Pointer(
      window,
      x: window.width * 3 ~/ 4,
      y: window.height ~/ 2,
    );
    await _runXdotool(<String>['click', '1']);
    await pointerDown.future.timeout(const Duration(seconds: 5));

    await _runXdotool(<String>['type', '--delay', '20', 'commercial-input']);
    await _waitForJavaScriptResult(
      controller,
      'document.getElementById("target").value',
      'commercial-input',
    );

    await _runXdotool(<String>['click', '--repeat', '3', '--delay', '50', '5']);
    await _waitForJavaScriptPredicate(
      controller,
      'window.scrollY > 0',
      (Object value) => value == true,
    );

    final bool propagatedDeviceEvents =
        tester.binding.shouldPropagateDevicePointerEvents;
    tester.binding.shouldPropagateDevicePointerEvents = true;
    try {
      await _moveX11Pointer(
        window,
        x: window.width ~/ 4,
        y: window.height ~/ 2,
      );
      await _runXdotool(<String>['click', '1']);
      await flutterPointerDown.future.timeout(const Duration(seconds: 5));
    } finally {
      tester.binding.shouldPropagateDevicePointerEvents =
          propagatedDeviceEvents;
    }
  });

  testWidgets('Linux native view follows rectangular Flutter clipping', (
    WidgetTester tester,
  ) async {
    if (!Platform.isLinux) {
      return;
    }

    final bool hasXdotool = await _hasExecutable('xdotool');
    if (!hasXdotool) {
      if (Platform.environment['CI'] == 'true') {
        fail('xdotool is required for the Linux native clipping test.');
      }
      return;
    }

    final Completer<void> pageFinished = Completer<void>();
    final Completer<void> firstFlutterTap = Completer<void>();
    final Completer<void> clippedFlutterTap = Completer<void>();
    final Completer<void> firstWebPointerDown = Completer<void>();
    final Completer<void> restoredWebPointerDown = Completer<void>();
    var flutterTapCount = 0;
    var webPointerCount = 0;
    var translationX = -90.0;
    late StateSetter setTestState;
    final controller = WebViewController();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await (controller.platform as LinuxWebViewController).dispose();
    });
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.addJavaScriptChannel(
      'LinuxClipTest',
      onMessageReceived: (JavaScriptMessage message) {
        if (message.message != 'pointer-down') {
          return;
        }
        webPointerCount += 1;
        if (webPointerCount == 1 && !firstWebPointerDown.isCompleted) {
          firstWebPointerDown.complete();
        } else if (webPointerCount == 2 &&
            !restoredWebPointerDown.isCompleted) {
          restoredWebPointerDown.complete();
        }
      },
    );
    await controller.setNavigationDelegate(
      NavigationDelegate(
        onPageFinished: (_) {
          if (!pageFinished.isCompleted) {
            pageFinished.complete();
          }
        },
      ),
    );

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            setTestState = setState;
            return Row(
              children: <Widget>[
                Expanded(
                  child: SizedBox.expand(
                    key: const Key('linux-clip-flutter-target'),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        flutterTapCount += 1;
                        if (flutterTapCount == 1 &&
                            !firstFlutterTap.isCompleted) {
                          firstFlutterTap.complete();
                        } else if (flutterTapCount == 2 &&
                            !clippedFlutterTap.isCompleted) {
                          clippedFlutterTap.complete();
                        }
                      },
                      child: const Center(child: Text('Flutter clip target')),
                    ),
                  ),
                ),
                Expanded(
                  child: ClipRect(
                    child: Transform.translate(
                      offset: Offset(translationX, 0),
                      child: WebViewWidget(controller: controller),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    await controller.loadHtmlString('''
<!DOCTYPE html>
<html>
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <style>html, body { margin: 0; width: 100%; height: 100%; background: #ff00ff; }</style>
</head>
<body onmousedown="LinuxClipTest.postMessage('pointer-down')"></body>
</html>
''');
    await pageFinished.future.timeout(const Duration(seconds: 10));

    await tester.pumpAndSettle();
    final _X11Window window = await _findCurrentX11Window();
    await _runXdotool(<String>['windowfocus', window.id]);
    final bool propagatedDeviceEvents =
        tester.binding.shouldPropagateDevicePointerEvents;
    tester.binding.shouldPropagateDevicePointerEvents = true;
    try {
      await _moveX11Pointer(
        window,
        x: window.width ~/ 4,
        y: window.height ~/ 2,
      );
      await _runXdotool(<String>['click', '1']);
      await firstFlutterTap.future.timeout(const Duration(seconds: 5));

      await _moveX11Pointer(
        window,
        x: window.width ~/ 2 - 45,
        y: window.height ~/ 2,
      );
      await _runXdotool(<String>['click', '1']);
      await clippedFlutterTap.future.timeout(const Duration(seconds: 5));
    } finally {
      tester.binding.shouldPropagateDevicePointerEvents =
          propagatedDeviceEvents;
    }
    expect(webPointerCount, 0);

    await _moveX11Pointer(
      window,
      x: window.width * 3 ~/ 4,
      y: window.height ~/ 2,
    );
    await _runXdotool(<String>['click', '1']);
    await firstWebPointerDown.future.timeout(const Duration(seconds: 5));

    setTestState(() => translationX = -1000);
    await tester.pump();
    await tester.pump();
    setTestState(() => translationX = -90);
    await tester.pump();
    await tester.pump();

    await _moveX11Pointer(
      window,
      x: window.width * 3 ~/ 4,
      y: window.height ~/ 2,
    );
    await _runXdotool(<String>['click', '1']);
    await restoredWebPointerDown.future.timeout(const Duration(seconds: 5));
  });

  testWidgets(
    'Linux native view clips rounded Flutter containers and routes corner input',
    (WidgetTester tester) async {
      if (!Platform.isLinux) return;
      if (!await _hasExecutable('xdotool')) {
        if (Platform.environment['CI'] == 'true') {
          fail('xdotool is required for the Linux rounded clipping test.');
        }
        return;
      }

      final loaded = Completer<void>();
      final controller = WebViewController();
      var radius = 8.0;
      var visible = true;
      var flutterTaps = 0;
      Completer<void>? nextFlutterTap;
      late StateSetter setTestState;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await (controller.platform as LinuxWebViewController).dispose();
      });
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (!loaded.isCompleted) loaded.complete();
          },
        ),
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: StatefulBuilder(
            builder: (context, setState) {
              setTestState = setState;
              return Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      flutterTaps++;
                      nextFlutterTap?.complete();
                      nextFlutterTap = null;
                    },
                    child: const ColoredBox(color: Color(0xFF00FFFF)),
                  ),
                  if (visible)
                    Center(
                      child: SizedBox(
                        width: 240,
                        height: 180,
                        // Same ClipPath/ShapeBorderClipper combination used by
                        // fluent_ui NavigationView, including its 8px corner.
                        child: ClipPath(
                          clipper: ShapeBorderClipper(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.only(
                                topLeft: Radius.circular(radius),
                              ),
                            ),
                          ),
                          child: WebViewWidget(controller: controller),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      );
      await controller.loadHtmlString('''
<!DOCTYPE html><html><head>
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>html,body{margin:0;width:100%;height:100%;background:#ff00ff}</style>
</head><body onmousedown="window.pointerDowns++">
<script>window.pointerDowns=0;</script></body></html>
''');
      await loaded.future.timeout(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      final rect = tester.getRect(find.byType(WebViewWidget));
      final corner = rect.topLeft + const Offset(1, 1);
      final window = await _findCurrentX11Window();
      await _runXdotool(<String>['windowfocus', window.id]);
      final scale =
          window.width /
          tester.view.physicalSize.width *
          tester.view.devicePixelRatio;
      // The runner may put a GTK title bar above FlView. X11 coordinates
      // include it; Flutter's view metrics and widget positions do not.
      final contentTop =
          window.height -
          tester.view.physicalSize.height *
              window.width /
              tester.view.physicalSize.width;
      Future<void> click(Offset point) async {
        await _moveX11Pointer(
          window,
          x: (point.dx * scale).round(),
          y: (contentTop + point.dy * scale).round(),
        );
        await _runXdotool(<String>['click', '1']);
      }

      final propagate = tester.binding.shouldPropagateDevicePointerEvents;
      tester.binding.shouldPropagateDevicePointerEvents = true;
      try {
        await click(rect.center);
        await _waitForJavaScriptResult(controller, 'window.pointerDowns', 1);
        nextFlutterTap = Completer<void>();
        final firstCornerTap = nextFlutterTap!.future;
        await click(corner);
        await firstCornerTap.timeout(const Duration(seconds: 5));
        await _waitForJavaScriptResult(controller, 'window.pointerDowns', 1);

        setTestState(() => radius = 0);
        await tester.pumpAndSettle();
        await click(corner);
        await _waitForJavaScriptResult(controller, 'window.pointerDowns', 2);
        expect(flutterTaps, 1);

        setTestState(() => visible = false);
        await tester.pumpAndSettle();
        nextFlutterTap = Completer<void>();
        final hiddenViewTap = nextFlutterTap!.future;
        await click(rect.center);
        await hiddenViewTap.timeout(const Duration(seconds: 5));
        await _waitForJavaScriptResult(controller, 'window.pointerDowns', 2);

        setTestState(() {
          visible = true;
          radius = 8;
        });
        await tester.pumpAndSettle();
        nextFlutterTap = Completer<void>();
        final restoredCornerTap = nextFlutterTap!.future;
        await click(corner);
        await restoredCornerTap.timeout(const Duration(seconds: 5));
        await click(rect.center);
        await _waitForJavaScriptResult(controller, 'window.pointerDowns', 3);
        expect(flutterTaps, 3);
      } finally {
        tester.binding.shouldPropagateDevicePointerEvents = propagate;
      }
    },
  );

  testWidgets('runJavaScriptReturningResult', (WidgetTester tester) async {
    final pageFinished = Completer<void>();

    final controller = WebViewController();
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setNavigationDelegate(
      NavigationDelegate(onPageFinished: (_) => pageFinished.complete()),
    );
    await controller.loadRequest(Uri.parse(primaryUrl));

    await tester.pumpWidget(WebViewWidget(controller: controller));

    await pageFinished.future;

    await expectLater(
      controller.runJavaScriptReturningResult('1 + 1'),
      completion(2),
    );
  });

  testWidgets('loadRequest with headers', (WidgetTester tester) async {
    final headers = <String, String>{'test_header': 'flutter_test_header'};

    final pageLoads = StreamController<String>();

    final controller = WebViewController();
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setNavigationDelegate(
      NavigationDelegate(onPageFinished: (String url) => pageLoads.add(url)),
    );

    await tester.pumpWidget(WebViewWidget(controller: controller));

    await controller.loadRequest(Uri.parse(headersUrl), headers: headers);

    await pageLoads.stream.firstWhere((String url) => url == headersUrl);

    final content =
        await controller.runJavaScriptReturningResult(
              'document.documentElement.innerText',
            )
            as String;
    expect(content.contains('flutter_test_header'), isTrue);
  });

  testWidgets('JavascriptChannel', (WidgetTester tester) async {
    final pageFinished = Completer<void>();
    final controller = WebViewController();
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setNavigationDelegate(
      NavigationDelegate(onPageFinished: (_) => pageFinished.complete()),
    );

    final channelCompleter = Completer<String>();
    await controller.addJavaScriptChannel(
      'Echo',
      onMessageReceived: (JavaScriptMessage message) {
        channelCompleter.complete(message.message);
      },
    );

    await controller.loadHtmlString(
      'data:text/html;charset=utf-8;base64,PCFET0NUWVBFIGh0bWw+',
    );

    await tester.pumpWidget(WebViewWidget(controller: controller));

    await pageFinished.future;

    await controller.runJavaScript('Echo.postMessage("hello");');
    await expectLater(channelCompleter.future, completion('hello'));
  });

  testWidgets(
    'JavaScript message metadata follows document and frame',
    (WidgetTester tester) async {
      const timeout = Duration(seconds: 15);
      final firstUrl = '$prefixUrl/channel-sender/metadata.html';
      final changedUrl = '$prefixUrl/channel-sender/changed?query=1#fragment';
      final received = <String, Completer<JavaScriptMessage>>{
        for (final text in <String>[
          'document-start',
          'inline',
          'history',
          'child',
          'opaque',
          if (Platform.isAndroid) ...<String>[
            '42',
            'custom string',
            'null',
            'undefined',
            '[object ArrayBuffer]',
          ],
        ])
          text: Completer<JavaScriptMessage>(),
      };
      final controller = WebViewController();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        if (controller.platform is LinuxWebViewController) {
          await (controller.platform as LinuxWebViewController).dispose();
        }
      });
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      final loaded = Completer<void>();
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (!loaded.isCompleted) loaded.complete();
          },
        ),
      );
      await controller.addJavaScriptChannel(
        'Bridge',
        onMessageReceived: (JavaScriptMessage message) {
          final pending = received[message.message];
          if (pending != null && !pending.isCompleted) {
            pending.complete(message);
          }
        },
      );
      final supportsStart = await controller.isUserScriptInjectionSupported(
        WebViewUserScriptInjectionTime.documentStart,
      );
      if (supportsStart) {
        await controller.addUserScript(
          const WebViewUserScript(
            source: "Bridge.postMessage('document-start');",
          ),
        );
      }
      await controller.loadRequest(Uri.parse(firstUrl));
      await tester.pumpWidget(WebViewWidget(controller: controller));
      await loaded.future.timeout(timeout);
      final inline = await received['inline']!.future.timeout(timeout);
      // Android retains its legacy bridge on WebViews without the required
      // native listener/script features. That bridge must not invent a sender.
      final legacyAndroid =
          Platform.isAndroid &&
          !(await android_types.WebViewFeature.isFeatureSupported(
                'WEB_MESSAGE_LISTENER',
              ) &&
              await android_types.WebViewFeature.isFeatureSupported(
                'DOCUMENT_START_SCRIPT',
              ));
      if (!legacyAndroid) {
        expect(inline.sourceOrigin, prefixUrl);
        expect(inline.isMainFrame, isTrue);
      } else {
        expect(inline.sourceUrl, isNull);
        expect(inline.isMainFrame, isNull);
      }
      if (!Platform.isAndroid) expect(inline.sourceUrl, firstUrl);
      if (supportsStart) {
        final early = await received['document-start']!.future.timeout(timeout);
        // Linux can safely fall back before its isolated world is initialized.
        if (!Platform.isLinux || early.sourceOrigin != null) {
          expect(early.sourceOrigin, legacyAndroid ? null : prefixUrl);
          expect(early.isMainFrame, legacyAndroid ? null : true);
        } else {
          expect(early.sourceUrl, isNull);
          expect(early.isMainFrame, isNull);
        }
      }
      await controller.runJavaScript('''
history.pushState(null, '', '/channel-sender/changed?query=1#fragment');
Bridge.postMessage('history');
for (const type of ['child', 'opaque']) {
  const frame = document.createElement('iframe');
  if (type === 'opaque') frame.setAttribute('sandbox', 'allow-scripts');
  frame.srcdoc = '<script>Bridge.postMessage("' + type + '")<\\/script>';
  document.body.appendChild(frame);
}
null;
''');
      final history = await received['history']!.future.timeout(timeout);
      final child = await received['child']!.future.timeout(timeout);
      final opaque = await received['opaque']!.future.timeout(timeout);
      if (Platform.isAndroid && !legacyAndroid) {
        await controller.runJavaScript('''
Bridge.postMessage(42);
Bridge.postMessage({toString: function() { return 'custom string'; }});
Bridge.postMessage(null);
Bridge.postMessage(undefined);
Bridge.postMessage(new ArrayBuffer(1));
null;
''');
        for (final text in <String>[
          '42',
          'custom string',
          'null',
          'undefined',
          '[object ArrayBuffer]',
        ]) {
          final message = await received[text]!.future.timeout(timeout);
          expect(message.message, text);
          expect(message.sourceOrigin, prefixUrl);
          expect(message.isMainFrame, isTrue);
        }
      }
      if (!Platform.isAndroid) expect(history.sourceUrl, changedUrl);
      if (!legacyAndroid) {
        expect(history.sourceOrigin, prefixUrl);
        expect(history.isMainFrame, isTrue);
        expect(child.sourceOrigin, prefixUrl);
        expect(child.isMainFrame, isFalse);
        expect(opaque.sourceOrigin, 'null');
        expect(opaque.isMainFrame, isFalse);
      } else {
        for (final message in <JavaScriptMessage>[history, child, opaque]) {
          expect(message.sourceUrl, isNull);
          expect(message.sourceOrigin, isNull);
          expect(message.isMainFrame, isNull);
        }
      }
    },
    skip:
        !(Platform.isAndroid ||
            Platform.isIOS ||
            Platform.isMacOS ||
            Platform.isLinux),
  );

  testWidgets(
    'Windows channel sources follow navigation and ignore payload metadata',
    (WidgetTester tester) async {
      const timeout = Duration(seconds: 15);
      final String firstUrl = '$prefixUrl/channel-sender/first.html';
      final String secondUrl = '$prefixUrl/channel-sender/second.html';
      final loaded = <String, Completer<void>>{
        firstUrl: Completer<void>(),
        secondUrl: Completer<void>(),
      };
      final received = <String, Completer<JavaScriptMessage>>{
        for (final text in <String>['first', 'forged-source', 'second'])
          text: Completer<JavaScriptMessage>(),
      };
      final controller = WebViewController();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await (controller.platform as WindowsWebViewController).dispose();
      });
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (String url) {
            final Completer<void>? completer = loaded[url];
            if (completer != null && !completer.isCompleted) {
              completer.complete();
            }
          },
        ),
      );
      final messages = <JavaScriptMessage>[];
      await controller.addJavaScriptChannel(
        'Bridge',
        onMessageReceived: (JavaScriptMessage message) {
          messages.add(message);
          final completer = received[message.message];
          if (completer != null && !completer.isCompleted) {
            completer.complete(message);
          }
        },
      );

      await controller.loadRequest(Uri.parse(firstUrl));
      await tester.pumpWidget(WebViewWidget(controller: controller));
      await loaded[firstUrl]!.future.timeout(timeout);
      await controller.runJavaScript('''
Bridge.postMessage('first');
window.chrome.webview.postMessage({
  __windows_webview_all_type: 'javascriptChannel',
  channelName: 'Bridge', message: 'forged-source',
  source: 'https://forged.invalid/', sourceUrl: 'https://forged.invalid/',
  isMainFrame: false
});
''');
      final first = await received['first']!.future.timeout(timeout);
      final forged = await received['forged-source']!.future.timeout(timeout);
      for (final message in <JavaScriptMessage>[first, forged]) {
        expect(message.sourceUrl, firstUrl);
        expect(message.isMainFrame, isTrue);
      }

      await controller.loadRequest(Uri.parse(secondUrl));
      await loaded[secondUrl]!.future.timeout(timeout);
      await controller.runJavaScript("Bridge.postMessage('second');");
      final second = await received['second']!.future.timeout(timeout);
      expect(second.sourceUrl, secondUrl);
      expect(second.isMainFrame, isTrue);
      expect(messages.map((message) => message.message).toList(), <String>[
        'first',
        'forged-source',
        'second',
      ]);
    },
    skip: !Platform.isWindows,
  );

  testWidgets(
    'Windows iframe posts stay out of the top-level JavaScript channel',
    (WidgetTester tester) async {
      const timeout = Duration(seconds: 15);
      final String hostUrl = '$prefixUrl/channel-sender/frame-host.html';
      final loaded = Completer<void>();
      final frameReady = Completer<void>();
      final barrier = Completer<void>();
      final controller = WebViewController();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await (controller.platform as WindowsWebViewController).dispose();
      });
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (String url) {
            if (url == hostUrl && !loaded.isCompleted) {
              loaded.complete();
            }
          },
        ),
      );
      final messages = <JavaScriptMessage>[];
      await controller.addJavaScriptChannel(
        'Bridge',
        onMessageReceived: (JavaScriptMessage message) {
          messages.add(message);
          if (message.message == 'frame-ready' && !frameReady.isCompleted) {
            frameReady.complete();
          } else if (message.message == 'barrier' && !barrier.isCompleted) {
            barrier.complete();
          }
        },
      );

      await controller.loadRequest(Uri.parse(hostUrl));
      await tester.pumpWidget(WebViewWidget(controller: controller));
      await loaded.future.timeout(timeout);
      // The frame acknowledges only after both native post calls return;
      // the top document checks its window and origin before relaying it.
      await frameReady.future.timeout(timeout);
      expect(
        await controller.runJavaScriptReturningResult(
          "document.getElementById('sender-frame')"
          '.contentWindow.frameSentMessages',
        ),
        isTrue,
      );
      // Complete a top-document round trip after the frame's acknowledgement;
      // WebView2 does not promise a total message ordering across frames.
      await controller.runJavaScript("Bridge.postMessage('barrier');");
      await barrier.future.timeout(timeout);
      expect(messages.map((message) => message.message).toList(), <String>[
        'frame-ready',
        'barrier',
      ]);
      for (final message in messages) {
        expect(message.sourceUrl, hostUrl);
        expect(message.isMainFrame, isTrue);
      }
    },
    skip: !Platform.isWindows,
  );

  testWidgets('resize webview', (WidgetTester tester) async {
    final initialResizeCompleter = Completer<void>();
    final buttonTapResizeCompleter = Completer<void>();
    final onPageFinished = Completer<void>();

    var resizeButtonTapped = false;
    await tester.pumpWidget(
      ResizableWebView(
        onResize: () {
          if (resizeButtonTapped) {
            if (!buttonTapResizeCompleter.isCompleted) {
              buttonTapResizeCompleter.complete();
            }
          } else if (!initialResizeCompleter.isCompleted) {
            initialResizeCompleter.complete();
          }
        },
        onPageFinished: () {
          if (!onPageFinished.isCompleted) {
            onPageFinished.complete();
          }
        },
      ),
    );

    await onPageFinished.future;
    // Wait for a potential call to resize after page is loaded.
    await initialResizeCompleter.future.timeout(
      const Duration(seconds: 3),
      onTimeout: () => null,
    );

    resizeButtonTapped = true;

    await tester.tap(find.byKey(const ValueKey<String>('resizeButton')));
    await tester.pumpAndSettle();

    await expectLater(buttonTapResizeCompleter.future, completes);
  });

  testWidgets('set custom userAgent', (WidgetTester tester) async {
    final pageFinished = Completer<void>();

    final controller = WebViewController();
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setNavigationDelegate(
      NavigationDelegate(onPageFinished: (_) => pageFinished.complete()),
    );
    await controller.setUserAgent('Custom_User_Agent1');
    await controller.loadRequest(Uri.parse('about:blank'));

    await tester.pumpWidget(WebViewWidget(controller: controller));

    await pageFinished.future;

    final String? customUserAgent = await controller.getUserAgent();
    expect(customUserAgent, 'Custom_User_Agent1');
  });

  group(
    'Video playback policy',
    () {
      testWidgets('Auto media playback', (WidgetTester tester) async {
        final String videoTestBase64 = await getTestVideoBase64();
        var pageLoaded = Completer<void>();

        late PlatformWebViewControllerCreationParams params;
        if (defaultTargetPlatform == TargetPlatform.iOS) {
          params = WebKitWebViewControllerCreationParams(
            mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
          );
        } else {
          params = const PlatformWebViewControllerCreationParams();
        }

        var controller = WebViewController.fromPlatformCreationParams(params);
        await controller.setJavaScriptMode(JavaScriptMode.unrestricted);

        await controller.setNavigationDelegate(
          NavigationDelegate(onPageFinished: (_) => pageLoaded.complete()),
        );

        if (controller.platform is AndroidWebViewController) {
          await (controller.platform as AndroidWebViewController)
              .setMediaPlaybackRequiresUserGesture(false);
        } else if (controller.platform is LinuxWebViewController) {
          await (controller.platform as LinuxWebViewController)
              .setMediaPlaybackRequiresUserGesture(false);
        }

        await controller.loadRequest(
          Uri.parse('data:text/html;charset=utf-8;base64,$videoTestBase64'),
        );

        await tester.pumpWidget(WebViewWidget(controller: controller));

        await tester.pumpAndSettle();

        await pageLoaded.future;
        await _waitForCondition(
          () async =>
              await controller.runJavaScriptReturningResult('isPaused();') ==
              false,
          reason: 'Media playback did not start after disabling the gesture.',
        );

        var isPaused =
            await controller.runJavaScriptReturningResult('isPaused();')
                as bool;
        expect(isPaused, false);

        pageLoaded = Completer<void>();
        controller = WebViewController();
        await controller.setJavaScriptMode(JavaScriptMode.unrestricted);

        await controller.setNavigationDelegate(
          NavigationDelegate(onPageFinished: (_) => pageLoaded.complete()),
        );

        await controller.loadRequest(
          Uri.parse('data:text/html;charset=utf-8;base64,$videoTestBase64'),
        );

        await tester.pumpWidget(WebViewWidget(controller: controller));

        await tester.pumpAndSettle();

        await pageLoaded.future;

        isPaused =
            await controller.runJavaScriptReturningResult('isPaused();')
                as bool;
        expect(isPaused, true);
      });

      testWidgets('Video plays inline', (WidgetTester tester) async {
        final String videoTestBase64 = await getTestVideoBase64();
        final pageLoaded = Completer<void>();
        final videoPlaying = Completer<void>();

        late PlatformWebViewControllerCreationParams params;
        if (defaultTargetPlatform == TargetPlatform.iOS) {
          params = WebKitWebViewControllerCreationParams(
            mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
            allowsInlineMediaPlayback: true,
          );
        } else {
          params = const PlatformWebViewControllerCreationParams();
        }
        final controller = WebViewController.fromPlatformCreationParams(params);
        await controller.setJavaScriptMode(JavaScriptMode.unrestricted);

        await controller.setNavigationDelegate(
          NavigationDelegate(onPageFinished: (_) => pageLoaded.complete()),
        );

        await controller.addJavaScriptChannel(
          'VideoTestTime',
          onMessageReceived: (JavaScriptMessage message) {
            final double currentTime = double.parse(message.message);
            // Let it play for at least 1 second to make sure the related video's properties are set.
            if (currentTime > 1 && !videoPlaying.isCompleted) {
              videoPlaying.complete(null);
            }
          },
        );

        if (controller.platform is AndroidWebViewController) {
          await (controller.platform as AndroidWebViewController)
              .setMediaPlaybackRequiresUserGesture(false);
        } else if (controller.platform is LinuxWebViewController) {
          await (controller.platform as LinuxWebViewController)
              .setMediaPlaybackRequiresUserGesture(false);
        }

        await controller.loadRequest(
          Uri.parse('data:text/html;charset=utf-8;base64,$videoTestBase64'),
        );

        await tester.pumpWidget(WebViewWidget(controller: controller));
        await tester.pumpAndSettle();

        await pageLoaded.future;

        // Makes sure we get the correct event that indicates the video is actually playing.
        await videoPlaying.future;

        final fullScreen =
            await controller.runJavaScriptReturningResult('isFullScreen();')
                as bool;
        expect(fullScreen, false);
      });
    },
    // TODO(bparrishMines): Stop skipping once https://github.com/flutter/flutter/issues/148487 is resolved
    skip: true,
  );

  group(
    'Audio playback policy',
    () {
      late String audioTestBase64;
      setUpAll(() async {
        final ByteData audioData = await rootBundle.load(
          'assets/sample_audio.ogg',
        );
        final String base64AudioData = base64Encode(
          Uint8List.view(audioData.buffer),
        );
        final audioTest =
            '''
        <!DOCTYPE html><html>
        <head><title>Audio auto play</title>
          <script type="text/javascript">
            function play() {
              var audio = document.getElementById("audio");
              audio.play();
            }
            function isPaused() {
              var audio = document.getElementById("audio");
              return audio.paused;
            }
          </script>
        </head>
        <body onload="play();">
        <audio controls id="audio">
          <source src="data:audio/ogg;charset=utf-8;base64,$base64AudioData">
        </audio>
        </body>
        </html>
      ''';
        audioTestBase64 = base64Encode(const Utf8Encoder().convert(audioTest));
      });

      testWidgets('Auto media playback', (WidgetTester tester) async {
        var pageLoaded = Completer<void>();

        late PlatformWebViewControllerCreationParams params;
        if (defaultTargetPlatform == TargetPlatform.iOS) {
          params = WebKitWebViewControllerCreationParams(
            mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
          );
        } else {
          params = const PlatformWebViewControllerCreationParams();
        }

        var controller = WebViewController.fromPlatformCreationParams(params);
        await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
        await controller.setNavigationDelegate(
          NavigationDelegate(onPageFinished: (_) => pageLoaded.complete()),
        );

        if (controller.platform is AndroidWebViewController) {
          await (controller.platform as AndroidWebViewController)
              .setMediaPlaybackRequiresUserGesture(false);
        } else if (controller.platform is LinuxWebViewController) {
          await (controller.platform as LinuxWebViewController)
              .setMediaPlaybackRequiresUserGesture(false);
        }

        await controller.loadRequest(
          Uri.parse('data:text/html;charset=utf-8;base64,$audioTestBase64'),
        );

        await tester.pumpWidget(WebViewWidget(controller: controller));
        await tester.pumpAndSettle();

        await pageLoaded.future;
        await _waitForCondition(
          () async =>
              await controller.runJavaScriptReturningResult('isPaused();') ==
              false,
          reason: 'Audio playback did not start after disabling the gesture.',
        );

        var isPaused =
            await controller.runJavaScriptReturningResult('isPaused();')
                as bool;
        expect(isPaused, false);

        pageLoaded = Completer<void>();
        controller = WebViewController();
        await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
        await controller.setNavigationDelegate(
          NavigationDelegate(onPageFinished: (_) => pageLoaded.complete()),
        );
        if (controller.platform is LinuxWebViewController) {
          await (controller.platform as LinuxWebViewController)
              .setMediaPlaybackRequiresUserGesture(true);
        }

        await controller.loadRequest(
          Uri.parse('data:text/html;charset=utf-8;base64,$audioTestBase64'),
        );

        await tester.pumpWidget(WebViewWidget(controller: controller));

        await tester.pumpAndSettle();
        await pageLoaded.future;

        isPaused =
            await controller.runJavaScriptReturningResult('isPaused();')
                as bool;
        expect(isPaused, true);
      });
    },
    // OGG playback is not supported on macOS. WebView2 does not expose the
    // per-controller user-gesture setting exercised by this test.
    skip: Platform.isMacOS || Platform.isWindows,
  );

  testWidgets('getTitle', (WidgetTester tester) async {
    const getTitleTest = '''
        <!DOCTYPE html><html>
        <head><title>Some title</title>
        </head>
        <body>
        </body>
        </html>
      ''';
    final String getTitleTestBase64 = base64Encode(
      const Utf8Encoder().convert(getTitleTest),
    );
    final pageLoaded = Completer<void>();

    final controller = WebViewController();
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setNavigationDelegate(
      NavigationDelegate(onPageFinished: (_) => pageLoaded.complete()),
    );
    await controller.loadRequest(
      Uri.parse('data:text/html;charset=utf-8;base64,$getTitleTestBase64'),
    );

    await tester.pumpWidget(WebViewWidget(controller: controller));

    await pageLoaded.future;

    // On at least iOS, it does not appear to be guaranteed that the native
    // code has the title when the page load completes. Execute some JavaScript
    // before checking the title to ensure that the page has been fully parsed
    // and processed.
    await controller.runJavaScript('1;');

    final String? title = await controller.getTitle();
    expect(title, 'Some title');
  });

  group(
    'Programmatic Scroll',
    () {
      testWidgets('setAndGetScrollPosition', (WidgetTester tester) async {
        const scrollTestPage = '''
        <!DOCTYPE html>
        <html>
          <head>
            <style>
              body {
                height: 100%;
                width: 100%;
              }
              #container{
                width:5000px;
                height:5000px;
            }
            </style>
          </head>
          <body>
            <div id="container"/>
          </body>
        </html>
      ''';

        final String scrollTestPageBase64 = base64Encode(
          const Utf8Encoder().convert(scrollTestPage),
        );

        final pageLoaded = Completer<void>();
        final controller = WebViewController();
        ScrollPositionChange? recordedPosition;
        await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
        await controller.setNavigationDelegate(
          NavigationDelegate(
            onPageFinished: (_) {
              if (!pageLoaded.isCompleted) pageLoaded.complete();
            },
          ),
        );
        await controller.setOnScrollPositionChange((
          ScrollPositionChange contentOffsetChange,
        ) {
          recordedPosition = contentOffsetChange;
        });

        await controller.loadRequest(
          Uri.parse(
            'data:text/html;charset=utf-8;base64,$scrollTestPageBase64',
          ),
        );

        await tester.pumpWidget(WebViewWidget(controller: controller));

        await pageLoaded.future;

        await tester.pumpAndSettle(const Duration(seconds: 3));

        Offset scrollPos = await controller.getScrollPosition();

        // Check scrollTo()
        const xScroll = 123;
        const yScroll = 321;
        // Get the initial position; this ensures that scrollTo is actually
        // changing something, but also gives the native view's scroll position
        // time to settle.
        expect(scrollPos.dx, isNot(xScroll));
        expect(scrollPos.dy, isNot(yScroll));
        expect(recordedPosition?.x, isNot(xScroll));
        expect(recordedPosition?.y, isNot(yScroll));

        await controller.scrollTo(xScroll, yScroll);
        scrollPos = await controller.getScrollPosition();
        expect(scrollPos.dx, closeTo(xScroll, 1));
        expect(scrollPos.dy, closeTo(yScroll, 1));
        await _waitForCondition(
          () =>
              _isWithinOnePixel(recordedPosition?.x, xScroll) &&
              _isWithinOnePixel(recordedPosition?.y, yScroll),
          reason: 'The scrollTo callback did not report the final position.',
        );
        expect(recordedPosition?.x, closeTo(xScroll, 1));
        expect(recordedPosition?.y, closeTo(yScroll, 1));

        // Check scrollBy() (on top of scrollTo())
        await controller.scrollBy(xScroll, yScroll);
        scrollPos = await controller.getScrollPosition();
        expect(scrollPos.dx, closeTo(xScroll * 2, 1));
        expect(scrollPos.dy, closeTo(yScroll * 2, 1));
        await _waitForCondition(
          () =>
              _isWithinOnePixel(recordedPosition?.x, xScroll * 2) &&
              _isWithinOnePixel(recordedPosition?.y, yScroll * 2),
          reason: 'The scrollBy callback did not report the final position.',
        );
        expect(recordedPosition?.x, closeTo(xScroll * 2, 1));
        expect(recordedPosition?.y, closeTo(yScroll * 2, 1));

        if (Platform.isWindows || Platform.isLinux) {
          for (final closeDocument in <bool>[false, true]) {
            await controller.runJavaScript('''
              (function() {
                const root = document.documentElement;
                document.open();
                document.appendChild(root);
                ${closeDocument ? 'document.close();' : ''}
              })();
            ''');
            recordedPosition = null;
            final targetX = closeDocument ? 150 : 250;
            final targetY = closeDocument ? 200 : 300;
            await controller.scrollTo(targetX, targetY);
            await _waitForCondition(
              () =>
                  _isWithinOnePixel(recordedPosition?.x, targetX) &&
                  _isWithinOnePixel(recordedPosition?.y, targetY),
              reason: 'Scroll callbacks did not recover after document.open().',
            );
            final position = await controller.getScrollPosition();
            expect(position.dx, closeTo(targetX, 1));
            expect(position.dy, closeTo(targetY, 1));
          }
        }
      });
    },
    // Scroll position is currently not implemented for macOS.
    // Flakes on iOS: https://github.com/flutter/flutter/issues/154826
    skip: Platform.isMacOS || Platform.isIOS,
  );

  group('NavigationDelegate', () {
    const blankPage = '<!DOCTYPE html><head></head><body></body></html>';
    final blankPageEncoded =
        'data:text/html;charset=utf-8;base64,'
        '${base64Encode(const Utf8Encoder().convert(blankPage))}';

    testWidgets('can allow requests', (WidgetTester tester) async {
      var pageLoaded = Completer<void>();

      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) => pageLoaded.complete(),
          onNavigationRequest: (NavigationRequest navigationRequest) {
            return navigationRequest.url.contains('youtube.com')
                ? NavigationDecision.prevent
                : NavigationDecision.navigate;
          },
        ),
      );

      await tester.pumpWidget(WebViewWidget(controller: controller));

      await controller.loadRequest(Uri.parse(blankPageEncoded));

      await pageLoaded.future; // Wait for initial page load.

      pageLoaded = Completer<void>();
      await controller.runJavaScript('location.href = "$secondaryUrl"');
      await pageLoaded.future; // Wait for the next page load.

      final String? currentUrl = await controller.currentUrl();
      expect(currentUrl, secondaryUrl);
    });

    testWidgets('onWebResourceError', (WidgetTester tester) async {
      final errorCompleter = Completer<WebResourceError>();

      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onWebResourceError: (WebResourceError error) {
            errorCompleter.complete(error);
          },
        ),
      );
      await controller.loadRequest(Uri.parse('https://www.notawebsite..com'));

      await tester.pumpWidget(WebViewWidget(controller: controller));

      final WebResourceError error = await errorCompleter.future;
      expect(error, isNotNull);
    });

    testWidgets('onWebResourceError is not called with valid url', (
      WidgetTester tester,
    ) async {
      final errorCompleter = Completer<WebResourceError>();
      final pageFinishCompleter = Completer<void>();

      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) => pageFinishCompleter.complete(),
          onWebResourceError: (WebResourceError error) {
            errorCompleter.complete(error);
          },
        ),
      );
      await controller.loadRequest(
        Uri.parse('data:text/html;charset=utf-8;base64,PCFET0NUWVBFIGh0bWw+'),
      );

      await tester.pumpWidget(WebViewWidget(controller: controller));

      expect(errorCompleter.future, doesNotComplete);
      await pageFinishCompleter.future;
    });

    testWidgets('can block requests', (WidgetTester tester) async {
      var pageLoaded = Completer<void>();

      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) => pageLoaded.complete(),
          onNavigationRequest: (NavigationRequest navigationRequest) {
            return navigationRequest.url.contains('youtube.com')
                ? NavigationDecision.prevent
                : NavigationDecision.navigate;
          },
        ),
      );

      await tester.pumpWidget(WebViewWidget(controller: controller));

      await controller.loadRequest(Uri.parse(blankPageEncoded));

      await pageLoaded.future; // Wait for initial page load.

      pageLoaded = Completer<void>();
      await controller.runJavaScript(
        'location.href = "https://www.youtube.com/"',
      );

      // There should never be any second page load, since our new URL is
      // blocked. Still wait for a potential page change for some time in order
      // to give the test a chance to fail.
      await pageLoaded.future.timeout(
        const Duration(milliseconds: 500),
        onTimeout: () => '',
      );
      final String? currentUrl = await controller.currentUrl();
      expect(currentUrl, isNot(contains('youtube.com')));
    });

    testWidgets('onHttpError', (WidgetTester tester) async {
      final errorCompleter = Completer<HttpResponseError>();

      final controller = WebViewController();
      unawaited(controller.setJavaScriptMode(JavaScriptMode.unrestricted));

      final delegate = NavigationDelegate(
        onHttpError: (HttpResponseError error) {
          errorCompleter.complete(error);
        },
      );
      unawaited(controller.setNavigationDelegate(delegate));

      unawaited(controller.loadRequest(Uri.parse('$prefixUrl/favicon.ico')));

      await tester.pumpWidget(WebViewWidget(controller: controller));

      final HttpResponseError error = await errorCompleter.future;

      expect(error, isNotNull);
      expect(error.response?.statusCode, 404);
    });

    testWidgets('onHttpError is not called when no HTTP error is received', (
      WidgetTester tester,
    ) async {
      const testPage = '''
        <!DOCTYPE html><html>
        </head>
        <body>
        </body>
        </html>
      ''';

      final errorCompleter = Completer<HttpResponseError>();
      final pageFinishCompleter = Completer<void>();

      final controller = WebViewController();
      unawaited(controller.setJavaScriptMode(JavaScriptMode.unrestricted));

      final delegate = NavigationDelegate(
        onPageFinished: pageFinishCompleter.complete,
        onHttpError: (HttpResponseError error) {
          errorCompleter.complete(error);
        },
      );
      unawaited(controller.setNavigationDelegate(delegate));

      unawaited(controller.loadHtmlString(testPage));

      await tester.pumpWidget(WebViewWidget(controller: controller));

      expect(errorCompleter.future, doesNotComplete);
      await pageFinishCompleter.future;
    });

    testWidgets('supports asynchronous decisions', (WidgetTester tester) async {
      var pageLoaded = Completer<void>();

      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) => pageLoaded.complete(),
          onNavigationRequest: (NavigationRequest navigationRequest) async {
            NavigationDecision decision = NavigationDecision.prevent;
            decision = await Future<NavigationDecision>.delayed(
              const Duration(milliseconds: 10),
              () => NavigationDecision.navigate,
            );
            return decision;
          },
        ),
      );

      await tester.pumpWidget(WebViewWidget(controller: controller));

      await controller.loadRequest(Uri.parse(blankPageEncoded));

      await pageLoaded.future; // Wait for initial page load.

      pageLoaded = Completer<void>();
      await controller.runJavaScript('location.href = "$secondaryUrl"');
      await pageLoaded.future; // Wait for second page to load.

      final String? currentUrl = await controller.currentUrl();
      expect(currentUrl, secondaryUrl);
    });

    testWidgets('can receive url changes', (WidgetTester tester) async {
      final pageLoaded = Completer<void>();

      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(onPageFinished: (_) => pageLoaded.complete()),
      );
      await controller.loadRequest(Uri.parse(blankPageEncoded));

      await tester.pumpWidget(WebViewWidget(controller: controller));

      await pageLoaded.future;

      final urlChangeCompleter = Completer<String>();
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onUrlChange: (UrlChange change) {
            if (change.url == primaryUrl && !urlChangeCompleter.isCompleted) {
              urlChangeCompleter.complete(change.url);
            }
          },
        ),
      );

      await controller.runJavaScript('location.href = "$primaryUrl"');

      await expectLater(urlChangeCompleter.future, completion(primaryUrl));
    });

    testWidgets('can receive updates to history state', (
      WidgetTester tester,
    ) async {
      final pageLoaded = Completer<void>();

      final navigationDelegate = NavigationDelegate(
        onPageFinished: (_) => pageLoaded.complete(),
      );

      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(navigationDelegate);
      await controller.loadRequest(Uri.parse(primaryUrl));

      await tester.pumpWidget(WebViewWidget(controller: controller));

      await pageLoaded.future;

      final urlChangeCompleter = Completer<String>();
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onUrlChange: (UrlChange change) {
            if (change.url == secondaryUrl && !urlChangeCompleter.isCompleted) {
              urlChangeCompleter.complete(change.url);
            }
          },
        ),
      );

      await controller.runJavaScript(
        'window.history.pushState({}, "", "secondary.txt");',
      );

      await expectLater(urlChangeCompleter.future, completion(secondaryUrl));
    });

    testWidgets('can receive HTTP basic auth requests', (
      WidgetTester tester,
    ) async {
      final authRequested = Completer<void>();
      final controller = WebViewController();

      await controller.setNavigationDelegate(
        NavigationDelegate(
          onHttpAuthRequest: (HttpAuthRequest request) =>
              authRequested.complete(),
        ),
      );

      await tester.pumpWidget(WebViewWidget(controller: controller));

      await controller.loadRequest(Uri.parse(basicAuthUrl));

      await expectLater(authRequested.future, completes);
    });

    testWidgets('can authenticate to HTTP basic auth requests', (
      WidgetTester tester,
    ) async {
      final controller = WebViewController();
      final pageFinished = Completer<void>();

      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onHttpAuthRequest: (HttpAuthRequest request) => request.onProceed(
            const WebViewCredential(user: 'user', password: 'password'),
          ),
          onPageFinished: (_) {
            if (!pageFinished.isCompleted) {
              pageFinished.complete();
            }
          },
        ),
      );

      await tester.pumpWidget(WebViewWidget(controller: controller));

      await controller.loadRequest(Uri.parse(basicAuthUrl));

      await expectLater(pageFinished.future, completes);
      await _waitForCondition(() async {
        try {
          return await controller.runJavaScriptReturningResult(
                'document.body !== null && '
                'document.body.innerText.includes("Authorized")',
              ) ==
              true;
        } on PlatformException {
          return false;
        }
      }, reason: 'The authenticated page did not finish loading.');
    });
  });

  testWidgets('target _blank opens in same window', (
    WidgetTester tester,
  ) async {
    final pageLoaded = Completer<void>();

    final controller = WebViewController();
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    if (controller.platform is LinuxWebViewController) {
      await (controller.platform as LinuxWebViewController)
          .setJavaScriptCanOpenWindowsAutomatically(true);
    }
    await controller.setNavigationDelegate(
      NavigationDelegate(onPageFinished: (_) => pageLoaded.complete()),
    );

    await tester.pumpWidget(WebViewWidget(controller: controller));

    await controller.runJavaScript('window.open("$primaryUrl", "_blank")');
    await pageLoaded.future;
    final String? currentUrl = await controller.currentUrl();
    expect(currentUrl, primaryUrl);
  });

  testWidgets('can open new window and go back', (WidgetTester tester) async {
    final pageLoads = StreamController<String>.broadcast();
    addTearDown(pageLoads.close);

    final controller = WebViewController();
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    if (controller.platform is LinuxWebViewController) {
      await (controller.platform as LinuxWebViewController)
          .setJavaScriptCanOpenWindowsAutomatically(true);
    }
    await controller.setNavigationDelegate(
      NavigationDelegate(onPageFinished: pageLoads.add),
    );
    final primaryLoaded = pageLoads.stream.firstWhere(
      (String url) => url == primaryUrl,
    );
    await controller.loadRequest(Uri.parse(primaryUrl));

    await tester.pumpWidget(WebViewWidget(controller: controller));

    await primaryLoaded;
    await expectLater(controller.currentUrl(), completion(primaryUrl));

    final secondaryLoaded = pageLoads.stream.firstWhere(
      (String url) => url == secondaryUrl,
    );
    await controller.runJavaScript('window.open("$secondaryUrl")');
    await secondaryLoaded;
    await expectLater(controller.currentUrl(), completion(secondaryUrl));

    await expectLater(controller.canGoBack(), completion(true));
    final primaryReloaded = pageLoads.stream.firstWhere(
      (String url) => url == primaryUrl,
    );
    await controller.goBack();
    await primaryReloaded;
    await expectLater(controller.currentUrl(), completion(primaryUrl));
  });

  testWidgets('clearLocalStorage', (WidgetTester tester) async {
    var pageLoadCompleter = Completer<void>();

    final controller = WebViewController();
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setNavigationDelegate(
      NavigationDelegate(onPageFinished: (_) => pageLoadCompleter.complete()),
    );
    await controller.loadRequest(Uri.parse(primaryUrl));

    await tester.pumpWidget(WebViewWidget(controller: controller));

    await pageLoadCompleter.future;
    pageLoadCompleter = Completer<void>();

    await controller.runJavaScript('localStorage.setItem("myCat", "Tom");');
    final myCatItem =
        await controller.runJavaScriptReturningResult(
              'localStorage.getItem("myCat");',
            )
            as String;
    expect(myCatItem, _webViewString('Tom'));

    await controller.clearLocalStorage();

    // Reload page to have changes take effect.
    await controller.reload();
    await pageLoadCompleter.future;

    String? nullItem;
    try {
      nullItem =
          await controller.runJavaScriptReturningResult(
                'localStorage.getItem("myCat");',
              )
              as String;
    } on ArgumentError catch (exception) {
      if (_usesDecodedJavaScriptResults() &&
          exception.message.toString().toLowerCase().contains('null')) {
        nullItem = '<null>';
      } else {
        rethrow;
      }
    }
    expect(nullItem, _webViewNull());
  });
}

// JavaScript `null` evaluate to different string values per platform.
// This utility method returns the string boolean value of the current platform.
String _webViewNull() {
  if (_usesDecodedJavaScriptResults()) {
    return '<null>';
  }
  return 'null';
}

// JavaScript String evaluates to different strings depending on the platform.
// This utility method returns the string boolean value of the current platform.
String _webViewString(String value) {
  if (_usesDecodedJavaScriptResults()) {
    return value;
  }
  return '"$value"';
}

bool _usesDecodedJavaScriptResults() {
  return _isWKWebView() ||
      defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.windows;
}

bool _isWKWebView() {
  return defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;
}

const Duration _windowsProcessProbeTimeout = Duration(seconds: 30);
const Duration _windowsProcessTerminationTimeout = Duration(seconds: 2);
const Duration _windowsProcessPollInterval = Duration(milliseconds: 500);
const int _windowsProcessProbeAttempts = 2;

/// Runs [script] with a shared timeout and terminates stalled attempts.
Future<ProcessResult> _runWindowsProcessProbe(
  String script, {
  Duration timeout = _windowsProcessProbeTimeout,
}) async {
  final Stopwatch stopwatch = Stopwatch()..start();
  TimeoutException? lastTimeout;

  for (var attempt = 0; attempt < _windowsProcessProbeAttempts; attempt++) {
    final Duration remaining = timeout - stopwatch.elapsed;
    final int remainingAttempts = _windowsProcessProbeAttempts - attempt;
    if (remaining <= Duration.zero) {
      break;
    }
    final Duration attemptTimeout = Duration(
      microseconds: remaining.inMicroseconds ~/ remainingAttempts,
    );
    try {
      return await _runWindowsProcessProbeAttempt(script, attemptTimeout);
    } on TimeoutException catch (error) {
      lastTimeout = error;
    }
  }

  throw TestFailure(
    'Windows process inspection did not complete after '
    '$_windowsProcessProbeAttempts attempts within '
    '${timeout.inSeconds} seconds. Last error: $lastTimeout',
  );
}

Future<ProcessResult> _runWindowsProcessProbeAttempt(
  String script,
  Duration timeout,
) async {
  final Process process = await Process.start('powershell.exe', <String>[
    '-NoProfile',
    '-NonInteractive',
    '-Command',
    script,
  ]);
  final Future<String> stdout = systemEncoding.decodeStream(process.stdout);
  final Future<String> stderr = systemEncoding.decodeStream(process.stderr);

  late final int exitCode;
  try {
    exitCode = await process.exitCode.timeout(timeout);
  } on TimeoutException {
    process.kill();
    try {
      await process.exitCode.timeout(_windowsProcessTerminationTimeout);
    } on TimeoutException {
      throw TestFailure(
        'Timed-out Windows process probe ${process.pid} could not be '
        'terminated.',
      );
    }
    await Future.wait(<Future<String>>[stdout, stderr]);
    throw TimeoutException('Windows process inspection timed out.', timeout);
  }

  return ProcessResult(process.pid, exitCode, await stdout, await stderr);
}

Future<int> _countWindowsRendererProcesses({
  Duration timeout = _windowsProcessProbeTimeout,
}) async {
  final String script =
      r'''
$rootProcessId = __ROOT_PROCESS_ID__
$processes = @(Get-CimInstance Win32_Process)
$descendantIds = [System.Collections.Generic.HashSet[uint32]]::new()
$pendingIds = [System.Collections.Generic.Queue[uint32]]::new()
$pendingIds.Enqueue([uint32]$rootProcessId)
while ($pendingIds.Count -gt 0) {
  $parentId = $pendingIds.Dequeue()
  foreach ($process in $processes) {
    if ($process.ParentProcessId -eq $parentId -and
        $descendantIds.Add([uint32]$process.ProcessId)) {
      $pendingIds.Enqueue([uint32]$process.ProcessId)
    }
  }
}
@($processes | Where-Object {
  $descendantIds.Contains([uint32]$_.ProcessId) -and
  $_.Name -ieq 'msedgewebview2.exe' -and
  $_.CommandLine -match '--type=renderer'
}).Count
'''
          .replaceFirst('__ROOT_PROCESS_ID__', '$pid');
  final ProcessResult result = await _runWindowsProcessProbe(
    script,
    timeout: timeout,
  );
  if (result.exitCode != 0) {
    throw TestFailure(
      'Failed to inspect Windows WebView2 renderer processes: '
      '${result.stderr}',
    );
  }
  final int? count = int.tryParse('${result.stdout}'.trim());
  if (count == null) {
    throw TestFailure('Unexpected renderer process count: ${result.stdout}');
  }
  return count;
}

Future<int> _waitForWindowsRendererProcessCount(
  bool Function(int count) condition, {
  required String reason,
  Duration timeout = _windowsProcessProbeTimeout,
}) async {
  final Stopwatch stopwatch = Stopwatch()..start();
  int? lastCount;

  while (stopwatch.elapsed < timeout) {
    final Duration remaining = timeout - stopwatch.elapsed;
    lastCount = await _countWindowsRendererProcesses(timeout: remaining);
    if (condition(lastCount)) {
      return lastCount;
    }

    final Duration delayBudget = timeout - stopwatch.elapsed;
    if (delayBudget <= Duration.zero) {
      break;
    }
    await Future<void>.delayed(
      delayBudget < _windowsProcessPollInterval
          ? delayBudget
          : _windowsProcessPollInterval,
    );
  }

  throw TestFailure(
    '$reason Last observed renderer process count: $lastCount.',
  );
}

Future<void> _waitForCondition(
  FutureOr<bool> Function() condition, {
  required String reason,
  Duration timeout = const Duration(seconds: 10),
}) async {
  final stopwatch = Stopwatch()..start();
  while (stopwatch.elapsed < timeout) {
    if (await condition()) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  fail(reason);
}

bool _isWithinOnePixel(double? value, num expected) {
  return value != null && (value - expected).abs() <= 1;
}

class ResizableWebView extends StatefulWidget {
  const ResizableWebView({
    super.key,
    required this.onResize,
    required this.onPageFinished,
  });

  final VoidCallback onResize;
  final VoidCallback onPageFinished;

  @override
  State<StatefulWidget> createState() => ResizableWebViewState();
}

class ResizableWebViewState extends State<ResizableWebView> {
  late final WebViewController controller = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setNavigationDelegate(
      NavigationDelegate(onPageFinished: (_) => widget.onPageFinished()),
    )
    ..addJavaScriptChannel(
      'Resize',
      onMessageReceived: (_) {
        widget.onResize();
      },
    )
    ..loadRequest(
      Uri.parse(
        'data:text/html;charset=utf-8;base64,${base64Encode(const Utf8Encoder().convert(resizePage))}',
      ),
    );

  double webViewWidth = 200;
  double webViewHeight = 200;

  static const String resizePage = '''
        <!DOCTYPE html><html>
        <head><title>Resize test</title>
          <script type="text/javascript">
            function onResize() {
              Resize.postMessage("resize");
            }
            function onLoad() {
              window.onresize = onResize;
            }
          </script>
        </head>
        <body onload="onLoad();" bgColor="blue">
        </body>
        </html>
      ''';

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        children: <Widget>[
          SizedBox(
            width: webViewWidth,
            height: webViewHeight,
            child: WebViewWidget(controller: controller),
          ),
          TextButton(
            key: const Key('resizeButton'),
            onPressed: () {
              setState(() {
                webViewWidth += 100.0;
                webViewHeight += 100.0;
              });
            },
            child: const Text('ResizeButton'),
          ),
        ],
      ),
    );
  }
}

Future<String> getTestVideoBase64() async {
  final ByteData videoData = await rootBundle.load('assets/sample_video.mp4');
  final String base64VideoData = base64Encode(Uint8List.view(videoData.buffer));
  final videoTest =
      '''
        <!DOCTYPE html><html>
        <head><title>Video auto play</title>
          <script type="text/javascript">
            function play() {
              var video = document.getElementById("video");
              video.play();
              video.addEventListener('timeupdate', videoTimeUpdateHandler, false);
            }
            function videoTimeUpdateHandler(e) {
              var video = document.getElementById("video");
              VideoTestTime.postMessage(video.currentTime);
            }
            function isPaused() {
              var video = document.getElementById("video");
              return video.paused;
            }
            function isFullScreen() {
              var video = document.getElementById("video");
              return video.webkitDisplayingFullscreen;
            }
          </script>
        </head>
        <body onload="play();">
        <video controls playsinline autoplay id="video">
          <source src="data:video/mp4;charset=utf-8;base64,$base64VideoData">
        </video>
        </body>
        </html>
      ''';
  return base64Encode(const Utf8Encoder().convert(videoTest));
}

class _X11Window {
  const _X11Window({
    required this.id,
    required this.width,
    required this.height,
  });

  final String id;
  final int width;
  final int height;
}

Future<bool> _hasExecutable(String executable) async {
  try {
    final ProcessResult result = await Process.run(executable, <String>[
      'version',
    ]);
    return result.exitCode == 0;
  } on ProcessException {
    return false;
  }
}

Future<ProcessResult> _runXdotool(List<String> arguments) async {
  final Process process = await Process.start('xdotool', arguments);
  final Future<String> stdout = utf8.decoder.bind(process.stdout).join();
  final Future<String> stderr = utf8.decoder.bind(process.stderr).join();
  late final int exitCode;
  try {
    exitCode = await process.exitCode.timeout(const Duration(seconds: 10));
  } on TimeoutException {
    process.kill();
    throw TestFailure('xdotool ${arguments.join(' ')} timed out.');
  }
  final String output = await stdout;
  final String error = await stderr;
  if (exitCode != 0) {
    throw TestFailure(
      'xdotool ${arguments.join(' ')} failed with exit code '
      '$exitCode: $error',
    );
  }
  return ProcessResult(process.pid, exitCode, output, error);
}

Future<void> _moveX11Pointer(
  _X11Window window, {
  required int x,
  required int y,
}) async {
  await _runXdotool(<String>[
    'mousemove',
    '--window',
    window.id,
    '${x - 1}',
    '$y',
    'mousemove',
    '--sync',
    '--window',
    window.id,
    '$x',
    '$y',
  ]);
}

Future<_X11Window> _findCurrentX11Window() async {
  final ProcessResult searchResult = await _runXdotool(<String>[
    'search',
    '--onlyvisible',
    '--pid',
    '$pid',
  ]);
  final List<String> ids = '${searchResult.stdout}'
      .split(RegExp(r'\s+'))
      .where((String value) => value.isNotEmpty)
      .toList();
  if (ids.isEmpty) {
    throw TestFailure('No visible X11 window was found for process $pid.');
  }

  _X11Window? largestWindow;
  for (final String id in ids) {
    final ProcessResult geometryResult = await _runXdotool(<String>[
      'getwindowgeometry',
      '--shell',
      id,
    ]);
    final Map<String, int> geometry = <String, int>{};
    for (final String line in '${geometryResult.stdout}'.split('\n')) {
      final int separator = line.indexOf('=');
      if (separator <= 0) {
        continue;
      }
      final int? value = int.tryParse(line.substring(separator + 1));
      if (value != null) {
        geometry[line.substring(0, separator)] = value;
      }
    }
    final int width = geometry['WIDTH'] ?? 0;
    final int height = geometry['HEIGHT'] ?? 0;
    if (width <= 0 || height <= 0) {
      continue;
    }
    final _X11Window candidate = _X11Window(
      id: id,
      width: width,
      height: height,
    );
    if (largestWindow == null ||
        width * height > largestWindow.width * largestWindow.height) {
      largestWindow = candidate;
    }
  }
  return largestWindow ??
      (throw TestFailure('No usable X11 window geometry was found.'));
}

Future<void> _waitForJavaScriptResult(
  WebViewController controller,
  String expression,
  Object expected,
) {
  return _waitForJavaScriptPredicate(
    controller,
    expression,
    (Object value) => value == expected,
  );
}

Future<void> _waitForJavaScriptPredicate(
  WebViewController controller,
  String expression,
  bool Function(Object value) predicate,
) async {
  final Stopwatch stopwatch = Stopwatch()..start();
  while (stopwatch.elapsed < const Duration(seconds: 5)) {
    final Object value = await controller.runJavaScriptReturningResult(
      expression,
    );
    if (predicate(value)) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  throw TestFailure('JavaScript result did not satisfy: $expression');
}
