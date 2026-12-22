part of 'reader.dart';

extension _ReaderScaffoldSheets on _ReaderScaffoldState {
  /// 低频操作收进暗色毛玻璃底部面板，避免原生浅色 PopupMenu 在暗色阅读器上闪白。
  void _openMoreSheet() {
    // 颜色全部走 sheet 主题的 onSurface：面板跟随 App 明暗后，
    // 「浅色面板白卡深字 / 深色面板暗卡白字」由主题自动切换。
    _showReaderSheet((sheetCtx) {
      final cs = sheetCtx.colorScheme;
      final autoOn = context.reader.autoPageTurningTimer != null;
      Widget tile({
        required IconData icon,
        required String label,
        Color? iconColor,
        VoidCallback? onTap,
      }) {
        return Material(
          color: cs.onSurface.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(kcRadius16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              Navigator.of(sheetCtx).pop();
              onTap?.call();
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: kcMinTapTarget),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: kcSpaceLg,
                  vertical: kcSpaceMd,
                ),
                child: Row(
                  children: [
                    KcIcon(
                      icon,
                      size: 20,
                      color: iconColor ?? cs.onSurface.withValues(alpha: 0.88),
                    ),
                    const SizedBox(width: kcSpaceMd),
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: kcBody,
                          fontWeight: FontWeight.w500,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                    KcIcon(
                      Symbols.chevron_right_rounded,
                      size: 18,
                      color: cs.onSurface.withValues(alpha: 0.45),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.fromLTRB(
          kcSpaceLg,
          kcSpaceSm,
          kcSpaceLg,
          kcSpaceLg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "More".tl,
              style: TextStyle(
                fontSize: kcSectionTitle,
                fontWeight: FontWeight.w700,
                color: cs.onSurface,
              ),
            ),
            const SizedBox(height: kcSpaceMd),
            if (App.isAndroid) ...[
              tile(
                icon: rotation == null
                    ? Symbols.rotate_right_rounded
                    : Symbols.screen_lock_portrait_rounded,
                label: rotation == null
                    ? "Screen Rotation".tl
                    : rotation == false
                    ? "Locked: Portrait".tl
                    : "Locked: Landscape".tl,
                onTap: _toggleRotation,
              ),
              const SizedBox(height: kcSpaceSm),
            ],
            tile(
              icon: Symbols.timer_rounded,
              iconColor: autoOn ? kcStatusColor(context, ok: true) : null,
              label: autoOn
                  ? "${"Auto Page Turning".tl} (${"On".tl})"
                  : "Auto Page Turning".tl,
              onTap: _toggleAutoPage,
            ),
            if (App.isDesktop) ...[
              const SizedBox(height: kcSpaceSm),
              tile(
                icon: Symbols.fullscreen_rounded,
                label: "${"Full Screen".tl}(F12)",
                onTap: () => context.reader.fullscreen(),
              ),
            ],
            const SizedBox(height: kcSpaceSm),
            tile(
              icon: Symbols.tune_rounded,
              label: "Quick Settings".tl,
              onTap: openSetting,
            ),
          ],
        ),
      );
    });
  }

  Widget _buildMoreMenu() {
    return Tooltip(
      message: "More".tl,
      child: IconButton(
        icon: KcIcon(Symbols.more_horiz_rounded, size: 24),
        onPressed: _openMoreSheet,
      ),
    );
  }

  /// 「阅读器始终使用深色背景」切换后重开显示面板：面板深浅在打开那一刻
  /// 就按当时的亮度定死，必须关掉重开才能换到对应分支。
  void _reopenDisplaySheetAfterToggle(BuildContext sheetCtx) {
    Navigator.of(sheetCtx).pop();
    Future.delayed(const Duration(milliseconds: 280), () {
      if (mounted) _openDisplaySheet();
    });
  }

  /// 双页模式的翻页方向切换行：右→左（日漫）/ 左→右（国漫美漫）。
  ///
  /// 双页 = 「翻页模式 + 每屏 2 张」的组合：方向由底层 galleryRightToLeft /
  /// galleryLeftToRight 决定（见 images.dart buildPageImages 的 reverse 分支），
  /// 这里只把方向做成入口。记住上次选择（readerDualDirection），双页卡片
  /// 下次直接用记住的方向进入。
  Widget _buildDualDirectionRow(
    BuildContext ctx,
    ReaderMode currentMode,
    void Function(String modeKey, {int? pics}) pickMode,
  ) {
    final cs = Theme.of(ctx).colorScheme;

    Widget pill(String label, bool active, VoidCallback onTap) {
      return Expanded(
        child: Material(
          color: active
              ? kcAccentColor(ctx).withValues(alpha: 0.24)
              : cs.onSurface.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(kcRadius16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: kcMinTapTarget),
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: kcBody,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: active ? cs.onSurface : cs.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    void choose(String modeKey, String direction) {
      appdata.settings['readerDualDirection'] = direction;
      appdata.saveData();
      pickMode(modeKey, pics: 2);
    }

    return Row(
      children: [
        KcIcon(
          Symbols.swap_horiz_rounded,
          size: 18,
          color: cs.onSurfaceVariant,
        ),
        const SizedBox(width: kcSpaceSm),
        pill(
          "R → L".tl,
          currentMode == ReaderMode.galleryRightToLeft,
          () => choose('galleryRightToLeft', 'rtl'),
        ),
        const SizedBox(width: kcSpaceSm),
        pill(
          "L → R".tl,
          currentMode == ReaderMode.galleryLeftToRight,
          () => choose('galleryLeftToRight', 'ltr'),
        ),
      ],
    );
  }

  /// 专属暗色「显示」底部面板：纯黑阅读画布开关 + 阅读模式 4 卡片一键切换。
  void _openDisplaySheet() {
    final reader = context.reader;
    _showReaderSheet((sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final currentMode = reader.mode;
          final alwaysDark = appdata.settings['readerAlwaysDark'] == true;
          // 每屏图片数按朝向分开存（横屏 ...ForLandscape / 竖屏 ...ForPortrait），
          // 这张卡必须读写「当前朝向」那个键。否则横屏下点「双页」只会写进竖屏的
          // 值：卡片变红、画面仍是单页 —— 平板横屏（看漫最常用姿势）等于失效。
          final picsKey = MediaQuery.of(ctx).orientation == Orientation.landscape
              ? 'readerScreenPicNumberForLandscape'
              : 'readerScreenPicNumberForPortrait';
          final pics = (appdata.settings.getReaderSetting(
                reader.cid,
                reader.type.sourceKey,
                picsKey,
              ) as num?)
              ?.toInt() ??
              1;
          // 双页 = 翻页模式 + 每屏 2 张。左右两个方向都算双页：日漫惯用
          // 右→左，国漫/美漫用左→右（方向由底层 pager 决定，见 buildPageImages）。
          final isDual =
              (currentMode == ReaderMode.galleryRightToLeft ||
                  currentMode == ReaderMode.galleryLeftToRight) &&
              pics >= 2;

          void writeScoped(String key, dynamic val) {
            if (appdata.settings.isComicSpecificSettingsEnabled(
              reader.cid,
              reader.type.sourceKey,
            )) {
              appdata.settings.setReaderSetting(
                reader.cid,
                reader.type.sourceKey,
                key,
                val,
              );
            } else if (appdata.settings.isDeviceSpecificSettingsEnabled()) {
              appdata.settings.setDeviceReaderSetting(key, val);
            } else {
              appdata.settings[key] = val;
            }
          }

          void pickMode(String modeKey, {int? pics}) {
            HapticFeedback.selectionClick();
            writeScoped('readerMode', modeKey);
            if (pics != null) {
              writeScoped(picsKey, pics);
            }
            appdata.saveData();
            reader.mode = ReaderMode.fromKey(modeKey);
            reader.update();
            setSheetState(() {});
          }

          Widget modeCard({
            required String label,
            required IconData icon,
            required bool active,
            required VoidCallback onTap,
          }) {
            return Expanded(
              child: KcPressScale(
                pressedScale: 0.96,
                child: Material(
                  color: active
                      ? kcAccentColor(ctx).withValues(alpha: 0.24)
                      : ctx.colorScheme.onSurface.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(kcRadius16),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onTap,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: kcSpaceMd,
                        horizontal: kcSpaceXs,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(kcRadius16),
                        border: Border.all(
                          color: active
                              ? kcBrandAdaptive(ctx)
                              : ctx.colorScheme.onSurface.withValues(alpha: 0.10),
                          width: active ? 1.2 : kcHairline,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          KcIcon(
                            icon,
                            size: 20,
                            color: active
                                ? kcBrandAdaptive(ctx)
                                : ctx.colorScheme.onSurface.withValues(alpha: 0.85),
                            filled: active,
                          ),
                          const SizedBox(height: kcSpace6),
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: kcCaption,
                              fontWeight: active
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: active
                                  ? ctx.colorScheme.onSurface
                                  : ctx.colorScheme.onSurface.withValues(
                                      alpha: 0.78,
                                    ),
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
            padding: const EdgeInsets.fromLTRB(
              kcSpaceLg,
              kcSpaceSm,
              kcSpaceLg,
              kcSpaceLg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Display".tl,
                  style: TextStyle(
                    fontSize: kcSectionTitle,
                    fontWeight: FontWeight.w700,
                    color: ctx.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: kcSpaceMd),
                Row(
                  spacing: kcSpaceSm,
                  children: [
                    modeCard(
                      label: "Webtoon".tl,
                      icon: Symbols.auto_stories_rounded,
                      active: currentMode == ReaderMode.continuousTopToBottom,
                      onTap: () =>
                          pickMode('continuousTopToBottom', pics: 1),
                    ),
                    modeCard(
                      label: "L → R".tl,
                      icon: Symbols.chevron_right_rounded,
                      active:
                          currentMode == ReaderMode.galleryLeftToRight &&
                          !isDual,
                      onTap: () =>
                          pickMode('galleryLeftToRight', pics: 1),
                    ),
                    modeCard(
                      label: "R → L".tl,
                      icon: Symbols.chevron_left_rounded,
                      active:
                          currentMode == ReaderMode.galleryRightToLeft &&
                          !isDual,
                      onTap: () =>
                          pickMode('galleryRightToLeft', pics: 1),
                    ),
                    modeCard(
                      label: "Dual".tl,
                      icon: Symbols.menu_book_rounded,
                      active: isDual,
                      onTap: () => pickMode(
                        appdata.settings['readerDualDirection'] == 'ltr'
                            ? 'galleryLeftToRight'
                            : 'galleryRightToLeft',
                        pics: 2,
                      ),
                    ),
                  ],
                ),
                if (isDual) ...[
                  const SizedBox(height: kcSpaceSm),
                  _buildDualDirectionRow(ctx, currentMode, pickMode),
                ],
                const SizedBox(height: kcSpaceMd),
                Material(
                  color: ctx.colorScheme.onSurface.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(kcRadius16),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      appdata.settings['readerAlwaysDark'] = !alwaysDark;
                      appdata.saveData();
                      reader.update();
                      // 面板深浅在打开那一刻就按当时的亮度定死，切换后必须
                      // 关掉重开才能换分支 —— pop + 重开让效果立刻可见，
                      // 否则面板停在旧配色，用户会以为开关没生效。
                      _reopenDisplaySheetAfterToggle(ctx);
                    },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: kcMinTapTarget,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: kcSpaceLg,
                          vertical: kcSpaceMd,
                        ),
                        child: Row(
                          children: [
                            KcIcon(
                              Symbols.dark_mode_rounded,
                              size: 20,
                              color: ctx.colorScheme.onSurface,
                            ),
                            const SizedBox(width: kcSpaceMd),
                            Expanded(
                              child: Text(
                                "Always dark reader background".tl,
                                style: TextStyle(
                                  fontSize: kcBody,
                                  fontWeight: FontWeight.w500,
                                  color: ctx.colorScheme.onSurface,
                                ),
                              ),
                            ),
                            KcSwitch(
                              value: alwaysDark,
                              semanticLabel:
                                  "Always dark reader background".tl,
                              onChanged: (v) {
                                appdata.settings['readerAlwaysDark'] = v;
                                appdata.saveData();
                                reader.update();
                                // 同上：关掉重开，面板立刻翻到对应深/浅分支。
                                _reopenDisplaySheetAfterToggle(ctx);
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: kcSpaceSm),
                // 自动裁白边（支持单本 / 设备覆盖，在后台 Isolate 裁剪四周纯白/纯黑留白）
                Builder(
                  builder: (_) {
                    final cropOn = reader.readerSetting('autoCropBorders') == true;
                    void setCrop(bool next) {
                      HapticFeedback.selectionClick();
                      reader.writeReaderSetting('autoCropBorders', next);
                      appdata.saveData();
                      setSheetState(() {});
                      reader.update();
                    }

                    return Material(
                      color: ctx.colorScheme.onSurface.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(kcRadius16),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => setCrop(!cropOn),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight: kcMinTapTarget,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: kcSpaceLg,
                              vertical: kcSpaceMd,
                            ),
                            child: Row(
                              children: [
                                KcIcon(
                                  Symbols.crop_rounded,
                                  size: 20,
                                  color: ctx.colorScheme.onSurface,
                                ),
                                const SizedBox(width: kcSpaceMd),
                                Expanded(
                                  child: Text(
                                    "Auto crop borders".tl,
                                    style: TextStyle(
                                      fontSize: kcBody,
                                      fontWeight: FontWeight.w500,
                                      color: ctx.colorScheme.onSurface,
                                    ),
                                  ),
                                ),
                                KcSwitch(
                                  value: cropOn,
                                  semanticLabel: "Auto crop borders".tl,
                                  onChanged: setCrop,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: kcSpaceSm),
                // 夜间额外压暗 + 护眼滤镜
                Container(
                  padding: const EdgeInsets.fromLTRB(
                    kcSpaceLg,
                    kcSpaceMd,
                    kcSpaceLg,
                    kcSpaceSm,
                  ),
                  decoration: BoxDecoration(
                    color: ctx.colorScheme.onSurface.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(kcRadius16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          KcIcon(
                            Symbols.brightness_low_rounded,
                            size: 18,
                            color: ctx.colorScheme.onSurface,
                          ),
                          const SizedBox(width: kcSpaceSm),
                          Expanded(
                            child: Text(
                              "Night dim".tl,
                              style: TextStyle(
                                fontSize: kcBody,
                                fontWeight: FontWeight.w500,
                                color: ctx.colorScheme.onSurface,
                              ),
                            ),
                          ),
                          Text(
                            "${(reader.readerSetting('readerNightDim') as num?)?.toInt() ?? 0}%",
                            style: TextStyle(
                              fontSize: kcCaption,
                              color: ctx.colorScheme.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: ((reader.readerSetting('readerNightDim') as num?)
                                    ?.toDouble() ??
                                0)
                            .clamp(0, 70),
                        min: 0,
                        max: 70,
                        divisions: 14,
                        onChanged: (v) {
                          reader.writeReaderSetting(
                            'readerNightDim',
                            v.round(),
                          );
                          setSheetState(() {});
                          update();
                        },
                        onChangeEnd: (_) => appdata.saveData(),
                      ),
                      // 护眼滤镜：4 项等宽横排一行，与顶部 4 枚阅读模式卡对齐，
                      // 不再把带 Center 撑宽的 KcPillChip 塞进 Wrap 导致竖排居中。
                      Builder(
                        builder: (filterCtx) {
                          final cs = Theme.of(filterCtx).colorScheme;
                          final curFilter =
                              (reader.readerSetting('readerColorFilter')
                                  as String?) ??
                              'none';
                          final options = [
                            ('none', 'None'.tl),
                            ('warm', 'Warm'.tl),
                            ('grayscale', 'Grayscale'.tl),
                            ('invert', 'Invert'.tl),
                          ];
                          return Row(
                            children: [
                              for (var i = 0; i < options.length; i++) ...[
                                if (i > 0) const SizedBox(width: kcSpaceXs),
                                Expanded(
                                  child: Builder(
                                    builder: (_) {
                                      final entry = options[i];
                                      final active = curFilter == entry.$1;
                                      return Semantics(
                                        button: true,
                                        selected: active,
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            minHeight: kcMinTapTarget,
                                          ),
                                          child: Material(
                                            color: Colors.transparent,
                                            child: InkWell(
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    kcPillRadius,
                                                  ),
                                              onTap: () {
                                                reader.writeReaderSetting(
                                                  'readerColorFilter',
                                                  entry.$1,
                                                );
                                                appdata.saveData();
                                                setSheetState(() {});
                                                update();
                                              },
                                              child: Center(
                                                child: AnimatedContainer(
                                                  duration: kcReduceMotion(
                                                          filterCtx,
                                                        )
                                                      ? Duration.zero
                                                      : const Duration(
                                                          milliseconds: 160,
                                                        ),
                                                  width: double.infinity,
                                                  constraints:
                                                      const BoxConstraints(
                                                        minHeight: 32,
                                                      ),
                                                  alignment: Alignment.center,
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: kcSpaceXs,
                                                        vertical: kcSpaceXs,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: active
                                                        ? cs.onSurface
                                                        : cs.surfaceContainerLow,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          kcPillRadius,
                                                        ),
                                                    border: Border.all(
                                                      color: active
                                                          ? Colors.transparent
                                                          : kcTonalBorder(
                                                              filterCtx,
                                                            ),
                                                      width: kcHairline,
                                                    ),
                                                  ),
                                                  child: FittedBox(
                                                    fit: BoxFit.scaleDown,
                                                    child: Text(
                                                      entry.$2,
                                                      maxLines: 1,
                                                      style: TextStyle(
                                                        fontSize: kcCaption,
                                                        fontWeight: active
                                                            ? FontWeight.w600
                                                            : FontWeight.w500,
                                                        color: active
                                                            ? cs.surface
                                                            : cs.onSurface,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );
    });
  }

  /// 合并「保存图片 / 选图分享 / 设为封面」为一个暗色底部操作面板。
  void _openShareActionsSheet() {
    showMenuX(
      context,
      Offset.zero,
      [
        MenuEntry(
          icon: const KcIcon(Symbols.download_rounded, size: 18),
          text: "Save Image".tl,
          onClick: saveCurrentImage,
        ),
        MenuEntry(
          icon: const KcIcon(Symbols.share_rounded, size: 18),
          text: "Share".tl,
          onClick: share,
        ),
        MenuEntry(
          icon: const KcIcon(Symbols.photo_library_rounded, size: 18),
          text: "Set as Cover".tl,
          onClick: setAsCover,
        ),
        MenuEntry(
          icon: const KcIcon(Symbols.refresh_rounded, size: 18),
          text: "Reload page".tl,
          onClick: reloadCurrentImage,
        ),
      ],
      title: "Share".tl,
      darkFrosted: true,
    );
  }

  /// 清空当前页磁盘缓存与内存缓存并强制重新拉取，解决单页因网络抖动裂图或裁边异常。
  void reloadCurrentImage() async {
    final images = context.reader.images;
    if (images == null || images.isEmpty) return;
    final pageIdx = await selectImage();
    if (pageIdx == null || !mounted) return;
    await _reloadImageAt(pageIdx);
  }

  /// 长按漫画页弹出的轻量单页快捷操作条：
  /// 直接针对当前长按页执行重下 / 保存 / 分享 / 设为封面，免去进缩略图网格挑页。
  void openQuickPageMenu(Offset location) {
    final images = context.reader.images;
    if (images == null || images.isEmpty) return;
    var pageIdx = _currentImageIndex;
    final keyAtOffset = context.reader._imageViewController
        ?.getImageKeyByOffset(location);
    if (keyAtOffset != null) {
      final idx = images.indexOf(keyAtOffset);
      if (idx >= 0) pageIdx = idx;
    }
    if (pageIdx < 0 || pageIdx >= images.length) return;

    final pageTitle = context.reader.widget.chapters != null
        ? "EP.${context.reader.chapter} · P.${pageIdx + 1}"
        : "P.${pageIdx + 1}";

    _showReaderSheet((sheetCtx) {
      final cs = Theme.of(sheetCtx).colorScheme;

      Widget actionTile({
        required IconData icon,
        required String label,
        required VoidCallback onTap,
      }) {
        return Expanded(
          child: KcPressScale(
            pressedScale: 0.96,
            child: Material(
              color: cs.onSurface.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(kcRadius16),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  onTap();
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: kcSpaceMd,
                    horizontal: kcSpaceXs,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      KcIcon(
                        icon,
                        size: 20,
                        color: cs.onSurface.withValues(alpha: 0.90),
                      ),
                      const SizedBox(height: kcSpace6),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: kcCaption,
                          fontWeight: FontWeight.w500,
                          color: cs.onSurface,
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
        padding: const EdgeInsets.fromLTRB(
          kcSpaceLg,
          kcSpaceSm,
          kcSpaceLg,
          kcSpaceLg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  "Page Actions".tl,
                  style: TextStyle(
                    fontSize: kcSectionTitle,
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(width: kcSpaceSm),
                Text(
                  pageTitle,
                  style: TextStyle(
                    fontSize: kcCaption,
                    fontWeight: FontWeight.w500,
                    color: cs.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: kcSpaceMd),
            Row(
              spacing: kcSpaceSm,
              children: [
                actionTile(
                  icon: Symbols.refresh_rounded,
                  label: "Reload".tl,
                  onTap: () => _reloadImageAt(pageIdx),
                ),
                actionTile(
                  icon: Symbols.download_rounded,
                  label: "Save".tl,
                  onTap: () => _saveImageAt(pageIdx),
                ),
                actionTile(
                  icon: Symbols.share_rounded,
                  label: "Share".tl,
                  onTap: () => _shareImageAt(pageIdx),
                ),
                actionTile(
                  icon: Symbols.photo_library_rounded,
                  label: "Cover".tl,
                  onTap: () => _setCoverAt(pageIdx),
                ),
              ],
            ),
          ],
        ),
      );
    });
  }

  Future<Uint8List?> _readImageBytesAt(int pageIdx) async {
    final images = context.reader.images;
    if (images == null || pageIdx < 0 || pageIdx >= images.length) return null;
    final imageKey = images[pageIdx];
    if (imageKey.startsWith("file://")) {
      try {
        return await File(imageKey.substring(7)).readAsBytes();
      } catch (e) {
        Log.warning("Reader", "Failed to read local page #$pageIdx: $e");
        return null;
      }
    }
    try {
      final cache = await CacheManager().findCache(
        "$imageKey@${context.reader.type.sourceKey}@${context.reader.cid}@${context.reader.eid}",
      );
      if (cache != null) {
        return await cache.readAsBytes();
      }
    } catch (e) {
      Log.warning("Reader", "Failed to read cached page #$pageIdx: $e");
    }
    try {
      await for (final event in ImageDownloader.loadComicImage(
        imageKey,
        context.reader.type.sourceKey,
        context.reader.cid,
        context.reader.eid,
      )) {
        if (event.imageBytes != null) {
          return event.imageBytes;
        }
      }
    } catch (e) {
      Log.warning("Reader", "Failed to download page #$pageIdx: $e");
    }
    return null;
  }

  Future<void> _reloadImageAt(int pageIdx) async {
    final images = context.reader.images;
    if (images == null || pageIdx < 0 || pageIdx >= images.length) return;
    final imageKey = images[pageIdx];
    final sourceKey = context.reader.type.comicSource?.key;
    final cid = context.reader.cid;
    final eid = context.reader.eid;
    final cacheKey = "$imageKey@$sourceKey@$cid@$eid";
    await CacheManager().delete(cacheKey);
    ReaderImageProvider.bumpReloadVersion(cacheKey);
    if (!mounted) return;
    context.reader.update();
    context.showMessage(message: "Reloading page…".tl);
  }

  Future<void> _saveImageAt(int pageIdx) async {
    final data = await _readImageBytesAt(pageIdx);
    if (!mounted) return;
    if (data == null) {
      context.showMessage(message: "Failed to load image".tl);
      return;
    }
    final images = context.reader.images;
    final hint = (images != null && pageIdx >= 0 && pageIdx < images.length)
        ? images[pageIdx]
        : null;
    final originalExt = detectImageExt(data, nameHint: hint);
    final choice = await showImageSaveDialog(
      context,
      initialName: buildImageSaveName(
        comicTitle: context.reader.widget.name,
        ep: context.reader.chapter,
        page: pageIdx + 1,
      ),
      originalExt: originalExt,
      darkFrosted: true,
    );
    if (choice == null || !mounted) return;
    final saved = await prepareImageForSave(data, choice.format);
    await saveFile(data: saved.data, filename: "${choice.name}${saved.type.ext}");
  }

  Future<void> _shareImageAt(int pageIdx) async {
    final data = await _readImageBytesAt(pageIdx);
    if (!mounted) return;
    if (data == null) {
      context.showMessage(message: "Failed to load image".tl);
      return;
    }
    final images = context.reader.images;
    final hint = (images != null && pageIdx >= 0 && pageIdx < images.length)
        ? images[pageIdx]
        : null;
    final fileType = detectFileType(data, nameHint: hint);
    final filename =
        "${safeShareFileName(context.reader.widget.name)}_EP${context.reader.chapter}_P${pageIdx + 1}${fileType.ext}";
    try {
      await Share.shareFile(
        data: data,
        filename: filename,
        mime: fileType.mime,
      );
    } catch (_) {
      if (mounted) {
        context.showMessage(message: "Failed to share image".tl);
      }
    }
  }

  Future<void> _setCoverAt(int pageIdx) async {
    final data = await _readImageBytesAt(pageIdx);
    if (!mounted) return;
    if (data == null) {
      context.showMessage(message: "Failed to load image".tl);
      return;
    }
    try {
      final success = await CustomCoverManager.setCustomCover(
        context.reader.type.sourceKey,
        context.reader.cid,
        null,
        data: data,
      );
      if (!mounted) return;
      context.showMessage(
        message: success
            ? "Cover updated successfully".tl
            : "Failed to update cover".tl,
      );
      if (success) update();
    } catch (e, s) {
      Log.error("Update cover", e, s);
      if (mounted) {
        context.showMessage(message: "Failed to update cover".tl);
      }
    }
  }

  Widget _buildLabeledHudButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return Expanded(
      child: Builder(
        builder: (barCtx) {
          // 必须在底栏内部的 Theme(_hudTheme) 子树里取色：State 级 context
          // 拿到的是 App 主题的 onSurface —— 「阅读器始终使用深色背景」开着
          // 时容器被翻成深玻璃，而浅色 App 主题的 onSurface 仍是深墨色，
          // 深墨图标压在深玻璃上就看不见了（真机实测）。Builder 延迟到
          // 插入底栏子树后才解析，拿到的是 _hudTheme 的正确前景色。
          final fg = active
              ? kcBrandAdaptive(barCtx)
              : Theme.of(barCtx).colorScheme.onSurface.withValues(alpha: 0.88);
          return Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(kcCardRadius),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: kcMinTapTarget),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    KcIcon(icon, size: 21, color: fg, filled: active),
                    const SizedBox(height: 2),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: kcFont11,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                        color: fg,
                        height: 1.15,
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

  void openChapterDrawer() {
    // 分组视图内部是 TabBarView，必须有确定高度才能布局；未分组是普通列表，
    // 让高度跟着章节数走，短章节表不再留半张空白卡片。长列表同样保持撑满
    // （收缩要用 shrinkWrap，那会废掉懒加载，几百章时打开面板会卡）。
    final chapters = context.reader.widget.chapters!;
    final grouped = chapters.isGrouped;
    _showReaderSheet(
      (_) => grouped
          ? _GroupedChaptersView(context.reader)
          : _ChaptersView(context.reader),
      heightFraction: 0.72,
      contentSized: !grouped && chapters.length <= _kChapterPanelShrinkLimit,
    );
  }

  void saveCurrentImage() async {
    var result = await selectImageToData();
    if (result == null) {
      return;
    }
    if (!mounted) {
      return;
    }
    var (imageIndex, data) = result;
    // 弹窗要显示「原格式」下的真实后缀，先嗅探一次（带上图片 URL 兜底：
    // 极少数图片没有可识别头部，但 URL 上的扩展名可信）。
    final hint =
        imageIndex >= 0 && imageIndex < (context.reader.images?.length ?? 0)
        ? context.reader.images![imageIndex]
        : null;
    final originalExt = detectImageExt(data, nameHint: hint);
    // 先让用户确认文件名（默认「漫画名_EP{话数}_P{页数}」）与输出格式再决定是否重新编码。
    final choice = await showImageSaveDialog(
      context,
      initialName: buildImageSaveName(
        comicTitle: context.reader.widget.name,
        ep: context.reader.chapter,
        page: imageIndex + 1,
      ),
      originalExt: originalExt,
      darkFrosted: true,
    );
    if (choice == null) {
      return;
    }
    final saved = await prepareImageForSave(data, choice.format);
    saveFile(data: saved.data, filename: "${choice.name}${saved.type.ext}");
  }

  void share() async {
    try {
      final images = context.reader.images;
      if (images == null || images.isEmpty) {
        await Share.shareText(context.reader.widget.name);
        return;
      }
      final result = await Navigator.of(context).push<_ImagePickerResult?>(
        MaterialPageRoute(
          builder: (_) => _ChapterImagePickerPage(
            images: images,
            sourceKey: context.reader.type.sourceKey,
            cid: context.reader.cid,
            eid: context.reader.eid,
            currentPage: _currentImageIndex,
            title: "Select Image to Share".tl,
            allowSelectAll: true,
            comicTitle: context.reader.widget.name,
            chapter: context.reader.chapter,
          ),
        ),
      );
      if (!mounted || result == null) return;
      if (result.paths != null && result.paths!.isNotEmpty) {
        await Share.shareFiles(paths: result.paths!, mimeTypes: result.mimes);
        return;
      }
      final imageIndex = result.index;
      final data = result.data;
      if (imageIndex == null || data == null) return;
      // 带上图片地址做兜底：极少数图片没有可识别头部，但 URL 上的扩展名可信。
      final hint = imageIndex >= 0 && imageIndex < images.length
          ? images[imageIndex]
          : null;
      var fileType = detectFileType(data, nameHint: hint);
      var filename =
          "${safeShareFileName(context.reader.widget.name)}_EP${context.reader.chapter}_P${imageIndex + 1}${fileType.ext}";
      await Share.shareFile(
        data: data,
        filename: filename,
        mime: fileType.mime,
      );
    } catch (e) {
      // 不再退回「分享文字」—— 那会让用户拿到一段没法看的文本却以为分享成功。
      if (mounted) {
        showToast(message: "Failed to share image".tl, context: context);
      }
    }
  }

  void setAsCover() async {
    try {
      final images = context.reader.images;
      if (images == null || images.isEmpty) {
        showToast(message: "No images available".tl, context: context);
        return;
      }

      final result = await Navigator.of(context).push<_ImagePickerResult?>(
        MaterialPageRoute(
          builder: (_) => _ChapterImagePickerPage(
            images: images,
            sourceKey: context.reader.type.sourceKey,
            cid: context.reader.cid,
            eid: context.reader.eid,
            currentPage: _currentImageIndex,
            title: "Select Cover".tl,
          ),
        ),
      );

      if (!mounted || result == null) return;
      // data 与 index 都可能为空（选中后图片下载失败时选择器只回 null），
      // 直接 `data!` 会在这个路径上崩掉整个阅读器。
      final data = result.data;
      if (data == null) return;

      final success = await CustomCoverManager.setCustomCover(
        context.reader.type.sourceKey,
        context.reader.cid,
        null,
        data: data,
      );

      if (!mounted) return;
      if (success) {
        showToast(
          message: "Cover updated successfully".tl,
          context: context,
          seconds: 1,
        );
        update();
      } else {
        showToast(
          message: "Failed to update cover".tl,
          context: context,
          seconds: 1,
        );
      }
    } catch (e, s) {
      if (!mounted) return;
      Log.error("Update cover", e, s);
      showToast(
        message: "Failed to update cover".tl,
        context: context,
        seconds: 1,
      );
    }
  }

  /// Opens the image picker from within the reader (cover-selection mode)
  /// and pops the reader after a successful cover update.
  void pickPageForCover() async {
    try {
      final images = context.reader.images;
      if (images == null || images.isEmpty) {
        showToast(message: "No images available".tl, context: context);
        return;
      }

      final result = await Navigator.of(context).push<_ImagePickerResult?>(
        MaterialPageRoute(
          builder: (_) => _ChapterImagePickerPage(
            images: images,
            sourceKey: context.reader.type.sourceKey,
            cid: context.reader.cid,
            eid: context.reader.eid,
            currentPage: _currentImageIndex,
            title: "Select Cover".tl,
          ),
        ),
      );

      if (!mounted || result == null) return;
      // data 与 index 都可能为空（选中后图片下载失败时选择器只回 null），
      // 直接 `data!` 会在这个路径上崩掉整个阅读器。
      final data = result.data;
      if (data == null) return;

      final success = await CustomCoverManager.setCustomCover(
        context.reader.type.sourceKey,
        context.reader.cid,
        null,
        data: data,
      );

      if (!mounted) return;
      if (success) {
        showToast(
          message: "Cover updated successfully".tl,
          context: context,
          seconds: 1,
        );
        Navigator.of(context).pop();
      } else {
        showToast(
          message: "Failed to update cover".tl,
          context: context,
          seconds: 1,
        );
      }
    } catch (e, s) {
      if (!mounted) return;
      Log.error("Update cover", e, s);
      showToast(
        message: "Failed to update cover".tl,
        context: context,
        seconds: 1,
      );
    }
  }

  void openSetting() {
    final reader = context.reader;
    _showReaderSheet((sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final currentMode = reader.mode;
          final autoTurn = reader.autoPageTurningTimer != null;
          final intervalRaw = appdata.settings.getReaderSetting(
            reader.cid,
            reader.type.sourceKey,
            'autoPageTurningInterval',
          );
          final interval = (intervalRaw is num ? intervalRaw.toDouble() : 5.0)
              .clamp(1.0, 20.0);
          // 每屏图片数按朝向分开存，模式卡片必须读写「当前朝向」那个键，
          // 否则横屏下点「双页」只会改到竖屏的值（按钮变红、画面仍单页）。
          final picsKey = MediaQuery.of(ctx).orientation == Orientation.landscape
              ? 'readerScreenPicNumberForLandscape'
              : 'readerScreenPicNumberForPortrait';
          final pics = (appdata.settings.getReaderSetting(
                reader.cid,
                reader.type.sourceKey,
                picsKey,
              ) as num?)
              ?.toInt() ??
              1;
          // 双页 = 翻页模式 + 每屏 2 张。左右两个方向都算双页：日漫惯用
          // 右→左，国漫/美漫用左→右（方向由底层 pager 决定，见 buildPageImages）。
          final isDual =
              (currentMode == ReaderMode.galleryRightToLeft ||
                  currentMode == ReaderMode.galleryLeftToRight) &&
              pics >= 2;

          void writeScoped(String key, dynamic val) {
            if (appdata.settings.isComicSpecificSettingsEnabled(
              reader.cid,
              reader.type.sourceKey,
            )) {
              appdata.settings.setReaderSetting(
                reader.cid,
                reader.type.sourceKey,
                key,
                val,
              );
            } else if (appdata.settings.isDeviceSpecificSettingsEnabled()) {
              appdata.settings.setDeviceReaderSetting(key, val);
            } else {
              appdata.settings[key] = val;
            }
          }

          void pickMode(String modeKey, {int? pics}) {
            HapticFeedback.selectionClick();
            writeScoped('readerMode', modeKey);
            if (pics != null) {
              writeScoped(picsKey, pics);
            }
            appdata.saveData();
            reader.mode = ReaderMode.fromKey(modeKey);
            reader.update();
            setSheetState(() {});
          }

          Widget modeCard({
            required String label,
            required IconData icon,
            required bool active,
            required VoidCallback onTap,
          }) {
            return Expanded(
              child: KcPressScale(
                pressedScale: 0.96,
                child: Material(
                  color: active
                      ? kcAccentColor(ctx).withValues(alpha: 0.24)
                      : ctx.colorScheme.onSurface.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(kcRadius16),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onTap,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: kcSpaceMd,
                        horizontal: kcSpaceXs,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(kcRadius16),
                        border: Border.all(
                          color: active
                              ? kcBrandAdaptive(ctx)
                              : ctx.colorScheme.onSurface.withValues(alpha: 0.10),
                          width: active ? 1.2 : kcHairline,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          KcIcon(
                            icon,
                            size: 20,
                            color: active
                                ? kcBrandAdaptive(ctx)
                                : ctx.colorScheme.onSurface.withValues(alpha: 0.85),
                            filled: active,
                          ),
                          const SizedBox(height: kcSpace6),
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: kcCaption,
                              fontWeight: active
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: active
                                  ? ctx.colorScheme.onSurface
                                  : ctx.colorScheme.onSurface.withValues(
                                      alpha: 0.78,
                                    ),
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
            padding: const EdgeInsets.fromLTRB(
              kcSpaceLg,
              kcSpaceSm,
              kcSpaceLg,
              kcSpaceLg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Quick Settings".tl,
                  style: TextStyle(
                    fontSize: kcSectionTitle,
                    fontWeight: FontWeight.w700,
                    color: ctx.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: kcSpaceMd),
                Row(
                  spacing: kcSpaceSm,
                  children: [
                    modeCard(
                      label: "Webtoon".tl,
                      icon: Symbols.auto_stories_rounded,
                      active: currentMode == ReaderMode.continuousTopToBottom,
                      onTap: () => pickMode('continuousTopToBottom', pics: 1),
                    ),
                    modeCard(
                      label: "L → R".tl,
                      icon: Symbols.chevron_right_rounded,
                      active:
                          currentMode == ReaderMode.galleryLeftToRight &&
                          !isDual,
                      onTap: () => pickMode('galleryLeftToRight', pics: 1),
                    ),
                    modeCard(
                      label: "R → L".tl,
                      icon: Symbols.chevron_left_rounded,
                      active: currentMode == ReaderMode.galleryRightToLeft && !isDual,
                      onTap: () => pickMode('galleryRightToLeft', pics: 1),
                    ),
                    modeCard(
                      label: "Dual".tl,
                      icon: Symbols.menu_book_rounded,
                      active: isDual,
                      onTap: () => pickMode(
                        appdata.settings['readerDualDirection'] == 'ltr'
                            ? 'galleryLeftToRight'
                            : 'galleryRightToLeft',
                        pics: 2,
                      ),
                    ),
                  ],
                ),
                if (isDual) ...[
                  const SizedBox(height: kcSpaceSm),
                  _buildDualDirectionRow(ctx, currentMode, pickMode),
                ],
                const SizedBox(height: kcSpaceLg),
                Row(
                  children: [
                    KcIcon(
                      Symbols.timer_rounded,
                      size: 18,
                      color: ctx.colorScheme.onSurface,
                    ),
                    const SizedBox(width: kcSpaceSm),
                    Expanded(
                      child: Text(
                        "Auto Page Turning".tl,
                        style: TextStyle(
                          fontSize: kcBody,
                          fontWeight: FontWeight.w500,
                          color: ctx.colorScheme.onSurface,
                        ),
                      ),
                    ),
                    Text(
                      "${interval.round()}s",
                      style: TextStyle(
                        fontSize: kcCaption,
                        color: ctx.colorScheme.onSurface.withValues(alpha: 0.7),
                      ),
                    ),
                    const SizedBox(width: kcSpaceSm),
                    KcSwitch(
                      value: autoTurn,
                      semanticLabel: "Auto Page Turning".tl,
                      onChanged: (_) {
                        reader.autoPageTurning(reader.cid, reader.type);
                        setSheetState(() {});
                      },
                    ),
                  ],
                ),
                Slider(
                  value: interval,
                  min: 1,
                  max: 20,
                  divisions: 19,
                  activeColor: kcBrandAdaptive(ctx),
                  inactiveColor: ctx.colorScheme.onSurface.withValues(
                    alpha: 0.16,
                  ),
                  onChanged: (v) {
                    appdata.settings['autoPageTurningInterval'] = v.round();
                    appdata.saveData();
                    setSheetState(() {});
                  },
                ),
                const SizedBox(height: kcSpaceXs),
                Material(
                  color: ctx.colorScheme.onSurface.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(kcRadius16),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      _openFullReaderSettings();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: kcSpaceLg,
                        vertical: kcSpaceMd,
                      ),
                      child: Row(
                        children: [
                          const KcIcon(
                            Symbols.tune_rounded,
                            size: 18,
                          ),
                          const SizedBox(width: kcSpaceSm),
                          Expanded(
                            child: Text(
                              "All Reader Settings".tl,
                              style: const TextStyle(
                                fontSize: kcBody,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          KcIcon(
                            Symbols.chevron_right_rounded,
                            size: 18,
                            color: Colors.white.withValues(alpha: 0.6),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
    });
  }

  void _openFullReaderSettings() {
    // 头部底色跟面板明暗走：浅色面板配白顶栏（与白色卡身同色无缝），
    // 深色面板才用深炭色。之前写死 kcReaderHudBg，浅色模式下就是白卡身上
    // 顶一条黑带，标题还压不住（真机反馈）。
    final isDark = Theme.of(context).brightness == Brightness.dark;
    _showReaderSheet(
      (_) => ReaderSettings(
        comicId: context.reader.cid,
        comicSource: context.reader.type.sourceKey,
        appbarColor: isDark ? kcReaderHudBg : Colors.white,
        showClose: false,
        onChanged: (key) {
          if (key == "readerMode") {
            context.reader.mode = ReaderMode.fromKey(
              appdata.settings.getReaderSetting(
                context.reader.cid,
                context.reader.type.sourceKey,
                key,
              ),
            );
          }
          if (key == "enableTurnPageByVolumeKey") {
            if (appdata.settings.getReaderSetting(
              context.reader.cid,
              context.reader.type.sourceKey,
              key,
            )) {
              context.reader.handleVolumeEvent();
            } else {
              context.reader.stopVolumeEvent();
            }
          }
          if (key == "quickCollectImage") {
            addDragListener();
          }
          if (key == "showChapterComments" ||
              key == "showChapterCommentsAtEnd") {
            update();
          }
          context.reader.update();
        },
      ),
      heightFraction: 0.80,
    );
  }

  bool shouldShowChapterComments() {
    // Check if chapters exist
    if (context.reader.widget.chapters == null) return false;

    // Check if setting is enabled
    var showChapterComments = appdata.settings.getReaderSetting(
      context.reader.cid,
      context.reader.type.sourceKey,
      'showChapterComments',
    );
    if (showChapterComments != true) return false;

    // Check if comic source supports chapter comments
    var source = ComicSource.find(context.reader.type.sourceKey);
    if (source == null || source.chapterCommentsLoader == null) return false;

    return true;
  }

  void openChapterComments() {
    var source = ComicSource.find(context.reader.type.sourceKey);
    if (source == null) return;

    var chapters = context.reader.widget.chapters;
    if (chapters == null) return;

    var chapterIndex = context.reader.chapter - 1;
    // 历史记录里的 ep 可能大于当前章节表长度（源删章、章节重排、换源后从历史
    // 进入），elementAt 会抛 RangeError；同文件其它地方都用 elementAtOrNull。
    var epId = chapters.ids.elementAtOrNull(chapterIndex);
    var chapterTitle = chapters.titles.elementAtOrNull(chapterIndex);
    if (epId == null) return;
    _showReaderSheet(
      (_) => ChapterCommentsPage(
        comicId: context.reader.cid,
        epId: epId,
        source: source,
        comicTitle: context.reader.widget.name,
        chapterTitle: chapterTitle ?? "E${context.reader.chapter}",
      ),
      heightFraction: 0.78,
    );
  }

  /// If there is only one image on screen, return it.
  ///
  /// If there are multiple images on screen,
  /// show a thumbnail grid to let the user select an image.
  ///
  /// The return value is the index of the selected image.
  Future<int?> selectImage() async {
    var reader = context.reader;
    var imageViewController = context.reader._imageViewController;

    bool needsSelection = false;
    int? singleImageIndex;
    List<int> imageIndices = [];

    if (imageViewController is _GalleryModeState) {
      var range = imageViewController.getCurrentPageImageRange();
      if (range != null) {
        var (startIndex, endIndex) = range;
        int actualImageCount = endIndex - startIndex;
        if (actualImageCount == 1) {
          needsSelection = false;
          singleImageIndex = startIndex;
        } else {
          needsSelection = true;
          for (int i = startIndex; i < endIndex; i++) {
            imageIndices.add(i);
          }
        }
      }
    } else if (imageViewController is _ContinuousModeState) {
      needsSelection = false;
      singleImageIndex = reader.page - 1;
    }

    if (!needsSelection && singleImageIndex != null) {
      return singleImageIndex;
    } else {
      // Show thumbnail grid for selection
      return await _showImageThumbnailGrid(imageIndices);
    }
  }

  /// Show a thumbnail grid for image selection
  Future<int?> _showImageThumbnailGrid(List<int> imageIndices) async {
    if (imageIndices.isEmpty) return null;

    // 先把图片列表与元信息取出来再开弹窗。
    //
    // 原来的 itemBuilder 里写的是 `context.reader.images![imageIndex]`，而
    // itemBuilder 的 context 位于 showDialog 的路由里：弹窗挂在 root navigator
    // 的 Overlay 上，与阅读器路由是**兄弟**分支，`findAncestorStateOfType`
    // 找不到 _ReaderState，`!` 直接空断言崩溃 —— 每屏多图时「收藏图片 /
    // 保存图片」的选图弹窗整个是红块。顺便也让下面的换章竞态不再读到新章。
    final reader = context.reader;
    final images = reader.images;
    if (images == null || images.isEmpty) return null;

    int? selectedIndex;
    final thumbnailFutures = <String, Future<Uint8List?>>{};

    await _showReaderSheet(
      (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(
          kcSpaceLg,
          kcSpaceSm,
          kcSpaceLg,
          kcSpaceLg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    "Select an image".tl,
                    style: const TextStyle(
                      fontSize: kcSectionTitle,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                Button.text(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  child: Text(
                    "Cancel".tl,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: kcSpaceSm),
            Expanded(
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 160,
                  crossAxisSpacing: kcSpaceSm,
                  mainAxisSpacing: kcSpaceSm,
                ),
                itemCount: imageIndices.length,
                itemBuilder: (_, index) {
                  final imageIndex = imageIndices[index];
                  final imageKey = images[imageIndex];

                  return GestureDetector(
                    onTap: () {
                      selectedIndex = imageIndex;
                      Navigator.of(sheetContext).pop();
                    },
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(kcCardRadius),
                      child: FutureBuilder<Uint8List?>(
                        future: thumbnailFutures.putIfAbsent(
                          imageKey,
                          () => _loadThumbnail(imageKey),
                        ),
                        builder: (context, snapshot) {
                          if (snapshot.hasData) {
                            return Stack(
                              fit: StackFit.expand,
                              children: [
                                Image.memory(snapshot.data!, fit: BoxFit.cover),
                                if (selectedIndex == imageIndex)
                                  Positioned(
                                    right: 6,
                                    top: 6,
                                    child: Container(
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        color: kcAccentColor(sheetContext),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const KcIcon(
                                        Symbols.check_rounded,
                                        size: 14,
                                        color: kcOnAccentColor,
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          } else {
                            return Container(
                              color: Colors.white.withValues(alpha: 0.06),
                              alignment: Alignment.center,
                              child: const KcChibiCrawlLoading(
                                charWidth: 44,
                                color: Colors.white,
                              ),
                            );
                          }
                        },
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      heightFraction: 0.62,
    );

    return selectedIndex;
  }

  /// Load thumbnail data for an image
  Future<Uint8List?> _loadThumbnail(String imageKey) async {
    Uint8List? data;
    if (imageKey.startsWith("file://")) {
      try {
        data = await File(imageKey.substring(7)).readAsBytes();
      } catch (e) {
        Log.warning("Reader", "Failed to read local thumbnail $imageKey: $e");
      }
    } else {
      try {
        var cache = await CacheManager().findCache(
          "$imageKey@${context.reader.type.sourceKey}@${context.reader.cid}@${context.reader.eid}",
        );
        if (cache != null) {
          data = await cache.readAsBytes();
        }
      } catch (e) {
        Log.warning("Reader", "Failed to read cached thumbnail $imageKey: $e");
      }
    }
    return data;
  }

  /// Same as [selectImage], but return the image data with its index.
  /// Returns (imageIndex, imageData) or null if cancelled.
  Future<(int, Uint8List)?> selectImageToData() async {
    var i = await selectImage();
    if (i == null || !mounted) {
      return null;
    }
    final images = context.reader.images;
    if (images == null || i < 0 || i >= images.length) {
      return null;
    }
    var imageKey = images[i];
    Uint8List? data;
    if (imageKey.startsWith("file://")) {
      try {
        data = await File(imageKey.substring(7)).readAsBytes();
      } catch (e) {
        Log.warning("Reader", "Failed to read local image for selection $imageKey: $e");
      }
    } else {
      // 尝试从缓存获取
      try {
        var cache = await CacheManager().findCache(
          "$imageKey@${context.reader.type.sourceKey}@${context.reader.cid}@${context.reader.eid}",
        );
        if (cache != null) {
          data = await cache.readAsBytes();
        }
      } catch (e) {
        Log.warning("Reader", "Failed to read cached image for selection $imageKey: $e");
      }
    }
    if (data == null) {
      return null;
    }
    return (i, data);
  }
}
