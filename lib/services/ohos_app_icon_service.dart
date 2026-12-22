import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 应用图标选项：默认使用 3.0 信鸽新图标，老图标为 2.x 蓝底 PT 图标。
///
/// [alternateName] 对应 ohos/AppScope/app.json5 中 `alternateIcons` 的 `name`：
/// 空串表示取消备用图标、回到默认 `app.icon`（新图标）。
enum AppIconChoice {
  pigeon(
    id: 'pigeon',
    label: '新图标',
    subtitle: '3.0 信鸽',
    alternateName: '',
    previewAsset: 'assets/logo/app_icon_pigeon.png',
  ),
  legacy(
    id: 'legacy',
    label: '老图标',
    subtitle: '2.x 蓝底 PT',
    alternateName: 'legacy',
    previewAsset: 'assets/logo/app_icon_legacy.png',
  );

  const AppIconChoice({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.alternateName,
    required this.previewAsset,
  });

  final String id;
  final String label;
  final String subtitle;
  final String alternateName;
  final String previewAsset;

  static AppIconChoice fromId(String? id) {
    for (final choice in values) {
      if (choice.id == id) return choice;
    }
    return AppIconChoice.pigeon;
  }

  static AppIconChoice fromAlternateName(String? alternateName) =>
      alternateName == AppIconChoice.legacy.alternateName
          ? AppIconChoice.legacy
          : AppIconChoice.pigeon;
}

class OhosAppIconException implements Exception {
  const OhosAppIconException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 鸿蒙应用图标切换桥接（channel: pt_mate/app_icon）。
///
/// 原生侧实现见 ohos/entry/src/main/ets/plugins/AppIconOhos.ets：
/// 通过 bundleManager.getAlternateIcons / setAlternateIcon（API 26+）切换
/// app.json5 中声明的 alternateIcons。切换状态由系统持久化；
/// 这里额外在 StorageService 记录一份选中项，供原生状态读取失败时兜底展示。
class OhosAppIconService {
  OhosAppIconService._();

  static final OhosAppIconService instance = OhosAppIconService._();

  static const String channelName = 'pt_mate/app_icon';
  static const MethodChannel channel = MethodChannel(channelName);

  @visibleForTesting
  static bool? debugPlatformSupportedOverride;

  /// 仅 HarmonyOS 工程提供原生图标切换能力；其它平台/测试中默认隐藏入口。
  /// 测试可通过 [debugPlatformSupportedOverride] 强制开启。
  static bool get isSupportedPlatform {
    final override = debugPlatformSupportedOverride;
    if (override != null) return override;
    if (kIsWeb) return false;
    // 鸿蒙 fork 的 defaultTargetPlatform 为 TargetPlatform.ohos（name == 'ohos'）。
    return defaultTargetPlatform.name == 'ohos';
  }

  Future<AppIconChoice> getCurrent() async {
    Map<String, dynamic>? state;
    try {
      state = await channel.invokeMapMethod<String, dynamic>('getState');
    } catch (e) {
      throw OhosAppIconException(describeError(e));
    }
    final current = state?['current'];
    return AppIconChoice.fromAlternateName(current is String ? current : '');
  }

  Future<void> setIcon(AppIconChoice choice) async {
    try {
      await channel.invokeMethod<void>('setIcon', <String, Object>{
        'alternateName': choice.alternateName,
      });
    } catch (e) {
      throw OhosAppIconException(describeError(e));
    }
  }

  static String describeError(Object error) {
    if (error is OhosAppIconException) return error.message;
    if (error is MissingPluginException) return '当前设备不支持切换应用图标';
    if (error is PlatformException) {
      final message = error.message?.trim();
      if (message != null && message.isNotEmpty) return message;
      switch (error.code) {
        case 'UNSUPPORTED':
          return '当前系统不支持切换应用图标';
        case 'INVALID_NAME':
          return '系统未识别该图标配置，无法切换';
        case 'SET_FAILED':
          return '系统设置图标失败，请稍后重试';
        default:
          return '切换图标失败（${error.code}）';
      }
    }
    return '切换图标失败：$error';
  }
}
