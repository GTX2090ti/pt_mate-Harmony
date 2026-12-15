# PT-Mate 文档中心

本目录集中存放 PT-Mate 鸿蒙版的使用、开发、站点配置与历史记录。项目概览、当前版本和构建入口见仓库根目录 [README](../README.md)；贡献与协作约定见 [AGENTS.md](../AGENTS.md)。

## 快速上手

- [使用指南](./USER_GUIDE.md)：搜索与聚合搜索、滑动操作、下载器、备份与恢复、Cookie Cloud、日志诊断和站点登录。
- [功能清单](./FEATURES.md)：自用版在 upstream 基础上增加的详情页、站点代理、远程日志、下载管理、免费中心等功能。
- [支持网站清单](./SUPPORTED_SITES.md)：按 `assets/sites/*.json` 的 `siteType` 统计的当前内置站点，共 42 个。

## 开发与部署

- [开发指南](./DEVELOPMENT_GUIDE.md)：项目结构、鸿蒙环境、构建打包、测试和新站点适配流程。
- [Git Hook 机制说明](./GIT_HOOKS.md)：`.githooks/pre-commit` 的行为、启用方式、风险与历史复核记录。
- [Server 后端说明](../server/README.md)：更新检查、使用统计、管理看板、环境变量与部署。
- [数据库迁移说明](../server/migrations/README.md)：Goose 迁移命令与时间字段约定。

## 站点配置与 API

- [网站配置文件编写指南](./SITE_CONFIGURATION_GUIDE.md)：站点 JSON 字段、`infoFinder` / `request` 规则、站点类型差异与适配步骤。NexusPHPWeb 适配还可使用仓库内的 `nexusphpweb-site-config` 技能。
- [Gazelle API](./api/Gazelle_API.md)：Gazelle 站点 JSON API 的认证、`ajax.php?action=*` 端点与响应结构。
- [ROUSI API V1](./api/ROUSI_API_V1.md)：RousiPro 公开 API v1 的 Passkey 认证、用户 / 种子 / 分类端点、错误码与示例。

## 版本记录与修复专题

### 修改记录

- [2026-09 修改记录](./changelog/pt_mate_修改记录_2026-09.md)：2026 年 9 月功能新增与修复汇总；同名 `.docx` 是早期导出副本，内容以 Markdown 为准。

### 修复专题

- [ohos-v1.2.1 备份导出修复](./changelog/ohos-v1.2.1-备份导出修复.md)：鸿蒙端把 JSON 字符串偏好误判为列表，导致导出在打开保存对话框前失败（提交 `4db2f43`）。
- [ohos-v1.2.18 备份导入导出失败修复](./changelog/ohos-备份导入导出失败修复.md)：`file_picker_ohos` 未进入插件注册表，以及导入 / 导出实现回退的问题。

### 发布说明

- [ohos-v1.2.0](./changelog/release-notes/ohos-v1.2.0.md)：种子详情四标签、文件管理、qBittorrent 与筛选改进。
- [ohos-v1.2.1](./changelog/release-notes/ohos-v1.2.1.md)：备份导出修复的发布摘要。

根 README 的[「已修复的问题」](../README.md#已修复的问题)维护当前版本及近期修复摘要；早期发布说明保留在以上目录，不再逐版搬运到首页。

## 归档

归档内容只用于追溯，不再随现行功能更新，其中的平台、数量、路径和命令可能已经过时。

- [旧版英文 README](./archive/readme/README-EN.md)
- [旧版中文 README](./archive/readme/README-zh-CN.md)
- [docs 整理报告（2026-11）](./archive/DOCS_MAINTENANCE_REPORT.md)
- [ohos-v1.2.1 修复说明原稿](./archive/ohos-v1.2.1-修复说明-原稿.md)：与修复专题同源的早期长文，含当时的产物校验信息。
- [Conductor 早期规划资料](../conductor/index.md)：2026 年初的产品、工作流与任务计划快照，非当前执行规范。

## 维护约定

- 新增或移动文档后，同步更新本索引与受影响的相对链接。
- 新增 / 删除 `assets/sites/*.json` 后运行 `./generate_sites_manifest.sh`，并同步更新 [支持网站清单](./SUPPORTED_SITES.md)。
- 发布新版本时，按根 [AGENTS.md](../AGENTS.md) 的要求同步根 README 版本与修复摘要、`docs/FEATURES.md`、`pubspec.yaml` 和 `ohos/local.properties`。
- 一次性的整理报告和被替代的原稿放入 `docs/archive/`；发布说明放入 `docs/changelog/release-notes/`，不要散落在 `hap/` 等本地产物目录。
