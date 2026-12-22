import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/app_models.dart';
import '../services/settings/display_settings_manager.dart';

/// 标签过滤栏 Widget
///
/// 提供标签的包含/排除筛选功能:
/// - 短按: 在"未选择 ↔ 包含"之间切换，可同时选中多个标签
/// - 长按/右键: 切换到"排除"状态，可同时排除多个标签
///
/// 每个标签都渲染成与首页「收藏」按钮一致的描边胶囊：纸面底色、
/// outlineVariant 描边和 StadiumBorder 形状，标签自身的颜色保留在
/// 文字与选中态上。标签较多时整行横向滚动，不挤压、不换行。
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

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding ?? const EdgeInsets.fromLTRB(12.0, 0, 12.0, 8.0),
      child: Row(
        children: [
          for (var i = 0; i < allTags.length; i++) ...[
            if (i > 0) SizedBox(width: compact ? 6 : 8),
            _TagFilterCapsule(
              tag: allTags[i],
              isIncluded: includedTags.contains(allTags[i]),
              isExcluded: excludedTags.contains(allTags[i]),
              compact: compact,
              onTap: () => _handleTap(allTags[i]),
              onLongPressExclude: () =>
                  _handleExclude(allTags[i], haptic: true),
              onSecondaryTapExclude: () => _handleExclude(allTags[i]),
            ),
          ],
        ],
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

/// 单个标签的描边胶囊，尺寸、圆角、底色和描边与首页「收藏」
/// OutlinedButton 保持一致，颜色沿用每个标签自己的强调色。
class _TagFilterCapsule extends StatelessWidget {
  const _TagFilterCapsule({
    required this.tag,
    required this.isIncluded,
    required this.isExcluded,
    required this.compact,
    required this.onTap,
    required this.onLongPressExclude,
    required this.onSecondaryTapExclude,
  });

  final TagType tag;
  final bool isIncluded;
  final bool isExcluded;
  final bool compact;
  final VoidCallback onTap;
  final VoidCallback onLongPressExclude;
  final VoidCallback onSecondaryTapExclude;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final tagColor = tag.color;

    final Color foreground;
    final Color? background;
    final Color borderColor;
    final IconData? icon;

    if (isExcluded) {
      background = scheme.errorContainer.withValues(alpha: 0.55);
      foreground = scheme.error;
      borderColor = scheme.error.withValues(alpha: 0.6);
      icon = Icons.cancel_outlined;
    } else if (isIncluded) {
      // 选中态：标签色淡底 + 加深描边 + 勾选，不单靠底色区分状态。
      background = Color.lerp(
        scheme.surfaceContainerLow,
        tagColor,
        isDark ? 0.32 : 0.24,
      );
      foreground = Color.lerp(scheme.onSurface, tagColor, 0.5)!;
      borderColor = tagColor.withValues(alpha: isDark ? 0.85 : 0.72);
      icon = Icons.check_rounded;
    } else {
      // 未选中：与「收藏」按钮一致的纸面底色和 outlineVariant 描边。
      background = null;
      foreground = Color.lerp(
        scheme.onSurface,
        tagColor,
        isDark ? 0.45 : 0.38,
      )!;
      borderColor = scheme.outlineVariant;
      icon = null;
    }

    final button = OutlinedButton(
      key: ValueKey('tag-filter-${tag.name}'),
      onPressed: onTap,
      onLongPress: onLongPressExclude,
      style: OutlinedButton.styleFrom(
        padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12),
        backgroundColor: background,
        foregroundColor: foreground,
        side: BorderSide(color: borderColor),
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 17, color: foreground),
            const SizedBox(width: 6),
          ],
          Text(tag.content, maxLines: 1, softWrap: false),
        ],
      ),
    );

    return Semantics(
      selected: isIncluded,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTap: onSecondaryTapExclude,
        child: button,
      ),
    );
  }
}
