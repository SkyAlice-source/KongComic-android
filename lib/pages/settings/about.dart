part of 'settings_page.dart';

class AboutSettings extends StatefulWidget {
  const AboutSettings({super.key});

  @override
  State<AboutSettings> createState() => _AboutSettingsState();
}

class _AboutSettingsState extends State<AboutSettings> {
  bool isCheckingUpdate = false;

  /// Opens the GitHub repository page in an external browser.
  Future<void> _openGitHubRepo() async {
    const url = "https://github.com/SkyAlice-source/KongComic-android";
    if (!await launchUrlString(url, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        App.rootContext.showMessage(message: "Unable to open browser".tl);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SmoothCustomScrollView(
      slivers: [
        SliverAppbar(title: Text("About".tl)),
        SizedBox(
          height: 120,
          width: double.infinity,
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(kcRadius22),
                boxShadow: kcClashCardShadow(context),
                border: Border.all(
                  color: kcTonalBorder(context),
                  width: kcHairline,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(kcRadius22),
                child: const Image(
                  image: AssetImage("assets/app_icon.png"),
                  width: 96,
                  height: 96,
                  filterQuality: FilterQuality.medium,
                ),
              ),
            ),
          ),
        ).paddingTop(16).toSliver(),
        Column(
          children: [
            SizedBox(height: 8),
            Text(App.appVersion, style: TextStyle(fontSize: kcSubtitle)),
            Text("KongComic is a free and open-source comic reader.".tl),
            SizedBox(height: 4),
          ],
        ).toSliver(),
        _KcSettingTile(
          title: Text("Source Code".tl),
          trailing: KcIcon(Symbols.open_in_new_rounded, size: 18, color: Theme.of(
              context,
            ).colorScheme.onSurfaceVariant.withValues(alpha: 0.55)),
          onTap: _openGitHubRepo,
        ).toSliver(),
        _KcSettingTile(
          title: Text("Check for Updates".tl),
          subtitle: "Download directly from GitHub".tl,
          trailing: Button.filled(
            isLoading: isCheckingUpdate,
            child: Text("Check".tl),
            onPressed: () {
              setState(() => isCheckingUpdate = true);
              checkUpdateUi(true, false).then((_) {
                if (mounted) setState(() => isCheckingUpdate = false);
              });
            },
          ).fixHeight(32),
        ).toSliver(),
        _SwitchSetting(
          title: "Check for updates on startup".tl,
          settingKey: "checkUpdateOnStart",
        ).toSliver(),
        _MirrorSetting(onChanged: () => setState(() {})).toSliver(),
        if (UpdateMirrorPreference.mode == 'custom')
          _KcSettingTile(
            title: Text("Mirror template".tl),
            subtitle: UpdateMirrorPreference.template.isNotEmpty
                ? UpdateMirrorPreference.template
                : kDefaultMirrorTemplate,
            subtitleMaxLines: 1,
            trailing: KcIcon(Symbols.edit_rounded, size: 18, color: Theme.of(
                context,
              ).colorScheme.onSurfaceVariant.withValues(alpha: 0.55)),
            onTap: () async {
              await showInputDialog(
                context: context,
                title: "Mirror template".tl,
                hintText: kDefaultMirrorTemplate,
                initialValue: UpdateMirrorPreference.template,
                onConfirm: (value) {
                  final v = value.trim();
                  if (!v.contains('{url}')) {
                    return "The template must contain {url}".tl;
                  }
                  final uri = Uri.tryParse(v.replaceFirst('{url}', ''));
                  if (uri == null || uri.host.isEmpty) {
                    return "Invalid url".tl;
                  }
                  UpdateMirrorPreference.template = v;
                  setState(() {});
                  return null;
                },
              );
            },
          ).toSliver(),
        const _MirrorTestTile().toSliver(),
      ],
    );
  }
}

/// Which CDN/route the APK is downloaded through.
///
/// GitHub release downloads are frequently throttled or blocked outright
/// (mainland China being the common case), so the pipeline can also pull the
/// same file through a mirror. Every route is verified against the SHA-256 that
/// CI publishes with the release, so a mirror can fail an update but can never
/// silently substitute a different APK.
class _MirrorSetting extends StatefulWidget {
  /// Called after the mode changes. The parent owns the "Mirror template" row,
  /// whose visibility depends on the mode, so it has to rebuild too — otherwise
  /// picking Custom leaves the row hidden until you leave and re-enter.
  const _MirrorSetting({this.onChanged});

  final VoidCallback? onChanged;

  @override
  State<_MirrorSetting> createState() => _MirrorSettingState();
}

class _MirrorSettingState extends State<_MirrorSetting> {
  Map<String, String> get _options => {
    'auto': 'Auto (recommended)',
    'direct': 'GitHub (direct)',
    for (final m in UpdateMirrors.all)
      if (m.id != 'direct') m.id: m.name,
    'custom': 'Custom',
  };

  @override
  Widget build(BuildContext context) {
    final mode = UpdateMirrorPreference.mode;
    return _KcSettingTile(
      title: Row(
        children: [
          Flexible(
            child: Text("Download mirror".tl, overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(width: 4),
          _KcHelpButton(
            "Updates are normally downloaded straight from GitHub. When that connection is blocked or very slow, KongComic can fetch the same file through a mirror instead. Every download is verified against the SHA-256 published with the release, so a mirror cannot tamper with your update — it can only succeed or fail."
                .tl,
          ),
        ],
      ),
      value: _options[mode]?.tl ?? mode,
      trailing: const _KcChevron(down: true),
      onTap: () {
        // 与 SelectSetting._showMenu 一致：锚定在行右端，菜单从「值的下方」
        // 右对齐展开，而不是像旧实现那样传整行 rect 导致菜单从屏幕左边弹出。
        final renderBox = context.findRenderObject() as RenderBox;
        final offset = renderBox.localToGlobal(Offset.zero);
        final rect = offset & renderBox.size;
        final accentText = kcBrandAdaptive(context);
        final anchor = Rect.fromLTWH(
          rect.right - 1,
          rect.bottom + 6,
          1,
          rect.height,
        );
        showMenu(
          context: context,
          elevation: 3,
          color: context.colorScheme.surfaceContainer,
          position: RelativeRect.fromRect(
            anchor,
            Offset.zero & MediaQuery.of(context).size,
          ),
          constraints: const BoxConstraints(minWidth: 200, maxWidth: 280),
          items: _options.keys.map((key) {
            final selected = key == mode;
            return PopupMenuItem<String>(
              value: key,
              height: App.isMobile ? 44 : 38,
              padding: const EdgeInsets.symmetric(horizontal: kcSpaceMd),
              child: Row(
                children: [
                  // 选中项前放一枚主色对勾，菜单里也能一眼看出当前值。
                  SizedBox(
                    width: 24,
                    child: selected
                        ? KcIcon(Symbols.check_rounded, size: 18, color: accentText)
                        : null,
                  ),
                  Expanded(
                    child: Text(
                      _options[key]!.tl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: selected
                          ? TextStyle(
                              color: accentText,
                              fontWeight: FontWeight.w600,
                            )
                          : null,
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
        ).then((value) {
          // 弹窗等待用户选择期间页面可能已被关闭。
          if (!mounted) return;
          if (value != null) {
            UpdateMirrorPreference.mode = value;
            setState(() {});
            widget.onChanged?.call();
          }
        });
      },
    );
  }
}

/// Probes every configured route and reports which ones actually work on this
/// network. Useful right after the "download failed" symptom appears: it says
/// whether GitHub itself is the problem and which mirror takes over.
class _MirrorTestTile extends StatefulWidget {
  const _MirrorTestTile();

  @override
  State<_MirrorTestTile> createState() => _MirrorTestTileState();
}

class _MirrorTestTileState extends State<_MirrorTestTile> {
  bool _running = false;

  Future<void> _run() async {
    if (_running) return;
    setState(() => _running = true);
    String? assetUrl;
    try {
      assetUrl = await AppUpdate.latestAssetUrl();
    } catch (e) {
      AppUpdate.safeLog(e);
    }
    if (!mounted) return;
    if (assetUrl == null) {
      setState(() => _running = false);
      context.showMessage(message: "Network error".tl);
      return;
    }
    final results = await probeAllMirrors(assetUrl);
    if (!mounted) return;
    setState(() => _running = false);
    showDialog(
      context: context,
      builder: (context) {
        return ContentDialog(
          title: "Download sources".tl,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: results.map((r) {
              final color = r.ok
                  ? kcBrandAdaptive(context)
                  : Theme.of(context).colorScheme.error;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: kcSpace6),
                child: Row(
                  children: [
                    Expanded(child: Text(r.mirror.name)),
                    Text(
                      r.ok
                          ? "${r.latency.inMilliseconds} ms"
                          : "Unavailable".tl,
                      style: TextStyle(color: color),
                    ),
                  ],
                ),
              );
            }).toList(),
          ).paddingHorizontal(16),
          actions: [
            Button.filled(onPressed: context.pop, child: Text("OK".tl)),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return _KcSettingTile(
      title: Text("Test download sources".tl),
      subtitle: "Check which mirror works on this network".tl,
      trailing: Button.normal(
        isLoading: _running,
        onPressed: _run,
        child: Text("Test".tl),
      ).fixHeight(32),
      onTap: _run,
    );
  }
}

Future<bool> checkUpdate() async {
  // Startup check against the GitHub Releases API.
  // Returns true iff a newer version is available.
  try {
    final info = await AppUpdate.check();
    return info != null;
  } catch (_) {
    return false;
  }
}

Future<void> checkUpdateUi([
  bool showMessageIfNoUpdate = true,
  bool delay = false,
]) async {
  // Check against GitHub only.
  AppUpdateInfo? value;
  try {
    value = await AppUpdate.check();
  } catch (_) {
    // GitHub unreachable
    if (delay) {
      await Future.delayed(const Duration(seconds: 2));
    }
    if (showMessageIfNoUpdate) {
      _showNetworkErrorDialog();
    }
    return;
  }

  if (delay) {
    await Future.delayed(const Duration(seconds: 2));
  }

  if (value != null) {
    // Found an update
    await _showUpdateDialog(value);
  } else if (showMessageIfNoUpdate) {
    if (App.rootContext.mounted) {
      App.rootContext.showMessage(message: "No new version available".tl);
    }
  }
}

/// Build a Markdown stylesheet that follows the current app theme.
MarkdownStyleSheet _mdStyleSheet(BuildContext context) {
  final theme = Theme.of(context);
  final base = theme.textTheme.bodyMedium!;
  return MarkdownStyleSheet(
    p: base,
    listBullet: base,
    a: base.copyWith(
      color: kcBrandAdaptive(context),
      decoration: TextDecoration.underline,
    ),
    code: base.copyWith(
      fontFamily: "monospace",
      backgroundColor: theme.colorScheme.surfaceContainerHighest,
    ),
    h1: theme.textTheme.titleLarge,
    h2: theme.textTheme.titleMedium,
    h3: theme.textTheme.titleSmall,
    blockSpacing: 8,
  );
}

/// Show a simple "new version available" prompt with the GitHub download.
Future<void> _showUpdateDialog(AppUpdateInfo info) async {
  if (!App.rootContext.mounted) return;
  final abi = await App.getDeviceAbi();
  final downloadUrl = info.pickUrlForCurrentDevice(abi);
  if (downloadUrl == null) {
    if (!App.rootContext.mounted) return;
    App.rootContext.showMessage(
      message: "No download available for this device".tl,
    );
    return;
  }
  if (!App.rootContext.mounted) return;

  final choice = await showDialog<String>(
    context: App.rootContext,
    barrierDismissible: true,
    builder: (ctx) {
      return ContentDialog(
        title: "New version available".tl,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          // See the note on `_buildProgressSection`: ContentDialog measures its
          // content with IntrinsicWidth, so `stretch` here would resolve to the
          // intrinsic width of the markdown block and overflow the dialog.
          // Each child declares its own width instead.
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "Version @v".tlParams({"v": info.latestVersion}),
            ).paddingHorizontal(16).fixWidth(double.infinity),
            if (info.releaseNotes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(kcSpaceLg, kcSpaceSm, kcSpaceLg, kcSpaceSm),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 180),
                  child: SingleChildScrollView(
                    child: MarkdownBody(
                      data: info.releaseNotes,
                      styleSheet: _mdStyleSheet(ctx),
                    ),
                  ),
                ),
              ).fixWidth(double.infinity),
            const SizedBox(height: 8),
          ],
        ),
        actions: [
          Button.text(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text("Cancel".tl),
          ),
          Button.outlined(
            onPressed: () => Navigator.of(ctx).pop("github"),
            child: Text("View on GitHub".tl),
          ),
          const SizedBox(width: 8),
          Button.filled(
            onPressed: () => Navigator.of(ctx).pop("update"),
            child: Text("Update now".tl),
          ),
        ],
      );
    },
  );

  if (choice == null || !App.rootContext.mounted) return;

  if (choice == "update") {
    await _startBackgroundUpdateDownload(info, abi: abi);
  } else if (choice == "github") {
    try {
      await AppUpdate.openReleasePageInBrowser();
    } catch (_) {
      if (App.rootContext.mounted) {
        App.rootContext.showMessage(message: "Unable to open browser".tl);
      }
    }
  }
}

/// Download the update APK in the background and report progress through
/// the system notification shade so the screen stays free.
Future<void> _startBackgroundUpdateDownload(
  AppUpdateInfo info, {
  String? abi,
}) async {
  if (!App.isAndroid) {
    // Fallback to the browser on non-Android platforms.
    await AppUpdate.openReleasePageInBrowser();
    return;
  }
  // 已经在下载：不要另起一条下载管线。
  // 之前的实现会无条件再跑一次 downloadAndInstall，两条流程抢同一个临时
  // 文件、瓜分带宽，通知栏也会叠出多条进度——用户看到的就是「越点越慢、
  // 还停不下来」。这里改为提示并提供取消。
  if (AppUpdate.isDownloading) {
    if (!App.rootContext.mounted) return;
    final stop = await showDialog<bool>(
      context: App.rootContext,
      builder: (ctx) => ContentDialog(
        title: "Download in progress".tl,
        content: Text(
          "An update is already downloading in the background. Cancel it?".tl,
        ).paddingHorizontal(16),
        actions: [
          Button.text(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text("Keep downloading".tl),
          ),
          Button.filled(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text("Cancel download".tl),
          ),
        ],
      ),
    );
    if (stop == true) {
      await AppUpdate.cancelActiveDownload();
      await AppNotifications.cancelAppUpdate();
      // Say it out loud: the notification only disappearing looked like the
      // cancel had failed, which made people tap "cancel" over and over.
      if (App.rootContext.mounted) {
        App.rootContext.showMessage(message: "Download canceled".tl);
      }
    }
    return;
  }
  await AppNotifications.requestPermission();
  if (!await AppNotifications.isAllowed) {
    // Nothing would be visible without the notification permission, and the
    // download is a 40 MB GitHub asset the user is waiting on. Fall back to an
    // in-app dialog: same pipeline, but progress and the stage-aware actions
    // ("Retry" / "Install manually" / "Open in browser") live on screen.
    if (!App.rootContext.mounted) return;
    await showDialog(
      context: App.rootContext,
      barrierDismissible: false,
      builder: (ctx) => _UpdateDownloadDialog(info: info, abi: abi),
    );
    return;
  }
  if (App.rootContext.mounted) {
    App.rootContext.showMessage(
      message: "Downloading update in the background".tl,
    );
  }
  unawaited(_backgroundUpdateDownload(info, abi: abi));
}

Future<void> _backgroundUpdateDownload(
  AppUpdateInfo info, {
  String? abi,
}) async {
  try {
    await AppNotifications.showAppUpdateCheck();
    await AppUpdate.downloadAndInstall(
      info,
      abi: abi,
      onProgress: (progress, speed) {
        final max = 100;
        final current = (progress * max).round();
        AppNotifications.showAppUpdateDownload(
          progress: current,
          maxProgress: max,
          bytesPerSecond: speed,
        );
      },
    );
    await AppNotifications.showAppUpdateComplete(version: info.latestVersion);
  } catch (e, s) {
    AppUpdate.safeLog(e, s);
    // 用户主动取消不是失败：收掉进度通知即可，不要弹「更新失败」，
    // 否则用户点了取消反而被告知下载出错。
    if (AppUpdate.isCancellation(e)) {
      await AppNotifications.cancelAppUpdate();
      return;
    }
    // Report which stage actually failed. For an install failure the APK is
    // already downloaded, so tapping the notification retries *installing* it
    // rather than starting another download.
    final stage = updateFailureStage(e);
    await AppNotifications.showAppUpdateComplete(
      error: updateFailureMessage(e),
      version: stage == UpdateFailureStage.install ? info.latestVersion : null,
    );
  }
}

Future<void> _showNetworkErrorDialog() async {
  if (!App.rootContext.mounted) return;
  showDialog(
    context: App.rootContext,
    builder: (context) {
      return ContentDialog(
        title: "Network error".tl,
        content: Text(
          "Unable to reach the update server. Open the release page in your browser to update manually?"
              .tl,
        ).paddingHorizontal(16),
        actions: [
          Button.text(
            onPressed: () => Navigator.of(context).pop(),
            child: Text("Cancel".tl),
          ),
          Button.filled(
            onPressed: () {
              Navigator.of(context).pop();
              AppUpdate.openReleasePageInBrowser().catchError((e) {
                if (App.rootContext.mounted) {
                  App.rootContext.showMessage(
                    message: "Unable to open browser".tl,
                  );
                }
              });
            },
            child: Text("Open in browser".tl),
          ),
        ],
      );
    },
  );
}

class _UpdateDownloadDialog extends StatefulWidget {
  final AppUpdateInfo info;
  final String? abi;

  const _UpdateDownloadDialog({required this.info, required this.abi});

  @override
  State<_UpdateDownloadDialog> createState() => _UpdateDownloadDialogState();
}

class _UpdateDownloadDialogState extends State<_UpdateDownloadDialog> {
  double _progress = 0;
  int _bytesPerSecond = 0;
  String? _error;
  UpdateFailureStage _failureStage = UpdateFailureStage.download;
  bool _starting = true;
  bool _installing = false;
  bool _exportingApk = false;
  bool _switching = false;

  /// Route currently in use. Shown as "Source: …" and used to work out which
  /// mirror the "switch source" button should hand the download to next.
  UpdateMirror? _currentMirror;

  /// Route the user explicitly chose for the current attempt, or null for the
  /// automatic rotation.
  UpdateMirror? _pinnedMirror;

  /// Handle of the current attempt. Replaced on every (re)start so callbacks
  /// belonging to an abandoned attempt cannot write into the UI.
  FileDownloaderHandle? _handle;

  /// The attempt in flight, awaited before a new one starts.
  Future<void>? _run;

  @override
  void dispose() {
    _handle?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _startDownload();
  }

  Future<void> _startDownload({UpdateMirror? mirror}) async {
    if (mirror != null) _pinnedMirror = mirror;
    final handle = FileDownloaderHandle();
    _handle = handle;
    setState(() {
      _starting = true;
      _error = null;
      _failureStage = UpdateFailureStage.download;
      if (mirror != null) {
        // A new route is a new measurement: keeping the old percentage would
        // display progress that no longer belongs to this download.
        _progress = 0;
        _bytesPerSecond = 0;
        _currentMirror = null;
      }
    });
    final run = AppUpdate.downloadAndInstall(
      widget.info,
      abi: widget.abi,
      mirror: _pinnedMirror,
      onProgress: (p, speed) {
        if (!mounted || !identical(_handle, handle)) return;
        setState(() {
          // 镜像下载可能把 totalBytes 报小，使 p 略大于 1；收敛到 [0,1] 防断言。
          _progress = p.clamp(0.0, 1.0);
          _bytesPerSecond = speed;
        });
      },
      onMirrorChanged: (mirror) {
        if (!mounted || !identical(_handle, handle)) return;
        setState(() => _currentMirror = mirror);
      },
      handle: handle,
    );
    _run = run;
    try {
      await run;
      if (!mounted || !identical(_handle, handle)) return;
      setState(() {
        _installing = true;
      });
    } catch (e, s) {
      AppUpdate.safeLog(e, s);
      if (!mounted || !identical(_handle, handle)) return;
      // Cancellation is not an error: the user closed the dialog (or switched
      // source) and the handle was already canceled. Do not mutate state.
      if (handle.isCanceled) return;
      setState(() {
        _failureStage = updateFailureStage(e);
        _error = updateFailureMessage(e);
        _starting = false;
        // A route that just failed must not pin the retry as well: switching
        // was the escape from a bad mirror, and pinning a second one would trap
        // the user there. Install failures keep the pin — the bytes are fine.
        if (_failureStage != UpdateFailureStage.install) _pinnedMirror = null;
      });
    }
  }

  /// Hand the download to the next mirror.
  ///
  /// A throttled GitHub connection is the usual reason an update crawls, and
  /// "auto" only moves on when a route delivers *nothing*. This is the manual
  /// escape: cancel the current route, then restart pinned to the next one.
  /// Bytes already on disk survive whenever the next mirror serves the same
  /// file over Range (see [canResumeAcrossMirror]).
  Future<void> _switchMirror() async {
    if (_switching || _installing) return;
    final next = _nextMirror();
    if (next == null) return;
    setState(() => _switching = true);
    _handle?.cancel();
    final run = _run;
    if (run != null) {
      try {
        await run;
      } catch (_) {
        // The abandoned attempt always fails; that is the point.
      }
    }
    if (!mounted) return;
    setState(() => _switching = false);
    await _startDownload(mirror: next);
  }

  UpdateMirror? _nextMirror() {
    final rotation = UpdateMirrorPreference.rotation();
    // A pinned route collapses the rotation to a single entry; cycling then has
    // to fall back to the built-in list or "switch" would do nothing.
    final list = rotation.length > 1 ? rotation : UpdateMirrors.all;
    if (list.isEmpty) return null;
    final currentId = _currentMirror?.id ?? _pinnedMirror?.id;
    final index = list.indexWhere((m) => m.id == currentId);
    return list[(index + 1) % list.length];
  }


  /// Manual recovery for the install stage: publish the already-downloaded APK
  /// to the public Download folder and let the system installer handle it.
  Future<void> _installManually() async {
    setState(() => _exportingApk = true);
    String? error;
    try {
      error = await AppUpdate.installFromDownloads(widget.info.latestVersion);
    } on UpdateVerifyException {
      // The local copy went bad between downloads; fall back to redownloading.
      if (mounted) {
        setState(() => _exportingApk = false);
        _startDownload();
      }
      return;
    } catch (e, s) {
      AppUpdate.safeLog(e, s);
      error ??= e.toString();
    }
    if (!mounted) return;
    setState(() => _exportingApk = false);
    if (error == null) {
      if (mounted) {
        App.rootContext.showMessage(message: "Opened the system installer".tl);
      }
      return;
    }
    App.rootContext.showMessage(
      message: "Failed to open the system installer".tl,
    );
  }

  void _cancel() {
    _handle?.cancel();
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  void _openInBrowser() {
    AppUpdate.openReleasePageInBrowser().catchError((e) {
      if (mounted) {
        App.rootContext.showMessage(message: "Unable to open browser".tl);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ContentDialog(
      title: "New version available".tl,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        // Same reason as the dialog above: `stretch` + IntrinsicWidth pushes
        // content past the dialog bounds.
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Version @v".tlParams({"v": widget.info.latestVersion}),
          ).paddingHorizontal(16).fixWidth(double.infinity),
          if (widget.info.releaseNotes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(kcSpaceLg, kcSpaceSm, kcSpaceLg, kcSpaceSm),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 180),
                child: SingleChildScrollView(
                  child: MarkdownBody(
                    data: widget.info.releaseNotes,
                    styleSheet: _mdStyleSheet(context),
                  ),
                ),
              ),
            ).fixWidth(double.infinity),
          Padding(
            padding: const EdgeInsets.fromLTRB(kcSpaceLg, kcSpaceSm, kcSpaceLg, 0),
            child: _buildProgressSection(colorScheme),
          ),
        ],
      ),
      actions: [
        if (!_installing)
          Button.text(onPressed: _cancel, child: Text("Cancel".tl)),
        // Only while a download is actually running: once it failed, "Retry"
        // is the way out, and offering both invites double taps.
        if (!_installing && _error == null)
          Button.text(
            onPressed: _switchMirror,
            isLoading: _switching,
            child: Text("Switch source".tl),
          ),
        // The APK is already on disk for the install stage, so retrying the
        // download would just redownload the same file. Offer the paths that
        // can actually get it installed.
        if (_error != null && _failureStage == UpdateFailureStage.install)
          Button.text(
            onPressed: () {
              if (_exportingApk) return;
              _installManually();
            },
            child: _exportingApk
                ? const KcInlineSpinner(size: 16)
                : Text("Install manually".tl),
          ),
        if (_error != null && _failureStage != UpdateFailureStage.install)
          Button.text(
            onPressed: () {
              _startDownload();
            },
            child: Text("Retry".tl),
          ),
        if (_error != null)
          Button.outlined(
            onPressed: _openInBrowser,
            child: Text("Open in browser".tl),
          ),
        if (_installing)
          Button.filled(
            onPressed: () => Navigator.of(context).pop(),
            child: Text("OK".tl),
          ),
      ],
    );
  }

  Widget _buildProgressSection(ColorScheme colorScheme) {
    if (_error != null) {
      return Text(_error!, style: TextStyle(color: colorScheme.error));
    }
    if (_installing) {
      return Row(
        children: [
          const KcInlineSpinner(size: 16),
          const SizedBox(width: 12),
          Expanded(child: Text("Installing, follow the system prompt".tl)),
        ],
      );
    }
    if (_starting && _progress == 0) {
      return Row(
        children: [
          const KcInlineSpinner(size: 16),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _currentMirror == null
                  ? "Connecting...".tl
                  : "Connecting to @source...".tlParams({
                      "source": _currentMirror!.name,
                    }),
            ),
          ),
        ],
      );
    }
    return Column(
      // Not `stretch`: ContentDialog wraps its content in IntrinsicWidth, so a
      // stretched child asks for the widest possible intrinsic size and gets
      // painted outside the dialog frame. Explicit widths keep it inside.
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinearProgressIndicator(
          value: _progress,
          color: kcBrandAdaptive(context),
          backgroundColor: Theme.of(context).brightness == Brightness.dark
              ? Color.alphaBlend(
                  Theme.of(
                    context,
                  ).colorScheme.onSurface.withValues(alpha: 0.08),
                  Theme.of(context).colorScheme.surface,
                )
              : Theme.of(context).colorScheme.surfaceContainerHighest,
        ),
        const SizedBox(height: 6),
        Text(
          "${(_progress * 100).toStringAsFixed(1)}%  ${_formatSpeed(_bytesPerSecond)}",
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (_currentMirror != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              "Source: @source".tlParams({"source": _currentMirror!.name}),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        // Speed is the only number that tells the user whether waiting is
        // worthwhile. Below the pipeline's own threshold, point at the escape
        // hatch instead of letting them stare at a 5 KB/s crawl.
        if (_bytesPerSecond > 0 &&
            _bytesPerSecond < AppUpdate.kSlowRouteBytesPerSecond)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              "Slow download. Try another source.".tl,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: kcAccentColor(context)),
            ),
          ),
      ],
    ).fixWidth(double.infinity);
  }

  String _formatSpeed(int bytesPerSecond) {
    if (bytesPerSecond <= 0) return "";
    if (bytesPerSecond < 1024) return "$bytesPerSecond B/s";
    if (bytesPerSecond < 1024 * 1024) {
      return "${(bytesPerSecond / 1024).toStringAsFixed(1)} KB/s";
    }
    return "${(bytesPerSecond / 1024 / 1024).toStringAsFixed(1)} MB/s";
  }
}
