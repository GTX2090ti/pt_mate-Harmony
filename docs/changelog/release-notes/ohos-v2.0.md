# ohos-v2.0 (3.0.0+275)

## 274 → 275 更新说明

### 同步上游 v3.0.0（信鸽视觉）

- 全新「信鸽」设计语言：新应用图标与品牌形象，晴空 / 蓝天 / 月夜三套主题（可跟随系统深色模式）
- 首页、种子详情、站点管理、下载管理、设置、关于页全面重做；新增 `assets/pigeon/`、`design/` 资源
- 新交互：首页站点切换（搜索 / 网格 / 列表）、搜索与筛选弹窗按入口自动聚焦、
  种子下载弹框（分类路径预览 / 标签搜索 / 保存路径）、统一消息条幅、站点管理页数据概览
- 修复：下载管理刷新按钮挤压下载器信息、小屏布局拥挤、输入框 / 下拉菜单 / 选中态样式统一
- 去掉 `dynamic_color` 与 `flutter_native_splash`；`file_picker` 13.6.3；
  `flutter_widget_from_html_core` 暂锁 0.17.4（0.18.0 依赖 material_ui，鸿蒙编译不过）

### 鸿蒙适配与自用功能保留

- 全局 material_ui 引用改回官方 `flutter/material`（`TargetPlatform.ohos` 穷尽 switch）
- 保留：详情页四标签、AniDB 卡片、骨架屏与转场、复制详情链接、外挂字幕探测、批量选择、
  下载管理批量与筛选、站点配置打码开关、按站点代理、远程日志面板、限速调度、qBittorrent 集成、
  免费中心、站点数据面板、本地/WebDAV 备份加密、Cookie 同站、异常脱敏等 26 条审核修复
- PR CI 固定官方 Flutter 3.50.1，`.flutter-version` 保留鸿蒙分支版本

### 验证

- `flutter pub get` 通过；`flutter analyze --no-pub`：No issues found
- `flutter test`：1146 个用例通过；3 组既有失败（android_secure_storage_policy /
  android_secure_storage_test_profile_policy / app_secure_storage_gate）在基线 `ea3895a` 上同样失败
- 真机（Mate 80 Pro）已安装 3.0.0+275

## 安装

- 未签名 HAP：`PTMate-275-unsigned.hap`（安装前请自行签名）
- 校验：`PTMate-275-unsigned.hap.sha256`

## 关联提交

- `9368741` merge: 合并上游 v3.0.0（信鸽视觉）并完成鸿蒙适配
- `fc53a9a` docs: 补充 v3.0.0 上游同步说明
- `1c328b7` chore(release): 升至 3.0.0+275
