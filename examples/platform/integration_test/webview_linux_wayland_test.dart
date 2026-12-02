import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:webview_all/webview_all.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Wayland shows the WebView and routes input after hiding and showing it',
    (tester) async {
      final controller = WebViewController();
      addTearDown(controller.platform.closeWebViewSession);
      final propagate = tester.binding.shouldPropagateDevicePointerEvents;
      tester.binding.shouldPropagateDevicePointerEvents = true;
      addTearDown(() {
        tester.binding.shouldPropagateDevicePointerEvents = propagate;
      });

      const webViewPixel = [255, 0, 0];
      const flutterPixel = [0, 255, 0];
      var visible = false;
      late StateSetter setTestState;
      final loaded = Completer<void>();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.addJavaScriptChannel(
        'WaylandTest',
        onMessageReceived: (_) => setTestState(() => visible = false),
      );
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
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => visible = true),
                    child: const ColoredBox(color: Color(0xff00ff00)),
                  ),
                  if (visible)
                    Center(
                      child: SizedBox(
                        width: 320,
                        height: 240,
                        child: WebViewWidget(controller: controller),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      );
      await _expectCompositedPixel(tester, flutterPixel);
      setTestState(() => visible = true);
      await tester.pump();
      await controller.loadHtmlString('''
<!doctype html><html><style>
html, body { margin: 0; height: 100%; background: #f00; }
</style><body onclick="WaylandTest.postMessage('hide')"></body></html>
''');
      await loaded.future.timeout(const Duration(seconds: 15));

      await _expectCompositedPixel(tester, webViewPixel);
      await _clickCenter();
      await _expectCompositedPixel(tester, flutterPixel);
      await _clickCenter();
      await _expectCompositedPixel(tester, webViewPixel);
      await _clickCenter();
      await _expectCompositedPixel(tester, flutterPixel);
    },
    skip:
        !Platform.isLinux ||
        Platform.environment['WAYLAND_DISPLAY'] != 'webview-all-test',
  );
}

Future<void> _clickCenter() async {
  final result = await Process.run('xdotool', [
    'mousemove',
    '400',
    '300',
    'click',
    '1',
  ]).timeout(const Duration(seconds: 5));
  expect(result.exitCode, 0, reason: '${result.stderr}');
}

Future<void> _expectCompositedPixel(
  WidgetTester tester,
  List<int> expected,
) async {
  final elapsed = Stopwatch()..start();
  late List<int> pixel;
  do {
    await tester.pump(const Duration(milliseconds: 100));
    // Sample inside the WebView, away from the pointer, on Weston's 800x600
    // output in Xvfb. The compositor capture includes the native subsurfaces.
    final result = await Process.run('import', [
      '-window',
      'root',
      '-crop',
      '1x1+450+300',
      '+repage',
      '-depth',
      '8',
      'rgb:-',
    ], stdoutEncoding: null).timeout(const Duration(seconds: 5));
    expect(result.exitCode, 0, reason: '${result.stderr}');
    pixel = result.stdout as List<int>;
    if (listEquals(pixel, expected)) return;
  } while (elapsed.elapsed < const Duration(seconds: 15));

  expect(pixel, expected, reason: 'Unexpected color in the Wayland output.');
}
