import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';

import '../../models/app_models.dart';
import '../../models/anidb_info.dart';
import '../../utils/format.dart';
import '../../utils/sensitive_data_redactor.dart';
import 'site_adapter.dart';
import 'api_exceptions.dart';
import '../site_config_service.dart';
import 'base_web_adapter.dart';

import 'package:dio/dio.dart';
import 'package:beautiful_soup_dart/beautiful_soup.dart';

import 'dart:convert';
import 'dart:io';
import '../logging/log_file_service.dart';
import 'nexusphp_helper.dart';
import 'external_subtitle_detector.dart';
import 'html_extractor.dart';
import 'torrent_extractor.dart';
import 'web_adapter.dart';

/// 参数对象，用于 Isolate 搜索解析
class ParseSearchParams {
  final String html;
  final Map<String, dynamic> searchConfig;
  final Map<String, dynamic> totalPagesConfig;
  final Map<String, String> discountMapping;
  final Map<String, String> tagMapping;
  final String baseUrl;
  final String passKey;
  final String userId;
  final int pageNumber;
  final int pageSize;

  ParseSearchParams({
    required this.html,
    required this.searchConfig,
    required this.totalPagesConfig,
    required this.discountMapping,
    required this.tagMapping,
    required this.baseUrl,
    required this.passKey,
    required this.userId,
    required this.pageNumber,
    required this.pageSize,
  });
}

/// 解析结果对象
class ParsedTorrentResult {
  final List<TorrentItem> items;
  final int totalPages;
  final List<String> logs;

  ParsedTorrentResult({
    required this.items,
    required this.totalPages,
    this.logs = const [],
  });
}

/// Isolate entry point for parsing search results
ParsedTorrentResult _parseSearchResponseInIsolate(ParseSearchParams params) {
  final soup = BeautifulSoup(params.html);
  final logs = <String>[];

  final torrents = NexusPHPWebAdapter._staticParseTorrentList(
    soup,
    params.searchConfig,
    params.discountMapping,
    params.tagMapping,
    params.baseUrl,
    params.passKey,
    params.userId,
    logs,
  );

  final totalPages = NexusPHPWebAdapter._staticParseTotalPages(
    soup,
    params.totalPagesConfig,
    logs,
  );

  return ParsedTorrentResult(
    items: torrents,
    totalPages: totalPages,
    logs: logs,
  );
}

final RegExp _htmlUrlRegExp = RegExp(
  r'(src|href)="((?!https?://|//|data:|javascript:|#)[^"]+)"',
  caseSensitive: false,
);

/// NexusPHP Web站点适配器
/// 用于处理基于Web接口的NexusPHP站点
class NexusPHPWebAdapter extends SiteAdapter
    with BaseWebAdapterMixin, NexusPHPHelper {
  late SiteConfig _siteConfig;
  late Dio _dio;
  Map<String, String>? _discountMapping;
  Map<String, String>? _tagMapping;
  final Map<String, Map<String, dynamic>> _finderConfigCache = {};
  final Map<String, Map<String, dynamic>?> _requestConfigCache = {};

  @override
  Map<String, String>? get tagMapping => _tagMapping;

  @override
  Map<String, String>? get discountMapping => _discountMapping;
  SiteConfigTemplate? _customTemplate;
  static final Logger _logger = Logger();
  static const int _maxHtmlDumpLength = 200 * 1024; // 200KB 截断

  void _logRuleAndSoup(String tag, Map<String, dynamic>? rule, dynamic soup) {
    if (!kDebugMode) return;
    try {
      final ruleJson = rule != null ? jsonEncode(rule) : '{}';
      String html = '';
      try {
        html = soup?.toString() ?? '';
      } catch (_) {}
      if (html.length > _maxHtmlDumpLength) {
        html = '${html.substring(0, _maxHtmlDumpLength)}\n... (truncated)';
      }
      // 落盘与输出前统一脱敏，避免 passkey / Cookie / token 写入日志文件。
      final safeRule = SensitiveDataRedactor.redact(ruleJson, maxLength: 4000);
      final safeHtml = SensitiveDataRedactor.redact(html, maxLength: 0);
      _logger.e('[$tag] rule=$safeRule');
      // 使用 debugPrint 输出 HTML，避免 Logger 的格式化（边框等）导致难以复制
      debugPrint('HTML=$safeHtml');
      LogFileService.instance.append('[$tag] rule=$safeRule');
      LogFileService.instance.append('HTML=$safeHtml');
    } catch (_) {
      // 忽略日志失败
    }
  }

  /// 调试用 HTML 落盘：仅 debug 构建、按前缀保留最近 5 个文件并清理过期文件。
  void _scheduleDebugHtmlDump(String prefix, String id, String html) {
    if (!kDebugMode) return;
    final safeId = id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final safeHtml = SensitiveDataRedactor.redact(html, maxLength: _maxHtmlDumpLength);
    LogFileService.instance
        .logsDirectoryPath()
        .then((dir) {
          try {
            final file = File('$dir/$prefix-$safeId.html');
            file.writeAsStringSync(safeHtml);
            final now = DateTime.now();
            final files =
                Directory(dir)
                    .listSync()
                    .whereType<File>()
                    .where(
                      (f) => f.uri.pathSegments.last.startsWith('$prefix-'),
                    )
                    .toList()
                  ..sort(
                    (a, b) =>
                        b.lastModifiedSync().compareTo(a.lastModifiedSync()),
                  );
            for (var i = 0; i < files.length; i++) {
              final stale = files[i];
              final expired = now.difference(stale.lastModifiedSync()) >
                  const Duration(hours: 24);
              if (i >= 5 || expired) {
                try {
                  stale.deleteSync();
                } catch (_) {}
              }
            }
          } catch (_) {}
        })
        .catchError((_) {});
  }

  @override
  SiteConfig get siteConfig => _siteConfig;

  @override
  Future<void> init(SiteConfig config) async {
    final swTotal = Stopwatch()..start();
    _siteConfig = config;
    // 加载优惠类型映射配置
    final swDiscount = Stopwatch()..start();
    await _loadDiscountMapping();
    // 加载标签映射配置
    await _loadTagMapping();
    swDiscount.stop();
    if (kDebugMode) {
      _logger.d(
        'NexusPHPWebAdapter.init: 加载优惠映射耗时=${swDiscount.elapsedMilliseconds}ms',
      );
    }

    final swDio = Stopwatch()..start();
    // 与通用 Web 适配器共享 Cookie 注入、登录重定向识别和统一的超时设置；
    // NexusPHPWeb 仅额外保留安全的内容类型转换器。
    _dio = WebAdapterCore.createCookieDio(_siteConfig);
    _dio.transformer = _SafeContentTypeTransformer();
    swDio.stop();
    if (kDebugMode) {
      _logger.d(
        'NexusPHPWebAdapter.init: 创建Dio与基本配置耗时=${swDio.elapsedMilliseconds}ms',
      );
    }

    swTotal.stop();
    if (kDebugMode) {
      _logger.d(
        'NexusPHPWebAdapter.init: 总耗时=${swTotal.elapsedMilliseconds}ms',
      );
    }
  }

  void setCustomTemplate(SiteConfigTemplate template) {
    _customTemplate = template;
    _finderConfigCache.clear();
    _requestConfigCache.clear();
  }

  /// 测试钩子：替换内部 Dio，避免单测真的联网。
  @visibleForTesting
  void debugUseDio(Dio dio) => _dio = dio;

  /// 加载优惠类型映射配置
  Future<void> _loadDiscountMapping() async {
    try {
      if (_customTemplate != null) {
        _discountMapping = Map<String, String>.from(
          _customTemplate!.discountMapping,
        );
        return;
      }
      final template = await SiteConfigService.getTemplateById(
        _siteConfig.templateId,
        _siteConfig.siteType,
      );
      if (template?.discountMapping != null) {
        _discountMapping = Map<String, String>.from(template!.discountMapping);
      }
    } catch (e) {
      // 使用默认映射
      _discountMapping = {};
    }
  }

  /// 加载标签映射配置
  Future<void> _loadTagMapping() async {
    try {
      if (_customTemplate != null) {
        _tagMapping = Map<String, String>.from(_customTemplate!.tagMapping);
        return;
      }
      final template = await SiteConfigService.getTemplateById(
        _siteConfig.templateId,
        _siteConfig.siteType,
      );
      if (template?.tagMapping != null) {
        _tagMapping = Map<String, String>.from(template!.tagMapping);
      }
    } catch (e) {
      _tagMapping = {};
    }
  }

  @override
  Future<MemberProfile> fetchMemberProfile({String? apiKey}) async {
    try {
      // 获取配置信息
      final config = await _getUserInfoConfig();
      final path = config['path'] as String? ?? 'usercp.php';

      final response = await _dio.get('/$path');
      final soup = BeautifulSoup(response.data);

      // 根据配置提取用户信息
      final userInfo = await _extractUserInfoByConfig(soup, config);

      // 提取PassKey（如果配置了）
      String? passKey = await _extractPassKeyByConfig();

      // 提取每小时魔力（如果配置了）
      double? bonusPerHour = await _extractBonusPerHourByConfig();

      // 将字符串格式的数据转换为数字
      double shareRate =
          double.tryParse(userInfo['ratio']?.replaceAll(',', '') ?? '0') ?? 0.0;
      double bonusPoints =
          double.tryParse((userInfo['bonus'] ?? '0').replaceAll(',', '')) ??
          0.0;

      // Web 版本只提供格式化字符串（如 "6.702 TB"），需要还原成字节数，
      // 否则站点数据页/历史快照按 int 读取时会显示成 0。
      final uploadStr = (userInfo['upload'] ?? '0 B').toString();
      final downloadStr = (userInfo['download'] ?? '0 B').toString();
      final uploadedBytes = FormatUtil.parseSizeToBytes(uploadStr) ?? 0;
      final downloadedBytes = FormatUtil.parseSizeToBytes(downloadStr) ?? 0;

      // 更新站点配置中的临时 passKey 和 userId，便于后续下载链接生成等逻辑使用
      try {
        final uidStr = (userInfo['userId'] ?? '').toString();
        if ((passKey != null && passKey.isNotEmpty) &&
            (_siteConfig.passKey == null || _siteConfig.passKey!.isEmpty)) {
          _siteConfig = _siteConfig.copyWith(passKey: passKey);
        }
        if (uidStr.isNotEmpty &&
            (_siteConfig.userId == null || _siteConfig.userId!.isEmpty)) {
          _siteConfig = _siteConfig.copyWith(userId: uidStr);
        }
      } catch (_) {}

      return MemberProfile(
        username: userInfo['userName'] ?? '',
        bonus: bonusPoints,
        shareRate: shareRate,
        uploadedBytes: uploadedBytes,
        downloadedBytes: downloadedBytes,
        uploadedBytesString: uploadStr,
        downloadedBytesString: downloadStr,
        userId: userInfo['userId'],
        passKey: passKey,
        bonusPerHour: bonusPerHour,
        lastAccess: null, // Web版本暂不提供该字段
      );
    } catch (e) {
      throw ApiExceptionAdapter.wrapError(e, '获取用户资料');
    }
  }

  /// 获取指定类型的配置
  /// [configType] 配置类型，如 'userInfo', 'passKey', 'search', 'categories' 等
  Future<Map<String, dynamic>> _getFinderConfig(String configType) async {
    final cached = _finderConfigCache[configType];
    if (cached != null) return cached;

    if (_customTemplate != null && _customTemplate!.infoFinder != null) {
      final infoFinder = _customTemplate!.infoFinder!;
      if (infoFinder[configType] != null) {
        final config = infoFinder[configType] as Map<String, dynamic>;
        _finderConfigCache[configType] = config;
        return config;
      }
    }
    // 优先读取 SiteConfig.templateId 对应的配置
    if (_siteConfig.templateId != '-1') {
      try {
        final template = await SiteConfigService.getTemplateById(
          _siteConfig.templateId,
          _siteConfig.siteType,
        );
        if (template != null && template.infoFinder != null) {
          final infoFinder = template.infoFinder!;
          if (infoFinder[configType] != null) {
            final config = infoFinder[configType] as Map<String, dynamic>;
            _finderConfigCache[configType] = config;
            return config;
          }
        }
      } catch (e) {
        // 如果获取模板配置失败，继续使用默认配置
        if (kDebugMode) {
          _logger.e('获取模板配置失败: $e');
        }
      }
    }

    // 没有找到模板配置或模板ID为-1，使用默认的 NexusPHPWeb 配置
    final template = await SiteConfigService.getTemplateById(
      '',
      SiteType.nexusphpweb,
    );
    if (template != null && template.infoFinder != null) {
      final infoFinder = template.infoFinder!;
      if (infoFinder[configType] != null) {
        final config = infoFinder[configType] as Map<String, dynamic>;
        _finderConfigCache[configType] = config;
        return config;
      }
    }
    const emptyConfig = <String, dynamic>{};
    _finderConfigCache[configType] = emptyConfig;
    return emptyConfig;
  }

  /// 获取指定类型的请求配置
  /// [action] 请求动作，如 'loginPage', 'collect', 'unCollect' 或 'search.normal' 等
  Future<Map<String, dynamic>?> _getRequestConfig(String action) async {
    if (_requestConfigCache.containsKey(action)) {
      return _requestConfigCache[action];
    }

    final templatesToTry = <SiteConfigTemplate?>[];

    // 1. 尝试自定义模板
    if (_customTemplate != null) {
      templatesToTry.add(_customTemplate);
    }

    // 2. 尝试指定的模板 ID
    if (_siteConfig.templateId != '-1' && _siteConfig.templateId.isNotEmpty) {
      try {
        final template = await SiteConfigService.getTemplateById(
          _siteConfig.templateId,
          _siteConfig.siteType,
        );
        if (template != null) {
          templatesToTry.add(template);
        }
      } catch (e) {
        if (kDebugMode) {
          _logger.e('获取模板失败: $e');
        }
      }
    }

    // 3. 始终最后尝试默认的 NexusPHPWeb 模板
    try {
      final defaultTemplate = await SiteConfigService.getTemplateById(
        '',
        SiteType.nexusphpweb,
      );
      if (defaultTemplate != null) {
        templatesToTry.add(defaultTemplate);
      }
    } catch (_) {}

    // 对每个模板尝试解析动作路径
    final parts = action.split('.');
    for (final template in templatesToTry) {
      if (template == null || template.request == null) continue;

      dynamic current = template.request;
      bool found = true;
      for (final part in parts) {
        if (current is Map && current.containsKey(part)) {
          current = current[part];
        } else {
          found = false;
          break;
        }
      }

      if (found && current is Map<String, dynamic>) {
        _requestConfigCache[action] = current;
        return current;
      }
    }

    _requestConfigCache[action] = null;
    return null;
  }

  /// 获取用户信息配置（保持向前兼容）
  Future<Map<String, dynamic>> _getUserInfoConfig() async {
    return _getFinderConfig('userInfo');
  }

  /// 根据配置提取用户信息
  Future<Map<String, String?>> _extractUserInfoByConfig(
    BeautifulSoup soup,
    Map<String, dynamic> config,
  ) async {
    final extractor = HtmlExtractor();

    final rowsConfig = config['rows'] as Map<String, dynamic>?;
    final fieldsConfig = config['fields'] as Map<String, dynamic>?;

    if (rowsConfig == null || fieldsConfig == null) {
      throw Exception('配置格式错误：缺少 rows 或 fields 配置');
    }

    final rowSelector = rowsConfig['selector'] as String?;
    if (rowSelector == null || rowSelector.isEmpty) {
      throw Exception('配置错误：缺少行选择器');
    }

    final targetElement = extractor.findFirst(soup, rowSelector);
    if (targetElement == null) {
      _logRuleAndSoup('userInfo.rows.notFound', rowsConfig, soup);
      throw Exception('未找到目标元素：$rowSelector');
    }

    final result = <String, String?>{};
    final parsedFields = HtmlExtractor.parseFieldConfigs(fieldsConfig);

    for (final entry in parsedFields.entries) {
      try {
        final value = extractor.extractFieldSync(targetElement, entry.value);
        result[entry.key] = value.string;
      } catch (e) {
        _logRuleAndSoup(
          'userInfo.field.extractFailed.${entry.key}',
          entry.value.toJson(),
          targetElement,
        );
        result[entry.key] = null;
      }
    }

    return result;
  }

  /// 根据配置提取每小时魔力（bonusPerHour）
  Future<double?> _extractBonusPerHourByConfig() async {
    try {
      final bonusConfig = await _getFinderConfig('bonusPerHour');
      final path = bonusConfig['path'] as String? ?? 'mybonus.php';

      final response = await _dio.get('/$path');
      final soup = BeautifulSoup(response.data);

      final extractor = HtmlExtractor();
      final rowsConfig = bonusConfig['rows'] as Map<String, dynamic>?;
      final fieldsConfig = bonusConfig['fields'] as Map<String, dynamic>?;

      if (rowsConfig == null || fieldsConfig == null) {
        throw Exception('配置格式错误：缺少 rows 或 fields 配置');
      }

      final rowSelector = rowsConfig['selector'] as String?;
      if (rowSelector == null || rowSelector.isEmpty) {
        throw Exception('配置错误：缺少行选择器');
      }

      final targetElement = extractor.findFirst(soup, rowSelector);
      if (targetElement == null) {
        _logRuleAndSoup('bonus.rows.notFound', rowsConfig, soup);
        throw Exception('未找到目标元素：$rowSelector');
      }

      final parsedFields = HtmlExtractor.parseFieldConfigs(fieldsConfig);
      final field = parsedFields['bonusPerHour'];
      if (field == null) {
        _logRuleAndSoup('bonus.field.missing', fieldsConfig, soup);
        throw Exception('配置错误：缺少 bonusPerHour 字段');
      }

      final value = extractor.extractFieldSync(targetElement, field);

      if (!value.hasValue) return null;

      return value.doubleValue;
    } catch (e) {
      _logRuleAndSoup('bonus.extract.failed', null, BeautifulSoup(''));
      return null;
    }
  }

  /// 根据配置提取PassKey
  Future<String?> _extractPassKeyByConfig() async {
    try {
      // 获取PassKey配置
      final passKeyConfig = await _getFinderConfig('passKey');

      // 获取PassKey页面路径
      final path = passKeyConfig['path'] as String?;
      if (path == null || path.isEmpty) {
        throw Exception('PassKey配置中缺少path字段');
      }
      final response = await _dio.get('/$path');
      final soup = BeautifulSoup(response.data);

      final extractor = HtmlExtractor();

      // 获取行选择器配置
      final rowsConfig = passKeyConfig['rows'] as Map<String, dynamic>?;

      if (rowsConfig == null) {
        _logRuleAndSoup('passKey.rows.missing', passKeyConfig, soup);
        throw Exception('配置格式错误：缺少 rows 配置');
      }

      // 根据行选择器找到目标元素
      final rowSelector = rowsConfig['selector'] as String?;
      if (rowSelector == null || rowSelector.isEmpty) {
        throw Exception('配置错误：缺少行选择器');
      }

      final targetElement = extractor.findFirst(soup, rowSelector);
      if (targetElement == null) {
        _logRuleAndSoup('passKey.rows.notFound', rowsConfig, soup);
        throw Exception('未找到目标元素：$rowSelector');
      }

      // 根据配置提取PassKey
      final parsedFields = HtmlExtractor.parseFieldConfigs(
        passKeyConfig['fields'] as Map<String, dynamic>?,
      );
      final passKeyField = parsedFields['passKey'];

      if (passKeyField != null) {
        final value = extractor.extractFieldSync(targetElement, passKeyField);

        if (value.hasValue) {
          return value.string?.trim();
        } else {
          _logRuleAndSoup(
            'passKey.field.extractFailed',
            passKeyField.toJson(),
            targetElement,
          );
          _logRuleAndSoup('passKey.rows.info', rowsConfig, soup);

          throw Exception('提取PassKey失败：未匹配到目标元素$rowSelector');
        }
      }

      _logRuleAndSoup('passKey.field.undefined', passKeyConfig, soup);
      throw Exception('无法从配置中提取PassKey');
    } catch (e) {
      _logRuleAndSoup('passKey.extract.failed', null, BeautifulSoup(''));
      // passKey 只是下载链接的可选凭据。提取失败时若继续抛出，整份用户资料
      // （上传量、分享率、魔力）都会失败，站点小改版就会表现为「获取用户资料失败」。
      _logger.w('提取PassKey失败，降级为 null: $e');
      return null;
    }
  }

  @override
  Future<TorrentSearchResult> searchTorrents({
    String? keyword,
    int pageNumber = 1,
    int pageSize = 100,
    int? onlyFav,
    Map<String, dynamic>? additionalParams,
  }) async {
    try {
      // 对外统一 1-based 页码；NexusPHP 请求参数从 0 开始。非法页码（0/负数）
      // 按第 1 页处理，避免默认参数直接请求 page=-1。
      final safePageNumber = pageNumber < 1 ? 1 : pageNumber;

      // 确定搜索动作类型
      String searchAction = 'search.normal';

      // 提取分类前缀信息（如果存在）
      String? categoryParam;
      if (additionalParams != null &&
          additionalParams.containsKey('category')) {
        categoryParam = additionalParams['category'] as String?;
        if (categoryParam != null && categoryParam.startsWith('special')) {
          searchAction = 'search.special';
        }
      }

      // 获取搜索请求配置
      final requestConfig = await _getRequestConfig(searchAction);
      if (requestConfig == null) {
        throw Exception('未找到搜索配置: $searchAction');
      }

      final method = requestConfig['method'] as String? ?? 'GET';
      final configParams = Map<String, dynamic>.from(
        requestConfig['params'] as Map<String, dynamic>? ?? {},
      );

      // 提取分类 ID（格式: "prefix#categoryId"）
      String categoryId = '';
      if (categoryParam != null) {
        final parts = categoryParam.split('#');
        if (parts.length == 2 && parts[1].isNotEmpty) {
          categoryId = parts[1];
        }
      }

      final variables = <String, dynamic>{
        'keyword': keyword ?? '',
        // NexusPHPWeb 的既有分页协议是从 0 开始；保留该语义。
        'page': safePageNumber - 1,
        'pageSize': pageSize,
        'categoryId': categoryId,
        'onlyFav': onlyFav == 1 ? '1' : '',
      };
      final path = WebAdapterCore.replacePlaceholders(
        requestConfig['path'] as String? ?? '/torrents.php',
        variables,
      );

      // 构建最终查询参数。占位符替换与通用 Web 适配器共用，NexusPHPWeb
      // 只保留它特有的“无分类/非收藏时省略参数”语义。
      final queryParams = <String, dynamic>{};
      configParams.forEach((key, value) {
        if (value is String &&
            ((value.contains('{categoryId}') && categoryId.isEmpty) ||
                (value.contains('{onlyFav}') && onlyFav != 1))) {
          return;
        }
        queryParams[key] = WebAdapterCore.replacePlaceholdersDeep(
          value,
          variables,
        );
      });

      // 添加其他额外参数
      if (additionalParams != null) {
        additionalParams.forEach((key, value) {
          if (key != 'category') {
            queryParams[key] = value;
          }
        });
      }

      // 发送请求
      final response = await _dio.request(
        path,
        queryParameters: method.toUpperCase() == 'GET' ? queryParams : null,
        data: method.toUpperCase() == 'POST' ? queryParams : null,
        options: Options(method: method.toUpperCase()),
      );

      // 准备在 Isolate 中进行解析的参数
      final searchConfig = await _getFinderConfig('search');
      final totalPagesConfig = await _getFinderConfig('totalPages');

      // 如果搜索配置为空，直接返回空结果，不启动 Isolate
      if (searchConfig.isEmpty) {
        return TorrentSearchResult(
          pageNumber: safePageNumber,
          pageSize: pageSize,
          total: 0,
          totalPages: 0,
          items: [],
        );
      }

      final parseParams = ParseSearchParams(
        html: response.data.toString(),
        searchConfig: searchConfig,
        totalPagesConfig: totalPagesConfig,
        discountMapping: _discountMapping ?? {},
        tagMapping: _tagMapping ?? {},
        baseUrl: _siteConfig.baseUrl,
        passKey: _siteConfig.passKey ?? '',
        userId: _siteConfig.userId ?? '',
        pageNumber: safePageNumber,
        pageSize: pageSize,
      );

      // 在 Isolate 中执行解析
      final result = await compute(_parseSearchResponseInIsolate, parseParams);

      // [移植适配-OHOS] 封面统计：用于区分「页面里根本没解析出封面字段」
      // 与「封面 URL 存在但加载失败」两类问题——两者在 UI 上都是空白。
      // 解析在 Isolate 中完成，这里打日志才能进应用日志文件。
      final totalItems = result.items.length;
      final withCover = result.items
          .where((item) => item.cover.isNotEmpty)
          .length;
      debugPrint(
        '🖼️ 封面统计[${_siteConfig.name}]: 共$totalItems条，'
        '有封面$withCover条，无封面${totalItems - withCover}条',
      );
      for (final item in result.items.take(3)) {
        if (item.cover.isNotEmpty) {
          debugPrint(
            '🖼️ 封面URL样例[${_siteConfig.name}]: '
            '${SensitiveDataRedactor.redact(item.cover, maxLength: 200)}',
          );
          break;
        }
      }

      return TorrentSearchResult(
        pageNumber: safePageNumber,
        pageSize: pageSize,
        total: result.items.length,
        totalPages: result.totalPages,
        items: result.items,
      );
    } catch (e) {
      throw ApiExceptionAdapter.wrapError(e, '搜索种子');
    }
  }

  /// 下载种子文件
  ///
  /// [url] 种子文件的下载链接（相对路径或绝对路径）
  /// 返回种子文件的字节数据
  Future<List<int>> downloadTorrent(String url) async {
    try {
      // 处理 ## 前缀（强制本地中转标记）
      String downloadUrl = url;
      if (downloadUrl.startsWith('##')) {
        downloadUrl = downloadUrl.substring(2);
      }

      // 确保URL是相对路径或完整的BaseURL路径
      if (downloadUrl.startsWith('http')) {
        // 如果是完整URL，检查是否属于当前站点
        if (!downloadUrl.startsWith(_siteConfig.baseUrl)) {
          // 如果不属于当前站点，直接使用Dio下载（带Cookie可能会有问题，但尝试一下）
          // 或者这里应该抛出异常？通常下载链接应该是站内的
        }
      }

      _logger.i(
        'NexusPHPWebAdapter: Downloading torrent from '
        '${SensitiveDataRedactor.redact(downloadUrl, maxLength: 200)}',
      );

      final response = await _dio.get<List<int>>(
        downloadUrl,
        options: Options(
          responseType: ResponseType.bytes,
          followRedirects: true,
          maxRedirects: 5,
          validateStatus: (status) => status != null && status < 400,
        ),
      );

      _logger.i(
        'NexusPHPWebAdapter: Download finished. Status: ${response.statusCode}',
      );
      _logger.d(
        'NexusPHPWebAdapter: Response header names: '
        '${response.headers.map.keys.toList()}',
      );
      _logger.d(
        'NexusPHPWebAdapter: Final URI: '
        '${SensitiveDataRedactor.redact(response.realUri.toString(), maxLength: 200)}',
      );

      if (response.realUri.toString().contains('login') ||
          response.realUri.toString().contains('verify')) {
        throw Exception(
          'Download redirected to login/verify page. Check cookies.',
        );
      }

      final contentType = response.headers.value('content-type');
      if (contentType != null &&
          !contentType.contains('bittorrent') &&
          !contentType.contains('octet-stream')) {
        _logger.w(
          'NexusPHPWebAdapter: Warning - Content-Type is $contentType, might not be a torrent file.',
        );
      }

      if (response.data != null) {
        return response.data!;
      } else {
        throw Exception('下载种子文件失败: 响应为空');
      }
    } catch (e) {
      _logger.e('下载种子文件失败: $e');
      rethrow;
    }
  }

  Future<int> parseTotalPages(BeautifulSoup soup) async {
    final config = await _getFinderConfig('totalPages');
    if (config.isEmpty) {
      return 1;
    }
    return _staticParseTotalPages(soup, config);
  }

  static int _staticParseTotalPages(
    BeautifulSoup soup,
    Map<String, dynamic> config, [
    List<String>? logs,
  ]) {
    final extractor = HtmlExtractor();
    int totalPages = 1;
    try {
      final rowsConfig = config['rows'] as Map<String, dynamic>?;
      final fieldsConfig = config['fields'] as Map<String, dynamic>?;

      if (rowsConfig == null || fieldsConfig == null) {
        return 1;
      }

      final rowSelector = rowsConfig['selector'] as String?;
      if (rowSelector == null || rowSelector.isEmpty) {
        return 1;
      }

      final rows = extractor.findRows(soup, rowSelector);
      if (rows.isEmpty) {
        return 1;
      }

      final fieldConfig = HtmlExtractor.parseFieldConfigs(
        fieldsConfig,
      )['totalPages'];
      if (fieldConfig == null) {
        return 1;
      }

      final pageValues = <int>[];
      for (final row in rows) {
        final value = extractor.extractFieldSync(row, fieldConfig);
        final parsed = value.intValue;
        if (parsed != null) {
          pageValues.add(parsed);
        }
      }

      if (pageValues.isNotEmpty) {
        totalPages = pageValues.reduce((a, b) => a > b ? a : b);
      }
    } catch (e) {
      logs?.add('解析总页数失败: $e');
      if (logs == null) {
        _logger.e('解析总页数失败: $e');
      }
    }
    return totalPages;
  }

  Future<List<TorrentItem>> parseTorrentList(BeautifulSoup soup) async {
    // 获取搜索配置
    final searchConfig = await _getFinderConfig('search');
    // 如果没有配置，返回空列表
    if (searchConfig.isEmpty) return [];

    return _staticParseTorrentList(
      soup,
      searchConfig,
      _discountMapping ?? {},
      _tagMapping ?? {},
      _siteConfig.baseUrl,
      _siteConfig.passKey ?? '',
      _siteConfig.userId ?? '',
    );
  }

  static List<TorrentItem> _staticParseTorrentList(
    BeautifulSoup soup,
    Map<String, dynamic> searchConfig,
    Map<String, String> discountMapping,
    Map<String, String> tagMapping,
    String baseUrl,
    String passKey,
    String userId, [
    List<String>? logs,
  ]) {
    final torrents = <TorrentItem>[];

    try {
      final rowsConfig = searchConfig['rows'] as Map<String, dynamic>?;
      final fieldsConfig = searchConfig['fields'] as Map<String, dynamic>?;

      if (rowsConfig == null || fieldsConfig == null) {
        logs?.add('search.config.missing: $searchConfig');
        return torrents;
      }

      final rowSelector = rowsConfig['selector'] as String?;
      if (rowSelector == null) {
        logs?.add('search.rowSelector.missing: $rowsConfig');
        return torrents;
      }

      final extractor = HtmlExtractor();
      final rows = extractor.findRows(soup, rowSelector);

      final torrentExtractor = TorrentRowExtractor(
        fieldsConfig: fieldsConfig,
        discountMapping: discountMapping,
        tagMapping: tagMapping,
        userId: userId,
      );

      for (final rowElement in rows) {
        try {
          final item = torrentExtractor.extract(
            rowElement,
            baseUrl: baseUrl,
            passKey: passKey,
            logs: logs,
          );
          if (item != null) {
            torrents.add(item);
          }
        } catch (e) {
          logs?.add('search.row.parseFailed: ${fieldsConfig.toString()}');
          continue;
        }
      }
    } catch (e) {
      logs?.add('search.parse.failed: $e');
    }

    return torrents;
  }

  @override
  Future<TorrentDetail> fetchTorrentDetail(
    String id, {
    String? description,
    String? detailUrl,
  }) async {
    // 构建种子详情页面URL
    final baseUrl = _siteConfig.baseUrl.endsWith('/')
        ? _siteConfig.baseUrl.substring(0, _siteConfig.baseUrl.length - 1)
        : _siteConfig.baseUrl;
    final defaultDetailUrl = '$baseUrl/details.php?id=$id&hit=1';
    final resolvedDetailUrl =
        WebAdapterCore.resolveHttpUrl(detailUrl, _siteConfig.baseUrl) ??
        defaultDetailUrl;

    // 如果启用了原生详情渲染，提取 DOM
    if (_siteConfig.features.nativeDetail) {
      try {
        // 如果调用者已经传入了详情描述，则优先尝试使用
        // 列表页偶尔直接带 HTML 简介；纯文本描述仍需打开详情页，
        // 一方面取结构化简介，另一方面解析 AniDB 信息块。
        if (description != null &&
            description.isNotEmpty &&
            description.contains('<')) {
          return TorrentDetail(
            descr: '',
            descrHtml: description,
            webviewUrl: resolvedDetailUrl,
            infoRows: const [],
          );
        }
        final response = await _dio.get(resolvedDetailUrl);
        final soup = BeautifulSoup(response.data);
        final aniDbInfo = _parseAniDbInfo(soup);
        final infoRows = _parseInfoRows(soup);
        if (_siteConfig.id.contains('u2share')) {
          _scheduleDebugHtmlDump('dbg-info', id, response.data.toString());
        }

        // 尝试通过配置获取详情选择器和内容类型
        String extractedContent = '';
        bool isBbcode = false;
        try {
          final detailConfig = await _getFinderConfig('detail');
          if (detailConfig.isNotEmpty) {
            isBbcode = detailConfig['isBbcode'] as bool? ?? false;
            final rowsConfig = detailConfig['rows'] as Map<String, dynamic>?;
            final selector = rowsConfig?['selector'] as String?;
            if (selector != null && selector.isNotEmpty) {
              final element = findFirstElementBySelector(soup, selector);
              if (element != null) {
                extractedContent = isBbcode ? element.text : element.innerHtml;
              }
            }
          }
        } catch (_) {
          // 配置不存在，使用默认选择器
        }

        // 默认 fallback 选择器（默认 HTML 模式）
        if (extractedContent.isEmpty) {
          final kdescr =
              soup.find('div', id: 'kdescr') ??
              soup.find('td', id: 'kdescr') ??
              soup.find('#kdescr');
          if (kdescr != null) {
            extractedContent = isBbcode ? kdescr.text : kdescr.innerHtml;
          }
        }

        if (extractedContent.isNotEmpty) {
          if (isBbcode) {
            return TorrentDetail(
              descr: extractedContent,
              webviewUrl: resolvedDetailUrl,
              aniDbInfo: aniDbInfo,
              infoRows: infoRows,
            );
          } else {
            // HTML 模式：处理相对URL
            extractedContent = extractedContent.replaceAllMapped(
              _htmlUrlRegExp,
              (match) {
                final attr = match.group(1);
                final path = match.group(2)!;
                final separator = path.startsWith('/') ? '' : '/';
                return '$attr="$baseUrl$separator$path"';
              },
            );
            return TorrentDetail(
              descr: '',
              descrHtml: extractedContent,
              webviewUrl: resolvedDetailUrl,
              aniDbInfo: aniDbInfo,
              infoRows: infoRows,
            );
          }
        }

        // 页面里没有可用简介，但列表页带了纯文本简介时，直接原生展示，
        // 避免回退到 WebView 后因网络抖动显示空白页。
        if (description != null && description.trim().isNotEmpty) {
          return TorrentDetail(
            descr: description.trim(),
            webviewUrl: resolvedDetailUrl,
            aniDbInfo: aniDbInfo,
            infoRows: infoRows,
          );
        }

        // 如果提取失败，fallback 到 WebView
        if (kDebugMode) {
          _logger.w('NativeDetail: 未能提取到描述内容，回退到 WebView 模式');
        }
        if (_siteConfig.id.contains('u2share')) {
          _scheduleDebugHtmlDump('dbg-detail2', id, response.data.toString());
        }
      } catch (e) {
        // 提取失败，fallback 到 WebView
        if (kDebugMode) {
          _logger.e('NativeDetail: 提取失败，回退到 WebView: $e');
        }
      }
    }

    // WebView 模式（默认行为或 nativeDetail fallback）
    await WebAdapterCore.syncCookiesToWebView(_siteConfig);

    // 返回包含webview URL的TorrentDetail对象，让页面组件来处理嵌入式显示
    return TorrentDetail(
      descr: '', // 空描述，因为内容将通过webview显示
      webviewUrl: resolvedDetailUrl, // 传递URL给页面组件
    );
  }

  @override
  Future<bool?> fetchExternalSubtitleStatus(
    String id, {
    String? detailUrl,
  }) async {
    final baseUrl = _siteConfig.baseUrl.endsWith('/')
        ? _siteConfig.baseUrl.substring(0, _siteConfig.baseUrl.length - 1)
        : _siteConfig.baseUrl;
    final resolvedUrl =
        WebAdapterCore.resolveHttpUrl(detailUrl, _siteConfig.baseUrl) ??
        '$baseUrl/details.php?id=$id&hit=1';
    try {
      final response = await _dio.get<dynamic>(resolvedUrl);
      final data = response.data;
      if (data == null) return null;
      final html = data is String ? data : data.toString();
      if (html.isEmpty) return null;
      return ExternalSubtitleDetector.detectHtml(html);
    } catch (_) {
      // 字幕状态属于附加信息，探测失败不影响列表正常展示。
      return null;
    }
  }

  @override
  Future<String?> fetchTorrentCover(String id, {String? anidbId}) async {
    final detailCover = await _resolveDetailCover(id);
    if (detailCover != null) {
      LogFileService.instance.append(
        '[封面] $id 详情原图: '
        '${SensitiveDataRedactor.redact(detailCover, maxLength: 200)}',
      );
      return detailCover;
    }
    // 详情简介里没有图片时，用列表行携带的 AniDB 动画 ID 兜底。
    final aniDbCover = await _resolveAniDbCover(anidbId);
    LogFileService.instance.append(
      '[封面] $id 详情无图, anidbId=${anidbId ?? "无"} '
      '→ AniDB ${aniDbCover == null ? "无" : SensitiveDataRedactor.redact(aniDbCover, maxLength: 200)}',
    );
    return aniDbCover;
  }

  static String _cleanCellText(String raw) => raw
      .replaceAll(RegExp(r'[ 	]+'), ' ')
      .replaceAll(RegExp(r'\s*\n\s*'), ' ')
      .trim();

  /// 详情页信息行的标签规范化：去多余空白、去方括号内容、去首尾冒号。
  @visibleForTesting
  static String normalizeInfoLabel(String raw) => _cleanCellText(raw)
      .replaceAll(RegExp(r'\[[^\]]*\]'), ' ')
      .replaceAll(RegExp(r'^[\s:：]+'), '')
      .replaceAll(RegExp(r'[\s:：]+$'), '');

  /// 是否属于「互动/评论/附属」类行，这类行不进种子信息面板。
  ///
  /// 注意：`其它版本` 与 `其他版本` 是同一个含义的两种写法，站点还会带
  /// 「（关联资源）」后缀；只做精确集合匹配会漏掉后两种，导致详情页渲染出
  /// 一整段「共 N 个其它版本…」的噪音文本，因此这里用前缀判定。
  /// 繁体写法归一：站点用繁体时同样命中同一条规则，避免逐站配置。
  static String _foldInfoLabel(String label) => label
      .replaceAll('資', '资')
      .replaceAll('標', '标')
      .replaceAll('籤', '签')
      .replaceAll('簡', '简')
      .replaceAll('訊', '讯')
      .replaceAll('說', '说')
      .replaceAll('類', '类')
      .replaceAll('碼', '码')
      .replaceAll('載', '载');

  @visibleForTesting
  static bool isNoisyInfoLabel(String label) {
    // 这些行属于互动/评论，不是种子属性，不放进信息面板。
    const noisyLabels = {
      '下载',
      '评论',
      '感谢者',
      '邀请',
      '友情链接',
      '自主声明优惠',
      '操作',
      '私人种子文件',
      '常用工具',
      '字幕',
      // AniDB 信息块里的行由专门的卡片展示，不重复收录。
      '描述',
      'AniDB 信息',
      '简介',
      '行为',
      '商品链接',
    };
    final folded = _foldInfoLabel(label);
    if (noisyLabels.contains(folded)) return true;
    if (folded.startsWith('感谢者')) return true;
    if (folded.startsWith('其他版本')) return true;
    if (folded.startsWith('其它版本')) return true;
    // 「资源标签」「简介」在所有站点统一不展示：前者是站点打的营销标签，
    // 与标题/副标题重复；后者与「详情」页正文重复，且长度不可控。
    // 站点把这类行写进属性表时命名不一（资源标签 / 影片简介 / 内容简介…），
    // 因此用关键词判定而不是精确集合，避免逐站补配置。
    if (folded.contains('资源标签')) return true;
    if (folded == '标签') return true;
    if (folded.contains('简介')) return true;
    return false;
  }

  /// 测试入口：用详情页 HTML 直接跑信息行解析（该方法是私有的）。
  @visibleForTesting
  List<TorrentInfoRow> debugParseInfoRows(String html) =>
      _parseInfoRows(BeautifulSoup(html));

  /// 解析详情页「种子信息」表格（NexusPHP 通用）。
  ///
  /// 标准 NexusPHP 详情页是一张两列表格：`td.rowhead` 为标签
  /// （下载 / 基本信息 / 流量优惠 / 种子信息 / 热度表 / 同伴…），
  /// 同行其余 `td` 为值。这里按 DOM 顺序收集，供详情页信息面板展示。
  List<TorrentInfoRow> _parseInfoRows(dynamic soup) {
    final rows = <TorrentInfoRow>[];
    final seen = <String>{};
    try {
      for (final tr in soup.findAll('tr')) {
        final tds = tr.findAll('td');
        if (tds.length < 2) continue;
        dynamic head;
        final valueCells = <dynamic>[];
        for (final td in tds) {
          final cls = (td.attributes['class'] ?? '').toString();
          if (head == null && cls.contains('rowhead')) {
            head = td;
            continue;
          }
          if (head != null) valueCells.add(td);
        }
        if (head == null || valueCells.isEmpty) continue;
        final label = normalizeInfoLabel(head.text.toString());
        if (label.isEmpty || label.length > 12) continue;
        if (isNoisyInfoLabel(label)) continue;
        if (!seen.add(label)) continue;
        final rawSegments = <String>[];
        for (final td in valueCells) {
          final text = _cleanCellText(td.text.toString());
          if (text.isNotEmpty && !rawSegments.contains(text)) {
            rawSegments.add(text);
          }
        }
        // findAll 会连带取到嵌套表格里的单元格，外层单元格文本又是
        // 内层文本的拼接，这里去掉被其他单元格完整包含的片段。
        final segments = <String>[];
        for (var i = 0; i < rawSegments.length; i++) {
          final text = rawSegments[i];
          var covered = false;
          for (var j = 0; j < rawSegments.length; j++) {
            if (i != j && rawSegments[j].contains(text)) {
              covered = true;
              break;
            }
          }
          if (!covered) segments.add(text);
        }
        final value = segments
            .join('  ')
            .replaceAll(
              RegExp(r'\[查看列表\]|\[查看结构\]|\[隐藏列表\]|\[全部展开\]|\[全部关闭\]'),
              ' ',
            )
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (value.isEmpty) continue;
        rows.add(TorrentInfoRow(label: label, value: value));
        if (rows.length >= 30) break;
      }
    } catch (_) {
      return const [];
    }
    return rows;
  }

  /// 解析详情页内嵌的 AniDB 信息块（U2 等站点）。
  ///
  /// 页面结构大致为：
  /// - `div#posteranidb`：评分星图 + 海报图；
  /// - `div#kanidb`：若干分区（信息 / 主役声优 / 主要职员），
  ///   每行是「标签: 值」或「声优 .... 角色」。
  AniDbInfo? _parseAniDbInfo(dynamic soup) {
    try {
      final dynamic kanidb = soup.find('div', id: 'kanidb');
      final dynamic posterDiv = soup.find('div', id: 'posteranidb');
      if (kanidb == null && posterDiv == null) return null;

      String? posterUrl;
      if (posterDiv != null) {
        for (final img in posterDiv.findAll('img')) {
          final src = (img.attributes['src'] ?? '').toString().trim();
          if (src.isEmpty ||
              src.contains('anidb_pic') ||
              src.contains('trans.gif')) {
            continue;
          }
          final resolved = WebAdapterCore.resolveHttpUrl(
            src,
            _siteConfig.baseUrl,
          );
          if (resolved != null) {
            posterUrl = resolved;
            break;
          }
        }
      }

      String? animeId;
      String? pageUrl;
      final idRegExp = RegExp(r'anidb\.net/(?:anime/)?a(\d+)');
      for (final a in soup.findAll('a')) {
        final href = (a.attributes['href'] ?? '').toString();
        final match = idRegExp.firstMatch(href);
        if (match == null) continue;
        animeId ??= match.group(1);
        pageUrl ??= href.startsWith('http')
            ? href
            : 'https://anidb.net/a${match.group(1)}';
      }

      final sections = kanidb == null
          ? <AniDbSection>[]
          : _parseAniDbSections(kanidb.innerHtml.toString());
      if (sections.isEmpty && posterUrl == null) return null;
      return AniDbInfo(
        animeId: animeId,
        pageUrl: pageUrl,
        posterUrl: posterUrl,
        sections: sections,
      );
    } catch (_) {
      return null;
    }
  }

  List<AniDbSection> _parseAniDbSections(String html) {
    final sections = <AniDbSection>[];
    var title = '';
    var fields = <AniDbField>[];
    var credits = <AniDbCredit>[];

    void flush() {
      if (title.isNotEmpty && (fields.isNotEmpty || credits.isNotEmpty)) {
        sections.add(
          AniDbSection(
            title: title,
            fields: List<AniDbField>.of(fields),
            credits: List<AniDbCredit>.of(credits),
          ),
        );
      }
      fields = <AniDbField>[];
      credits = <AniDbCredit>[];
    }

    final sizeTitleRegExp = RegExp(r'size="3"', caseSensitive: false);
    final fieldRegExp = RegExp(
      r'^<strong><font[^>]*>\s*(.+?)\s*[:：]\s*</font></strong>(.*)$',
      caseSensitive: false,
      dotAll: true,
    );
    // 两种声优/职员行：
    // - 带链接：`... </font></a> 人名 .... <font>角色</font>`
    // - U2 原始块：`<font>.</font> 人名 ....<strong><font>...... 角色</font></strong>`
    final creditRegExp = RegExp(
      r'</font>\s*([^<]+?)\s*</a>.*?<font[^>]*>\s*\.*\s*([^<]*?)\s*</font>',
      caseSensitive: false,
      dotAll: true,
    );
    final plainCreditRegExp = RegExp(
      r'^<font[^>]*>\s*\.*\s*</font>\s*([^<]+?)\s*\.{2,}\s*<strong>\s*<font[^>]*>\s*\.*\s*([^<]*?)\s*</font>',
      caseSensitive: false,
      dotAll: true,
    );

    final chunks = html.split(RegExp(r'<br\s*/?>', caseSensitive: false));
    for (final chunk in chunks) {
      final line = chunk.trim();
      if (line.isEmpty) continue;

      if (sizeTitleRegExp.hasMatch(line)) {
        flush();
        title = _stripTags(line).replaceAll(RegExp(r'[:：]$'), '').trim();
        continue;
      }

      final fieldMatch = fieldRegExp.firstMatch(line);
      if (fieldMatch != null) {
        final label = _stripTags(fieldMatch.group(1)!);
        final valueHtml = fieldMatch.group(2)!;
        fields.add(
          AniDbField(
            label: label,
            value: _stripTags(valueHtml),
            links: _extractAniDbLinks(valueHtml),
          ),
        );
        continue;
      }

      final creditMatch = line.contains('</a>')
          ? creditRegExp.firstMatch(line)
          : null;
      final effectiveCreditMatch =
          creditMatch ?? plainCreditRegExp.firstMatch(line);
      if (effectiveCreditMatch != null) {
        final name = _stripTags(effectiveCreditMatch.group(1)!);
        final role = _stripTags(effectiveCreditMatch.group(2)!);
        if (name.isNotEmpty) {
          credits.add(AniDbCredit(name: name, role: role));
          continue;
        }
      }
    }
    flush();
    return sections;
  }

  List<AniDbLink> _extractAniDbLinks(String html) {
    final links = <AniDbLink>[];
    final linkRegExp = RegExp(
      r'<a[^>]*href="([^"]*)"[^>]*>(.*?)</a>',
      caseSensitive: false,
      dotAll: true,
    );
    for (final match in linkRegExp.allMatches(html)) {
      final text = _stripTags(match.group(2)!);
      if (text.isEmpty) continue;
      links.add(AniDbLink(text: text, url: match.group(1)));
    }
    return links;
  }

  String _stripTags(String html) {
    return html
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// 取详情页简介里的第一张图作为封面。
  Future<String?> _resolveDetailCover(String id) async {
    final baseUrl = _siteConfig.baseUrl.endsWith('/')
        ? _siteConfig.baseUrl.substring(0, _siteConfig.baseUrl.length - 1)
        : _siteConfig.baseUrl;
    final url = '$baseUrl/details.php?id=$id&hit=1';
    try {
      final response = await _dio.get<dynamic>(url);
      final data = response.data;
      if (data == null) return null;
      final soup = BeautifulSoup(data is String ? data : data.toString());

      Map<String, dynamic>? detailConfig;
      try {
        detailConfig = await _getFinderConfig('detail');
      } catch (_) {}

      // 整条封面解析共用一份探测预算：简介里的失效外链不能一张张等满超时，
      // 否则会长时间占住全局 2 个并发槽（见 _CoverProbeBudget）。
      final probeBudget = _CoverProbeBudget();

      // 1) 站点 JSON 显式配了详情页封面（infoFinder.detail.cover）就直接用它，
      //    语义与列表行的 cover 一致：{"selector": ..., "attribute": "data-src"}。
      final coverConfig = detailConfig?['cover'];
      if (coverConfig is Map<String, dynamic>) {
        final coverSelector = coverConfig['selector'] as String?;
        if (coverSelector != null && coverSelector.isNotEmpty) {
          final node = findFirstElementBySelector(soup, coverSelector);
          final img = _firstImageIn(node);
          final resolved = await _resolveCoverCandidate(
            img,
            coverConfig['attribute'] as String?,
            probeBudget,
          );
          if (resolved != null) return resolved;
        }
      }

      // 2) 退回简介容器里的第一张图
      dynamic container;
      final rowsConfig = detailConfig?['rows'] as Map<String, dynamic>?;
      final rowsSelector = rowsConfig?['selector'] as String?;
      if (rowsSelector != null && rowsSelector.isNotEmpty) {
        container = findFirstElementBySelector(soup, rowsSelector);
      }
      container ??=
          soup.find('div', id: 'kdescr') ?? soup.find('td', id: 'kdescr');

      if (container != null) {
        // 海报一般在前几张，超出候选上限就不试了，避免死链逐张等超时。
        for (final img in container
            .findAll('img')
            .take(_maxDescriptionCoverCandidates)) {
          final resolved = await _resolveCoverCandidate(img, null, probeBudget);
          if (resolved != null) return resolved;
        }
      }

      // 3) 通用兜底：部分站点（如 hdarea）把竖版海报放在页面顶部的「豆瓣信息卡」
      //    里，既不在简介 #kdescr、也没有可写的站点选择器（卡片结构随站点模板变）。
      //    这里扫全页取第一张来自海报图床的图，按尺寸/URL 特征排除头像小图。
      final posterFallback = await _firstPosterFallback(soup, probeBudget);
      if (posterFallback != null) return posterFallback;

      // 简介里没有图片时，取详情页「AniDB 信息」块中的动画封面。
      // 单独给一份探测预算：前面的简介图可能都是失效外链，把整条预算耗尽，
      // 导致这里明明有可用海报却没机会探测（U2 列表全无封面的根因）。
      return await _extractAniDbBlockImage(soup, _CoverProbeBudget());
    } catch (_) {
      return null;
    }
  }

  /// 取节点自身（或其中第一张）img 元素。
  static dynamic _firstImageIn(dynamic node) {
    if (node == null) return null;
    if (node.name.toString().toLowerCase() == 'img') return node;
    final images = node.findAll('img');
    return images.isEmpty ? null : images.first;
  }

  /// 图片地址回退链：站点配置的属性 → src → data-src → data-original。
  ///
  /// 很多 NexusPHP 站点把海报做成懒加载（`data-src` / `data-original`），
  /// 只读 `src` 会拿到空串或占位图，封面就永远解析不出来。
  @visibleForTesting
  static String? imageSourceOf(dynamic img, {String? preferredAttribute}) {
    if (img == null) return null;
    final attributes = <String>[
      if (preferredAttribute != null && preferredAttribute.trim().isNotEmpty)
        preferredAttribute.trim(),
      'src',
      'data-src',
      'data-original',
    ];
    for (final name in attributes) {
      final value = (img.attributes[name] ?? '').toString().trim();
      if (value.isEmpty) continue;
      // 内联占位（1x1 gif 等）和站点的小图标不是封面。
      if (value.startsWith('data:')) continue;
      if (value.contains('trans.gif') || value.contains('pic/smilies')) {
        continue;
      }
      return value;
    }
    return null;
  }

  /// 海报图床域名：豆瓣信息卡、Amazon、AniDB 的海报都从这里出。
  static const List<String> _posterHosts = [
    'doubanio.com',
    'doubaninfo.com',
    'media-amazon.com',
    'anidb.net',
  ];

  /// 这些图床的海报通常可用，探测只会白白增加等待，直接信任以提速。
  /// （doubanio 常返回 418，不列入。）
  static const List<String> _trustedImageHosts = [
    'doubaninfo.com',
    'media-amazon.com',
    'anidb.net',
    'image.tmdb.org',
    'dmhy.org',
    'ptscreens.com',
  ];

  /// 单次封面解析最多探测几张候选图。简介里的外链图常常早已失效，
  /// 逐张串行等超时会把全局 2 个并发槽占住几十秒；4 张 × 3s 封顶约 12s。
  static const int _maxCoverProbes = 4;

  /// 单张候选图的 HEAD 探测超时（原 8s 太长）。超时只影响封面，不必等满。
  static const Duration _probeImageTimeout = Duration(seconds: 2);

  /// 简介容器里最多试几张图（海报通常就在前几张）。
  static const int _maxDescriptionCoverCandidates = 3;

  /// 判断一张图是不是「头像/剧照小图」而不是海报。
  @visibleForTesting
  static bool isAvatarLike({String? url, String? width, String? height}) {
    final w = int.tryParse(width ?? '');
    final h = int.tryParse(height ?? '');
    // 头像/演员缩略图通常几十像素宽（豆瓣卡里约 60×90），海报至少 200 宽。
    if (w != null && h != null && w <= 120 && h <= 180) return true;
    final lower = (url ?? '').toLowerCase();
    if (lower.isEmpty) return false;
    if (lower.contains('avatar') || lower.contains('celebrity')) return true;
    if (lower.contains('portrait')) return true;
    // 豆瓣的演员头像/剧照小图在 /view/photo/m/ 与 /view/group_topic/ 下。
    if (lower.contains('/view/photo/m/') || lower.contains('/view/group_topic/')) {
      return true;
    }
    return false;
  }

  /// 全页扫一遍，取第一张来自海报图床、且不是头像的图。
  Future<String?> _firstPosterFallback(
    dynamic soup,
    _CoverProbeBudget probeBudget,
  ) async {
    for (final img in soup.findAll('img')) {
      if (probeBudget.exhausted) return null;
      final raw = imageSourceOf(img, preferredAttribute: 'data-src');
      if (raw == null) continue;
      final resolved = WebAdapterCore.resolveHttpUrl(raw, _siteConfig.baseUrl);
      if (resolved == null) continue;
      final host = (Uri.tryParse(resolved)?.host ?? '').toLowerCase();
      if (host.isEmpty || !_posterHosts.any(host.contains)) continue;
      if (isAvatarLike(
        url: resolved,
        width: (img.attributes['width'] ?? '').toString(),
        height: (img.attributes['height'] ?? '').toString(),
      )) {
        continue;
      }
      if (await _probeImage(resolved, probeBudget)) return resolved;
    }
    return null;
  }

  /// 把候选图 URL 解析成绝对地址，校验像图片并探测可达后才采用。
  Future<String?> _resolveCoverCandidate(
    dynamic img,
    String? preferred,
    _CoverProbeBudget probeBudget,
  ) async {
    final raw = imageSourceOf(img, preferredAttribute: preferred);
    if (raw == null) return null;
    final resolved = WebAdapterCore.resolveHttpUrl(raw, _siteConfig.baseUrl);
    if (resolved == null) return null;
    // 只接受图片类链接，避免误取站内跳转
    final lower = resolved.toLowerCase();
    if (!RegExp(r'\.(jpe?g|png|webp|gif|bmp)(\?|$)').hasMatch(lower) &&
        !lower.contains('/pic/')) {
      return null;
    }
    // 简介里的外链图可能早已失效（如旧 Google 相册链接），探测通过才采用。
    return await _probeImage(resolved, probeBudget) ? resolved : null;
  }

  /// U2 等站点会在详情页嵌入 AniDB 信息块，其中带一张动画封面图
  /// （位于指向 anidb.net/a{id} 的链接附近）。
  Future<String?> _extractAniDbBlockImage(
    dynamic soup,
    _CoverProbeBudget probeBudget,
  ) async {
    try {
      // U2 的 AniDB 信息块：<div id="posteranidb"> 里交替排列
      // 评分星图（pic/anidb_pic/*.gif）和真实海报（anidb/images/<id>.jpg），
      // 只接受海报，跳过评分小图。
      dynamic container = soup.find('div', id: 'posteranidb');
      if (container != null) {
        final poster = await _firstPosterIn(container, probeBudget);
        if (poster != null) return poster;
      }

      final anchors = soup.findAll('a');
      dynamic link;
      for (final a in anchors) {
        final href = (a.attributes['href'] ?? '').toString();
        if (href.contains('anidb.net/a')) {
          link = a;
          break;
        }
      }
      if (link == null) return null;

      dynamic node = link;
      for (var depth = 0; depth < 4 && node != null; depth++) {
        node = node.parent;
        if (node == null) break;
        final poster = await _firstPosterIn(node, probeBudget);
        if (poster != null) return poster;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 在节点内找到第一张可用海报图（排除评分/图标/表情）。
  Future<String?> _firstPosterIn(
    dynamic node,
    _CoverProbeBudget probeBudget,
  ) async {
    final images = node.findAll('img');
    for (final img in images) {
      if (probeBudget.exhausted) return null;
      final src = (img.attributes['src'] ?? '').toString().trim();
      if (src.isEmpty) continue;
      if (src.contains('trans.gif') ||
          src.contains('pic/smilies') ||
          src.contains('anidb_pic')) {
        continue;
      }
      final resolved = WebAdapterCore.resolveHttpUrl(src, _siteConfig.baseUrl);
      if (resolved == null) continue;
      final lower = resolved.toLowerCase();
      if (RegExp(r'\.(jpe?g|png|webp|gif|bmp)(\?|$)').hasMatch(lower) ||
          lower.contains('/pic/')) {
        if (await _probeImage(resolved, probeBudget)) return resolved;
      }
    }
    return null;
  }

  /// 轻量探测图片地址是否可取：HEAD 2xx 且 Content-Type 为图片。
  ///
  /// 超时压到 3 秒：失效外链通常直接超时，等满 8 秒会把并发槽拖住。
  /// 探测次数受 [probeBudget] 限制，超出预算直接判失败。
  Future<bool> _probeImage(String url, _CoverProbeBudget probeBudget) async {
    if (probeBudget.exhausted) return false;

    // 同源图片（站点自己托管的海报）直接信任，不做 HEAD 探测：部分站点对
    // HEAD 返回 403 或缺少 content-type，会把明明可用的海报误判为失败。
    try {
      final host = Uri.parse(url).host.toLowerCase();
      final siteHost = Uri.parse(_siteConfig.baseUrl).host.toLowerCase();
      if (host.isNotEmpty && siteHost.isNotEmpty && host == siteHost) {
        return true;
      }
      // 已知可用图床直接信任，避免每条都多等一次 HEAD。
      if (host.isNotEmpty && _trustedImageHosts.any(host.contains)) {
        return true;
      }
    } catch (_) {}

    probeBudget.consume();
    try {
      final response = await _dio.head<dynamic>(
        url,
        options: Options(
          validateStatus: (_) => true,
          sendTimeout: _probeImageTimeout,
          receiveTimeout: _probeImageTimeout,
          // 第三方候选图（如 doubanio.com）可能不在站点域名下，探测不携带 Cookie。
          extra: const {WebAdapterCore.skipCookieExtraKey: true},
        ),
      );
      final status = response.statusCode ?? 0;
      if (status < 200 || status >= 300) return false;
      final type = (response.headers.value('content-type') ?? '').toLowerCase();
      return type.startsWith('image/');
    } catch (_) {
      return false;
    }
  }

  /// AniDB 图片 CDN：`images/main/<animeId>.jpg` 命中率约 3/4，
  /// 未命中返回 404、被 Cloudflare 拦截返回 403，都需要探测后再用。
  Future<String?> _resolveAniDbCover(String? anidbId) async {
    if (anidbId == null || anidbId.isEmpty) return null;
    final url = 'https://cdn.anidb.net/images/main/$anidbId.jpg';
    try {
      final response = await _dio.head<dynamic>(
        url,
        options: Options(
          validateStatus: (_) => true,
          sendTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
          extra: const {WebAdapterCore.skipCookieExtraKey: true},
        ),
      );
      if (response.statusCode == 200) return url;
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<TorrentCommentList> fetchComments(
    String id, {
    int pageNumber = 1,
    int pageSize = 20,
  }) async {
    // NexusPHP Web 暂时不支持获取评论，返回空列表
    return TorrentCommentList(
      pageNumber: pageNumber,
      pageSize: pageSize,
      total: 0,
      totalPages: 0,
      comments: [],
    );
  }

  @override
  Future<String> genDlToken({required String id, String? url}) async {
    // 检查必要的配置参数
    if (_siteConfig.passKey == null || _siteConfig.passKey!.isEmpty) {
      throw SiteServiceException(message: '站点配置缺少passKey，无法生成下载链接');
    }
    if (_siteConfig.userId == null || _siteConfig.userId!.isEmpty) {
      throw SiteServiceException(message: '站点配置缺少userId，无法生成下载链接');
    }

    // https://www.ptskit.org/download.php?downhash={userId}.{jwt}
    final jwt = getDownLoadHash(_siteConfig.passKey!, id, _siteConfig.userId!);
    if (url != null && url.isNotEmpty) {
      return url
          .replaceAll('{jwt}', jwt)
          .replaceAll('{userId}', _siteConfig.userId!);
    }
    final baseUrl = _siteConfig.baseUrl.endsWith('/')
        ? _siteConfig.baseUrl.substring(0, _siteConfig.baseUrl.length - 1)
        : _siteConfig.baseUrl;
    return '$baseUrl/download.php?downhash=${_siteConfig.userId!}.$jwt';
  }

  @override
  Future<Map<String, dynamic>> queryHistory({
    required List<String> tids,
  }) async {
    // Web 接口没有批量查询下载历史的入口。返回空历史让上层按「无记录」处理，
    // 而不是抛 UnimplementedError 把整页打成错误态。
    if (kDebugMode) {
      _logger.w('NexusPHPWebAdapter.queryHistory 未实现，返回空历史');
    }
    return {'data': <String, dynamic>{}};
  }

  @override
  Future<void> toggleCollection({
    required String torrentId,
    required bool make,
  }) async {
    try {
      // 从站点模板配置中获取收藏请求配置
      Map<String, dynamic>? actionConfig;
      if (!make) {
        // 取消收藏优先使用站点模板单独声明的 unCollect 配置。
        // 未声明时回退到 collect：NexusPHP 常见接口（如 bookmarks.php /
        // bookmark.php?torrentid=）是「切换」语义，已收藏时再次请求即取消，
        // 历史上取消收藏一直走 collect 配置。此前这里在缺少 unCollect 时
        // 直接抛错，导致所有未声明 unCollect 的 NexusPHPWeb 站点无法取消收藏。
        actionConfig = await _getRequestConfig('unCollect');
      }
      // 添加收藏使用 collect 配置；取消收藏缺少 unCollect 时回退到它。
      actionConfig ??= await _getRequestConfig('collect');

      if (actionConfig != null) {
        final url =
            actionConfig['path'] as String? ??
            actionConfig['url'] as String? ??
            '/bookmark.php';
        final method = actionConfig['method'] as String? ?? 'GET';
        final params = Map<String, dynamic>.from(
          actionConfig['params'] as Map<String, dynamic>? ?? {},
        );
        final headers = Map<String, String>.from(
          actionConfig['headers'] as Map<String, dynamic>? ?? {},
        );

        // 替换参数中的占位符
        final processedParams = <String, dynamic>{};
        params.forEach((key, value) {
          if (value is String && value.contains('{torrentId}')) {
            processedParams[key] = value.replaceAll('{torrentId}', torrentId);
          } else {
            processedParams[key] = value;
          }
        });

        // 准备请求选项
        final options = Options(
          method: method.toUpperCase(),
          contentType: 'application/x-www-form-urlencoded',
          headers: headers.isNotEmpty ? headers : null,
        );

        // 根据配置的方法发送请求
        Response response;
        if (method.toUpperCase() == 'POST') {
          response = await _dio.post(
            url,
            data: processedParams,
            options: options,
          );
        } else {
          response = await _dio.get(
            url,
            queryParameters: processedParams,
            options: options,
          );
        }
        debugPrint(
          'NexusPHPWebAdapter: toggleCollection response:${response.headers} ${response.data}',
        );
      } else {
        // 如果没有配置，使用默认的收藏请求
        final response = await _dio.get(
          '/bookmark.php',
          queryParameters: {'torrentid': torrentId},
        );
        debugPrint(
          'NexusPHPWebAdapter: toggleCollection (default) response:${response.headers} ${response.data}',
        );
      }
    } catch (e) {
      throw ApiExceptionAdapter.wrapError(e, '切换收藏状态');
    }
  }

  @override
  Future<bool> testConnection() async {
    // Web 站点没有 ping 接口，用用户资料页做真实探测：Cookie 失效时
    // Dio 拦截器会识别登录跳转并抛 SiteAuthenticationException。
    try {
      await fetchMemberProfile();
      return true;
    } catch (e) {
      if (kDebugMode) {
        _logger.w('NexusPHPWebAdapter.testConnection 失败: $e');
      }
      return false;
    }
  }

  @override
  Future<List<SearchCategoryConfig>> getSearchCategories() async {
    // 通过baseUrl匹配预设配置
    final defaultCategories =
        await SiteConfigService.getDefaultSearchCategories(_siteConfig.baseUrl);

    // 如果获取到默认分类配置，则直接返回
    if (defaultCategories.isNotEmpty) {
      return defaultCategories;
    }

    final List<SearchCategoryConfig> categories = [];
    // 默认塞个综合进来
    categories.add(
      SearchCategoryConfig(id: 'all', displayName: '综合', parameters: '{}'),
    );

    try {
      // 获取分类配置
      final categoriesConfig = await _getFinderConfig('categories');
      final path = categoriesConfig['path'] as String?;

      if (path == null || path.isEmpty) {
        throw Exception('配置错误：缺少 categories.path');
      }

      final response = await _dio.get('/$path');

      if (response.statusCode == 200) {
        final htmlContent = response.data as String;
        final soup = BeautifulSoup(htmlContent);

        // 解析HTML获取分类信息
        final parsedCategories = await _parseCategories(soup, categoriesConfig);

        categories.addAll(parsedCategories);
      }

      return categories;
    } catch (e) {
      // 发生异常时，返回默认分类
      return categories;
    }
  }

  /// 配置驱动的分类解析
  Future<List<SearchCategoryConfig>> _parseCategories(
    BeautifulSoup soup,
    Map<String, dynamic> categoriesConfig,
  ) async {
    final List<SearchCategoryConfig> categories = [];
    final extractor = HtmlExtractor();

    // 获取行选择器配置
    final rowsConfig = categoriesConfig['rows'] as Map<String, dynamic>?;
    final fieldsConfig = categoriesConfig['fields'] as Map<String, dynamic>?;

    if (rowsConfig == null || fieldsConfig == null) {
      _logRuleAndSoup('categories.config.missing', categoriesConfig, soup);
      throw Exception('配置格式错误：缺少 rows 或 fields 配置');
    }

    // 根据行选择器找到所有目标元素（支持多个批次）
    final rowSelector = rowsConfig['selector'] as String?;
    if (rowSelector == null || rowSelector.isEmpty) {
      throw Exception('配置错误：缺少行选择器');
    }

    final rowElements = extractor.findRows(soup, rowSelector);
    if (rowElements.isEmpty) {
      _logRuleAndSoup('categories.rows.notFound', rowsConfig, soup);
      throw Exception('未找到目标元素：$rowSelector');
    }

    // 获取字段配置
    final parsedFields = HtmlExtractor.parseFieldConfigs(fieldsConfig);
    final categoryIdField = parsedFields['categoryId'];
    final categoryNameField = parsedFields['categoryName'];

    if (categoryIdField == null || categoryNameField == null) {
      throw Exception('配置错误：缺少 categoryId 或 categoryName 字段配置');
    }

    int batchIndex = 1;

    // 遍历每个 row 元素（每个代表一个批次）
    for (final rowElement in rowElements) {
      // 提取当前 row 中的所有 categoryId
      final categoryIdValues = extractor.extractFieldValuesSync(
        rowElement,
        categoryIdField,
      );

      // 提取当前 row 中的所有 categoryName
      final categoryNameValues = extractor.extractFieldValuesSync(
        rowElement,
        categoryNameField,
      );

      // 检查是否有有效的字段提取结果
      if (categoryIdValues.isEmpty && categoryNameValues.isEmpty) {
        // 未提取到有效fields的不计数
        continue;
      }

      // 确保 categoryId 和 categoryName 数量一致
      final minLength = categoryIdValues.length < categoryNameValues.length
          ? categoryIdValues.length
          : categoryNameValues.length;

      if (minLength == 0) {
        continue; // 跳过没有有效数据的批次
      }

      // 一一对应创建分类配置
      for (int i = 0; i < minLength; i++) {
        final categoryId = categoryIdValues[i];
        final categoryName = categoryNameValues[i];

        if (categoryId.isNotEmpty && categoryName.isNotEmpty) {
          // 确定前缀
          String prefix;
          if (batchIndex == 1) {
            prefix = 'normal#';
          } else if (batchIndex == 2) {
            prefix = 'special#';
          } else {
            prefix = 'batch$batchIndex#';
          }

          categories.add(
            SearchCategoryConfig(
              id: categoryId,
              displayName: batchIndex > 1 ? 's_$categoryName' : categoryName,
              parameters: '{"category":"$prefix$categoryId"}',
            ),
          );
        }
      }

      batchIndex++;
    }

    return categories;
  }
}

/// 用于在 Dio 处理响应之前过滤并修正不规范的 Content-Type 响应头，
/// 比如 text/html; charset=utf-8; Cache-control:private
class _SafeContentTypeTransformer extends BackgroundTransformer {
  @override
  Future transformResponse(
    RequestOptions options,
    ResponseBody response,
  ) async {
    final contentTypeList = response.headers[Headers.contentTypeHeader];
    if (contentTypeList != null && contentTypeList.isNotEmpty) {
      final contentType = contentTypeList.first;
      if (contentType.contains(';')) {
        final parts = contentType.split(';');
        final validParts = <String>[];
        for (var i = 0; i < parts.length; i++) {
          final part = parts[i].trim();
          if (i == 0) {
            // 第一部分是 MIME 类型本身，如 text/html
            validParts.add(part);
          } else {
            // 后续是参数部分，标准的参数应该为 key=value 形式，且不应包含冒号
            if (part.contains('=') && !part.contains(':')) {
              validParts.add(part);
            }
          }
        }
        if (validParts.length < parts.length) {
          response.headers[Headers.contentTypeHeader] = [validParts.join('; ')];
        }
      }
    }
    return super.transformResponse(options, response);
  }
}

/// 单次封面解析的探测预算：一条封面最多探测 NexusPHPWebAdapter._maxCoverProbes
/// 张候选图，用完即停，避免失效外链把并发槽拖住。
class _CoverProbeBudget {
  int _remaining = NexusPHPWebAdapter._maxCoverProbes;

  bool get exhausted => _remaining <= 0;

  void consume() {
    if (_remaining > 0) _remaining--;
  }
}
