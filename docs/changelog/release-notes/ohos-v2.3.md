# ohos-v2.3 (3.0.0+283)

## 282 → 283 更新说明

### 免费中心同步 v3.0 信鸽样式

- 页头改用 `PigeonHeader` / `ResponsiveLayout`
- 筛选栏改为统一 32dp 胶囊下拉（促销类型 / 站点 / 排序，与下载管理同规范）
- 列表改用信鸽卡片样式；空态与抓取失败提示改用信鸽组件
- 筛选、排序、查看详情、收藏、下载下发逻辑不变

### 种子详情页全屏骨架屏

- 新增 `torrent_detail_skeleton.dart`，铺满整页内容区，对齐 3.0 详情页小屏摘要卡+简介卡和大屏左侧栏布局
- 卡片撑至页面底部并叠加信鸽主题斜向微光扫光，支持减少动态效果降级
- 列表页共用的 `torrent_list_skeleton.dart` 未动

### 版本说明

- 282 为对齐设备已装版本号的过渡构建（含以上两项）；283 为对应 GitHub Release 版本

### 验证

- `flutter analyze --no-pub`：No issues found
- 免费中心 widget+service 测试 21 项、详情页骨架屏相关测试 27 项全部通过
- 真机（Mate 80 Pro）已安装验证

## 安装

- 未签名 HAP：`PTMate-283-unsigned.hap`（安装前请自行签名）
- 校验：`PTMate-283-unsigned.hap.sha256`

## 关联提交

- `de5d9e9` feat: 免费中心页面同步信鸽 v3.0 视觉样式
- `ac8041c` feat: 种子详情页加载骨架屏改为全屏信鸽微光样式
- `a60dee2` chore(release): 版本号对齐设备 3.0.0+282
