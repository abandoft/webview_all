import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;
import 'package:webview_all_web/webview_all_web.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

void main() {
  group('WebWebViewCookieManager', () {
    late WebWebViewCookieManager manager;

    setUp(() {
      manager = WebWebViewCookieManager(
        const WebWebViewCookieManagerCreationParams(),
      );
    });

    test(
      'deletes a known host-only cookie without changing its domain scope',
      () async {
        final name = 'host%26delete_${DateTime.now().microsecondsSinceEpoch}';
        await manager.setCookie(
          WebViewCookie(name: name, value: 'host', domain: '', path: '/'),
        );
        expect(web.document.cookie, contains('$name=host'));
        expect(
          await manager.deleteCookie(
            name: name,
            domain: web.window.location.hostname,
          ),
          isTrue,
        );
        expect(web.document.cookie, isNot(contains('$name=')));
        expect(
          await manager.deleteCookie(
            name: '__Http-unsupported',
            domain: web.window.location.hostname,
          ),
          isFalse,
        );
      },
    );

    test(
      'preserves literal browser cookies when reading and writing',
      () async {
        final suffix = DateTime.now().microsecondsSinceEpoch;
        final name = 'test%26$suffix';
        final other = 'test&$suffix';
        const value = 'a%2Bb+c%3Bd==';
        addTearDown(() {
          for (final key in [name, other]) {
            web.document.cookie = '$key=; max-age=0; path=/';
          }
        });

        web.document.cookie = '$other=Ren%E9; path=/';
        await manager.setCookie(
          WebViewCookie(name: name, value: value, domain: ''),
        );
        expect(web.document.cookie.split('; '), contains('$name=$value'));

        final url = Uri.parse(web.window.location.href);
        final cookies = await manager.getCookies(url);
        expect(cookies.singleWhere((c) => c.name == name).value, value);
        expect(cookies.singleWhere((c) => c.name == other).value, 'Ren%E9');

        await manager.deleteCookie(name: name, domain: url.host);
        expect(web.document.cookie, isNot(contains('$name=')));
        expect(web.document.cookie, contains('$other=Ren%E9'));
      },
    );

    test('deletes browser names that cannot be written by setCookie', () async {
      final url = Uri.parse(web.window.location.href);
      final prefix = 'raw_${DateTime.now().microsecondsSinceEpoch}_';
      for (final suffix in ['中', 'é', 'a@b', 'a b', '\u00a0']) {
        final name = '$prefix$suffix';
        final encoded = Uri.encodeComponent(name);
        addTearDown(() {
          web.document.cookie = '$name=; max-age=0; path=/';
          web.document.cookie = '$encoded=; max-age=0; path=/';
        });
        web.document.cookie = '$name=raw; path=/';
        web.document.cookie = '$encoded=encoded; path=/';

        final cookies = await manager.getCookies(url);
        final stored = cookies.singleWhere((cookie) => cookie.name == name);
        await expectLater(manager.setCookie(stored), throwsArgumentError);
        await manager.deleteCookie(name: stored.name, domain: url.host);
        final remaining = web.document.cookie.split('; ');
        expect(remaining.where((pair) => pair.startsWith('$name=')), isEmpty);
        expect(remaining, contains('$encoded=encoded'));
      }
    });

    test('rejects invalid values before writing to document.cookie', () async {
      final name = 'invalid_${DateTime.now().microsecondsSinceEpoch}';
      await expectLater(
        manager.setCookie(
          WebViewCookie(name: name, value: 'a b=c;d', domain: ''),
        ),
        throwsArgumentError,
      );
      expect(web.document.cookie, isNot(contains('$name=')));
    });

    test('preserves browser values outside the write syntax', () async {
      final name = 'raw_${DateTime.now().microsecondsSinceEpoch}';
      const value = '\u00a0a,b\u00a0';
      web.document.cookie = '$name=$value; path=/';
      addTearDown(() => web.document.cookie = '$name=; max-age=0; path=/');

      final cookies = await manager.getCookies(
        Uri.parse(web.window.location.href),
      );
      final stored = cookies.singleWhere((cookie) => cookie.name == name);
      expect(stored.value, value);
      await expectLater(manager.setCookie(stored), throwsArgumentError);
      expect(web.document.cookie, contains('$name=$value'));
    });

    test(
      'rejects invalid cookie names before writing to document.cookie',
      () async {
        await expectLater(
          () => manager.setCookie(
            WebViewCookie(
              name: 'bad name',
              value: 'value',
              domain: '',
              path: '/',
            ),
          ),
          throwsA(isA<ArgumentError>()),
        );
      },
    );

    test(
      'rejects invalid cookie paths before writing to document.cookie',
      () async {
        await expectLater(
          () => manager.setCookie(
            WebViewCookie(
              name: 'valid_name',
              value: 'value',
              domain: '',
              path: 'relative',
            ),
          ),
          throwsA(isA<ArgumentError>()),
        );
      },
    );

    test(
      'rejects invalid cookie domains before writing to document.cookie',
      () async {
        await expectLater(
          () => manager.setCookie(
            WebViewCookie(
              name: 'valid_name',
              value: 'value',
              domain: 'example.com;bad',
              path: '/',
            ),
          ),
          throwsA(isA<ArgumentError>()),
        );
      },
    );

    test('rejects cookie domains outside the current document host', () async {
      await expectLater(
        () => manager.setCookie(
          const WebViewCookie(
            name: 'valid_name',
            value: 'value',
            domain: 'unrelated.invalid',
            path: '/',
          ),
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('returns no cookies for an inaccessible URL context', () async {
      final Uri currentUri = Uri.parse(web.window.location.href);
      final String name =
          'webview_all_unrelated_${DateTime.now().microsecondsSinceEpoch}';
      await manager.setCookie(
        WebViewCookie(name: name, value: 'value', domain: '', path: '/'),
      );
      addTearDown(() {
        web.document.cookie =
            '$name=; expires=Thu, 01 Jan 1970 00:00:00 GMT; path=/';
      });

      expect(
        await manager.getCookies(currentUri.replace(host: 'unrelated.invalid')),
        isEmpty,
      );
      expect(
        await manager.getCookies(currentUri.replace(path: '/another/path')),
        isEmpty,
      );
    });

    test(
      'clears visible cookies and reports whether one was removed',
      () async {
        final String name =
            'webview%26clear_${DateTime.now().microsecondsSinceEpoch}';
        await manager.setCookie(
          WebViewCookie(name: name, value: 'value', domain: '', path: '/'),
        );

        expect(await manager.clearCookies(), isTrue);
        expect(
          await manager.getCookies(Uri.parse(web.window.location.href)),
          isNot(
            contains(
              isA<WebViewCookie>().having(
                (WebViewCookie cookie) => cookie.name,
                'name',
                name,
              ),
            ),
          ),
        );
      },
    );

    test('clears a visible cookie with no name', () async {
      final marker = 'nameless_${DateTime.now().microsecondsSinceEpoch}';
      web.document.cookie = '=$marker; path=/';
      addTearDown(() => web.document.cookie = '=deleted; max-age=0; path=/');
      expect(web.document.cookie, contains(marker));
      expect(await manager.clearCookies(), isTrue);
      expect(web.document.cookie, isNot(contains(marker)));
      expect(await manager.clearCookies(), isFalse);
    });
  });
}
