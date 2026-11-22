import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../logging/log_file_service.dart';
import '../storage/storage_service.dart';

/// 代理可达性状态。
///
/// 初值是 [unknown]：配置刚加载、或刚切换网络时，我们还不知道代理能不能连上。
/// 旧实现初值是「可达」，导致首个请求必定先去撞一次代理，在数据流量下白等
/// 一整个 connectTimeout 才回退——用户看到的就是「连接超时」。
enum ProxyReachability {
  /// 未探测过：按直连慢启动，不主动撞代理。
  unknown,

  /// 探测成功（或未启用代理）：正常走代理。
  reachable,

  /// 探测失败：直连，并按冷却期重探。
  unreachable,
}

class ProxyService {
  ProxyService._();
  static final ProxyService instance = ProxyService._();

  /// 探测失败后的重探冷却。首次探测失败 10 秒后即可重探，
  /// 切回 WiFi 后能较快恢复代理；成功路径不设冷却。
  static const Duration unreachableProbeCooldown = Duration(seconds: 10);

  /// 单次 TCP 探测超时。
  static const Duration probeTimeout = Duration(seconds: 3);

  // 内存中缓存最新的代理配置参数
  bool isProxyEnabled = false;
  String proxyHost = '';
  int proxyPort = 7890;
  String proxyUsername = '';
  String proxyPassword = '';
  bool bypassLan = true;
  List<String> bypassRules = [];

  ProxyReachability _reachability = ProxyReachability.unknown;
  DateTime? _lastProbeAt;
  Future<void>? _inFlightProbe;

  /// 供测试替换真实的 TCP 探测。
  Future<bool> Function(String host, int port, Duration timeout) probeConnector =
      _tcpProbe;

  /// 当前可达性状态。
  ProxyReachability get reachability => _reachability;

  /// 仅供测试：把可达性归零回 [ProxyReachability.unknown]。
  ///
  /// 单例跨测试用例保留状态，没有这个钩子就无法干净地断言初始态。
  @visibleForTesting
  void resetReachabilityForTesting() {
    _reachability = ProxyReachability.unknown;
    _lastProbeAt = null;
    _inFlightProbe = null;
  }

  /// 当前代理是否被认为可达（unknown 视为不可依赖，按直连处理）。
  bool get proxyReachable => _reachability == ProxyReachability.reachable;

  /// 是否需要按直连处理：未启用、配置不全，或代理不可用。
  bool get shouldBypassProxy {
    if (!isProxyEnabled || proxyHost.isEmpty || proxyPort <= 0) return true;
    return _reachability != ProxyReachability.reachable;
  }

  static Future<bool> _tcpProbe(String host, int port, Duration timeout) async {
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
      return true;
    } catch (_) {
      return false;
    } finally {
      socket?.destroy();
    }
  }

  /// 立即探测代理可达性（TCP 连接测试）。
  ///
  /// 并发调用会复用同一次进行中的探测，避免切换网络时打出一串连接。
  Future<void> probeProxy() {
    final pending = _inFlightProbe;
    if (pending != null) return pending;
    final started = _runProbe();
    _inFlightProbe = started;
    return started.whenComplete(() {
      if (identical(_inFlightProbe, started)) _inFlightProbe = null;
    });
  }

  Future<void> _runProbe() async {
    _lastProbeAt = DateTime.now();

    if (!isProxyEnabled || proxyHost.isEmpty || proxyPort <= 0) {
      _reachability = ProxyReachability.reachable;
      return;
    }

    final host = proxyHost;
    final port = proxyPort;
    bool ok;
    try {
      ok = await probeConnector(host, port, probeTimeout);
    } catch (error) {
      LogFileService.instance.append('代理探测异常 host=$host:$port err=$error');
      ok = false;
    }

    // 探测期间配置可能已被改写（例如用户关掉了代理），此时结果作废。
    if (!isProxyEnabled || proxyHost != host || proxyPort != port) return;

    _reachability = ok
        ? ProxyReachability.reachable
        : ProxyReachability.unreachable;
    LogFileService.instance.append(
      '代理探测结果 host=$host:$port reachable=$ok',
    );
  }

  /// 若距上次失败的探测已超过冷却期，则异步重探（不阻塞调用方）。
  ///
  /// 仅在 [ProxyReachability.unreachable] 下生效：可达或未探测时无需重探。
  void scheduleProbeIfNeeded() {
    if (!isProxyEnabled || proxyHost.isEmpty || proxyPort <= 0) return;
    if (_reachability != ProxyReachability.unreachable) return;
    final last = _lastProbeAt;
    if (last != null &&
        DateTime.now().difference(last) < unreachableProbeCooldown) {
      return;
    }
    unawaited(probeProxy());
  }

  /// 在应用启动时初始化并应用代理设置。
  ///
  /// [applySettings] 内部对每一步存储读取都做了独立降级，避免配置只加载一半
  /// 就把脏状态暴露给请求层。
  Future<void> init() async {
    // 全局只注入一次 AppHttpOverrides
    HttpOverrides.global = AppHttpOverrides();
    // applySettings 末尾会主动探测一次，避免代理不可达时所有请求空等。
    await applySettings();
  }

  /// 从存储中读取最新配置并更新到内存，使代理设置能够即时对所有请求生效。
  Future<void> applySettings() async {
    final storage = StorageService.instance;

    isProxyEnabled = await _readOrDefault(
      'proxyEnabled',
      false,
      storage.loadProxyEnabled,
    );
    proxyHost = await _readOrDefault('proxyHost', '', storage.loadProxyHost);
    proxyPort = await _readOrDefault('proxyPort', 7890, storage.loadProxyPort);
    proxyUsername = await _readOrDefault(
      'proxyUsername',
      '',
      storage.loadProxyUsername,
    );
    proxyPassword = await _readOrDefault(
      'proxyPassword',
      '',
      storage.loadProxyPassword,
    );
    bypassLan = await _readOrDefault(
      'proxyBypassLan',
      true,
      storage.loadProxyBypassLan,
    );
    bypassRules = await _readOrDefault(
      'proxyBypassRules',
      const <String>[],
      storage.loadProxyBypassRules,
    );

    // 配置变更后回到未探测状态，由调用方/请求层按直连慢启动后再探测。
    _reachability = ProxyReachability.unknown;
    _lastProbeAt = null;

    // 配置变更后必须主动探测一次：scheduleProbeIfNeeded 只在 unreachable 时
    // 才探测，unknown 直接返回。没有这次探测，用户在设置页保存代理后
    // 所有请求会一直走直连，代理要重启 App 才生效。
    unawaited(probeProxy());
  }

  /// 单项配置读取失败时记录日志并退回默认值，不让整份配置停留在半加载状态。
  Future<T> _readOrDefault<T>(
    String name,
    T fallback,
    Future<T> Function() read,
  ) async {
    try {
      return await read();
    } catch (error) {
      LogFileService.instance.append('代理配置读取失败 key=$name err=$error');
      return fallback;
    }
  }
}

class AppHttpOverrides extends HttpOverrides {
  AppHttpOverrides();

  /// 计算某个请求应当使用的代理指令（PAC 风格字符串）。
  ///
  /// 抽成独立方法而非直接写在 findProxy 闭包里：dart:io 的 HttpClient.findProxy
  /// 只可写不可读，测试无法把闭包取回来断言，只能通过这个入口验证。
  static String resolveProxyDirective(
    Uri uri, {
    ProxyService? service,
  }) {
    final target = service ?? ProxyService.instance;

    // 1. 未开启代理 / 配置为空 / 代理未知或不可达：一律直连。
    //    unknown 期按直连慢启动，避免首个请求先撞代理白等一个超时。
    if (target.shouldBypassProxy) {
      target.scheduleProbeIfNeeded();
      return 'DIRECT';
    }

    // 2. 若开启了绕过机制
    if (target.bypassLan) {
      final hostLower = uri.host.toLowerCase();

      // 默认局域网及本地回环直连
      if (hostLower == 'localhost' ||
          hostLower == '127.0.0.1' ||
          hostLower.startsWith('192.168.') ||
          hostLower.startsWith('10.') ||
          _isPrivate172(hostLower)) {
        return 'DIRECT';
      }

      // 自定义规则白名单直连
      for (final rule in target.bypassRules) {
        if (_matchesRule(uri.host, rule)) {
          return 'DIRECT';
        }
      }
    }

    return 'PROXY ${target.proxyHost}:${target.proxyPort}';
  }

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);

    client.findProxy = (uri) => resolveProxyDirective(uri);

    client.authenticateProxy = (h, p, s, r) {
      final service = ProxyService.instance;
      if (service.isProxyEnabled &&
          service.proxyUsername.isNotEmpty &&
          service.proxyPassword.isNotEmpty) {
        client.addProxyCredentials(
          h,
          p,
          r ?? '',
          HttpClientBasicCredentials(service.proxyUsername, service.proxyPassword),
        );
        return Future.value(true);
      }
      return Future.value(false);
    };

    return client;
  }

  static bool _isPrivate172(String hostLower) {
    if (!hostLower.startsWith('172.')) return false;
    final rest = hostLower.substring(4);
    final dot = rest.indexOf('.');
    if (dot <= 0) return false;
    final second = int.tryParse(rest.substring(0, dot));
    return second != null && second >= 16 && second <= 31;
  }

  /// 匹配规则助手：支持精确匹配和通配符模糊匹配
  static bool _matchesRule(String host, String rule) {
    final cleanRule = rule.trim().toLowerCase();
    final cleanHost = host.toLowerCase();

    if (cleanRule.isEmpty) return false;

    // 通配符模糊匹配，如将 *.local 转换为正则 ^.*\.local$
    if (cleanRule.contains('*')) {
      final cleanPattern = cleanRule.replaceAll('.', '\\.').replaceAll('*', '.*');
      final pattern = '^$cleanPattern\$';
      try {
        final regex = RegExp(pattern);
        return regex.hasMatch(cleanHost);
      } catch (_) {
        // 正则报错时，退化为简单的后缀判定
        return cleanHost.endsWith(cleanRule.replaceAll('*', ''));
      }
    }

    return cleanHost == cleanRule;
  }
}
