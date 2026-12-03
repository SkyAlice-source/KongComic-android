import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/appdata.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/comic_source/source_repositories.dart';
import 'package:kong_comic/foundation/listen_mixin.dart';
import 'package:kong_comic/foundation/log.dart';
import 'package:kong_comic/network/app_dio.dart';
import 'package:kong_comic/network/cookie_jar.dart';
import 'package:kong_comic/pages/source_repositories_page.dart';
import 'package:kong_comic/pages/webview.dart';
import 'package:kong_comic/utils/ext.dart';
import 'package:kong_comic/utils/io.dart';
import 'package:kong_comic/utils/translations.dart';

/// 更新失败时展示给用户的文案：异常自带可读说明时直接用它。
String updateFailureMessage(Object error) {
  // 原文先过一遍归一化：中文说明原样保留，英文技术串（TimeoutException /
  // SocketException / DioException ...）换成可读提示，避免更新结果里出现英文。
  if (error is String && error.trim().isNotEmpty) {
    return friendlyErrorMessage(error);
  }
  // 网络异常不是 String，以前一律被压成一句「Failed to update source」。
  // 批量更新时用户只看到「N 个源更新失败」，既不知道是超时、404 还是别的，
  // 也没法反馈。这里把状态码 / 失败类型带出来。
  if (error is DioException) {
    final code = error.response?.statusCode;
    if (code != null) {
      return "Server returned @code".tlParams({"code": code.toString()});
    }
    // 类型名（connectionTimeout / badCertificate ...）是英文枚举，不能直接
    // 拼进提示里，翻成对应的中文说明。
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return "Connection timed out".tl;
      case DioExceptionType.badCertificate:
        return "SSL connection error".tl;
      case DioExceptionType.connectionError:
        return "Network Error".tl;
      default:
        return friendlyErrorMessage(error.toString());
    }
  }
  final text = error.toString().trim();
  if (text.isEmpty || text.length > 160) return "Failed to update source".tl;
  return friendlyErrorMessage(text);
}

/// What an update actually did.
///
/// [installed] is the version the app ends up with, [target] the version the
/// repository advertised. They disagree when the repository bumped its
/// `index.json` but the script file itself still declares the old version —
/// either the source author forgot to bump it, or a CDN is still serving a
/// cached copy. Reporting the real number stops the app from claiming success
/// while the list keeps offering the same update forever.
typedef SourceUpdateOutcome = ({String? installed, String? target});

/// Message for a finished update, given what was installed and advertised.
String sourceUpdateMessage(SourceUpdateOutcome outcome) {
  final installed = outcome.installed;
  final target = outcome.target;
  if (installed != null) {
    if (target != null &&
        installed != target &&
        !compareSemVer(installed, target)) {
      return "Script is still @v, but the repository lists @new (the repository may be out of sync)"
          .tlParams({"v": installed, "new": target});
    }
    return "Updated to @v".tlParams({"v": installed});
  }
  return "Updated sources".tl;
}

class ComicSourcePage extends StatelessWidget {
  const ComicSourcePage({super.key});

  /// Updates [source].
  ///
  /// [reloadNow] controls whether the source list is rebuilt right away. Set it
  /// to `false` when several sources are updated back to back: [reload] re-parses
  /// *every* script on disk, so a batch of N sources used to mean N full reloads
  /// (N² script parses) — slow enough on a large batch to look like everything
  /// failed at once. Those callers do one reload at the end instead.
  static Future<SourceUpdateOutcome?> update(
    ComicSource source, [
    bool showLoading = true,
    bool reloadNow = true,
  ]) async {
    // Resolve through the repository catalog (if the source is linked to one)
    // so a changed folder layout upstream does not break the update.
    SourceUpdateTarget target;
    try {
      target = await SourceRepositories.instance.resolveUpdate(source);
    } catch (e, s) {
      Log.error("Update comic source", e, s);
      if (showLoading) {
        // 把具体原因透出来（例如「找不到下载地址」），否则用户只看到
        // 「更新失败」，无从判断该怎么做。
        App.rootContext.showMessage(message: updateFailureMessage(e));
        return null;
      } else {
        rethrow;
      }
    }
    return applyUpdate(
      source,
      target,
      showLoading: showLoading,
      reloadNow: reloadNow,
    );
  }

  /// Updates [source] from one specific catalog entry.
  ///
  /// The repository page has to use this instead of [update]: the user tapped
  /// the button of *that* row, so the download must come from *that* row's URL.
  /// [update] resolves the source's own recorded link, which can point at a
  /// different repository — the row shows the version of the repository being
  /// browsed while the download quietly installs the same old file from where
  /// the source originally came, leaving the row "updatable" forever.
  static Future<SourceUpdateOutcome?> updateFromEntry(
    ComicSource source,
    SourceRepository repository,
    SourceCatalogEntry entry, [
    bool showLoading = true,
    bool reloadNow = true,
  ]) {
    return applyUpdate(
      source,
      SourceUpdateTarget(url: entry.url, repository: repository, entry: entry),
      showLoading: showLoading,
      reloadNow: reloadNow,
    );
  }

  /// Downloads [target] over [source] and reports what actually got installed.
  static Future<SourceUpdateOutcome?> applyUpdate(
    ComicSource source,
    SourceUpdateTarget target, {
    bool showLoading = true,
    bool reloadNow = true,
  }) async {
    final url = target.url;
    if (!url.isURL) {
      if (showLoading) {
        App.rootContext.showMessage(message: "Invalid url config".tl);
        return null;
      } else {
        throw Exception("Invalid url config");
      }
    }
    // 旧版本安装的源没有归属记录（显示「未关联源仓库」）。这次是从某个仓库
    // 目录里解析到下载地址的，顺手把归属补上：以后更新直接走该仓库，不必再
    // 全量扫描，页面上也能看到它属于哪个仓库。
    final adoptRepository = target.repository;
    final adoptEntry = target.entry;
    // 归属指向别的仓库（或别的下载地址）时也要改过来。否则会出现「在 A 仓库
    // 的页面点了更新，装上的却是 B 仓库的旧脚本」：源永远停在 B 的版本上，
    // A 的页面每次都显示可更新，用户点了又点，什么也没发生。
    final origin = SourceRepositories.instance.originFor(source.key);
    final linkedRepository = SourceRepositories.instance.linkedRepository(
      source.key,
    );
    final needsLink =
        adoptRepository != null &&
        adoptEntry != null &&
        (linkedRepository?.id != adoptRepository.id ||
            origin?.url != adoptEntry.url);
    ComicSourceManager().remove(source.key);
    bool cancel = false;
    LoadingDialogController? controller;
    if (showLoading) {
      controller = showLoadingDialog(
        App.rootContext,
        onCancel: () {
          cancel = true;
          // remove() 已经把源从 manager 里摘掉了。取消后不必等那次注定被丢弃
          // 的请求返回才恢复 —— 否则慢网下这几秒到几十秒里，源在列表、搜索、
          // 发现页里凭空消失，用户会以为被删了。
          ComicSourceManager().reload().catchError((Object e, StackTrace s) {
            Log.error("Reload comic source", e, s);
          });
        },
        barrierDismissible: false,
      );
    }
    var updated = false;
    ComicSource? parsed;
    try {
      // 加一次性参数绕过 CDN 缓存：jsDelivr 对 `@main` 分支按文件分别缓存
      // 十二小时，仓库的 index.json 已经宣布 1.0.6、脚本文件仍返回缓存的
      // 1.0.5 是很常见的状态。那时「更新」会一路成功，版本号却纹丝不动，
      // 卡片上的「更新到 1.0.6」也就永远消不掉。
      var res = await AppDio().get<String>(
        SourceRepositories.bypassCache(url),
        options: Options(
          responseType: ResponseType.plain,
          headers: {"cache-time": "no"},
        ),
      );
      if (cancel) return null;
      controller?.close();
      parsed = await ComicSourceParser().parse(res.data!, source.filePath);
      await io.File(source.filePath).writeAsString(res.data!);
      // 必须走 manager：availableUpdates 返回的是副本，在副本上 remove
      // 等于什么都没做，源会一直挂着「有更新」的角标。同时把这个目标版本
      // 记为「已取过」，避免仓库 index 与脚本版本不一致时反复提示同一个更新。
      ComicSourceManager().acknowledgeUpdate(source.key, adoptEntry?.version);
      if (needsLink) {
        try {
          await SourceRepositories.instance.link(
            source.key,
            adoptRepository,
            adoptEntry,
          );
        } catch (e, s) {
          // 补归属只是顺手优化，失败不该让一次已经成功的更新变成报错。
          Log.error("Link comic source", e, s);
        }
      }
      updated = true;
    } catch (e, s) {
      if (cancel) return null;
      if (showLoading) {
        Log.error("Update comic source", e, s);
        App.rootContext.showMessage(message: updateFailureMessage(e));
      } else {
        rethrow;
      }
    } finally {
      // 关掉加载框必须放在 finally：上面的 close 只在 GET 成功后执行，
      // 网络失败走 catch 分支时没人收，框会一直挂到 120s 超时看门狗。
      // close() 自带幂等，正常路径重复调用无副作用。
      controller?.close();
      // Always put the source back: it was removed from the manager above, so
      // leaving this out would make it disappear from the UI until the next
      // app restart whenever the update fails *or* the user cancels.
      if (reloadNow) {
        try {
          await ComicSourceManager().reload();
        } catch (e, s) {
          // `finally` 里抛出的异常会替换掉 try/catch 正在往外抛的那个：失控的
          // reload 会把真正的失败原因顶掉，用户看到的永远是 reload 的错误。
          Log.error("Reload comic source", e, s);
        }
      }
      // 批量路径（reloadNow=false）此时 manager 还没 reload，all() 里没有这个
      // key；照常「清理」会把这个源的 key 从用户排好的 sourceOrder 里删掉，
      // 整批更新完顺序就乱了。把本次正在更新的 key 保底传进去。
      _syncSourceOrder(keep: {source.key});
      // 补页必须用 reload 之后的新对象：source 是更新前的实例，它的
      // explorePages 里没有新版本新增的 tab，新页永远不会被启用。
      _addAllPagesWithComicSource(
        ComicSource.find(source.key) ?? parsed ?? source,
      );
      if (showLoading) {
        App.forceRebuild();
      }
    }
    if (!updated) return null;
    final outcome = (
      // reloadNow=false（批量更新）时没有 reload，manager 里根本没有这本书，
      // find() 恒为 null → 批量更新永远报「更新 0 个、仓库未同步」，而单个
      // 更新却是正常的，两条路径自相矛盾。用刚解析出来的对象兜底。
      installed: ComicSource.find(source.key)?.version ?? parsed?.version,
      target: adoptEntry?.version,
    );
    if (showLoading) {
      App.rootContext.showMessage(message: sourceUpdateMessage(outcome));
    }
    return outcome;
  }

  /// Checks every linked repository for newer versions.
  ///
  /// Returns details about what was checked and what failed, instead of a bare
  /// count, so a broken repository can be reported without hiding the rest.
  static Future<SourceUpdateCheck> checkComicSourceUpdate() async {
    if (ComicSource.all().isEmpty) {
      return const SourceUpdateCheck(
        updates: {},
        failures: [],
        checked: 0,
        skipped: 0,
      );
    }
    try {
      final result = await SourceRepositories.instance.checkUpdates(
        ComicSource.all(),
      );
      // 已经下载过的目标版本不再报：仓库 index 与脚本内容不同步时（index
      // 1.6.7 / 脚本 1.6.6），否则每次检查都会把同一个更新重新挂上去。
      final manager = ComicSourceManager();
      final pending = Map<String, String>.from(result.updates)
        ..removeWhere(
          (key, version) => manager.hasAcknowledgedUpdate(key, version),
        );
      // 替换而不是合并：合并会让曾经报过的源在这个列表里永久残留。仓库不再
      // 提供某个更新（已经装好了 / 条目被下架）时它本轮不会出现在
      // result.updates 里，合并却把它留在原处；而「有更新」筛选只按 key 判断，
      // 于是源会被钉在这个筛选里直到重启。
      manager.replaceAvailableUpdates(pending);
      return SourceUpdateCheck(
        updates: pending,
        failures: result.failures,
        checked: result.checked,
        skipped: result.skipped,
        repositoryFailures: result.repositoryFailures,
      );
    } catch (e) {
      return SourceUpdateCheck(
        updates: const {},
        failures: [e.toString()],
        checked: 0,
        skipped: 0,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: const _Body());
  }
}

class _Body extends StatefulWidget {
  const _Body();

  @override
  State<_Body> createState() => _BodyState();
}

/// Source list filters shown as a chip row above the list.
enum _SourceFilter { all, enabled, disabled, unreachable, update }

class _BodyState extends State<_Body> with AutoListenMixin {
  var url = "";

  /// Selection mode for batch operations.
  bool _selecting = false;
  final Set<String> _selected = {};

  /// Connectivity test result per source key: '', 'testing', 'ok', 'fail'.
  final Map<String, String> _health = {};

  /// Optional detail for a failed connectivity test (e.g. HTTP status code).
  final Map<String, String> _healthDetail = {};

  /// True while a "test all" run is in progress.
  bool _testingAll = false;

  /// True while an "update all" run is in progress.
  bool _updatingAll = false;

  /// True while the automatic update check (triggered by the 「有更新」 filter
  /// or by "update all") is running.
  bool _checkingUpdates = false;

  /// Active source list filter. When not [all], reordering is disabled because
  /// the visible subset no longer maps 1:1 onto the global source order.
  _SourceFilter _filter = _SourceFilter.all;

  void updateUI() {
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    listen(ComicSourceManager(), updateUI);
    // 这里原本每次进页面都调 _ensureAllPagesEnabled()，把「列表里缺失的页」
    // 全部补回启用列表 —— 而用户关掉某个 tab 的实现就是把它从同一个列表里
    // 删掉。结果是：关掉探索页/分类 → 返回 → 再进本页，开关全部自己复活，
    // 逐页开关和 Disable all 都存不下来。补页只在「新增/更新源」时做
    // （见 _addAllPagesWithComicSource），那才是新 tab 真正出现的时刻。
  }

  @override
  Widget build(BuildContext context) {
    final sources = orderedComicSources();
    final filtered = _applyFilter(sources);
    final filtering = _filter != _SourceFilter.all;
    // 多选批量操作原先挂在列表最末尾（SliverToBoxAdapter），装了几个源就要
    // 一路滚到底才看得见 —— 用户反馈「操作看不到了」。改成贴底悬浮工具条，
    // 与历史 / 收藏页多选同一套语言，在任何滚动位置都常驻可点。
    return Stack(
      children: [
        _buildSourceList(context, sources, filtered, filtering),
        if (_selecting)
          Positioned(
            left: 0,
            right: 0,
            // 本页是压在主页之上的二级页，底部**没有**浮岛 dock（截图可证），
            // 用 [kcPageBottomInset] 会把 dock 的高度也预留出来，工具条会凭空
            // 浮在半空、下面还压着一截列表。这里只让系统栏 + 一段呼吸空间。
            bottom: context.padding.bottom + kcDockedToolbarLift,
            child: _buildBatchBar(context),
          ),
      ],
    );
  }

  /// 源列表本体（不含多选悬浮条）。悬浮条由 [build] 用 Stack 叠在上面，
  /// 所以列表末尾只负责给工具条留出可滚动的通过空间。
  Widget _buildSourceList(
    BuildContext context,
    List<ComicSource> sources,
    List<ComicSource> filtered,
    bool filtering,
  ) {
    return SmoothCustomScrollView(
      slivers: [
        SliverAppbar(
          title: _selecting
              // 多选态标题降一号：满屏大字号的「已选择 N 个源」比列表本身还抢
              // 眼，而它只是一个状态读数。全选 / 退出都挪到底部工具条了。
              ? Text(
                  "Selected @n sources".tlParams({
                    "n": _selected.length.toString(),
                  }),
                  style: const TextStyle(
                    fontSize: kcSectionTitle,
                    fontWeight: FontWeight.w600,
                  ),
                )
              : Text('Comic Source'.tl),
          style: AppbarStyle.shadow,
        ),
        // 添加区回到「一张卡 + 卡内标题」的旧样式：卡里已经有「添加漫画源」
        // 这个标题，外面不再重复挂一个分区标题。
        buildCard(context),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              kcSpaceLg,
              kcSpaceMd,
              kcSpaceLg,
              kcSpaceXs,
            ),
            child: Row(
              children: [
                KcIcon(
                  Symbols.folder_rounded,
                  size: 16,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: kcSpace6),
                Text(
                  "Installed sources".tl,
                  style: TextStyle(
                    fontSize: kcCaption,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: kcSpace6),
                _buildSourceCount(sources, filtered),
                const Spacer(),
                if (!_selecting) ...[
                  _buildSourceActionPill(
                    tooltip: "Test all".tl,
                    onTap: _testingAll ? null : _testAll,
                    child: _testingAll
                        ? const KcInlineSpinner(size: 14)
                        : KcIcon(
                            Symbols.link_rounded,
                            size: 16,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                  ),
                  const SizedBox(width: kcSpace6),
                  _buildSourceActionPill(
                    tooltip: "Update all".tl,
                    onTap: _updatingAll ? null : _updateAll,
                    label: "Update all".tl,
                    child: _updatingAll
                        ? const KcInlineSpinner(size: 14)
                        : KcIcon(
                            Symbols.refresh_rounded,
                            size: 15,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                  ),
                  const SizedBox(width: kcSpace6),
                  _buildSourceActionPill(
                    tooltip: "Select".tl,
                    onTap: _enterSelection,
                    child: KcIcon(
                      Symbols.check_circle_rounded,
                      size: 16,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (!_selecting) _buildFilterChips(),
        if (filtered.isEmpty) SliverToBoxAdapter(child: _buildEmptySources()),
        SliverReorderableList(
          itemCount: filtered.length,
          onReorderItem: (_selecting || filtering) ? (_, __) {} : onReorderItem,
          itemBuilder: (context, index) {
            final source = filtered[index];
            return _ComicSourceCard(
              key: ValueKey(source.key),
              source: source,
              index: index,
              edit: edit,
              update: update,
              delete: delete,
              selecting: _selecting,
              selected: _selected.contains(source.key),
              onToggleSelect: _toggleSelect,
              health: _health[source.key] ?? '',
              healthDetail: _healthDetail[source.key] ?? '',
              disabled: ComicSourceManager().isDisabled(source.key),
              onToggleDisabled: _toggleDisabled,
              onTest: _testSource,
              // 筛选态下拖动不会生效（见 onReorderItem），别给假的拖动手柄。
              reorderable: !filtering,
              pinToTop: pinToTop,
            );
          },
        ),
        SliverPadding(
          padding: EdgeInsets.only(
            bottom:
                context.padding.bottom +
                (_selecting ? kcMinTapTarget + kcDockedToolbarLift * 2 : 0),
          ),
        ),
      ],
    );
  }

  Widget _buildSourceActionPill({
    required String tooltip,
    required VoidCallback? onTap,
    required Widget child,
    String? label,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(kcPillRadius),
          boxShadow: kcClashChipShadow(context),
        ),
        child: Material(
          color: cs.surfaceContainerLow,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Container(
              height: 30,
              padding: EdgeInsets.symmetric(
                horizontal: label == null ? kcSpaceSm : kcSpaceMd,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  child,
                  if (label != null) ...[
                    const SizedBox(width: kcSpaceXs),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: kcCaption,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void onReorderItem(int oldIndex, int newIndex) {
    final sources = orderedComicSources();
    final moved = sources.removeAt(oldIndex);
    sources.insert(newIndex, moved);
    appdata.settings['sourceOrder'] = sources.map((s) => s.key).toList();
    _syncSourceOrder();
    setState(() {});
  }

  List<ComicSource> _applyFilter(List<ComicSource> sources) {
    switch (_filter) {
      case _SourceFilter.all:
        return sources;
      case _SourceFilter.enabled:
        return sources
            .where((s) => !ComicSourceManager().isDisabled(s.key))
            .toList();
      case _SourceFilter.disabled:
        return sources
            .where((s) => ComicSourceManager().isDisabled(s.key))
            .toList();
      case _SourceFilter.unreachable:
        return sources.where((s) {
          final h = _health[s.key] ?? '';
          return h == 'fail' || h == 'proxy' || h == 'timeout' || h == 'http';
        }).toList();
      case _SourceFilter.update:
        final updates = ComicSourceManager().availableUpdates;
        return sources.where((s) => updates.containsKey(s.key)).toList();
    }
  }

  /// Switching to 「有更新」 has to actually look for updates: nothing else
  /// fills [ComicSourceManager.availableUpdates] until an explicit check, so the
  /// filter would otherwise show an empty list that looks like "nothing to
  /// update" even though we never asked.
  Future<void> _setFilter(_SourceFilter f) async {
    setState(() => _filter = f);
    if (f != _SourceFilter.update) return;
    if (ComicSourceManager().availableUpdates.isNotEmpty) return;
    await _refreshUpdates();
  }

  Future<void> _refreshUpdates() async {
    if (_checkingUpdates) return;
    setState(() => _checkingUpdates = true);
    try {
      await ComicSourcePage.checkComicSourceUpdate();
    } finally {
      if (mounted) {
        setState(() => _checkingUpdates = false);
      } else {
        _checkingUpdates = false;
      }
    }
  }

  /// Shown instead of an empty list, so "no rows" never reads as a bug.
  ///
  /// 三种「空」是三种处境，出路也不同：一个源都没装（去仓库装）、筛选没命中
  /// （清除筛选）、检查更新中／已是最新（等它出结果）。合成一句「没有符合该
  /// 筛选的源」时，第一次打开 App 的人看到的是一句他无法执行的话。
  Widget _buildEmptySources() {
    if (_checkingUpdates) {
      // 检查更新是列表级的整体动作，等的是「这批源的新版本」而不是某一行，
      // 所以用中号小人；56 在 48 的上下留白里不会被裁，也不用慢网络提示
      // （一次检查通常两三秒，超过 7s 的提示只会闪一下又消失）。
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 36),
        child: Center(child: KcChibiCrawlLoading(charWidth: 56)),
      );
    }
    if (_filter == _SourceFilter.update) {
      return EmptyState(
        icon: KcIcon(Symbols.check_circle_rounded, size: 52),
        title: "All sources up to date".tl,
        subtitle:
            "New versions show up here once a repository publishes them.".tl,
        actionLabel: "Show all".tl,
        onAction: () => _setFilter(_SourceFilter.all),
      );
    }
    if (orderedComicSources().isEmpty) {
      return EmptyState(
        title: "No comic sources yet".tl,
        subtitle: "Add a source to browse, search and follow updates.".tl,
        actionLabel: "Repositories".tl,
        onAction: () => showPopUpWidget(
          App.rootContext,
          SourceRepositoriesPage(install: handleAddSource),
        ),
        secondaryLabel: "Use a config file".tl,
        onSecondary: _selectFile,
      );
    }
    return EmptyState(
      title: "No sources match this filter.".tl,
      subtitle: "Try another filter, or clear it to see every source.".tl,
      actionLabel: "Clear filter".tl,
      onAction: () => _setFilter(_SourceFilter.all),
    );
  }

  Widget _buildFilterChips() {
    return SliverToBoxAdapter(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(kcSpaceMd, kcSpace6, kcSpaceMd, kcSpaceSm),
        child: Row(
          children: [
            for (final f in _SourceFilter.values)
              Padding(
                padding: const EdgeInsets.only(right: kcSpaceSm),
                child: _filterPill(f),
              ),
          ],
        ),
      ),
    );
  }

  /// 筛选胶囊。
  ///
  /// 不用 ChoiceChip：M3 的 chip 自带 8dp 圆角、选中勾动画和一层浅色 elevation，
  /// 和下面卡片里的胶囊按钮混在一起就是「一部分方、一部分圆，一部分浮起、
  /// 一部分扁平」。这里统一成 32 高的扁平胶囊：选中用品牌强调色实心，
  /// 未选中只有一圈发丝描边。
  Widget _filterPill(_SourceFilter f) {
    final cs = Theme.of(context).colorScheme;
    final selected = _filter == f;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(kcPillRadius),
        boxShadow: selected
            ? (kcIsAmoled()
                  ? null
                  : [
                      BoxShadow(
                        color: kcBrandColor.withValues(alpha: 0.22),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ])
            : kcClashChipShadow(context),
      ),
      child: Material(
        color: selected ? kcAccentColor(context) : cs.surfaceContainerLow,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _setFilter(f),
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: kcSpaceMd + 2),
            alignment: Alignment.center,
            child: Text(
              _filterLabel(f),
              style: TextStyle(
                fontSize: kcCaption,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected ? kcOnAccentColor : cs.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _filterLabel(_SourceFilter f) {
    return switch (f) {
      _SourceFilter.all => "All".tl,
      _SourceFilter.enabled => "Enabled".tl,
      _SourceFilter.disabled => "Disabled".tl,
      _SourceFilter.unreachable => "Unreachable".tl,
      _SourceFilter.update => "Update available".tl,
    };
  }

  void pinToTop(ComicSource source) {
    final sources = orderedComicSources();
    if (sources.isEmpty || sources.first.key == source.key) return;
    sources.remove(source);
    sources.insert(0, source);
    appdata.settings['sourceOrder'] = sources.map((s) => s.key).toList();
    _syncSourceOrder();
    setState(() {});
  }

  void delete(ComicSource source) {
    showConfirmDialog(
      context: App.rootContext,
      title: "Delete".tl,
      content: "Delete comic source '@n' ?".tlParams({"n": source.name}),
      btnColor: context.colorScheme.error,
      onConfirm: () {
        var file = File(source.filePath);
        // 不 await 的 delete() 一旦失败（文件已被外部删掉、目录只读）就是
        // 未捕获的异步异常；源配置本来也要从 manager 里移除，用忽略错误的
        // 版本即可，删不掉不该挡住后面的清理。
        file.deleteIgnoreError();
        ComicSourceManager().remove(source.key);
        SourceRepositories.instance.setOrigin(source.key, null);
        _syncSourceOrder();
        _validatePages();
        App.forceRebuild();
      },
    );
  }

  void edit(ComicSource source) async {
    if (App.isDesktop) {
      try {
        await Process.run("code", [source.filePath], runInShell: true);
        await showDialog(
          context: App.rootContext,
          builder: (context) => ContentDialog(
            title: "Reload Configs".tl,
            content: const SizedBox.shrink(),
            actions: [
              Button.text(
                onPressed: () => context.pop(),
                child: Text("Cancel".tl),
              ),
              Button.text(
                onPressed: () async {
                  await ComicSourceManager().reload();
                  App.forceRebuild();
                  // Cancel 会 pop，Continue 以前不会：重载已经跑完，弹窗却留在
                  // 屏幕上、毫无反馈，用户以为没生效又点一次（每次再全量重载
                  // 一遍所有脚本）。
                  if (context.mounted) context.pop();
                },
                child: Text("Continue".tl),
              ),
            ],
          ),
        );
        return;
      } catch (e) {
        //
      }
    }
    context.to(
      () => _EditFilePage(source.filePath, () async {
        await ComicSourceManager().reload();
        if (!mounted) return;
        setState(() {});
      }),
    );
  }

  void update(ComicSource source, [bool showLoading = true]) {
    ComicSourcePage.update(source, showLoading);
  }

  void _enterSelection() {
    setState(() => _selecting = true);
  }

  void _exitSelection() {
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  void _toggleSelect(ComicSource source) {
    setState(() {
      if (_selected.contains(source.key)) {
        _selected.remove(source.key);
      } else {
        _selected.add(source.key);
      }
    });
  }

  /// 多选批量操作条：贴底悬浮胶囊，与历史 / 收藏页的 [KcDockedToolbar] 同一套
  /// 语言（图标 + tooltip + 右侧退出）。原来是一整行 4 个文字按钮 + 右端
  /// 「取消选择」，窄屏必然挤爆，而且它挂在列表末尾，装几个源就看不见了。
  Widget _buildBatchBar(BuildContext context) {
    final hasSelection = _selected.isNotEmpty;
    void Function()? action(VoidCallback fn) => hasSelection ? fn : null;
    return KcDockedToolbar(
      actions: [
        IconButton(
          icon: KcIcon(Symbols.checklist_rounded, size: 22),
          tooltip: "Select all".tl,
          onPressed: () => setState(() {
            _selected.addAll(orderedComicSources().map((s) => s.key));
          }),
        ),
        IconButton(
          icon: KcIcon(Symbols.check_circle_rounded, size: 22),
          tooltip: "Batch enable".tl,
          onPressed: action(() => batchSetDisabled(false)),
        ),
        IconButton(
          icon: KcIcon(Symbols.cancel_rounded, size: 22),
          tooltip: "Batch disable".tl,
          onPressed: action(() => batchSetDisabled(true)),
        ),
        IconButton(
          icon: KcIcon(Symbols.refresh_rounded, size: 22),
          tooltip: "Batch update".tl,
          onPressed: action(batchUpdate),
        ),
        IconButton(
          icon: KcIcon(Symbols.delete_rounded, size: 22),
          color: context.colorScheme.error,
          tooltip: "Batch delete".tl,
          onPressed: action(batchDelete),
        ),
      ],
      onExit: _exitSelection,
    );
  }

  Future<void> batchUpdate() async {
    final keys = _selected.toList();
    final controller = showLoadingDialog(
      App.rootContext,
      barrierDismissible: false,
    );
    var failed = 0;
    for (final k in keys) {
      final s = ComicSource.find(k);
      if (s != null) {
        try {
          // reloadNow=false：reload 会把磁盘上每个脚本重新解析一遍，批量的话
          // 等于 N 个源 × N 次解析，一轮下来慢到像全部失败。
          await ComicSourcePage.update(s, false, false);
        } catch (e, s2) {
          // `update` rethrows when `showLoading` is false. Never let one broken
          // script abort the batch — and never leave the loading dialog up.
          failed++;
          Log.error("Update comic source", e, s2);
        }
      }
    }
    try {
      await ComicSourceManager().reload();
    } catch (e, s2) {
      Log.error("Reload comic source", e, s2);
    }
    controller.close();
    if (mounted) {
      if (failed > 0) {
        App.rootContext.showMessage(
          message: "@n sources could not be updated".tlParams({
            "n": failed.toString(),
          }),
        );
      }
      setState(() {
        _selecting = false;
        _selected.clear();
      });
    }
  }

  void batchDelete() {
    if (_selected.isEmpty) return;
    final keys = _selected.toList();
    showConfirmDialog(
      context: App.rootContext,
      title: "Delete".tl,
      content: "Delete @n comic sources?".tlParams({
        "n": keys.length.toString(),
      }),
      btnColor: context.colorScheme.error,
      onConfirm: () {
        for (final k in keys) {
          final s = ComicSource.find(k);
          if (s != null) {
            File(s.filePath).deleteIgnoreError();
            ComicSourceManager().remove(s.key);
            SourceRepositories.instance.setOrigin(s.key, null);
          }
        }
        _syncSourceOrder();
        _validatePages();
        App.forceRebuild();
        if (mounted) {
          setState(() {
            _selecting = false;
            _selected.clear();
          });
        }
      },
    );
  }

  /// Enables (disabled = false) or disables every selected source at once.
  void batchSetDisabled(bool disabled) {
    if (_selected.isEmpty) return;
    final keys = _selected.toList();
    for (final k in keys) {
      ComicSourceManager().setSourceDisabled(k, disabled);
    }
    _validatePages();
    App.forceRebuild();
    if (mounted) {
      setState(() {
        _selecting = false;
        _selected.clear();
      });
    }
  }

  void _toggleDisabled(ComicSource source) {
    final disabled = ComicSourceManager().isDisabled(source.key);
    ComicSourceManager().setSourceDisabled(source.key, !disabled);
    _validatePages();
    App.forceRebuild();
    setState(() {});
  }

  Future<void> _testSource(ComicSource source) async {
    // 「Test all」是没人 await 的循环：用户在测试途中退出本页，下一次进来
    // 这两处 setState 就会在已 dispose 的 State 上执行 —— 异常从 Future 里
    // 冒出去，同时把整轮测试中断，后面的源一个都不测。
    if (!mounted) return;
    if (source.explorePages.isEmpty) {
      setState(() => _health[source.key] = 'fail');
      return;
    }
    setState(() {
      _health[source.key] = 'testing';
      _healthDetail.remove(source.key);
    });
    var category = 'fail';
    try {
      final page = source.explorePages.first;
      dynamic res;
      if (page.loadPage != null) {
        res = await page.loadPage!(0);
      } else if (page.loadMultiPart != null) {
        res = await page.loadMultiPart!();
      } else if (page.loadMixed != null) {
        res = await page.loadMixed!(0);
      } else {
        if (!mounted) return;
        setState(() => _health[source.key] = category);
        return;
      }
      // res 为 null（脚本直接返回空）时按失败处理，避免 NoSuchMethodError。
      if (res == null || res.error) {
        // 源返回了错误结果，按错误信息细分失败类型
        final msg = (res?.errorMessage as String? ?? '').toLowerCase();
        if (msg.contains('timeout')) {
          category = 'timeout';
        } else if (msg.contains('proxy') || msg.contains('connect')) {
          category = 'proxy';
        } else if (RegExp(r'http\s*\d{3}').hasMatch(msg) ||
            msg.contains('status code')) {
          category = 'http';
          final code = RegExp(r'(\d{3})').firstMatch(msg)?.group(1);
          if (code != null) _healthDetail[source.key] = code;
        } else {
          category = 'fail';
        }
      } else {
        category = 'ok';
      }
    } on DioException catch (e) {
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          category = 'timeout';
        case DioExceptionType.connectionError:
          category = 'proxy';
        case DioExceptionType.badResponse:
          category = 'http';
          final code = e.response?.statusCode;
          if (code != null) _healthDetail[source.key] = code.toString();
        default:
          category = 'fail';
      }
    } catch (_) {
      category = 'fail';
    }
    // 测试是异步的，用户可能中途退出本页。
    if (!mounted) return;
    setState(() => _health[source.key] = category);
  }

  Future<void> _testAll() async {
    if (_testingAll) return;
    setState(() => _testingAll = true);
    // finally：任何一次 _testSource 抛错（例如页面已销毁时的 setState）
    // 都不能把 _testingAll 永久留在 true，否则按钮会一直卡在加载态。
    try {
      for (final s in orderedComicSources()) {
        await _testSource(s);
      }
    } finally {
      if (mounted) {
        setState(() => _testingAll = false);
      } else {
        _testingAll = false;
      }
    }
  }

  Future<void> _updateAll() async {
    if (_updatingAll) return;
    setState(() => _updatingAll = true);
    final result = await ComicSourcePage.checkComicSourceUpdate();
    // 用 manager 里的待更新表（已剔除本次会话取过的版本），而不是检查结果
    // 的原始表，否则每次「更新全部」都会重下同一个永远不前进的脚本。
    final updates = Map<String, String>.from(
      ComicSourceManager().availableUpdates,
    );
    final n = updates.length;
    // 失败不能只记个数：光报「N 个源更新失败」，用户不知道该重试谁、我们
    // 也没法定位是超时、404 还是脚本解析失败。把源名和原因一起收起来。
    final failures = <(String name, String reason)>[];
    if (n > 0) {
      for (final key in updates.keys) {
        final s = ComicSource.find(key);
        if (s == null) continue;
        try {
          // reloadNow=false：每个源单独 reload 一次等于把全部脚本重新解析 N 遍。
          await ComicSourcePage.update(s, false, false);
        } catch (e, s2) {
          // `update` rethrows when `showLoading` is false; without this the
          // first broken script would skip the `setState` below and leave
          // the button stuck in its loading state forever.
          failures.add((s.name, updateFailureMessage(e)));
          Log.error("Update comic source", e, s2);
        }
      }
      // 整批结束统一重建一次：中间每个源都跳过 reload，源列表到这里才恢复。
      try {
        await ComicSourceManager().reload();
      } catch (e, s2) {
        Log.error("Reload comic source", e, s2);
      }
    }
    App.forceRebuild();
    // 顺序不能反：先确认还挂载着再 setState。反过来的话，若用户在批量更新
    // 期间退出了本页，setState 会抛 "called after dispose()"，后面的提示
    // 逻辑也全部被跳过。
    if (!mounted) return;
    setState(() => _updatingAll = false);
    // Keep repository-level problems and per-source ones apart, otherwise
    // "N repositories failed to load" also counts things like "multiple
    // variants found" and points the user at the wrong thing.
    if (result.repositoryFailures.isNotEmpty) {
      App.rootContext.showMessage(
        message: "@n repositories failed to load".tlParams({
          "n": result.repositoryFailures.length.toString(),
        }),
      );
    } else if (failures.isNotEmpty) {
      await _showUpdateFailures(failures);
    } else if (result.failures.isNotEmpty) {
      App.rootContext.showMessage(
        message: "@n sources could not be updated".tlParams({
          "n": result.failures.length.toString(),
        }),
      );
    } else {
      App.rootContext.showMessage(
        message: n > 0 ? "Updated sources".tl : "All sources up to date".tl,
      );
    }
  }

  /// 列出每个更新失败的源和原因。
  ///
  /// 只报一个数字没法行动：用户不知道该重试哪个，也没法把问题反馈清楚。
  Future<void> _showUpdateFailures(
    List<(String name, String reason)> failures,
  ) async {
    await showDialog(
      context: context,
      builder: (dialogContext) => ContentDialog(
        title: "@n sources could not be updated".tlParams({
          "n": failures.length.toString(),
        }),
        contentPadding: ContentDialog.hPadding,
        content: SizedBox(
          width: double.maxFinite,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: failures.length,
              itemBuilder: (context, index) {
                final (name, reason) = failures[index];
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: kcSpace6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        reason,
                        style: TextStyle(
                          fontSize: kcBody,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        actions: [
          Button.filled(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text("OK".tl),
          ),
        ],
      ),
    );
  }

  /// 分区标题右侧的计数：「12 个源 · 3 个可更新」。
  ///
  /// 只给数字、不给入口 —— 想让用户先切到「有更新」筛选才知道有多少更新，
  /// 等于把信息藏起来了一层。
  Widget _buildSourceCount(List<ComicSource> all, List<ComicSource> shown) {
    final cs = Theme.of(context).colorScheme;
    final updates = ComicSourceManager().availableUpdates;
    final updatable = all.where((s) => updates.containsKey(s.key)).length;
    final filtering = _filter != _SourceFilter.all;
    final text = filtering
        ? "@a / @b sources".tlParams({
            "a": shown.length.toString(),
            "b": all.length.toString(),
          })
        : "@n sources".tlParams({"n": all.length.toString()});
    return Padding(
      padding: const EdgeInsets.only(left: kcSpaceSm),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            style: TextStyle(
              fontSize: kcCaption,
              color: cs.onSurfaceVariant.withValues(alpha: 0.6),
            ),
          ),
          if (updatable > 0) ...[
            const SizedBox(width: 6),
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                color: kcBrandAdaptive(context),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              "@n updatable".tlParams({"n": updatable.toString()}),
              style: TextStyle(
                fontSize: kcCaption,
                fontWeight: FontWeight.w600,
                color: kcBrandAdaptive(context),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 添加入口（原来的那张卡）。
  ///
  /// 「卡片标题 + 一条输入框 + 三颗并排按钮」收在一张卡里：添加源是一个完整
  /// 任务（输入 → 选来源），三个入口和页面标题抢层级、URL 那条下划线像上一段
  /// 漏下来的分隔线，都不如一张卡讲得清。主路径（源仓库）用淡红底 + 红字，
  /// 另外两个中性底，形状统一为 10dp 圆角矩形 —— 不是胶囊。
  Widget buildCard(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(kcSpaceLg, kcSpaceSm, kcSpaceLg, kcSpaceSm),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(kcRadius22),
            boxShadow: kcClashCardShadow(context),
          ),
          child: Material(
            color: kcTonalCard(context),
            borderRadius: BorderRadius.circular(kcRadius22),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    "Add comic source".tl,
                    style: TextStyle(
                      fontSize: kcBody,
                      height: 1.35,
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    decoration: kcInputDecoration(
                      context,
                      hintText: "URL".tl,
                      suffixIconConstraints: const BoxConstraints(
                        minWidth: 40,
                        minHeight: 40,
                      ),
                      suffixIcon: IconButton(
                        tooltip: "Add".tl,
                        onPressed: () => handleAddSource(url),
                        icon: KcIcon(Symbols.check_circle_rounded, size: 18, color: cs.onSurfaceVariant),
                      ),
                    ),
                    style: TextStyle(fontSize: kcBody, color: cs.onSurface),
                    onChanged: (value) {
                      url = value;
                    },
                    onSubmitted: handleAddSource,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _formButton(
                          "Repositories".tl,
                          primary: true,
                          onPressed: () {
                            showPopUpWidget(
                              App.rootContext,
                              SourceRepositoriesPage(install: handleAddSource),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: kcSpaceSm),
                      Expanded(
                        child: _formButton(
                          "Use a config file".tl,
                          onPressed: _selectFile,
                        ),
                      ),
                      const SizedBox(width: kcSpaceSm),
                      Expanded(child: _formButton("Help".tl, onPressed: help)),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 添加源表单按钮：主路径（源仓库）用实心品牌红全圆胶囊，次路径用中性浅灰胶囊。
  Widget _formButton(
    String label, {
    required VoidCallback onPressed,
    bool primary = false,
  }) {
    final cs = Theme.of(context).colorScheme;
    final bg = primary ? kcAccentColor(context) : cs.surface;
    final fg = primary ? kcOnAccentColor : cs.onSurface;
    return Material(
      color: bg,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: Container(
          height: 36,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: kcSpaceSm),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: kcCaption,
                height: 1.2,
                fontWeight: primary ? FontWeight.w700 : FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _selectFile() async {
    final file = await selectFile(ext: ["js"]);
    if (file == null) return;
    try {
      var fileName = file.name;
      var bytes = await file.readAsBytes();
      var content = utf8.decode(bytes);
      await addSource(content, fileName, fromFile: true);
    } catch (e, s) {
      App.rootContext.showMessage(message: "Failed to add source".tl);
      Log.error("Add comic source", "$e\n$s");
    }
  }

  void help() {
    launchUrlString(
      "https://github.com/venera-app/venera/blob/master/doc/comic_source.md",
    );
  }

  /// Installs a single script from [url]. Returns the installed source, or
  /// null when the user cancelled or the download failed.
  Future<ComicSource?> handleAddSource(String url) async {
    if (url.isEmpty) {
      return null;
    }
    var splits = url.split("/");
    splits.removeWhere((element) => element == "");
    if (splits.isEmpty) return null;
    var fileName = splits.last;
    bool cancel = false;
    var controller = showLoadingDialog(
      App.rootContext,
      onCancel: () => cancel = true,
      barrierDismissible: false,
    );
    try {
      var res = await AppDio().get<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          headers: {"cache-time": "no"},
        ),
      );
      if (cancel) return null;
      controller.close();
      return await addSource(res.data!, fileName, originUrl: url);
    } catch (e, s) {
      if (cancel) return null;
      // 下载期间用户可能已经离开本页：`context.showMessage` 会去已停用的
      // element 上找 Overlay（debug 断言、release 静默丢失提示，用户既没装上
      // 也看不到原因）。走根 context 保证提示一定弹得出来。
      App.rootContext.showMessage(message: "Failed to add source".tl);
      Log.error("Add comic source", "$e\n$s");
      return null;
    } finally {
      // 失败分支原来直接 return，加载框没人关 —— barrierDismissible 为 false，
      // 用户只能等 120s 看门狗。取消按钮已自行关闭，close() 幂等无副作用。
      controller.close();
    }
  }

  /// Installs a script and records where it came from.
  ///
  /// [fromFile] sources are marked as imported, everything else is assumed to
  /// come from [originUrl] (falling back to the URL inside the script). Callers
  /// installing from a repository should use [SourceRepositories.link] instead.
  /// 返回 null 表示用户取消了覆盖安装。
  Future<ComicSource?> addSource(
    String js,
    String fileName, {
    String? originUrl,
    bool fromFile = false,
  }) async {
    // Re-installing a key that is already present overwrites it; if the new
    // version is not newer, confirm first so a downgrade is never silent.
    final key = ComicSourceParser.extractKey(js);
    ComicSource? existing;
    if (key != null) existing = ComicSource.find(key);
    if (existing != null) {
      final newVersion = ComicSourceParser.extractVersion(js) ?? "1.0.0";
      if (!compareSemVer(newVersion, existing.version)) {
        final ok = await _confirmOverwrite(existing, newVersion);
        // 用户点了取消必须返回 null（＝什么都没装）。以前返回 existing，
        // 调用方只判 `source == null`，于是把「拒绝覆盖」当成「已安装」，
        // 仓库页会把旧脚本的归属改写到这个仓库的条目上。
        if (!ok) return null;
      }
    }
    var comicSource = await ComicSourceParser().createAndParse(js, fileName);
    ComicSourceManager().add(comicSource);
    var recordedUrl = originUrl ?? comicSource.url;
    await SourceRepositories.instance.setOrigin(
      comicSource.key,
      SourceOrigin(
        kind: fromFile ? 'file' : 'url',
        url: recordedUrl.isEmpty ? null : recordedUrl,
      ),
    );
    _syncSourceOrder();
    _addAllPagesWithComicSource(comicSource);
    appdata.saveData();
    App.forceRebuild();
    return comicSource;
  }

  /// Asks the user whether to overwrite an already-installed source whose new
  /// version is not newer than the installed one. Returns false if declined.
  Future<bool> _confirmOverwrite(
    ComicSource existing,
    String newVersion,
  ) async {
    if (!mounted) return false;
    // 用 showDialog 的返回值，不再自己造 Completer：点击对话框外部或按返回键
    // 时弹窗会被 pop 掉，但两个按钮都没执行 —— 旧实现里 Completer 永远
    // pending，`await _confirmOverwrite(...)` 永久挂起，安装流程静默死掉
    // （从仓库页进来时整条 await 链都不返回）。null 一律当「不覆盖」。
    final result = await showDialog<bool>(
      context: App.rootContext,
      builder: (ctx) => ContentDialog(
        title: "Overwrite source".tl,
        contentPadding: ContentDialog.hPadding,
        content: Text(
          "A source '@n' (v@old) is already installed. Install the older or same version v@new over it?"
              .tlParams({
                "n": existing.name,
                "old": existing.version,
                "new": newVersion,
              }),
        ),
        actions: [
          Button.text(
            onPressed: () => ctx.pop(false),
            child: Text("Cancel".tl),
          ),
          Button.filled(
            onPressed: () => ctx.pop(true),
            child: Text("Overwrite".tl),
          ),
        ],
      ),
    );
    return result ?? false;
  }
}

/// Returns all comic sources ordered by the user-defined [sourceOrder]
/// setting. Sources not yet present in [sourceOrder] (e.g. newly added)
/// are appended in their natural (filesystem) order.
List<ComicSource> orderedComicSources() {
  final order = appdata.settings['sourceOrder'];
  final all = ComicSource.all();
  if (order is! List || order.isEmpty) return all;
  final map = <String, ComicSource>{for (var s in all) s.key: s};
  final result = <ComicSource>[];
  for (var k in order) {
    if (k is String && map.containsKey(k)) {
      result.add(map[k]!);
      map.remove(k);
    }
  }
  result.addAll(map.values);
  return result;
}

/// Reconciles [appdata.settings]['sourceOrder'] with the currently loaded
/// sources: drops keys for removed sources and appends keys for new ones.
///
/// [keep] 里的 key 即使当前不在 manager 里也保留 —— 批量更新期间源会被临时
/// remove() 掉，紧接着的 sync 不该把它当成「已删除」从排序里剔除。
void _syncSourceOrder({Set<String> keep = const {}}) {
  final all = ComicSource.all();
  final currentKeys = all.map((s) => s.key).toSet();
  final order = List<String>.from(appdata.settings['sourceOrder'] ?? []);
  // 一个都没加载出来通常意味着这次 reload 出了问题（脚本解析临时失败就会被
  // 静默跳过）。照常“清理”会把用户排好的顺序整份清空，之后所有源都按文件顺
  // 序重新排列。宁可什么都不做。
  if (all.isEmpty) return;
  order.removeWhere((k) => !currentKeys.contains(k) && !keep.contains(k));
  for (var s in all) {
    if (!order.contains(s.key)) order.add(s.key);
  }
  appdata.settings['sourceOrder'] = order;
  appdata.saveData();
}

void _validatePages() {
  List explorePages = appdata.settings['explore_pages'];
  List categoryPages = appdata.settings['categories'];
  List networkFavorites = appdata.settings['favorites'];

  var totalExplorePages = ComicSource.all()
      .map((e) => e.explorePages.map((e) => e.title))
      .expand((element) => element)
      .toList();
  var totalCategoryPages = ComicSource.all()
      .map((e) => e.categoryData?.key)
      .where((element) => element != null)
      .map((e) => e!)
      .toList();
  var totalNetworkFavorites = ComicSource.all()
      .map((e) => e.favoriteData?.key)
      .where((element) => element != null)
      .map((e) => e!)
      .toList();

  for (var page in List.from(explorePages)) {
    if (!totalExplorePages.contains(page)) {
      explorePages.remove(page);
    }
  }
  for (var page in List.from(categoryPages)) {
    if (!totalCategoryPages.contains(page)) {
      categoryPages.remove(page);
    }
  }
  for (var page in List.from(networkFavorites)) {
    if (!totalNetworkFavorites.contains(page)) {
      networkFavorites.remove(page);
    }
  }

  appdata.settings['explore_pages'] = explorePages.toSet().toList();
  appdata.settings['categories'] = categoryPages.toSet().toList();
  appdata.settings['favorites'] = networkFavorites.toSet().toList();

  appdata.saveData();
}

void _addAllPagesWithComicSource(ComicSource source) {
  var explorePages = appdata.settings['explore_pages'];
  var categoryPages = appdata.settings['categories'];
  var networkFavorites = appdata.settings['favorites'];
  var searchPages = appdata.settings['searchSources'];

  if (source.explorePages.isNotEmpty) {
    for (var page in source.explorePages) {
      if (!explorePages.contains(page.title)) {
        explorePages.add(page.title);
      }
    }
  }
  if (source.categoryData != null &&
      !categoryPages.contains(source.categoryData!.key)) {
    categoryPages.add(source.categoryData!.key);
  }
  if (source.favoriteData != null &&
      !networkFavorites.contains(source.favoriteData!.key)) {
    networkFavorites.add(source.favoriteData!.key);
  }
  if (source.searchPageData != null && !searchPages.contains(source.key)) {
    searchPages.add(source.key);
  }

  appdata.settings['explore_pages'] = explorePages.toSet().toList();
  appdata.settings['categories'] = categoryPages.toSet().toList();
  appdata.settings['favorites'] = networkFavorites.toSet().toList();
  appdata.settings['searchSources'] = searchPages.toSet().toList();

  appdata.saveData();
}

class _EditFilePage extends StatefulWidget {
  const _EditFilePage(this.path, this.onExit);

  final String path;

  final void Function() onExit;

  @override
  State<_EditFilePage> createState() => __EditFilePageState();
}

class __EditFilePageState extends State<_EditFilePage> {
  var current = '';

  /// 读取成功才允许回写。
  ///
  /// readAsStringSync 抛错时 current 仍是空串，而 dispose 里是无条件
  /// `_saveAndNotify()` —— 等于拿一个空文件把用户几十 KB 的脚本覆盖掉，
  /// 重载解析失败后整个源从列表里消失。文件在编辑期间被外部删除（同步/清理
  /// 工具）时就会踩到。
  bool _readable = true;

  @override
  void initState() {
    super.initState();
    // 顺序读几十 KB 足够快，且 CodeEditor 仅在 initState 消费 initialValue，
    // 需要同步初始化，故保持 readAsStringSync。
    try {
      current = File(widget.path).readAsStringSync();
    } catch (e, s) {
      _readable = false;
      Log.error("IO", "Failed to read source file: $e", s);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.showMessage(message: "Failed to read the file".tl);
        context.pop();
      });
    }
  }

  /// 异步写回并在完成后触发 onExit（reload），保持「先落盘再重载」顺序。
  /// 同步写回会阻塞 UI 线程（含 fsync 时可达几十 ms）；用 whenComplete
  /// 保证写失败时 onExit 也必须被调用。
  Future<void> _saveAndNotify() async {
    try {
      await File(widget.path).writeAsString(current);
    } catch (e, s) {
      Log.error("IO", "Failed to save source file: $e", s);
    } finally {
      widget.onExit();
    }
  }

  @override
  void dispose() {
    if (_readable) _saveAndNotify();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: Appbar(title: Text("Edit".tl)),
      body: Column(
        children: [
          Container(height: 0.6, color: context.colorScheme.outlineVariant),
          Expanded(
            child: CodeEditor(
              initialValue: current,
              onChanged: (value) => current = value,
            ),
          ),
        ],
      ),
    );
  }
}

class _CallbackSetting extends StatefulWidget {
  const _CallbackSetting({required this.setting, required this.sourceKey});

  final MapEntry<String, Map<String, dynamic>> setting;

  final String sourceKey;

  @override
  State<_CallbackSetting> createState() => _CallbackSettingState();
}

class _CallbackSettingState extends State<_CallbackSetting> {
  String get key => widget.setting.key;

  String get buttonText => widget.setting.value['buttonText'] ?? "Click".tl;

  String get title => widget.setting.value['title'] ?? key;

  bool isLoading = false;

  Future<void> onClick() async {
    var func = widget.setting.value['callback'];
    // 脚本声明了 callback 类型的设置项却没给函数（或给的不是函数）时，
    // 原来的 `func([])` 直接 NoSuchMethodError；异常在 try 之外，用户只看到
    // 「点了一下，什么也没发生」。
    if (func is! Function) {
      context.showMessage(message: "Not supported".tl);
      return;
    }
    dynamic result;
    try {
      result = func([]);
    } catch (e, s) {
      Log.error("Source callback", e, s);
      context.showMessage(message: friendlyError(e));
      return;
    }
    if (result is Future) {
      setState(() {
        isLoading = true;
      });
      try {
        await result;
      } catch (e, s) {
        // 回调是异步失败时，异常原来从 onClick 冒出去，用户只看到按钮转一圈
        // 复位、没有任何说明。
        Log.error("Source callback", e, s);
        if (mounted) context.showMessage(message: friendlyError(e));
      } finally {
        if (mounted) {
          setState(() {
            isLoading = false;
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return KcListTile(
      title: Text(title.ts(widget.sourceKey)),
      trailing: Button.normal(
        onPressed: onClick,
        isLoading: isLoading,
        child: Text(buttonText.ts(widget.sourceKey)),
      ).fixHeight(32),
    );
  }
}

class _ComicSourceCard extends StatefulWidget {
  const _ComicSourceCard({
    super.key,
    required this.source,
    required this.index,
    required this.edit,
    required this.update,
    required this.delete,
    this.selecting = false,
    this.selected = false,
    this.onToggleSelect = _noopToggle,
    this.health = '',
    this.healthDetail = '',
    this.disabled = false,
    this.onToggleDisabled = _noopDisable,
    this.onTest = _noopTest,
    this.reorderable = true,
    required this.pinToTop,
  });

  final ComicSource source;

  /// 是否显示拖动手柄。
  ///
  /// 列表在筛选状态下 `onReorderItem` 被换成了空函数（拖完必定回弹），手柄
  /// 还显示的话，用户会以为排序功能坏了 —— 干脆不提供。
  final bool reorderable;

  /// Position of this source in the current (ordered) list; consumed by the
  /// [ReorderableDragStartListener] to start a drag.
  final int index;

  final void Function(ComicSource source) edit;
  final void Function(ComicSource source) update;
  final void Function(ComicSource source) delete;

  /// Whether the parent is in batch-selection mode.
  final bool selecting;

  /// Whether this source is currently selected.
  final bool selected;

  /// Toggles selection of this source (only used in selection mode).
  final void Function(ComicSource source) onToggleSelect;

  /// Connectivity test result for this source: '', 'testing', 'ok', 'fail'.
  final String health;

  /// Optional detail for a failed connectivity test (e.g. HTTP status code).
  final String healthDetail;

  /// Whether this source is currently disabled (hidden across the app).
  final bool disabled;

  final void Function(ComicSource source) onToggleDisabled;
  final void Function(ComicSource source) onTest;
  final void Function(ComicSource source) pinToTop;

  @override
  State<_ComicSourceCard> createState() => _ComicSourceCardState();
}

void _noopToggle(ComicSource _) {}
void _noopDisable(ComicSource _) {}
void _noopTest(ComicSource _) {}

class _ComicSourceCardState extends State<_ComicSourceCard> {
  ComicSource get source => widget.source;

  /// Whether this source's settings/account block is expanded.
  bool _expanded = false;

  /// True while this card's own 「更新」 is running, so a second tap cannot
  /// start a concurrent update of the same source.
  bool _updating = false;

  Future<void> _updateSource() async {
    if (_updating) return;
    setState(() => _updating = true);
    try {
      await ComicSourcePage.update(source);
    } catch (e, s) {
      // ComicSourcePage.update already surfaces its own errors when it owns
      // the loading dialog; this is the belt-and-braces case.
      Log.error("Update comic source", e, s);
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  /// Whether expanding this card would show anything at all. A source that is
  /// only a search endpoint would otherwise render an empty bordered panel.
  bool get _hasDetailContent =>
      source.explorePages.isNotEmpty ||
      source.categoryData != null ||
      source.favoriteData != null ||
      source.searchPageData != null ||
      // settings 永远是非空 Map（解析器保证无配置时是 {}），写 `!= null` 等于
      // 恒真 —— 注释里想避免的「空面板」保护从来没生效过。
      (source.settings?.isNotEmpty ?? false) ||
      source.account != null;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = kcAccentColor(context);
    // 卡片态：批量选中 → 强调色描边 + 薄染底（设置页选中卡的做法）；
    // 只是展开 → 只把描边换成强调色，不染底（整块面板染红会被读成报错）。
    final selected = widget.selecting && widget.selected;
    final expanded = _expanded && !widget.selecting;

    return Opacity(
      opacity: widget.disabled ? 0.62 : 1.0,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: kcSpaceLg, vertical: kcSpace6),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(kcRadius22),
            boxShadow: kcClashCardShadow(context),
          ),
          child: Container(
            decoration: BoxDecoration(
              color: selected
                  ? accent.withValues(alpha: isDark ? 0.10 : 0.055)
                  : cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(kcRadius22),
              border: (selected || expanded)
                  ? Border.all(
                      color: accent.withValues(alpha: selected ? 0.55 : 0.35),
                      width: kcHairline,
                    )
                  : null,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (widget.selecting)
                      Checkbox(
                        value: widget.selected,
                        onChanged: (_) => widget.onToggleSelect(source),
                      )
                    else if (widget.reorderable)
                      ReorderableDragStartListener(
                        index: widget.index,
                        child: Tooltip(
                          message: "Drag to reorder".tl,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, kcSpaceSm, 2, kcSpaceSm),
                            child: KcIcon(Symbols.drag_indicator_rounded, size: 16, color: cs.onSurfaceVariant.withValues(alpha: 0.4)),
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: kcSpaceLg),
                    Expanded(
                      child: InkWell(
                        onTap: widget.selecting
                            ? () => widget.onToggleSelect(source)
                            : () => setState(() => _expanded = !_expanded),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 12,
                            horizontal: 4,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text(
                                  source.name,
                                  style: TextStyle(
                                    fontSize: kcSubtitle,
                                    fontWeight: FontWeight.w700,
                                    color: cs.onSurface,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: kcSpace6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: cs.surface,
                                  borderRadius: BorderRadius.circular(kcRadius6),
                                ),
                                child: Text(
                                  "v${source.version}",
                                  style: TextStyle(
                                    fontSize: kcFont11,
                                    fontWeight: FontWeight.w600,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              if (source.account != null) ...[
                                const SizedBox(width: kcSpace6),
                                AppBadge(
                                  source.isLogged
                                      ? "Logged in".tl
                                      : "Login required".tl,
                                  type: source.isLogged
                                      ? AppBadgeType.success
                                      : AppBadgeType.warning,
                                  fontSize: kcFont11,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (!widget.selecting)
                      Padding(
                        padding: const EdgeInsets.only(right: kcSpaceXs),
                        child: KcSwitch(
                          value: !widget.disabled,
                          semanticLabel: source.name,
                          onChanged: (_) => widget.onToggleDisabled(source),
                        ),
                      ),
                    if (!widget.selecting)
                      Tooltip(
                        message: "More".tl,
                        child: IconButton(
                          icon: KcIcon(
                            Symbols.more_horiz_rounded,
                            size: 18,
                            color: cs.onSurfaceVariant.withValues(alpha: 0.65),
                          ),
                          onPressed: () {
                            showMenuX(
                              context,
                              Offset.zero,
                              [
                                MenuEntry(
                                  icon: const KcIcon(
                                    Symbols.edit_rounded,
                                    size: 18,
                                  ),
                                  text: "Edit".tl,
                                  onClick: () => widget.edit(source),
                                ),
                                MenuEntry(
                                  icon: const KcIcon(
                                    Symbols.refresh_rounded,
                                    size: 18,
                                  ),
                                  text: "Update".tl,
                                  onClick: () => widget.update(source),
                                ),
                                MenuEntry(
                                  icon: const KcIcon(
                                    Symbols.link_rounded,
                                    size: 18,
                                  ),
                                  text: "Test".tl,
                                  onClick: () => widget.onTest(source),
                                ),
                                MenuEntry(
                                  icon: KcIcon(
                                    widget.disabled
                                        ? Symbols.check_circle_rounded
                                        : Symbols.cancel_rounded,
                                    size: 18,
                                  ),
                                  text: widget.disabled
                                      ? "Enable".tl
                                      : "Disable".tl,
                                  onClick: () =>
                                      widget.onToggleDisabled(source),
                                ),
                                if (widget.index != 0)
                                  MenuEntry(
                                    icon: const KcIcon(
                                      Symbols.vertical_align_top_rounded,
                                      size: 18,
                                    ),
                                    text: "Pin to top".tl,
                                    onClick: () => widget.pinToTop(source),
                                  ),
                                MenuEntry.divider(),
                                MenuEntry(
                                  icon: KcIcon(
                                    Symbols.delete_rounded,
                                    size: 18,
                                    color: cs.error,
                                  ),
                                  text: "Delete".tl,
                                  color: cs.error,
                                  onClick: () => widget.delete(source),
                                ),
                              ],
                              title: source.name,
                            );
                          },
                        ),
                      ),
                  ],
                ),
                _buildStatusRow(),
                if (_expanded && _hasDetailContent)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.only(left: kcSpaceSm),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(
                          color: accent.withValues(alpha: 0.35),
                          width: 2,
                        ),
                        top: BorderSide(
                          color: cs.outlineVariant,
                          width: kcHairline,
                        ),
                      ),
                    ),
                    child: Column(
                      children: [
                        ..._buildPageToggles(),
                        ...buildSourceSettings(),
                        ..._buildAccount(),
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

  /// 信息行 + 动作行。
  ///
  /// 信息行全是设置页「当前值」那种小胶囊（8dp 圆角、极淡底、12sp 灰字，
  /// 无描边无阴影）—— 原来五颗 999 胶囊并排，每一颗都长得像按钮，读的人
  /// 分不清哪行是情报、哪行能点。动作行只有「更新 / 测试 / 启用」三颗，
  /// 质感同样是设置页的小按钮：低对比薄底，有更新时「更新」才染强调色。
  Widget _buildStatusRow() {
    final enabledExplore = List<String>.from(
      appdata.settings['explore_pages'] ?? [],
    );
    final enabledCategory = List<String>.from(
      appdata.settings['categories'] ?? [],
    );
    final expTotal = source.explorePages.length;
    final expOn = source.explorePages
        .where((e) => enabledExplore.contains(e.title))
        .length;
    final catTotal = source.categoryData != null ? 1 : 0;
    final catOn =
        (source.categoryData != null &&
            enabledCategory.contains(source.categoryData!.key))
        ? 1
        : 0;
    final health = widget.health;
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // 卡片里所有信息都是同一枚小胶囊：同高、同圆角、同字号。
    Widget metaBadge(String text, {Color? bg, Color? fg, bool dim = false}) {
      final chip = Container(
        padding: const EdgeInsets.symmetric(horizontal: kcSpaceSm, vertical: 3),
        decoration: BoxDecoration(
          color:
              bg ??
              (isDark
                  ? Colors.white.withValues(alpha: 0.06)
                  : cs.onSurface.withValues(alpha: 0.045)),
          borderRadius: BorderRadius.circular(kcRadius8),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: kcCaption,
            height: 1.3,
            fontWeight: FontWeight.w500,
            color: fg ?? cs.onSurfaceVariant,
          ),
        ),
      );
      return dim ? Opacity(opacity: 0.6, child: chip) : chip;
    }

    // 状态色也走「薄染底 + 同色文字」，和设置页强调色胶囊同一档对比度，
    // 不再用 M3 的 errorContainer 大色块。
    Widget statusChip(String text, Color color) => metaBadge(
      text,
      bg: color.withValues(alpha: isDark ? 0.18 : 0.11),
      fg: color,
    );

    // Tapping a summary badge no longer toggles everything at once (one stray
    // tap used to switch off a whole source) — it opens the card, where each
    // entry has its own switch and the "all" buttons live.
    Widget toggleBadge(String text, bool enabled, VoidCallback onTap) {
      return Tooltip(
        message: "Tap to expand and enable pages one by one".tl,
        child: GestureDetector(
          onTap: onTap,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Opacity(
              opacity: enabled ? 1.0 : 0.5,
              // 计数是「状态摘要」，不该用整块高饱和红：一张卡里两颗红角标
              // 加一颗红按钮，红色就失去了焦点。改为淡红底 + 红字。
              child: metaBadge(
                text,
                bg: enabled ? kcAccentSurface(context, alpha: 0.14) : null,
                fg: enabled ? kcBrandAdaptive(context) : null,
              ),
            ),
          ),
        ),
      );
    }

    final detail = widget.healthDetail;

    Widget healthBadge() {
      if (health == 'testing') {
        return const KcInlineSpinner(size: 12);
      }
      if (health == 'ok') {
        return statusChip("Reachable".tl, kcStatusColor(context, ok: true));
      }
      if (health == 'proxy') {
        return statusChip("Proxy required".tl, cs.error);
      }
      if (health == 'timeout') {
        return statusChip("Timeout".tl, kcStatusColor(context, ok: false));
      }
      if (health == 'http') {
        final label = detail.isNotEmpty
            ? "HTTP @code".tlParams({"code": detail})
            : "HTTP Error".tl;
        return statusChip(label, kcStatusColor(context, ok: false));
      }
      // 未测试('') → 「未测试」，与已测试但失败的「未连通」区分，
      // 否则卡片显示「未连通」而「未连通」筛选却查不到（health 为空）。
      if (health.isEmpty) {
        return metaBadge("Not tested".tl, dim: true);
      }
      // 已测试但不可达('fail') → 未连通
      return statusChip("Unreachable".tl, cs.error);
    }

    final capabilityChips = <Widget>[
      if (expTotal > 0)
        toggleBadge("${"Explore".tl} $expOn/$expTotal", expOn > 0, _expandCard),
      if (catTotal > 0)
        toggleBadge(
          "${"Categories".tl} $catOn/$catTotal",
          catOn > 0,
          _expandCard,
        ),
      if (source.searchPageData != null)
        metaBadge("Search".tl),
      metaBadge(SourceRepositories.instance.originLabel(source.key), dim: true),
    ];

    final actions = <Widget>[];
    if (!widget.selecting) {
      final newVersion = ComicSourceManager().availableUpdates[source.key];
      final hasUpdate =
          newVersion != null && compareSemVer(newVersion, source.version);
      actions.addAll([
        _actionChip(
          icon: Symbols.link_rounded,
          label: "Test".tl,
          onTap: () => widget.onTest(source),
        ),
        _actionChip(
          icon: Symbols.refresh_rounded,
          label: _updating
              ? "Updating…".tl
              : (hasUpdate
                    ? "Update to @v".tlParams({"v": newVersion})
                    : "Update".tl),
          onTap: () => _updateSource(),
          primary: hasUpdate,
        ),
      ]);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(kcSpaceLg, 0, kcSpaceLg, kcSpaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: kcSpace6,
            runSpacing: kcSpace6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: capabilityChips,
          ),
          const SizedBox(height: 10),
          Divider(
            height: 1,
            thickness: kcHairline,
            color: kcTonalBorder(context),
          ),
          const SizedBox(height: kcSpaceSm),
          Row(
            children: [
              healthBadge(),
              const Spacer(),
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0) const SizedBox(width: kcSpaceSm),
                actions[i],
              ],
            ],
          ),
        ],
      ),
    );
  }

  /// 行内动作钮，质感对齐设置页里的小控件（当前值胶囊 / 选中卡）：
  /// 8dp 小圆角、低对比薄底、无描边、无阴影。原来的胶囊是 999 圆角 + 实心
  /// 品牌红 + 灰描边，一颗钮就比整张卡还抢眼，和设置页那种「安静」不搭。
  ///
  /// 只有 primary（有更新时的「更新」）用强调色薄染 + 强调色文字，
  /// 其余走中性薄底，三颗并排也不会互相打架。
  Widget _actionChip({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool primary = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = kcAccentColor(context);
    final background = primary
        ? accent.withValues(alpha: isDark ? 0.18 : 0.10)
        : (isDark
              ? Colors.white.withValues(alpha: 0.06)
              : scheme.onSurface.withValues(alpha: 0.045));
    final foreground = primary ? accent : scheme.onSurfaceVariant;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(kcRadius8),
        splashFactory: NoSplash.splashFactory,
        highlightColor: scheme.onSurface.withValues(alpha: 0.05),
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(kcRadius8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              KcIcon(icon, size: 14, color: foreground),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: kcBody,
                  height: 1.2,
                  fontWeight: primary ? FontWeight.w600 : FontWeight.w500,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _expandCard() => setState(() => _expanded = true);

  /// Per-entry switches for everything this source can contribute to the app:
  /// its explore (discover) tabs, its category tab, its network favorites and
  /// its search. Each row maps 1:1 onto an entry of the corresponding global
  /// setting list, so a single busy tab can be parked without losing the rest.
  Iterable<Widget> _buildPageToggles() sync* {
    yield* _pageGroup(
      "Explore Pages",
      "explore_pages",
      Symbols.explore_rounded,
      [
        for (final p in source.explorePages)
          (value: p.title, label: p.title.ts(source.key)),
      ],
    );
    if (source.categoryData != null) {
      yield* _pageGroup(
        "Category Pages",
        "categories",
        Symbols.grid_view_rounded,
        [(value: source.categoryData!.key, label: source.categoryData!.title)],
      );
    }
    if (source.favoriteData != null) {
      yield* _pageGroup(
        "Network Favorite Pages",
        "favorites",
        Symbols.favorite_rounded,
        [(value: source.favoriteData!.key, label: source.favoriteData!.title)],
      );
    }
    if (source.searchPageData != null) {
      yield* _pageGroup(
        "Search Sources",
        "searchSources",
        Symbols.search_rounded,
        [(value: source.key, label: source.name)],
      );
    }
  }

  /// Renders one group of per-entry switches plus an all on/off shortcut.
  Iterable<Widget> _pageGroup(
    String title,
    String settingKey,
    IconData icon,
    List<({String value, String label})> entries,
  ) sync* {
    // 没有条目就整组不渲染：否则会画出一个「Explore Pages 0/0」标题加一颗
    // 点了没有任何效果的 Disable all（entries 为空时 _setGroupEnabled 是空操作，
    // 而 allOn 恒真还会把它显示成「Disable all」）。
    if (entries.isEmpty) return;
    final scheme = Theme.of(context).colorScheme;
    final current = List<String>.from(appdata.settings[settingKey] ?? []);
    final onCount = entries.where((e) => current.contains(e.value)).length;
    final allOn = onCount == entries.length;

    final sorted = [...entries]
      ..sort((a, b) {
        final onA = current.contains(a.value) ? 0 : 1;
        final onB = current.contains(b.value) ? 0 : 1;
        return onA != onB ? onA - onB : a.label.compareTo(b.label);
      });

    yield Padding(
      padding: const EdgeInsets.only(left: kcSpaceLg, right: kcSpaceSm, top: kcSpaceXs),
      child: Row(
        children: [
          KcIcon(icon, size: 15, color: scheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Text(
            "${title.tl} $onCount/${entries.length}",
            style: TextStyle(
              fontSize: kcBody,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const Spacer(),
          Button.text(
            onPressed: () => _setGroupEnabled(settingKey, [
              for (final e in entries) e.value,
            ], !allOn),
            child: Text(
              (allOn ? "Disable all" : "Enable all").tl,
              style: const TextStyle(fontSize: kcBody),
            ),
          ),
        ],
      ),
    );

    for (final entry in sorted) {
      final on = current.contains(entry.value);
      yield KcListTile(
        contentPadding: const EdgeInsets.only(left: 20, right: kcSpaceSm),
        // 整行可点：这些行的唯一用途就是切换这一项，只有开关本体能点会让人
        // 点三四次都点不动（尤其左手单持时开关正好在屏幕最右侧）。
        // Switch 自带手势优先，点开关不会触发两次。
        onTap: () => _setGroupEnabled(settingKey, [entry.value], !on),
        title: Text(
          entry.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: kcFont15,
            color: on ? scheme.onSurface : scheme.onSurfaceVariant,
          ),
        ),
        trailing: KcSwitch(
          value: on,
          semanticLabel: entry.label,
          onChanged: (v) => _setGroupEnabled(settingKey, [entry.value], v),
        ),
      );
    }
  }

  /// Adds/removes [values] from [settingKey] and persists the result.
  void _setGroupEnabled(String settingKey, List<String> values, bool enabled) {
    final list = List<String>.from(appdata.settings[settingKey] ?? []);
    if (enabled) {
      for (final v in values) {
        if (!list.contains(v)) list.add(v);
      }
    } else {
      list.removeWhere(values.contains);
    }
    appdata.settings[settingKey] = list;
    appdata.saveData();
    setState(() {});
  }

  Iterable<Widget> buildSourceSettings() sync* {
    // Try to get dynamic settings first (for getters), fall back to cached settings
    var settingsMap = source.getSettingsDynamic() ?? source.settings;

    if (settingsMap == null) {
      return;
    } else if (source.data['settings'] == null) {
      source.data['settings'] = {};
    }
    for (var item in settingsMap.entries) {
      var key = item.key;
      String type = item.value['type'];
      try {
        if (type == "select") {
          var current = source.data['settings'][key];
          if (current == null) {
            var d = item.value['default'];
            for (var option in item.value['options']) {
              if (option['value'] == d) {
                current = option['text'] ?? option['value'];
                break;
              }
            }
          } else {
            current =
                (item.value['options'] as List? ?? const []).firstWhere(
                  (e) => e['value'] == current,
                  orElse: () => <String, dynamic>{},
                )['text'] ??
                current;
          }
          yield KcListTile(
            title: Text((item.value['title'] as String).ts(source.key)),
            trailing: Select(
              current: (current as String).ts(source.key),
              values: (item.value['options'] as List? ?? const [])
                  .map<String>(
                    (e) => ((e['text'] ?? e['value'] ?? '') as String).ts(
                      source.key,
                    ),
                  )
                  .toList(),
              onTap: (i) {
                source.data['settings'][key] =
                    item.value['options'][i]['value'];
                source.saveData();
                setState(() {});
              },
            ),
          );
        } else if (type == "switch") {
          var current = source.data['settings'][key] ?? item.value['default'];
          yield KcListTile(
            title: Text((item.value['title'] as String).ts(source.key)),
            trailing: KcSwitch(
              value: current == true,
              semanticLabel: (item.value['title'] as String).ts(source.key),
              onChanged: (v) {
                source.data['settings'][key] = v;
                source.saveData();
                setState(() {});
              },
            ),
          );
        } else if (type == "input") {
          var current =
              source.data['settings'][key] ?? item.value['default'] ?? '';
          yield KcListTile(
            title: Text((item.value['title'] as String).ts(source.key)),
            subtitle: Text(
              current,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: IconButton(
              tooltip: "Edit".tl,
              icon: KcIcon(Symbols.edit_rounded, size: 18),
              onPressed: () {
                showInputDialog(
                  context: context,
                  title: (item.value['title'] as String).ts(source.key),
                  initialValue: current,
                  inputValidator: item.value['validator'] == null
                      ? null
                      : RegExp(item.value['validator']),
                  onConfirm: (value) {
                    source.data['settings'][key] = value;
                    source.saveData();
                    setState(() {});
                    return null;
                  },
                );
              },
            ),
          );
        } else if (type == "callback") {
          yield _CallbackSetting(setting: item, sourceKey: source.key);
        }
      } catch (e, s) {
        Log.error("ComicSourcePage", "Failed to build a setting\n$e\n$s");
      }
    }
  }

  final _reLogin = <String, bool>{};

  Iterable<Widget> _buildAccount() sync* {
    if (source.account == null) return;
    final bool logged = source.isLogged;
    if (!logged) {
      yield KcListTile(
        title: Text("Log in".tl),
        trailing: KcIcon(Symbols.chevron_right_rounded, size: 18),
        onTap: () async {
          await context.to(
            () => _LoginPage(config: source.account!, source: source),
          );
          source.saveData();
          if (!mounted) return;
          setState(() {});
        },
      );
    }
    if (logged) {
      for (var item in source.account!.infoItems) {
        if (item.builder != null) {
          yield item.builder!(context);
        } else {
          yield KcListTile(
            title: Text(item.title.tl),
            subtitle: item.data == null ? null : Text(item.data!()),
            onTap: item.onTap,
          );
        }
      }
      if (source.data["account"] is List) {
        bool loading = _reLogin[source.key] == true;
        yield KcListTile(
          title: Text("Re-login".tl),
          subtitle: Text("Click if login expired".tl),
          onTap: () async {
            if (source.data["account"] == null) {
              context.showMessage(message: "No data".tl);
              return;
            }
            setState(() {
              _reLogin[source.key] = true;
            });
            final List account = source.data["account"];
            if (source.account == null) {
              context.showMessage(message: "Login not supported".tl);
              setState(() {
                _reLogin[source.key] = false;
              });
              return;
            }
            // account 可能是旧版本数据 / 从别的客户端同步来的短列表，
            // account[1] 会直接 RangeError；login 抛异常时也没有 finally，
            // spinner 会永远转下去。统一兜在 try/finally 里。
            try {
              if (account.length < 2) {
                context.showMessage(message: "Please login again".tl);
                return;
              }
              final res = await source.account!.login!(account[0], account[1]);
              if (!mounted) return;
              if (res.error) {
                context.showMessage(
                  message: friendlySourceError(res.errorMessage),
                );
              } else {
                context.showMessage(message: "Success".tl);
              }
            } catch (e, s) {
              Log.error("Re-login", e, s);
              if (mounted) {
                context.showMessage(message: friendlyError(e));
              }
            } finally {
              if (mounted) {
                setState(() {
                  _reLogin[source.key] = false;
                });
              }
            }
          },
          trailing: loading
              ? const KcInlineSpinner(size: 20)
              : KcIcon(Symbols.refresh_rounded, size: 18),
        );
      }
      yield KcListTile(
        title: Text("Log out".tl),
        showDivider: false,
        onTap: () {
          source.data["account"] = null;
          source.account?.logout();
          source.saveData();
          ComicSourceManager().notifyStateChange();
          setState(() {});
        },
        trailing: KcIcon(Symbols.logout_rounded, size: 18),
      );
    }
  }
}

/// 打开指定漫画源的登录页（账号密码 / WebView 登录）。
///
/// 返回 [Navigator.pop] 的结果；不论登录是否成功，返回后都会保存一次源
/// 数据，使登录态对调用方立即可见。
Future<T?> navigateToSourceLogin<T>(
  BuildContext context,
  ComicSource source,
) async {
  final result = await context.to<T>(
    () => _LoginPage(config: source.account!, source: source),
  );
  source.saveData();
  return result;
}

class _LoginPage extends StatefulWidget {
  const _LoginPage({required this.config, required this.source});

  final AccountConfig config;

  final ComicSource source;

  @override
  State<_LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<_LoginPage> {
  String username = "";
  String password = "";
  bool loading = false;

  final Map<String, String> _cookies = {};

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const Appbar(title: Text('')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(kcSpaceLg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: AutofillGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text("Login".tl, style: const TextStyle(fontSize: kcFont24)),
                const SizedBox(height: 32),
                if (widget.config.cookieFields == null)
                  TextField(
                    decoration: kcInputDecoration(
                      context,
                      labelText: "Username".tl,
                    ),
                    enabled: widget.config.login != null,
                    onChanged: (s) {
                      username = s;
                    },
                    autofillHints: const [AutofillHints.username],
                  ).paddingBottom(16),
                if (widget.config.cookieFields == null)
                  TextField(
                    decoration: kcInputDecoration(
                      context,
                      labelText: "Password".tl,
                    ),
                    obscureText: true,
                    enabled: widget.config.login != null,
                    onChanged: (s) {
                      password = s;
                    },
                    onSubmitted: (s) => login(),
                    autofillHints: const [AutofillHints.password],
                  ).paddingBottom(16),
                for (var field in widget.config.cookieFields ?? <String>[])
                  TextField(
                    decoration: kcInputDecoration(context, labelText: field),
                    obscureText: true,
                    enabled: widget.config.validateCookies != null,
                    onChanged: (s) {
                      _cookies[field] = s;
                    },
                  ).paddingBottom(16),
                if (widget.config.login == null &&
                    widget.config.cookieFields == null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      KcIcon(Symbols.error_rounded, size: 18),
                      const SizedBox(width: 8),
                      Text("Login with password is disabled".tl),
                    ],
                  )
                else
                  Button.filled(
                    isLoading: loading,
                    onPressed: login,
                    child: Text("Continue".tl),
                  ),
                const SizedBox(height: 24),
                if (widget.config.loginWebsite != null)
                  Button.text(
                    onPressed: () {
                      if (App.isLinux) {
                        loginWithWebview2();
                      } else {
                        loginWithWebview();
                      }
                    },
                    child: Text("Login with webview".tl),
                  ),
                const SizedBox(height: 8),
                if (widget.config.registerWebsite != null)
                  Button.text(
                    onPressed: () =>
                        launchUrlString(widget.config.registerWebsite!),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        KcIcon(Symbols.link_rounded, size: 18),
                        const SizedBox(width: 8),
                        Text("Create Account".tl),
                      ],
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

  void login() {
    if (widget.config.login != null) {
      if (username.isEmpty || password.isEmpty) {
        showToast(
          message: "Cannot be empty".tl,
          icon: KcIcon(Symbols.error_rounded, size: 18),
          context: context,
        );
        return;
      }
      setState(() {
        loading = true;
      });
      widget.config.login!(username, password).then((value) {
        // 请求期间用户可能已经退出登录页：不打这个守卫，setState 会抛
        // "called after dispose()"，成功分支的 context.pop() 也会弹错路由。
        if (!mounted) return;
        if (value.error) {
          context.showMessage(message: friendlySourceError(value.errorMessage));
          setState(() {
            loading = false;
          });
        } else {
          context.pop();
        }
      }).catchError((Object e, StackTrace s) {
        // 源脚本抛异常（断网、字段解析失败）时没有这条兜底，loading 会永远
        // 停在 true —— 按钮一直转圈，用户只能杀掉页面重进。
        Log.error("Login", e, s);
        if (!mounted) return;
        context.showMessage(message: updateFailureMessage(e));
        setState(() {
          loading = false;
        });
      });
    } else if (widget.config.validateCookies != null) {
      setState(() {
        loading = true;
      });
      var cookies = widget.config.cookieFields!
          .map((e) => _cookies[e] ?? '')
          .toList();
      widget.config.validateCookies!(cookies).then((value) {
        if (!mounted) return;
        if (value) {
          widget.source.data['account'] = 'ok';
          widget.source.saveData();
          context.pop();
        } else {
          context.showMessage(message: "Invalid cookies".tl);
          setState(() {
            loading = false;
          });
        }
      }).catchError((Object e, StackTrace s) {
        Log.error("Validate cookies", e, s);
        if (!mounted) return;
        context.showMessage(message: updateFailureMessage(e));
        setState(() {
          loading = false;
        });
      });
    }
  }

  void loginWithWebview() async {
    var url = widget.config.loginWebsite!;
    var title = '';
    bool success = false;

    void validate(InAppWebViewController c) async {
      // onNavigation 与 onTitleChange 会各触发一次，且页面内跳转还会叠加；
      // 不挡住已经成功的那次，会对同一份 cookie 重复 saveData 并连弹两次路由。
      if (success) return;
      if (widget.config.checkLoginStatus != null &&
          widget.config.checkLoginStatus!(url, title)) {
        var cookies = (await c.getCookies(url)) ?? [];
        var localStorageItems = await c.webStorage.localStorage.getItems();
        var mappedLocalStorage = <String, dynamic>{};
        for (var item in localStorageItems) {
          if (item.key != null) {
            mappedLocalStorage[item.key!] = item.value;
          }
        }
        widget.source.data['_localStorage'] = mappedLocalStorage;
        await widget.source.saveData();
        SingleInstanceCookieJar.instance?.saveFromResponse(
          Uri.parse(url),
          cookies,
        );
        success = true;
        widget.config.onLoginWithWebviewSuccess?.call();
        App.mainNavigatorKey?.currentContext?.pop();
      }
    }

    await context.to(
      () => AppWebview(
        initialUrl: widget.config.loginWebsite!,
        onNavigation: (u, c) {
          url = u;
          validate(c);
          return false;
        },
        onTitleChange: (t, c) {
          title = t;
          validate(c);
        },
      ),
    );
    if (success && mounted) {
      widget.source.data['account'] = 'ok';
      widget.source.saveData();
      context.pop();
    }
  }

  // for linux
  void loginWithWebview2() async {
    if (!await DesktopWebview.isAvailable()) {
      // 原来只弹提示不 return，接着照样 open 一个必然失败的 webview，
      // 随后 _webview! 为 null，取 cookie / 执行 JS 全部空断言。
      if (!mounted) return;
      context.showMessage(message: "Webview is not available".tl);
      return;
    }

    var url = widget.config.loginWebsite!;
    var title = '';
    bool success = false;
    // 关窗回调会从两个地方来：native 的 onClose、以及下面 webview.close()
    // 之后手动补的那次。只允许 pop 一次 —— 否则会把底下的源管理页一起弹掉。
    bool popped = false;

    void onClose() {
      if (popped || !success || !mounted) return;
      popped = true;
      widget.source.data['account'] = 'ok';
      widget.source.saveData();
      context.pop();
    }

    void validate(DesktopWebview webview) async {
      // onTitleChange / onNavigation 会对同一份 cookie 反复触发，重复 saveData
      // 之外还会重复 pop。移动端那版早就有这个守卫，桌面这版漏了。
      if (success) return;
      if (widget.config.checkLoginStatus != null &&
          widget.config.checkLoginStatus!(url, title)) {
        var cookiesMap = await webview.getCookies(url);
        var cookies = <io.Cookie>[];
        cookiesMap.forEach((key, value) {
          cookies.add(io.Cookie(key, value));
        });
        SingleInstanceCookieJar.instance?.saveFromResponse(
          Uri.parse(url),
          cookies,
        );
        var localStorageJson = await webview.evaluateJavascript(
          "JSON.stringify(window.localStorage);",
        );
        var localStorage = <String, dynamic>{};
        try {
          var decoded = jsonDecode(localStorageJson ?? '');
          if (decoded is Map<String, dynamic>) {
            localStorage = decoded;
          }
        } catch (e) {
          Log.error("ComicSourcePage", "Failed to parse localStorage JSON\n$e");
        }
        widget.source.data['_localStorage'] = localStorage;
        await widget.source.saveData();
        success = true;
        widget.config.onLoginWithWebviewSuccess?.call();
        webview.close();
        onClose();
      }
    }

    var webview = DesktopWebview(
      initialUrl: widget.config.loginWebsite!,
      onTitleChange: (t, webview) {
        title = t;
        validate(webview);
      },
      onNavigation: (u, webview) {
        url = u;
        validate(webview);
      },
      onClose: onClose,
    );

    webview.open();
  }
}
