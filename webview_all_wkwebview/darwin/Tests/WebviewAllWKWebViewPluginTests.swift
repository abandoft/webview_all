// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import WebKit
import XCTest

@testable import webview_all_wkwebview

#if os(iOS)
  import Flutter
  import UIKit
#elseif os(macOS)
  import FlutterMacOS
#endif

class WebviewAllWKWebViewPluginTests: XCTestCase {
  #if os(iOS)
    @MainActor func testRegisterAddsSeparateGesturePolicyFactories() {
      let registry = TestRegistry()
      WebviewAllWKWebViewPlugin.register(with: registry.registrar)

      let policies = registry.registrar.registeredGesturePolicies
      let prefix = "com.abandoft.webview_all_wkwebview/webview/gesture/"
      XCTAssertEqual(
        registry.registrar.registeredViewType, "com.abandoft.webview_all_wkwebview/webview")
      XCTAssertEqual(
        policies[prefix + "eager"], FlutterPlatformViewGestureRecognizersBlockingPolicyEager)
      XCTAssertEqual(
        policies[prefix + "waitUntilTouchesEnded"],
        FlutterPlatformViewGestureRecognizersBlockingPolicyWaitUntilTouchesEnded)
      XCTAssertEqual(policies[prefix + "doNotBlockGesture"]?.rawValue, 2)
      XCTAssertEqual(policies.count, 3)
    }

    @MainActor func testNewWebViewCanEvaluateJavaScriptAfterSceneDisconnect() async throws {
      let messenger = LifecycleMessenger()
      let registrar = TestFlutterPluginRegistrar(binaryMessenger: messenger)
      WebviewAllWKWebViewPlugin.register(with: registrar)
      let plugin = try XCTUnwrap(registrar.plugin)
      let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first)
      registrar.sceneDelegate?.sceneDidDisconnect?(scene)
      // A native host built against an older release can still send the selector directly.
      let disconnect = #selector(UISceneDelegate.sceneDidDisconnect(_:))
      guard plugin.responds(to: disconnect) else { return XCTFail("Missing sceneDidDisconnect:") }
      _ = plugin.perform(disconnect, with: scene)

      let active = try XCTUnwrap(plugin.proxyApiRegistrar)
      let prefix = "com.abandoft.pigeon.webview_all_wkwebview.UIViewWKWebView."
      let create = try XCTUnwrap(messenger.handlers[prefix + "pigeon_defaultConstructor"])
      let evaluate = try XCTUnwrap(messenger.handlers[prefix + "evaluateJavaScript"])
      let configuration = WKWebViewConfiguration()
      active.instanceManager.addDartCreatedInstance(configuration, withIdentifier: 1)
      let viewID: Int64 = 2
      let created = expectation(description: "WebView created")
      create(active.codec.encode([viewID, configuration])) { _ in created.fulfill() }
      await fulfillment(of: [created], timeout: 5)

      let view: WKWebView? = active.instanceManager.instance(forIdentifier: viewID)
      let webView = try XCTUnwrap(view)
      let evaluated = expectation(description: "JavaScript result received")
      evaluate(active.codec.encode([webView, "6 * 7"])) { data in
        let result = data.flatMap { active.codec.decode($0) as? [NSNumber] }
        XCTAssertEqual(result?.first?.intValue, 42)
        evaluated.fulfill()
      }
      await fulfillment(of: [evaluated], timeout: 5)

      plugin.detachFromEngine(for: registrar)
      XCTAssertNil(messenger.handlers[prefix + "evaluateJavaScript"])
      XCTAssertNil(plugin.proxyApiRegistrar)
    }

    func testApplicationTerminationReleasesTheInstanceManager() {
      let plugin = WebviewAllWKWebViewPlugin(binaryMessenger: TestBinaryMessenger())
      let view = UIView()
      _ = plugin.proxyApiRegistrar!.instanceManager.addHostCreatedInstance(view)

      (plugin as FlutterApplicationLifeCycleDelegate).applicationWillTerminate!(
        UIApplication.shared)

      XCTAssertNil(plugin.proxyApiRegistrar)

      // Application and engine lifecycle callbacks may race during shutdown.
      // A repeated callback must remain harmless.
      (plugin as FlutterApplicationLifeCycleDelegate).applicationWillTerminate!(
        UIApplication.shared)
      XCTAssertNil(plugin.proxyApiRegistrar)
    }
  #endif

  @MainActor func testTitleNotificationsStopWhenTheEngineDetaches() async throws {
    let messenger = LifecycleMessenger()
    let plugin = WebviewAllWKWebViewPlugin(binaryMessenger: messenger)
    weak var releasedRegistrar: ProxyAPIRegistrar?
    let view: WebViewImpl
    do {
      let registrar = try XCTUnwrap(plugin.proxyApiRegistrar)
      releasedRegistrar = registrar
      view = WebViewImpl(
        api: registrar.apiDelegate.pigeonApiWKWebView(registrar), registrar: registrar,
        frame: .zero, configuration: WKWebViewConfiguration())
      registrar.instanceManager.addDartCreatedInstance(view, withIdentifier: 1)
    }

    let observed = expectation(description: "Title notification sent to Dart")
    var titleMessages = 0
    messenger.didSend = { channel in
      if channel == "com.abandoft.pigeon.webview_all_wkwebview.NSObject.observeValue" {
        titleMessages += 1
        if titleMessages == 1 { observed.fulfill() }
      }
    }
    let title = #keyPath(WKWebView.title)
    func notifyTitleChange() {
      view.willChangeValue(forKey: title)
      view.didChangeValue(forKey: title)
    }
    view.addObserver(view, forKeyPath: title, options: [.initial, .new], context: nil)
    defer { view.removeObserver(view, forKeyPath: title) }
    await fulfillment(of: [observed], timeout: 5)

    notifyTitleChange()
    plugin.detachFromEngine(for: TestFlutterPluginRegistrar())
    await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    XCTAssertNil(releasedRegistrar)
    notifyTitleChange()
    XCTAssertEqual(titleMessages, 1)
  }
}

private final class LifecycleMessenger: TestBinaryMessenger {
  var didSend: ((String) -> Void)?
  private(set) var handlers: [String: FlutterBinaryMessageHandler] = [:]

  override func setMessageHandlerOnChannel(
    _ channel: String, binaryMessageHandler handler: FlutterBinaryMessageHandler? = nil
  ) -> FlutterBinaryMessengerConnection {
    handlers[channel] = handler
    return 0
  }

  override func send(
    onChannel channel: String, message: Data?, binaryReply callback: FlutterBinaryReply? = nil
  ) {
    didSend?(channel)
    callback?(FlutterStandardMessageCodec.sharedInstance().encode([NSNull()]))
  }
}
