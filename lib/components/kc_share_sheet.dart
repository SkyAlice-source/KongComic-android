import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/utils/io.dart';
import 'package:kong_comic/utils/translations.dart';

/// 统一 24dp 圆角底部分享面板：
/// - 顶部柔和作品信息卡（同时作为导出分享图的源卡片）
/// - 中间 3 联均分轻底功能块：复制标题 · 复制 ID（或复制链接）· 生成分享图
/// - 底部满宽实心主色胶囊：系统分享
Future<void> showKcShareSheet(
  BuildContext context, {
  required String title,
  String? comicId,
  String? author,
  String? sourceName,
  List<String>? tags,
  String? description,
  String? url,
  String? progressLabel,
  String? initialNote,
  ImageProvider? coverProvider,
  bool darkFrosted = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black54,
    isScrollControlled: true,
    builder: (ctx) => _KcShareSheetContent(
      title: title,
      comicId: comicId,
      author: author,
      sourceName: sourceName,
      tags: tags,
      description: description,
      url: url,
      progressLabel: progressLabel,
      initialNote: initialNote,
      coverProvider: coverProvider,
      darkFrosted: darkFrosted,
    ),
  );
}

class _KcShareSheetContent extends StatefulWidget {
  const _KcShareSheetContent({
    required this.title,
    this.comicId,
    this.author,
    this.sourceName,
    this.tags,
    this.description,
    this.url,
    this.progressLabel,
    this.initialNote,
    this.coverProvider,
    required this.darkFrosted,
  });

  final String title;
  final String? comicId;
  final String? author;
  final String? sourceName;
  final List<String>? tags;
  final String? description;
  final String? url;
  final String? progressLabel;
  final String? initialNote;
  final ImageProvider? coverProvider;
  final bool darkFrosted;

  @override
  State<_KcShareSheetContent> createState() => _KcShareSheetContentState();
}

class _KcShareSheetContentState extends State<_KcShareSheetContent> {
  final GlobalKey _cardKey = GlobalKey();
  bool _generatingCard = false;
  late bool _includeProgress;
  late String _note;

  @override
  void initState() {
    super.initState();
    _includeProgress =
        widget.progressLabel != null && widget.progressLabel!.trim().isNotEmpty;
    _note = widget.initialNote?.trim() ?? '';
  }

  Future<void> _editNote() async {
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => _NoteEditorDialog(initialNote: _note),
    );
    if (result != null && mounted) {
      setState(() => _note = result);
    }
  }

  Future<void> _copyText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    Navigator.of(context).pop();
    App.rootContext.showMessage(message: "Copied".tl);
  }

  Future<void> _systemShare() async {
    Navigator.of(context).pop();
    var text = widget.title;
    if (widget.url != null && widget.url!.isNotEmpty) {
      text += '\n${widget.url}';
    }
    await Share.shareText(text);
  }

  Future<void> _generateAndShareCard() async {
    if (_generatingCard) return;
    setState(() => _generatingCard = true);
    try {
      final cs = Theme.of(context).colorScheme;
      final dark = widget.darkFrosted || cs.brightness == Brightness.dark;
      final canvasBg = widget.darkFrosted
          ? kcReaderHudBg
          : (dark ? cs.surface : cs.surfaceContainerLowest);
      await Future.delayed(const Duration(milliseconds: 60));
      final boundary =
          _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      const pixelRatio = 2.5;
      final rawImage = await boundary.toImage(pixelRatio: pixelRatio);
      final bytes = await composeOpaqueShareCard(
        rawImage,
        backgroundColor: canvasBg,
        padding: (kcSpace6 * pixelRatio).round(),
      );
      rawImage.dispose();
      if (bytes == null) return;
      if (!mounted) return;
      Navigator.of(context).pop();
      await Share.shareFile(
        data: bytes,
        filename: buildShareCardFileName(widget.title, comicId: widget.comicId),
        mime: 'image/png',
      );
    } catch (_) {
      if (mounted) {
        App.rootContext.showMessage(message: "Failed to generate share card".tl);
      }
    } finally {
      if (mounted) setState(() => _generatingCard = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = widget.darkFrosted || cs.brightness == Brightness.dark;
    final sheetBg = widget.darkFrosted
        ? kcReaderHudBg.withValues(alpha: 0.94)
        : (dark ? cs.surfaceContainerHigh : kcTonalCard(context));
    final tileBg = widget.darkFrosted
        ? Colors.white.withValues(alpha: 0.08)
        : cs.surfaceContainerLow;
    // 导出分享图使用不透明实底卡纸色：
    // 浅色用微暖纸底（surfaceContainer）托出纯白邮票齿孔；
    // 深色用沉稳暗纸底（surfaceContainerHigh），邮票边再提亮一档避免陷进暗底。
    final exportCardBg = widget.darkFrosted
        ? kcReaderHudBg
        : (kcIsAmoled()
              ? cs.surfaceContainerHigh
              : (dark ? cs.surfaceContainerHigh : cs.surfaceContainer));
    final stampPaperBg = dark
        ? Color.alphaBlend(
            Colors.white.withValues(alpha: kcIsAmoled() ? 0.14 : 0.11),
            exportCardBg,
          )
        : Colors.white;
    final fg = widget.darkFrosted ? Colors.white : cs.onSurface;
    final rawSubFg = widget.darkFrosted
        ? Colors.white.withValues(alpha: 0.78)
        : cs.onSurfaceVariant;
    // 暗色模式下略微提亮次级文字，防止在聊天列表缩略图里发灰。
    final subFg = dark && !widget.darkFrosted
        ? Color.alphaBlend(Colors.white.withValues(alpha: 0.14), rawSubFg)
        : rawSubFg;
    final hasId = widget.comicId != null && widget.comicId!.trim().isNotEmpty;
    final hasUrl = widget.url != null && widget.url!.trim().isNotEmpty;
    final hasProgress =
        widget.progressLabel != null && widget.progressLabel!.trim().isNotEmpty;
    final progressText = hasProgress ? widget.progressLabel!.trim() : null;
    final sourceLabel = widget.sourceName?.trim() ?? '';
    final authorLabel = widget.author?.trim() ?? '';
    final sealLabel = sourceLabel.isNotEmpty ? sourceLabel : "EX LIBRIS";

    Widget optionPill({
      required IconData icon,
      required String label,
      required bool active,
      required VoidCallback onTap,
    }) {
      final pillFg = active
          ? (kcIsAmoled() ? fg : kcBrandAdaptive(context))
          : subFg;
      final pillBg = active
          ? (kcIsAmoled()
                ? fg.withValues(alpha: 0.14)
                : kcBrandAdaptive(context).withValues(alpha: dark ? 0.18 : 0.10))
          : tileBg;
      return Material(
        color: pillBg,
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
                KcIcon(icon, size: 14, color: pillFg),
                const SizedBox(width: kcSpaceXs),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: kcCaption,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: pillFg,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    Widget quickTile({
      required IconData icon,
      required String label,
      required VoidCallback onTap,
      bool loading = false,
    }) {
      return Expanded(
        child: KcPressScale(
          pressedScale: 0.96,
          child: Material(
            color: tileBg,
            borderRadius: BorderRadius.circular(kcRadius16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: kcSpaceMd,
                  horizontal: kcSpaceSm,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    loading
                        ? SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: kcBrandAdaptive(context),
                            ),
                          )
                        : KcIcon(
                            icon,
                            size: 22,
                            color: fg,
                          ),
                    const SizedBox(height: kcSpaceSm),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: kcCaption,
                        fontWeight: FontWeight.w500,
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

    final sheetBody = SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          kcSpaceLg,
          kcSpaceSm,
          kcSpaceLg,
          kcSpaceLg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: fg.withValues(alpha: 0.20),
                borderRadius: BorderRadius.circular(kcPillRadius),
              ),
            ),
            const SizedBox(height: kcSpaceMd),
            // 顶部藏书邮票票根卡（方案 B1，同时作为导出分享图的源卡片）：
            // 四边齿孔邮票封面 + 漫画源圆形邮戳 + 两侧票根缺口 + 细宋体落款
            RepaintBoundary(
              key: _cardKey,
              child: ExLibrisStampTicketCard(
                title: widget.title,
                author: authorLabel,
                comicId: hasId ? widget.comicId!.trim() : null,
                tags: widget.tags ?? const [],
                progressLabel: _includeProgress ? progressText : null,
                note: _note.isNotEmpty ? _note : null,
                sealText: sealLabel,
                appName: "KongComic".tl,
                coverProvider: widget.coverProvider,
                cardBg: exportCardBg,
                stampPaperBg: stampPaperBg,
                fg: fg,
                subFg: subFg,
                accentColor: kcIsAmoled()
                    ? subFg
                    : kcBrandAdaptive(context),
                hairlineColor: widget.darkFrosted
                    ? Colors.white.withValues(alpha: 0.16)
                    : kcHairlineColor(context),
                dark: dark,
              ),
            ),
            const SizedBox(height: kcSpaceSm),
            // 可选卡片信息胶囊：是否附带当前进度 + 简短推荐语
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: kcSpaceSm,
                runSpacing: kcSpaceXs,
                children: [
                  if (progressText != null)
                    optionPill(
                      icon: _includeProgress
                          ? Symbols.check_circle_rounded
                          : Symbols.bookmark_rounded,
                      label: "${"Include progress".tl} · $progressText",
                      active: _includeProgress,
                      onTap: () =>
                          setState(() => _includeProgress = !_includeProgress),
                    ),
                  optionPill(
                    icon: _note.isNotEmpty
                        ? Symbols.edit_note_rounded
                        : Symbols.add_comment_rounded,
                    label: _note.isNotEmpty
                        ? "Edit note".tl
                        : "Add note".tl,
                    active: _note.isNotEmpty,
                    onTap: _editNote,
                  ),
                ],
              ),
            ),
            const SizedBox(height: kcSpaceMd),
            // 中间 3 联均分轻底功能块：复制标题 · 复制 ID / 链接 · 生成分享图
            Row(
              spacing: kcSpaceSm,
              children: [
                quickTile(
                  icon: Symbols.content_copy_rounded,
                  label: "Copy Title".tl,
                  onTap: () => _copyText(widget.title),
                ),
                if (hasId)
                  quickTile(
                    icon: Symbols.tag_rounded,
                    label: "Copy ID".tl,
                    onTap: () => _copyText(widget.comicId!.trim()),
                  )
                else if (hasUrl)
                  quickTile(
                    icon: Symbols.link_rounded,
                    label: "Copy link".tl,
                    onTap: () => _copyText(widget.url!.trim()),
                  ),
                quickTile(
                  icon: Symbols.photo_library_rounded,
                  label: "Share card".tl,
                  loading: _generatingCard,
                  onTap: _generateAndShareCard,
                ),
              ],
            ),
            const SizedBox(height: kcSpaceMd),
            // 最底部满宽主操作胶囊：系统分享（统一「大块主钮用墨黑 + 朱红点睛」体系）
            SizedBox(
              width: double.infinity,
              child: KcPressScale(
                pressedScale: 0.98,
                child: Material(
                  color: widget.darkFrosted ? Colors.white : cs.onSurface,
                  borderRadius: BorderRadius.circular(kcPillRadius),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _systemShare,
                    child: SizedBox(
                      height: kcMinTapTarget,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          KcIcon(
                            Symbols.share_rounded,
                            size: 18,
                            color: kcIsAmoled()
                                ? (widget.darkFrosted
                                      ? Colors.black
                                      : cs.surface)
                                : kcAccentColor(context),
                          ),
                          const SizedBox(width: kcSpaceSm),
                          Text(
                            "System share".tl,
                            style: TextStyle(
                              fontSize: kcBody,
                              fontWeight: FontWeight.w600,
                              color: widget.darkFrosted
                                  ? Colors.black
                                  : cs.surface,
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
    );

    if (widget.darkFrosted) {
      return ClipRRect(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(kcSurfaceRadius),
        ),
        child: BlurEffect(
          blurSigma: 18,
          child: Container(
            decoration: BoxDecoration(
              color: sheetBg,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(kcSurfaceRadius),
              ),
              border: Border(
                top: BorderSide(
                  color: Colors.white.withValues(alpha: 0.14),
                  width: kcHairline,
                ),
              ),
            ),
            child: sheetBody,
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(kcSurfaceRadius),
        ),
      ),
      child: sheetBody,
    );
  }
}

/// 方案 B1 · 藏书邮票票根卡：
/// - 左侧四边齿孔邮票封面（[PhysicalShape] 裁切 + 柔和纸影）
/// - 右下骑缝圆形邮戳水印（细宋体 `serif` + `w300`，避开标题区与中部虚线）
/// - 中部两侧真正镂空透明的半圆票根缺口 + 水平虚线裁切线
/// - 底部存根栏：`EX LIBRIS · NO. 编号` 与随系统语言变化的细宋体应用名落款
@visibleForTesting
class ExLibrisStampTicketCard extends StatelessWidget {
  const ExLibrisStampTicketCard({
    super.key,
    required this.title,
    required this.author,
    required this.comicId,
    required this.tags,
    this.progressLabel,
    this.note,
    required this.sealText,
    required this.appName,
    required this.coverProvider,
    required this.cardBg,
    required this.stampPaperBg,
    required this.fg,
    required this.subFg,
    required this.accentColor,
    required this.hairlineColor,
    required this.dark,
  });

  final String title;
  final String author;
  final String? comicId;
  final List<String> tags;
  final String? progressLabel;
  final String? note;
  final String sealText;
  final String appName;
  final ImageProvider? coverProvider;
  final Color cardBg;
  final Color stampPaperBg;
  final Color fg;
  final Color subFg;
  final Color accentColor;
  final Color hairlineColor;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sealColor = kcIsAmoled()
        ? fg.withValues(alpha: 0.20)
        : accentColor.withValues(alpha: dark ? 0.36 : 0.26);
    final stubMuted = subFg.withValues(alpha: dark ? 0.86 : 0.78);
    final trimmedProgress = progressLabel?.trim() ?? '';
    final trimmedNote = note?.trim() ?? '';
    final displayTags = tags
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .take(trimmedProgress.isNotEmpty ? 2 : 3)
        .toList();
    // 漫画源名已印在圆形邮戳中，底栏不再重复，改为藏书编号格式。
    final stubParts = <String>[
      'EX LIBRIS',
      if (comicId != null && comicId!.isNotEmpty) 'NO. $comicId',
    ];

    // 存根栏固定按字号缩放后的精确高度，确保镂空半圆缺口与水平虚线严丝合缝。
    final textScale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.5);
    const tearLineHeight = 16.0;
    final stubHeight = 36.0 * textScale;
    final notchBottomOffset = stubHeight + tearLineHeight / 2;
    const notchRadius = 7.5;
    final ticketClipper = _TicketCardClipper(
      radius: kcRadius16,
      notchBottomOffset: notchBottomOffset,
      notchRadius: notchRadius,
    );

    return CustomPaint(
      foregroundPainter: _TicketCardBorderPainter(
        clipper: ticketClipper,
        borderColor: hairlineColor,
      ),
      child: ClipPath(
        clipper: ticketClipper,
        clipBehavior: Clip.antiAlias,
        child: Container(
          color: cardBg,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              // 邮戳水印：收紧为 50×50 并置于上半区右下角内边距中，
              // 与中部水平虚线保持 >=12dp 垂直安全间隙，旋转后也不会擦到虚线或落款。
              Positioned(
                right: kcSpaceLg,
                bottom: notchBottomOffset + tearLineHeight / 2 + kcSpaceXs,
                child: SizedBox(
                  width: 50,
                  height: 50,
                  child: CustomPaint(
                    painter: _SourcePostmarkPainter(
                      text: sealText,
                      color: sealColor,
                    ),
                  ),
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 上半主体：邮票封面 + 衬线体标题/作者/标签
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      kcSpaceLg,
                      kcSpaceLg,
                      kcSpaceLg,
                      kcSpaceMd,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // 左侧四边齿孔邮票封面
                        PhysicalShape(
                          clipper: const _PostageStampClipper(),
                          clipBehavior: Clip.antiAlias,
                          color: stampPaperBg,
                          elevation: dark ? 4.5 : 3.5,
                          shadowColor: Colors.black.withValues(
                            alpha: dark ? 0.62 : 0.28,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(kcSpace6),
                            child: Container(
                              width: 60,
                              height: 82,
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: hairlineColor,
                                  width: kcHairline,
                                ),
                              ),
                              child: coverProvider != null
                                  ? Image(
                                      image: coverProvider!,
                                      fit: BoxFit.cover,
                                      filterQuality: FilterQuality.medium,
                                      errorBuilder: (_, __, ___) => Container(
                                        color: cs.surfaceContainerHigh,
                                        alignment: Alignment.center,
                                        child: KcIcon(
                                          Symbols.menu_book_rounded,
                                          size: 22,
                                          color: subFg,
                                        ),
                                      ),
                                    )
                                  : Container(
                                      color: cs.surfaceContainerHigh,
                                      alignment: Alignment.center,
                                      child: KcIcon(
                                        Symbols.menu_book_rounded,
                                        size: 22,
                                        color: subFg,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(width: kcSpaceLg),
                        // 右侧藏书排版：衬线体标题 + 细宋体作者 + 漫画标签
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: kcSubtitle,
                                  fontFamily: 'serif',
                                  fontWeight: FontWeight.w600,
                                  height: 1.34,
                                  letterSpacing: 0.2,
                                  color: fg,
                                ),
                              ),
                              if (author.isNotEmpty) ...[
                                const SizedBox(height: kcSpaceXs),
                                Text(
                                  author,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: kcCaption,
                                    fontFamily: 'serif',
                                    fontWeight: FontWeight.w400,
                                    letterSpacing: 0.4,
                                    color: subFg,
                                  ),
                                ),
                              ],
                              if (trimmedProgress.isNotEmpty ||
                                  displayTags.isNotEmpty) ...[
                                const SizedBox(height: kcSpaceSm),
                                Wrap(
                                  spacing: kcSpace6,
                                  runSpacing: kcSpaceXs,
                                  children: [
                                    if (trimmedProgress.isNotEmpty)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: kcSpaceSm,
                                          vertical: kcSpaceXs,
                                        ),
                                        decoration: BoxDecoration(
                                          color: kcIsAmoled()
                                              ? fg.withValues(alpha: 0.14)
                                              : accentColor.withValues(
                                                  alpha: dark ? 0.22 : 0.12,
                                                ),
                                          borderRadius: BorderRadius.circular(
                                            kcRadius6,
                                          ),
                                        ),
                                        child: Text(
                                          trimmedProgress,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: kcCaption,
                                            fontFamily: 'serif',
                                            fontWeight: FontWeight.w600,
                                            color: kcIsAmoled()
                                                ? fg
                                                : accentColor,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ...displayTags.map(
                                      (tag) => Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: kcSpaceSm,
                                          vertical: kcSpaceXs,
                                        ),
                                        decoration: BoxDecoration(
                                          color: fg.withValues(
                                            alpha: dark ? 0.11 : 0.06,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            kcRadius6,
                                          ),
                                        ),
                                        child: Text(
                                          tag,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: kcCaption,
                                            fontFamily: 'serif',
                                            fontWeight: FontWeight.w400,
                                            color: subFg,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              if (trimmedNote.isNotEmpty) ...[
                                const SizedBox(height: kcSpaceSm),
                                Text(
                                  '“$trimmedNote”',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: kcCaption,
                                    fontFamily: 'serif',
                                    fontStyle: FontStyle.italic,
                                    height: 1.35,
                                    color: subFg,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  // 中部水平虚线裁切线（左右半圆缺口已由外层 _TicketCardClipper 真正镂空）
                  SizedBox(
                    height: tearLineHeight,
                    child: CustomPaint(
                      size: const Size(double.infinity, tearLineHeight),
                      painter: _TicketTearLinePainter(
                        lineColor: hairlineColor,
                        notchRadius: notchRadius,
                      ),
                    ),
                  ),
                  // 底部存根落款栏：EX LIBRIS · NO. 编号 + 细宋体应用名
                  SizedBox(
                    height: stubHeight,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: kcSpaceLg,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              stubParts.join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: kcCaption,
                                fontFamily: 'serif',
                                fontWeight: FontWeight.w400,
                                letterSpacing: 0.6,
                                color: stubMuted,
                              ),
                            ),
                          ),
                          const SizedBox(width: kcSpaceSm),
                          Text(
                            appName,
                            style: TextStyle(
                              fontSize: kcCaption,
                              fontFamily: 'serif',
                              fontWeight: FontWeight.w400,
                              letterSpacing: 1.4,
                              color: subFg,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 票根外轮廓裁切器：圆角矩形减去左右两侧半圆缺口，实现真正的透明镂空。
class _TicketCardClipper extends CustomClipper<Path> {
  const _TicketCardClipper({
    required this.radius,
    required this.notchBottomOffset,
    required this.notchRadius,
  });

  final double radius;
  final double notchBottomOffset;
  final double notchRadius;

  @override
  Path getClip(Size size) {
    final outer = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 0, size.width, size.height),
          Radius.circular(radius),
        ),
      );
    // 卡片高度不足以同时容纳上下圆角与缺口时直接退回纯圆角矩形，
    // 否则 clamp 的下界会大于上界直接抛 ArgumentError。
    if (size.height < 2 * (radius + notchRadius)) return outer;
    final cy = (size.height - notchBottomOffset).clamp(
      radius + notchRadius,
      size.height - radius - notchRadius,
    );
    final notches = Path()
      ..addOval(Rect.fromCircle(center: Offset(0, cy), radius: notchRadius))
      ..addOval(
        Rect.fromCircle(center: Offset(size.width, cy), radius: notchRadius),
      );
    return Path.combine(PathOperation.difference, outer, notches);
  }

  @override
  bool shouldReclip(covariant _TicketCardClipper oldClipper) =>
      oldClipper.radius != radius ||
      oldClipper.notchBottomOffset != notchBottomOffset ||
      oldClipper.notchRadius != notchRadius;
}

/// 沿镂空票根轮廓绘制一整圈 1px 发丝边框（含左右半圆缺口内弧线）。
class _TicketCardBorderPainter extends CustomPainter {
  const _TicketCardBorderPainter({
    required this.clipper,
    required this.borderColor,
  });

  final _TicketCardClipper clipper;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final path = clipper.getClip(size);
    final paint = Paint()
      ..color = borderColor
      ..strokeWidth = kcHairline
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _TicketCardBorderPainter oldDelegate) =>
      oldDelegate.borderColor != borderColor ||
      oldDelegate.clipper.radius != clipper.radius ||
      oldDelegate.clipper.notchBottomOffset != clipper.notchBottomOffset ||
      oldDelegate.clipper.notchRadius != clipper.notchRadius;
}

/// 四边等距半圆齿孔邮票裁切器
class _PostageStampClipper extends CustomClipper<Path> {
  const _PostageStampClipper();

  @override
  Path getClip(Size size) {
    const holeRadius = 2.4;
    const step = 8.0;
    final rectPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height));
    final holesPath = Path();

    for (double x = step; x <= size.width - step; x += step) {
      holesPath.addOval(
        Rect.fromCircle(center: Offset(x, 0), radius: holeRadius),
      );
      holesPath.addOval(
        Rect.fromCircle(center: Offset(x, size.height), radius: holeRadius),
      );
    }
    for (double y = step; y <= size.height - step; y += step) {
      holesPath.addOval(
        Rect.fromCircle(center: Offset(0, y), radius: holeRadius),
      );
      holesPath.addOval(
        Rect.fromCircle(center: Offset(size.width, y), radius: holeRadius),
      );
    }
    return Path.combine(PathOperation.difference, rectPath, holesPath);
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

/// 票根水平虚线裁切线（左右半圆缺口已由 [_TicketCardClipper] 真正镂空）
class _TicketTearLinePainter extends CustomPainter {
  const _TicketTearLinePainter({
    required this.lineColor,
    required this.notchRadius,
  });

  final Color lineColor;
  final double notchRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;

    final dashPaint = Paint()
      ..color = lineColor
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;

    const dashWidth = 4.0;
    const dashGap = 4.0;
    double x = notchRadius + 6;
    final maxX = size.width - notchRadius - 6;
    while (x < maxX) {
      final endX = math.min(x + dashWidth, maxX);
      canvas.drawLine(Offset(x, cy), Offset(endX, cy), dashPaint);
      x += dashWidth + dashGap;
    }
  }

  @override
  bool shouldRepaint(covariant _TicketTearLinePainter oldDelegate) =>
      oldDelegate.lineColor != lineColor ||
      oldDelegate.notchRadius != notchRadius;
}

/// 推荐语编辑弹窗：自己持有 [TextEditingController] 并在 State.dispose 时释放。
///
/// 不能在 `await showDialog` 返回后立刻手动 dispose：pop 时弹窗退场动画仍在跑，
/// TextField 还挂载着，随后 removeListener 会触发
/// "A TextEditingController was used after being disposed" 断言。
class _NoteEditorDialog extends StatefulWidget {
  const _NoteEditorDialog({required this.initialNote});

  final String initialNote;

  @override
  State<_NoteEditorDialog> createState() => _NoteEditorDialogState();
}

class _NoteEditorDialogState extends State<_NoteEditorDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialNote,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ContentDialog(
      title: "Recommendation note".tl,
      headerIcon: Symbols.edit_note_rounded,
      contentPadding: ContentDialog.hPadding,
      content: Padding(
        padding: const EdgeInsets.only(top: kcSpaceSm),
        child: TextField(
          controller: _controller,
          autofocus: true,
          maxLength: 40,
          maxLines: 2,
          minLines: 1,
          decoration: InputDecoration(
            hintText: "Write a short note for the card…".tl,
          ),
        ),
      ),
      actions: [
        if (widget.initialNote.isNotEmpty)
          Button.text(
            onPressed: () => Navigator.of(context).pop(''),
            child: Text("Clear".tl),
          ),
        Button.text(
          onPressed: () => Navigator.of(context).pop(),
          child: Text("Cancel".tl),
        ),
        const SizedBox(width: kcSpaceSm),
        Button.filled(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text("OK".tl),
        ),
      ],
    );
  }
}

/// 漫画源圆形邮戳水印（双环 + 水平骑缝线 + 细宋体源名）
class _SourcePostmarkPainter extends CustomPainter {
  const _SourcePostmarkPainter({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width / 2 - 2;
    final innerR = outerR - 4.0;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-0.24);

    // 外圈虚线环
    final outerPaint = Paint()
      ..color = color
      ..strokeWidth = 1.1
      ..style = PaintingStyle.stroke;
    const segments = 24;
    const sweep = (math.pi * 2) / segments;
    for (int i = 0; i < segments; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: outerR),
        i * sweep,
        sweep * 0.58,
        false,
        outerPaint,
      );
    }

    // 内圈实线环
    final innerPaint = Paint()
      ..color = color
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(Offset.zero, innerR, innerPaint);

    // 上下水平邮戳横线
    final lineY = innerR * 0.42;
    final halfChord = math.sqrt(math.max(0, innerR * innerR - lineY * lineY));
    canvas.drawLine(
      Offset(-halfChord + 1.5, -lineY),
      Offset(halfChord - 1.5, -lineY),
      innerPaint,
    );
    canvas.drawLine(
      Offset(-halfChord + 1.5, lineY),
      Offset(halfChord - 1.5, lineY),
      innerPaint,
    );

    // 居中漫画源文字（细宋体，按内圈可用宽度自动等比缩放，避免 4 字源名被截成「…」）
    final display = text.length > 8 ? text.substring(0, 8) : text;
    final tp = TextPainter(
      text: TextSpan(
        text: display,
        style: TextStyle(
          fontSize: display.length > 5 ? 7.5 : 8.2,
          fontFamily: 'serif',
          fontWeight: FontWeight.w400,
          letterSpacing: display.length >= 4 ? 0.2 : 0.6,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();

    final maxTextWidth = innerR * 1.82;
    if (tp.width > maxTextWidth && tp.width > 0) {
      final scale = maxTextWidth / tp.width;
      canvas.save();
      canvas.scale(scale, scale);
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    } else {
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SourcePostmarkPainter oldDelegate) =>
      oldDelegate.text != text || oldDelegate.color != color;
}

/// 生成分享卡片导出文件名（以清洗后的漫画标题为主，避免固定名导致 `(1)` `(2)` 堆叠）。
@visibleForTesting
String buildShareCardFileName(String title, {String? comicId}) {
  final raw = title.trim();
  String base;
  if (raw.isNotEmpty) {
    final cleaned = safeShareFileName(raw);
    base = cleaned.length > 40 ? cleaned.substring(0, 40).trim() : cleaned;
  } else if (comicId != null && comicId.trim().isNotEmpty) {
    base = 'KongComic_${safeShareFileName(comicId.trim())}';
  } else {
    base = 'KongComic_share';
  }
  return '$base.png';
}

/// 将透明镂空票根截图合成为带不透明实底留白画框的 PNG：
/// 微信 / QQ 等聊天软件转发压缩 PNG 时会把透明像素（alpha=0）填成纯黑，
/// 导致票根四角出现黑尖角、左右半圆缺口变成黑豆子；合成实底后彻底杜绝。
@visibleForTesting
Future<Uint8List?> composeOpaqueShareCard(
  ui.Image source, {
  required Color backgroundColor,
  int padding = 15,
}) async {
  final totalW = source.width + padding * 2;
  final totalH = source.height + padding * 2;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, totalW.toDouble(), totalH.toDouble()),
    Paint()..color = backgroundColor.withValues(alpha: 1.0),
  );
  canvas.drawImage(
    source,
    Offset(padding.toDouble(), padding.toDouble()),
    Paint(),
  );
  final picture = recorder.endRecording();
  final composed = await picture.toImage(totalW, totalH);
  try {
    final byteData = await composed.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  } finally {
    composed.dispose();
    picture.dispose();
  }
}
