part of 'local.dart';

extension LocalManagerDownloads on LocalManager {
  bool isDownloading(String id, ComicType type) {
    return downloadingTasks.any(
      (element) => element.id == id && element.comicType == type,
    );
  }

  Future<Directory> findValidDirectory(
    String id,
    ComicType type,
    String name,
  ) async {
    var comic = find(id, type);
    if (comic != null) {
      return Directory(FilePath.join(path, comic.directory));
    }
    const comicDirectoryMaxLength = 80;
    if (name.length > comicDirectoryMaxLength) {
      name = name.substring(0, comicDirectoryMaxLength);
    }
    var dir = findValidDirectoryName(path, name);
    return Directory(FilePath.join(path, dir)).create().then((value) => value);
  }

  /// Resume the head of the queue.
  ///
  /// A task that failed keeps `isError == true` and stays at the head.
  /// Resuming it blindly would retry it forever and starve every task added
  /// after it — the queue would look alive while nothing progresses. So push
  /// a failed head task to the tail (the user can still retry it manually)
  /// before starting the next one.
  void _resumeHead() {
    if (_isMigrating) return;
    if (downloadingTasks.isEmpty) return;
    if (downloadingTasks.first.isError && downloadingTasks.length > 1) {
      final failed = downloadingTasks.removeAt(0);
      downloadingTasks.add(failed);
      _notify();
      saveCurrentDownloadingTasks();
    }
    // Only auto-start the head when the user did not pause it and it is not in
    // an error state. `isPaused` is intentionally *not* used here: it is
    // `!_isRunning`, so a freshly queued task reports `paused` and would never
    // start. `pausedByUser` records an explicit user pause instead.
    final head = downloadingTasks.firstOrNull;
    if (head != null && !head.pausedByUser && !head.isError) {
      head.resume();
    }
  }

  void completeTask(DownloadTask task) {
    add(task.toLocalComic());
    downloadingTasks.remove(task);
    lastTaskCompleted = true;
    _notify();
    saveCurrentDownloadingTasks();
    // 迁移期间不允许自动放行下一个任务（否则它会往正在被清空的旧目录写）。
    _resumeHead();
  }

  void removeTask(DownloadTask task) {
    downloadingTasks.remove(task);
    lastTaskCompleted = false;
    _notify();
    saveCurrentDownloadingTasks();
  }

  void moveToFirst(DownloadTask task) {
    // 空队列（任务刚完成/被取消）时 `.first` 抛 StateError；任务已不在队列里
    // 时 remove 空转 + insert 会把它「复活」并重新持久化。
    if (downloadingTasks.isEmpty || !downloadingTasks.contains(task)) return;
    if (identical(downloadingTasks.first, task)) return;
    var shouldResume = !downloadingTasks.first.isPaused;
    downloadingTasks.first.pause();
    downloadingTasks.remove(task);
    downloadingTasks.insert(0, task);
    _notify();
    saveCurrentDownloadingTasks();
    if (shouldResume && !_isMigrating) {
      // The task was explicitly moved to the front, so start it even if it
      // previously failed.
      downloadingTasks.first.resume();
    }
  }

  Future<void> saveCurrentDownloadingTasks() async {
    // Implement mutex lock to prevent concurrent writes
    while (_saveTasksLock != null) {
      await _saveTasksLock!.future;
    }
    _saveTasksLock = Completer();

    try {
      var tasks = downloadingTasks.map((e) => e.toJson()).toList();
      await File(
        FilePath.join(App.dataPath, 'downloading_tasks.json'),
      ).writeAsString(jsonEncode(tasks));
    } finally {
      _saveTasksLock!.complete();
      _saveTasksLock = null;
    }
  }

  void restoreDownloadingTasks() {
    var file = File(FilePath.join(App.dataPath, 'downloading_tasks.json'));
    if (!file.existsSync()) return;
    List<dynamic> entries;
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! List) {
        // 结构不对（被同步覆盖成 Map / 半截写入）：保留文件便于排查，
        // 不要一声不响地删掉整个队列。
        Log.error("LocalManager", "Unexpected downloading tasks format");
        return;
      }
      entries = decoded;
    } catch (e, s) {
      Log.error("LocalManager", "Failed to read downloading tasks: $e", s);
      return;
    }
    // 逐条容错：以前任意一条脏数据就会让整个 for 抛异常，外层 catch 直接
    // file.delete() —— 所有排队任务一起消失，用户无法恢复。
    for (final e in entries) {
      if (e is! Map) continue;
      try {
        final task = DownloadTask.fromJson(Map<String, dynamic>.from(e));
        if (task != null) downloadingTasks.add(task);
      } catch (err, s) {
        Log.error("LocalManager", "Skip broken downloading task: $err", s);
      }
    }
    // 崩溃/休眠恢复后自动续传：把队列从队头逐个放行（尊重 pausedByUser
    // 与 isError 规则）。之前这里只 restore 不 resume，导致重启后所有
    // 下载卡在「已暂停」，必须手动点恢复——这正是拷贝漫画式「休眠恢复
    // 自动续传」要补的体验缺口。
    kickDownloadQueue();
  }

  /// 唤醒下载队列：从队头开始自动续传，遵守 [_DownloadTask.pausedByUser] 与
  /// [DownloadTask.isError] 规则（见 [_resumeHead]）。
  ///
  /// 崩溃恢复与设备从休眠/后台唤醒时各调用一次即可。
  /// [ImagesDownloadTask.resume] 自带 `_isRunning` 守卫，对正在跑的任务重复
  /// 调用不会产生副作用。
  void kickDownloadQueue() => _resumeHead();

  /// Get all comics in a category
  List<LocalComic> getComicsByCategory(String category, LocalSortType sort) {
    var allComics = getComics(sort);
    var categories = appdata.settings['comicCategories'] as Map? ?? {};
    var comicIds = (categories[category] as List? ?? [])
        .map((e) => e.toString())
        .toSet();
    return allComics.where((c) => comicIds.contains(c.id)).toList();
  }

  /// Add a comic to a category
  void addToCategory(String comicId, String category) {
    var categories = Map<String, dynamic>.from(
      appdata.settings['comicCategories'] as Map? ?? {},
    );
    var list = List<String>.from(categories[category] as List? ?? []);
    if (!list.contains(comicId)) {
      list.add(comicId);
    }
    categories[category] = list;
    appdata.settings['comicCategories'] = categories;
    appdata.saveData();
    _notifyLibraryChanged();
  }

  /// Remove a comic from a category
  void removeFromCategory(String comicId, String category) {
    var categories = Map<String, dynamic>.from(
      appdata.settings['comicCategories'] as Map? ?? {},
    );
    var list = List<String>.from(categories[category] as List? ?? []);
    list.remove(comicId);
    if (list.isEmpty) {
      categories.remove(category);
    } else {
      categories[category] = list;
    }
    appdata.settings['comicCategories'] = categories;
    appdata.saveData();
    _notifyLibraryChanged();
  }

  /// Get all category names
  List<String> getCategories() {
    var categories = appdata.settings['comicCategories'] as Map? ?? {};
    return categories.keys.cast<String>().toList();
  }

  /// Rename a category
  void renameCategory(String oldName, String newName) {
    var categories = Map<String, dynamic>.from(
      appdata.settings['comicCategories'] as Map? ?? {},
    );
    categories[newName] = categories[oldName];
    categories.remove(oldName);
    appdata.settings['comicCategories'] = categories;
    appdata.saveData();
    _notifyLibraryChanged();
  }

  /// Delete a category
  void deleteCategory(String name) {
    var categories = Map<String, dynamic>.from(
      appdata.settings['comicCategories'] as Map? ?? {},
    );
    categories.remove(name);
    appdata.settings['comicCategories'] = categories;
    appdata.saveData();
    _notifyLibraryChanged();
  }

  /// Get categories for a specific comic
  List<String> getComicCategories(String comicId) {
    var categories = appdata.settings['comicCategories'] as Map? ?? {};
    var result = <String>[];
    for (var entry in categories.entries) {
      if ((entry.value as List).contains(comicId)) {
        result.add(entry.key);
      }
    }
    return result;
  }

  void addTask(DownloadTask task) {
    downloadingTasks.add(task);
    _notify();
    saveCurrentDownloadingTasks();
    // 迁移期间新任务保持暂停，等迁移结束后由 _resumePausedTasks 统一放行。
    _resumeHead();
  }

  void deleteComic(LocalComic c, [bool removeFileOnDisk = true]) {
    if (removeFileOnDisk) {
      // 用 baseDir 而不是 join(path, directory)：导入外部漫画时 directory
      // 存的是绝对路径，join 会拼出一个不存在的嵌套路径，文件永远删不掉。
      var dir = Directory(c.baseDir);
      dir.deleteIgnoreError(recursive: true);
    }
    // Deleting a local comic means that it's no longer available, thus both favorite and history should be deleted.
    if (c.comicType == ComicType.local) {
      if (HistoryManager().find(c.id, c.comicType) != null) {
        HistoryManager().remove(c.id, c.comicType);
      }
      var folders = LocalFavoritesManager().find(c.id, c.comicType);
      for (var f in folders) {
        LocalFavoritesManager().deleteComicWithId(f, c.id, c.comicType);
      }
    }
    remove(c.id, c.comicType);
    _notify();
  }

  void deleteComicChapters(LocalComic c, List<String> chapters) {
    if (chapters.isEmpty) {
      return;
    }
    var newDownloadedChapters = c.downloadedChapters
        .where((e) => !chapters.contains(e))
        .toList();
    if (newDownloadedChapters.isNotEmpty) {
      _db.execute(
        'UPDATE comics SET downloadedChapters = ? WHERE id = ? AND comic_type = ?;',
        [jsonEncode(newDownloadedChapters), c.id, c.comicType.value],
      );
    } else {
      _db.execute('DELETE FROM comics WHERE id = ? AND comic_type = ?;', [
        c.id,
        c.comicType.value,
      ]);
    }
    var shouldRemovedDirs = <Directory>[];
    for (var chapter in chapters) {
      var dir = Directory(
        FilePath.join(c.baseDir, LocalManager.getChapterDirectoryName(chapter)),
      );
      if (dir.existsSync()) {
        shouldRemovedDirs.add(dir);
      }
    }
    if (shouldRemovedDirs.isNotEmpty) {
      LocalManager._deleteDirectories(shouldRemovedDirs);
    }
    _notify();
  }

  void batchDeleteComics(
    List<LocalComic> comics, [
    bool removeFileOnDisk = true,
    bool removeFavoriteAndHistory = true,
  ]) {
    if (comics.isEmpty) {
      return;
    }

    var shouldRemovedDirs = <Directory>[];
    _db.execute('BEGIN TRANSACTION;');
    try {
      for (var c in comics) {
        if (removeFileOnDisk) {
          var dir = Directory(c.baseDir);
          if (dir.existsSync()) {
            shouldRemovedDirs.add(dir);
          }
        }
        _db.execute('DELETE FROM comics WHERE id = ? AND comic_type = ?;', [
          c.id,
          c.comicType.value,
        ]);
      }
    } catch (e, s) {
      Log.error("LocalManager", "Failed to batch delete comics: $e", s);
      _db.execute('ROLLBACK;');
      return;
    }
    _db.execute('COMMIT;');

    var comicIDs = comics.map((e) => ComicID(e.comicType, e.id)).toList();

    if (removeFavoriteAndHistory) {
      LocalFavoritesManager().batchDeleteComicsInAllFolders(comicIDs);
      HistoryManager().batchDeleteHistories(comicIDs);
    }

    _notify();

    if (removeFileOnDisk) {
      LocalManager._deleteDirectories(shouldRemovedDirs);
    }
  }
}
