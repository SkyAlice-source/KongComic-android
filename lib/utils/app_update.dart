import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/log.dart';
import 'package:kong_comic/foundation/update_mirror.dart';
import 'package:kong_comic/network/app_dio.dart';
import 'package:kong_comic/network/file_downloader.dart';
import 'package:kong_comic/utils/io.dart';
import 'package:crypto/crypto.dart';
import 'package:kong_comic/utils/translations.dart';
import 'package:url_launcher/url_launcher_string.dart';

/// Raised when a download route stops delivering bytes.
///
/// This is not a user cancellation: nobody pressed anything. The pipeline
/// treats it as "this route is unusable, try the next one", which is what makes
/// automatic fallback off a blocked GitHub connection possible.
class UpdateStalledException implements Exception {
  const UpdateStalledException();

  @override
  String toString() => "Download stalled";
}

/// Raised when a route *is* delivering bytes, but far too slowly to be worth
/// waiting for (a throttled GitHub connection crawling at a few KB/s).
///
/// Kept separate from [UpdateStalledException] because it drives a different
/// recovery: if every route turns out slow, the pipeline goes back to the
/// fastest one and finishes without the speed guard instead of failing the
/// update outright.
class UpdateSlowRouteException implements Exception {
  const UpdateSlowRouteException(this.bytesPerSecond);

  final int bytesPerSecond;

  @override
  String toString() => "Download route too slow ($bytesPerSecond B/s)";
}

/// Whether a partially downloaded APK can keep going on a different mirror.
///
/// Every built-in mirror serves byte-identical content (they all proxy the same
/// GitHub asset, and the finished file is checked against the published
/// SHA-256), so the block layout written by one route stays valid on the next
/// one — as long as the remote reports the same total size and honors Range.
/// Keeping the bytes means "switch source" costs nothing instead of restarting
/// a 40 MB download from zero; ignoring this rule when it does not hold would
/// splice two different files together.
bool canResumeAcrossMirror({
  required bool supportsRange,
  required int? remoteSize,
  required int localSize,
}) {
  if (!supportsRange) return false;
  if (localSize <= 0) return false;
  if (remoteSize == null) {
    // Some Range-capable hosts omit Content-Range on the probe. Size equality
    // is what proves the bytes line up, and without it a resume could produce a
    // corrupt APK, so start over.
    return false;
  }
  return remoteSize == localSize;
}

/// Thrown when every configured download route failed.
class UpdateAllSourcesFailedException implements Exception {
  const UpdateAllSourcesFailedException(this.detail);

  final String detail;

  @override
  String toString() => "All download sources failed: $detail";
}

/// Thrown when the APK could not be fetched. Almost always a network problem
/// (GitHub is slow or resets connections regularly from mainland China).
class UpdateDownloadException implements Exception {
  final String reason;

  const UpdateDownloadException(this.reason);

  @override
  String toString() => "Update download failed: $reason";
}

/// Thrown when the download finished but the resulting file is not a complete
/// APK. Retrying usually helps; the partial file is deleted beforehand.
class UpdateVerifyException implements Exception {
  const UpdateVerifyException();

  @override
  String toString() => "Downloaded APK is corrupted";
}

/// Thrown when the download finished and the file looks like a complete APK
/// (valid ZIP magic + EOCD) but its SHA-256 digest does not match the value
/// published alongside the release. Indicates a corrupted or tampered download
/// that slipped past the cheap structural check. Re-downloading usually fixes
/// it, so the UI treats this the same as a structural failure (verify stage).
class UpdateHashException implements Exception {
  final String expected;
  final String actual;

  const UpdateHashException(this.expected, this.actual);

  @override
  String toString() => "APK SHA-256 mismatch (expected $expected, got $actual)";
}

/// Thrown when the APK is intact but the system installer refused to open it.
/// The download already succeeded, so retrying the download is pointless — the
/// UI offers a manual install path instead.
class UpdateInstallException implements Exception {
  final String reason;
  final String apkPath;

  const UpdateInstallException(this.reason, this.apkPath);

  /// The user still has to grant the "install unknown apps" permission for
  /// KongComic. Nothing is broken, they just need to flip a switch.
  bool get isPermissionIssue =>
      reason.contains("install_permission_required") ||
      reason.contains("Permission");

  @override
  String toString() => "Failed to launch the system installer: $reason";
}

/// The stage at which an in-app update failed.
///
/// Distinguishing these matters: "download" asks the user to retry or check
/// their network, while "install" means the APK is already sitting on disk and
/// re-downloading it accomplishes nothing. Merging them into a single "update
/// failed" message is what made a v1.3.3 install bug masquerade as broken
/// networking for weeks.
enum UpdateFailureStage { download, verify, install }

/// Map an update exception onto the [UpdateFailureStage] that produced it.
UpdateFailureStage updateFailureStage(Object e) {
  if (e is UpdateInstallException) return UpdateFailureStage.install;
  if (e is UpdateVerifyException || e is UpdateHashException) {
    return UpdateFailureStage.verify;
  }
  return UpdateFailureStage.download;
}

/// Describe the failure in the user's language, including what to do next.
String updateFailureMessage(Object e) {
  switch (updateFailureStage(e)) {
    case UpdateFailureStage.download:
      if (e is UpdateAllSourcesFailedException) {
        return "Every download source failed. Open the release page in your browser to update manually."
            .tl;
      }
      return "Download failed".tl;
    case UpdateFailureStage.verify:
      if (e is UpdateHashException) {
        return "The downloaded APK failed its security check (SHA-256 mismatch). Please download it again."
            .tl;
      }
      return "The downloaded file is incomplete. Please download it again.".tl;
    case UpdateFailureStage.install:
      final install = e is UpdateInstallException ? e : null;
      if (install != null && install.isPermissionIssue) {
        return 'KongComic needs the "Install unknown apps" permission. Allow it on the next screen, then try again.'
            .tl;
      }
      return "The update was downloaded but the system installer could not open it. Install it manually from the Download folder."
          .tl;
  }
}

/// Information about an available update.
class AppUpdateInfo {
  final String latestVersion;
  final String releaseNotes;
  final Map<String, String> abiDownloads;

  /// Expected SHA-256 (lowercase hex) per ABI key, published in the release
  /// notes as a hidden `<!-- sha256 ... -->` block by CI. Null for legacy
  /// releases that predate hash publishing; in that case verification is
  /// skipped so older updates keep working.
  final Map<String, String>? sha256;

  const AppUpdateInfo({
    required this.latestVersion,
    required this.releaseNotes,
    required this.abiDownloads,
    this.sha256,
  });

  /// Pick the download URL matching the current device ABI.
  /// Falls back to the first available asset if no exact ABI match.
  String? pickUrlForCurrentDevice(String? abi) {
    if (abiDownloads.isEmpty) return null;
    if (abi != null && abiDownloads.containsKey(abi)) {
      return abiDownloads[abi];
    }
    // Prefer the universal build over an arbitrary per-ABI one when the
    // device ABI has no matching asset (e.g. a release where split APKs
    // failed to upload).
    return abiDownloads['universal'] ?? abiDownloads.values.first;
  }

  /// Like [pickUrlForCurrentDevice] but returns the ABI key that was chosen
  /// (e.g. `arm64-v8a` or `universal`) so callers can look up the expected
  /// SHA-256. Returns null when no asset is available.
  String? pickAbiKeyForCurrentDevice(String? abi) {
    if (abiDownloads.isEmpty) return null;
    if (abi != null && abiDownloads.containsKey(abi)) return abi;
    if (abiDownloads.containsKey('universal')) return 'universal';
    return abiDownloads.keys.first;
  }
}

class AppUpdate {
  static const _releasesUrl =
      "https://api.github.com/repos/SkyAlice-source/KongComic-android/releases/latest";

  /// Fallback release notes shown when a GitHub release has no description
  /// body. Kept concise and version-agnostic (real releases ship a curated
  /// bilingual changelog via `changelogs/<version>.md`).
  /// 以前这里是「中文 + 英文」双语硬编码，英/日语言设备也会看到中文段落。
  /// 改为走翻译表，三语各自只显示一种语言。
  static String get _defaultReleaseNotes =>
      "This update includes bug fixes and UX improvements.".tl;

  /// Maximum number of retries for transient network failures.
  static const int _maxRetries = 2;

  /// How long a download may go without delivering anything before the
  /// pipeline gives up on the current route and hands over to the next mirror.
  ///
  /// A throttled GitHub connection often answers quickly and then crawls or
  /// freezes. Waiting for the socket timeout would burn minutes per route; this
  /// keeps each hopeless route to a few seconds.
  static const Duration kStallTimeout = Duration(seconds: 15);

  /// How long a route may run before its throughput is judged at all.
  ///
  /// TCP slow start on a 40 MB asset spends the first seconds ramping up; a
  /// route that has been going this long with no speed is genuinely slow.
  static const Duration kSlowRouteGrace = Duration(seconds: 20);

  /// A route delivering less than this is handed over to the next mirror.
  ///
  /// 48 KB/s means roughly 14 minutes for a 40 MB APK while a working mirror
  /// typically finishes in well under a minute — not worth waiting for.
  static const int kSlowRouteBytesPerSecond = 48 * 1024;

  /// Why the current route was abandoned, as an exception for the caller.
  static Object _routeAbortError(FileDownloaderHandle handle, int speed) {
    if (handle._canceled) return StateError("Download canceled by user");
    if (handle._slow) return UpdateSlowRouteException(speed);
    // A stalled route and an explicit "switch source" tap mean the same thing
    // to the pipeline: try the next mirror. Consume the tap here so the route
    // that gets abandoned does not keep aborting every later one.
    if (handle.switchPending) handle._consumeSwitch();
    return const UpdateStalledException();
  }

  /// Invisible per-language section delimiter used inside changelog files,
  /// e.g. `<!-- lang:zh -->`. Markdown renderers hide HTML comments, so the
  /// GitHub release web page still shows every section while the app only
  /// shows the one matching the device locale.
  ///
  /// The language code may contain a hyphen (`zh-Hant`), so `\w+` is not
  /// enough — matching only `zh` silently merged the Traditional Chinese
  /// section into the Simplified one and showed both to zh users.
  static final _langMarker = RegExp(r'<!--\s*lang:([\w-]+)\s*-->');

  /// Map a `<details>` `<summary>` label to a language code. The shipped
  /// changelog format uses localized summary text, not the `lang:` markers.
  static String? _summaryToLang(String summary) {
    final s = summary.trim();
    final lower = s.toLowerCase();
    if (lower == 'english' || lower == 'en') return 'en';
    if (s == '简体中文') return 'zh';
    if (s == '繁體中文' || s == '繁体中文') return 'zh-Hant';
    if (s == '日本語') return 'ja';
    return null;
  }

  /// Split a changelog body into per-language blocks keyed by language code.
  ///
  /// Supports both formats emitted by `changelogs/<version>.md`:
  ///  * `<!-- lang:xx -->` markers (the changelog template), and
  ///  * `<details><summary>Language</summary>…</details>` folding blocks (what
  ///    the GitHub release page shows, and what ships in the release body).
  ///
  /// Text before the first marker / details block is treated as the English
  /// (default) section, so English readers get English rather than a fallback.
  /// Returns an empty map only for legacy notes that use neither format, in
  /// which case the caller displays the whole body.
  static Map<String, String> _extractLangBlocks(String body) {
    final blocks = <String, String>{};

    // 1) `<!-- lang:xx -->` markers take precedence when present.
    final markerMatches = _langMarker.allMatches(body).toList();
    if (markerMatches.isNotEmpty) {
      final leadingEnd = markerMatches.first.start;
      final leading = body.substring(0, leadingEnd).trim();
      if (leading.isNotEmpty) blocks['en'] = _stripDetailsTags(leading);
      for (var i = 0; i < markerMatches.length; i++) {
        final m = markerMatches[i];
        final lang = m.group(1)!;
        final start = m.end;
        final end = i + 1 < markerMatches.length
            ? markerMatches[i + 1].start
            : body.length;
        blocks[lang] = _stripDetailsTags(body.substring(start, end));
      }
      return blocks;
    }

    // 2) `<details><summary>…</summary>…</details>` folding blocks (shipped).
    final detailsRe = RegExp(
      r'<details[^>]*>\s*<summary[^>]*>(.*?)</summary>([\s\S]*?)</details>',
    );
    final leadingEnd = detailsRe.firstMatch(body)?.start ?? body.length;
    final leading = body.substring(0, leadingEnd).trim();
    if (leading.isNotEmpty) blocks['en'] = _stripDetailsTags(leading);
    for (final m in detailsRe.allMatches(body)) {
      final lang = _summaryToLang(m.group(1)!);
      if (lang != null) blocks[lang] = _stripDetailsTags(m.group(2)!);
    }
    return blocks;
  }

  /// Extract published SHA-256 digests from the release body. CI appends a
  /// hidden HTML comment block (`<!-- sha256 ... -->`) listing one `<abi> <hex>`
  /// pair per asset. Parsing is independent of the localized changelog blocks
  /// so it never affects what the user sees in the update dialog.
  static Map<String, String>? _extractSha256(String body) {
    final m = RegExp(r'<!--\s*sha256\s*\n([\s\S]*?)-->').firstMatch(body);
    if (m == null) return null;
    final map = <String, String>{};
    for (final line in m.group(1)!.split('\n')) {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.length == 2 &&
          RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(parts[1])) {
        map[parts[0]] = parts[1].toLowerCase();
      }
    }
    return map.isEmpty ? null : map;
  }

  /// Remove the hidden `<!-- sha256 ... -->` block from a body so it never
  /// shows up in the in-app update notes (only matters for legacy changelogs
  /// that lack per-language markers; localized ones drop it already).
  static String _stripSha256(String body) => body
      .replaceAll(RegExp(r'<!--\s*sha256\s*[\s\S]*?-->', dotAll: true), '')
      .trim();

  /// Strip `<details>` / `</details>` / `<summary>…</summary>` folding tags
  /// from a changelog block. The GitHub release page uses these to collapse
  /// the Chinese / Japanese sections (English stays on top and expanded), but
  /// the in-app Markdown renderer would otherwise show the raw HTML tags.
  static String _stripDetailsTags(String s) {
    return s
        .replaceAll(RegExp(r'<details[^>]*>'), '')
        .replaceAll('</details>', '')
        .replaceAll(RegExp(r'<summary[^>]*>.*?</summary>', dotAll: true), '')
        .trim();
  }

  /// Pick the device locale's language code: zh-Hant / zh / ja / else en.
  ///
  /// Traditional Chinese used to fall into `zh`, so those users got the
  /// Simplified section. Script and region are both checked because Android
  /// reports zh_TW / zh_HK without an explicit script tag.
  static String _targetLang() {
    final locale = App.locale;
    final lc = locale.languageCode;
    if (lc == 'zh') {
      switch (locale.scriptCode) {
        case 'Hant':
          return 'zh-Hant';
        case 'Hans':
          return 'zh';
      }
      final country = locale.countryCode;
      if (country == 'TW' || country == 'HK' || country == 'MO') {
        return 'zh-Hant';
      }
      return 'zh';
    }
    if (lc == 'ja') return 'ja';
    return 'en';
  }

  /// Localize release notes to the device language. Falls back to English,
  /// then to the first non-empty block, then to the default notes.
  static String _localizeNotes(String body) {
    final cleaned = _stripSha256(body);
    final blocks = _extractLangBlocks(cleaned);
    if (blocks.isEmpty) {
      final whole = cleaned.trim();
      if (whole.isEmpty || _placeholderNotes.hasMatch(whole)) {
        return _defaultReleaseNotes;
      }
      return cleaned;
    }
    final target = _targetLang();
    final picked =
        blocks[target] ??
        blocks['en'] ??
        blocks.values.firstWhere((s) => s.trim().isNotEmpty, orElse: () => '');
    final trimmed = picked.trim();
    // CI used to fall back to a bare "Release 1.5.14" placeholder when the
    // changelog file was missing. Rendering that is worse than showing nothing:
    // it looks like the update notes failed to load. Treat it as empty.
    if (trimmed.isEmpty || _placeholderNotes.hasMatch(trimmed)) {
      return _defaultReleaseNotes;
    }
    return trimmed;
  }

  /// Matches the stand-in body older CI runs produced when
  /// `changelogs/v<version>.md` did not exist.
  static final _placeholderNotes = RegExp(r'^Release\s+v?\d+(?:\.\d+)*$');

  /// Helper: GET with simple retry for transient failures (timeout, 5xx).
  /// Dio throws [DioException] on timeout; we catch it and retry.
  static Future<Map<String, dynamic>> _fetchWithRetry(
    String url, {
    Duration timeout = const Duration(seconds: 10),
    int maxRetries = _maxRetries,
  }) async {
    for (var attempt = 0; attempt <= maxRetries; attempt++) {
      try {
        final res = await AppDio().get(
          url,
          options: Options(
            responseType: ResponseType.json,
            receiveTimeout: timeout,
            sendTimeout: timeout,
          ),
        );
        if (res.statusCode == 200 && res.data is Map) {
          return res.data as Map<String, dynamic>;
        }
        // Non-retryable status codes (client errors: 4xx)
        if (res.statusCode != null &&
            res.statusCode! >= 400 &&
            res.statusCode! < 500) {
          throw DioException(
            requestOptions: res.requestOptions,
            response: res,
            type: DioExceptionType.badResponse,
            message: "HTTP ${res.statusCode}",
          );
        }
        // Retry on 5xx
        if (attempt < maxRetries) {
          await Future.delayed(Duration(seconds: 1 << attempt)); // 1s, 2s
          continue;
        }
        throw DioException(
          requestOptions: res.requestOptions,
          response: res,
          type: DioExceptionType.badResponse,
          message: "HTTP ${res.statusCode} after $maxRetries retries",
        );
      } on DioException catch (e) {
        // Retry on timeout and connection errors; rethrow others immediately.
        final retryable =
            e.type == DioExceptionType.connectionTimeout ||
            e.type == DioExceptionType.sendTimeout ||
            e.type == DioExceptionType.receiveTimeout ||
            e.type == DioExceptionType.connectionError ||
            e.type == DioExceptionType.unknown;
        if (retryable && attempt < maxRetries) {
          await Future.delayed(Duration(seconds: 1 << attempt));
          continue;
        }
        rethrow;
      }
    }
    // Unreachable
    throw DioException(
      requestOptions: RequestOptions(path: url),
      type: DioExceptionType.unknown,
      message: "Request failed after $maxRetries retries",
    );
  }

  /// Ping the GitHub Releases API. Returns null if the network is reachable
  /// but there is no update, [AppUpdateInfo] if there is, or throws if the
  /// network itself is unavailable.
  ///
  /// The caller can use `try/catch` to distinguish "network unreachable"
  /// from "no update available" — that's how the UI decides between in-app
  /// download and falling back to the browser.
  static Future<AppUpdateInfo?> check() async {
    final data = await _fetchWithRetry(
      _releasesUrl,
      timeout: const Duration(seconds: 8),
    );
    return _parseRelease(data);
  }

  static bool _isNewerVersion(String candidate, String current) {
    final a = candidate.split(".");
    final b = current.split(".");
    for (var i = 0; i < a.length && i < b.length; i++) {
      final ai = int.tryParse(a[i]) ?? 0;
      final bi = int.tryParse(b[i]) ?? 0;
      if (ai > bi) return true;
      if (ai < bi) return false;
    }
    return false;
  }

  /// Shared release data parser used by [check].
  static AppUpdateInfo? _parseRelease(Map<String, dynamic> data) {
    final tag = (data["tag_name"] as String?) ?? "";
    final version = tag.startsWith("v") ? tag.substring(1) : tag;
    if (version.isEmpty) {
      throw Exception("Empty tag_name in release");
    }
    // Strip pre-release (-beta, -rc.1) and build metadata (+build123)
    final coreVersion = version.split(RegExp(r'[-+]')).first;
    if (!_isNewerVersion(coreVersion, App.appVersion)) {
      return null;
    }
    final body = (data["body"] as String?) ?? "";
    final releaseNotes = _localizeNotes(body);
    final assets = (data["assets"] as List?) ?? const [];
    final downloads = <String, String>{};
    String? universalUrl;
    for (final a in assets) {
      if (a is! Map) continue;
      final name = (a["name"] as String?) ?? "";
      final url = (a["browser_download_url"] as String?) ?? "";
      if (name.isEmpty || url.isEmpty) continue;
      if (!name.endsWith(".apk")) continue;
      var matchedAbi = false;
      for (final abi in const ["arm64-v8a", "armeabi-v7a", "x86_64"]) {
        if (name.contains(abi)) {
          downloads[abi] = url;
          matchedAbi = true;
          break;
        }
      }
      // Keep the universal APK as a fallback for devices whose ABI has no
      // dedicated asset.
      if (!matchedAbi && name.toLowerCase().contains("universal")) {
        universalUrl ??= url;
      }
    }
    if (universalUrl != null) {
      downloads['universal'] = universalUrl;
    }
    // Published integrity digests (null for legacy releases without them).
    final shaMap = _extractSha256(body);
    return AppUpdateInfo(
      latestVersion: coreVersion,
      releaseNotes: releaseNotes,
      abiDownloads: downloads,
      sha256: shaMap,
    );
  }

  /// 已下载 APK 的保存目录。放在持久化 data 目录（而非 cache），
  /// 避免被系统清理，让"错过安装弹窗后重装"成为可能。
  static Directory get updateDir =>
      Directory(FilePath.join(App.dataPath, "update"));

  /// 指定版本的 APK 完整路径。
  static String apkPath(String version) =>
      FilePath.join(updateDir.path, "KongComic-$version.apk");

  /// Stream-compute the SHA-256 of [file] without loading it fully into memory
  /// (release APKs are ~40 MB). Uses `package:crypto`.
  static Future<String> _sha256OfFile(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  /// 校验 APK 的完整性。除 ZIP 头 magic 外，还检查文件尾部是否存在
  /// End Of Central Directory (EOCD) 记录签名 `PK\x05\x06`。
  ///
  /// 仅靠 magic 头会在「下载失败残留的不完整 APK」上误判为有效
  /// （ZIP 头位于文件开头，部分下载的文件前 4 字节仍是 PK），导致二次
  /// 更新直接拿损坏文件去安装而必失败。EOCD 位于完整 ZIP 的尾部，
  /// 部分下载的文件必然缺失，因此能可靠区分「已下载完成」与「残留坏文件」。
  static bool _isValidApk(File apk) {
    if (!apk.existsSync()) return false;
    final size = apk.lengthSync();
    if (size < 4) return false;
    final raf = apk.openSync();
    try {
      final magic = raf.readSync(4);
      if (magic.length != 4 ||
          magic[0] != 0x50 ||
          magic[1] != 0x4B ||
          magic[2] != 0x03 ||
          magic[3] != 0x04) {
        return false;
      }
      // EOCD signature "PK\x05\x06" sits near the end of a complete ZIP/APK.
      const eocd = [0x50, 0x4B, 0x05, 0x06];
      final tailLen = size > 128 * 1024 ? 128 * 1024 : size;
      raf.setPositionSync(size - tailLen);
      final tail = raf.readSync(tailLen);
      for (var i = 0; i + 3 < tail.length; i++) {
        if (tail[i] == eocd[0] &&
            tail[i + 1] == eocd[1] &&
            tail[i + 2] == eocd[2] &&
            tail[i + 3] == eocd[3]) {
          return true;
        }
      }
      return false;
    } finally {
      raf.closeSync();
    }
  }

  /// 若本地已下载 [version] 的 APK（且校验通过），直接触发系统安装器。
  /// 返回 true 表示已触发安装；false 表示没有可用 APK，需要重新下载。
  ///
  /// 供两个入口复用：① 更新检查时跳过重复下载；② 更新完成通知被点击时
  /// 重新拉起安装器（解决"错过弹窗就得重下"的问题）。
  ///
  /// 抛 [UpdateInstallException] 表示 APK 完好但拉不起安装器 —— 这种情况下
  /// 重新下载毫无意义，必须让调用方知道失败发生在安装阶段。
  static Future<bool> tryInstallDownloaded(String version) async {
    final apk = File(apkPath(version));
    if (!_isValidApk(apk)) {
      // 清理损坏/残留的 APK，避免后续校验反复失败
      if (apk.existsSync()) {
        try {
          apk.deleteSync();
        } catch (e) {
          Log.warning("AppUpdate", "Failed to delete invalid cached APK: $e");
        }
      }
      return false;
    }
    final error = await App.installApk(apk.path);
    if (error != null) {
      throw UpdateInstallException(error, apk.path);
    }
    return true;
  }

  /// Manual escape hatch: copy the already-downloaded APK into the public
  /// Download folder and ask the system to install it from there. Used when
  /// [tryInstallDownloaded] fails, e.g. because a ROM blocks installs from an
  /// app-private directory.
  ///
  /// Returns `null` on success, otherwise the platform reason.
  static Future<String?> installFromDownloads(String version) async {
    final apk = File(apkPath(version));
    if (!_isValidApk(apk)) {
      throw const UpdateVerifyException();
    }
    return App.installApkFromDownloads(apk.path, "KongComic-$version.apk");
  }

  /// Core download-and-install logic for the direct GitHub asset URL.
  ///
  /// [slowGuard] enables abandoning a route that trickles bytes far below
  /// [kSlowRouteBytesPerSecond]. It stays off when only one route is available
  /// (a user-pinned mirror, or the last-resort retry): the alternative there is
  /// not "a faster mirror", it is "no update at all".
  static Future<void> _downloadAndInstallFromUrl(
    String url,
    String version, {
    required String? abi,
    String? expectedSha256,
    bool singleStream = false,
    bool slowGuard = false,
    void Function(double progress, int bytesPerSecond)? onProgress,
    FileDownloaderHandle? handle,
  }) async {
    final savePath = apkPath(version);
    // 注意：不在这里删除残留 APK / `.download` 断点状态文件。FileDownloader
    // 内部会自行处理——有效的断点状态用于断点续传（避免不稳网络反复从 0 重下），
    // 损坏或残缺的文件则由 `_prepareFile` + EOCD 守卫在下载前清理并全新下载。
    if (!updateDir.existsSync()) {
      updateDir.createSync(recursive: true);
    }

    final downloader = FileDownloader(
      url,
      savePath,
      singleStream: singleStream,
    );
    handle?.resetStall();
    if (handle != null) {
      handle._attach(downloader);
    }
    final completer = Completer<void>();
    final stream = downloader.start();
    StreamSubscription<DownloadingStatus>? sub;
    bool finished = false;
    // Fail fast instead of hanging: a route that stops delivering bytes (very
    // common when GitHub is throttled) must hand over to the next mirror rather
    // than sit at the same progress until the socket times out.
    var lastActivity = DateTime.now();
    void touch() => lastActivity = DateTime.now();
    touch();
    final routeStartedAt = DateTime.now();
    var lastSpeed = 0;
    var slowTicks = 0;
    final watchdog = Timer.periodic(const Duration(seconds: 2), (_) {
      if (completer.isCompleted) return;
      if (DateTime.now().difference(lastActivity) > kStallTimeout) {
        handle?.stall();
        return;
      }
      // A route that trickles bytes never trips the stall watchdog, yet a 40 MB
      // APK at a few KB/s is effectively broken. Give the connection a grace
      // period (TCP ramp-up is not slowness) and then hand the download over.
      if (!slowGuard || handle == null) return;
      if (DateTime.now().difference(routeStartedAt) < kSlowRouteGrace) return;
      if (lastSpeed < kSlowRouteBytesPerSecond) {
        slowTicks++;
        if (slowTicks >= 3) handle.slow();
      } else {
        slowTicks = 0;
      }
    });
    try {
      sub = stream.listen(
        (status) {
          touch();
          lastSpeed = status.bytesPerSecond;
          if (handle != null &&
              (handle._canceled ||
                  handle._stalled ||
                  handle._slow ||
                  handle.switchPending)) {
            downloader.stop();
            if (!completer.isCompleted) {
              completer.completeError(_routeAbortError(handle, lastSpeed));
            }
            return;
          }
          if (status.totalBytes > 0 && onProgress != null) {
            onProgress(
              status.downloadedBytes / status.totalBytes,
              status.bytesPerSecond,
            );
          }
          if (status.isFinished) {
            finished = true;
            if (!completer.isCompleted) completer.complete();
          }
        },
        onError: (e, s) {
          if (!completer.isCompleted) completer.completeError(e, s);
        },
        onDone: () {
          // The stream can close without any status event (the downloader was
          // stopped before it emitted anything). Never wait forever on it.
          if (completer.isCompleted) return;
          if (finished) {
            completer.complete();
          } else if (handle != null &&
              (handle._canceled ||
                  handle._stalled ||
                  handle._slow ||
                  handle.switchPending)) {
            completer.completeError(_routeAbortError(handle, lastSpeed));
          } else {
            completer.completeError(Exception("Download stopped unexpectedly"));
          }
        },
      );
      if (handle != null) {
        // Race the download against the cancel signal. The stream only reports
        // between chunks, so on a silent socket the update could keep running
        // for its whole receive timeout after the user pressed stop — which is
        // exactly why canceling used to need several taps.
        final completedNormally = await Future.any<bool>([
          completer.future.then((_) => true),
          handle.whenCanceled.then((_) => false),
        ]);
        if (!completedNormally) {
          await downloader.stop();
          throw StateError("Download canceled by user");
        }
      } else {
        await completer.future;
      }
    } on StateError {
      // User-initiated cancellation is not a failure.
      rethrow;
    } on UpdateStalledException {
      // Different route next time, please.
      rethrow;
    } on UpdateSlowRouteException {
      // Too slow to be worth waiting for; another mirror gets a turn.
      rethrow;
    } catch (e) {
      throw UpdateDownloadException(e.toString());
    } finally {
      watchdog.cancel();
      await sub?.cancel();
    }

    final apk = File(savePath);
    if (!_isValidApk(apk)) {
      throw const UpdateVerifyException();
    }
    if (expectedSha256 != null) {
      final actual = await _sha256OfFile(apk);
      final expected = expectedSha256.toLowerCase();
      if (actual != expected) {
        // The structural check passed but the digest does not, so the file is
        // corrupt/tampered. Delete it so a retry re-downloads cleanly instead
        // of re-verifying the same bad bytes.
        try {
          await apk.delete();
        } catch (e) {
          Log.warning("AppUpdate", "Failed to delete hash-mismatched APK: $e");
        }
        throw UpdateHashException(expected, actual);
      }
    }
    final error = await App.installApk(savePath);
    if (error != null) {
      throw UpdateInstallException(error, savePath);
    }
  }

  /// Drop APKs left over from earlier versions.
  ///
  /// Each installed update leaves a ~40 MB file behind and nothing ever removed
  /// them, so a long-lived install accumulated hundreds of megabytes of dead
  /// APKs. Called before a new download starts; the version being downloaded is
  /// never touched (its partial state may still be resumable).
  static Future<void> _cleanupOldApks(String keepVersion) async {
    // Cleanup is best-effort: it must never be the reason an update fails.
    try {
      if (!await updateDir.exists()) return;
      final keepName = "KongComic-$keepVersion.apk";
      final stale = <File>[];
      await for (final entity in updateDir.list()) {
        if (entity is! File) continue;
        final name = entity.name;
        if (!name.startsWith("KongComic-") ||
            !name.endsWith(".apk") ||
            name == keepName) {
          continue;
        }
        stale.add(entity);
      }
      for (final file in stale) {
        await file.deleteIgnoreError();
        await File("${file.path}.download").deleteIgnoreError();
      }
    } catch (e) {
      Log.error("AppUpdate", "Failed to clean up old APKs: $e", null);
    }
  }

  /// Download the APK in [info] matching [abi] and trigger the system
  /// installer. Reports progress via [onProgress]. Returns when the install
  /// intent has been dispatched.
  ///
  /// Only one update download may run at a time. A second call (for example the
  /// user taps "check for updates" again because the current one looks stuck)
  /// joins the running pipeline instead of starting a parallel one: two
  /// pipelines share the same temp file, split the available bandwidth and
  /// leave duplicate progress notifications behind, which is exactly what made
  /// slow downloads feel frozen and impossible to stop.
  ///
  /// Throws if no download URL is available, the download itself fails, or
  /// the install intent cannot be launched.
  static Future<void> downloadAndInstall(
    AppUpdateInfo info, {
    required String? abi,
    void Function(double progress, int bytesPerSecond)? onProgress,
    void Function(UpdateMirror mirror)? onMirrorChanged,
    FileDownloaderHandle? handle,
    UpdateMirror? mirror,
  }) {
    final running = _activeDownload;
    if (running != null) {
      // A plain request joins the pipeline in flight: two pipelines would share
      // the same temp file and split the bandwidth.
      if (mirror == null) return running;
      // A pinned request while another pipeline runs means "switch source":
      // stop the old one first, then start the new one. Never run both.
      _activeHandle?.cancel();
      return running.catchError((_) {}).then(
        (_) => downloadAndInstall(
          info,
          abi: abi,
          onProgress: onProgress,
          onMirrorChanged: onMirrorChanged,
          handle: handle,
          mirror: mirror,
        ),
      );
    }
    final future = _downloadAndInstallInternal(
      info,
      abi: abi,
      onProgress: onProgress,
      onMirrorChanged: onMirrorChanged,
      handle: handle,
      pinnedMirror: mirror,
    );
    _activeDownload = future;
    _activeVersion = info.latestVersion;
    return future.whenComplete(() {
      // Only the pipeline that registered itself may clear the slot, so a
      // quickly-started retry never has its own guard wiped by its predecessor.
      if (identical(_activeDownload, future)) {
        _activeDownload = null;
        _activeHandle = null;
        _activeVersion = null;
      }
    });
  }

  /// The pipeline currently running, if any. See [downloadAndInstall].
  static Future<void>? _activeDownload;
  static FileDownloaderHandle? _activeHandle;
  static String? _activeVersion;

  /// True while an update APK is being downloaded or installed.
  static bool get isDownloading => _activeDownload != null;

  /// Version currently being downloaded, or null when idle.
  static String? get downloadingVersion => _activeVersion;

  /// Stop the in-flight update download. Both the in-app dialog and the
  /// notification shade's Cancel action route here, so there is always an exit
  /// even when the background path (no dialog) is the one running.
  ///
  /// Completes once the pipeline has actually unwound, so the caller can tell
  /// the user "canceled" truthfully — and so a second "check for updates" tap
  /// does not land on a pipeline that is still shutting down and answer
  /// "already downloading" again.
  static Future<void> cancelActiveDownload() async {
    final handle = _activeHandle;
    handle?.cancel();
    final running = _activeDownload;
    if (running == null) return;
    try {
      // Cancel aborts the HTTP layer immediately, so this is normally instant.
      // The cap only exists so a wedged platform install call cannot hang the
      // caller forever.
      await running.timeout(const Duration(seconds: 4));
    } catch (_) {
      // Cancellation (or the timeout) is not an error worth reporting here.
    }
  }

  /// Ask the running pipeline to abandon the current route and continue on the
  /// next mirror, keeping the bytes already downloaded. Used by the
  /// notification's "switch source" action.
  static void switchActiveDownload() => _activeHandle?.requestSwitch();

  /// Whether [e] is the "the user pressed cancel" signal rather than a real
  /// failure. Callers must not report a cancellation as a download error.
  static bool isCancellation(Object e) =>
      e is StateError && e.toString().toLowerCase().contains("canceled");

  static Future<void> _downloadAndInstallInternal(
    AppUpdateInfo info, {
    required String? abi,
    void Function(double progress, int bytesPerSecond)? onProgress,
    void Function(UpdateMirror mirror)? onMirrorChanged,
    FileDownloaderHandle? handle,
    UpdateMirror? pinnedMirror,
    bool allowSlow = false,
  }) async {
    // The background (notification driven) path downloads without a UI to
    // cancel it, so it hands over no handle.
    final effectiveHandle = handle ?? FileDownloaderHandle();
    // Publish the handle before anything can block. It used to be published
    // only once the first route started, so a cancel arriving while the
    // pipeline resolved a cached APK or probed a mirror found nothing and
    // silently did nothing — the "I had to tap cancel several times" symptom.
    _activeHandle = effectiveHandle;
    if (effectiveHandle.isCanceled) {
      throw StateError("Download canceled by user");
    }
    // 复用已下载的同版本 APK：错过安装弹窗后无需重复下载，直接再次拉起安装器。
    if (await tryInstallDownloaded(info.latestVersion)) {
      return;
    }
    if (effectiveHandle.isCanceled) {
      throw StateError("Download canceled by user");
    }
    await _cleanupOldApks(info.latestVersion);
    final url = info.pickUrlForCurrentDevice(abi);
    if (url == null) {
      throw Exception("No APK asset found in the latest release");
    }
    // Verify the downloaded bytes against the digest published with the release
    // (null for legacy releases → skip). Keyed by the ABI we actually chose.
    final key = info.pickAbiKeyForCurrentDevice(abi);
    String? expected;
    if (key != null) {
      final map = info.sha256;
      if (map != null) expected = map[key];
    }

    final routes = pinnedMirror != null
        ? [pinnedMirror]
        : UpdateMirrorPreference.rotation();
    // Handing a slow route over only makes sense when another route exists:
    // with a single one (a pinned mirror, or the last-resort retry) the
    // alternative is not "faster", it is "no update at all".
    final slowGuard = routes.length > 1 && !allowSlow;
    Object? lastError;
    String? lastDetail;
    final peakSpeed = <String, int>{};

    for (final mirror in routes) {
      if (effectiveHandle.isCanceled) {
        throw StateError("Download canceled by user");
      }
      onMirrorChanged?.call(mirror);
      final target = mirror.apply(url);
      try {
        final probe = await probeMirror(
          mirror,
          url,
          cancelToken: effectiveHandle.cancelToken,
        );
        if (effectiveHandle.isCanceled) {
          throw StateError("Download canceled by user");
        }
        if (!probe.ok) {
          throw UpdateDownloadException(probe.error ?? "Unreachable");
        }
        if (lastError != null) {
          // Keep the bytes already on disk when this route serves the same file
          // over Range — switching mirrors then costs nothing instead of
          // restarting a 40 MB download from zero. Otherwise start clean:
          // splicing bytes from two different servers yields an APK that only
          // fails later, at the SHA-256 check.
          final localSize = await _partialSize(info.latestVersion);
          if (!canResumeAcrossMirror(
            supportsRange: probe.supportsRange,
            remoteSize: probe.size,
            localSize: localSize,
          )) {
            await _resetPartial(info.latestVersion);
          }
        }
        await _downloadAndInstallFromUrl(
          target,
          info.latestVersion,
          abi: abi,
          expectedSha256: expected,
          singleStream: !probe.supportsRange,
          slowGuard: slowGuard,
          onProgress: (p, speed) {
            if (speed > (peakSpeed[mirror.id] ?? 0)) {
              peakSpeed[mirror.id] = speed;
            }
            onProgress?.call(p, speed);
          },
          handle: effectiveHandle,
        );
        UpdateMirrorPreference.markWorking(mirror.id);
        return;
      } catch (e, s) {
        if (effectiveHandle.isCanceled) rethrow;
        // The APK was fully downloaded *and* passed its SHA-256 check through
        // this route — only the system installer refused to open it. The route
        // itself is fine, so remember it and let the UI offer manual install
        // instead of redownloading the same bytes from another mirror.
        if (e is UpdateInstallException) {
          UpdateMirrorPreference.markWorking(mirror.id);
          rethrow;
        }
        lastError = e;
        lastDetail = "${mirror.name}: $e";
        if (kDebugMode) {
          Log.error("AppUpdate", "Update via ${mirror.name} failed: $e", s);
        }
      }
    }

    // Every route was merely slow — nothing failed outright. Rather than
    // failing the update, go back to the fastest one and let it finish without
    // the speed guard.
    if (!allowSlow &&
        routes.length > 1 &&
        lastError is UpdateSlowRouteException) {
      final best = _fastestRoute(routes, peakSpeed);
      if (best != null) {
        return _downloadAndInstallInternal(
          info,
          abi: abi,
          onProgress: onProgress,
          onMirrorChanged: onMirrorChanged,
          handle: effectiveHandle,
          pinnedMirror: best,
          allowSlow: true,
        );
      }
    }

    if (routes.length <= 1 && lastError != null) {
      // A pinned route must surface its own failure (including cancellations
      // and stalls), otherwise the UI cannot tell "user pressed stop" from
      // "network died".
      throw lastError is UpdateDownloadException
          ? lastError
          : UpdateDownloadException(lastError.toString());
    }
    throw UpdateAllSourcesFailedException(lastDetail ?? "unknown error");
  }

  /// The route that actually moved bytes fastest, or null when none did.
  ///
  /// Used as the last-resort retry after every mirror has been deemed too
  /// slow: resuming the least-bad one still beats failing the update.
  static UpdateMirror? _fastestRoute(
    List<UpdateMirror> routes,
    Map<String, int> peakSpeed,
  ) {
    UpdateMirror? best;
    var bestSpeed = 0;
    for (final mirror in routes) {
      final speed = peakSpeed[mirror.id] ?? 0;
      if (speed > bestSpeed) {
        bestSpeed = speed;
        best = mirror;
      }
    }
    return best;
  }

  /// Bytes already downloaded for [version], or 0 when there is nothing on disk.
  static Future<int> _partialSize(String version) async {
    try {
      final apk = File(apkPath(version));
      if (!await apk.exists()) return 0;
      return await apk.length();
    } catch (_) {
      return 0;
    }
  }

  /// Delete the partially downloaded APK and its resume state.
  static Future<void> _resetPartial(String version) async {
    final apk = File(apkPath(version));
    await apk.deleteIgnoreError();
    await File("${apk.path}.download").deleteIgnoreError();
  }

  /// The APK asset URL of the newest release, regardless of whether it is an
  /// update for this install. Used by the mirror tester, which needs a real
  /// file to fetch but has no pending update to hang it on.
  static Future<String?> latestAssetUrl() async {
    final data = await _fetchWithRetry(
      _releasesUrl,
      timeout: const Duration(seconds: 8),
    );
    final assets = (data["assets"] as List?) ?? const [];
    for (final a in assets) {
      if (a is! Map) continue;
      final url = (a["browser_download_url"] as String?) ?? "";
      final name = (a["name"] as String?) ?? "";
      if (name.endsWith(".apk") && url.isNotEmpty) return url;
    }
    return null;
  }

  /// Open the releases page in the user's default browser. Used as the
  /// fallback path when the GitHub API is unreachable from the user's
  /// network.
  static Future<void> openReleasePageInBrowser() async {
    final url = "https://github.com/SkyAlice-source/KongComic-android/releases";
    if (!await launchUrlString(url, mode: LaunchMode.externalApplication)) {
      throw Exception("Could not open $url");
    }
  }

  /// Quietly swallow exceptions and only log them — useful for fire-and-forget
  /// side effects from UI callbacks.
  static void safeLog(Object error, [StackTrace? stack]) {
    if (kDebugMode) {
      Log.error("AppUpdate", error.toString(), stack);
    }
  }
}

/// A lightweight handle that lets the UI control an in-flight download.
/// Pass an instance into [AppUpdate.downloadAndInstall] and call [cancel]
/// when the user dismisses the dialog.
class FileDownloaderHandle {
  FileDownloader? _downloader;

  bool _canceled = false;

  /// Set by the pipeline's stall watchdog, not by the user. A stalled download
  /// must not be reported as a cancellation: nobody pressed stop, the route
  /// simply stopped delivering bytes.
  bool _stalled = false;

  /// Set by the slow-route watchdog: bytes are arriving, just hopelessly
  /// slowly. Treated like a stall (move on to the next mirror) but remembered
  /// separately so the pipeline can fall back to the fastest route.
  bool _slow = false;

  /// Counts "switch source" taps. Compared against [_switchHandled] instead of
  /// being a plain bool: a tap can land while the route is still being probed,
  /// and a bool would be wiped by [resetStall] before the route starts — the
  /// tap would look ignored, which is the exact complaint this feature fixes.
  int _switchRequests = 0;
  int _switchHandled = 0;

  /// Cancels the requests the pipeline makes outside a [FileDownloader] —
  /// mainly the mirror probes, which can each sit for up to 8 s. Canceled only
  /// by [cancel]; a new attempt always uses a new handle.
  final CancelToken cancelToken = CancelToken();

  final Completer<void> _cancelCompleter = Completer<void>();

  /// Completes the moment [cancel] is called.
  ///
  /// The download loop listens for this instead of only checking [_canceled]
  /// between chunks, so pressing "Cancel" ends the pipeline immediately even
  /// when the current chunk is stuck on a silent socket.
  Future<void> get whenCanceled => _cancelCompleter.future;

  bool get isCanceled => _canceled;

  bool get isStalled => _stalled;

  bool get isSlow => _slow;

  /// Whether a "switch source" tap is still waiting for a route to act on it.
  bool get switchPending => _switchRequests > _switchHandled;

  /// Marks the pending switch as served by the route that just aborted.
  void _consumeSwitch() => _switchHandled = _switchRequests;

  void _attach(FileDownloader downloader) {
    _downloader = downloader;
    // Cancel (or switch) may land while a probe is still running, i.e. before
    // anything was attached. Without this the freshly created downloader would
    // start behind the user's back and the pipeline would look like it
    // ignored the tap.
    if (_canceled || switchPending) downloader.stop();
  }

  /// Stop the in-flight download. Safe to call multiple times.
  void cancel() {
    if (_canceled) return;
    _canceled = true;
    if (!_cancelCompleter.isCompleted) _cancelCompleter.complete();
    if (!cancelToken.isCancelled) cancelToken.cancel("Update canceled");
    _downloader?.stop();
  }

  /// Abandon the current download so the next mirror can take over. Unlike
  /// [cancel] this leaves [isCanceled] false, so the UI keeps showing progress
  /// instead of silently closing.
  void stall() {
    if (_canceled || _stalled) return;
    _stalled = true;
    _downloader?.stop();
  }

  /// Abandon a route that is delivering bytes far too slowly.
  void slow() {
    if (_canceled || _slow) return;
    _slow = true;
    _downloader?.stop();
  }

  /// Ask the pipeline to move to another mirror right now, keeping the
  /// download (and its partial bytes) alive.
  void requestSwitch() {
    if (_canceled) return;
    _switchRequests++;
    _downloader?.stop();
  }

  /// Clear the per-route flags before a new route starts.
  ///
  /// [_switchRequests] is intentionally left alone: see [switchPending].
  void resetStall() {
    _stalled = false;
    _slow = false;
  }
}
