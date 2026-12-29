import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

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

      await _expectCompositedPixel(
        tester,
        webViewPixel,
        controller: controller,
      );
      await _clickCenter(tester);
      await _expectCompositedPixel(tester, flutterPixel);
      await _clickCenter(tester);
      await _expectCompositedPixel(tester, webViewPixel);
      await _clickCenter(tester);
      await _expectCompositedPixel(tester, flutterPixel);
    },
    skip:
        !Platform.isLinux ||
        Platform.environment['WAYLAND_DISPLAY'] != 'webview-all-test',
  );
}

// The kiosk window fills the output. X11 input and capture use physical pixels.
ui.Offset _screenCenter(WidgetTester tester) =>
    tester.view.physicalSize.center(ui.Offset.zero);

Future<void> _clickCenter(WidgetTester tester) async {
  final center = _screenCenter(tester);
  final result = await Process.run('xdotool', [
    'mousemove',
    '${center.dx.round()}',
    '${center.dy.round()}',
    'click',
    '1',
  ]).timeout(const Duration(seconds: 5));
  expect(result.exitCode, 0, reason: '${result.stderr}');
}

Future<void> _expectCompositedPixel(
  WidgetTester tester,
  List<int> expected, {
  WebViewController? controller,
}) async {
  final elapsed = Stopwatch()..start();
  late List<int> pixel;
  do {
    await tester.pump(const Duration(milliseconds: 100));
    // Sample inside the WebView but away from the pointer on the Xvfb output.
    final center = _screenCenter(tester);
    final result = await Process.run('import', [
      '-window',
      'root',
      '-crop',
      '1x1+${center.dx.round() + 50}+${center.dy.round()}',
      '+repage',
      '-depth',
      '8',
      'rgb:-',
    ], stdoutEncoding: null).timeout(const Duration(seconds: 5));
    expect(result.exitCode, 0, reason: '${result.stderr}');
    pixel = result.stdout as List<int>;
    if (listEquals(pixel, expected)) return;
  } while (elapsed.elapsed < const Duration(seconds: 15));

  var details = '';
  if (controller != null) {
    try {
      details = await _describeWebView(
        controller,
      ).timeout(const Duration(seconds: 5));
    } catch (error) {
      details = ' WebView diagnostics failed: $error';
    }
  }
  expect(
    pixel,
    expected,
    reason: 'Unexpected color in the Wayland output.$details',
  );
}

Future<String> _describeWebView(WebViewController controller) async {
  final document = await controller.runJavaScriptReturningResult('''
JSON.stringify({
  state: document.readyState,
  viewport: [innerWidth, innerHeight],
  background: getComputedStyle(document.documentElement).backgroundColor,
})
''');
  final png = await controller.takeScreenshot();
  if (png == null) {
    return ' Document: $document. Native screenshot unavailable.';
  }
  final codec = await ui.instantiateImageCodec(png);
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      final data = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final center = (image.width * (image.height ~/ 2) + image.width ~/ 2) * 4;
      final pixel = data.buffer.asUint8List(data.offsetInBytes + center, 4);
      return ' Document: $document. Native screenshot center: $pixel.';
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}
