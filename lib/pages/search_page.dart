import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:sliver_tools/sliver_tools.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/components/quick_search.dart';
import 'package:kong_comic/foundation/listen_mixin.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/appdata.dart';
import 'package:kong_comic/foundation/colors.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/global_state.dart';
import 'package:kong_comic/pages/aggregated_search_page.dart';
import 'package:kong_comic/pages/search_result_page.dart';
import 'package:kong_comic/pages/settings/settings_page.dart';
import 'package:kong_comic/utils/app_links.dart';
import 'package:kong_comic/utils/ext.dart';
import 'package:kong_comic/utils/tags_translation.dart';
import 'package:kong_comic/utils/translations.dart';

import 'comic_details_page/comic_page.dart';
import 'comic_source_page.dart';

/// 页面统一横向栅格。
///
/// 直接用设置页那套 [kcRowInsetH]（20），不再自造 16：本页此前是 12（源胶囊）
/// / 14（本地入口）/ 16（区块标题）/ 38（搜索框）四套内缩混用，整页看着像被
/// 随手推了一把。收口成同一条竖线之后，搜索框、源胶囊、区块标题、入口行、
/// 检索选项的左边线全部落在 20 上，与设置页逐像素对齐。
const double _gutter = kcRowInsetH;

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, this.initialKeyword});

  /// 带词进入：速搜弹窗的「在网络上搜索」把本地搜到的关键词直接带过来，
  /// 落地即出结果，用户不用把同一个词再敲一遍。
  final String? initialKeyword;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> with AutoListenMixin {
  late final SearchBarController controller;

  late List<String> searchSources;

  Set<String> _selectedSources = {};
  bool _sourcePickerOpen = false;
  final _searchTextController = TextEditingController();
  Timer? _debounceTimer;

  bool get _isAggregated => _selectedSources.length > 1;

  /// 当前源的检索页数据。
  ///
  /// 三处都可能为 null：选中集合为空（所有源被禁用）、源已被删除但
  /// `searchSources` 还没刷新、源本身没有 `searchPageData`。原来双强解包
  /// 在这里会直接抛异常，改成可空后由调用方按「没有检索选项」处理。
  SearchPageData? get currentSearchPageData {
    if (_selectedSources.isEmpty) return null;
    return ComicSource.find(_selectedSources.first)?.searchPageData;
  }

  var focusNode = FocusNode();

  var options = <String>[];

  void update() {
    setState(() {});
  }

  /// [allowIdJump] 为 false 时跳过「ID 直接跳转」。
  ///
  /// 速搜浮层的「在网络上搜索」必须跳过：用户从本地库带过来的是一个**书名**，
  /// 不是要打开某个源的作品 ID；而源配置里的 idMatcher 普遍写得很宽（有的就是
  /// 一串字母），普通英文书名（实测 "catch"）会被误判成 ID，直接跳进一个解析
  /// 失败的详情页。手动输入时保留原来的 ID 直达，行为不变。
  void search([String? text, bool allowIdJump = true]) {
    // 纯空白也算空：以前 `isNotEmpty` 对 " " 为 true，会向源站发一次
    // 空关键词请求，还在搜索历史里留下一条看不见的空白记录。
    final keyword = (text ?? _searchTextController.text).trim();
    if (keyword.isEmpty) {
      context.showMessage(message: "Please enter a keyword".tl);
      return;
    }

    // ID 直接跳转：仅当唯一匹配时直接跳转，多源匹配时由建议列表选择
    if (allowIdJump) {
      var matchedSources = <ComicSource>[];
      for (var source in ComicSource.enabled()) {
        if (source.idMatcher?.hasMatch(keyword) ?? false) {
          matchedSources.add(source);
        }
      }

      if (matchedSources.length == 1) {
        context
            .to(
              () => ComicPage(sourceKey: matchedSources.first.key, id: keyword),
            )
            .then((_) => update());
        return;
      }

      if (matchedSources.length > 1) {
        _showSourcePicker(matchedSources, keyword);
        return;
      }
    }

    if (_selectedSources.isEmpty) return;

    if (_isAggregated) {
      context
          .to(
            () => AggregatedSearchPage(
              keyword: keyword,
              sourceKeys: _selectedSources.toList(),
            ),
          )
          .then((_) => update());
    } else {
      final singleSource = _selectedSources.first;
      context
          .to(
            () => SearchResultPage(
              text: keyword,
              sourceKey: singleSource,
              options: options,
            ),
          )
          .then((_) => update());
    }
  }

  void _showSourcePicker(List<ComicSource> sources, String id) {
    // 四面圆角的浮起卡片（见 showKcFloatingSheet），不再用只有上两角圆的
    // 贴底全宽 bottom sheet，弹层弧度与全站 Dialog 对齐。
    showKcFloatingSheet(
      context: context,
      builder: (context) {
        final cs = Theme.of(context).colorScheme;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, kcSpaceSm, 20, kcSpaceXs),
              child: Text(
                "Multiple sources matched".tl,
                style: TextStyle(
                  fontSize: kcSubtitle,
                  fontWeight: FontWeight.w500,
                  color: cs.onSurface,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: kcSpaceLg,
                vertical: kcSpaceXs,
              ),
              child: Text(
                id,
                style: TextStyle(
                  // 例外：monospace 展示 ID，等宽下 14 明显更占宽度，按令牌规则保留 kcFont13。
                  fontSize: kcFont13,
                  fontFamily: 'monospace',
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
            ...sources.map((source) {
              final colorIndex = kcStableHash(source.key) % sourceColors.length;
              final accentColor = sourceColors[colorIndex];
              return KcListTile(
                leading: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(kcRadius8),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    source.name.substring(0, 1).toUpperCase(),
                    style: TextStyle(
                      color: sourceColor(colorIndex, cs.brightness),
                      fontWeight: FontWeight.w600,
                      fontSize: kcSubtitle,
                    ),
                  ),
                ),
                title: Text(source.name),
                subtitle: Text("Open comic".tl),
                chevron: true,
                onTap: () {
                  Navigator.pop(context);
                  context
                      .to(() => ComicPage(sourceKey: source.key, id: id))
                      .then((_) => update());
                },
              );
            }),
            const SizedBox(height: kcSpaceSm),
          ],
        );
      },
    );
  }

  var suggestions = <Pair<String, TranslationType>>[];

  bool canHandleUrl(String text) {
    if (!text.isURL) return false;
    for (var source in ComicSource.enabled()) {
      if (source.linkHandler != null) {
        var uri = Uri.parse(text);
        if (source.linkHandler!.domains.contains(uri.host)) {
          return true;
        }
      }
    }
    return false;
  }

  void findSuggestions() {
    var text = _searchTextController.text.split(" ").last;
    var suggestions = this.suggestions;

    suggestions.clear();

    if (canHandleUrl(_searchTextController.text)) {
      suggestions.add(Pair("**URL**", TranslationType.other));
    } else {
      var text = _searchTextController.text;

      for (var comicSource in ComicSource.enabled()) {
        if (comicSource.idMatcher?.hasMatch(text) ?? false) {
          suggestions.add(
            Pair("**${comicSource.key}**", TranslationType.other),
          );
        }
      }
    }

    // 所有源都被禁用时选中集合为空，`first` 会直接抛 StateError —— 这里必须
    // 先判空，否则在搜索框里随手敲一个字符就崩。
    final suggestionSource = _selectedSources.isEmpty
        ? null
        : ComicSource.find(_selectedSources.first);
    if (!(suggestionSource?.enableTagsSuggestions ?? false)) {
      update();
      return;
    }

    bool check(String text, String key, String value) {
      if (text.removeAllBlank == "") {
        return false;
      }
      if (key.length >= text.length && key.substring(0, text.length) == text ||
          (key.contains(" ") &&
              key.split(" ").last.length >= text.length &&
              key.split(" ").last.substring(0, text.length) == text)) {
        return true;
      } else if (value.length >= text.length && value.contains(text)) {
        return true;
      }
      return false;
    }

    void find(Map<String, String> map, TranslationType type) {
      for (var element in map.entries) {
        if (suggestions.length > 100) {
          break;
        }
        if (check(text, element.key, element.value)) {
          suggestions.add(Pair(element.key, type));
        }
      }
    }

    find(TagsTranslation.femaleTags, TranslationType.female);
    find(TagsTranslation.maleTags, TranslationType.male);
    find(TagsTranslation.parodyTags, TranslationType.parody);
    find(TagsTranslation.characterTranslations, TranslationType.character);
    find(TagsTranslation.otherTags, TranslationType.other);
    find(TagsTranslation.mixedTags, TranslationType.mixed);
    find(TagsTranslation.languageTranslations, TranslationType.language);
    find(TagsTranslation.artistTags, TranslationType.artist);
    find(TagsTranslation.groupTags, TranslationType.group);
    find(TagsTranslation.cosplayerTags, TranslationType.cosplayer);
    update();
  }

  @override
  void initState() {
    findSearchSources();
    _selectedSources = searchSources.take(1).toSet();
    var defaultSearchTarget = appdata.settings['defaultSearchTarget'];
    if (defaultSearchTarget is String &&
        searchSources.contains(defaultSearchTarget)) {
      _selectedSources = {defaultSearchTarget};
    } else if (defaultSearchTarget == "_aggregated_") {
      // 设置里的「默认聚合」直接体现为「全选胶囊被选中」，不再另立模式档。
      _selectedSources = searchSources.toSet();
    }
    if (_selectedSources.isNotEmpty) {
      useDefaultOptions();
    }
    controller = SearchBarController(onSearch: search);
    // 带词进入：首帧之后再发搜索——initState 里直接 push 结果页会和本页的
    // 入场动画抢路由。输入框同步填上，返回时能看到搜的是什么。
    final initialKeyword = widget.initialKeyword?.trim();
    if (initialKeyword != null && initialKeyword.isNotEmpty) {
      _searchTextController.text = initialKeyword;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) search(initialKeyword, false);
      });
    }
    listen(appdata.settings, updateSearchSourcesIfNeeded);
    super.initState();
  }

  @override
  void dispose() {
    focusNode.dispose();
    _searchTextController.dispose();
    _debounceTimer?.cancel();
    super.dispose();
  }

  void findSearchSources() {
    var all = ComicSource.enabled()
        .where((e) => e.searchPageData != null)
        .map((e) => e.key)
        .toList();
    var settings = appdata.settings['searchSources'] as List;
    var sources = <String>[];
    for (var source in settings) {
      if (all.contains(source)) {
        sources.add(source);
      }
    }
    searchSources = sources;
    // 移除不再存在的源
    _selectedSources.removeWhere((s) => !searchSources.contains(s));
    if (_selectedSources.isEmpty && searchSources.isNotEmpty) {
      _selectedSources = {searchSources.first};
    }
    if (searchSources.length < 2 && _selectedSources.length > 1) {
      // 源被删到只剩一个时多选已无意义，收回到这一个源。
      _selectedSources = {_selectedSources.first};
    }
  }

  void updateSearchSourcesIfNeeded() {
    var old = searchSources;
    findSearchSources();
    if (old.isEqualTo(searchSources)) {
      return;
    }
    setState(() {});
  }

  void manageSearchSources() {
    showPopUpWidget(App.rootContext, setSearchSourcesWidget());
  }

  Widget buildEmpty() {
    if (ComicSource.isEmpty) {
      return Column(
        children: [
          const Appbar(title: Text("")),
          Expanded(
            child: EmptyState(
              title: "No Search Sources".tl,
              subtitle: "Please add some sources first".tl,
              actionLabel: "Manage".tl,
              onAction: () => context.to(() => const ComicSourcePage()),
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        const Appbar(title: Text("")),
        Expanded(
          child: EmptyState(
            title: "No Search Sources".tl,
            subtitle: "Please check your settings".tl,
            actionLabel: "Manage".tl,
            onAction: manageSearchSources,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (searchSources.isEmpty) {
      return buildEmpty();
    }
    // 头部搜索框保持原位（不整页抬起），但滚动区必须知道键盘高度：原来
    // removeViewInsets 把 IME inset 从整棵子树抹掉，键盘弹出后建议/历史的
    // 下半屏被盖住且滚不到。改成在 slivers 末尾补一段与键盘等高的留白。
    final imeInset = MediaQuery.viewInsetsOf(context).bottom;
    return MediaQuery.removeViewInsets(
      context: context,
      removeBottom: true,
      child: RepaintBoundary(
        child: Column(
          children: [
            _buildHeader(),
            _buildSourcePicker(),
            Expanded(
              child: SmoothCustomScrollView(
                slivers: [
                  ...buildSlivers(),
                  SliverPadding(
                    padding: EdgeInsets.only(bottom: imeInset),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Iterable<Widget> buildSlivers() sync* {
    if (suggestions.isNotEmpty) {
      yield buildSuggestions(context);
    } else {
      // 方案 C：搜索框下方紧接单条离线入口，随后是卡片式纵向搜索历史，
      // 最底是单源检索选项，视觉干净克制且不重复。
      yield const _LocalSearchEntry();
      if (appdata.searchHistory.isNotEmpty) {
        yield _SearchHistory(search);
      } else {
        yield _EmptySearchHint();
      }
      yield SliverAnimatedPaintExtent(
        duration: kcReduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        child: buildSearchOptions(),
      );
    }
  }

  /// 顶栏源胶囊触发器对应的可折叠 2 列源选择网格卡片。
  Widget _buildSourcePicker() {
    final cs = Theme.of(context).colorScheme;
    final sources = searchSources
        .map(ComicSource.find)
        .whereType<ComicSource>()
        .toList();
    final allSelected =
        searchSources.isNotEmpty && _selectedSources.length == searchSources.length;

    return AnimatedSize(
      duration: kcReduceMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: !_sourcePickerOpen
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.fromLTRB(_gutter, 0, _gutter, kcSpaceMd),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(kcRadius16),
                  border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.45),
                  ),
                  boxShadow: kcClashCardShadow(context),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(kcSpaceMd),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            "Search Sources".tl,
                            style: TextStyle(
                              fontSize: kcCaption,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                          ),
                          const SizedBox(width: kcSpaceSm),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: kcSpaceSm,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(kcRadius8),
                            ),
                            child: Text(
                              "${_selectedSources.length}/${sources.length}",
                              style: TextStyle(
                                fontSize: kcCaption,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [FontFeature.tabularFigures()],
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const Spacer(),
                          GestureDetector(
                            onTap: () {
                              setState(() {
                                _selectedSources = allSelected
                                    ? {searchSources.first}
                                    : searchSources.toSet();
                                if (_selectedSources.length == 1) {
                                  useDefaultOptions();
                                }
                              });
                            },
                            behavior: HitTestBehavior.opaque,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: kcSpaceXs,
                                vertical: kcSpaceXs,
                              ),
                              child: Text(
                                allSelected ? "Single source".tl : "Select all".tl,
                                style: TextStyle(
                                  fontSize: kcCaption,
                                  fontWeight: FontWeight.w600,
                                  color: kcBrandAdaptive(context),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: kcSpaceSm),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.sizeOf(context).height * 0.36,
                        ),
                        child: SingleChildScrollView(
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              const gap = kcSpaceSm;
                              final tileWidth =
                                  ((constraints.maxWidth - gap) / 2).clamp(100.0, double.infinity);
                              return Wrap(
                                spacing: gap,
                                runSpacing: gap,
                                children: [
                                  for (final source in sources)
                                    _buildSourceGridTile(
                                      source: source,
                                      width: tileWidth,
                                      selected: _selectedSources.contains(source.key),
                                    ),
                                ],
                              );
                            },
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

  Widget _buildSourceGridTile({
    required ComicSource source,
    required double width,
    required bool selected,
  }) {
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: () {
        setState(() {
          if (_selectedSources.length == 1) {
            _selectedSources = {source.key};
            useDefaultOptions();
            return;
          }
          if (_selectedSources.contains(source.key)) {
            if (_selectedSources.length > 1) {
              _selectedSources.remove(source.key);
            }
          } else {
            _selectedSources.add(source.key);
          }
          if (_selectedSources.length == 1) {
            useDefaultOptions();
          }
        });
      },
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: kcReduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 150),
        width: width,
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: kcSpaceMd),
        decoration: BoxDecoration(
          color: selected ? cs.onSurface : cs.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(kcRadius10),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                source.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: kcCaption,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? cs.surface : cs.onSurface,
                ),
              ),
            ),
            if (selected) ...[
              const SizedBox(width: kcSpaceXs),
              KcIcon(
                Symbols.check_rounded,
                size: 15,
                color: cs.surface,
              ),
            ],
          ],
        ),
      ),
    );
  }

  void useDefaultOptions() {
    if (_selectedSources.isEmpty) {
      options = [];
      return;
    }
    final searchOptions = currentSearchPageData?.searchOptions ?? [];
    options = searchOptions.map((e) => e.uiDefaultValue).toList();
  }

  Widget buildSearchOptions() {
    if (_isAggregated || _selectedSources.isEmpty) {
      return const SliverToBoxAdapter(child: SizedBox());
    }

    var children = <Widget>[];

    final searchOptions = currentSearchPageData?.searchOptions ?? [];
    if (searchOptions.length != options.length) {
      useDefaultOptions();
    }
    if (searchOptions.isEmpty) {
      return const SliverToBoxAdapter(child: SizedBox());
    }
    for (int i = 0; i < searchOptions.length; i++) {
      final option = searchOptions[i];
      children.add(
        SearchOptionWidget(
          option: option,
          value: options[i],
          onChanged: (value) {
            options[i] = value;
            update();
          },
          sourceKey: _selectedSources.first,
        ),
      );
    }

    return SliverToBoxAdapter(
      child: Container(
        width: double.infinity,
        // 上 8 + 首组自带 16 = 24，与设置页分区标题的 18 / 6 节奏同量级；
        // 组间 16、标签到胶囊 8，形成「块松、组中、标签贴身」的三级节奏。
        padding: const EdgeInsets.fromLTRB(_gutter, kcSpaceSm, _gutter, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }

  Widget buildSuggestions(BuildContext context) {
    bool check(String text, String key, String value) {
      if (text.removeAllBlank == "") {
        return false;
      }
      if (key.length >= text.length && key.substring(0, text.length) == text ||
          (key.contains(" ") &&
              key.split(" ").last.length >= text.length &&
              key.split(" ").last.substring(0, text.length) == text)) {
        return true;
      } else if (value.length >= text.length && value.contains(text)) {
        return true;
      }
      return false;
    }

    void onSelected(String text, TranslationType? type) {
      var words = _searchTextController.text.split(" ");
      if (words.length >= 2 &&
          check(
            "${words[words.length - 2]} ${words[words.length - 1]}",
            text,
            text.translateTagIfNeed,
          )) {
        _searchTextController.text = _searchTextController.text.replaceLast(
          "${words[words.length - 2]} ${words[words.length - 1]}",
          "",
        );
      } else {
        _searchTextController.text = _searchTextController.text.replaceLast(
          words[words.length - 1],
          "",
        );
      }
      final source = ComicSource.find(_selectedSources.first);
      String insert;
      if (source?.onTagSuggestionSelected != null) {
        insert = source!.onTagSuggestionSelected!(type?.name ?? '', text);
      } else {
        var t = text;
        if (t.contains(' ')) t = "'$t'";
        insert = type != null ? "${type.name}:$t" : t;
      }
      _searchTextController.text += "$insert ";
      suggestions.clear();
      update();
      focusNode.requestFocus();
    }

    bool showMethod = context.width < 600;
    bool showTranslation = App.locale.languageCode == "zh";
    Widget buildItem(Pair<String, TranslationType> value) {
      final cs = Theme.of(context).colorScheme;
      final typeColor = translationTypeColor(value.right, cs);
      if (value.left == "**URL**") {
        return KcListTile(
          leading: KcIcon(Symbols.link_rounded, size: 18),
          title: Text("Open link".tl),
          subtitle: Text(
            _searchTextController.text,
            maxLines: 1,
            overflow: TextOverflow.fade,
          ),
          chevron: true,
          onTap: () {
            setState(() {
              suggestions.clear();
            });
            handleAppLink(Uri.parse(_searchTextController.text));
          },
        );
      }

      if (RegExp(r"^\*\*.*\*\*$").hasMatch(value.left)) {
        var key = value.left.substring(2, value.left.length - 2);
        var comicSource = ComicSource.find(key);
        if (comicSource == null) {
          return const SizedBox();
        }
        // 为每个源分配稳定的颜色标识
        final colorIndex = kcStableHash(key) % sourceColors.length;
        final accentColor = sourceColors[colorIndex];
        return KcListTile(
          leading: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(kcRadius8),
            ),
            alignment: Alignment.center,
            child: Text(
              comicSource.name.substring(0, 1).toUpperCase(),
              style: TextStyle(
                color: sourceColor(colorIndex, cs.brightness),
                fontWeight: FontWeight.w600,
                fontSize: kcBody,
              ),
            ),
          ),
          title: Text(
            "${"Open comic".tl}: ${comicSource.name}",
            style: const TextStyle(fontWeight: FontWeight.w500),
          ),
          subtitle: Text(
            _searchTextController.text,
            maxLines: 1,
            overflow: TextOverflow.fade,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: kcCaption,
            ),
          ),
          chevron: true,
          onTap: () {
            context.to(
              () => ComicPage(sourceKey: key, id: _searchTextController.text),
            );
          },
        );
      }

      var subTitle = TagsTranslation.translationTagWithNamespace(
        value.left,
        value.right.name,
      );
      return KcListTile(
        leading: Container(
          width: 6,
          height: 24,
          decoration: BoxDecoration(
            color: typeColor,
            borderRadius: BorderRadius.circular(kcRadius3),
          ),
        ),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Expanded(
              child: Text(
                value.left,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (!showMethod) const SizedBox(width: 12),
            if (!showMethod && showTranslation)
              // 平板/横屏分支里译文直接贴在标题后面，长 tag 会把 Row 撑破。
              // 给宽度上限 + 单行省略；outline 深色下约 2:1，改副标题角色色。
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: Text(
                  subTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: kcBody,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
        subtitle: (showMethod && showTranslation) ? Text(subTitle) : null,
        trailing: Text(
          value.right.name,
          style: TextStyle(
            fontSize: kcCaption,
            color: typeColor,
            fontWeight: FontWeight.w500,
          ),
        ),
        onTap: () => onSelected(value.left, value.right),
      );
    }

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          // 分区标题走设置页那套（原来用的是列表行，标题行和下面的建议行
          // 长得一模一样，分不出层级）。
          child: KcSectionHeader(
            title: "Suggestions".tl,
            icon: KcIcon(Symbols.lan_rounded, size: 16),
            trailing: GestureDetector(
              onTap: () {
                suggestions.clear();
                update();
              },
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                child: KcIcon(Symbols.close_rounded, size: 16, color: Theme.of(
                    context,
                  ).colorScheme.onSurfaceVariant.withValues(alpha: 0.7)),
              ),
            ),
          ),
        ),
        SliverList(
          delegate: SliverChildBuilderDelegate((context, index) {
            return buildItem(suggestions[index]);
          }, childCount: suggestions.length),
        ),
      ],
    );
  }

  Widget _buildSourceTrigger() {
    final cs = Theme.of(context).colorScheme;
    final count = _selectedSources.length;
    final String label;
    if (count == 1) {
      label = ComicSource.find(_selectedSources.first)?.name ?? "Search Sources".tl;
    } else if (count == searchSources.length && count > 1) {
      label = "${"All".tl} $count";
    } else {
      label = "@count sources".tlParams({"count": count});
    }
    return GestureDetector(
      onTap: () => setState(() => _sourcePickerOpen = !_sourcePickerOpen),
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        height: kcMinTapTarget,
        child: Center(
          widthFactor: 1,
          child: AnimatedContainer(
            duration: kcReduceMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 150),
            height: 32,
            constraints: const BoxConstraints(maxWidth: 136),
            padding: const EdgeInsets.only(left: kcSpaceMd, right: kcSpaceSm),
            decoration: BoxDecoration(
              color: cs.onSurface,
              borderRadius: BorderRadius.circular(kcRadius22),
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
                      fontWeight: FontWeight.w600,
                      color: cs.surface,
                    ),
                  ),
                ),
                const SizedBox(width: kcSpaceXs),
                AnimatedRotation(
                  turns: _sourcePickerOpen ? 0.5 : 0.0,
                  duration: kcReduceMotion(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  child: KcIcon(
                    Symbols.keyboard_arrow_down_rounded,
                    size: 15,
                    color: cs.surface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final pasted = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (pasted.isEmpty) {
      context.showMessage(message: "Please enter a keyword".tl);
      return;
    }
    _searchTextController.text = pasted;
    _searchTextController.selection = TextSelection.collapsed(
      offset: pasted.length,
    );
    findSuggestions();
    setState(() {});
  }

  /// 顶栏：返回 + 页面标题 + 唯一源胶囊触发器 + 源管理，下面一行是浮起白底搜索条。
  Widget _buildHeader() {
    final cs = Theme.of(context).colorScheme;
    final topPad = MediaQuery.of(context).padding.top;
    return Column(
      children: [
        SizedBox(height: topPad),
        SizedBox(
          height: kcRootTopBarHeight,
          child: Row(
            children: [
              const SizedBox(width: kcSpaceSm),
              Tooltip(
                message: "Back".tl,
                child: IconButton(
                  icon: const KcIcon(Symbols.chevron_left_rounded, size: kcBackIconSize),
                  onPressed: () => Navigator.maybePop(context),
                ),
              ),
              const SizedBox(width: kcSpaceSm),
              Expanded(
                child: Text(
                  "Search".tl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: kcTitleMain,
                    fontWeight: FontWeight.bold,
                    color: cs.onSurface,
                  ),
                ),
              ),
              _buildSourceTrigger(),
              const SizedBox(width: kcSpaceXs),
              Tooltip(
                message: "Manage Sources".tl,
                child: IconButton(
                  icon: KcIcon(Symbols.settings_rounded, size: 22, color: cs.onSurfaceVariant),
                  onPressed: manageSearchSources,
                ),
              ),
              const SizedBox(width: kcSpaceSm),
            ],
          ),
        ),
        const SizedBox(height: kcSpaceXs),
        _buildSearchField(),
        const SizedBox(height: kcSpaceMd),
      ],
    );
  }

  /// 搜索框：方案 C 浮起白底圆角卡片，空态右侧提供「粘贴」快捷按钮，输入后切换为清除 + 搜索。
  Widget _buildSearchField() {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _gutter),
      child: ListenableBuilder(
        listenable: _searchTextController,
        builder: (context, _) {
          final hasText = _searchTextController.text.isNotEmpty;
          return Container(
            height: 48,
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(kcRadius16),
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.45),
              ),
              boxShadow: kcClashCardShadow(context),
            ),
            clipBehavior: Clip.antiAlias,
            child: Row(
              children: [
                const SizedBox(width: kcSpaceMd),
                KcIcon(Symbols.search_rounded, size: 18, color: cs.onSurfaceVariant),
                const SizedBox(width: kcSpaceSm),
                Expanded(
                  child: TextField(
                    focusNode: focusNode,
                    controller: _searchTextController,
                    textAlignVertical: TextAlignVertical.center,
                    decoration: InputDecoration(
                      hintText: 'Search comics, authors or links'.tl,
                      hintStyle: TextStyle(
                        color: cs.onSurfaceVariant.withValues(alpha: 0.6),
                        fontSize: kcBody,
                      ),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                    style: TextStyle(fontSize: kcBody, color: cs.onSurface),
                    textInputAction: TextInputAction.search,
                    keyboardType: TextInputType.text,
                    onSubmitted: (text) {
                      // 中文 IME 组合态（候选词未上屏）时吞掉回车，不误提交。
                      kcImeGuardedSubmit(_searchTextController, () {
                        if (text.isNotEmpty) {
                          suggestions.clear();
                          search(text);
                        }
                      });
                    },
                    onChanged: (_) {
                      _debounceTimer?.cancel();
                      _debounceTimer = Timer(
                        const Duration(milliseconds: 300),
                        () {
                          if (_searchTextController.text.isNotEmpty) {
                            findSuggestions();
                          } else {
                            suggestions.clear();
                            update();
                          }
                        },
                      );
                    },
                  ),
                ),
                if (!hasText)
                  GestureDetector(
                    onTap: _pasteFromClipboard,
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.only(right: kcSpaceSm),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: kcSpaceSm,
                          vertical: kcSpaceXs,
                        ),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(kcRadius8),
                        ),
                        child: Text(
                          "Paste".tl,
                          style: TextStyle(
                            fontSize: kcCaption,
                            fontWeight: FontWeight.w500,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (hasText)
                  GestureDetector(
                    onTap: () {
                      _searchTextController.clear();
                      suggestions.clear();
                      setState(() {});
                      focusNode.requestFocus();
                    },
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: kcSpaceSm,
                        vertical: kcSpaceMd,
                      ),
                      child: KcIcon(
                        Symbols.close_rounded,
                        size: 16,
                        color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                      ),
                    ),
                  ),
                if (hasText)
                  GestureDetector(
                    onTap: () {
                      suggestions.clear();
                      search(_searchTextController.text);
                    },
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(kcSpaceSm, kcSpaceMd, kcSpaceMd, kcSpaceMd),
                      child: Text(
                        "Search".tl,
                        style: TextStyle(
                          fontSize: kcBody,
                          fontWeight: FontWeight.w600,
                          color: kcBrandAdaptive(context),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class SearchOptionWidget extends StatelessWidget {
  const SearchOptionWidget({
    super.key,
    required this.option,
    required this.value,
    required this.onChanged,
    required this.sourceKey,
  });

  final SearchOptions option;

  final String value;

  final void Function(String) onChanged;

  final String sourceKey;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      // 横向内缩由外层（`buildSearchOptions` 的 20）统一处理，这里只留纵向
      // 节奏 —— 之前两层各加 16/20，标签和胶囊比页面其它内容多缩进了 16。
      // 上 16 对应「组与组之间」，组内标签到胶囊固定 8。
      padding: const EdgeInsets.only(top: kcSpaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: kcSpaceSm),
            child: Text(
              option.label.ts(sourceKey),
              style: TextStyle(
                fontSize: kcCaption,
                // 与 KcSectionHeader 完全同款：同字号、同字重、同字距、同行高，
                // 让「检索选项」的组标题和页面里其它分区标题是同一套字。
                height: 1.35,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
                color: cs.onSurfaceVariant.withValues(alpha: 0.75),
              ),
            ),
          ),
          if (option.type == 'select' || option.type == 'multi-select')
            Wrap(
              runSpacing: 8,
              spacing: 8,
              children: option.options.entries.map((e) {
                final isSelected = option.type == 'select'
                    ? value == e.key
                    : _decodeMultiSelect(value).contains(e.key);
                return _SearchChip(
                  label: e.value.ts(sourceKey),
                  selected: isSelected,
                  onTap: () {
                    if (option.type == 'select') {
                      onChanged(e.key);
                    } else {
                      var list = _decodeMultiSelect(value);
                      if (list.contains(e.key)) {
                        list.remove(e.key);
                      } else {
                        list.add(e.key);
                      }
                      onChanged(jsonEncode(list));
                    }
                  },
                );
              }).toList(),
            ),
          if (option.type == 'dropdown')
            _OptionDropdown(
              current: option.options[value],
              values: option.options.values.toList(),
              onTap: (index) {
                onChanged(option.options.keys.elementAt(index));
              },
            ),
        ],
      ),
    );
  }
}

/// 全页唯一的胶囊样式 —— 源选择、检索选项共用。
///
/// 之前源胶囊是纯填充、检索选项是描边，两种「按钮感」并存；统一成填充后，
/// 选中态只靠「浅品牌底 + 品牌字 + 加粗」区分，页面里只剩一种标签语言。
class _SearchChip extends StatelessWidget {
  const _SearchChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // 视觉仍是 32dp 胶囊，外层 48dp 是命中区：源胶囊之间只隔 8dp，
    // 原来 32dp 热区在大字号 / 单手操作时容易点空或误点邻项。
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        height: kcMinTapTarget,
        // widthFactor 必须给：Wrap 传下来的是有界宽度，Center(Align) 默认会
        // 撑满整行，于是 8 枚胶囊排成 8 行、再被卡片高度裁掉大半，看起来
        // 就像「源不齐全」。收到内容宽之后一行能放 3~4 枚，全部源都可见。
        child: Center(
          widthFactor: 1,
          child: AnimatedContainer(
            duration: kcReduceMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 150),
            height: 32,
            // 短源名（两三个字）给一个最小宽度，居中排布时整排胶囊才不会
            // 长短参差到像随机散落；长文案仍然按文字宽度自然撑开。
            constraints: const BoxConstraints(minWidth: 56),
            padding: const EdgeInsets.symmetric(horizontal: kcSpaceMd),
            decoration: BoxDecoration(
              color: selected
                  ? cs.onSurface
                  : cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(kcRadius22),
              border: selected
                  ? null
                  : Border.all(color: kcTonalBorder(context), width: kcHairline),
            ),
            // 宽度必须收到文字上。带 alignment 的 Container 在 Wrap（有界宽）里
            // 会拉满整行 —— 检索选项的 select / multi-select 就渲染成一排满宽
            // 长条，跟源胶囊判若两物。Center(widthFactor: 1) 只吃文字宽，
            // 同时在 32 高里把文字水平垂直都居中。
            child: Center(
              widthFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: kcBody,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected
                        ? cs.surface
                        : cs.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 检索选项里的下拉 —— 视觉与 [_SearchChip] 同族。
///
/// 原来这里用的是通用 `Select`（1dp 描边小方框 + 品牌红箭头）：同一块区域里
/// 一组是填充胶囊、一组是描边方框，两种「按钮感」并排，还都叫「选项」。
/// 现在换成同款填充胶囊，只在尾部多一颗下箭头表明「点了会弹菜单」；点开仍是
/// 原生弹出菜单，交互与原来一致。
class _OptionDropdown extends StatelessWidget {
  const _OptionDropdown({
    required this.current,
    required this.values,
    required this.onTap,
  });

  final String? current;

  final List<String> values;

  final void Function(int index) onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // 源给了 dropdown 类型但没填选项（配置写错）时，showMenu 会因 items 为空
    // 抛断言；这里直接不出这颗胶囊，比整页崩掉好。
    if (values.isEmpty) return const SizedBox.shrink();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        final box = context.findRenderObject() as RenderBox;
        final offset = box.localToGlobal(Offset.zero);
        final size = box.size;
        // 菜单至少 160 宽，避免「全部」这种短值弹出一个只有两个字宽的面板。
        final width = size.width < 160 ? 160.0 : size.width;
        showMenu<int>(
          elevation: 3,
          // 用比页面更高一层的容器色：菜单底与页底同色时，弹出层看起来像
          // 「页面被裁了个洞」，而不是浮在内容之上。
          color: cs.surfaceContainerHigh,
          context: context,
          useRootNavigator: true,
          constraints: BoxConstraints(minWidth: width, maxWidth: width),
          position: RelativeRect.fromLTRB(
            offset.dx,
            offset.dy + size.height + 4,
            offset.dx + width,
            offset.dy,
          ),
          items: [
            for (int i = 0; i < values.length; i++)
              PopupMenuItem<int>(
                height: 46,
                value: i,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        values[i].tl,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: kcBody,
                          fontWeight: values[i] == current
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: values[i] == current
                              ? kcBrandAdaptive(context)
                              : cs.onSurface,
                        ),
                      ),
                    ),
                    // 菜单里标出「现在选的是哪个」—— 原来只能靠记住胶囊上的
                    // 文字再回来比一遍。
                    if (values[i] == current)
                      KcIcon(Symbols.check_circle_rounded, size: 16, color: kcBrandAdaptive(context)),
                  ],
                ),
              ),
          ],
        ).then((index) {
          if (index != null) onTap(index);
        });
      },
      child: AnimatedContainer(
        duration: kcReduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 150),
        height: 32,
        padding: const EdgeInsets.fromLTRB(kcSpaceMd, 0, kcSpaceSm, 0),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(kcRadius22),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              (current ?? '').tl,
              maxLines: 1,
              style: TextStyle(fontSize: kcBody, color: cs.onSurfaceVariant),
            ),
            const SizedBox(width: 4),
            KcIcon(Symbols.keyboard_arrow_down_rounded, size: 14, color: cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class _SearchHistory extends StatefulWidget {
  const _SearchHistory(this.search);

  final void Function(String) search;

  @override
  State<_SearchHistory> createState() => _SearchHistoryState();
}

class _SearchHistoryState extends State<_SearchHistory> {
  void _remove(String item) {
    appdata.removeSearchHistory(item);
    appdata.saveData();
    // appdata 的变更不等于本页 rebuild（本页只监听 settings），手动刷一次，
    // 否则删掉的词要等下次进页面才消失。
    if (mounted) setState(() {});
  }

  void _clear() {
    appdata.clearSearchHistory();
    appdata.saveData();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final history = appdata.searchHistory;
    if (history.isEmpty) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          KcSectionHeader(
            title: "Search History".tl,
            icon: const KcIcon(Symbols.schedule_rounded, size: 16),
            trailing: GestureDetector(
              onTap: _clear,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: kcSpaceXs,
                  vertical: kcSpaceXs,
                ),
                child: Text(
                  "Clear".tl,
                  style: TextStyle(
                    fontSize: kcCaption,
                    fontWeight: FontWeight.w500,
                    color: kcBrandAdaptive(context),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              _gutter,
              0,
              _gutter,
              kcSpaceMd + MediaQuery.paddingOf(context).bottom,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(kcRadius16),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.45),
                ),
                boxShadow: kcClashCardShadow(context),
              ),
              child: Material(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(kcRadius16),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (int i = 0; i < history.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          thickness: 1,
                          indent: kcSpaceMd,
                          endIndent: kcSpaceMd,
                          color: cs.outlineVariant.withValues(alpha: 0.35),
                        ),
                      _HistoryRow(
                        item: history[i],
                        onTap: () => widget.search(history[i]),
                        onRemove: () => _remove(history[i]),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    required this.item,
    required this.onTap,
    required this.onRemove,
  });

  final String item;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      onLongPress: onRemove,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kcMinTapTarget),
        child: Padding(
          padding: const EdgeInsets.only(left: kcSpaceMd, right: kcSpaceXs),
          child: Row(
            children: [
              KcIcon(
                Symbols.schedule_rounded,
                size: 16,
                color: cs.onSurfaceVariant.withValues(alpha: 0.65),
              ),
              const SizedBox(width: kcSpaceSm),
              Expanded(
                child: Text(
                  item,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: kcBody, color: cs.onSurface),
                ),
              ),
              GestureDetector(
                onTap: onRemove,
                behavior: HitTestBehavior.opaque,
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: Center(
                    child: KcIcon(
                      Symbols.close_rounded,
                      size: 16,
                      color: cs.onSurfaceVariant.withValues(alpha: 0.6),
                    ),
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

/// 空输入时的引导：一句话 + 没有大图标占位，把纵向空间让给下面的入口行。
class _EmptySearchHint extends StatelessWidget {
  const _EmptySearchHint();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(_gutter, kcSpaceLg, _gutter, 0),
        child: Row(
          children: [
            KcIcon(Symbols.search_rounded, size: 18, color: cs.onSurfaceVariant.withValues(alpha: 0.4)),
            const SizedBox(width: kcSpaceSm),
            Expanded(
              child: Text(
                "Start typing to search".tl,
                style: TextStyle(
                  fontSize: kcBody,
                  color: cs.onSurfaceVariant.withValues(alpha: 0.8),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 本地库搜索入口：紧贴搜索框下方的单条白底卡片（支持离线）。
class _LocalSearchEntry extends StatelessWidget {
  const _LocalSearchEntry();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final brand = kcBrandAdaptive(context);
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(_gutter, 0, _gutter, kcSpaceSm),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(kcRadius16),
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: 0.45),
            ),
            boxShadow: kcClashCardShadow(context),
          ),
          child: Material(
            color: cs.surfaceContainerLow,
            borderRadius: BorderRadius.circular(kcRadius16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => showQuickSearch(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: kcSpaceMd,
                  vertical: kcSpaceMd,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: brand.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(kcRadius10),
                      ),
                      alignment: Alignment.center,
                      child: KcIcon(Symbols.bookmark_rounded, size: 18, color: brand),
                    ),
                    const SizedBox(width: kcSpaceMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            "Search favorites & history".tl,
                            style: TextStyle(
                              fontSize: kcBody,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            "Works offline".tl,
                            style: TextStyle(
                              fontSize: kcCaption,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    KcIcon(Symbols.chevron_right_rounded, size: 18, color: cs.onSurfaceVariant.withValues(alpha: 0.45)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 解码检索项里 multi-select 的当前值。
///
/// 三种历史来源都要能吃：
///   * `jsonEncode([...])` —— 用户点选后我们写回的形式；
///   * `jsonEncode("chinese")` —— 源里写了字符串 `default` 时 parser 存下来的
///     （带引号）；
///   * 裸 key `chinese` —— 源没写 `default` 时 [SearchOptions.defaultValue]
///     直接返回第一个选项的 key。
///
/// 以前这里是 `jsonDecode(value) as List`，第三种和第二种都会抛异常，而这段
/// 代码在 build 里 —— 只要某个源有 multi-select 且没写 default，搜索页必红屏。
List<String> _decodeMultiSelect(String value) {
  if (value.isEmpty) return const [];
  try {
    final decoded = jsonDecode(value);
    if (decoded is List) return decoded.map((e) => e.toString()).toList();
    if (decoded is String) return [decoded];
  } catch (_) {
    // 裸 key，落到下面
  }
  return [value];
}
