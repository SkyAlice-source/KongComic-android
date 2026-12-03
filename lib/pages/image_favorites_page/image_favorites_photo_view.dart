part of 'image_favorites_page.dart';

class ImageFavoritesPhotoView extends StatefulWidget {
  const ImageFavoritesPhotoView({
    super.key,
    required this.comic,
    required this.imageFavorite,
  });

  final ImageFavoritesComic comic;
  final ImageFavorite imageFavorite;

  @override
  State<ImageFavoritesPhotoView> createState() =>
      _ImageFavoritesPhotoViewState();
}

class _ImageFavoritesPhotoViewState extends State<ImageFavoritesPhotoView> {
  late PageController controller;
  Map<ImageFavorite, bool> cancelImageFavorites = {};

  var images = <ImageFavorite>[];

  int currentPage = 0;

  bool isAppBarShow = false;

  @override
  void initState() {
    var current = 0;
    for (var ep in widget.comic.imageFavoritesEp) {
      for (var image in ep.imageFavorites) {
        images.add(image);
        if (image == widget.imageFavorite) {
          current = images.length - 1;
        }
      }
    }
    currentPage = current;
    controller = PageController(initialPage: current);
    super.initState();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void onPop() {
    List<ImageFavorite> tempList = cancelImageFavorites.entries
        .where((e) => e.value == true)
        .map((e) => e.key)
        .toList();
    if (tempList.isNotEmpty) {
      ImageFavoriteManager().deleteImageFavorite(tempList);
      showToast(
        message: "Delete @a images".tlParams({'a': tempList.length}),
        context: context,
      );
    }
  }

  PhotoViewGalleryPageOptions _buildItem(BuildContext context, int index) {
    var image = images[index];
    return PhotoViewGalleryPageOptions(
      // 图片加载器 支持本地、网络
      imageProvider: ImageFavoritesProvider(image),
      // 初始化大小 全部展示
      minScale: PhotoViewComputedScale.contained * 1.0,
      maxScale: PhotoViewComputedScale.covered * 10.0,
      onTapUp: (context, details, controllerValue) {
        setState(() {
          isAppBarShow = !isAppBarShow;
        });
      },
      heroAttributes: PhotoViewHeroAttributes(
        // Keep this in sync with the thumbnail Hero in image_favorites_item.dart:
        // the comic id is required for uniqueness (same source + ep + page can
        // belong to several comics, which would duplicate the tag).
        tag: "${image.sourceKey}@${image.id}@${image.ep}@${image.page}",
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (didPop) {
          onPop();
        }
      },
      child: Listener(
        onPointerSignal: (event) {
          if (HardwareKeyboard.instance.isControlPressed) {
            return;
          }
          if (event is PointerScrollEvent) {
            if (event.scrollDelta.dy > 0) {
              if (controller.page! >= images.length - 1) {
                return;
              }
              controller.nextPage(
                duration: Duration(milliseconds: 180),
                curve: Curves.ease,
              );
            } else {
              if (controller.page! <= 0) {
                return;
              }
              controller.previousPage(
                duration: Duration(milliseconds: 180),
                curve: Curves.ease,
              );
            }
          }
        },
        child: Stack(
          children: [
            Positioned.fill(
              child: PhotoViewGallery.builder(
                backgroundDecoration: const BoxDecoration(
                  color: Colors.black,
                ),
                builder: _buildItem,
                itemCount: images.length,
                loadingBuilder: (context, event) => Center(
                  // 同封面查看器：横条 + 真实百分比，没有总字节时是流光条。
                  child: KcTrackProgress(
                    value: event == null || event.expectedTotalBytes == null
                        ? null
                        : event.cumulativeBytesLoaded /
                              event.expectedTotalBytes!,
                  ),
                ),
                pageController: controller,
                onPageChanged: (index) {
                  setState(() {
                    currentPage = index;
                  });
                },
              ),
            ),
            buildPageInfo(),
            AnimatedPositioned(
              top: isAppBarShow ? 0 : -(context.padding.top + 68),
              left: 0,
              right: 0,
              duration: kcReduceMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              child: buildAppBar(),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildPageInfo() {
    var text = "${currentPage + 1}/${images.length}";
    return Positioned(
      left: 0,
      right: 0,
      bottom: context.padding.bottom + kcSpaceMd,
      child: IgnorePointer(
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: kcSpaceMd,
              vertical: kcSpaceXs,
            ),
            decoration: BoxDecoration(
              color: kcReaderHudBg.withValues(alpha: 0.78),
              borderRadius: BorderRadius.circular(kcPillRadius),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.14),
                width: kcHairline,
              ),
            ),
            child: Text(
              text,
              style: const TextStyle(
                fontSize: kcCaption,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildAppBar() {
    return ClipRect(
      child: BlurEffect(
        blurSigma: 18,
        child: Container(
          padding: EdgeInsets.only(
            top: context.padding.top + kcSpaceXs,
            left: kcSpaceSm,
            right: kcSpaceSm,
            bottom: kcSpaceXs,
          ),
          decoration: BoxDecoration(
            color: kcReaderHudBg.withValues(alpha: 0.80),
            border: Border(
              bottom: BorderSide(
                color: Colors.white.withValues(alpha: 0.14),
                width: kcHairline,
              ),
            ),
          ),
          child: Row(
            children: [
              Tooltip(
                message: "Back".tl,
                child: IconButton(
                  icon: const KcIcon(
                    Symbols.arrow_back_rounded,
                    size: kcBackIconSize,
                    color: Colors.white,
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
              Expanded(
                child: Text(
                  widget.comic.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: kcAppbarTitle,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
              Tooltip(
                message: "More".tl,
                child: IconButton(
                  icon: const KcIcon(
                    Symbols.more_vert_rounded,
                    size: 20,
                    color: Colors.white,
                  ),
                  onPressed: showMenu,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void showMenu() {
    showMenuX(
      context,
      Offset(context.width, context.padding.top),
      [
      MenuEntry(
        icon: KcIcon(Symbols.image_rounded, size: 18),
        text: "Save Image".tl,
        onClick: () async {
          var temp = images[currentPage];
          var imageProvider = ImageFavoritesProvider(temp);
          var data = await imageProvider.load(null, null);
          if (!mounted) return;
          final choice = await showImageSaveDialog(
            context,
            // 默认「漫画名_EP{话数}_P{页数}」——每张图的 ep/page 都是收藏时
            // 记录的真实页码，比列表下标更适合当文件名。
            initialName: buildImageSaveName(
              comicTitle: widget.comic.title,
              ep: temp.ep,
              page: temp.page,
            ),
            originalExt: detectImageExt(data),
          );
          if (choice == null) return;
          final result = await prepareImageForSave(data, choice.format);
          // 注意：FileType.ext 自带前导点（`.jpg`），不要再补一个 `.`，
          // 否则会存成 `3..jpg` 这种带双点的奇怪文件名。
          var fileName = "${choice.name}${result.type.ext}";
          await saveFile(filename: fileName, data: result.data);
        },
      ),
      MenuEntry(
        icon: KcIcon(Symbols.book_2_rounded, size: 18),
        text: "Open Original Comic".tl,
        onClick: () async {
          var comic = widget.comic;
          var ep = images[currentPage].ep;
          var page = images[currentPage].page;
          // 用 pushReplacement 把大图页整页换成阅读器。
          //
          // 旧实现是「先 push 阅读器，再 pop 大图页」，但两者都在
          // mainNavigator 这同一个栈上：push 之后栈顶已经是刚打开的阅读器，
          // 紧接着的 pop 弹掉的正是它 —— 大图页原地不动，用户看到的就是
          // 「点了没反应」。换成 pushReplacement 后一步到位：大图页被替换，
          // 阅读器返回时直接回到图片收藏列表。
          final navContext = App.mainNavigatorKey?.currentContext;
          if (navContext == null) {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(
                builder: (_) => ReaderWithLoading(
                  id: comic.id,
                  sourceKey: comic.sourceKey,
                  initialEp: ep,
                  initialPage: page,
                  imageFavoritesComic: comic,
                ),
              ),
            );
            return;
          }
          navContext.toReplacement(
            () => ReaderWithLoading(
              id: comic.id,
              sourceKey: comic.sourceKey,
              initialEp: ep,
              initialPage: page,
              imageFavoritesComic: comic,
            ),
          );
        },
      ),
      MenuEntry(
        icon: KcIcon(Symbols.download_rounded, size: 18),
        text: "Cache Image".tl,
        onClick: () async {
          var controller = showLoadingDialog(
            App.rootContext,
            message: "Cache Image".tl,
          );
          var ok = await ImageFavoritesProvider.cacheImage(images[currentPage]);
          controller.close();
          App.rootContext.showMessage(
            message: ok ? "Cached".tl : "Failed to cache".tl,
          );
        },
      ),
      MenuEntry(
        icon: KcIcon(Symbols.download_rounded, size: 18),
        text: "Cache All".tl,
        onClick: () async {
          if (images.isEmpty) return;
          var controller = showLoadingDialog(
            App.rootContext,
            message: "Cache All".tl,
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
      ],
      title: widget.comic.title,
      darkFrosted: true,
    );
  }
}
