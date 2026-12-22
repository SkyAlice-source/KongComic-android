part of 'reader.dart';

/// 只放开「换章那一侧」边界的滚动物理。
///
/// 换章逻辑本来就写在 [onScroll] 里（`offset > max + 160` 就算拖够），但它一直
/// 挂在 [ClampingScrollPhysics] 上 —— Clamping 会把 `pixels` 死死夹在
/// [minScrollExtent, maxScrollExtent] 之间，越界量恒为 0，那个判断从来没成立
/// 过，于是「滑到底继续拖换章」是死功能，用户只能抬手去点胶囊。
///
/// 这里继承 Clamping 并在目标侧放开最多 [_kMaxChapterOverscroll]：既让越界量
/// 能越过阈值，又白嫖 Clamping 的越界回弹（没拖够就松手会自己弹回边界）。
class _ChapterEdgeScrollPhysics extends ClampingScrollPhysics {
  const _ChapterEdgeScrollPhysics({
    super.parent,
    this.overscrollAtStart = false,
    this.overscrollAtEnd = false,
  });

  /// 是否放开列表开头（= 上一话）一侧。
  final bool overscrollAtStart;

  /// 是否放开列表末尾（= 下一话）一侧。
  final bool overscrollAtEnd;

  @override
  _ChapterEdgeScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return _ChapterEdgeScrollPhysics(
      parent: buildParent(ancestor),
      overscrollAtStart: overscrollAtStart,
      overscrollAtEnd: overscrollAtEnd,
    );
  }

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    // 返回 0.0 即「不限制」（BouncingScrollPhysics 用的就是这个语义），
    // 只有越过上限才夹住 —— 注意返回值是「从 value 里减掉的部分」。
    if (overscrollAtEnd && value > position.maxScrollExtent) {
      final limit = position.maxScrollExtent + _kMaxChapterOverscroll;
      return value > limit ? value - limit : 0.0;
    }
    if (overscrollAtStart && value < position.minScrollExtent) {
      final limit = position.minScrollExtent - _kMaxChapterOverscroll;
      return value < limit ? value - limit : 0.0;
    }
    return super.applyBoundaryConditions(position, value);
  }
}

/// 已预取到的「某一话图片列表」，key 见 [_chapterPreloadKey]。
///
/// 切章时 [load] 优先消费它，省掉一次网络往返 —— 这是「滑到底松手后图片
/// 已经在屏幕上」的关键。上限 4 条，避免连续翻章时无限占用内存。
final Map<String, List<String>> _preloadedChapterPages = {};

/// 正在预取的 key，避免同一话被并发拉取多次。
final Set<String> _preloadingChapters = {};

/// 在途的预下载订阅。ImageDownloader 的流必须有人一直监听才会跑到 done，
/// 但页面卸载后不该让网络请求与写缓存继续跑，退出阅读器时统一取消。
final Set<StreamSubscription<dynamic>> _preloadImageSubscriptions = {};

/// 退出阅读器时清掉跨话预取缓存：这几张表是文件顶层全局，不清理的话
/// 下一个阅读会话可能拿到上一本漫画残留的图片列表，且 URL 一直占内存。
/// 由 [_ReaderState.dispose] 调用。
void clearChapterPreloadCache() {
  _preloadedChapterPages.clear();
  _preloadingChapters.clear();
  for (final sub in _preloadImageSubscriptions) {
    sub.cancel();
  }
  _preloadImageSubscriptions.clear();
}

String _chapterPreloadKey(ComicType type, Object cid, int chapter) =>
    '${type.comicSource?.key ?? type.value.toString()}|$cid|$chapter';

/// 取走预取结果（一次性，取到即删除）。
List<String>? _takePreloadedChapter(ComicType type, Object cid, int chapter) {
  final pages = _preloadedChapterPages.remove(
    _chapterPreloadKey(type, cid, chapter),
  );
  if (pages == null || pages.isEmpty) return null;
  return pages;
}

class _ContinuousMode extends StatefulWidget {
  const _ContinuousMode({super.key});

  @override
  State<_ContinuousMode> createState() => _ContinuousModeState();
}

class _ContinuousModeState extends State<_ContinuousMode>
    with AutoListenMixin
    implements _ImageViewController {
  late _ReaderState reader;

  var itemScrollController = ItemScrollController();
  var itemPositionsListener = ItemPositionsListener.create();
  var photoViewController = PhotoViewController();
  ScrollController? _scrollController;

  ScrollController get scrollController {
    if (_scrollController == null) {
      throw StateError('scrollController accessed before callback');
    }
    return _scrollController!;
  }

  var isCTRLPressed = false;
  var _isMouseScrolling = false;
  var fingers = 0;
  bool disableScroll = false;

  late List<bool> cached;
  bool? _lastAutoCropEnabled;

  Timer? _autoScrollTimer;
  bool _autoScrolling = false;
  bool get autoScrolling => _autoScrolling;

  /// 兼容 num / 字符串并夹到 [1,16]：设置值可能来自 jsonDecode 的 double、
  /// WebDAV 同步带来的字符串或越界数字，直接 `as int` 会在首次翻页时抛类型
  /// 错误，负数还会让 [cache] 的循环空转、超大值会一次触发上百次解码。
  int get preCacheCount {
    var v = reader.readerSetting("preloadImageCount");
    var n = v is num ? v.toInt() : int.tryParse(v?.toString() ?? '') ?? 4;
    return n.clamp(1, 16);
  }

  /// Reader-wide image zoom factor (1.0 - 2.0) from the "display scale" setting.
  double get _imageDisplayScaleFactor {
    final scale =
        (reader.readerSetting('imageDisplayScale') as num?)?.toInt() ?? 100;
    return scale.clamp(100, 200) / 100.0;
  }

  /// 未手动缩放时的 scale —— 就是 PhotoView 的 initialScale。
  ///
  /// 「显示比例」设置会把初始 scale 抬到 1.2 / 1.5 / 2.0。判断「是否处于静止态 /
  /// 用户是否放大过」必须跟这个基准比，写死 1.0 的话比例一改就永远判成「已放大」：
  /// 滑到章末不触发换章、单指滚动被当成图片平移接管，条漫等于只能双指拖。
  double get _restScale => _imageDisplayScaleFactor;

  bool _isRestScale(double? scale) =>
      ((scale ?? _restScale) - _restScale).abs() < 0.05;

  /// 条漫（上下连续）模式左右各留白占屏宽的比例，0 表示不留白。
  ///
  /// 宽屏设备/平板上条漫铺满全屏时单行过长且两侧贴边，阅读体验差。
  /// 与 `limitImageWidth`（固定 0.7 比例限宽的开关）互补：这里是可调百分比，
  /// 直接作为图片容器的左右 padding。
  double get _webtoonSidePaddingRatio {
    final v =
        (reader.readerSetting('webtoonSidePadding') as num?)?.toDouble() ?? 0;
    return v.clamp(0, 30) / 100.0;
  }

  /// 左右各留白的实际宽度（px）。仅上下连续（条漫）模式生效，
  /// 左右连续模式加左右留白没有意义。
  double _webtoonSidePadding(BuildContext context) {
    if (reader.mode != ReaderMode.continuousTopToBottom) return 0;
    final ratio = _webtoonSidePaddingRatio;
    if (ratio <= 0) return 0;
    return MediaQuery.of(context).size.width * ratio;
  }

  /// Whether the user was scrolling the page.
  /// The gesture detector has a delay to detect tap event.
  /// To handle the tap event, we need to know if the user was scrolling before the delay.
  bool delayedIsScrolling = false;

  var imageStates = <State<ComicImage>>{};

  void delayedSetIsScrolling(bool value) {
    Future.delayed(
      AppAnimations.duration(const Duration(milliseconds: 300)),
      () => delayedIsScrolling = value,
    );
  }

  bool prepareToPrevChapter = false;
  bool prepareToNextChapter = false;
  bool jumpToNextChapter = false;
  bool jumpToPrevChapter = false;

  /// 上下连续模式的滚动物理：只在「能换章」的那一侧放开越界。
  ///
  /// 其他模式/方向保持原生 Clamping 行为不变 —— 左右连续与画廊模式没有越界
  /// 拖拽换章的手势，放开边界只会白送一个回弹动画。
  ScrollPhysics get _chapterPhysics {
    if (reader.mode != ReaderMode.continuousTopToBottom) {
      return const ClampingScrollPhysics();
    }
    return _ChapterEdgeScrollPhysics(
      overscrollAtStart: !reader.isFirstChapterOfGroup,
      overscrollAtEnd: !reader.isLastChapterOfGroup,
    );
  }

  bool isZoomedIn = false;
  bool isLongPressing = false;

  @override
  void initState() {
    reader = context.reader;
    reader._imageViewController = this;
    listen(itemPositionsListener.itemPositions, onPositionChanged);
    cached = List.filled(reader.maxPage + 2, false);
    Future.delayed(const Duration(milliseconds: 100), () {
      if (mounted) cacheImages(reader.page);
    });
    super.initState();
  }

  @override
  void dispose() {
    _autoScrollTimer?.cancel();
    photoViewController.dispose();
    imageStates.clear();
    // 同 _GalleryModeState.dispose：别把已销毁的控制器留给 Reader 继续用。
    if (identical(reader._imageViewController, this)) {
      reader._imageViewController = null;
    }
    super.dispose();
  }

  void toggleAutoScroll() {
    if (_autoScrolling) {
      _autoScrollTimer?.cancel();
      _autoScrolling = false;
    } else {
      _startAutoScroll();
    }
  }

  void _startAutoScroll() {
    var speed = reader.readerSetting('autoScrollSpeed') ?? 5;
    var pixelsPerTick = speed <= 10 ? speed * 0.5 : (speed - 10) * 2.0 + 5;
    if (speed <= 0) return;
    _autoScrolling = true;
    _autoScrollTimer?.cancel();
    _autoScrollTimer = Timer.periodic(
      Duration(milliseconds: (1000 / speed).round()),
      (_) {
        if (!mounted || !_autoScrolling) {
          _autoScrollTimer?.cancel();
          return;
        }
        try {
          var newOffset = scrollController.offset + pixelsPerTick;
          scrollController.jumpTo(newOffset);
        } catch (e) {
          // 列表尚未挂载或正处于切换中时忽略单帧自动滚动。
          debugPrint('Auto-scroll tick skipped: $e');
        }
      },
    );
  }

  void onPositionChanged() {
    if (itemPositionsListener.itemPositions.value.isEmpty) {
      return;
    }
    var positions = itemPositionsListener.itemPositions.value;
    // Find the item closest to viewport center
    var page = positions.first.index;
    var bestDist = double.infinity;
    for (var pos in positions) {
      var center = (pos.itemLeadingEdge + pos.itemTrailingEdge) / 2;
      var dist = (center - 0.5).abs();
      if (dist < bestDist) {
        bestDist = dist;
        page = pos.index;
      }
    }
    page = page.clamp(1, reader.maxPage);
    if (page != reader.page) {
      reader.setPage(page);
      context.readerScaffold.update();
    }
    cacheImages(page);
    maybePreloadNextChapter(page);
  }

  /// 读到本话倒数两页时，顺手把下一话的图片列表取回来。
  ///
  /// 切章时 [load] 直接消费它，于是「滑到底松手」之后没有 loading 空档。
  /// 只在上下连续模式做：那是唯一有越界拖拽换章手势的模式。
  void maybePreloadNextChapter(int page) {
    if (reader.mode != ReaderMode.continuousTopToBottom) return;
    if (page < reader.maxPage - 1) return;
    if (reader.isLastChapterOfGroup) return;
    final next = reader.chapter + 1;
    if (next > reader.maxChapter) return;
    final key = _chapterPreloadKey(reader.type, reader.cid, next);
    if (_preloadedChapterPages.containsKey(key)) return;
    if (!_preloadingChapters.add(key)) return;
    unawaited(_preloadChapter(next, key));
  }

  Future<void> _preloadChapter(int chapter, String key) async {
    try {
      // 仅在非计费网络（WiFi / 有线）下预取下一话的「图片列表」，
      // 避免移动数据下偷跑流量。「自动 Webtoon 识别」等仍是手动模式或后续项，
      // 这里只堵住最明显的浪费点。判断失败则保守跳过，交给切章时正常流程。
      final connectivity = Connectivity();
      final result = await connectivity.checkConnectivity();
      final onUnmetered = result.any(
        (r) => r == ConnectivityResult.wifi || r == ConnectivityResult.ethernet,
      );
      if (!onUnmetered) return;
      final chapters = reader.widget.chapters;
      final List<String> pages;
      if (reader.type == ComicType.local ||
          LocalManager().isDownloaded(
            reader.cid,
            reader.type,
            chapter,
            chapters,
          )) {
        pages = await LocalManager().getImages(
          reader.cid,
          reader.type,
          chapter,
        );
      } else {
        final loadPages = reader.type.comicSource?.loadComicPages;
        if (loadPages == null) return;
        final eid = chapters?.ids.elementAtOrNull(chapter - 1);
        final res = await loadPages(reader.widget.cid, eid);
        if (res.error) return;
        pages = res.data;
      }
      if (pages.isEmpty) return;
      // 异步期间用户可能已经退出或手动切章：迟到的结果不要再写进全局表，
      // 否则永远没人消费，白占一个 LRU 槽位。
      if (!mounted || reader.chapter >= chapter) return;
      _preloadedChapterPages[key] = pages;
      // 上限 4 条，避免连续翻章时无限攒着。
      while (_preloadedChapterPages.length > 4) {
        _preloadedChapterPages.remove(_preloadedChapterPages.keys.first);
      }
    } catch (e, s) {
      // 预取是尽力而为：失败就交给切章时的正常加载，但要留日志，
      // 否则网络/文件错误完全不可观测。
      Log.error("Preload chapter", e, s);
    } finally {
      _preloadingChapters.remove(key);
    }
  }

  double? _futurePosition;

  void smoothTo(double offset) {
    if (HardwareKeyboard.instance.isShiftPressed) {
      return;
    }
    var currentLocation = scrollController.position.pixels;
    var old = _futurePosition;
    _futurePosition ??= currentLocation;
    double k = (_futurePosition! - currentLocation).abs() / 1600 + 1;
    final customSpeed = appdata.settings.getReaderSetting(
      context.reader.cid,
      context.reader.type.sourceKey,
      "readerScrollSpeed",
    );
    if (customSpeed is num) {
      k *= customSpeed;
    }
    _futurePosition = _futurePosition! + offset * k;
    var beforeOffset = (_futurePosition! - currentLocation).abs();
    _futurePosition = _futurePosition!.clamp(
      scrollController.position.minScrollExtent,
      scrollController.position.maxScrollExtent,
    );
    var afterOffset = (_futurePosition! - currentLocation).abs();
    if (_futurePosition == old) return;
    var target = _futurePosition!;
    var duration = const Duration(milliseconds: 160);
    if (afterOffset < beforeOffset) {
      duration = duration * (afterOffset / beforeOffset);
      if (duration < Duration(milliseconds: 10)) {
        duration = Duration(milliseconds: 10);
      }
    }
    scrollController
        .animateTo(_futurePosition!, duration: duration, curve: Curves.linear)
        .then((_) {
          if (!mounted || !scrollController.hasClients) return;
          var current = scrollController.position.pixels;
          if (current == target && current == _futurePosition) {
            _futurePosition = null;
          }
        });
  }

  void onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      if (!_isMouseScrolling) {
        setState(() {
          _isMouseScrolling = true;
        });
      }
      if (isCTRLPressed) {
        return;
      }
      smoothTo(event.scrollDelta.dy);
    }
  }

  void cacheImages(int current) {
    for (int i = current + 1; i <= current + preCacheCount; i++) {
      // cached 是定长数组，maxPage 若在 State 存活期间变大也不能越界。
      if (i > reader.maxPage || i >= cached.length || cached[i]) continue;
      // 本地漫画没有下载器可用：走 ImageProvider 预解码，而不是让
      // _preDownloadImage 对 file:// 直接 return（旧实现让连续模式下
      // 本地漫画完全没有预加载，与画廊模式行为不一致）。
      final key = reader.images?.elementAtOrNull(i - 1);
      if (key != null && key.startsWith('file://')) {
        _precacheImage(i, context);
      } else {
        _preDownloadImage(i, context);
      }
      cached[i] = true;
    }
  }

  void onScroll() {
    if (prepareToPrevChapter) {
      jumpToNextChapter = false;
      jumpToPrevChapter =
          scrollController.offset <
          scrollController.position.minScrollExtent - _kChangeChapterOffset;
    } else if (prepareToNextChapter) {
      jumpToNextChapter =
          scrollController.offset >
          scrollController.position.maxScrollExtent + _kChangeChapterOffset;
      jumpToPrevChapter = false;
    }
  }

  bool onScaleUpdate([double? scale]) {
    if (prepareToNextChapter || prepareToPrevChapter) {
      setState(() {
        prepareToPrevChapter = false;
        prepareToNextChapter = false;
      });
    }
    var isZoomedIn = !_isRestScale(scale ?? photoViewController.scale);
    if (isZoomedIn != this.isZoomedIn) {
      setState(() {
        this.isZoomedIn = isZoomedIn;
      });
    }
    return false;
  }

  /// 章节胶囊所在的过渡区。
  ///
  /// 上一帧渲染的章节号，用来检测「切章」。
  ///
  /// 连续模式复用同一个 [ScrollablePositionedList]（key 只带阅读模式），
  /// 滚动偏移会跨章节保留，`initialScrollIndex` 只在建列表时生效一次。
  int? _lastRenderedChapter;

  @override
  Widget build(BuildContext context) {
    final autoCropEnabled = reader.readerSetting('autoCropBorders') == true;
    if (_lastAutoCropEnabled != null &&
        _lastAutoCropEnabled != autoCropEnabled) {
      cached.fillRange(0, cached.length, false);
    }
    _lastAutoCropEnabled = autoCropEnabled;
    // 切章后必须回到新章节第 1 页：否则偏移沿用上一话的位置（实测落在
    // 第 3~4 页），开头几页用户永远读不到。
    final chapter = reader.chapter;
    if (_lastRenderedChapter == null) {
      _lastRenderedChapter = chapter;
    } else if (_lastRenderedChapter != chapter) {
      _lastRenderedChapter = chapter;
      cached = List.filled(reader.maxPage + 2, false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (itemScrollController.isAttached && reader.maxPage > 0) {
          // index 0 是卷首「上一话」胶囊区，1 才是第一张图。
          itemScrollController.jumpTo(index: 1);
        }
      });
    }
    Widget widget = ScrollablePositionedList.builder(
      initialScrollIndex: reader.page,
      itemScrollController: itemScrollController,
      itemPositionsListener: itemPositionsListener,
      scrollControllerCallback: (scrollController) {
        if (_scrollController != null) {
          _scrollController!.removeListener(onScroll);
        }
        _scrollController = scrollController;
        _scrollController!.addListener(onScroll);
      },
      itemCount: reader.maxPage + 2,
      addSemanticIndexes: false,
      scrollDirection: reader.mode == ReaderMode.continuousTopToBottom
          ? Axis.vertical
          : Axis.horizontal,
      reverse: reader.mode == ReaderMode.continuousRightToLeft,
      physics: isCTRLPressed || _isMouseScrolling || disableScroll
          ? const NeverScrollableScrollPhysics()
          : _chapterPhysics,
      itemBuilder: (context, index) {
        if (index == 0) {
          // 方案 A：卷首不再放笨重的「上一话」点击大胶囊，避免与顶部下拉切章
          // 提示上下叠加，也避免一进新章节就空出一大片空白。保留 index 0 占位
          // 使页面索引仍与 1-based 页码对齐。
          return const SizedBox.shrink();
        }
        // Chapter transition footer
        if (index == reader.maxPage + 1) {
          final hasNextChapter = reader.chapter < reader.maxChapter;
          if (!hasNextChapter) return const SizedBox.shrink();
          final nextChapterTitle = reader.widget.chapters?.titles
              .elementAtOrNull(reader.chapter);
          final label = (nextChapterTitle == null || nextChapterTitle.isEmpty)
              ? "Next Chapter".tl
              : "${"Next Chapter".tl} · $nextChapterTitle";
          final isVertical = reader.mode == ReaderMode.continuousTopToBottom;
          final cs = Theme.of(context).colorScheme;
          return GestureDetector(
            onTap: () => reader.toNextChapter(),
            behavior: HitTestBehavior.opaque,
            child: Padding(
              // 条漫（竖向连续）模式下，屏幕底部 0~68dp 被三组 HUD 占据：
              // 页码/剩余时间（bottom: 13）、时钟电量（bottom: 13）、以及
              // 滑到底继续上滑时出现的「向上滑动查看下一章」胶囊（距底 36dp、
              // 高约 32dp）。footer 若只留 kcSpaceLg 内边距，文字正好压在
              // 这条 HUD 带上，出现「下一章标题 + 页码 + 时钟挤成一行」的
              // 实拍事故。竖向模式把底边距抬高到 kcSpaceLg + 56（=72dp），
              // footer 文字落在胶囊带上方，三者互不重叠；横向翻页模式没有
              // 这条 HUD 带，保持原 padding 不变。
              padding: EdgeInsets.fromLTRB(
                kcSpaceLg,
                kcSpaceLg,
                kcSpaceLg,
                isVertical ? kcSpaceLg + 56 : kcSpaceLg,
              ),
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 24,
                      height: kcHairline,
                      color: cs.onSurfaceVariant.withValues(alpha: 0.28),
                    ),
                    const SizedBox(width: kcSpaceMd),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: kcCaption,
                          color: cs.onSurfaceVariant.withValues(alpha: 0.72),
                        ),
                      ),
                    ),
                    const SizedBox(width: kcSpaceMd),
                    Container(
                      width: 24,
                      height: kcHairline,
                      color: cs.onSurfaceVariant.withValues(alpha: 0.28),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        double? width, height;
        // In "cover" mode, the image must be constrained to the viewport size
        // so BoxFit.cover actually fills the screen and crops page margins.
        // Without this, continuous mode gives the image only one dimension
        // (e.g. width for top-to-bottom), which makes cover behave like fitWidth
        // and leaves white page margins visible.
        if (reader.readerSetting('imageFitMode') == 'cover') {
          final size = MediaQuery.of(context).size;
          width = size.width;
          height = size.height;
        } else if (reader.mode == ReaderMode.continuousLeftToRight ||
            reader.mode == ReaderMode.continuousRightToLeft) {
          height = double.infinity;
        } else {
          width = double.infinity;
        }

        var image = _createImageProvider(index, context);
        if (image == null) return const SizedBox();

        Widget child = ColoredBox(
          color: context.colorScheme.surface,
          child: ComicImage(
            key: ValueKey('$chapter:$index'),
            filterQuality: FilterQuality.medium,
            image: image,
            width: width,
            height: height,
            fit: null, // use reader setting
            gaplessPlayback: true,
            onInit: (state) => imageStates.add(state),
            onDispose: (state) => imageStates.remove(state),
          ),
        );
        final fullWidth = reader.size.width;
        final fullHeight = reader.size.height;
        final double limitSidePadding =
            (reader.readerSetting('limitImageWidth') &&
                fullWidth / fullHeight > 0.7 &&
                reader.mode == ReaderMode.continuousTopToBottom)
            ? math.max(0.0, (fullWidth - fullHeight * 0.7) / 2)
            : 0.0;
        final sidePadding = math.max(
          limitSidePadding,
          _webtoonSidePadding(context),
        );
        if (sidePadding > 0) {
          child = Padding(
            padding: EdgeInsets.symmetric(horizontal: sidePadding),
            child: child,
          );
        }
        return child;
      },
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        scrollbars: false,
        dragDevices: _kTouchLikeDeviceTypes,
      ),
    );

    widget = Stack(
      children: [
        Positioned.fill(child: buildBackground(context)),
        Positioned.fill(child: widget),
      ],
    );

    widget = Listener(
      onPointerDown: (event) {
        fingers++;
        if (fingers > 1 && !disableScroll) {
          setState(() {
            disableScroll = true;
          });
        }
        _futurePosition = null;
        if (_isMouseScrolling) {
          setState(() {
            _isMouseScrolling = false;
          });
        }
      },
      onPointerUp: (event) {
        if (fingers > 0) fingers--;
        if (fingers <= 1 && disableScroll) {
          setState(() {
            disableScroll = false;
          });
        }
        if (fingers == 0) {
          if (jumpToPrevChapter) {
            reader.toPrevChapter(toLastPage: true);
          } else if (jumpToNextChapter) {
            reader.toNextChapter();
          }
        }
      },
      onPointerCancel: (event) {
        if (fingers > 0) fingers--;
        if (fingers <= 1 && disableScroll) {
          setState(() {
            disableScroll = false;
          });
        }
      },
      onPointerPanZoomUpdate: (event) {
        if (event.scale == 1.0) {
          smoothTo(0 - event.panDelta.dy);
        }
      },
      onPointerMove: (event) {
        Offset value = event.delta;
        if (_isRestScale(photoViewController.scale) || fingers != 1) {
          return;
        }
        Offset offset;
        var sp = scrollController.position;
        if (sp.pixels <= sp.minScrollExtent ||
            sp.pixels >= sp.maxScrollExtent) {
          offset = Offset(value.dx, value.dy);
        } else {
          if (reader.mode == ReaderMode.continuousTopToBottom) {
            offset = Offset(value.dx, 0);
          } else {
            offset = Offset(0, value.dy);
          }
        }
        if (isLongPressing) {
          offset += value;
        }
        photoViewController.updateMultiple(
          position: photoViewController.position + offset,
        );
      },
      onPointerSignal: onPointerSignal,
      child: widget,
    );

    widget = NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollStartNotification) {
          delayedSetIsScrolling(true);
        } else if (notification is ScrollEndNotification) {
          delayedSetIsScrolling(false);
        }

        // 用户手指拖动阅读内容时收起工具栏：悬浮底栏开着会一直压住漫画
        // 内容（真机：条漫目录页被底栏盖住下一行条目）。只认 dragDetails
        // （真实拖动），程序化滚动（翻页动画 / 跳章）不收。
        if (notification is ScrollUpdateNotification &&
            notification.dragDetails != null) {
          reader.onUserScrollCollapseToolbar?.call();
        }

        var scale = photoViewController.scale;

        if (notification is ScrollUpdateNotification && _isRestScale(scale)) {
          if (!scrollController.hasClients) return false;
          if (scrollController.position.pixels <=
                  scrollController.position.minScrollExtent &&
              !reader.isFirstChapterOfGroup) {
            if (!prepareToPrevChapter) {
              jumpToPrevChapter = false;
              jumpToNextChapter = false;
              setState(() {
                prepareToPrevChapter = true;
              });
            }
          } else if (scrollController.position.pixels >=
                  scrollController.position.maxScrollExtent &&
              !reader.isLastChapterOfGroup) {
            if (!prepareToNextChapter) {
              jumpToPrevChapter = false;
              jumpToNextChapter = false;
              setState(() {
                prepareToNextChapter = true;
              });
            }
          } else {
            if (prepareToPrevChapter || prepareToNextChapter) {
              jumpToPrevChapter = false;
              jumpToNextChapter = false;
              setState(() {
                prepareToPrevChapter = false;
                prepareToNextChapter = false;
              });
            }
          }
        }

        return true;
      },
      child: widget,
    );
    // 保持滚动列表与 PhotoView 铺满整屏宽，limitImageWidth 仅约束内部图片列宽：
    // 之前直接缩窄整个列表宽度，导致平板横屏左右留白落在滚动容器之外，
    // 双手握持在留白区上下滑完全滑不动。
    final width = reader.size.width;
    final height = reader.size.height;

    final factor = _imageDisplayScaleFactor;
    return PhotoView.customChild(
      backgroundDecoration: BoxDecoration(color: context.colorScheme.surface),
      childSize: Size(width, height),
      initialScale: factor,
      minScale: factor,
      maxScale: math.max(2.5, factor * 2.5),
      strictScale: true,
      controller: photoViewController,
      onScaleUpdate: onScaleUpdate,
      child: SizedBox(width: width, height: height, child: widget),
    );
  }

  Widget buildBackground(BuildContext context) {
    return Column(
      children: [
        SizedBox(height: context.padding.top + 16),
        if (prepareToPrevChapter)
          _SwipeChangeChapterProgress(
            controller: scrollController,
            isPrev: true,
          ),
        const Spacer(),
        if (prepareToNextChapter)
          _SwipeChangeChapterProgress(
            controller: scrollController,
            isPrev: false,
          ),
        SizedBox(height: 36),
      ],
    );
  }

  @override
  Future<void> animateToPage(int page) {
    return itemScrollController.scrollTo(
      index: page,
      duration: const Duration(milliseconds: 200),
      curve: Curves.ease,
    );
  }

  @override
  void handleDoubleTap(Offset location) {
    if (reader.readerSetting('quickCollectImage') == 'DoubleTap') {
      context.readerScaffold.addImageFavorite();
      return;
    }
    final initialScale = photoViewController.getInitialScale?.call() ?? 1.0;
    double target;
    if (photoViewController.scale != initialScale) {
      target = initialScale;
    } else {
      target = initialScale * 1.75;
    }
    var size = MediaQuery.of(context).size;
    photoViewController.animateScale?.call(
      target,
      Offset(size.width / 2 - location.dx, size.height / 2 - location.dy),
    );
    onScaleUpdate(target);
  }

  @override
  void handleLongPressDown(Offset location) {
    if (!reader.readerSetting('enableLongPressToZoom') || delayedIsScrolling) {
      return;
    }
    double target = (photoViewController.getInitialScale?.call() ?? 1.0) * 1.75;
    var size = reader.size;
    Offset zoomPosition;
    if (reader.readerSetting('longPressZoomPosition') != 'center') {
      zoomPosition = Offset(
        size.width / 2 - location.dx,
        size.height / 2 - location.dy,
      );
    } else {
      zoomPosition = Offset(0, 0);
    }
    photoViewController.animateScale?.call(target, zoomPosition);
    onScaleUpdate(target);
    isLongPressing = true;
  }

  @override
  void handleLongPressUp(Offset location) {
    if (!reader.readerSetting('enableLongPressToZoom')) {
      return;
    }
    double target = photoViewController.getInitialScale?.call() ?? 1.0;
    photoViewController.animateScale?.call(target);
    onScaleUpdate(target);
    isLongPressing = false;
  }

  @override
  void toPage(int page) {
    itemScrollController.jumpTo(index: page);
    _futurePosition = null;
  }

  @override
  void handleKeyEvent(KeyEvent event) {
    if (event.logicalKey == LogicalKeyboardKey.controlLeft ||
        event.logicalKey == LogicalKeyboardKey.controlRight) {
      setState(() {
        if (event is KeyDownEvent) {
          isCTRLPressed = true;
        } else if (event is KeyUpEvent) {
          isCTRLPressed = false;
        }
      });
    }
    if (event is KeyUpEvent) {
      return;
    }
    bool? forward;
    if (reader.mode == ReaderMode.continuousLeftToRight &&
        event.logicalKey == LogicalKeyboardKey.arrowRight) {
      forward = true;
    } else if (reader.mode == ReaderMode.continuousRightToLeft &&
        event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      forward = true;
    } else if (reader.mode == ReaderMode.continuousTopToBottom &&
        event.logicalKey == LogicalKeyboardKey.arrowDown) {
      forward = true;
    } else if (reader.mode == ReaderMode.continuousTopToBottom &&
        event.logicalKey == LogicalKeyboardKey.arrowUp) {
      forward = false;
    } else if (reader.mode == ReaderMode.continuousLeftToRight &&
        event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      forward = false;
    } else if (reader.mode == ReaderMode.continuousRightToLeft &&
        event.logicalKey == LogicalKeyboardKey.arrowRight) {
      forward = false;
    }
    if (forward == true) {
      scrollController.animateTo(
        scrollController.offset + context.height * 0.25,
        duration: const Duration(milliseconds: 200),
        curve: Curves.ease,
      );
    } else if (forward == false) {
      scrollController.animateTo(
        scrollController.offset - context.height * 0.25,
        duration: const Duration(milliseconds: 200),
        curve: Curves.ease,
      );
    }
  }

  @override
  bool handleOnTap(Offset location) {
    // 拖动后清除滚动标记，允许中间点击开关菜单
    if (delayedIsScrolling) {
      delayedIsScrolling = false;
    }
    return false;
  }

  @override
  Future<Uint8List?> getImageByOffset(Offset offset) async {
    var imageKey = getImageKeyByOffset(offset);
    if (imageKey == null) return null;
    // 缓存/本地文件可能已损坏或被清理：读取失败要按"没图"处理，
    // 否则长按复制/保存图片会直接崩掉，而不是给出 "No Image" 提示。
    try {
      if (imageKey.startsWith("file://")) {
        return await File(imageKey.substring(7)).readAsBytes();
      } else {
        var cache = await CacheManager().findCache(
          "$imageKey@${context.reader.type.sourceKey}@${context.reader.cid}@${context.reader.eid}",
        );
        if (cache == null) return null;
        return await cache.readAsBytes();
      }
    } catch (e, s) {
      Log.error("Reader", "Failed to read image for save/copy: $e", s);
      return null;
    }
  }

  @override
  String? getImageKeyByOffset(Offset offset) {
    String? imageKey;
    for (var imageState in imageStates) {
      if ((imageState as _ComicImageState).containsPoint(offset)) {
        imageKey = (imageState.widget.image as ReaderImageProvider).imageKey;
      }
    }
    return imageKey;
  }
}

/// 判定一张（组）图片是否呈条漫特征：高宽比 ≥ 2 视作长条。
///
/// 抽成纯函数只为可测 —— 阈值是主观的，但「过半」这条边界必须稳定，
/// 否则同一本漫画可能这章进条漫模式、下章又跳回分页。
bool looksLikeWebtoon(List<double> aspectRatios) {
  if (aspectRatios.isEmpty) return false;
  var tall = 0;
  for (final ratio in aspectRatios) {
    if (ratio >= 2.0) tall++;
  }
  // 过半（含恰好一半）即认定条漫。
  return tall * 2 >= aspectRatios.length;
}

ImageProvider _createImageProviderFromKey(
  String imageKey,
  BuildContext context,
  int page,
) {
  var reader = context.reader;
  return ReaderImageProvider(
    imageKey,
    reader.type.comicSource?.key,
    reader.cid,
    reader.eid,
    // 必须用调用方给的页码：预加载、一屏多图、画廊下一张用的都是别的页。
    // 传 reader.page 会让自定义图片处理脚本（processImage 的第 4 个参数）
    // 永远收到「当前屏」页码 —— 按页裁剪/切分全错，而且结果还会被缓存复用。
    page,
    enableResize: reader
        .mode
        .isContinuous, // For continuous mode, we need to resize the image to improve performance
    autoCropEnabled: reader.readerSetting('autoCropBorders') == true,
  );
}

ImageProvider? _createImageProvider(int page, BuildContext context) {
  var reader = context.reader;
  if (reader.images == null || page > reader.images!.length) return null;
  var imageKey = reader.images![page - 1];
  return _createImageProviderFromKey(imageKey, context, page);
}

/// [_precacheImage] is used to precache the image for the given page.
/// The image is cached using the flutter's [precacheImage] method.
/// The image will be downloaded and decoded into memory.
void _precacheImage(int page, BuildContext context) {
  if (page <= 0 ||
      context.reader.images == null ||
      page > context.reader.images!.length) {
    return;
  }
  var image = _createImageProvider(page, context);
  if (image == null) return;
  // 解码失败（403 / 损坏文件 / 本地文件已删）以前是未处理的异步错误，
  // 既没有日志也可能在 debug 下冒泡；预解码只是尽力而为，记下即可。
  precacheImage(image, context).onError((Object e, StackTrace s) {
    Log.error("Precache image", e, s);
  });
}

/// [_preDownloadImage] is used to download the image for the given page.
/// The image is downloaded using the [CacheManager] and saved to the local storage.
void _preDownloadImage(int page, BuildContext context) {
  if (page <= 0 ||
      context.reader.images == null ||
      page > context.reader.images!.length) {
    return;
  }
  var reader = context.reader;
  var imageKey = reader.images![page - 1];
  if (imageKey.startsWith("file://")) {
    return;
  }
  var cid = reader.cid;
  var eid = reader.eid;
  var sourceKey = reader.type.comicSource?.key;
  // 必须挂一个订阅并保持到 done：ImageDownloader 的 _StreamWrapper 在
  // 没有任何 listener（controllers 为空）时，收到第一个网络分块就 break，
  // 上游 async* 生成器随即被取消，末尾的 CacheManager.writeCache 永远执行
  // 不到。旧代码把 Stream 丢掉，等于所有「预下载」都只跑了第一个分块，
  // 实际生效的只剩相邻 ±1 页的 precacheImage。
  StreamSubscription<dynamic>? sub;
  sub = ImageDownloader.loadComicImage(imageKey, sourceKey, cid, eid).listen(
    (_) {},
    onError: (Object e, StackTrace s) {
      Log.error("Preload image", e, s);
      _preloadImageSubscriptions.remove(sub);
    },
    onDone: () => _preloadImageSubscriptions.remove(sub),
  );
  _preloadImageSubscriptions.add(sub);
}

class _SwipeChangeChapterProgress extends StatefulWidget {
  const _SwipeChangeChapterProgress({this.controller, required this.isPrev});

  final ScrollController? controller;

  final bool isPrev;

  @override
  State<_SwipeChangeChapterProgress> createState() =>
      _SwipeChangeChapterProgressState();
}

class _SwipeChangeChapterProgressState
    extends State<_SwipeChangeChapterProgress> {
  double value = 0;

  late final isPrev = widget.isPrev;

  ScrollController? controller;

  @override
  void initState() {
    super.initState();
    if (widget.controller != null) {
      controller = widget.controller;
      controller!.addListener(onScroll);
    }
  }

  @override
  void didUpdateWidget(covariant _SwipeChangeChapterProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      controller?.removeListener(onScroll);
      controller = widget.controller;
      controller?.addListener(onScroll);
      if (value != 0) {
        setState(() {
          value = 0;
        });
      }
    }
  }

  @override
  void dispose() {
    controller?.removeListener(onScroll);
    super.dispose();
  }

  void onScroll() {
    var position = controller!.position.pixels;
    var offset = isPrev
        ? controller!.position.minScrollExtent - position
        : position - controller!.position.maxScrollExtent;
    var newValue = offset / _kChangeChapterOffset;
    newValue = newValue.clamp(0.0, 1.0);
    if (newValue != value) {
      setState(() {
        value = newValue;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final msg = widget.isPrev
        ? "Swipe down for previous chapter".tl
        : "Swipe up for next chapter".tl;

    return CustomPaint(
      painter: _ProgressPainter(
        value: value,
        backgroundColor: context.colorScheme.surfaceContainerLow,
        color: context.colorScheme.surfaceContainerHighest,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          widget.isPrev
              ? KcIcon(Symbols.keyboard_arrow_down_rounded, size: 16, color: context.colorScheme.onSurface)
              : KcIcon(Symbols.keyboard_arrow_up_rounded, size: 16, color: context.colorScheme.onSurface),
          const SizedBox(width: 4),
          Text(msg),
        ],
      ).paddingVertical(6).paddingHorizontal(16),
    );
  }
}

class _ProgressPainter extends CustomPainter {
  final double value;

  final Color backgroundColor;

  final Color color;

  const _ProgressPainter({
    required this.value,
    required this.backgroundColor,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = backgroundColor
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromLTRBR(
        0,
        0,
        size.width,
        size.height,
        Radius.circular(kcRadius16),
      ),
      paint,
    );

    paint.color = color;
    canvas.drawRRect(
      RRect.fromLTRBR(
        0,
        0,
        size.width * value,
        size.height,
        Radius.circular(kcRadius16),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return oldDelegate is! _ProgressPainter ||
        oldDelegate.value != value ||
        oldDelegate.backgroundColor != backgroundColor ||
        oldDelegate.color != color;
  }
}
