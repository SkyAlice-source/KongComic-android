part of 'components.dart';

// 错误文案归一化（isAuthError / friendlyErrorMessage / HTTP 状态码映射）
// 已上移到 lib/utils/translations.dart，供 NetworkError 与 SnackBar
// 等所有出错路径共用一份实现，避免两套映射各自漂移。

// 这里曾经有一个 AppLoadingIndicator（Center + CircularProgressIndicator），
// 自称「应用默认加载态的唯一实现」，实际全仓零调用 —— 真正的统一实现是下面
// 的 KcPageLoading。两个「唯一实现」并存只会让下一个人选错，已删除。

/// 慢网络提示 —— 加载态持续超过 [delay] 仍没有结果时，淡入一行说明。
///
/// 为什么需要它：请求的总超时是 15s，断网/弱网时用户会先盯着转圈或骨架屏
/// 十来秒。这段时间界面没有任何「还在努力」的信号，用户无法区分「正在
/// 加载」和「已经卡死」，容易直接杀进程。7s 出现，恰好落在超时之前，
/// 既不会在正常网络下闪一下，又能在真的慢时给出解释。
///
/// 计时器随组件销毁自动取消 —— 加载结束后本组件会整棵被替换掉。
class SlowLoadingHint extends StatefulWidget {
  const SlowLoadingHint({
    super.key,
    this.delay = const Duration(seconds: 7),
    this.chip = false,
  });

  final Duration delay;

  /// 叠在骨架屏等有内容画面上时置 true，加一层胶囊底保证可读。
  final bool chip;

  @override
  State<SlowLoadingHint> createState() => _SlowLoadingHintState();
}

class _SlowLoadingHintState extends State<SlowLoadingHint> {
  bool _visible = false;

  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.delay, () {
      if (!mounted) return;
      setState(() {
        _visible = true;
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget content = Text(
      "Network is slow, still loading…".tl,
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: kcCaption, color: cs.onSurfaceVariant),
    );
    if (widget.chip) {
      content = DecoratedBox(
        decoration: BoxDecoration(
          color: cs.surfaceContainerHigh.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(kcRadius16),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: kcSpaceLg,
            vertical: kcSpaceSm,
          ),
          child: content,
        ),
      );
    }
    // AnimatedSize 让提示从 0 高度长出来，避免出现瞬间跳动；
    // 未显示时占 0 高，不影响原有加载态居中。
    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOut,
      child: _visible
          ? Padding(
              padding: EdgeInsets.only(top: widget.chip ? 0 : kcSpaceMd),
              child: content,
            )
          : const SizedBox(width: double.infinity, height: 0),
    );
  }
}

/// 给骨架屏这类「铺满整块区域」的加载态叠一层慢网络提示。
///
/// 骨架屏本身是 GridView，没法在下面再塞一行，所以用 Stack 把提示浮在
/// 底部。提示自带胶囊底，压在灰色占位块上依然清晰。
class SlowLoadingOverlay extends StatelessWidget {
  const SlowLoadingOverlay({
    super.key,
    required this.child,
    this.delay = const Duration(seconds: 7),
  });

  final Widget child;

  final Duration delay;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: child),
        Positioned(
          left: kcSpaceLg,
          right: kcSpaceLg,
          bottom: 28,
          child: Center(child: SlowLoadingHint(delay: delay, chip: true)),
        ),
      ],
    );
  }
}

/// 一类错误配一套「图标 + 标题 + 下一步建议」。
///
/// 标题说的是「发生了什么」，建议说的是「我能做什么」，正文仍然保留
/// [friendlyErrorMessage] 给出的具体原因 —— 三层信息互不替代。
class _ErrorStyle {
  const _ErrorStyle({
    required this.icon,
    required this.title,
    required this.suggestion,
  });

  final IconData icon;
  final String title;
  final String suggestion;
}

/// 错误页图标前景：深色下走提亮一档的 [kcBrandColorOnDark]（16dp 小图标
/// 在暗底上用原色会发闷），AMOLED 保持零彩色走中性灰，浅色用品牌红。
Color _errorIconColor(BuildContext context) {
  if (kcIsAmoled()) return kcBrandAdaptive(context);
  return context.isDarkMode ? kcBrandColorOnDark : kcBrandColor;
}

_ErrorStyle _errorStyle(KcErrorKind kind) {
  return switch (kind) {
    KcErrorKind.network => _ErrorStyle(
      icon: Symbols.public_rounded,
      title: "Can't connect to the network".tl,
      suggestion:
          "Check Wi-Fi or mobile data, or try another line, then retry.".tl,
    ),
    KcErrorKind.auth => _ErrorStyle(
      icon: Symbols.lock_rounded,
      title: "Sign-in needed".tl,
      suggestion:
          "Log in to this source, then try again. If you're already logged in, sign in once more."
              .tl,
    ),
    KcErrorKind.blocked => _ErrorStyle(
      icon: Symbols.cancel_rounded,
      title: "Access blocked by the source".tl,
      suggestion:
          "Switch networks or lines, or wait a while before retrying.".tl,
    ),
    KcErrorKind.verification => _ErrorStyle(
      icon: Symbols.shield_rounded,
      title: "Verification needed".tl,
      suggestion:
          "Tap Verify to complete the check in the browser, then come back and retry."
              .tl,
    ),
    KcErrorKind.source => _ErrorStyle(
      icon: Symbols.code_rounded,
      title: "This source needs an update".tl,
      suggestion:
          "Update this source in Comic Sources; if the site has changed, remove it."
              .tl,
    ),
    KcErrorKind.server => _ErrorStyle(
      icon: Symbols.cloud_rounded,
      title: "Source server is busy".tl,
      suggestion:
          "Wait a moment and retry. You don't need to report this issue.".tl,
    ),
    KcErrorKind.notFound => _ErrorStyle(
      icon: Symbols.search_rounded,
      title: "Content not found".tl,
      suggestion:
          "It may have been removed. Go back and try another entry.".tl,
    ),
    KcErrorKind.unknown => _ErrorStyle(
      icon: Symbols.error_rounded,
      title: "Something went wrong".tl,
      suggestion:
          "Try again. If it keeps happening, view details and export the logs."
              .tl,
    ),
  };
}

/// 统一的整页/区块错误态。
///
/// 旧版无论哪种失败都只画一颗红感叹号 +「错误」+ 四行截断的文案，再把
/// 「导出日志」摆在主按钮下面：像开发者调试页，用户看不出原因，也不知道
/// 除了重试还能做什么。现在按 [classifyErrorMessage] 的类别换图标与标题，
/// 补一条可执行的建议；技术原文和日志导出收进「查看详情」，普通用户不会
/// 第一眼就撞见它们，需要反馈问题时又能长按复制。
class NetworkError extends StatefulWidget {
  const NetworkError({
    super.key,
    required this.message,
    this.retry,
    this.withAppbar = true,
    this.buttonText,
    this.action,
    this.title,
  });

  final String message;

  final void Function()? retry;

  final bool withAppbar;

  final String? buttonText;

  final Widget? action;

  /// 错误页顶栏标题。
  ///
  /// 默认空串：多数调用方是「整页替换」型的错误态（列表、浏览、搜索），
  /// 顶栏只承担返回，标题留给页面自己。但从别的页面「带着名字」进来的
  /// 详情类页面必须把名字传进来 —— 否则请求失败后顶栏只剩一颗返回箭头，
  /// 用户会以为自己被丢到了另一个页面。[Appbar] 自带单行省略，长标题不会撑破。
  final String? title;

  @override
  State<NetworkError> createState() => _NetworkErrorState();
}

class _NetworkErrorState extends State<NetworkError> {
  bool _showDetails = false;

  @override
  Widget build(BuildContext context) {
    final cfe = CloudflareException.fromString(widget.message);
    final cs = context.colorScheme;
    // Cloudflare 是已经判明的原因，直接给本地化文案；再过一次归一化会把
    // 英文环境里的这句 key 吞成「Unknown error」，白丢一次可解释的机会。
    final displayMessage = cfe == null
        ? friendlyErrorMessage(widget.message)
        : "Cloudflare verification required".tl;
    final errorKind = classifyErrorMessage(widget.message, displayMessage);
    final style = _errorStyle(errorKind);
    final rawText = widget.message.trim().isEmpty
        ? '—'
        : widget.message.trim();

    // Clash 22dp 纯白离线/报错卡片：居中收口，无满屏杂乱报错块。
    final content = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(kcRadius22),
        boxShadow: kcClashCardShadow(context),
      ),
      child: Material(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(kcRadius22),
        child: Padding(
          padding: const EdgeInsets.all(kcSpaceLg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
        // 低饱和圆形徽章：沿用全站强调色（AMOLED 自动退成灰阶），
        // 比一整颗高饱和红感叹号温和，又不丢失「这里出错了」的语义。
        Container(
          width: 68,
          height: 68,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: kcAccentSurface(context, alpha: 0.12),
          ),
          child: Center(
            child: KcIcon(style.icon, size: 30, color: _errorIconColor(context)),
          ),
        ),
        const SizedBox(height: kcSpace18),
        Text(
          style.title,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: kcSectionTitle,
            fontWeight: FontWeight.w600,
            color: cs.onSurface,
          ),
        ),
        const SizedBox(height: kcSpaceSm),
        // 不再 maxLines: 4 + 省略号：归一化后的建议型文案本来就长，
        // 截掉的往往正是「请切换网络后重试」这半句最有用的部分。
        Text(
          displayMessage,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: kcBody,
            color: cs.onSurfaceVariant,
            height: 1.4,
          ),
        ),
        const SizedBox(height: kcSpaceLg),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: kcSpaceMd,
            vertical: kcSpaceMd,
          ),
          decoration: BoxDecoration(
            color: kcTonalChip(context),
            borderRadius: BorderRadius.circular(kcCardRadius),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: kcSpaceXs / 2),
                child: KcIcon(Symbols.info_rounded, size: 16, color: _errorIconColor(context)),
              ),
              const SizedBox(width: kcSpaceSm),
              Expanded(
                child: Text(
                  style.suggestion,
                  style: TextStyle(
                    fontSize: kcCaption,
                    color: cs.onSurfaceVariant,
                    height: 1.45,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: kcSpaceLg),
        if (widget.retry != null)
          if (cfe != null)
            Button.filled(
              onPressed: () => passCloudflare(
                CloudflareException.fromString(widget.message)!,
                widget.retry!,
              ),
              child: Text('Verify'.tl),
            )
          else
            Wrap(
              alignment: WrapAlignment.center,
              spacing: kcSpaceSm,
              runSpacing: kcSpaceSm,
              children: [
                if (widget.action != null) widget.action!,
                if (errorKind == KcErrorKind.network && widget.action == null)
                  Material(
                    color: cs.surface,
                    borderRadius: BorderRadius.circular(kcPillRadius),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => App.mainNavigatorKey?.currentContext?.to(
                        () => const LocalComicsPage(),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: kcSpaceLg,
                          vertical: kcSpaceSm,
                        ),
                        child: Text(
                          "Go to local comics".tl,
                          style: TextStyle(
                            fontSize: kcBody,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                Button.filled(
                  onPressed: () => widget.retry?.call(),
                  child: Text(widget.buttonText ?? 'Retry'.tl),
                ),
              ],
            ),
        // 技术细节是给「需要反馈问题」的少数人准备的，默认收起。
        Button.text(
          onPressed: () => setState(() => _showDetails = !_showDetails),
          child: Text(_showDetails ? "Hide details".tl : "View details".tl),
        ),
        AnimatedSize(
          duration: kcReduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          child: _showDetails
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        "Technical details".tl,
                        style: TextStyle(
                          fontSize: kcCaption,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(height: kcSpace6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(kcSpaceMd),
                      decoration: BoxDecoration(
                        color: kcTonalChip(context),
                        borderRadius: BorderRadius.circular(kcCardRadius),
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 120),
                        child: SingleChildScrollView(
                          key: const PageStorageKey(
                            'kc_network_error_details',
                          ),
                          child: SelectableText(
                            rawText,
                            style: TextStyle(
                              fontSize: kcCaption,
                              color: cs.onSurfaceVariant,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Button.text(
                      onPressed: () {
                        saveFile(
                          data: utf8.encode(Log().toString()),
                          filename: 'log.txt',
                        );
                      },
                      child: Text("Export logs".tl),
                    ),
                  ],
                )
              : const SizedBox(width: double.infinity, height: 0),
        ),
      ],
    ),
        ),
      ),
    );

    // 根 tab 页底部有浮岛导航栏，错误卡片若不预留底边距，底部的「去看本地漫画 /
    // 重试 / 查看详情」按钮会被浮岛底栏压住点不到（K70 实机验证）。
    final pane = context.findAncestorStateOfType<NaviPaneState>();
    final bottomAvoid =
        pane != null &&
            pane.mounted &&
            pane.isRootTabPage &&
            MediaQuery.sizeOf(context).width < changePoint
        ? pane.bottomBarHeight + kcSpaceSm
        : 0.0;

    Widget body = LayoutBuilder(
      builder: (context, constraints) {
        // 平板 / 横屏下错误区会跟着内容区拉到 900dp 宽，建议卡片变成一条
        // 贴边细带、中间大片空白。收在弹窗级宽度里，重心回到屏幕中央。
        final contentMaxWidth = math.min<double>(
          kcChoiceDialogMaxWidth,
          constraints.maxWidth,
        );
        return SingleChildScrollView(
          // 显式 PageStorageKey：发现页等调用方在同一个 bucket 里存过 Map 类型的
          // 页面状态，若不指定 key，ScrollPosition.restoreScrollOffset 会把那份
          // Map 当 double? 读出来并抛类型错误，整页只剩一行异常文本。
          key: const PageStorageKey('kc_network_error_body'),
          child: ConstrainedBox(
            // 短内容在可用区域里居中；展开详情后内容变高，仍能滚动到底部。
            // 部分调用点把本组件塞在 Column / ScrollView 里，maxHeight 是
            // infinity，直接拿它当 minHeight 会触发 BoxConstraints 断言。
            constraints: BoxConstraints(
              minHeight: constraints.hasBoundedHeight
                  ? constraints.maxHeight
                  : 0,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: contentMaxWidth),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    kcSpaceLg,
                    kcSpaceLg,
                    kcSpaceLg,
                    kcSpaceLg + bottomAvoid,
                  ),
                  child: content,
                ),
              ),
            ),
          ),
        );
      },
    );
    if (widget.withAppbar) {
      body = Column(
        children: [
          Appbar(title: Text(widget.title ?? "")),
          Expanded(child: body),
        ],
      );
    }
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: body,
    );
  }
}

class ListLoadingIndicator extends StatelessWidget {
  const ListLoadingIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    // 和整页加载态同一套语言，只是缩小到 52dp：列表滚动到尾部时
    // 出现的是一只在爬的小人，而不是另一种风格的五个彩点。
    return const SizedBox(
      width: double.infinity,
      height: 80,
      child: Center(child: KcChibiCrawlLoading(charWidth: 52)),
    );
  }
}

class SliverListLoadingIndicator extends StatelessWidget {
  const SliverListLoadingIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    // SliverToBoxAdapter can not been lazy loaded.
    // Use SliverList to make sure the animation can be lazy loaded.
    return SliverList.list(
      children: const [SizedBox(), ListLoadingIndicator()],
    );
  }
}

abstract class LoadingState<T extends StatefulWidget, S extends Object>
    extends State<T> {
  bool isLoading = false;

  S? data;

  String? error;

  Future<Res<S>> loadData();

  Future<Res<S>> loadDataWithRetry() async {
    int retry = 0;
    // 重试总预算：失败得很快（5xx 几百毫秒）时多试几次几乎无感；但如果是
    // 15s 超时这种慢失败，再叠 3 次就是用户盯着骨架屏一分钟。所以超过一个
    // 完整超时周期就不再重试。
    const totalBudget = Duration(seconds: 16);
    final start = DateTime.now();
    while (true) {
      Res<S> res;
      final attemptStart = DateTime.now();
      try {
        res = await loadData();
      } catch (e) {
        // 源脚本 / 网络层直接抛异常（而不是返回 Res.error）时，以前这里没有
        // catch：Future 带着错误结束，isLoading 永远停在 true，界面就是一片
        // 转圈或骨架屏，也没有任何提示。统一转成错误态。
        res = Res<S>.error(friendlyError(e));
      }
      if (res.success) {
        return res;
      }
      if (!mounted) return res;
      // 只对可能自愈的错误重试。断网 / DNS 失败 / 证书问题是硬失败。
      final elapsed = DateTime.now().difference(start);
      final attemptCost = DateTime.now().difference(attemptStart);
      if (retry >= 3 ||
          elapsed > totalBudget ||
          // 单次就耗掉 8 秒以上（几乎都是撞上连接/接收超时），说明链路确实
          // 不通。此时再叠一轮重试，用户要盯着加载态多等一个完整超时周期，
          // 不如直接把失败抛给错误页。
          attemptCost > const Duration(seconds: 8) ||
          !isRetryableError(res.errorMessage)) {
        return res;
      }
      retry++;
      await Future.delayed(const Duration(milliseconds: 200));
    }
  }

  FutureOr<void> onDataLoaded() {}

  Widget buildContent(BuildContext context, S data);

  Widget? buildFrame(BuildContext context, Widget child) => null;

  Widget buildLoading() {
    return const KcPageLoading();
  }

  void retry() {
    setState(() {
      isLoading = true;
      error = null;
    });
    _performLoad();
  }

  /// 统一的「加载 → 落地」流程。两条入口（[initState] 与 [retry]）此前各写
  /// 一份 .then，且都没有兜住 [onDataLoaded] 抛异常的情况 —— 一旦它抛，
  /// isLoading 就停在 true，界面永远转圈。
  Future<void> _performLoad() async {
    final value = await loadDataWithRetry();
    if (!mounted) return;
    if (value.success) {
      try {
        data = value.data;
        await onDataLoaded();
      } catch (e) {
        if (!mounted) return;
        setState(() {
          isLoading = false;
          error = friendlyError(e);
        });
        return;
      }
      if (!mounted) return;
      setState(() {
        isLoading = false;
      });
    } else {
      setState(() {
        isLoading = false;
        error = rawSourceError(value.errorMessage);
      });
    }
  }

  Widget buildError() {
    return NetworkError(message: error!, retry: retry);
  }

  @override
  @mustCallSuper
  void initState() {
    isLoading = true;
    Future.microtask(_performLoad);
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    Widget child;

    if (isLoading) {
      child = buildLoading();
    } else if (error != null) {
      child = buildError();
    } else {
      child = buildContent(context, data!);
    }

    return buildFrame(context, child) ?? child;
  }
}

abstract class MultiPageLoadingState<T extends StatefulWidget, S extends Object>
    extends State<T> {
  bool _isFirstLoading = true;

  bool _isLoading = false;

  List<S>? data;

  String? _error;

  int _page = 1;

  int? _maxPage;

  Future<Res<List<S>>> loadData(int page);

  Widget? buildFrame(BuildContext context, Widget child) => null;

  Widget buildContent(BuildContext context, List<S> data);

  bool get isLoading => _isLoading || _isFirstLoading;

  bool get isFirstLoading => _isFirstLoading;

  bool get haveNextPage => _maxPage == null || _page <= _maxPage!;

  void nextPage() {
    if (_maxPage != null && _page > _maxPage!) return;
    if (_isLoading) return;
    _isLoading = true;
    Future.microtask(() async {
      // 抛异常也要把 _isLoading 收回来，否则后续翻页会被永久挡住。
      Res<List<S>> value;
      try {
        value = await loadData(_page);
      } catch (e) {
        value = Res<List<S>>.error(friendlyError(e));
      } finally {
        _isLoading = false;
      }
      if (!mounted) return;
      if (value.success) {
        _page++;
        if (value.subData is int) {
          _maxPage = value.subData as int;
        }
        setState(() {
          data!.addAll(value.data);
        });
      } else {
        var message = friendlyError(value.errorMessage ?? "Network Error".tl);
        if (message.length > 20) {
          message = "${message.substring(0, 20)}...";
        }
        context.showMessage(message: message);
      }
    });
  }

  void reset() {
    setState(() {
      _isFirstLoading = true;
      _isLoading = false;
      data = null;
      _error = null;
      _page = 1;
    });
    firstLoad();
  }

  void firstLoad() {
    Future.microtask(() async {
      // 同 [nextPage]：异常必须落到错误态，不能把 _isFirstLoading 永远挂住。
      Res<List<S>> value;
      try {
        value = await loadData(_page);
      } catch (e) {
        value = Res<List<S>>.error(friendlyError(e));
      }
      if (!mounted) return;
      if (value.success) {
        _page++;
        if (value.subData is int) {
          _maxPage = value.subData as int;
        }
        setState(() {
          _isFirstLoading = false;
          data = value.data;
        });
      } else {
        setState(() {
          _isFirstLoading = false;
          _error = rawSourceError(value.errorMessage);
        });
      }
    });
  }

  @override
  void initState() {
    firstLoad();
    super.initState();
  }

  Widget buildLoading(BuildContext context) {
    return const KcPageLoading();
  }

  Widget buildError(BuildContext context, String error) {
    return NetworkError(withAppbar: false, message: error, retry: reset);
  }

  @override
  Widget build(BuildContext context) {
    Widget child;

    if (_isFirstLoading) {
      child = buildLoading(context);
    } else if (_error != null) {
      child = buildError(context, _error!);
    } else {
      child = NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.pixels ==
              notification.metrics.maxScrollExtent) {
            nextPage();
          }
          return false;
        },
        child: buildContent(context, data!),
      );
    }

    return buildFrame(context, child) ?? child;
  }
}

/// Q 版人物加载动画 —— 全应用加载态的统一实现。
///
/// 尺寸由 [charWidth] 一档控制（素材 720×420，横构图，四周已裁到画面边缘）：
/// - 整章图片列表、选图遮罩这类全屏加载用 96–110dp，五官与服饰都清晰；
/// - 单张图片的小格子用 52–60dp，人物细节会糊但剪影仍可辨认，视觉语言统一。
///
/// 素材是透明背景的 webp：底色由调用方的背景决定，深色阅读器与浅色列表
/// 共用同一份，不需要两套图。
///
/// 交互逻辑：
/// - [progress] 为 null：不确定态。人物原地爬（跑步机感），下方进度条改为流光。
/// - [progress] 为 0..1：确定态。**人物沿轨道从左爬到右，位置即进度**，爬到
///   头刚好加载完；下方进度条同步填充。
/// 进度已经由「人物位置 + 进度条」双重编码，所以不再显示百分比数字 —— 第三种
/// 表达既占高度又要额外视线跳转，在 52–60dp 的小格子里尤其局促。
/// 进度来自离散的字节上报，直接绑定会一顿一顿地弹，所以位置和条都走
/// 420ms 的缓动追赶目标值，视觉上是连续爬行。
///
/// 尊重系统「减少动态效果」：开启时人物静止、进度瞬间到位，只保留造型。
class KcChibiCrawlLoading extends StatefulWidget {
  const KcChibiCrawlLoading({
    super.key,
    this.charWidth = 96,
    this.progress,
    this.color,
  });

  /// 人物的显示宽度，轨道宽度按 1.5 倍自动推导。
  final double charWidth;

  /// 进度，0..1。null（或 NaN）表示不确定态。
  final double? progress;

  /// 进度条颜色，默认用主题 primary。
  final Color? color;

  @override
  State<KcChibiCrawlLoading> createState() => _KcChibiCrawlLoadingState();
}

class _KcChibiCrawlLoadingState extends State<KcChibiCrawlLoading>
    with TickerProviderStateMixin {
  /// 素材（assets/loading/chibi_crawl.webp）的高宽比，720×420。
  static const double _aspect = 420 / 720;

  /// 爬行周期：一次手脚交替 + 身体起伏。
  late final AnimationController _bob;
  late final AnimationController _shift;

  /// 复用的图片 widget —— 放在动画 builder 之外，避免每帧重建 element。
  Widget? _cachedChar;
  double _cachedCharWidth = 0;

  @override
  void initState() {
    super.initState();
    _bob = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat();
    _shift = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _syncProgress(initial: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _bob.stop();
      // 减少动效时不做追赶，进度直接落位。
      _snapProgress();
    } else if (!_bob.isAnimating) {
      _bob.repeat();
      _syncProgress();
    }
  }

  @override
  void didUpdateWidget(KcChibiCrawlLoading old) {
    super.didUpdateWidget(old);
    if (old.progress != widget.progress) _syncProgress();
  }

  @override
  void dispose() {
    _bob.dispose();
    _shift.dispose();
    super.dispose();
  }

  /// 把 [_shift] 推向当前进度（带缓动）；不确定态则归零。
  void _syncProgress({bool initial = false}) {
    final target = _target;
    if (target == null) {
      _shift.stop();
      _shift.value = 0;
      return;
    }
    if (initial || MediaQuery.of(context).disableAnimations) {
      _shift.value = target;
    } else {
      _shift.animateTo(target, curve: Curves.easeOutCubic);
    }
  }

  void _snapProgress() {
    final target = _target;
    if (target != null) {
      _shift.stop();
      _shift.value = target;
    }
  }

  double? get _target {
    final p = widget.progress;
    if (p == null || p.isNaN) return null;
    return p.clamp(0.0, 1.0);
  }

  Widget _character(double width, double height) {
    if (_cachedChar == null || _cachedCharWidth != width) {
      _cachedCharWidth = width;
      // 素材已裁到画面边缘，BoxFit.contain 下宽高比一致、不会留白，
      // 所以「人物框」= 「可见轮廓」，跨轨移动的距离就是视觉上的位移。
      _cachedChar = RepaintBoundary(
        child: Image.asset(
          'assets/loading/chibi_crawl.webp',
          width: width,
          height: height,
          // 必须显式指定 fit：fit 为 null 时 RenderImage 按图片原始像素尺寸绘制，
          // 720×420 的素材塞进 110×64 会被裁成「只剩一个脑袋」。
          fit: BoxFit.contain,
          // high（三次插值）在缩小采样时比 bilinear 锐利，人物五官和发丝
          // 不会糊成一团；这只影响采样，不影响每帧的绘制次数。
          filterQuality: FilterQuality.high,
          gaplessPlayback: true,
        ),
      );
    }
    return _cachedChar!;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final accent = widget.color ?? cs.primary;
    final charW = widget.charWidth;
    final charH = charW * _aspect;
    final trackW = charW * 1.5;
    final determinate = _target != null;

    return AnimatedBuilder(
      animation: Listenable.merge([_bob, _shift]),
      builder: (context, _) {
        final phase = _bob.isAnimating ? _bob.value : 0.0;
        final wave = math.sin(phase * 2 * math.pi);
        // 平滑后的进度：位置与进度条同源，永不失步。
        final t = _shift.value;
        final travel = trackW - charW;

        // 确定态从左爬到右；不确定态在中段原地爬，前后小幅挪动。
        final x = determinate ? travel * t : travel * 0.5 + wave * charW * 0.06;
        // 爬行时身体轻微上下颠簸。
        final dy = wave * (determinate ? 1.6 : 2.2);
        final tilt = math.sin(phase * 2 * math.pi + 0.6) * 0.035;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: trackW,
              height: charH + 4,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: x,
                    bottom: 2,
                    width: charW,
                    height: charH,
                    child: Transform.translate(
                      offset: Offset(0, -dy),
                      child: Transform.rotate(
                        angle: tilt,
                        alignment: Alignment.bottomCenter,
                        child: _character(charW, charH),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: trackW,
              height: 3,
              child: CustomPaint(
                painter: _CrawlTrackPainter(
                  value: determinate ? t : null,
                  phase: phase,
                  color: accent,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 爬行轨道下方的细进度条：确定态左对齐填充，不确定态一段流光循环。
class _CrawlTrackPainter extends CustomPainter {
  const _CrawlTrackPainter({
    required this.value,
    required this.phase,
    required this.color,
  });

  /// 0..1；null 表示不确定态。
  final double? value;

  /// 循环相位，驱动不确定态的流光位置。
  final double phase;

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rr = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.height / 2),
    );
    canvas.drawRRect(rr, Paint()..color = color.withValues(alpha: 0.16));

    canvas.save();
    canvas.clipRRect(rr);

    final v = value;
    if (v != null) {
      final w = size.width * v;
      // 低于 1px 时也画出来，避免刚起步的进度「看不见」。
      if (w > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(0, 0, math.max(w, size.height), size.height),
            Radius.circular(size.height / 2),
          ),
          Paint()..color = color,
        );
      }
    } else {
      // 流光：一段高亮带从左侧滑出、右侧淡出。
      final bandW = size.width * 0.34;
      final dx = (size.width + bandW) * phase - bandW;
      final rect = Rect.fromLTWH(dx, 0, bandW, size.height);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            colors: [
              color.withValues(alpha: 0),
              color.withValues(alpha: 0.95),
              color.withValues(alpha: 0),
            ],
          ).createShader(rect),
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_CrawlTrackPainter old) =>
      old.value != value || old.phase != phase || old.color != color;
}

/// 横条进度 —— 与爬行小人脚下那条**同一个 painter、同一个 3dp 高度**。
///
/// 用在「有真实字节进度、但不适合放人物」的地方：封面查看器、图片收藏查看器。
/// 这两处是 PhotoView 的 loadingBuilder，能拿到 [ImageChunkEvent] 的已下载字节
/// 与总字节，所以百分比是真数字；服务器没给 Content-Length 时 [value] 为 null，
/// 自动退化成流光条 —— 而不是显示一个假的 0%。
///
/// 为什么要换掉原来的小圆环：`expectedTotalBytes` 一旦可用，圆环就在 20dp 里
/// 画一个勉强能看出角度的弧，用户读不出「还剩多少」；而横条本身长度就是刻度，
/// 百分比只是把它翻译成数字。
class KcTrackProgress extends StatefulWidget {
  const KcTrackProgress({
    super.key,
    this.value,
    this.width = 140,
    this.color,
    this.showPercent = true,
  });

  /// 0..1。null / NaN 表示拿不到总字节，走不确定态。
  final double? value;

  /// 条的长度。默认 140，和整页档爬行轨道的宽度同量级。
  final double width;

  /// 默认用主题 primary，和爬行轨道一致。
  final Color? color;

  final bool showPercent;

  @override
  State<KcTrackProgress> createState() => _KcTrackProgressState();
}

class _KcTrackProgressState extends State<KcTrackProgress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flow;

  @override
  void initState() {
    super.initState();
    _flow = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    if (_target == null) _flow.repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(KcTrackProgress old) {
    super.didUpdateWidget(old);
    if ((old.value == null) != (widget.value == null)) _syncAnimation();
  }

  @override
  void dispose() {
    _flow.dispose();
    super.dispose();
  }

  /// 只有不确定态才需要动画；确定态让条停住，省掉一份常驻 ticker。
  void _syncAnimation() {
    final indefinite = _target == null;
    if (!indefinite) {
      _flow.stop();
      return;
    }
    if (MediaQuery.of(context).disableAnimations) {
      _flow.stop();
      _flow.value = 0;
    } else if (!_flow.isAnimating) {
      _flow.repeat();
    }
  }

  double? get _target {
    final v = widget.value;
    if (v == null || v.isNaN) return null;
    return v.clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final accent = widget.color ?? cs.primary;
    final target = _target;

    final bar = SizedBox(
      width: widget.width,
      height: 3,
      child: AnimatedBuilder(
        animation: _flow,
        builder: (context, _) => CustomPaint(
          painter: _CrawlTrackPainter(
            value: target,
            phase: _flow.value,
            color: accent,
          ),
        ),
      ),
    );

    if (target == null || !widget.showPercent) {
      return Center(child: bar);
    }

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          bar,
          const SizedBox(height: 6),
          Text(
            '${(target * 100).round()}%',
            // 等宽数字：从 9% 到 10% 时宽度不变，数字不会左右跳。
            style: TextStyle(
              fontSize: kcCaption,
              height: 1.0,
              color: cs.onSurfaceVariant.withValues(alpha: 0.75),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// 行内加载小圆环 —— 按钮、图标位、状态角标里的「在忙」。
///
/// 尺寸只有三档：12 / 16 / 20。此前全仓是 12/14/16/18/20/24 六种直径、
/// 1.5/1.6/1.8/2/默认 五种线宽 —— 同一个列表里，「检查更新」和「点赞提交」
/// 两件轻重完全不同的事，看起来却一样粗、一样大。
///
/// 动画不用 M3 默认的「旋转 + 弧长伸缩 + 波浪」：那套在 12~20dp 里会一顿一顿，
/// 而且和横条进度条的匀速流光不是同一种节奏。这里固定 260° 弧、匀速 1.1s 一圈，
/// 底圈给 14% 淡色，让「还有多少没转完」有个参照 —— 这也是它和裸圆环唯一的
/// 形态差别。
class KcInlineSpinner extends StatefulWidget {
  const KcInlineSpinner({super.key, this.size = 16, this.color});

  /// 直径，建议只用 12 / 16 / 20 三档。
  final double size;

  /// 默认取 onSurfaceVariant（中性，不跟主题色抢注意力）。
  final Color? color;

  @override
  State<KcInlineSpinner> createState() => _KcInlineSpinnerState();
}

class _KcInlineSpinnerState extends State<KcInlineSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin;

  @override
  void initState() {
    super.initState();
    _spin = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      if (_spin.isAnimating) _spin.stop();
    } else if (!_spin.isAnimating) {
      _spin.repeat();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color =
        widget.color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return SizedBox.square(
      dimension: widget.size,
      child: AnimatedBuilder(
        animation: _spin,
        builder: (context, _) => CustomPaint(
          painter: _ArcSpinnerPainter(phase: _spin.value, color: color),
        ),
      ),
    );
  }
}

/// 固定弧长匀速旋转的细弧。线宽按直径走：12dp 用 1.6，其余 2。
class _ArcSpinnerPainter extends CustomPainter {
  const _ArcSpinnerPainter({required this.phase, required this.color});

  /// 0..1，一圈的相位。
  final double phase;

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final strokeWidth = size.shortestSide <= 12 ? 1.6 : 2.0;
    final radius = (size.shortestSide - strokeWidth) / 2;
    if (radius <= 0) return;
    final center = Offset(size.width / 2, size.height / 2);
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..color = color.withValues(alpha: 0.14),
    );

    // 260° 留 100° 缺口：缺口太小像满圈，太大像碎裂的三段。
    const sweep = 260 * math.pi / 180;
    canvas.drawArc(
      rect,
      phase * 2 * math.pi - math.pi / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: 0.95),
    );
  }

  @override
  bool shouldRepaint(_ArcSpinnerPainter old) =>
      old.phase != phase || old.color != color;
}

/// 页面 / 大区块的加载态：爬行人物 + 慢网络提示。
///
/// 全应用「整块内容在载入」只保留这一种画法。此前二十多处各写一个
/// `Center(child: CircularProgressIndicator())`：尺寸（24/32/48）、颜色
/// （默认 / 品牌红）、有没有慢网络提示，全凭当时的心情，页面之间跳来跳去
/// 加载样式一直在变。收口到这里之后，换素材、调节奏只改一处。
///
/// 尺寸分三档，按容器高度选，别硬塞：
/// - 110：整页 / 整屏（详情页、评论页、探索页、收藏同步）；
/// - 88：半屏区块（聚合搜索结果、240 高的 sliver 占位）；
/// - 52：列表底部「加载更多」（见 [ListLoadingIndicator]）。
class KcPageLoading extends StatelessWidget {
  const KcPageLoading({
    super.key,
    this.charWidth = 110,
    this.showSlowHint = true,
    this.color,
  });

  final double charWidth;

  /// 超过 7s 仍未结束时的「网络较慢」说明。列表底部、按钮内联等
  /// 空间局促的场景关掉。
  final bool showSlowHint;

  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          KcChibiCrawlLoading(charWidth: charWidth, color: color),
          if (showSlowHint) const SlowLoadingHint(),
        ],
      ),
    );
  }
}
