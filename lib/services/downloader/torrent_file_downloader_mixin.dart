import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';

import '../../models/app_models.dart';
import '../network/timeout_retry.dart';

/// 种子文件下载通用逻辑混入
mixin TorrentFileDownloaderMixin {
  /// 下载种子文件并返回字节数据（用于本地中转）
  ///
  /// [dio] Dio实例，用于执行HTTP请求
  /// [url] 种子文件URL
  /// [siteConfig] 站点配置，用于在同源 Cookie 认证站点下载时附带登录态
  Future<List<int>> downloadTorrentFileCommon(
    Dio dio,
    String url, {
    SiteConfig? siteConfig,
  }) async {
    List<int> result;
    final isPigGo = siteConfig?.siteType == SiteType.piggo;
    final requestUrl = url.startsWith('##') ? url.substring(2) : url;

    try {
      final headers = <String, dynamic>{};
      if (_shouldAttachSiteCookie(requestUrl, siteConfig)) {
        headers['Cookie'] = siteConfig!.cookie!;
      }

      Future<Response<List<int>>> fetch() => dio.get<List<int>>(
        requestUrl,
        options: Options(
          responseType: ResponseType.bytes,
          followRedirects: true,
          maxRedirects: 5,
          headers: headers.isEmpty ? null : headers,
          validateStatus: (status) => status != null && status < 400,
        ),
      );
      // PigGo can debit site points when the file is pulled. If the response
      // times out, don't automatically repeat a GET that might already count.
      final response = isPigGo ? await fetch() : await retryOnTimeout(fetch);

      if (response.realUri.toString().contains('login') ||
          response.realUri.toString().contains('verify')) {
        throw Exception('下载请求被重定向到登录页，请检查 Cookie');
      }

      if (response.data != null) {
        result = response.data!;
      } else {
        throw Exception('Failed to download torrent file: empty response');
      }
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        throw Exception('Authentication failed when downloading torrent file');
      }

      if (e.response?.statusCode != null && e.response!.statusCode! >= 400) {
        throw HttpException(
          'HTTP ${e.response!.statusCode} when downloading torrent file',
        );
      }

      if (isPigGo) throw Exception('猪猪网下载失败，请先在站点确认是否已计次再重试');
      throw Exception('Failed to download torrent file: ${e.message}');
    } catch (e) {
      throw Exception('Failed to download torrent file: $e');
    }

    // DEBUG: 保存文件以供检查
    if (kDebugMode && !isPigGo) {
      try {
        if (Platform.isLinux) {
          final debugFile = File('/tmp/debug_ptmate.torrent');
          await debugFile.writeAsBytes(result);
          // ignore: avoid_print
          print(
            'DEBUG: Torrent file saved to ${debugFile.path}, size: ${result.length} bytes',
          );
        }

        if (result.isNotEmpty) {
          // 打印前100个字符，检查是否为HTML
          final prefix = String.fromCharCodes(result.take(100).toList());
          // ignore: avoid_print
          print('DEBUG: File content prefix: $prefix');
        }
      } catch (e) {
        // ignore: avoid_print
        print('DEBUG: Failed to save debug file: $e');
      }
    }

    return _requireTorrentBytes(result);
  }

  /// 站点 Cookie 失效时很多 PT 站照样回 200，只是内容是登录页/公告页。这种字节
  /// 直接交给下载器只会得到「decoding filedump failed」一类看不出根因的报错，
  /// 所以在中转这一步就拦下来，并把内容开头一起报出来。
  static List<int> _requireTorrentBytes(List<int> bytes) {
    if (bytes.isEmpty) {
      throw Exception('站点返回了空内容，未能取得种子文件');
    }
    // bencode 的顶层一定是字典，首字符是 'd'
    if (bytes.first != 0x64) {
      final code = bytes.first.toRadixString(16).padLeft(2, '0');
      throw Exception(
        '站点返回的不是种子文件（首字节 0x$code），通常是 Cookie 失效或被反爬拦截：'
        '${_printablePreview(bytes)}',
      );
    }
    return bytes;
  }

  static String _printablePreview(List<int> bytes) {
    final text = String.fromCharCodes(
      bytes.take(120).where((b) => b >= 0x20 && b < 0x7f),
    ).trim();
    return text.isEmpty ? '<无可读内容>' : text;
  }

  bool _shouldAttachSiteCookie(String url, SiteConfig? siteConfig) {
    if (siteConfig == null ||
        !siteConfig.siteType.usesCookieAuthentication ||
        siteConfig.cookie == null ||
        siteConfig.cookie!.isEmpty) {
      return false;
    }

    final requestUri = Uri.tryParse(url);
    final siteUri = Uri.tryParse(siteConfig.baseUrl);
    if (requestUri == null || siteUri == null) return false;

    // 避免把站点 Cookie 发送给下载链接中意外出现的第三方域名。
    return requestUri.host.isEmpty || requestUri.host == siteUri.host;
  }
}
