// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:webview_all_android/src/android_webkit.g.dart'
    as android_webview;
import 'package:webview_all_android/webview_all_android.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

import 'android_webview_cookie_manager_test.mocks.dart';

@GenerateMocks(<Type>[android_webview.CookieManager, AndroidWebViewController])
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'cookie deletion preserves host/domain identity and secure prefixes',
    () async {
      final native = MockCookieManager();
      when(native.setCookie(any, any)).thenAnswer((_) async {});
      final manager = AndroidWebViewCookieManager(
        const PlatformWebViewCookieManagerCreationParams(),
        cookieManager: native,
      );
      await manager.deleteCookie(
        name: 'host',
        domain: 'example.test',
        path: '/account',
      );
      await manager.deleteCookie(
        name: 'domain',
        domain: '.example.test',
        path: '/account',
      );
      await manager.deleteCookie(
        name: '__Host-Http-auth',
        domain: 'example.test',
      );
      final headers = verify(
        native.setCookie('https://example.test/account', captureAny),
      ).captured.cast<String>();
      expect(headers[0], isNot(contains('domain=')));
      expect(headers[1], contains('domain=.example.test'));
      final prefixed =
          verify(
                native.setCookie('https://example.test/', captureAny),
              ).captured.single
              as String;
      expect(prefixed, contains('; Secure'));
      expect(prefixed, contains('; HttpOnly'));
      expect(prefixed, isNot(contains('domain=')));
      await manager.setCookie(
        const WebViewCookie(
          name: '__Host-auth',
          value: 'value',
          domain: 'example.test',
          isSecure: true,
        ),
      );
      final created =
          verify(
                native.setCookie('https://example.test/', captureAny),
              ).captured.single
              as String;
      expect(created, contains('; Secure'));
      expect(created, isNot(contains('domain=')));
    },
  );

  test('native Max-Age cannot overflow DateTime or wrap into the past', () async {
    final native = MockCookieManager();
    when(native.supportsCookieInfo()).thenAnswer((_) async => true);
    when(native.getCookieInfo(any)).thenAnswer(
      (_) async => [
        'future=value; Domain=example.test; Path=/; Max-Age=9223372036854775807',
        'expired=value; Domain=example.test; Path=/; Max-Age=-9223372036854775808',
      ],
    );
    final manager = AndroidWebViewCookieManager(
      const PlatformWebViewCookieManagerCreationParams(),
      cookieManager: native,
    );
    final values = await manager.getCookies(Uri.parse('https://example.test/'));
    expect(values[0].expires!.millisecondsSinceEpoch, 8640000000000000);
    expect(values[1].expires!.millisecondsSinceEpoch, 0);
    expect(values.every((v) => v.isSession == false), isTrue);
  });

  test('provider metadata preserves cookie identities, flags and dates', () async {
    final native = MockCookieManager();
    when(native.supportsCookieInfo()).thenAnswer((_) async => true);
    final url = Uri.parse('https://example.test/account/page');
    when(native.getCookieInfo(url.toString())).thenAnswer(
      (_) async => [
        'session=a=b; Path=/account; Domain=.example.test; Secure; HttpOnly; SameSite=Lax',
        'session=second; Path=/; Domain=example.test; Expires=Wed, 21 Oct 2037 07:28:00 GMT; SameSite=Strict',
        'encoded=a%3Bb%3Dc; Path=/',
      ],
    );
    final manager = AndroidWebViewCookieManager(
      const PlatformWebViewCookieManagerCreationParams(),
      cookieManager: native,
    );
    final cookies = await manager.getCookies(url);
    expect(cookies.map((c) => c.name), ['session', 'session', 'encoded']);
    expect(cookies[0].value, 'a=b');
    expect(cookies[0].path, '/account');
    expect(cookies[0].domain, '.example.test');
    expect(cookies[0].isSecure, true);
    expect(cookies[0].isHttpOnly, true);
    expect(cookies[0].sameSite, WebViewCookieSameSite.lax);
    expect(cookies[0].isSession, true);
    expect(cookies[1].expires, DateTime.utc(2037, 10, 21, 7, 28));
    expect(cookies[1].isSession, false);
    expect(cookies[2].value, 'a%3Bb%3Dc');
    expect(
      (await manager.getCapabilities()).readableAttributes,
      contains(WebViewCookieAttribute.httpOnly),
    );
    verifyNever(native.getCookies(any));
  });

  test(
    'metadata failure falls back without dropping existing cookies',
    () async {
      final native = MockCookieManager();
      when(native.supportsCookieInfo()).thenAnswer((_) async => true);
      when(
        native.getCookieInfo(any),
      ).thenThrow(StateError('Unavailable provider'));
      when(native.getCookies(any)).thenAnswer((_) async => 'name=value');
      final manager = AndroidWebViewCookieManager(
        const PlatformWebViewCookieManagerCreationParams(),
        cookieManager: native,
      );
      final cookies = await manager.getCookies(
        Uri.parse('https://example.test/'),
      );
      expect(cookies.single.value, 'value');
      expect(cookies.single.isHttpOnly, isNull);
    },
  );

  test('clearCookies should call android_webview.clearCookies', () async {
    final android_webview.CookieManager mockCookieManager = MockCookieManager();

    when(
      mockCookieManager.removeAllCookies(),
    ).thenAnswer((_) => Future<bool>.value(true));

    final params =
        AndroidWebViewCookieManagerCreationParams.fromPlatformWebViewCookieManagerCreationParams(
          const PlatformWebViewCookieManagerCreationParams(),
        );

    final bool hasClearedCookies = await AndroidWebViewCookieManager(
      params,
      cookieManager: mockCookieManager,
    ).clearCookies();

    expect(hasClearedCookies, true);
    verify(mockCookieManager.removeAllCookies());
  });

  test('setCookie should throw ArgumentError for cookie with invalid path', () {
    final params =
        AndroidWebViewCookieManagerCreationParams.fromPlatformWebViewCookieManagerCreationParams(
          const PlatformWebViewCookieManagerCreationParams(),
        );

    final androidCookieManager = AndroidWebViewCookieManager(
      params,
      cookieManager: MockCookieManager(),
    );

    expect(
      () => androidCookieManager.setCookie(
        const WebViewCookie(
          name: 'foo',
          value: 'bar',
          domain: 'flutter.dev',
          path: 'invalid;path',
        ),
      ),
      throwsA(const TypeMatcher<ArgumentError>()),
    );
  });

  test(
    'setCookie should call android_webview.setCookie with properly formatted cookie value',
    () {
      final android_webview.CookieManager mockCookieManager =
          MockCookieManager();
      final params =
          AndroidWebViewCookieManagerCreationParams.fromPlatformWebViewCookieManagerCreationParams(
            const PlatformWebViewCookieManagerCreationParams(),
          );

      AndroidWebViewCookieManager(
        params,
        cookieManager: mockCookieManager,
      ).setCookie(
        const WebViewCookie(name: 'foo&', value: 'bar@', domain: 'flutter.dev'),
      );

      verify(
        mockCookieManager.setCookie(
          'https://flutter.dev/',
          'foo&=bar@; path=/; domain=flutter.dev',
        ),
      );
    },
  );

  test('setAcceptThirdPartyCookies', () async {
    final mockController = MockAndroidWebViewController();

    final webView = android_webview.WebView.pigeon_detached();

    final int webViewIdentifier = android_webview.PigeonInstanceManager.instance
        .addDartCreatedInstance(webView);

    when(mockController.webViewIdentifier).thenReturn(webViewIdentifier);

    final params =
        AndroidWebViewCookieManagerCreationParams.fromPlatformWebViewCookieManagerCreationParams(
          const PlatformWebViewCookieManagerCreationParams(),
        );

    final mockCookieManager = MockCookieManager();

    await AndroidWebViewCookieManager(
      params,
      cookieManager: mockCookieManager,
    ).setAcceptThirdPartyCookies(mockController, false);

    verify(mockCookieManager.setAcceptThirdPartyCookies(webView, false));
  });

  test('getCookies should return list of WebViewCookie for a domain', () async {
    final mockCookieManager = MockCookieManager();

    // Mock the return value of getCookies
    when(
      mockCookieManager.getCookies('https://flutter.dev'),
    ).thenAnswer((_) => Future<String>.value('foo=bar; hello=world'));

    final params =
        AndroidWebViewCookieManagerCreationParams.fromPlatformWebViewCookieManagerCreationParams(
          const PlatformWebViewCookieManagerCreationParams(),
        );

    final cookieManager = AndroidWebViewCookieManager(
      params,
      cookieManager: mockCookieManager,
    );

    final List<WebViewCookie> cookies = await cookieManager.getCookies(
      Uri.parse('https://flutter.dev'),
    );

    expect(cookies.length, 2);

    expect(cookies[0].name, 'foo');
    expect(cookies[0].value, 'bar');
    expect(cookies[0].domain, 'flutter.dev');
    expect(cookies[0].path, '/');

    expect(cookies[1].name, 'hello');
    expect(cookies[1].value, 'world');
    expect(cookies[1].domain, 'flutter.dev');
    expect(cookies[1].path, '/');

    verify(mockCookieManager.getCookies('https://flutter.dev')).called(1);
  });

  test('getCookies should return empty list if no cookies exist', () async {
    final mockCookieManager = MockCookieManager();

    when(
      mockCookieManager.getCookies('https://flutter.dev'),
    ).thenAnswer((_) => Future<String>.value(''));

    final params =
        AndroidWebViewCookieManagerCreationParams.fromPlatformWebViewCookieManagerCreationParams(
          const PlatformWebViewCookieManagerCreationParams(),
        );

    final cookieManager = AndroidWebViewCookieManager(
      params,
      cookieManager: mockCookieManager,
    );

    final List<WebViewCookie> cookies = await cookieManager.getCookies(
      Uri.parse('https://flutter.dev'),
    );

    expect(cookies, isEmpty);
    verify(mockCookieManager.getCookies('https://flutter.dev')).called(1);
  });

  test('getCookies should handle single cookie correctly', () async {
    final mockCookieManager = MockCookieManager();

    when(
      mockCookieManager.getCookies('https://flutter.dev'),
    ).thenAnswer((_) => Future<String>.value('sessionId=abc123'));

    final params =
        AndroidWebViewCookieManagerCreationParams.fromPlatformWebViewCookieManagerCreationParams(
          const PlatformWebViewCookieManagerCreationParams(),
        );

    final cookieManager = AndroidWebViewCookieManager(
      params,
      cookieManager: mockCookieManager,
    );

    final List<WebViewCookie> cookies = await cookieManager.getCookies(
      Uri.parse('https://flutter.dev'),
    );

    expect(cookies.length, 1);
    expect(cookies[0].name, 'sessionId');
    expect(cookies[0].value, 'abc123');
    expect(cookies[0].domain, 'flutter.dev');

    verify(mockCookieManager.getCookies('https://flutter.dev')).called(1);
  });

  for (final metadata in [true, false]) {
    test(
      'preserves stored cookie pairs with GET_COOKIE_INFO=$metadata',
      () async {
        const pairs = [
          ('id%26x', 'a%2Bb'),
          ('id&x', 'a+b'),
          ('latin', 'Ren%E9'),
          ('id%FF', 'abc=def=='),
          ('malformed', '%E0%A4%A'),
          ('empty', ''),
          ('empty', '%252B'),
        ];
        final fields = [for (final (name, value) in pairs) '$name=$value'];
        final native = MockCookieManager();
        when(native.supportsCookieInfo()).thenAnswer((_) async => metadata);
        when(native.getCookieInfo(any)).thenAnswer(
          (_) async => [
            for (final field in fields) '$field; Path=/account; HttpOnly',
          ],
        );
        when(native.getCookies(any)).thenAnswer((_) async => fields.join('; '));
        final manager = AndroidWebViewCookieManager(
          const PlatformWebViewCookieManagerCreationParams(),
          cookieManager: native,
        );

        final cookies = await manager.getCookies(
          Uri.parse('https://example.test/account'),
        );
        expect(cookies.map((c) => (c.name, c.value)), pairs);
        expect(cookies[2].isHttpOnly, metadata ? true : null);
        expect(cookies[2].path, metadata ? '/account' : '/');
        if (metadata) {
          verifyNever(native.getCookies(any));
        } else {
          verifyNever(native.getCookieInfo(any));
        }
      },
    );
  }

  test('writes back and expires the exact stored cookie name', () async {
    final native = MockCookieManager();
    when(native.supportsCookieInfo()).thenAnswer((_) async => true);
    when(native.getCookieInfo(any)).thenAnswer(
      (_) async => [
        'id%26x=a%2Bb+Ren%E9==; Domain=.example.test; Path=/; HttpOnly',
      ],
    );
    final manager = AndroidWebViewCookieManager(
      const PlatformWebViewCookieManagerCreationParams(),
      cookieManager: native,
    );
    final cookie = (await manager.getCookies(
      Uri.parse('https://example.test/'),
    )).single;
    await manager.setCookie(cookie);
    await manager.deleteCookie(
      name: cookie.name,
      domain: cookie.domain,
      path: cookie.path,
    );
    final headers = verify(
      native.setCookie('https://example.test/', captureAny),
    ).captured;
    expect(
      headers.first,
      'id%26x=a%2Bb+Ren%E9==; path=/; domain=.example.test; HttpOnly',
    );
    expect(
      headers.last,
      startsWith('id%26x=; path=/; domain=.example.test; expires='),
    );
  });

  test('expires a stored name without relaxing native writes', () async {
    final native = MockCookieManager();
    final manager = AndroidWebViewCookieManager(
      const PlatformWebViewCookieManagerCreationParams(),
      cookieManager: native,
    );
    const cookie = WebViewCookie(
      name: 'id_中',
      value: 'ok',
      domain: 'example.test',
    );
    expect(() => manager.setCookie(cookie), throwsArgumentError);
    await expectLater(
      manager.deleteCookie(name: 'id;other', domain: cookie.domain),
      throwsArgumentError,
    );
    verifyNever(native.setCookie(any, any));
    await manager.deleteCookie(name: cookie.name, domain: cookie.domain);
    verify(
      native.setCookie(
        'https://example.test/',
        'id_中=; path=/; expires=Thu, 01 Jan 1970 00:00:00 GMT',
      ),
    );
  });

  test('rejects invalid values before calling the native store', () {
    final native = MockCookieManager();
    final manager = AndroidWebViewCookieManager(
      const PlatformWebViewCookieManagerCreationParams(),
      cookieManager: native,
    );
    expect(
      () => manager.setCookie(
        const WebViewCookie(
          name: 'id',
          value: 'value; Secure',
          domain: 'example.test',
        ),
      ),
      throwsArgumentError,
    );
    verifyNever(native.setCookie(any, any));
  });
}
