import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:platform_example/local_app_example.dart'
    show loadLocalAppExample;
import 'package:webview_all/webview_all.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('local pages reuse storage by origin across controllers', (
    tester,
  ) async {
    final secureSchemes =
        Platform.isWindows ||
        Platform.isLinux ||
        Platform.operatingSystem == 'ohos';
    final params = PlatformWebViewControllerCreationParams(
      customSchemeConfigurations: [
        if (secureSchemes)
          const WebViewCustomScheme(scheme: 'trustedfixture', isSecure: true),
      ],
    );
    Future<void> waitForTitle(
      WebViewController controller,
      String expected,
    ) async {
      final timeout = Stopwatch()..start();
      while (await controller.getTitle() != expected) {
        if (timeout.elapsed > const Duration(seconds: 30)) {
          fail(
            'Timed out loading $expected at ${await controller.currentUrl()}',
          );
        }
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    final marker = DateTime.now().microsecondsSinceEpoch.toString();
    Future<Uri> openPage(
      String id, {
      bool write = false,
      bool shared = false,
    }) async {
      final view = WebViewController.fromPlatformCreationParams(params);
      try {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: WebViewWidget(controller: view),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await loadLocalAppExample(view, originId: id);
        await waitForTitle(view, 'Checks complete');
        final url = view.getResourceUri('index.html')!;
        if (Platform.isMacOS || Platform.isWindows) {
          final wasm = await view.runJavaScriptReturningResult(
            "results['WebAssembly']",
          );
          expect(wasm.toString().replaceAll('"', ''), 'Available');
        }
        final result = (await view.runJavaScriptReturningResult(
          "String(localStorage.getItem('test-marker') === '$marker')",
        )).toString();
        expect(result.replaceAll('"', ''), shared.toString());
        if (write) {
          await view.runJavaScript(
            "localStorage.setItem('test-marker', '$marker')",
          );
        } else if (shared) {
          await view.runJavaScript("localStorage.removeItem('test-marker')");
        }
        final caps = await view.getNetworkCapabilities();
        expect(view.resourceCapabilities.usesLoopbackServer, isFalse);
        if (secureSchemes && shared) {
          expect(caps.supportsSecureCustomSchemes, isTrue);
          expect(
            await view.setCustomSchemeDelegate(
              WebViewResourceDelegate(
                onRequest: (_) => WebViewResourceResponse.bytes(
                  utf8.encode('<!doctype html><title>Trusted fixture</title>'),
                  mimeType: 'text/html',
                ),
              ),
            ),
            isTrue,
          );
          await view.loadRequest(Uri.parse('trustedfixture://app/index.html'));
          await waitForTitle(view, 'Trusted fixture');
          final secure = await view.runJavaScriptReturningResult(
            'window.isSecureContext',
          );
          expect(
            secure.toString().replaceAll('"', ''),
            'true',
            reason: 'The trusted fixture must run in a secure context.',
          );
          expect(await view.setCustomSchemeDelegate(null), isTrue);
        }
        return url;
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await view.platform.closeWebViewSession();
      }
    }

    final first = await openPage('fixture-a', write: true);
    expect(await openPage('fixture-b'), isNot(first));
    expect(await openPage('fixture-a', shared: true), first);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
