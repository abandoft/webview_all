import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:webview_all/webview_all.dart';

String _page(String title) =>
    '''
<!doctype html><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'nonce-d3Zh'">
<title>$title</title><style nonce="d3Zh">
  #box { width: 160px; height: 120px; overflow: scroll; }
  #box div { width: 300px; height: 300px; }
  ::-webkit-scrollbar { width: 20px; height: 20px; }
</style>
<p id="__webview_all_ohos_viewport_style">网页自有元素</p>
<div id="box"><div></div></div>
''';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'ArkWeb retains per-axis scrollbars across navigation and document rewrites',
    (tester) async {
      final controller = WebViewController();
      addTearDown(controller.platform.closeWebViewSession);
      await controller.setJavaScriptMode(JavaScriptMode.disabled);
      await controller.setVerticalScrollBarEnabled(false);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: WebViewWidget(controller: controller),
        ),
      );
      await tester.runAsync(() async {
        Future<void> load(String title) async {
          await controller.loadHtmlString(_page(title));
          for (var attempt = 0; attempt < 100; attempt++) {
            if (await controller.getTitle() == title) return;
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          fail('ArkWeb did not load $title');
        }

        Future<void> expectBars({
          required bool vertical,
          required bool horizontal,
        }) async {
          // Custom scrollbars reserve space only on the enabled axis.
          final result = await controller.runJavaScriptReturningResult('''
            (() => {
              const box = document.getElementById('box');
              return (box.clientWidth < box.offsetWidth) === $vertical &&
                (box.clientHeight < box.offsetHeight) === $horizontal &&
                document.getElementById('__webview_all_ohos_viewport_style')?.textContent === '网页自有元素';
            })()
          ''');
          expect(result, true);
        }

        await load('First');
        await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
        await expectBars(vertical: false, horizontal: true);
        await controller.runJavaScript(
          'document.open(); document.write(${jsonEncode(_page('Rewritten'))}); document.close()',
        );
        await expectBars(vertical: false, horizontal: true);

        await controller.setVerticalScrollBarEnabled(true);
        await controller.setHorizontalScrollBarEnabled(false);
        await load('Second');
        await expectBars(vertical: true, horizontal: false);

        await controller.setHorizontalScrollBarEnabled(true);
        await load('Defaults');
        await expectBars(vertical: true, horizontal: true);
      });
    },
    skip: defaultTargetPlatform.name != 'ohos',
    timeout: const Timeout(Duration(seconds: 45)),
  );
}
