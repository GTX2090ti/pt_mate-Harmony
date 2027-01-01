import 'download_url_utils.dart';

/// 日志、错误提示与导出文件中的敏感信息脱敏工具。
///
/// 覆盖常见凭据形态：URL 查询参数 / 路径中的 passkey，JSON 或查询字符串
/// 里的 password / token / cookie 字段，以及 Cookie / Authorization 请求头。
/// 最后统一截断，避免服务端返回整页 HTML 把 UI 或日志撑爆。
class SensitiveDataRedactor {
  SensitiveDataRedactor._();

  static const int defaultMaxLength = 300;

  static final RegExp _headerSecret = RegExp(
    r'((?:^|[\r\n])\s*(?:cookie|set-cookie|authorization)\s*:\s*)[^\r\n]+',
    caseSensitive: false,
  );

  static final RegExp _cookieValue = RegExp(
    r'''(["']?(?:cookie|set-cookie)["']?\s*[:=]\s*)(?:"[^"]*"|'[^']*'|[^,}\]\n]+)''',
    caseSensitive: false,
  );

  static final RegExp _jsonKeyValue = RegExp(
    r'''("?(?:password|passwd|passkey|pass_key|authkey|auth_key|api_key|apikey|cookie|token|secret|session|session_id|_session_id|authorization)"?\s*[:=]\s*)("[^"]*"|'[^']*'|[^\s,;&}\]<>]+)''',
    caseSensitive: false,
  );

  static final RegExp _bearer = RegExp(
    r'\bBearer\s+[A-Za-z0-9._~+/=-]+',
    caseSensitive: false,
  );

  /// 快速预检：不含任何敏感关键字/URL 形态的普通日志跳过全部脱敏正则。
  static const List<String> _sensitiveHints = [
    'pass',
    'key',
    'cookie',
    'authorization',
    'bearer',
    'token',
    'secret',
    'session',
    'jwt',
    'uid',
    'userid',
    'user_id',
    'downhash',
    'torrent_pass',
    'signature',
    'sign=',
    '://',
    '/dl/',
    '/download/',
    '/torrent',
    '密钥',
    '密匙',
    '密鑰',
  ];

  static bool _mightContainSensitive(String text) {
    final lower = text.toLowerCase();
    for (final hint in _sensitiveHints) {
      if (lower.contains(hint)) return true;
    }
    return false;
  }

  /// 网页/日志里常见的 `Passkey: xxxx`、`密钥：xxxx` 形式。
  static final RegExp _labeledSecret = RegExp(
    r'(?<![A-Za-z0-9_])(pass\s*key|密钥|密匙|密鑰|auth\s*key|api\s*key|access\s*token|refresh\s*token)\s*[:：=]\s*["\x27]?([A-Za-z0-9_\-]{6,})["\x27]?',
    caseSensitive: false,
  );

  /// 脱敏文本并限制长度。超长时保留开头部分并追加省略号。
  static String redact(String? input, {int maxLength = defaultMaxLength}) {
    if (input == null || input.isEmpty) return '';
    var text = input;
    if (_mightContainSensitive(text)) {
      text = DownloadUrlUtils.maskSensitive(text);
      text = text.replaceAllMapped(
        _headerSecret,
        (match) => '${match.group(1)}***',
      );
      text = text.replaceAllMapped(_bearer, (match) => 'Bearer ***');
      text = text.replaceAllMapped(
        _labeledSecret,
        (match) => '${match.group(1)}: ***',
      );
      text = text.replaceAllMapped(
        _cookieValue,
        (match) => '${match.group(1)}***',
      );
      text = text.replaceAllMapped(_jsonKeyValue, (match) {
        final raw = match.group(2) ?? '';
        final quote = raw.startsWith('"')
            ? '"'
            : (raw.startsWith("'") ? "'" : '');
        return '${match.group(1)}$quote***$quote';
      });
    }
    if (maxLength > 0 && text.length > maxLength) {
      return '${text.substring(0, maxLength)}…';
    }
    return text;
  }

  /// 面向 UI 的异常文本：脱敏并截断。
  static String redactError(Object error, {int maxLength = 400}) =>
      redact(error.toString(), maxLength: maxLength);
}
