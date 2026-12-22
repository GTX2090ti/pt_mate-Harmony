/*
 * [移植适配-OHOS] 应用图标切换（老图标 / 新图标）
 *
 * 鸿蒙侧能力：
 *   - app.json5 的 app.alternateIcons 声明备用图标（name + icon）
 *   - bundleManager.getAlternateIcons() / setAlternateIcon(name)（API 26+）
 *     setAlternateIcon('') 表示取消备用图标，回到 app.icon 默认图标。
 *
 * 本应用默认图标 app_icon 为 3.0 信鸽新图标；
 * alternateIcons 只登记 legacy（2.x 蓝底 PT 老图标）。
 * 因此：
 *   - 选「新图标」→ setAlternateIcon('')
 *   - 选「老图标」→ setAlternateIcon('legacy')
 *
 * channel: pt_mate/app_icon （StandardMethodCodec）
 *   getState() → Map { current: String }
 *     current 为空串表示当前使用默认新图标；否则为启用的备用图标 name。
 *   setIcon({ alternateName: String }) → null
 *     alternateName 为空串表示切回默认新图标。
 */

import { bundleManager } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import deviceInfo from '@ohos.deviceInfo';
import { Any, MethodCall, MethodChannel, MethodResult } from '@ohos/flutter_ohos';
import { FlutterPlugin, FlutterPluginBinding } from '@ohos/flutter_ohos';
import Log from '@ohos/flutter_ohos/src/main/ets/util/Log';

const TAG = 'AppIconOhos';
const CHANNEL_NAME = 'pt_mate/app_icon';
const LEGACY_ICON_NAME = 'legacy';
// alternateIcons / getAlternateIcons / setAlternateIcon 均自 API 26 起提供
const MIN_API_VERSION = 26;

// bundleManager 备用图标相关错误码
const ERR_INVALID_NAME = 17700308;
const ERR_NO_ALTERNATE_ENABLED = 17700309;
const ERR_SET_FAILED = 17700310;

export default class AppIconOhos implements FlutterPlugin {
  private channel: MethodChannel | null = null;

  getUniqueClassName(): string {
    return 'AppIconOhos';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.channel = new MethodChannel(binding.getBinaryMessenger(), CHANNEL_NAME);
    this.channel.setMethodCallHandler({
      onMethodCall: (call: MethodCall, result: MethodResult): void => {
        if (call.method === 'getState') {
          this.getState(result);
          return;
        }
        if (call.method === 'setIcon') {
          this.setIcon(call, result);
          return;
        }
        Log.w(TAG, `unhandled method ${call.method}`);
        result.notImplemented();
      },
    });
    Log.i(TAG, 'app icon ohos implementation attached');
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    if (this.channel != null) {
      this.channel.setMethodCallHandler(null);
      this.channel = null;
    }
  }

  // ------------------------------------------------------------ getState

  private async getState(result: MethodResult): Promise<void> {
    if (!this.supported()) {
      result.error(
        'UNSUPPORTED',
        `当前系统版本（API ${deviceInfo.sdkApiVersion}）不支持切换应用图标，需要 API ${MIN_API_VERSION} 及以上`,
        null,
      );
      return;
    }
    try {
      const icons = await bundleManager.getAlternateIcons();
      let current = '';
      const available: Array<string> = [];
      for (const icon of icons) {
        available.push(icon.iconName);
        if (icon.enabled) {
          current = icon.iconName;
        }
      }
      Log.i(TAG, `alternate icons current="${current}" available=[${available.join(',')}]`);
      const state: Record<string, Object> = {
        'current': current,
      };
      result.success(state);
    } catch (e) {
      this.fail(result, e);
    }
  }

  // ------------------------------------------------------------ setIcon

  private async setIcon(call: MethodCall, result: MethodResult): Promise<void> {
    if (!this.supported()) {
      result.error(
        'UNSUPPORTED',
        `当前系统版本（API ${deviceInfo.sdkApiVersion}）不支持切换应用图标，需要 API ${MIN_API_VERSION} 及以上`,
        null,
      );
      return;
    }
    const raw: Any = call.argument('alternateName');
    const alternateName: string = raw === null || raw === undefined ? '' : String(raw);
    if (alternateName !== '' && alternateName !== LEGACY_ICON_NAME) {
      result.error('INVALID_NAME', `未知的图标名称：${alternateName}`, null);
      return;
    }
    try {
      await bundleManager.setAlternateIcon(alternateName);
      Log.i(TAG, `setAlternateIcon("${alternateName}") succeeded`);
      result.success(null);
    } catch (e) {
      const err = e as BusinessError;
      // 当前本就处于默认图标时，cancel（空串）可能返回 17700309「No alternate icon is enabled」，
      // 语义上已经达到「使用默认新图标」的目标，按成功处理。
      if (alternateName === '' && err.code === ERR_NO_ALTERNATE_ENABLED) {
        Log.i(TAG, 'no alternate icon enabled, already using default icon');
        result.success(null);
        return;
      }
      this.fail(result, e);
    }
  }

  // ------------------------------------------------------------ helpers

  private supported(): boolean {
    return deviceInfo.sdkApiVersion >= MIN_API_VERSION;
  }

  private fail(result: MethodResult, e: Object): void {
    const err = e as BusinessError;
    const code = err.code;
    const msg = this.errMsg(e);
    Log.e(TAG, `app icon operation failed: code=${code} msg=${msg}`);
    if (code === ERR_INVALID_NAME) {
      result.error(
        'INVALID_NAME',
        '系统未识别该图标配置，无法切换（请确认应用已声明 legacy 备用图标）',
        code,
      );
      return;
    }
    if (code === ERR_NO_ALTERNATE_ENABLED) {
      result.error('NO_ALTERNATE', '当前系统未启用备用图标能力', code);
      return;
    }
    if (code === ERR_SET_FAILED) {
      result.error('SET_FAILED', '系统设置图标失败，请稍后重试', code);
      return;
    }
    result.error('SET_FAILED', `切换图标失败：${msg}`, null);
  }

  private errMsg(e: Object): string {
    return e instanceof Error ? (e.message ?? 'unknown error') : String(e);
  }
}
