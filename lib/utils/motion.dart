import 'package:flutter/material.dart';

/// 全站动效参数集中管理：时长、曲线、位移与缩放幅度。
///
/// 页面只引用这里的常量，避免同类转场在不同页面各写一套数值。
/// 系统开启「减少动态效果」时，[reduceMotion] 为 true：调用方应跳过
/// 位移/缩放等非必要动画，或通过 [scaledDuration] 把时长收缩为零。
abstract final class AppMotion {
  // ── 详情页路由 ────────────────────────────────────────────────
  // 进场略慢、出场略快：进入时不拖沓，返回时干净利落。
  static const Duration detailEnterDuration = Duration(milliseconds: 220);
  static const Duration detailExitDuration = Duration(milliseconds: 180);
  static const Curve detailEnterCurve = Curves.easeOutCubic;
  static const Curve detailExitCurve = Curves.easeInCubic;

  /// 进场时内容从下方 10dp 处上移到位（出场反向）。
  static const double detailSlideOffset = 10;

  /// 进场缩放的起始比例（顶部对齐，只让边缘露出页面底色）。
  static const double detailScaleFrom = 0.985;

  // ── 「操作」气泡菜单 ──────────────────────────────────────────
  // 渐显 + 以靠近 FAB 的右侧为原点放大。
  static const Duration bubbleEnterDuration = Duration(milliseconds: 160);
  static const Duration bubbleExitDuration = Duration(milliseconds: 130);
  static const Curve bubbleEnterCurve = Curves.easeOutCubic;
  static const Curve bubbleExitCurve = Curves.easeInCubic;
  static const double bubbleScaleFrom = 0.86;

  /// 缩放原点取气泡列的右下角，也就是贴着 FAB 的那个角。
  static const Alignment bubbleScaleOrigin = Alignment.bottomRight;

  // ── 骨架屏 ↔ 内容 ↔ 错误/重试 ────────────────────────────────
  static const Duration crossfadeDuration = Duration(milliseconds: 200);
  static const Curve crossfadeInCurve = Curves.easeOut;
  static const Curve crossfadeOutCurve = Curves.easeIn;

  // ── 列表项按压反馈 ────────────────────────────────────────────
  static const Duration pressDuration = Duration(milliseconds: 100);
  static const double pressScale = 0.985;

  /// 系统是否要求减少动态效果。
  static bool reduceMotion(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// 按系统设置收缩时长：减少动态效果时返回 [Duration.zero]。
  static Duration scaledDuration(BuildContext context, Duration duration) =>
      reduceMotion(context) ? Duration.zero : duration;
}
