import 'package:flutter/material.dart';

import 'motion.dart';

/// 详情页专用的路由：非 iOS 平台用「淡入 + 轻微上移/缩放」，iOS 保留系统级侧滑返回。
///
/// 背景：默认的 [MaterialPageRoute] 在 Android / 鸿蒙上走 Zoom 转场，
/// 详情页首帧只有骨架屏（深色背景 + 灰条），缩放叠加时会看到明显的
/// 一帧亮/暗交替，观感就是「进页面闪一下」。改成短促的淡入后，
/// 转场以透明度变化为主，不会出现整屏颜色跳变。
///
/// iOS 必须沿用父类实现：Cupertino 的整页转场是系统侧滑返回手势的来源，
/// 自己重写会把左边缘右滑返回弄坏。
class DetailPageRoute<T> extends MaterialPageRoute<T> {
  DetailPageRoute({required super.builder, super.settings});

  @override
  Duration get transitionDuration => AppMotion.detailEnterDuration;

  /// 返回比进入略快，避免退出时拖沓。
  @override
  Duration get reverseTransitionDuration => AppMotion.detailExitDuration;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (Theme.of(context).platform == TargetPlatform.iOS) {
      return super.buildTransitions(
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }

    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

    // 系统要求减少动态效果时，只保留页面底色直接呈现，跳过淡入/位移。
    if (AppMotion.reduceMotion(context)) {
      return ColoredBox(color: backgroundColor, child: child);
    }

    // 先铺一层页面底色再淡入内容：MaterialPageRoute 是不透明路由，直接给整页
    // 做 FadeTransition 时，透明度小于 1 的那几帧会露出 Overlay 底色（黑/白），
    // 反而更像闪屏。底色常驻、只淡内容，观感才是「内容渐显」。
    final progress = CurvedAnimation(
      parent: animation,
      curve: AppMotion.detailEnterCurve,
      reverseCurve: AppMotion.detailExitCurve,
    );
    // 只做很轻的上移 + 缩放：顶部对齐缩放，边缘只露出同色页面底色，
    // 不会像整屏缩放那样在转场中看到明显的边框闪烁。
    //
    // buildTransitions 每帧都会被框架重建（_ModalScope 用 ListenableBuilder
    // 监听 route.animation），所以直接读 progress.value 即可逐帧更新，
    // 不必再套一层 AnimatedBuilder。
    final t = progress.value;
    return ColoredBox(
      color: backgroundColor,
      child: FadeTransition(
        opacity: progress,
        child: Transform.translate(
          offset: Offset(0, AppMotion.detailSlideOffset * (1 - t)),
          child: Transform.scale(
            scale:
                AppMotion.detailScaleFrom + (1 - AppMotion.detailScaleFrom) * t,
            alignment: Alignment.topCenter,
            child: child,
          ),
        ),
      ),
    );
  }
}
