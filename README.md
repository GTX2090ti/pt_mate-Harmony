# PT-Mate 鸿蒙版（个人自用）

基于 [JustLookAtNow/pt_mate](https://github.com/JustLookAtNow/pt_mate) 适配的 **HarmonyOS 鸿蒙原生版本**，Flutter 3.50.0+ohos-1.4.3（Dart 3.14.0）构建，仅供个人自用，在原版基础上添加了多项下载管理与使用体验增强功能。

📦 安装包（未签名 HAP）见本仓库 [Releases](https://github.com/GTX2090ti/pt_mate-Harmony/releases)，当前版本 **ohos-v2.3**（应用版本 `3.0.0+283`）。

## 界面预览

<p align="center">
  <img src="screenshots/4-home.jpg" width="170" alt="种子列表">
  <img src="screenshots/5-download-manager.jpg" width="170" alt="下载管理">
  <img src="screenshots/6-free-center.jpg" width="170" alt="免费中心">
  <img src="screenshots/7-site-data.jpg" width="170" alt="站点数据（用户名打码）">
</p>

## 鸿蒙化适配

- 基于 Flutter 3.50.0+ohos-1.4.3（Dart 3.14.0）完成鸿蒙真机适配，支持深色模式
- WebView 组件替换为 br\_v6.1.5\_ohos 本地副本，解决第三方 WebView 兼容问题
- 上游没有 ohos 平台实现的插件，由本仓库补写 ArkTS 原生实现：`shared_preferences`、`flutter_secure_storage`、`file_picker`、`package_info`、`path_provider`（见 `ohos/entry/src/main/ets/plugins/`），另有本地 Dart 包 `packages/file_picker_ohos`、`packages/flutter_secure_storage_ohos`、`packages/flutter_inappwebview_ohos`

## 在自用版中新增的功能

- **用户名 / ID 打码**：站点数据面板与站点配置页新增打码开关（共用同一设置），开启后隐藏界面上展示的用户名 / ID 与 passKey，方便截图分享；详见 [新增功能说明](docs/user/FEATURES.md)

功能细节（详情页四标签、按站点代理、远程日志面板、动效与转场、外挂字幕提示、下载管理、qBittorrent 集成等）已整理到独立文档：[新增功能说明](docs/user/FEATURES.md)。

## 已修复的问题

修复记录已整理到独立文档：[已修复的问题清单](docs/changelog/FIXED_ISSUES.md)。

## 快速开始（开发）

```bash
flutter pub get
flutter build hap --release
```

产物位于 `build/ohos/hap/`，未签名包 `entry-default-unsigned.hap` 可直接通过 hdc 安装调试。

### 构建与归档一条命令

```bash
./scripts/build_hap.sh            # 构建 + 落盘 hap/ + 生成 sha256 + 归档历史版本
./scripts/build_hap.sh --keep 3   # 顶层额外保留最近 3 个版本
./scripts/archive_hap.sh          # 只做归档
```

- 产物按版本号命名落到 `hap/PTMate-<build>-unsigned.hap`，并生成同名 `.sha256`
- 历史版本自动移入 `hap/archive/`，`hap/` 顶层只留当前最新版本，方便一眼确认「现在装哪个」
- 归档只移动不删除；同名文件已存在则跳过，不会覆盖
- 脚本会自动处理 DevEco Studio 工具链的 `PATH` 与 `NODE_HOME`
- 可用 `DEVECO_STUDIO_HOME`、`FLUTTER_HOME` 覆盖默认安装路径

## 文档

完整索引见 [文档中心](./docs/README.md)，常用入口：

- [使用指南](./docs/user/USER_GUIDE.md)
- [开发指南](./docs/development/DEVELOPMENT_GUIDE.md)
- [网站配置指南](./docs/sites/SITE_CONFIGURATION_GUIDE.md)
- [支持网站清单](./docs/sites/SUPPORTED_SITES.md)
- [Server 后端说明](./server/README.md)
- [ohos-v1.2.1 备份导出修复](./docs/changelog/fixes/ohos-v1.2.1-备份导出修复.md)
- [ohos-v1.2.21 下载失败修复](./docs/changelog/fixes/ohos-v1.2.21-下载失败修复.md)
- [ohos-v2.0 发布说明](./docs/changelog/release-notes/ohos-v2.0.md)
- [ohos-v2.1 发布说明](./docs/changelog/release-notes/ohos-v2.1.md)
- [ohos-v2.2 发布说明](./docs/changelog/release-notes/ohos-v2.2.md)
- [ohos-v2.3 发布说明](./docs/changelog/release-notes/ohos-v2.3.md)
- [修改记录（2026-09）](./docs/changelog/monthly/pt_mate_修改记录_2026-09.md)
- [英文原版介绍（归档）](./docs/archive/readme/README-EN.md) · [旧中文介绍（归档）](./docs/archive/readme/README-zh-CN.md)

## 许可

上游项目为 MIT License；本自用版沿用 [LICENSE](./LICENSE)。
