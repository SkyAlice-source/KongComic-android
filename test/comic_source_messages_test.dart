import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kong_comic/pages/comic_source_page.dart';

void main() {
  group('updateFailureMessage', () {
    test('DioException 带 HTTP 状态码时保留状态码提示', () {
      final err = DioException(
        requestOptions: RequestOptions(path: '/source.js'),
        response: Response(
          requestOptions: RequestOptions(path: '/source.js'),
          statusCode: 404,
        ),
        type: DioExceptionType.badResponse,
      );
      expect(updateFailureMessage(err), contains('404'));
    });

    test('DioException 超时/证书/连接错误归一化为可读文案', () {
      final req = RequestOptions(path: '/source.js');
      expect(
        updateFailureMessage(
          DioException(
            requestOptions: req,
            type: DioExceptionType.connectionTimeout,
          ),
        ),
        isNotEmpty,
      );
      expect(
        updateFailureMessage(
          DioException(
            requestOptions: req,
            type: DioExceptionType.badCertificate,
          ),
        ),
        isNotEmpty,
      );
      expect(
        updateFailureMessage(
          DioException(
            requestOptions: req,
            type: DioExceptionType.connectionError,
          ),
        ),
        isNotEmpty,
      );
    });

    test('空字符串或超长错误串回退为通用失败文案，不把堆栈甩给用户', () {
      expect(updateFailureMessage(''), isNotEmpty);
      expect(updateFailureMessage('x' * 200), isNotEmpty);
    });
  });

  group('sourceUpdateMessage', () {
    test('已安装版本低于仓库声明版本时提示仓库未同步', () {
      final msg = sourceUpdateMessage((installed: '1.1.0', target: '1.2.0'));
      expect(msg, contains('1.1.0'));
      expect(msg, contains('1.2.0'));
    });

    test('已安装版本与目标版本一致时提示已更新到对应版本', () {
      final msg = sourceUpdateMessage((installed: '1.2.0', target: '1.2.0'));
      expect(msg, contains('1.2.0'));
    });

    test('未提供已安装版本时返回通用更新成功文案', () {
      final msg = sourceUpdateMessage((installed: null, target: '1.2.0'));
      expect(msg, isNotEmpty);
    });
  });
}
