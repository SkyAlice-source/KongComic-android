part of "components.dart";

void showToast({
  required String message,
  required BuildContext context,
  Widget? icon,
  Widget? trailing,
  int? seconds,
}) {
  var newEntry = OverlayEntry(
    builder: (context) => _ToastOverlay(
      message: message,
      icon: icon,
      trailing: trailing,
      bottomInset: _toastBottomInset(context),
    ),
  );

  var state = context.findAncestorStateOfType<OverlayWidgetState>();

  state?.addOverlay(newEntry);

  Timer(Duration(seconds: seconds ?? 2), () => state?.remove(newEntry));
}

/// Toast 距屏幕底边的距离。
///
/// 根 tab 页底部有一块浮岛底栏（栏体 + 外边距 + 系统手势区，约 92dp），
/// 提示如果还按 24dp 贴底，就会正好压在 5 个 tab 上 —— 用户刚点完「已收藏」，
/// 视线却被提示挡住，也看不清自己点了哪个 tab。这里查到 [NaviPaneState]
/// 就整体抬到栏体上方；子页面（详情、阅读器）没有底栏，仍是 24dp。
///
/// 走 [NaviPaneState.active] 兜底是因为 [showUndoMessage] 拿的是
/// `App.rootContext`（在 NaviPane 之上，向上查不到 State），而这类「删除后可
/// 撤销」的提示几乎都发生在根 tab 页。
double _toastBottomInset(BuildContext context) {
  final pane =
      context.findAncestorStateOfType<NaviPaneState>() ?? NaviPaneState.active;
  if (pane == null || !pane.mounted || !pane.isRootTabPage) return 24;
  return pane.bottomBarHeight + kcSpaceSm;
}

/// 破坏性操作后的「撤销」提示。
///
/// 复用 [showToast] 的 Overlay 通道与外观，但窗口拉长到 5 秒并提供明确的
/// Undo 按钮：确认弹窗只能防误触，删完之后发现删错仍需重新搜索，这一步
/// 补的是「反悔」。成功撤销由调用方用界面内反馈（列表刷新）表达，不再叠
/// 第二条 Toast；只有撤销失败才提示错误。
void showUndoMessage({
  required String message,
  required VoidCallback onUndo,
  int seconds = 5,
}) {
  final context = App.rootContext;
  final state = context.findAncestorStateOfType<OverlayWidgetState>();
  if (state == null) return;

  late final OverlayEntry entry;
  Timer? timer;
  var dismissed = false;
  void dismiss() {
    if (dismissed) return;
    dismissed = true;
    // 点了 Undo 就把自动收起的 Timer 一起取消，否则它还会挂满 5 秒并
    // 持有已移除的 entry（页面销毁后尤其容易变成悬挂回调）。
    timer?.cancel();
    state.remove(entry);
  }

  entry = OverlayEntry(
    builder: (_) => _ToastOverlay(
      message: message,
      bottomInset: _toastBottomInset(context),
      trailing: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          dismiss();
          onUndo();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: kcMinTapTarget,
            minHeight: kcMinTapTarget,
          ),
          child: Center(
            child: Text(
              "Undo".tl,
              style: TextStyle(
                // inverseSurface 底上的强调色：M3 保证与底色有足够对比，
                // 不需要再猜浅/深色该用哪一级灰。
                color: Theme.of(context).colorScheme.inversePrimary,
                fontSize: kcSubtitle,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  state.addOverlay(entry);
  timer = Timer(Duration(seconds: seconds), dismiss);
}

class _ToastOverlay extends StatelessWidget {
  const _ToastOverlay({
    required this.message,
    required this.bottomInset,
    this.icon,
    this.trailing,
  });

  final String message;

  /// 距屏幕底边的基准距离（不含键盘）。根 tab 页会抬到浮岛底栏上方。
  final double bottomInset;

  final Widget? icon;

  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final reduce = kcReduceMotion(context);
    final cs = Theme.of(context).colorScheme;
    final card = Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(kcRadius16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          color: cs.inverseSurface,
          borderRadius: BorderRadius.circular(kcRadius16),
          elevation: 0,
          textStyle: TextStyle(color: cs.onInverseSurface),
          child: IconTheme(
            data: IconThemeData(color: cs.onInverseSurface),
            child: IntrinsicWidth(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  vertical: kcSpaceSm,
                  horizontal: kcSpaceLg,
                ),
                constraints: BoxConstraints(maxWidth: context.width - 32),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) icon!.paddingRight(8),
                    Expanded(
                      child: Text(
                        message,
                        style: const TextStyle(
                          fontSize: kcSubtitle,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (trailing != null) trailing!.paddingLeft(8),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return Positioned(
      bottom: bottomInset + MediaQuery.of(context).viewInsets.bottom,
      left: 0,
      right: 0,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: reduce
            ? card
            : TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.0, end: 1.0),
                duration: const Duration(milliseconds: 180),
                curve: kcSpring,
                child: card,
                builder: (_, t, child) {
                  final opacity = t.clamp(0.0, 1.0);
                  return Opacity(
                    opacity: opacity,
                    child: Transform.translate(
                      offset: Offset(0, (1 - t) * 12),
                      child: Transform.scale(
                        scale: 0.94 + 0.06 * t,
                        child: child,
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

/// Active update banner entry, so we never stack multiple banners.
OverlayEntry? _activeUpdateBanner;

/// Shows an in-app notification banner at the top of the screen when followed
/// comics get new updates. The banner shows a cover thumbnail + title and is
/// tappable to open the Follow Updates page. It auto-dismisses after a few
/// seconds. Reuses the same [OverlayWidgetState] channel as [showToast].
void showUpdateBanner({
  required int count,
  required String? coverPath,
  required String title,
  required String subtitle,
  VoidCallback? onTap,
}) {
  final state = App.rootContext.findAncestorStateOfType<OverlayWidgetState>();
  if (state == null) return;

  // 必须走 state.remove()：直接 OverlayEntry.remove() 只从 Overlay 摘掉，
  // 不会从 state.entries 列表移除 —— 死 entry 留在列表里，之后任何一次
  // removeAll() 再对它调 remove()（_overlay 已 null）会触发 debug 断言。
  final old = _activeUpdateBanner;
  if (old != null) {
    state.remove(old);
    _activeUpdateBanner = null;
  }

  final entry = OverlayEntry(
    builder: (context) => _UpdateBannerOverlay(
      count: count,
      coverPath: coverPath,
      title: title,
      subtitle: subtitle,
      onTap: onTap,
    ),
  );
  _activeUpdateBanner = entry;
  state.addOverlay(entry);
  Timer(const Duration(seconds: 4), () {
    if (_activeUpdateBanner == entry) {
      state.remove(entry);
      _activeUpdateBanner = null;
    }
  });
}

class _UpdateBannerOverlay extends StatelessWidget {
  const _UpdateBannerOverlay({
    required this.count,
    required this.coverPath,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final int count;
  final String? coverPath;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final colorScheme = Theme.of(context).colorScheme;
    return Positioned(
      top: top + 8,
      left: 8,
      right: 8,
      child: SafeArea(
        top: false,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: -1.2, end: 0),
          // 后台触发的横幅本来就会突然滑入；「移除动画」时改为原地出现，
          // 避免整块内容从屏幕外掉下来（自动消失的 4s 计时保持不变）。
          duration: kcReduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          builder: (context, value, child) => Transform.translate(
            offset: Offset(0, value * (top + 120)),
            child: child,
          ),
          child: Material(
            color: Colors.transparent,
            child: GestureDetector(
              onTap: onTap,
              child: Container(
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(kcRadius16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.25),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    if (coverPath != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(kcRadius8),
                        child: CachedNetworkImage(
                          imageUrl: coverPath!,
                          width: 46,
                          height: 60,
                          fit: BoxFit.cover,
                          placeholder: (context, url) => Container(
                            width: 46,
                            height: 60,
                            color: colorScheme.surfaceContainerHighest,
                          ),
                          errorWidget: (context, url, error) => Container(
                            width: 46,
                            height: 60,
                            color: colorScheme.surfaceContainerHighest,
                            child: KcIcon(Symbols.image_rounded, size: 20, color: colorScheme.onSurfaceVariant),
                          ),
                        ),
                      ).paddingRight(12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            style: TextStyle(fontSize: kcSubtitle),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            style: TextStyle(
                              fontSize: kcBody,
                            ).copyWith(color: colorScheme.onSurfaceVariant),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    KcIcon(Symbols.chevron_right_rounded, size: 18, color: kcBrandAdaptive(context)).paddingLeft(8),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class OverlayWidget extends StatefulWidget {
  const OverlayWidget(this.child, {super.key});

  final Widget child;

  @override
  State<OverlayWidget> createState() => OverlayWidgetState();
}

class OverlayWidgetState extends State<OverlayWidget> {
  final overlayKey = GlobalKey<OverlayState>();

  var entries = <OverlayEntry>[];

  void addOverlay(OverlayEntry entry) {
    if (overlayKey.currentState != null) {
      overlayKey.currentState!.insert(entry);
      entries.add(entry);
    }
  }

  void remove(OverlayEntry entry) {
    if (entries.remove(entry)) {
      entry.remove();
    }
  }

  void removeAll() {
    for (var entry in entries) {
      entry.remove();
    }
    entries.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Overlay(
      key: overlayKey,
      initialEntries: [OverlayEntry(builder: (context) => widget.child)],
    );
  }
}

void showDialogMessage(BuildContext context, String title, String message) {
  showDialog(
    context: context,
    builder: (context) => ContentDialog(
      title: title,
      content: Text(message).paddingHorizontal(16),
      actions: [Button.filled(onPressed: context.pop, child: Text("OK".tl))],
    ),
  );
}

Future<void> showConfirmDialog({
  required BuildContext context,
  required String title,
  required String content,
  required void Function() onConfirm,
  String confirmText = "Confirm",
  Color? btnColor,
}) {
      return showDialog(
    context: context,
    builder: (context) => ContentDialog(
      title: title,
      content: Text(content).paddingHorizontal(16).paddingVertical(8),
      actions: [
        _kcDialogCancelPill(context, "Cancel".tl, context.pop),
        const SizedBox(width: kcSpaceSm),
        _kcDialogConfirmPill(
          context,
          confirmText.tl,
          () {
            context.pop();
            onConfirm();
          },
          color: btnColor,
        ),
      ],
    ),
  );
}

Widget _kcDialogCancelPill(
  BuildContext context,
  String label,
  VoidCallback onTap,
) {
  final cs = Theme.of(context).colorScheme;
  return Material(
    color: cs.surfaceContainer,
    borderRadius: BorderRadius.circular(kcPillRadius),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: kcBody,
            fontWeight: FontWeight.w600,
            color: cs.onSurfaceVariant,
          ),
        ),
      ),
    ),
  );
}

Widget _kcDialogConfirmPill(
  BuildContext context,
  String label,
  VoidCallback onTap, {
  Color? color,
}) {
  final bg = color ?? kcAccentColor(context);
  return Material(
    color: bg,
    borderRadius: BorderRadius.circular(kcPillRadius),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.center,
        child: Text(
          label,
          style: const TextStyle(
            fontSize: kcBody,
            fontWeight: FontWeight.w600,
            color: kcOnAccentColor,
          ),
        ),
      ),
    ),
  );
}

class LoadingDialogController {
  double? _progress;

  String? _message;

  void Function()? _closeDialog;

  void Function(double? value)? _serProgress;

  void Function(String message)? _setMessage;

  bool closed = false;

  Timer? _timeoutTimer;

  /// 启动一个超时看门狗：超过 [duration] 后自动关闭对话框并触发 [onTimeout]。
  ///
  /// 用于兜底「业务代码忘记调用 [close]」或「后台请求永久挂起」导致加载框
  /// 永远不消失的情况。正常完成时 [close] 会自动取消计时器，不会误触发。
  void startTimeout(Duration duration, {void Function()? onTimeout}) {
    _cancelTimeout();
    _timeoutTimer = Timer(duration, () {
      if (closed) return;
      close();
      onTimeout?.call();
    });
  }

  void _cancelTimeout() {
    _timeoutTimer?.cancel();
    _timeoutTimer = null;
  }

  void close() {
    if (closed) {
      return;
    }
    closed = true;
    _cancelTimeout();
    final closeDialog = _closeDialog;
    if (closeDialog != null) {
      closeDialog();
    } else {
      // The caller got hold of the controller before `showLoadingDialog`
      // finished attaching the route (i.e. `_closeDialog` was still null).
      // Retry once on the next microtask, by which point it is assigned.
      Future.microtask(() {
        if (closed) {
          _closeDialog?.call();
        }
      });
    }
  }

  void setProgress(double? value) {
    if (closed) {
      return;
    }
    _serProgress?.call(value);
  }

  void setMessage(String message) {
    if (closed) {
      return;
    }
    _setMessage?.call(message);
  }
}

LoadingDialogController showLoadingDialog(
  BuildContext context, {
  void Function()? onCancel,
  bool barrierDismissible = true,
  bool allowCancel = true,
  String? message,
  String cancelButtonText = "Cancel",
  bool withProgress = false,
  Duration? timeout = const Duration(seconds: 120),
  void Function()? onTimeout,
}) {
  var controller = LoadingDialogController();
  controller._message = message;

  if (withProgress) {
    controller._progress = 0;
  }

  var loadingDialogRoute = DialogRoute(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (BuildContext context) {
      return StatefulBuilder(
        builder: (context, setState) {
          controller._serProgress = (value) {
            setState(() {
              controller._progress = value;
            });
          };
          controller._setMessage = (message) {
            setState(() {
              controller._message = message;
            });
          };
          final progress = controller._progress;
          final cs = context.colorScheme;
          final isDark = cs.brightness == Brightness.dark;
          final clamped = (progress == null || progress.isNaN)
              ? null
              : progress.clamp(0.0, 1.0);
          return Dialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(kcSurfaceRadius),
              side: BorderSide(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.black.withValues(alpha: 0.06),
                width: kcHairline,
              ),
            ),
            insetPadding: const EdgeInsets.symmetric(horizontal: kcSpaceLg * 2),
            elevation: 6,
            shadowColor: cs.shadow.withValues(alpha: 0.14),
            backgroundColor: isDark
                ? cs.surfaceContainerHigh
                : kcTonalCard(context),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                kcSpaceLg,
                kcSpaceLg,
                kcSpaceLg,
                allowCancel ? kcSpaceMd : kcSpaceLg,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          controller._message ?? 'Loading'.tl,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: kcBody,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                      if (withProgress && clamped != null) ...[
                        const SizedBox(width: kcSpaceMd),
                        Text(
                          '${(clamped * 100).round()}%',
                          style: TextStyle(
                            fontSize: kcCaption,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurfaceVariant,
                            fontFeatures: const [
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: kcSpaceMd),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(kcPillRadius),
                    child: LinearProgressIndicator(
                      value: clamped,
                      minHeight: 6,
                      color: isDark
                          ? Color.alphaBlend(
                              kcAccentColor(context).withValues(alpha: 0.45),
                              cs.surface,
                            )
                          : kcAccentColor(context),
                      backgroundColor: cs.onSurface.withValues(
                        alpha: isDark ? 0.12 : 0.08,
                      ),
                    ),
                  ),
                  if (allowCancel) ...[
                    const SizedBox(height: kcSpaceMd),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Button.normal(
                        height: 36,
                        padding: const EdgeInsets.symmetric(
                          horizontal: kcSpaceLg,
                        ),
                        color: cs.onSurface.withValues(
                          alpha: isDark ? 0.10 : 0.06,
                        ),
                        onPressed: () {
                          controller.close();
                          onCancel?.call();
                        },
                        child: Text(
                          cancelButtonText.tl,
                          style: TextStyle(
                            fontSize: kcCaption,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      );
    },
  );

  var navigator = Navigator.of(context, rootNavigator: true);

  navigator.push(loadingDialogRoute).then((value) => controller.closed = true);

  controller._closeDialog = () {
    navigator.removeRoute(loadingDialogRoute);
  };

  // 全局加载框超时看门狗：默认 120s 兜底，防止「业务忘记 close / 请求永久
  // 挂起」导致加载框永久不消失。长任务（本地漫画导入、批量导出）请在调用处
  // 显式传 `timeout: null` 豁免，避免误伤仍在进行的后台任务。
  if (timeout != null) {
    controller.startTimeout(
      timeout,
      onTimeout: () {
        onTimeout?.call();
        if (onTimeout == null && context.mounted) {
          showToast(
            message: "Operation timed out, please retry".tl,
            context: context,
          );
        }
      },
    );
  }

  return controller;
}

class ContentDialog extends StatelessWidget {
  const ContentDialog({
    super.key,
    this.title, // 如果不传 title 将不会展示
    this.subtitle,
    this.headerIcon,
    required this.content,
    this.dismissible = true,
    this.actions = const [],
    this.showClose = false,
    this.contentPadding,
  });

  final String? title;

  /// 可选：标题下方的一行说明（如「选择导入方式」）。
  ///
  /// 传了它或 [headerIcon] 之后，标题栏会从「纯标题」切换成
  /// 「图标徽章 + 标题 + 说明」的富头部：弹窗点遮罩、按返回键都能退，不需要
  /// 再放第三个关闭入口；去掉 × 后标题靠左、与正文同一条起始线，顶部不再
  /// 左重右空。徽章只是给这类选择弹窗补一个视觉锚点。
  final String? subtitle;

  /// 可选：标题栏左侧的图标徽章（品牌红薄染底 + 品牌色图标）。
  ///
  /// 传了它（或 [subtitle]）即启用富头部样式。
  final IconData? headerIcon;

  final Widget content;

  final List<Widget> actions;

  final bool dismissible;

  /// 是否显示标题栏的关闭（×）按钮，默认**不显示**。
  ///
  /// 弹窗点遮罩 / 返回键即可退出，× 只是第三个关闭入口，还会把标题挤到一边、
  /// 与正文的左缘错开。只有极少数 `barrierDismissible: false` 且没有底部按钮、
  /// 必须给一个显式关闭入口的弹窗才需要传 `true`。
  final bool showClose;

  /// 对话框正文的水平内边距。
  ///
  /// 默认 `null`——正文由调用方自己负责内边距（历史行为，保持兼容）。
  /// 但裸 `Text` / `Column` 之类**不自带内边距**的内容如果不加，文字会直接顶到
  /// 对话框左边缘，与带 `leading` 的标题栏形成"标题有留白、正文贴边"的错位观感。
  /// 这类正文请传 [hPadding]。
  ///
  /// 反之，`ListTile` / `CheckboxListTile` / `RadioListTile` / `TabBar` 等自带
  /// 16dp 左右内边距的控件请保持 `null`，否则会变成 32dp 的双层缩进。
  final EdgeInsetsGeometry? contentPadding;

  /// 对话框正文推荐的水平内边距（与 `ListTile` 默认的一致，16dp）。
  static const EdgeInsets hPadding = EdgeInsets.symmetric(horizontal: kcSpaceLg);

  /// 富头部：图标徽章 + 标题 + 说明（见 [subtitle] / [headerIcon]）。
  ///
  /// 徽章用品牌色低透明度叠在弹窗面上（AMOLED 下随 [kcBrandAdaptive] 退成
  /// 中性灰），不做实心红块——弹窗里最重要的是标题文字，徽章只负责定位视线。
  Widget _buildRichHeader(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = kcBrandAdaptive(context);
    return Padding(
      // 左右收到 16：与正文（contentPadding: hPadding）左缘对齐。
      padding: const EdgeInsets.fromLTRB(kcSpaceLg, kcSpaceLg, kcSpaceMd, 0),
      child: Row(
        children: [
          if (headerIcon != null)
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(kcCardRadius),
              ),
              child: KcIcon(headerIcon!, size: 22, color: accent),
            ).paddingRight(kcSpaceMd),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title!,
                  style: TextStyle(
                    fontSize: kcTitleLarge,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                    height: 1.2,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: kcCaption,
                      height: 1.3,
                      color: scheme.onSurfaceVariant,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (showClose)
            Button.icon(
              icon: KcIcon(Symbols.close_rounded, size: 18),
              color: scheme.onSurfaceVariant.withValues(alpha: 0.85),
              onPressed: dismissible ? context.pop : () {},
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    var content = SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            if (subtitle != null || headerIcon != null)
              _buildRichHeader(context)
            else
              Padding(
                // 默认无 ×：标题左缘与正文（contentPadding: hPadding）对齐到 16；
                // 极少数显式开 showClose 的弹窗才退回 8，给图标热区留出余量。
                padding: EdgeInsets.fromLTRB(
                  showClose ? kcSpaceSm : kcSpaceLg,
                  10,
                  kcSpaceLg,
                  0,
                ),
                child: Row(
                  children: [
                    if (showClose)
                      Button.icon(
                        icon: KcIcon(Symbols.close_rounded, size: 18),
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurfaceVariant.withValues(alpha: 0.85),
                        // 不可关闭时给一个空回调：按钮保留但点击无效，
                        // 既暗示有关闭入口，又不破坏「非 dismissible」语义。
                        onPressed: dismissible ? context.pop : () {},
                      ),
                    Expanded(
                      child: Text(
                        title!,
                        style: TextStyle(
                          fontSize: kcTitleLarge,
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.onSurface,
                          height: 1.3,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            // 标题与正文之间留一口气：贴在一起时两段文字会挤成一坨。
            const SizedBox(height: 8),
          ],
          contentPadding == null
              ? this.content
              : Padding(padding: contentPadding!, child: this.content),
          const SizedBox(height: 14),
          // 动作区收一点左右内边距（12），让最后一颗按钮的右缘与标题右缘近似
          // 对齐；否则按钮会比正文更靠里，弹窗右下角显得塌陷。
          // 若调用方传入了 Expanded（如双等宽胶囊）则保持 Row；否则用右对齐 Wrap，
          // 避免 3 按钮弹窗在 360dp 窄屏 / 英文 / 大字号下横向溢出。
          (actions.any((w) => w is Expanded || w is Flexible)
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: actions,
                    )
                  : Align(
                      alignment: Alignment.centerRight,
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: kcSpaceSm,
                        runSpacing: kcSpaceXs,
                        children: actions,
                      ),
                    ))
              .paddingHorizontal(12),
          const SizedBox(height: 12),
        ],
      ),
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduce = kcReduceMotion(context);
    final dialog = Dialog(
      shape: RoundedRectangleBorder(
        // Clash 风格：对话框统一 24dp 大圆角 + 极细凝光描边
        borderRadius: BorderRadius.circular(kcSurfaceRadius),
        side: BorderSide(
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.06),
          width: 0.5,
        ),
      ),
      // 窄屏下 minWidth 已是「屏宽 - 16」，边距必须 ≤8，否则卡片会比可用宽度更宽而溢出屏外。
      insetPadding: context.width < 420
          ? const EdgeInsets.symmetric(horizontal: kcSpaceSm)
          : const EdgeInsets.symmetric(horizontal: kcSpaceLg),
      elevation: 6,
      shadowColor: context.colorScheme.shadow.withValues(alpha: 0.14),
      backgroundColor: isDark
          ? context.colorScheme.surfaceContainerHigh
          : kcTonalCard(context),
      child: AnimatedSize(
        duration: reduce ? Duration.zero : const Duration(milliseconds: 200),
        alignment: Alignment.topCenter,
        child: IntrinsicWidth(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 600,
              minWidth: math.min(400, context.width - 16),
            ),
            child: MediaQuery.removePadding(
              removeTop: true,
              removeBottom: true,
              context: context,
              child: content,
            ),
          ),
        ),
      ),
    );
    if (reduce) return dialog;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      child: dialog,
      builder: (_, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.scale(scale: 0.95 + 0.05 * t, child: child),
      ),
    );
  }
}

Future<void> showInputDialog({
  required BuildContext context,
  required String title,
  String? hintText,
  required FutureOr<Object?> Function(String) onConfirm,
  String? initialValue,
  String confirmText = "Confirm",
  String cancelText = "Cancel",
  RegExp? inputValidator,
  String? image,
  Uint8List? imageData,
}) {
  var controller = TextEditingController(text: initialValue);
  bool isLoading = false;
  String? error;

  // controller 是函数体局部创建的，dialog 关闭后必须释放，
  // 否则每次弹输入框泄漏一个 TextEditingController。
  return showDialog(
    context: context,
    builder: (context) {
      return StatefulBuilder(
        builder: (context, setState) {
          return ContentDialog(
            title: title,
            content: Column(
              children: [
                if (image != null)
                  SizedBox(
                    height: 108,
                    child: CachedNetworkImage(
                      imageUrl: image,
                      fit: BoxFit.none,
                    ),
                  ).paddingBottom(8),
                if (image == null && imageData != null)
                  SizedBox(
                    height: 108,
                    child: Image.memory(imageData, fit: BoxFit.none),
                  ).paddingBottom(8),
                TextField(
                  controller: controller,
                  decoration: kcInputDecoration(
                    context,
                    hintText: hintText,
                    errorText: error,
                  ),
                ).paddingHorizontal(12),
              ],
            ),
            actions: [
              _kcDialogCancelPill(context, cancelText.tl, context.pop),
              const SizedBox(width: kcSpaceSm),
              Button.filled(
                isLoading: isLoading,
                onPressed: () async {
                  if (inputValidator != null &&
                      !inputValidator.hasMatch(controller.text)) {
                    setState(() => error = "Invalid input".tl);
                    return;
                  }
                  var futureOr = onConfirm(controller.text);
                  Object? result;
                  if (futureOr is Future) {
                    setState(() => isLoading = true);
                    result = await futureOr;
                    // onConfirm 可能耗时较长（网络/磁盘）；期间对话框可能已被
                    // 关闭，StatefulBuilder 的 State 已 dispose，此时不能
                    // 再 setState / pop。
                    if (!context.mounted) return;
                    setState(() => isLoading = false);
                  } else {
                    result = futureOr;
                  }
                  if (result == null) {
                    context.pop();
                  } else {
                    setState(() => error = result.toString());
                  }
                },
                child: Text(confirmText.tl),
              ),
            ],
          );
        },
      );
    },
  ).whenComplete(() {
    // 路由 pop 瞬间退场动画仍在重建 TextField，延迟释放避免 use-after-dispose 崩溃。
    Future<void>.delayed(const Duration(milliseconds: 350), controller.dispose);
  });
}

void showInfoDialog({
  required BuildContext context,
  required String title,
  required String content,
  String confirmText = "OK",
}) {
  showDialog(
    context: context,
    builder: (context) {
      return ContentDialog(
        title: title,
        content: Text(content).paddingHorizontal(16).paddingVertical(8),
        actions: [
          Button.filled(onPressed: context.pop, child: Text(confirmText.tl)),
        ],
      );
    },
  );
}

Future<int?> showSelectDialog({
  required String title,
  required List<String> options,
  int? initialIndex,
}) {
  // 参考式样：下拉 Select 换成整列单选 + 右下红色胶囊「确认」。
  // 调用方（设置页 / JS UI）不用改：返回仍是选中的下标，取消 / 点遮罩为 null。
  return showKcRadioDialog<int>(
    context: App.rootContext,
    title: title,
    initial: initialIndex,
    options: [
      for (var i = 0; i < options.length; i++) (value: i, label: options[i]),
    ],
  );
}

/// 「保存图片」对话框的返回结果：文件名（不含扩展名）+ 输出格式。
class ImageSaveChoice {
  const ImageSaveChoice({required this.name, required this.format});

  /// 不含扩展名的文件名，例如 `海贼王_EP3_P12`。
  final String name;

  final ImageSaveFormat format;
}

/// 去掉用户手输文件名末尾的图片扩展名，避免存成 `封面.jpg.jpg`。
///
/// 对话框会按所选格式自动补后缀，输入框里只需要名字本身。
String _stripImageExtension(String name) => name.replaceFirst(
  RegExp(r'\.(png|jpe?g|webp|gif|bmp|avif|heic|heif)$', caseSensitive: false),
  '',
);

/// 弹出「保存图片」对话框：上半部分是文件名（可改），下半部分是格式三选一。
///
/// 返回 `null` 表示用户取消（不保存）。
///
/// - [initialName] 预填的文件名（不含扩展名），一般来自 [buildImageSaveName]。
/// - [originalExt] 原图扩展名（形如 `.webp`），用于「原格式」选项下实时显示
///   最终文件名后缀；PNG / JPG 的后缀由所选格式决定。
/// - [initialFormat] 默认选中的格式，默认「原格式」——不重新编码、画质零损失。
Future<ImageSaveChoice?> showImageSaveDialog(
  BuildContext context, {
  required String initialName,
  String originalExt = '',
  ImageSaveFormat initialFormat = ImageSaveFormat.original,
  bool darkFrosted = false,
}) async {
  final controller = TextEditingController(text: initialName);
  var format = initialFormat;

  Widget buildDialogBody(
    BuildContext ctx,
    StateSetter setState, {
    required bool frosted,
  }) {
    final scheme = ctx.colorScheme;
    final fg = frosted ? Colors.white : scheme.onSurface;
    final subFg = frosted
        ? Colors.white.withValues(alpha: 0.72)
        : scheme.onSurfaceVariant;
    final inputName = controller.text.trim().isEmpty
        ? initialName
        : controller.text.trim();
    final finalExt = format == ImageSaveFormat.original
        ? originalExt
        : format.ext;
    final finalName =
        '${_stripImageExtension(safeShareFileName(inputName))}$finalExt';

    void submit() {
      final input = controller.text.trim();
      Navigator.of(ctx).pop(
        ImageSaveChoice(
          name: _stripImageExtension(
            safeShareFileName(input.isEmpty ? initialName : input),
          ),
          format: format,
        ),
      );
    }

    final inputDecoration = frosted
        ? InputDecoration(
            labelText: "File name".tl,
            labelStyle: TextStyle(color: subFg, fontSize: kcBody),
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.08),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: kcSpaceMd,
              vertical: kcSpaceMd,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(kcCardRadius),
              borderSide: BorderSide(
                color: Colors.white.withValues(alpha: 0.14),
                width: kcHairline,
              ),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(kcCardRadius),
              borderSide: BorderSide(
                color: Colors.white.withValues(alpha: 0.14),
                width: kcHairline,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(kcCardRadius),
              borderSide: BorderSide(
                color: kcBrandAdaptive(ctx),
                width: 1.5,
              ),
            ),
          )
        : kcInputDecoration(ctx, labelText: "File name".tl);

    final fields = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: controller,
          maxLines: 2,
          minLines: 1,
          style: TextStyle(fontSize: kcBody, color: fg),
          onChanged: (_) => setState(() {}),
          decoration: inputDecoration,
        ),
        const SizedBox(height: kcSpace6),
        Text(
          "Will be saved as @name".tlParams({'name': finalName}),
          style: TextStyle(fontSize: kcCaption, color: subFg),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: kcSpaceMd),
        Text(
          "Format".tl,
          style: TextStyle(
            fontSize: kcBody,
            fontWeight: FontWeight.w600,
            color: subFg,
          ),
        ),
        const SizedBox(height: kcSpaceSm),
        for (final f in ImageSaveFormat.values)
          Padding(
            padding: const EdgeInsets.only(bottom: kcSpaceSm),
            child: _ImageSaveFormatTile(
              format: f,
              selected: f == format,
              darkFrosted: frosted,
              onTap: () => setState(() => format = f),
            ),
          ),
      ],
    );

    final cancelBtn = Expanded(
      child: KcPressScale(
        pressedScale: 0.96,
        child: Material(
          color: frosted
              ? Colors.white.withValues(alpha: 0.10)
              : scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(kcPillRadius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.of(ctx).pop(),
            child: SizedBox(
              height: kcMinTapTarget,
              child: Center(
                child: Text(
                  "Cancel".tl,
                  style: TextStyle(
                    fontSize: kcBody,
                    fontWeight: FontWeight.w600,
                    color: frosted ? Colors.white : scheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final saveBtn = Expanded(
      child: KcPressScale(
        pressedScale: 0.96,
        child: Material(
          color: kcAccentColor(ctx),
          borderRadius: BorderRadius.circular(kcPillRadius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: submit,
            child: SizedBox(
              height: kcMinTapTarget,
              child: Center(
                child: Text(
                  "Save".tl,
                  style: const TextStyle(
                    fontSize: kcBody,
                    fontWeight: FontWeight.w600,
                    color: kcOnAccentColor,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    if (!frosted) {
      return ContentDialog(
        title: "Save Image".tl,
        contentPadding: ContentDialog.hPadding,
        content: fields,
        actions: [
          Expanded(
            child: Row(
              children: [
                cancelBtn,
                const SizedBox(width: kcSpaceSm),
                saveBtn,
              ],
            ),
          ),
        ],
      );
    }

    final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(kcSurfaceRadius),
        ),
        child: BlurEffect(
          blurSigma: 18,
          child: Container(
            decoration: BoxDecoration(
              color: kcReaderHudBg.withValues(alpha: 0.94),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(kcSurfaceRadius),
              ),
              border: Border(
                top: BorderSide(
                  color: Colors.white.withValues(alpha: 0.14),
                  width: kcHairline,
                ),
              ),
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  kcSpaceLg,
                  kcSpaceSm,
                  kcSpaceLg,
                  kcSpaceLg,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(kcPillRadius),
                        ),
                      ),
                    ),
                    const SizedBox(height: kcSpaceMd),
                    Text(
                      "Save Image".tl,
                      style: const TextStyle(
                        fontSize: kcSectionTitle,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: kcSpaceMd),
                    fields,
                    const SizedBox(height: kcSpaceSm),
                    Row(
                      children: [
                        cancelBtn,
                        const SizedBox(width: kcSpaceSm),
                        saveBtn,
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  try {
    if (darkFrosted) {
      final baseTheme = ThemeData.dark(useMaterial3: true);
      final darkSheetTheme = baseTheme.copyWith(
        colorScheme: baseTheme.colorScheme.copyWith(
          primary: kcIsAmoled() ? kcDarkForeground : kcBrandColorOnDark,
          surface: kcReaderHudBg,
          onSurface: Colors.white,
          onSurfaceVariant: Colors.white.withValues(alpha: 0.72),
        ),
      );
      return await showModalBottomSheet<ImageSaveChoice>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black54,
        builder: (sheetCtx) => Theme(
          data: darkSheetTheme,
          child: StatefulBuilder(
            builder: (ctx, setState) =>
                buildDialogBody(ctx, setState, frosted: true),
          ),
        ),
      );
    }

    return await showDialog<ImageSaveChoice>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setState) =>
            buildDialogBody(ctx, setState, frosted: false),
      ),
    );
  } finally {
    // 路由 pop 瞬间退场动画仍在重建 TextField，延迟释放避免 use-after-dispose 崩溃。
    Future<void>.delayed(const Duration(milliseconds: 350), controller.dispose);
  }
}

/// 「保存图片」对话框里的单个格式选项：图标 + 名称 + 说明 + 右侧选中圆点。
class _ImageSaveFormatTile extends StatelessWidget {
  const _ImageSaveFormatTile({
    required this.format,
    required this.selected,
    required this.onTap,
    this.darkFrosted = false,
  });

  final ImageSaveFormat format;

  final bool selected;

  final VoidCallback onTap;

  final bool darkFrosted;

  IconData get _icon => switch (format) {
    ImageSaveFormat.original => Symbols.image_rounded,
    ImageSaveFormat.png => Symbols.high_quality_rounded,
    ImageSaveFormat.jpg => Symbols.compress_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final borderRadius = BorderRadius.circular(kcCardRadius);
    final bg = darkFrosted
        ? (selected
              ? kcAccentColor(context).withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: 0.06))
        : (selected
              ? kcAccentSurface(context, alpha: 0.10)
              : scheme.surfaceContainerLow);
    final borderColor = selected
        ? (darkFrosted ? kcBrandAdaptive(context) : kcAccentColor(context))
        : (darkFrosted
              ? Colors.white.withValues(alpha: 0.12)
              : kcHairlineColor(context));
    final titleColor = darkFrosted ? Colors.white : scheme.onSurface;
    final descColor = darkFrosted
        ? Colors.white.withValues(alpha: 0.70)
        : scheme.onSurfaceVariant;

    return KcPressScale(
      pressedScale: 0.98,
      child: Material(
        color: bg,
        borderRadius: borderRadius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: borderRadius,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: kcSpaceMd,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              border: Border.all(
                color: borderColor,
                width: selected ? 1.5 : kcHairline,
              ),
            ),
            child: Row(
              children: [
                KcIcon(
                  _icon,
                  size: 20,
                  color: selected ? kcBrandAdaptive(context) : descColor,
                ),
                const SizedBox(width: kcSpaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        // PNG / JPG 是通用格式名，不翻译；「Original」有译文。
                        format.label.tl,
                        style: TextStyle(
                          fontSize: kcBody,
                          fontWeight: FontWeight.w600,
                          color: titleColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        format.description.tl,
                        style: TextStyle(
                          fontSize: kcCaption,
                          color: descColor,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: kcSpaceSm),
                _RadioDot(selected: selected, darkFrosted: darkFrosted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 选中态圆点：外圈描边 + 内部实心圆，比 M3 默认 Radio 更紧凑、更贴 App 风格。
class _RadioDot extends StatelessWidget {
  const _RadioDot({required this.selected, this.darkFrosted = false});

  final bool selected;
  final bool darkFrosted;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final accent = darkFrosted
        ? kcBrandAdaptive(context)
        : kcAccentColor(context);
    return AnimatedContainer(
      duration: kcReduceMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: selected
              ? accent
              : (darkFrosted
                    ? Colors.white.withValues(alpha: 0.35)
                    : scheme.outlineVariant),
          width: 2,
        ),
      ),
      child: selected
          ? Center(
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accent,
                ),
              ),
            )
          : null,
    );
  }
}
