// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import XCTest

@testable import webview_all_wkwebview

class ObjectProxyAPITests: XCTestCase {
  func testPigeonDefaultConstructor() {
    let registrar = TestProxyApiRegistrar()
    let api = registrar.apiDelegate.pigeonApiNSObject(registrar)

    let instance = try? api.pigeonDelegate.pigeonDefaultConstructor(pigeonApi: api)
    XCTAssertNotNil(instance)
  }

  func testAddObserver() {
    let registrar = TestProxyApiRegistrar()
    let api = registrar.apiDelegate.pigeonApiNSObject(registrar)

    let instance = TestObject()
    let observer = NSObject()
    let keyPath = "myString"
    let options: [KeyValueObservingOptions] = [.newValue]
    try? api.pigeonDelegate.addObserver(
      pigeonApi: api, pigeonInstance: instance, observer: observer, keyPath: keyPath,
      options: options)

    var nativeOptions: NSKeyValueObservingOptions = []
    nativeOptions.insert(.new)

    XCTAssertEqual(instance.addObserverArgs, [observer, keyPath, nativeOptions.rawValue])
  }

  func testRemoveObserver() {
    let registrar = TestProxyApiRegistrar()
    let api = registrar.apiDelegate.pigeonApiNSObject(registrar)

    let instance = TestObject()
    let object = NSObject()
    let keyPath = "myString"
    try? api.pigeonDelegate.removeObserver(
      pigeonApi: api, pigeonInstance: instance, observer: object, keyPath: keyPath)

    XCTAssertEqual(instance.removeObserverArgs, [object, keyPath])
  }

  func testObserveValue() throws {
    let api = TestObjectApi()

    let registrar = TestProxyApiRegistrar()
    let instance = NSObjectImpl(api: api, registrar: registrar)
    let keyPath = "myString"
    let object = NSObject()
    let change = [NSKeyValueChangeKey.indexesKey: -1]
    instance.observeValue(forKeyPath: keyPath, of: object, change: change, context: nil)

    let observation = try XCTUnwrap(api.lastObservation)
    XCTAssertEqual(observation.keyPath, keyPath)
    XCTAssertEqual(observation.object, object)
    XCTAssertEqual(observation.change as? [KeyValueChangeKey: Int], [.indexes: -1])
  }

  func testObservationAfterRegistrarRelease() {
    let api = TestObjectApi()
    let observer: NSObjectImpl
    do {
      let registrar = TestProxyApiRegistrar()
      observer = NSObjectImpl(api: api, registrar: registrar)
    }
    observer.observeValue(forKeyPath: "value", of: nil, change: [.newKey: 1], context: nil)
    XCTAssertNil(api.lastObservation)
  }

  @MainActor func testBackgroundObservationsStopWhenEngineDetaches() async throws {
    let plugin = WebviewAllWKWebViewPlugin(binaryMessenger: TestBinaryMessenger())
    let registrar = try XCTUnwrap(plugin.proxyApiRegistrar)
    let api = TestObjectApi()
    let observer = NSObjectImpl(api: api, registrar: registrar)
    let progress = Progress(totalUnitCount: 32)
    let keyPath = #keyPath(Progress.completedUnitCount)
    progress.addObserver(observer, forKeyPath: keyPath, options: [.new], context: nil)
    defer { progress.removeObserver(observer, forKeyPath: keyPath) }

    let drained = expectation(description: "Main queue processed the observations")
    let detach: @MainActor @Sendable () -> Void = {
      plugin.detachFromEngine(for: TestFlutterPluginRegistrar())
    }
    DispatchQueue.global().async {
      progress.completedUnitCount = 1
      // Queue detach between the first notification and all subsequent notifications.
      DispatchQueue.main.async { detach() }
      for value in 2...progress.totalUnitCount {
        progress.completedUnitCount = value
      }
      DispatchQueue.main.async { drained.fulfill() }
    }

    await fulfillment(of: [drained], timeout: 5)
    XCTAssertTrue(registrar.ignoreCallsToDart)
    XCTAssertEqual(api.lastObservation?.change?[.newValue] as? Int, 1)
  }
}

class TestObject: NSObject {
  var addObserverArgs: [AnyHashable?]? = nil
  var removeObserverArgs: [AnyHashable?]? = nil

  override func addObserver(
    _ observer: NSObject, forKeyPath keyPath: String, options: NSKeyValueObservingOptions = [],
    context: UnsafeMutableRawPointer?
  ) {
    addObserverArgs = [observer, keyPath, options.rawValue]
  }

  override func removeObserver(_ observer: NSObject, forKeyPath keyPath: String) {
    removeObserverArgs = [observer, keyPath]
  }
}

class TestObjectApi: PigeonApiProtocolNSObject {
  private(set) var lastObservation:
    (keyPath: String?, object: NSObject?, change: [KeyValueChangeKey: Any?]?)?

  func observeValue(
    pigeonInstance pigeonInstanceArg: NSObject, keyPath keyPathArg: String?,
    object objectArg: NSObject?, change changeArg: [KeyValueChangeKey: Any?]?,
    completion: @escaping (Result<Void, PigeonError>) -> Void
  ) {
    lastObservation = (keyPathArg, objectArg, changeArg)
    completion(.success(()))
  }
}
