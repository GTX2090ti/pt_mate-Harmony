import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';

import '../../models/app_models.dart';
import '../../utils/download_url_utils.dart';
import '../../utils/sensitive_data_redactor.dart';
import '../logging/log_file_service.dart';
import '../network/timeout_retry.dart';
import '../api/api_exceptions.dart';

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
    if (siteConfig?.requiresReauthorization == true) {
      throw const SiteAuthenticationException(
        message: SiteConfig.cbgReauthorizationMessage,
      );
    }
    List<int> result;
    final isPigGo = siteConfig?.siteType == SiteType.piggo;
    // 相对路径（download.php?id=...、/dl/...）、重复 ## 标记、HTML 转义残留
    // 都在这里统一处理，避免把 scheme 为空的地址当成直链去校验。
    final normalized = DownloadUrlUtils.normalize(
      url,
      baseUrl: siteConfig?.baseUrl,
    );
    final requestUrl = normalized.url;
    // 报错文案会一路冒到 UI、通知与本地日志（release 下 print/logger 也会落盘），
    // 因此原始地址必须先打码再截断，不能把带 passkey 的地址原样带出去。
    final originalSuffix = normalized.original.trim().isEmpty
        ? ''
        : '（原始地址：${_maskedForError(normalized.original)}）';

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
    // 整行文本/含空白的内容不是地址：直接报「无法解析」，不要拼成伪 URL 去
    // 请求（站点必然回 404，反而掩盖真正原因）。
    final parsed = DownloadUrlUtils.looksLikeUrl(requestUrl)
        ? DownloadUrlUtils.tryParseHttpUri(requestUrl)
        : null;
    if (parsed == null) {
      final rawScheme = Uri.tryParse(requestUrl)?.scheme.toLowerCase() ?? '';
      throw Exception(
        '下载地址不是 http(s) 直链（${rawScheme.isEmpty ? '无法解析' : rawScheme}），'
        '无法本地中转；磁力链接请关闭「本地中转」后重试$originalSuffix',
      );
    }
    if (parsed.host.isEmpty) {
      throw Exception(
        '下载地址缺少主机名，请检查站点 downloadUrl 配置：'
        '${_maskedForError(requestUrl)}$originalSuffix',
      );
    }

    final headers = <String, dynamic>{};
    final cookieAttached = _shouldAttachSiteCookie(requestUrl, siteConfig);
    if (cookieAttached) {
      headers['Cookie'] = siteConfig!.cookie!;
    }
    // 部分 NexusPHP 站点对 download.php 做防盗链，缺 Referer 会 404/403。
    // 只对同站请求添加，避免把站点地址泄露给第三方下载域名。
    final siteBaseUri = Uri.tryParse(siteConfig?.baseUrl ?? '');
    final sameSite =
        siteBaseUri != null &&
        siteBaseUri.host.isNotEmpty &&
        _sameSiteHost(parsed.host, siteBaseUri.host);
    final refererAttached = sameSite;
    if (sameSite) {
      headers['Referer'] = siteConfig!.baseUrl;
      headers['Accept'] =
          'application/x-bittorrent,application/octet-stream,*/*';
    }

    try {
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
      final diagnostics = _describeDownloadFailure(
        requestUri: e.requestOptions.uri,
        response: e.response,
        cookieAttached: cookieAttached,
        refererAttached: refererAttached,
      );
      // 写进本地日志文件/远程日志面板：下次用户只贴一句报错也能定位。
      try {
        LogFileService.instance.append(
          '[下载] 种子中转失败 status=${e.response?.statusCode ?? '-'} $diagnostics',
        );
      } catch (_) {
        // 日志失败不影响下载流程
      }

      if (e.response?.statusCode == 401) {
        throw Exception(
          'Authentication failed when downloading torrent file（$diagnostics）',
        );
      }

      if (e.response?.statusCode != null && e.response!.statusCode! >= 400) {
        throw HttpException(
          'HTTP ${e.response!.statusCode} when downloading torrent file'
          '（$diagnostics）',
        );
      }

      if (isPigGo) throw Exception('猪猪网下载失败，请先在站点确认是否已计次再重试');
      throw Exception(
        'Failed to download torrent file: ${_describeDioError(e)}'
        '（$diagnostics）',
      );
    } catch (e) {
      throw Exception(
        'Failed to download torrent file: ${SensitiveDataRedactor.redact(e.toString())}',
      );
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

  /// 报错文案里的地址统一先打码再截断：截断前打码才能保证 passkey 不残留。
  static String _maskedForError(String value) =>
      DownloadUrlUtils.truncateForError(DownloadUrlUtils.maskSensitive(value));

  /// 失败诊断：最终请求地址（敏感参数打码）、实际落点、Cookie 与重定向次数。
  static String _describeDownloadFailure({
    required Uri requestUri,
    Response<dynamic>? response,
    required bool cookieAttached,
    required bool refererAttached,
  }) {
    final maskedRequest = DownloadUrlUtils.maskSensitive(requestUri.toString());
    final realUri = response?.realUri;
    final maskedFinal = realUri == null
        ? null
        : DownloadUrlUtils.maskSensitive(realUri.toString());
    final parts = <String>['url=$maskedRequest'];
    if (maskedFinal != null && maskedFinal != maskedRequest) {
      parts.add('final=$maskedFinal');
    }
    parts.add('cookie=${cookieAttached ? 'yes' : 'no'}');
    parts.add('referer=${refererAttached ? 'yes' : 'no'}');
    parts.add('redirects=${response?.redirects.length ?? 0}');
    return parts.join(', ');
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
      parts.add(SensitiveDataRedactor.redact(detail));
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
    // 站点常同时给 www 与非 www 的下载地址，Cookie 按 Domain 生效，
    // 仅因 www 前缀不同就漏带会让 PT 站直接 404 或跳到登录页。
    return requestUri.host.isEmpty ||
        _sameSiteHost(requestUri.host, siteUri.host);
  }

  static String _normalizeHost(String host) {
    final lower = host.toLowerCase();
    return lower.startsWith('www.') ? lower.substring(4) : lower;
  }

  static bool _sameSiteHost(String a, String b) =>
      a.isNotEmpty && b.isNotEmpty && _normalizeHost(a) == _normalizeHost(b);
}
