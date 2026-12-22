part of 'reader.dart';

class _ReaderImages extends StatefulWidget {
  const _ReaderImages({super.key});

  @override
  State<_ReaderImages> createState() => _ReaderImagesState();
}

class _ReaderImagesState extends State<_ReaderImages> {
  String? error;

  bool inProgress = false;

  late _ReaderState reader;

  @override
  void initState() {
    reader = context.reader;
    reader.isLoading = true;
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      load();
    });
  }

  @override
  void dispose() {
    // Cancel loading before super.dispose() — Flutter requires cleanup
    // before the State is detached from the element tree.
    ImageDownloader.cancelAllLoadingImages();
    super.dispose();
  }

  /// Handle jumping to last page when _jumpToLastPageOnLoad is true
  void _handleJumpToLastPage() {
    if (reader._jumpToLastPageOnLoad) {
      reader._page = reader.maxPage;
      reader._jumpToLastPageOnLoad = false;
    }
  }

  /// 对外入口：整段加载都包在 try 里。
  ///
  /// 网络分支的 `await loadPages(...)` 之前原本没有任何兜底：源脚本抛异常 /
  /// JS 引擎超时时 Future 带着错误结束，`inProgress` 与 `reader.isLoading`
  /// 永远停在 true —— 界面卡在转圈，错误页和重试按钮永远不会出现，切章又被
  /// `!isLoading` 挡住，用户只能退出阅读器。
  void load() async {
    if (inProgress) return;
    try {
      await _load();
    } catch (e, s) {
      Log.error("Load chapter images", "$e\n$s");
      if (!mounted) return;
      setState(() {
        error = friendlyError(e);
        reader.isLoading = false;
        inProgress = false;
      });
      context.readerScaffold.update();
    }
  }

  Future<void> _load() async {
    // 预取命中：直接上屏，省掉一次网络往返（真·无感续章的关键）。
    final preloaded = _takePreloadedChapter(
      reader.type,
      reader.cid,
      reader.chapter,
    );
    if (preloaded != null) {
      reader.images = preloaded;
      reader.isLoading = false;
      inProgress = false;
      _handleJumpToLastPage();
      Future.microtask(() {
        reader.updateHistory();
      });
      if (mounted) {
        setState(() {});
        // dispose() 里的 cancelAllLoadingImages() 可能在切章瞬间把预热的请求
        // 掐掉，这里补投开头几张，保证切过去立刻有图。
        final preCount =
            (reader.readerSetting("preloadImageCount") as num?)?.toInt() ?? 4;
        final n = math.min(preCount + 1, preloaded.length);
        for (var i = 1; i <= n; i++) {
          _preDownloadImage(i, context);
        }
        context.readerScaffold.update();
      }
      return;
    }
    inProgress = true;
    if (reader.type == ComicType.local ||
        (LocalManager().isDownloaded(
          reader.cid,
          reader.type,
          reader.chapter,
          reader.widget.chapters,
        ))) {
      try {
        var images = await LocalManager().getImages(
          reader.cid,
          reader.type,
          reader.chapter,
        );
        if (!mounted) return;
        setState(() {
          reader.images = images;
          reader.isLoading = false;
          inProgress = false;
          _handleJumpToLastPage();
          Future.microtask(() {
            reader.updateHistory();
          });
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          error = friendlyError(e);
          reader.isLoading = false;
          inProgress = false;
        });
      }
    } else {
      var cp = reader.widget.chapters?.ids.elementAtOrNull(reader.chapter - 1);
      final loadPages = reader.type.comicSource?.loadComicPages;
      if (loadPages == null) {
        // No source loader: try offline favorites before giving up.
        if (!mounted) return;
        if (await _tryLoadOfflineFavorites()) {
          if (!mounted) return;
          context.readerScaffold.update();
          return;
        }
        setState(() {
          error = "Source does not implement loadComicPages";
          reader.isLoading = false;
          inProgress = false;
        });
        return;
      }
      var res = await loadPages(reader.widget.cid, cp);
      if (!mounted) return;
      if (res.error) {
        // Network chapter load failed (e.g. offline). If opened from an image
        // favorite, fall back to the locally-stored favorited pages so the
        // cached images stay readable. Otherwise the error is surfaced as
        // before.
        if (await _tryLoadOfflineFavorites()) {
          if (!mounted) return;
          context.readerScaffold.update();
          return;
        }
        setState(() {
          error = res.errorMessage;
          reader.isLoading = false;
          inProgress = false;
        });
      } else {
        final images = res.data;
        if (images.isEmpty) {
          // 源「成功」返回空数组：继续按正常章节渲染，会得到一个 0 页的
          // 阅读器 —— 进度显示 1/1、怎么点都翻不动、也没有任何解释。当成
          // 错误态讲清楚，用户至少知道去换个源/重试。
          setState(() {
            error = "No images available".tl;
            reader.isLoading = false;
            inProgress = false;
          });
        } else {
          setState(() {
            reader.images = images;
            reader.isLoading = false;
            inProgress = false;
            _handleJumpToLastPage();
            Future.microtask(() {
              reader.updateHistory();
            });
          });
        }
      }
    }
    if (!mounted) return;
    context.readerScaffold.update();
  }

  /// When the network chapter load fails (e.g. offline) but this reader was
  /// opened from an image favorite, fall back to the locally-stored favorited
  /// pages so the cached images remain readable. Builds a per-page image-key
  /// list for the current chapter: favorited pages get their known imageKey
  /// (served offline via CacheManager), non-favorited pages are left empty and
  /// will show an error when reached (they were never cached). Returns true if
  /// a (partial) image list was built.
  Future<bool> _tryLoadOfflineFavorites() async {
    final fav = reader.widget.imageFavoritesComic;
    if (fav == null) return false;
    final epData = fav.imageFavoritesEp
        .where((e) => e.ep == reader.chapter)
        .firstOrNull;
    if (epData == null) return false;
    final images = List<String>.filled(epData.maxPage, "");
    for (final f in epData.imageFavorites) {
      if (f.page >= 1 && f.page <= epData.maxPage) {
        images[f.page - 1] = f.imageKey;
      }
    }
    if (!mounted) return false;
    setState(() {
      reader.images = images;
      reader.isLoading = false;
      inProgress = false;
      _handleJumpToLastPage();
      Future.microtask(() {
        reader.updateHistory();
      });
    });
    return true;
  }

  /// 自动条漫（Webtoon）识别入口：图片列表就绪后调用。幂等，同一章节只探测
  /// 一次 —— build 会在滚动、缩放等时机反复调用。
  ///
  /// 判据：国漫条漫单页通常远高于宽（高宽比 ≥ 2）。抽样前 3 张原始尺寸，
  /// 过半为长条就切竖向连续模式。只从**图集模式**切走：连续模式已经是用户
  /// 选好的滚动方向，图集模式虽也是分页，但把它当成默认入口来接管。
  void _maybeAutoDetectWebtoon() {
    final r = reader;
    final images = r.images;
    if (images == null || images.length < 2) return;
    if (r._autoWebtoonProbedChapter == r.chapter) return;
    if (!r.mode.isGallery) {
      // 已经是连续模式，没什么可切的；标记一下省掉后续判断。
      r._autoWebtoonProbedChapter = r.chapter;
      return;
    }
    final enabled =
        appdata.settings.getReaderSetting(
          r.cid,
          r.type.sourceKey,
          'autoDetectWebtoon',
        ) ??
        true;
    if (!enabled) {
      r._autoWebtoonProbedChapter = r.chapter;
      return;
    }
    // 先占位：探测要等图片解码，期间 build 会重复进入本方法。
    r._autoWebtoonProbedChapter = r.chapter;
    final cached = _ReaderState._autoWebtoonCache[r._webtoonCacheKey];
    if (cached == true) {
      // 这本漫画本进程内已判定为条漫，不必再抽样。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || reader.mode.isContinuous) return;
        setState(() {
          reader.mode = ReaderMode.continuousTopToBottom;
        });
        context.readerScaffold.update();
      });
      return;
    }
    if (cached == false) return;
    _probeWebtoon();
  }

  /// 抽样前几张图，判定是否为长条漫画并落到进程内缓存。
  Future<void> _probeWebtoon() async {
    final r = reader;
    final images = r.images;
    if (images == null || images.isEmpty) return;
    final sample = math.min(3, images.length);
    final ratios = <double>[];
    for (var i = 0; i < sample; i++) {
      final ratio = await _probeImageAspect(i + 1);
      if (!mounted) return;
      if (ratio != null) ratios.add(ratio);
    }
    if (ratios.isEmpty) return;
    final isWebtoon = looksLikeWebtoon(ratios);
    _ReaderState._autoWebtoonCache[r._webtoonCacheKey] = isWebtoon;
    if (!isWebtoon || !mounted) return;
    if (reader.mode == ReaderMode.continuousTopToBottom) return;
    setState(() {
      reader.mode = ReaderMode.continuousTopToBottom;
    });
    context.readerScaffold.update();
  }

  /// 读取单页图片的原始高宽比。
  ///
  /// 必须复用渲染用的 [ReaderImageProvider]：源站普遍校验 Referer，
  /// 用裸 HTTP 探测只会拿到 403。`enableResize: false` 取原始尺寸。
  Future<double?> _probeImageAspect(int page) {
    final r = reader;
    final images = r.images;
    if (images == null || page < 1 || page > images.length) {
      return Future<double?>.value();
    }
    final provider = ReaderImageProvider(
      images[page - 1],
      r.type.comicSource?.key,
      r.cid,
      r.eid,
      r.page,
      enableResize: false,
      autoCropEnabled: r.readerSetting('autoCropBorders') == true,
    );
    final completer = Completer<double?>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late ImageStreamListener listener;
    void finish(double? value) {
      if (completer.isCompleted) return;
      stream.removeListener(listener);
      completer.complete(value);
    }

    listener = ImageStreamListener((info, _) {
      final width = info.image.width;
      finish(width <= 0 ? null : info.image.height / width);
    }, onError: (_, __) => finish(null));
    stream.addListener(listener);
    return completer.future.timeout(
      const Duration(seconds: 8),
      onTimeout: () {
        finish(null);
        return null;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (reader.isLoading) {
      // 整章图片列表加载：空间充裕，用横构图的爬行人物（位置即进度）。
      return const Center(child: KcChibiCrawlLoading(charWidth: 150));
    } else if (error != null) {
      return GestureDetector(
        onTap: () {
          context.readerScaffold.openOrClose();
        },
        child: SizedBox.expand(
          child: NetworkError(
            message: error!,
            retry: () {
              setState(() {
                reader.isLoading = true;
                error = null;
              });
              load();
            },
          ),
        ),
      );
    } else {
      _maybeAutoDetectWebtoon();
      if (reader.mode.isGallery) {
        var showComments =
            appdata.settings.getReaderSetting(
              reader.cid,
              reader.type.sourceKey,
              'showChapterComments',
            ) ==
            true;
        var showCommentsAtEnd =
            appdata.settings.getReaderSetting(
              reader.cid,
              reader.type.sourceKey,
              'showChapterCommentsAtEnd',
            ) ==
            true;
        return _GalleryMode(
          key: Key(
            '${reader.mode.key}_${reader.imagesPerPage}_${showComments}_$showCommentsAtEnd',
          ),
        );
      } else {
        return _ContinuousMode(key: Key(reader.mode.key));
      }
    }
  }
}
