import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/theme/app_tokens.dart';

/// 首页与聚合搜索筛选栏共用的信鸽胶囊按钮。
///
/// 统一高度、字号、内边距、图标尺寸和 StadiumBorder 圆角：
/// - 基础态：容器底色 + outlineVariant 描边，文字与图标用正文色
/// - 选中态：信鸽金色底 + 藏蓝文字/图标 + 藏蓝淡描边
class PigeonFilterCapsule extends StatelessWidget {
  const PigeonFilterCapsule({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.active = false,
    this.trailingIcon,
    this.tooltip,
    this.width,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool active;
  final IconData? trailingIcon;
  final String? tooltip;

  /// 固定按钮宽度；不传时按内容自适应。
  final double? width;

  static const double height = 44;
  static const double iconSize = 14;
  static const double trailingIconSize = 12;
  static const double horizontalPadding = 6;
  static const double contentGap = 3;
  static const double trailingGap = 2;
  static const double fontSize = 12;

  /// 等宽筛选按钮的统一基准宽度，紧凑并可容纳「标签 (10)」。
  static const double preferredWidth = 94;

  static Color foregroundColor(BuildContext context, bool active) =>
      active ? PigeonPalette.ink : Theme.of(context).colorScheme.onSurface;

  static Color backgroundColor(BuildContext context, bool active) => active
      ? PigeonPalette.gold
      : Theme.of(context).colorScheme.surfaceContainerHighest;

  static BorderSide borderSide(BuildContext context, bool active) => BorderSide(
    color: active
        ? PigeonPalette.ink.withValues(alpha: 0.28)
        : Theme.of(context).colorScheme.outlineVariant,
  );

  /// 计算筛选栏三个按钮共用的等宽值：以「综合」胶囊规格为基准的统一宽度，
  /// 可容纳「标签 (10)」等最长文案；系统字号放大时同步放宽，避免挤压文字。
  static double resolveEqualWidth(BuildContext context) {
    final scaled = MediaQuery.textScalerOf(context).scale(fontSize);
    final width = preferredWidth * scaled / fontSize;
    return math.max(preferredWidth, width.ceilToDouble());
  }

  @override
  Widget build(BuildContext context) {
    final fixedWidth = width;
    if (fixedWidth != null) {
      return _wrapTooltip(
        SizedBox(
          height: height,
          width: fixedWidth,
          child: _buildMaterial(context, flexibleLabel: true, fill: true),
        ),
      );
    }
    final pill = LayoutBuilder(
      builder: (context, constraints) => SizedBox(
        height: height,
        child: _buildMaterial(
          context,
          flexibleLabel: constraints.hasBoundedWidth,
          fill: false,
        ),
      ),
    );
    return _wrapTooltip(pill);
  }

  Widget _wrapTooltip(Widget child) {
    if (tooltip == null) return child;
    return Tooltip(message: tooltip!, child: child);
  }

  Widget _buildMaterial(
    BuildContext context, {
    required bool flexibleLabel,
    required bool fill,
  }) {
    final foreground = foregroundColor(context, active);
    final labelText = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      softWrap: false,
      textAlign: fill ? TextAlign.center : TextAlign.start,
      style: TextStyle(
        color: foreground,
        fontSize: fontSize,
        fontWeight: FontWeight.w700,
        letterSpacing: 0,
      ),
    );
    return Material(
      color: backgroundColor(context, active),
      shape: StadiumBorder(side: borderSide(context, active)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: horizontalPadding),
          child: Row(
            mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: fill
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              Icon(icon, size: iconSize, color: foreground),
              const SizedBox(width: contentGap),
              if (flexibleLabel) Flexible(child: labelText) else labelText,
              if (trailingIcon != null) ...[
                const SizedBox(width: trailingGap),
                Icon(trailingIcon, size: trailingIconSize, color: foreground),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
