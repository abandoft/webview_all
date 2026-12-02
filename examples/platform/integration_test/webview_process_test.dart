import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:webview_all/webview_all.dart';

Future<void> waitForTitle(WebViewController controller, String title) async {
  final until = DateTime.now().add(const Duration(seconds: 20));
  while (DateTime.now().isBefore(until)) {
    if (await controller.getTitle() == title) return;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  throw StateError('The recovered page did not load.');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('renderer loss keeps the host alive and reports recovery', (
    tester,
  ) async {
    if (!Platform.isAndroid && !Platform.isWindows) return;
    var controller = WebViewController();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await controller.platform.closeWebViewSession();
    });
    final caps = await controller.getBrowserCapabilities();
    if (!caps.processFailureEvents) return;
    final failure = Completer<WebViewProcessFailure>();
    final resourceCancelled = Completer<void>();
    const alivePage =
        '<html><head><title>Alive</title></head><body>before crash</body></html>';
    // Deliberately omit NavigationDelegate: renderer handling must work even
    // when the application has not installed navigation callbacks.
    await controller.setOnProcessFailed((event) {
      if (!failure.isCompleted &&
          event.kind == WebViewProcessFailureKind.rendererExited) {
        failure.complete(event);
      }
    });
    if (Platform.isAndroid) {
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setResourceDelegate(
        WebViewResourceDelegate(
          // Keep the read alive beyond the recovery assertions.
          requestTimeout: const Duration(minutes: 1),
          onRequest: (request) => switch (request.path) {
            '/index.html' => WebViewResourceResponse.bytes(
              Uint8List.fromList(utf8.encode(alivePage)),
              mimeType: 'text/html',
            ),
            '/pending.bin' => WebViewResourceResponse.stream(
              Stream<List<int>>.multi((stream) {
                stream.onCancel = () {
                  if (!resourceCancelled.isCompleted) {
                    resourceCancelled.complete();
                  }
                };
                stream.add(Uint8List(65536));
              }),
              mimeType: 'application/octet-stream',
            ),
            _ => null,
          },
        ),
      );
    }
    Widget page() => MaterialApp(
      home: Scaffold(body: WebViewWidget(controller: controller)),
    );
    await tester.pumpWidget(page());
    if (Platform.isAndroid) {
      await controller.loadRequest(controller.getResourceUri('index.html')!);
    } else {
      await controller.loadHtmlString(alivePage);
    }
    await waitForTitle(controller, 'Alive');
    if (Platform.isAndroid) {
      // Wait for the browser to receive bytes before interrupting the stream.
      expect(
        await controller.callAsyncJavaScript(
          '''
const response = await fetch(url);
if (!response.ok) throw new Error('Resource returned HTTP ' + response.status);
const reader = response.body.getReader();
window.pendingResourceReader = reader;
const first = await reader.read();
void reader.read().catch(() => {});
return !first.done && first.value.byteLength > 0;
''',
          arguments: {
            'url': controller.getResourceUri('pending.bin')!.toString(),
          },
          timeout: const Duration(seconds: 15),
        ),
        isTrue,
      );
      expect(resourceCancelled.isCompleted, isFalse);
    }
    // Chromium's documented renderer-crash test URLs affect only this runtime.
    await controller.loadRequest(
      Uri.parse(Platform.isAndroid ? 'chrome://crash' : 'edge://crash'),
    );
    final event = await failure.future.timeout(const Duration(seconds: 20));
    expect(event.kind, WebViewProcessFailureKind.rendererExited);
    expect(
      event.recovery,
      Platform.isAndroid
          ? WebViewProcessRecovery.recreate
          : WebViewProcessRecovery.reload,
    );
    if (Platform.isAndroid) {
      expect(event.didCrash, isTrue);
      await resourceCancelled.future.timeout(
        const Duration(seconds: 10),
        onTimeout: () => throw TestFailure(
          'The renderer exited without cancelling the active resource stream.',
        ),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await controller.platform.closeWebViewSession();
      controller = WebViewController();
      await tester.pumpWidget(page());
    }
    await controller.loadHtmlString(
      '<html><head><title>Recovered</title></head><body>after crash</body></html>',
    );
    await waitForTitle(controller, 'Recovered');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
