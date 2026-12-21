import web_webview from '@ohos.web.webview';
import Log from '@ohos/flutter_ohos/src/main/ets/util/Log';

export class WebSchemeRegistry {
  // ArkWeb registrations are process-wide. Never change a policy in use.
  private static registered: Map<string, boolean> = new Map<string, boolean>();
  static register(names: Array<string>, secureNames: Array<string>): Array<string> {
    if (names.length === 0) return [];
    const blocked = ['http', 'https', 'file', 'about', 'data', 'javascript', 'blob', 'ws', 'wss',
      'ftp', 'content', 'resource', 'intent', 'webview-all-resource'];
    if (names.some((name: string) => !/^[a-z][a-z0-9+.-]{0,31}$/.test(name) || blocked.includes(name))) {
      Log.w('webview_all', 'Invalid or engine-owned custom URL scheme; custom handling is unavailable.'); return [];
    }
    if (secureNames.some((name: string) => !names.includes(name))) return [];
    const all = new Map<string, boolean>(WebSchemeRegistry.registered);
    for (const name of names) {
      const secure = secureNames.includes(name);
      if (all.has(name) && all.get(name) !== secure) {
        Log.w('webview_all', 'Conflicting security policy for an existing custom scheme.'); return [];
      }
      all.set(name, secure);
    }
    if (all.size > 10) {
      Log.w('webview_all', 'ArkWeb supports at most 10 registered custom schemes; existing registrations were retained.'); return [];
    }
    if (all.size !== WebSchemeRegistry.registered.size) {
      try {
        const schemes: Array<web_webview.WebCustomScheme> = Array.from(all.keys()).map((name: string): web_webview.WebCustomScheme => {
          return {schemeName: name, isSupportCORS: true, isSupportFetch: true,
            isStandard: true, isLocal: false, isSecure: all.get(name) === true, isCspBypassing: false};
        });
        web_webview.WebviewController.customizeSchemes(schemes, true);
        WebSchemeRegistry.registered = all;
      } catch (error) {
        Log.w('webview_all', 'ArkWeb custom schemes must be registered before WebEngine initialization: ' + error); return [];
      }
    }
    return names.slice();
  }
}
