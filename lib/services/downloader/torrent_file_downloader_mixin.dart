import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';

import '../../models/app_models.dart';
import '../../utils/download_url_utils.dart';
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
    // 相对路径（download.php?id=...、/dl/...）、重复 ## 标记、HTML 转义残留
    // 都在这里统一处理，避免把 scheme 为空的地址当成直链去校验。
    final normalized = DownloadUrlUtils.normalize(
      url,
      baseUrl: siteConfig?.baseUrl,
    );
    final requestUrl = normalized.url;
    final originalSuffix = normalized.original.trim().isEmpty
        ? ''
        : '（原始地址：${DownloadUrlUtils.truncateForError(normalized.original)}）';

    // 本地中转必须真的能 GET 到 .torrent：空地址说明站点没配置/没取到下载链接，
    // 磁力链接则根本没有文件可拉，必须交给下载器自己处理。
    if (requestUrl.isEmpty) {
      throw Exception('下载地址为空，请检查站点 downloadUrl 配置或重新获取下载链接');
    }
    if (normalized.isMagnet) {
      throw Exception(
        '下载地址不是 http(s) 直链（magnet），无法本地中转或保存为种子文件；'
        '磁力链接请关闭「本地中转」并交给下载器直接添加$originalSuffix',
      );
    }
    final parsed = DownloadUrlUtils.tryParseHttpUri(requestUrl);
    if (parsed == null) {
      final rawScheme = Uri.tryParse(requestUrl)?.scheme.toLowerCase() ?? '';
      throw Exception(
        '下载地址不是 http(s) 直链（${rawScheme.isEmpty ? '无法解析' : rawScheme}），'
        '无法本地中转；磁力链接请关闭「本地中转」后重试$originalSuffix',
      );
    }
    if (parsed.host.isEmpty) {
      throw Exception(
        '下载地址缺少主机名，请检查站点 downloadUrl 配置：$requestUrl$originalSuffix',
      );
    }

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
      throw Exception(
        'Failed to download torrent file: ${_describeDioError(e)}',
      );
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

  /// Dio 在 socket/TLS/非法 URL/重定向环等底层失败时不会填 [DioException.message]，
  /// 只取 message 会得到「...: null」。把类型、主机和底层异常一起带出来。
  static String _describeDioError(DioException e) {
    final parts = <String>['type=${e.type.name}'];
    final host = e.requestOptions.uri.host;
    if (host.isNotEmpty) {
      parts.add('host=$host');
    }
    final detail = (e.message ?? e.error?.toString())?.trim();
    if (detail != null && detail.isNotEmpty) {
      parts.add(detail);
    }
    return parts.join(', ');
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
