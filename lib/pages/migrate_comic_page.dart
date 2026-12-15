import 'package:flutter/material.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/app_page_route.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/comic_type.dart';
import 'package:kong_comic/foundation/favorites.dart';
import 'package:kong_comic/foundation/history.dart';
import 'package:kong_comic/pages/comic_details_page/comic_page.dart';
import 'package:kong_comic/utils/translations.dart';

/// 一键跨源迁移页：在其它已启用漫画源中并发搜索同名漫画，选中后自动迁移
/// 本地收藏夹归属与阅读历史（当前章节/页码/已读章节集合）。
class MigrateComicPage extends StatefulWidget {
  const MigrateComicPage({
    super.key,
    required this.sourceKey,
    required this.comicId,
    required this.title,
    required this.comicType,
  });

  final String sourceKey;
  final String comicId;
  final String title;
  final ComicType comicType;

  @override
  State<MigrateComicPage> createState() => _MigrateComicPageState();
}

class _MigrateComicPageState extends State<MigrateComicPage> {
  late final TextEditingController _keywordController;
  final Map<String, List<Comic>> _results = {};
  final Set<String> _loadingSources = {};
  final Set<String> _failedSources = {};
  List<ComicSource> _targets = [];

  @override
  void initState() {
    super.initState();
    _keywordController = TextEditingController(text: widget.title);
    _targets = ComicSource.enabled()
        .where(
          (s) =>
              s.key != widget.sourceKey &&
              s.searchPageData != null &&
              (s.searchPageData!.loadPage != null ||
                  s.searchPageData!.loadNext != null),
        )
        .toList();
    _runSearch(widget.title);
  }

  @override
  void dispose() {
    _keywordController.dispose();
    super.dispose();
  }

  Future<void> _runSearch(String keyword) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) return;
    setState(() {
      _results.clear();
      _failedSources.clear();
      _loadingSources
        ..clear()
        ..addAll(_targets.map((e) => e.key));
    });

    await Future.wait(
      _targets.map((source) async {
        try {
          final sp = source.searchPageData!;
          final defaultOpts = (sp.searchOptions ?? const [])
              .map((o) => o.defaultValue)
              .toList();
          final res = sp.loadPage != null
              ? await sp.loadPage!(trimmed, 1, defaultOpts)
              : await sp.loadNext!(trimmed, null, defaultOpts);
          if (!mounted) return;
          setState(() {
            _loadingSources.remove(source.key);
            if (res.error) {
              _failedSources.add(source.key);
            } else {
              _results[source.key] = res.data.take(6).toList();
            }
          });
        } catch (_) {
          if (!mounted) return;
          setState(() {
            _loadingSources.remove(source.key);
            _failedSources.add(source.key);
          });
        }
      }),
    );
  }

  Future<void> _confirmAndMigrate(Comic target) async {
    var removeOldFavorite = true;
    var migrateHistory = true;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => ContentDialog(
          title: "Migrate Comic".tl,
          subtitle: target.title,
          headerIcon: Symbols.swap_horiz_rounded,
          contentPadding: ContentDialog.hPadding,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: kcSpaceSm),
              Text(
                "Target source: @source".tlParams({
                  'source':
                      ComicSource.find(target.sourceKey)?.name ??
                      target.sourceKey,
                }),
                style: TextStyle(
                  fontSize: kcBody,
                  color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: kcSpaceMd),
              KcListTile(
                showDivider: false,
                title: Text("Migrate reading history".tl),
                trailing: KcSwitch(
                  value: migrateHistory,
                  semanticLabel: "Migrate reading history".tl,
                  onChanged: (v) => setDialogState(() => migrateHistory = v),
                ),
                onTap: () =>
                    setDialogState(() => migrateHistory = !migrateHistory),
              ),
              KcListTile(
                showDivider: false,
                title: Text("Remove old favorite".tl),
                trailing: KcSwitch(
                  value: removeOldFavorite,
                  semanticLabel: "Remove old favorite".tl,
                  onChanged: (v) => setDialogState(() => removeOldFavorite = v),
                ),
                onTap: () => setDialogState(
                  () => removeOldFavorite = !removeOldFavorite,
                ),
              ),
            ],
          ),
          actions: [
            Button.text(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text("Cancel".tl),
            ),
            const SizedBox(width: kcSpaceSm),
            Button.filled(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text("Migrate".tl),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    final targetType = ComicType.fromKey(target.sourceKey);
    final favMgr = LocalFavoritesManager();
    final folders = favMgr.find(widget.comicId, widget.comicType);
    final newFavItem = FavoriteItem(
      id: target.id,
      name: target.title,
      coverPath: target.cover,
      author: target.subtitle ?? '',
      type: targetType,
      tags: target.tags ?? const [],
    );
    for (final folder in folders) {
      favMgr.addComic(folder, newFavItem);
      if (removeOldFavorite) {
        favMgr.deleteComicWithId(folder, widget.comicId, widget.comicType);
      }
    }

    if (migrateHistory) {
      final oldHistory = HistoryManager().find(
        widget.comicId,
        widget.comicType,
      );
      if (oldHistory != null) {
        final migrated = History.fromMap({
          'type': targetType.value,
          'time': DateTime.now().millisecondsSinceEpoch,
          'title': target.title,
          'subtitle': target.subtitle ?? '',
          'cover': target.cover,
          'ep': oldHistory.ep,
          'page': oldHistory.page,
          'id': target.id,
          'readEpisode': oldHistory.readEpisode.toList(),
          'max_page': oldHistory.maxPage,
        })..group = oldHistory.group;
        await HistoryManager().addHistoryAsync(migrated);
      }
    }

    if (!mounted) return;
    context.showMessage(message: "Migration complete".tl);
    Navigator.of(context).pushReplacement(
      AppPageRoute(
        builder: (_) => ComicPage(
          id: target.id,
          sourceKey: target.sourceKey,
          cover: target.cover,
          title: target.title,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = cs.brightness == Brightness.dark;
    return Scaffold(
      appBar: Appbar(title: Text("Migrate Comic".tl)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              kcSpaceLg,
              kcSpaceSm,
              kcSpaceLg,
              kcSpaceMd,
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _keywordController,
                    textInputAction: TextInputAction.search,
                    decoration: kcInputDecoration(
                      context,
                      hintText: "Search keyword".tl,
                    ),
                    onSubmitted: _runSearch,
                  ),
                ),
                const SizedBox(width: kcSpaceSm),
                Button.filled(
                  onPressed: () => _runSearch(_keywordController.text),
                  child: Text("Search".tl),
                ),
              ],
            ),
          ),
          Expanded(
            child: _targets.isEmpty
                ? EmptyState(title: "No other sources available".tl)
                : ListView.builder(
                    padding: EdgeInsets.fromLTRB(
                      kcSpaceLg,
                      0,
                      kcSpaceLg,
                      MediaQuery.paddingOf(context).bottom + kcSpaceLg,
                    ),
                    itemCount: _targets.length,
                    itemBuilder: (context, index) {
                      final source = _targets[index];
                      final isLoading = _loadingSources.contains(source.key);
                      final failed = _failedSources.contains(source.key);
                      final comics = _results[source.key] ?? const [];
                      return Container(
                        margin: const EdgeInsets.only(bottom: kcSpaceMd),
                        padding: const EdgeInsets.all(kcSpaceMd),
                        decoration: BoxDecoration(
                          color: kcTonalCard(context),
                          borderRadius: BorderRadius.circular(kcRadius16),
                          border: isDark
                              ? Border.all(
                                  color: kcTonalBorder(context),
                                  width: kcHairline,
                                )
                              : null,
                          boxShadow: kcClashCardShadow(context),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    source.name,
                                    style: TextStyle(
                                      fontSize: kcBody,
                                      fontWeight: FontWeight.w600,
                                      color: cs.onSurface,
                                    ),
                                  ),
                                ),
                                if (isLoading)
                                  const KcInlineSpinner(size: 16)
                                else if (failed)
                                  Text(
                                    "Failed".tl,
                                    style: TextStyle(
                                      fontSize: kcCaption,
                                      color: cs.error,
                                    ),
                                  )
                                else
                                  Text(
                                    "${comics.length}",
                                    style: TextStyle(
                                      fontSize: kcCaption,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                            if (!isLoading && comics.isNotEmpty) ...[
                              const SizedBox(height: kcSpaceSm),
                              for (final comic in comics) ...[
                                Builder(
                                  builder: (context) {
                                    final coverProvider =
                                        comicCoverImageProvider(comic);
                                    return KcListTile(
                                      showDivider: false,
                                      leading: ClipRRect(
                                        borderRadius: BorderRadius.circular(
                                          kcRadius8,
                                        ),
                                        child: SizedBox(
                                          width: 40,
                                          height: 54,
                                          child: coverProvider != null
                                              ? Image(
                                                  image: coverProvider,
                                                  fit: BoxFit.cover,
                                                )
                                              : DecoratedBox(
                                                  decoration: BoxDecoration(
                                                    color: kcTonalChip(context),
                                                  ),
                                                  child: Center(
                                                    child: KcIcon(
                                                      Symbols.menu_book_rounded,
                                                      size: 18,
                                                      color:
                                                          cs.onSurfaceVariant,
                                                    ),
                                                  ),
                                                ),
                                        ),
                                      ),
                                      title: Text(
                                        comic.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      subtitle: comic.subtitle != null &&
                                              comic.subtitle!.isNotEmpty
                                          ? Text(
                                              comic.subtitle!,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            )
                                          : null,
                                      chevron: true,
                                      onTap: () => _confirmAndMigrate(comic),
                                    );
                                  },
                                ),
                              ],
                            ] else if (!isLoading && !failed) ...[
                              const SizedBox(height: kcSpaceXs),
                              Text(
                                "No results".tl,
                                style: TextStyle(
                                  fontSize: kcCaption,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
