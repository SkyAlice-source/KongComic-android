import 'dart:io';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:kong_comic/foundation/history.dart';

import 'package:package_info_plus/package_info_plus.dart';

import 'appdata.dart';
import 'favorites.dart';
import 'local.dart';
import 'log.dart';

export "widget_utils.dart";
export "context.dart";

/// 动画工具：尊重系统「减少动态效果」无障碍设置。
/// 开启时主要动画时长归零（不播放），避免动画引发不适。
class AppAnimations {
  static bool reduceMotion = false;

  /// 返回动画时长；系统开启「减少动态效果」时归零。
  static Duration duration(Duration d) => reduceMotion ? Duration.zero : d;

  /// 与系统无障碍设置同步一次，返回本次取值是否发生变化。
  ///
  /// 启动时由 main() 调用；运行中由 `_MyAppState.didChangeAccessibilityFeatures`
  /// 调用（用户在系统设置里开关「移除动画」时即时生效）。返回值用于决定
  /// 是否需要 rebuild —— `duration()` 是静态读取，必须重建才会重新取值。
  static bool sync() {
    final value =
        WidgetsBinding.instance.accessibilityFeatures.disableAnimations;
    final changed = value != reduceMotion;
    reduceMotion = value;
    return changed;
  }

  /// 初始化：读取系统无障碍设置（需在 WidgetsBinding 初始化后调用）。
  static void init() => sync();
}

class _App {
  final version = "1.6.4";
  // Populated from package_info_plus during [init] so the About page and the
  // update check always reflect the real build version (no manual bump needed).
  String appVersion = "1.5.25";

  bool get isAndroid => Platform.isAndroid;

  bool get isIOS => Platform.isIOS;

  bool get isWindows => Platform.isWindows;

  bool get isLinux => Platform.isLinux;

  bool get isMacOS => Platform.isMacOS;

  bool get isDesktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  bool get isMobile => Platform.isAndroid || Platform.isIOS;

  // Whether the app has been initialized.
  // If current Isolate is main Isolate, this value is always true.
  bool isInitialized = false;

  Locale get locale {
    Locale deviceLocale = PlatformDispatcher.instance.locale;
    // Normalize the device locale so translation keys ("zh_CN" / "zh_TW")
    // match assets/translation.json. Many Android vendors report Simplified
    // Chinese as a bare `zh` or `zh-Hans` without a country code, which would
    // otherwise produce a `zh_` key and silently fall back to English.
    if (deviceLocale.languageCode == "zh") {
      final isTraditional =
          deviceLocale.scriptCode == "Hant" ||
          deviceLocale.countryCode == "TW" ||
          deviceLocale.countryCode == "HK" ||
          deviceLocale.countryCode == "MO";
      deviceLocale = Locale("zh", isTraditional ? "TW" : "CN");
    } else if (deviceLocale.languageCode == "en") {
      deviceLocale = const Locale("en", "US");
    }
    if (appdata.settings['language'] != 'system') {
      return Locale(
        appdata.settings['language'].split('-')[0],
        appdata.settings['language'].split('-')[1],
      );
    }
    return deviceLocale;
  }

  late String dataPath;
  late String cachePath;
  String? externalStoragePath;

  final rootNavigatorKey = GlobalKey<NavigatorState>();

  GlobalKey<NavigatorState>? mainNavigatorKey;

  BuildContext get rootContext {
    final context = rootNavigatorKey.currentContext;
    assert(
      context != null,
      'rootContext accessed before the root navigator is mounted',
    );
    return context!;
  }

  final Appdata data = appdata;

  final HistoryManager history = HistoryManager();

  final LocalFavoritesManager favorites = LocalFavoritesManager();

  final LocalManager local = LocalManager();

  void rootPop() {
    rootNavigatorKey.currentState?.maybePop();
  }

  void pop() {
    if (rootNavigatorKey.currentState?.canPop() ?? false) {
      rootNavigatorKey.currentState?.pop();
    } else if (mainNavigatorKey?.currentState?.canPop() ?? false) {
      mainNavigatorKey?.currentState?.pop();
    }
  }

  Future<void> init() async {
    // Ensure the binding exists before registering the memory-pressure
    // observer (this runs before runApp in some entry paths).
    WidgetsFlutterBinding.ensureInitialized();
    WidgetsBinding.instance.addObserver(_ImageCacheMemoryObserver());
    cachePath = (await getApplicationCacheDirectory()).path;
    dataPath = (await getApplicationSupportDirectory()).path;
    // sqlite3.open 不会创建父目录：目录不存在时直接抛 SqliteException(14)
    // "unable to open database file"。后台 WorkManager 是独立引擎 / isolate，
    // 可能比主引擎更早跑到 initComponents（实测 FollowUpdates 后台任务就在
    // HistoryManager.init 栽在这里，且被 catch 成「静默不追更」）。
    // 这里把两个根目录补齐，保证任何入口初始化 DB 时目录一定存在。
    Directory(cachePath).createSync(recursive: true);
    Directory(dataPath).createSync(recursive: true);
    if (isAndroid) {
      final extDir = await getExternalStorageDirectory();
      if (extDir != null) {
        externalStoragePath = extDir.path;
      }
    }
    // Reflect the real build version in [appVersion] (About page + update check).
    try {
      final info = await PackageInfo.fromPlatform();
      appVersion = info.version;
    } catch (_) {
      // Keep the compile-time default if PackageInfo is unavailable.
    }
    isInitialized = true;
  }

  final Map<String, String> _openedDbPaths = {};

  /// 返回指定数据库文件当前实际打开的路径（正常为主目录，触发降级时为兜底目录）。
  String appDatabasePath(String fileName) =>
      _openedDbPaths[fileName] ?? '$dataPath/$fileName';

  /// 打开应用 SQLite 数据库，主目录不可写/损坏（如模拟器热覆盖安装触发
  /// `SqliteException(14)`）时自动降级到外置存储或临时目录，防止启动阶段抛未捕获
  /// 异常卡死在首屏 Logo。
  Database openAppDatabase(String fileName) {
    final primaryPath = '$dataPath/$fileName';
    try {
      final db = sqlite3.open(primaryPath);
      _openedDbPaths[fileName] = primaryPath;
      return db;
    } on SqliteException catch (e, s) {
      Log.error(
        "DB",
        "Failed to open $primaryPath ($e), falling back to secondary storage",
        s,
      );
      final candidates = <String>[
        if (externalStoragePath != null) externalStoragePath!,
        Directory.systemTemp.path,
      ];
      Object? lastError;
      for (final base in candidates) {
        try {
          final fallbackDir = Directory('$base/kong_comic_db_fallback');
          fallbackDir.createSync(recursive: true);
          final fallbackPath = '${fallbackDir.path}/$fileName';
          final db = sqlite3.open(fallbackPath);
          _openedDbPaths[fileName] = fallbackPath;
          return db;
        } catch (err) {
          lastError = err;
        }
      }
      Log.error("DB", "All fallback paths failed for $fileName: $lastError");
      rethrow;
    }
  }

  Future<void> initComponents() async {
    await Future.wait([
      data.init(),
      history.init(),
      favorites.init(),
      local.init(),
    ]);
  }

  /// Returns the device's primary CPU ABI on Android (e.g. "arm64-v8a",
  /// "armeabi-v7a", "x86_64"). Returns null on other platforms.
  /// Reads through the `venera/method_channel` MethodChannel registered in
  /// MainActivity.kt.
  Future<String?> getDeviceAbi() async {
    if (!isAndroid) return null;
    try {
      const channel = MethodChannel("kong_comic/method_channel");
      return await channel.invokeMethod<String>("getDeviceAbi");
    } catch (_) {
      return null;
    }
  }

  /// 返回 Android 当前可用物理内存（字节），用于阅读器自适应调整图片缓存上限。
  Future<int?> getFreePhysicalMemorySize() async {
    if (!isAndroid) return null;
    try {
      const channel = MethodChannel("kong_comic/method_channel");
      return await channel.invokeMethod<int>("getFreePhysicalMemorySize");
    } catch (_) {
      return null;
    }
  }

  /// Ask the Android system to install the APK at [path]. The file is shared
  /// with the installer via a FileProvider configured in AndroidManifest.xml.
  ///
  /// Returns `null` when the install intent was dispatched, otherwise the
  /// platform-supplied reason. Callers need that distinction: an update that
  /// downloaded fine but failed to install must not be reported as a download
  /// failure (that misreport once made a v1.3.3 install bug look like broken
  /// networking for weeks).
  Future<String?> installApk(String path) async {
    if (!isAndroid) return "not_supported";
    try {
      const channel = MethodChannel("kong_comic/method_channel");
      await channel.invokeMethod<void>("installApk", {"path": path});
      return null;
    } catch (e, s) {
      Log.error("installApk", e.toString(), s);
      if (e is PlatformException) {
        return e.message ?? e.code;
      }
      return e.toString();
    }
  }

  /// 是否允许本应用安装 APK（Android 8.0+ 的「安装未知应用」开关）。
  ///
  /// 这不是运行时权限：没有申请接口，只能查询状态并把用户送到系统开关前。非
  /// Android 平台恒为 true。
  Future<bool> get canRequestPackageInstalls async {
    if (!isAndroid) return true;
    try {
      const channel = MethodChannel("kong_comic/method_channel");
      return await channel.invokeMethod<bool>("canRequestPackageInstalls") ??
          true;
    } catch (e) {
      Log.warning("installPermission", "Failed to read install permission: $e");
      return true;
    }
  }

  /// 打开本应用的「安装未知应用」开关，返回是否成功跳转。
  Future<bool> openInstallPermissionSettings() async {
    if (!isAndroid) return false;
    try {
      const channel = MethodChannel("kong_comic/method_channel");
      return await channel.invokeMethod<bool>(
            "openInstallPermissionSettings",
          ) ??
          false;
    } catch (e) {
      Log.warning(
        "installPermission",
        "Failed to open install permission page: $e",
      );
      return false;
    }
  }

  /// Publish the APK at [path] to the public Download folder and ask the
  /// system to install it from there. This is the manual escape hatch when the
  /// in-app installer refuses to launch (ROM restrictions, broken FileProvider
  /// handshake, and so on).
  ///
  /// Returns `null` on success, otherwise the platform-supplied reason — the
  /// same contract as [installApk].
  Future<String?> installApkFromDownloads(String path, String fileName) async {
    if (!isAndroid) return "not_supported";
    try {
      const channel = MethodChannel("kong_comic/method_channel");
      await channel.invokeMethod<void>("installApkFromDownloads", {
        "path": path,
        "fileName": fileName,
      });
      return null;
    } catch (e, s) {
      Log.error("installApkFromDownloads", e.toString(), s);
      if (e is PlatformException) {
        return e.message ?? e.code;
      }
      return e.toString();
    }
  }

  Function? _forceRebuildHandler;

  static VoidCallback? onLanguageChange;

  void registerForceRebuild(Function handler) {
    _forceRebuildHandler = handler;
  }

  void forceRebuild() {
    _forceRebuildHandler?.call();
    onLanguageChange?.call();
  }
}

// Evicts decoded images when the OS reports memory pressure. Comic covers and
// reader pages are large bitmaps; without this, low-RAM devices can be killed
// by the system (OOM) while scrolling long lists or chapters.
class _ImageCacheMemoryObserver extends WidgetsBindingObserver {
  @override
  void didHaveMemoryPressure() {
    PaintingBinding.instance.imageCache.clear();
    Log.info(
      "ImageCache",
      "Cleared decoded image cache due to system memory pressure",
    );
  }
}

// ignore: non_constant_identifier_names
final App = _App();
