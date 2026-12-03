import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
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
  final ImageProvider? coverProvider;
  final bool darkFrosted;

  @override
  State<_KcShareSheetContent> createState() => _KcShareSheetContentState();
}

class _KcShareSheetContentState extends State<_KcShareSheetContent> {
  final GlobalKey _cardKey = GlobalKey();
  bool _generatingCard = false;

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
      await Future.delayed(const Duration(milliseconds: 60));
      final boundary =
          _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 2.5);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final bytes = byteData.buffer.asUint8List();
      if (!mounted) return;
      Navigator.of(context).pop();
      await Share.shareFile(
        data: bytes,
        filename: 'KongComic_share.png',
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
    // 导出分享图使用不透明实底卡纸色（AMOLED 下退化为纯黑灰阶）
    final exportCardBg = widget.darkFrosted
        ? kcReaderHudBg
        : (kcIsAmoled()
              ? cs.surfaceContainerHigh
              : (dark ? cs.surfaceContainerHighest : cs.surfaceContainerLow));
    final stampPaperBg = widget.darkFrosted
        ? cs.surfaceContainerHighest
        : (dark ? cs.surfaceContainerHigh : Colors.white);
    final fg = widget.darkFrosted ? Colors.white : cs.onSurface;
    final subFg = widget.darkFrosted
        ? Colors.white.withValues(alpha: 0.72)
        : cs.onSurfaceVariant;
    final hasId = widget.comicId != null && widget.comicId!.trim().isNotEmpty;
    final hasUrl = widget.url != null && widget.url!.trim().isNotEmpty;
    final sourceLabel = widget.sourceName?.trim() ?? '';
    final authorLabel = widget.author?.trim() ?? '';
    final sealLabel = sourceLabel.isNotEmpty ? sourceLabel : "KongComic".tl;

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
              child: _ExLibrisStampTicketCard(
                title: widget.title,
                author: authorLabel,
                sourceName: sourceLabel,
                comicId: hasId ? widget.comicId!.trim() : null,
                tags: widget.tags ?? const [],
                sealText: sealLabel,
                appName: "KongComic".tl,
                coverProvider: widget.coverProvider,
                cardBg: exportCardBg,
                stampPaperBg: stampPaperBg,
                notchBg: sheetBg,
                fg: fg,
                subFg: subFg,
                accentColor: kcIsAmoled()
                    ? subFg
                    : kcBrandAdaptive(context),
                hairlineColor: widget.darkFrosted
                    ? Colors.white.withValues(alpha: 0.14)
                    : kcHairlineColor(context),
                dark: dark,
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
/// - 右上角漫画源圆形邮戳水印（细宋体 `serif` + `w300`）
/// - 中部两侧半圆票根缺口 + 水平虚线裁切线
/// - 底部存根栏：`EX LIBRIS` 与随系统语言变化的细宋体应用名落款
class _ExLibrisStampTicketCard extends StatelessWidget {
  const _ExLibrisStampTicketCard({
    required this.title,
    required this.author,
    required this.sourceName,
    required this.comicId,
    required this.tags,
    required this.sealText,
    required this.appName,
    required this.coverProvider,
    required this.cardBg,
    required this.stampPaperBg,
    required this.notchBg,
    required this.fg,
    required this.subFg,
    required this.accentColor,
    required this.hairlineColor,
    required this.dark,
  });

  final String title;
  final String author;
  final String sourceName;
  final String? comicId;
  final List<String> tags;
  final String sealText;
  final String appName;
  final ImageProvider? coverProvider;
  final Color cardBg;
  final Color stampPaperBg;
  final Color notchBg;
  final Color fg;
  final Color subFg;
  final Color accentColor;
  final Color hairlineColor;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sealColor = kcIsAmoled()
        ? fg.withValues(alpha: 0.18)
        : accentColor.withValues(alpha: dark ? 0.34 : 0.24);
    final stubMuted = subFg.withValues(alpha: 0.72);
    final displayTags = tags
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .take(3)
        .toList();
    final stubParts = <String>[
      'EX LIBRIS',
      if (sourceName.isNotEmpty) sourceName,
      if (comicId != null && comicId!.isNotEmpty) comicId!,
    ];

    return ClipRRect(
      borderRadius: BorderRadius.circular(kcRadius16),
      child: Container(
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(kcRadius16),
          border: Border.all(color: hairlineColor, width: kcHairline),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 上半主体：邮票封面 + 标题/作者/标签 + 右上漫画源邮戳
            Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned(
                  top: kcSpaceSm,
                  right: kcSpaceMd,
                  child: SizedBox(
                    width: 54,
                    height: 54,
                    child: CustomPaint(
                      painter: _SourcePostmarkPainter(
                        text: sealText,
                        color: sealColor,
                      ),
                    ),
                  ),
                ),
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
                        elevation: dark ? 4 : 2.5,
                        shadowColor: Colors.black.withValues(
                          alpha: dark ? 0.55 : 0.22,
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
                      // 右侧藏书排版：标题 + 细宋体作者 + 漫画标签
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
                                fontWeight: FontWeight.w700,
                                height: 1.28,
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
                                  fontWeight: FontWeight.w300,
                                  letterSpacing: 0.4,
                                  color: subFg,
                                ),
                              ),
                            ],
                            if (displayTags.isNotEmpty) ...[
                              const SizedBox(height: kcSpaceSm),
                              Wrap(
                                spacing: kcSpace6,
                                runSpacing: kcSpaceXs,
                                children: displayTags
                                    .map(
                                      (tag) => Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: kcSpaceSm,
                                          vertical: kcSpaceXs,
                                        ),
                                        decoration: BoxDecoration(
                                          color: fg.withValues(
                                            alpha: dark ? 0.08 : 0.05,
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
                                            fontWeight: FontWeight.w300,
                                            color: subFg,
                                          ),
                                        ),
                                      ),
                                    )
                                    .toList(),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            // 中部票根虚线 + 左右半圆缺口
            SizedBox(
              height: 16,
              child: CustomPaint(
                size: const Size(double.infinity, 16),
                painter: _TicketTearLinePainter(
                  notchColor: notchBg,
                  lineColor: hairlineColor,
                ),
              ),
            ),
            // 底部存根落款栏：EX LIBRIS · 漫画源 · 漫画编号（无编号不加） + 细宋体应用名
            Padding(
              padding: const EdgeInsets.fromLTRB(
                kcSpaceLg,
                kcSpaceXs,
                kcSpaceLg,
                kcSpaceMd,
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
                        fontWeight: FontWeight.w300,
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
                      fontWeight: FontWeight.w300,
                      letterSpacing: 1.4,
                      color: subFg,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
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

/// 票根两侧半圆缺口 + 水平虚线裁切线
class _TicketTearLinePainter extends CustomPainter {
  const _TicketTearLinePainter({
    required this.notchColor,
    required this.lineColor,
  });

  final Color notchColor;
  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    const notchRadius = 7.5;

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

    final notchFill = Paint()..color = notchColor;
    final notchStroke = Paint()
      ..color = lineColor
      ..strokeWidth = kcHairline
      ..style = PaintingStyle.stroke;

    final leftCenter = Offset(0, cy);
    final rightCenter = Offset(size.width, cy);
    canvas.drawCircle(leftCenter, notchRadius, notchFill);
    canvas.drawCircle(rightCenter, notchRadius, notchFill);
    canvas.drawArc(
      Rect.fromCircle(center: leftCenter, radius: notchRadius),
      -math.pi / 2,
      math.pi,
      false,
      notchStroke,
    );
    canvas.drawArc(
      Rect.fromCircle(center: rightCenter, radius: notchRadius),
      math.pi / 2,
      math.pi,
      false,
      notchStroke,
    );
  }

  @override
  bool shouldRepaint(covariant _TicketTearLinePainter oldDelegate) =>
      oldDelegate.notchColor != notchColor ||
      oldDelegate.lineColor != lineColor;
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
    final innerR = outerR - 4.5;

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

    // 居中漫画源文字（细宋体，过长自动截断）
    final display = text.length > 8 ? text.substring(0, 8) : text;
    final tp = TextPainter(
      text: TextSpan(
        text: display,
        style: TextStyle(
          fontSize: display.length > 5 ? 7.5 : 8.5,
          fontFamily: 'serif',
          fontWeight: FontWeight.w300,
          letterSpacing: 0.6,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: innerR * 1.85);

    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SourcePostmarkPainter oldDelegate) =>
      oldDelegate.text != text || oldDelegate.color != color;
}
