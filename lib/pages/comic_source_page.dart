import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'package:material_ui/material_ui.dart';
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
import 'package:kong_comic/pages/migrate_comic_page.dart';
import 'package:kong_comic/pages/source_repositories_page.dart';
import 'package:kong_comic/pages/webview.dart';
import 'package:kong_comic/utils/ext.dart';
import 'package:kong_comic/utils/io.dart';
import 'package:kong_comic/utils/translations.dart';

part 'comic_source_card.dart';
part 'comic_source_subpages.dart';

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

  /// 添加源输入框的 controller：仅用于中文 IME 组合态判断
  /// （见 [kcImeGuardedSubmit]），文本本身仍由 onChanged 收进 [url]。
  final _urlController = TextEditingController();

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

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
      child: Material(
        color: cs.surfaceContainerLow,
        shape: StadiumBorder(
          side: BorderSide(color: kcTonalBorder(context), width: kcHairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 30),
              padding: EdgeInsets.symmetric(
                horizontal: label == null ? kcSpaceSm : kcSpaceMd,
                vertical: kcSpaceXs,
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
        clipBehavior: Clip.none,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: kcSpaceLg),
        child: Row(
          children: [
            for (final f in _SourceFilter.values)
              Padding(
                padding: const EdgeInsets.only(right: kcSpaceSm),
                child: KcPillChip(
                  label: _filterLabel(f),
                  selected: _filter == f,
                  surface: true,
                  onTap: () => _setFilter(f),
                ),
              ),
          ],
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
    final isDark = cs.brightness == Brightness.dark;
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
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(kcRadius22),
              side: isDark
                  ? BorderSide(color: kcTonalBorder(context), width: kcHairline)
                  : BorderSide.none,
            ),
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
                    controller: _urlController,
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
                    // 中文 IME 组合态（候选词未上屏）时吞掉回车，不误添加。
                    onSubmitted: (value) =>
                        kcImeGuardedSubmit(_urlController, () => handleAddSource(value)),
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

  /// 添加源表单按钮：主路径（源仓库）用墨黑实心全圆胶囊，次路径用与卡片拉开层次的 tonal 浅底胶囊。
  Widget _formButton(
    String label, {
    required VoidCallback onPressed,
    bool primary = false,
  }) {
    final cs = Theme.of(context).colorScheme;
    final bg = primary ? cs.onSurface : kcTonalChip(context);
    final fg = primary ? cs.surface : cs.onSurface;
    return Material(
      color: bg,
      shape: StadiumBorder(
        side: primary
            ? BorderSide.none
            : BorderSide(color: kcTonalBorder(context), width: kcHairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(
            horizontal: kcSpaceSm,
            vertical: kcSpaceXs,
          ),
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
