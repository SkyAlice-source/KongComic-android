part of 'favorites_page.dart';

const _localAllFolderLabel = '^_^[%local_all%]^_^';

class _LocalFavoritesPage extends StatefulWidget {
  const _LocalFavoritesPage({
    required this.folder,
    required this.controller,
    super.key,
  });

  final String folder;

  final ScrollController controller;

  @override
  State<_LocalFavoritesPage> createState() => _LocalFavoritesPageState();
}

class _LocalFavoritesPageState extends State<_LocalFavoritesPage>
    with AutoListenMixin {
  late _FavoritesPageState favPage;

  late List<FavoriteItem> comics;

  String? networkSource;
  String? networkFolder;

  Map<Comic, bool> selectedComics = {};

  var selectedLocalFolders = <String>{};

  late List<String> added = [];

  bool multiSelectMode = false;

  int? lastSelectedIndex;

  bool get isAllFolder => widget.folder == _localAllFolderLabel;

  LocalFavoritesManager get manager => LocalFavoritesManager();

  late String readFilterSelect;

  /// GlobalKey for the paginated grid.
  final _gridKey = GlobalKey<PaginatedSliverGridComicsState>();

  /// Comics currently loaded by the paginated grid.
  List<FavoriteItem> _loadedComics = [];

  /// 过滤结果缓存。
  ///
  /// [filterComics] 会**批量查历史 + 逐本查下载状态**（后者每本一次 SQL /
  /// 文件系统检查），而多选态每点一下卡片都会 `setState` 整页 —— 不缓存的话
  /// 每次点选都在 UI 线程重跑一遍全量过滤。build 里原先还要判空一次、取列表
  /// 一次，等于每帧算两遍。这里只在数据源变化时重算。
  List<FavoriteItem> _visibleCache = const [];
  bool _visibleDirty = true;

  /// 当前应当展示的列表（已应用阅读状态筛选）。
  List<FavoriteItem> get _visibleComics {
    if (_visibleDirty) {
      _visibleCache = filterComics(comics);
      _visibleDirty = false;
    }
    return _visibleCache;
  }

  /// 数据源（comics / 筛选条件）变化后调用。
  void _invalidateVisible() => _visibleDirty = true;

  /// Whether to use pagination for the current view.
  /// Only paginates single-folder browsing with no filter.
  bool get _usePagination =>
      !isAllFolder && readFilterSelect == readFilterList[0];

  /// Page loader for PaginatedSliverGridComics.
  Future<List<Comic>> _loadPage(int offset, int limit) async {
    return manager.getFolderComicsPaginated(
      widget.folder,
      limit: limit,
      offset: offset,
      orderBy: LocalFavoritesManager.favoriteSortOrderBy(
        appdata.settings['favoriteSort'] as String?,
      ),
    );
  }

  /// The list of comics currently active for selection/indexing.
  /// In pagination mode, this is the loaded comics.
  /// Otherwise, this is the filtered list.
  List<FavoriteItem> get _activeComics =>
      _usePagination ? _loadedComics : _visibleComics;

  void updateComics() {
    // 本方法既是 manager 的 listener 回调，也被异步任务（网络夹同步、批量
    // 操作）在 await 之后调用。页面可能早已 dispose，末尾的 setState 在
    // dispose 后会抛「setState() called after dispose」。
    if (!mounted) return;
    // We are a listener of `LocalFavoritesManager`. When the currently open
    // folder is deleted, `deleteFolder()` drops the table *before* notifying,
    // so reaching `getFolderComics` below would throw SqliteException
    // "no such table" — and that exception propagates back out of
    // `deleteFolder`, aborting its remaining cleanup. Bail out instead.
    if (!isAllFolder && !manager.existsFolder(widget.folder)) {
      return;
    }
    // In pagination mode the grid (PaginatedSliverGridComics) now listens to
    // LocalFavoritesManager itself and reloads on changes, so we must NOT call
    // refresh() here: that would race with the grid's own listener and trigger
    // a redundant async reload. It also previously silently skipped the refresh
    // whenever `_gridKey.currentState` was null.
    if (_usePagination) {
      return;
    }
    if (isAllFolder) {
      comics = manager.getAllComics();
      // 「全部」是多表合并（无统一 display_order），排序设置在 Dart 侧做。
      _applyFavoriteSort(comics);
    } else {
      comics = manager.getFolderComics(
        widget.folder,
        orderBy: LocalFavoritesManager.favoriteSortOrderBy(
          appdata.settings['favoriteSort'] as String?,
        ),
      );
    }
    _invalidateVisible();
    setState(() {});
  }

  /// 「全部」视图的 Dart 侧排序（与 SQL 白名单同语义）。
  void _applyFavoriteSort(List<FavoriteItem> list) {
    switch (appdata.settings['favoriteSort'] as String?) {
      case 'recent':
        list.sort((a, b) => b.time.compareTo(a.time));
      case 'name':
        list.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
    }
  }

  void _onSortSelected(String sort) {
    appdata.settings['favoriteSort'] = sort;
    appdata.saveData();
    if (_usePagination) {
      _gridKey.currentState?.refresh();
    } else {
      updateComics();
    }
  }

  List<FavoriteItem> filterComics(List<FavoriteItem> curComics) {
    // 'All'：无需查询阅读状态，直接返回
    if (readFilterSelect == readFilterList[0]) {
      return curComics;
    }
    // 批量查询历史，避免逐本 SQL（收藏多时是 N 次查询 → 1 次）
    var histories = HistoryManager().findBatch(curComics.map((c) => c.id));
    return curComics.where((comic) {
      var history = histories[comic.id];
      // findBatch 按 id 查询，校验 type 防止混入其他源的记录
      if (history != null &&
          history.type != ComicType(comic.sourceKey.hashCode)) {
        history = null;
      }
      switch (readFilterSelect) {
        case "Unread":
          // 从未读过
          return history == null;
        case "UnCompleted":
          return history == null || history.page != history.maxPage;
        case "Completed":
          return history != null && history.page == history.maxPage;
        case "RecentlyUpdated":
          // 有更新标记（追更检查发现新章节）。本地收藏为普通 FavoriteItem，
          // 不携带更新信息，仅当实际为带更新信息的子类时才匹配。
          return comic is FavoriteItemWithUpdateInfo && comic.hasNewUpdate;
        case "NotDownloaded":
          // 本地未下载
          return !LocalManager().isDownloaded(
            comic.id,
            ComicType(comic.sourceKey.hashCode),
          );
      }
      return true;
    }).toList();
  }

  @override
  void initState() {
    readFilterSelect =
        appdata.implicitData["local_favorites_read_filter"] ??
        readFilterList[0];
    favPage = context.findAncestorStateOfType<_FavoritesPageState>()!;
    if (!isAllFolder) {
      var (a, b) = LocalFavoritesManager().findLinked(widget.folder);
      networkSource = a;
      networkFolder = b;
    } else {
      networkSource = null;
      networkFolder = null;
    }
    comics = [];
    updateComics();
    listen(LocalFavoritesManager(), updateComics);
    // 布局切换与排序都写 appdata.settings，而顶栏不再有全局按钮（布局切换
    // 改放内容区辅助行固定位），页面自己必须跟着重建，否则点了切换按钮
    // 图标变了、下面的网格还停在旧布局。
    listen(appdata.settings, () {
      if (mounted) setState(() {});
    });
    super.initState();
  }

  void selectAll() {
    setState(() {
      if (_usePagination) {
        // Load all comics from the folder for selection (one-time).
        final allComics = manager.getFolderComics(widget.folder);
        selectedComics = allComics.asMap().map((k, v) => MapEntry(v, true));
      } else {
        // 只选「当前可见」的：筛选/搜索生效时用户看到的是子集，
        // 全选却把不可见的也勾上会让人莫名其妙。
        selectedComics = _visibleComics.asMap().map(
          (k, v) => MapEntry(v, true),
        );
      }
    });
  }

  void invertSelection() {
    setState(() {
      // 分页模式下必须和 selectAll 用同一口径（整夹），否则「全选 → 反选」
      // 会剩下那些还没滚出来的书：屏幕上一个勾都没有，工具条却显示已选 70。
      final items = _usePagination
          ? manager.getFolderComics(widget.folder)
          : _visibleComics;
      for (var c in items) {
        if (selectedComics.containsKey(c)) {
          selectedComics.remove(c);
        } else {
          selectedComics[c] = true;
        }
      }
      if (selectedComics.isEmpty) multiSelectMode = false;
    });
  }

  bool downloadComic(FavoriteItem c) {
    var source = c.type.comicSource;
    if (source != null) {
      bool isDownloaded = LocalManager().isDownloaded(c.id, (c).type);
      if (isDownloaded) {
        return false;
      }
      LocalManager().addTask(
        ImagesDownloadTask(source: source, comicId: c.id, comicTitle: c.title),
      );
      return true;
    }
    return false;
  }

  void downloadSelected() {
    int count = 0;
    for (var c in selectedComics.keys) {
      if (downloadComic(c as FavoriteItem)) {
        count++;
      }
    }
    if (count > 0) {
      context.showMessage(
        message: "Added @c comics to download queue.".tlParams({"c": count}),
      );
    }
  }

  /// Build menu entries for a comic tile.
  List<MenuEntry> _buildMenuEntries(Comic c) {
    return [
      // 取消收藏：危险操作一律带确认，避免误触把收藏删掉。
      // 文案用「取消收藏」而不是「删除」—— 这里只删收藏条目，不动已下载的文件，
      // 旧文案「Delete」会让人以为本地漫画也被删了。
      MenuEntry(
        icon: KcIcon(Symbols.favorite_rounded, size: 18),
        text: "Remove from favorites".tl,
        color: context.colorScheme.error,
        onClick: () {
          showConfirmDialog(
            context: context,
            title: "Remove from favorites".tl,
            content: "Remove this comic from favorites?".tl,
            btnColor: context.colorScheme.error,
            onConfirm: () {
              final manager = LocalFavoritesManager();
              final item = c as FavoriteItem;
              if (isAllFolder) {
                // 「全部」视图的条目来自 getAllComics()，是普通 FavoriteItem，
                // 不带 folder。以前靠 `c is FavoriteItemWithFolderInfo` 取
                // 所属文件夹，这个判断恒为 false，于是拿假表名
                // `^_^[%local_all%]^_^` 去 delete，抛 no such table ——
                // 书没删掉，封面缓存却被删了。直接走跨表批量删除。
                manager.batchDeleteComicsInAllFolders([
                  ComicID(item.type, item.id),
                ]);
                context.showMessage(message: "Deleted".tl);
                return;
              }
              final folder = widget.folder;
              manager.deleteComicWithId(folder, item.id, item.type);
              // 撤销用这份内存快照原样加回：deleteComicWithId 只按 id/type
              // 删，事后没法从数据库还原作者 / 封面 / 标签。
              showUndoMessage(
                message: "Deleted".tl,
                onUndo: () {
                  if (manager.existsFolder(folder)) {
                    manager.addComic(folder, item);
                  }
                },
              );
            },
          );
        },
      ),
      MenuEntry(
        icon: KcIcon(Symbols.check_circle_rounded, size: 18),
        text: "Select".tl,
        onClick: () {
          setState(() {
            if (!multiSelectMode) {
              multiSelectMode = true;
            }
            if (selectedComics.containsKey(c as FavoriteItem)) {
              selectedComics.remove(c);
              _checkExitSelectMode();
            } else {
              selectedComics[c] = true;
            }
            lastSelectedIndex = _activeComics.indexOf(c);
          });
        },
      ),
      MenuEntry(
        icon: KcIcon(Symbols.download_rounded, size: 18),
        text: "Download".tl,
        onClick: () {
          final ok = downloadComic(c as FavoriteItem);
          context.showMessage(
            message: ok ? "Download started".tl : "Already downloaded".tl,
          );
        },
      ),
      if (appdata.settings["onClickFavorite"] == "viewDetail")
        MenuEntry(
          icon: KcIcon(Symbols.book_2_rounded, size: 18),
          text: "Read".tl,
          onClick: () {
            App.mainNavigatorKey?.currentContext?.to(
              () => ReaderWithLoading(id: c.id, sourceKey: c.sourceKey),
            );
          },
        ),
    ];
  }

  /// Handle tap on a comic tile.
  void _handleTap(Comic c, int heroID) {
    if (multiSelectMode) {
      setState(() {
        if (selectedComics.containsKey(c as FavoriteItem)) {
          selectedComics.remove(c);
          _checkExitSelectMode();
        } else {
          selectedComics[c] = true;
        }
        lastSelectedIndex = _activeComics.indexOf(c);
      });
    } else if (appdata.settings["onClickFavorite"] == "viewDetail") {
      App.mainNavigatorKey?.currentContext?.to(
        () => ComicPage(
          id: c.id,
          sourceKey: c.sourceKey,
          cover: c.cover,
          title: c.title,
          heroID: heroID,
        ),
      );
    } else {
      App.mainNavigatorKey?.currentContext?.to(
        () => ReaderWithLoading(id: c.id, sourceKey: c.sourceKey),
      );
    }
  }

  /// Handle long press on a comic tile (enter multi-select or range select).
  void _handleLongPress(Comic c, int heroID) {
    setState(() {
      if (!multiSelectMode) {
        multiSelectMode = true;
        if (!selectedComics.containsKey(c as FavoriteItem)) {
          selectedComics[c] = true;
        }
        lastSelectedIndex = _activeComics.indexOf(c);
      } else {
        final endIndex = _activeComics.indexOf(c as FavoriteItem);
        // 锚点是「数组下标」，而分页列表会被网格自己的 refresh() 整体替换
        // （收藏/历史变更即触发）。下标越界或 -1 时直接按单击处理，
        // 否则 `_activeComics[i]` 会抛 RangeError。
        if (lastSelectedIndex != null &&
            endIndex >= 0 &&
            lastSelectedIndex! >= 0 &&
            lastSelectedIndex! < _activeComics.length) {
          int start = lastSelectedIndex!;
          int end = endIndex;
          if (start > end) {
            int temp = start;
            start = end;
            end = temp;
          }

          for (int i = start; i <= end; i++) {
            if (i == lastSelectedIndex) continue;

            var comic = _activeComics[i];
            if (selectedComics.containsKey(comic)) {
              selectedComics.remove(comic);
            } else {
              selectedComics[comic] = true;
            }
          }
        } else if (endIndex >= 0) {
          selectedComics[c] = true;
        }
        lastSelectedIndex = endIndex >= 0 ? endIndex : null;
      }
      _checkExitSelectMode();
    });
  }

  /// 多选态贴底工具条的动作槽（方案 C）：顶栏清空，动作落在下半屏，
  /// 退出由 [KcDockedToolbar.onExit] 统一提供。
  List<Widget> _multiSelectActions() {
    return [
      IconButton(
        icon: KcIcon(Symbols.check_circle_rounded, size: 20),
        tooltip: "Select All".tl,
        constraints: const BoxConstraints(
          minWidth: kcMinTapTarget,
          minHeight: kcMinTapTarget,
        ),
        padding: EdgeInsets.zero,
        onPressed: selectAll,
      ),
      IconButton(
        icon: KcIcon(Symbols.close_rounded, size: 20),
        tooltip: "Deselect".tl,
        constraints: const BoxConstraints(
          minWidth: kcMinTapTarget,
          minHeight: kcMinTapTarget,
        ),
        padding: EdgeInsets.zero,
        onPressed: _cancel,
      ),
      ToolsPillMoreButton(
        entries: [
          // ── 整理：换文件夹 / 调整选择 ──
          if (!isAllFolder)
            MenuEntry(
              icon: KcIcon(Symbols.drive_file_move_rounded, size: 18),
              text: "Move to folder".tl,
              onClick: () => favoriteOption('move'),
            ),
          if (!isAllFolder)
            MenuEntry(
              icon: KcIcon(Symbols.content_copy_rounded, size: 18),
              text: "Copy to folder".tl,
              onClick: () => favoriteOption('add'),
            ),
          MenuEntry(
            icon: KcIcon(Symbols.flip_rounded, size: 18),
            text: "Invert Selection".tl,
            onClick: invertSelection,
          ),
          MenuEntry.divider(),
          // ── 单项动作：只在选中 1 本时才有意义，多选时整组隐去 ──
          if (selectedComics.length == 1)
            MenuEntry(
              icon: KcIcon(Symbols.book_2_rounded, size: 18),
              text: "Read".tl,
              onClick: () {
                final c = selectedComics.keys.first as FavoriteItem;
                // Push onto the main navigator so back returns to the
                // local favorites page instead of the home page.
                App.mainNavigatorKey?.currentContext?.to(
                  () => ReaderWithLoading(id: c.id, sourceKey: c.sourceKey),
                );
              },
            ),
          if (selectedComics.length == 1)
            MenuEntry(
              icon: KcIcon(Symbols.chevron_right_rounded, size: 18),
              text: "Jump to Detail".tl,
              onClick: () {
                final c = selectedComics.keys.first as FavoriteItem;
                App.mainNavigatorKey?.currentContext?.to(
                  () => ComicPage(id: c.id, sourceKey: c.sourceKey),
                );
              },
            ),
          if (selectedComics.length == 1)
            MenuEntry(
              icon: KcIcon(Symbols.content_copy_rounded, size: 18),
              text: "Copy Title".tl,
              onClick: () {
                Clipboard.setData(
                  ClipboardData(text: selectedComics.keys.first.title),
                );
                context.showMessage(message: "Copied".tl);
              },
            ),
          MenuEntry(
            icon: KcIcon(Symbols.download_rounded, size: 18),
            text: "Download".tl,
            onClick: downloadSelected,
          ),
          MenuEntry.divider(),
          // ── 危险操作：取消收藏 ──
          // 原「Delete Comic」与「Remove from favorites」底层都是删收藏表里
          // 的行，只是后者不带确认 —— 合并成一项并统一加确认，同时避免
          // 「Delete Comic」被误解成连本地下载的文件一起删。
          MenuEntry(
            icon: KcIcon(Symbols.favorite_rounded, size: 18),
            text: "Remove from favorites".tl,
            color: context.colorScheme.error,
            onClick: () {
              showConfirmDialog(
                context: context,
                title: "Remove from favorites".tl,
                content: "Remove @c comics from favorites?".tlParams({
                  "c": selectedComics.length,
                }),
                btnColor: context.colorScheme.error,
                onConfirm: _removeSelectedFromFavorites,
              );
            },
          ),
        ],
      ),
    ];
  }

  /// 把本页（普通 / 多选两态）的顶栏内容同步进 NaviPane 共享栏。
  /// 写值机制与历史页 _syncTopBar 相同：post-frame + 签名守卫 + 前台校验。
  void _syncTopBar() {
    String sig;
    Widget? leading;
    Widget? title;
    List<Widget>? actions;
    if (multiSelectMode) {
      sig = 'ms_${selectedComics.length}';
      leading = Tooltip(
        message: "Cancel".tl,
        child: IconButton(
          icon: KcIcon(Symbols.close_rounded, size: 18),
          onPressed: () {
            setState(() {
              multiSelectMode = false;
              selectedComics.clear();
            });
          },
        ),
      );
      title = Text("Selected @c comics".tlParams({"c": selectedComics.length}));
      // 方案 C：多选态顶栏不留动作，全部交给贴底工具条；leading 的取消
      // 按钮仍保留，作为「退出多选」的第二条可见路径。
      actions = const <Widget>[];
    } else {
      // 方向 2 顶栏：左「收藏」，右保留 2 枚圆形白底按钮（排列方式 + 搜索），
      // 其余低频操作（新建/选择/管理文件夹、多选、删除）收进下方筛选栏正中的 ⋯ 按钮。
      final displayMode = appdata.settings['comicDisplayMode'] as String?;
      final detailed = displayMode == 'detailed';
      final folderCount = isAllFolder
          ? manager.totalComics
          : manager.folderComics(widget.folder);
      sig =
          'n_${widget.folder}_${folderCount}_${readFilterSelect}_${networkSource ?? 'l'}_${_sortKey}_$displayMode';
      leading = null;
      final cs = Theme.of(context).colorScheme;
      title = Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Flexible(
            child: Text(
              "Favorites".tl,
              style: TextStyle(
                fontSize: kcTitleMain,
                fontWeight: FontWeight.bold,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (folderCount > 0) ...[
            const SizedBox(width: kcSpaceSm),
            Text(
              "$folderCount",
              style: TextStyle(
                fontSize: kcCaption,
                fontWeight: FontWeight.w500,
                color: cs.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      );
      actions = [
        _buildTopCircleWidgetButton(
          tooltip: detailed ? "Brief mode".tl : "Detailed mode".tl,
          onPressed: () {
            appdata.settings['comicDisplayMode'] = detailed
                ? 'brief'
                : 'detailed';
            appdata.saveData();
          },
          child: LayoutGlyphIcon(
            detailed: detailed,
            size: 18,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        const SizedBox(width: kcSpaceSm),
        _buildTopCircleButton(
          icon: Symbols.search_rounded,
          tooltip: "Search".tl,
          onPressed: () => showQuickSearch(context),
        ),
      ];
    }
    favPage.pushTopBar(
      sig: sig,
      leading: leading,
      title: title,
      actions: actions,
      // 顶栏已有本页搜索，右上角不再重复全局搜索/设置入口 —— 全局入口
      // 留在总览层；多选态更是连搜索一起清空，交给贴底工具条。
      hideGlobalActions: true,
    );
  }

  Widget _buildTopCircleWidgetButton({
    required Widget child,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      width: kcMinTapTarget,
      height: kcMinTapTarget,
      child: Center(
        child: Tooltip(
          message: tooltip,
          child: Material(
            color: Colors.transparent,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: SizedBox(
                width: 40,
                height: 40,
                child: Center(child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopCircleButton({
    required dynamic icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    final cs = Theme.of(context).colorScheme;
    return _buildTopCircleWidgetButton(
      tooltip: tooltip,
      onPressed: onPressed,
      child: KcIcon(icon, size: 18, color: cs.onSurface),
    );
  }

  /// 筛选栏正中的 ⋯ 更多胶囊：收纳新建/选择/管理文件夹、批量多选、同步与删除。
  Widget _buildCenterMoreButton(List<MenuEntry> entries) {
    final cs = Theme.of(context).colorScheme;
    return Builder(
      builder: (btnCtx) => Tooltip(
        message: "More".tl,
        child: Material(
          color: Colors.transparent,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              final rb = btnCtx.findRenderObject() as RenderBox;
              showMenuX(
                btnCtx,
                rb.localToGlobal(Offset.zero),
                entries,
                anchorSize: rb.size,
              );
            },
            child: SizedBox(
              height: 30,
              width: 36,
              child: Center(
                child: KcIcon(
                  Symbols.more_horiz_rounded,
                  size: 18,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 筛选栏右侧 ⋯ 菜单：收纳新建/选择/管理文件夹、批量多选、网络夹同步与删除。
  List<MenuEntry> _topBarMenuEntries() {
    return [
      MenuEntry(
        icon: KcIcon(Symbols.add_circle_rounded, size: 18),
        text: "New Folder".tl,
        onClick: () => newFolder(),
      ),
      MenuEntry(
        icon: KcIcon(Symbols.folder_rounded, size: 18),
        text: "Folders".tl,
        onClick: favPage.showFolderSelector,
      ),
      MenuEntry.divider(),
      MenuEntry(
        icon: KcIcon(Symbols.checklist_rounded, size: 18),
        text: "Multi-Select".tl,
        onClick: () => setState(() => multiSelectMode = true),
      ),
      if (networkSource != null && !isAllFolder)
        MenuEntry(
          icon: KcIcon(Symbols.refresh_rounded, size: 18),
          text: "Sync".tl,
          onClick: () {
            importNetworkFolder(
              networkSource!,
              appdata.implicitData["local_favorites_update_page_num"] ??
                  9999999,
              widget.folder,
              networkFolder ?? '',
            ).then((_) => updateComics());
          },
        ),
      if (!isAllFolder) ...[
        MenuEntry.divider(),
        MenuEntry(
          icon: KcIcon(Symbols.edit_rounded, size: 18),
          text: "Manage Folder".tl,
          onClick: _showFolderManageDialog,
        ),
        MenuEntry(
          icon: KcIcon(Symbols.delete_rounded, size: 18),
          text: "Delete Folder".tl,
          color: context.colorScheme.error,
          onClick: _deleteFolder,
        ),
      ],
    ];
  }

  /// B · 排序独立成 chip 点开的单选弹窗（Sort is not a filter）。
  void _showSortDialog() {
    showKcRadioDialog<String>(
      context: context,
      title: "Sort".tl,
      initial: _sortKey,
      options: [
        (value: 'manual', label: "Manual order".tl),
        (value: 'recent', label: "Recently favorited".tl),
        (value: 'name', label: "By title".tl),
      ],
    ).then((picked) {
      if (picked == null || !mounted) return;
      _onSortSelected(picked);
      // 分页模式下 _onSortSelected 只让网格自己刷新，不会重建本页；
      // chip 上的当前排序标签必须跟着改。
      setState(() {});
    });
  }

  /// 阅读状态单选弹窗（方向 2：状态下拉胶囊触发，永不截断或遮挡）。
  void _showReadFilterDialog() {
    showKcRadioDialog<String>(
      context: context,
      title: "Filter".tl,
      initial: readFilterSelect,
      options: [for (final f in readFilterList) (value: f, label: f.tl)],
    ).then((picked) {
      if (picked == null || !mounted) return;
      _pickReadFilter(picked);
    });
  }

  /// 收藏页顶部锁定方向 2：
  /// 第 1 行：文件夹横滑（实心红选中 + 纯白胶囊，去掉多余「+ 新建」）；
  /// 第 2 行：双下拉胶囊（左侧「状态：全部 ▾」+ 右侧「排序：最近收藏 ▾」）。
  Widget _buildFilterSection() {
    final filterActive = readFilterSelect != readFilterList[0];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _GroupPills(favPage: favPage, showNewButton: false),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            kcSpaceLg,
            kcSpaceXs,
            kcSpaceLg,
            kcSpaceSm,
          ),
          child: Row(
            children: [
              // 筛选 / 排序是一组状态胶囊，靠左排在一起；••• 是辅助动作，
              // 固定贴右。之前两个 Expanded 把 ••• 夹在正中间，整行重心散。
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return Align(
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.maxWidth,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              fit: FlexFit.loose,
                              child: _buildDropdownPill(
                                label: "${"Filter".tl}：${readFilterSelect.tl}",
                                active: filterActive,
                                onTap: _showReadFilterDialog,
                              ),
                            ),
                            const SizedBox(width: kcSpaceXs),
                            Flexible(
                              fit: FlexFit.loose,
                              child: _buildDropdownPill(
                                label: "${"Sort".tl}：${_sortLabel(_sortKey)}",
                                active: false,
                                onTap: _showSortDialog,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: kcSpaceXs),
              _buildCenterMoreButton(_topBarMenuEntries()),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDropdownPill({
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    final fg = active ? kcBrandAdaptive(context) : cs.onSurfaceVariant;
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: active
            ? kcAccentSurface(context, alpha: 0.12)
            : Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: 30,
            padding: EdgeInsets.symmetric(
              horizontal: active ? kcSpaceMd : kcSpaceSm,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: kcCaption,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: fg,
                    ),
                  ),
                ),
                const SizedBox(width: 3),
                KcIcon(
                  Symbols.keyboard_arrow_down_rounded,
                  size: 14,
                  color: fg,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _sortLabel(String key) => switch (key) {
    'manual' => "Manual order".tl,
    'name' => "By title".tl,
    _ => "Recently favorited".tl,
  };

  void _pickReadFilter(String f) {
    if (f == readFilterSelect) return;
    setState(() => readFilterSelect = f);
    appdata.implicitData["local_favorites_read_filter"] = f;
    appdata.writeImplicitData();
    _invalidateVisible();
    // 从「全部」切到带筛选会让 _usePagination 翻转：分页模式里 comics 是空的
    // （initState 的 updateComics 会提前返回），必须按新视图重新加载全量；
    // 反向切回「全部」则让分页网格自己重载。
    if (_usePagination) {
      _gridKey.currentState?.refresh();
    } else {
      updateComics();
    }
  }

  /// 阅读状态筛选的单选弹窗：chip 行之外的备用路径，确认才落盘、可反悔。
  /// D · 下拉刷新：重载当前文件夹数据（原先「更新漫画信息」在管理弹窗里
  /// 仍有可见入口，没有因为加了手势就把它藏掉）。
  Future<void> _onPullRefresh() async {
    updateComics();
    _invalidateVisible();
    if (mounted) setState(() {});
    await Future<void>.delayed(const Duration(milliseconds: 220));
  }

  void _exitMultiSelect() {
    setState(() {
      multiSelectMode = false;
      selectedComics.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    // 顶栏已并入 NaviPane 共享栏：两种模式（普通 / 多选）各自注入
    // leading / 标题 / 工具，见 [_syncTopBar]。
    _syncTopBar();
    // 空态判定与网格共用同一份列表：原实现在 build 里调了两次 filterComics，
    // 每次都批量查历史 + 逐本查下载状态（多选点一下 = 两轮全量 DB）。
    final visible = _usePagination ? const <FavoriteItem>[] : _visibleComics;
    // 方案 D：下拉刷新重载当前文件夹；「更新漫画信息」仍留在管理弹窗里，
    // 不因为加了手势就把重操作藏起来。
    Widget body = RefreshIndicator(
      onRefresh: _onPullRefresh,
      child: SmoothCustomScrollView(
        controller: widget.controller,
        // 空文件夹也要能下拉刷新；末尾留白避开浮岛 dock 与多选贴底工具条。
        alwaysScrollable: true,
        bottomPadding:
            kcPageBottomInset(context) +
            kcDockedToolbarLift +
            (multiSelectMode ? kcMinTapTarget + kcSpaceMd : 0.0),
        slivers: [
          // 极简 2 行筛选区（文件夹胶囊 + 状态筛选/排序）。
          if (!multiSelectMode)
            SliverToBoxAdapter(child: _buildFilterSection()),
          if (_usePagination)
            PaginatedSliverGridComics(
              key: _gridKey,
              pageLoader: _loadPage,
              // 只有多选态才套「每本单独边框」的单元格外框；正常阅读态让封面
              // 直接铺到卡座边缘，不再因为 6dp margin + 2dp 透明边四周留空。
              selections: multiSelectMode ? selectedComics : null,
              showSourceOnCover: false,
              showBottomSourceDate: false,
              onLoadedComicsChanged: (loaded) {
                _loadedComics = loaded.cast<FavoriteItem>();
              },
              menuBuilder: (c) {
                return _buildMenuEntries(c);
              },
              onTap: (c, heroID) => _handleTap(c, heroID),
              onLongPressed: (c, heroID) => _handleLongPress(c, heroID),
            )
          else if (!multiSelectMode && visible.isEmpty)
            SliverFillRemaining(child: _buildEmptyState())
          else
            SliverGridComics(
              comics: visible,
              // 只有多选态才套「每本单独边框」的单元格外框；正常阅读态让封面
              // 直接铺到卡座边缘，不再因为 6dp margin + 2dp 透明边四周留空。
              selections: multiSelectMode ? selectedComics : null,
              showSourceOnCover: false,
              showBottomSourceDate: false,
              menuBuilder: (c) {
                return _buildMenuEntries(c);
              },
              onTap: (c, heroID) => _handleTap(c, heroID),
              onLongPressed: (c, heroID) => _handleLongPress(c, heroID),
            ),
        ],
      ),
    );
    // 收藏夹网格：有更新的封面角标 NEW、其余压暗；「全部」视图没有统一的
    // 更新标记，不套这一层（与筛选器 RecentlyUpdated 的口径一致）。
    if (!isAllFolder && manager.existsFolder(widget.folder)) {
      final newIds = manager
          .getUpdates(widget.folder)
          .map((e) => '${e.sourceKey}#${e.id}')
          .toSet();
      body = NewUpdateScope(newIds: newIds, child: body);
    }
    body = AppScrollBar(
      topPadding: 48,
      controller: widget.controller,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: body,
      ),
    );
    // 库页面不显示「已收藏」角标（见 FavoriteBadgeScope 文档）。
    return FavoriteBadgeScope.disabled(
      child: PopScope(
        // 单页书架模式：仅在多选态拦截返回以退出多选，普通态交给根 Tab 处理。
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
        child: Stack(
          children: [
            body,
            // 方案 C：多选态动作不再挂在右上角，改为贴底工具条（浮岛 dock
            // 上方），与历史页同一套语言。
            if (multiSelectMode)
              Positioned(
                left: 0,
                right: 0,
                bottom: kcPageBottomInset(context) + kcDockedToolbarLift,
                child: KcDockedToolbar(
                  selectedCount: selectedComics.length,
                  actions: _multiSelectActions(),
                  onExit: _exitMultiSelect,
                ),
              ),
          ],
        ),
      ),
    );
  }

  void favoriteOption(String option) {
    var targetFolders = userFolderNames()
        .where((folder) => folder != favPage.folder)
        .toList();
    // 每次打开都从空勾选开始：上次勾过又被遮罩关掉的目录会残留下来，
    // 下次直接点「确认」就会把书移进那个意料之外的文件夹。
    selectedLocalFolders.clear();
    // 「已在这几个文件夹里」的集合，用于禁掉无意义的复制/移动目标。
    // 之前 added 声明后从未赋值，互斥判断是死代码。
    final selectedItems = selectedComics.keys
        .map((e) => e as FavoriteItem)
        .toList();
    final manager = LocalFavoritesManager();
    added = <String>{
      for (final item in selectedItems) ...manager.find(item.id, item.type),
    }.toList();

    showPopUpWidget(
      App.rootContext,
      StatefulBuilder(
        builder: (context, setState) {
          return PopUpWidgetScaffold(
            title: favPage.folder ?? "Unselected".tl,
            body: Padding(
              padding: EdgeInsets.only(
                bottom: context.padding.bottom + kcSpaceLg,
              ),
              child: Container(
                constraints: const BoxConstraints(
                  maxHeight: 700,
                  maxWidth: 500,
                ),
                child: Column(
                  children: [
                    Expanded(
                      child: ListView.builder(
                        itemCount: targetFolders.length + 1,
                        itemBuilder: (context, index) {
                          if (index == targetFolders.length) {
                            return SizedBox(
                              height: 36,
                              child: Center(
                                child: Button.text(
                                  onPressed: () {
                                    newFolder().then((v) {
                                      // newFolder 等待用户输入期间页面可能已被关闭。
                                      if (!mounted) return;
                                      setState(() {
                                        targetFolders = userFolderNames()
                                            .where(
                                              (folder) =>
                                                  folder != favPage.folder,
                                            )
                                            .toList();
                                      });
                                    });
                                  },
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      KcIcon(
                                        Symbols.add_circle_rounded,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 4),
                                      Text("New Folder".tl),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }
                          var folder = targetFolders[index];
                          var disabled = false;
                          if (selectedLocalFolders.isNotEmpty) {
                            if (added.contains(folder) &&
                                !added.contains(selectedLocalFolders.first)) {
                              disabled = true;
                            } else if (!added.contains(folder) &&
                                added.contains(selectedLocalFolders.first)) {
                              disabled = true;
                            }
                          }
                          return CheckboxListTile(
                            title: Row(
                              children: [
                                Text(folder),
                                const SizedBox(width: 8),
                              ],
                            ),
                            value: selectedLocalFolders.contains(folder),
                            onChanged: disabled
                                ? null
                                : (v) {
                                    setState(() {
                                      if (v!) {
                                        selectedLocalFolders.add(folder);
                                      } else {
                                        selectedLocalFolders.remove(folder);
                                      }
                                    });
                                  },
                          );
                        },
                      ),
                    ),
                    Center(
                      child: Button.filled(
                        onPressed: () {
                          if (selectedLocalFolders.isEmpty) {
                            return;
                          }
                          final manager = LocalFavoritesManager();
                          var comics = selectedComics.keys
                              .map((e) => e as FavoriteItem)
                              .toList();
                          final targets = selectedLocalFolders.toList();
                          if (option == 'move') {
                            // batchMoveFavorites 是「插入目标 + 从源删除」：
                            // 第一次迭代后源表就空了，后面几个目标查到 0 行，
                            // 于是一本都不会进去（且无任何提示）。所以先移动到
                            // 第一个目标，其余目标再从它复制。
                            manager.batchMoveFavorites(
                              favPage.folder as String,
                              targets.first,
                              comics,
                            );
                            for (final f in targets.skip(1)) {
                              manager.batchCopyFavorites(
                                targets.first,
                                f,
                                comics,
                              );
                            }
                          } else {
                            for (final f in targets) {
                              manager.batchCopyFavorites(
                                favPage.folder as String,
                                f,
                                comics,
                              );
                            }
                          }
                          Navigator.of(context).pop();
                          updateComics();
                          _cancel();
                          selectedLocalFolders.clear();
                        },
                        child: Text(option == 'move' ? "Move".tl : "Add".tl),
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

  void _checkExitSelectMode() {
    if (selectedComics.isEmpty) {
      setState(() {
        multiSelectMode = false;
      });
    }
  }

  void _cancel() {
    setState(() {
      selectedComics.clear();
      multiSelectMode = false;
    });
  }

  /// 取消收藏当前选中的全部条目。
  ///
  /// 「全部」是跨表虚拟视图，条目可能同时存在于多个文件夹（同一本书被收藏
  /// 到两个文件夹），取消收藏理应从所有文件夹移除。
  void _removeSelectedFromFavorites() {
    final items = selectedComics.keys.map((e) => e as FavoriteItem).toList();
    final manager = LocalFavoritesManager();
    if (isAllFolder) {
      // 原本逐条 [deleteComicWithId]：每本各自 notifyListeners 一次，于是
      // N 本 = N 轮全量 getAllComics()（O(N²)，删 20 本会明显卡顿）。
      // batchDeleteComicsInAllFolders 单事务删完只通知一次。
      manager.batchDeleteComicsInAllFolders(
        items.map((e) => ComicID(e.type, e.id)).toList(),
      );
    } else {
      manager.batchDeleteComics(widget.folder, items);
    }
    _cancel();
  }

  /// 当前收藏排序键（manual / recent / name）。
  String get _sortKey =>
      (appdata.settings['favoriteSort'] as String?) ?? 'recent';

  /// 文件夹管理子页（弹窗形态）：重命名 / 手动排序 / 导出 / 更新信息 / 删除。
  /// 用 ContentDialog + KcListTile，与「导入方式」等选择弹窗同一套语言；
  /// 点任一项先关弹窗再执行，避免重命名 / 删除的确认框叠在本弹窗上面。
  void _showFolderManageDialog() {
    showDialog(
      context: context,
      builder: (ctx) => ContentDialog(
        title: "Manage Folder".tl,
        subtitle: widget.folder,
        headerIcon: Symbols.folder_rounded,
        showClose: false,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _folderManageTile(
              icon: Symbols.edit_rounded,
              title: "Rename".tl,
              onTap: _renameFolder,
            ),
            _folderManageTile(
              icon: Symbols.swap_vert_rounded,
              title: "Reorder".tl,
              onTap: _reorderFolderComics,
            ),
            _folderManageTile(
              icon: Symbols.upload_rounded,
              title: "Export".tl,
              onTap: _exportFolder,
            ),
            _folderManageTile(
              icon: Symbols.refresh_rounded,
              title: "Update Comics Info".tl,
              onTap: _refreshFolderComicsInfo,
            ),
            const KcRowDivider(),
            _folderManageTile(
              icon: Symbols.delete_rounded,
              title: "Delete Folder".tl,
              color: context.colorScheme.error,
              onTap: _deleteFolder,
            ),
          ],
        ),
        actions: [
          Button.text(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text("Cancel".tl),
          ),
        ],
      ),
    );
  }

  Widget _folderManageTile({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
    Color? color,
  }) {
    return KcListTile(
      leading: KcIcon(icon, size: 18, color: color),
      title: Text(
        title,
        style: TextStyle(fontSize: kcBody, color: color),
      ),
      onTap: () {
        Navigator.of(context).pop();
        onTap();
      },
      showDivider: false,
    );
  }

  void _renameFolder() {
    showInputDialog(
      context: App.rootContext,
      title: "Rename".tl,
      hintText: "New Name".tl,
      onConfirm: (value) {
        var err = validateFolderName(value.toString());
        if (err != null) {
          return err;
        }
        LocalFavoritesManager().rename(widget.folder, value.toString());
        BookshelfLayout.onFolderRenamed(widget.folder, value.toString());
        favPage.folderList?.updateFolders();
        favPage.setFolder(false, value.toString());
        return null;
      },
    );
  }

  void _reorderFolderComics() {
    context
        .to(
          () => _ReorderComicsPage(widget.folder, (comics) {
            this.comics = comics;
            // 手动排序改了数据源，筛选缓存必须失效，
            // 否则带筛选时看到的还是旧顺序。
            _invalidateVisible();
          }),
        )
        .then((value) {
          if (mounted) {
            setState(() {});
          }
        });
  }

  void _exportFolder() {
    var json = LocalFavoritesManager().folderToJson(widget.folder);
    saveFile(data: utf8.encode(json), filename: "${widget.folder}.json");
  }

  void _refreshFolderComicsInfo() {
    updateComicsInfo(widget.folder).then((newComics) {
      if (mounted) {
        setState(() {
          comics = newComics;
          // 数据源整体换了一份，筛选缓存要跟着重算。
          _invalidateVisible();
        });
      }
    });
  }

  void _deleteFolder() {
    showConfirmDialog(
      context: App.rootContext,
      title: "Delete".tl,
      content: "Delete folder '@f' ?".tlParams({"f": widget.folder}),
      btnColor: context.colorScheme.error,
      onConfirm: () {
        favPage.setFolder(false, null);
        LocalFavoritesManager().deleteFolder(widget.folder);
        favPage.folderList?.updateFolders();
      },
    );
  }

  /// 清除阅读状态筛选（辅助行「重置」/ 空态按钮共用）。
  void _clearFilter() {
    setState(() {
      readFilterSelect = readFilterList[0];
    });
    appdata.implicitData["local_favorites_read_filter"] = readFilterSelect;
    appdata.writeImplicitData();
    _invalidateVisible();
    // 切回「全部」会翻回分页视图，网格要自己重载一次。
    if (_usePagination) _gridKey.currentState?.refresh();
  }

  /// 空状态：当前文件夹没有收藏时，用统一角色插画 + 引导文案取代空白。
  Widget _buildEmptyState() {
    // 过滤器生效时空态必须说清「是筛选没命中」。
    //
    // 阅读状态筛选会被持久化到 implicitData，下次进来依然生效；而侧栏文件夹上
    // 的数字是总数、不受筛选影响。于是「左边显示 2、右边一片空白」看起来就像
    // 收藏丢了 —— 之前这里只说「这个文件夹是空的，去发现页添加漫画」，
    // 完全没提筛选，用户根本想不到要点筛选按钮。
    final filterActive = readFilterSelect != readFilterList[0];
    return EmptyState(
      title: filterActive
          ? "No comics match the current filter".tl
          : "This folder is empty".tl,
      subtitle: filterActive
          ? "Clear the filter to see every comic in this folder".tl
          : "Add comics from the Discover page".tl,
      actionLabel: filterActive ? "Clear filter".tl : "Browse Discover".tl,
      onAction: filterActive
          ? _clearFilter
          : () => context.to(() => const ExplorePage()),
    );
  }
}

class _ReorderComicsPage extends StatefulWidget {
  const _ReorderComicsPage(this.name, this.onReorder);

  final String name;

  final void Function(List<FavoriteItem>) onReorder;

  @override
  State<_ReorderComicsPage> createState() => _ReorderComicsPageState();
}

class _ReorderComicsPageState extends State<_ReorderComicsPage> {
  final _key = GlobalKey();
  var reorderWidgetKey = UniqueKey();
  final _scrollController = ScrollController();
  late var comics = LocalFavoritesManager().getFolderComics(widget.name);
  bool changed = false;

  static int _floatToInt8(double x) {
    return (x * 255.0).round() & 0xff;
  }

  Color lightenColor(Color color, double lightenValue) {
    int red = (_floatToInt8(color.r) + ((255 - color.r) * lightenValue))
        .round();
    int green = (_floatToInt8(color.g) + ((255 - color.g) * lightenValue))
        .round();
    int blue = (_floatToInt8(color.b) + ((255 - color.b) * lightenValue))
        .round();

    return Color.fromARGB(_floatToInt8(color.a), red, green, blue);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    if (changed) {
      // Delay to ensure navigation is completed
      Future.delayed(const Duration(milliseconds: 200), () {
        LocalFavoritesManager().reorder(comics, widget.name);
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var type = appdata.settings['comicDisplayMode'];
    var tiles = comics.map((e) {
      var comicSource = e.type.comicSource;
      return ComicTile(
        key: Key(e.hashCode.toString()),
        enableLongPressed: false,
        comic: Comic(
          e.name,
          e.coverPath,
          e.id,
          e.author,
          e.tags,
          type == 'detailed'
              ? "${e.time} | ${comicSource?.name ?? "Unknown"}"
              : "${e.type.comicSource?.name ?? "Unknown"} | ${e.time}",
          comicSource?.key ?? (e.type == ComicType.local ? "local" : "Unknown"),
          null,
          null,
        ),
      );
    }).toList();
    return Scaffold(
      appBar: Appbar(
        title: Text("Reorder".tl),
        actions: [
          Tooltip(
            message: "Information".tl,
            child: IconButton(
              icon: KcIcon(Symbols.info_rounded, size: 18),
              onPressed: () {
                showInfoDialog(
                  context: context,
                  title: "Reorder".tl,
                  content: "Long press and drag to reorder.".tl,
                );
              },
            ),
          ),
          Tooltip(
            message: "Reverse".tl,
            child: IconButton(
              icon: KcIcon(Symbols.swap_vert_rounded, size: 18),
              onPressed: () {
                setState(() {
                  comics = comics.reversed.toList();
                  changed = true;
                });
              },
            ),
          ),
        ],
      ),
      body: ReorderableBuilder<FavoriteItem>(
        key: reorderWidgetKey,
        scrollController: _scrollController,
        longPressDelay: App.isDesktop
            ? const Duration(milliseconds: 100)
            : const Duration(milliseconds: 500),
        onReorder: (reorderFunc) {
          changed = true;
          setState(() {
            comics = reorderFunc(comics);
          });
          widget.onReorder(comics);
        },
        dragChildBoxDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(kcRadius16),
          color: lightenColor(
            Theme.of(context).splashColor.withAlpha(255),
            0.2,
          ),
        ),
        builder: (children) {
          return AnimatedBuilder(
            animation: appdata.settings,
            builder: (context, _) => GridView(
              key: _key,
              controller: _scrollController,
              gridDelegate: SliverGridDelegateWithComics(
                textScale:
                    MediaQuery.textScalerOf(context).scale(kcBody) / kcBody,
              ),
              children: children,
            ),
          );
        },
        children: tiles,
      ),
    );
  }
}

/// 阅读状态筛选的可选值（chip 行的唯一数据源）。
const readFilterList = [
  'All',
  'Unread',
  'UnCompleted',
  'Completed',
  'RecentlyUpdated',
  'NotDownloaded',
];
