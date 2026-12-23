# ohos-v2.5 (3.0.1+285)

## 284 → 285 更新说明

### App 内网页登录获取 Cookie（鸿蒙新功能）

- 添加 / 编辑站点时，Cookie 认证类型（NexusPHPWeb / Web / Gazelle）在鸿蒙上开放「打开登录页面」：内置 WebView 打开站点登录页，登录成功后自动从 CookieManager 读取 Cookie（去重并补 `c_lang_folder=chs`），回填到站点配置，保存后生效
- 登录过期提示里的「去登录」同样直接打开登录页；手动输入 Cookie 与 Cookie Cloud 同步继续保留
- 鸿蒙 `CookieManager` 在目标 URL 没有 Cookie 时按空列表返回，不再抛 BusinessError 17100002

### 首页与筛选栏（284 后期迭代）

- 首页「综合 / 收藏 / 标签」与聚合搜索「标签 / 免费 / 排序」统一为信鸽胶囊样式
- 标签筛选改为与排序一致的多选下拉菜单，保留包含 / 排除语义与各标签原色
- 三按钮改为等宽、按行宽三等分铺满整行，与下方列表左右边距对齐；长文案单行省略

### 其它修复

- 恢复切换站点弹窗的网格 / 列表视图偏好持久化（兼容旧键迁移）
- 设置页「应用图标」切换卡片收紧为紧凑布局

### 验证

- `flutter analyze --no-pub`：No issues found
- 网页登录相关测试 12 项通过；首页 / 筛选栏 / 站点切换等页面测试全过
- `scripts/build_hap.sh --no-archive` 构建成功，产物 `PTMate-285-unsigned.hap`

## 安装

- 未签名 HAP：`PTMate-285-unsigned.hap`（安装前请自行签名）
- 校验：`PTMate-285-unsigned.hap.sha256`

## 关联提交

- `9ea60f2` feat: 鸿蒙端放开 App 内网页登录获取 Cookie
- `9fdae37` chore: 版本升至 3.0.1+285
- `ce6eb7b` style: 筛选按钮按行宽等分铺满整行
- `b9743fe` fix: 恢复切换站点弹窗的视图偏好持久化
- `173b134` style: 收紧设置页应用图标切换卡片尺寸
