import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/consts.dart';
import 'package:kong_comic/foundation/log.dart';
import 'package:kong_comic/utils/data_sync.dart';
import 'package:kong_comic/utils/init.dart';
import 'package:kong_comic/utils/io.dart';

class Appdata with Init {
  Appdata._create();

  final Settings settings = Settings._create();

  /// 当前实际是否处于纯黑（AMOLED）外观。
  ///
  /// 只有用户显式选择 `theme_mode == 'amoled'` 时为 true。
  ///
  /// 「深色」是独立的**带品牌红**的深色方案，「跟随系统」在系统暗色时也走这套
  /// 深色方案——两者都不再借用 AMOLED 的纯黑灰阶，因此这里不能把 system+暗色
  /// 当成 AMOLED。
  bool get isAmoledMode {
    final mode = settings['theme_mode'] as String? ?? 'system';
    return mode == 'amoled';
  }

  var searchHistory = <String>[];

  bool _isSavingData = false;

  Future<void> saveData([bool sync = true]) async {
    while (_isSavingData) {
      await Future.delayed(const Duration(milliseconds: 20));
    }
    _isSavingData = true;
    try {
      var futures = <Future>[];
      var json = toJson();
      var data = jsonEncode(json);
      var file = File(FilePath.join(App.dataPath, 'appdata.json'));
      futures.add(file.writeAsString(data));

      // syncdata.json 是 WebDAV 上传专用的脱敏快照，必须始终生成：上传端
      // 恒用 exportAppData(true) 读它。内置设备字段（WebDAV 明文密码、
      // proxy、deviceId…）一律剔除，用户自定义跳过字段追加；dataVersion
      // 保留，导入侧的版本判定还要用。旧实现只在「自定义跳过字段非空」时
      // 才写这个文件，默认用户上传的其实是完整的 appdata.json。
      var json4sync = jsonDecode(data) as Map<String, dynamic>;
      var settings4sync = json4sync["settings"] as Map<String, dynamic>;
      for (var field in _disableSync) {
        settings4sync.remove(field);
      }
      var disableSyncFields =
          json["settings"]["disableSyncFields"] as String? ?? "";
      for (var field in splitField(disableSyncFields)) {
        settings4sync.remove(field);
      }
      var file4sync = File(FilePath.join(App.dataPath, 'syncdata.json'));
      futures.add(file4sync.writeAsString(jsonEncode(json4sync)));

      await Future.wait(futures);
    } finally {
      _isSavingData = false;
    }
    if (sync) {
      DataSync().uploadData();
    }
  }

  void addSearchHistory(String keyword) {
    if (settings['incognitoMode'] == true) {
      return;
    }
    if (searchHistory.contains(keyword)) {
      searchHistory.remove(keyword);
    }
    searchHistory.insert(0, keyword);
    if (searchHistory.length > 50) {
      searchHistory.removeLast();
    }
    saveData();
  }

  void removeSearchHistory(String keyword) {
    searchHistory.remove(keyword);
    saveData();
  }

  void clearSearchHistory() {
    searchHistory.clear();
    saveData();
  }

  Map<String, dynamic> toJson() {
    return {'settings': settings._data, 'searchHistory': searchHistory};
  }

  List<String> splitField(String merged) {
    return merged
        .split(',')
        .map((field) => field.trim())
        .where((field) => field.isNotEmpty)
        .toList();
  }

  /// Following fields are related to device-specific data and should not be synced.
  static const _disableSync = [
    "proxy",
    "authorizationRequired",
    "customImageProcessing",
    "webdav",
    "updateMirror",
    "updateMirrorTemplate",
    "updateMirrorLastGood",
    "disableSyncFields",
    "deviceId",
    "incognitoMode",
  ];

  /// Sync data from another device.
  ///
  /// [triggerSync] 仅由导入流程控制：`saveData()` 内部会异步触发
  /// `DataSync().uploadData()`，而 WebDAV 下载合并时若让它触发，就会在
  /// 「刚下载完」立刻回传一份、并把 dataVersion 再 +1（DataSync 的
  /// `_isImporting` 守卫那时可能已经解除）。自动同步导入显式传 false。
  void syncData(Map<String, dynamic> data, [bool triggerSync = true]) {
    if (data['settings'] is Map) {
      var settings = data['settings'] as Map<String, dynamic>;

      List<String> customDisableSync = splitField(
        this.settings["disableSyncFields"] as String? ?? "",
      );

      for (var key in settings.keys) {
        if (!_disableSync.contains(key) && !customDisableSync.contains(key)) {
          // dataVersion 必须是 int：上传端会 ++、导入端会做 <= 比较，老备份
          // 或跨平台导出可能写成 12.0 / "12"。
          if (key == 'dataVersion') {
            var v = settings[key];
            // 老备份 / 跨平台导出可能写成 12.0 或 "12"；上传端会 ++、
            // 下载端做 <= 比较，字符串会让版本号被重置为 1。
            this.settings[key] = v is num
                ? v.toInt()
                : int.tryParse(v?.toString() ?? '') ?? 0;
          } else {
            this.settings[key] = settings[key];
          }
        }
      }
    }
    var history = data['searchHistory'];
    searchHistory = history is List ? List.from(history) : <String>[];
    saveData(triggerSync);
  }

  var implicitData = <String, dynamic>{};

  void writeImplicitData() async {
    while (_isSavingData) {
      await Future.delayed(const Duration(milliseconds: 20));
    }
    _isSavingData = true;
    try {
      var file = File(FilePath.join(App.dataPath, 'implicitData.json'));
      await file.writeAsString(jsonEncode(implicitData));
    } finally {
      _isSavingData = false;
    }
  }

  @override
  Future<void> doInit() async {
    var dataPath = (await getApplicationSupportDirectory()).path;
    var file = File(FilePath.join(dataPath, 'appdata.json'));
    if (!await file.exists()) {
      return;
    }
    try {
      var json = jsonDecode(await file.readAsString());
      for (var key in (json['settings'] as Map<String, dynamic>).keys) {
        if (json['settings'][key] != null) {
          settings[key] = json['settings'][key];
        }
      }
      searchHistory = List.from(json['searchHistory']);
    } catch (e) {
      Log.error("Appdata", "Failed to load appdata", e);
      Log.info("Appdata", "Resetting appdata");
      file.deleteIgnoreError();
    }
    if ((settings["deviceId"] as String).isEmpty) {
      settings._data["deviceId"] = const Uuid().v4();
      await saveData(false);
    }
    // 底栏页序早已重排成「分类/收藏/主页/发现/历史」，但默认启动页一直停在
    // 旧页序的 '0'（= 分类），于是所有人开机都落在分类页。默认值已改成
    // [kHomeTabIndex]，可老用户的 appdata.json 里已经存着 '0'，doInit 会原样
    // 盖回来，只改默认值对他们无效。这里补一次迁移：仅当值仍是旧默认 '0'
    // 时改到主页，主动选过别的页的人不动；标记写盘后不再重复执行。
    if (settings['initialPageMigrated'] != true) {
      if (settings['initialPage']?.toString() == '0') {
        settings._data['initialPage'] = '$kHomeTabIndex';
      }
      settings._data['initialPageMigrated'] = true;
      await saveData(false);
    }
    // 旧版本「列表加载方式」存的是大写 'Continuous'，选项键已统一成小写。
    // 不迁移的话设置页会显示原始值而不是中文选项，看起来像没选中任何一项。
    if (settings['comicListDisplayMode'] == 'Continuous') {
      settings._data['comicListDisplayMode'] = 'continuous';
    }
    try {
      var implicitDataFile = File(FilePath.join(dataPath, 'implicitData.json'));
      if (await implicitDataFile.exists()) {
        implicitData = jsonDecode(await implicitDataFile.readAsString());
      }
    } catch (e) {
      Log.error("Appdata", "Failed to load implicit data", e);
      Log.info("Appdata", "Resetting implicit data");
      var implicitDataFile = File(FilePath.join(dataPath, 'implicitData.json'));
      implicitDataFile.deleteIgnoreError();
    }
  }
}

final appdata = Appdata._create();

class Settings with ChangeNotifier {
  Settings._create();

  final _data = <String, dynamic>{
    'comicDisplayMode': 'brief', // detailed, brief
    'comicTileScale': 1.00, // 0.75-1.25
    'color': 'system', // red, pink, purple, green, orange, blue
    'theme_mode': 'system', // light, dark, system, amoled
    // 强调色主题：brand(朱砂/品牌红) / ink(墨黑)，见 design_tokens.kcAccentTheme()
    // 默认墨黑：新装用户第一眼是零彩色的黑白主题，红色主题变成可选。
    'accentTheme': 'ink',
    'newFavoriteAddTo': 'end', // start, end
    'moveFavoriteAfterRead': 'none', // none, end, start
    'favoriteSort': 'manual', // manual(加入顺序), recent(最近收藏), name(标题)
    'proxy': 'system', // direct, system, proxy string
    'explore_pages': [],
    'categories': [],
    'favorites': [],
    'sourceOrder': <String>[], // custom display/reorder of comic sources
    'disabledSources': <String>[], // keys of disabled (hidden) comic sources
    'searchSources': null,
    'showFavoriteStatusOnTile': true,
    'showHistoryStatusOnTile': true,
    'blockedWords': [],
    'blockedCommentWords': [],
    'defaultSearchTarget': null,
    'autoPageTurningInterval': 5, // in seconds
    'readerMode': 'continuousTopToBottom', // values of [ReaderMode]
    'readerScreenPicNumberForLandscape': 1, // 1 - 5
    'readerScreenPicNumberForPortrait': 1, // 1 - 5
    'enableTapToTurnPages': true,
    'reverseTapToTurnPages': false,
    'tapZoneLayout': 'default',
    'enablePageAnimation': true,
    'language': 'system', // system, zh-CN, zh-TW, en-US
    'cacheSize': 2048, // in MB
    'downloadThreads': 3,
    'saveAsCbz': true,
    'deleteFolderAfterCbz': false,
    'enableLongPressToZoom': true,
    'longPressZoomPosition': "press", // press, center
    'checkUpdateOnStart': true,
    'limitImageWidth': true,
    'webtoonSidePadding': 0, // 0% - 30%, 条漫(上下连续)模式左右留白占屏宽比例
    'imageFitMode': 'fitWidth',
    'imageDisplayScale': 100, // 100% - 200%, zoom applied in reader
    'webdav': [], // empty means not configured
    "disableSyncFields": "", // "field1, field2, ..."
    'dataVersion': 0,
    'quickFavorite': null,
    'enableTurnPageByVolumeKey': true,
    'enableClockAndBatteryInfoInReader': true,
    // 全屏阅读时自动收起外层导航。宽屏（横屏手机 / 平板，宽度 > changePoint）
    // 下导航会变成左侧竖排侧栏并一直挡在漫画左边（issue #3）；关掉此开关则
    // 保持导航常驻。全局设置，不跟随单本漫画。
    'autoHideNavigationInReader': true,
    'quickCollectImage': 'No', // No, DoubleTap, Swipe
    'authorizationRequired': false,
    'onClickFavorite': 'viewDetail', // viewDetail, read
    'enableDnsOverrides': false,
    'dnsOverrides': {},
    'enableCustomImageProcessing': false,
    'customImageProcessing': defaultCustomImageProcessing,
    'sni': true,
    'autoAddLanguageFilter': 'none', // none, chinese, english, japanese
    'comicSourceListUrl': _defaultSourceListUrl,
    // Multiple source repositories. Each entry is
    // {'id': String, 'name': String, 'url': String}.
    'comicSourceRepositories': <Map<String, String>>[],
    // source key -> origin record (see SourceOrigin), used to remember which
    // repository an installed source came from.
    'comicSourceOrigins': <String, dynamic>{},
    'comicSourceRepositoriesMigrated': false,
    // One-off flag: the download notification channel was recreated with the
    // higher importance once (v1.3.4 shipped it as IMPORTANCE_LOW).
    'downloadChannelReset': false,
    'preloadImageCount': 4,
    // 自动条漫（Webtoon）识别：抽样首几页，长图占多数时自动切竖向连续模式。
    // 必须进默认值表 —— 阅读器里用 `?? true` 读，但设置页开关走
    // `bool v = settings[key]` 会因 null 崩（v1.5.0 的坑）。
    'autoDetectWebtoon': true,
    'followUpdatesFolders':
        <
          String
        >[], // selected folders for follow-updates; contains '*' to mean all folders
    // 追更检查间隔（天）：1 / 3 / 7。必须进默认值表 —— doInit 只覆盖磁盘里
    // 已存在的 key，老用户的 appdata.json 没这个键，缺省值只能靠这里。
    'followUpdateInterval': 1,
    // 取值与 main_page.dart 的 `_pages` 下标一一对应
    //（0 分类 / 1 收藏 / 2 主页 / 3 发现 / 4 历史）。这里必须是 kHomeTabIndex：
    // 底栏早先重排成「分类/收藏/主页/发现/历史」，默认值却一直停在旧页序的 0
    //（= 分类），于是所有人开机都落在分类页，与「默认落在主页」的注释相悖。
    'initialPage': '$kHomeTabIndex',
    'comicListDisplayMode': 'paging', // paging, continuous
    'showPageNumberInReader': true,
    'showSingleImageOnFirstPage': false,
    'enableDoubleTapToZoom': true,
    'reverseChapterOrder': false,
    'showSystemStatusBar': false,
    'keepScreenOn': true,
    'screenOrientation': 'unspecified',
    'autoScrollSpeed': 5,
    'comicSpecificSettings': <String, Map<String, dynamic>>{},
    'deviceSpecificSettings': <String, Map<String, dynamic>>{},
    'deviceId': '',
    'ignoreBadCertificate': false,
    'readerScrollSpeed': 1.0, // 0.5 - 3.0
    'localFavoritesFirst': true,
    'autoCloseFavoritePanel': true,
    'showChapterComments': true, // show chapter comments in reader
    'showChapterCommentsAtEnd':
        false, // show chapter comments at end of chapter
    'homeBannerFolders': <String>[], // empty = all folders
    'homeStyle': 'bento', // bento(Clash 仪表盘), classic(原版主页)
    'readerAlwaysDark': false, // 开启后阅读器整体（画布/上下栏/弹层面板）强制深色，不受 App 浅色主题影响
    'readerDualDirection': 'rtl', // 双页翻页方向：rtl=右→左（日漫）/ ltr=左→右（国漫美漫）
    'exitConfirm': true, // 根页面侧滑/系统返回时确认退出（仅 Android 生效）
    'autoBackupEnabled': false, // 自动备份总开关
    'autoBackupInterval': 7, // 自动备份间隔（天），默认 7 天
    'autoBackupRetentionDays': 30, // 备份保留天数，超期自动删除
    // 启动时静默更新已安装的漫画源（仅 WiFi / 有线，每日最多一次）
    'autoUpdateSourcesEnabled': false,
    // 更新下载走哪条线路：'auto' 自动轮换 / 'direct' 仅 GitHub / 具体镜像 id /
    // 'custom' 使用 updateMirrorTemplate
    'updateMirror': 'auto',
    'updateMirrorTemplate': '', // 自定义模板，必须含 {url}
    'updateMirrorLastGood': '', // 上次成功线路的 id，仅记录内置镜像
    'showRecommendOnExplore': true, // 发现页顶部「推荐」九宫格总开关
    'autoCropBorders': false, // 阅读器自动裁剪四周纯白/纯黑留白
    'readerNightDim': 0, // 阅读器夜间额外压暗遮罩（0–70%）
    'readerColorFilter': 'none', // 阅读器护眼滤镜：none / warm / grayscale / invert
    'incognitoMode': false, // 无痕模式：暂停写入阅读历史与搜索历史
    'autoDeleteReadChapters': false, // 读完已下载章节后自动清理本地章节文件
    'sourceDownloadThreads': <String, dynamic>{}, // 按漫画源覆盖下载线程数（sourceKey -> int）
  };

  operator [](String key) {
    return _data[key];
  }

  operator []=(String key, dynamic value) {
    _data[key] = value;
    if (key != "dataVersion") {
      notifyListeners();
    }
  }

  void setEnabledComicSpecificSettings(
    String comicId,
    String sourceKey,
    bool enabled,
  ) {
    setReaderSetting(comicId, sourceKey, "enabled", enabled);
  }

  bool isComicSpecificSettingsEnabled(String? comicId, String? sourceKey) {
    if (comicId == null || sourceKey == null) {
      return false;
    }
    return _data['comicSpecificSettings']["$comicId@$sourceKey"]?["enabled"] ==
        true;
  }

  dynamic getReaderSetting(String comicId, String sourceKey, String key) {
    if (isComicSpecificSettingsEnabled(comicId, sourceKey)) {
      var comicValue =
          _data['comicSpecificSettings']["$comicId@$sourceKey"]?[key];
      if (comicValue != null) {
        return comicValue;
      }
    }
    return getDeviceReaderSetting(key);
  }

  void setReaderSetting(
    String comicId,
    String sourceKey,
    String key,
    dynamic value,
  ) {
    (_data['comicSpecificSettings'] as Map<String, dynamic>).putIfAbsent(
      "$comicId@$sourceKey",
      () => <String, dynamic>{},
    )[key] = value;
    notifyListeners();
  }

  void resetComicReaderSettings(String key) {
    (_data['comicSpecificSettings'] as Map).remove(key);
    notifyListeners();
  }

  void setEnabledDeviceSpecificSettings(bool enabled) {
    setDeviceReaderSetting("enabled", enabled);
  }

  bool isDeviceSpecificSettingsEnabled() {
    var deviceId = _data['deviceId'] as String;
    if (deviceId.isEmpty) {
      return false;
    }
    return _data['deviceSpecificSettings'][deviceId]?["enabled"] == true;
  }

  dynamic getDeviceReaderSetting(String key) {
    if (!isDeviceSpecificSettingsEnabled()) {
      return _data[key];
    }
    var deviceId = _data['deviceId'] as String;
    return _data['deviceSpecificSettings'][deviceId]?[key] ?? _data[key];
  }

  void setDeviceReaderSetting(String key, dynamic value) {
    var deviceId = _getOrCreateDeviceId();
    (_data['deviceSpecificSettings'] as Map<String, dynamic>).putIfAbsent(
      deviceId,
      () => <String, dynamic>{},
    )[key] = value;
    notifyListeners();
  }

  void resetDeviceReaderSettings() {
    var deviceId = _data['deviceId'] as String;
    if (deviceId.isEmpty) {
      return;
    }
    (_data['deviceSpecificSettings'] as Map).remove(deviceId);
    notifyListeners();
  }

  String _getOrCreateDeviceId() {
    var deviceId = _data['deviceId'] as String;
    if (deviceId.isNotEmpty) {
      return deviceId;
    }
    var id = const Uuid().v4();
    _data['deviceId'] = id;
    return id;
  }

  @override
  String toString() {
    return _data.toString();
  }
}

const defaultCustomImageProcessing = '''
/**
 * Process an image
 * @param image {ArrayBuffer} - The image to process
 * @param cid {string} - The comic ID
 * @param eid {string} - The episode ID
 * @param page {number} - The page number
 * @param sourceKey {string} - The source key
 * @returns {Promise<ArrayBuffer> | {image: Promise<ArrayBuffer>, onCancel: () => void}} - The processed image
 */
async function processImage(image, cid, eid, page, sourceKey) {
    let futureImage = new Promise((resolve, reject) => {
        resolve(image);
    });
    return futureImage;
}
''';

const _defaultSourceListUrl =
    "https://cdn.jsdelivr.net/gh/SkyAlice-source/venera-configs@main/index.json";
