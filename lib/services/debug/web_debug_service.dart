import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../models/app_models.dart';
// import '../site_config_service.dart';
import '../api/site_adapter.dart';
import '../api/nexusphp_web_adapter.dart';
import '../logging/log_file_service.dart';

class WebDebugService {
  WebDebugService._();
  static final WebDebugService instance = WebDebugService._();

  HttpServer? _server;
  List<String> _hostUrls = [];

  bool get isRunning => _server != null;
  List<String> get hostUrls => _hostUrls;
  String get hostUrl => _hostUrls.isNotEmpty ? _hostUrls.first : '';

  Future<bool> start({int port = 8833}) async {
    if (_server != null) return true;
    try {
      HttpServer server;
      try {
        server = await HttpServer.bind(InternetAddress.anyIPv4, port);
      } catch (_) {
        server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      }
      _server = server;

      final ips = await _pickLanIPv4();
      _hostUrls = ips.map((ip) => 'http://$ip:${server.port}/').toList();
      if (_hostUrls.isEmpty) {
        _hostUrls = ['http://127.0.0.1:${server.port}/'];
      }

      _serve(server);
      return true;
    } catch (_) {
      _server = null;
      _hostUrls = [];
      return false;
    }
  }

  Future<void> stop() async {
    final s = _server;
    _server = null;
    _hostUrls = [];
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
      req.response.headers.set('Access-Control-Allow-Origin', '*');
      req.response.headers.set('Access-Control-Allow-Methods', 'GET,POST');
      req.response.headers.set('Access-Control-Allow-Headers', 'Content-Type');
      if (req.method == 'OPTIONS') {
        req.response.statusCode = HttpStatus.noContent;
        await req.response.close();
        return;
      }
      try {
        if (req.method == 'GET' && req.uri.path == '/') {
          _handleIndex(req);
          return;
        }
        if (req.method == 'GET' && req.uri.path == '/logs') {
          await _handleLogsPage(req);
          return;
        }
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

  void _handleIndex(HttpRequest req) {
    req.response.headers.set('Content-Type', 'text/html; charset=utf-8');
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
      final search = await adapter.searchTorrents(
        pageNumber: 1,
        pageSize: 5,
      );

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

      final profileJson = profile.toJson();
      profileJson.remove('uploadedBytes');
      profileJson.remove('downloadedBytes');
      profileJson.remove('lastAccess');
      if (profileJson['passKey'] != null) {
        final pk = profileJson['passKey'].toString();
        if (pk.length > 6) {
          profileJson['passKey'] = pk.substring(pk.length - 6);
        }
      }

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
      _sendJson(req, {
        'enabled': LogFileService.instance.enabled,
        'serverTime': DateTime.now().toIso8601String(),
        'memoryCount': LogFileService.instance.recentLineCount,
        'memory': LogFileService.instance.recentLines,
        'files': files,
      });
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
      }
      if (text.trim().isEmpty) {
        text = LogFileService.instance.recentLines.join('\n');
        source = 'memory';
      }
    } catch (e) {
      text =
          '读取日志失败: $e\n\n${LogFileService.instance.recentLines.join('\n')}';
      source = 'memory';
    }
    req.response.headers.set('Content-Type', 'text/plain; charset=utf-8');
    req.response.headers.set('Cache-Control', 'no-store');
    req.response.headers.set('X-Log-Source', source);
    req.response.write(text);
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

  void _sendJson(HttpRequest req, Map<String, dynamic> jsonObj) {
    req.response.headers.set('Content-Type', 'application/json; charset=utf-8');
    req.response.write(jsonEncode(jsonObj));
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
var out = document.getElementById('out');
var meta = document.getElementById('meta');
var filesEl = document.getElementById('files');
var q = document.getElementById('q');
var auto = true;
var timer = null;
var lastText = '';

function nearBottom() {
  return (window.innerHeight + window.scrollY) >= (document.body.scrollHeight - 48);
}

function fmtSize(n) {
  if (n < 1024) return n + 'B';
  if (n < 1048576) return (n / 1024).toFixed(1) + 'KB';
  return (n / 1048576).toFixed(1) + 'MB';
}

function load() {
  fetch('/api/logs', { cache: 'no-store' }).then(function (r) {
    return r.json();
  }).then(function (j) {
    var mem = j.memory || [];
    var files = j.files || [];
    var stick = nearBottom();
    var info = (j.enabled ? '落盘已开启' : '落盘未开启（仅内存）') +
      ' · 内存 ' + mem.length + ' 行';
    if (files.length) info += ' · 文件 ' + files.length + ' 个';
    info += ' · ' + new Date().toLocaleTimeString();
    meta.textContent = info;

    var kw = q.value.trim();
    var shown = kw ? mem.filter(function (l) { return l.indexOf(kw) >= 0; }) : mem;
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
          headers:{'Content-Type':'application/json'},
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
