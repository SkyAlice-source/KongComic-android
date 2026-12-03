import 'dart:convert';
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:kong_comic/utils/data_sync.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/log.dart';
import 'package:kong_comic/pages/comic_source_page.dart';
import 'package:kong_comic/init.dart';
import 'package:kong_comic/foundation/follow_updates.dart';
import 'package:kong_comic/foundation/favorites.dart';

void cliPrint(Map<String, dynamic> data) {
  print('[CLI PRINT] ${jsonEncode(data)}');
}

Future<void> runHeadlessMode(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (args.contains('--ignore-disheadless-log')) {
    Log.isMuted = true;
  }
  if (Platform.isLinux || Platform.isMacOS) {
    Directory.current = Platform.environment['HOME']!;
  }
  // The first arg is '--headless', so we look at the next ones.
  var commandIndex = args.indexOf('--headless') + 1;
  if (commandIndex >= args.length) {
    cliPrint({
      'status': 'error',
      'message': 'No command provided for headless mode.',
    });
    exit(1);
  }

  // Need to initialize the app for some features to work
  await init();

  var command = args[commandIndex];
  var subCommand = (commandIndex + 1 < args.length)
      ? args[commandIndex + 1]
      : null;

  switch (command) {
    case 'webdav':
      if (subCommand == 'up') {
        cliPrint({'status': 'running', 'message': 'Uploading WebDAV data...'});
        await DataSync().uploadData();
        cliPrint({'status': 'success', 'message': 'Upload complete.'});
      } else if (subCommand == 'down') {
        cliPrint({
          'status': 'running',
          'message': 'Downloading WebDAV data...',
        });
        await DataSync().downloadData();
        cliPrint({'status': 'success', 'message': 'Download complete.'});
      } else {
        cliPrint({
          'status': 'error',
          'message': 'Invalid webdav command. Use "up" or "down".',
        });
        exit(1);
      }
      break;
    case 'updatescript':
      if (subCommand == 'all') {
        cliPrint({
          'status': 'running',
          'message': 'Checking for comic source script updates...',
        });
        await ComicSourcePage.checkComicSourceUpdate();
        var updates = ComicSourceManager().availableUpdates;
        if (updates.isEmpty) {
          cliPrint({'status': 'success', 'message': 'No updates found.'});
        } else {
          var total = updates.length;
          var current = 0;
          var errors = 0;
          var updated = 0;
          cliPrint({
            'status': 'running',
            'message': 'Updating all comic source scripts...',
            'data': {'total': total, 'current': 0, 'updated': 0, 'errors': 0},
          });
          for (var key in updates.keys) {
            var source = ComicSource.find(key);
            if (source != null) {
              current++;
              var data = {
                'current': current,
                'total': total,
                'source': {
                  'key': source.key,
                  'name': source.name,
                  'version': source.version,
                  'url': source.url,
                },
              };
              try {
                // reloadNow=false：批量的话不再每个源都重解析全部脚本一次。
                await ComicSourcePage.update(source, false, false);
                updated++;
                cliPrint({
                  'status': 'running',
                  'message': 'Progress',
                  'data': data,
                });
              } catch (e) {
                errors++;
                cliPrint({
                  'status': 'running',
                  'message': 'ProgressError',
                  'data': {...data, 'error': e.toString()},
                });
              }
            }
          }
          // 上面每个源都跳过了 reload，这里补一次统一重建。
          try {
            await ComicSourceManager().reload();
          } catch (e, s) {
            Log.error("Reload comic source", e, s);
          }
          cliPrint({
            'status': 'success',
            'message': 'All scripts updated.',
            'data': {'total': total, 'updated': updated, 'errors': errors},
          });
        }
      } else {
        cliPrint({
          'status': 'error',
          'message': 'Invalid updatescript command. Use "all".',
        });
        exit(1);
      }
      break;
    case 'updatesubscribe':
      cliPrint({
        'status': 'running',
        'message': 'Updating subscribed comics...',
      });
      final folders = getEffectiveFollowFolders();
      if (folders.isEmpty) {
        cliPrint({
          'status': 'error',
          'message': 'Follow updates folder is not configured.',
        });
        exit(1);
      }

      for (final folder in folders) {
        var updateIndex = args.indexOf('--update-comic-by-id-type');
        if (updateIndex != -1) {
          var id = args[updateIndex + 1];
          var type = args[updateIndex + 2];
          var comics = LocalFavoritesManager().getComicsWithUpdatesInfo(folder);
          // 裸 firstWhere 会在「收藏已被删掉 / 通知带回的 id 过期」时抛
          // StateError，把整轮追更检查打断（同一循环里后面的文件夹也一并跳过）。
          // 这类情况属于正常的并发变更，跳过即可。
          final matches = comics.where(
            (c) => c.id == id && c.type.sourceKey == type,
          );
          if (matches.isEmpty) {
            Log.warning(
              "Headless",
              "Comic $id@$type not found in folder $folder, skip",
            );
            continue;
          }
          var comic = matches.first;

          var result = await updateComic(comic, folder);

          Map<String, dynamic> data = {
            'current': 1,
            'total': 1,
            'comic': {
              'id': comic.id,
              'name': comic.name,
              'coverUrl': comic.coverPath,
              'author': comic.author,
              'type': comic.type.sourceKey,
              'updateTime': comic.updateTime,
              'tags': comic.tags,
            },
          };

          var message = 'Progress';
          if (result.errorMessage != null) {
            message = 'ProgressError';
            data['error'] = result.errorMessage;
          }

          cliPrint({'status': 'running', 'message': message, 'data': data});

          cliPrint({
            'status': 'running',
            'message': 'Update check complete.',
            'data': {
              'total': 1,
              'updated': result.updated ? 1 : 0,
              'errors': result.errorMessage != null ? 1 : 0,
            },
          });

          await Future.delayed(const Duration(milliseconds: 500));
          var json = await getUpdatedComicsAsJson(folder);
          cliPrint({
            'status': result.errorMessage != null ? 'error' : 'success',
            'message': 'Updated comics list.',
            'data': jsonDecode(json),
          });
        } else {
          int total = 0;
          int updated = 0;
          int errors = 0;
          await for (var progress in updateFolder(folder, true)) {
            total = progress.total;
            updated = progress.updated;
            errors = progress.errors;
            Map<String, dynamic> data = {
              'current': progress.current,
              'total': progress.total,
            };
            if (progress.comic != null) {
              data['comic'] = {
                'id': progress.comic!.id,
                'name': progress.comic!.name,
                'coverUrl': progress.comic!.coverPath,
                'author': progress.comic!.author,
                'type': progress.comic!.type.sourceKey,
                'updateTime': progress.comic!.updateTime,
                'tags': progress.comic!.tags,
              };
            }
            var message = 'Progress';
            if (progress.errorMessage != null) {
              message = 'ProgressError';
              data['error'] = progress.errorMessage;
            }
            cliPrint({'status': 'running', 'message': message, 'data': data});
          }
          cliPrint({
            'status': 'running',
            'message': 'Update check complete.',
            'data': {'total': total, 'updated': updated, 'errors': errors},
          });
          await Future.delayed(const Duration(milliseconds: 500));
          var json = await getUpdatedComicsAsJson(folder);
          cliPrint({
            'status': errors > 0 ? 'error' : 'success',
            'message': 'Updated comics list.',
            'data': jsonDecode(json),
          });
        }
      }
      break;
    default:
      cliPrint({'status': 'error', 'message': 'Unknown command: $command'});
      exit(1);
  }

  // Exit after command execution
  exit(0);
}
