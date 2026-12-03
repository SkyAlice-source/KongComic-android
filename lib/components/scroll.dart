part of 'components.dart';

class SmoothCustomScrollView extends StatelessWidget {
  const SmoothCustomScrollView({
    super.key,
    required this.slivers,
    this.controller,
    this.alwaysScrollable = false,
    this.forceDragable = false,
    this.bottomPadding,
    this.shrinkWrap = false,
  });

  final ScrollController? controller;

  final List<Widget> slivers;

  /// 让 [RefreshIndicator] 在「空列表 / 内容不足一屏」时也能下拉。
  ///
  /// [SmoothScrollProvider] 给的是 [BouncingScrollPhysics]（桌面鼠标态甚至是
  /// [NeverScrollableScrollPhysics]），它不是 always-scrollable：视口没有可
  /// 滚动内容时不会产生 overscroll，下拉手势直接被吞掉。书库页恰恰会在
  /// 空文件夹 / 筛选无结果时需要下拉刷新，所以由调用方显式打开。
  /// 桌面鼠标态保持不可滚，别把拖拽选中的行为改坏。
  final bool alwaysScrollable;

  /// 强制「可拖拽滚动」，不看当前输入设备。
  ///
  /// [SmoothScrollProvider] 在鼠标态会给 [NeverScrollableScrollPhysics]
  /// （桌面端刻意不让鼠标拖拽滚动，只认滚轮）。但弹层里的列表没有别的
  /// 滚动途径：物理不可滚 → 手势直接落到浮层的「下拉关闭」上，表现就是
  /// 「列表划不动、一划就把面板拖走了」。这类必须能划的列表传 true。
  final bool forceDragable;

  /// 列表末尾留白。默认仍是系统导航栏高度；书库页传入
  /// `kcPageBottomInset(context)`（浮岛 dock 之上），多选时再加上贴底工具条
  /// 的高度，保证最后一行能完整滚到可见区。
  final double? bottomPadding;

  /// 内容不足一屏时收缩到内容高度。
  ///
  /// 给「浮层里只有几条，但浮层本身按 maxHeight 给了宽松约束」的场景用
  /// （章节面板 6 话却撑满 72% 屏高、下方一片空白）。调用方必须同时把
  /// 外层 Column 改成 `mainAxisSize.min`、把 `Expanded` 改成
  /// `Flexible(fit: loose)`，否则父级仍是 max 约束，这里收缩起来会被
  /// 强行拉满。
  ///
  /// 注意末尾那个 `SliverPadding(bottom: 导航栏高度)` 也参与 size 计算，
  /// shrinkWrap 下会凭空多出一段底部空白 —— 所以这里显式传 bottomPadding
  /// 时才补，否则为零。
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context) {
    return SmoothScrollProvider(
      controller: controller,
      builder: (context, controller, physics) {
        final effectivePhysics = forceDragable
            ? const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              )
            : alwaysScrollable && physics is! NeverScrollableScrollPhysics
            ? AlwaysScrollableScrollPhysics(parent: physics)
            : physics;
        return CustomScrollView(
          controller: controller,
          physics: effectivePhysics,
          shrinkWrap: shrinkWrap,
          slivers: [
            ...slivers,
            SliverPadding(
              padding: EdgeInsets.only(
                // shrinkWrap 时不再补一整条导航栏高度：浮层本身四周已有留白，
                // 再补一段会让「内容高度」凭空变高一截，收不紧。
                bottom: bottomPadding ?? (shrinkWrap ? 0 : context.padding.bottom),
              ),
            ),
          ],
        );
      },
    );
  }
}

class SmoothScrollProvider extends StatefulWidget {
  const SmoothScrollProvider({
    super.key,
    this.controller,
    required this.builder,
  });

  final ScrollController? controller;

  final Widget Function(BuildContext, ScrollController, ScrollPhysics) builder;

  static bool get isMouseScroll => _SmoothScrollProviderState._isMouseScroll;

  @override
  State<SmoothScrollProvider> createState() => _SmoothScrollProviderState();
}

class _SmoothScrollProviderState extends State<SmoothScrollProvider> {
  late final ScrollController _controller;

  double? _futurePosition;

  static bool _isMouseScroll = App.isDesktop;

  late int id;

  static int _id = 0;

  var activeChildren = <int>{};

  ScrollState? parent;

  @override
  void initState() {
    _controller = widget.controller ?? ScrollController();
    super.initState();
    id = _id;
    _id++;
  }

  @override
  void didChangeDependencies() {
    parent = ScrollState.maybeOf(context);
    super.didChangeDependencies();
  }

  @override
  void dispose() {
    parent?.onChildInactive(id);
    // 仅释放自身创建的 controller，调用方传入的由调用方管理
    if (widget.controller == null) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (App.isMacOS) {
      return widget.builder(
        context,
        _controller,
        const BouncingScrollPhysics(),
      );
    }
    var child = Listener(
      onPointerDown: (event) {
        _futurePosition = null;
        if (_isMouseScroll) {
          setState(() {
            _isMouseScroll = false;
          });
        }
      },
      onPointerSignal: (pointerSignal) {
        if (activeChildren.isNotEmpty) {
          return;
        }
        if (pointerSignal is PointerScrollEvent) {
          if (HardwareKeyboard.instance.isShiftPressed) {
            return;
          }
          if (pointerSignal.kind == PointerDeviceKind.mouse &&
              !_isMouseScroll) {
            setState(() {
              _isMouseScroll = true;
            });
          }
          if (!_isMouseScroll) return;
          var currentLocation = _controller.position.pixels;
          var old = _futurePosition;
          _futurePosition ??= currentLocation;
          double k = (_futurePosition! - currentLocation).abs() / 1600 + 1;
          _futurePosition = _futurePosition! + pointerSignal.scrollDelta.dy * k;
          var beforeOffset = (_futurePosition! - currentLocation).abs();
          _futurePosition = _futurePosition!.clamp(
            _controller.position.minScrollExtent,
            _controller.position.maxScrollExtent,
          );
          var afterOffset = (_futurePosition! - currentLocation).abs();
          if (_futurePosition == old) return;
          var target = _futurePosition!;
          var duration = _fastAnimationDuration;
          if (afterOffset < beforeOffset) {
            duration = duration * (afterOffset / beforeOffset);
            if (duration < Duration(milliseconds: 10)) {
              duration = Duration(milliseconds: 10);
            }
          }
          _controller
              .animateTo(
                _futurePosition!,
                duration: duration,
                curve: Curves.linear,
              )
              .then((_) {
                var current = _controller.position.pixels;
                if (current == target && current == _futurePosition) {
                  _futurePosition = null;
                }
              });
        }
      },
      child: ScrollState._(
        controller: _controller,
        onChildActive: (id) {
          activeChildren.add(id);
        },
        onChildInactive: (id) {
          activeChildren.remove(id);
        },
        child: widget.builder(
          context,
          _controller,
          _isMouseScroll
              ? const NeverScrollableScrollPhysics()
              : const BouncingScrollPhysics(),
        ),
      ),
    );

    if (parent != null) {
      return MouseRegion(
        onEnter: (_) {
          parent!.onChildActive(id);
        },
        onExit: (_) {
          parent!.onChildInactive(id);
        },
        child: child,
      );
    }

    return child;
  }
}

class ScrollState extends InheritedWidget {
  const ScrollState._({
    required this.controller,
    required super.child,
    required this.onChildActive,
    required this.onChildInactive,
  });

  final ScrollController controller;

  final void Function(int id) onChildActive;

  final void Function(int id) onChildInactive;

  static ScrollState of(BuildContext context) {
    final ScrollState? provider = context
        .dependOnInheritedWidgetOfExactType<ScrollState>();
    return provider!;
  }

  static ScrollState? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ScrollState>();
  }

  @override
  bool updateShouldNotify(ScrollState oldWidget) {
    return oldWidget.controller != controller;
  }
}

class AppScrollBar extends StatefulWidget {
  const AppScrollBar({
    super.key,
    required this.controller,
    required this.child,
    this.topPadding = 0,
  });

  final ScrollController controller;

  final Widget child;

  final double topPadding;

  @override
  State<AppScrollBar> createState() => _AppScrollBarState();
}

class _AppScrollBarState extends State<AppScrollBar> with AutoListenMixin {
  late final ScrollController _scrollController;

  double minExtent = 0;
  double maxExtent = 0;
  double position = 0;

  double viewHeight = 0;

  final _scrollIndicatorSize = App.isDesktop ? 36.0 : 54.0;

  late final VerticalDragGestureRecognizer _dragGestureRecognizer;

  bool _isVisible = false;
  Timer? _hideTimer;
  static const _hideDuration = Duration(seconds: 2);

  @override
  void initState() {
    super.initState();
    _scrollController = widget.controller;
    listen(_scrollController, onChanged);
    Future.microtask(onChanged);
    _dragGestureRecognizer = VerticalDragGestureRecognizer()
      ..onUpdate = onUpdate
      ..onStart = (_) {
        _showScrollbar();
      }
      ..onEnd = (_) {
        _scheduleHide();
      };
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _dragGestureRecognizer.dispose();
    super.dispose();
  }

  void _showScrollbar() {
    if (!_isVisible && mounted) {
      setState(() {
        _isVisible = true;
      });
    }
    _hideTimer?.cancel();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(_hideDuration, () {
      if (mounted && _isVisible) {
        setState(() {
          _isVisible = false;
        });
      }
    });
  }

  void onUpdate(DragUpdateDetails details) {
    if (maxExtent - minExtent <= 0 ||
        viewHeight == 0 ||
        details.primaryDelta == null) {
      return;
    }
    var offset = details.primaryDelta!;
    var positionOffset =
        offset / (viewHeight - _scrollIndicatorSize) * (maxExtent - minExtent);
    _scrollController.jumpTo(
      (position + positionOffset).clamp(minExtent, maxExtent),
    );
  }

  void onChanged() {
    if (_scrollController.positions.isEmpty) return;
    var position = _scrollController.position;

    bool hasChanged = false;
    if (position.minScrollExtent != minExtent ||
        position.maxScrollExtent != maxExtent ||
        position.pixels != this.position) {
      hasChanged = true;
      minExtent = position.minScrollExtent;
      maxExtent = position.maxScrollExtent;
      this.position = position.pixels;
    }

    if (hasChanged) {
      _showScrollbar();
      _scheduleHide();
    }

    if (hasChanged && mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constrains) {
        var scrollHeight = (maxExtent - minExtent);
        var height = constrains.maxHeight - widget.topPadding;
        viewHeight = height;
        var top = scrollHeight == 0
            ? 0.0
            : (position - minExtent) /
                  scrollHeight *
                  (height - _scrollIndicatorSize);
        return Stack(
          children: [
            Positioned.fill(child: widget.child),
            Positioned(
              top: top + widget.topPadding,
              right: 0,
              child: AnimatedOpacity(
                opacity: _isVisible ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 200),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  onEnter: (_) => _showScrollbar(),
                  onExit: (_) => _scheduleHide(),
                  child: Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: (event) {
                      _dragGestureRecognizer.addPointer(event);
                    },
                    child: SizedBox(
                      width: _scrollIndicatorSize / 2,
                      height: _scrollIndicatorSize,
                      child: CustomPaint(
                        painter: _ScrollIndicatorPainter(
                          backgroundColor: context.colorScheme.surface,
                          shadowColor: context.colorScheme.shadow,
                        ),
                        child: Column(
                          children: [
                            const Spacer(),
                            KcIcon(Symbols.keyboard_arrow_up_rounded, size: 18),
                            KcIcon(Symbols.keyboard_arrow_down_rounded, size: 18),
                            const Spacer(),
                          ],
                        ).paddingLeft(4),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ScrollIndicatorPainter extends CustomPainter {
  final Color backgroundColor;

  final Color shadowColor;

  const _ScrollIndicatorPainter({
    required this.backgroundColor,
    required this.shadowColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    var path = Path()
      ..moveTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..arcToPoint(Offset(size.width, 0), radius: Radius.circular(size.width));
    canvas.drawShadow(path, shadowColor, 2, true);
    var backgroundPaint = Paint()
      ..color = backgroundColor
      ..style = PaintingStyle.fill;
    path = Path()
      ..moveTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..arcToPoint(Offset(size.width, 0), radius: Radius.circular(size.width));
    canvas.drawPath(path, backgroundPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return oldDelegate is! _ScrollIndicatorPainter ||
        oldDelegate.backgroundColor != backgroundColor ||
        oldDelegate.shadowColor != shadowColor;
  }
}
