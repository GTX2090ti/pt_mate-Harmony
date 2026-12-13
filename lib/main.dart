import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import 'app.dart';
import 'services/storage/storage_service.dart';
import 'services/logging/log_file_service.dart';
import 'services/logging/app_log.dart';
import 'services/network/network_timeout_settings.dart';
import 'services/network/proxy_service.dart';

void main() async {
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();

      // [移植适配-OHOS] 启动阶段单步超时护栏。
      // 鸿蒙侧部分平台通道（如 flutter_secure_storage）没有原生实现时，
      // 调用会永久挂起且不抛异常。这里给每一步加超时，保证 runApp 一定能执行。
      Future<void> guardedStartupStep(
        String name,
        Future<void> Function() body,
      ) async {
        try {
          await body().timeout(const Duration(milliseconds: 1200));
        } catch (error) {
          LogFileService.instance.append(
            'startup step "$name" failed: $error',
          );
        }
      }

      String? secureStorageFailureCode;
      await guardedStartupStep('initializeSecureStorage', () async {
        try {
          await StorageService.instance.initializeSecureStorage();
        } on SecureStorageUnavailableException catch (error) {
          secureStorageFailureCode = error.code;
        } catch (error) {
          secureStorageFailureCode = error.runtimeType.toString();
        }
      });

      // 网络超时设置只存在内存里，必须在这里载入一次：否则冷启动后静默回默认
      // 10s/15s，用户在设置页改的值重启即丢。必须在 runApp 之前，保证之后
      // 创建的所有 Dio（update_service、各站点 adapter）拿到的是用户值。
      await guardedStartupStep('loadNetworkTimeoutSettings', () async {
        await NetworkTimeoutSettings.instance.load();
      });

      // [移植适配-OHOS] 首帧优先：先 runApp，其余初始化放后台，避免白屏。
      runApp(const MTeamApp());

      unawaited(guardedStartupStep('loadLogToFileEnabled', () async {
        final enabled = await StorageService.instance.loadLogToFileEnabled();
        await LogFileService.instance.init(enabled: enabled);
        // 放在日志初始化之后再记，才能落进当天日志文件（而不是只在内存）。
        AppLog.event('App 启动');
        if (secureStorageFailureCode != null) {
          LogFileService.instance.append(
            'Secure storage '
            'profile=${StorageService.instance.secureStorageProfile?.name ?? 'unknown'}, '
            'state=${StorageService.instance.secureStorageState.name}, '
            'stage=${StorageService.instance.secureStorageFailureStage?.name ?? 'unknown'}, '
            'type=${StorageService.instance.secureStorageFailureType ?? 'unknown'}, '
            'code=$secureStorageFailureCode',
          );
        }
      }));

      unawaited(guardedStartupStep('loadVisibleTags', () async {
        await StorageService.instance.loadVisibleTags();
      }));

      // 代理密码依赖安全存储，预检失败时不得初始化代理。
      //
      // 这里刻意不走 guardedStartupStep：那个护栏只有 1200ms，而代理配置要串行
      // 读 7 项存储（密码还走安全存储，内部超时 5s），一慢就被整体放弃，留下
      // 「HttpOverrides 已装好、配置只加载一半」的脏状态。代理初始化在首帧之后
      // 异步进行，慢只是晚点生效，不该被打断；失败要有明确日志与降级。
      unawaited(() async {
        try {
          if (!StorageService.instance.canAccessSensitiveStorage) {
            LogFileService.instance.append(
              '代理初始化跳过：安全存储不可用 '
              '(state=${StorageService.instance.secureStorageState.name})，'
              '代理配置无法读取，网络按直连处理',
            );
            return;
          }
          await ProxyService.instance.init();
        } catch (error, stack) {
          LogFileService.instance.append(
            '代理初始化失败，网络按直连处理: $error\n$stack',
          );
        }
      }());
    },
    (error, stack) {
      if (!kIsWeb && kDebugMode) {
        LogFileService.instance.append('Uncaught error: $error\n$stack');
      } else if (!kIsWeb) {
        LogFileService.instance.append('Application error category=uncaught');
      }
    },
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) {
        // release 下也要写入本地日志文件：备份导出/网络等诊断信息都用 print，
        // 只写 debug 日志会导致发布包抓不到这些报错。
        LogFileService.instance.append(line);
        if (kDebugMode) {
          parent.print(zone, line);
        }
      },
    ),
  );
}
