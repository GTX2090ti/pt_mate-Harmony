# 开发指南

本文面向参与本仓库开发、适配站点或构建鸿蒙 HAP 的开发者。用户操作见 [使用指南](../user/USER_GUIDE.md)，站点字段见 [网站配置指南](../sites/SITE_CONFIGURATION_GUIDE.md)。

## 项目结构

```text
lib/
├── main.dart / app.dart       # 应用入口、根状态与导航
├── models/                    # 站点、种子、下载器等数据模型
├── pages/                     # 页面与设置页
├── providers/                 # Provider 状态管理
├── services/
│   ├── api/                   # 各站点类型适配器与 HTML 提取
│   ├── downloader/            # qBittorrent / Transmission / ruTorrent / Deluge
│   ├── network/               # 代理、超时重试、Cookie Cloud
│   ├── storage/               # 偏好、安全存储与权限
│   ├── logging/               # 应用日志与文件日志
│   └── debug/                 # 局域网 Web 调试与日志页面
├── utils/                     # 格式化、备份迁移、文件选择等工具
└── widgets/                   # 列表项、弹窗、响应式布局等组件

assets/
├── sites/                     # 每个内置站点一个 JSON
├── site_configs.json          # 各站点类型的默认提取 / 请求模板
├── sites_manifest.json        # 由脚本生成的站点文件清单
└── sites_icon/                # 站点图标

packages/                      # 本仓库维护的鸿蒙插件 / 依赖本地副本
ohos/                          # HarmonyOS 原生工程与 ArkTS 插件实现
server/                        # Go 更新服务、统计 API 与管理看板
test/                          # Dart / Flutter 测试
scripts/                       # HAP 构建与归档脚本
conductor/                     # 早期 Conductor 任务资料（历史规划）
```

## 技术栈

- Dart 3.14、Flutter 3.50.x（OHOS 分支；根 README 当前记录 3.50.0+ohos-1.4.3），状态管理使用 Provider
- Dio 用于网络请求与文件下载，HTML 解析使用 `beautiful_soup_dart`、`html` 等
- `shared_preferences` 保存普通配置，`flutter_secure_storage` 保存敏感凭据
- `flutter_inappwebview` 鸿蒙移植副本用于网页登录与 WebView；它以 git 子模块形式挂在 `packages/flutter_inappwebview_ohos`（源：`https://gitcode.com/openharmony-sig/flutter_inappwebview.git` 的 `br_v6.1.5_ohos` 分支），克隆后必须初始化子模块
- Go 1.23（工具链 1.24.5）、Gin、GORM、PostgreSQL、Goose（后端）

以 [pubspec.yaml](../../pubspec.yaml)、[server/go.mod](../../server/go.mod) 和实际安装的 Flutter-OH 工具链为准。

## 环境准备

1. 安装 Flutter 鸿蒙分支及对应 DevEco Studio / HarmonyOS SDK。当前代码要求 Dart `^3.14.0`、Flutter `>=3.50.0`；根 README 记录的是 Flutter 3.50.0+ohos-1.4.3 / Dart 3.14.0，`.flutter-version` 为 `3.50.1`。
2. 配置 `flutter.sdk`、`hwsdk.dir` 等本机路径。`ohos/local.properties` 含机器相关路径；提交版本号时只改必要字段，不要顺带提交本机路径变化。
3. 初始化子模块并安装 Dart / Flutter 依赖：

```bash
git submodule update --init --recursive
flutter pub get
```

4. 如需构建后端，另装 Go 1.23+ 和 PostgreSQL；详见 [server/README.md](../../server/README.md)。

## 日常开发

```bash
flutter run
flutter analyze
flutter test
```

仅运行相关测试可缩小范围，例如：

```bash
flutter test test/services/backup_file_picker_test.dart
```

代码风格遵循 [analysis_options.yaml](../../analysis_options.yaml) 与 [AGENTS.md](../../AGENTS.md)。提交前保持 analyzer 无新增警告；行为变更应补充或更新适配器、解析、存储和 Widget 测试。

### Git hook（可选）

版本化 hook 位于 `.githooks/pre-commit`，可执行 Dart 格式化并重新生成站点清单。它**不会自动生效**，启用方式、格式化风险与现状复核见 [Git Hook 机制说明](GIT_HOOKS.md)：

```bash
git config core.hooksPath .githooks
```

不启用 hook 时，修改站点资产后请手动运行清单脚本，并在提交前自行格式化相关文件。

## 构建与打包

### 直接构建 HAP

```bash
flutter build hap --release
```

产物位于 `build/ohos/hap/`，未签名包通常为 `entry-default-unsigned.hap`。调试安装可使用 `hdc`，正式签名与 HoKit 流程使用项目的 `ohos-hap-build-sign` 技能。

### 构建、校验与归档

```bash
./scripts/build_hap.sh            # 构建 + 落到 hap/ + 生成 sha256 + 归档旧包
./scripts/build_hap.sh --keep 3   # 顶层额外保留最近 3 个版本
./scripts/archive_hap.sh          # 只归档已有产物
```

脚本会处理 DevEco Studio 工具链的 `PATH` 与 `NODE_HOME`；本机安装位置不同时，可用 `DEVECO_STUDIO_HOME`、`FLUTTER_HOME` 覆盖。`hap/` 是本地发布产物目录（已被 `.gitignore` 忽略），不要把发布说明或长期文档只放在那里。

发布时还需按 [AGENTS.md](../../AGENTS.md) 同步 `pubspec.yaml` 的 `version` 与 `ohos/local.properties` 的 `flutter.versionName` / `flutter.versionCode`。当前版本以根 [README](../../README.md) 为准。

## 适配新网站

1. 在 `assets/sites/` 新增 `<site-id>.json`，填写 `id`、`name`、`baseUrls`、`siteType`、`features` 等字段。
2. 按站点类型实现或配置提取规则；NexusPHPWeb 优先复用 `assets/site_configs.json` 的默认模板。
3. 运行：

```bash
./generate_sites_manifest.sh
```

4. 为解析、认证或下载行为补充测试，并在真机验证搜索、详情、收藏、下载和登录。
5. 更新 [支持网站清单](../sites/SUPPORTED_SITES.md)；如属于重要功能或修复，同步 [FEATURES.md](../user/FEATURES.md) / 根 README。

完整字段与调试方法见 [网站配置指南](../sites/SITE_CONFIGURATION_GUIDE.md)。当前支持的站点类型包括 `M-Team`、`NexusPHP`、`NexusPHPWeb`、`Web`、`RousiPro`、`Gazelle`、`Unit3D`；`Web` 仅用于内置配置驱动适配，不能作为自定义站点类型新建。

## 下载器与数据

- 下载器：qBittorrent、Transmission、ruTorrent、Deluge，支持多实例、分类 / 标签及按站点设置。
- 下载方式：下载器直接处理种子，或启用本地中转，由应用携带站点 Cookie 下载种子文件后再推送。
- 备份：支持本地导入 / 导出和 WebDAV；备份可能包含站点、下载器及 Cookie Cloud 配置，应妥善保管。
- 安全存储：Passkey、API Key、密码等敏感信息走安全存储；日志和 Web 调试不应输出完整 Cookie 或密钥。

## 后端开发

```bash
cd server
go test ./...
go run .
```

启动时会自动执行迁移。也可在 `server/` 目录显式运行迁移命令：

```bash
go run ./cmd/migrate status
go run ./cmd/migrate up
```

完整配置与 API 见 [server/README.md](../../server/README.md)。

## 许可

MIT License，详见 [LICENSE](../../LICENSE)。
