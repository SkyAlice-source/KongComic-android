part of 'image_favorites_page.dart';

class _ImageFavoritesItem extends StatefulWidget {
  const _ImageFavoritesItem({
    super.key,
    required this.imageFavoritesComic,
    required this.selectedImageFavorites,
    required this.addSelected,
    required this.multiSelectMode,
    required this.finalImageFavoritesComicList,
  });

  final ImageFavoritesComic imageFavoritesComic;
  final Function(ImageFavorite) addSelected;
  final Map<ImageFavorite, bool> selectedImageFavorites;
  final List<ImageFavoritesComic> finalImageFavoritesComicList;
  final bool multiSelectMode;

  @override
  State<_ImageFavoritesItem> createState() => _ImageFavoritesItemState();
}

class _ImageFavoritesItemState extends State<_ImageFavoritesItem> {
  late List<ImageFavorite> imageFavorites = widget.imageFavoritesComic.images
      .toList();
  bool _expanded = true;

  @override
  void didUpdateWidget(covariant _ImageFavoritesItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageFavoritesComic != widget.imageFavoritesComic) {
      imageFavorites = widget.imageFavoritesComic.images.toList();
    }
  }

  void goComicInfo(ImageFavoritesComic comic) {
    App.mainNavigatorKey?.currentContext?.to(
      () => ComicPage(id: comic.id, sourceKey: comic.sourceKey),
    );
  }

  void goPhotoView(ImageFavorite imageFavorite) {
    // Push onto the main navigator so the photo view sits above the image
    // favorites page; popping it returns to the favorites list instead of the
    // home page.
    App.mainNavigatorKey?.currentContext?.to(
      () => ImageFavoritesPhotoView(
        comic: widget.imageFavoritesComic,
        imageFavorite: imageFavorite,
      ),
    );
  }

  void copyTitle() {
    Clipboard.setData(ClipboardData(text: widget.imageFavoritesComic.title));
    App.rootContext.showMessage(message: 'Copy the title successfully'.tl);
  }

  Offset _menuLocation(BuildContext context) {
    final renderBox = context.findRenderObject() as RenderBox;
    final size = renderBox.size;
    return renderBox.localToGlobal(
      Offset((size.width - 242) / 2, size.height / 2),
    );
  }

  void onSecondaryTap(TapDownDetails details) {
    showMenu(details.globalPosition, context);
  }

  void showMenu(Offset location, BuildContext context) {
    showMenuX(App.rootContext, location, [
      MenuEntry(
        icon: KcIcon(Symbols.book_2_rounded, size: 18),
        text: 'Details'.tl,
        onClick: () {
          goComicInfo(widget.imageFavoritesComic);
        },
      ),
      MenuEntry(
        icon: KcIcon(Symbols.content_copy_rounded, size: 18),
        text: 'Copy Title'.tl,
        onClick: () {
          copyTitle();
        },
      ),
      MenuEntry(
        icon: KcIcon(Symbols.check_circle_rounded, size: 18),
        text: 'Select All'.tl,
        onClick: () {
          for (var ele in imageFavorites) {
            widget.addSelected(ele);
          }
        },
      ),
      MenuEntry(
        icon: KcIcon(Symbols.auto_stories_rounded, size: 18),
        text: 'Photo View'.tl,
        onClick: () {
          if (imageFavorites.isNotEmpty) {
            goPhotoView(imageFavorites.first);
          }
        },
      ),
      MenuEntry(
        icon: KcIcon(Symbols.download_rounded, size: 18),
        text: 'Cache All Images'.tl,
        onClick: () async {
          final images = imageFavorites.toList();
          if (images.isEmpty) return;
          final controller = showLoadingDialog(
            App.rootContext,
            message: "Cache All Images".tl,
            withProgress: true,
          );
          int ok = 0;
          int done = 0;
          for (var img in images) {
            if (controller.closed) break;
            if (await ImageFavoritesProvider.cacheImage(img)) ok++;
            done++;
            controller.setProgress(done / images.length);
          }
          controller.close();
          App.rootContext.showMessage(
            message: "Cached @c images".tlParams({"c": ok}),
          );
        },
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(kcSpaceLg, 0, kcSpaceLg, kcSpaceMd),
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
            padding: const EdgeInsets.fromLTRB(kcSpaceSm, kcSpaceXs, kcSpaceSm, kcSpaceSm),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [_buildHeader(context), if (_expanded) _buildGrid(context)],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final comicSource = ComicSource.find(widget.imageFavoritesComic.sourceKey);
    final time = DateFormat(
      'MM-dd',
    ).format(widget.imageFavoritesComic.time);
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          if (widget.multiSelectMode) {
            for (var ele in imageFavorites) {
              widget.addSelected(ele);
            }
          } else {
            setState(() {
              _expanded = !_expanded;
            });
          }
        },
        onLongPress: () => showMenu(_menuLocation(context), context),
        onSecondaryTapDown: onSecondaryTap,
        borderRadius: BorderRadius.circular(kcRadius10),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            kcSpaceSm,
            kcSpaceSm,
            kcSpaceXs,
            kcSpaceSm,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.imageFavoritesComic.title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: kcSubtitle,
                        color: cs.onSurface,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      "$time · ${comicSource?.name ?? "Unknown".tl} · ${imageFavorites.length}/${widget.imageFavoritesComic.maxPageFromEp}",
                      style: TextStyle(
                        fontSize: kcCaption,
                        color: cs.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: kcSpaceSm),
              if (!widget.multiSelectMode)
                Material(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.72),
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => goComicInfo(widget.imageFavoritesComic),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: kcSpaceSm,
                        vertical: kcSpaceXs,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            "Details".tl,
                            style: TextStyle(
                              fontSize: kcFont11,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 2),
                          KcIcon(
                            Symbols.chevron_right_rounded,
                            size: 13,
                            color: cs.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              IconButton(
                icon: AnimatedRotation(
                  turns: _expanded ? 0.5 : 0,
                  duration: kcReduceMotion(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  child: KcIcon(Symbols.keyboard_arrow_down_rounded, size: 18),
                ),
                color: cs.onSurfaceVariant,
                tooltip: 'Collapse'.tl,
                onPressed: () {
                  setState(() {
                    _expanded = !_expanded;
                  });
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGrid(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final cross = ((width - 32) / 110).floor().clamp(3, 6);
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(kcSpaceSm, kcSpaceXs, kcSpaceSm, kcSpaceSm),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: cross,
        mainAxisSpacing: kcSpaceSm,
        crossAxisSpacing: kcSpaceSm,
        childAspectRatio: 3 / 4.1,
      ),
      itemCount: imageFavorites.length,
      itemBuilder: (c, i) => _buildThumb(c, imageFavorites[i]),
    );
  }

  Widget _buildThumb(BuildContext context, ImageFavorite image) {
    final isSelected = widget.selectedImageFavorites[image] ?? false;
    final cs = Theme.of(context).colorScheme;
    final curPage = image.page;
    final pageText = curPage == firstPage
        ? '@a Cover'.tlParams({"a": image.epName})
        : 'P.$curPage';
    return InkWell(
      onTap: () {
        if (widget.multiSelectMode) {
          widget.addSelected(image);
        } else {
          goPhotoView(image);
        }
      },
      onLongPress: () => showMenu(_menuLocation(context), context),
      onSecondaryTapDown: onSecondaryTap,
      borderRadius: BorderRadius.circular(kcRadius10),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(kcRadius10),
          color: cs.surfaceContainerHigh,
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Positioned.fill(
              child: Hero(
                tag: "${image.sourceKey}@${image.id}@${image.ep}@${image.page}",
                child: AnimatedImage(
                  key: ValueKey(
                    "favimg_${image.sourceKey}_${image.ep}_${image.page}",
                  ),
                  image: ImageFavoritesProvider(image),
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  filterQuality: FilterQuality.medium,
                  // 只传 cacheWidth、不传 cacheHeight：同时传宽高会让 ResizeImage
                  // 按 exact 策略强制拉伸，导致条漫长图被压扁变形；仅限宽度则严格
                  // 保持原图宽高比，再由 BoxFit.cover + topCenter 自然裁切顶部画面。
                  cacheWidth: (160 * MediaQuery.of(context).devicePixelRatio)
                      .round(),
                ),
              ),
            ),
            // 本地离线图存在性检查走 async IO：build 路径上每缩略图一次
            // existsSync 会在滚动时批量阻塞 UI 线程（审计 C5）。
            FutureBuilder<bool>(
              future: ImageFavoritesProvider.localImageFile(image).exists(),
              builder: (context, snapshot) {
                if (snapshot.data != true) return const SizedBox.shrink();
                return Align(
                  alignment: Alignment.topRight,
                  child: Container(
                    margin: const EdgeInsets.all(kcSpace6),
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: kcBrandAdaptive(context),
                      shape: BoxShape.circle,
                    ),
                    child: KcIcon(Symbols.check_circle_rounded, size: 11, color: kcOnAccent(context)),
                  ),
                );
              },
            ),
            if (widget.multiSelectMode)
              Positioned.fill(
                child: AnimatedContainer(
                  duration: kcReduceMotion(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(kcRadius10),
                    border: Border.all(
                      color: isSelected
                          ? kcBrandAdaptive(context)
                          : kcHairlineColor(context),
                      width: isSelected ? 2 : 1,
                    ),
                    color: isSelected
                        ? cs.onSurface.withValues(alpha: 0.25)
                        : cs.onSurface.withValues(alpha: 0.05),
                  ),
                  child: isSelected
                      ? Center(
                          child: Container(
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: kcAccentColor(context),
                              shape: BoxShape.circle,
                            ),
                            child: KcIcon(Symbols.check_rounded, color: Colors.white, size: 18),
                          ),
                        )
                      : null,
                ),
              ),
            // 方案 B：去掉遮挡画面的整条泥灰底栏，改为左下角微磨砂小标签。
            Positioned(
              left: kcSpace6,
              bottom: kcSpace6,
              right: kcSpace6,
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: kcSpace6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.66),
                    borderRadius: BorderRadius.circular(kcRadius6),
                  ),
                  child: Text(
                    pageText,
                    style: const TextStyle(
                      fontSize: kcFont11,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      height: 1.15,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
