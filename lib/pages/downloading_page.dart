import 'package:material_ui/material_ui.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/image_provider/cached_image.dart';
import 'package:kong_comic/foundation/listen_mixin.dart';
import 'package:kong_comic/foundation/local.dart';
import 'package:kong_comic/network/download.dart';
import 'package:kong_comic/utils/io.dart';
import 'package:kong_comic/utils/translations.dart';

class DownloadingPage extends StatefulWidget {
  const DownloadingPage({super.key});

  @override
  State<DownloadingPage> createState() => _DownloadingPageState();
}

class _DownloadingPageState extends State<DownloadingPage>
    with AutoListenMixin {
  DownloadTask? firstTask;
  AutoListenHandle? _firstTaskHandle;

  void _bindFirstTask(DownloadTask? current) {
    // DownloadTask 重写了 ==（按 id/comicType）：队头任务取消后重新添加
    // 同一漫画时是「新实例、相等值」，用 != 会误判未变，监听仍挂在已移出
    // 队列的旧实例上 → 新任务进度不刷新、旧监听泄漏。必须比 identical。
    if (!identical(current, firstTask)) {
      _firstTaskHandle?.cancel();
      _firstTaskHandle = null;
      firstTask = current;
      if (current != null) {
        _firstTaskHandle = listen(current, update);
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Guard against re-registering the same listener: this hook can fire
    // several times, which would make [update] run (and setState) once per
    // duplicate registration.
    _bindFirstTask(LocalManager().downloadingTasks.firstOrNull);
  }

  @override
  void initState() {
    listen(LocalManager(), update);
    super.initState();
  }

  void update() {
    _bindFirstTask(LocalManager().downloadingTasks.firstOrNull);
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final tasks = LocalManager().downloadingTasks;
    return PopUpWidgetScaffold(
      title: "Downloads".tl,
      body: tasks.isEmpty
          // 空态改用全站统一的 EmptyState（角色插画 + 标题 + 说明）：
          // 原来是一颗裸图标 + 一行字，和收藏 / 历史 / 发现页的空态不是同一套
          // 语言；而且只说「没有下载」，没告诉用户任务要从哪来。
          ? EmptyState(
              title: "No active downloads".tl,
              subtitle:
                  "Start a download from a comic's detail page and it will show up here."
                      .tl,
            )
          : ListView.builder(
              padding: EdgeInsets.only(
                bottom: MediaQuery.paddingOf(context).bottom + kcSpaceLg,
              ),
              itemCount: tasks.length + 1,
              itemBuilder: (BuildContext context, int i) {
                if (i == 0) {
                  return buildTop();
                }
                i--;
                return _DownloadTaskTile(
                  key: ValueKey(tasks[i]),
                  task: tasks[i],
                );
              },
            ),
    );
  }

  Widget buildTop() {
    int speed = 0;
    if (LocalManager().downloadingTasks.isNotEmpty) {
      speed = LocalManager().downloadingTasks.first.speed;
    }
    var first = LocalManager().downloadingTasks.firstOrNull;
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // 顶部速度 / 暂停区收成一张胶囊卡：之前是「裸行 + 一条 0.6 发丝底线」，
    // 细到几乎看不见，列表看起来仍然是一整块。现在每张卡独立成面，
    // 靠卡与卡之间的间隙 + 发丝描边分隔，比压线明显得多。
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      margin: const EdgeInsets.fromLTRB(kcSpaceLg, kcSpaceSm, kcSpaceLg, kcSpaceXs),
      padding: const EdgeInsets.fromLTRB(kcSpaceLg, kcSpaceSm, kcSpaceMd, kcSpaceSm),
      decoration: BoxDecoration(
        color: kcTonalCard(context),
        borderRadius: BorderRadius.circular(kcRadius22),
        border: isDark
            ? Border.all(color: kcTonalBorder(context), width: kcHairline)
            : null,
        boxShadow: kcClashCardShadow(context),
      ),
      child: Row(
        children: [
          if (first?.isError == true)
            // 「Error」太笼统：这里换成本地化的「下载失败」，与下方卡片的
            // 错误原因、右侧的「开始」按钮凑成一句完整的话。
            Text(
              "Download failed".tl,
              style: TextStyle(fontSize: kcSectionTitle, color: cs.error).bold,
            )
          else if (first?.isPaused == true)
            Text("Paused".tl, style: TextStyle(fontSize: kcSectionTitle).bold)
          else
            Text(
              "${bytesToReadableString(speed)}/s",
              style: TextStyle(fontSize: kcSectionTitle).bold,
            ),
          const Spacer(),
          if (first?.isPaused == true || first?.isError == true)
            Button.filled(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: kcSpaceMd),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const KcIcon(Symbols.play_arrow_rounded, size: 18),
                  const SizedBox(width: kcSpaceXs),
                  Text("Start".tl),
                ],
              ),
              onPressed: () {
                first!.resume();
              },
            )
          else if (first != null)
            Button.normal(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: kcSpaceMd),
              color: cs.surfaceContainerHigh,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const KcIcon(Symbols.pause_rounded, size: 18),
                  const SizedBox(width: kcSpaceXs),
                  Text("Pause".tl),
                ],
              ),
              onPressed: () {
                first.pause();
              },
            ),
        ],
      ),
    );
  }
}

class _DownloadTaskTile extends StatefulWidget {
  const _DownloadTaskTile({required this.task, super.key});

  final DownloadTask task;

  @override
  State<_DownloadTaskTile> createState() => _DownloadTaskTileState();
}

class _DownloadTaskTileState extends State<_DownloadTaskTile>
    with AutoListenMixin {
  late DownloadTask task;
  late AutoListenHandle _taskHandle;

  @override
  void initState() {
    task = widget.task;
    _taskHandle = listen(task, update);
    super.initState();
  }

  @override
  void didUpdateWidget(covariant _DownloadTaskTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    // DownloadTask 重写了 ==（按 id）：同 id 换实例时 ValueKey 相等、Element
    // 复用，这里会真实触发。换绑必须走 mixin 的句柄，否则新监听不进登记表，
    // dispose 时漏删 → 任务每次 notify 都对已 dispose 的 State setState。
    if (!identical(oldWidget.task, widget.task)) {
      _taskHandle.cancel();
      task = widget.task;
      _taskHandle = listen(task, update);
    }
  }

  void update() {
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      constraints: const BoxConstraints(minHeight: 136),
      margin: const EdgeInsets.symmetric(horizontal: kcSpaceLg, vertical: kcSpaceXs),
      padding: const EdgeInsets.all(kcSpaceMd),
      decoration: BoxDecoration(
        color: kcTonalCard(context),
        borderRadius: BorderRadius.circular(kcRadius22),
        border: isDark
            ? Border.all(color: kcTonalBorder(context), width: kcHairline)
            : null,
        boxShadow: kcClashCardShadow(context),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 82,
            height: 112,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(kcRadius8),
              color: context.colorScheme.surfaceContainerLow,
            ),
            clipBehavior: Clip.antiAlias,
            child: widget.task.cover == null
                ? Center(
                    child: KcIcon(Symbols.image_rounded, size: 28, color: cs.onSurfaceVariant),
                  )
                : Image(
                    image: CachedImageProvider(widget.task.cover!),
                    filterQuality: FilterQuality.medium,
                    fit: BoxFit.cover,
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 112),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.task.title,
                          style: Theme.of(context).textTheme.bodyMedium,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      MenuButton(
                        entries: [
                          MenuEntry(
                            icon: KcIcon(widget.task.isPaused
                                  ? Symbols.play_arrow_rounded
                                  : Symbols.pause_rounded, size: 18),
                            text: widget.task.isPaused ? "Resume".tl : "Pause".tl,
                            onClick: () {
                              if (widget.task.isPaused) {
                                widget.task.resume();
                              } else {
                                widget.task.pause();
                              }
                            },
                          ),
                          MenuEntry(
                            icon: KcIcon(Symbols.close_rounded, size: 18),
                            text: "Cancel".tl,
                            onClick: () {
                              widget.task.cancel();
                            },
                          ),
                          MenuEntry(
                            icon: KcIcon(Symbols.keyboard_arrow_up_rounded, size: 18),
                            text: "Move To First".tl,
                            onClick: () {
                              LocalManager().moveToFirst(widget.task);
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: kcSpaceSm),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!widget.task.isPaused || widget.task.isError)
                        Text(
                          widget.task.message,
                          style: TextStyle(
                            fontSize: kcCaption,
                            // 失败原因用语义错误色：暂停 / 进行中的那行是中性灰，
                            // 一眼扫过整列时只有出错的那张卡会「亮」起来，不必逐行读
                            // 文案才知道哪本没下完。
                            color: widget.task.isError ? cs.error : null,
                          ),
                          maxLines: 3,
                        ),
                      const SizedBox(height: 4),
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(
                          end: widget.task.progress.clamp(0.0, 1.0),
                        ),
                        duration: kcReduceMotion(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        builder: (context, val, _) => LinearProgressIndicator(
                          value: val,
                          minHeight: 5,
                          borderRadius: BorderRadius.circular(kcPillRadius),
                          color: widget.task.isError
                              ? cs.error
                              : kcBrandAdaptive(context),
                          backgroundColor: isDark
                              ? Color.alphaBlend(
                                  cs.onSurface.withValues(alpha: 0.08),
                                  cs.surface,
                                )
                              : cs.surfaceContainerHighest,
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
