part of 'reader.dart';

/// 章节面板「高度跟着内容走」的章节数上限。
///
/// 收缩依赖 `CustomScrollView(shrinkWrap: true)`，而 shrinkWrap 为了算出
/// 总高度会**一次性布局全部子项**（SliverList 的懒加载在这里失效）。十几章
/// 察觉不到，几百章的长篇（`境界觸發者` 这类）打开面板会明显掉帧。超过这个
/// 数量就让面板撑满可用高度、恢复懒加载 —— 反正那时候内容本来也一定超出。
const _kChapterPanelShrinkLimit = 12;

class _ChaptersView extends StatefulWidget {
  const _ChaptersView(this.reader);

  final _ReaderState reader;

  @override
  State<_ChaptersView> createState() => _ChaptersViewState();
}

enum _ChapterDlFilter { all, downloaded, notDownloaded }

class _ChaptersViewState extends State<_ChaptersView> {
  bool desc = false;

  bool _searching = false;
  String _query = '';
  _ChapterDlFilter _dlFilter = _ChapterDlFilter.all;
  final TextEditingController _searchController = TextEditingController();

  late final ScrollController _scrollController;

  var downloaded = <String>[];

  @override
  void initState() {
    super.initState();
    int epIndex = widget.reader.chapter - 2;
    _scrollController = ScrollController(
      initialScrollOffset: (epIndex * 48.0).clamp(0, double.infinity),
    );
    var local = LocalManager().find(widget.reader.cid, widget.reader.type);
    if (local != null) {
      downloaded = local.downloadedChapters;
    }
  }

  void _locateCurrent(List<int> indices, int current) {
    var pos = indices.indexOf(current);
    if (pos < 0) {
      setState(() {
        _query = '';
        _searching = false;
        _searchController.clear();
        _dlFilter = _ChapterDlFilter.all;
      });
      final total = widget.reader.widget.chapters!.allChapters.length;
      pos = desc ? (total - 1 - current) : current;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final target = ((pos - 1) * 48.0).clamp(
        0.0,
        _scrollController.position.maxScrollExtent,
      );
      _scrollController.animateTo(
        target,
        duration: kcReduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _setQuery(String v) {
    setState(() => _query = v);
    _scrollToTop();
  }

  void _setDlFilter(_ChapterDlFilter f) {
    setState(() => _dlFilter = f);
    _scrollToTop();
  }

  void _scrollToTop() {
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  void _exitSearch() {
    _searchController.clear();
    setState(() {
      _query = '';
      _searching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final chapters = widget.reader.widget.chapters!;
    final current = widget.reader.chapter - 1;
    final all = chapters.allChapters.entries.toList();
    final q = _query.trim().toLowerCase();

    // 先按「搜索词 + 下载状态」筛出原始下标，再套用升/降序。
    var indices = <int>[];
    for (var i = 0; i < all.length; i++) {
      final id = all[i].key;
      final title = all[i].value;
      if (_query.isNotEmpty && !title.toLowerCase().contains(q)) continue;
      if (_dlFilter == _ChapterDlFilter.downloaded &&
          !downloaded.contains(id)) {
        continue;
      }
      if (_dlFilter == _ChapterDlFilter.notDownloaded &&
          downloaded.contains(id)) {
        continue;
      }
      indices.add(i);
    }
    if (desc) indices = indices.reversed.toList();

    final hasFilterRow = downloaded.isNotEmpty;

    Widget filterPill(String label, _ChapterDlFilter value) {
      final selected = _dlFilter == value;
      return KcPressScale(
        pressedScale: 0.96,
        child: Material(
          color: selected
              ? kcAccentColor(context)
              : Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(kcPillRadius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _setDlFilter(value),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: kcSpaceMd,
                vertical: kcSpace6,
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: kcCaption,
                  fontWeight: FontWeight.w600,
                  color: selected
                      ? kcOnAccentColor
                      : Colors.white.withValues(alpha: 0.78),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Material(
      color: Colors.transparent,
      child: Column(
        // 面板高度跟着章节数走：外层只给了 maxHeight（居中弹窗在 contentSized
        // 时不再固定高度），这里必须 min，否则 Column 会把最大高度吃满，
        // 6 章的列表下面留出一大片空白。
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              kcSpaceSm,
              kcSpaceXs,
              kcSpaceSm,
              kcSpaceXs,
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: _searching ? "Close Search".tl : "Back".tl,
                  icon: KcIcon(
                    _searching
                        ? Symbols.chevron_left_rounded
                        : Symbols.close_rounded,
                    size: 20,
                    color: Colors.white,
                  ),
                  onPressed: _searching
                      ? _exitSearch
                      : () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: kcSpaceXs),
                Expanded(
                  child: _searching
                      ? TextField(
                          controller: _searchController,
                          autofocus: true,
                          style: const TextStyle(
                            fontSize: kcSubtitle,
                            color: Colors.white,
                          ),
                          decoration: InputDecoration.collapsed(
                            hintText: "Search chapters".tl,
                            hintStyle: TextStyle(
                              fontSize: kcSubtitle,
                              color: Colors.white.withValues(alpha: 0.55),
                            ),
                          ),
                          onChanged: _setQuery,
                        )
                      : Text(
                          "${"Chapters".tl} (${all.length})",
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: kcSectionTitle,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                ),
                if (!_searching) ...[
                  IconButton(
                    tooltip: "Locate".tl,
                    icon: KcIcon(
                      Symbols.my_location_rounded,
                      size: 18,
                      color: Colors.white.withValues(alpha: 0.85),
                    ),
                    onPressed: () => _locateCurrent(indices, current),
                  ),
                  IconButton(
                    tooltip: "Search".tl,
                    icon: const KcIcon(
                      Symbols.search_rounded,
                      size: 20,
                      color: Colors.white,
                    ),
                    onPressed: () => setState(() => _searching = true),
                  ),
                ],
                Tooltip(
                  message: "Click to change the order".tl,
                  child: KcPressScale(
                    pressedScale: 0.96,
                    child: Material(
                      color: Colors.white.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(kcPillRadius),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => setState(() => desc = !desc),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: kcSpaceMd,
                            vertical: kcSpace6,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedRotation(
                                turns: desc ? 0.5 : 0.0,
                                duration: kcReduceMotion(context)
                                    ? Duration.zero
                                    : const Duration(milliseconds: 200),
                                curve: kcSpring,
                                child: const KcIcon(
                                  Symbols.keyboard_arrow_down_rounded,
                                  size: 16,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(width: kcSpaceXs),
                              Text(
                                !desc ? "Ascending".tl : "Descending".tl,
                                style: const TextStyle(
                                  fontSize: kcCaption,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (hasFilterRow)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                kcSpaceLg,
                0,
                kcSpaceLg,
                kcSpaceSm,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: kcSpaceSm,
                  runSpacing: kcSpaceSm,
                  children: [
                    filterPill("All".tl, _ChapterDlFilter.all),
                    filterPill("Downloaded".tl, _ChapterDlFilter.downloaded),
                    filterPill(
                      "Not downloaded".tl,
                      _ChapterDlFilter.notDownloaded,
                    ),
                  ],
                ),
              ),
            ),
          // loose + shrinkWrap：章节少时卡片收到内容高度，多时由外层
          // maxHeight 截住、列表内部滚动。不能用 Expanded —— 那要求父级
          // 给确定高度，会把「跟内容走」的意图吃掉。
          //
          // shrinkWrap 只在短章节表开启：它要求一次性布局所有子项，长列表
          // 会丢掉 SliverList 的懒加载（见 [_kChapterPanelShrinkLimit]）。
          Flexible(
            fit: FlexFit.loose,
            child: SmoothCustomScrollView(
              // 浮层里的列表：鼠标态也必须能划，否则手势会落到「下拉关闭」。
              forceDragable: true,
              shrinkWrap: all.length <= _kChapterPanelShrinkLimit,
              controller: _scrollController,
              slivers: [
                SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final real = indices[index];
                    final entry = all[real];
                    return _ChapterListTile(
                      onTap: () {
                        widget.reader.toChapter(real + 1);
                        Navigator.of(context).pop();
                      },
                      title: entry.value,
                      isActive: current == real,
                      isDownloaded: downloaded.contains(entry.key),
                    );
                  }, childCount: indices.length),
                ),
                if (indices.isEmpty)
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 200,
                      child: Center(
                        child: Text(
                          "No results".tl,
                          style: TextStyle(
                            fontSize: kcBody,
                          ).withColor(cs.onSurfaceVariant),
                        ),
                      ),
                    ),
                  ),
                const SliverPadding(
                  padding: EdgeInsets.only(bottom: kcSpaceLg),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }
}

class _GroupedChaptersView extends StatefulWidget {
  const _GroupedChaptersView(this.reader);

  final _ReaderState reader;

  @override
  State<_GroupedChaptersView> createState() => _GroupedChaptersViewState();
}

class _GroupedChaptersViewState extends State<_GroupedChaptersView>
    with SingleTickerProviderStateMixin {
  ComicChapters get chapters => widget.reader.widget.chapters!;

  late final TabController tabController;

  late final ScrollController _scrollController;

  late final String initialGroupName;

  var downloaded = <String>[];

  bool _searching = false;
  String _query = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final groups = chapters.groups;
    var chapter = widget.reader.chapter;
    if (chapter < 1) chapter = 1;
    int index = 0;
    int epIndex = chapter - 1;
    while (epIndex >= 0 && index < groups.length) {
      epIndex -= chapters.getGroupByIndex(index).length;
      index++;
    }
    index = index.clamp(1, groups.length);
    final safeIndex = (index - 1).clamp(
      0,
      groups.isEmpty ? 0 : groups.length - 1,
    );
    tabController = TabController(
      length: groups.length,
      vsync: this,
      initialIndex: safeIndex,
    );
    initialGroupName = groups.isEmpty ? '' : groups.elementAt(safeIndex);
    var epIndexAtGroup = widget.reader.chapter - 1;
    for (var i = 0; i < index - 1; i++) {
      epIndexAtGroup -= chapters.getGroupByIndex(i).length;
    }
    _scrollController = ScrollController(
      initialScrollOffset: (epIndexAtGroup * 48.0).clamp(0, double.infinity),
    );
    var local = LocalManager().find(widget.reader.cid, widget.reader.type);
    if (local != null) {
      downloaded = local.downloadedChapters;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              kcSpaceSm,
              kcSpaceXs,
              kcSpaceSm,
              kcSpaceXs,
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: _searching ? "Close Search".tl : "Back".tl,
                  icon: KcIcon(
                    _searching
                        ? Symbols.chevron_left_rounded
                        : Symbols.close_rounded,
                    size: 20,
                    color: Colors.white,
                  ),
                  onPressed: _searching
                      ? () {
                          _searchController.clear();
                          setState(() {
                            _query = '';
                            _searching = false;
                          });
                        }
                      : () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: kcSpaceXs),
                Expanded(
                  child: _searching
                      ? TextField(
                          controller: _searchController,
                          autofocus: true,
                          style: const TextStyle(
                            fontSize: kcSubtitle,
                            color: Colors.white,
                          ),
                          decoration: InputDecoration.collapsed(
                            hintText: "Search chapters".tl,
                            hintStyle: TextStyle(
                              fontSize: kcSubtitle,
                              color: Colors.white.withValues(alpha: 0.55),
                            ),
                          ),
                          onChanged: (v) => setState(() => _query = v),
                        )
                      : Text(
                          "Chapters".tl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: kcSectionTitle,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                ),
                if (!_searching)
                  IconButton(
                    tooltip: "Search".tl,
                    icon: const KcIcon(
                      Symbols.search_rounded,
                      size: 20,
                      color: Colors.white,
                    ),
                    onPressed: () => setState(() => _searching = true),
                  ),
              ],
            ),
          ),
          if (_searching)
            Expanded(child: _buildSearchResults())
          else
            AppTabBar(
              controller: tabController,
              tabs: chapters.groups.map((e) => Tab(text: e)).toList(),
            ),
          if (!_searching)
            Expanded(
              child: TabViewBody(
                controller: tabController,
                children: chapters.groups.map(buildGroup).toList(),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSearchResults() {
    final cs = context.colorScheme;
    // allChapters 已按分组顺序合并成扁平映射，下标 == toChapter 的全局下标，
    // 所以搜索结果与未分组视图共用同一套「下标 → 跳转」逻辑。
    final all = chapters.allChapters.entries.toList();
    final q = _query.trim().toLowerCase();
    final indices = <int>[];
    for (var i = 0; i < all.length; i++) {
      if (_query.isEmpty || all[i].value.toLowerCase().contains(q)) {
        indices.add(i);
      }
    }
    return SmoothCustomScrollView(
      forceDragable: true,
      slivers: [
        SliverList(
          delegate: SliverChildBuilderDelegate((context, index) {
            final real = indices[index];
            final entry = all[real];
            return _ChapterListTile(
              onTap: () {
                widget.reader.toChapter(real + 1);
                Navigator.of(context).pop();
              },
              title: entry.value,
              isActive: widget.reader.chapter - 1 == real,
              isDownloaded: downloaded.contains(entry.key),
            );
          }, childCount: indices.length),
        ),
        if (indices.isEmpty)
          SliverToBoxAdapter(
            child: SizedBox(
              height: 200,
              child: Center(
                child: Text(
                  "No results".tl,
                  style: TextStyle(
                    fontSize: kcBody,
                  ).withColor(cs.onSurfaceVariant),
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    tabController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Widget buildGroup(String groupName) {
    var group = chapters.getGroup(groupName);
    return SmoothCustomScrollView(
      forceDragable: true,
      controller: initialGroupName == groupName ? _scrollController : null,
      slivers: [
        SliverList(
          delegate: SliverChildBuilderDelegate((context, index) {
            var name = group.values.elementAt(index);
            var i = 0;
            for (var g in chapters.groups) {
              if (g == groupName) {
                break;
              }
              i += chapters.getGroup(g).length;
            }
            i += index + 1;
            return _ChapterListTile(
              onTap: () {
                widget.reader.toChapter(i);
                Navigator.of(context).pop();
              },
              title: name,
              isActive: widget.reader.chapter == i,
              isDownloaded: downloaded.contains(group.keys.elementAt(index)),
            );
          }, childCount: group.length),
        ),
      ],
    );
  }
}

class _ChapterListTile extends StatelessWidget {
  const _ChapterListTile({
    required this.title,
    required this.isActive,
    required this.isDownloaded,
    required this.onTap,
  });

  final String title;

  final bool isActive;

  final bool isDownloaded;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    // 一章一行、几十上百行连排，逐行加 divider 会把这堆同质文本变成表格，
    // 扫描效率反而更低（Material 列表本来就用行高和留白分隔）。真正缺的是
    // 「哪一话是当前章」这一个状态要被一眼看出来。
    //
    // 旧版用贴边的 4dp 主色左边框：在居中浮层里它正好压在圆角上，被裁成
    // 一条悬在边缘的竖线，看着像溢出。改成整行浅主色底 + 内缩圆头色条，
    // 色条不再碰卡片边缘，行与行之间也有了「块」的区分。
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kcSpaceSm),
      child: Material(
        color: isActive
            // 深色/AMOLED 下 primary 贴近白色，同一透明度在纯黑底上的对比更弱，
            // 所以深色模式给得比浅色多一点。
            ? kcAccentColor(
                context,
              ).withValues(alpha: context.isDarkMode ? 0.14 : 0.08)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(kcRadius8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(kcRadius8),
          child: Container(
            // 行高锁死 48：_ChaptersView / _GroupedChaptersView 用
            // `epIndex * 48.0` 预计算初始滚动位置，改这里必须同步改公式。
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                // 固定 3dp 槽位：当前章显示一条圆头色条，其余行留空，
                // 保证所有章名的左边缘严格对齐。
                Container(
                  width: 3,
                  height: 20,
                  decoration: BoxDecoration(
                    color: isActive
                        ? kcAccentColor(context)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(kcRadius3),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: isActive
                        ? TextStyle(
                            fontSize: kcSubtitle,
                            color: kcBrandAdaptive(context),
                          ).bold
                        : TextStyle(fontSize: kcSubtitle),
                  ),
                ),
                // 已下载的**状态**标记，不是下载按钮：原来用 download 箭头（动作
                // 符号）只画在已下载的行上，没下载的行什么都没有 —— 看上去像
                // 「只有前两章能下载，后面的下载按钮丢了」。换成 download_done
                // （勾），语义与「已下载」一致，也解释了为什么只有部分行有图标。
                if (isDownloaded)
                  Padding(
                    padding: const EdgeInsets.only(left: kcSpaceSm),
                    child: Tooltip(
                      message: "Downloaded".tl,
                      child: KcIcon(
                        // 16dp 下 download_done 的勾尾几乎看不见，整体像「⌄」
                        // 展开箭头；纯勾才是小尺寸里唯一不会被读错的完成标记。
                        Symbols.check_rounded,
                        size: 16,
                        color: cs.onSurfaceVariant,
                      ),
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
