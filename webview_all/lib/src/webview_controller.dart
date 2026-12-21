// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dart:async';
import 'dart:ui' show Color, Offset;

import 'package:flutter/foundation.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart';

import 'navigation_delegate.dart';
import 'webview_widget.dart';

/// Controls a WebView provided by the host platform.
///
/// Pass this to a [WebViewWidget] to display the WebView. Native platform
/// implementations can also load content and execute JavaScript without a
/// widget when an offscreen WebView is required.
///
/// A [WebViewController] can only be used by a single [WebViewWidget] at a
/// time.
///
/// ## Platform-Specific Features
/// This class contains an underlying implementation provided by the current
/// platform. Once a platform implementation is imported, the examples below
/// can be followed to use features provided by a platform's implementation.
///
/// {@macro webview_flutter.WebViewController.fromPlatformCreationParams}
///
/// Below is an example of accessing the platform-specific implementation for
/// iOS and Android:
///
/// ```dart
/// final WebViewController webViewController = WebViewController();
///
/// if (WebViewPlatform.instance is WebKitWebViewPlatform) {
///   final WebKitWebViewController webKitController =
///       webViewController.platform as WebKitWebViewController;
/// } else if (WebViewPlatform.instance is AndroidWebViewPlatform) {
///   final AndroidWebViewController androidController =
///       webViewController.platform as AndroidWebViewController;
/// }
/// ```
class WebViewController {
  /// Sets native absolute page zoom, where 1.0 is 100%.
  ///
  /// Accepts finite factors from 0.25 to 5.0. Engine layout and rounding differ.
  /// This is independent of [enableZoom] and text-only zoom. Unsupported engines,
  /// invalid values and native failures warn and return false. A failed result
  /// does not confirm native state. No CSS or pinch-zoom substitute is applied.
  /// Query [getBrowserCapabilities] for support.
  Future<bool> setPageZoom(double factor) => platform.setPageZoom(factor);

  Future<WebViewNetworkCapabilities> getNetworkCapabilities() =>
      platform.getNetworkCapabilities();
  Future<bool> setContentRules(List<WebViewContentRule> rules) =>
      platform.setContentRules(rules);
  Future<bool> setRequestDelegate(WebViewRequestDelegate? delegate) =>
      platform.setRequestDelegate(delegate);
  Future<bool> setCustomSchemeDelegate(WebViewResourceDelegate? delegate) =>
      platform.setCustomSchemeDelegate(delegate);
  Future<Uint8List?> createArchive({required WebViewArchiveFormat format}) =>
      platform.createArchive(format: format);
  Future<bool> setContextMenuEnabled(bool enabled) =>
      platform.setContextMenuEnabled(enabled);
  Future<bool> setAudioMuted(bool muted) => platform.setAudioMuted(muted);
  Future<bool> pauseMedia() => platform.pauseMedia();
  Future<bool> setMediaPlaybackSuspended(bool suspended) =>
      platform.setMediaPlaybackSuspended(suspended);
  Future<WebViewPrintJob?> printPage({String jobName = 'Web page'}) =>
      platform.printPage(jobName: jobName);
  Future<bool> clearNavigationHistory() => platform.clearNavigationHistory();
  Future<WebViewNavigationState?> saveNavigationState() =>
      platform.saveNavigationState();
  Future<bool> restoreNavigationState(WebViewNavigationState state) =>
      platform.restoreNavigationState(state);

  /// Receives native fullscreen events. The app owns fullscreen layout and UI.
  Future<void> setFullscreenDelegate(WebViewFullscreenDelegate? delegate) =>
      platform.setFullscreenDelegate(delegate);

  Future<bool> exitFullscreen() => platform.exitFullscreen();

  /// Reports engine failures and the available recovery action; never reloads.
  Future<void> setOnProcessFailed(
    FutureOr<void> Function(WebViewProcessFailure)? callback,
  ) => platform.setOnProcessFailed(callback);

  /// Handles native popup requests. Use request.createController(), configure
  /// the child, then await request.attach(child) before displaying it. The app
  /// owns its UI and lifetime. Returning without attaching rejects the popup. Null restores the
  /// configured popup policy; deny always takes priority.
  Future<void> setNewWindowDelegate(
    FutureOr<void> Function(WebViewNewWindowRequest<WebViewController>)?
    delegate,
  ) => platform.setNewWindowDelegate(
    delegate == null
        ? null
        : (request) => delegate(
            request.map(
              (controller) => controller.platform,
              fromPlatform: WebViewController.fromPlatform,
            ),
          ),
  );

  /// Called when a child page requests window.close; remove and dispose its view.
  Future<void> setOnWindowCloseRequested(VoidCallback? callback) =>
      platform.setOnWindowCloseRequested(callback);

  /// Captures the native page viewport as PNG, excluding Flutter overlays.
  /// Wait until page layout has settled. Unsupported engines warn and return null.
  Future<Uint8List?> takeScreenshot({
    WebViewScreenshotOptions options = const WebViewScreenshotOptions(),
  }) => platform.takeScreenshot(options: options);

  /// Returns PDF bytes using native layout defaults. Pagination can vary between
  /// engines. Unsupported engines warn and return null; the app saves the data.
  Future<Uint8List?> createPdf({WebViewPdfOptions? options}) =>
      platform.createPdf(options: options);

  /// Queries browser operations available in the current engine and document.
  Future<WebViewBrowserCapabilities> getBrowserCapabilities() =>
      platform.getBrowserCapabilities();

  /// Stops loading and cancels pending plugin-managed navigation requests.
  ///
  /// Does not cancel a download that the application has already accepted.
  Future<void> stopLoading() => platform.stopLoading();

  /// Returns a snapshot of this view's back/forward list, or null if unavailable.
  Future<WebViewNavigationHistory?> getNavigationHistory() =>
      platform.getNavigationHistory();

  /// Navigates to an index in the current history; returns false if unavailable
  /// or out of range. Query history again after navigation changes the list.
  Future<bool> goToHistoryIndex(int index) => platform.goToHistoryIndex(index);

  /// Finds rendered text. Repeating the same query advances the selected match.
  ///
  /// An empty query clears matches. Unsupported options warn and return null;
  /// inspect [getBrowserCapabilities] for support. Match counts and the selected
  /// index are null when the engine cannot report them.
  Future<WebViewFindResult?> findText(
    String text, {
    bool forward = true,
    bool caseSensitive = false,
    bool wrapAround = true,
  }) => platform.findText(
    text,
    forward: forward,
    caseSensitive: caseSensitive,
    wrapAround: wrapAround,
  );

  /// Clears text-search state and highlights when supported.
  Future<void> clearFindMatches() => platform.clearFindMatches();

  /// Sets how requests to open another browsing window are handled.
  ///
  /// Unsupported policies warn and leave the current policy in place.
  Future<void> setPopupPolicy(WebViewPopupWindowPolicy policy) =>
      platform.setPopupPolicy(policy);

  /// Handles file inputs; return an empty list to cancel a request.
  ///
  /// Passing null restores platform defaults. Unsupported platforms warn;
  /// available request metadata varies by engine.
  Future<void> setFileSelector(WebViewFileSelector? selector) =>
      platform.setFileSelector(selector);

  /// Changes whether media playback requires a user gesture when supported.
  ///
  /// On Apple platforms, choose [WebViewMediaPlaybackPolicy] at creation.
  /// Browser, site and operating-system autoplay restrictions still apply.
  Future<void> setMediaPlaybackRequiresUserGesture(bool require) =>
      platform.setMediaPlaybackRequiresUserGesture(require);

  /// Features supported by application resource URLs on this platform.
  WebViewResourceCapabilities get resourceCapabilities =>
      platform.resourceCapabilities;

  /// Serves application resources for URLs issued by [getResourceUri].
  /// Set [WebViewResourceDelegate.originId] only for trusted pages that
  /// should share website data across controllers in the same profile.
  ///
  /// Defaults to disabled. Returning null from the delegate produces a 404;
  /// ordinary network requests keep their existing behavior. Removing or
  /// replacing the delegate cancels pending callbacks and Dart body streams.
  Future<void> setResourceDelegate(WebViewResourceDelegate? delegate) =>
      platform.setResourceDelegate(delegate);

  /// Returns a controller-scoped URL for a resource path, or null on Web.
  ///
  /// Install a delegate first. Treat the returned URL as opaque: its scheme and
  /// host are platform-dependent. A stable origin can be reused by another
  /// controller, which must install its own delegate.
  /// Pass an unescaped path; literal percent signs are encoded automatically.
  Uri? getResourceUri(String path) => platform.getResourceUri(path);

  /// Sets download handling without creating a download UI. Available actions
  /// are advertised on each request. Web iframe downloads may be browser-owned
  /// and cannot all be observed. Pass null to restore existing platform behavior.
  /// Updating the delegate cancels unanswered requests; accepted downloads keep
  /// reporting to their original delegate until completion or controller disposal.
  Future<void> setDownloadDelegate(WebViewDownloadDelegate? delegate) =>
      platform.setDownloadDelegate(delegate);

  /// Constructs a [WebViewController].
  ///
  /// {@template webview_fluttter.WebViewController.constructor}
  /// `onPermissionRequest`: A callback that notifies the host application that
  /// web content is requesting permission to access the specified resources.
  /// To grant access for a device resource, most platforms will need to update
  /// their app configurations for the relevant system resource.
  ///
  /// For Android, you will need to update your `AndroidManifest.xml`. See
  /// https://developer.android.com/training/permissions/declaring
  ///
  /// For iOS, you will need to update your `Info.plist`. See
  /// https://developer.apple.com/documentation/uikit/protecting_the_user_s_privacy/requesting_access_to_protected_resources?language=objc.
  /// {@endtemplate}
  ///
  /// See [WebViewController.fromPlatformCreationParams] for setting parameters
  /// for a specific platform.
  ///
  /// [mediaPlaybackPolicy] applies at creation where supported. Null preserves
  /// engine defaults; query [getBrowserCapabilities] for runtime support.
  WebViewController({
    WebViewMediaPlaybackPolicy? mediaPlaybackPolicy,
    void Function(WebViewPermissionRequest request)? onPermissionRequest,
  }) : this.fromPlatformCreationParams(
         PlatformWebViewControllerCreationParams(
           mediaPlaybackPolicy: mediaPlaybackPolicy,
         ),
         onPermissionRequest: onPermissionRequest,
       );

  /// Constructs a [WebViewController] from creation params for a specific
  /// platform.
  ///
  /// {@macro webview_fluttter.WebViewController.constructor}
  ///
  /// {@template webview_flutter.WebViewController.fromPlatformCreationParams}
  /// Below is an example of setting platform-specific creation parameters for
  /// iOS and Android:
  ///
  /// ```dart
  /// PlatformWebViewControllerCreationParams params =
  ///     const PlatformWebViewControllerCreationParams();
  ///
  /// if (WebViewPlatform.instance is WebKitWebViewPlatform) {
  ///   params = WebKitWebViewControllerCreationParams
  ///       .fromPlatformWebViewControllerCreationParams(
  ///     params,
  ///   );
  /// } else if (WebViewPlatform.instance is AndroidWebViewPlatform) {
  ///   params = AndroidWebViewControllerCreationParams
  ///       .fromPlatformWebViewControllerCreationParams(
  ///     params,
  ///   );
  /// }
  ///
  /// final WebViewController webViewController =
  ///     WebViewController.fromPlatformCreationParams(
  ///   params,
  /// );
  /// ```
  /// {@endtemplate}
  WebViewController.fromPlatformCreationParams(
    PlatformWebViewControllerCreationParams params, {
    void Function(WebViewPermissionRequest request)? onPermissionRequest,
  }) : this.fromPlatform(
         PlatformWebViewController(params),
         onPermissionRequest: onPermissionRequest,
       );

  /// Constructs a [WebViewController] from a specific platform implementation.
  ///
  /// {@macro webview_fluttter.WebViewController.constructor}
  WebViewController.fromPlatform(
    this.platform, {
    void Function(WebViewPermissionRequest request)? onPermissionRequest,
  }) {
    if (onPermissionRequest != null) {
      platform.setOnPlatformPermissionRequest((
        PlatformWebViewPermissionRequest request,
      ) {
        onPermissionRequest(
          WebViewPermissionRequest._(request, types: request.types),
        );
      });
    }
  }

  /// Implementation of [PlatformWebViewController] for the current platform.
  final PlatformWebViewController platform;

  /// Loads the file located on the specified [absoluteFilePath].
  ///
  /// The [absoluteFilePath] parameter should contain the absolute path to the
  /// file as it is stored on the device. For example:
  /// `/Users/username/Documents/www/index.html`.
  ///
  /// Throws a `PlatformException` if the [absoluteFilePath] does not exist.
  Future<void> loadFile(String absoluteFilePath) {
    return platform.loadFile(absoluteFilePath);
  }

  /// Loads the Flutter asset specified in the pubspec.yaml file.
  ///
  /// Throws a `PlatformException` if [key] is not part of the specified assets
  /// in the pubspec.yaml file.
  Future<void> loadFlutterAsset(String key) {
    assert(key.isNotEmpty);
    return platform.loadFlutterAsset(key);
  }

  /// Loads the supplied HTML string.
  ///
  /// The [baseUrl] parameter is used when resolving relative URLs within the
  /// HTML string.
  Future<void> loadHtmlString(String html, {String? baseUrl}) {
    assert(html.isNotEmpty);
    return platform.loadHtmlString(html, baseUrl: baseUrl);
  }

  /// Makes a specific HTTP request and loads the response in the webview.
  ///
  /// [method] must be one of the supported HTTP methods in [LoadRequestMethod].
  ///
  /// If [headers] is not empty, its key-value pairs will be added as the
  /// headers for the request.
  ///
  /// If [body] is not null, it will be added as the body for the request.
  ///
  /// Throws an ArgumentError if [uri] has an empty scheme.
  Future<void> loadRequest(
    Uri uri, {
    LoadRequestMethod method = LoadRequestMethod.get,
    Map<String, String> headers = const <String, String>{},
    Uint8List? body,
  }) {
    if (uri.scheme.isEmpty) {
      throw ArgumentError('Missing scheme in uri: $uri');
    }
    return platform.loadRequest(
      LoadRequestParams(uri: uri, method: method, headers: headers, body: body),
    );
  }

  /// Returns the current URL that the WebView is displaying.
  ///
  /// If no URL was ever loaded, returns `null`.
  Future<String?> currentUrl() {
    return platform.currentUrl();
  }

  /// Checks whether there's a back history item.
  Future<bool> canGoBack() {
    return platform.canGoBack();
  }

  /// Checks whether there's a forward history item.
  Future<bool> canGoForward() {
    return platform.canGoForward();
  }

  /// Goes back in the history of this WebView.
  ///
  /// If there is no back history item this is a no-op.
  Future<void> goBack() {
    return platform.goBack();
  }

  /// Goes forward in the history of this WebView.
  ///
  /// If there is no forward history item this is a no-op.
  Future<void> goForward() {
    return platform.goForward();
  }

  /// Reloads the current URL.
  Future<void> reload() {
    return platform.reload();
  }

  /// Sets the [NavigationDelegate] containing the callback methods that are
  /// called during navigation events.
  Future<void> setNavigationDelegate(NavigationDelegate delegate) {
    return platform.setPlatformNavigationDelegate(delegate.platform);
  }

  /// Clears all caches used by the WebView.
  ///
  /// The following caches are cleared:
  ///	1. Browser HTTP Cache.
  ///	2. [Cache API](https://developers.google.com/web/fundamentals/instant-and-offline/web-storage/cache-api)
  ///    caches. Service workers tend to use this cache.
  ///	3. Application cache.
  Future<void> clearCache() {
    return platform.clearCache();
  }

  /// Clears the local storage used by the WebView.
  Future<void> clearLocalStorage() {
    return platform.clearLocalStorage();
  }

  /// Runs the given JavaScript in the context of the current page.
  ///
  /// The Future completes with an error if a JavaScript error occurred.
  Future<void> runJavaScript(String javaScript) {
    return platform.runJavaScript(javaScript);
  }

  /// Runs the given JavaScript in the context of the current page, and returns
  /// the result.
  ///
  /// The Future completes with an error if a JavaScript error occurred, or if
  /// the type the given expression evaluates to is unsupported. Unsupported
  /// values include certain non-primitive types on iOS, as well as `undefined`
  /// or `null` on iOS 14+.
  Future<Object> runJavaScriptReturningResult(String javaScript) {
    return platform.runJavaScriptReturningResult(javaScript);
  }

  /// Invokes an asynchronous JavaScript function and waits for its result.
  ///
  /// [arguments] are exposed as named local variables in [functionBody]. Only
  /// recursively JSON-compatible values are accepted. A JavaScript throw or
  /// rejected promise completes with [JavaScriptExecutionException].
  Future<Object?> callAsyncJavaScript(
    String functionBody, {
    Map<String, Object?> arguments = const <String, Object?>{},
    Duration timeout = const Duration(seconds: 30),
    WebViewJavaScriptWorld world = WebViewJavaScriptWorld.page,
  }) {
    final invocation = JavaScriptInvocationParams(
      functionBody: functionBody,
      arguments: arguments,
      timeout: timeout,
      world: world,
    );
    if (world.isPage) return platform.callAsyncJavaScript(invocation);
    return _callAsyncJavaScriptInWorld(invocation);
  }

  Future<Object?> _callAsyncJavaScriptInWorld(
    JavaScriptInvocationParams params,
  ) async {
    if (!(await getJavaScriptCapabilities(
      world: params.world,
    )).supportsWorld(params.world)) {
      debugPrint(
        'webview_all: callAsyncJavaScript was skipped because the requested isolated world is unavailable.',
      );
      return null;
    }
    return platform.callAsyncJavaScript(params);
  }

  /// Engine capabilities, including content restrictions on Web.
  Future<WebViewJavaScriptCapabilities> getJavaScriptCapabilities({
    WebViewJavaScriptWorld world = WebViewJavaScriptWorld.page,
  }) => platform.getJavaScriptCapabilities(world: world);

  /// Registers a JSON-compatible Dart callback exposed through
  /// `await window.webviewAll.callHandler(name, ...arguments)`.
  ///
  /// Register handlers before user scripts and before loading the document.
  /// Returns false with a warning when the world or policy cannot be enforced.
  /// Existing string JavaScript channels retain their behavior.
  Future<bool> addJavaScriptHandler(
    String name, {
    required WebViewJavaScriptHandler onCall,
    required WebViewJavaScriptAccessPolicy accessPolicy,
    WebViewJavaScriptWorld world = WebViewJavaScriptWorld.page,
    Duration timeout = const Duration(seconds: 30),
  }) => platform.addJavaScriptHandler(
    WebViewJavaScriptHandlerParams(
      name: name,
      onCall: onCall,
      accessPolicy: accessPolicy,
      world: world,
      timeout: timeout,
    ),
  );

  Future<void> removeJavaScriptHandler(
    String name, {
    WebViewJavaScriptWorld world = WebViewJavaScriptWorld.page,
  }) => platform.removeJavaScriptHandler(name, world: world);

  Future<void> removeAllJavaScriptHandlers() =>
      platform.removeAllJavaScriptHandlers();

  /// Registers a script, warning and returning null for unsupported features.
  /// Actual registration failures are reported with a warning as well.
  Future<String?> tryAddUserScript(WebViewUserScript userScript) async {
    if (userScript.source.trim().isEmpty) {
      throw ArgumentError.value(
        userScript.source,
        'source',
        'The script must not be empty.',
      );
    }
    try {
      final caps = await getJavaScriptCapabilities(world: userScript.world);
      if (!caps.supportsWorld(userScript.world) ||
          !caps.userScriptInjectionTimes.contains(userScript.injectionTime)) {
        debugPrint(
          'webview_all: User script was skipped: ${userScript.injectionTime.name}, world=${userScript.world.name ?? 'page'}. ${caps.limitation ?? 'The requested capability is unavailable.'}',
        );
        return null;
      }
      return await platform.addUserScript(userScript);
    } catch (error) {
      debugPrint('webview_all: User script was skipped: $error');
      return null;
    }
  }

  /// Whether this controller can operate without a [WebViewWidget].
  Future<bool> isOffscreenWebViewSupported() {
    return platform.isOffscreenWebViewSupported();
  }

  /// Whether deterministic injection at [injectionTime] is supported.
  Future<bool> isUserScriptInjectionSupported(
    WebViewUserScriptInjectionTime injectionTime,
  ) {
    return platform.isUserScriptInjectionSupported(injectionTime);
  }

  /// Registers [userScript] for injection into future documents.
  ///
  /// This method must complete before the document is loaded. The returned
  /// opaque identifier can be passed to [removeUserScript].
  Future<String> addUserScript(WebViewUserScript userScript) async {
    if (userScript.source.trim().isEmpty) {
      throw ArgumentError.value(
        userScript.source,
        'userScript.source',
        'The user script source must not be empty.',
      );
    }
    if (!await isUserScriptInjectionSupported(userScript.injectionTime)) {
      throw UnsupportedError(
        '${userScript.injectionTime.name} user-script injection is not '
        'supported on the current platform.',
      );
    }
    if (!userScript.world.isPage &&
        !(await getJavaScriptCapabilities()).supportsWorld(userScript.world)) {
      throw UnsupportedError(
        'The requested isolated world is unavailable. Use tryAddUserScript to skip unsupported scripts with a warning.',
      );
    }
    return platform.addUserScript(userScript);
  }

  /// Removes a user script previously registered by [addUserScript].
  Future<void> removeUserScript(String identifier) {
    if (identifier.isEmpty) {
      throw ArgumentError.value(
        identifier,
        'identifier',
        'The user-script identifier must not be empty.',
      );
    }
    return platform.removeUserScript(identifier);
  }

  /// Removes every user script registered through [addUserScript].
  ///
  /// JavaScript channels and other scripts managed by the plugin are kept.
  Future<void> removeAllUserScripts() {
    return platform.removeAllUserScripts();
  }

  /// Adds a new JavaScript channel to the set of enabled channels.
  ///
  /// The JavaScript code can then call `postMessage` on that object to send a
  /// message that will be passed to [onMessageReceived].
  ///
  /// For example, after adding the following JavaScript channel:
  ///
  /// ```dart
  /// final WebViewController controller = WebViewController();
  /// controller.addJavaScriptChannel(
  ///   'Print',
  ///   onMessageReceived: (JavaScriptMessage message) {
  ///     print(message.message);
  ///   },
  /// );
  /// ```
  ///
  /// JavaScript code can call:
  ///
  /// ```javascript
  /// Print.postMessage('Hello');
  /// ```
  ///
  /// to asynchronously invoke the message handler which will print the message
  /// to standard output.
  ///
  /// Adding a new JavaScript channel only takes effect after the next page is
  /// loaded.
  ///
  /// A channel [name] cannot be the same for multiple channels.
  Future<void> addJavaScriptChannel(
    String name, {
    required void Function(JavaScriptMessage) onMessageReceived,
  }) {
    assert(name.isNotEmpty);
    return platform.addJavaScriptChannel(
      JavaScriptChannelParams(name: name, onMessageReceived: onMessageReceived),
    );
  }

  /// Removes the JavaScript channel with the matching name from the set of
  /// enabled channels.
  ///
  /// This disables the channel with the matching name if it was previously
  /// enabled through the [addJavaScriptChannel].
  Future<void> removeJavaScriptChannel(String javaScriptChannelName) {
    return platform.removeJavaScriptChannel(javaScriptChannelName);
  }

  /// The title of the currently loaded page.
  Future<String?> getTitle() {
    return platform.getTitle();
  }

  /// Sets the scrolled position of this view.
  ///
  /// Android uses device pixels. iOS uses scroll view points. Linux, Windows,
  /// and Web use CSS pixels. Other implementations use their native WebView
  /// units where supported.
  Future<void> scrollTo(int x, int y) {
    return platform.scrollTo(x, y);
  }

  /// Moves the scrolled position of this view.
  ///
  /// Uses the same coordinate units as [scrollTo].
  Future<void> scrollBy(int x, int y) {
    return platform.scrollBy(x, y);
  }

  /// Returns the current scroll position of this view.
  ///
  /// Scroll position is measured from the top left in the same units as
  /// [scrollTo].
  Future<Offset> getScrollPosition() {
    return platform.getScrollPosition();
  }

  /// Whether to support zooming using the on-screen zoom controls and gestures.
  Future<void> enableZoom(bool enabled) {
    return platform.enableZoom(enabled);
  }

  /// Sets the current background color of this view.
  Future<void> setBackgroundColor(Color color) {
    return platform.setBackgroundColor(color);
  }

  /// Sets the JavaScript execution mode to be used by the WebView.
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) {
    return platform.setJavaScriptMode(javaScriptMode);
  }

  /// Sets the value used for the HTTP `User-Agent:` request header.
  Future<void> setUserAgent(String? userAgent) {
    return platform.setUserAgent(userAgent);
  }

  /// Sets a callback that notifies the host application on any log messages
  /// written to the JavaScript console.
  ///
  /// Platforms may not preserve all the log level information so clients should
  /// not rely on a 1:1 mapping between the JavaScript calls.
  ///
  /// On iOS setting this callback will inject a custom [WKUserScript] which
  /// overrides the default implementation of `console.debug`, `console.error`,
  /// `console.info`, `console.log` and `console.warning` methods. The iOS
  /// WebKit framework unfortunately doesn't provide a built-in method to
  /// forward console messages.
  Future<void> setOnConsoleMessage(
    void Function(JavaScriptConsoleMessage message) onConsoleMessage,
  ) {
    return platform.setOnConsoleMessage(onConsoleMessage);
  }

  /// Sets a callback that notifies the host application that the web page
  /// wants to display a JavaScript alert() dialog.
  Future<void> setOnJavaScriptAlertDialog(
    Future<void> Function(JavaScriptAlertDialogRequest request)
    onJavaScriptAlertDialog,
  ) async {
    return platform.setOnJavaScriptAlertDialog(onJavaScriptAlertDialog);
  }

  /// Sets a callback that notifies the host application that the web page
  /// wants to display a JavaScript confirm() dialog.
  Future<void> setOnJavaScriptConfirmDialog(
    Future<bool> Function(JavaScriptConfirmDialogRequest request)
    onJavaScriptConfirmDialog,
  ) async {
    return platform.setOnJavaScriptConfirmDialog(onJavaScriptConfirmDialog);
  }

  /// Sets a callback that notifies the host application that the web page
  /// wants to display a JavaScript prompt() dialog.
  Future<void> setOnJavaScriptTextInputDialog(
    Future<String> Function(JavaScriptTextInputDialogRequest request)
    onJavaScriptTextInputDialog,
  ) async {
    return platform.setOnJavaScriptTextInputDialog(onJavaScriptTextInputDialog);
  }

  /// Gets the value used for the HTTP `User-Agent:` request header.
  Future<String?> getUserAgent() {
    return platform.getUserAgent();
  }

  /// Sets a listener for scroll position changes.
  ///
  /// Offsets use the same units as [getScrollPosition].
  Future<void> setOnScrollPositionChange(
    void Function(ScrollPositionChange change)? onScrollPositionChange,
  ) {
    return platform.setOnScrollPositionChange(onScrollPositionChange);
  }

  /// Whether the vertical scrollbar should be drawn or not.
  Future<void> setVerticalScrollBarEnabled(bool enabled) {
    return platform.setVerticalScrollBarEnabled(enabled);
  }

  /// Whether the horizontal scrollbar should be drawn or not.
  Future<void> setHorizontalScrollBarEnabled(bool enabled) {
    return platform.setHorizontalScrollBarEnabled(enabled);
  }

  /// Returns true if the current platform supports setting whether scrollbars
  /// should be drawn or not.
  ///
  /// See [setVerticalScrollBarEnabled] and [setHorizontalScrollBarEnabled].
  Future<bool> supportsSetScrollBarsEnabled() async {
    return platform.supportsSetScrollBarsEnabled();
  }

  /// Sets the over-scroll mode for the WebView.
  ///
  /// Default behavior is platform dependent.
  Future<void> setOverScrollMode(WebViewOverScrollMode mode) async {
    return platform.setOverScrollMode(mode);
  }
}

/// Permissions request when web content requests access to protected resources.
///
/// A response MUST be provided by calling [grant], [deny], or a method from
/// [platform].
///
/// ## Platform-Specific Features
/// This class contains an underlying implementation provided by the current
/// platform. Once a platform implementation is imported, the example below
/// can be followed to use features provided by a platform's implementation.
///
/// Below is an example of accessing the platform-specific implementation for
/// iOS and Android:
///
/// ```dart
/// final WebViewPermissionRequest request = ...;
///
/// if (WebViewPlatform.instance is WebKitWebViewPlatform) {
///   final WebKitWebViewPermissionRequest webKitRequest =
///       request.platform as WebKitWebViewPermissionRequest;
/// } else if (WebViewPlatform.instance is AndroidWebViewPlatform) {
///   final AndroidWebViewPermissionRequest androidRequest =
///       request.platform as AndroidWebViewPermissionRequest;
/// }
/// ```
@immutable
class WebViewPermissionRequest {
  const WebViewPermissionRequest._(this.platform, {required this.types});

  /// All resources access has been requested for.
  final Set<WebViewPermissionResourceType> types;

  /// Implementation of [PlatformWebViewPermissionRequest] for the current
  /// platform.
  final PlatformWebViewPermissionRequest platform;

  /// Grant permission for the requested resource(s).
  Future<void> grant() {
    return platform.grant();
  }

  /// Deny permission for the requested resource(s).
  Future<void> deny() {
    return platform.deny();
  }
}
