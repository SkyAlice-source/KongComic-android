import 'dart:isolate';

import 'package:material_ui/material_ui.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/components/quick_search.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/appdata.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/comic_type.dart';
import 'package:kong_comic/foundation/history.dart';
import 'package:kong_comic/foundation/local.dart';
import 'package:kong_comic/foundation/listen_mixin.dart';
import 'package:kong_comic/foundation/log.dart';
import 'package:kong_comic/pages/comic_details_page/comic_page.dart';
import 'package:kong_comic/pages/downloading_page.dart';
import 'package:kong_comic/pages/favorites/favorites_page.dart';
import 'package:kong_comic/utils/cbz.dart';
import 'package:kong_comic/utils/import_comic.dart';
import 'package:kong_comic/utils/epub.dart';
import 'package:kong_comic/utils/io.dart';
import 'package:kong_comic/utils/pdf.dart';
import 'package:kong_comic/utils/translations.dart';
import 'package:zip_flutter/zip_flutter.dart';
import 'package:url_launcher/url_launcher_string.dart';

class LocalComicsPage extends StatefulWidget {
  const LocalComicsPage({super.key});

  @override
  State<LocalComicsPage> createState() => _LocalComicsPageState();
}

class _LocalComicsPageState extends State<LocalComicsPage>
    with AutoListenMixin {
  late LocalSortType sortType;

  bool multiSelectMode = false;

  Map<LocalComic, bool> selectedComics = {};

  /// Comics currently loaded by the paginated grid.
  /// Updated via [onLoadedComicsChanged] callback.
  List<LocalComic> _loadedComics = [];

  /// GlobalKey to access the paginated grid's state for refresh.
  final _gridKey = GlobalKey<PaginatedSliverGridComicsState>();

  /// Page loader for PaginatedSliverGridComics.
  /// 搜索统一走速搜浮层（搜到即点开阅读器），网格自身只按当前排序分页，
  /// 不再因为关键词切换整份数据源重建。
  Future<List<Comic>> _loadPage(int offset, int limit) async {
    return LocalManager().getComicsPaginated(
      sortType,
      limit: limit,
      offset: offset,
    );
  }

  int _lastLibraryVersion = 0;

  void update() {
    _gridKey.currentState?.refresh();
  }

  @override
  void initState() {
    var sort = appdata.implicitData["local_sort"] ?? "name";
    sortType = LocalSortType.fromString(sort);
    _lastLibraryVersion = LocalManager().libraryVersion;
    listen(LocalManager(), _onLocalManagerChanged);
    super.initState();
  }

  /// 仅当本地漫画列表版本号变化（增删改/目录切换）时刷新下方分页网格；
  /// 下载队列变动只局部刷新顶部「下载管理」进度卡，避免反复重建整页封面。
  void _onLocalManagerChanged() {
    final currentVersion = LocalManager().libraryVersion;
    if (currentVersion != _lastLibraryVersion) {
      _lastLibraryVersion = currentVersion;
      update();
    } else if (mounted) {
      setState(() {});
    }
  }

  String _sortLabel(LocalSortType t) => switch (t) {
    LocalSortType.name => "Name".tl,
    LocalSortType.timeAsc => "Date".tl,
    LocalSortType.timeDesc => "Date Desc".tl,
  };

  /// Clash 风格 22dp 纯白「下载管理」进度卡：任务数实心红胶囊 + 实时进度条。
  Widget _buildDownloadEntry() {
    final cs = Theme.of(context).colorScheme;
    final tasks = LocalManager().downloadingTasks;
    final count = tasks.length;
    final activeTask = count > 0 ? tasks.first : null;

    Widget buildCardContent() {
      final double? progress = activeTask?.progress.clamp(0.0, 1.0);
      return Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: kcAccentSurface(context, alpha: 0.12),
                    borderRadius: BorderRadius.circular(kcCardRadius),
                  ),
                  child: Center(
                    child: KcIcon(Symbols.download_rounded, size: 19, color: kcBrandAdaptive(context)),
                  ),
                ),
                const SizedBox(width: kcSpaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        "Downloads".tl,
                        style: TextStyle(
                          fontSize: kcBody,
                          fontWeight: FontWeight.w700,
                          color: cs.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        // 队列为空时不能显示 "Downloading"：下载全部完成后
                        // 这里会一直挂着「下载中」，进下载页却是「没有正在
                        // 进行的下载」，两处对不上，看起来像任务卡住了。
                        activeTask?.title ?? "No active downloads".tl,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: kcCaption,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: kcSpaceSm),
                if (count > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: kcAccentColor(context),
                      borderRadius: BorderRadius.circular(kcPillRadius),
                    ),
                    child: Text(
                      "$count",
                      style: TextStyle(
                        fontSize: kcCaption,
                        fontWeight: FontWeight.w700,
                        color: kcOnAccent(context),
                      ),
                    ),
                  )
                else
                  KcIcon(Symbols.chevron_right_rounded, size: 16, color: cs.onSurfaceVariant),
              ],
            ),
            if (count > 0) ...[
              const SizedBox(height: kcSpaceMd),
              ClipRRect(
                borderRadius: BorderRadius.circular(kcPillRadius),
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: progress),
                  duration: kcReduceMotion(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  builder: (context, val, _) => LinearProgressIndicator(
                    value: val,
                    minHeight: 4,
                    backgroundColor: cs.surface,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      kcBrandAdaptive(context),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(kcSpaceLg, kcSpaceSm, kcSpaceLg, kcSpaceMd),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(kcRadius22),
          boxShadow: kcClashCardShadow(context),
        ),
        child: Material(
          color: kcTonalCard(context),
          borderRadius: BorderRadius.circular(kcRadius22),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => showPopUpWidget(context, const DownloadingPage()),
            child: activeTask != null
                ? AnimatedBuilder(
                    animation: activeTask,
                    builder: (_, _) => buildCardContent(),
                  )
                : buildCardContent(),
          ),
        ),
      ),
    );
  }

  Future<void> _onImportPressed() async {
    final result = await _showImportChooser();
    if (result == null) return;
    if (result == 'cbz') {
      await const ImportComic().cbz();
    } else if (result == 'multiCbz') {
      await const ImportComic().multipleCbz();
    } else if (result == 'folder') {
      await const ImportComic().directory(false);
    }
    if (!mounted) return;
    setState(() {});
  }

  /// 本地书架统计与操作行：左侧作品数，右侧导入胶囊 + 排序胶囊（单手直达，
  /// 去掉顶栏与本行/下载卡重复的排序和下载图标）。
  Widget _buildShelfHeader() {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(kcSpaceLg, 0, kcSpaceLg, kcSpaceSm),
      child: Row(
        children: [
          Text(
            "${"Local".tl} · ${LocalManager().count}",
            style: TextStyle(
              fontSize: kcCaption,
              fontWeight: FontWeight.w600,
              color: cs.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const Spacer(),
          Material(
            color: cs.surfaceContainerLow,
            shape: StadiumBorder(
              side: BorderSide(color: kcTonalBorder(context), width: kcHairline),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _onImportPressed,
              child: Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: kcSpaceMd),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    KcIcon(
                      Symbols.add_rounded,
                      size: 15,
                      color: cs.onSurface,
                    ),
                    const SizedBox(width: kcSpaceXs),
                    Text(
                      "Import".tl,
                      style: TextStyle(
                        fontSize: kcCaption,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: kcSpaceSm),
          Material(
            color: cs.surfaceContainerLow,
            shape: StadiumBorder(
              side: BorderSide(color: kcTonalBorder(context), width: kcHairline),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: sort,
              child: Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: kcSpaceMd),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _sortLabel(sortType),
                      style: TextStyle(
                        fontSize: kcCaption,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 2),
                    KcIcon(
                      Symbols.keyboard_arrow_down_rounded,
                      size: 13,
                      color: cs.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void sort() {
    // 参考式样弹窗：大圆角卡 + 红色单选圈 + 右下胶囊「确认」。
    // 旧版是 showGeneralDialog + 原生 RadioListTile + Button.filled，
    // 与图片收藏排序 / 收藏筛选各写一套外观；现在统一到 KcChoiceDialog。
    showKcRadioDialog<LocalSortType>(
      context: context,
      title: "Sort".tl,
      initial: sortType,
      options: [
        (value: LocalSortType.name, label: "Name".tl),
        (value: LocalSortType.timeAsc, label: "Date".tl),
        (value: LocalSortType.timeDesc, label: "Date Desc".tl),
      ],
    ).then((picked) {
      if (picked == null || !mounted) return;
      sortType = picked;
      appdata.implicitData["local_sort"] = picked.value;
      appdata.writeImplicitData();
      update();
    });
  }

  Widget buildMultiSelectMenu() {
    return MenuButton(
      entries: [
        MenuEntry(
          icon: KcIcon(Symbols.delete_rounded, size: 18),
          text: "Delete".tl,
          onClick: () {
            deleteComics(selectedComics.keys.toList()).then((value) {
              // 删除（含弹确认框）期间页面可能已被关闭。
              if (!mounted) return;
              if (value) {
                setState(() {
                  multiSelectMode = false;
                  selectedComics.clear();
                });
              }
            });
          },
        ),
        MenuEntry(
          icon: KcIcon(Symbols.favorite_rounded, size: 18),
          text: "Add to favorites".tl,
          onClick: () {
            addFavorite(selectedComics.keys.toList());
          },
        ),
        if (selectedComics.length == 1)
          MenuEntry(
            icon: KcIcon(Symbols.folder_open_rounded, size: 18),
            text: "Open Folder".tl,
            onClick: () {
              openComicFolder(selectedComics.keys.first);
            },
          ),
        if (selectedComics.length == 1)
          MenuEntry(
            icon: KcIcon(Symbols.book_2_rounded, size: 18),
            text: "View Detail".tl,
            onClick: () {
              context.to(
                () => ComicPage(
                  id: selectedComics.keys.first.id,
                  sourceKey: selectedComics.keys.first.sourceKey,
                ),
              );
            },
          ),
        if (selectedComics.isNotEmpty)
          ...exportActions(selectedComics.keys.toList()),
      ],
    );
  }

  void selectAll() {
    // Load all comics for selection. This is a one-time operation
    // triggered by the user, not in the scroll path.
    final allComics = LocalManager().getComics(sortType);
    setState(() {
      selectedComics = allComics.asMap().map((k, v) => MapEntry(v, true));
    });
  }

  void deSelect() {
    setState(() {
      selectedComics.clear();
    });
  }

  void invertSelection() {
    setState(() {
      for (var v in _loadedComics) {
        if (selectedComics.containsKey(v)) {
          selectedComics.remove(v);
        } else {
          selectedComics[v] = true;
        }
      }
    });
  }

  /// 「导入」选择弹窗。
  ///
  /// 空目录页/工具栏的「+」都走这里，返回 `cbz` / `multiCbz` / `folder`（取消为 null）。
  ///
  /// 版式要点（2026-10-20 重做）：
  /// - 顶部改成「图标徽章 + 标题 + 说明」的富头部，不再放左上角 ×。纯选择弹窗里
  ///   点遮罩、按返回键都能退，× 只是第三个关闭入口，却把标题挤在左边、右侧空一片；
  ///   换成徽章后顶部有了视觉锚点，右侧由「取消」按钮收口。
  /// - 三个选项从裸 `ListTile` 改成带描边的卡片（图标块 + 主副标题 + 右箭头），
  ///   和「保存图片」「选择文件夹」等弹窗里的选项卡片语言一致，不再显得单薄。
  Future<String?> _showImportChooser() {
    return showDialog<String>(
      context: context,
      builder: (ctx) => ContentDialog(
        title: "Import".tl,
        subtitle: "Choose how to import".tl,
        headerIcon: Symbols.drive_folder_upload_rounded,
        showClose: false,
        // 顶部 4：紧跟富头部的 8dp 间隙，避免第一张卡片被推得离标题太远。
        contentPadding: const EdgeInsets.fromLTRB(kcSpaceLg, kcSpaceXs, kcSpaceLg, 0),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ImportOptionTile(
              icon: Symbols.archive_rounded,
              title: "Import a CBZ / ZIP / 7Z file".tl,
              subtitle: "Add a single comic archive".tl,
              onTap: () => ctx.pop('cbz'),
            ),
            const SizedBox(height: kcSpaceSm),
            _ImportOptionTile(
              icon: Symbols.folder_zip_rounded,
              title: "Import archives in a folder".tl,
              subtitle:
                  "Batch import .cbz/.zip/.7z/.cb7 files from a folder".tl,
              onTap: () => ctx.pop('multiCbz'),
            ),
            const SizedBox(height: kcSpaceSm),
            _ImportOptionTile(
              icon: Symbols.folder_rounded,
              title: "Import image folders".tl,
              subtitle: "Each subfolder with images becomes a comic".tl,
              onTap: () => ctx.pop('folder'),
            ),
          ],
        ),
        actions: [
          Button.text(onPressed: () => ctx.pop(null), child: Text("Cancel".tl)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    List<Widget> selectActions = [
      IconButton(
        icon: KcIcon(Symbols.check_circle_rounded, size: 18),
        tooltip: "Select All".tl,
        onPressed: selectAll,
      ),
      IconButton(
        icon: KcIcon(Symbols.close_rounded, size: 18),
        tooltip: "Deselect".tl,
        onPressed: deSelect,
      ),
      IconButton(
        icon: KcIcon(Symbols.flip_rounded, size: 18),
        tooltip: "Invert Selection".tl,
        onPressed: invertSelection,
      ),
      buildMultiSelectMenu(),
    ];

    List<Widget> normalActions = [
      // 顶栏仅留速搜；排序与下载管理在下方已有独立入口，导入也已下移到书架行右侧。
      Tooltip(
        message: "Search".tl,
        child: IconButton(
          icon: KcIcon(Symbols.search_rounded, size: 18),
          onPressed: () =>
              showQuickSearch(context, scope: QuickSearchScope.local),
        ),
      ),
    ];

    var body = Scaffold(
      body: SmoothCustomScrollView(
        slivers: [
          SliverAppbar(
            leading: Tooltip(
              message: multiSelectMode ? "Cancel".tl : "Back".tl,
              child: IconButton(
                onPressed: () {
                  if (multiSelectMode) {
                    setState(() {
                      multiSelectMode = false;
                      selectedComics.clear();
                    });
                  } else {
                    context.pop();
                  }
                },
                icon: multiSelectMode
                    ? KcIcon(Symbols.close_rounded, size: 18)
                    : KcIcon(Symbols.chevron_left_rounded, size: 18),
              ),
            ),
            title: multiSelectMode
                ? Text(selectedComics.length.toString())
                : Text("Local".tl),
            actions: multiSelectMode ? selectActions : normalActions,
          ),
          SliverToBoxAdapter(child: _buildDownloadEntry()),
          SliverToBoxAdapter(child: _buildShelfHeader()),
          PaginatedSliverGridComics(
            key: _gridKey,
            pageLoader: _loadPage,
            showSourceOnCover: false,
            showBottomSourceDate: false,
            emptySubtitle:
                'No local comics yet? Tap + at the top right to add a folder.'
                    .tl,
            selections: selectedComics,
            onLoadedComicsChanged: (comics) {
              _loadedComics = comics.cast<LocalComic>();
            },
            onLongPressed: (c, heroID) {
              setState(() {
                multiSelectMode = true;
                selectedComics[c as LocalComic] = true;
              });
            },
            onTap: (c, heroID) {
              if (multiSelectMode) {
                setState(() {
                  if (selectedComics.containsKey(c as LocalComic)) {
                    selectedComics.remove(c);
                  } else {
                    selectedComics[c] = true;
                  }
                  if (selectedComics.isEmpty) {
                    multiSelectMode = false;
                  }
                });
              } else {
                // prevent dirty data
                var comic = LocalManager().find(
                  c.id,
                  ComicType.fromKey(c.sourceKey),
                );
                if (comic != null) {
                  if (comic.chapters != null && comic.chapters!.length > 1) {
                    _showLocalChaptersSheet(context, comic);
                  } else {
                    comic.read();
                  }
                }
              }
            },
            menuBuilder: (c) {
              return [
                MenuEntry(
                  icon: KcIcon(Symbols.folder_open_rounded, size: 18),
                  text: "Open Folder".tl,
                  onClick: () {
                    openComicFolder(c as LocalComic);
                  },
                ),
                MenuEntry(
                  icon: KcIcon(Symbols.delete_rounded, size: 18),
                  text: "Delete".tl,
                  onClick: () {
                    deleteComics([c as LocalComic]).then((value) {
                      // 删除（含弹确认框）期间页面可能已被关闭。
                      if (!mounted) return;
                      if (value && multiSelectMode) {
                        setState(() {
                          multiSelectMode = false;
                          selectedComics.clear();
                        });
                      }
                    });
                  },
                ),
                ...exportActions([c as LocalComic]),
              ];
            },
          ),
        ],
      ),
    );

    // 库页面不显示「已收藏」角标（见 FavoriteBadgeScope 文档）。
    return FavoriteBadgeScope.disabled(
      child: PopScope(
        canPop: !multiSelectMode,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          if (multiSelectMode) {
            setState(() {
              multiSelectMode = false;
              selectedComics.clear();
            });
          }
        },
        child: body,
      ),
    );
  }

  Future<bool> deleteComics(List<LocalComic> comics) async {
    bool isDeleted = false;
    await showGeneralDialog(
      context: App.rootContext,
      barrierDismissible: true,
      barrierLabel: "Delete".tl,
      barrierColor: Colors.black.withValues(alpha: 0.42),
      transitionDuration: kcReduceMotion(App.rootContext)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      pageBuilder: (dialogContext, _, __) {
        bool removeComicFile = false;
        bool removeFavoriteAndHistory = false;
        return StatefulBuilder(
          builder: (ctx, state) {
            final scheme = Theme.of(ctx).colorScheme;
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            return Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: kcSpaceLg),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340),
                  child: Material(
                    color: scheme.surfaceContainerHigh,
                    elevation: 3,
                    shadowColor: scheme.shadow.withValues(alpha: 0.18),
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(kcSurfaceRadius),
                      side: BorderSide(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : Colors.black.withValues(alpha: 0.06),
                        width: 0.5,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, kcSpaceLg, kcSpaceLg, kcSpaceXs),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              "Delete".tl,
                              style: Theme.of(ctx).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ),
                        CheckboxListTile(
                          title: Text("Remove local favorite and history".tl),
                          value: removeFavoriteAndHistory,
                          onChanged: (v) {
                            state(() {
                              removeFavoriteAndHistory =
                                  !removeFavoriteAndHistory;
                            });
                          },
                          controlAffinity: ListTileControlAffinity.leading,
                        ),
                        CheckboxListTile(
                          title: Text("Also remove files on disk".tl),
                          value: removeComicFile,
                          onChanged: (v) {
                            state(() {
                              removeComicFile = !removeComicFile;
                            });
                          },
                          controlAffinity: ListTileControlAffinity.leading,
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(kcSpaceMd, kcSpaceXs, kcSpaceMd, kcSpaceMd),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              if (comics.length == 1 &&
                                  comics.first.hasChapters)
                                Button.text(
                                  onPressed: () {
                                    ctx.pop();
                                    showDeleteChaptersPopWindow(
                                      App.rootContext,
                                      comics.first,
                                    );
                                  },
                                  child: Text("Delete Chapters".tl),
                                ),
                              Button.filled(
                                onPressed: () {
                                  ctx.pop();
                                  LocalManager().batchDeleteComics(
                                    comics,
                                    removeComicFile,
                                    removeFavoriteAndHistory,
                                  );
                                  isDeleted = true;
                                },
                                child: Text("Confirm".tl),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
      transitionBuilder: (context, animation, _, child) {
        if (kcReduceMotion(App.rootContext)) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.93, end: 1).animate(curved),
            child: child,
          ),
        );
      },
    );
    return isDeleted;
  }

  List<MenuEntry> exportActions(List<LocalComic> comics) {
    return [
      MenuEntry(
        icon: KcIcon(Symbols.upload_rounded, size: 18),
        text: "Export as cbz".tl,
        onClick: () {
          exportComics(comics, CBZ.export, ".cbz");
        },
      ),
      MenuEntry(
        icon: KcIcon(Symbols.description_rounded, size: 18),
        text: "Export as pdf".tl,
        onClick: () async {
          exportComics(comics, createPdfFromComicIsolate, ".pdf");
        },
      ),
      MenuEntry(
        icon: KcIcon(Symbols.contacts_rounded, size: 18),
        text: "Export as epub".tl,
        onClick: () async {
          exportComics(comics, createEpubWithLocalComic, ".epub");
        },
      ),
    ];
  }

  /// Export given comics to a file (supports per-chapter selection when
  /// exporting a single multi-chapter comic).
  void exportComics(
    List<LocalComic> comics,
    ExportComicFunc export,
    String ext,
  ) async {
    List<String>? selectedChapters;
    if (comics.length == 1 &&
        comics.first.chapters != null &&
        comics.first.downloadedChapters.length > 1) {
      selectedChapters = await _pickExportChapters(context, comics.first);
      if (selectedChapters == null || selectedChapters.isEmpty || !mounted) {
        return;
      }
    }
    var current = 0;
    var cacheDir = FilePath.join(App.cachePath, 'comics_export');
    var outFile = FilePath.join(App.cachePath, 'comics_export.zip');
    bool canceled = false;
    // 旧导出目录可能含多个大文件，递归删除/重建走顶层 isolate 函数，
    // 避免实例方法闭包捕获 State/BuildContext/_AsyncCompleter 导致 Isolate.run 抛错。
    await _recreateDirInIsolate(cacheDir);
    if (!mounted) return;
    var loadingController = showLoadingDialog(
      context,
      allowCancel: true,
      timeout: null,
      message: comics.length == 1
          ? "${"Exporting".tl}: ${comics.first.title}"
          : "${"Exporting".tl} 0/${comics.length}",
      withProgress: true,
      onCancel: () {
        canceled = true;
      },
    );
    try {
      var fileName = "";
      // For each comic, export it to a file
      for (var comic in comics) {
        final baseTitle = sanitizeFileName(comic.title, maxLength: 70);
        String exportBaseName;
        if (comics.length > 1) {
          // 批量打包到同一个 zip 时拼上 id，避免不同来源同名漫画互相覆盖。
          exportBaseName = "${baseTitle}_${sanitizeFileName(comic.id, maxLength: 24)}";
        } else if (selectedChapters != null &&
            selectedChapters.isNotEmpty &&
            selectedChapters.length < comic.downloadedChapters.length) {
          // 分集导出：单话带章节名，多话带首尾章节范围，避免连续导出不同章节时重名。
          final firstTitle = sanitizeFileName(
            comic.chapters?[selectedChapters.first] ?? selectedChapters.first,
            maxLength: 24,
          );
          if (selectedChapters.length == 1) {
            exportBaseName = "${baseTitle}_$firstTitle";
          } else {
            final lastTitle = sanitizeFileName(
              comic.chapters?[selectedChapters.last] ?? selectedChapters.last,
              maxLength: 24,
            );
            exportBaseName = "${baseTitle}_$firstTitle-$lastTitle";
          }
        } else {
          exportBaseName = baseTitle;
        }
        fileName = FilePath.join(cacheDir, "$exportBaseName$ext");
        await export(
          comic,
          fileName,
          selectedChapters: selectedChapters,
          onProgress: (imgCurrent, imgTotal) {
            // imgTotal 为 0（空目录 / 导入失败的漫画）时除法得 NaN，
            // 传给 LinearProgressIndicator 触发断言。
            final ratio = imgCurrent / (imgTotal == 0 ? 1 : imgTotal);
            if (comics.length == 1) {
              loadingController.setProgress(ratio.clamp(0.0, 1.0));
              loadingController.setMessage(
                "${"Exporting".tl}: $imgCurrent/$imgTotal",
              );
            } else {
              var overall = (current + ratio) / comics.length;
              loadingController.setProgress(overall.clamp(0.0, 1.0));
              loadingController.setMessage(
                "${"Exporting".tl} ${current + 1}/${comics.length}: $imgCurrent/$imgTotal",
              );
            }
          },
        ).timeout(
          const Duration(minutes: 5),
          onTimeout: () =>
              throw Exception("Export timed out for: ${comic.title}"),
        );
        current++;
        if (comics.length > 1) {
          loadingController.setProgress(current / comics.length);
          loadingController.setMessage(
            "${"Exporting".tl} $current/${comics.length}",
          );
        }
        if (canceled) {
          // 取消时显式关掉加载框：early return 会绕过下面的 [finally]，
          // 而 finally 只清缓存目录、并不收对话框，否则进度框会一直挂着。
          loadingController.close();
          return;
        }
      }
      // For single comic, just save the file
      if (comics.length == 1) {
        await saveFile(file: File(fileName), filename: File(fileName).name);
        await _deleteDirInIsolate(cacheDir);
        loadingController.close();
        return;
      }
      // For multiple comics, compress the folder
      loadingController.setProgress(null);
      loadingController.setMessage("Compressing".tl);
      await ZipFile.compressFolderAsync(cacheDir, outFile);
      if (canceled) {
        File(outFile).deleteIgnoreError();
        loadingController.close();
        return;
      }
    } catch (e, s) {
      Log.error("Export Comics", e, s);
      // 导出单本最长 5 分钟，期间用户可能已退出本页；
      // 对 deactivated context 弹 toast 会抛断言。
      if (mounted) {
        context.showMessage(message: "Failed to export comics".tl);
      }
      loadingController.close();
      return;
    } finally {
      Directory(cacheDir).deleteIgnoreError(recursive: true);
    }
    final now = DateTime.now();
    final stamp =
        "${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}";
    await saveFile(
      file: File(outFile),
      filename: "KongComic_Export_$stamp.zip",
    );
    loadingController.close();
    File(outFile).deleteIgnoreError();
  }
}

typedef ExportComicFunc =
    Future<File> Function(
      LocalComic comic,
      String outFilePath, {
      void Function(int current, int total)? onProgress,
      List<String>? selectedChapters,
    });

/// 导出单本多话漫画时的分集选择弹窗（默认全选已下载章节，可自由勾选导出指定话数）。
Future<List<String>?> _pickExportChapters(
  BuildContext context,
  LocalComic comic,
) {
  final allDownloaded = comic.downloadedChapters;
  final selected = allDownloaded.toSet();
  return showModalBottomSheet<List<String>>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black54,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final cs = Theme.of(ctx).colorScheme;
        final dark = cs.brightness == Brightness.dark;
        final sheetBg = dark ? cs.surfaceContainerHigh : kcTonalCard(ctx);
        final allSelected = selected.length == allDownloaded.length;
        return Material(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(kcSurfaceRadius),
          ),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.76,
            ),
            child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: kcSpaceSm),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: cs.onSurface.withValues(alpha: 0.20),
                    borderRadius: BorderRadius.circular(kcPillRadius),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    kcSpaceLg,
                    kcSpaceMd,
                    kcSpaceMd,
                    kcSpaceSm,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          "${"Export".tl} (${selected.length}/${allDownloaded.length})",
                          style: TextStyle(
                            fontSize: kcSubtitle,
                            fontWeight: FontWeight.w700,
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                      Button.text(
                        onPressed: () {
                          setModalState(() {
                            if (allSelected) {
                              selected.clear();
                            } else {
                              selected.addAll(allDownloaded);
                            }
                          });
                        },
                        child: Text(allSelected ? "Clear".tl : "Select All".tl),
                      ),
                    ],
                  ),
                ),
                Divider(
                  height: kcHairline,
                  thickness: kcHairline,
                  color: kcHairlineColor(ctx),
                ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: allDownloaded.length,
                    itemBuilder: (c, i) {
                      final key = allDownloaded[i];
                      final title = comic.chapters?[key] ?? key;
                      final checked = selected.contains(key);
                      return CheckboxListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: kcSpaceLg,
                        ),
                        value: checked,
                        title: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onChanged: (v) {
                          setModalState(() {
                            if (v == true) {
                              selected.add(key);
                            } else {
                              selected.remove(key);
                            }
                          });
                        },
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    kcSpaceLg,
                    kcSpaceMd,
                    kcSpaceLg,
                    kcSpaceLg,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Button.normal(
                          height: 44,
                          color: cs.surfaceContainerHigh,
                          onPressed: () => Navigator.of(ctx).pop(null),
                          child: Text("Cancel".tl),
                        ),
                      ),
                      const SizedBox(width: kcSpaceMd),
                      Expanded(
                        child: Button.filled(
                          height: 44,
                          color: selected.isEmpty
                              ? cs.onSurface.withValues(alpha: 0.08)
                              : null,
                          onPressed: () {
                            if (selected.isEmpty) return;
                            final ordered = allDownloaded
                                .where((k) => selected.contains(k))
                                .toList();
                            Navigator.of(ctx).pop(ordered);
                          },
                          child: Text(
                            "${"Export".tl} (${selected.length})",
                            style: TextStyle(
                              fontSize: kcBody,
                              fontWeight: FontWeight.w600,
                              color: selected.isEmpty
                                  ? cs.onSurface.withValues(alpha: 0.38)
                                  : kcOnAccent(context),
                            ),
                          ),
                        ),
                      ),
                    ],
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

Future<void> _recreateDirInIsolate(String path) => Isolate.run(() {
  final dir = Directory(path);
  if (dir.existsSync()) {
    dir.deleteSync(recursive: true);
  }
  dir.createSync(recursive: true);
});

Future<void> _deleteDirInIsolate(String path) => Isolate.run(() {
  final dir = Directory(path);
  if (dir.existsSync()) {
    dir.deleteSync(recursive: true);
  }
});

/// Opens the folder containing the comic in the system file explorer
Future<void> openComicFolder(LocalComic comic) async {
  try {
    final folderPath = comic.baseDir;

    if (App.isAndroid) {
      App.rootContext.showMessage(message: "Not supported on this platform".tl);
      return;
    } else if (App.isWindows) {
      await Process.run('explorer', [folderPath]);
    } else if (App.isMacOS) {
      await Process.run('open', [folderPath]);
    } else if (App.isLinux) {
      // Try different file managers commonly found on Linux
      try {
        await Process.run('xdg-open', [folderPath]);
      } catch (e) {
        // Fallback to other common file managers
        try {
          await Process.run('nautilus', [folderPath]);
        } catch (e) {
          try {
            await Process.run('dolphin', [folderPath]);
          } catch (e) {
            try {
              await Process.run('thunar', [folderPath]);
            } catch (e) {
              // Last resort: use the URL launcher with file:// protocol
              await launchUrlString('file://$folderPath');
            }
          }
        }
      }
    } else {
      // For mobile platforms, use the URL launcher with file:// protocol
      await launchUrlString('file://$folderPath');
    }
  } catch (e, s) {
    Log.error("Open Folder", "Failed to open comic folder: $e", s);
    // Show error message to user
    if (App.rootContext.mounted) {
      App.rootContext.showMessage(
        message: "Failed to open folder: @e".tlParams({"e": e}),
      );
    }
  }
}

class _DeleteChaptersDialog extends StatefulWidget {
  const _DeleteChaptersDialog({required this.comic});

  final LocalComic comic;

  @override
  State<_DeleteChaptersDialog> createState() => _DeleteChaptersDialogState();
}

class _DeleteChaptersDialogState extends State<_DeleteChaptersDialog> {
  final List<String> _chapters = [];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screen = MediaQuery.sizeOf(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: kcSpaceLg),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 360,
            maxHeight: (screen.height * 0.72).clamp(240.0, 560.0),
          ),
          child: Material(
            color: scheme.surfaceContainerHigh,
            elevation: 3,
            shadowColor: scheme.shadow.withValues(alpha: 0.18),
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(kcSurfaceRadius),
              side: BorderSide(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.black.withValues(alpha: 0.06),
                width: 0.5,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 52,
                  child: Row(
                    children: [
                      // 点遮罩 / 返回键即可退出，不需要再放左上角的 ×；
                      // 标题左缘与下方 CheckboxListTile 的内容对齐。
                      const SizedBox(width: kcSpaceLg),
                      Expanded(
                        child: Text(
                          "Delete Chapters".tl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          // 与 ContentDialog 标题同一档（22 / w700），避免这个
                          // 自绘弹窗的标题比标准弹窗小一号、层级倒挂。
                          style: const TextStyle(
                            fontSize: kcTitleLarge,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: kcSpaceMd),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView.builder(
                    itemCount: widget.comic.downloadedChapters.length,
                    itemBuilder: (context, index) {
                      final id = widget.comic.downloadedChapters[index];
                      final chapter =
                          widget.comic.chapters![id] ?? "Unknown Chapter".tl;
                      return CheckboxListTile(
                        title: Text(chapter),
                        value: _chapters.contains(id),
                        onChanged: (v) {
                          setState(() {
                            if (v == true) {
                              _chapters.add(id);
                            } else {
                              _chapters.remove(id);
                            }
                          });
                        },
                        controlAffinity: ListTileControlAffinity.leading,
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(kcSpaceMd, kcSpaceSm, kcSpaceMd, kcSpaceMd),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Button.filled(
                        onPressed: () {
                          Future.delayed(const Duration(milliseconds: 200), () {
                            LocalManager().deleteComicChapters(
                              widget.comic,
                              _chapters,
                            );
                          });
                          context.pop();
                        },
                        child: Text("Submit".tl),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void showDeleteChaptersPopWindow(BuildContext context, LocalComic comic) {
  final reduceMotion = kcReduceMotion(context);
  showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: "Delete".tl,
    barrierColor: Colors.black.withValues(alpha: 0.42),
    transitionDuration: reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 220),
    pageBuilder: (dialogContext, _, __) => _DeleteChaptersDialog(comic: comic),
    transitionBuilder: (context, animation, _, child) {
      if (reduceMotion) return child;
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.93, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// 「导入」弹窗里的单个卡片式选项：图标块 + 主标题 + 说明 + 右箭头。
///
/// 透明底 + `outlineVariant` 发丝描边，而不是填充色：填充底叠在弹窗面
/// （surfaceContainerHigh）上会浮出「盒中盒」，描边只勾边界，观感更平，
/// 与「保存图片」弹窗里的格式卡片是同一套语言。
class _ImportOptionTile extends StatelessWidget {
  const _ImportOptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;

  final String title;

  final String subtitle;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final radius = BorderRadius.circular(kcRadius16);
    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: kcSpaceMd,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: kcHairlineColor(context), width: kcHairline),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(kcRadius10),
                ),
                child: KcIcon(icon, size: 20, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(width: kcSpaceMd),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: kcBody,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                        color: scheme.onSurface,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: kcCaption,
                        height: 1.35,
                        color: scheme.onSurfaceVariant,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: kcSpaceSm),
              KcIcon(Symbols.chevron_right_rounded, size: 16, color: scheme.onSurfaceVariant.withValues(alpha: 0.5)),
            ],
          ),
        ),
      ),
    );
  }
}

/// 本地多话漫画的章节选择弹窗：支持离线直接选集阅读，并保留「继续阅读」与「查看详情」入口。
void _showLocalChaptersSheet(BuildContext context, LocalComic comic) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black54,
    isScrollControlled: true,
    builder: (ctx) => _LocalChaptersSheet(comic: comic),
  );
}

class _LocalChaptersSheet extends StatelessWidget {
  const _LocalChaptersSheet({required this.comic});

  final LocalComic comic;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = cs.brightness == Brightness.dark;
    final sheetBg = dark ? cs.surfaceContainerHigh : kcTonalCard(context);
    final chapters = comic.chapters!;
    final history = HistoryManager().find(comic.id, comic.comicType);
    final hasHistory =
        history != null && (history.ep > 1 || history.page > 1);
    final downloadedSet = comic.downloadedChapters.toSet();
    final entries = <({String id, String title, int ep, int? group})>[];

    if (chapters.isGrouped) {
      for (int g = 0; g < chapters.groupCount; g++) {
        final groupMap = chapters.getGroupByIndex(g);
        int ep = 1;
        for (final entry in groupMap.entries) {
          entries.add((
            id: entry.key,
            title: entry.value,
            ep: ep,
            group: g + 1,
          ));
          ep++;
        }
      }
    } else {
      int ep = 1;
      for (final entry in chapters.allChapters.entries) {
        entries.add((
          id: entry.key,
          title: entry.value,
          ep: ep,
          group: null,
        ));
        ep++;
      }
    }

    final maxHeight = MediaQuery.sizeOf(context).height * 0.78;
    final canOpenOnlineDetail = comic.comicType != ComicType.local;

    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(kcSurfaceRadius),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: kcSpaceSm),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: cs.onSurface.withValues(alpha: 0.20),
                borderRadius: BorderRadius.circular(kcPillRadius),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                kcSpaceLg,
                kcSpaceMd,
                kcSpaceMd,
                kcSpaceSm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          comic.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: kcSubtitle,
                            fontWeight: FontWeight.w700,
                            color: cs.onSurface,
                          ),
                        ),
                        const SizedBox(height: kcSpaceXs),
                        Text(
                          "${"Downloaded".tl} ${downloadedSet.length} / ${entries.length}",
                          style: TextStyle(
                            fontSize: kcCaption,
                            color: cs.onSurfaceVariant,
                            fontFeatures: const [
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (canOpenOnlineDetail)
                    Button.text(
                      onPressed: () {
                        Navigator.of(context).pop();
                        App.mainNavigatorKey?.currentContext?.to(
                          () => ComicPage(
                            id: comic.id,
                            sourceKey: comic.sourceKey,
                          ),
                        );
                      },
                      child: Text("View Detail".tl),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                kcSpaceLg,
                0,
                kcSpaceLg,
                kcSpaceMd,
              ),
              child: KcPressScale(
                pressedScale: 0.98,
                child: Material(
                  color: cs.onSurface,
                  borderRadius: BorderRadius.circular(kcPillRadius),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      Navigator.of(context).pop();
                      comic.read();
                    },
                    child: SizedBox(
                      width: double.infinity,
                      height: kcMinTapTarget,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          KcIcon(
                            Symbols.play_arrow_rounded,
                            size: 20,
                            filled: true,
                            color: kcIsAmoled()
                                ? cs.surface
                                : kcAccentColor(context),
                          ),
                          const SizedBox(width: kcSpaceSm),
                          Text(
                            hasHistory ? "Continue".tl : "Read".tl,
                            style: TextStyle(
                              fontSize: kcBody,
                              fontWeight: FontWeight.w600,
                              color: cs.surface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Divider(
              height: kcHairline,
              thickness: kcHairline,
              color: kcHairlineColor(context),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: kcSpaceXs),
                itemCount: entries.length,
                itemBuilder: (ctx, i) {
                  final item = entries[i];
                  final isDl =
                      downloadedSet.isEmpty || downloadedSet.contains(item.id);
                  final isCurrent =
                      hasHistory &&
                      history.ep == item.ep &&
                      (item.group == null || history.group == item.group);
                  return InkWell(
                    onTap: () {
                      Navigator.of(context).pop();
                      comic.read(ep: item.ep, group: item.group, page: 1);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: kcSpaceLg,
                        vertical: kcSpaceMd,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: kcBody,
                                fontWeight: isCurrent
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: isCurrent
                                    ? kcBrandAdaptive(context)
                                    : (isDl
                                          ? cs.onSurface
                                          : cs.onSurfaceVariant.withValues(
                                              alpha: 0.65,
                                            )),
                              ),
                            ),
                          ),
                          if (isDl)
                            KcIcon(
                              Symbols.download_done_rounded,
                              size: 16,
                              color: isCurrent
                                  ? kcBrandAdaptive(context)
                                  : cs.onSurfaceVariant.withValues(alpha: 0.6),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
