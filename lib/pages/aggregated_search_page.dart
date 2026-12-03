import 'dart:math' as math;

import "package:flutter/material.dart";
import 'package:shimmer_animation/shimmer_animation.dart';
import "package:kong_comic/components/components.dart";
import "package:kong_comic/foundation/app.dart";
import "package:kong_comic/foundation/appdata.dart";
import "package:kong_comic/foundation/comic_source/comic_source.dart";
import "package:kong_comic/pages/comic_details_page/comic_page.dart";
import "package:kong_comic/pages/comic_source_page.dart";
import "package:kong_comic/pages/search_result_page.dart";
import "package:kong_comic/utils/translations.dart";

/// Normalize a comic title so that the same work from different sources
/// collapses to one key: lowercase, drop all whitespace and common
/// punctuation/brackets (works for CJK and Latin titles alike).
String _normalizeTitle(String s) {
  var t = s.toLowerCase();
  t = t.replaceAll(RegExp(r'\s+'), '');
  t = t.replaceAll(
    RegExp(r"[\]\[!@#%&*()_~|/.,:;'‘’“”【】（）《》「」『』、，。：；！？~^+\\-]"),
    '',
  );
  return t;
}

/// A comic that matched across one or more sources. [representative] is the
/// first comic encountered (drives cover/title); [sources] lists every
/// per-source [Comic] that normalized to the same title.
class _DedupedComic {
  _DedupedComic(this.representative, this.sources);

  final Comic representative;

  final List<Comic> sources;
}

class AggregatedSearchPage extends StatefulWidget {
  const AggregatedSearchPage({
    super.key,
    required this.keyword,
    this.sourceKeys,
  });

  final String keyword;

  final List<String>? sourceKeys;

  @override
  State<AggregatedSearchPage> createState() => _AggregatedSearchPageState();
}

/// 单个源的一次查询状态。
///
/// 搜索在父级统一发一次，两个视图吃同一份结果。之前「聚合」和「按源」各自
/// 是一个 StatefulWidget、各自在 initState 里请求：切一次档整批网络请求重发
/// 一遍，3 个源就是 3 次往返，用户看到的是分段条一动、下面整屏回骨架屏。
class _SourceResult {
  _SourceResult(this.source);

  final ComicSource source;

  /// null 表示还没回来；空列表表示搜过但没结果。
  List<Comic>? comics;

  String? error;

  bool get isLoading => comics == null && error == null;
}

class _AggregatedSearchPageState extends State<AggregatedSearchPage> {
  late final List<ComicSource> sources;

  late final SearchBarController controller;

  var _keyword = "";

  /// When true (default), results are merged across sources into a single
  /// de-duplicated grid. When false, the classic per-source row layout is used.
  var _aggregated = true;

  /// 每个源一份查询结果，两个视图共用（切档不重新请求）。
  List<_SourceResult> _queries = const [];

  /// 实时源筛选胶囊选中的 sourceKey；null 表示「全部」。
  String? _selectedSourceKey;

  /// 请求代数。改关键词会重发一批，旧的那批回来时按代号丢弃，避免慢源的
  /// 旧结果盖掉新关键词的结果。
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    var all = ComicSource.enabled()
        .where((e) => e.searchPageData != null)
        .map((e) => e.key)
        .toList();
    var sources = <String>[];
    if (widget.sourceKeys != null) {
      for (var source in widget.sourceKeys!) {
        if (all.contains(source)) {
          sources.add(source);
        }
      }
    } else {
      var settings = appdata.settings['searchSources'] as List;
      for (var source in settings) {
        if (all.contains(source)) {
          sources.add(source);
        }
      }
    }
    // 源可能在搜索发起后被禁用或删除（用户切后台改了源配置）。强解包会让
    // 整个聚合结果页白屏，这里过滤掉解析不到的键，剩下的源照常请求。
    this.sources = sources
        .map(ComicSource.find)
        .whereType<ComicSource>()
        .toList();
    _keyword = widget.keyword;
    controller = SearchBarController(
      currentText: widget.keyword,
      onSearch: (text) {
        if (text == _keyword || text.trim().isEmpty) return;
        _keyword = text;
        _startSearch();
      },
    );
    _startSearch(notify: false);
  }

  /// 一次性给每个源建一份查询并发起请求。
  ///
  /// [notify] 为 false 时只赋值不 setState（initState 首帧之前用）。
  void _startSearch({bool notify = true}) {
    final queries = sources.map(_SourceResult.new).toList();
    final generation = ++_generation;
    if (notify) {
      setState(() => _queries = queries);
    } else {
      _queries = queries;
    }
    for (final q in queries) {
      _fetchSource(q, generation);
    }
  }

  /// 拉一个源的第一页。
  ///
  /// 错误按源记录而不是整页失败：三个源里挂掉一个，另外两个的结果照常显示，
  /// 挂掉的那个在「按源」视图里单独提示。「聚合」视图则只看成功源的数据。
  /// 单源超时（15s）：慢源快速降级标灰并给出单源重试，不拖累其他已返回结果的源。
  static const _sourceTimeout = Duration(seconds: 15);

  void _retrySingleSource(_SourceResult q) {
    final gen = _generation;
    setState(() {
      q.comics = null;
      q.error = null;
    });
    _fetchSource(q, gen);
  }

  Future<void> _fetchSource(_SourceResult q, int generation) async {
    var comics = <Comic>[];
    String? error;
    try {
      final data = q.source.searchPageData!;
      final options = (data.searchOptions ?? [])
          .map((e) => e.uiDefaultValue)
          .toList();
      if (data.loadPage != null) {
        final res = await data.loadPage!(_keyword, 1, options)
            .timeout(_sourceTimeout);
        if (res.error) {
          error = rawSourceError(res.errorMessage);
        } else {
          comics = res.data;
        }
      } else if (data.loadNext != null) {
        final res = await data.loadNext!(_keyword, null, options)
            .timeout(_sourceTimeout);
        if (res.error) {
          error = rawSourceError(res.errorMessage);
        } else {
          comics = res.data;
        }
      }
    } catch (e) {
      // 源脚本/网络层直接抛异常（不是返回 Res.error）。
      error = friendlyError(e);
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      q.comics = comics;
      q.error = error;
    });
  }

  Widget _buildSourceFilterPills() {
    final cs = Theme.of(context).colorScheme;
    final totalHits = _queries.fold<int>(
      0,
      (sum, q) => sum + (q.comics?.length ?? 0),
    );
    final anyLoading = _queries.any((q) => q.isLoading);

    Widget buildPill({
      required String label,
      required bool selected,
      required VoidCallback onTap,
      bool loading = false,
      bool hasError = false,
    }) {
      final bg = selected
          ? kcAccentColor(context)
          : hasError
          ? cs.surfaceContainer
          : cs.surfaceContainerLow;
      final fg = selected
          ? kcOnAccentColor
          : hasError
          ? cs.onSurfaceVariant.withValues(alpha: 0.65)
          : cs.onSurface;
      return KcPressScale(
        pressedScale: 0.96,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(kcPillRadius),
            boxShadow: selected ? null : kcClashChipShadow(context),
          ),
          child: Material(
            color: bg,
            borderRadius: BorderRadius.circular(kcPillRadius),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: kcSpaceMd,
                  vertical: kcSpace6,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (loading) ...[
                      SizedBox(
                        width: 11,
                        height: 11,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: fg,
                        ),
                      ),
                      const SizedBox(width: kcSpace6),
                    ] else if (hasError) ...[
                      KcIcon(
                        Symbols.error_rounded,
                        size: 13,
                        color: selected ? kcOnAccentColor : cs.error,
                      ),
                      const SizedBox(width: kcSpaceXs),
                    ],
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: kcCaption,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        color: fg,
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
      padding: const EdgeInsets.fromLTRB(kcSpaceLg, kcSpaceXs, kcSpaceLg, kcSpaceSm),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: kcSpaceSm,
          children: [
            buildPill(
              label: "${"All".tl} ($totalHits)",
              selected: _selectedSourceKey == null,
              loading: anyLoading && totalHits == 0,
              onTap: () => setState(() => _selectedSourceKey = null),
            ),
            for (final q in _queries)
              buildPill(
                label: q.isLoading
                    ? q.source.name
                    : q.error != null
                    ? "${q.source.name} !"
                    : "${q.source.name} (${q.comics?.length ?? 0})",
                selected: _selectedSourceKey == q.source.key,
                loading: q.isLoading,
                hasError: q.error != null,
                onTap: () => setState(() => _selectedSourceKey = q.source.key),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleQueries = _selectedSourceKey == null
        ? _queries
        : _queries.where((q) => q.source.key == _selectedSourceKey).toList();
    return ThinProgressScope.enabledScope(
      child: SmoothCustomScrollView(
        slivers: [
          SliverSearchBar(controller: controller),
          SliverToBoxAdapter(child: _buildSourceFilterPills()),
          if (_selectedSourceKey == null)
            SliverToBoxAdapter(
              child: _ViewModeSwitch(
                aggregated: _aggregated,
                onChanged: (value) => setState(() => _aggregated = value),
              ),
            ),
          if (_aggregated || _selectedSourceKey != null)
            _AggregatedResults(
              queries: visibleQueries,
              onRetry: () {
                if (_selectedSourceKey != null && visibleQueries.length == 1) {
                  _retrySingleSource(visibleQueries.first);
                } else {
                  _startSearch();
                }
              },
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate((context, index) {
                return _SliverSearchResult(
                  query: _queries[index],
                  keyword: _keyword,
                );
              }, childCount: _queries.length),
            ),
        ],
      ),
    );
  }
}

/// 结果视图分段控件：同一批结果的两种摆法，互斥二选一。
///
/// 前置（搜索页）不再有「按源 / 聚合」模式档：勾几个源就是搜几个源，用
/// 「全选」胶囊表达。这里只保留后置的视图切换 —— 数据已经拿回来了，用户
/// 看到结果后才决定按源分组对比、还是合并去重看总览。
/// 「互斥二选一用分段、可多选筛选用胶囊」从此是一条稳定规则。
class _ViewModeSwitch extends StatelessWidget {
  const _ViewModeSwitch({
    required this.aggregated,
    required this.onChanged,
  });

  final bool aggregated;

  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = cs.brightness == Brightness.dark;
    final reduced = kcReduceMotion(context);
    return Padding(
      // 下留 16dp：分段条自身的槽边界已经是一层，不再套浅卡片变成两层框。
      padding: const EdgeInsets.fromLTRB(kcSpaceLg, kcSpaceXs, kcSpaceLg, kcSpaceLg),
      child: Container(
        // 48dp 命中区：旧的 38dp 在 1.3 倍字号下既截字、热区又只有 32dp。
        height: kcMinTapTarget,
        width: double.infinity,
        padding: const EdgeInsets.all(kcSpaceXs),
        decoration: BoxDecoration(
          // 深色下槽要比背景亮一点、又比滑块暗一级；用 surfaceContainerLow
          // 时槽几乎融进纯黑背景，整条控件只剩选中块可见，分段感就没了。
          color: isDark ? cs.surfaceContainer : cs.surfaceContainerHighest,
          // 与上方筛选 chip 行、首页卡片统一到胶囊级圆角：10dp 的方槽
          // 夹在一排胶囊 chip 下面像个输入框，不像同一套控件。
          borderRadius: BorderRadius.circular(kcPillRadius),
          border: Border.all(
            color: kcHairlineColor(context),
            width: kcHairline,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // LayoutBuilder 拿到的是扣掉左右 3dp padding 的槽宽，两段等分。
            final segmentWidth = constraints.maxWidth / 2;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: reduced
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  left: aggregated ? segmentWidth : 0,
                  top: 0,
                  bottom: 0,
                  width: segmentWidth,
                  child: Container(
                    decoration: BoxDecoration(
                      // 选中 = 实心品牌红，与全站「当前项 / 开关 ON 用
                      // kcAccentColor」的契约一致（此前白灰滑块与下方红色
                      // 胶囊语言冲突，用户难一眼看出哪档生效）。AMOLED 下
                      // 该色自动退化为中性灰面，仍保持零彩色。实心块已足够
                      // 表达选中，不再叠描边 + 投影三层。
                      color: kcAccentColor(context),
                      borderRadius: BorderRadius.circular(kcPillRadius),
                    ),
                  ),
                ),
                Row(
                  children: [
                    _ViewModeSegment(
                      text: "By Source".tl,
                      selected: !aggregated,
                      onTap: () => onChanged(false),
                    ),
                    _ViewModeSegment(
                      text: "Aggregate & Dedupe".tl,
                      selected: aggregated,
                      onTap: () => onChanged(true),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ViewModeSegment extends StatelessWidget {
  const _ViewModeSegment({
    required this.text,
    required this.selected,
    required this.onTap,
  });

  final String text;

  final bool selected;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // 选中块是实心品牌红（AMOLED 下为深灰面），文字必须走 kcOnAccentColor
    // 白字才有 4.8:1；沿用 cs.onSurface 会在红底上糊成一片。
    final color = selected ? kcOnAccentColor : cs.onSurfaceVariant;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox.expand(
          child: Center(
            child: FittedBox(
              // 大字号 / 窄屏下先等比缩到放得下，而不是直接省略号截掉半句
              // 「Aggregate & Dedupe」。只缩不放，正常字号不受影响。
              fit: BoxFit.scaleDown,
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: kcBody,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: color,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Deduplicates the already-fetched results by normalized title and renders a
/// single grid. Tapping a multi-source comic opens a bottom sheet to pick which
/// source to view.
///
/// 纯展示：数据由父级统一拉取（[_SourceResult]），这里不再自己发请求。
class _AggregatedResults extends StatelessWidget {
  const _AggregatedResults({required this.queries, required this.onRetry});

  final List<_SourceResult> queries;

  /// 空态 / 错误态的唯一出口：重跑同一批源，而不是让用户退回上一页再搜一次。
  final VoidCallback onRetry;

  void _openDetail(Comic c, int heroID) {
    App.mainNavigatorKey?.currentContext?.to(
      () => ComicPage(
        id: c.id,
        sourceKey: c.sourceKey,
        cover: c.cover,
        title: c.title,
        heroID: heroID >= 0 ? heroID : null,
      ),
    );
  }

  void _showSourcePicker(BuildContext context, _DedupedComic entry) {
    // 与 search_page 的选择面板共用四面全圆的浮起卡片外壳。
    showKcFloatingSheet(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              kcSpaceLg,
              kcSpaceXs,
              kcSpaceLg,
              kcSpaceLg,
            ),
            child: Text(
              entry.representative.title,
              style: const TextStyle(fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
          ),
          const Divider(height: 1),
          ...entry.sources.map((c) {
            final source = ComicSource.find(c.sourceKey);
            return KcListTile(
              showDivider: c != entry.sources.last,
              leading: SizedBox(
                width: 36,
                height: 48,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(kcRadius8),
                  // 走统一封面入口（带源 Referer/Cookie）。原来用裸
                  // CachedNetworkImage，防盗链的源（哔哩漫画、百合会）这里
                  // 一律 403，同一部作品的某些源缩略图永远是灰块。
                  child: _AggregatedCover(comic: c),
                ),
              ),
              title: Text(source?.name ?? c.sourceKey),
              subtitle: c.subtitle?.isNotEmpty == true
                  ? Text(c.subtitle!)
                  : null,
              chevron: true,
              onTap: () {
                Navigator.of(ctx).pop();
                _openDetail(c, -1);
              },
            );
          }),
          const SizedBox(height: kcSpaceSm),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = <Comic>[
      for (final q in queries) ...?q.comics,
    ];

    // 仅当还没有任何结果且仍有源在加载时显示骨架；只要有源返回结果就立即渲染，不被慢源卡死。
    if (all.isEmpty && queries.any((q) => q.isLoading)) {
      return SliverToBoxAdapter(
        child: _ShimmerShelf(
          height: _SliverSearchResult.comicHeightOf(context),
        ),
      );
    }

    if (all.isEmpty) {
      final rawErr = queries.map((q) => q.error).whereType<String>().firstOrNull;
      final friendly = rawErr == null ? null : friendlyError(rawErr);
      return SliverToBoxAdapter(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 240),
          child: EmptyState(
            icon: Icon(
              friendly == null
                  ? Symbols.search_off_rounded
                  : Symbols.cloud_off_rounded,
            ),
            title: friendly == null
                ? "No search results found".tl
                : "Search failed".tl,
            subtitle: friendly ??
                "Try another keyword or enable more comic sources".tl,
            actionLabel: "Retry".tl,
            onAction: onRetry,
            secondaryLabel: "Manage".tl,
            onSecondary: () => context.to(() => const ComicSourcePage()),
          ),
        ),
      );
    }

    final map = <String, _DedupedComic>{};
    for (final c in all) {
      final key = _normalizeTitle(c.title);
      if (key.isEmpty) continue;
      final existing = map[key];
      if (existing == null) {
        map[key] = _DedupedComic(c, [c]);
      } else {
        existing.sources.add(c);
      }
    }
    final list = map.values.toList()
      ..sort((a, b) {
        final cmp = b.sources.length.compareTo(a.sources.length);
        if (cmp != 0) return cmp;
        return a.representative.title.compareTo(b.representative.title);
      });

    _DedupedComic? entryFor(Comic comic) => map[_normalizeTitle(comic.title)];

    // 真正返回了结果的源数。统计行写的是「N 条结果来自 M 个源」，M 不能用
    // 请求的源数：某个源被 Cloudflare 拦住、或干脆没搜到时，请求了 3 个源
    // 也会显示「来自 3 个源」。
    final sourceHits = queries
        .where((q) => q.comics?.isNotEmpty ?? false)
        .length;

    final sourcesLabel = "sources".tl;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            // 卡片下沿 12dp 之后再来这一行说明，别让它紧贴着胶囊读成同一组。
            padding: const EdgeInsets.fromLTRB(kcSpaceLg, 2, kcSpaceLg, 10),
            child: Text(
              // 统计行整句翻译：三个碎片 key 硬拼时日文会读成
              // 「12 作品 · 30 件のヒット / 3 ソース」这种夹生语序，
              // 交给译文决定数字与名词的顺序。
              "@worksCount works · @hitsCount hits across @sourceCount sources"
                  .tlParams({
                    "worksCount": "${list.length}",
                    "hitsCount": "${all.length}",
                    "sourceCount": "$sourceHits",
                  }),
              style: TextStyle(
                fontSize: kcCaption,
                color: context.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        SliverGridComics(
          comics: list.map((e) => e.representative).toList(),
          showSourceOnCover: true,
          badgeBuilder: (comic) {
            final entry = entryFor(comic);
            if (entry == null) return null;
            final n = entry.sources.length;
            return n > 1 ? "$n $sourcesLabel" : null;
          },
          onTap: (comic, heroID) {
            final entry = entryFor(comic);
            if (entry == null) return;
            if (entry.sources.length == 1) {
              _openDetail(entry.sources.first, heroID);
            } else {
              _showSourcePicker(context, entry);
            }
          },
        ),
      ],
    );
  }
}

/// 「聚合 / 按源」两个结果视图共用的骨架横排。
///
/// 以前聚合视图是 240dp 的转圈、按源视图是 164dp 的 Shimmer 封面排，切一次
/// 分段就从转圈跳成骨架、高度还跟着跳。现在共用同一形态与同一高度函数，
/// 大字号下也一起长高；减少动效时 Shimmer 定格成静态占位。
class _ShimmerShelf extends StatelessWidget {
  const _ShimmerShelf({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      // 骨架行按视口宽度裁切：大字号 / 窄屏下永远不把 RenderFlex 溢出画出来。
      child: ClipRect(
        child: Shimmer(
          enabled: !kcReduceMotion(context),
          child: LayoutBuilder(
            builder: (context, constraints) {
              const itemWidth = _SliverSearchResult._comicWidth +
                  _SliverSearchResult._kLeftPadding;
              // 这里必须用 floor：ceil 会多算一张，恰好在 1.5K 宽度下
              // 多出的 16dp 左边距 + 封面宽会稳定造成右侧 117px 溢出。
              final count = math.max(
                1,
                (constraints.maxWidth / itemWidth).floor(),
              );
              return Align(
                alignment: Alignment.centerLeft,
                child: Row(
                  children: List.generate(
                    count,
                    (_) => Container(
                      height: height,
                      width: _SliverSearchResult._comicWidth,
                      margin: const EdgeInsets.only(
                        left: _SliverSearchResult._kLeftPadding,
                      ),
                      decoration: BoxDecoration(
                        color: context.colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(kcRadius8),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 「按源」视图里的一行：源名 + 该源结果横向列表。
///
/// 纯展示，数据来自父级的 [_SourceResult] —— 这里不再发请求，所以来回切
/// 分段控件不会重发网络请求。
class _SliverSearchResult extends StatelessWidget {
  const _SliverSearchResult({
    required this.query,
    required this.keyword,
  });

  final _SourceResult query;

  /// 点源名进入单源结果页时要带的词。
  final String keyword;

  // 136dp 封面 + 4dp 间距 + 24dp 标题槽 = 164dp。标题槽按系统字号缩放：
  // 固定 164dp 时 1.3 倍字号会把单行标题挤出 RenderFlex。
  static const _kCoverHeight = 136.0;
  static const _kTitleSlot = 24.0;
  static const _kComicHeight = _kCoverHeight + 4 + _kTitleSlot;

  static double comicHeightOf(BuildContext context) =>
      _kCoverHeight +
      4 +
      _kTitleSlot * MediaQuery.textScalerOf(context).scale(kcBody) / kcBody;

  static const _comicWidth = _kComicHeight * 0.7;

  static const _kLeftPadding = 16.0;

  Widget _buildComic(Comic c) {
    return SimpleComicTile(
      comic: c,
      withTitle: true,
    ).paddingLeft(_kLeftPadding).paddingBottom(2);
  }

  @override
  Widget build(BuildContext context) {
    final source = query.source;
    final comics = query.comics;
    var error = query.error;
    if (error != null && error.startsWith("CloudflareException")) {
      error = "Cloudflare verification required".tl;
    }
    return InkWell(
      onTap: () {
        context.to(
          () => SearchResultPage(
            text: keyword,
            sourceKey: source.key,
          ),
        );
      },
      child: Column(
        children: [
          KcListTile(showDivider: false, title: Text(source.name)),
          if (query.isLoading)
            _ShimmerShelf(height: comicHeightOf(context))
          else if (error != null || comics == null || comics.isEmpty)
            // 原来这里用 SizedBox(height: _kComicHeight) 撑满一个封面的高度，
            // 再用 Spacer 把提示顶到顶部：三个源都没结果时，整页变成三大片
            // 空白，看着像排版坏了或加载卡住。提示只占一行，高度随内容走。
            Padding(
              padding: const EdgeInsets.fromLTRB(kcSpaceLg, 10, kcSpaceLg, kcSpaceSm),
              child: Row(
                children: [
                  KcIcon(Symbols.error_rounded, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      error ?? "No search results found".tl,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            )
          else
            SizedBox(
              height: comicHeightOf(context),
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [for (var c in comics) _buildComic(c)],
              ),
            ),
        ],
      ).paddingBottom(16),
    );
  }
}

/// 聚合搜索结果里的 36×48 小封面。
///
/// 必须走 [comicCoverImageProvider]（与列表卡片同一套 provider）：它带着源的
/// Referer / Cookie / User-Agent，还会复用 App 自有缩略图缓存；裸
/// `CachedNetworkImage` 只发裸请求，防盗链的源一律 403。
class _AggregatedCover extends StatelessWidget {
  const _AggregatedCover({required this.comic});

  final Comic comic;

  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(
      color: context.colorScheme.surfaceContainerLow,
    );
    final provider = comicCoverImageProvider(comic);
    if (provider == null) return placeholder;
    return Image(
      image: provider,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) => placeholder,
    );
  }
}
