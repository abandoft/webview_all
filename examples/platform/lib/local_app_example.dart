import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:webview_all/webview_all.dart';

void main() => runApp(
  WidgetsApp(
    color: const Color(0xFFFFFFFF),
    builder: (_, _) => const SafeArea(child: LocalAppExample()),
  ),
);

/// Serve only the trusted files belonging to this application.
Future<void> loadLocalAppExample(
  WebViewController controller, {
  String originId = 'offline-demo',
}) async {
  if (!controller.resourceCapabilities.supportsStableResourceOrigin) {
    throw UnsupportedError('Stable resource URLs require a native WebView.');
  }
  await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
  await controller.setResourceDelegate(
    WebViewResourceDelegate(
      originId: originId,
      onRequest: (request) async {
        switch (request.path) {
          case '/index.html':
            return WebViewResourceResponse.bytes(
              utf8.encode(await rootBundle.loadString('assets/local_app.html')),
              mimeType: 'text/html',
              headers: const {
                'Cross-Origin-Opener-Policy': 'same-origin',
                'Cross-Origin-Embedder-Policy': 'require-corp',
              },
            );
          case '/answer.wasm':
            // (module (func (export "answer") (result i32) i32.const 42))
            return WebViewResourceResponse.bytes(
              base64Decode(
                'AGFzbQEAAAABBQFgAAF/AwIBAAcKAQZhbnN3ZXIAAAoGAQQAQSoL',
              ),
              mimeType: 'application/wasm',
            );
          case '/worker.js':
          case '/module.js':
            final module = request.path == '/module.js';
            return WebViewResourceResponse.bytes(
              utf8.encode(
                module ? 'export {}\npostMessage(42)' : 'postMessage(42)',
              ),
              mimeType: 'text/javascript',
              headers: const {'Cross-Origin-Embedder-Policy': 'require-corp'},
            );
          default:
            return null;
        }
      },
    ),
  );
  await controller.loadRequest(controller.getResourceUri('index.html')!);
}

class LocalAppExample extends StatefulWidget {
  const LocalAppExample({super.key});

  @override
  State<LocalAppExample> createState() => _LocalAppExampleState();
}

class _LocalAppExampleState extends State<LocalAppExample> {
  final controller = WebViewController();
  Object? error;

  @override
  void initState() {
    super.initState();
    unawaited(
      loadLocalAppExample(controller).catchError((Object failure) {
        if (mounted) setState(() => error = failure);
      }),
    );
  }

  @override
  void dispose() {
    unawaited(controller.platform.closeWebViewSession());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFFFFFFFF),
    child: error == null
        ? WebViewWidget(controller: controller)
        : Center(
            child: Text(
              '$error',
              style: const TextStyle(color: Color(0xFF192E39)),
            ),
          ),
  );
}
