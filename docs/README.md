# PT-Mate 文档中心

本目录集中存放 PT-Mate 鸿蒙版的使用、开发、站点配置、接口资料与历史记录。项目概览、当前版本和构建入口见仓库根目录 [README](../README.md)；贡献与协作约定见 [AGENTS.md](../AGENTS.md)。

## 目录结构

```text
docs/
├── README.md                 # 文档索引与维护约定
├── user/                     # 使用指南、功能清单
├── development/              # 开发指南、Git Hook 说明
├── sites/                    # 站点适配、支持清单、单站配置说明
├── api/                      # 站点接口与协议参考
├── changelog/
│   ├── monthly/              # 按月修改记录及导出副本
│   ├── fixes/                # 专项问题复盘与修复记录
│   └── release-notes/        # 版本发布说明（近期 3.1.0 系列）
```

`server/` 的后端文档仍随代码放在 [`server/README.md`](../server/README.md) 和 [`server/migrations/`](../server/migrations/README.md)；早期 Conductor 规划保留在 [`conductor/`](../conductor/index.md)。

## 用户文档

- [使用指南](./user/USER_GUIDE.md)：搜索与聚合搜索、滑动操作、下载器、备份与恢复、Cookie Cloud、日志诊断和站点登录。
- [功能清单](./user/FEATURES.md)：自用版在 upstream 基础上增加的详情页、站点代理、远程日志、下载管理、免费中心等功能。
- [支持网站清单](./sites/SUPPORTED_SITES.md)：按 `assets/sites/*.json` 的 `siteType` 统计的当前内置站点，共 42 个。

## 开发与部署

- [开发指南](./development/DEVELOPMENT_GUIDE.md)：项目结构、鸿蒙环境、构建打包、测试和新站点适配流程。
- [Git Hook 机制说明](./development/GIT_HOOKS.md)：`.githooks/pre-commit` 的行为、启用方式、风险与历史复核记录。
- [Server 后端说明](../server/README.md)：更新检查、使用统计、管理看板、环境变量与部署。
- [数据库迁移说明](../server/migrations/README.md)：Goose 迁移命令与时间字段约定。

## 站点配置

- [网站配置文件编写指南](./sites/SITE_CONFIGURATION_GUIDE.md)：站点 JSON 字段、`infoFinder` / `request` 规则、站点类型差异与适配步骤。NexusPHPWeb 适配还可使用仓库内的 `nexusphpweb-site-config` 技能。
- [PigGo / 猪猪网配置说明](./sites/piggo-lab-api.md)：新版 Lab API 的存取令牌、能力边界、搜索与下载注意事项。

## API 参考

- [Gazelle API](./api/Gazelle_API.md)：Gazelle 站点 JSON API 的认证、`ajax.php?action=*` 端点与响应结构。
- [ROUSI API V1](./api/ROUSI_API_V1.md)：RousiPro 公开 API v1 的 Passkey 认证、用户 / 种子 / 分类端点、错误码与示例。

## 修改记录、修复与发布说明

### 按月记录

- [2026-09 修改记录](./changelog/monthly/pt_mate_修改记录_2026-09.md)：2026 年 9 月功能新增与修复汇总；同名 `.docx` 是早期导出副本，内容以 Markdown 为准。

### 修复专题

- [已修复的问题清单](./changelog/FIXED_ISSUES.md)：按版本与主题汇总的修复记录（原根 README「已修复的问题」正文）。
- [ohos-v1.2.1 备份导出修复](./changelog/fixes/ohos-v1.2.1-备份导出修复.md)：鸿蒙端把 JSON 字符串偏好误判为列表，导致导出在打开保存对话框前失败（提交 `4db2f43`）。
- [ohos-v1.2.18 备份导入导出失败修复](./changelog/fixes/ohos-备份导入导出失败修复.md)：`file_picker_ohos` 未进入插件注册表，以及导入 / 导出实现回退的问题。
- [ohos-v1.2.21 下载失败修复](./changelog/fixes/ohos-v1.2.21-下载失败修复.md)：相对地址 / HTML 转义 / magnet 统一规范化，修复 NexusPHP 自定义站（kamept、pandapt）下载 404。

### 发布说明

- [ohos-v2.0](./changelog/release-notes/ohos-v2.0.md)：同步上游 v3.0.0 信鸽视觉并完成鸿蒙适配（3.0.0+275）。
- [ohos-v2.1](./changelog/release-notes/ohos-v2.1.md)：下载管理筛选栏改版、U2 封面与取消收藏回归修复（3.0.0+281）。
- [ohos-v2.3](./changelog/release-notes/ohos-v2.3.md)：免费中心同步信鸽样式、种子详情页全屏骨架屏（3.0.0+283）。
- [ohos-v2.4](./changelog/release-notes/ohos-v2.4.md)：同步上游 v3.0.1 与设置页应用图标切换（3.0.1+284）。
- [ohos-v2.5](./changelog/release-notes/ohos-v2.5.md)：鸿蒙 App 内网页登录获取 Cookie、首页筛选栏改版与站点切换偏好修复（3.0.1+285）。
- [ohos-v2.5.01](./changelog/release-notes/ohos-v2.5.01.md)：种子详情页文字自由选中复制、网页登录 Cookie 清洗修复（3.0.1+286）。
- [ohos-v2.6](./changelog/release-notes/ohos-v2.6.md)：同步上游 v3.1.0（详情页悬浮操作、封面复用、藏宝阁新接口迁移）（3.1.0+287）。
- [ohos-v2.6.01](./changelog/release-notes/ohos-v2.6.01.md)：藏宝阁封面 / 详情接口兼容、安全加固与日志性能优化（3.1.0+288，当前版本）。

更早的 ohos-v1.2.x 发布说明已清理，其修复内容见[已修复的问题清单](./changelog/FIXED_ISSUES.md)与对应修复专题。根 README 的[「已修复的问题」](../README.md#已修复的问题)指向[已修复的问题清单](./changelog/FIXED_ISSUES.md)；早期发布说明不再搬运到首页。

## 归档

归档内容只用于追溯，不再随现行功能更新，其中的平台、数量、路径和命令可能已经过时。

- [Conductor 早期规划资料](../conductor/index.md)：2026 年初的产品、工作流与任务计划快照，非当前执行规范。

早期版本的归档 README、docs 整理报告和修复说明原稿已删除，如需追溯可查阅 Git 历史。

## 维护约定

- 新用户文档放入 `user/`，开发与工程实践放入 `development/`，站点适配和单站说明放入 `sites/`，接口协议放入 `api/`。
- 按月汇总放入 `changelog/monthly/`，专项复盘放入 `changelog/fixes/`，单版本发布说明放入 `changelog/release-notes/`；过时的旧版说明与一次性报告直接删除，需要追溯时查 Git 历史。
- 新增或移动文档后，同步更新本索引、根 README、应用内文档链接及受影响的相对路径。
- 新增 / 删除 `assets/sites/*.json` 后运行 `./generate_sites_manifest.sh`，并同步更新 [支持网站清单](./sites/SUPPORTED_SITES.md)。
- 发布新版本时，按根 [AGENTS.md](../AGENTS.md) 的要求同步根 README 版本与修复摘要、`docs/user/FEATURES.md`、`pubspec.yaml` 和 `ohos/local.properties`。
- 发布说明不要散落在 `hap/` 等本地产物目录。
