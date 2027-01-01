part of 'comic_source_page.dart';

class _EditFilePage extends StatefulWidget {
  const _EditFilePage(this.path, this.onExit);

  final String path;

  final void Function() onExit;

  @override
  State<_EditFilePage> createState() => __EditFilePageState();
}

class __EditFilePageState extends State<_EditFilePage> {
  var current = '';

  /// 读取成功才允许回写。
  ///
  /// readAsStringSync 抛错时 current 仍是空串，而 dispose 里是无条件
  /// `_saveAndNotify()` —— 等于拿一个空文件把用户几十 KB 的脚本覆盖掉，
  /// 重载解析失败后整个源从列表里消失。文件在编辑期间被外部删除（同步/清理
  /// 工具）时就会踩到。
  bool _readable = true;

  @override
  void initState() {
    super.initState();
    // 顺序读几十 KB 足够快，且 CodeEditor 仅在 initState 消费 initialValue，
    // 需要同步初始化，故保持 readAsStringSync。
    try {
      current = File(widget.path).readAsStringSync();
    } catch (e, s) {
      _readable = false;
      Log.error("IO", "Failed to read source file: $e", s);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.showMessage(message: "Failed to read the file".tl);
        context.pop();
      });
    }
  }

  /// 异步写回并在完成后触发 onExit（reload），保持「先落盘再重载」顺序。
  /// 同步写回会阻塞 UI 线程（含 fsync 时可达几十 ms）；用 whenComplete
  /// 保证写失败时 onExit 也必须被调用。
  Future<void> _saveAndNotify() async {
    try {
      await File(widget.path).writeAsString(current);
    } catch (e, s) {
      Log.error("IO", "Failed to save source file: $e", s);
    } finally {
      widget.onExit();
    }
  }

  @override
  void dispose() {
    if (_readable) _saveAndNotify();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: Appbar(title: Text("Edit".tl)),
      body: Column(
        children: [
          Container(height: 0.6, color: context.colorScheme.outlineVariant),
          Expanded(
            child: CodeEditor(
              initialValue: current,
              onChanged: (value) => current = value,
            ),
          ),
        ],
      ),
    );
  }
}

class _CallbackSetting extends StatefulWidget {
  const _CallbackSetting({required this.setting, required this.sourceKey});

  final MapEntry<String, Map<String, dynamic>> setting;

  final String sourceKey;

  @override
  State<_CallbackSetting> createState() => _CallbackSettingState();
}

class _CallbackSettingState extends State<_CallbackSetting> {
  String get key => widget.setting.key;

  String get buttonText => widget.setting.value['buttonText'] ?? "Click".tl;

  String get title => widget.setting.value['title'] ?? key;

  bool isLoading = false;

  Future<void> onClick() async {
    var func = widget.setting.value['callback'];
    // 脚本声明了 callback 类型的设置项却没给函数（或给的不是函数）时，
    // 原来的 `func([])` 直接 NoSuchMethodError；异常在 try 之外，用户只看到
    // 「点了一下，什么也没发生」。
    if (func is! Function) {
      context.showMessage(message: "Not supported".tl);
      return;
    }
    dynamic result;
    try {
      result = func([]);
    } catch (e, s) {
      Log.error("Source callback", e, s);
      context.showMessage(message: friendlyError(e));
      return;
    }
    if (result is Future) {
      setState(() {
        isLoading = true;
      });
      try {
        await result;
      } catch (e, s) {
        // 回调是异步失败时，异常原来从 onClick 冒出去，用户只看到按钮转一圈
        // 复位、没有任何说明。
        Log.error("Source callback", e, s);
        if (mounted) context.showMessage(message: friendlyError(e));
      } finally {
        if (mounted) {
          setState(() {
            isLoading = false;
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return KcListTile(
      title: Text(title.ts(widget.sourceKey)),
      trailing: Button.normal(
        onPressed: onClick,
        isLoading: isLoading,
        child: Text(buttonText.ts(widget.sourceKey)),
      ).fixHeight(32),
    );
  }
}

/// 打开指定漫画源的登录页（账号密码 / WebView 登录）。
///
/// 返回 [Navigator.pop] 的结果；不论登录是否成功，返回后都会保存一次源
/// 数据，使登录态对调用方立即可见。
Future<T?> navigateToSourceLogin<T>(
  BuildContext context,
  ComicSource source,
) async {
  final result = await context.to<T>(
    () => _LoginPage(config: source.account!, source: source),
  );
  source.saveData();
  return result;
}

class _LoginPage extends StatefulWidget {
  const _LoginPage({required this.config, required this.source});

  final AccountConfig config;

  final ComicSource source;

  @override
  State<_LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<_LoginPage> {
  String username = "";
  String password = "";
  bool loading = false;

  /// 密码输入框的 controller：仅用于中文 IME 组合态判断
  /// （见 [kcImeGuardedSubmit]），文本本身仍由 onChanged 收进 [password]。
  final _passwordController = TextEditingController();

  final Map<String, String> _cookies = {};

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const Appbar(title: Text('')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(kcSpaceLg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: AutofillGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text("Login".tl, style: const TextStyle(fontSize: kcFont24)),
                const SizedBox(height: 32),
                if (widget.config.cookieFields == null)
                  TextField(
                    decoration: kcInputDecoration(
                      context,
                      labelText: "Username".tl,
                    ),
                    enabled: widget.config.login != null,
                    onChanged: (s) {
                      username = s;
                    },
                    autofillHints: const [AutofillHints.username],
                  ).paddingBottom(16),
                if (widget.config.cookieFields == null)
                  TextField(
                    controller: _passwordController,
                    decoration: kcInputDecoration(
                      context,
                      labelText: "Password".tl,
                    ),
                    obscureText: true,
                    enabled: widget.config.login != null,
                    onChanged: (s) {
                      password = s;
                    },
                    // 中文 IME 组合态（候选词未上屏）时吞掉回车，不误登录。
                    onSubmitted: (s) =>
                        kcImeGuardedSubmit(_passwordController, login),
                    autofillHints: const [AutofillHints.password],
                  ).paddingBottom(16),
                for (var field in widget.config.cookieFields ?? <String>[])
                  TextField(
                    decoration: kcInputDecoration(context, labelText: field),
                    obscureText: true,
                    enabled: widget.config.validateCookies != null,
                    onChanged: (s) {
                      _cookies[field] = s;
                    },
                  ).paddingBottom(16),
                if (widget.config.login == null &&
                    widget.config.cookieFields == null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      KcIcon(Symbols.error_rounded, size: 18),
                      const SizedBox(width: 8),
                      Text("Login with password is disabled".tl),
                    ],
                  )
                else
                  Button.filled(
                    isLoading: loading,
                    onPressed: login,
                    child: Text("Continue".tl),
                  ),
                const SizedBox(height: 24),
                if (widget.config.loginWebsite != null)
                  Button.text(
                    onPressed: () {
                      if (App.isLinux) {
                        loginWithWebview2();
                      } else {
                        loginWithWebview();
                      }
                    },
                    child: Text("Login with webview".tl),
                  ),
                const SizedBox(height: 8),
                if (widget.config.registerWebsite != null)
                  Button.text(
                    onPressed: () =>
                        launchUrlString(widget.config.registerWebsite!),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        KcIcon(Symbols.link_rounded, size: 18),
                        const SizedBox(width: 8),
                        Text("Create Account".tl),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          ),
        ),
      ),
    );
  }

  void login() {
    if (widget.config.login != null) {
      if (username.isEmpty || password.isEmpty) {
        showToast(
          message: "Cannot be empty".tl,
          icon: KcIcon(Symbols.error_rounded, size: 18),
          context: context,
        );
        return;
      }
      setState(() {
        loading = true;
      });
      widget.config.login!(username, password).then((value) {
        // 请求期间用户可能已经退出登录页：不打这个守卫，setState 会抛
        // "called after dispose()"，成功分支的 context.pop() 也会弹错路由。
        if (!mounted) return;
        if (value.error) {
          context.showMessage(message: friendlySourceError(value.errorMessage));
          setState(() {
            loading = false;
          });
        } else {
          context.pop();
        }
      }).catchError((Object e, StackTrace s) {
        // 源脚本抛异常（断网、字段解析失败）时没有这条兜底，loading 会永远
        // 停在 true —— 按钮一直转圈，用户只能杀掉页面重进。
        Log.error("Login", e, s);
        if (!mounted) return;
        context.showMessage(message: updateFailureMessage(e));
        setState(() {
          loading = false;
        });
      });
    } else if (widget.config.validateCookies != null) {
      setState(() {
        loading = true;
      });
      var cookies = widget.config.cookieFields!
          .map((e) => _cookies[e] ?? '')
          .toList();
      widget.config.validateCookies!(cookies).then((value) {
        if (!mounted) return;
        if (value) {
          widget.source.data['account'] = 'ok';
          widget.source.saveData();
          context.pop();
        } else {
          context.showMessage(message: "Invalid cookies".tl);
          setState(() {
            loading = false;
          });
        }
      }).catchError((Object e, StackTrace s) {
        Log.error("Validate cookies", e, s);
        if (!mounted) return;
        context.showMessage(message: updateFailureMessage(e));
        setState(() {
          loading = false;
        });
      });
    }
  }

  void loginWithWebview() async {
    var url = widget.config.loginWebsite!;
    var title = '';
    bool success = false;

    void validate(InAppWebViewController c) async {
      // onNavigation 与 onTitleChange 会各触发一次，且页面内跳转还会叠加；
      // 不挡住已经成功的那次，会对同一份 cookie 重复 saveData 并连弹两次路由。
      if (success) return;
      if (widget.config.checkLoginStatus != null &&
          widget.config.checkLoginStatus!(url, title)) {
        var cookies = (await c.getCookies(url)) ?? [];
        var localStorageItems = await c.webStorage.localStorage.getItems();
        var mappedLocalStorage = <String, dynamic>{};
        for (var item in localStorageItems) {
          if (item.key != null) {
            mappedLocalStorage[item.key!] = item.value;
          }
        }
        widget.source.data['_localStorage'] = mappedLocalStorage;
        await widget.source.saveData();
        SingleInstanceCookieJar.instance?.saveFromResponse(
          Uri.parse(url),
          cookies,
        );
        success = true;
        widget.config.onLoginWithWebviewSuccess?.call();
        App.mainNavigatorKey?.currentContext?.pop();
      }
    }

    await context.to(
      () => AppWebview(
        initialUrl: widget.config.loginWebsite!,
        onNavigation: (u, c) {
          url = u;
          validate(c);
          return false;
        },
        onTitleChange: (t, c) {
          title = t;
          validate(c);
        },
      ),
    );
    if (success && mounted) {
      widget.source.data['account'] = 'ok';
      widget.source.saveData();
      context.pop();
    }
  }

  // for linux
  void loginWithWebview2() async {
    if (!await DesktopWebview.isAvailable()) {
      // 原来只弹提示不 return，接着照样 open 一个必然失败的 webview，
      // 随后 _webview! 为 null，取 cookie / 执行 JS 全部空断言。
      if (!mounted) return;
      context.showMessage(message: "Webview is not available".tl);
      return;
    }

    var url = widget.config.loginWebsite!;
    var title = '';
    bool success = false;
    // 关窗回调会从两个地方来：native 的 onClose、以及下面 webview.close()
    // 之后手动补的那次。只允许 pop 一次 —— 否则会把底下的源管理页一起弹掉。
    bool popped = false;

    void onClose() {
      if (popped || !success || !mounted) return;
      popped = true;
      widget.source.data['account'] = 'ok';
      widget.source.saveData();
      context.pop();
    }

    void validate(DesktopWebview webview) async {
      // onTitleChange / onNavigation 会对同一份 cookie 反复触发，重复 saveData
      // 之外还会重复 pop。移动端那版早就有这个守卫，桌面这版漏了。
      if (success) return;
      if (widget.config.checkLoginStatus != null &&
          widget.config.checkLoginStatus!(url, title)) {
        var cookiesMap = await webview.getCookies(url);
        var cookies = <io.Cookie>[];
        cookiesMap.forEach((key, value) {
          cookies.add(io.Cookie(key, value));
        });
        SingleInstanceCookieJar.instance?.saveFromResponse(
          Uri.parse(url),
          cookies,
        );
        var localStorageJson = await webview.evaluateJavascript(
          "JSON.stringify(window.localStorage);",
        );
        var localStorage = <String, dynamic>{};
        try {
          var decoded = jsonDecode(localStorageJson ?? '');
          if (decoded is Map<String, dynamic>) {
            localStorage = decoded;
          }
        } catch (e) {
          Log.error("ComicSourcePage", "Failed to parse localStorage JSON\n$e");
        }
        widget.source.data['_localStorage'] = localStorage;
        await widget.source.saveData();
        success = true;
        widget.config.onLoginWithWebviewSuccess?.call();
        webview.close();
        onClose();
      }
    }

    var webview = DesktopWebview(
      initialUrl: widget.config.loginWebsite!,
      onTitleChange: (t, webview) {
        title = t;
        validate(webview);
      },
      onNavigation: (u, webview) {
        url = u;
        validate(webview);
      },
      onClose: onClose,
    );

    webview.open();
  }
}
