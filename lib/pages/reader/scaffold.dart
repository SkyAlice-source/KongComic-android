part of 'reader.dart';

class _ReaderScaffold extends StatefulWidget {
  const _ReaderScaffold({required this.child});

  final Widget child;

  @override
  State<_ReaderScaffold> createState() => _ReaderScaffoldState();
}

class _ReaderScaffoldState extends State<_ReaderScaffold> with AutoListenMixin {
  bool _isOpen = false;

  // 顶栏的「最小高度」基准。真实高度见 [topBarHeight]：系统字号放大后
  // 标题 + 章节副标题两行会超过 56dp，此时顶栏必须跟着长高。
  static const kTopBarHeight = 56.0;

  // 底栏内容高度：原先 125dp，但实际内容（两行 40dp 按钮）只有 ~88dp，
  // 多出的空白让整条工具栏显得又高又空、压缩阅读区。收紧到 100dp。
  static const kBottomBarHeight = 108.0;

  // 横屏时竖向空间本来就紧张，底栏再吃掉 100dp 会让漫画只剩窄窄一条。
  // 横屏改为单行（翻章按钮 + 进度条 + 功能按钮横排），高度压到 56dp。
  static const kLandscapeBottomBarHeight = 56.0;

  /// 当前实际使用的底栏高度（横屏单行 / 竖屏两行）。
  ///
  /// [build] 的收起位移与手势层的点击区域判定（gesture.dart）都必须用它，
  /// 不能用常量，否则横屏下会出现「点了底栏却翻页」的穿透。
  double get bottomBarHeight =>
      MediaQuery.of(context).orientation == Orientation.landscape
      ? kLandscapeBottomBarHeight
      : kBottomBarHeight;

  /// 当前章节标题（章节数据缺失时为 null）。
  String? get _currentEpName => context.reader.widget.chapters?.titles
      .elementAtOrNull(context.reader.chapter - 1);

  /// 顶栏实际高度。
  ///
  /// 顶栏内容在「书名 + 章节副标题」两行时高度随系统字号线性增长
  /// （fs1.0 约 39dp，fs2.0 约 78dp）。原先写死 56dp，于是 fs≥1.5 起就
  /// RenderFlex 下溢（fs2.0 实测 BOTTOM OVERFLOWED BY 22 PIXELS，副标题整行被裁）。
  /// 这里按当前 textScaler 估算内容高度并取 [kTopBarHeight] 为下限。
  ///
  /// 注意：build() 已不再给 AnimatedPositioned 传 height —— 真实高度由内容
  /// 决定，本 getter 只用于「收起」动画的位移量，估算偏差最多让动画多移一点。
  double get topBarHeight {
    final scaler = MediaQuery.textScalerOf(context);
    final content = _currentEpName == null
        ? scaler.scale(kcSectionTitle) * kcLineHeightFactor
        : scaler.scale(kcSubtitle) * kcLineHeightFactor +
              scaler.scale(kcCaption) * kcLineHeightFactor;
    final estimated = content + 8;
    return estimated > kTopBarHeight ? estimated : kTopBarHeight;
  }

  /// 横屏时底栏排成单行。
  bool get _isLandscape =>
      MediaQuery.of(context).orientation == Orientation.landscape;

  bool get isOpen => _isOpen;

  bool get isReversed =>
      context.reader.mode == ReaderMode.galleryRightToLeft ||
      context.reader.mode == ReaderMode.continuousRightToLeft;

  _ReaderGestureDetectorState? _gestureDetectorState;

  _DragListener? _imageFavoriteDragListener;

  void addDragListener() async {
    if (!mounted) return;

    // 横向阅读的时候, 如果纵向滑就触发收藏, 纵向阅读的时候, 如果横向滑动就触发收藏
    if (appdata.settings['quickCollectImage'] == 'Swipe') {
      if (_imageFavoriteDragListener == null) {
        double distance = 0;
        _imageFavoriteDragListener = _DragListener(
          onMove: (offset) {
            // 必须读实时的 reader.mode：闭包只在创建时抓一次模式，用户在阅读
            // 设置里从上下滚动切成左右翻页后，旧闭包还在累加 dx（横滑的 dy
            // 恒为 0），滑动收藏就彻底失效了。
            if (!mounted) return;
            switch (context.reader.mode) {
              case ReaderMode.continuousTopToBottom:
              case ReaderMode.galleryTopToBottom:
                distance += offset.dx;
              case ReaderMode.continuousLeftToRight:
              case ReaderMode.galleryLeftToRight:
              case ReaderMode.galleryRightToLeft:
              case ReaderMode.continuousRightToLeft:
                distance += offset.dy;
            }
          },
          onEnd: () {
            if (distance.abs() > 150) {
              addImageFavorite();
            }
            distance = 0;
          },
        );
      }
      _gestureDetectorState!.addDragListener(_imageFavoriteDragListener!);
    } else if (_imageFavoriteDragListener != null) {
      _gestureDetectorState!.removeDragListener(_imageFavoriteDragListener!);
    }
  }

  @override
  void initState() {
    sliderFocus.canRequestFocus = false;
    listen(sliderFocus, () {
      if (sliderFocus.hasFocus) {
        sliderFocus.nextFocus();
      }
    });
    if (rotation != null) {
      SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    }
    // Apply keep screen on
    if (appdata.settings['keepScreenOn'] == true) {
      WakelockPlus.enable();
    }
    // Apply screen orientation
    _applyScreenOrientation();
    super.initState();
    Future.delayed(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      addDragListener();
      // 注册「拖动阅读内容 → 收起工具栏」回调（滚动通知被 images.dart 在
      // 源头消费，只能由它直接触发）。引用存下来，dispose 时注销。
      _readerForCollapse = context.reader;
      _readerForCollapse!.onUserScrollCollapseToolbar = _collapseToolbar;
    });
  }

  /// 注册回调时捕获的阅读器状态，dispose 时用于注销回调。
  _ReaderState? _readerForCollapse;

  void _collapseToolbar() {
    if (_isOpen) openOrClose();
  }

  @override
  void dispose() {
    _readerForCollapse?.onUserScrollCollapseToolbar = null;
    WakelockPlus.disable();
    // Restore orientation to follow system
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    if (_imageFavoriteDragListener != null &&
        _gestureDetectorState?.mounted == true) {
      _gestureDetectorState!.removeDragListener(_imageFavoriteDragListener!);
    }
    sliderFocus.dispose();
    super.dispose();
  }

  void _applyScreenOrientation() {
    var orientation = appdata.settings['screenOrientation'] ?? 'unspecified';
    switch (orientation) {
      case 'portrait':
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
        ]);
      case 'landscape':
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      default:
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
    }
  }

  void openOrClose() {
    setState(() {
      _isOpen = !_isOpen;
    });
    // 与进入阅读器时走同一个取值（支持按漫画 / 设备覆盖的「显示系统状态栏」），
    // 这里若另读全局 appdata.settings，单本设置下点一下工具栏就会把状态栏
    // 模式切错、闪一下。immersiveSticky 的选择也统一在 _applySystemUiMode 里。
    context.reader._applySystemUiMode();
  }

  bool? rotation;

  void update() {
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final isOnChapterCommentsPage = context.reader.isOnChapterCommentsPage;
    return Stack(
      children: [
        Positioned.fill(
          child: AbsorbPointer(
            absorbing: context.reader.isPageAnimating,
            child: widget.child,
          ),
        ),
        // 页码 / 时钟 / 电量是「无工具栏时的 HUD」：它固定在屏幕左下、右下
        // （bottom: 13），而底栏打开后正好盖住这两处。以前底栏是 0.6 薄玻璃，
        // HUD 会从底栏后面透出来，看着像文字重叠的渲染错误；工具栏打开期间
        // 直接隐藏，两者永不共存。
        if (!_isOpen) ...[
          if (appdata.settings['showPageNumberInReader'] == true &&
              !isOnChapterCommentsPage)
            buildPageInfoText(),
          if (!isOnChapterCommentsPage) buildStatusInfo(),
        ],
        AnimatedPositioned(
          duration: kcReduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          top: _isOpen ? 0 : -(topBarHeight + context.padding.top + kcSpaceLg),
          left: 0,
          right: 0,
          child: IgnorePointer(
            ignoring: !_isOpen,
            child: AnimatedOpacity(
              opacity: _isOpen ? 1.0 : 0.0,
              duration: kcReduceMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              child: buildTop(),
            ),
          ),
        ),
        AnimatedPositioned(
          duration: kcReduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          bottom: _isOpen
              ? 0
              : -(bottomBarHeight +
                    MediaQuery.of(context).padding.bottom +
                    kcSpaceLg),
          left: 0,
          right: 0,
          child: IgnorePointer(
            ignoring: !_isOpen,
            child: AnimatedOpacity(
              opacity: _isOpen ? 1.0 : 0.0,
              duration: kcReduceMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              child: buildBottom(),
            ),
          ),
        ),
      ],
    );
  }

  /// 阅读器半透明毛玻璃浮岛 HUD 主题：跟随 App 明暗（真机反馈「阅读器的上下
  /// 也要浅色模式」）。无论背后漫画是纯白还是纯黑，深炭半透明毛玻璃 + 纯白
  /// 文字（暗色）/ 白色毛玻璃 + 近黑文字（浅色）都保持高可读性，不再用
  /// 不透明白条硬切画面。
  ThemeData _hudTheme(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final lightFg = Theme.of(context).colorScheme.onSurface;
    final base = isDark
        ? ThemeData.dark(useMaterial3: true)
        : ThemeData.light(useMaterial3: true);
    return base.copyWith(
      colorScheme: base.colorScheme.copyWith(
        primary: kcAccentColor(context),
        onPrimary: kcOnAccentColor,
        // 浅色玻璃栏上的前景沿用 App 浅色主题 onSurface，深色仍纯白。
        onSurface: isDark ? Colors.white : lightFg,
        onSurfaceVariant: isDark
            ? Colors.white.withValues(alpha: 0.78)
            : Colors.black.withValues(alpha: 0.62),
        surfaceContainerHighest: isDark
            ? Colors.white.withValues(alpha: 0.14)
            : Colors.black.withValues(alpha: 0.10),
      ),
      iconTheme: IconThemeData(
        color: isDark ? Colors.white : lightFg,
      ),
    );
  }

  Widget buildTop() {
    final epName = _currentEpName;

    // 统一为贴顶通栏暗色毛玻璃一体化顶栏（与全 App 顶栏、封面查看器、
    // 图片查看器保持同一视觉语言，避免顶部菜单在「悬浮」与「一体化」间分裂）。
    return Theme(
      data: _hudTheme(context),
      child: ClipRect(
        child: BlurEffect(
          blurSigma: 18,
          child: Container(
            padding: EdgeInsets.fromLTRB(
              kcSpaceXs + context.padding.left,
              context.padding.top + kcSpaceXs,
              kcSpaceXs + context.padding.right,
              kcSpaceXs,
            ),
            decoration: BoxDecoration(
              color: Theme.of(context).brightness == Brightness.dark
                  ? kcReaderHudBg.withValues(alpha: 0.84)
                  : Colors.white.withValues(alpha: 0.87),
              border: Border(
                bottom: BorderSide(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? Colors.white.withValues(alpha: 0.14)
                      : Colors.black.withValues(alpha: 0.08),
                  width: kcHairline,
                ),
              ),
            ),
            child: Builder(
              builder: (barCtx) {
                // 顶栏前景取 HUD 主题（跟随 App 明暗），不再写死白色。
                final hudFg = Theme.of(barCtx).colorScheme.onSurface;
                final hudFgVariant = Theme.of(
                  barCtx,
                ).colorScheme.onSurfaceVariant;
                return Row(
                  children: [
                    IconButton(
                      tooltip: "Back".tl,
                      icon: KcIcon(
                        Symbols.chevron_left_rounded,
                        size: 22,
                        color: hudFg,
                      ),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 2),
                    Expanded(
                      child: epName == null
                          ? Text(
                              context.reader.widget.name,
                              style: TextStyle(
                                fontSize: kcSectionTitle,
                                fontWeight: FontWeight.w600,
                                color: hudFg,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  context.reader.widget.name,
                                  style: TextStyle(
                                    fontSize: kcSubtitle,
                                    fontWeight: FontWeight.w600,
                                    color: hudFg,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  epName,
                                  style: TextStyle(
                                    fontSize: kcCaption,
                                    color: hudFgVariant,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                    ),
                    const SizedBox(width: 4),
                    if (shouldShowChapterComments())
                      Tooltip(
                        message: "Chapter Comments".tl,
                        child: IconButton(
                          icon: KcIcon(
                            Symbols.chat_bubble_rounded,
                            size: 20,
                            color: hudFg,
                          ),
                          onPressed: openChapterComments,
                        ),
                      ),
                    if (context.reader.widget.forCoverSelection)
                      Tooltip(
                        message: "Set as Cover".tl,
                        child: IconButton(
                          icon: KcIcon(
                            Symbols.photo_library_rounded,
                            size: 20,
                            color: hudFg,
                          ),
                          onPressed: pickPageForCover,
                        ),
                      ),
                    Tooltip(
                      message: "Settings".tl,
                      child: IconButton(
                        icon: KcIcon(
                          Symbols.settings_rounded,
                          size: 20,
                          color: hudFg,
                        ),
                        onPressed: openSetting,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// 当前屏幕第一张图在 `images` 里的 0-based 索引。
  ///
  /// 图片收藏记录的是**图片序号**（`images[i]` 的 i+1，见 [addImageFavorite]、
  /// ImageFavoriteManager.has 的比对），而 `reader.page` 是**屏幕页码**。每屏
  /// 多图时两者根本不等（每屏 2 图、看第 3 屏 → page=3，实际是第 5、6 张）：
  /// 用 page 去查红心永远查不到，于是取消收藏走成收藏分支，提示「已收藏」却
  /// 什么也没删；分享/设封面的 Current 徽标也会标到别的图上。
  int get _currentImageIndex {
    final vc = context.reader._imageViewController;
    if (vc is _GalleryModeState) {
      final range = vc.getCurrentPageImageRange();
      if (range != null) return range.$1;
    }
    final count = context.reader.images?.length ?? 0;
    if (count <= 0) return 0;
    return (context.reader.page - 1).clamp(0, count - 1);
  }

  bool isLiked() {
    return ImageFavoriteManager().has(
      context.reader.cid,
      context.reader.type.sourceKey,
      context.reader.eid,
      _currentImageIndex + 1,
      context.reader.chapter,
    );
  }

  void addImageFavorite() async {
    try {
      var images = context.reader.images;
      if (images == null || images.isEmpty) return;
      if (images[0].contains('file://')) {
        showToast(
          message: "Local comic collection is not supported at present".tl,
          context: context,
        );
        return;
      }
      String id = context.reader.cid;
      int ep = context.reader.chapter;
      String eid = context.reader.eid;
      String title = context.reader.history!.title;
      String subTitle = context.reader.history!.subtitle;
      int maxPage = context.reader.images!.length;
      int? page = await selectImage();
      if (page == null || !mounted) return;
      // 选图弹窗期间用户可能用音量键换了章（音量监听挂在 Reader 上，弹窗挡不住
      // 硬件键）。此时 page/imageKey 属于旧章，而 ep/eid 已指向新章 —— 收藏会
      // 被记到错误章节，旧页号还可能超出新章长度导致 images![page-1] 越界。
      if (context.reader.chapter != ep) return;
      if (page < 0 || page >= maxPage) return;
      page += 1;
      String sourceKey = context.reader.type.sourceKey;
      String imageKey = context.reader.images![page - 1];
      List<String> tags = context.reader.widget.tags;
      String author = context.reader.widget.author;

      var epName =
          context.reader.widget.chapters?.titles.elementAtOrNull(
            context.reader.chapter - 1,
          ) ??
          "E${context.reader.chapter}";
      var translatedTags = tags.map((e) => e.translateTagIfNeed).toList();

      // 这里必须按**刚从弹窗里选中的那张图**判断是否已收藏，不能再用
      // isLiked()（它看的是当前屏幕第一张）：否则取消收藏永远走成收藏分支，
      // 提示「已取消收藏」却什么都没删。
      final liked = ImageFavoriteManager().has(id, sourceKey, eid, page, ep);
      if (liked) {
        if (page == firstPage) {
          showToast(
            message: "The cover cannot be uncollected here".tl,
            context: context,
          );
          return;
        }
        ImageFavoriteManager().deleteImageFavorite([
          ImageFavorite(page, imageKey, null, eid, id, ep, sourceKey, epName),
        ]);
        showToast(
          message: "Uncollected the image".tl,
          context: context,
          seconds: 1,
        );
      } else {
        var imageFavoritesComic =
            ImageFavoriteManager().find(id, sourceKey) ??
            ImageFavoritesComic(
              id,
              [],
              title,
              sourceKey,
              tags,
              translatedTags,
              DateTime.now(),
              author,
              {},
              subTitle,
              maxPage,
            );
        ImageFavorite imageFavorite = ImageFavorite(
          page,
          imageKey,
          null,
          eid,
          id,
          ep,
          sourceKey,
          epName,
        );
        ImageFavoritesEp? imageFavoritesEp = imageFavoritesComic
            .imageFavoritesEp
            .firstWhereOrNull((e) {
              return e.ep == ep;
            });
        if (imageFavoritesEp == null) {
          if (page != firstPage) {
            var copy = imageFavorite.copyWith(
              page: firstPage,
              isAutoFavorite: true,
              imageKey: context.reader.images![0],
            );
            // 不是第一页的话, 自动塞一个封面进去
            imageFavoritesEp = ImageFavoritesEp(
              eid,
              ep,
              [copy, imageFavorite],
              epName,
              maxPage,
            );
          } else {
            imageFavoritesEp = ImageFavoritesEp(
              eid,
              ep,
              [imageFavorite],
              epName,
              maxPage,
            );
          }
          imageFavoritesComic.imageFavoritesEp.add(imageFavoritesEp);
        } else {
          if (imageFavoritesEp.eid != eid) {
            // 空字符串说明是从pica导入的, 那我们就手动刷一遍保证一致
            if (imageFavoritesEp.eid == "") {
              imageFavoritesEp.eid = eid;
            } else {
              // 避免多章节漫画源的章节顺序发生变化, 如果情况比较多, 做一个以eid为准更新ep的功能
              showToast(
                message:
                    "The chapter order of the comic may have changed, temporarily not supported for collection"
                        .tl,
                context: context,
              );
              return;
            }
          }
          imageFavoritesEp.imageFavorites.add(imageFavorite);
        }

        ImageFavoriteManager().addOrUpdateOrDelete(imageFavoritesComic);
        showToast(
          message: "Successfully collected".tl,
          context: context,
          seconds: 1,
        );
      }
      update();
    } catch (e, stackTrace) {
      Log.error("Image Favorite", e, stackTrace);
      showToast(
        message: "Failed to favorite image".tl,
        context: context,
        seconds: 1,
      );
    }
  }

  void _toggleRotation() {
    if (rotation == null) {
      setState(() => rotation = false);
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
      showToast(
        message: "Portrait lock enabled".tl,
        context: context,
        seconds: 1,
      );
    } else if (rotation == false) {
      setState(() => rotation = true);
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      showToast(
        message: "Landscape lock enabled".tl,
        context: context,
        seconds: 1,
      );
    } else {
      setState(() => rotation = null);
      SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      showToast(message: "Rotation unlocked".tl, context: context, seconds: 1);
    }
  }

  void _toggleAutoPage() {
    var wasOn = context.reader.autoPageTurningTimer != null;
    context.reader.autoPageTurning(context.reader.cid, context.reader.type);
    update();
    showToast(
      message: wasOn
          ? "Auto page turning stopped".tl
          : "Auto page turning started".tl,
      context: context,
      seconds: 1,
    );
  }

  /// 低频操作收进暗色毛玻璃底部面板，避免原生浅色 PopupMenu 在暗色阅读器上闪白。
  void _openMoreSheet() {
    // 颜色全部走 sheet 主题的 onSurface：面板跟随 App 明暗后，
    // 「浅色面板白卡深字 / 深色面板暗卡白字」由主题自动切换。
    _showReaderSheet((sheetCtx) {
      final cs = sheetCtx.colorScheme;
      final autoOn = context.reader.autoPageTurningTimer != null;
      Widget tile({
        required IconData icon,
        required String label,
        Color? iconColor,
        VoidCallback? onTap,
      }) {
        return Material(
          color: cs.onSurface.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(kcRadius16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              Navigator.of(sheetCtx).pop();
              onTap?.call();
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: kcMinTapTarget),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: kcSpaceLg,
                  vertical: kcSpaceMd,
                ),
                child: Row(
                  children: [
                    KcIcon(
                      icon,
                      size: 20,
                      color: iconColor ?? cs.onSurface.withValues(alpha: 0.88),
                    ),
                    const SizedBox(width: kcSpaceMd),
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: kcBody,
                          fontWeight: FontWeight.w500,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                    KcIcon(
                      Symbols.chevron_right_rounded,
                      size: 18,
                      color: cs.onSurface.withValues(alpha: 0.45),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      return Padding(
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
            Text(
              "More".tl,
              style: TextStyle(
                fontSize: kcSectionTitle,
                fontWeight: FontWeight.w700,
                color: cs.onSurface,
              ),
            ),
            const SizedBox(height: kcSpaceMd),
            if (App.isAndroid) ...[
              tile(
                icon: rotation == null
                    ? Symbols.rotate_right_rounded
                    : Symbols.screen_lock_portrait_rounded,
                label: rotation == null
                    ? "Screen Rotation".tl
                    : rotation == false
                    ? "Locked: Portrait".tl
                    : "Locked: Landscape".tl,
                onTap: _toggleRotation,
              ),
              const SizedBox(height: kcSpaceSm),
            ],
            tile(
              icon: Symbols.timer_rounded,
              iconColor: autoOn ? kcStatusColor(context, ok: true) : null,
              label: autoOn
                  ? "${"Auto Page Turning".tl} (${"On".tl})"
                  : "Auto Page Turning".tl,
              onTap: _toggleAutoPage,
            ),
            if (App.isDesktop) ...[
              const SizedBox(height: kcSpaceSm),
              tile(
                icon: Symbols.fullscreen_rounded,
                label: "${"Full Screen".tl}(F12)",
                onTap: () => context.reader.fullscreen(),
              ),
            ],
            const SizedBox(height: kcSpaceSm),
            tile(
              icon: Symbols.tune_rounded,
              label: "Quick Settings".tl,
              onTap: openSetting,
            ),
          ],
        ),
      );
    });
  }

  Widget _buildMoreMenu() {
    return Tooltip(
      message: "More".tl,
      child: IconButton(
        icon: KcIcon(Symbols.more_horiz_rounded, size: 24),
        onPressed: _openMoreSheet,
      ),
    );
  }

  /// 「阅读器始终使用深色背景」切换后重开显示面板：面板深浅在打开那一刻
  /// 就按当时的亮度定死，必须关掉重开才能换到对应分支。
  void _reopenDisplaySheetAfterToggle(BuildContext sheetCtx) {
    Navigator.of(sheetCtx).pop();
    Future.delayed(const Duration(milliseconds: 280), () {
      if (mounted) _openDisplaySheet();
    });
  }

  /// 双页模式的翻页方向切换行：右→左（日漫）/ 左→右（国漫美漫）。
  ///
  /// 双页 = 「翻页模式 + 每屏 2 张」的组合：方向由底层 galleryRightToLeft /
  /// galleryLeftToRight 决定（见 images.dart buildPageImages 的 reverse 分支），
  /// 这里只把方向做成入口。记住上次选择（readerDualDirection），双页卡片
  /// 下次直接用记住的方向进入。
  Widget _buildDualDirectionRow(
    BuildContext ctx,
    ReaderMode currentMode,
    void Function(String modeKey, {int? pics}) pickMode,
  ) {
    final cs = Theme.of(ctx).colorScheme;

    Widget pill(String label, bool active, VoidCallback onTap) {
      return Expanded(
        child: Material(
          color: active
              ? kcAccentColor(ctx).withValues(alpha: 0.24)
              : cs.onSurface.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(kcRadius16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: kcMinTapTarget),
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: kcBody,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: active ? cs.onSurface : cs.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    void choose(String modeKey, String direction) {
      appdata.settings['readerDualDirection'] = direction;
      appdata.saveData();
      pickMode(modeKey, pics: 2);
    }

    return Row(
      children: [
        KcIcon(
          Symbols.swap_horiz_rounded,
          size: 18,
          color: cs.onSurfaceVariant,
        ),
        const SizedBox(width: kcSpaceSm),
        pill(
          "R → L".tl,
          currentMode == ReaderMode.galleryRightToLeft,
          () => choose('galleryRightToLeft', 'rtl'),
        ),
        const SizedBox(width: kcSpaceSm),
        pill(
          "L → R".tl,
          currentMode == ReaderMode.galleryLeftToRight,
          () => choose('galleryLeftToRight', 'ltr'),
        ),
      ],
    );
  }

  /// 专属暗色「显示」底部面板：纯黑阅读画布开关 + 阅读模式 4 卡片一键切换。
  void _openDisplaySheet() {
    final reader = context.reader;
    _showReaderSheet((sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final currentMode = reader.mode;
          final alwaysDark = appdata.settings['readerAlwaysDark'] == true;
          // 每屏图片数按朝向分开存（横屏 ...ForLandscape / 竖屏 ...ForPortrait），
          // 这张卡必须读写「当前朝向」那个键。否则横屏下点「双页」只会写进竖屏的
          // 值：卡片变红、画面仍是单页 —— 平板横屏（看漫最常用姿势）等于失效。
          final picsKey = MediaQuery.of(ctx).orientation == Orientation.landscape
              ? 'readerScreenPicNumberForLandscape'
              : 'readerScreenPicNumberForPortrait';
          final pics = (appdata.settings.getReaderSetting(
                reader.cid,
                reader.type.sourceKey,
                picsKey,
              ) as num?)
              ?.toInt() ??
              1;
          // 双页 = 翻页模式 + 每屏 2 张。左右两个方向都算双页：日漫惯用
          // 右→左，国漫/美漫用左→右（方向由底层 pager 决定，见 buildPageImages）。
          final isDual =
              (currentMode == ReaderMode.galleryRightToLeft ||
                  currentMode == ReaderMode.galleryLeftToRight) &&
              pics >= 2;

          void writeScoped(String key, dynamic val) {
            if (appdata.settings.isComicSpecificSettingsEnabled(
              reader.cid,
              reader.type.sourceKey,
            )) {
              appdata.settings.setReaderSetting(
                reader.cid,
                reader.type.sourceKey,
                key,
                val,
              );
            } else if (appdata.settings.isDeviceSpecificSettingsEnabled()) {
              appdata.settings.setDeviceReaderSetting(key, val);
            } else {
              appdata.settings[key] = val;
            }
          }

          void pickMode(String modeKey, {int? pics}) {
            HapticFeedback.selectionClick();
            writeScoped('readerMode', modeKey);
            if (pics != null) {
              writeScoped(picsKey, pics);
            }
            appdata.saveData();
            reader.mode = ReaderMode.fromKey(modeKey);
            reader.update();
            setSheetState(() {});
          }

          Widget modeCard({
            required String label,
            required IconData icon,
            required bool active,
            required VoidCallback onTap,
          }) {
            return Expanded(
              child: KcPressScale(
                pressedScale: 0.96,
                child: Material(
                  color: active
                      ? kcAccentColor(ctx).withValues(alpha: 0.24)
                      : ctx.colorScheme.onSurface.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(kcRadius16),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onTap,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: kcSpaceMd,
                        horizontal: kcSpaceXs,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(kcRadius16),
                        border: Border.all(
                          color: active
                              ? kcBrandAdaptive(ctx)
                              : ctx.colorScheme.onSurface.withValues(alpha: 0.10),
                          width: active ? 1.2 : kcHairline,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          KcIcon(
                            icon,
                            size: 20,
                            color: active
                                ? kcBrandAdaptive(ctx)
                                : ctx.colorScheme.onSurface.withValues(alpha: 0.85),
                            filled: active,
                          ),
                          const SizedBox(height: kcSpace6),
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: kcCaption,
                              fontWeight: active
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: active
                                  ? ctx.colorScheme.onSurface
                                  : ctx.colorScheme.onSurface.withValues(
                                      alpha: 0.78,
                                    ),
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

          return Padding(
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
                Text(
                  "Display".tl,
                  style: TextStyle(
                    fontSize: kcSectionTitle,
                    fontWeight: FontWeight.w700,
                    color: ctx.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: kcSpaceMd),
                Row(
                  spacing: kcSpaceSm,
                  children: [
                    modeCard(
                      label: "Webtoon".tl,
                      icon: Symbols.auto_stories_rounded,
                      active: currentMode == ReaderMode.continuousTopToBottom,
                      onTap: () =>
                          pickMode('continuousTopToBottom', pics: 1),
                    ),
                    modeCard(
                      label: "L → R".tl,
                      icon: Symbols.chevron_right_rounded,
                      active:
                          currentMode == ReaderMode.galleryLeftToRight &&
                          !isDual,
                      onTap: () =>
                          pickMode('galleryLeftToRight', pics: 1),
                    ),
                    modeCard(
                      label: "R → L".tl,
                      icon: Symbols.chevron_left_rounded,
                      active:
                          currentMode == ReaderMode.galleryRightToLeft &&
                          !isDual,
                      onTap: () =>
                          pickMode('galleryRightToLeft', pics: 1),
                    ),
                    modeCard(
                      label: "Dual".tl,
                      icon: Symbols.menu_book_rounded,
                      active: isDual,
                      onTap: () => pickMode(
                        appdata.settings['readerDualDirection'] == 'ltr'
                            ? 'galleryLeftToRight'
                            : 'galleryRightToLeft',
                        pics: 2,
                      ),
                    ),
                  ],
                ),
                if (isDual) ...[
                  const SizedBox(height: kcSpaceSm),
                  _buildDualDirectionRow(ctx, currentMode, pickMode),
                ],
                const SizedBox(height: kcSpaceMd),
                Material(
                  color: ctx.colorScheme.onSurface.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(kcRadius16),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      appdata.settings['readerAlwaysDark'] = !alwaysDark;
                      appdata.saveData();
                      reader.update();
                      // 面板深浅在打开那一刻就按当时的亮度定死，切换后必须
                      // 关掉重开才能换分支 —— pop + 重开让效果立刻可见，
                      // 否则面板停在旧配色，用户会以为开关没生效。
                      _reopenDisplaySheetAfterToggle(ctx);
                    },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: kcMinTapTarget,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: kcSpaceLg,
                          vertical: kcSpaceMd,
                        ),
                        child: Row(
                          children: [
                            KcIcon(
                              Symbols.dark_mode_rounded,
                              size: 20,
                              color: ctx.colorScheme.onSurface,
                            ),
                            const SizedBox(width: kcSpaceMd),
                            Expanded(
                              child: Text(
                                "Always dark reader background".tl,
                                style: TextStyle(
                                  fontSize: kcBody,
                                  fontWeight: FontWeight.w500,
                                  color: ctx.colorScheme.onSurface,
                                ),
                              ),
                            ),
                            KcSwitch(
                              value: alwaysDark,
                              semanticLabel:
                                  "Always dark reader background".tl,
                              onChanged: (v) {
                                appdata.settings['readerAlwaysDark'] = v;
                                appdata.saveData();
                                reader.update();
                                // 同上：关掉重开，面板立刻翻到对应深/浅分支。
                                _reopenDisplaySheetAfterToggle(ctx);
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
    });
  }

  /// 合并「保存图片 / 选图分享 / 设为封面」为一个暗色底部操作面板。
  void _openShareActionsSheet() {
    showMenuX(
      context,
      Offset.zero,
      [
        MenuEntry(
          icon: const KcIcon(Symbols.download_rounded, size: 18),
          text: "Save Image".tl,
          onClick: saveCurrentImage,
        ),
        MenuEntry(
          icon: const KcIcon(Symbols.share_rounded, size: 18),
          text: "Share".tl,
          onClick: share,
        ),
        MenuEntry(
          icon: const KcIcon(Symbols.photo_library_rounded, size: 18),
          text: "Set as Cover".tl,
          onClick: setAsCover,
        ),
      ],
      title: "Share".tl,
      darkFrosted: true,
    );
  }

  Widget _buildLabeledHudButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return Expanded(
      child: Builder(
        builder: (barCtx) {
          // 必须在底栏内部的 Theme(_hudTheme) 子树里取色：State 级 context
          // 拿到的是 App 主题的 onSurface —— 「阅读器始终使用深色背景」开着
          // 时容器被翻成深玻璃，而浅色 App 主题的 onSurface 仍是深墨色，
          // 深墨图标压在深玻璃上就看不见了（真机实测）。Builder 延迟到
          // 插入底栏子树后才解析，拿到的是 _hudTheme 的正确前景色。
          final fg = active
              ? kcBrandAdaptive(barCtx)
              : Theme.of(barCtx).colorScheme.onSurface.withValues(alpha: 0.88);
          return Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(kcCardRadius),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: kcMinTapTarget),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    KcIcon(icon, size: 21, color: fg, filled: active),
                    const SizedBox(height: 2),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: kcFont11,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                        color: fg,
                        height: 1.15,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget buildBottom() {
    // Use maxPage for display (excluding chapter comments page)
    final displayPage = context.reader.page.clamp(1, context.reader.maxPage);
    var text = "E${context.reader.chapter} : P$displayPage";
    if (context.reader.widget.chapters == null) {
      text = "P$displayPage";
    }

    final landscapeButtons = [
      if (context.reader.widget.chapters != null)
        Tooltip(
          message: "Chapters".tl,
          child: IconButton(
            icon: const KcIcon(Symbols.book_2_rounded, size: 22),
            onPressed: openChapterDrawer,
          ),
        ),
      Tooltip(
        message: "Display".tl,
        child: IconButton(
          icon: const KcIcon(Symbols.brightness_6_rounded, size: 22),
          onPressed: _openDisplaySheet,
        ),
      ),
      Tooltip(
        message: isLiked() ? "Favorited".tl : "Collect the image".tl,
        child: IconButton(
          icon: isLiked()
              ? KcIcon(
                  Symbols.favorite_rounded,
                  size: 22,
                  filled: true,
                  color: kcBrandAdaptive(context),
                )
              : const KcIcon(Symbols.favorite_rounded, size: 22),
          onPressed: addImageFavorite,
        ),
      ),
      Tooltip(
        message: "Share".tl,
        child: IconButton(
          icon: const KcIcon(Symbols.ios_share_rounded, size: 22),
          onPressed: _openShareActionsSheet,
        ),
      ),
      _buildMoreMenu(),
    ];

    final portraitButtons = [
      if (context.reader.widget.chapters != null)
        _buildLabeledHudButton(
          icon: Symbols.book_2_rounded,
          label: "Chapters".tl,
          onTap: openChapterDrawer,
        ),
      _buildLabeledHudButton(
        icon: Symbols.brightness_6_rounded,
        label: "Display".tl,
        onTap: _openDisplaySheet,
      ),
      _buildLabeledHudButton(
        icon: Symbols.favorite_rounded,
        label: "Favorite".tl,
        active: isLiked(),
        onTap: addImageFavorite,
      ),
      _buildLabeledHudButton(
        icon: Symbols.ios_share_rounded,
        label: "Share".tl,
        onTap: _openShareActionsSheet,
      ),
      _buildLabeledHudButton(
        icon: Symbols.tune_rounded,
        label: "More".tl,
        onTap: _openMoreSheet,
      ),
    ];

    // 单页章节时进度条不渲染（max-min<=0），页码胶囊顶上，避免信息丢失。
    final showPageChip = context.reader.maxPage <= 1;

    Widget child = SizedBox(
      height: bottomBarHeight,
      child: _isLandscape
          ? _buildLandscapeBar(landscapeButtons, text)
          : Column(
              children: [
                SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      const SizedBox(width: 8),
                      _chapterJumpButton(false),
                      Expanded(child: buildSlider()),
                      _chapterJumpButton(true),
                      const SizedBox(width: 8),
                    ],
                  ),
                ),
                Expanded(
                  child: showPageChip
                      ? Row(
                          children: [
                            _buildPageChip(text).paddingLeft(12),
                            const SizedBox(width: 4),
                            ...portraitButtons,
                          ],
                        )
                      : Row(children: portraitButtons),
                ),
              ],
            ),
    );

    // 与顶栏同一块实心 surface：底栏承载进度条、页码胶囊和 6 个功能键，背景
    // 必须是稳定底，否则漫画网点会从按钮缝隙里透出来（0.6 玻璃版实测很脏）。
    return Padding(
      padding: EdgeInsets.fromLTRB(
        kcSpaceMd + context.padding.left,
        0,
        kcSpaceMd + context.padding.right,
        context.padding.bottom + kcSpaceSm,
      ),
      child: Theme(
        data: _hudTheme(context),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(kcRadius24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.30),
                blurRadius: 22,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(kcRadius24),
            child: BlurEffect(
              blurSigma: 18,
              child: Container(
                decoration: BoxDecoration(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? kcReaderHudBg.withValues(alpha: 0.80)
                      : Colors.white.withValues(alpha: 0.86),
                  borderRadius: BorderRadius.circular(kcRadius24),
                  border: Border.all(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? Colors.white.withValues(alpha: 0.14)
                        : Colors.black.withValues(alpha: 0.08),
                    width: kcHairline,
                  ),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: kcSpaceXs,
                  vertical: kcSpaceXs,
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 翻章按钮。[forward]=true 为下一章；阅读方向反转（右到左）时对调。
  Widget _chapterJumpButton(bool forward) {
    return IconButton.filledTonal(
      onPressed: () {
        final reader = context.reader;
        final wantNext = isReversed ? !forward : forward;
        if (wantNext) {
          if (reader.chapter < reader.maxChapter) {
            reader.toNextChapter();
          } else {
            reader.toPage(reader.maxPage);
          }
        } else {
          if (reader.chapter > 1) {
            reader.toPrevChapter();
          } else {
            reader.toPage(1);
          }
        }
      },
      icon: KcIcon(forward
            ? Symbols.skip_next_rounded
            : Symbols.skip_previous_rounded, size: 22),
    );
  }

  /// 页码胶囊（"E1 : P5"）。
  Widget _buildPageChip(String text) {
    return Container(
      height: 24,
      padding: const EdgeInsets.fromLTRB(kcSpace6, 2, kcSpace6, 0),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(kcRadius8),
      ),
      child: Center(
        child: Text(
          text,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onTertiaryContainer,
          ),
        ),
      ),
    );
  }

  /// 横屏单行底栏：翻章按钮 + 进度条 + 页码 + 功能按钮全部横排，
  /// 把竖向占用从 100dp 压到 [kLandscapeBottomBarHeight]（56dp）。
  Widget _buildLandscapeBar(List<Widget> buttons, String text) {
    return LayoutBuilder(
      builder: (context, constrains) {
        // 极窄横屏（小平板、折叠屏外屏）优先保证按钮不溢出，页码让位
        // —— 章节名与进度本来就在进度条上显示，丢掉页码不损失信息。
        final compact = constrains.maxWidth < 640;
        return Row(
          children: [
            const SizedBox(width: 8),
            _chapterJumpButton(false),
            Expanded(child: buildSlider()),
            _chapterJumpButton(true),
            const SizedBox(width: 8),
            if (!compact)
              Padding(
                padding: const EdgeInsets.only(right: kcSpaceXs),
                child: _buildPageChip(text),
              ),
            for (var button in buttons)
              SizedBox(width: 48, height: 48, child: button),
            const SizedBox(width: 8),
          ],
        );
      },
    );
  }

  var sliderFocus = FocusNode();

  Widget buildSlider() {
    final displayPage = context.reader.page.clamp(1, context.reader.maxPage);
    final maxPage = context.reader.maxPage;
    var epName =
        context.reader.widget.chapters?.titles.elementAtOrNull(
          context.reader.chapter - 1,
        ) ??
        "E${context.reader.chapter}";
    // 章节标题常带「[繁体]」「[简体]」这类尾部标签。进度胶囊很窄，先去掉这些
    // 元数据标签再按长度截断，否则会截出「[繁体…」这种缺右括号的残缺标签。
    epName = epName
        .replaceFirst(RegExp(r"\s*[\[［][^\]］]*[\]］]\s*$"), "")
        .trim();
    if (epName.length > 14) {
      epName = "${epName.substring(0, 14)}...";
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kcSpaceXs),
      child: SizedBox(
        height: 48,
        child: CustomSlider(
          focusNode: sliderFocus,
          value: displayPage.toDouble(),
          min: 1,
          max: maxPage.clamp(displayPage, 1 << 16).toDouble(),
          reversed: isReversed,
          // 两页章节时 (maxPage-1)=1，旧下限 2 会把步长压成 0.5：点击/方向键
          // 落在 1.5 上，toInt() 截断又回到 1，导致右侧 3/4 区域点不动。
          divisions: (maxPage - 1).clamp(1, 1 << 16),
          chapterText: epName,
          onChanged: (i) {
            context.reader.toPage(i.round());
          },
        ),
      ),
    );
  }

  Widget buildPageInfoText() {
    var epName =
        context.reader.widget.chapters?.titles.elementAtOrNull(
          context.reader.chapter - 1,
        ) ??
        "E${context.reader.chapter}";
    if (epName.length > 8) {
      epName = "${epName.substring(0, 8)}...";
    }
    var pageText = "${context.reader.page}/${context.reader.maxPage}";
    var remaining = context.reader.estimatedRemainingSeconds;
    var timeText = remaining > 0
        ? "  ~${(remaining / 60).ceil()}${"min".tl}"
        : "";
    var text = context.reader.widget.chapters != null
        ? "$epName : $pageText$timeText"
        : "$pageText$timeText";

    return Positioned(
      bottom: 13,
      left: 25,
      // 只写 left 的 Positioned 不会给文本任何宽度上限：章节名一长、或开了
      // 「阅读器显示时钟/电量」（右侧会多出 ~110dp），整行就冲出屏幕右边被
      // Stack 裁掉，页码与剩余时间直接看不见（实拍「第1章 插图合集 · 12/」）。
      // 同时约束 right，给状态区留位，再单行省略。
      right: appdata.settings['enableClockAndBatteryInfoInReader'] == true
          ? 150
          : 25,
      // 这层 HUD 浮在阅读区之上，而 Text 自身是可命中的（RenderParagraph
      // hitTestSelf 恒为 true）。不加 IgnorePointer 的话，点左下角页码/右下角
      // 时钟那一小块就被文字吃掉：既不翻页，也唤不出工具栏，成为死区。
      child: IgnorePointer(
        child: Stack(
          children: [
            Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: kcBody,
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 1.4
                  ..color = context.colorScheme.onInverseSurface,
              ),
            ),
            Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: kcBody,
                color: Colors.white,
                shadows: [Shadow(color: Colors.black54, blurRadius: 3)],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildStatusInfo() {
    if (appdata.settings['enableClockAndBatteryInfoInReader']) {
      return Positioned(
        bottom: 13,
        right: 25,
        // 同 buildPageInfoText：时钟/电量只是装饰，不能挡住「点屏幕唤出工具栏」。
        child: IgnorePointer(
          child: Row(
            children: [
              _ClockWidget(),
              const SizedBox(width: 10),
              _BatteryWidget(),
            ],
          ),
        ),
      );
    } else {
      return const SizedBox.shrink();
    }
  }

  Future<T?> _showReaderSheet<T>(
    WidgetBuilder builder, {
    double? heightFraction,
    bool contentSized = false,
  }) {
    // 打开任一弹层面板时收起工具栏：面板关闭后漫画内容不再被悬浮底栏压住
    // （真机反馈「还是挡住」——章节面板开着时底栏仍浮在下面盖住目录页）。
    // 工具栏随时点屏幕可再唤出。
    if (_isOpen) {
      setState(() => _isOpen = false);
      context.reader._applySystemUiMode();
    }
    // 面板跟随 App 主题（真机反馈：浅色 App 下弹层面板仍是深炭玻璃，
    // 「不跟随主题」）。深色 / AMOLED 保持原暗色毛玻璃；浅色切到白玻璃卡，
    // 容器色阶直接复用 App 浅色主题（与设置页卡片同源）。
    // 注意：阅读器顶栏 / 底栏 HUD 是另一套「恒暗玻璃」体系（_hudDarkTheme），
    // 不受这里影响。
    final isDarkPanel = Theme.of(context).brightness == Brightness.dark;
    final ThemeData sheetTheme;
    if (isDarkPanel) {
      final baseTheme = ThemeData.dark(useMaterial3: true);
      sheetTheme = baseTheme.copyWith(
        scaffoldBackgroundColor: Colors.transparent,
        popupMenuTheme: PopupMenuThemeData(
          color: kcReaderHudBg,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(kcRadius16),
            side: BorderSide(
              color: Colors.white.withValues(alpha: 0.14),
              width: kcHairline,
            ),
          ),
        ),
        colorScheme: baseTheme.colorScheme.copyWith(
          primary: kcIsAmoled() ? kcDarkForeground : kcBrandColorOnDark,
          surface: kcReaderHudBg,
          surfaceContainerLow: Colors.white.withValues(alpha: 0.08),
          surfaceContainer: kcReaderHudBg,
          surfaceContainerHigh: kcReaderHudBg,
          surfaceContainerHighest: Colors.white.withValues(alpha: 0.14),
          onSurface: Colors.white,
          onSurfaceVariant: Colors.white.withValues(alpha: 0.74),
        ),
      );
    } else {
      final appTheme = Theme.of(context);
      sheetTheme = appTheme.copyWith(
        scaffoldBackgroundColor: Colors.transparent,
        popupMenuTheme: PopupMenuThemeData(
          color: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(kcRadius16),
            side: BorderSide(
              color: Colors.black.withValues(alpha: 0.10),
              width: kcHairline,
            ),
          ),
        ),
        // 面板是一张悬浮白玻璃卡：内部容器统一压到纯白 / 冷灰阶，
        // 文字与图标继承 App 浅色方案的 onSurface（含用户所选主题色）。
        colorScheme: appTheme.colorScheme.copyWith(
          surface: Colors.white,
          surfaceContainerLow: Colors.white,
          surfaceContainer: kcLightContainer,
          surfaceContainerHigh: kcLightContainerHigh,
          surfaceContainerHighest: kcLightContainerHighest,
        ),
      );
    }
    final Color panelBg = isDarkPanel
        ? kcReaderHudBg.withValues(alpha: 0.94)
        : Colors.white.withValues(alpha: 0.96);
    final Color panelBorder = isDarkPanel
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.08);
    // 高面板（章节 / 显示设置等）= 居中弹窗，不再用底部浮层。
    //
    // 这类面板内部就是一条长列表，而 showModalBottomSheet 自带的「下拉关闭」
    // 纵向拖拽识别器和列表滚动天然抢手势：之前试过 enableDrag: false +
    // 强制可拖拽 physics，真机上（MuMu / 三星）章节列表依然划不动，说明
    // 手势链路上还有别的环节在吞事件。DialogRoute 天生没有下拉关闭，列表
    // 滚动只走自己的 physics，可以从根上绕开；顺带让它们和下载选章、阅读
    // 设置这些既有居中面板统一成同一套视觉。
    if (heightFraction != null) {
      return showDialog<T>(
        context: context,
        barrierColor: Colors.black54,
        builder: (ctx) {
          final mq = MediaQuery.of(ctx);
          // 四周留白：不能吃满屏高，否则圆角卡片又变回「整页」。
          final maxH = math.max(
            220.0,
            mq.size.height - mq.padding.vertical - 64,
          );
          final targetH = (mq.size.height * heightFraction).clamp(220.0, maxH);
          // contentSized：高度跟着内容走（章节面板只有 6 话时不该撑满 72%
          // 屏高、把下半张卡片留成一片空白）。其余面板（阅读设置、章节评论、
          // 加载中）内部是长列表或居中态，固定高度才对。
          final panel = MediaQuery.removePadding(
            context: ctx,
            removeTop: true,
            child: Theme(
              data: sheetTheme,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(kcSurfaceRadius),
                child: BlurEffect(
                  blurSigma: 18,
                  child: Container(
                    decoration: BoxDecoration(
                      color: panelBg,
                      border: Border.all(
                        color: panelBorder,
                        width: kcHairline,
                      ),
                    ),
                    child: builder(ctx),
                  ),
                ),
              ),
            ),
          );
          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: math.min(560.0, mq.size.width - 48),
                maxHeight: targetH,
              ),
              child: SizedBox(
                width: double.infinity,
                // 固定高度 vs 只给上限：后者交给子级自己决定高度。
                height: contentSized ? null : targetH,
                child: panel,
              ),
            ),
          );
        },
      );
    }
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      // 走到这里的只有矮面板（几个动作项），没有内部长列表，下拉关闭是
      // 加分项而不是冲突项，保留。
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (ctx) {
        // 底部弹窗并非贴顶全屏页，必须移除顶部状态栏 padding，否则内部的
        // SliverAppbar / Appbar / 章节列表顶部会空出一整块状态栏高度的断层。
        final content = MediaQuery.removePadding(
          context: ctx,
          removeTop: true,
          child: Theme(
            data: sheetTheme,
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(kcSurfaceRadius),
              ),
              child: BlurEffect(
                blurSigma: 18,
                child: Container(
                  decoration: BoxDecoration(
                    color: panelBg,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(kcSurfaceRadius),
                    ),
                    border: Border(
                      top: BorderSide(
                        color: panelBorder,
                        width: kcHairline,
                      ),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(
                          top: kcSpaceSm,
                          bottom: kcSpaceXs,
                        ),
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            // 下拉把手颜色跟随面板文字色，浅色面板下不再是白把手。
                            color: sheetTheme.colorScheme.onSurface.withValues(
                              alpha: 0.25,
                            ),
                            borderRadius: BorderRadius.circular(kcPillRadius),
                          ),
                        ),
                      ),
                      builder(ctx),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
        return Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: SafeArea(top: false, child: content),
        );
      },
    );
  }

  void openChapterDrawer() {
    // 分组视图内部是 TabBarView，必须有确定高度才能布局；未分组是普通列表，
    // 让高度跟着章节数走，短章节表不再留半张空白卡片。长列表同样保持撑满
    // （收缩要用 shrinkWrap，那会废掉懒加载，几百章时打开面板会卡）。
    final chapters = context.reader.widget.chapters!;
    final grouped = chapters.isGrouped;
    _showReaderSheet(
      (_) => grouped
          ? _GroupedChaptersView(context.reader)
          : _ChaptersView(context.reader),
      heightFraction: 0.72,
      contentSized: !grouped && chapters.length <= _kChapterPanelShrinkLimit,
    );
  }

  void saveCurrentImage() async {
    var result = await selectImageToData();
    if (result == null) {
      return;
    }
    if (!mounted) {
      return;
    }
    var (imageIndex, data) = result;
    // 弹窗要显示「原格式」下的真实后缀，先嗅探一次（带上图片 URL 兜底：
    // 极少数图片没有可识别头部，但 URL 上的扩展名可信）。
    final hint =
        imageIndex >= 0 && imageIndex < (context.reader.images?.length ?? 0)
        ? context.reader.images![imageIndex]
        : null;
    final originalExt = detectImageExt(data, nameHint: hint);
    // 先让用户确认文件名（默认「漫画名_EP{话数}_P{页数}」）与输出格式再决定是否重新编码。
    final choice = await showImageSaveDialog(
      context,
      initialName: buildImageSaveName(
        comicTitle: context.reader.widget.name,
        ep: context.reader.chapter,
        page: imageIndex + 1,
      ),
      originalExt: originalExt,
      darkFrosted: true,
    );
    if (choice == null) {
      return;
    }
    final saved = await prepareImageForSave(data, choice.format);
    saveFile(data: saved.data, filename: "${choice.name}${saved.type.ext}");
  }

  void share() async {
    try {
      final images = context.reader.images;
      if (images == null || images.isEmpty) {
        await Share.shareText(context.reader.widget.name);
        return;
      }
      final result = await Navigator.of(context).push<_ImagePickerResult?>(
        MaterialPageRoute(
          builder: (_) => _ChapterImagePickerPage(
            images: images,
            sourceKey: context.reader.type.sourceKey,
            cid: context.reader.cid,
            eid: context.reader.eid,
            currentPage: _currentImageIndex,
            title: "Select Image to Share".tl,
            allowSelectAll: true,
          ),
        ),
      );
      if (!mounted || result == null) return;
      if (result.paths != null && result.paths!.isNotEmpty) {
        await Share.shareFiles(paths: result.paths!, mimeTypes: result.mimes);
        return;
      }
      final imageIndex = result.index;
      final data = result.data;
      if (imageIndex == null || data == null) return;
      // 带上图片地址做兜底：极少数图片没有可识别头部，但 URL 上的扩展名可信。
      final hint = imageIndex >= 0 && imageIndex < images.length
          ? images[imageIndex]
          : null;
      var fileType = detectFileType(data, nameHint: hint);
      var filename =
          "${safeShareFileName(context.reader.widget.name)}_EP${context.reader.chapter}_P${imageIndex + 1}${fileType.ext}";
      await Share.shareFile(
        data: data,
        filename: filename,
        mime: fileType.mime,
      );
    } catch (e) {
      // 不再退回「分享文字」—— 那会让用户拿到一段没法看的文本却以为分享成功。
      if (mounted) {
        showToast(message: "Failed to share image".tl, context: context);
      }
    }
  }

  void setAsCover() async {
    try {
      final images = context.reader.images;
      if (images == null || images.isEmpty) {
        showToast(message: "No images available".tl, context: context);
        return;
      }

      final result = await Navigator.of(context).push<_ImagePickerResult?>(
        MaterialPageRoute(
          builder: (_) => _ChapterImagePickerPage(
            images: images,
            sourceKey: context.reader.type.sourceKey,
            cid: context.reader.cid,
            eid: context.reader.eid,
            currentPage: _currentImageIndex,
            title: "Select Cover".tl,
          ),
        ),
      );

      if (!mounted || result == null) return;
      // data 与 index 都可能为空（选中后图片下载失败时选择器只回 null），
      // 直接 `data!` 会在这个路径上崩掉整个阅读器。
      final data = result.data;
      if (data == null) return;

      final success = await CustomCoverManager.setCustomCover(
        context.reader.type.sourceKey,
        context.reader.cid,
        null,
        data: data,
      );

      if (!mounted) return;
      if (success) {
        showToast(
          message: "Cover updated successfully".tl,
          context: context,
          seconds: 1,
        );
        update();
      } else {
        showToast(
          message: "Failed to update cover".tl,
          context: context,
          seconds: 1,
        );
      }
    } catch (e, s) {
      if (!mounted) return;
      Log.error("Update cover", e, s);
      showToast(
        message: "Failed to update cover".tl,
        context: context,
        seconds: 1,
      );
    }
  }

  /// Opens the image picker from within the reader (cover-selection mode)
  /// and pops the reader after a successful cover update.
  void pickPageForCover() async {
    try {
      final images = context.reader.images;
      if (images == null || images.isEmpty) {
        showToast(message: "No images available".tl, context: context);
        return;
      }

      final result = await Navigator.of(context).push<_ImagePickerResult?>(
        MaterialPageRoute(
          builder: (_) => _ChapterImagePickerPage(
            images: images,
            sourceKey: context.reader.type.sourceKey,
            cid: context.reader.cid,
            eid: context.reader.eid,
            currentPage: _currentImageIndex,
            title: "Select Cover".tl,
          ),
        ),
      );

      if (!mounted || result == null) return;
      // data 与 index 都可能为空（选中后图片下载失败时选择器只回 null），
      // 直接 `data!` 会在这个路径上崩掉整个阅读器。
      final data = result.data;
      if (data == null) return;

      final success = await CustomCoverManager.setCustomCover(
        context.reader.type.sourceKey,
        context.reader.cid,
        null,
        data: data,
      );

      if (!mounted) return;
      if (success) {
        showToast(
          message: "Cover updated successfully".tl,
          context: context,
          seconds: 1,
        );
        Navigator.of(context).pop();
      } else {
        showToast(
          message: "Failed to update cover".tl,
          context: context,
          seconds: 1,
        );
      }
    } catch (e, s) {
      if (!mounted) return;
      Log.error("Update cover", e, s);
      showToast(
        message: "Failed to update cover".tl,
        context: context,
        seconds: 1,
      );
    }
  }

  void openSetting() {
    final reader = context.reader;
    _showReaderSheet((sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final currentMode = reader.mode;
          final autoTurn = reader.autoPageTurningTimer != null;
          final intervalRaw = appdata.settings.getReaderSetting(
            reader.cid,
            reader.type.sourceKey,
            'autoPageTurningInterval',
          );
          final interval = (intervalRaw is num ? intervalRaw.toDouble() : 5.0)
              .clamp(1.0, 20.0);
          // 每屏图片数按朝向分开存，模式卡片必须读写「当前朝向」那个键，
          // 否则横屏下点「双页」只会改到竖屏的值（按钮变红、画面仍单页）。
          final picsKey = MediaQuery.of(ctx).orientation == Orientation.landscape
              ? 'readerScreenPicNumberForLandscape'
              : 'readerScreenPicNumberForPortrait';
          final pics = (appdata.settings.getReaderSetting(
                reader.cid,
                reader.type.sourceKey,
                picsKey,
              ) as num?)
              ?.toInt() ??
              1;
          // 双页 = 翻页模式 + 每屏 2 张。左右两个方向都算双页：日漫惯用
          // 右→左，国漫/美漫用左→右（方向由底层 pager 决定，见 buildPageImages）。
          final isDual =
              (currentMode == ReaderMode.galleryRightToLeft ||
                  currentMode == ReaderMode.galleryLeftToRight) &&
              pics >= 2;

          void writeScoped(String key, dynamic val) {
            if (appdata.settings.isComicSpecificSettingsEnabled(
              reader.cid,
              reader.type.sourceKey,
            )) {
              appdata.settings.setReaderSetting(
                reader.cid,
                reader.type.sourceKey,
                key,
                val,
              );
            } else if (appdata.settings.isDeviceSpecificSettingsEnabled()) {
              appdata.settings.setDeviceReaderSetting(key, val);
            } else {
              appdata.settings[key] = val;
            }
          }

          void pickMode(String modeKey, {int? pics}) {
            HapticFeedback.selectionClick();
            writeScoped('readerMode', modeKey);
            if (pics != null) {
              writeScoped(picsKey, pics);
            }
            appdata.saveData();
            reader.mode = ReaderMode.fromKey(modeKey);
            reader.update();
            setSheetState(() {});
          }

          Widget modeCard({
            required String label,
            required IconData icon,
            required bool active,
            required VoidCallback onTap,
          }) {
            return Expanded(
              child: KcPressScale(
                pressedScale: 0.96,
                child: Material(
                  color: active
                      ? kcAccentColor(ctx).withValues(alpha: 0.24)
                      : ctx.colorScheme.onSurface.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(kcRadius16),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onTap,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: kcSpaceMd,
                        horizontal: kcSpaceXs,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(kcRadius16),
                        border: Border.all(
                          color: active
                              ? kcBrandAdaptive(ctx)
                              : ctx.colorScheme.onSurface.withValues(alpha: 0.10),
                          width: active ? 1.2 : kcHairline,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          KcIcon(
                            icon,
                            size: 20,
                            color: active
                                ? kcBrandAdaptive(ctx)
                                : ctx.colorScheme.onSurface.withValues(alpha: 0.85),
                            filled: active,
                          ),
                          const SizedBox(height: kcSpace6),
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: kcCaption,
                              fontWeight: active
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: active
                                  ? ctx.colorScheme.onSurface
                                  : ctx.colorScheme.onSurface.withValues(
                                      alpha: 0.78,
                                    ),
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

          return Padding(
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
                Text(
                  "Quick Settings".tl,
                  style: TextStyle(
                    fontSize: kcSectionTitle,
                    fontWeight: FontWeight.w700,
                    color: ctx.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: kcSpaceMd),
                Row(
                  spacing: kcSpaceSm,
                  children: [
                    modeCard(
                      label: "Webtoon".tl,
                      icon: Symbols.auto_stories_rounded,
                      active: currentMode == ReaderMode.continuousTopToBottom,
                      onTap: () => pickMode('continuousTopToBottom', pics: 1),
                    ),
                    modeCard(
                      label: "L → R".tl,
                      icon: Symbols.chevron_right_rounded,
                      active:
                          currentMode == ReaderMode.galleryLeftToRight &&
                          !isDual,
                      onTap: () => pickMode('galleryLeftToRight', pics: 1),
                    ),
                    modeCard(
                      label: "R → L".tl,
                      icon: Symbols.chevron_left_rounded,
                      active: currentMode == ReaderMode.galleryRightToLeft && !isDual,
                      onTap: () => pickMode('galleryRightToLeft', pics: 1),
                    ),
                    modeCard(
                      label: "Dual".tl,
                      icon: Symbols.menu_book_rounded,
                      active: isDual,
                      onTap: () => pickMode(
                        appdata.settings['readerDualDirection'] == 'ltr'
                            ? 'galleryLeftToRight'
                            : 'galleryRightToLeft',
                        pics: 2,
                      ),
                    ),
                  ],
                ),
                if (isDual) ...[
                  const SizedBox(height: kcSpaceSm),
                  _buildDualDirectionRow(ctx, currentMode, pickMode),
                ],
                const SizedBox(height: kcSpaceLg),
                Row(
                  children: [
                    KcIcon(
                      Symbols.timer_rounded,
                      size: 18,
                      color: ctx.colorScheme.onSurface,
                    ),
                    const SizedBox(width: kcSpaceSm),
                    Expanded(
                      child: Text(
                        "Auto Page Turning".tl,
                        style: TextStyle(
                          fontSize: kcBody,
                          fontWeight: FontWeight.w500,
                          color: ctx.colorScheme.onSurface,
                        ),
                      ),
                    ),
                    Text(
                      "${interval.round()}s",
                      style: TextStyle(
                        fontSize: kcCaption,
                        color: ctx.colorScheme.onSurface.withValues(alpha: 0.7),
                      ),
                    ),
                    const SizedBox(width: kcSpaceSm),
                    KcSwitch(
                      value: autoTurn,
                      semanticLabel: "Auto Page Turning".tl,
                      onChanged: (_) {
                        reader.autoPageTurning(reader.cid, reader.type);
                        setSheetState(() {});
                      },
                    ),
                  ],
                ),
                Slider(
                  value: interval,
                  min: 1,
                  max: 20,
                  divisions: 19,
                  activeColor: kcBrandAdaptive(ctx),
                  inactiveColor: ctx.colorScheme.onSurface.withValues(
                    alpha: 0.16,
                  ),
                  onChanged: (v) {
                    appdata.settings['autoPageTurningInterval'] = v.round();
                    appdata.saveData();
                    setSheetState(() {});
                  },
                ),
                const SizedBox(height: kcSpaceXs),
                Material(
                  color: ctx.colorScheme.onSurface.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(kcRadius16),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      _openFullReaderSettings();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: kcSpaceLg,
                        vertical: kcSpaceMd,
                      ),
                      child: Row(
                        children: [
                          const KcIcon(
                            Symbols.tune_rounded,
                            size: 18,
                          ),
                          const SizedBox(width: kcSpaceSm),
                          Expanded(
                            child: Text(
                              "All Reader Settings".tl,
                              style: const TextStyle(
                                fontSize: kcBody,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          KcIcon(
                            Symbols.chevron_right_rounded,
                            size: 18,
                            color: Colors.white.withValues(alpha: 0.6),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
    });
  }

  void _openFullReaderSettings() {
    // 头部底色跟面板明暗走：浅色面板配白顶栏（与白色卡身同色无缝），
    // 深色面板才用深炭色。之前写死 kcReaderHudBg，浅色模式下就是白卡身上
    // 顶一条黑带，标题还压不住（真机反馈）。
    final isDark = Theme.of(context).brightness == Brightness.dark;
    _showReaderSheet(
      (_) => ReaderSettings(
        comicId: context.reader.cid,
        comicSource: context.reader.type.sourceKey,
        appbarColor: isDark ? kcReaderHudBg : Colors.white,
        showClose: false,
        onChanged: (key) {
          if (key == "readerMode") {
            context.reader.mode = ReaderMode.fromKey(
              appdata.settings.getReaderSetting(
                context.reader.cid,
                context.reader.type.sourceKey,
                key,
              ),
            );
          }
          if (key == "enableTurnPageByVolumeKey") {
            if (appdata.settings.getReaderSetting(
              context.reader.cid,
              context.reader.type.sourceKey,
              key,
            )) {
              context.reader.handleVolumeEvent();
            } else {
              context.reader.stopVolumeEvent();
            }
          }
          if (key == "quickCollectImage") {
            addDragListener();
          }
          if (key == "showChapterComments" ||
              key == "showChapterCommentsAtEnd") {
            update();
          }
          context.reader.update();
        },
      ),
      heightFraction: 0.80,
    );
  }

  bool shouldShowChapterComments() {
    // Check if chapters exist
    if (context.reader.widget.chapters == null) return false;

    // Check if setting is enabled
    var showChapterComments = appdata.settings.getReaderSetting(
      context.reader.cid,
      context.reader.type.sourceKey,
      'showChapterComments',
    );
    if (showChapterComments != true) return false;

    // Check if comic source supports chapter comments
    var source = ComicSource.find(context.reader.type.sourceKey);
    if (source == null || source.chapterCommentsLoader == null) return false;

    return true;
  }

  void openChapterComments() {
    var source = ComicSource.find(context.reader.type.sourceKey);
    if (source == null) return;

    var chapters = context.reader.widget.chapters;
    if (chapters == null) return;

    var chapterIndex = context.reader.chapter - 1;
    // 历史记录里的 ep 可能大于当前章节表长度（源删章、章节重排、换源后从历史
    // 进入），elementAt 会抛 RangeError；同文件其它地方都用 elementAtOrNull。
    var epId = chapters.ids.elementAtOrNull(chapterIndex);
    var chapterTitle = chapters.titles.elementAtOrNull(chapterIndex);
    if (epId == null) return;
    _showReaderSheet(
      (_) => ChapterCommentsPage(
        comicId: context.reader.cid,
        epId: epId,
        source: source,
        comicTitle: context.reader.widget.name,
        chapterTitle: chapterTitle ?? "E${context.reader.chapter}",
      ),
      heightFraction: 0.78,
    );
  }

  /// If there is only one image on screen, return it.
  ///
  /// If there are multiple images on screen,
  /// show a thumbnail grid to let the user select an image.
  ///
  /// The return value is the index of the selected image.
  Future<int?> selectImage() async {
    var reader = context.reader;
    var imageViewController = context.reader._imageViewController;

    bool needsSelection = false;
    int? singleImageIndex;
    List<int> imageIndices = [];

    if (imageViewController is _GalleryModeState) {
      var range = imageViewController.getCurrentPageImageRange();
      if (range != null) {
        var (startIndex, endIndex) = range;
        int actualImageCount = endIndex - startIndex;
        if (actualImageCount == 1) {
          needsSelection = false;
          singleImageIndex = startIndex;
        } else {
          needsSelection = true;
          for (int i = startIndex; i < endIndex; i++) {
            imageIndices.add(i);
          }
        }
      }
    } else if (imageViewController is _ContinuousModeState) {
      needsSelection = false;
      singleImageIndex = reader.page - 1;
    }

    if (!needsSelection && singleImageIndex != null) {
      return singleImageIndex;
    } else {
      // Show thumbnail grid for selection
      return await _showImageThumbnailGrid(imageIndices);
    }
  }

  /// Show a thumbnail grid for image selection
  Future<int?> _showImageThumbnailGrid(List<int> imageIndices) async {
    if (imageIndices.isEmpty) return null;

    // 先把图片列表与元信息取出来再开弹窗。
    //
    // 原来的 itemBuilder 里写的是 `context.reader.images![imageIndex]`，而
    // itemBuilder 的 context 位于 showDialog 的路由里：弹窗挂在 root navigator
    // 的 Overlay 上，与阅读器路由是**兄弟**分支，`findAncestorStateOfType`
    // 找不到 _ReaderState，`!` 直接空断言崩溃 —— 每屏多图时「收藏图片 /
    // 保存图片」的选图弹窗整个是红块。顺便也让下面的换章竞态不再读到新章。
    final reader = context.reader;
    final images = reader.images;
    if (images == null || images.isEmpty) return null;

    int? selectedIndex;
    final thumbnailFutures = <String, Future<Uint8List?>>{};

    await _showReaderSheet(
      (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(
          kcSpaceLg,
          kcSpaceSm,
          kcSpaceLg,
          kcSpaceLg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    "Select an image".tl,
                    style: const TextStyle(
                      fontSize: kcSectionTitle,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  child: Text(
                    "Cancel".tl,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: kcSpaceSm),
            Expanded(
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 160,
                  crossAxisSpacing: kcSpaceSm,
                  mainAxisSpacing: kcSpaceSm,
                ),
                itemCount: imageIndices.length,
                itemBuilder: (_, index) {
                  final imageIndex = imageIndices[index];
                  final imageKey = images[imageIndex];

                  return GestureDetector(
                    onTap: () {
                      selectedIndex = imageIndex;
                      Navigator.of(sheetContext).pop();
                    },
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(kcCardRadius),
                      child: FutureBuilder<Uint8List?>(
                        future: thumbnailFutures.putIfAbsent(
                          imageKey,
                          () => _loadThumbnail(imageKey),
                        ),
                        builder: (context, snapshot) {
                          if (snapshot.hasData) {
                            return Stack(
                              fit: StackFit.expand,
                              children: [
                                Image.memory(snapshot.data!, fit: BoxFit.cover),
                                if (selectedIndex == imageIndex)
                                  Positioned(
                                    right: 6,
                                    top: 6,
                                    child: Container(
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        color: kcAccentColor(sheetContext),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const KcIcon(
                                        Symbols.check_rounded,
                                        size: 14,
                                        color: kcOnAccentColor,
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          } else {
                            return Container(
                              color: Colors.white.withValues(alpha: 0.06),
                              alignment: Alignment.center,
                              child: const KcChibiCrawlLoading(
                                charWidth: 44,
                                color: Colors.white,
                              ),
                            );
                          }
                        },
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      heightFraction: 0.62,
    );

    return selectedIndex;
  }

  /// Load thumbnail data for an image
  Future<Uint8List?> _loadThumbnail(String imageKey) async {
    Uint8List? data;
    if (imageKey.startsWith("file://")) {
      try {
        data = await File(imageKey.substring(7)).readAsBytes();
      } catch (_) {}
    } else {
      try {
        var cache = await CacheManager().findCache(
          "$imageKey@${context.reader.type.sourceKey}@${context.reader.cid}@${context.reader.eid}",
        );
        if (cache != null) {
          data = await cache.readAsBytes();
        }
      } catch (_) {}
    }
    return data;
  }

  /// Same as [selectImage], but return the image data with its index.
  /// Returns (imageIndex, imageData) or null if cancelled.
  Future<(int, Uint8List)?> selectImageToData() async {
    var i = await selectImage();
    if (i == null || !mounted) {
      return null;
    }
    final images = context.reader.images;
    if (images == null || i < 0 || i >= images.length) {
      return null;
    }
    var imageKey = images[i];
    Uint8List? data;
    if (imageKey.startsWith("file://")) {
      try {
        data = await File(imageKey.substring(7)).readAsBytes();
      } catch (_) {}
    } else {
      // 尝试从缓存获取
      try {
        var cache = await CacheManager().findCache(
          "$imageKey@${context.reader.type.sourceKey}@${context.reader.cid}@${context.reader.eid}",
        );
        if (cache != null) {
          data = await cache.readAsBytes();
        }
      } catch (_) {}
    }
    if (data == null) {
      return null;
    }
    return (i, data);
  }
}

class _BatteryWidget extends StatefulWidget {
  @override
  _BatteryWidgetState createState() => _BatteryWidgetState();
}

class _BatteryWidgetState extends State<_BatteryWidget> {
  late Battery _battery;
  late int _batteryLevel = 100;
  Timer? _timer;
  StreamSubscription<BatteryState>? _stateSub;
  bool _hasBattery = false;
  BatteryState state = BatteryState.unknown;

  @override
  void initState() {
    super.initState();
    _battery = Battery();
    _checkBatteryAvailability();
  }

  void _checkBatteryAvailability() async {
    try {
      _batteryLevel = await _battery.batteryLevel;
      if (!mounted) return;
      state = await _battery.batteryState;
      if (!mounted) return;
      if (_batteryLevel >= 0) {
        setState(() {
          _hasBattery = true;
        });
        // 充电状态改用事件流推送，电量改 30 秒轮询，避免每秒两次 MethodChannel 通信。
        _stateSub = _battery.onBatteryStateChanged.listen((s) {
          if (!mounted || state == s) return;
          setState(() => state = s);
        });
        _timer = Timer.periodic(const Duration(seconds: 30), (timer) async {
          try {
            final level = await _battery.batteryLevel;
            if (!mounted) {
              timer.cancel();
              return;
            }
            if (_batteryLevel != level) {
              setState(() => _batteryLevel = level);
            }
          } catch (_) {
            // 读失败跳过本周期。
          }
        });
      }
    } catch (_) {
      // ignore
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasBattery) {
      return const SizedBox.shrink(); //Empty Widget
    }
    return _batteryInfo(_batteryLevel);
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  Widget _batteryInfo(int batteryLevel) {
    // 四档就够：满 / 中 / 低 / 空。原来的阈值表是 96/84/72 都画「满」、
    // 60/48 都画「低」、36/24/12 都画「空」、<12 又回到「低」—— 60% 就显示
    // 低电量图标，真正危险的 <12% 反而不标红，和旁边的百分比自相矛盾。
    final color = context.colorScheme;
    final iconColor = batteryLevel >= 20
        ? color.onSurface
        : color.error;
    Widget batteryIcon;
    if (state == BatteryState.charging) {
      batteryIcon = KcIcon(Symbols.battery_charging_full_rounded, size: 16, color: color.onSurface);
    } else if (batteryLevel >= 80) {
      batteryIcon = KcIcon(Symbols.battery_full_rounded, size: 16, color: iconColor);
    } else if (batteryLevel >= 40) {
      batteryIcon = KcIcon(Symbols.battery_4_bar_rounded, size: 16, color: iconColor);
    } else if (batteryLevel >= 20) {
      batteryIcon = KcIcon(Symbols.battery_2_bar_rounded, size: 16, color: iconColor);
    } else {
      batteryIcon = KcIcon(Symbols.battery_0_bar_rounded, size: 16, color: iconColor);
    }

    return Row(
      children: [
        batteryIcon,
        Stack(
          children: [
            Text(
              '$batteryLevel%',
              style: TextStyle(
                fontSize: kcBody,
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 1.4
                  ..color = Colors.black54,
              ),
            ),
            Text(
              '$batteryLevel%',
              // 与左下角页码同一套「白字 + 深色描边/阴影」：原来第二层没写
              // 颜色，继承 onSurface —— 亮色主题下读深色漫画页直接看不见。
              style: TextStyle(
                fontSize: kcBody,
                color: Colors.white,
                shadows: [Shadow(color: Colors.black54, blurRadius: 3)],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ClockWidget extends StatefulWidget {
  @override
  _ClockWidgetState createState() => _ClockWidgetState();
}

class _ClockWidgetState extends State<_ClockWidget> {
  late String _currentTime;
  late Timer _timer;

  @override
  void initState() {
    super.initState();
    _currentTime = _getCurrentTime();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final time = _getCurrentTime();
      if (_currentTime != time) {
        setState(() {
          _currentTime = time;
        });
      }
    });
  }

  String _getCurrentTime() {
    final now = DateTime.now();
    return "${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}";
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Text(
          _currentTime,
          style: TextStyle(
            fontSize: kcBody,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.4
              ..color = context.colorScheme.onInverseSurface,
          ),
        ),
        Text(_currentTime),
      ],
    );
  }
}

/// Result of the image picker.
/// When [all] is true, [allPaths] holds temp file paths for every page.
class _ImagePickerResult {
  final int? index;
  final Uint8List? data;

  /// Multi-select share: temp file paths of all selected pages.
  final List<String>? paths;

  /// 与 [paths] 一一对应的 mime，用于分享时显式声明类型。
  final List<String>? mimes;
  const _ImagePickerResult({this.index, this.data, this.paths, this.mimes});
}

/// Full-screen image picker that lets the user browse all pages in the
/// current chapter.
/// - Single mode ([allowSelectAll] = false): tap a page to pick it (e.g. cover).
/// - Multi mode ([allowSelectAll] = true): tap to toggle selection, then share
///   the selected pages from the bottom action bar.
class _ChapterImagePickerPage extends StatefulWidget {
  final List<String> images;
  final String sourceKey;
  final String cid;
  final String eid;
  final int currentPage;
  final String title;
  final bool allowSelectAll;

  const _ChapterImagePickerPage({
    required this.images,
    required this.sourceKey,
    required this.cid,
    required this.eid,
    required this.currentPage,
    this.title = "Select Cover",
    this.allowSelectAll = false,
  });

  @override
  State<_ChapterImagePickerPage> createState() =>
      _ChapterImagePickerPageState();
}

class _ChapterImagePickerPageState extends State<_ChapterImagePickerPage> {
  /// Cache futures so FutureBuilder doesn't re-fetch on every rebuild.
  final Map<int, Future<Uint8List?>> _futures = {};
  bool _isLoadingFull = false;

  /// Multi-select mode (only used when [widget.allowSelectAll] is true).
  final Set<int> _selected = {};

  /// 在 [didChangeDependencies] 里用 initialScrollOffset 创建（需要 MediaQuery
  /// 的宽度来估算格子高度），因此这里先留空，build 时已必然初始化完毕。
  ScrollController? _scrollController;

  /// Images already held in memory: from cache preload OR on-demand download.
  final Map<int, Uint8List> _loadedImages = {};

  /// Indices whose image came from local cache (shown, but not in [_loadedImages]).
  final Set<int> _cachedLoaded = {};

  /// Indices currently being downloaded on demand (shows a spinner).
  final Set<int> _loading = {};

  /// 自动可见区缩略图限流下载队列（最多同时 3 张，避免一次拉爆整章流量与内存）。
  final List<int> _autoQueue = [];
  final Set<int> _autoQueuedOrDone = {};
  int _activeAutoLoads = 0;
  static const int _maxAutoConcurrent = 3;

  void _enqueueAutoLoad(int index) {
    if (!mounted ||
        _loadedImages.containsKey(index) ||
        _cachedLoaded.contains(index) ||
        _autoQueuedOrDone.contains(index)) {
      return;
    }
    _autoQueuedOrDone.add(index);
    _autoQueue.add(index);
    _pumpAutoQueue();
  }

  void _pumpAutoQueue() {
    while (mounted &&
        _activeAutoLoads < _maxAutoConcurrent &&
        _autoQueue.isNotEmpty) {
      final next = _autoQueue.removeAt(0);
      _activeAutoLoads++;
      _loadOnDemand(next, autoSelect: false, silent: true).whenComplete(() {
        _activeAutoLoads--;
        if (mounted) _pumpAutoQueue();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 首帧就用 initialScrollOffset 定位到当前页，而不是「先渲染第 1 行、再
    // post-frame jumpTo 跳过去」：后者会先解码一批马上被丢弃的缩略图，长章节
    // 打开时解码量直接翻倍（体感就是顿一下）。格子高度由 childAspectRatio 固定，
    // 偏移可以确定性估算。
    _scrollController ??= ScrollController(
      initialScrollOffset: _initialScrollOffset(
        MediaQuery.of(context).size.width,
      ),
    );
  }

  /// 网格几何：GridView delegate / 滚动定位 / 缩略图解码宽度三处必须同源，
  /// 否则改一处忘另一处就会出现「打开跑到章节末尾」「缩略图糊」这类错位。
  static const double _gridMaxCrossAxisExtent = 160;
  static const double _gridSpacing = kcSpaceSm;
  static const double _gridAspectRatio = 0.72;

  /// 按 [SliverGridDelegateWithMaxCrossAxisExtent] 的算法反推列数与列宽。
  ///
  /// 这里曾经写死 `crossAxisCount = 3`（当年 delegate 是固定 3 列）。网格后来
  /// 改成 MaxCrossAxisExtent=160 后，手机仍是 3 列看不出问题，平板是 8 列 ——
  /// 用 3 列估出来的行高是实际的 2.5 倍以上，`initialScrollOffset` 会把列表
  /// 甩到章节末尾，从第 20 页点「分享图片」看到的却是最后几页。
  (int, double) _gridMetrics(double width) {
    final inner = (width - _gridSpacing * 2).clamp(1.0, double.infinity);
    final count = (inner / (_gridMaxCrossAxisExtent + _gridSpacing))
        .ceil()
        .clamp(1, 64);
    final cellWidth = (inner - _gridSpacing * (count - 1)) / count;
    return (count, cellWidth);
  }

  /// 估算「当前页所在行」的滚动偏移，让页面一打开就落在正在读的那一页附近。
  double _initialScrollOffset(double width) {
    final (count, cellWidth) = _gridMetrics(width);
    final rowHeight = cellWidth / _gridAspectRatio + _gridSpacing;
    final row = widget.currentPage ~/ count;
    return (row * rowHeight).clamp(0.0, double.infinity);
  }

  @override
  void dispose() {
    _scrollController?.dispose();
    super.dispose();
  }

  /// Load an image from local cache only — no network. Returns null when the
  /// page was never preloaded, so its cell stays a placeholder until the user
  /// taps it to fetch on demand.
  Future<Uint8List?> _loadImage(int index) {
    return _futures.putIfAbsent(index, () async {
      final imageKey = widget.images[index];
      if (imageKey.startsWith("file://")) {
        try {
          return await File(imageKey.substring(7)).readAsBytes();
        } catch (_) {
          return null;
        }
      }
      try {
        final cache = await CacheManager().findCache(
          "$imageKey@${widget.sourceKey}@${widget.cid}@${widget.eid}",
        );
        if (cache != null) {
          return await cache.readAsBytes();
        }
      } catch (_) {}
      return null;
    });
  }

  /// Download a single page on demand when the user taps its placeholder.
  /// Only this one page is fetched — never auto-load the whole chapter, which
  /// would blow up memory and traffic.
  Future<void> _loadOnDemand(
    int index, {
    bool autoSelect = true,
    bool silent = false,
  }) async {
    if (_loading.contains(index) || _loadedImages.containsKey(index)) return;
    if (mounted) setState(() => _loading.add(index));
    try {
      final imageKey = widget.images[index];
      Uint8List? data;
      if (imageKey.startsWith("file://")) {
        try {
          data = await File(imageKey.substring(7)).readAsBytes();
        } catch (_) {}
      } else {
        await for (final event in ImageDownloader.loadComicImage(
          imageKey,
          widget.sourceKey,
          widget.cid,
          widget.eid,
        )) {
          if (event.imageBytes != null) {
            data = event.imageBytes;
            break;
          }
        }
      }
      if (!mounted) return;
      if (data != null) {
        _loadedImages[index] = data;
        // Tapping a page to load it usually means the user wants it, so select it.
        if (autoSelect && widget.allowSelectAll) _selected.add(index);
      } else if (!silent) {
        showToast(message: "Failed to load image".tl, context: context);
      }
    } catch (e, s) {
      Log.error("Load reader image", e, s);
      if (mounted && !silent) {
        showToast(message: "Failed to load image".tl, context: context);
      }
    } finally {
      if (mounted) setState(() => _loading.remove(index));
    }
  }

  Future<void> _selectImage(int index) async {
    Uint8List? data = _loadedImages[index];
    if (data == null && _cachedLoaded.contains(index)) {
      data = await _loadImage(index);
    }
    if (data == null) {
      await _loadOnDemand(index, autoSelect: false);
      data = _loadedImages[index];
    }
    if (!mounted) return;
    if (data != null) {
      Navigator.of(context).pop(_ImagePickerResult(index: index, data: data));
    } else {
      showToast(message: "Failed to load image".tl, context: context);
    }
  }

  /// Load each selected page and share them as multiple temp files.
  /// Memory-safe: only one page's bytes are held in memory at a time.
  Future<void> _shareSelected() async {
    final indices = _selected.toList();
    if (indices.isEmpty) {
      showToast(message: "Select at least one page".tl, context: context);
      return;
    }
    setState(() => _isLoadingFull = true);
    try {
      final paths = <String>[];
      final mimes = <String>[];
      for (final i in indices) {
        // Prefer an already-in-memory image; fall back to cache, then a single
        // on-demand download — only for the pages the user actually selected.
        Uint8List? data = _loadedImages[i];
        data ??= await _loadImage(i);
        if (data == null) {
          await _loadOnDemand(i, autoSelect: false);
          data = _loadedImages[i];
        }
        if (data == null) continue;
        // 带上图片地址兜底：部分格式（AVIF/HEIC 等）头部识别不出时会退到
        // URL 扩展名，避免生成「1670_P1.」这种没有后缀、接收方当文件处理的名字。
        final hint = i < widget.images.length ? widget.images[i] : null;
        final type = detectFileType(data, nameHint: hint);
        final name = "${safeShareFileName(widget.cid)}_P${i + 1}${type.ext}";
        final file = File(FilePath.join(App.cachePath, name));
        await file.writeAsBytes(data);
        paths.add(file.path);
        mimes.add(type.mime);
        // 写完就丢：_loadedImages 里的字节不会再被这个页面用到，而全选分享
        // 一个几十页的章节时，几十份原图字节 + ImageCache 里的解码位图足够
        // 把中低端机直接 OOM。注释里「同一时间只保留一页」的承诺靠这句兑现。
        _loadedImages.remove(i);
      }
      if (!mounted) return;
      if (paths.isEmpty) {
        showToast(message: "No images available".tl, context: context);
        return;
      }
      Navigator.of(context).pop(_ImagePickerResult(paths: paths, mimes: mimes));
    } catch (e) {
      if (mounted) {
        showToast(message: "Failed to load images".tl, context: context);
      }
    } finally {
      if (mounted) setState(() => _isLoadingFull = false);
    }
  }

  /// Multi-select: set the single selected image as comic cover.
  Future<void> _setCoverSelected() async {
    if (_selected.length != 1) return;
    final index = _selected.first;
    Uint8List? data = _loadedImages[index];
    if (data == null && _cachedLoaded.contains(index)) {
      data = await _loadImage(index);
    }
    if (data == null) {
      await _loadOnDemand(index, autoSelect: false);
      data = _loadedImages[index];
    }
    // mounted 与 data 必须分开判：原来合成一句，页面已经销毁时也会拿失效的
    // context 去 showToast（showToast 内部要 findAncestorStateOfType），debug
    // 断言、release 静默丢失。
    if (!mounted) return;
    if (data == null) {
      showToast(message: "Failed to load image".tl, context: context);
      return;
    }
    try {
      final success = await CustomCoverManager.setCustomCover(
        widget.sourceKey,
        widget.cid,
        null,
        data: data,
      );
      if (!mounted) return;
      if (success) {
        showToast(
          message: "Cover updated successfully".tl,
          context: context,
          seconds: 1,
        );
      } else {
        showToast(
          message: "Failed to update cover".tl,
          context: context,
          seconds: 1,
        );
      }
    } catch (e) {
      if (mounted) {
        showToast(
          message: "Failed to update cover".tl,
          context: context,
          seconds: 1,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final baseDark = ThemeData.dark(useMaterial3: true);
    final pickerTheme = baseDark.copyWith(
      scaffoldBackgroundColor: kcReaderHudBg,
      colorScheme: baseDark.colorScheme.copyWith(
        primary: kcIsAmoled() ? kcDarkForeground : kcBrandColorOnDark,
        surface: kcReaderHudBg,
        surfaceContainerLow: Colors.white.withValues(alpha: 0.08),
        surfaceContainer: Colors.white.withValues(alpha: 0.10),
        surfaceContainerHigh: kcReaderHudBg,
        surfaceContainerHighest: Colors.white.withValues(alpha: 0.14),
        onSurface: Colors.white,
        onSurfaceVariant: Colors.white.withValues(alpha: 0.72),
      ),
    );
    return Theme(
      data: pickerTheme,
      child: Scaffold(
        backgroundColor: kcReaderHudBg,
        appBar: AppBar(
          backgroundColor: kcReaderHudBg,
          foregroundColor: Colors.white,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: Tooltip(
            message: "Back".tl,
            child: IconButton(
              icon: const KcIcon(
                Symbols.arrow_back_rounded,
                size: kcBackIconSize,
                color: Colors.white,
              ),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          title: Text(
            widget.title,
            style: const TextStyle(
              fontSize: kcAppbarTitle,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          actions: [
            if (widget.allowSelectAll) ...[
              if (_selected.isNotEmpty)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.only(right: kcSpaceXs),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: kcSpaceSm,
                        vertical: kcSpaceXs,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(kcPillRadius),
                      ),
                      child: Text(
                        "@count/@total".tlParams({
                          "count": _selected.length,
                          "total": widget.images.length,
                        }),
                        style: const TextStyle(
                          fontSize: kcCaption,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
        body: Stack(
          children: [
            GridView.builder(
              controller: _scrollController,
              padding: EdgeInsets.fromLTRB(
                kcSpaceSm,
                kcSpaceSm,
                kcSpaceSm,
                // 给底部悬浮工具条留出可滚过的空间，最后一行不会被盖住。
                kcSpaceSm +
                    kcMinTapTarget +
                    kcSpaceLg +
                    MediaQuery.of(context).padding.bottom,
              ),
              addAutomaticKeepAlives: false,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: _gridMaxCrossAxisExtent,
                crossAxisSpacing: _gridSpacing,
                mainAxisSpacing: _gridSpacing,
                childAspectRatio: _gridAspectRatio,
              ),
              itemCount: widget.images.length,
              itemBuilder: (context, index) {
                return _buildCell(index);
              },
            ),
            if (_isLoadingFull)
              Container(
                color: Colors.black54,
                child: const Center(
                  child: KcChibiCrawlLoading(
                    charWidth: 110,
                    color: Colors.white,
                  ),
                ),
              ),
            if (widget.allowSelectAll)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  minimum: const EdgeInsets.only(bottom: kcSpaceLg),
                  child: _buildFloatingActions(),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Build a single grid cell. Shows the image if it's already in memory
  /// (cache preload or on-demand download); otherwise a lightweight placeholder.
  /// Tapping a placeholder fetches JUST that page — never the whole chapter.
  Widget _buildCell(int index) {
    final onDemand = _loadedImages[index];
    if (onDemand != null) {
      return _cellContent(index, onDemand, true);
    }
    return FutureBuilder<Uint8List?>(
      future: _loadImage(index),
      builder: (context, snapshot) {
        final data = snapshot.hasData ? snapshot.data : null;
        if (data != null && !_cachedLoaded.contains(index)) {
          _cachedLoaded.add(index);
        } else if (snapshot.connectionState == ConnectionState.done &&
            data == null) {
          // 仅对当前滚动可见且未命中的格子自动限流拉取缩略图，避免满屏灰方块。
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _enqueueAutoLoad(index);
          });
        }
        return _cellContent(index, data, data != null);
      },
    );
  }

  Widget _cellContent(int index, Uint8List? data, bool shown) {
    final selected = _selected.contains(index);
    final loading = _loading.contains(index);
    final content = shown && data != null
        ? _imageTile(index, data, selected)
        : _placeholderTile(index, selected, loading);
    // 每个格子独立重绘边界：勾选/滚动时只重绘变化的格子，避免整片网格重绘。
    return RepaintBoundary(
      child: GestureDetector(
        onTap: () {
          if (shown) {
            if (widget.allowSelectAll) {
              setState(() {
                _selected.contains(index)
                    ? _selected.remove(index)
                    : _selected.add(index);
              });
            } else {
              _selectImage(index);
            }
          } else {
            _loadOnDemand(index);
          }
        },
        child: content,
      ),
    );
  }

  int _selectionOrder(int index) {
    if (!_selected.contains(index)) return 0;
    int pos = 1;
    for (final i in _selected) {
      if (i == index) return pos;
      pos++;
    }
    return 0;
  }

  Widget _imageTile(int index, Uint8List data, bool selected) {
    final order = _selectionOrder(index);
    return AnimatedScale(
      scale: selected ? 0.94 : 1.0,
      duration: kcReduceMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(
            decoration: BoxDecoration(
              border: Border.all(
                color: Colors.white.withValues(alpha: selected ? 0.28 : 0.10),
                width: kcHairline,
              ),
              borderRadius: BorderRadius.circular(kcCardRadius),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(kcCardRadius - 1),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(
                    data,
                    fit: BoxFit.cover,
                    cacheWidth: _thumbDecodeWidth(context),
                    filterQuality: FilterQuality.medium,
                    gaplessPlayback: true,
                  ),
                  if (selected)
                    ColoredBox(color: Colors.black.withValues(alpha: 0.14)),
                ],
              ),
            ),
          ),
          _pageNumberBadge(index + 1),
          if (index == widget.currentPage) _currentBadge(),
          if (selected)
            _selectedOrderBadge(order)
          else if (widget.allowSelectAll)
            _unselectedRing(),
        ],
      ),
    );
  }

  /// 缩略图解码宽度（物理像素）= 格子宽 × 设备像素比，夹在 160~540px。
  /// 格子宽按 [_gridMetrics] 算，不能写死 /3：平板上会按 3 列估大 2 倍多，
  /// 白白解码一堆用不上的像素。
  int _thumbDecodeWidth(BuildContext context) {
    final mq = MediaQuery.of(context);
    final (_, cellWidth) = _gridMetrics(mq.size.width);
    return (cellWidth * mq.devicePixelRatio).round().clamp(160, 540);
  }

  Widget _placeholderTile(int index, bool selected, bool loading) {
    final order = _selectionOrder(index);
    return AnimatedScale(
      scale: selected ? 0.94 : 1.0,
      duration: kcReduceMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: selected ? 0.10 : 0.06),
              border: Border.all(
                color: Colors.white.withValues(alpha: selected ? 0.28 : 0.10),
                width: kcHairline,
              ),
              borderRadius: BorderRadius.circular(kcCardRadius),
            ),
            child: Center(
              child: loading
                  ? const KcInlineSpinner(size: 16, color: Colors.white)
                  : Text(
                      "${index + 1}",
                      style: TextStyle(
                        fontSize: kcSubtitle,
                        color: Colors.white.withValues(alpha: 0.50),
                      ),
                    ),
            ),
          ),
          if (index == widget.currentPage) _currentBadge(),
          if (selected)
            _selectedOrderBadge(order)
          else if (widget.allowSelectAll)
            _unselectedRing(),
        ],
      ),
    );
  }

  Widget _unselectedRing() => Positioned(
    top: 6,
    right: 6,
    child: Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.black.withValues(alpha: 0.32),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.65),
          width: 1.5,
        ),
      ),
    ),
  );

  Widget _pageNumberBadge(int page) => Positioned(
    bottom: 6,
    left: 6,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(kcRadius6),
      ),
      child: Text(
        "$page",
        style: const TextStyle(color: Colors.white, fontSize: kcFont11),
      ),
    ),
  );

  Widget _currentBadge() => Positioned(
    top: 6,
    left: 6,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: kcAccentColor(context),
        borderRadius: BorderRadius.circular(kcRadius6),
      ),
      child: Text(
        "Current".tl,
        style: const TextStyle(
          color: kcOnAccentColor,
          fontSize: kcFont11,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );

  Widget _selectedOrderBadge(int order) => Positioned(
    top: 6,
    right: 6,
    child: Container(
      constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
      padding: const EdgeInsets.symmetric(horizontal: kcSpaceXs),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: kcIsAmoled() ? Colors.white : kcAccentColor(context),
        borderRadius: BorderRadius.circular(kcPillRadius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 4,
          ),
        ],
      ),
      child: Text(
        "$order",
        style: TextStyle(
          fontSize: kcCaption,
          fontWeight: FontWeight.w700,
          color: kcIsAmoled() ? Colors.black : kcOnAccentColor,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ),
  );

  /// 底部悬浮操作面板（与历史 / 收藏页的多选贴底工具条同一套语言）。
  ///
  /// 为什么不直接用 [KcDockedToolbar]：它内部是 `MainAxisSize.min` 的窄胶囊，
  /// 只放一个「分享」按钮时会缩成一小块浮在格子中间，看起来像格子自带的标签，
  /// 不像操作栏。这里沿用同一套视觉（胶囊圆角 + 发丝描边 + 投影 + 悬浮定位），
  /// 但内容区按整宽排布，两个动作并列时才是完整的工具条。
  Widget _buildFloatingActions() {
    final count = _selected.length;
    final canShare = count > 0;
    // 工具条跟随 App 明暗：深色 = 暗炭玻璃 + 白前景，浅色 = 白玻璃 + App 前景。
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final barFg = isDark ? Colors.white : Theme.of(context).colorScheme.onSurface;

    Widget actionButton({
      required VoidCallback? onPressed,
      required Widget child,
      bool primary = false,
      bool enabled = true,
    }) {
      final bg = primary
          ? (enabled
                ? kcAccentColor(context)
                : barFg.withValues(alpha: 0.10))
          : barFg.withValues(alpha: 0.12);
      final fg = primary
          ? (enabled
                ? kcOnAccentColor
                : barFg.withValues(alpha: 0.42))
          : barFg.withValues(alpha: 0.92);
      return Material(
        color: bg,
        borderRadius: BorderRadius.circular(kcPillRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onPressed : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kcMinTapTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: kcSpaceLg),
              child: DefaultTextStyle.merge(
                style: TextStyle(
                  fontSize: kcBody,
                  fontWeight: primary ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                ),
                child: IconTheme.merge(
                  data: IconThemeData(color: fg, size: 18),
                  // 必须 heightFactor: 1 —— 裸 Center 会吃掉宽松约束的 maxHeight，
                  // 面板会被撑成满屏（旧版「一片纯色 + 分享 (0)」的根因）。
                  child: Center(heightFactor: 1, child: child),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget quickChip({
      required String label,
      required VoidCallback onTap,
      bool active = false,
    }) {
      return Material(
        color: active
            ? barFg.withValues(alpha: 0.20)
            : barFg.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(kcPillRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kcMinTapTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: kcSpaceMd),
              child: Center(
                heightFactor: 1,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: kcCaption,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: barFg.withValues(alpha: active ? 1.0 : 0.88),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kcSpaceMd),
      child: Material(
        color: isDark ? kcReaderHudBg : Colors.white,
        elevation: 8,
        shadowColor: Colors.black.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(kcPillRadius),
        clipBehavior: Clip.antiAlias,
        child: Container(
          padding: const EdgeInsets.all(kcSpaceSm),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(kcPillRadius),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.14)
                  : Colors.black.withValues(alpha: 0.08),
              width: kcHairline,
            ),
          ),
          child: Row(
            children: [
              // 单手拇指区快捷选区：当前页 / 全选或清除，全部收在底部分享这一排
              quickChip(
                label: "Current".tl,
                active:
                    count == 1 && _selected.contains(widget.currentPage),
                onTap: () => setState(() {
                  _selected
                    ..clear()
                    ..add(widget.currentPage);
                }),
              ),
              const SizedBox(width: kcSpace6),
              quickChip(
                label: count == widget.images.length
                    ? "Clear".tl
                    : "Select All".tl,
                onTap: () => setState(() {
                  if (count == widget.images.length) {
                    _selected.clear();
                  } else {
                    _selected
                      ..clear()
                      ..addAll(List.generate(widget.images.length, (i) => i));
                  }
                }),
              ),
              if (count == 1) ...[
                const SizedBox(width: kcSpace6),
                quickChip(
                  label: "Cover".tl,
                  onTap: _setCoverSelected,
                ),
              ],
              const SizedBox(width: kcSpaceSm),
              Expanded(
                child: actionButton(
                  primary: true,
                  enabled: canShare,
                  onPressed: _shareSelected,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      KcIcon(
                        Symbols.share_rounded,
                        size: 18,
                        color: canShare
                            ? kcOnAccentColor
                            : barFg.withValues(alpha: 0.42),
                      ),
                      const SizedBox(width: kcSpace6),
                      Flexible(
                        child: Text(
                          "Share (@count)".tlParams({"count": count}),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
