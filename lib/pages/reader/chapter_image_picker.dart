part of 'reader.dart';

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
  final String? comicTitle;
  final int? chapter;

  const _ChapterImagePickerPage({
    required this.images,
    required this.sourceKey,
    required this.cid,
    required this.eid,
    required this.currentPage,
    this.title = "Select Cover",
    this.allowSelectAll = false,
    this.comicTitle,
    this.chapter,
  });

  @override
  State<_ChapterImagePickerPage> createState() =>
      _ChapterImagePickerPageState();
}

class _ChapterImagePickerPageState extends State<_ChapterImagePickerPage> {
  /// Cache futures so FutureBuilder doesn't re-fetch on every rebuild.
  final Map<int, Future<Uint8List?>> _futures = {};
  bool _isLoadingFull = false;
  int _batchDone = 0;
  int _batchTotal = 0;
  bool _batchCancelled = false;

  /// Multi-select mode (only used when [widget.allowSelectAll] is true).
  final Set<int> _selected = {};

  @override
  void initState() {
    super.initState();
    // 多选分享默认预勾选当前正在阅读的那一页：只想分享当前页时点一次「分享」即可。
    if (widget.allowSelectAll &&
        widget.currentPage >= 0 &&
        widget.currentPage < widget.images.length) {
      _selected.add(widget.currentPage);
    }
  }

  String _buildOutputFileName(int index, String ext) {
    final base = safeShareFileName(
      (widget.comicTitle != null && widget.comicTitle!.trim().isNotEmpty)
          ? widget.comicTitle!
          : widget.cid,
    );
    final epPart = widget.chapter != null ? '_EP${widget.chapter}' : '';
    return '$base${epPart}_P${index + 1}$ext';
  }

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
      } catch (e) {
        Log.warning("Reader", "Failed to read cached picker image: $e");
      }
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
        } catch (e) {
          Log.warning("Reader", "Failed to read local picker image $imageKey: $e");
        }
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
    setState(() {
      _isLoadingFull = true;
      _batchDone = 0;
      _batchTotal = indices.length;
      _batchCancelled = false;
    });
    try {
      final shareDir = await Share.prepareShareTempDir();
      final paths = <String>[];
      final mimes = <String>[];
      for (final i in indices) {
        if (_batchCancelled || !mounted) return;
        // Prefer an already-in-memory image; fall back to cache, then a single
        // on-demand download — only for the pages the user actually selected.
        Uint8List? data = _loadedImages[i];
        data ??= await _loadImage(i);
        if (data == null) {
          await _loadOnDemand(i, autoSelect: false, silent: true);
          data = _loadedImages[i];
        }
        if (_batchCancelled || !mounted) return;
        if (mounted) {
          setState(() => _batchDone++);
        }
        if (data == null) continue;
        // 带上图片地址兜底：部分格式（AVIF/HEIC 等）头部识别不出时会退到
        // URL 扩展名，避免生成没有后缀、接收方当文件处理的名字。
        final hint = i < widget.images.length ? widget.images[i] : null;
        final type = detectFileType(data, nameHint: hint);
        final name = _buildOutputFileName(i, type.ext);
        final file = File(FilePath.join(shareDir, name));
        await file.writeAsBytes(data);
        paths.add(file.path);
        mimes.add(type.mime);
        // 写完就丢：_loadedImages 里的字节不会再被这个页面用到，避免中低端机 OOM。
        _loadedImages.remove(i);
      }
      if (!mounted || _batchCancelled) return;
      if (paths.isEmpty) {
        showToast(message: "No images available".tl, context: context);
        return;
      }
      Navigator.of(context).pop(_ImagePickerResult(paths: paths, mimes: mimes));
    } catch (e) {
      if (mounted && !_batchCancelled) {
        showToast(message: "Failed to load images".tl, context: context);
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingFull = false;
          _batchDone = 0;
          _batchTotal = 0;
        });
      }
    }
  }

  /// 批量保存选中的图片：单张走系统保存对话框，多张选一次目录后顺序落盘。
  Future<void> _saveSelected() async {
    final indices = _selected.toList()..sort();
    if (indices.isEmpty) {
      showToast(message: "Select at least one page".tl, context: context);
      return;
    }
    if (indices.length == 1) {
      final i = indices.first;
      setState(() {
        _isLoadingFull = true;
        _batchDone = 0;
        _batchTotal = 1;
        _batchCancelled = false;
      });
      try {
        Uint8List? data = _loadedImages[i];
        data ??= await _loadImage(i);
        if (data == null) {
          await _loadOnDemand(i, autoSelect: false, silent: true);
          data = _loadedImages[i];
        }
        if (!mounted || _batchCancelled) return;
        if (data == null) {
          showToast(message: "Failed to load image".tl, context: context);
          return;
        }
        final hint = i < widget.images.length ? widget.images[i] : null;
        final type = detectFileType(data, nameHint: hint);
        final name = _buildOutputFileName(i, type.ext);
        setState(() => _isLoadingFull = false);
        await saveFile(data: data, filename: name);
      } finally {
        if (mounted) {
          setState(() {
            _isLoadingFull = false;
            _batchDone = 0;
            _batchTotal = 0;
          });
        }
      }
      return;
    }

    final dir = await DirectoryPicker().pickDirectory();
    if (dir == null || !mounted) return;
    setState(() {
      _isLoadingFull = true;
      _batchDone = 0;
      _batchTotal = indices.length;
      _batchCancelled = false;
    });
    int savedCount = 0;
    int failedCount = 0;
    final savedPaths = <String>[];
    try {
      for (final i in indices) {
        if (_batchCancelled || !mounted) break;
        Uint8List? data;
        try {
          data = _loadedImages[i];
          data ??= await _loadImage(i);
          if (data == null) {
            await _loadOnDemand(i, autoSelect: false, silent: true);
            data = _loadedImages[i];
          }
        } catch (e) {
          Log.warning("Reader", "Failed to load image #$i for batch save: $e");
        }
        if (_batchCancelled || !mounted) break;
        if (mounted) {
          setState(() => _batchDone++);
        }
        if (data == null) {
          failedCount++;
          continue;
        }
        try {
          final hint = i < widget.images.length ? widget.images[i] : null;
          final type = detectFileType(data, nameHint: hint);
          final name = _buildOutputFileName(i, type.ext);
          final outPath = FilePath.join(dir.path, name);
          await File(outPath).writeAsBytes(data);
          savedCount++;
          savedPaths.add(outPath);
        } catch (e) {
          failedCount++;
          Log.warning("Reader", "Failed to write image #$i to ${dir.path}: $e");
        } finally {
          _loadedImages.remove(i);
        }
      }
      if (savedPaths.isNotEmpty) {
        await scanMediaFiles(savedPaths);
      }
      if (mounted && !_batchCancelled) {
        if (savedCount > 0 && failedCount == 0) {
          showToast(
            message: "Saved @count images".tlParams({"count": savedCount}),
            context: context,
          );
        } else if (savedCount > 0 && failedCount > 0) {
          showToast(
            message: "Saved @saved images, @failed failed".tlParams({
              "saved": savedCount,
              "failed": failedCount,
            }),
            context: context,
          );
        } else if (failedCount > 0) {
          showToast(message: "Failed to save images".tl, context: context);
        }
      }
    } catch (e) {
      Log.warning("Reader", "Batch save failed: $e");
      if (mounted && !_batchCancelled) {
        showToast(message: "Failed to save images".tl, context: context);
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingFull = false;
          _batchDone = 0;
          _batchTotal = 0;
        });
      }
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
    final appTheme = Theme.of(context);
    final isDark = appTheme.brightness == Brightness.dark;
    final pageBg = isDark ? kcReaderHudBg : appTheme.colorScheme.surface;
    final pageFg = isDark ? Colors.white : appTheme.colorScheme.onSurface;
    final ThemeData pickerTheme;
    if (isDark) {
      final baseDark = ThemeData.dark(useMaterial3: true);
      pickerTheme = baseDark.copyWith(
        scaffoldBackgroundColor: kcReaderHudBg,
        colorScheme: baseDark.colorScheme.copyWith(
          primary: kcIsAmoled() ? kcDarkForeground : kcBrandColorOnDark,
          surface: kcReaderHudBg,
          surfaceContainerLow: Color.alphaBlend(
            Colors.white.withValues(alpha: 0.08),
            kcReaderHudBg,
          ),
          surfaceContainer: Color.alphaBlend(
            Colors.white.withValues(alpha: 0.10),
            kcReaderHudBg,
          ),
          surfaceContainerHigh: kcReaderHudBg,
          surfaceContainerHighest: Color.alphaBlend(
            Colors.white.withValues(alpha: 0.14),
            kcReaderHudBg,
          ),
          onSurface: Colors.white,
          onSurfaceVariant: Colors.white.withValues(alpha: 0.72),
        ),
      );
    } else {
      pickerTheme = appTheme;
    }
    return Theme(
      data: pickerTheme,
      child: Scaffold(
        backgroundColor: pageBg,
        appBar: AppBar(
          backgroundColor: pageBg,
          foregroundColor: pageFg,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: Tooltip(
            message: "Back".tl,
            child: IconButton(
              icon: KcIcon(
                Symbols.arrow_back_rounded,
                size: kcBackIconSize,
                color: pageFg,
              ),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          title: Text(
            widget.title,
            style: TextStyle(
              fontSize: kcAppbarTitle,
              fontWeight: FontWeight.w600,
              color: pageFg,
            ),
          ),
          actions: [
            if (widget.allowSelectAll) ...[
              TextButton(
                onPressed: () => setState(() {
                  _selected.clear();
                  // currentPage 可能因章节内容变化越界（initState 已校验过一次）。
                  if (widget.currentPage >= 0 &&
                      widget.currentPage < widget.images.length) {
                    _selected.add(widget.currentPage);
                  }
                }),
                style: TextButton.styleFrom(
                  foregroundColor: pageFg,
                  padding: const EdgeInsets.symmetric(horizontal: kcSpaceSm),
                  minimumSize: const Size(0, kcMinTapTarget),
                ),
                child: Text(
                  "Current".tl,
                  style: TextStyle(
                    fontSize: kcCaption,
                    fontWeight:
                        _selected.length == 1 &&
                            _selected.contains(widget.currentPage)
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color:
                        _selected.length == 1 &&
                            _selected.contains(widget.currentPage)
                        ? kcBrandAdaptive(context)
                        : pageFg.withValues(alpha: 0.84),
                  ),
                ),
              ),
              TextButton(
                onPressed: () => setState(() {
                  if (_selected.length == widget.images.length) {
                    _selected.clear();
                  } else {
                    _selected
                      ..clear()
                      ..addAll(List.generate(widget.images.length, (i) => i));
                  }
                }),
                style: TextButton.styleFrom(
                  foregroundColor: pageFg,
                  padding: const EdgeInsets.symmetric(horizontal: kcSpaceSm),
                  minimumSize: const Size(0, kcMinTapTarget),
                ),
                child: Text(
                  _selected.length == widget.images.length
                      ? "Clear".tl
                      : "Select All".tl,
                  style: TextStyle(
                    fontSize: kcCaption,
                    fontWeight: FontWeight.w500,
                    color: pageFg.withValues(alpha: 0.84),
                  ),
                ),
              ),
              if (_selected.isNotEmpty)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.only(right: kcSpaceSm),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: kcSpaceSm,
                        vertical: kcSpaceXs,
                      ),
                      decoration: BoxDecoration(
                        color: pageFg.withValues(alpha: isDark ? 0.12 : 0.08),
                        borderRadius: BorderRadius.circular(kcPillRadius),
                      ),
                      child: Text(
                        "@count/@total".tlParams({
                          "count": _selected.length,
                          "total": widget.images.length,
                        }),
                        style: TextStyle(
                          fontSize: kcCaption,
                          fontWeight: FontWeight.w600,
                          color: pageFg,
                          fontFeatures: const [FontFeature.tabularFigures()],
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
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const KcChibiCrawlLoading(
                        charWidth: 110,
                        color: Colors.white,
                      ),
                      if (_batchTotal > 0) ...[
                        const SizedBox(height: kcSpaceSm),
                        Text(
                          "Preparing @done/@total".tlParams({
                            "done": _batchDone,
                            "total": _batchTotal,
                          }),
                          style: const TextStyle(
                            fontSize: kcBody,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                      const SizedBox(height: kcSpaceMd),
                      Material(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(kcPillRadius),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => setState(() => _batchCancelled = true),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: kcSpaceLg,
                              vertical: kcSpaceSm,
                            ),
                            child: Text(
                              "Cancel".tl,
                              style: const TextStyle(
                                fontSize: kcBody,
                                fontWeight: FontWeight.w500,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tileFg = isDark ? Colors.white : Theme.of(context).colorScheme.onSurface;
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
                color: tileFg.withValues(alpha: selected ? 0.28 : 0.12),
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
                    errorBuilder: (_, __, ___) => ColoredBox(
                      color: tileFg.withValues(alpha: 0.06),
                      child: Center(
                        child: KcIcon(
                          Symbols.broken_image_rounded,
                          size: 22,
                          color: tileFg.withValues(alpha: 0.45),
                        ),
                      ),
                    ),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tileFg = isDark ? Colors.white : Theme.of(context).colorScheme.onSurface;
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
              color: tileFg.withValues(alpha: selected ? 0.10 : 0.06),
              border: Border.all(
                color: tileFg.withValues(alpha: selected ? 0.28 : 0.12),
                width: kcHairline,
              ),
              borderRadius: BorderRadius.circular(kcCardRadius),
            ),
            child: Center(
              child: loading
                  ? KcInlineSpinner(size: 16, color: tileFg)
                  : Text(
                      "${index + 1}",
                      style: TextStyle(
                        fontSize: kcSubtitle,
                        color: tileFg.withValues(alpha: 0.50),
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
        style: TextStyle(
          color: kcOnAccent(context),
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
          color: kcIsAmoled() ? Colors.black : kcOnAccent(context),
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
                ? kcOnAccent(context)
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
              // 选区控制（当前页 / 全选）已移至顶栏，底部浮岛只留核心动作，
              // 确保主按钮「分享 (N)」始终有充裕空间，不再被挤成「分...」。
              if (count == 1) ...[
                quickChip(
                  label: "Cover".tl,
                  onTap: _setCoverSelected,
                ),
                const SizedBox(width: kcSpaceSm),
              ],
              if (canShare) ...[
                quickChip(
                  label: "Save".tl,
                  onTap: _saveSelected,
                ),
                const SizedBox(width: kcSpaceSm),
              ],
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
                            ? kcOnAccent(context)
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
