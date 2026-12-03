// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import WebKit
import XCTest

@testable import webview_all_wkwebview

class ScriptMessageHandlerProxyAPITests: XCTestCase {
  func testPigeonDefaultConstructor() {
    let registrar = TestProxyApiRegistrar()
    let api = registrar.apiDelegate.pigeonApiWKScriptMessageHandler(registrar)

    let instance = try? api.pigeonDelegate.pigeonDefaultConstructor(pigeonApi: api)
    XCTAssertNotNil(instance)
  }

  @MainActor func testDidReceiveScriptMessage() {
    let api = TestScriptMessageHandlerApi()
    let registrar = TestProxyApiRegistrar()
    let instance = ScriptMessageHandlerImpl(api: api, registrar: registrar)
    let controller = WKUserContentController()
    let message = WKScriptMessage()

    instance.userContentController(controller, didReceive: message)

    XCTAssertEqual(api.didReceiveScriptMessageArgs, [controller, message])
  }

  @MainActor func testRegisteredHandlerDropsMessagesAfterEngineDetach() async throws {
    let api = TestScriptMessageHandlerApi()
    let plugin = WebviewAllWKWebViewPlugin(binaryMessenger: TestBinaryMessenger())
    let configuration = WKWebViewConfiguration()
    let controller = configuration.userContentController
    let delivered = expectation(description: "WebKit delivered the late script message")
    weak var releasedRegistrar: ProxyAPIRegistrar?
    do {
      let registrar = try XCTUnwrap(plugin.proxyApiRegistrar)
      releasedRegistrar = registrar
      let handler = ObservedScriptMessageHandler(api: api, registrar: registrar)
      controller.add(handler, name: "events")
      handler.userContentController(controller, didReceive: WKScriptMessage())
      handler.onReceive = { delivered.fulfill() }
    }
    let view = WKWebView(frame: .zero, configuration: configuration)
    defer { controller.removeScriptMessageHandler(forName: "events") }

    plugin.detachFromEngine(for: TestFlutterPluginRegistrar())
    // Let the message queued before detach reach the main thread.
    await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    XCTAssertNil(releasedRegistrar)
    _ = try await view.evaluateJavaScript(
      "window.webkit.messageHandlers.events.postMessage('late'); true")
    await fulfillment(of: [delivered], timeout: 5)
    XCTAssertNil(api.didReceiveScriptMessageArgs)
  }
}

private final class ObservedScriptMessageHandler: ScriptMessageHandlerImpl {
  var onReceive: (() -> Void)?

  override func userContentController(
    _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
  ) {
    super.userContentController(userContentController, didReceive: message)
    onReceive?()
  }
}

class TestScriptMessageHandlerApi: PigeonApiProtocolWKScriptMessageHandler {
  var didReceiveScriptMessageArgs: [AnyHashable?]? = nil

  func didReceiveScriptMessage(
    pigeonInstance pigeonInstanceArg: WKScriptMessageHandler,
    controller controllerArg: WKUserContentController, message messageArg: WKScriptMessage,
    completion: @escaping (Result<Void, PigeonError>) -> Void
  ) {
    didReceiveScriptMessageArgs = [controllerArg, messageArg]
  }
}
