import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/components/custom_slider.dart';
import 'package:kong_comic/components/rich_comment_content.dart';
import 'package:kong_comic/components/window_frame.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/listen_mixin.dart';
import 'package:kong_comic/foundation/appdata.dart';
import 'package:kong_comic/foundation/cache_manager.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/comic_type.dart';
import 'package:kong_comic/foundation/consts.dart';
import 'package:kong_comic/foundation/custom_cover.dart';
import 'package:kong_comic/foundation/favorites.dart';
import 'package:kong_comic/foundation/global_state.dart';
import 'package:kong_comic/foundation/history.dart';
import 'package:kong_comic/foundation/image_provider/cached_image.dart';
import 'package:kong_comic/foundation/image_provider/reader_image.dart';
import 'package:kong_comic/foundation/local.dart';
import 'package:kong_comic/foundation/log.dart';
import 'package:kong_comic/foundation/res.dart';
import 'package:kong_comic/network/images.dart';
import 'package:kong_comic/pages/settings/settings_page.dart';
import 'package:kong_comic/utils/clipboard_image.dart';
import 'package:kong_comic/utils/ext.dart';
import 'package:kong_comic/utils/file_type.dart';
import 'package:kong_comic/utils/image_save.dart';
import 'package:kong_comic/utils/io.dart';
import 'package:kong_comic/utils/tags_translation.dart';
import 'package:kong_comic/utils/translations.dart';
import 'package:kong_comic/utils/volume.dart';
import 'package:window_manager/window_manager.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';

part 'scaffold.dart';

part 'scaffold_sheets.dart';

part 'scaffold_status_widgets.dart';

part 'chapter_image_picker.dart';

part 'images.dart';

part 'images_gallery.dart';

part 'images_continuous.dart';

part 'gesture.dart';

part 'comic_image.dart';

part 'loading.dart';

part 'chapters.dart';

part 'chapter_comments.dart';

extension _ReaderContext on BuildContext {
  _ReaderState get reader => findAncestorStateOfType<_ReaderState>()!;

  _ReaderScaffoldState get readerScaffold =>
      findAncestorStateOfType<_ReaderScaffoldState>()!;
}

class Reader extends StatefulWidget {
  const Reader({
    super.key,
    required this.type,
    required this.cid,
    required this.name,
    required this.chapters,
    required this.history,
    this.initialPage,
    this.initialChapter,
    this.initialChapterGroup,
    required this.author,
    required this.tags,
    this.forCoverSelection = false,
    this.imageFavoritesComic,
  });

  final ComicType type;

  final String author;

  final List<String> tags;

  final String cid;

  final String name;

  final ComicChapters? chapters;

  /// Starts from 1, invalid values equal to 1
  final int? initialPage;

  /// Starts from 1, invalid values equal to 1
  final int? initialChapter;

  /// Starts from 1, invalid values equal to 1
  final int? initialChapterGroup;

  final History history;

  /// When true, shows a "Set as Cover" action in the top bar
  /// so the user can pick a page from the comic to use as cover.
  final bool forCoverSelection;

  /// When set, the reader was opened from an image favorite. Used by the
  /// images loader to fall back to locally-stored favorited pages when the
  /// network chapter load fails (offline reading of cached favorites).
  final ImageFavoritesComic? imageFavoritesComic;

  @override
  State<Reader> createState() => _ReaderState();
}

class _ReaderState extends State<Reader>
    with _ReaderLocation, _ReaderWindow, _VolumeListener, _ImagePerPageHandler {
  @override
  void update() {
    setState(() {});
  }

  /// 「用户正在拖动阅读内容」回调：images.dart 的滚动通知处理器在源头
  /// return true 消费掉了所有 ScrollNotification，脚手架层的监听器收不到，
  /// 所以只能由它在源头触发。脚手架注册此回调，在拖动时收起悬浮工具栏
  /// （底栏开着会一直压住漫画内容，真机反馈「还是挡住」）。注册/注销
  /// 生命周期归 _ReaderScaffoldState。
  VoidCallback? onUserScrollCollapseToolbar;

  /// 读取「当前这本书实际生效」的阅读设置：单本覆盖 → 本设备覆盖 → 全局。
  ///
  /// 阅读设置页在开启「为单本漫画单独设置 / 本设备设置」时写的是作用域值
  /// （comicSpecificSettings / deviceSpecificSettings）。阅读器里若直接读
  /// `appdata.settings[key]`，只能拿到全局值 —— 用户改完设置回到阅读器会
  /// 发现「完全没反应」，而设置页上显示的还是作用域里的新值。
  dynamic readerSetting(String key) =>
      appdata.settings.getReaderSetting(cid, type.sourceKey, key);

  /// 写入「当前这本书实际生效」的阅读设置：单本覆盖 → 本设备覆盖 → 全局。
  ///
  /// 与 [readerSetting] 对称。调用方负责在合适时机 [appdata.saveData]（滑块拖动
  /// 过程中逐帧落盘会卡，通常在 onChangeEnd 统一保存）。
  void writeReaderSetting(String key, dynamic value) {
    if (appdata.settings.isComicSpecificSettingsEnabled(cid, type.sourceKey)) {
      appdata.settings.setReaderSetting(cid, type.sourceKey, key, value);
    } else if (appdata.settings.isDeviceSpecificSettingsEnabled()) {
      appdata.settings.setDeviceReaderSetting(key, value);
    } else {
      appdata.settings[key] = value;
    }
  }

  /// The maximum page number for images only (excluding chapter comments page).
  /// This is used for display purposes and history recording.
  @override
  int get maxPage {
    // 空章节必须当成 1 页。源返回成功但空数组、本地目录只剩 cover 或被清空时
    // images.length 为 0，ceil 之后 maxPage 会算出 0；下游到处是
    // `page.clamp(1, maxPage)`，而 clamp 要求 lower <= upper，0 会让阅读器
    // 在 build 里直接抛 ArgumentError（整页红屏），且重试也永远回到这里。
    if (images == null || images!.isEmpty) return 1;
    return !showSingleImageOnFirstPage()
        ? (images!.length / imagesPerPage).ceil()
        : 1 + ((images!.length - 1) / imagesPerPage).ceil();
  }

  /// Total pages including chapter comments page (used for internal page control).
  @override
  int get totalPages {
    var pages = maxPage;
    if (_shouldShowChapterCommentsAtEnd) pages++;
    return pages;
  }

  /// Whether the current page is the chapter comments page.
  @override
  bool get isOnChapterCommentsPage {
    return _shouldShowChapterCommentsAtEnd && _page > maxPage;
  }

  bool get _shouldShowChapterCommentsAtEnd {
    if (mode != ReaderMode.galleryLeftToRight &&
        mode != ReaderMode.galleryRightToLeft) {
      return false;
    }
    if (widget.chapters == null) return false;
    var source = ComicSource.find(type.sourceKey);
    if (source?.chapterCommentsLoader == null) return false;
    return appdata.settings.getReaderSetting(
              cid,
              type.sourceKey,
              'showChapterComments',
            ) ==
            true &&
        appdata.settings.getReaderSetting(
              cid,
              type.sourceKey,
              'showChapterCommentsAtEnd',
            ) ==
            true;
  }

  @override
  ComicType get type => widget.type;

  @override
  String get cid => widget.cid;

  String get eid => widget.chapters?.ids.elementAtOrNull(chapter - 1) ?? '0';

  @override
  List<String>? images;

  @override
  late ReaderMode mode;

  /// 自动条漫（Webtoon）识别的进程内缓存：cid -> 是否为条漫。
  ///
  /// 只活在本进程里，不落盘：识别本身很便宜（每章抽 3 张图读尺寸），但每翻
  /// 一章都重来一次没必要。缓存命中后，同一本漫画后续章节直接进竖向连续模式，
  /// 省掉一次「先按分页渲染再重排」的闪动。
  static final Map<String, bool> _autoWebtoonCache = {};

  /// 自动条漫判定缓存的 key。
  ///
  /// `cid` 只在单个源内唯一，不同源用同一个数字 id 非常常见；只用 cid 做 key
  /// 会把 A 源条漫的判定套到 B 源的分页漫画上（强制进竖向连续模式，还覆盖
  /// 用户在 B 源显式选过的图集模式）。
  String get _webtoonCacheKey => '${type.sourceKey}@$cid';

  /// 已经探测过条漫的章节号，防止 build 反复触发探测。
  int? _autoWebtoonProbedChapter;

  @override
  bool get isPortrait =>
      MediaQuery.of(context).orientation == Orientation.portrait;

  History? history;

  @override
  bool isLoading = false;

  var focusNode = FocusNode();

  /// 外层导航框架（[NaviPane]）的 State。全屏阅读时收起它的左侧栏/底栏，
  /// 退出阅读时恢复。为 null 表示阅读器不在 NaviPane 之下（独立路由打开）。
  NaviPaneState? _naviPane;

  /// 是否在阅读时收起外层导航。可在「阅读设置」里关闭（issue #3 要求的开关），
  /// 关闭后保持导航常驻（旧行为）。改开关后需重新进入阅读器生效。
  bool get _autoHideNavigation =>
      appdata.settings['autoHideNavigationInReader'] ?? true;

  /// 收起外层导航。必须等首帧之后：[initState] 阶段 context 还不能向上查找
  /// 祖先 State，直接调用会抛错。
  void _hideNaviChrome() {
    _naviPane ??= context.findAncestorStateOfType<NaviPaneState>();
    _naviPane?.setChromeHidden(true);
  }

  void _restoreNaviChrome() {
    _naviPane?.setChromeHidden(false);
    _naviPane = null;
  }

  /// 应用阅读器的系统栏模式（按「显示系统状态栏」设置）。
  ///
  /// 隐藏时用 [SystemUiMode.immersiveSticky] 而不是 `immersive`：后者不是
  /// 粘性的，旋转屏幕等配置变更后会被系统重置，状态栏会重新冒出来压在漫画
  /// 上（默认设置就是隐藏，所以这属于回退）。
  void _applySystemUiMode() {
    // getReaderSetting 返回 dynamic，远端同步可能写进 null / 字符串；
    // 直接当 bool 用在健全空安全下会抛，显式 == true 才是安全判断。
    if (appdata.settings.getReaderSetting(
          cid,
          type.sourceKey,
          'showSystemStatusBar',
        ) ==
        true) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } else {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _autoHideNavigation) _hideNaviChrome();
    });
    page = widget.initialPage ?? 1;
    if (page < 1) {
      page = 1;
    }
    chapter = widget.initialChapter ?? 1;
    if (chapter < 1) {
      chapter = 1;
    }
    if (widget.initialChapterGroup != null &&
        widget.chapters != null &&
        widget.chapters!.isGrouped) {
      final limit = (widget.initialChapterGroup! - 1).clamp(
        0,
        widget.chapters!.groupCount,
      );
      for (int i = 0; i < limit; i++) {
        chapter += widget.chapters!.getGroupByIndex(i).length;
      }
    }
    mode = ReaderMode.fromKey(
      appdata.settings.getReaderSetting(cid, type.sourceKey, 'readerMode'),
    );
    // 本进程已识别为条漫的漫画：直接进竖向连续模式，避免先分页再重排。
    // 仅当用户没显式选过图集模式时生效 —— 图集是明确的手动选择，不该被覆盖。
    if (_autoWebtoonCache[_webtoonCacheKey] == true &&
        mode.isGallery &&
        (appdata.settings.getReaderSetting(
              cid,
              type.sourceKey,
              'autoDetectWebtoon',
            ) ??
            true)) {
      mode = ReaderMode.continuousTopToBottom;
    }
    history = widget.history;
    _applySystemUiMode();
    if (appdata.settings.getReaderSetting(
      cid,
      type.sourceKey,
      'enableTurnPageByVolumeKey',
    )) {
      handleVolumeEvent();
    }
    setImageCacheSize();
    Future.delayed(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      if (appdata.settings['incognitoMode'] == true) return;
      LocalFavoritesManager().onRead(cid, type);
    });
  }

  bool _isInitialized = false;
  int? _originalCacheSize;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_isInitialized) {
      initImagesPerPage(widget.initialPage ?? 1);
      _isInitialized = true;
    } else {
      // For orientation changed
      _checkImagesPerPageChange();
    }
    // 旋转屏幕后系统会重置沉浸状态，这里重新下发一次，避免状态栏冒出来。
    _applySystemUiMode();
    initReaderWindow();
  }

  void setImageCacheSize() async {
    var availableRAM = await App.getFreePhysicalMemorySize();
    if (!mounted) return;
    if (availableRAM == null) return;
    int maxImageCacheSize;
    if (availableRAM < 1 << 30) {
      maxImageCacheSize = 100 << 20;
    } else if (availableRAM < 2 << 30) {
      maxImageCacheSize = 200 << 20;
    } else if (availableRAM < 4 << 30) {
      maxImageCacheSize = 300 << 20;
    } else {
      maxImageCacheSize = 500 << 20;
    }
    Log.info(
      "Reader",
      "Detect available RAM: $availableRAM, set image cache size to $maxImageCacheSize",
    );
    _originalCacheSize ??= PaintingBinding.instance.imageCache.maximumSizeBytes;
    PaintingBinding.instance.imageCache.maximumSizeBytes = maxImageCacheSize;
  }

  @override
  void dispose() {
    autoPageTurningTimer?.cancel();
    // Progress is persisted on a 1s debounce (see [updateHistory]). Simply
    // cancelling the timer throws away whatever happened during that last
    // second — which is exactly the common "flip to the next page and
    // immediately press back" sequence. Flush the pending write instead.
    if (_updateHistoryTimer != null) {
      _updateHistoryTimer!.cancel();
      _updateHistoryTimer = null;
      final pendingHistory = history;
      if (pendingHistory != null && appdata.settings['incognitoMode'] != true) {
        HistoryManager().addHistoryAsync(pendingHistory);
      }
    }
    _animationTimer?.cancel();
    focusNode.dispose();
    // 退出阅读：恢复外层导航框架（左侧栏/底栏）。
    _restoreNaviChrome();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    // 跨话预取表是文件顶层全局，退出阅读器必须清掉，避免残留到下一本。
    clearChapterPreloadCache();
    stopVolumeEvent();
    if (_originalCacheSize != null) {
      PaintingBinding.instance.imageCache.maximumSizeBytes =
          _originalCacheSize!;
    }
    disposeReaderWindow();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _checkImagesPerPageChange();
    final forceDark = appdata.settings['readerAlwaysDark'] == true;
    Widget content = Overlay(
      initialEntries: [
        OverlayEntry(
          builder: (context) {
            return _ReaderScaffold(
              child: _ReaderGestureDetector(
                child: _ReaderImages(key: Key(chapter.toString())),
              ),
            );
          },
        ),
      ],
    );
    // 结构必须无条件一致（ColoredBox + Theme 恒在，只按 forceDark 换色）：
    // 之前 forceDark 分支会增删一整层包装，开关一翻整个阅读器子树（含
    // _ReaderScaffoldState、工具栏开合状态）被整体重挂载 —— 真机实测一切
    // 开关 mounted 就变 false，弹层面板的「切换后重开」回调直接失效。
    final baseTheme = Theme.of(context);
    content = ColoredBox(
      color: forceDark ? kcAmoledBackground : Colors.transparent,
      child: Theme(
        data: forceDark
            ? baseTheme.copyWith(
                scaffoldBackgroundColor: kcAmoledBackground,
                colorScheme: baseTheme.colorScheme.copyWith(
                  // 关键：brightness 与前景色必须一起翻转。阅读器上下栏 / 弹层按
                  // Theme.of(context).brightness 选深浅分支，画布里的章节尾页 / 提示
                  // 文案则直接读 onSurface / onSurfaceVariant —— 若不一起翻，浅色
                  // App 开「始终深色」时纯黑画布上会落出深灰字，几乎看不见。
                  brightness: Brightness.dark,
                  surface: kcAmoledBackground,
                  onSurface: kcDarkForeground,
                  onSurfaceVariant: kcDarkForeground.withValues(alpha: 0.72),
                  outlineVariant: Colors.white.withValues(alpha: 0.14),
                ),
              )
            : baseTheme,
        child: content,
      ),
    );
    return KeyboardListener(
      focusNode: focusNode,
      autofocus: true,
      onKeyEvent: onKeyEvent,
      child: content,
    );
  }

  void onKeyEvent(KeyEvent event) {
    if (event.logicalKey == LogicalKeyboardKey.f12 && event is KeyUpEvent) {
      fullscreen();
    }
    _imageViewController?.handleKeyEvent(event);
  }

  @override
  int get maxChapter => widget.chapters?.length ?? 1;

  @override
  void onPageChanged() {
    updateHistory();
  }

  /// Prevent multiple history updates in a short time.
  /// `HistoryManager().addHistoryAsync` is a high-cost operation because it creates a new isolate.
  Timer? _updateHistoryTimer;

  /// Writes any history record still sitting on the debounce timer without
  /// waiting for it to fire. Implemented on [_ReaderState]; declared abstract
  /// on [_ReaderLocation] so `toChapter` can reach it from the mixin.
  @override
  void flushPendingHistory() {
    if (_updateHistoryTimer != null) {
      _updateHistoryTimer!.cancel();
      _updateHistoryTimer = null;
      final pendingHistory = history;
      if (pendingHistory != null && appdata.settings['incognitoMode'] != true) {
        HistoryManager().addHistoryAsync(pendingHistory);
      }
    }
  }

  /// 读完一话后自动清理该话本地下载文件（仅对联网源下载的章节生效，绝不删除
  /// 用户手动导入的 `ComicType.local` 本地漫画）。
  @override
  void maybeAutoDeleteReadChapter() {
    if (appdata.settings['autoDeleteReadChapters'] != true) return;
    if (type == ComicType.local) return;
    if (page < maxPage) return;
    final chapters = widget.chapters;
    if (chapters == null || chapters.length <= 1) return;
    final chapterId = chapters.ids.elementAtOrNull(chapter - 1);
    if (chapterId == null) return;
    final localComic = LocalManager().find(cid, type);
    if (localComic == null ||
        !localComic.downloadedChapters.contains(chapterId)) {
      return;
    }
    LocalManager().deleteComicChapters(localComic, [chapterId]);
  }

  void updateHistory() {
    if (appdata.settings['incognitoMode'] == true) return;
    if (history != null) {
      // page >= maxPage handles both last image page and chapter comments page
      if (page >= maxPage) {
        /// Record the last image of chapter
        history!.page = images?.length ?? 1;
      } else {
        /// Record the first image of the page
        if (!showSingleImageOnFirstPage() || imagesPerPage == 1) {
          history!.page = (page - 1) * imagesPerPage + 1;
        } else {
          if (page == 1) {
            history!.page = 1;
          } else {
            history!.page = (page - 2) * imagesPerPage + 2;
          }
        }
      }
      history!.maxPage = images?.length ?? 1;
      if (widget.chapters?.isGrouped ?? false) {
        final groupCount = widget.chapters!.groupCount;
        int g = 0;
        int c = chapter;
        while (g < groupCount - 1 &&
            c > widget.chapters!.getGroupByIndex(g).length) {
          c -= widget.chapters!.getGroupByIndex(g).length;
          g++;
        }
        history!.readEpisode.add('${g + 1}-$c');
        history!.ep = c;
        history!.group = g + 1;
      } else {
        history!.readEpisode.add(chapter.toString());
        history!.ep = chapter;
      }
      history!.time = DateTime.now();
      _updateHistoryTimer?.cancel();
      _updateHistoryTimer = Timer(const Duration(seconds: 1), () {
        HistoryManager().addHistoryAsync(history!);
        _updateHistoryTimer = null;
      });
    }
  }

  bool get isFirstChapterOfGroup {
    if (widget.chapters?.isGrouped ?? false) {
      final groupCount = widget.chapters!.groupCount;
      int c = chapter - 1;
      int g = 0;
      while (c > 0 && g < groupCount) {
        c -= widget.chapters!.getGroupByIndex(g).length;
        g++;
      }
      return c == 0;
    }
    return chapter == 1;
  }

  bool get isLastChapterOfGroup {
    if (widget.chapters?.isGrouped ?? false) {
      final groupCount = widget.chapters!.groupCount;
      int c = chapter;
      int g = 0;
      while (c > 0 && g < groupCount) {
        c -= widget.chapters!.getGroupByIndex(g).length;
        g++;
      }
      return c == 0;
    }
    return chapter == maxChapter;
  }

  /// Get the size of the reader.
  /// The size is not always the same as the size of the screen.
  Size get size {
    final renderObject = context.findRenderObject();
    if (renderObject == null) return Size.zero;
    return (renderObject as RenderBox).size;
  }
}

abstract mixin class _ImagePerPageHandler {
  late int _lastImagesPerPage;

  late bool _lastOrientation;

  /// Track if we were on the chapter comments page before orientation change
  bool _wasOnCommentsPage = false;

  bool get isPortrait;

  int get page;

  set page(int value);

  ReaderMode get mode;

  String get cid;

  ComicType get type;

  /// Whether the current page is the chapter comments page
  bool get isOnChapterCommentsPage;

  /// Get the max page (excluding comments page)
  int get maxPage;

  /// Get images list for calculating maxPage
  List<String>? get images;

  void initImagesPerPage(int initialPage) {
    _lastImagesPerPage = imagesPerPage;
    _lastOrientation = isPortrait;
    _wasOnCommentsPage = false;
    if (imagesPerPage != 1) {
      if (showSingleImageOnFirstPage()) {
        page = ((initialPage - 1) / imagesPerPage).ceil() + 1;
      } else {
        page = (initialPage / imagesPerPage).ceil();
      }
    }
  }

  /// 双页模式临时「偏移 +1 页」开关：遇到跨页大图错位时一键调整配对，不改全局设置。
  bool _dualPageOffset = false;

  bool get isDualPageOffset => _dualPageOffset;

  void toggleDualPageOffset() {
    _dualPageOffset = !_dualPageOffset;
    if (page > maxPage) {
      page = maxPage;
    }
    update();
  }

  void update();

  bool showSingleImageOnFirstPage() {
    final base = appdata.settings.getReaderSetting(
      cid,
      type.sourceKey,
      'showSingleImageOnFirstPage',
    );
    return (base == true) != _dualPageOffset;
  }

  /// The number of images displayed on one screen
  int get imagesPerPage {
    if (mode.isContinuous) return 1;
    if (isPortrait) {
      return appdata.settings.getReaderSetting(
            cid,
            type.sourceKey,
            'readerScreenPicNumberForPortrait',
          ) ??
          1;
    } else {
      return appdata.settings.getReaderSetting(
            cid,
            type.sourceKey,
            'readerScreenPicNumberForLandscape',
          ) ??
          1;
    }
  }

  /// Calculate maxPage with a specific imagesPerPage value
  int _calcMaxPage(int imagesPerPageValue) {
    if (images == null) return 1;
    return !showSingleImageOnFirstPage()
        ? (images!.length / imagesPerPageValue).ceil()
        : 1 + ((images!.length - 1) / imagesPerPageValue).ceil();
  }

  /// Check if the number of images per page has changed
  void _checkImagesPerPageChange() {
    int currentImagesPerPage = imagesPerPage;
    bool currentOrientation = isPortrait;

    if (_lastImagesPerPage != currentImagesPerPage ||
        _lastOrientation != currentOrientation) {
      // Calculate old maxPage using old imagesPerPage to correctly determine
      // if we were on the comments page before the orientation change
      int oldMaxPage = _calcMaxPage(_lastImagesPerPage);
      _wasOnCommentsPage = page > oldMaxPage;

      _adjustPageForImagesPerPageChange(
        _lastImagesPerPage,
        currentImagesPerPage,
      );
      _lastImagesPerPage = currentImagesPerPage;
      _lastOrientation = currentOrientation;
    }
  }

  /// Adjust the page number when the number of images per page changes
  void _adjustPageForImagesPerPageChange(
    int oldImagesPerPage,
    int newImagesPerPage,
  ) {
    int previousImageIndex = 1;
    if (!showSingleImageOnFirstPage() || oldImagesPerPage == 1) {
      previousImageIndex = (page - 1) * oldImagesPerPage + 1;
    } else {
      if (page == 1) {
        previousImageIndex = 1;
      } else {
        previousImageIndex = (page - 2) * oldImagesPerPage + 2;
      }
    }

    int newPage;
    if (newImagesPerPage != 1) {
      if (showSingleImageOnFirstPage()) {
        newPage = ((previousImageIndex - 1) / newImagesPerPage).ceil() + 1;
      } else {
        newPage = (previousImageIndex / newImagesPerPage).ceil();
      }
    } else {
      newPage = previousImageIndex;
    }

    // Clamp to valid range (1 to maxPage)
    newPage = newPage.clamp(1, maxPage);

    // If we were on the comments page, stay on the comments page
    if (_wasOnCommentsPage) {
      page = maxPage + 1;
    } else {
      page = newPage;
    }
  }
}

abstract mixin class _VolumeListener {
  bool toNextPage();

  bool toPrevPage();

  bool toNextChapter();

  bool toPrevChapter({bool toLastPage = false});

  VolumeListener? volumeListener;

  void onDown() {
    if (!toNextPage()) {
      toNextChapter();
    }
  }

  void onUp() {
    if (!toPrevPage()) {
      toPrevChapter(toLastPage: true);
    }
  }

  void handleVolumeEvent() {
    if (!App.isAndroid) {
      // Currently only support Android
      return;
    }
    if (volumeListener != null) {
      volumeListener?.cancel();
    }
    volumeListener = VolumeListener(onDown: onDown, onUp: onUp)..listen();
  }

  void stopVolumeEvent() {
    if (volumeListener != null) {
      volumeListener?.cancel();
      volumeListener = null;
    }
  }
}

mixin _ReaderLocation on State<Reader> {
  /// Persists any pending reading progress immediately. Implemented by
  /// [_ReaderState], which owns the debounce timer and the [History] record.
  void flushPendingHistory();

  int _page = 1;
  int? _pendingPage;

  /// Flag to indicate that the page should jump to the last page after images are loaded.
  bool _jumpToLastPageOnLoad = false;

  // Reading time tracking
  int _pageStartTime = 0;
  int _pagesRead = 0;
  int _totalReadingTime = 0;

  void startPageTimer() {
    _pageStartTime = DateTime.now().millisecondsSinceEpoch;
  }

  void stopPageTimer() {
    if (_pageStartTime > 0) {
      _totalReadingTime +=
          DateTime.now().millisecondsSinceEpoch - _pageStartTime;
      _pagesRead++;
      _pageStartTime = 0;
    }
  }

  int get estimatedRemainingSeconds {
    if (_pagesRead < 3 || _totalReadingTime <= 0) return -1;
    var avgMsPerPage = _totalReadingTime ~/ _pagesRead;
    var remainingPages = maxPage - page;
    return (avgMsPerPage * remainingPages) ~/ 1000;
  }

  int get page => _page;

  set page(int value) {
    stopPageTimer();
    _page = value;
    startPageTimer();
    onPageChanged();
  }

  int chapter = 1;

  int get maxPage;

  /// Total pages including chapter comments page (for internal page control).
  int get totalPages;

  int get maxChapter;

  bool get isLoading;

  String get cid;

  ComicType get type;

  void update();

  bool enablePageAnimation(String cid, ComicType type) => appdata.settings
      .getReaderSetting(cid, type.sourceKey, 'enablePageAnimation');

  _ImageViewController? _imageViewController;

  void onPageChanged();

  void setPage(int page) {
    // Prevent page change during animation
    if (_animationCount > 0 && _pendingPage != null && page != _pendingPage) {
      return;
    }
    this.page = page;
  }

  bool _validatePage(int page) {
    return page >= 1 && page <= totalPages;
  }

  /// Returns true if the page is changed
  bool toNextPage() {
    return toPage(page + 1);
  }

  /// Returns true if the page is changed
  bool toPrevPage() {
    return toPage(page - 1);
  }

  int _animationCount = 0;

  Timer? _animationTimer;

  bool toPage(int page) {
    if (_validatePage(page)) {
      if (page == this.page && page != 1 && page != totalPages) {
        return false;
      }
      final hasAnimation = enablePageAnimation(cid, type);
      if (hasAnimation) {
        _pendingPage = page;
        _animationCount = 0;
        _animationCount++;
        _animationTimer?.cancel();
        update();
        (_imageViewController?.animateToPage(page) ?? Future.value()).then((_) {
          if (!mounted) return;
          _animationCount--;
          if (_pendingPage == page) {
            _pendingPage = null;
          }
          update();
        });
        _animationTimer = Timer(const Duration(seconds: 3), () {
          if (!mounted) return;
          if (_animationCount > 0) {
            _animationCount = 0;
            _pendingPage = null;
            update();
          }
        });
      } else {
        this.page = page;
        update();
        // 切章加载期间旧的控制器已经 dispose（两个模式 dispose 里会把自己从
        // _imageViewController 摘掉），这里必须判空，否则对已销毁的
        // PageController 取 position 会抛 StateError。
        _imageViewController?.toPage(page);
      }
      return true;
    }
    return false;
  }

  bool get isPageAnimating => _animationCount > 0;

  bool _validateChapter(int chapter) {
    return chapter >= 1 && chapter <= maxChapter;
  }

  /// Returns true if the chapter is changed
  bool toNextChapter() {
    return toChapter(chapter + 1);
  }

  /// Returns true if the chapter is changed
  /// If [toLastPage] is true, the page will be set to the last page of the previous chapter.
  bool toPrevChapter({bool toLastPage = false}) {
    return toChapter(chapter - 1, toLastPage: toLastPage);
  }

  bool toChapter(int c, {bool toLastPage = false}) {
    if (_validateChapter(c) && !isLoading) {
      // Flush the *current* chapter's progress before switching: `page = 1`
      // below synchronously calls `updateHistory()` with the new `chapter`
      // already assigned but `images` still holding the previous chapter's
      // list, which pairs the new chapter with the old page count.
      flushPendingHistory();
      maybeAutoDeleteReadChapter();
      chapter = c;
      page = 1;
      _jumpToLastPageOnLoad = toLastPage;
      update();
      return true;
    }
    return false;
  }

  void maybeAutoDeleteReadChapter();

  Timer? autoPageTurningTimer;

  void autoPageTurning(String cid, ComicType type) {
    if (autoPageTurningTimer != null) {
      autoPageTurningTimer!.cancel();
      autoPageTurningTimer = null;
    } else {
      int interval = appdata.settings.getReaderSetting(
        cid,
        type.sourceKey,
        'autoPageTurningInterval',
      );
      if (interval < 1) interval = 5;
      autoPageTurningTimer = Timer.periodic(Duration(seconds: interval), (_) {
        if (page == maxPage) {
          autoPageTurningTimer!.cancel();
        }
        toNextPage();
      });
    }
  }
}

mixin class _ReaderWindow {
  bool isFullscreen = false;

  late WindowFrameController windowFrame;

  bool _isInit = false;

  void initReaderWindow() {
    if (!App.isDesktop || _isInit) return;
    windowFrame = WindowFrame.of(App.rootContext);
    windowFrame.addCloseListener(onWindowClose);
    _isInit = true;
  }

  void fullscreen() async {
    if (!App.isDesktop) return;
    await windowManager.hide();
    await windowManager.setFullScreen(!isFullscreen);
    await windowManager.show();
    isFullscreen = !isFullscreen;
    WindowFrame.of(App.rootContext).setWindowFrame(!isFullscreen);
  }

  bool onWindowClose() {
    if (Navigator.of(App.rootContext).canPop()) {
      Navigator.of(App.rootContext).pop();
      return false;
    } else {
      return true;
    }
  }

  void disposeReaderWindow() {
    if (!App.isDesktop) return;
    windowFrame.removeCloseListener(onWindowClose);
  }
}

enum ReaderMode {
  galleryLeftToRight('galleryLeftToRight'),
  galleryRightToLeft('galleryRightToLeft'),
  galleryTopToBottom('galleryTopToBottom'),
  continuousTopToBottom('continuousTopToBottom'),
  continuousLeftToRight('continuousLeftToRight'),
  continuousRightToLeft('continuousRightToLeft');

  final String key;

  bool get isGallery => key.startsWith('gallery');

  bool get isContinuous => key.startsWith('continuous');

  const ReaderMode(this.key);

  static ReaderMode fromKey(String key) {
    for (var mode in values) {
      if (mode.key == key) {
        return mode;
      }
    }
    return galleryLeftToRight;
  }
}

abstract interface class _ImageViewController {
  void toPage(int page);

  Future<void> animateToPage(int page);

  void handleDoubleTap(Offset location);

  void handleLongPressDown(Offset location);

  void handleLongPressUp(Offset location);

  void handleKeyEvent(KeyEvent event);

  /// Returns true if the event is handled.
  bool handleOnTap(Offset location);

  Future<Uint8List?> getImageByOffset(Offset offset);

  String? getImageKeyByOffset(Offset offset);
}
