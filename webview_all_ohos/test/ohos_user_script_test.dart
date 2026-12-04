import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webview_all_ohos/src/channels/api_implementations.dart';
import 'package:webview_all_ohos/src/core/instance_manager.dart';
import 'package:webview_all_ohos/src/ohos_webview_native.dart' as native;
import 'package:webview_all_ohos/webview_all_ohos.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

const MethodChannel _host = MethodChannel(
  'com.abandoft.webview_all_ohos/host_api',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<MethodCall> calls;
  late List<List<String>> snapshots;
  Future<void> Function(List<String>)? update;

  setUp(() {
    calls = <MethodCall>[];
    snapshots = <List<String>>[];
    update = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_host, (MethodCall call) async {
          calls.add(call);
          if (call.method == 'WebView.setDocumentStartScripts') {
            final Map<Object?, Object?> arguments =
                call.arguments as Map<Object?, Object?>;
            expect(arguments['instanceId'], isA<int>());
            final List<String> sources =
                (arguments['scripts']! as List<Object?>).cast<String>();
            snapshots.add(sources);
            await update?.call(sources);
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_host, null);
  });

  OhosWebViewController createController() =>
      OhosWebViewController(OhosWebViewControllerCreationParams());

  test('the first navigation can start before a document exists', () async {
    final controller = createController();
    addTearDown(controller.closeWebViewSession);
    final delegate = OhosNavigationDelegate(
      const PlatformNavigationDelegateCreationParams(),
    );

    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setPlatformNavigationDelegate(delegate);
    await controller.loadRequest(
      LoadRequestParams(uri: Uri.https('example.com', '/changelog')),
    );

    final methods = calls.map((call) => call.method);
    expect(
      methods,
      containsAllInOrder(['WebView.setWebViewClient', 'WebView.loadUrl']),
    );
    expect(methods, isNot(contains('WebView.evaluateJavascript')));
  });

  test(
    'scroll settings use native state before the first load without a delegate',
    () async {
      final controller = createController();
      addTearDown(controller.closeWebViewSession);
      await controller.setVerticalScrollBarEnabled(false);
      await controller.setHorizontalScrollBarEnabled(false);
      await controller.setOverScrollMode(WebViewOverScrollMode.always);
      await controller.loadHtmlString('<p>First page</p>');
      await controller.setHorizontalScrollBarEnabled(true);
      await controller.setOverScrollMode(WebViewOverScrollMode.never);
      await controller.setOverScrollMode(
        WebViewOverScrollMode.ifContentScrolls,
      );

      final relevantCalls = calls.where(
        (call) =>
            call.method.contains('Scroll') ||
            call.method == 'WebView.loadDataWithBaseUrl' ||
            call.method == 'WebView.evaluateJavascript' ||
            call.method == 'WebView.reload',
      );
      expect(
        relevantCalls.map(
          (call) => (call.method, (call.arguments as Map)['value']),
        ),
        [
          ('WebSettings.setVerticalScrollBarEnabled', false),
          ('WebSettings.setHorizontalScrollBarEnabled', false),
          ('WebSettings.setOverScrollEnabled', true),
          ('WebView.loadDataWithBaseUrl', null),
          ('WebSettings.setHorizontalScrollBarEnabled', true),
          ('WebSettings.setOverScrollEnabled', false),
          ('WebSettings.setOverScrollEnabled', false),
        ],
      );
    },
  );

  test('stop discards a late navigation policy decision', () async {
    final controller = createController();
    addTearDown(controller.closeWebViewSession);
    final delegate = OhosNavigationDelegate(
      const PlatformNavigationDelegateCreationParams(),
    );
    final started = Completer<void>();
    final decision = Completer<NavigationDecision>();
    await delegate.setOnNavigationRequest((_) {
      started.complete();
      return decision.future;
    });
    await controller.setPlatformNavigationDelegate(delegate);
    // The navigation callback only uses the request; no widget is needed.
    // ignore: invalid_use_of_protected_member
    final view = native.WebView.detached(
      instanceManager: InstanceManager(onWeakReferenceRemoved: (_) {}),
    );
    delegate.ohosWebViewClient.requestLoading!(
      view,
      native.WebResourceRequest(
        url: 'https://example.test/pending',
        isForMainFrame: true,
        isRedirect: false,
        hasGesture: true,
        method: 'GET',
        requestHeaders: {},
      ),
    );
    await started.future.timeout(const Duration(seconds: 2));
    await controller.stopLoading();
    decision.complete(NavigationDecision.navigate);
    await Future<void>.delayed(Duration.zero);
    expect(calls.where((call) => call.method == 'WebView.loadUrl'), isEmpty);
    expect(calls.any((call) => call.method == 'WebView.stopLoading'), isTrue);
  });

  test(
    'supports document-start registration before a widget is attached',
    () async {
      final OhosWebViewController controller = createController();
      expect(
        await controller.isUserScriptInjectionSupported(
          WebViewUserScriptInjectionTime.documentStart,
        ),
        isTrue,
      );
      final String id = await controller.addUserScript(
        const WebViewUserScript(source: 'globalThis.first = true;'),
      );
      expect(id, isNotEmpty);
      expect(snapshots.single.single, contains('globalThis.first = true;'));
      expect(
        snapshots.single.single,
        contains('globalThis.top !== globalThis'),
      );
      expect(
        calls.where(
          (MethodCall call) => <String>{
            'WebView.evaluateJavascript',
            'WebView.reload',
            'WebView.loadUrl',
          }.contains(call.method),
        ),
        isEmpty,
      );
    },
  );

  test(
    'preserves registration order and duplicate scripts as distinct entries',
    () async {
      final OhosWebViewController controller = createController();
      const WebViewUserScript script = WebViewUserScript(
        source: 'globalThis.order.push("entry");',
        forMainFrameOnly: false,
      );
      final String first = await controller.addUserScript(script);
      final String second = await controller.addUserScript(script);
      expect(first, isNot(second));
      expect(snapshots.last, hasLength(2));
      final List<String> full = snapshots.last;
      expect(full[0], isNot(full[1]));
      expect(full[0], snapshots.first.single);
      expect(
        full.every(
          (String source) => !source.contains('globalThis.top !== globalThis'),
        ),
        isTrue,
      );

      await controller.removeUserScript(first);
      expect(snapshots.last, <String>[full[1]]);
      await controller.removeAllUserScripts();
      expect(snapshots.last, isEmpty);
      final int count = snapshots.length;
      await controller.removeUserScript(second);
      await controller.removeUserScript('unknown');
      await controller.removeAllUserScripts();
      expect(snapshots, hasLength(count));
    },
  );

  test('keeps both injection phases atomic when registration fails', () async {
    final controller = createController();
    await controller.addUserScript(
      const WebViewUserScript(source: 'globalThis.start = true;'),
    );
    final end = await controller.addUserScript(
      const WebViewUserScript(
        source: 'globalThis.end = document.body != null;',
        injectionTime: WebViewUserScriptInjectionTime.documentEnd,
      ),
    );
    Map<Object?, Object?> latest() =>
        calls
                .lastWhere(
                  (call) => call.method == 'WebView.setDocumentStartScripts',
                )
                .arguments
            as Map<Object?, Object?>;
    expect((latest()['scripts'] as List).single, contains('globalThis.start'));
    expect((latest()['endScripts'] as List).single, contains('globalThis.end'));

    update = (_) => Future<void>.error(PlatformException(code: 'disposed'));
    await expectLater(
      controller.removeUserScript(end),
      throwsA(isA<PlatformException>()),
    );
    update = null;
    await controller.addUserScript(
      const WebViewUserScript(source: 'globalThis.next = true;'),
    );
    expect(latest()['scripts'], hasLength(2));
    expect((latest()['endScripts'] as List).single, contains('globalThis.end'));

    await controller.removeAllUserScripts();
    expect(latest()['scripts'], isEmpty);
    expect(latest()['endScripts'] ?? const <String>[], isEmpty);
  });

  test(
    'serializes concurrent updates until the native snapshot is acknowledged',
    () async {
      final OhosWebViewController controller = createController();
      final Completer<void> firstApplied = Completer<void>();
      update = (_) =>
          snapshots.length == 1 ? firstApplied.future : Future<void>.value();
      final Future<String> first = controller.addUserScript(
        const WebViewUserScript(source: 'globalThis.first = true;'),
      );
      final Future<String> second = controller.addUserScript(
        const WebViewUserScript(source: 'globalThis.second = true;'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(snapshots, hasLength(1));
      firstApplied.complete();
      await Future.wait<String>(<Future<String>>[first, second]);
      expect(snapshots.last, hasLength(2));
      expect(snapshots.last[0], contains('globalThis.first = true;'));
      expect(snapshots.last[1], contains('globalThis.second = true;'));
    },
  );

  test(
    'failed updates preserve registered state and allow subsequent updates',
    () async {
      final OhosWebViewController controller = createController();
      final String kept = await controller.addUserScript(
        const WebViewUserScript(source: 'globalThis.kept = true;'),
      );
      final List<String> previous = snapshots.last;
      update = (_) => Future<void>.error(PlatformException(code: 'disposed'));
      await expectLater(
        controller.addUserScript(
          const WebViewUserScript(source: 'globalThis.failed = true;'),
        ),
        throwsA(isA<PlatformException>()),
      );
      await expectLater(
        controller.removeUserScript(kept),
        throwsA(isA<PlatformException>()),
      );
      update = null;
      await controller.addUserScript(
        const WebViewUserScript(source: 'globalThis.next = true;'),
      );
      expect(snapshots.last, hasLength(2));
      expect(snapshots.last.first, previous.single);
      expect(snapshots.last.last, contains('globalThis.next = true;'));
      await controller.removeUserScript(kept);
      expect(snapshots.last, hasLength(1));
    },
  );

  test(
    'released native instances fail before sending a script update',
    () async {
      final InstanceManager manager = InstanceManager(
        onWeakReferenceRemoved: (_) {},
      );
      // ignore: invalid_use_of_protected_member
      final native.WebView view = native.WebView.detached(
        instanceManager: manager,
      );
      manager.addDartCreatedInstance(view);
      manager.removeWeakReference(view);
      expect(
        () => WebViewHostApiImpl(
          instanceManager: manager,
        ).setDocumentStartScriptsFromInstance(view, <String>[]),
        throwsStateError,
      );
      expect(snapshots, isEmpty);
    },
  );
}
