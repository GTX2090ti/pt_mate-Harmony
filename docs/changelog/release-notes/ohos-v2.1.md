# ohos-v2.1 (3.0.0+281)

## 275 → 281 更新说明

### 修复

- **U2 等懒补封面站点列表无封面**（回归）：上游 v3.0.0 重写列表项时丢失 `lazyCoverSite` 判定，
  已恢复 `(siteShowCover || lazyCoverSite) && (showCoverSetting ?? true)`（`ed782c5`）
- **取消收藏失败**：`NexusPHPWebAdapter.toggleCollection` 取消收藏时强制要求模板有 `unCollect` 配置，
  而内置模板均未配置，导致 U2 等 NexusPHPWeb 站点取消收藏必然抛错回滚；现缺少 `unCollect` 时
  回退到 `collect`（`bookmark.php?torrentid=` 切换语义），显式配置仍优先（`4ebeba6`）

### 下载管理页

- 筛选栏改为分类、标签前置，并与全部 / 下载中 / 做种中 / 已暂停 / 已完成状态筛选合并
- 状态筛选合并为下拉切换控件；「排序」移入下方筛选栏，与分类/标签/状态共用 40dp 胶囊与同款下拉样式
- 四个筛选控件改为自适应单行：320/360/393dp 竖屏下全部可见可点，无需横滑
- 「仅显示活跃」开关从下载管理页移入主设置页（沿用同一持久化设置，默认行为不变）
- 分类弹层始终展示含「未分类」的全部分类

### 设置页

- 下载器设置页（qBittorrent 设置）移除「外观」板块，剩余板块布局衔接自然；主设置页外观设置不变

### 验证

- `flutter analyze --no-pub`：No issues found
- 相关 widget / 服务测试通过（封面回归、下载管理筛选栏与布局、NexusPHP 收藏切换等）

## 安装

- 未签名 HAP：`PTMate-281-unsigned.hap`（安装前请自行签名）
- 校验：`PTMate-281-unsigned.hap.sha256`

## 关联提交

- `ed782c5` fix(cover): 恢复 lazyCover 站点的列表封面槽位
- `e47d8d7` feat: 优化下载管理筛选栏并移走仅显示活跃开关
- `8e051aa` refactor: 移除下载器设置页外观板块
- `a0054ca` feat: 统一下载管理筛选栏控件尺寸并合并状态筛选为下拉切换
- `5efc7c1` feat: 将下载管理排序控件移入筛选栏并统一胶囊样式
- `4dd634b` feat: 下载管理筛选栏改为自适应单行并补齐未分类入口
- `4ebeba6` fix(collection): 未配置 unCollect 时回退到 collect 以恢复取消收藏
