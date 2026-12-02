// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import WebKit
import XCTest

@testable import webview_all_wkwebview

class HTTPCookieStoreProxyAPITests: XCTestCase {
  @MainActor func testSetCookie() {
    let registrar = TestProxyApiRegistrar()
    let api = registrar.apiDelegate.pigeonApiWKHTTPCookieStore(registrar)

    let instance: TestCookieStore? = TestCookieStore.customInit()
    let cookie = HTTPCookie(properties: [
      .name: "foo", .value: "bar", .domain: "http://google.com",
      .path: "/anything",
    ])!

    let expect = expectation(description: "Wait for setCookie.")
    api.pigeonDelegate.setCookie(
      pigeonApi: api,
      pigeonInstance: instance!,
      cookie: cookie
    ) {
      result in
      switch result {
      case .success(_):
        XCTAssertEqual(instance!.setCookieArg, cookie)
      case .failure(let error):
        XCTFail("\(error)")
      }
      expect.fulfill()
    }

    wait(for: [expect], timeout: 1.0)
  }

  @MainActor func testGetCookies() {
    let registrar = TestProxyApiRegistrar()
    let api = registrar.apiDelegate.pigeonApiWKHTTPCookieStore(registrar)

    let cookie1 = HTTPCookie(properties: [
      .name: "foo", .value: "bar", .domain: "google.com", .path: "/",
    ])!
    let cookie2 = HTTPCookie(properties: [
      .name: "baz", .value: "qux", .domain: "example.com", .path: "/",
    ])!

    let instance: TestCookieStore? = TestCookieStore.customInit()
    instance!.allCookies = [cookie1, cookie2]

    // Test fetching all cookies
    let expectAll = expectation(description: "Wait for getAllCookies.")
    api.pigeonDelegate.getAllCookies(
      pigeonApi: api,
      pigeonInstance: instance!
    ) { result in
      switch result {
      case .success(let cookies):
        XCTAssertEqual(cookies.count, 2)
        XCTAssertTrue(cookies.contains(cookie1))
        XCTAssertTrue(cookies.contains(cookie2))
      case .failure(let error):
        XCTFail("\(error)")
      }
      expectAll.fulfill()
    }

    wait(for: [expectAll], timeout: 1.0)
  }

  @MainActor func testGetCookiesDropsReplyAfterDetach() {
    var registrar: ProxyAPIRegistrar? = TestProxyApiRegistrar()
    weak var releasedRegistrar: ProxyAPIRegistrar?
    releasedRegistrar = registrar
    let api = registrar!.apiDelegate.pigeonApiWKHTTPCookieStore(registrar!)
    let instance = TestCookieStore.customInit()
    instance.allCookies = []

    var replied = false
    api.pigeonDelegate.getAllCookies(pigeonApi: api, pigeonInstance: instance) { _ in
      replied = true
    }
    registrar?.ignoreCallsToDart = true
    registrar = nil
    XCTAssertNil(releasedRegistrar)

    let completed = expectation(description: "The pending cookie read has finished")
    DispatchQueue.main.async { completed.fulfill() }
    wait(for: [completed], timeout: 1)
    XCTAssertFalse(replied)
  }
}

class TestCookieStore: WKHTTPCookieStore {
  var setCookieArg: HTTPCookie? = nil
  var allCookies: [HTTPCookie] = []

  // Workaround to subclass an Objective-C class that has an `init` constructor with NS_UNAVAILABLE
  static func customInit() -> TestCookieStore {
    let instance =
      TestCookieStore.perform(NSSelectorFromString("new"))
      .takeRetainedValue() as! TestCookieStore
    return instance
  }

  #if compiler(>=6.0)
    public override func setCookie(
      _ cookie: HTTPCookie,
      completionHandler: (@MainActor () -> Void)? = nil
    ) {
      setCookieArg = cookie
      DispatchQueue.main.async {
        completionHandler?()
      }
    }
  #else
    public override func setCookie(
      _ cookie: HTTPCookie,
      completionHandler: (() -> Void)? = nil
    ) {
      setCookieArg = cookie
      DispatchQueue.main.async {
        completionHandler?()
      }
    }
  #endif

  override func getAllCookies(
    _ completionHandler: @escaping @MainActor ([HTTPCookie]) -> Void
  ) {
    DispatchQueue.main.async {
      completionHandler(self.allCookies)
    }
  }
}
