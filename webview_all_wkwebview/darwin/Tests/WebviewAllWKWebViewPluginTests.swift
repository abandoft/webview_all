// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import WebKit
import XCTest

@testable import webview_all_wkwebview

#if os(iOS)
  import Flutter
  import UIKit
#endif

class WebviewAllWKWebViewPluginTests: XCTestCase {
  #if os(iOS)
    @MainActor func testRegisterAddsSeparateGesturePolicyFactories() {
      let registry = TestRegistry()
      WebviewAllWKWebViewPlugin.register(with: registry.registrar)

      let policies = registry.registrar.registeredGesturePolicies
      let prefix = "com.abandoft.webview_all_wkwebview/webview/gesture/"
      XCTAssertEqual(
        policies[prefix + "eager"], FlutterPlatformViewGestureRecognizersBlockingPolicyEager)
      XCTAssertEqual(
        policies[prefix + "waitUntilTouchesEnded"],
        FlutterPlatformViewGestureRecognizersBlockingPolicyWaitUntilTouchesEnded)
      XCTAssertEqual(policies[prefix + "doNotBlockGesture"]?.rawValue, 2)
      XCTAssertEqual(policies.count, 3)
    }

    @MainActor func testRegisterAddsSceneLifeCycleDelegateWhenSupported() {
      let registry = TestRegistry()
      let registrar = registry.registrar(forPlugin: "")!

      WebviewAllWKWebViewPlugin.register(with: registrar)

      let plugin = registry.registrar.plugin!
      XCTAssertEqual(
        registry.registrar.registeredViewType,
        "com.abandoft.webview_all_wkwebview/webview")
      XCTAssertTrue(registry.registrar.sceneDelegate === plugin)
      let sceneLifeCycleProtocol = NSProtocolFromString("FlutterSceneLifeCycleDelegate")
      XCTAssertNotNil(sceneLifeCycleProtocol)
      XCTAssertTrue(plugin.conforms(to: sceneLifeCycleProtocol!))
    }

    @MainActor func testSceneDisconnectKeepsRegistrarUntilEngineDetach() throws {
      let registry = TestRegistry()
      let registrar = try XCTUnwrap(registry.registrar(forPlugin: "webview_all_wkwebview"))
      WebviewAllWKWebViewPlugin.register(with: registrar)

      let plugin = try XCTUnwrap(registry.registrar.plugin)
      let active = try XCTUnwrap(plugin.proxyApiRegistrar)
      let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first)
      let disconnect = NSSelectorFromString("sceneDidDisconnect:")
      if plugin.responds(to: disconnect) {
        _ = plugin.perform(disconnect, with: scene)
      }

      XCTAssertIdentical(plugin.proxyApiRegistrar, active)
      plugin.detachFromEngine(for: registrar)
      XCTAssertNil(plugin.proxyApiRegistrar)
    }

    @MainActor func testTitleObservationStopsAtEngineDetach() {
      let messenger = TestBinaryMessenger()
      let registrar = ObservationRegistrar(binaryMessenger: messenger)
      let plugin = WebviewAllWKWebViewPlugin(binaryMessenger: messenger)
      plugin.proxyApiRegistrar = registrar
      let api = PigeonApiWKWebView(pigeonRegistrar: registrar, delegate: WebViewProxyAPIDelegate())
      let view = WebViewImpl(
        api: api, registrar: registrar, frame: .zero, configuration: WKWebViewConfiguration())
      let title = #keyPath(WKWebView.title)
      view.addObserver(view, forKeyPath: title, options: [.initial, .new], context: nil)
      defer { view.removeObserver(view, forKeyPath: title) }
      XCTAssertEqual(registrar.dispatchCount, 1)

      plugin.detachFromEngine(for: TestRegistry().registrar)
      view.willChangeValue(forKey: title)
      view.didChangeValue(forKey: title)
      XCTAssertEqual(registrar.dispatchCount, 1, "A detached engine received a title observation")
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
}

#if os(iOS)
  private final class ObservationRegistrar: ProxyAPIRegistrar {
    var dispatchCount = 0

    override func dispatchOnMainThread(
      execute work: @escaping (@escaping (String, PigeonError) -> Void) -> Void
    ) {
      dispatchCount += 1
    }
  }
#endif
