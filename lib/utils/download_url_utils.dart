/// 下载地址规范化工具。
///
/// 主页、聚合搜索、免费中心、详情页、HTML 提取器和各下载器客户端都会拿到站点
/// 配置或网页里抠出来的下载地址。任意一层漏掉相对路径解析、`##` 标记处理或
/// 磁力识别，就会把 scheme 为空的地址送进本地中转校验，最终报出
/// 「下载地址不是 http(s) 直链（无法解析）」。
class DownloadUrlUtils {
  DownloadUrlUtils._();

  static final RegExp _edgeWhitespaceOrZeroWidth = RegExp(
    r'^[\s\u200B-\u200D\uFEFF]+|[\s\u200B-\u200D\uFEFF]+$',
  );

  static final RegExp _htmlAmpEntity = RegExp(
    r'&(?:amp|#0*38|#x0*26);',
    caseSensitive: false,
  );

  static final RegExp _lineBreaks = RegExp(r'[\r\n\t]+');

  static final RegExp _whitespace = RegExp(r'\s');

  static final RegExp _sensitiveQuery = RegExp(
    r'([?&](?:passkey|pass_key|downhash|authkey|auth_key|torrent_pass|'
    r'torrentpass|token|jwt|uid|userid|user_id|apikey|api_key|secret|'
    r'sign|signature)=)[^&#\s]*',
    caseSensitive: false,
  );

  static final RegExp _userInfoPassword = RegExp(
    r'^([A-Za-z][A-Za-z0-9+.-]*://[^/@:]+:)[^/@]+@',
  );

  /// 形如 `/dl/123/<passkey>` 的路径内密钥。
  static final RegExp _pathPasskey = RegExp(
    r'(/(?:dl|download|torrents?/download)/[^/?#]+/)([A-Za-z0-9_-]{8,})'
    r'(?=/|$|[?#])',
    caseSensitive: false,
  );

  /// 站点入口脚本（用户把浏览器地址栏的 index.php 直接填成站点地址时会带上）。
  static final RegExp _indexScript = RegExp(
    r'^index\.(?:php|html?|aspx?|jsp|cgi)$',
    caseSensitive: false,
  );

  /// 截断地址，避免超长 URL 把错误提示撑爆，同时保留足够定位信息。
  static String truncateForError(String value, {int maxLength = 160}) {
    final oneLine = value.replaceAll(_lineBreaks, ' ').trim();
    if (oneLine.length <= maxLength) return oneLine;
    return '${oneLine.substring(0, maxLength)}…';
  }

  /// 还原 HTML 转义残留（`&amp;` / `&#38;` / `&#x26;`），覆盖二次转义。
  static String unescapeHtmlEntities(String value) {
    var text = value;
    while (true) {
      final next = text.replaceAll(_htmlAmpEntity, '&');
      if (next == text) return text;
      text = next;
    }
  }

  static String _trimNoise(String value) =>
      value.replaceAll(_edgeWhitespaceOrZeroWidth, '');

  /// 磁力链接判断（scheme 大小写不敏感，容忍首尾空白）。
  static bool isMagnetUrl(String url) =>
      url.trimLeft().toLowerCase().startsWith('magnet:');

  /// 解析并规范化下载地址。
  ///
  /// [baseUrl] 为站点根地址，用于补全 `download.php?id=...`、`/dl/...`、
  /// `//host/path` 这类相对地址。返回结果保留 `##` 强制本地中转标记。
  static NormalizedDownloadUrl normalize(String raw, {String? baseUrl}) {
    var text = _trimNoise(unescapeHtmlEntities(raw));
    var forceRelay = false;
    // 允许出现 `####https://...`、`## ##https://...` 等重复标记。
    while (text.startsWith('##')) {
      forceRelay = true;
      text = _trimNoise(text.substring(2));
    }

    if (text.isEmpty) {
      return NormalizedDownloadUrl(
        url: '',
        original: raw,
        forceRelay: forceRelay,
        isMagnet: false,
      );
    }

    if (isMagnetUrl(text)) {
      return NormalizedDownloadUrl(
        url: text,
        original: raw,
        forceRelay: forceRelay,
        isMagnet: true,
      );
    }

    return NormalizedDownloadUrl(
      url: _rewriteEntryScriptPrefix(
        resolveRelativeUrl(text, baseUrl),
        baseUrl,
      ),
      original: raw,
      forceRelay: forceRelay,
      isMagnet: false,
    );
  }

  /// 站点 baseUrl 末尾若是入口脚本（如 `https://site.com/index.php[/]`），
  /// 相对下载地址要相对站点目录补全；否则会拼出 `/index.php/download.php`
  /// 这类站点侧必然 404 的地址。
  static String sanitizeBaseUrl(String baseUrl) {
    final raw = baseUrl.trim();
    if (raw.isEmpty) return raw;
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.host.isEmpty) return raw;
    final segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.isEmpty || !_indexScript.hasMatch(segments.last)) return raw;
    segments.removeLast();
    final path = segments.isEmpty ? '/' : '/${segments.join('/')}/';
    return uri.replace(path: path).toString();
  }

  /// 模板已经用未清洗的 baseUrl 拼出的绝对地址（如
  /// `https://site.com/index.php/download.php?...`）在这里改回站点目录。
  static String _rewriteEntryScriptPrefix(String url, String? baseUrl) {
    if (url.isEmpty || baseUrl == null) return url;
    final rawBase = baseUrl.trim();
    if (rawBase.isEmpty) return url;
    final cleanBase = sanitizeBaseUrl(rawBase);
    if (cleanBase == rawBase) return url;

    final rawPrefix = rawBase.endsWith('/') ? rawBase : '$rawBase/';
    if (url.startsWith(rawPrefix)) {
      return '$cleanBase${url.substring(rawPrefix.length)}';
    }
    if (url.toLowerCase().startsWith(rawPrefix.toLowerCase())) {
      return '$cleanBase${url.substring(rawPrefix.length)}';
    }
    return url;
  }

  /// 粗判字符串是否可能是下载地址。
  ///
  /// 网页行文本（种子名 + 大小等）在字段配置为空时会被提取器整行兜底，
  /// 若直接按相对路径补全，就会得到一个 404 的伪 URL。这里先挡掉
  /// 含空白、既无 scheme 也无路径/查询特征的普通文本。
  static bool looksLikeUrl(String raw) {
    var text = _trimNoise(unescapeHtmlEntities(raw));
    while (text.startsWith('##')) {
      text = _trimNoise(text.substring(2));
    }
    if (text.isEmpty) return false;
    if (isMagnetUrl(text)) return true;
    if (_whitespace.hasMatch(text)) return false;
    final parsed = Uri.tryParse(text);
    if (parsed != null && parsed.hasScheme) return true;
    final lower = text.toLowerCase();
    if (text.startsWith('//') ||
        text.startsWith('/') ||
        lower.startsWith('www.')) {
      return true;
    }
    if (text.contains('/') || text.contains('?')) return true;
    return lower.endsWith('.torrent') ||
        RegExp(r'\.(?:php|asp|aspx|cgi)(?:$|\?)').hasMatch(lower);
  }

  /// 给日志/错误信息里的下载地址打码，避免 passkey 泄露。
  static String maskSensitive(String url) {
    if (url.isEmpty) return url;
    var text = url.replaceAllMapped(
      _sensitiveQuery,
      (match) => '${match.group(1)}***',
    );
    text = text.replaceAllMapped(
      _userInfoPassword,
      (match) => '${match.group(1)}***@',
    );
    return text.replaceAllMapped(_pathPasskey, (match) => '${match.group(1)}***');
  }

  /// 仅做相对地址补全；带 scheme 的地址与磁力链接原样返回。
  static String resolveRelativeUrl(String url, String? baseUrl) {
    if (url.isEmpty || isMagnetUrl(url)) return url;
    // 普通文本/整行 HTML 文本不是地址，不要拼成伪 URL 去请求（必然 404）。
    if (!looksLikeUrl(url)) return url;

    final candidate = Uri.tryParse(url);
    if (candidate != null && candidate.hasScheme) return url;

    if (url.startsWith('//')) {
      final scheme = _schemeOf(baseUrl) ?? 'https';
      return '$scheme:$url';
    }

    // `www.example.com/download.php?...` 是漏写了 scheme 的绝对地址，
    // 不能当相对路径拼到站点路径后面。
    if (url.toLowerCase().startsWith('www.')) {
      final scheme = _schemeOf(baseUrl) ?? 'https';
      return '$scheme://$url';
    }

    final base = _parseBase(baseUrl);
    if (base == null) return url;
    try {
      return base.resolve(url).toString();
    } on FormatException {
      return url;
    }
  }

  static String? _schemeOf(String? baseUrl) {
    final base = Uri.tryParse(baseUrl?.trim() ?? '');
    if (base == null || !base.hasScheme) return null;
    final scheme = base.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    return scheme;
  }

  static Uri? _parseBase(String? baseUrl) {
    final raw = sanitizeBaseUrl(baseUrl ?? '');
    if (raw.isEmpty) return null;
    final base = Uri.tryParse(raw);
    if (base == null || base.host.isEmpty) return null;
    final scheme = base.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    // 没有末尾斜杠的站点目录（https://site.com/forum）按目录解析。
    if (base.path.isNotEmpty && !base.path.endsWith('/')) {
      return base.replace(path: '${base.path}/');
    }
    return base;
  }

  /// 是否是合法的绝对 http(s) 地址（scheme + host 都齐全）。
  static bool isHttpUrl(String url) {
    final parsed = tryParseHttpUri(url);
    return parsed != null && parsed.host.isNotEmpty;
  }

  /// scheme 为 http/https 时返回解析结果；否则返回 null。
  /// scheme 合法但缺少主机名时返回的 [Uri.host] 为空。
  static Uri? tryParseHttpUri(String url) {
    final parsed = Uri.tryParse(url);
    if (parsed == null) return null;
    final scheme = parsed.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    return parsed;
  }
}

/// 规范化后的下载地址。
class NormalizedDownloadUrl {
  const NormalizedDownloadUrl({
    required this.url,
    required this.original,
    required this.forceRelay,
    required this.isMagnet,
  });

  /// 已去掉 `##` 标记、HTML 转义和首尾空白，并补全相对路径的地址。
  final String url;

  /// 调用方传入的原始地址，用于报错定位。
  final String original;

  /// 原始地址带 `##` 强制本地中转标记。
  final bool forceRelay;

  /// 地址是磁力链接（大小写不敏感）。
  final bool isMagnet;

  bool get isEmpty => url.isEmpty;

  /// 交回下游（下载器客户端 / 中转校验）时保留 `##` 强制中转标记。
  String toDownloaderUrl() => forceRelay ? '##$url' : url;
}
