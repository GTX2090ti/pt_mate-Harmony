import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/app_models.dart';
import '../services/settings/display_settings_manager.dart';
import '../services/theme/app_tokens.dart';
import 'pigeon.dart';
import 'pigeon_dropdown.dart';

/// 标签过滤栏 Widget
///
/// 与「排序」/下载管理筛选栏一致的下拉菜单形态：
/// - 收起时显示「标签」或「标签 (N)」胶囊触发器，已选标签时金色高亮
/// - 展开后菜单内列出可见标签，保留每个标签自己的颜色标识
/// - 短按菜单项：在"未选择 ↔ 包含"之间切换，可同时选中多个标签
/// - 长按/右键菜单项：切换到"排除"状态，可同时排除多个标签
class TagFilterBar extends StatelessWidget {
  /// 包含的标签集合
  final Set<TagType> includedTags;

  /// 排除的标签集合
  final Set<TagType> excludedTags;

  /// 包含标签变化时的回调
  final ValueChanged<Set<TagType>> onIncludedChanged;

  /// 排除标签变化时的回调
  final ValueChanged<Set<TagType>> onExcludedChanged;

  /// 自定义padding,默认为 EdgeInsets.fromLTRB(12.0, 0, 12.0, 8.0)
  final EdgeInsetsGeometry? padding;

  /// 用于首页移动端的紧凑外观。
  final bool compact;

  const TagFilterBar({
    super.key,
    required this.includedTags,
    required this.excludedTags,
    required this.onIncludedChanged,
    required this.onExcludedChanged,
    this.padding,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final visibleTagNames = context.select<DisplaySettingsManager, Set<String>>(
      (settings) => settings.visibleTags,
    );
    final allTags = TagType.values
        .where((tag) => visibleTagNames.contains(tag.name))
        .toList();
    if (allTags.isEmpty) return const SizedBox.shrink();

    final selectedCount = includedTags.length + excludedTags.length;
    final active = selectedCount > 0;
    final label = active ? '标签 ($selectedCount)' : '标签';

    return Padding(
      padding: padding ?? const EdgeInsets.fromLTRB(12.0, 0, 12.0, 8.0),
      child: Align(
        alignment: Alignment.centerLeft,
        widthFactor: 1,
        heightFactor: 1,
        child: ScrollbarTheme(
          // 菜单项较多时 MenuAnchor 会强制显示滚动条；标签菜单不需要
          // 这条白色竖条，保留滚动能力但隐藏滚动条外观。
          data: const ScrollbarThemeData(
            thumbVisibility: WidgetStatePropertyAll<bool?>(false),
            trackVisibility: WidgetStatePropertyAll<bool?>(false),
            interactive: false,
            thumbColor: WidgetStatePropertyAll<Color?>(Colors.transparent),
            trackColor: WidgetStatePropertyAll<Color?>(Colors.transparent),
            thickness: WidgetStatePropertyAll<double?>(0),
          ),
          child: MenuAnchor(
            key: const ValueKey('tag-filter-menu-anchor'),
            alignmentOffset: const Offset(0, 6),
            consumeOutsideTap: true,
            crossAxisUnconstrained: false,
            style: _menuStyle(context),
            menuChildren: [
              _TagMenuHint(key: const ValueKey('tag-filter-menu-hint')),
              for (final tag in allTags) _buildMenuItem(context, tag),
            ],
            builder: (context, controller, _) => _buildTrigger(
              context,
              controller: controller,
              label: label,
              active: active,
            ),
          ),
        ),
      ),
    );
  }

  /// 下拉菜单共用样式：圆角 16、内边距 6、信鸽纸面底色，
  /// 与下载管理筛选栏菜单保持一致。
  MenuStyle _menuStyle(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final maxWidth = (screenWidth - 32).clamp(132.0, 280.0).toDouble();
    return MenuStyle(
      minimumSize: const WidgetStatePropertyAll(Size(132, 0)),
      maximumSize: WidgetStatePropertyAll(Size(maxWidth, 520)),
      padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
      backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerLow),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
    );
  }

  /// 收起状态的胶囊触发器：高度与首页「收藏」按钮一致，
  /// 未选中用纸面/容器底色和 outlineVariant 描边，选中后用金色高亮。
  Widget _buildTrigger(
    BuildContext context, {
    required MenuController controller,
    required String label,
    required bool active,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = active ? PigeonPalette.ink : scheme.onSurface;
    final pill = SizedBox(
      key: const ValueKey('tag-filter-trigger'),
      height: 44,
      child: Material(
        color: active ? PigeonPalette.gold : scheme.surfaceContainerHighest,
        shape: StadiumBorder(
          side: BorderSide(
            color: active
                ? PigeonPalette.ink.withValues(alpha: 0.28)
                : scheme.outlineVariant,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () =>
              controller.isOpen ? controller.close() : controller.open(),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.label_outlined, size: 16, color: foreground),
                const SizedBox(width: 5),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 14,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 3),
                Icon(Icons.expand_more, size: 16, color: foreground),
              ],
            ),
          ),
        ),
      ),
    );
    return Tooltip(message: '标签筛选', child: pill);
  }

  Widget _buildMenuItem(BuildContext context, TagType tag) {
    final scheme = Theme.of(context).colorScheme;
    final isIncluded = includedTags.contains(tag);
    final isExcluded = excludedTags.contains(tag);
    final style = isExcluded
        ? MenuItemButton.styleFrom(
            visualDensity: VisualDensity.standard,
            minimumSize: const Size(0, 48),
            foregroundColor: scheme.error,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            backgroundColor: scheme.errorContainer.withValues(alpha: 0.45),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          )
        : pigeonMenuStyle(context, isIncluded);

    final item = MenuItemButton(
      key: ValueKey('tag-filter-${tag.name}'),
      onPressed: () => _handleTap(tag),
      // 标签是多选，点选项后保持菜单展开，方便连续勾选。
      closeOnActivate: false,
      style: style,
      leadingIcon: Icon(Icons.circle, size: 10, color: tag.color),
      trailingIcon: isExcluded
          ? Icon(Icons.cancel_outlined, size: 18, color: scheme.error)
          : isIncluded
          ? const PigeonCheck()
          : null,
      child: Text(
        tag.content,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: isIncluded || isExcluded
              ? FontWeight.w600
              : FontWeight.w500,
        ),
      ),
    );

    return Semantics(
      selected: isIncluded,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: () => _handleExclude(tag, haptic: true),
        onSecondaryTap: () => _handleExclude(tag),
        child: item,
      ),
    );
  }

  /// 短按: 在未选择 ↔ 包含之间切换，不会清空其他已选标签。
  void _handleTap(TagType tag) {
    final newIncluded = Set<TagType>.from(includedTags);
    final newExcluded = Set<TagType>.from(excludedTags);

    if (newIncluded.contains(tag)) {
      newIncluded.remove(tag);
    } else if (newExcluded.contains(tag)) {
      newExcluded.remove(tag);
    } else {
      newIncluded.add(tag);
    }

    onIncludedChanged(newIncluded);
    onExcludedChanged(newExcluded);
  }

  /// 长按/右键: 切换到排除状态，不会清空其他已选或已排除标签。
  void _handleExclude(TagType tag, {bool haptic = false}) {
    if (haptic) {
      HapticFeedback.mediumImpact();
    }
    final newIncluded = Set<TagType>.from(includedTags)..remove(tag);
    final newExcluded = Set<TagType>.from(excludedTags);
    if (!newExcluded.remove(tag)) {
      newExcluded.add(tag);
    }

    onIncludedChanged(newIncluded);
    onExcludedChanged(newExcluded);
  }
}

class _TagMenuHint extends StatelessWidget {
  const _TagMenuHint({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      child: Text(
        '点击多选包含 · 长按排除',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
      ),
    );
  }
}
