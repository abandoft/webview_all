---
title: 文件、Asset 和 HTML
description: 安全加载本地文件、Flutter asset、内联 HTML 和自定义请求。
---

## 本地文件

```dart
await controller.loadFile('/Users/me/Documents/page.html');
```

| 平台 | 行为 |
| --- | --- |
| Android | 通过 file URL 加载，`AndroidLoadFileParams` 可附加 headers。 |
| iOS/macOS | WebKit 本地文件加载，`WebKitLoadFileParams` 控制可读范围。 |
| Windows | 把文件目录映射为内部 HTTPS virtual host。 |
| Linux | 通过 WebKitGTK 加载绝对路径。 |
| OHOS | 启用 file access 后加载 file URL。 |
| Web | 不支持。浏览器不允许 hosted app 读取任意本地文件。 |

## Android 文件 headers

```dart
await (controller.platform as AndroidWebViewController).loadFileWithParams(
  AndroidLoadFileParams(
    absoluteFilePath: '/sdcard/Download/page.html',
    headers: const <String, String>{'X-Source': 'app'},
  ),
);
```

## WebKit read access

```dart
await (controller.platform as WebKitWebViewController).loadFileWithParams(
  WebKitLoadFileParams(
    absoluteFilePath: '/Users/me/site/index.html',
    readAccessPath: '/Users/me/site',
  ),
);
```

`readAccessPath` 必须覆盖 HTML 引用的图片、脚本和样式。

## Flutter Asset

```yaml
flutter:
  assets:
    - assets/help/index.html
```

```dart
await controller.loadFlutterAsset('assets/help/index.html');
```

Windows 为每个控制器使用独立的 HTTPS 地址加载 Flutter 资源，拒绝跨源访问，并保留映射以便通过历史记录重新打开资源页面。Linux 只接受绝对文件路径，并会在加载前将其规范化。两者都会拒绝路径穿越和超出 Flutter 资源目录的符号链接。Web 会解析为生成后的 `assets/` 路径。

## 应用资源 URL

需要让网页引用应用私有文件时，可通过资源代理提供内容，无需转成 Base64：

```dart
await controller.setResourceDelegate(
  WebViewResourceDelegate(onRequest: (request) {
    if (request.path != '/video.mp4') return null;
    return WebViewResourceResponse.file(videoPath, mimeType: 'video/mp4');
  }),
);

final url = controller.getResourceUri('video.mp4');
if (url != null) {
  await controller.loadHtmlString(
    '<video controls src="$url"></video>',
    baseUrl: controller.getResourceUri('/')!.toString(),
  );
}
```

`videoPath` 为应用已授权访问的绝对文件路径。资源路径按原始名称传入，无需预先进行 URL 编码。页面内可使用相对路径，或由 `getResourceUri` 生成的完整 URL 引用资源。代理默认关闭，只处理该 controller 生成的资源 URL；返回 `null` 会使该资源返回 404，普通网络请求不受影响。请使用返回的 URL，不要硬编码协议或域名。

`WebViewResourceResponse.bytes` 提供字节数据，`.file` 按需读取文件，两者自动支持 HEAD 和单段 Range，包括音视频拖动需要的分段响应。`.stream` 支持持续输出数据，取消请求或更换代理时会取消订阅；需要定位读取的流应自行根据请求头返回对应的 206 响应。

通过 `WebViewResourceDelegate.requestTimeout` 可设置等待资源回调及每次后续读取的时限。默认 30 秒，可按整毫秒设置为 1 毫秒至 5 分钟。Android 取消请求后，可能要等当前读取超时才会释放资源流。

Android、iOS、macOS、Linux、OHOS 支持文件、字节及流响应。Windows 支持文件和字节响应，可通过 `controller.resourceCapabilities.supportsStreaming` 判断持续流能力；不支持的流响应会打印说明并使该资源加载失败，不会中断应用。Web 暂不支持，设置代理会打印说明，`getResourceUri` 返回 `null`。

移除代理可调用 `setResourceDelegate(null)`。每个 controller 独立管理自己的处理器，销毁后停止提供资源；网页的 CORS、CSP 和媒体格式限制仍然适用。代理应校验请求，只返回应用允许网页读取的文件。

Linux 默认使用带随机访问路径的本机 HTTP 服务，以兼容 WebKitGTK 的音视频加载。服务只监听本机地址，随 controller 关闭；资源 URL 仅应交给获准读取资源的页面。

使用 `loadHtmlString` 时，可将资源 URL 的根路径作为 `baseUrl`，让页面与资源保持同源。

Android WebView 无法可靠处理 `If-Range` 不匹配时忽略 Range 的回退，且已知长度的资源不能超过 2,147,483,647 字节，遇到这些情况会打印说明并返回 501。前者可移除 Range 或 If-Range 后重试；更大的内容可用不指定长度的流顺序读取。

## 固定本地页面的来源

从 1.5.6 开始，可信的离线应用可以指定 `originId`。下例中的 `handleRequest` 负责返回入口 HTML 和获准访问的子资源。

```dart
if (controller.resourceCapabilities.supportsStableResourceOrigin) {
  await controller.setResourceDelegate(
    WebViewResourceDelegate(originId: 'offline-ide', onRequest: handleRequest),
  );
  await controller.loadRequest(controller.getResourceUri('index.html')!);
}
```

默认地址仅供当前 controller 使用。`originId` 限 1–48 个小写英文字母、数字或连字符，首尾不能是连字符。非法值会抛出 `ArgumentError`，原代理保持不变。只在 `setResourceDelegate` 中设置此参数。请用返回的 URL 加载主文档，仅替换子资源地址不会改变页面来源。

相同 ID 和持久化 Profile 下的页面可复用同一来源的网站数据。不同信任范围的内容要使用不同 ID。ID 公开可见，不能用作访问凭证。无痕模式、存储配额和内核策略仍会影响数据留存。移除代理不会清除网站数据。

Android、Windows 和 OHOS 使用虚拟 HTTPS，iOS、macOS 和 Linux 使用插件保留的协议。Linux 的固定来源使用 WebKitGTK 原生流传输，不监听 HTTP 端口。可在设置代理后查询 `controller.resourceCapabilities.usesLoopbackServer`，未配置前返回默认传输方式。Web 不支持此功能。

在 `examples/platform` 下运行 `flutter run -d macos -t lib/local_app_example.dart`（按需替换设备），可重启应用检查访问次数，并在页面中检测 Worker、IndexedDB、OPFS、Web Locks、WASM、JSPI 和共享内存。

## 内联 HTML

```dart
await controller.loadHtmlString(
  '<html><body><a href="details.html">Details</a></body></html>',
  baseUrl: 'https://docs.example.com/help/',
);
```

有相对链接时应提供 `baseUrl`。

## 自定义请求

```dart
await controller.loadRequest(
  Uri.parse('https://api.example.com/form'),
  method: LoadRequestMethod.post,
  headers: const <String, String>{'Content-Type': 'application/json'},
  body: Uint8List.fromList(utf8.encode('{"ok":true}')),
);
```

| 平台 | 说明 |
| --- | --- |
| Android | POST + 自定义 headers 不支持。 |
| OHOS | POST + 自定义 headers 不支持，会抛 `UnsupportedError`。 |
| Web | 非简单请求通过 `fetch`，需要服务端 CORS 允许；响应保留原始二进制字节，并使用 redirect 后的最终 URL。 |
| Windows/Linux/iOS/macOS | 支持 method、headers 和 body。 |

不支持的平台可用 app HTTP client 手动请求，再用 `loadHtmlString` 加载响应 HTML；但这不等价于浏览器原生导航，cookie、redirect、service worker 等语义会不同。
