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
    this.iconColor,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool active;
  final IconData? trailingIcon;
  final String? tooltip;

  /// 可选的前置图标颜色；不传时跟随胶囊前景色。
  final Color? iconColor;

  static const double height = 44;
  static const double iconSize = 16;
  static const double trailingIconSize = 14;
  static const double horizontalPadding = 10;
  static const double contentGap = 4;
  static const double trailingGap = 2;
  static const double fontSize = 14;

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
    final foreground = foregroundColor(context, active);
    final pill = LayoutBuilder(
      builder: (context, constraints) {
        final labelText = Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          softWrap: false,
          style: TextStyle(
            color: foreground,
            fontSize: fontSize,
            fontWeight: FontWeight.w700,
          ),
        );
        return SizedBox(
          height: height,
          child: Material(
            color: backgroundColor(context, active),
            shape: StadiumBorder(side: borderSide(context, active)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: horizontalPadding,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: iconSize, color: iconColor ?? foreground),
                    const SizedBox(width: contentGap),
                    if (constraints.hasBoundedWidth)
                      Flexible(child: labelText)
                    else
                      labelText,
                    if (trailingIcon != null) ...[
                      const SizedBox(width: trailingGap),
                      Icon(
                        trailingIcon,
                        size: trailingIconSize,
                        color: foreground,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
    if (tooltip == null) return pill;
    return Tooltip(message: tooltip!, child: pill);
  }
}
