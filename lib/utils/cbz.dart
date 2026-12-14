import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_7zip/flutter_7zip.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/comic_type.dart';
import 'package:kong_comic/foundation/local.dart';
import 'package:kong_comic/utils/ext.dart';
import 'package:kong_comic/utils/file_type.dart';
import 'package:kong_comic/utils/io.dart';
import 'package:zip_flutter/zip_flutter.dart';

class ComicMetaData {
  final String title;

  final String author;

  final List<String> tags;

  final List<ComicChapter>? chapters;

  /// Total image count across all chapters. Used to write `PageCount` and
  /// the per-image `Pages` entries in ComicInfo.xml so readers like
  /// Komga / CDisplay Ex / Kavita know which page is the cover.
  final int? pageCount;

  Map<String, dynamic> toJson() => {
    'title': title,
    'author': author,
    'tags': tags,
    'chapters': chapters?.map((e) => e.toJson()).toList(),
  };

  ComicMetaData.fromJson(Map<String, dynamic> json)
    : title = json['title'],
      author = json['author'],
      tags = List<String>.from(json['tags']),
      pageCount = null,
      chapters = json['chapters'] == null
          ? null
          : List<ComicChapter>.from(
              json['chapters'].map((e) => ComicChapter.fromJson(e)),
            );

  ComicMetaData({
    required this.title,
    required this.author,
    required this.tags,
    this.chapters,
    this.pageCount,
  });
}

class ComicChapter {
  final String title;

  final int start;

  final int end;

  Map<String, dynamic> toJson() => {'title': title, 'start': start, 'end': end};

  ComicChapter.fromJson(Map<String, dynamic> json)
    : title = json['title'],
      start = json['start'],
      end = json['end'];

  ComicChapter({required this.title, required this.start, required this.end});
}

/// Comic Book Archive. Currently supports CBZ, ZIP and 7Z formats.
abstract class CBZ {
  static Future<FileType> checkType(File file) async {
    var header = <int>[];
    await for (var bytes in file.openRead()) {
      header.addAll(bytes);
      if (header.length >= 32) break;
    }
    return detectFileType(header);
  }

  static Future<void> extractArchive(File file, Directory out) async {
    var fileType = await checkType(file);
    if (fileType.mime == 'application/zip') {
      await ZipFile.openAndExtractAsync(file.path, out.path, 4);
    } else if (fileType.mime == "application/x-7z-compressed") {
      await SZArchive.extractIsolates(file.path, out.path, 4);
    } else {
      throw Exception('Unsupported archive type');
    }
  }

  static Future<LocalComic> import(File file) async {
    var cache = Directory(FilePath.join(App.cachePath, 'cbz_import'));
    if (cache.existsSync()) cache.deleteSync(recursive: true);
    cache.createSync();
    await extractArchive(file, cache);
    var f = cache.listSync();
    if (f.length == 1 && f.first is Directory) {
      cache = f.first as Directory;
    }
    var metaDataFile = File(FilePath.join(cache.path, 'metadata.json'));
    ComicMetaData? metaData;
    if (metaDataFile.existsSync()) {
      try {
        metaData = ComicMetaData.fromJson(
          jsonDecode(metaDataFile.readAsStringSync()),
        );
      } catch (e) {
        debugPrint('Failed to parse CBZ metadata.json, falling back to filename: $e');
      }
    }
    metaData ??= ComicMetaData(
      title: file.name.substring(0, file.name.lastIndexOf('.')),
      author: "",
      tags: [],
    );
    var old = LocalManager().findByName(metaData.title);
    if (old != null) {
      throw Exception('Comic with name ${metaData.title} already exists');
    }
    var files = <File>[];
    // Recursively collect images from all subdirectories
    void collectImages(Directory dir) {
      for (var entity in dir.listSync()) {
        if (entity is File) {
          var ext = entity.path.split('.').last;
          if (['jpg', 'jpeg', 'png', 'webp', 'gif', 'jpe'].contains(ext)) {
            files.add(entity);
          }
        } else if (entity is Directory) {
          collectImages(entity);
        }
      }
    }

    collectImages(cache);
    if (files.isEmpty) {
      cache.deleteSync(recursive: true);
      throw Exception('No images found in the archive');
    }
    files.sort((a, b) {
      var aName = a.basenameWithoutExt;
      var bName = b.basenameWithoutExt;
      var aIndex = int.tryParse(aName);
      var bIndex = int.tryParse(bName);
      if (aIndex != null && bIndex != null) {
        return aIndex.compareTo(bIndex);
      } else {
        return a.path.compareTo(b.path);
      }
    });
    var coverFile = files.firstWhereOrNull(
      (element) =>
          element.path.endsWith('cover.${element.path.split('.').last}'),
    );
    if (coverFile != null) {
      files.remove(coverFile);
    } else {
      coverFile = files.first;
    }
    Map<String, String>? cpMap;
    var dest = Directory(
      FilePath.join(LocalManager().path, sanitizeFileName(metaData.title)),
    );
    dest.createSync();
    coverFile.copyMem(FilePath.join(dest.path, 'cover.${coverFile.extension}'));
    if (metaData.chapters == null) {
      for (var i = 0; i < files.length; i++) {
        var src = files[i];
        var dst = File(
          FilePath.join(dest.path, '${i + 1}.${src.path.split('.').last}'),
        );
        await src.copyMem(dst.path);
      }
    } else {
      dest.createSync();
      var chapters = <String, List<File>>{};
      for (var chapter in metaData.chapters!) {
        chapters[chapter.title] = files.sublist(chapter.start - 1, chapter.end);
      }
      int chapterIdx = 0;
      cpMap = <String, String>{};
      for (var chapter in chapters.entries) {
        cpMap[chapterIdx.toString()] = chapter.key;
        var chapterDir = Directory(
          FilePath.join(dest.path, chapterIdx.toString()),
        );
        chapterDir.createSync();
        for (var j = 0; j < chapter.value.length; j++) {
          var src = chapter.value[j];
          var dst = File(
            FilePath.join(
              chapterDir.path,
              '${j + 1}.${src.path.split('.').last}',
            ),
          );
          await src.copyMem(dst.path);
        }
        chapterIdx++;
      }
    }
    var comic = LocalComic(
      id: LocalManager().findValidId(ComicType.local),
      title: metaData.title,
      subtitle: metaData.author,
      tags: metaData.tags,
      comicType: ComicType.local,
      directory: dest.name,
      chapters: ComicChapters.fromJsonOrNull(cpMap),
      downloadedChapters: cpMap?.keys.toList() ?? [],
      cover: 'cover.${coverFile.extension}',
      createdAt: DateTime.now(),
    );
    await cache.delete(recursive: true);
    return comic;
  }

  static Future<File> export(
    LocalComic comic,
    String outFilePath, {
    void Function(int current, int total)? onProgress,
    List<String>? selectedChapters,
  }) async {
    var cache = Directory(FilePath.join(App.cachePath, 'cbz_export'));
    if (cache.existsSync()) cache.deleteSync(recursive: true);
    cache.createSync(recursive: true);
    List<ComicChapter>? chapters;
    int pageCount = 0;
    if (comic.chapters == null) {
      var images = await LocalManager().getImages(comic.id, comic.comicType, 1);
      pageCount = images.length;
      int i = 1;
      for (var image in images) {
        var src = File(image.replaceFirst('file://', ''));
        if (!src.existsSync()) continue;
        var width = images.length.toString().length;
        var dstName =
            '${i.toString().padLeft(width, '0')}.${src.path.split('.').last}';
        var dst = File(FilePath.join(cache.path, dstName));
        await src.copyMem(dst.path);
        onProgress?.call(i, pageCount);
        i++;
      }
    } else {
      chapters = [];
      var allImages = <String>[];
      final targetChapters = selectedChapters ?? comic.downloadedChapters;
      for (var c in targetChapters) {
        final chapterName = comic.chapters![c] ?? c;
        List<String> images;
        try {
          images = await LocalManager().getImages(
            comic.id,
            comic.comicType,
            c,
          );
        } catch (_) {
          // 部分章节目录在磁盘上缺失时跳过，不让整本导出中断。
          continue;
        }
        if (images.isEmpty) continue;
        final startPage = allImages.length + 1;
        allImages.addAll(images);
        chapters.add(
          ComicChapter(
            title: chapterName,
            start: startPage,
            end: allImages.length,
          ),
        );
      }
      if (allImages.isEmpty) {
        cache.deleteIgnoreError(recursive: true);
        throw Exception('No local images found to export');
      }
      pageCount = allImages.length;
      int i = 1;
      for (var image in allImages) {
        var src = File(image.replaceFirst('file://', ''));
        if (!src.existsSync()) continue;
        var width = allImages.length.toString().length;
        var dstName =
            '${i.toString().padLeft(width, '0')}.${src.path.split('.').last}';
        var dst = File(FilePath.join(cache.path, dstName));
        await src.copyMem(dst.path);
        onProgress?.call(i, pageCount);
        i++;
      }
    }
    final metaData = ComicMetaData(
      title: comic.title,
      author: comic.subtitle,
      tags: comic.tags,
      chapters: chapters,
      pageCount: pageCount,
    );
    await File(
      FilePath.join(cache.path, 'metadata.json'),
    ).writeAsString(jsonEncode(metaData));
    await File(
      FilePath.join(cache.path, 'ComicInfo.xml'),
    ).writeAsString(_buildComicInfoXml(metaData));
    var cbz = File(outFilePath);
    if (cbz.existsSync()) cbz.deleteSync();
    await _compress(cache.path, cbz.path);
    cache.deleteSync(recursive: true);
    return cbz;
  }

  static String _buildComicInfoXml(ComicMetaData data) {
    final buffer = StringBuffer();
    buffer.writeln('<?xml version="1.0" encoding="utf-8"?>');
    buffer.writeln(
      '<ComicInfo xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">',
    );

    buffer.writeln('  <Title>${_escapeXml(data.title)}</Title>');
    buffer.writeln('  <Series>${_escapeXml(data.title)}</Series>');

    if (data.author.isNotEmpty) {
      buffer.writeln('  <Writer>${_escapeXml(data.author)}</Writer>');
    }

    if (data.tags.isNotEmpty) {
      var tags = data.tags;
      if (tags.length > 5) {
        tags = tags.sublist(0, 5);
      }
      buffer.writeln('  <Genre>${_escapeXml(tags.join(', '))}</Genre>');
    }

    final now = DateTime.now();
    buffer.writeln('  <Year>${now.year}</Year>');
    buffer.writeln('  <Manga>Yes</Manga>');
    buffer.writeln('  <BlackAndWhite>No</BlackAndWhite>');
    buffer.writeln('  <LanguageISO>zh</LanguageISO>');

    // Build <Pages> block so Komga / CDisplay Ex / Kavita know which image
    // is the cover instead of assuming 001.jpg. Image index is 1-based.
    final pageCount = data.pageCount ?? 0;
    if (pageCount > 0) {
      buffer.writeln('  <PageCount>$pageCount</PageCount>');
      buffer.writeln('  <Pages>');
      for (var i = 1; i <= pageCount; i++) {
        final type = i == 1 ? 'FrontCover' : 'Story';
        buffer.writeln('    <Page Image="$i" Type="$type" />');
      }
      buffer.writeln('  </Pages>');
    }

    buffer.writeln('</ComicInfo>');
    return buffer.toString();
  }

  static String _escapeXml(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static _compress(String src, String dst) async {
    await ZipFile.compressFolderAsync(src, dst, 4);
  }
}
