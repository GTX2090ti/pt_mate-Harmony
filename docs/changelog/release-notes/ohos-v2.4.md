# ohos-v2.4 (3.0.1+284)

## 283 → 284 更新说明

### 同步上游 v3.0.1

- 封面预览支持完整显示种子长标题、标题悬浮在底部，横版封面居中显示
- 修复从详情页返回列表时封面短暂消失的问题
- 提高夜间模式下种子文字对比度，改善长标题可读性
- 其余上游改动（AltSource、iOS bundle id、CI cache-warming、Telegram 发布通知）按鸿蒙专注策略取舍

### 应用图标切换（新功能）

- 设置页「外观」区新增「应用图标」卡片：「老图标（2.x 蓝底 PT）」与「新图标（3.0 信鸽）」都打进安装包，可随时切换
- 默认使用 3.0 信鸽新图标；老图标登记为鸿蒙 `alternateIcons`（legacy），通过本地 ArkTS 插件 `AppIconOhos`（`bundleManager.setAlternateIcon`，API 26+）切换
- 切换状态持久化，成功提示重启/回桌面，失败给出可读报错并保持原图标

### 验证

- `flutter pub get` 通过；`flutter analyze --no-pub`：No issues found
- widget/page 测试 293 项 + 图标切换相关 15 项全部通过
- `scripts/build_hap.sh --no-archive` 构建成功，产物 `module.json` 含 `alternateIcons legacy`

## 安装

- 未签名 HAP：`PTMate-284-unsigned.hap`（安装前请自行签名）
- 校验：`PTMate-284-unsigned.hap.sha256`

## 关联提交

- `2374fd9` merge: 合并上游 v3.0.1（封面预览与夜间文字对比度）并完成鸿蒙适配
- `502ed41` feat: 支持在设置页切换鸿蒙应用图标（老图标 / 新图标）
