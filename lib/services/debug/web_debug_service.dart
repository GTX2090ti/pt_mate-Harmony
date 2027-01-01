import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../../models/app_models.dart';
// import '../site_config_service.dart';
import '../../utils/sensitive_data_redactor.dart';
import '../api/site_adapter.dart';
import '../api/nexusphp_web_adapter.dart';
import '../logging/log_file_service.dart';

class WebDebugService {
  WebDebugService._();
  static final WebDebugService instance = WebDebugService._();

  HttpServer? _server;
  List<String> _hostUrls = [];
  String _token = '';
  bool _allowLan = false;

  bool get isRunning => _server != null;
  List<String> get hostUrls => _hostUrls;
  String get hostUrl => _hostUrls.isNotEmpty ? _hostUrls.first : '';

  /// 本次启动生成的访问令牌，所有 API 请求都必须通过 X-Debug-Token 请求头
  /// 或页面设置的 HttpOnly 同源 Cookie 携带；不再接受 URL 查询参数。
  String get accessToken => _token;

  /// 是否监听局域网地址；默认只监听 127.0.0.1。
  bool get allowLan => _allowLan;

  /// 带令牌的地址，方便直接贴进浏览器。令牌放在 #fragment 里，不会随请求
  /// 发往服务端，也不会进入 Referer；页面脚本读取后会立即从地址栏移除。
  List<String> get accessUrls =>
      _hostUrls.map((url) => '$url#token=$_token').toList();

  static String _generateToken() {
    final random = Random.secure();
    final bytes = List<int>.generate(24, (_) => random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  bool _authorized(HttpRequest req) {
    if (_token.isEmpty) return false;
    var provided = req.headers.value('x-debug-token');
    if (provided == null || provided.isEmpty) {
      for (final cookie in req.cookies) {
        if (cookie.name == 'ptm_debug_token') {
          provided = cookie.value;
          break;
        }
      }
    }
    if (provided == null || provided.isEmpty) return false;
    return _constantTimeEquals(provided, _token);
  }

  /// 启动调试服务。
  ///
  /// [allowLan] 为 false（默认）时只监听 127.0.0.1，避免把日志与站点调试接口
  /// 暴露给同一网络里的其它设备；需要局域网访问时由调用方显式开启。
  Future<bool> start({int port = 8833, bool allowLan = false}) async {
    if (_server != null) {
      if (_allowLan == allowLan) return true;
      await stop();
    }
    try {
      final bindAddress = allowLan
          ? InternetAddress.anyIPv4
          : InternetAddress.loopbackIPv4;
      HttpServer server;
      try {
        server = await HttpServer.bind(bindAddress, port);
      } catch (_) {
        server = await HttpServer.bind(bindAddress, 0);
      }
      _server = server;
      _allowLan = allowLan;
      _token = _generateToken();

      if (allowLan) {
        final ips = await _pickLanIPv4();
        _hostUrls = ips.map((ip) => 'http://$ip:${server.port}/').toList();
      }
      if (_hostUrls.isEmpty) {
        _hostUrls = ['http://127.0.0.1:${server.port}/'];
      }

      _serve(server);
      return true;
    } catch (_) {
      _server = null;
      _hostUrls = [];
      _token = '';
      _allowLan = false;
      return false;
    }
  }

  Future<void> stop() async {
    final s = _server;
    _server = null;
    _hostUrls = [];
    _token = '';
    _allowLan = false;
    await s?.close(force: true);
  }

  Future<List<String>> _pickLanIPv4() async {
    final ips = <String>[];
    try {
      final ifs = await NetworkInterface.list(type: InternetAddressType.IPv4);
      for (final ni in ifs) {
        for (final addr in ni.addresses) {
          if (!addr.isLoopback) {
            ips.add(addr.address);
          }
        }
      }
    } catch (_) {}
    return ips.isNotEmpty ? ips : ['127.0.0.1'];
  }

  void _serve(HttpServer server) {
    server.listen((HttpRequest req) async {
      // 不再下发 Access-Control-Allow-Origin: *：只允许同源页面访问，
      // 其它站点无法借浏览器读取日志或调用 /test。
      if (req.method == 'OPTIONS') {
        req.response.statusCode = HttpStatus.noContent;
        await req.response.close();
        return;
      }
      // 页面外壳不含任何敏感数据；鉴权由页面脚本从 #token 读取令牌后设置
      // 同源 Cookie / 请求头，再访问受保护的 API。
      if (req.method == 'GET' && req.uri.path == '/') {
        _handleIndex(req);
        return;
      }
      if (req.method == 'GET' && req.uri.path == '/logs') {
        await _handleLogsPage(req);
        return;
      }
      if (!_authorized(req)) {
        _sendJson(req, {
          'error': 'unauthorized',
        }, status: HttpStatus.unauthorized);
        return;
      }
      try {
        if (req.method == 'GET' && req.uri.path == '/api/logs') {
          await _handleLogsApi(req);
          return;
        }
        if (req.method == 'GET' &&
            (req.uri.path == '/api/logs/raw' ||
                req.uri.path == '/api/logs/file')) {
          await _handleLogsRaw(req);
          return;
        }
        if (req.method == 'POST' && req.uri.path == '/test') {
          await _handleTest(req);
          return;
        }
        req.response.statusCode = HttpStatus.notFound;
        req.response.close();
      } catch (_) {
        _sendJson(req, {'error': 'internal error'});
      }
    });
  }

  /// 递归脱敏响应里的字符串值，避免 /test 把带 passkey 的下载地址回显出去。
  static dynamic _redactDeep(dynamic value) {
    if (value is String) {
      return SensitiveDataRedactor.redact(value, maxLength: 0);
    }
    if (value is Map) {
      return value.map((key, dynamic v) => MapEntry(key, _redactDeep(v)));
    }
    if (value is List) {
      return value.map(_redactDeep).toList();
    }
    return value;
  }

  void _handleIndex(HttpRequest req) {
    req.response.headers.set('Content-Type', 'text/html; charset=utf-8');
    req.response.headers.set('Cache-Control', 'no-store');
    req.response.write(_indexHtml);
    req.response.close();
  }

  Future<void> _handleTest(HttpRequest req) async {
    final bodyStr = await utf8.decodeStream(req);
    Map<String, dynamic> bodyJson = {};
    try {
      bodyJson = jsonDecode(bodyStr) as Map<String, dynamic>;
    } catch (_) {}

    final siteUrl = (bodyJson['siteUrl'] ?? '').toString().trim();
    final cookie = (bodyJson['cookie'] ?? '').toString().trim();
    final templateJsonStr = (bodyJson['templateJson'] ?? '').toString();

    try {
      if (templateJsonStr.isEmpty) {
        throw 'templateJson is empty';
      }

      SiteConfigTemplate tpl;
      try {
        final map = jsonDecode(templateJsonStr) as Map<String, dynamic>;
        map['primaryUrl'] = siteUrl;
        map['id'] = "templateSite";
        tpl = SiteConfigTemplate.fromJson(map);
      } catch (e) {
        throw 'Invalid templateJson: $e';
      }

      final config = tpl.toSiteConfig(
        selectedUrl: siteUrl,
        apiKey: null,
        passKey: null,
        cookie: cookie,
        userId: null,
        isActive: false,
      );

      final adapter = SiteAdapterFactory.createAdapter(config);
      await adapter.init(config);
      if (adapter is NexusPHPWebAdapter) {
        adapter.setCustomTemplate(tpl);
      }

      final profile = await adapter.fetchMemberProfile();
      final categories = await adapter.getSearchCategories();
      final search = await adapter.searchTorrents(pageNumber: 1, pageSize: 5);

      final top3 = search.items
          .take(3)
          .map(
            (e) => {
              'id': e.id,
              'title': e.name,
              'smallDescr': e.smallDescr,
              'discount': e.discount.value,
              'discountText': e.discount.displayText,
              'discountEndTime': e.discountEndTime?.toIso8601String(),
              'downloadUrl': e.downloadUrl,
              'seeders': e.seeders,
              'leechers': e.leechers,
              'sizeBytes': e.sizeBytes,
              'cover': e.cover,
              'createdDate': e.createdDate.toIso8601String(),
              'doubanRating': e.doubanRating,
              'imdbRating': e.imdbRating,
              'isTop': e.isTop,
              'downloadStatus': e.downloadStatus.toString().split('.').last,
              'collection': e.collection,
              'tags': e.tags,
            },
          )
          .toList();

      // MemberProfile.toJson 默认不包含 passKey/authKey，调试面板不再外泄凭据。
      final profileJson = profile.toJson();
      profileJson.remove('uploadedBytes');
      profileJson.remove('downloadedBytes');
      profileJson.remove('lastAccess');

      _sendJson(req, {
        'profile': profileJson,
        'categories': categories
            .map((c) => {'id': c.id, 'name': c.displayName})
            .toList(),
        'torrentsTop3': top3,
      });
    } catch (e) {
      final msg = e is FormatException ? e.message : e.toString();
      _sendJson(req, {'error': msg});
    }
  }

  // ------------------------------------------------------------ 日志 Web 面板

  Future<void> _handleLogsPage(HttpRequest req) async {
    req.response.headers.set('Content-Type', 'text/html; charset=utf-8');
    req.response.headers.set('Cache-Control', 'no-store');
    req.response.write(_logsHtml);
    await req.response.close();
  }

  /// JSON 接口：内存日志 + 文件列表，方便脚本 / AI 读取。
  Future<void> _handleLogsApi(HttpRequest req) async {
    try {
      final files = await _listLogFiles();
      final memory = LogFileService.instance.recentLines;
      final total = LogFileService.instance.appendedLineCount;
      final memoryStart = total - memory.length;
      final since = int.tryParse(req.uri.queryParameters['since'] ?? '');
      var reset = true;
      var payloadMemory = memory;
      if (since != null && since >= memoryStart && since <= total) {
        reset = false;
        payloadMemory = since == total
            ? const <String>[]
            : memory.sublist(since - memoryStart);
      }
      // 内存日志在 LogFileService.append 时已统一脱敏，这里跳过二次脱敏；
      // 文件列表只含受控文件名与时间/大小，不含用户内容。
      _sendJson(req, {
        'enabled': LogFileService.instance.enabled,
        'serverTime': DateTime.now().toIso8601String(),
        'memoryCount': memory.length,
        'memoryStart': memoryStart,
        'memoryEnd': total,
        'reset': reset,
        'memory': payloadMemory,
        'files': files,
      }, redact: false);
    } catch (e) {
      _sendJson(req, {
        'enabled': LogFileService.instance.enabled,
        'error': e.toString(),
        'memory': LogFileService.instance.recentLines,
        'files': const <Map<String, dynamic>>[],
      });
    }
  }

  /// 纯文本：默认返回最新的日志文件（没有文件则返回内存日志），
  /// 支持 ?file=xxx.log 指定文件。AI / curl 直接取这个接口即可。
  Future<void> _handleLogsRaw(HttpRequest req) async {
    final name = req.uri.queryParameters['file'];
    var source = 'memory';
    var text = '';
    // 落盘文件可能包含升级前未脱敏的旧日志，读文件仍需逐行脱敏；
    // 内存日志已在 append 时脱敏，无需重复处理。
    var needsRedaction = false;
    try {
      String? target;
      if (name != null && name.isNotEmpty && _isSafeLogName(name)) {
        target = name;
      } else {
        final files = await _listLogFiles();
        if (files.isNotEmpty) target = files.first['name'] as String;
      }
      if (target != null) {
        text = await _readLogFile(target);
        source = 'file:$target';
        needsRedaction = true;
      }
      if (text.trim().isEmpty) {
        text = LogFileService.instance.recentLines.join('\n');
        source = 'memory';
        needsRedaction = false;
      }
    } catch (e) {
      text = '读取日志失败: $e\n\n${LogFileService.instance.recentLines.join('\n')}';
      source = 'memory';
      needsRedaction = true;
    }
    req.response.headers.set('Content-Type', 'text/plain; charset=utf-8');
    req.response.headers.set('Cache-Control', 'no-store');
    req.response.headers.set('X-Log-Source', source);
    req.response.write(
      needsRedaction ? LogFileService.redactLogText(text) : text,
    );
    await req.response.close();
  }

  bool _isSafeLogName(String name) =>
      !name.contains('/') &&
      !name.contains('\\') &&
      name.toLowerCase().endsWith('.log');

  Future<List<Map<String, dynamic>>> _listLogFiles() async {
    final dirPath = await LogFileService.instance.logsDirectoryPath();
    final dir = Directory(dirPath);
    final files = <Map<String, dynamic>>[];
    if (await dir.exists()) {
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        if (name.toLowerCase().endsWith('.log') == false) continue;
        try {
          final stat = await entity.stat();
          files.add({
            'name': name,
            'size': stat.size,
            'modified': stat.modified.toIso8601String(),
          });
        } catch (_) {}
      }
    }
    files.sort(
      (a, b) => (b['modified'] as String).compareTo(a['modified'] as String),
    );
    return files;
  }

  Future<String> _readLogFile(String name) async {
    final dirPath = await LogFileService.instance.logsDirectoryPath();
    final file = File('$dirPath${Platform.pathSeparator}$name');
    if (!await file.exists()) return '';
    // 最多读取末尾 512KB，避免超大日志撑爆响应。
    const cap = 512 * 1024;
    final length = await file.length();
    if (length <= cap) return file.readAsString();
    final raf = await file.open();
    try {
      await raf.setPosition(length - cap);
      final bytes = await raf.read(cap);
      return utf8.decode(bytes, allowMalformed: true);
    } finally {
      await raf.close();
    }
  }

  void _sendJson(
    HttpRequest req,
    Map<String, dynamic> jsonObj, {
    int status = HttpStatus.ok,
    bool redact = true,
  }) {
    req.response.statusCode = status;
    req.response.headers.set('Content-Type', 'application/json; charset=utf-8');
    // 默认统一脱敏：异常文本与 /test 回显都可能带 passkey / Cookie；
    // 已确认脱敏过的数据路径可显式关闭。
    req.response.write(jsonEncode(redact ? _redactDeep(jsonObj) : jsonObj));
    req.response.close();
  }

  static const String _logsHtml = r'''
<!DOCTYPE html>
<html lang="zh">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>PT-Mate 日志</title>
  <style>
    :root { color-scheme: dark; }
    body { margin: 0; background: #0f1115; color: #e6e6e6;
      font-family: system-ui, -apple-system, "Segoe UI", sans-serif; }
    header { position: sticky; top: 0; z-index: 2; background: #171a21;
      border-bottom: 1px solid #2a2f3a; padding: 10px 14px;
      display: flex; gap: 12px; flex-wrap: wrap; align-items: center; }
    h1 { font-size: 15px; margin: 0 6px 0 0; white-space: nowrap; }
    .meta { color: #8b93a1; font-size: 12px; }
    .spacer { flex: 1; }
    input, button { background: #11141a; color: #dbe4f0; border: 1px solid #2f3644;
      border-radius: 6px; padding: 5px 9px; font-size: 13px; }
    button { cursor: pointer; }
    button:hover { border-color: #4da3ff; }
    a { color: #4da3ff; text-decoration: none; font-size: 13px; }
    a:hover { text-decoration: underline; }
    .files { padding: 8px 14px; border-bottom: 1px solid #20242d;
      font-size: 12px; color: #8b93a1; display: flex; gap: 14px; flex-wrap: wrap; }
    pre { margin: 0; padding: 10px 14px; white-space: pre-wrap; word-break: break-all;
      font: 12px/1.55 ui-monospace, Consolas, monospace; }
  </style>
</head>
<body>
<header>
  <h1>PT-Mate 日志</h1>
  <span class="meta" id="meta">加载中…</span>
  <span class="spacer"></span>
  <input id="q" placeholder="过滤关键字" />
  <button id="auto">自动刷新：开</button>
  <button id="top">回到顶部</button>
  <a id="dl" href="/api/logs/raw" download="pt-mate.log">下载原始日志</a>
</header>
<div class="files" id="files">暂无日志文件</div>
<pre id="out"></pre>
<script>
function readDebugToken() {
  var m = location.hash.match(/(?:^#|&)token=([0-9a-fA-F]+)/);
  var t = m ? m[1] : '';
  try {
    if (t) {
      history.replaceState(null, '', location.pathname + location.search);
      sessionStorage.setItem('ptm_debug_token', t);
      document.cookie = 'ptm_debug_token=' + t + '; path=/; SameSite=Strict';
    } else {
      t = sessionStorage.getItem('ptm_debug_token') || '';
    }
  } catch (e) {}
  return t;
}
var TOKEN = readDebugToken();
var out = document.getElementById('out');
var meta = document.getElementById('meta');
var filesEl = document.getElementById('files');
var q = document.getElementById('q');
var auto = true;
var timer = null;
var lastText = '';
var lines = [];
var since = null;

function nearBottom() {
  return (window.innerHeight + window.scrollY) >= (document.body.scrollHeight - 48);
}

function fmtSize(n) {
  if (n < 1024) return n + 'B';
  if (n < 1048576) return (n / 1024).toFixed(1) + 'KB';
  return (n / 1048576).toFixed(1) + 'MB';
}

function load() {
  var url = '/api/logs';
  if (since !== null) url += '?since=' + encodeURIComponent(String(since));
  fetch(url, { cache: 'no-store', headers: { 'X-Debug-Token': TOKEN } }).then(function (r) {
    return r.json();
  }).then(function (j) {
    var mem = j.memory || [];
    var files = j.files || [];
    if (since === null || j.reset) {
      lines = mem;
    } else if (mem.length) {
      lines = lines.concat(mem);
      if (lines.length > 3000) lines = lines.slice(lines.length - 3000);
    }
    if (typeof j.memoryEnd === 'number') since = j.memoryEnd;
    var stick = nearBottom();
    var info = (j.enabled ? '落盘已开启' : '落盘未开启（仅内存）') +
      ' · 内存 ' + lines.length + ' 行';
    if (files.length) info += ' · 文件 ' + files.length + ' 个';
    info += ' · ' + new Date().toLocaleTimeString();
    meta.textContent = info;

    var kw = q.value.trim();
    var shown = kw ? lines.filter(function (l) { return l.indexOf(kw) >= 0; }) : lines;
    var text = shown.join('\n');
    if (text !== lastText) {
      out.textContent = text;
      lastText = text;
    }
    if (stick) window.scrollTo(0, document.body.scrollHeight);

    if (files.length) {
      var parts = [];
      for (var i = 0; i < files.length; i++) {
        var f = files[i];
        parts.push('<a href="/api/logs/raw?file=' + encodeURIComponent(f.name) +
          '" target="_blank">' + f.name + ' · ' + fmtSize(f.size) + '</a>');
      }
      filesEl.innerHTML = parts.join(' ');
    } else {
      filesEl.textContent = '暂无日志文件（可在 App 设置里开启「记录日志到本地文件」）';
    }
  }).catch(function (e) {
    meta.textContent = '连接失败：' + e;
  });
}

function tick() { if (auto) load(); }

document.getElementById('auto').onclick = function (e) {
  auto = !auto;
  e.target.textContent = '自动刷新：' + (auto ? '开' : '关');
};
document.getElementById('top').onclick = function () { window.scrollTo(0, 0); };
q.oninput = function () { load(); };

load();
timer = setInterval(tick, 2000);
</script>
</body>
</html>
''';

  static const String _indexHtml = '''
<!DOCTYPE html>
<html lang="zh">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>PT-Mate Web 调试</title>
  <style>
    body { font-family: system-ui, sans-serif; padding: 16px; }
    label { display:block; margin-top:12px; }
    input, textarea { width:100%; padding:8px; margin-top:4px; }
    button { margin-top:16px; padding:8px 12px; }
    pre { background:#f6f8fa; padding:12px; overflow:auto; }
  </style>
  </head>
<body>
  <h2>PT-Mate Web 调试</h2>
  <p>
    <a href="/logs" style="color:#2563eb">📄 打开日志面板（/logs）</a>
    &nbsp;·&nbsp;
    <a href="/api/logs/raw" style="color:#2563eb">AI 读取纯文本（/api/logs/raw）</a>
    &nbsp;·&nbsp;
    <a href="/api/logs" style="color:#2563eb">JSON（/api/logs）</a>
  </p>
  <label>站点地址
    <input id="siteUrl" placeholder="https://example.com" />
  </label>
  <label>Cookie
    <input id="cookie" placeholder="uid=...; pass=..." />
  </label>
  <label>详细配置（参考 assets/sites/ 下面的 <a href="https://github.com/JustLookAtNow/pt_mate/tree/master/assets/sites">json 文件</a>）
    <p>另有配置说明一份，参考 <a href="https://github.com/GTX2090ti/pt_mate-Harmony/blob/master/docs/sites/SITE_CONFIGURATION_GUIDE.md">配置说明</a></p>
    <textarea id="templateJson" rows="12" placeholder="{\n  ...\n}"></textarea>
  </label>
  <button id="testBtn">测试</button>
  <h3>返回结果</h3>
  <pre id="out"></pre>
  <script>
    function readDebugToken() {
      var m = location.hash.match(/(?:^#|&)token=([0-9a-fA-F]+)/);
      var t = m ? m[1] : '';
      try {
        if (t) {
          history.replaceState(null, '', location.pathname + location.search);
          sessionStorage.setItem('ptm_debug_token', t);
          document.cookie = 'ptm_debug_token=' + t + '; path=/; SameSite=Strict';
        } else {
          t = sessionStorage.getItem('ptm_debug_token') || '';
        }
      } catch (e) {}
      return t;
    }
    const TOKEN = readDebugToken();
    const el = (id) => document.getElementById(id);
    el('testBtn').onclick = async () => {
      el('out').textContent = '测试中...';
      const payload = {
        siteUrl: el('siteUrl').value.trim(),
        cookie: el('cookie').value.trim(),
        templateJson: el('templateJson').value.trim(),
      };
      try {
        const res = await fetch('/test', {
          method:'POST',
          headers:{'Content-Type':'application/json', 'X-Debug-Token': TOKEN},
          body: JSON.stringify(payload)
        });
        const json = await res.json();
        el('out').textContent = JSON.stringify(json, null, 2);
      } catch (e) {
        el('out').textContent = '请求失败: ' + e;
      }
    };
  </script>
</body>
</html>
''';
}
