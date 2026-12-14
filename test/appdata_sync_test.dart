import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/appdata.dart';

void main() {
  late Directory tempDir;
  late Map<String, dynamic> prevValues;
  late List<String> prevSearchHistory;

  const trackedKeys = [
    'proxy',
    'webdav',
    'deviceId',
    'authorizationRequired',
    'theme_mode',
    'language',
    'readerMode',
    'disableSyncFields',
    'dataVersion',
  ];

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('kongcomic_appdata_test_');
    prevValues = {for (final k in trackedKeys) k: appdata.settings[k]};
    prevSearchHistory = List<String>.from(appdata.searchHistory);
    App.dataPath = tempDir.path;
  });

  tearDown(() async {
    // 等待异步 saveData 落盘完成，避免删目录时冲突
    await Future<void>.delayed(const Duration(milliseconds: 50));
    for (final entry in prevValues.entries) {
      appdata.settings[entry.key] = entry.value;
    }
    appdata.searchHistory = prevSearchHistory;
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('appdata.syncData 脱敏与版本归一化', () {
    test('内置设备字段（webdav/proxy/deviceId 等）不会被远端覆盖', () {
      appdata.settings['proxy'] = 'local-proxy:7890';
      appdata.settings['webdav'] = ['dav-local', 'user', 'secret'];
      appdata.settings['deviceId'] = 'local-device-id';
      appdata.settings['authorizationRequired'] = true;

      appdata.syncData({
        'settings': {
          'proxy': 'remote-proxy:8080',
          'webdav': ['dav-remote', 'x', 'y'],
          'deviceId': 'remote-device-id',
          'authorizationRequired': false,
          'theme_mode': 'dark',
        },
        'searchHistory': ['one piece', 'berserk'],
      }, false);

      expect(appdata.settings['proxy'], 'local-proxy:7890');
      expect(appdata.settings['webdav'], ['dav-local', 'user', 'secret']);
      expect(appdata.settings['deviceId'], 'local-device-id');
      expect(appdata.settings['authorizationRequired'], isTrue);
      expect(appdata.settings['theme_mode'], 'dark');
      expect(appdata.searchHistory, ['one piece', 'berserk']);
    });

    test('自定义 disableSyncFields 指定的字段不会被覆盖', () {
      appdata.settings['disableSyncFields'] = 'theme_mode, language';
      appdata.settings['theme_mode'] = 'amoled';
      appdata.settings['language'] = 'zh_CN';

      appdata.syncData({
        'settings': {
          'theme_mode': 'light',
          'language': 'en',
          'readerMode': 'continuousTopToBottom',
        },
        'searchHistory': <String>[],
      }, false);

      expect(appdata.settings['theme_mode'], 'amoled');
      expect(appdata.settings['language'], 'zh_CN');
      expect(appdata.settings['readerMode'], 'continuousTopToBottom');
    });

    test('dataVersion 支持将 double 与字符串归一化为 int，非法值回退为 0', () {
      appdata.syncData({
        'settings': {'dataVersion': 12.0},
      }, false);
      expect(appdata.settings['dataVersion'], 12);
      expect(appdata.settings['dataVersion'], isA<int>());

      appdata.syncData({
        'settings': {'dataVersion': '42'},
      }, false);
      expect(appdata.settings['dataVersion'], 42);

      appdata.syncData({
        'settings': {'dataVersion': 'corrupted'},
      }, false);
      expect(appdata.settings['dataVersion'], 0);
    });
  });
}
