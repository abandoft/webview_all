// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';
import 'package:webview_all_wkwebview/src/common/web_kit.g.dart';
import 'package:webview_all_wkwebview/webview_all_wkwebview.dart';

import 'webkit_webview_cookie_manager_test.mocks.dart';

class _CookieStore extends Fake implements WKHTTPCookieStore {
  final cookies = <HTTPCookie>[];
  final deleted = <HTTPCookie>[];

  @override
  Future<List<HTTPCookie>> getAllCookies() async => cookies;

  @override
  Future<void> deleteCookie(HTTPCookie cookie) async => deleted.add(cookie);
}

@GenerateMocks(<Type>[WKWebsiteDataStore, WKHTTPCookieStore, HTTPCookie])
void main() {
  WidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    PigeonOverrides.pigeon_reset();
  });

  group('WebKitWebViewCookieManager', () {
    test('clearCookies', () {
      final mockWKWebsiteDataStore = MockWKWebsiteDataStore();

      PigeonOverrides.wKWebsiteDataStore_defaultDataStore =
          mockWKWebsiteDataStore;
      final manager = WebKitWebViewCookieManager(
        WebKitWebViewCookieManagerCreationParams(),
      );

      when(
        mockWKWebsiteDataStore.removeDataOfTypes(<WebsiteDataType>[
          WebsiteDataType.cookies,
        ], 0.0),
      ).thenAnswer((_) => Future<bool>.value(true));
      expect(manager.clearCookies(), completion(true));

      when(
        mockWKWebsiteDataStore.removeDataOfTypes(<WebsiteDataType>[
          WebsiteDataType.cookies,
        ], 0.0),
      ).thenAnswer((_) => Future<bool>.value(false));
      expect(manager.clearCookies(), completion(false));
    });

    test('setCookie', () async {
      final mockWKWebsiteDataStore = MockWKWebsiteDataStore();

      final mockCookieStore = MockWKHTTPCookieStore();
      when(mockWKWebsiteDataStore.httpCookieStore).thenReturn(mockCookieStore);

      Map<HttpCookiePropertyKey, Object?>? cookieProperties;
      final cookie = HTTPCookie.pigeon_detached();

      PigeonOverrides.wKWebsiteDataStore_defaultDataStore =
          mockWKWebsiteDataStore;
      PigeonOverrides.hTTPCookie_new =
          ({
            required Map<HttpCookiePropertyKey, Object> properties,
            dynamic observeValue,
          }) {
            cookieProperties = properties;
            return cookie;
          };
      final manager = WebKitWebViewCookieManager(
        WebKitWebViewCookieManagerCreationParams(),
      );

      await manager.setCookie(
        const WebViewCookie(name: 'a', value: 'b', domain: 'c', path: '/d'),
      );

      verify(mockCookieStore.setCookie(cookie));
      expect(cookieProperties, <HttpCookiePropertyKey, Object>{
        HttpCookiePropertyKey.name: 'a',
        HttpCookiePropertyKey.value: 'b',
        HttpCookiePropertyKey.domain: 'c',
        HttpCookiePropertyKey.path: '/d',
      });
    });

    test('setCookie throws argument error with invalid path', () async {
      final mockWKWebsiteDataStore = MockWKWebsiteDataStore();

      final mockCookieStore = MockWKHTTPCookieStore();
      when(mockWKWebsiteDataStore.httpCookieStore).thenReturn(mockCookieStore);

      PigeonOverrides.wKWebsiteDataStore_defaultDataStore =
          mockWKWebsiteDataStore;
      final manager = WebKitWebViewCookieManager(
        WebKitWebViewCookieManagerCreationParams(),
      );

      expect(
        () => manager.setCookie(
          WebViewCookie(
            name: 'a',
            value: 'b',
            domain: 'c',
            path: String.fromCharCode(0x1F),
          ),
        ),
        throwsArgumentError,
      );
    });

    test(
      'deletes only the matching stored cookie, including its scope',
      () async {
        final dataStore = MockWKWebsiteDataStore();
        final store = _CookieStore();
        when(dataStore.httpCookieStore).thenReturn(store);
        PigeonOverrides.wKWebsiteDataStore_defaultDataStore = dataStore;
        final manager = WebKitWebViewCookieManager(
          WebKitWebViewCookieManagerCreationParams(),
        );
        HTTPCookie stored(String name, String domain, String path) {
          final cookie = MockHTTPCookie();
          when(cookie.getProperties()).thenAnswer(
            (_) async => {
              HttpCookiePropertyKey.name: name,
              HttpCookiePropertyKey.domain: domain,
              HttpCookiePropertyKey.path: path,
            },
          );
          return cookie;
        }

        final target = stored('id_中', '.example.test', '/account');
        store.cookies.addAll([
          target,
          stored('id_%E4%B8%AD', '.example.test', '/account'),
          stored('id_中', 'example.test', '/account'),
          stored('id_中', '.example.test', '/'),
        ]);
        await manager.deleteCookie(
          name: 'id_中',
          domain: '.example.test',
          path: '/account',
        );
        expect(store.deleted, [target]);
      },
    );

    test('getAllCookies returns cookies correctly', () async {
      final mockWKWebsiteDataStore = MockWKWebsiteDataStore();
      final mockCookieStore = MockWKHTTPCookieStore();

      when(mockWKWebsiteDataStore.httpCookieStore).thenReturn(mockCookieStore);

      // Mock cookies returned by the cookie store
      final mockCookie1 = MockHTTPCookie();
      final mockCookie2 = MockHTTPCookie();
      final mockCookie3 = MockHTTPCookie();

      when(mockCookie1.getProperties()).thenAnswer(
        (_) async => <HttpCookiePropertyKey, Object>{
          HttpCookiePropertyKey.name: 'cookie1',
          HttpCookiePropertyKey.value: 'value1',
          HttpCookiePropertyKey.domain: 'flutter.dev',
          HttpCookiePropertyKey.path: '/',
        },
      );

      when(mockCookie2.getProperties()).thenAnswer(
        (_) async => <HttpCookiePropertyKey, Object>{
          HttpCookiePropertyKey.name: 'cookie2',
          HttpCookiePropertyKey.value: 'value2',
          HttpCookiePropertyKey.domain: 'flutter.dev',
          HttpCookiePropertyKey.path: '/path',
        },
      );

      when(mockCookie3.getProperties()).thenAnswer(
        (_) async => <HttpCookiePropertyKey, Object>{
          HttpCookiePropertyKey.name: 'cookie3',
          HttpCookiePropertyKey.value: 'value3',
          HttpCookiePropertyKey.domain: '.flutter.dev',
          HttpCookiePropertyKey.path: '/path',
        },
      );

      when(
        mockCookieStore.getAllCookies(),
      ).thenAnswer((_) async => [mockCookie1, mockCookie2, mockCookie3]);

      PigeonOverrides.wKWebsiteDataStore_defaultDataStore =
          mockWKWebsiteDataStore;

      final manager = WebKitWebViewCookieManager(
        WebKitWebViewCookieManagerCreationParams(),
      );

      final List<WebViewCookie> cookies = await manager.getCookies(
        Uri.parse('https://flutter.dev/path'),
      );

      expect(cookies.length, 3);

      expect(cookies[0].name, 'cookie1');
      expect(cookies[0].value, 'value1');
      expect(cookies[0].domain, 'flutter.dev');
      expect(cookies[0].path, '/');

      expect(cookies[1].name, 'cookie2');
      expect(cookies[1].value, 'value2');
      expect(cookies[1].domain, 'flutter.dev');
      expect(cookies[1].path, '/path');

      final List<WebViewCookie> cookiesWww = await manager.getCookies(
        Uri.parse('https://www.flutter.dev/path'),
      );

      expect(cookiesWww.length, 1);
      expect(cookiesWww.single.name, 'cookie3');
      expect(
        (await manager.getCookies(
          Uri.parse('https://flutter.dev/'),
        )).map((cookie) => cookie.name),
        ['cookie1'],
      );

      expect(cookiesWww.single.name, 'cookie3');
      expect(cookiesWww.single.value, 'value3');
      expect(cookiesWww.single.domain, '.flutter.dev');
      expect(cookiesWww.single.path, '/path');
    });
  });
}
