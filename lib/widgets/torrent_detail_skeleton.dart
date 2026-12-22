import 'package:flutter/material.dart';

import '../services/theme/app_tokens.dart';
import '../utils/motion.dart';
import '../utils/screen_utils.dart';

/// 种子详情页全屏骨架屏。
///
/// 版式对齐 3.0 详情页真实内容：小屏是「摘要卡 + 撑满剩余高度的简介卡」，
/// 大屏是「左侧海报/操作栏 + 右侧摘要与简介卡」。整个内容区从页头下方一直
/// 铺到页面底部，并叠一层从左上方扫过的微光动画，避免加载时只有顶部两张
/// 小卡片、下面大片空背景。
class TorrentDetailSkeleton extends StatefulWidget {
  const TorrentDetailSkeleton({super.key});

  @override
  State<TorrentDetailSkeleton> createState() => _TorrentDetailSkeletonState();
}

class _TorrentDetailSkeletonState extends State<TorrentDetailSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 1600),
      vsync: this,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppMotion.reduceMotion(context)) {
      if (_controller.isAnimating) _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wide = ScreenUtils.isLargeScreen(context);
    final gap = wide ? AppSpacing.lg : AppSpacing.sm;

    Widget content = SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: wide ? AppSpacing.xl : AppSpacing.md,
          vertical: gap,
        ),
        child: wide
            ? _buildWideLayout(scheme, gap)
            : _buildNarrowLayout(scheme, gap),
      ),
    );

    if (!AppMotion.reduceMotion(context)) {
      content = _buildShimmer(scheme, content);
    }

    return Semantics(
      label: '正在加载种子详情',
      container: true,
      child: RepaintBoundary(child: content),
    );
  }

  Widget _buildNarrowLayout(ColorScheme scheme, double gap) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: gap,
      children: [
        _summaryCard(scheme),
        Expanded(child: _descriptionCard(scheme, wide: false)),
      ],
    );
  }

  Widget _buildWideLayout(ColorScheme scheme, double gap) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: 212, child: _sidebarCard(scheme)),
        SizedBox(width: gap),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _summaryBones(scheme, wide: true),
              SizedBox(height: gap),
              Expanded(child: _descriptionCard(scheme, wide: true)),
            ],
          ),
        ),
      ],
    );
  }

  /// 主题占位色 + 自左上方扫过的微光；减少动态效果时退化为静态骨架。
  Widget _buildShimmer(ColorScheme scheme, Widget child) {
    final dark = scheme.brightness == Brightness.dark;
    final glint = dark
        ? const Color(0xFFE4E8FF).withValues(alpha: 0.12)
        : const Color(0xFFFFD338).withValues(alpha: 0.28);
    final clear = glint.withValues(alpha: 0);
    return AnimatedBuilder(
      animation: _controller,
      child: child,
      builder: (context, child) {
        final head = -1.8 + _controller.value * 3.6;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment(head - 0.55, -0.5),
            end: Alignment(head + 0.55, 0.5),
            colors: [clear, glint, clear],
          ).createShader(Offset.zero & bounds.size),
          child: child,
        );
      },
    );
  }

  Widget _bone(
    ColorScheme scheme, {
    double? width,
    double? height,
    double radius = AppRadius.sm,
  }) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: AppPlaceholderColors.bone(scheme),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }

  Widget _line(
    ColorScheme scheme,
    double widthFactor, {
    double height = 10,
    double radius = AppRadius.sm,
  }) {
    return FractionallySizedBox(
      widthFactor: widthFactor,
      alignment: Alignment.centerLeft,
      child: _bone(scheme, height: height, radius: radius),
    );
  }

  Widget _statBone(ColorScheme scheme) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _bone(scheme, width: 14, height: 14, radius: 7),
        const SizedBox(width: 4),
        _bone(scheme, width: 30, height: 10),
      ],
    );
  }

  Widget _summaryCard(ColorScheme scheme) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          spacing: 10,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _bone(scheme, width: 64, height: 92, radius: AppRadius.sm),
                const SizedBox(width: 12),
                Expanded(child: _summaryBones(scheme, wide: false)),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: _bone(scheme, height: 40, radius: AppRadius.pill),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _bone(scheme, height: 40, radius: AppRadius.pill),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryBones(ColorScheme scheme, {required bool wide}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _line(scheme, 0.86, height: wide ? 24 : 17, radius: 6),
        const SizedBox(height: 8),
        _line(scheme, 0.64, height: 12),
        const SizedBox(height: 10),
        Row(
          children: [
            _bone(scheme, width: 42, height: 20, radius: 8),
            const SizedBox(width: 6),
            _bone(scheme, width: 34, height: 20, radius: 8),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: wide ? 24 : 10,
          runSpacing: 8,
          children: [_statBone(scheme), _statBone(scheme), _statBone(scheme)],
        ),
      ],
    );
  }

  Widget _sidebarCard(ColorScheme scheme) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 0.7,
              child: _bone(scheme, radius: AppRadius.md),
            ),
            const SizedBox(height: 12),
            _bone(scheme, height: 40, radius: AppRadius.pill),
            const SizedBox(height: 8),
            _bone(scheme, height: 40, radius: AppRadius.pill),
            const SizedBox(height: 16),
            _line(scheme, 0.78, height: 10),
            const SizedBox(height: 8),
            _line(scheme, 0.60, height: 10),
            const SizedBox(height: 12),
            Expanded(child: _bone(scheme, radius: AppRadius.md)),
          ],
        ),
      ),
    );
  }

  Widget _descriptionCard(ColorScheme scheme, {required bool wide}) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: _line(scheme, 0.35, height: wide ? 18 : 15, radius: 6),
                ),
                const SizedBox(width: 12),
                _bone(scheme, width: 56, height: 24, radius: AppRadius.pill),
              ],
            ),
            const SizedBox(height: 12),
            _line(scheme, 0.95, height: 10),
            const SizedBox(height: 8),
            _line(scheme, 0.88, height: 10),
            const SizedBox(height: 8),
            _line(scheme, 0.72, height: 10),
            const SizedBox(height: 12),
            Expanded(
              child: _bone(
                scheme,
                width: double.infinity,
                height: double.infinity,
                radius: AppRadius.md,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
