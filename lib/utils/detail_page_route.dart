import 'package:flutter/material.dart';

/// 详情页专用的路由：非 iOS 平台用轻量淡入，iOS 保留系统级侧滑返回。
///
/// 背景：默认的 [MaterialPageRoute] 在 Android / 鸿蒙上走 Zoom 转场，
/// 详情页首帧只有骨架屏（深色背景 + 灰条），缩放叠加时会看到明显的
/// 一帧亮/暗交替，观感就是「进页面闪一下」。改成 140ms 的淡入后，
/// 转场只是透明度变化，不会出现整屏颜色跳变。
///
/// iOS 必须沿用父类实现：Cupertino 的整页转场是系统侧滑返回手势的来源，
/// 自己重写会把左边缘右滑返回弄坏。
class DetailPageRoute<T> extends MaterialPageRoute<T> {
  DetailPageRoute({required super.builder, super.settings});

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
    // 先铺一层页面底色再淡入内容：MaterialPageRoute 是不透明路由，直接给整页
    // 做 FadeTransition 时，透明度小于 1 的那几帧会露出 Overlay 底色（黑/白），
    // 反而更像闪屏。底色常驻、只淡内容，观感才是「内容渐显」。
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ),
        child: child,
      ),
    );
  }
}
