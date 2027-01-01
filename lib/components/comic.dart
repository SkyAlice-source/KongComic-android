part of 'components.dart';

/// 「已收藏」封面角标的可见范围开关。
///
/// 默认开启：发现页、搜索结果、排行/分类、详情页推荐等**浏览场景**里，
/// 角标能提醒用户「这本已经收过了」，是有效信息。
///
/// 收藏、历史、本地等**库页面**用 [FavoriteBadgeScope.disabled] 包一层
/// 把它关掉——在自家货架上给自己的书贴「已收藏」标签纯属噪音，
/// 还会在每个封面上多一个视觉焦点。角标样式与位置见
/// [ComicTileState._buildFavoriteCornerBadge]。
class FavoriteBadgeScope extends InheritedWidget {
  const FavoriteBadgeScope({
    super.key,
    required this.enabled,
    required super.child,
  });

  /// 便捷包装：关闭角标的子树。
  static Widget disabled({Key? key, required Widget child}) =>
      FavoriteBadgeScope(key: key, enabled: false, child: child);

  /// 向上查找最近的作用域；没有作用域时视为开启（默认浏览场景）。
  ///
  /// 用 [getInheritedWidgetOfExactType] 而非 dependOn：角标开关不随
  /// 作用域变化做精准重建，页面本身的 setState 已经足够。
  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<FavoriteBadgeScope>()?.enabled ??
      true;

  final bool enabled;

  @override
  bool updateShouldNotify(FavoriteBadgeScope oldWidget) =>
      oldWidget.enabled != enabled;
}

/// 列表模式标签的中性浅灰开关（方案 B）：收藏夹内页将 5 色糖果标签
/// 统一收为中性浅灰，减少视觉噪音；浏览/发现页保持默认彩色标签。
class NeutralTagScope extends InheritedWidget {
  const NeutralTagScope({
    super.key,
    required this.enabled,
    required super.child,
  });

  static Widget enabledScope({Key? key, required Widget child}) =>
      NeutralTagScope(key: key, enabled: true, child: child);

  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<NeutralTagScope>()?.enabled ??
      false;

  final bool enabled;

  @override
  bool updateShouldNotify(NeutralTagScope oldWidget) =>
      oldWidget.enabled != enabled;
}

/// 封面底部 3px 细进度线开关（FlClash 质感书架）：用极细进度条取代 16dp 黑底文字条，
/// 保留封面画面清爽度，同时一眼看出阅读进度。
class ThinProgressScope extends InheritedWidget {
  const ThinProgressScope({
    super.key,
    required this.enabled,
    required super.child,
  });

  static Widget enabledScope({Key? key, required Widget child}) =>
      ThinProgressScope(key: key, enabled: true, child: child);

  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ThinProgressScope>()?.enabled ??
      false;

  final bool enabled;

  @override
  bool updateShouldNotify(ThinProgressScope oldWidget) =>
      oldWidget.enabled != enabled;
}

/// 藏书阁书架托板开关（方案 C）：在简略网格下为每排封面底部铺上连续极简
/// 书架托板线 + 微书脊阴影，仅在收藏书架启用，不影响发现/搜索等浏览场景。
class BookshelfLedgeScope extends InheritedWidget {
  const BookshelfLedgeScope({
    super.key,
    required this.enabled,
    required super.child,
  });

  static Widget enabledScope({Key? key, required Widget child}) =>
      BookshelfLedgeScope(key: key, enabled: true, child: child);

  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<BookshelfLedgeScope>()?.enabled ??
      false;

  final bool enabled;

  @override
  bool updateShouldNotify(BookshelfLedgeScope oldWidget) =>
      oldWidget.enabled != enabled;
}

/// 供书架视觉书夹等处复用与 [ComicTile] 一致的封面加载逻辑（含自定义封面）。
ImageProvider? comicCoverProvider(Comic comic) => _findImageProvider(comic);

/// 过滤封面左上角常见的无效占位文本（如 `N/A`、`??`、`Unknown`、`未知`、
/// 纯标点/横线等），避免在清爽封面上贴出脏角标。
bool _isDirtyCoverBadge(String? text) {
  if (text == null) return true;
  final t = text.trim();
  if (t.isEmpty) return true;
  final lower = t.toLowerCase();
  const placeholders = {
    'n/a',
    'na',
    'none',
    'null',
    'unknown',
    'untitled',
    '未知',
    '暂无',
    '无',
  };
  if (placeholders.contains(lower)) return true;
  return RegExp(r'^[\?\uff1f\-\u2014\u2013_\s/\.·•]+$').hasMatch(t);
}

ImageProvider? _findImageProvider(Comic comic) {
  // 自定义封面优先
  final customPath = CustomCoverManager.getCustomCoverPath(
    comic.sourceKey,
    comic.id,
  );
  if (customPath != null && CustomCoverManager.coverFileExists(customPath)) {
    return FileImage(File(customPath));
  }

  ImageProvider image;
  if (comic is LocalComic) {
    image = LocalComicImageProvider(comic);
  } else if (comic is History) {
    image = HistoryImageProvider(comic);
  } else if (comic.sourceKey == 'local') {
    var localComic = LocalManager().find(comic.id, ComicType.local);
    if (localComic == null) {
      return null;
    }
    // 走 provider 而不是 FileImage：SAF 目录（android:// / content://）
    // 用 dart:io 的 File 打不开，封面会裂。
    image = LocalComicImageProvider(localComic);
  } else {
    image = CachedImageProvider(
      comic.cover,
      sourceKey: comic.sourceKey,
      cid: comic.id,
      fallbackToLocalCover: comic is FavoriteItem,
      // 卡片封面：失败即报错，交给占位 + 重试按钮，不在这里干等退避。
      failFast: true,
    );
  }
  return image;
}

/// 公开封装的封面取图入口，供需要「自绘封面缩略图」的页面使用
/// （例如追更页的紧凑行，它不能用 [ComicTile] 作 SliverList 子项）。
///
/// 解析顺序与 [ComicTile] 完全一致：自定义封面 > 本地漫画 > 历史 > 网络缓存。
ImageProvider? comicCoverImageProvider(Comic comic) =>
    _findImageProvider(comic);

/// brief 模式标题字号：方案 J 的「按列宽分档」。
///
/// 3 列窄卡（~120dp）只能给正文档单行；2 列宽卡（~185dp）给 16sp 并放开
/// 两行，长中文标题才不会只露出前 6 个字。极窄（<120dp）仍退回 12sp。
double comicTileTitleFontSize(double cardWidth) => cardWidth < 120
    ? kcCaption
    : cardWidth < 160
    ? kcBody
    : kcSubtitle;

/// 宽列给两行，窄列保持单行（窄卡两行会把封面压成一条）。
int comicTileTitleMaxLines(double cardWidth) => cardWidth < 160 ? 1 : 2;

/// brief 模式卡片里「封面下方标题行」的垂直开销（不含封面本身）。
///
/// 收藏书架按这条公式给每个卡槽预留高度。之前书架把卡高写死成封面高，
/// 书名叠在封面底部又被「第 X 话 · 进度」胶囊挤掉，看起来就是「名字没了、
/// 一排下面空一大截」。字号档位与 [ComicTile] 内部保持一致，行高也统一
/// 锁在 1.3，两端算出来的值才对得上；J 之后宽列按两行预留。
double comicTileTitleBlock(double cardWidth, TextScaler scaler) {
  final fontSize = comicTileTitleFontSize(cardWidth);
  // 上内边距 4 + 标题行数 × 一行文字。
  return 4 + scaler.scale(fontSize) * 1.3 * comicTileTitleMaxLines(cardWidth);
}

/// 「有新章节」标记范围：给收藏夹网格里的封面贴 NEW 角标，并把该夹里没有
/// 新更新的封面压暗一档。数据来自 [LocalFavoritesManager.getUpdates]（仅当前
/// 文件夹），「全部」视图不套这一层——它合并多张表，没有统一的更新标记。
class NewUpdateScope extends InheritedWidget {
  const NewUpdateScope({super.key, required this.newIds, required super.child});

  /// `sourceKey#id` 形式的有新章节条目集合。
  final Set<String> newIds;

  static NewUpdateScope? _maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<NewUpdateScope>();

  static bool isActive(BuildContext context) => _maybeOf(context) != null;

  static bool isNew(BuildContext context, Comic comic) =>
      _maybeOf(context)?.newIds.contains('${comic.sourceKey}#${comic.id}') ??
      false;

  @override
  bool updateShouldNotify(NewUpdateScope oldWidget) =>
      oldWidget.newIds.length != newIds.length ||
      !oldWidget.newIds.containsAll(newIds);
}

class ComicTile extends StatelessWidget {
  const ComicTile({
    super.key,
    required this.comic,
    this.enableLongPressed = true,
    this.badge,
    this.badgeColor,
    this.menuOptions,
    this.onTap,
    this.onLongPressed,
    this.heroID,
    this.isFavorite,
    this.history,
    this.showSourceOnCover = true,
    this.showBottomSourceDate = false,
    this.badgeAsTopLeftSource = false,
    this.openLocalIfAvailable = false,
    this.showTitleAtBottom = false,
    this.displayMode,
  });

  final Comic comic;

  final bool enableLongPressed;

  final String? badge;

  /// 可选 badge 底色，按业务维度（如漫画源）区分颜色；null 时由 [_ComicDescription] 走中性色。
  final Color? badgeColor;

  final List<MenuEntry>? menuOptions;

  final VoidCallback? onTap;

  final VoidCallback? onLongPressed;

  final int? heroID;

  /// Pre-computed favorite status. When non-null, skips the
  /// `LocalFavoritesManager().isExist()` call in build().
  /// Also signals that [history] was pre-computed (even if null).
  final bool? isFavorite;

  /// Pre-computed history record. Only meaningful when [isFavorite] is non-null.
  /// A null value here means "no history record" (or history display is disabled).
  final History? history;

  /// When false, the brief-mode top-right metadata pill is hidden entirely.
  final bool showSourceOnCover;

  /// When true, the brief-mode shows source/date as a bottom pill above the
  /// history progress bar.
  final bool showBottomSourceDate;

  /// When true and [badge] is non-null, use [badge] as the top-left source
  /// pill instead of the comic subtitle (author).
  final bool badgeAsTopLeftSource;

  /// When true, tapping the tile opens the locally-downloaded copy if one
  /// exists (offline reading), otherwise falls back to the online ComicPage.
  /// Used by the favorites pages so downloaded comics can be read without network.
  final bool openLocalIfAvailable;

  /// When true, overlays the comic title as a dark gradient strip at the bottom
  /// of the cover (instead of below it). Used by the favorites "bookshelf" rows
  /// where the tile is height-constrained to the cover and there is no room for
  /// a separate title line.
  final bool showTitleAtBottom;

  /// 覆盖全局 `comicDisplayMode` 的显示模式（'brief' / 'detailed'）。
  ///
  /// 供槽位尺寸固定的调用方（收藏页货架 `_shelfBook` 等）锁定模式：detailed
  /// 的封面宽按行高算（`height * 0.68`），在窄槽位里必然横向溢出、书名被挤没。
  /// null 时跟随全局设置。
  final String? displayMode;

  void _onTap() {
    if (onTap != null) {
      onTap!();
      return;
    }
    if (openLocalIfAvailable) {
      final type = ComicType.fromKey(comic.sourceKey);
      final local = LocalManager().find(comic.id, type);
      if (local != null) {
        local.read();
        return;
      }
    }
    App.mainNavigatorKey?.currentContext?.to(
      () => ComicPage(
        id: comic.id,
        sourceKey: comic.sourceKey,
        cover: comic.cover,
        title: comic.title,
        heroID: heroID,
      ),
    );
  }

  void _onLongPressed(context) {
    if (onLongPressed != null) {
      onLongPressed!();
      return;
    }
    onLongPress(context);
  }

  void onLongPress(BuildContext context) {
    var renderBox = context.findRenderObject() as RenderBox;
    var size = renderBox.size;
    var location = renderBox.localToGlobal(
      Offset((size.width - 242) / 2, size.height / 2),
    );
    showMenu(location, context);
  }

  void onSecondaryTap(TapDownDetails details, BuildContext context) {
    showMenu(details.globalPosition, context);
  }

  void showMenu(Offset location, BuildContext context) {
    // 页面自带的菜单项里已经有同名动作时，不再插入内置的那一条。
    // 历史页 / 本地漫画页都想把「添加到收藏」放在自己那组的首位（高频动作），
    // 而内置项固定排在「复制标题」之后，于是同一份菜单里出现两条一模一样的
    // 「添加到收藏」——用户不知道该点哪条，两条做的事还都一样。
    final customTexts = {
      for (final entry in menuOptions ?? const <MenuEntry>[])
        if (entry.text.isNotEmpty) entry.text,
    };
    final favoriteText = 'Add to favorites'.tl;
    showMenuX(App.rootContext, location, [
      MenuEntry(
        icon: KcIcon(Symbols.book_2_rounded, size: 18),
        text: 'Details'.tl,
        onClick: () {
          App.mainNavigatorKey?.currentContext?.to(
            () => ComicPage(
              id: comic.id,
              sourceKey: comic.sourceKey,
              cover: comic.cover,
              title: comic.title,
            ),
          );
        },
      ),
      MenuEntry(
        icon: KcIcon(Symbols.content_copy_rounded, size: 18),
        text: 'Copy Title'.tl,
        onClick: () {
          Clipboard.setData(ClipboardData(text: comic.title));
          App.rootContext.showMessage(message: 'Title copied'.tl);
        },
      ),
      if (!customTexts.contains(favoriteText))
        MenuEntry(
          icon: KcIcon(Symbols.favorite_rounded, size: 18),
          text: favoriteText,
          onClick: () {
            addFavorite([comic]);
          },
        ),
      MenuEntry(
        icon: KcIcon(Symbols.close_rounded, size: 18),
        text: 'Block'.tl,
        onClick: () => block(context),
      ),
      ...?menuOptions,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    var type = displayMode ?? appdata.settings['comicDisplayMode'];

    // 网格层（SliverGridComics / SliverPagedComics）已批量预查时直接复用，
    // 跳过每张卡片重复的同步 SQLite 查询。
    bool isFavorite;
    History? history;
    if (this.isFavorite != null) {
      isFavorite = this.isFavorite!;
      history = this.history;
    } else {
      isFavorite = appdata.settings['showFavoriteStatusOnTile']
          ? LocalFavoritesManager().isExist(
              comic.id,
              ComicType.fromKey(comic.sourceKey),
            )
          : false;
      history = appdata.settings['showHistoryStatusOnTile']
          ? HistoryManager().find(comic.id, ComicType.fromKey(comic.sourceKey))
          : null;
    }
    // 收藏/历史/本地等库页面（FavoriteBadgeScope.disabled 包裹）不显示
    // 「已收藏」角标；阅读进度角标不受影响，历史页需要它。
    if (!FavoriteBadgeScope.of(context)) {
      isFavorite = false;
    }
    if (history?.page == 0) {
      history!.page = 1;
    }

    final thinProgress = ThinProgressScope.of(context);
    Widget? histBadge;
    if (history != null) {
      final hasProgress = history.maxPage != null && history.maxPage! > 0;
      final progress = hasProgress
          ? (history.page / history.maxPage!).clamp(0.0, 1.0)
          : 0.0;
      if (thinProgress) {
        if (hasProgress && progress > 0) {
          histBadge = ClipRRect(
            borderRadius: const BorderRadius.only(
              bottomLeft: Radius.circular(kcCardInnerRadius),
              bottomRight: Radius.circular(kcCardInnerRadius),
            ),
            child: Container(
              height: 3,
              color: Colors.black.withValues(alpha: 0.28),
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: progress,
                child: Container(color: kcAccentColor(context)),
              ),
            ),
          );
        }
      } else {
        final text = hasProgress
            ? "Ep @ep·@progress%".tlParams({
                'ep': history.ep,
                'progress': (progress * 100).toInt(),
              })
            : "Ep @ep".tlParams({'ep': history.ep});
        histBadge = ClipRRect(
          borderRadius: BorderRadius.only(
            bottomLeft: Radius.circular(kcCardInnerRadius),
            bottomRight: Radius.circular(kcCardInnerRadius),
          ),
          child: Container(
            height: 16,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.55),
            ),
            child: Stack(
              children: [
                if (hasProgress)
                  FractionallySizedBox(
                    widthFactor: progress,
                    alignment: Alignment.centerLeft,
                    child: Container(
                      color: kcAccentColor(context).withValues(alpha: 0.70),
                    ),
                  ),
                Center(
                  child: Text(
                    text,
                    style: TextStyle(
                      color: Colors.white,
                      // 10sp 中文在 3x 屏上只有约 3mm 高，进度数字几乎糊成一条；
                      // 提到 11sp（徽标类下限），16dp 的条高仍放得下（11 * 1.2 = 13.2）。
                      fontSize: kcFont11,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                      shadows: [
                        Shadow(
                          color: Colors.black.withValues(alpha: 0.60),
                          blurRadius: 2,
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        );
      }
    }

    Widget child = type == 'detailed'
        ? _buildDetailedMode(context, histBadge, isFavorite)
        : _buildBriefMode(context, histBadge, isFavorite);

    // 无障碍：漫画卡是核心可点元素，给 TalkBack 一个可读标签（漫画名 + 按钮角色）。
    // 否则视障用户只能听到「按钮」或整块无标签。进度胶囊信息次要，留待语义
    // 树自动合并（histBadge 内有 Text，会被并入同节点）。
    return Semantics(
      label: comic.title.replaceAll('\n', ''),
      button: true,
      child: child,
    );
  }

  Widget buildImage(BuildContext context) {
    var image = _findImageProvider(comic);
    // 自定义封面变化时强制重建 AnimatedImage
    final customKey = CustomCoverManager.getCustomCoverPath(
      comic.sourceKey,
      comic.id,
    );
    // Decode covers at (at most) the on-screen size * devicePixelRatio so a
    // 1200px-wide network cover doesn't get fully decoded for a ~160px grid
    // cell. This cuts per-cover RAM and decode time on the busiest screens
    // (home / favorites / search grids) and keeps scrolling smooth.
    return LayoutBuilder(
      builder: (context, constraints) {
        final dpr = MediaQuery.of(context).devicePixelRatio;
        int? cacheWidth;
        int? cacheHeight;
        if (constraints.hasBoundedWidth && constraints.maxWidth.isFinite) {
          cacheWidth = (constraints.maxWidth * dpr).ceil().clamp(24, 512);
        }
        if (constraints.hasBoundedHeight && constraints.maxHeight.isFinite) {
          cacheHeight = (constraints.maxHeight * dpr).ceil().clamp(24, 512);
        }
        // 统一走 CoverBox：加载中显示书名首字、失败给重试，不再是一块白。
        // 首字字号按封面宽度走（列表 60dp 封面 ≈20，网格 120dp ≈40），
        // 小缩略图（<90）不给重试按钮——那么小的胶囊点不准，收益也低。
        final coverWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : 120.0;
        return CoverBox(
          key: ValueKey(customKey ?? '${comic.sourceKey}_${comic.id}'),
          image: image,
          label: comic.title,
          cacheWidth: cacheWidth,
          cacheHeight: cacheHeight,
          retryable: coverWidth >= 90,
          initialFontSize: (coverWidth * 0.32).clamp(16.0, 52.0),
        );
      },
    );
  }

  /// 角标 tile 边长随封面宽度线性缩放。
  ///
  /// 夹在 18–26 之间：小于 18 时白心在 3x 屏上糊成一个点；大于 26 时
  /// tile 会压进封面标题区。列表模式封面只有 60 上下，走同一个公式
  /// 也不会出现「小封面上顶着一颗大方块」。
  double _favoriteBadgeSize(double coverWidth) =>
      (coverWidth * 0.19).clamp(18.0, 26.0);

  /// 收藏角标：封面右上角悬浮的「胶囊『已收藏』」（C 案）。
  ///
  /// 白心 + 「已收藏」文字 + 品牌红胶囊底——B站「追」/Apple Books
  /// 「阅读中」的文字角标签。信息零学习成本：图标负责瞬间识别，
  /// 文字负责确认语义，红色胶囊从任何封面上跳出来。胶囊是这一轮
  /// 实测七版（丝带/方tile/白环/红圆/黑片书签/白片书签）之后
  /// 用户回选的设计稿原始方向——「有文字的状态标签」比任何纯
  /// 图形徽章都更直白。高度固定 19dp 不随封面缩放：文字可读性
  /// 有下限，窄列表封面（60dp）上胶囊占比高但仍在设计稿比例内。
  /// AMOLED 下沿用入口卡的「页面级品牌标记」豁免保持品牌红。
  /// 方案 4 · 封面左上角磨砂微标「已收藏」：
  /// 19dp 高暗透底 + 5dp 品牌红点（AMOLED 退化为白点）+ 白色「已收藏」文字，
  /// 不贴大块红心遮挡画面，在亮/暗封面上都清晰克制。
  Widget _buildFavoriteCornerBadge(BuildContext context, double side) {
    final dotColor = kcIsAmoled() ? Colors.white : kcAccentColor(context);
    return Padding(
      padding: const EdgeInsets.only(top: kcSpace6, left: kcSpace6),
      child: Container(
        height: 19,
        padding: const EdgeInsets.symmetric(horizontal: kcSpace6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(kcRadius6),
          color: Colors.black.withValues(alpha: 0.66),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.16),
            width: kcHairline,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dotColor,
              ),
            ),
            const SizedBox(width: kcSpaceXs),
            Text(
              "Favorited".tl,
              style: const TextStyle(
                fontSize: kcFont11,
                fontWeight: FontWeight.w500,
                color: Colors.white,
                height: 1.0,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Builds the source/date pill shown at the bottom of the cover in brief
  /// mode for favorites. The text is taken from [comic.description] (which
  /// favorites set to "source | date") with a fallback to the source name.
  Widget _buildBottomMetadataPill(
    BuildContext context,
    BoxConstraints constraints,
  ) {
    String? text;
    if (comic.description.isNotEmpty) {
      text = comic.description;
    } else {
      final source = ComicSource.find(comic.sourceKey);
      text = source?.name ?? (comic.sourceKey.isEmpty ? null : comic.sourceKey);
    }

    // Floor the size at 11pt so the cover caption stays legible even on the
    // narrowest cards — the old 8pt floor was effectively unreadable.
    final fontSize = constraints.maxWidth < 80
        ? 11.0
        : constraints.maxWidth < 150
        ? 12.0
        : 13.0;

    final style = TextStyle(
      color: Colors.white,
      fontSize: fontSize,
      fontWeight: FontWeight.w600,
      height: 1.2,
      shadows: [
        Shadow(color: Colors.black.withValues(alpha: 0.60), blurRadius: 2),
      ],
    );

    var parts = text
        ?.split('|')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (parts == null || parts.isEmpty) {
      return const SizedBox();
    }
    // 窄卡片上「来源 · 日期」整串放不下时，原来一律省略号收尾 —— 于是最该
    // 读的日期被截成「2026-1…」，剩个没用的来源名。这里改成按段裁剪：放不下
    // 就从**前面**丢，优先保住末尾的日期（收藏时间才是这一行的信息价值）。
    parts = _fitMetadataParts(context, parts, style, constraints.maxWidth);
    final resolved = parts.join(' · ');

    return ClipRRect(
      borderRadius: BorderRadius.only(
        bottomLeft: Radius.circular(kcCardInnerRadius),
        bottomRight: Radius.circular(kcCardInnerRadius),
      ),
      child: Container(
        height: 16,
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55)),
        child: Center(
          child: Text(
            resolved,
            style: style,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }

  /// 从前往后丢段，直到整串能塞进 [maxWidth]；只剩一段时原样返回（交给
  /// 省略号处理，不会再切）。
  List<String> _fitMetadataParts(
    BuildContext context,
    List<String> parts,
    TextStyle style,
    double maxWidth,
  ) {
    final available = math.max(0.0, maxWidth - 8);
    var current = parts;
    while (current.length > 1) {
      final painter = TextPainter(
        text: TextSpan(text: current.join(' · '), style: style),
        maxLines: 1,
        textDirection: Directionality.of(context),
      )..layout(maxWidth: available);
      if (!painter.didExceedMaxLines && painter.width <= available) {
        break;
      }
      current = current.sublist(1);
    }
    return current;
  }

  Widget _buildDetailedMode(
    BuildContext context,
    Widget? histBadge,
    bool isFavorite,
  ) {
    return LayoutBuilder(
      builder: (context, constrains) {
        final height = constrains.maxHeight - 16;

        // 列表模式封面宽度 = 行高 * 0.68，角标按它取档，与网格模式同一套比例。
        final coverWidth = height * 0.68;
        final badgeSize = _favoriteBadgeSize(coverWidth);
        final favBadge = isFavorite
            ? Positioned.fill(
                child: IgnorePointer(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(kcCardInnerRadius),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: _buildFavoriteCornerBadge(context, badgeSize),
                    ),
                  ),
                ),
              )
            : null;

        Widget image = Container(
          width: height * 0.68,
          height: double.infinity,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(kcCardInnerRadius),
            boxShadow: [
              BoxShadow(
                color: context.colorScheme.outlineVariant,
                blurRadius: 1,
                offset: const Offset(0, 1),
              ),
              ...kcContourGlow(context),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: buildImage(context),
        );

        if (histBadge != null || favBadge != null) {
          image = SizedBox(
            width: height * 0.68,
            child: Stack(
              children: [
                Positioned.fill(child: image),
                if (favBadge != null) favBadge,
                if (histBadge != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: ThinProgressScope.of(context) ? 3 : 16,
                    child: histBadge,
                  ),
              ],
            ),
          );
        }

        if (heroID != null) {
          image = Hero(tag: "cover$heroID", child: image);
        }

        return InkWell(
          borderRadius: BorderRadius.circular(kcCardRadius),
          onTap: _onTap,
          onLongPress: enableLongPressed ? () => _onLongPressed(context) : null,
          onSecondaryTapDown: (detail) => onSecondaryTap(detail, context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              kcSpaceLg,
              kcSpaceSm,
              24,
              kcSpaceSm,
            ),
            child: Row(
              children: [
                image,
                SizedBox.fromSize(size: const Size(16, 5)),
                Expanded(
                  child: _ComicDescription(
                    title: comic.maxPage == null
                        ? comic.title.replaceAll("\n", "")
                        : "[${comic.maxPage}P]${comic.title.replaceAll("\n", "")}",
                    subtitle: comic.subtitle ?? '',
                    description: comic.description,
                    badge: badge ?? comic.language,
                    badgeColor: badgeColor,
                    tags: comic.tags,
                    maxLines: 2,
                    enableTranslate:
                        ComicSource.find(
                          comic.sourceKey,
                        )?.enableTagsTranslate ??
                        false,
                    rating: comic.stars,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBriefMode(
    BuildContext context,
    Widget? histBadge,
    bool isFavorite,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // 折角随封面宽度缩放（网格卡座的 padding 左右各 6，实际封面更窄，
        // 但同一档位下的比例关系不变，没必要在这里再减）。
        final badgeSize = _favoriteBadgeSize(constraints.maxWidth);
        // 方案 J：字号与行数都按列宽分档，和 [comicTileTitleBlock] 同源，
        // 收藏书架预留的槽位高度才不会和这里实际画出来的标题对不上。
        final titleFont = comicTileTitleFontSize(constraints.maxWidth);
        final titleMaxLines = comicTileTitleMaxLines(constraints.maxWidth);
        final favBadge = isFavorite
            ? Positioned.fill(
                // 角标要「长在」封面上：按封面同款圆角裁一刀，折角的尖
                // 因此被吃掉一点，看起来是沿着圆角包过去的，而不是贴在
                // 直角边上。整层铺满封面但只画右上角那一块。
                child: IgnorePointer(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(kcCardInnerRadius),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: _buildFavoriteCornerBadge(context, badgeSize),
                    ),
                  ),
                ),
              )
            : null;

        final shelfLedge =
            BookshelfLedgeScope.of(context) && !showTitleAtBottom;
        final coverRadius = shelfLedge
            ? const BorderRadius.only(
                topLeft: Radius.circular(kcCardInnerRadius),
                topRight: Radius.circular(kcCardInnerRadius),
                bottomLeft: Radius.circular(kcRadius4),
                bottomRight: Radius.circular(kcRadius4),
              )
            : BorderRadius.circular(kcCardInnerRadius);

        Widget image = Container(
          decoration: BoxDecoration(
            color: context.colorScheme.secondaryContainer,
            borderRadius: coverRadius,
            boxShadow: [kcCardShadow(context), ...kcContourGlow(context)],
          ),
          clipBehavior: Clip.antiAlias,
          child: shelfLedge
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    buildImage(context),
                    // 藏书阁微书脊压痕：左侧极克制的 6dp 阴影过渡，让封面有实体装帧感。
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: kcSpace6,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              colors: [
                                Colors.black.withValues(alpha: 0.16),
                                Colors.transparent,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : buildImage(context),
        );

        if (heroID != null) {
          image = Hero(tag: "cover$heroID", child: image);
        }

        // 追更新标记（仅收藏夹网格套了 [NewUpdateScope] 时生效）：
        // 有新章节的封面右上角贴 NEW，没有新章节的封面压暗一档 —— 一眼分清
        // 哪些是真正要看的更新，而不是每本都同样亮。
        final updateScopeActive = NewUpdateScope.isActive(context);
        final hasNewUpdate =
            updateScopeActive && NewUpdateScope.isNew(context, comic);
        final coverStack = Stack(
          children: [
            Positioned.fill(
              child: updateScopeActive && !hasNewUpdate
                  ? Opacity(opacity: 0.58, child: image)
                  : image,
            ),
            if (hasNewUpdate)
              Positioned(
                top: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: kcSpaceXs,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: kcAccentColor(context),
                    borderRadius: const BorderRadius.only(
                      bottomLeft: Radius.circular(kcRadius8),
                      topRight: Radius.circular(kcCardInnerRadius),
                    ),
                  ),
                  child: Text(
                    "NEW",
                    style: TextStyle(
                      fontSize: kcCaption,
                      fontWeight: FontWeight.w700,
                      height: 1.0,
                      color: kcOnAccent(context),
                    ),
                  ),
                ),
              ),
            Align(
              alignment: Alignment.topLeft,
              child: (() {
                if (ThinProgressScope.of(context) && !badgeAsTopLeftSource) {
                  return const SizedBox();
                }
                String? text;
                if (badgeAsTopLeftSource &&
                    badge != null &&
                    badge!.isNotEmpty) {
                  text = badge;
                } else {
                  text = comic.subtitle?.replaceAll('\n', '').trim();
                }
                if (text == null || _isDirtyCoverBadge(text)) {
                  return const SizedBox();
                }
                final fontSize = constraints.maxWidth < 80
                    ? 8.0
                    : constraints.maxWidth < 150
                    ? 10.0
                    : 12.0;
                return Container(
                  margin: const EdgeInsets.fromLTRB(2, 0, 2, 2),
                  padding: constraints.maxWidth < 80
                      ? const EdgeInsets.fromLTRB(3, 1, 3, 1)
                      : constraints.maxWidth < 150
                      ? const EdgeInsets.fromLTRB(kcSpaceXs, 2, kcSpaceXs, 2)
                      : const EdgeInsets.fromLTRB(5, 2, 5, 2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(kcRadius8),
                    color: Colors.black.withValues(alpha: 0.5),
                  ),
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.62,
                  ),
                  child: Text(
                    text,
                    style: TextStyle(
                      fontWeight: FontWeight.w500,
                      fontSize: fontSize,
                      color: Colors.white,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              })(),
            ),
            Align(
              alignment: Alignment.topRight,
              child: (() {
                // Pages like Discover want a clean cover and never show
                // the top-right metadata pill.
                if (!showSourceOnCover) {
                  return const SizedBox();
                }
                // When a history progress pill is already shown at the
                // bottom AND the cover's description badge repeats the
                // same chapter/page info, skip it to avoid clutter.
                // Favorites use the same area for source/date metadata,
                // which is not duplicated by the history pill, so keep it.
                // Note: history pages pass History.toComic() (a Comic),
                // so `comic is History` does not work; use history.
                if (history != null) {
                  final desc = comic.description.toLowerCase();
                  final isChapterLike =
                      desc.contains('第') ||
                      desc.contains('话') ||
                      desc.contains('章') ||
                      desc.contains('页') ||
                      desc.contains('%');
                  if (isChapterLike) {
                    return const SizedBox();
                  }
                }
                // Unify the chapter/page, source/date, or other metadata
                // into a single right-aligned pill so it never stacks into
                // multiple floating badges and covers the cover.
                // If no metadata is available, show the comic source so
                // favorites/grid views always expose where the comic is
                // from.
                String? text;
                if (comic.description.isNotEmpty) {
                  text = comic.description;
                } else {
                  final source = ComicSource.find(comic.sourceKey);
                  text =
                      source?.name ??
                      (comic.sourceKey.isEmpty ? null : comic.sourceKey);
                }
                text = text
                    ?.split('|')
                    .map((e) => e.trim())
                    .where((e) => e.isNotEmpty)
                    .join(' · ');

                final fortSize = constraints.maxWidth < 80
                    ? 8.0
                    : constraints.maxWidth < 150
                    ? 10.0
                    : 12.0;

                if (text == null || _isDirtyCoverBadge(text)) {
                  return const SizedBox();
                }

                return Padding(
                  // 让位高度跟折角尺寸走：折角占 badgeSize 见方，
                  // 再留 2px 呼吸，右上角的信息条不会被斜边切到。
                  padding: EdgeInsets.only(top: isFavorite ? badgeSize + 2 : 0),
                  child: Container(
                    margin: const EdgeInsets.fromLTRB(2, 0, 2, 2),
                    padding: constraints.maxWidth < 80
                        ? const EdgeInsets.fromLTRB(3, 1, 3, 1)
                        : constraints.maxWidth < 150
                        ? const EdgeInsets.fromLTRB(kcSpaceXs, 2, kcSpaceXs, 2)
                        : const EdgeInsets.fromLTRB(5, 2, 5, 2),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(kcRadius8),
                      color: Colors.black.withValues(alpha: 0.5),
                    ),
                    constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                    child: Text(
                      text,
                      style: TextStyle(
                        fontWeight: FontWeight.w500,
                        fontSize: fortSize,
                        color: Colors.white,
                      ),
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                );
              })(),
            ),
            // 底部叠漫画名的渐变条必须贴底（bottom:0）且渲染在进度条
            // 之前（下层）：整体上移会露出一条无渐变的封面底边，形成
            // 「名字黑条悬浮」的割裂感（用户反馈）。文字让位改为在渐变
            // 内部加 padding-bottom，进度条则叠在渐变上层。
            if (showTitleAtBottom)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: EdgeInsets.fromLTRB(
                    6,
                    12,
                    6,
                    histBadge != null ? 18.0 : 4.0,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.72),
                        Colors.transparent,
                      ],
                    ),
                    borderRadius: const BorderRadius.only(
                      bottomLeft: Radius.circular(kcCardInnerRadius),
                      bottomRight: Radius.circular(kcCardInnerRadius),
                    ),
                  ),
                  child: Text(
                    comic.title.replaceAll('\n', '').displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: titleFont,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                      // 封面底部渐变上叠白字的投影：35% 黑 scrim，
                      // 语义同上（可读性投影，非主题色）。不再把
                      // 带 alpha 的字面色值写进 const 列表里。
                      shadows: [
                        Shadow(
                          color: Colors.black.withValues(alpha: 0.35),
                          blurRadius: 2,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (histBadge != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: ThinProgressScope.of(context) ? 3 : 16,
                child: histBadge,
              ),
            if (favBadge != null) favBadge,
            if (showBottomSourceDate)
              Positioned(
                left: 0,
                right: 0,
                bottom: histBadge != null ? 16 : 0,
                height: 16,
                child: _buildBottomMetadataPill(context, constraints),
              ),
          ],
        );

        Widget content = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: shelfLedge
                  ? Padding(
                      padding: const EdgeInsets.symmetric(horizontal: kcSpace6),
                      child: coverStack,
                    )
                  : coverStack,
            ),
            if (shelfLedge) _buildShelfLedge(context),
            if (!showTitleAtBottom)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  shelfLedge ? kcSpace6 : kcSpaceXs,
                  shelfLedge ? kcSpace6 : kcSpaceXs,
                  shelfLedge ? kcSpace6 : kcSpaceXs,
                  0,
                ),
                child: Text(
                  comic.title.replaceAll('\n', '').displayTitle,
                  maxLines: titleMaxLines,
                  // clip 会把字从中间劈开（「美奈酱与千寻姊」截在笔画上），
                  // 窄卡更常见；改省略号，截断位置看起来是排版而非故障。
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: titleFont,
                    // 行高锁定：卡槽高度按 [comicTileTitleBlock] 算，
                    // 靠字体默认 metrics 会随系统字体/Sans fallback 漂移，
                    // 高度对不上时多出来的部分就是一整条空白。
                    height: 1.3,
                  ),
                ),
              ),
          ],
        );

        content = shelfLedge
            ? content.paddingVertical(kcSpaceXs)
            : content.paddingHorizontal(kcSpaceXs).paddingVertical(kcSpaceXs);

        return InkWell(
          borderRadius: BorderRadius.circular(kcCardRadius),
          onTap: _onTap,
          onLongPress: enableLongPressed ? () => _onLongPressed(context) : null,
          onSecondaryTapDown: (detail) => onSecondaryTap(detail, context),
          child: content,
        );
      },
    );
  }

  /// 藏书阁书架托板：贴在每本封面底缘并水平拉通到格宽，整排无缝连成一道
  /// 极简建筑感书架托板；AMOLED 退化为纯灰细线，无彩色与厚阴影。
  Widget _buildShelfLedge(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final amoled = kcIsAmoled();
    return Container(
      height: kcSpace6,
      decoration: BoxDecoration(
        gradient: amoled
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  cs.surfaceContainerLow,
                  cs.surfaceContainerHighest.withValues(
                    alpha: isDark ? 0.95 : 0.85,
                  ),
                ],
              ),
        color: amoled ? cs.surfaceContainerHigh : null,
        border: Border(
          top: BorderSide(
            color: cs.outlineVariant.withValues(alpha: isDark ? 0.22 : 0.16),
            width: 0.5,
          ),
        ),
        boxShadow: amoled
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.08),
                  blurRadius: 6,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
    );
  }

  List<String> _splitText(String text) {
    // split text by comma, brackets
    var words = <String>[];
    var buffer = StringBuffer();
    var inBracket = false;
    String? prevBracket;
    for (var i = 0; i < text.length; i++) {
      var c = text[i];
      if (c == '[' || c == '(') {
        if (inBracket) {
          buffer.write(c);
        } else {
          if (buffer.isNotEmpty) {
            words.add(buffer.toString().trim());
            buffer.clear();
          }
          inBracket = true;
          prevBracket = c;
        }
      } else if (c == ']' || c == ')') {
        if (prevBracket == '[' && c == ']' || prevBracket == '(' && c == ')') {
          if (buffer.isNotEmpty) {
            words.add(buffer.toString().trim());
            buffer.clear();
          }
          inBracket = false;
        } else {
          buffer.write(c);
        }
      } else if (c == ',') {
        if (inBracket) {
          buffer.write(c);
        } else {
          words.add(buffer.toString().trim());
          buffer.clear();
        }
      } else {
        buffer.write(c);
      }
    }
    if (buffer.isNotEmpty) {
      words.add(buffer.toString().trim());
    }
    words.removeWhere((element) => element == "");
    words = words.toSet().toList();
    return words;
  }

  void block(BuildContext comicTileContext) {
    showDialog(
      context: App.rootContext,
      builder: (context) {
        var words = <String>[];
        var all = <String>[];
        all.addAll(_splitText(comic.title));
        if (comic.subtitle != null && comic.subtitle != "") {
          all.add(comic.subtitle!);
        }
        all.addAll(comic.tags ?? []);
        return StatefulBuilder(
          builder: (context, setState) {
            return ContentDialog(
              title: 'Block'.tl,
              content: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.min(400, context.height - 136),
                ),
                child: SingleChildScrollView(
                  child: Wrap(
                    runSpacing: 8,
                    spacing: 8,
                    children: [
                      for (var word in all)
                        OptionChip(
                          text: (comic.tags?.contains(word) ?? false)
                              ? word.translateTagIfNeed
                              : word,
                          isSelected: words.contains(word),
                          onTap: () {
                            setState(() {
                              if (!words.contains(word)) {
                                words.add(word);
                              } else {
                                words.remove(word);
                              }
                            });
                          },
                        ),
                    ],
                  ),
                ).paddingHorizontal(16),
              ),
              actions: [
                Button.filled(
                  onPressed: () {
                    context.pop();
                    for (var word in words) {
                      appdata.settings['blockedWords'].add(word);
                    }
                    appdata.saveData();
                    context.showMessage(message: 'Blocked'.tl);
                    // 弹窗开着期间 tile 可能已被网格 update() 卸载
                    // （收藏/历史监听触发），对 defunct element 做
                    // ancestor lookup 会抛断言。
                    if (comicTileContext.mounted) {
                      comicTileContext
                          .findAncestorStateOfType<_SliverGridComicsState>()
                          ?.update();
                    }
                  },
                  child: Text('Block'.tl),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _ComicDescription extends StatelessWidget {
  const _ComicDescription({
    required this.title,
    required this.subtitle,
    required this.description,
    required this.enableTranslate,
    this.badge,
    this.badgeColor,
    this.maxLines = 2,
    this.tags,
    this.rating,
  });

  final String title;
  final String subtitle;
  final String description;
  final String? badge;
  final Color? badgeColor;
  final List<String>? tags;
  final int maxLines;
  final bool enableTranslate;
  final double? rating;

  /// 列表卡最多展示的标签数：以前一张卡能铺 5~6 个标签，标签区比标题和作者
  /// 还抢眼。收敛到 2 个且不再追加「+N」胶囊——胶囊越少，标题与作者越清爽；
  /// 全部题材留给详情页。
  static const int _kMaxListTags = 2;

  /// 标签里属于「作者 / 画师」的命名空间（与 ComicDetails.findAuthor 同口径，
  /// 另补繁体「畫師」）。这些标签不再当标签铺，而是提到副标题位置。
  static const Set<String> _kAuthorTagKeys = {
    'author',
    'authors',
    'artist',
    'artists',
    '作者',
    '作者名',
    '画师',
    '畫師',
  };

  @override
  Widget build(BuildContext context) {
    // Create a new filtered list instead of mutating the original.
    // 顺手过滤掉 N/A、??、Unknown 等脏占位标签，避免列表底部出现灰色脏标签。
    final processedTags = tags
        ?.where((element) => element.removeAllBlank != "")
        .map((s) => s.replaceAll("\n", " "))
        .where((s) => !_isDirtyCoverBadge(s.split(':').last))
        .toList();
    // 把「作者:xxx」类标签从标签堆里拎出来，副标题为空时用它当作者；标签区
    // 只留题材标签，并截断到 _kMaxListTags 个（不再追加「+N」）。
    final authorNames = <String>[];
    final displayTags = <String>[];
    for (final s in processedTags ?? const <String>[]) {
      final sep = s.indexOf(':');
      final key = sep > 0 ? s.substring(0, sep).trim().toLowerCase() : '';
      if (_kAuthorTagKeys.contains(key)) {
        final name = s.substring(sep + 1).trim();
        if (name.isNotEmpty && !authorNames.contains(name)) {
          authorNames.add(name);
        }
      } else {
        displayTags.add(s);
      }
    }
    final subtitleText = subtitle.isNotEmpty
        ? subtitle
        : authorNames.join(' / ');
    final visibleTags = displayTags.take(_kMaxListTags).toList();
    var enableTranslate =
        App.locale.languageCode == 'zh' && this.enableTranslate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          title.trim().displayTitle,
          style: const TextStyle(fontWeight: FontWeight.w500, fontSize: kcBody),
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          softWrap: true,
        ),
        if (subtitleText != "")
          Text(
            subtitleText,
            style: TextStyle(
              fontSize: kcCaption,
              color: context.colorScheme.onSurface.withValues(alpha: 0.7),
            ),
            maxLines: 1,
            softWrap: true,
            overflow: TextOverflow.ellipsis,
          ),
        const SizedBox(height: 4),
        // 标签盒不再用 Expanded 撑满剩余高度：列表卡高度由封面固定（152dp），
        // 以前 Expanded 把中间全部吃掉、日期被钉在卡片底部，一本只有 1~2 行标签
        // 时标签和日期之间会空出一大片。现在标签按自然高度紧跟标题，日期紧随其
        // 后，多出来的空白沉到卡片底部；标签过多时 Flexible 以剩余高度封顶、由
        // ClipRect 裁掉溢出的行，不会把日期挤出卡片。
        if (visibleTags.isNotEmpty)
          Flexible(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return ClipRect(
                  clipBehavior: Clip.antiAlias,
                  child: Wrap(
                    runAlignment: WrapAlignment.start,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    spacing: kcSpaceSm,
                    runSpacing: kcSpaceSm,
                    children: [
                      for (var s in visibleTags)
                        Builder(
                          builder: (context) {
                            final cs = context.colorScheme;
                            return Container(
                              height: 21,
                              padding: const EdgeInsets.symmetric(
                                horizontal: kcSpaceSm,
                              ),
                              constraints: BoxConstraints(
                                maxWidth: constraints.maxWidth * 0.45,
                              ),
                              decoration: BoxDecoration(
                                color: cs.surfaceContainerHigh,
                                borderRadius: BorderRadius.circular(kcRadius6),
                              ),
                              child: Center(
                                widthFactor: 1,
                                child: Text(
                                  enableTranslate
                                      ? TagsTranslation.translateTag(s)
                                      : s.split(':').last,
                                  style: TextStyle(
                                    fontSize: kcCaption,
                                    color: cs.onSurfaceVariant,
                                  ),
                                  softWrap: true,
                                  overflow: TextOverflow.ellipsis,
                                  maxLines: 1,
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        const SizedBox(height: kcSpaceSm),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (rating != null) StarRating(value: rating!, size: 18),
                  Text(
                    description,
                    style: const TextStyle(fontSize: kcCaption),
                    maxLines: (tags == null || tags!.isEmpty) ? 3 : 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            // badge 可能为空串或 N/A 占位符（Comic.language 来自 JS 源，无校验），
            // badge![0] 对空串抛 RangeError 会让整个列表页崩。
            if (badge != null && !_isDirtyCoverBadge(badge))
              AppBadge(
                "${badge![0].toUpperCase()}${badge!.substring(1).toLowerCase()}",
                type: AppBadgeType.neutral,
                backgroundColor: badgeColor,
                fontSize: kcCaption,
              ),
          ],
        ),
      ],
    );
  }
}

class SimpleComicTile extends StatelessWidget {
  const SimpleComicTile({
    super.key,
    required this.comic,
    this.onTap,
    this.withTitle = false,
    this.heroID,
    this.heroRadius = 8,
  });

  final Comic comic;

  final void Function()? onTap;

  final bool withTitle;

  final int? heroID;

  final double heroRadius;

  @override
  Widget build(BuildContext context) {
    var image = _findImageProvider(comic);

    Widget child = image == null
        ? const SizedBox()
        : AnimatedImage(
            key: ValueKey(image.hashCode),
            image: image,
            width: double.infinity,
            height: double.infinity,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
            cacheWidth: (98 * MediaQuery.of(context).devicePixelRatio)
                .ceil()
                .clamp(24, 400),
            cacheHeight: (136 * MediaQuery.of(context).devicePixelRatio)
                .ceil()
                .clamp(24, 400),
          );

    child = Container(
      width: 98,
      height: 136,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(heroRadius),
        color: Theme.of(context).colorScheme.secondaryContainer,
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );

    if (heroID != null) {
      child = Hero(tag: "cover$heroID", child: child);
    }

    child = AnimatedTapRegion(
      borderRadius: 8,
      onTap:
          onTap ??
          () {
            context.to(
              () => ComicPage(
                id: comic.id,
                sourceKey: comic.sourceKey,
                cover: comic.cover,
                title: comic.title,
                heroID: heroID,
              ),
            );
          },
      child: child,
    );

    if (withTitle) {
      child = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          child,
          const SizedBox(height: 4),
          SizedBox(
            width: 92,
            child: Center(
              child: Text(
                comic.title.replaceAll('\n', ''),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      );
    }

    return child;
  }
}
