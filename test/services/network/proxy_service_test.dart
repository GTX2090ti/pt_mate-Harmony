import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/services/network/proxy_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 记录每次 TCP 探测并返回预设结果，避免测试真的去连网络。
class _FakeProbe {
  int calls = 0;
  Duration? lastTimeout;
  bool reachable = true;
  final hosts = <String>[];

  Future<bool> call(String host, int port, Duration timeout) async {
    calls++;
    hosts.add('$host:$port');
    lastTimeout = timeout;
    return reachable;
  }
}

/// 走一遍真实的判定入口：与 findProxy 闭包内调用的是同一个函数。
String directiveFor(String url) =>
    AppHttpOverrides.resolveProxyDirective(Uri.parse(url));

/// 等待 applySettings 发起的异步探测落地。
///
/// applySettings 末尾的 `unawaited(probeProxy())` 是异步的：await applySettings()
/// 返回时探测未必跑完，所以断言状态前必须等它落地。
Future<void> _waitForProbe(_FakeProbe probe) async {
  for (var i = 0; i < 50; i++) {
    if (probe.calls > 0) {
      // 再等一个微任务，让状态赋值完成。
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      return;
    }
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProxyService service;
  late _FakeProbe probe;
  late Future<bool> Function(String, int, Duration) originalConnector;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    service = ProxyService.instance;
    originalConnector = service.probeConnector;
    probe = _FakeProbe();
    service.probeConnector = probe.call;

    // 归零到「刚启动、还没探测」的干净状态。
    service
      ..isProxyEnabled = true
      ..proxyHost = '192.168.2.210'
      ..proxyPort = 7891
      ..proxyUsername = ''
      ..proxyPassword = ''
      ..bypassLan = true
      ..bypassRules = [];
    service.resetReachabilityForTesting();
  });

  tearDown(() {
    service.probeConnector = originalConnector;
    service.resetReachabilityForTesting();
  });

  group('未知可达性期不撞代理', () {
    test('初始状态是 unknown，且按直连处理', () {
      // 配置刚加载完但还没探测过，必须不能声称「可达」，否则首个请求会先去
      // 撞一次局域网代理，在数据流量下白等一整个 connectTimeout。
      expect(service.reachability, ProxyReachability.unknown);
      expect(service.proxyReachable, isFalse);
      expect(service.shouldBypassProxy, isTrue);
    });

    test('unknown 期返回 DIRECT', () {
      expect(directiveFor('https://example.com/api'), 'DIRECT');
    });

    test('探测成功后才开始走代理', () async {
      probe.reachable = true;
      await service.probeProxy();

      expect(service.reachability, ProxyReachability.reachable);
      expect(service.shouldBypassProxy, isFalse);
      expect(directiveFor('https://example.com/api'), 'PROXY 192.168.2.210:7891');
    });

    test('探测失败后保持直连', () async {
      probe.reachable = false;
      await service.probeProxy();

      expect(service.reachability, ProxyReachability.unreachable);
      expect(directiveFor('https://example.com/api'), 'DIRECT');
    });
  });

  group('探测与冷却', () {
    test('探测使用 3 秒超时', () async {
      await service.probeProxy();
      expect(probe.lastTimeout, ProxyService.probeTimeout);
      expect(ProxyService.probeTimeout, const Duration(seconds: 3));
    });

    test('并发探测复用同一次连接', () async {
      final completer = Completer<bool>();
      service.probeConnector = (host, port, timeout) {
        probe.calls++;
        return completer.future;
      };

      final first = service.probeProxy();
      final second = service.probeProxy();
      completer.complete(true);
      await Future.wait([first, second]);

      expect(probe.calls, 1);
    });

    test('未启用代理时不发起探测，直接视为可用', () async {
      service.isProxyEnabled = false;
      await service.probeProxy();

      expect(probe.calls, 0);
      expect(service.reachability, ProxyReachability.reachable);
      expect(service.shouldBypassProxy, isTrue);
    });

    test('失败后冷却期内不重探', () async {
      probe.reachable = false;
      await service.probeProxy();
      expect(probe.calls, 1);

      service.scheduleProbeIfNeeded();
      await Future<void>.delayed(Duration.zero);
      expect(probe.calls, 1);
    });

    test('冷却时间是 10 秒（旧实现是 30 秒）', () {
      expect(
        ProxyService.unreachableProbeCooldown,
        const Duration(seconds: 10),
      );
    });

    test('可达状态不触发重探（成功路径无冷却）', () async {
      probe.reachable = true;
      await service.probeProxy();
      expect(probe.calls, 1);

      for (var i = 0; i < 5; i++) {
        service.scheduleProbeIfNeeded();
      }
      await Future<void>.delayed(Duration.zero);
      expect(probe.calls, 1);
    });

    test('探测期间配置被改写时结果作废', () async {
      final completer = Completer<bool>();
      service.probeConnector = (host, port, timeout) => completer.future;

      final pending = service.probeProxy();
      // 探测还没回来，用户已经把代理改到了另一个地址。
      service.proxyHost = '10.0.0.2';
      completer.complete(false);
      await pending;

      // 旧地址的失败结果不应污染新配置的状态。
      expect(service.reachability, ProxyReachability.unknown);
    });
  });

  group('绕过规则', () {
    setUp(() async {
      probe.reachable = true;
      await service.probeProxy();
      expect(service.reachability, ProxyReachability.reachable);
    });

    test('局域网与回环地址始终直连', () {
      for (final host in [
        'localhost',
        '127.0.0.1',
        '192.168.2.10',
        '10.1.2.3',
        '172.16.0.5',
        '172.31.255.254',
      ]) {
        expect(
          directiveFor('http://$host/'),
          'DIRECT',
          reason: '$host 应直连',
        );
      }
    });

    test('172 私有段边界之外仍走代理', () {
      // 172.15.x 和 172.32.x 不属于 172.16/12 私有段。
      expect(directiveFor('http://172.15.0.1/'), 'PROXY 192.168.2.210:7891');
      expect(directiveFor('http://172.32.0.1/'), 'PROXY 192.168.2.210:7891');
    });

    test('自定义白名单规则生效', () {
      service.bypassRules = ['*.local', 'intranet.example.com'];

      expect(directiveFor('http://nas.local/'), 'DIRECT');
      expect(directiveFor('http://intranet.example.com/'), 'DIRECT');
      expect(
        directiveFor('http://public.example.com/'),
        'PROXY 192.168.2.210:7891',
      );
    });
  });

  group('配置加载', () {
    test('applySettings 会重新探测，不保留旧状态', () async {
      probe.reachable = true;
      await service.probeProxy();
      expect(service.reachability, ProxyReachability.reachable);

      // mock 过的存储是空的：默认值为「未启用/空 host/7890」。
      // applySettings 末尾会主动探测；未启用代理时探测直接判定为可达。
      await service.applySettings();
      await _waitForProbe(probe);

      expect(service.reachability, ProxyReachability.reachable);
      expect(service.isProxyEnabled, isFalse);
      expect(service.proxyHost, isEmpty);
      expect(service.proxyPort, 7890);
      // 未启用代理：无论可达性如何都走直连。
      expect(service.shouldBypassProxy, isTrue);
    });

    test('applySettings 后探测结果按新配置刷新', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'network.proxyEnabled': true,
        'network.proxyHost': '10.0.0.9',
        'network.proxyPort': 8080,
      });
      // 探测失败：applySettings 后应落到 unreachable 并保持直连。
      probe.reachable = false;

      await service.applySettings();
      await _waitForProbe(probe);

      expect(service.reachability, ProxyReachability.unreachable);
      expect(directiveFor('https://example.com/api'), 'DIRECT');
    });

    test('保存代理配置后能从不启用切到代理', () async {
      // 设置页保存路径只调 applySettings()。它必须自己触发探测，
      // 否则状态停在 unknown，所有请求走直连，代理要重启 App 才生效。
      SharedPreferences.setMockInitialValues(<String, Object>{
        'network.proxyEnabled': true,
        'network.proxyHost': '10.0.0.9',
        'network.proxyPort': 8080,
      });
      probe.reachable = true;

      await service.applySettings();
      await _waitForProbe(probe);

      expect(probe.calls, greaterThanOrEqualTo(1));
      expect(service.reachability, ProxyReachability.reachable);
      expect(service.shouldBypassProxy, isFalse);
      expect(directiveFor('https://example.com/api'), 'PROXY 10.0.0.9:8080');
    });

    test('密码读取失败不影响其余配置加载', () async {
      // 代理密码走安全存储；安全存储不可用时该项必须降级为默认值，
      // 但 host/port 等其余配置仍要正常生效，不能整体半加载。
      SharedPreferences.setMockInitialValues(<String, Object>{
        'network.proxyEnabled': true,
        'network.proxyHost': '10.0.0.9',
        'network.proxyPort': 8080,
      });

      await service.applySettings();

      // 密码读不到时退回空串（不抛异常）。
      expect(service.proxyPassword, isEmpty);
      // 其余配置照常生效。
      expect(service.isProxyEnabled, isTrue);
      expect(service.proxyHost, '10.0.0.9');
      expect(service.proxyPort, 8080);
    });
  });
}
