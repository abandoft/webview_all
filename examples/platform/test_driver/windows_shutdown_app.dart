import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:webview_all/webview_all.dart';

Future<void> main() async {
  final ready = File(Platform.environment['WEBVIEW_ALL_SHUTDOWN_READY']!);
  try {
    final scenario = Platform.environment['WEBVIEW_ALL_SHUTDOWN_SCENARIO']!;
    WidgetsFlutterBinding.ensureInitialized();
    final session = await WebViewSession.create(
      mode: WebViewSessionMode.shared,
      customSchemes: [if (scenario == 'custom-scheme') 'shutdown-test'],
    );
    if (session == null) throw StateError('Could not create a shared WebView.');

    final controller = session.controller;
    runApp(
      Directionality(
        textDirection: TextDirection.ltr,
        child: WebViewWidget(controller: controller),
      ),
    );
    await WidgetsBinding.instance.endOfFrame;

    final loaded = Completer<void>();
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.addJavaScriptChannel(
      'ShutdownTest',
      onMessageReceived: (message) {
        if (message.message == 'ready' && !loaded.isCompleted) {
          loaded.complete();
        }
      },
    );
    await controller.loadHtmlString(
      '''<body onload="ShutdownTest.postMessage('ready')">Ready</body>''',
    );
    await loaded.future.timeout(const Duration(seconds: 30));
    await _prepareForClose(controller, scenario);
    // The driver closes the native window while this WebView is still mounted.
    ready.createSync();
  } catch (error, stack) {
    File('${ready.path}.error').writeAsStringSync('$error\n$stack');
    exit(1);
  }
}

Future<void> _prepareForClose(
  WebViewController controller,
  String scenario,
) async {
  switch (scenario) {
    case 'plain':
      return;
    case 'resource':
      final requested = Completer<void>();
      final response = Completer<WebViewResourceResponse?>();
      await controller.setResourceDelegate(
        WebViewResourceDelegate(
          onRequest: (_) {
            if (!requested.isCompleted) requested.complete();
            return response.future;
          },
        ),
      );
      await controller.loadRequest(controller.getResourceUri('pending')!);
      // Leave a WebView2 request outstanding while the engine shuts down.
      await requested.future.timeout(const Duration(seconds: 15));
    case 'removed-resource':
      await controller.setResourceDelegate(
        WebViewResourceDelegate(onRequest: (_) => null),
      );
      await controller.setResourceDelegate(null);
    case 'request':
      final accepted = await controller.setRequestDelegate(
        WebViewRequestDelegate(
          urlPatterns: ['https://example.test/*'],
          onRequest: (_) => const WebViewRequestDecision.allow(),
        ),
      );
      if (!accepted) {
        throw StateError('The request delegate was not installed.');
      }
    case 'custom-scheme':
      final accepted = await controller.setCustomSchemeDelegate(
        WebViewResourceDelegate(onRequest: (_) => null),
      );
      if (!accepted) {
        throw StateError('The custom scheme delegate was not installed.');
      }
    default:
      throw ArgumentError.value(scenario, 'scenario');
  }
}
