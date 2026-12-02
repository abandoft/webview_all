// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import XCTest

@testable import webview_all_wkwebview

class ProxyAPIRegistrarTests: XCTestCase {
  @MainActor func testIgnoresRepliesAfterDetachWithLiveRegistrar() {
    let registrar = TestProxyApiRegistrar()
    var replies = 0
    let reply = registrar.replyWhileAttached { (_: Result<Void, Error>) in replies += 1 }

    reply(.success(()))
    registrar.ignoreCallsToDart = true
    withExtendedLifetime(registrar) {
      reply(.success(()))
    }

    XCTAssertEqual(replies, 1)
  }

  func testLogFlutterMethodFailureDoesNotThrowAnError() {
    let registrar = TestProxyApiRegistrar()

    XCTExpectFailure("Method should log a message and not throw an error.") {
      XCTAssertThrowsError(
        registrar.logFlutterMethodFailure(
          PigeonError(code: "code", message: "message", details: nil), methodName: "aMethod"))
    }
  }
}
