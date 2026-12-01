import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:web/web.dart' as web;
import 'package:webview_all/webview_all.dart';
import 'package:webview_all_web/webview_all_web.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('an inaccessible iframe still completes navigation', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final controller = _createController();
      final url = Uri.dataFromString(
        '<!doctype html><title>Opaque document</title>',
        mimeType: 'text/html',
      );
      await controller.setOnScrollPositionChange((_) {});
      await _expectLoadCompletes(controller, () => controller.loadRequest(url));

      await controller.setOnScrollPositionChange((_) {});
      expect((await controller.getBrowserCapabilities()).printing, isFalse);
      await expectLater(
        controller.runJavaScript('1 + 1'),
        throwsUnsupportedError,
      );
    });
  });

  testWidgets('sandboxed inline HTML can execute JavaScript and scroll', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final controller = _createController(sandbox: 'allow-scripts');
      await _expectLoadCompletes(
        controller,
        () => controller.loadHtmlString(
          '<!doctype html><body style="height:2000px"><p id="text">Before</p>',
        ),
      );
      await controller.runJavaScript(
        'document.getElementById("text").textContent = "After";',
      );
      expect(
        await controller.runJavaScriptReturningResult(
          'document.getElementById("text").textContent',
        ),
        'After',
      );
      // The iframe's first layout can follow its load event.
      await controller.callAsyncJavaScript('''
        await new Promise(resolve => {
          requestAnimationFrame(() => requestAnimationFrame(resolve));
        });
      ''', timeout: const Duration(seconds: 5));
      await controller.scrollTo(0, 200);
      expect(await controller.getScrollPosition(), const Offset(0, 200));
    });
  });

  testWidgets('CSP blocking dialog hooks still allows load completion', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final controller = _createController();
      await controller.setOnJavaScriptConfirmDialog((_) async => true);
      await controller.setOnJavaScriptTextInputDialog((_) async => '');
      await _expectLoadCompletes(
        controller,
        () => controller.loadHtmlString(
          '<!doctype html><meta http-equiv="Content-Security-Policy" '
          'content="script-src \'self\'"><title>CSP page</title>',
        ),
      );
      expect(await controller.getTitle(), 'CSP page');
      await controller.setOnJavaScriptConfirmDialog((_) async => false);
    });
  });
}

WebViewController _createController({String? sandbox}) {
  final controller = WebViewController.fromPlatformCreationParams(
    WebWebViewControllerCreationParams(iFrameSandbox: sandbox),
  );
  addTearDown(controller.platform.closeWebViewSession);
  return controller;
}

Future<void> _expectLoadCompletes(
  WebViewController controller,
  Future<void> Function() load,
) async {
  final finished = Completer<void>();
  final progress = <int>[];
  await controller.setNavigationDelegate(
    NavigationDelegate(
      onPageFinished: (_) => finished.complete(),
      onProgress: progress.add,
    ),
  );
  await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
  await load();
  final params =
      controller.platform.params as WebWebViewControllerCreationParams;
  params.iFrame.style.width = '320px';
  params.iFrame.style.height = '240px';
  web.document.body!.append(params.iFrame);
  await finished.future.timeout(const Duration(seconds: 10));
  expect(progress, [0, 100]);
}
