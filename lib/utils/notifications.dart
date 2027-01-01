import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:kong_comic/design_tokens.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/appdata.dart';
import 'package:kong_comic/foundation/local.dart';
import 'package:kong_comic/foundation/log.dart';
import 'package:kong_comic/network/download.dart';
import 'package:kong_comic/utils/app_update.dart';
import 'package:kong_comic/utils/translations.dart';
import 'package:kong_comic/pages/downloading_page.dart';
import 'package:kong_comic/pages/follow_updates_page.dart';
import 'package:kong_comic/pages/local_comics_page.dart';

const _updateChannelId = 'kongcomic_updates';
const _updateChannelNameKey = 'Updates';
const _updateChannelDescKey = 'Comic update checks and app update downloads';

// Dedicated, higher-priority channel for the user-initiated app-update
// download so its progress reliably appears in the status bar (instead of
// being collapsed like the low-importance comic-update checks).
const _appUpdateChannelId = 'kongcomic_app_update';
const _appUpdateChannelNameKey = 'App Update';
const _appUpdateChannelDescKey = 'App update downloads';

const _appUpdateNotificationId = 10001;
const _comicUpdateNotificationId = 20000;

// Dedicated channel for comic downloads. Shows an ongoing, low-priority
// progress notification with pause/resume/cancel action buttons so the user
// can control downloads from the system notification shade.
const _downloadChannelId = 'kongcomic_download';
const _downloadChannelNameKey = 'Downloads';
const _downloadChannelDescKey = 'Comic downloads';
const _downloadNotificationId = 30000;

/// 主 Isolate 接收通知栏后台动作（暂停 / 继续 / 取消 / 换线）的端口名。
///
/// Android 上 `AndroidNotificationAction` 默认 `showsUserInterface: false`，
/// 点击按钮走 `ActionBroadcastReceiver` → 后台 Isolate 的
/// `onDidReceiveBackgroundNotificationResponse`，那里拿不到主 Isolate 的
/// `LocalManager().downloadingTasks`；经进程内 `IsolateNameServer` 转发回主
/// Isolate 即可在不拉起前台界面的前提下真正执行暂停/取消。
const _notificationActionPortName = 'kongcomic_notification_action_port';

ReceivePort? _notificationActionPort;

void _handleNotificationAction(String? payload, String? actionId) {
  // 更新完成通知点击 → 重新拉起安装器（错过弹窗后无需重下）
  if (payload != null && payload.startsWith('app_update:')) {
    _retryInstall(payload.substring('app_update:'.length));
    return;
  }
  // 正在下载更新的通知：取消按钮 → 停掉更新下载流程；换线按钮 → 让管线
  // 放弃当前线路、带着已下载的字节继续下一条。
  if (payload == 'app_update_download') {
    if (actionId == 'cancel') {
      AppUpdate.cancelActiveDownload();
    } else if (actionId == 'switch') {
      AppUpdate.switchActiveDownload();
    }
    return;
  }
  // 漫画更新完成通知点击 → 跳转追更页查看更新结果
  if (payload == 'comic_update') {
    _openFollowUpdatesPage();
    return;
  }
  // Download finished: jump to the local library where the new comic landed.
  if (payload == 'download_complete') {
    _openLocalComicsPage();
    return;
  }
  if (payload != 'download') return;
  // Tapping the notification body (not an action button) jumps straight to
  // the download page so the user can see/manage active downloads.
  if (actionId == null) {
    _openDownloadPage();
    return;
  }
  final tasks = LocalManager().downloadingTasks;
  if (tasks.isEmpty) return;
  final task = tasks.first;
  switch (actionId) {
    case 'pause':
      task.pause();
    case 'resume':
      task.resume();
    case 'cancel':
      task.cancel();
  }
}

/// Handles notification taps and foreground action-button presses.
@pragma('vm:entry-point')
void _onNotificationResponse(NotificationResponse response) {
  _handleNotificationAction(response.payload, response.actionId);
}

/// Handles Android background notification actions (e.g. Pause / Resume / Cancel
/// in the notification shade without bringing the app to foreground) by
/// forwarding the action to the main UI isolate via [IsolateNameServer].
@pragma('vm:entry-point')
void _onBackgroundNotificationResponse(NotificationResponse response) {
  final port = IsolateNameServer.lookupPortByName(_notificationActionPortName);
  if (port != null) {
    port.send(<String?>[response.payload, response.actionId]);
  }
}

/// Re-open the installer for an APK that is already on disk (the update
/// completion notification stays tappable after the dialog is dismissed).
///
/// If the private-directory installer is blocked on this device, retry from
/// the public Download folder before giving up. Nothing here is actionable by
/// the user if both paths fail, so failures are swallowed rather than leaking
/// into the zone.
Future<void> _retryInstall(String version) async {
  try {
    await AppUpdate.tryInstallDownloaded(version);
  } on UpdateInstallException catch (_) {
    // The private-directory installer is blocked on this device; retry through
    // the public Download folder. Also guard this hop: the caller runs us
    // fire-and-forget, so a throw here would surface as an unhandled async
    // error with nothing actionable for the user.
    try {
      await AppUpdate.installFromDownloads(version);
    } catch (e) {
      Log.warning("AppUpdate", "Manual install failed: $e");
    }
  } catch (_) {
    // Already reported when the download ran.
  }
}

/// Navigate to the download page. Only meaningful while the app is alive
/// (foreground or background) — which is always the case while a download
/// notification is visible, since downloads don't run after the app is killed.
void _openDownloadPage() {
  try {
    final context = App.mainNavigatorKey?.currentContext;
    if (context != null) {
      context.to(() => const DownloadingPage());
    }
  } catch (_) {
    // App not in a navigable state (e.g. fully terminated). The download page
    // is still reachable from 本地 → 下载管理.
  }
}

/// Navigate to the local comics page after a download finished, so the user
/// lands on the comic they just downloaded instead of an empty queue.
void _openLocalComicsPage() {
  try {
    final context = App.mainNavigatorKey?.currentContext;
    if (context != null) {
      context.to(() => const LocalComicsPage());
    }
  } catch (_) {
    // App not in a navigable state; the page remains reachable from the 本地 tab.
  }
}

/// Navigate to the follow-updates page so the user can review the results of
/// a comic-update check triggered from the notification shade.
void _openFollowUpdatesPage() {
  try {
    final context = App.mainNavigatorKey?.currentContext;
    if (context != null) {
      context.to(() => const FollowUpdatesPage());
    }
  } catch (_) {
    // App not in a navigable state; the page remains reachable from the
    // 追更 tab.
  }
}

class AppNotifications {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static bool _initialized = false;

  static Future<void> init() async {
    if (_initialized) return;
    // Android 通知栏小图标必须用透明底纯白单色轮廓，使用彩色不透明的
    // ic_launcher 会被系统涂成纯白方块。
    const android = AndroidInitializationSettings(
      '@drawable/ic_launcher_monochrome',
    );
    const darwin = DarwinInitializationSettings();
    const settings = InitializationSettings(android: android, iOS: darwin);
    // 注册进程内转发端口，接收后台 ActionBroadcastReceiver 传回的通知栏按钮事件。
    _notificationActionPort?.close();
    _notificationActionPort = ReceivePort()
      ..listen((message) {
        if (message is List && message.length == 2) {
          _handleNotificationAction(
            message[0] as String?,
            message[1] as String?,
          );
        }
      });
    IsolateNameServer.removePortNameMapping(_notificationActionPortName);
    IsolateNameServer.registerPortWithName(
      _notificationActionPort!.sendPort,
      _notificationActionPortName,
    );
    await _plugin.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: _onNotificationResponse,
      onDidReceiveBackgroundNotificationResponse:
          _onBackgroundNotificationResponse,
    );
    await _migrateDownloadChannel();
    _initialized = true;
    // 本进程刚刚初始化，不可能有检查或下载在跑：如果通知栏里还留着上次进程被杀
    // 时遗留的 ongoing 僵尸通知，用户划不掉，只能在这里按 id 清理。
    try {
      await _plugin.cancel(id: _comicUpdateNotificationId);
      await _plugin.cancel(id: _appUpdateNotificationId);
      await _plugin.cancel(id: _downloadNotificationId);
    } catch (e) {
      Log.warning("Notification", "Failed to clear stale update: $e");
    }
  }

  /// Whether the download channel has already been rebuilt once (see
  /// [_migrateDownloadChannel]).
  static const _downloadChannelResetKey = 'downloadChannelReset';

  /// 重建下载通知渠道（**仅一次**）。
  ///
  /// v1.3.4 之前下载通知用的是 `IMPORTANCE_LOW`，Android 会把它塞进「静默通知」
  /// 折叠区，进度条和暂停/继续按钮基本看不见 —— 表现就像通知消失了。而**已存在
  /// 的通知渠道，其 importance 应用内无法修改**，改代码对老用户不生效，只能删掉
  /// 渠道让下一次 show 以新的 importance 重建。
  ///
  /// 只重建一次：每启动都删会反复抹掉用户对该渠道的自定义设置（例如自己调回去
  /// 静音），并丢掉该渠道里残留的通知。
  static Future<void> _migrateDownloadChannel() async {
    if (!App.isAndroid) return;
    if (appdata.settings[_downloadChannelResetKey] == true) return;
    try {
      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await androidPlugin?.deleteNotificationChannel(
        channelId: _downloadChannelId,
      );
      appdata.settings[_downloadChannelResetKey] = true;
      await appdata.saveData(false);
    } catch (e) {
      // 渠道不存在 / 平台未实现删除：忽略，至少不阻塞启动。下次启动再试。
      Log.warning("Notification", "Failed to reset download channel: $e");
    }
  }

  static Future<bool> requestPermission() async {
    if (!App.isAndroid) return false;
    await init();
    final androidPlugin = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    final granted = await androidPlugin?.requestNotificationsPermission();
    return granted ?? false;
  }

  /// 打开系统的通知设置页（Android 8+ 直达本 App 的通知开关）。
  ///
  /// Android 13 起通知是运行时权限：用户一旦在首次弹窗里点了「不允许」，之后再
  /// [requestPermission] 系统不会重新弹窗。App 内必须留一条能回到系统开关的路，
  /// 否则用户既收不到下载/追更通知，也无从恢复。
  ///
  /// 返回是否真的跳转成功 —— 原生侧逐级降级仍失败时（极少数定制 ROM），
  /// 界面要给提示，不能让用户以为按钮坏了。
  static Future<bool> openSettings() async {
    if (!App.isAndroid) return false;
    try {
      return await const MethodChannel(
            'kong_comic/method_channel',
          ).invokeMethod<bool>('openNotificationSettings') ??
          false;
    } catch (e) {
      Log.error(
        "Notification",
        "Failed to open notification settings: $e",
        null,
      );
      return false;
    }
  }

  static Future<bool> get isAllowed async {
    if (!App.isAndroid) return false;
    await init();
    final androidPlugin = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    final enabled = await androidPlugin?.areNotificationsEnabled();
    return enabled ?? false;
  }

  static AndroidNotificationDetails _progressDetails({
    required String title,
    required String body,
    int? progress,
    int? maxProgress,
    bool indeterminate = false,
    bool ongoing = true,
    bool autoCancel = false,
    // 毫秒；由系统在到期后自动撤销，适合「检查完成」这类一次性确认通知。
    // autoCancel 只在用户点击时生效，非 ongoing 的完成通知不点就会一直挂在
    // 通知栏（用户反馈的现象），所以「无更新」时用 timeoutAfter 让它自己消失。
    int? timeoutAfter,
    String channelId = _updateChannelId,
    String channelNameKey = _updateChannelNameKey,
    String channelDescKey = _updateChannelDescKey,
    Importance importance = Importance.low,
    Priority priority = Priority.low,
    List<AndroidNotificationAction>? actions,
  }) {
    return AndroidNotificationDetails(
      channelId,
      channelNameKey.tl,
      channelDescription: channelDescKey.tl,
      color: kcAccentStatic(),
      importance: importance,
      priority: priority,
      showProgress: progress != null && maxProgress != null && maxProgress > 0,
      maxProgress: maxProgress ?? 0,
      progress: progress ?? 0,
      indeterminate: indeterminate,
      ongoing: ongoing,
      autoCancel: autoCancel,
      timeoutAfter: timeoutAfter,
      onlyAlertOnce: true,
      channelShowBadge: false,
      // Progress notifications are refreshed every second; never play the
      // default sound or they would chime on every update.
      playSound: false,
      enableVibration: false,
      actions: actions,
    );
  }

  static Future<void> showAppUpdateCheck() async {
    await init();
    await _plugin.show(
      id: _appUpdateNotificationId,
      title: "Checking for updates".tl,
      body: "Looking for the latest version...".tl,
      notificationDetails: NotificationDetails(
        android: _progressDetails(
          title: "Checking for updates".tl,
          body: "Looking for the latest version...".tl,
          indeterminate: true,
          channelId: _appUpdateChannelId,
          channelNameKey: _appUpdateChannelNameKey,
          channelDescKey: _appUpdateChannelDescKey,
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
      ),
    );
  }

  static Future<void> showAppUpdateDownload({
    required int progress,
    required int maxProgress,
    required int bytesPerSecond,
  }) async {
    await init();
    final percent = maxProgress > 0 ? (progress * 100 ~/ maxProgress) : 0;
    final speed = _formatSpeed(bytesPerSecond);
    final body = "@percent%  @speed".tlParams({
      "percent": percent.toString(),
      "speed": speed,
    });
    await _plugin.show(
      id: _appUpdateNotificationId,
      title: "Downloading update".tl,
      body: body,
      notificationDetails: NotificationDetails(
        android: _progressDetails(
          title: "Downloading update".tl,
          body: body,
          progress: progress,
          maxProgress: maxProgress,
          channelId: _appUpdateChannelId,
          channelNameKey: _appUpdateChannelNameKey,
          channelDescKey: _appUpdateChannelDescKey,
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          // Without this the background download had no exit at all: the only
          // control was to wait for a 40 MB asset over a throttled link.
          actions: [
            AndroidNotificationAction(
              'switch',
              'Switch source'.tl,
              cancelNotification: false,
            ),
            AndroidNotificationAction('cancel', 'Cancel'.tl),
          ],
        ),
      ),
      payload: 'app_update_download',
    );
  }

  static Future<void> showAppUpdateComplete({
    String? error,
    String? version,
  }) async {
    await init();
    if (error != null) {
      await _plugin.show(
        id: _appUpdateNotificationId,
        title: "Update failed".tl,
        body: error,
        notificationDetails: NotificationDetails(
          android: _progressDetails(
            title: "Update failed".tl,
            body: error,
            ongoing: false,
            autoCancel: true,
            channelId: _appUpdateChannelId,
            channelNameKey: _appUpdateChannelNameKey,
            channelDescKey: _appUpdateChannelDescKey,
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
        ),
      );
    } else {
      await _plugin.show(
        id: _appUpdateNotificationId,
        title: "Update ready".tl,
        body: "Follow the system prompt to install.".tl,
        notificationDetails: NotificationDetails(
          android: _progressDetails(
            title: "Update ready".tl,
            body: "Follow the system prompt to install.".tl,
            ongoing: false,
            autoCancel: true,
            channelId: _appUpdateChannelId,
            channelNameKey: _appUpdateChannelNameKey,
            channelDescKey: _appUpdateChannelDescKey,
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
        ),
        payload: version != null ? 'app_update:$version' : null,
      );
    }
  }

  static Future<void> cancelAppUpdate() async {
    await _plugin.cancel(id: _appUpdateNotificationId);
  }

  /// 「检查漫画更新」通知的会话号。
  ///
  /// 定时检查、手动检查、改追更文件夹各跑一条流程，它们共用同一个通知 id。
  /// 一旦两条流程重叠，旧流程迟到的回调会无条件 `show`，把已经结束的
  /// 「Checking comic updates」重新贴回通知栏 —— 表现出来就是一条怎么都
  /// 消不掉的检查通知。会话号让旧流程的进度/完成/取消全部作废。
  static int _comicCheckSession = 0;

  static bool _comicCheckActive = false;

  /// 当前是否有检查正在进行。页面据此判断能否安全清掉完成通知。
  static bool get comicUpdateCheckActive => _comicCheckActive;

  /// ongoing 通知用户划不掉：检查流程若卡死（源站挂住）或异常退出，
  /// 这条通知就会永久驻留。这里做个兜底，超时仍未收尾就主动撤销。
  static const _comicCheckWatchdog = Duration(minutes: 20);
  static Timer? _comicCheckWatchdogTimer;

  /// 有更新时完成通知的存活时间。
  ///
  /// 以前这里是「不设时限，等用户点开或手动划掉」，结果通知栏常驻一条更新
  /// 提示（用户反馈的现象）。给足阅读时间后由系统撤销；「别错过更新」由
  /// 应用内横幅 + 追更页红点兜底。
  static const _comicUpdateCompleteTimeout = Duration(seconds: 10);

  /// 无更新时这条只是「检查已结束」的瞬时确认，更短即可。
  static const _comicUpdateIdleTimeout = Duration(seconds: 5);

  static bool _isComicCheckSession(int session) =>
      _comicCheckActive && session == _comicCheckSession;

  /// Notify the user that a comic-update check is running across folders.
  ///
  /// Returns the session id that must be passed to
  /// [showComicUpdateProgress] / [showComicUpdateComplete] /
  /// [cancelComicUpdate] for this check.
  static Future<int> showComicUpdateCheck() async {
    final session = ++_comicCheckSession;
    _comicCheckActive = true;
    _comicCheckWatchdogTimer?.cancel();
    _comicCheckWatchdogTimer = Timer(_comicCheckWatchdog, () {
      if (!_isComicCheckSession(session)) return;
      Log.warning(
        "Notification",
        "Comic update check still running after "
            "${_comicCheckWatchdog.inMinutes}min, cancelling notification",
      );
      cancelComicUpdate(session: session);
    });
    await init();
    await _plugin.show(
      id: _comicUpdateNotificationId,
      title: "Checking comic updates".tl,
      body: "Looking for new chapters...".tl,
      notificationDetails: NotificationDetails(
        android: _progressDetails(
          title: "Checking comic updates".tl,
          body: "Looking for new chapters...".tl,
          indeterminate: true,
        ),
      ),
    );
    return session;
  }

  static Future<void> showComicUpdateProgress({
    required int session,
    required int current,
    required int total,
    int updated = 0,
    int errors = 0,
  }) async {
    // 会话已收尾（完成/取消/watchdog）：迟到的进度回调不能把「检查中」
    // 通知重新贴回来。
    if (!_isComicCheckSession(session)) return;
    await init();
    final percent = total > 0 ? (current * 100 ~/ total) : 0;
    final body = "@current / @total  (@percent%)".tlParams({
      "current": current.toString(),
      "total": total.toString(),
      "percent": percent.toString(),
    });
    await _plugin.show(
      id: _comicUpdateNotificationId,
      title: "Checking comic updates".tl,
      body: body,
      notificationDetails: NotificationDetails(
        android: _progressDetails(
          title: "Checking comic updates".tl,
          body: body,
          progress: current,
          maxProgress: total,
        ),
      ),
    );
  }

  static Future<void> showComicUpdateComplete({
    required int session,
    int updated = 0,
    int errors = 0,
  }) async {
    // 旧会话的收尾不再贴通知（新会话已经接手同一个通知 id）。
    if (!_isComicCheckSession(session)) return;
    _comicCheckActive = false;
    _comicCheckWatchdogTimer?.cancel();
    _comicCheckWatchdogTimer = null;
    await init();
    String body;
    if (errors > 0) {
      body = "@updated updated, @errors errors".tlParams({
        "updated": updated.toString(),
        "errors": errors.toString(),
      });
    } else if (updated > 0) {
      body = "@c comics have new updates".tlParams({"c": updated.toString()});
    } else {
      body = "No new updates".tl;
    }
    await _plugin.show(
      id: _comicUpdateNotificationId,
      title: "Comic update check complete".tl,
      body: body,
      notificationDetails: NotificationDetails(
        android: _progressDetails(
          title: "Comic update check complete".tl,
          body: body,
          ongoing: false,
          autoCancel: true,
          // 两种结果都要能自己消失：`autoCancel` 只在用户点击时生效，
          // 不设 timeoutAfter 的通知会一直挂在通知栏。有更新时给 10 秒
          // （够读完摘要且能点开），无更新时 5 秒。
          timeoutAfter:
              (updated > 0
                      ? _comicUpdateCompleteTimeout
                      : _comicUpdateIdleTimeout)
                  .inMilliseconds,
        ),
      ),
      payload: 'comic_update',
    );
  }

  /// 撤掉检查通知。
  ///
  /// [session] 为空时无条件撤销（用于「用户已看到结果」的清理）；带上会话号
  /// 时只有当前会话才能撤销，避免旧流程把新流程刚贴出的进度通知撤掉。
  static Future<void> cancelComicUpdate({int? session}) async {
    if (session != null && !_isComicCheckSession(session)) return;
    _comicCheckActive = false;
    _comicCheckWatchdogTimer?.cancel();
    _comicCheckWatchdogTimer = null;
    await init();
    await _plugin.cancel(id: _comicUpdateNotificationId);
  }

  /// Show or update the ongoing comic-download notification.
  ///
  /// Displays the active (first) download's progress and exposes
  /// pause/resume/cancel action buttons so the user can control the download
  /// straight from the system notification shade.
  static Future<void> showDownload({
    required String title,
    required String body,
    required double progress,
    required bool isPaused,
    required bool isError,
  }) async {
    await init();
    final actions = <AndroidNotificationAction>[
      AndroidNotificationAction(
        isPaused ? 'resume' : 'pause',
        (isPaused ? 'Resume' : 'Pause').tl,
        cancelNotification: false,
      ),
      AndroidNotificationAction('cancel', 'Cancel'.tl),
    ];
    final percent = (progress * 100).round().clamp(0, 100);
    await _plugin.show(
      id: _downloadNotificationId,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _downloadChannelId,
          _downloadChannelNameKey.tl,
          channelDescription: _downloadChannelDescKey.tl,
          color: kcAccentStatic(),
          // IMPORTANCE_LOW lands in the "silent notifications" section, which
          // Android collapses — the progress bar and action buttons were
          // effectively invisible. Use default importance (no sound) instead.
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          ongoing: !isError,
          autoCancel: false,
          showProgress: true,
          maxProgress: 100,
          progress: percent,
          // Nothing downloaded yet: the task is still fetching comic info /
          // cover / image list, so there is no total to divide by and a
          // determinate bar just sits at 0% looking frozen.
          indeterminate: !isError && !isPaused && percent <= 0,
          onlyAlertOnce: true,
          channelShowBadge: false,
          playSound: false,
          enableVibration: false,
          actions: actions,
        ),
      ),
      payload: 'download',
    );
  }

  static Future<void> cancelDownload() async {
    await _plugin.cancel(id: _downloadNotificationId);
  }

  /// Tell the user the download queue has drained. Without this the ongoing
  /// progress notification simply vanishes, which reads as "the download
  /// died" rather than "it finished".
  static Future<void> showDownloadComplete() async {
    await init();
    await _plugin.show(
      id: _downloadNotificationId,
      title: "Download complete".tl,
      body: "All downloads have finished.".tl,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _downloadChannelId,
          _downloadChannelNameKey.tl,
          channelDescription: _downloadChannelDescKey.tl,
          color: kcAccentStatic(),
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          ongoing: false,
          autoCancel: true,
          showProgress: false,
          onlyAlertOnce: true,
          channelShowBadge: false,
        ),
      ),
      payload: 'download_complete',
    );
  }

  static String _formatSpeed(int bytesPerSecond) {
    if (bytesPerSecond <= 0) return "";
    if (bytesPerSecond < 1024) return "$bytesPerSecond B/s";
    if (bytesPerSecond < 1024 * 1024) {
      return "${(bytesPerSecond / 1024).toStringAsFixed(1)} KB/s";
    }
    return "${(bytesPerSecond / 1024 / 1024).toStringAsFixed(1)} MB/s";
  }
}

/// Keeps the comic-download notification in sync with [LocalManager].
///
/// Subscribes to the manager (so it learns about new/cancelled/completed
/// tasks) and to the active task (so it refreshes on every progress tick).
/// Shows an ongoing progress notification with pause/resume/cancel actions,
/// and removes it once the queue is empty.
class DownloadNotifier {
  static DownloadTask? _tracked;
  static bool _started = false;
  static bool _permissionRequested = false;

  /// Signature of the last posted notification. Used to skip redundant
  /// reposts: the active task notifies every second, and re-posting an
  /// identical notification would (a) waste a platform-channel round trip
  /// and (b) resurrect notifications the user just dismissed — notably the
  /// error one, which is not ongoing and can be swiped away.
  static String? _lastSignature;

  static void start() {
    if (_started) return;
    _started = true;
    LocalManager().addListener(_onListChanged);
    _attach(
      LocalManager().downloadingTasks.isEmpty
          ? null
          : LocalManager().downloadingTasks.first,
    );
    _update();
  }

  static void _onListChanged() {
    _attach(
      LocalManager().downloadingTasks.isEmpty
          ? null
          : LocalManager().downloadingTasks.first,
    );
    _update();
  }

  static void _attach(DownloadTask? task) {
    if (_tracked == task) return;
    _tracked?.removeListener(_update);
    _tracked = task;
    _tracked?.addListener(_update);
  }

  static void _update() {
    final tasks = LocalManager().downloadingTasks;
    if (tasks.isEmpty) {
      _lastSignature = null;
      // The queue drained: either everything finished or the user cancelled
      // the last task. Only announce the former.
      if (LocalManager().lastTaskCompleted) {
        LocalManager().lastTaskCompleted = false;
        AppNotifications.showDownloadComplete();
      } else {
        AppNotifications.cancelDownload();
      }
      return;
    }
    if (!_permissionRequested) {
      _permissionRequested = true;
      // Fire-and-forget: prompts only on first download; silently no-ops if
      // already granted or on platforms without runtime permission.
      AppNotifications.requestPermission();
    }
    final first = tasks.first;
    final signature =
        '${first.title}|${first.message}|'
        '${(first.progress * 100).round()}|${first.isPaused}|${first.isError}';
    if (signature == _lastSignature) return;
    _lastSignature = signature;
    AppNotifications.showDownload(
      title: first.title,
      body: first.message,
      progress: first.progress,
      isPaused: first.isPaused,
      isError: first.isError,
    );
  }
}
