import 'package:flutter/material.dart';

import '../services/theme/app_tokens.dart';

/// 首页与聚合搜索筛选栏共用的信鸽胶囊按钮。
///
/// 统一高度、字号、内边距、图标尺寸和 StadiumBorder 圆角：
/// - 放进 Row 的 Expanded 等分时拿到紧约束，铺满分到的宽度并居中；
///   文字过长时单行省略，不会把按钮撑宽或换行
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
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool active;
  final IconData? trailingIcon;
  final String? tooltip;

  static const double height = 44;
  static const double iconSize = 14;
  static const double trailingIconSize = 12;
  static const double horizontalPadding = 6;
  static const double contentGap = 3;
  static const double trailingGap = 2;
  static const double fontSize = 12;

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

  @override
  Widget build(BuildContext context) {
    final pill = LayoutBuilder(
      builder: (context, constraints) => SizedBox(
        height: height,
        // 放进 Row 的 Expanded 时是紧约束（等分铺满），铺满并居中；
        // 其他场景按内容自适应，不会意外撑满父级。
        child: _buildMaterial(context, fill: constraints.hasTightWidth),
      ),
    );
    if (tooltip == null) return pill;
    return Tooltip(message: tooltip!, child: pill);
  }

  Widget _buildMaterial(BuildContext context, {required bool fill}) {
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
              if (fill) Flexible(child: labelText) else labelText,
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
