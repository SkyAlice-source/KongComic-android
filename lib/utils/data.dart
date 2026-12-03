import 'dart:convert';
import 'dart:isolate';

import 'package:sqlite3/sqlite3.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/appdata.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/comic_type.dart';
import 'package:kong_comic/foundation/favorites.dart';
import 'package:kong_comic/foundation/history.dart';
import 'package:kong_comic/foundation/log.dart';
import 'package:kong_comic/network/cookie_jar.dart';
import 'package:kong_comic/utils/ext.dart';
import 'package:zip_flutter/zip_flutter.dart';

import 'io.dart';

Future<File> exportAppData([bool sync = true]) async {
  var time = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  var cacheFilePath = FilePath.join(App.cachePath, '$time.kongcomic');
  var cacheFile = File(cacheFilePath);
  var dataPath = App.dataPath;
  if (await cacheFile.exists()) {
    await cacheFile.delete();
  }
  // 导出读的是磁盘上的 appdata.json / syncdata.json，不带 ? 号里那份内存态。
  // 设置项是异步落盘的（saveData 内部还有 _isSavingData 排队），用户刚改完
  // 开关就点「导出」，很可能拿到上一次写盘的内容 —— 实测备份里的
  // appdata.json 比导出时刻早 45 分钟。这里先强制 flush 一次，保证包里是
  // 「此刻」的状态。传 false：导出不该顺带触发 WebDAV 上传。
  await appdata.saveData(false);
  await Isolate.run(() {
    var zipFile = ZipFile.open(cacheFilePath);
    try {
      var historyFile = FilePath.join(dataPath, "history.db");
      var localFavoriteFile = FilePath.join(dataPath, "local_favorite.db");
      var appdataFile = FilePath.join(
        dataPath,
        sync ? "syncdata.json" : "appdata.json",
      );
      var cookies = FilePath.join(dataPath, "cookie.db");
      var coversDir = FilePath.join(dataPath, "covers");
      if (File(historyFile).existsSync()) {
        zipFile.addFile("history.db", historyFile);
      }
      if (File(localFavoriteFile).existsSync()) {
        zipFile.addFile("local_favorite.db", localFavoriteFile);
      }
      if (File(appdataFile).existsSync()) {
        zipFile.addFile("appdata.json", appdataFile);
      }
      if (File(cookies).existsSync()) {
        zipFile.addFile("cookie.db", cookies);
      }
      if (Directory(coversDir).existsSync()) {
        for (var file in Directory(coversDir).listSync()) {
          if (file is File) {
            zipFile.addFile("covers/${file.name}", file.path);
          }
        }
      }
      var comicSourceDir = FilePath.join(dataPath, "comic_source");
      if (Directory(comicSourceDir).existsSync()) {
        for (var file in Directory(comicSourceDir).listSync()) {
          if (file is File) {
            zipFile.addFile("comic_source/${file.name}", file.path);
          }
        }
      }
      // 备份 implicitData.json（自定义封面映射等隐式数据）
      var implicitDataFile = FilePath.join(dataPath, "implicitData.json");
      if (File(implicitDataFile).existsSync()) {
        zipFile.addFile("implicitData.json", implicitDataFile);
      }
      // 备份 local_path（自定义下载路径）
      var localPathFile = FilePath.join(dataPath, "local_path");
      if (File(localPathFile).existsSync()) {
        zipFile.addFile("local_path", localPathFile);
      }
    } finally {
      // 中途 addFile 抛异常（某个源文件被占用 / 不可读）时也必须关句柄：
      // 不关会留下一个没写完 central directory 的包，用户拿到的是坏文件，
      // 而且下一次同名导出（同一秒内重试）会直接撞上它。
      zipFile.close();
    }
  });
  return cacheFile;
}

/// 用备份里的 DB 整包替换本机 DB，失败时回滚。
///
/// 旧实现是「close → 删本机 db → rename 备份 → init」：rename 一旦失败
/// （目标仍在被占用、跨分区、文件系统异常），本机 DB 已经删掉、Manager 还停在
/// close 状态 —— 之后所有历史 / 收藏操作直接崩，而且原数据永久丢失。
///
/// 这里改成「先把原文件改名成 .importbak → 再把备份挪进来 → 成功后删 .importbak」，
/// 任一步失败都把 .importbak 挪回去，保证最差情况也停在「导入前的状态」。
bool _replaceDbSync({
  required String fileName,
  required File incoming,
  required void Function() close,
  required void Function() init,
}) {
  final dbPath = FilePath.join(App.dataPath, fileName);
  final backupPath = '$dbPath.importbak';
  const suffixes = ['', '-wal', '-shm'];
  close();
  try {
    for (final suffix in suffixes) {
      final original = File('$dbPath$suffix');
      if (original.existsSync()) {
        original.renameSync('$backupPath$suffix');
      }
    }
    incoming.renameSync(dbPath);
    init();
    for (final suffix in suffixes) {
      File('$backupPath$suffix').deleteIfExistsSync();
    }
    return true;
  } catch (e) {
    Log.error("Import Data", "Replace $fileName failed, rolling back: $e");
    try {
      File(dbPath).deleteIfExistsSync();
      for (final suffix in suffixes) {
        final backup = File('$backupPath$suffix');
        if (backup.existsSync()) {
          backup.renameSync('$dbPath$suffix');
        }
      }
    } catch (e2) {
      Log.error("Import Data", "Rollback $fileName failed: $e2");
    }
    // 无论回滚是否成功都必须重新打开数据库：close 之后没人再 init 的话，
    // 后面任何一次查询都会抛「database is closed」。
    try {
      init();
    } catch (e3) {
      Log.error("Import Data", "Reopen $fileName failed: $e3");
    }
    return false;
  }
}

/// [syncAssets] 只由 WebDAV 自动同步传入：合并 DB 之后继续执行 settings /
/// cookie / 漫画源 / 自定义封面映射的同步；手动「合并导入」保持原语义（只合并
/// 收藏与历史、其余一律保留本地）。
Future<bool> importAppData(
  File file, [
  bool checkVersion = false,
  bool merge = false,
  bool syncAssets = false,
]) async {
  var needRestart = false;
  // 每次导入用独立临时目录：固定名 `temp_data` 在上一次导入被中断时会残留，
  // 而这里的 deleteSync 一旦因为句柄未释放失败，整次导入会直接抛到调用方，
  // 用户只看到「导入失败」却不知道为什么。
  var cacheDirPath = FilePath.join(
    App.cachePath,
    'temp_data_${DateTime.now().millisecondsSinceEpoch}',
  );
  var cacheDir = Directory(cacheDirPath);
  try {
    cacheDir.createSync(recursive: true);
  } catch (e) {
    Log.error("Import Data", "Failed to create temp dir: $e");
    return false;
  }
  try {
    await Isolate.run(() {
      ZipFile.openAndExtract(file.path, cacheDirPath);
    });
    var historyFile = cacheDir.joinFile("history.db");
    var localFavoriteFile = cacheDir.joinFile("local_favorite.db");
    var appdataFile = cacheDir.joinFile("appdata.json");
    var cookieFile = cacheDir.joinFile("cookie.db");
    if (checkVersion && appdataFile.existsSync()) {
      // 备份可能来自老版本 / 被手工改过：`data["settings"]["dataVersion"]`
      // 直接索引会在结构缺失时抛 TypeError，让「跳过旧版本」这个保护变成
      // 一次崩溃。这里逐层判型，拿不到就当没有版本信息（照常导入）。
      var parsed = jsonDecode(await appdataFile.readAsString());
      var settings = parsed is Map ? parsed["settings"] : null;
      var version = settings is Map ? settings["dataVersion"] : null;
      if (version is int && version <= appdata.settings["dataVersion"]) {
        return false;
      }
    }
    if (merge) {
      // 合并模式：保留当前数据，仅把备份中缺失的部分追加进来。
      if (await localFavoriteFile.exists()) {
        LocalFavoritesManager().mergeFrom(localFavoriteFile.path);
      }
      if (await historyFile.exists()) {
        HistoryManager().mergeFrom(historyFile.path);
      }
      // 复制备份中缺失的封面，避免覆盖本地已有的自定义封面。
      var coversDir = FilePath.join(cacheDirPath, "covers");
      if (Directory(coversDir).existsSync()) {
        var targetCoversDir = FilePath.join(App.dataPath, "covers");
        if (!Directory(targetCoversDir).existsSync()) {
          Directory(targetCoversDir).createSync(recursive: true);
        }
        for (var file in Directory(coversDir).listSync()) {
          if (file is File) {
            var targetPath = FilePath.join(targetCoversDir, file.name);
            if (!File(targetPath).existsSync()) {
              await file.copy(targetPath);
            }
          }
        }
      }
      // 手动「合并导入」到此为止：保留当前设置、Cookies、隐式数据与下载路径。
      // WebDAV 自动同步（syncAssets）则继续往下，把允许跨设备的非 DB 资产
      // 也同步过来，否则收藏合上了却丢了设置 / 登录态 / 漫画源。
      if (!syncAssets) {
        return false;
      }
    } else {
      // 全量替换模式：删掉本机 DB 再换上备份。只有手动「覆盖导入」走这里，
      // WebDAV 已改走 merge，避免本机新增的收藏被远端快照整包覆盖。
      if (await historyFile.exists()) {
        _replaceDbSync(
          fileName: 'history.db',
          incoming: historyFile,
          close: () => HistoryManager().close(),
          init: () => HistoryManager().init(),
        );
      }
      if (await localFavoriteFile.exists()) {
        _replaceDbSync(
          fileName: 'local_favorite.db',
          incoming: localFavoriteFile,
          close: () => LocalFavoritesManager().close(),
          init: () => LocalFavoritesManager().init(),
        );
      }
    }
    if (await appdataFile.exists()) {
      var content = await appdataFile.readAsString();
      var data = jsonDecode(content);
      // WebDAV 合并（syncAssets）不能在写回 settings 时又触发一次上传。
      appdata.syncData(data, !syncAssets);
    }
    if (await cookieFile.exists()) {
      final targetCookie = File(FilePath.join(App.dataPath, "cookie.db"));
      // merge 语义下不能整包替换：本机在远端快照之后新登录的站点 Cookie
      // 会被旧快照抹掉。只在本机还没有 cookie 库时补一份（新设备首同步）。
      final shouldReplace = !merge ||
          !targetCookie.existsSync() ||
          targetCookie.lengthSync() == 0;
      if (shouldReplace) {
        SingleInstanceCookieJar.instance?.dispose();
        targetCookie.deleteIfExistsSync();
        cookieFile.renameSync(FilePath.join(App.dataPath, "cookie.db"));
        SingleInstanceCookieJar.instance = SingleInstanceCookieJar(
          FilePath.join(App.dataPath, "cookie.db"),
        )..init();
      }
    }
    // 恢复自定义封面。merge 分支上面已经「只补缺失」，这里不能再次无条件
    // 覆盖，否则本机后来替换过的封面又会被远端旧图盖掉。
    if (!merge) {
      var coversDir = FilePath.join(cacheDirPath, "covers");
      if (Directory(coversDir).existsSync()) {
        var targetCoversDir = FilePath.join(App.dataPath, "covers");
        if (!Directory(targetCoversDir).existsSync()) {
          Directory(targetCoversDir).createSync();
        }
        for (var file in Directory(coversDir).listSync()) {
          if (file is File) {
            var targetPath = FilePath.join(targetCoversDir, file.name);
            await file.copy(targetPath);
          }
        }
      }
    }
    var comicSourceDir = FilePath.join(cacheDirPath, "comic_source");
    if (Directory(comicSourceDir).existsSync()) {
      final targetDir = Directory(FilePath.join(App.dataPath, "comic_source"));
      // merge 只补本机缺失的漫画源，绝不能先删目录：本机后来装的新源会被
      // 远端旧快照整包抹掉（手动「覆盖导入」才保留整包替换语义）。
      if (!merge) {
        targetDir.deleteIfExistsSync(recursive: true);
      }
      if (!targetDir.existsSync()) {
        targetDir.createSync(recursive: true);
      }
      var changed = false;
      for (var file in Directory(comicSourceDir).listSync()) {
        if (file is File) {
          var targetFile = FilePath.join(
            App.dataPath,
            "comic_source",
            file.name,
          );
          if (!merge || !File(targetFile).existsSync()) {
            await file.copy(targetFile);
            changed = true;
          }
        }
      }
      if (changed) {
        await ComicSourceManager().reload();
      }
    }
    // 恢复 implicitData.json（自定义封面映射等隐式数据）
    var implicitDataFile = cacheDir.joinFile("implicitData.json");
    if (await implicitDataFile.exists()) {
      if (merge) {
        // WebDAV 只合并真正跨设备共享的「自定义封面映射」。整包替换会把
        // webdavAutoSync（自动同步开关）、favoriteFolder、各类排序筛选等
        // 设备本地状态一起覆盖，甚至静默改变本机是否继续同步。
        try {
          var incoming = jsonDecode(await implicitDataFile.readAsString());
          var covers = incoming is Map ? incoming['customCovers'] : null;
          if (covers is Map) {
            var current = appdata.implicitData['customCovers'];
            if (current is Map && current.isNotEmpty) {
              var merged = Map<String, dynamic>.from(current);
              covers.forEach((key, value) {
                merged.putIfAbsent(key.toString(), () => value);
              });
              appdata.implicitData['customCovers'] = merged;
            } else {
              appdata.implicitData['customCovers'] =
                  Map<String, dynamic>.from(covers);
            }
            appdata.writeImplicitData();
          }
        } catch (e) {
          Log.error("Import Data", "Failed to merge implicit data: $e");
        }
      } else {
        File(
          FilePath.join(App.dataPath, "implicitData.json"),
        ).deleteIfExistsSync();
        implicitDataFile.renameSync(
          FilePath.join(App.dataPath, "implicitData.json"),
        );
        // 重新加载 implicitData 到内存
        try {
          appdata.implicitData = jsonDecode(
            await File(
              FilePath.join(App.dataPath, "implicitData.json"),
            ).readAsString(),
          );
        } catch (e) {
          Log.error("Import Data", "Failed to reload implicit data: $e");
        }
      }
    }
    // 恢复 local_path（自定义下载路径）：路径属于设备本地，自动同步不能带。
    if (!merge) {
      var localPathFile = cacheDir.joinFile("local_path");
      if (await localPathFile.exists()) {
        File(FilePath.join(App.dataPath, "local_path")).deleteIfExistsSync();
        localPathFile.renameSync(FilePath.join(App.dataPath, "local_path"));
        needRestart = true;
      }
    }
    return needRestart;
  } finally {
    cacheDir.deleteIgnoreError(recursive: true);
  }
}

/// 检测备份是否与当前数据存在重复（漫画源 + 名字）。
/// 用于导入时决定是否需要询问用户「覆盖」还是「合并」。
Future<bool> importHasDuplicates(File file) async {
  var cacheDirPath = FilePath.join(App.cachePath, 'temp_duplicate_check');
  var cacheDir = Directory(cacheDirPath);
  if (cacheDir.existsSync()) {
    cacheDir.deleteSync(recursive: true);
  }
  cacheDir.createSync();
  try {
    await Isolate.run(() {
      ZipFile.openAndExtract(file.path, cacheDirPath);
    });
    var localFavoriteFile = cacheDir.joinFile("local_favorite.db");
    var historyFile = cacheDir.joinFile("history.db");
    // 当前收藏的 (name|type) 集合
    var currentFav = <String>{};
    for (var comic in LocalFavoritesManager().allComics()) {
      currentFav.add("${comic.name}|${comic.type.value}");
    }
    if (await localFavoriteFile.exists()) {
      var db = sqlite3.open(localFavoriteFile.path);
      try {
        var tables = db
            .select("SELECT name FROM sqlite_master WHERE type='table';")
            .map((e) => e["name"] as String)
            .toList();
        tables.removeWhere((e) => e == "folder_order" || e == "folder_sync");
        for (var folder in tables) {
          for (var row in db.select('SELECT name, type FROM "$folder";')) {
            if (currentFav.contains("${row['name']}|${row['type']}")) {
              return true;
            }
          }
        }
      } finally {
        db.close();
      }
    }
    // 当前历史的 (title|type) 集合
    var currentHist = <String>{};
    for (var h in HistoryManager().getAll()) {
      currentHist.add("${h.title}|${h.type.value}");
    }
    if (await historyFile.exists()) {
      var db = sqlite3.open(historyFile.path);
      try {
        for (var row in db.select("SELECT title, type FROM history;")) {
          if (currentHist.contains("${row['title']}|${row['type']}")) {
            return true;
          }
        }
      } finally {
        db.close();
      }
    }
    return false;
  } finally {
    cacheDir.deleteIgnoreError(recursive: true);
  }
}

Future<void> importPicaData(File file) async {
  var cacheDirPath = FilePath.join(App.cachePath, 'temp_data');
  var cacheDir = Directory(cacheDirPath);
  if (cacheDir.existsSync()) {
    cacheDir.deleteSync(recursive: true);
  }
  cacheDir.createSync();
  try {
    await Isolate.run(() {
      ZipFile.openAndExtract(file.path, cacheDirPath);
    });
    var localFavoriteFile = cacheDir.joinFile("local_favorite.db");
    if (localFavoriteFile.existsSync()) {
      var db = sqlite3.open(localFavoriteFile.path);
      try {
        var folderNames = db
            .select("SELECT name FROM sqlite_master WHERE type='table';")
            .map((e) => e["name"] as String)
            .toList();
        folderNames.removeWhere(
          (e) => e == "folder_order" || e == "folder_sync",
        );
        for (var folderSyncValue in db.select("SELECT * FROM folder_sync;")) {
          var folderName = folderSyncValue["folder_name"];
          String sourceKey = folderSyncValue["key"];
          sourceKey = sourceKey.toLowerCase() == "htmanga"
              ? "wnacg"
              : sourceKey;
          // 有值就跳过
          if (LocalFavoritesManager().findLinked(folderName).$1 != null) {
            continue;
          }
          try {
            LocalFavoritesManager().linkFolderToNetwork(
              folderName,
              sourceKey,
              jsonDecode(folderSyncValue["sync_data"])["folderId"],
            );
          } catch (e, stack) {
            Log.error(e.toString(), stack);
          }
        }
        for (var folderName in folderNames) {
          if (!LocalFavoritesManager().existsFolder(folderName)) {
            LocalFavoritesManager().createFolder(folderName);
          }
          for (var comic in db.select("SELECT * FROM \"$folderName\";")) {
            LocalFavoritesManager().addComic(
              folderName,
              FavoriteItem(
                id: comic['target'],
                name: comic['name'],
                coverPath: comic['cover_path'],
                author: comic['author'],
                type: ComicType(switch (comic['type']) {
                  0 => 'picacg'.hashCode,
                  1 => 'ehentai'.hashCode,
                  2 => 'jm'.hashCode,
                  3 => 'hitomi'.hashCode,
                  4 => 'wnacg'.hashCode,
                  6 => 'nhentai'.hashCode,
                  _ => comic['type'],
                }),
                tags: comic['tags'].split(','),
              ),
            );
          }
        }
      } catch (e) {
        Log.error("Import Data", "Failed to import local favorite: $e");
      } finally {
        db.close();
      }
    }
    var historyFile = cacheDir.joinFile("history.db");
    if (historyFile.existsSync()) {
      var db = sqlite3.open(historyFile.path);
      try {
        for (var comic in db.select("SELECT * FROM history;")) {
          HistoryManager().addHistory(
            History.fromMap({
              "type": switch (comic['type']) {
                0 => 'picacg'.hashCode,
                1 => 'ehentai'.hashCode,
                2 => 'jm'.hashCode,
                3 => 'hitomi'.hashCode,
                4 => 'wnacg'.hashCode,
                5 => 'nhentai'.hashCode,
                _ => comic['type'],
              },
              "id": comic['target'],
              "max_page": comic["max_page"],
              "ep": comic["ep"],
              "page": comic["page"],
              "time": comic["time"],
              "title": comic["title"],
              "subtitle": comic["subtitle"],
              "cover": comic["cover"],
              "readEpisode": [comic["ep"]],
            }),
          );
        }
        List<ImageFavoritesComic> imageFavoritesComicList =
            ImageFavoriteManager().comics;
        for (var comic in db.select("SELECT * FROM image_favorites;")) {
          String sourceKey = comic["id"].split("-")[0];
          // 换名字了, 绅士漫画
          if (sourceKey.toLowerCase() == "htmanga") {
            sourceKey = "wnacg";
          }
          if (ComicSource.find(sourceKey) == null) {
            continue;
          }
          String id = comic["id"].split("-")[1];
          int page = comic["page"];
          // 章节和page是从1开始的, pica 可能有从 0 开始的, 得转一下
          int ep = comic["ep"] == 0 ? 1 : comic["ep"];
          String title = comic["title"];
          String epName = "";
          ImageFavoritesComic? tempComic = imageFavoritesComicList
              .firstWhereOrNull((e) => e.id == id && e.sourceKey == sourceKey);
          ImageFavorite curImageFavorite = ImageFavorite(
            page,
            "",
            null,
            "",
            id,
            ep,
            sourceKey,
            epName,
          );
          if (tempComic == null) {
            tempComic = ImageFavoritesComic(
              id,
              [],
              title,
              sourceKey,
              [],
              [],
              DateTime.now(),
              "",
              {},
              "",
              1,
            );
            tempComic.imageFavoritesEp = [
              ImageFavoritesEp("", ep, [curImageFavorite], epName, 1),
            ];
            imageFavoritesComicList.add(tempComic);
          } else {
            ImageFavoritesEp? tempEp = tempComic.imageFavoritesEp
                .firstWhereOrNull((e) => e.ep == ep);
            if (tempEp == null) {
              tempComic.imageFavoritesEp.add(
                ImageFavoritesEp("", ep, [curImageFavorite], epName, 1),
              );
            } else {
              // 如果已经有这个page了, 就不添加了
              if (tempEp.imageFavorites.firstWhereOrNull(
                    (e) => e.page == page,
                  ) ==
                  null) {
                tempEp.imageFavorites.add(curImageFavorite);
              }
            }
          }
        }
        for (var temp in imageFavoritesComicList) {
          ImageFavoriteManager().addOrUpdateOrDelete(
            temp,
            temp == imageFavoritesComicList.last,
          );
        }
      } catch (e, stack) {
        Log.error("Import Data", "Failed to import history: $e", stack);
      } finally {
        db.close();
      }
    }
  } finally {
    cacheDir.deleteIgnoreError(recursive: true);
  }
}
