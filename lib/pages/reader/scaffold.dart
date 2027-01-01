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
    // 监听全局设置变化，确保外部（设置页/历史页）切换无痕模式或色彩滤镜时
    // 顶栏图标与画布状态双向实时刷新。
    listen(appdata.settings, () {
      if (mounted) setState(() {});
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

  ColorFilter? _resolveColorFilter(String mode) {
    return switch (mode) {
      'warm' => const ColorFilter.matrix(<double>[
          1.0, 0.0, 0.0, 0.0, 0.0,
          0.0, 0.92, 0.0, 0.0, 0.0,
          0.0, 0.0, 0.78, 0.0, 0.0,
          0.0, 0.0, 0.0, 1.0, 0.0,
        ]),
      'grayscale' => const ColorFilter.matrix(<double>[
          0.2126, 0.7152, 0.0722, 0.0, 0.0,
          0.2126, 0.7152, 0.0722, 0.0, 0.0,
          0.2126, 0.7152, 0.0722, 0.0, 0.0,
          0.0, 0.0, 0.0, 1.0, 0.0,
        ]),
      'invert' => const ColorFilter.matrix(<double>[
          -1.0, 0.0, 0.0, 0.0, 255.0,
          0.0, -1.0, 0.0, 0.0, 255.0,
          0.0, 0.0, -1.0, 0.0, 255.0,
          0.0, 0.0, 0.0, 1.0, 0.0,
        ]),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final isOnChapterCommentsPage = context.reader.isOnChapterCommentsPage;
    final filterMode =
        (context.reader.readerSetting('readerColorFilter') as String?) ??
        'none';
    final colorFilter = _resolveColorFilter(filterMode);
    final nightDim =
        ((context.reader.readerSetting('readerNightDim') as num?)?.toInt() ?? 0)
            .clamp(0, 70);
    Widget readerCanvas = AbsorbPointer(
      absorbing: context.reader.isPageAnimating,
      child: widget.child,
    );
    if (colorFilter != null) {
      readerCanvas = ColorFiltered(
        colorFilter: colorFilter,
        child: readerCanvas,
      );
    }
    return Stack(
      children: [
        Positioned.fill(child: readerCanvas),
        // 夜间额外压暗遮罩仅盖在漫画画布之上、上下工具栏之下，保证工具栏始终清晰可调回。
        if (nightDim > 0)
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: nightDim / 100.0),
              ),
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
        onPrimary: kcOnAccent(context),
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
                    if (appdata.settings['incognitoMode'] == true)
                      Tooltip(
                        message: "Incognito on".tl,
                        child: IconButton(
                          icon: KcIcon(
                            Symbols.visibility_off_rounded,
                            size: 20,
                            color: kcBrandAdaptive(barCtx),
                          ),
                          onPressed: () {
                            appdata.settings['incognitoMode'] = false;
                            appdata.saveData();
                            setState(() {});
                            context.showMessage(message: "Incognito off".tl);
                          },
                        ),
                      ),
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
      if (context.reader.imagesPerPage >= 2)
        Tooltip(
          message: "Offset +1".tl,
          child: IconButton(
            icon: KcIcon(
              Symbols.view_column_rounded,
              size: 22,
              color: context.reader.isDualPageOffset
                  ? kcBrandAdaptive(context)
                  : null,
            ),
            onPressed: () {
              context.reader.toggleDualPageOffset();
              context.showMessage(
                message: context.reader.isDualPageOffset
                    ? "Page offset enabled".tl
                    : "Page offset disabled".tl,
              );
            },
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
      if (context.reader.imagesPerPage >= 2)
        _buildLabeledHudButton(
          icon: Symbols.view_column_rounded,
          label: "Offset +1".tl,
          active: context.reader.isDualPageOffset,
          onTap: () {
            context.reader.toggleDualPageOffset();
            context.showMessage(
              message: context.reader.isDualPageOffset
                  ? "Page offset enabled".tl
                  : "Page offset disabled".tl,
            );
          },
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
          // 用 alphaBlend 预混合为不透明深灰：原先用 Colors.white.withValues(alpha: 0.14)，
          // 下游控件（如 _KcValuePill）一旦再调 `.withValues(alpha: 0.75)` 会把透明度覆盖成
          // 75% 亮白，导致暗色弹窗里滑块数字白字配白底发白看不清。
          surfaceContainerLow: Color.alphaBlend(
            Colors.white.withValues(alpha: 0.08),
            kcReaderHudBg,
          ),
          surfaceContainer: kcReaderHudBg,
          surfaceContainerHigh: kcReaderHudBg,
          surfaceContainerHighest: Color.alphaBlend(
            Colors.white.withValues(alpha: 0.14),
            kcReaderHudBg,
          ),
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
}
