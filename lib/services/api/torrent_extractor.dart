// Constructor parameter names are part of this extractor's public API.
// ignore_for_file: prefer_initializing_formals

import '../../models/app_models.dart';
import '../../utils/download_url_utils.dart';
import 'external_subtitle_detector.dart';
import 'html_extractor.dart';

/// 种子行提取器
/// 封装从单个 HTML 行元素提取 TorrentItem 的完整逻辑
class TorrentRowExtractor {
  final Map<String, dynamic> _rawFieldsConfig;
  final Map<String, FieldConfig> _fields;
  final Map<String, String> _discountMapping;
  final Map<String, String> _tagMapping;
  final String _userId;
  final HtmlExtractor _extractor = HtmlExtractor();

  TorrentRowExtractor({
    required Map<String, dynamic> fieldsConfig,
    required Map<String, String> discountMapping,
    required Map<String, String> tagMapping,
    String userId = '',
  }) : _rawFieldsConfig = fieldsConfig,
       _fields = HtmlExtractor.parseFieldConfigs(fieldsConfig),
       _discountMapping = discountMapping,
       _tagMapping = tagMapping,
       _userId = userId;

  /// 从行元素提取 TorrentItem
  /// 如果 torrentId 缺失或为空，返回 null（跳过当前行）
  TorrentItem? extract(
    dynamic rowElement, {
    required String baseUrl,
    required String passKey,
    List<String>? logs,
  }) {
    final extracted = _extractor.extractRowResultsSync(rowElement, _fields);

    // 提取种子ID - 必须字段，缺失则跳过
    final torrentId = extracted['torrentId']?.first.stringOrEmpty ?? '';
    if (torrentId.isEmpty) {
      logs?.add(
        'TorrentRowExtractor: 缺失 torrentId，跳过当前行。配置: ${_fields['torrentId']?.toJson()}',
      );
      return null;
    }

    // 提取基本字段
    final torrentName = extracted['torrentName']?.first.stringOrEmpty ?? '';
    final description = extracted['description']?.first.stringOrEmpty ?? '';
    final discountRaw = extracted['discount']?.first.stringOrEmpty ?? '';
    final discountEndTimeRaw =
        extracted['discountEndTime']?.first.stringOrEmpty ?? '';
    final sizeText = extracted['sizeText']?.first.stringOrEmpty ?? '';
    final downloadStatusText =
        extracted['downloadStatus']?.first.stringOrEmpty ?? '';
    final coverRaw = extracted['cover']?.first.stringOrEmpty ?? '';
    final doubanRating = extracted['doubanRating']?.first.stringOrEmpty ?? '';
    final imdbRating = extracted['imdbRating']?.first.stringOrEmpty ?? '';
    // AniDB 动画 ID：部分 NexusPHP 站点（如 U2）在列表行里附带 anidb 链接
    String? anidbId = extracted['anidbId']?.first.stringOrEmpty ?? '';
    if (anidbId.isEmpty) {
      final match = RegExp(
        r'anidb\.net/(?:anime|a)(\d+)',
        caseSensitive: false,
      ).firstMatch(_elementHtml(rowElement));
      anidbId = match?.group(1) ?? '';
    }

    // 提取标签列表（原始字符串）
    final tagRawList = extracted['tag']?.allValues ?? const <String>[];

    // 解析下载链接
    var downloadUrl = '';
    final downloadUrlConfig = _fields['downloadUrl'];
    if (downloadUrlConfig != null && downloadUrlConfig.hasValue) {
      // 使用 value 模板生成下载链接
      downloadUrl = TypedConverter.resolveDownloadUrl(
        downloadUrlConfig.value!,
        torrentId,
        passKey,
        baseUrl,
        userId: _userId,
      );
    } else if (downloadUrlConfig != null &&
        (downloadUrlConfig.selector?.isNotEmpty ?? false)) {
      // fallback: 只有确实配置了 selector 才使用 HTML 提取值。
      // 空配置（如部分站点模板的 downloadUrl: {}）会让提取器取整行文本，
      // 拼成 URL 只会得到 404；此时留空，交给 genDlToken 生成下载链接。
      downloadUrl = extracted['downloadUrl']?.first.stringOrEmpty ?? '';
    }
    // 默认 NexusPHPWeb 模板的 downloadUrl 就是空配置；这类站点（自定义
    // NexusPHP 站）列表行里通常自带 download.php?id=...&passkey=... 链接，
    // 直接取站点自己的链接，比依赖 passKey 拼接更可靠。
    if (downloadUrl.isEmpty) {
      downloadUrl = _findGenericDownloadHref(rowElement) ?? '';
    }
    // 网页里的 href 常是 download.php?id=... 这类相对路径（模板没写 {baseUrl}
    // 或走 selector 兜底时），必须用站点 baseUrl 补全后再交给下载器。
    if (downloadUrl.isNotEmpty) {
      downloadUrl = DownloadUrlUtils.normalize(
        downloadUrl,
        baseUrl: baseUrl,
      ).toDownloaderUrl();
    }

    // 解析封面URL
    final cover = TypedConverter.resolveUrl(coverRaw, baseUrl);

    // 解析日期时间配置
    final discountEndTimeTimeConfig = _extractNestedConfig(
      'discountEndTime',
      'time',
    );
    final createDateTimeConfig = _extractNestedConfig('createDate', 'time');

    // 列表行如果已经带有字幕链接/图标，直接作为外挂字幕状态；
    // 没有则保持 null，由列表页异步读取详情页补全。
    final rowSubtitleStatus = ExternalSubtitleDetector.detectRowMarker(
      _elementHtml(rowElement),
    );

    // 构建 TorrentItem
    return TorrentItem(
      id: torrentId,
      name: torrentName,
      smallDescr: description.trim(),
      discount: TypedConverter.parseDiscount(
        discountRaw.isNotEmpty ? discountRaw : null,
        _discountMapping,
      ),
      discountEndTime: discountEndTimeRaw.isNotEmpty
          ? extracted['discountEndTime']?.first.parseDateTime(
              format: discountEndTimeTimeConfig?['format'] as String?,
              zone: discountEndTimeTimeConfig?['zone'] as String?,
              fieldName: 'discountEndTime',
            )
          : null,
      downloadUrl: downloadUrl.isNotEmpty ? downloadUrl : null,
      seeders: extracted['seedersText']?.first.intValueOr(0) ?? 0,
      leechers: extracted['leechersText']?.first.intValueOr(0) ?? 0,
      sizeBytes: TypedConverter.parseSizeToBytes(sizeText),
      downloadStatus: TypedConverter.parseDownloadStatus(downloadStatusText),
      collection: extracted['collection']?.first.asBool ?? false,
      imageList: const [],
      cover: cover,
      createdDate:
          extracted['createDate']?.first.parseDateTime(
            format: createDateTimeConfig?['format'] as String?,
            zone: createDateTimeConfig?['zone'] as String?,
            fieldName: 'createdDate',
          ) ??
          // 解析失败不再回退到 DateTime.now()：那会让「未知发布时间」的种子
          // 在按时间排序时排到最前，看起来像刚发布。用 epoch 0 明确未知。
          DateTime.fromMillisecondsSinceEpoch(0),
      doubanRating: doubanRating.isNotEmpty ? doubanRating : 'N/A',
      imdbRating: imdbRating.isNotEmpty ? imdbRating : 'N/A',
      anidbId: anidbId.isNotEmpty ? anidbId : null,
      isTop: extracted['isTop']?.first.asBool ?? false,
      tags: TypedConverter.parseTags(
        torrentName,
        description,
        tagRawList,
        _tagMapping,
      ),
      comments: extracted['comments']?.first.intValueOr(0) ?? 0,
      hasExternalSubtitle: rowSubtitleStatus,
    );
  }

  /// 从行内查找 NexusPHP 通用的种子下载链接（download.php?id=...）。
  String? _findGenericDownloadHref(dynamic rowElement) {
    for (final selector in const [
      'a[href*="download.php"]',
      'a[href*="download?"]',
    ]) {
      for (final element
          in _extractor.findElementBySelector(rowElement, selector)) {
        final href = element?.attributes?['href'];
        if (href is String && href.trim().isNotEmpty) return href.trim();
      }
    }
    return null;
  }

  /// 读取行元素内部 HTML，用于识别行内字幕标记。
  String _elementHtml(dynamic element) {
    try {
      final html = element?.innerHtml;
      return html is String ? html : '';
    } catch (_) {
      return '';
    }
  }

  /// 提取嵌套配置，如 fieldsConfig['discountEndTime']['time']
  Map<String, dynamic>? _extractNestedConfig(
    String fieldName,
    String nestedKey,
  ) {
    final fieldConfig = _rawFieldsConfig[fieldName] as Map<String, dynamic>?;
    if (fieldConfig == null) return null;
    return fieldConfig[nestedKey] as Map<String, dynamic>?;
  }
}
