import 'dart:async';
import 'dart:convert';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/appdata.dart';
import 'package:kong_comic/foundation/log.dart';
import 'package:kong_comic/network/proxy.dart';
import 'package:kong_comic/utils/ext.dart';
import 'package:kong_comic/utils/translations.dart';
import 'dart:io' as io;

export 'package:flutter_inappwebview/flutter_inappwebview.dart'
    show WebUri, URLRequest;

extension WebviewExtension on InAppWebViewController {
  Future<List<io.Cookie>?> getCookies(String url) async {
    // CookieManager 需要合法 URL（含 scheme + host），从输入 url 提取 origin。
    // 之前手动剥 https:///path/query 的方式会把 url 变成非法字符串，导致
    // CookieManager 无法按 domain 查 cookie（Cloudflare 验证后取不到 cf_clearance）。
    var uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return null;
    CookieManager cookieManager = CookieManager.instance(
      webViewEnvironment: AppWebview.webViewEnvironment,
    );
    final cookies = await cookieManager.getCookies(
      url: WebUri(uri.origin),
      webViewController: this,
    );
    var res = <io.Cookie>[];
    for (var cookie in cookies) {
      var c = io.Cookie(cookie.name, cookie.value);
      c.domain = cookie.domain;
      res.add(c);
    }
    // 兜底：Cloudflare 的 cf_clearance 是 Secure;SameSite=None 且非 HttpOnly，
    // flutter_inappwebview 的 CookieManager 有时取不到它，导致过验证后 cookie
    // 没存、重试仍 403（表现"点完还是卡"）。cf_clearance 对 JS 可见，改用
    // document.cookie 直接读取作为兜底。
    if (!res.any((c) => c.name == 'cf_clearance')) {
      try {
        final raw = await evaluateJavascript(source: "document.cookie");
        var jsCookies = raw is String ? raw : raw?.toString();
        if (jsCookies != null && jsCookies.isNotEmpty) {
          if (jsCookies.startsWith('"') && jsCookies.endsWith('"')) {
            jsCookies = jsCookies.substring(1, jsCookies.length - 1);
          }
          for (var part in jsCookies.split(';')) {
            final kv = part.trim().split('=');
            if (kv.length == 2 && kv[0].trim() == 'cf_clearance') {
              final c = io.Cookie('cf_clearance', kv[1].trim());
              final hostParts = uri.host.split('.');
              if (hostParts.length >= 2) {
                c.domain =
                    ".${hostParts.sublist(hostParts.length - 2).join('.')}";
              }
              res.add(c);
              break;
            }
          }
        }
      } catch (_) {
        // 兜底失败则沿用 CookieManager 结果
      }
      // 第三级兜底：部分站点把 cf_clearance 设为 HttpOnly，document.cookie
      // 读不到；Android 原生 CookieManager.getCookie() 不受 HttpOnly 限制，
      // 能拿到 WebView 会话里的全部 cookie（含 cf_clearance）。
      if (!res.any((c) => c.name == 'cf_clearance') && App.isAndroid) {
        try {
          const channel = MethodChannel("kong_comic/method_channel");
          final raw = await channel.invokeMethod<String>("getWebViewCookie", {
            "url": url,
          });
          if (raw != null && raw.isNotEmpty) {
            for (var part in raw.split(';')) {
              final idx = part.indexOf('=');
              if (idx > 0 && part.substring(0, idx).trim() == 'cf_clearance') {
                final c = io.Cookie(
                  'cf_clearance',
                  part.substring(idx + 1).trim(),
                );
                final hostParts = uri.host.split('.');
                if (hostParts.length >= 2) {
                  c.domain =
                      ".${hostParts.sublist(hostParts.length - 2).join('.')}";
                }
                res.add(c);
                break;
              }
            }
          }
        } catch (_) {
          // 原生兜底失败则沿用现有结果
        }
      }
    }
    return res;
  }

  Future<String?> getUA() async {
    var res = await evaluateJavascript(source: "navigator.userAgent");
    if (res is String) {
      // 空串时 res[0] 会 RangeError；取值前先判空。
      if (res.isNotEmpty && (res[0] == "'" || res[0] == "\"")) {
        res = res.substring(1, res.length - 1);
      }
    }
    return res is String ? res : null;
  }
}

class AppWebview extends StatefulWidget {
  const AppWebview({
    required this.initialUrl,
    this.onTitleChange,
    this.onNavigation,
    this.singlePage = false,
    this.onStarted,
    this.onLoadStop,
    super.key,
  });

  final String initialUrl;

  final void Function(String title, InAppWebViewController controller)?
  onTitleChange;

  final bool Function(String url, InAppWebViewController controller)?
  onNavigation;

  final void Function(InAppWebViewController controller)? onStarted;

  final void Function(InAppWebViewController controller)? onLoadStop;

  final bool singlePage;

  static WebViewEnvironment? webViewEnvironment;

  @override
  State<AppWebview> createState() => _AppWebviewState();
}

class _AppWebviewState extends State<AppWebview> {
  InAppWebViewController? controller;

  String title = "Webview".tl;

  double _progress = 0;

  late var future = _createWebviewEnvironment();

  Future<bool> _createWebviewEnvironment() async {
    var proxy = appdata.settings['proxy'].toString();
    if (proxy != "system" && proxy != "direct") {
      var proxyAvailable = await WebViewFeature.isFeatureSupported(
        WebViewFeature.PROXY_OVERRIDE,
      );
      if (proxyAvailable) {
        ProxyController proxyController = ProxyController.instance();
        await proxyController.clearProxyOverride();
        if (!proxy.contains("://")) {
          proxy = "http://$proxy";
        }
        await proxyController.setProxyOverride(
          settings: ProxySettings(proxyRules: [ProxyRule(url: proxy)]),
        );
      }
    }
    if (!App.isWindows) {
      return true;
    }
    AppWebview.webViewEnvironment = await WebViewEnvironment.create(
      settings: WebViewEnvironmentSettings(
        userDataFolder: "${App.dataPath}\\webview",
      ),
    );
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final actions = [
      Tooltip(
        message: "More".tl,
        child: IconButton(
          icon: KcIcon(Symbols.more_horiz_rounded, size: 18),
          onPressed: () {
            showMenuX(context, Offset(context.width, context.padding.top), [
              MenuEntry(
                icon: KcIcon(Symbols.web_rounded, size: 18),
                text: "Open in browser".tl,
                onClick: () async {
                  final url = await controller?.getUrl();
                  if (url != null) launchUrlString(url.toString());
                },
              ),
              MenuEntry(
                icon: KcIcon(Symbols.content_copy_rounded, size: 18),
                text: "Copy link".tl,
                onClick: () async {
                  final url = await controller?.getUrl();
                  if (url != null) {
                    Clipboard.setData(ClipboardData(text: url.toString()));
                  }
                },
              ),
              MenuEntry(
                icon: KcIcon(Symbols.refresh_rounded, size: 18),
                text: "Reload".tl,
                onClick: () => controller?.reload(),
              ),
            ]);
          },
        ),
      ),
    ];

    Widget body = FutureBuilder(
      future: future,
      builder: (context, e) {
        if (e.error != null) {
          return NetworkError(
            message: e.error.toString(),
            withAppbar: false,
            retry: () => setState(() {
              _progress = 0;
              future = _createWebviewEnvironment();
            }),
          );
        }
        if (!e.hasData) {
          return const Center(child: KcChibiCrawlLoading(charWidth: 88));
        }
        return Stack(
          children: [
            Positioned.fill(
              child: createWebviewWithEnvironment(AppWebview.webViewEnvironment),
            ),
            if (_progress < 1.0)
              // 首次打开网页时整块区域是空的（没有进度条可读），这里换爬行小人。
              // 尺寸取 88 而不是整页档 110：WebView 加载常常只有一两秒，小人太大
              // 反而像卡住。
              const Positioned.fill(
                child: Center(child: KcChibiCrawlLoading(charWidth: 88)),
              ),
          ],
        );
      },
    );

    return Scaffold(
      appBar: Appbar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: actions,
      ),
      body: body,
    );
  }

  Widget createWebviewWithEnvironment(WebViewEnvironment? e) {
    return InAppWebView(
      webViewEnvironment: e,
      initialSettings: InAppWebViewSettings(
        // 这个 WebView 要读登录 cookie（cf_clearance 等），release 里放开
        // 远程调试等于把登录态暴露给同机任何能连调试端口的人。只在 debug 开。
        isInspectable: kDebugMode,
      ),
      initialUrlRequest: URLRequest(url: WebUri(widget.initialUrl)),
      onTitleChanged: (c, t) {
        if (mounted) {
          setState(() {
            title = t ?? "Webview".tl;
          });
        }
        widget.onTitleChange?.call(title, controller!);
      },
      shouldOverrideUrlLoading: (c, r) async {
        // 只放行 http(s)。file:/javascript:/intent:/content: 这类 scheme 会把
        // App 拉去打开本地文件或外部应用，而这里的页面握着登录 cookie，
        // 被恶意页/开放重定向利用的代价很高。
        final scheme = r.request.url?.scheme.toLowerCase();
        if (scheme != null && scheme != 'http' && scheme != 'https') {
          Log.info(
            "Webview",
            "Blocked non-http(s) navigation: ${r.request.url}",
          );
          return NavigationActionPolicy.CANCEL;
        }
        var res =
            widget.onNavigation?.call(r.request.url?.toString() ?? "", c) ??
            false;
        if (res) {
          return NavigationActionPolicy.CANCEL;
        } else {
          return NavigationActionPolicy.ALLOW;
        }
      },
      onWebViewCreated: (c) {
        controller = c;
        widget.onStarted?.call(c);
      },
      onLoadStop: (c, r) {
        widget.onLoadStop?.call(c);
      },
      onProgressChanged: (c, p) {
        if (mounted) {
          setState(() {
            _progress = p / 100;
          });
        }
      },
    );
  }
}

class DesktopWebview {
  static Future<bool> isAvailable() => WebviewWindow.isWebviewAvailable();

  final String initialUrl;

  final void Function(String title, DesktopWebview controller)? onTitleChange;

  final void Function(String url, DesktopWebview webview)? onNavigation;

  final void Function(DesktopWebview controller)? onStarted;

  final void Function()? onClose;

  DesktopWebview({
    required this.initialUrl,
    this.onTitleChange,
    this.onNavigation,
    this.onStarted,
    this.onClose,
  });

  Webview? _webview;

  String? _ua;

  String? title;

  void onMessage(String message) {
    try {
      var json = jsonDecode(message);
      if (json is Map) {
        if (json["id"] == "document_created") {
          title = json["data"]["title"];
          _ua = json["data"]["ua"];
          onTitleChange?.call(title!, this);
        }
      }
    } catch (e) {
      Log.info("Webview", "Message is not valid JSON, ignored: $e");
    }
  }

  String? get userAgent => _ua;

  Timer? timer;

  void _runTimer() {
    timer ??= Timer.periodic(const Duration(seconds: 2), (t) async {
      const js = '''
        function collect() {
          if(document.readyState === 'loading') {
            return '';
          }
          let data = {
            id: "document_created",
            data: {
              title: document.title,
              url: location.href,
              ua: navigator.userAgent
            }
          };
          return data;
        }
        collect();
      ''';
      if (_webview != null) {
        onMessage(await evaluateJavascript(js) ?? '');
      }
    });
  }

  void open() async {
    _webview = await WebviewWindow.create(
      configuration: CreateConfiguration(
        useWindowPositionAndSize: true,
        userDataFolderWindows: "${App.dataPath}\\webview",
        title: "webview".tl,
        proxy: await getProxy(),
      ),
    );
    _webview!.addOnWebMessageReceivedCallback(onMessage);
    _webview!.setOnNavigation((s) {
      // 插件在导航开始 200ms 后用 evaluateJavaScript 取 location.href，页面
      // 跨文档跳转时会拿到空串；substring(1, -1) 直接 RangeError，登录流程
      // 必崩。另外只有带引号包裹的返回值才需要剥引号。
      if (s.isEmpty) {
        return;
      }
      if (s.length >= 2 &&
          ((s.startsWith('"') && s.endsWith('"')) ||
              (s.startsWith("'") && s.endsWith("'")))) {
        s = s.substring(1, s.length - 1);
      }
      onNavigation?.call(s, this);
    });
    _webview!.launch(initialUrl, triggerOnUrlRequestEvent: false);
    _runTimer();
    _webview!.onClose.then((value) {
      _webview = null;
      timer?.cancel();
      timer = null;
      onClose?.call();
    });
    Future.delayed(const Duration(milliseconds: 200), () {
      // 用户可能在 200ms 内就关掉窗口（onClose 已把 _webview 置 null）。
      if (_webview != null) {
        onStarted?.call(this);
      }
    });
  }

  Future<String?> evaluateJavascript(String source) {
    final wv = _webview;
    // 窗口已被用户关闭后再调用会空断言崩；返回 null 让调用方走失败分支。
    if (wv == null) return Future.value(null);
    return wv.evaluateJavaScript(source);
  }

  Future<Map<String, String>> getCookies(String url) async {
    final wv = _webview;
    if (wv == null) return {};
    var allCookies = await wv.getAllCookies();
    var res = <String, String>{};
    for (var c in allCookies) {
      if (_cookieMatch(url, c.domain)) {
        res[_removeCode0(c.name)] = _removeCode0(c.value);
      }
    }
    return res;
  }

  String _removeCode0(String s) {
    var codeUints = List<int>.from(s.codeUnits);
    codeUints.removeWhere((e) => e == 0);
    return String.fromCharCodes(codeUints);
  }

  bool _cookieMatch(String url, String domain) {
    domain = _removeCode0(domain);
    var host = Uri.parse(url).host;
    var acceptedHost = _getAcceptedDomains(host);
    return acceptedHost.contains(domain.removeAllBlank);
  }

  List<String> _getAcceptedDomains(String host) {
    var acceptedDomains = <String>[host];
    var hostParts = host.split(".");
    for (var i = 0; i < hostParts.length - 1; i++) {
      acceptedDomains.add(".${hostParts.sublist(i).join(".")}");
    }
    return acceptedDomains;
  }

  void close() {
    _webview?.close();
    _webview = null;
  }
}
