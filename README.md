# PT-Mate 鸿蒙版（个人自用）

基于 [JustLookAtNow/pt_mate](https://github.com/JustLookAtNow/pt_mate) 适配的 **HarmonyOS 鸿蒙原生版本**，Flutter 3.50.0+ohos-1.4.3（Dart 3.14.0）构建，仅供个人自用，在原版基础上添加了多项下载管理与使用体验增强功能。

📦 安装包（未签名 HAP）见本仓库 [Releases](https://github.com/GTX2090ti/pt_mate-Harmony/releases)，当前版本 **ohos-v1.2.21**（应用版本 `2.29.10+273`）。

## 界面预览

<p align="center">
  <img src="screenshots/4-home.jpg" width="170" alt="种子列表">
  <img src="screenshots/5-download-manager.jpg" width="170" alt="下载管理">
  <img src="screenshots/6-free-center.jpg" width="170" alt="免费中心">
  <img src="screenshots/7-site-data.jpg" width="170" alt="站点数据（用户名打码）">
  <img src="screenshots/8-site-config.jpg" width="170" alt="站点配置（用户名打码）">
</p>

## 鸿蒙化适配

- 基于 Flutter 3.50.0+ohos-1.4.3（Dart 3.14.0）完成鸿蒙真机适配，支持深色模式
- WebView 组件替换为 br\_v6.1.5\_ohos 本地副本，解决第三方 WebView 兼容问题
- 上游没有 ohos 平台实现的插件，由本仓库补写 ArkTS 原生实现：`shared_preferences`、`flutter_secure_storage`、`file_picker`、`package_info`、`path_provider`（见 `ohos/entry/src/main/ets/plugins/`），另有本地 Dart 包 `packages/file_picker_ohos`、`packages/flutter_secure_storage_ohos`、`packages/flutter_inappwebview_ohos`

## 在自用版中新增的功能

- **用户名 / ID 打码**：站点数据面板与站点配置页新增打码开关（共用同一设置），开启后隐藏界面上展示的用户名 / ID 与 passKey，方便截图分享；详见 [新增功能说明](docs/user/FEATURES.md)

功能细节（详情页四标签、按站点代理、远程日志面板、动效与转场、外挂字幕提示、下载管理、qBittorrent 集成等）已整理到独立文档：[新增功能说明](docs/user/FEATURES.md)。

## 已修复的问题

### 下载链路（ohos-v1.2.21）

- **「本地中转」报「下载地址不是 http(s) 直链（无法解析）」**：站点返回相对地址、HTML 转义残留、重复 `##` 前缀或大小写 `magnet` 时地址未规范化就进入中转，`Uri.tryParse` 拿不到 http(s) scheme。现新增统一规范化工具，qBittorrent / Deluge / ruTorrent / Transmission 及 Web / NexusPHP 适配器统一接入，详见 [修复说明](docs/changelog/fixes/ohos-v1.2.21-下载失败修复.md)
- **NexusPHP 自定义站（kamept、pandapt）下载 404**：默认 NexusPHPWeb 模板 `downloadUrl` 为空，提取器把整行文本当下载地址，补全后请求的是伪 URL；`baseUrl` 带 `index.php` 时还会拼成 `/index.php/download.php`。现改为从行内提取站点自带 `download.php` 链接，并修正 `index.php` 入口拼接
- **本地中转请求与诊断**：补充 `Referer` / `Accept`，Cookie 判定容忍 `www` 前缀；下载失败信息附带打码后的最终 URL、状态码、Cookie / Referer 状态与重定向次数

### 上游同步与站点适配（ohos-v1.2.20）

- **PigGo 适配新版 Lab API**：新增 `PigGoAdapter`（`lib/services/api/piggo_adapter.dart`），重写 `assets/sites/piggo.json`；支持无关键词浏览、分类标签、目录标签显示、延迟签名下载链接，付费下载超时不再自动重试以免重复提交。**旧版 Cookie 用户需在猪猪网个人中心的安全设定里创建存取令牌，填到站点设置的 API Token 中**
- **首页搜索入口显示已提交关键词**：搜索 FAB 直接显示当前关键词——大屏扩展按钮显示文案（超长省略），窄屏在 tooltip 中带上关键词；取消对话框不会改动已提交的关键词
- **站点目录标签**：种子行的标签区显示站点返回的分类 / 属性 / 标签原始名称（`catalogLabels`），聚合搜索列表同步生效
- **单次下载确认流程**：下载前确认统一走 `single_download_flow.dart`，PigGo 在下载对话框中提示「API 不显示费用，可能扣除站内积分」，并在保存站点配置后保留下载来源站点

### 下载器与调度（ohos-v1.2.19）

- **夜间限速不解除**：限速窗口结束后从不还原，下载器会一直卡在夜间限速值上；现在窗口结束、规则被删光、应用重启三种情况都会下发不限速，并把「上一次下发的限速」落盘，重启后仍能判断是否需要还原
- **跨天限速规则午夜后失效**：23:00→07:00 这类规则过了午夜被判成次日、匹配不上。现按「结束时间属于次日」计算
- **qBittorrent 持续 403 无限重登**：反向代理对业务接口恒回 403、登录却正常时会无限递归；现在只重登一次
- **Deluge 1% 以下进度放大 100 倍**：0.5% 显示成 50%，种子进度改用专用归一（文件 / 节点仍按 0–1 换算）
- **Transmission 已完成做种显示成「下载暂停」**：STOPPED 一律映射为下载暂停，现在按 `percentDone` 区分已完成做种

### 站点解析（ohos-v1.2.19）

- **无路径外链让整站搜索结果为空**：`https://t.me` 这类没有路径的绝对链接会在归一化时抛 `RangeError`，行内只要有一个社交外链，整页解析就崩掉
- **UNIT3D `doubleup` 被当成 2xFREE**：`doubleup` 只表示双倍上传、下载照常计流量。现在单独出现映射为 2xUP，与 freeleech 同时成立才是 2xFREE；免费中心与「只看下载免费」筛选不再混入不免费的种子
- **未配 `attribute` 的字段恒为空**：取的是名为 `text` 的 HTML 属性而非元素文本，hhanclub 的 `downloadStatus` 因此一直解析不到

### 其它（ohos-v1.2.19）

- **WebDAV 删除失败被当成成功**：远端未确认删除时界面照常提示「已删除」并把该行移除，实际文件还在；现在会明确报错
- **聚合搜索并发设为 0 时永不完成**：`searchThreads` 为 0 或负数时并发窗口一次都不会打开，页面一直转圈；现归一化到至少 1
- **图片请求把站点 Cookie 发给兄弟子域**：原先按「两段式根域相同」判断，`evil.dmhy.org` 也能拿到 `u2.dmhy.org` 的 Cookie（含 passkey）；现只对同 host 或站点子域附带

### 站点与封面（ohos-v1.2.18）

- **U2 等站点无封面**：已保存的站点配置不会随模板更新，`lazyCover` 一直为 false，导致列表从不补抓封面；现在加载站点时用模板刷新 `features`（模板是能力权威来源）
- **封面加载慢**：并发 2 → 4，已知图床（Amazon / tmdb / dmhy / anidb 等）跳过 HEAD 探测，探测超时 3s → 2s
- **备份导入导出失败**：`file_picker_ohos` 未进入插件注册表，方法通道无接收端；已补全注册（合并自修复分支）
- **鸿蒙日志导出失败**：`share_plus` 没有 ohos 实现，调用必抛 `MissingPluginException`；现在失败后自动回退到 `file_picker`「另存为」

### 鸿蒙移植

1. **导出备份失败**（ohos-v1.2.1）：鸿蒙侧 `shared_preferences` 把内容形如 `[]` 的字符串偏好误判成列表回传，`getString()` 裸强转抛类型转换异常，导出在弹出保存对话框前就中止；插件侧改为按标记识别降级列表，Dart 侧读取改走无强转路径并统一归一。导入不受影响，详见 [ohos-v1.2.1 修复说明](docs/changelog/fixes/ohos-v1.2.1-备份导出修复.md)
2. **站点刷新偶发 SecureStorageUnavailableException**：优化前台恢复时安全存储初始化逻辑，避免打断进行中的站点刷新；放宽安全存储平台调用超时
3. **启动页背景与各端不一致**：启动窗口背景曾写死白色、深色模式又改成黑色；现与 iOS/Android 原生启动图对齐，深浅色统一为品牌蓝 `#4D74FF`
4. **备份导入与导出在鸿蒙端双双失败**（ohos-v1.2.18）：联邦式 `file_picker` 13.x 之后，本地鸿蒙实现包 `file_picker_ohos` 只写在了 `dependency_overrides` 里，flutter 的插件发现看不到它，Dart 侧 `FilePickerPlatform` 一直停在空实现上，`pickFile()` / `saveFile()` 一律抛 `UnimplementedError`——导入和导出同时不可用（`file_picker` 10.x 时代靠整包本地副本顶替时是好的，升级 13.x 时回归）。现把该包写进 `dependencies` 让 ohos 插件注册表接管，并回填上游在同步合并中被丢掉的导入实现，详见 [修复说明](docs/changelog/fixes/ohos-备份导入导出失败修复.md)

### qBittorrent WebAPI 参数

5. **文件选择报 HTTP 400**「文件 ID 必须是整数」
6. **文件优先级取值非法**：qB 只接受 0 / 1 / 6 / 7
7. **批量设置优先级失败**：`/torrents/setPriority` 端点实际不存在，改用队列上移 / 下移 / 置顶 / 置底
8. **自动种子管理报 400**：参数名应为 `enable`
9. **批量加标签建出名为 `a|b` 的标签**：`tags` 须用逗号分隔（`hashes` 才用竖线）

### 界面与网络

10. **Tracker 崩溃**：数值字段为空时 Null 强转 int 报错，改为类型安全解析
11. **数据流量下全部连接超时**：根因是启用了局域网代理，流量下不可达；已实现代理自动回退直连
12. **种子详情页布局**：四个标签行等宽铺满，概览 / 文件 / Tracker / 用户各页行内对齐统一
13. **收藏红心与已下载勾错位**（ohos-v1.2.4）：移动端收藏红心从卡片右下角的大图标改为统计行内联小图标，排在下载状态之前，不再与已下载勾重叠
14. **滑动触发距离过长**（ohos-v1.2.8）：种子列表左右滑动需划过太长距离才生效，手势跟手性变差，已缩短触发距离
15. **标签识别不准**（ohos-v1.2.8）：标签连字符边界不统一导致「VR」等标签被误判为其他词的一部分，现统一边界并补全 VR 识别
16. **WebDAV 报错不可读**（ohos-v1.2.8）：配置或密码异常时只显示笼统失败，且 WebDAV 上传失败会静默回退到本地导出，让用户误以为已备份到云端；现改为明确抛出可读错误并交由调用方提示
17. **鸿蒙点外链只报错**（ohos-v1.2.9）：鸿蒙上唤起外部浏览器必然失败，原先只提示「请手动复制链接」，用户还得自己选中复制；现改为自动复制到剪贴板并明确提示
18. **流量下首个请求空等超时**（ohos-v1.2.11）：代理可达性原先只有「可达 / 不可达」两态，冷启动尚未探测时流量下首个请求会一直等到超时；现改为三态慢启动（未探测时按直连发起），探测失败进入 10 秒冷却后自动重探，连接超时统一为 10 秒
19. **导出备份点取消被当成保存成功**（ohos-v1.2.15）：鸿蒙侧保存选择器在用户点「取消」时仍把沙箱临时文件路径回给 Dart，页面提示「备份已成功导出」；旧版安全存储迁移的「迁移前先导出备份、取消即中止」保护也因此被绕过。现在取消一律返回 null，并清理弹框前写入的沙箱临时文件（部分系统版本以 `13900042` 报错取消的情况一并按取消处理）
20. **种子信息面板堆营销标签与长简介**（ohos-v1.2.16）：站点把「资源标签」「影片简介 / 内容简介」写进属性表，面板里既重复标题又与详情正文重叠，长简介还把其他属性挤出屏。现按关键词统一过滤（含繁体写法的「資源標籤 / 資源簡介」及各类简介变体），所有站点一条规则，不给单站加开关

### 站点适配（ohos-v1.2.13）

- hdarea 列表大小显示 0.00 GB：列序按真实 DOM 改到第 6 列，时间/做种/下载同步校正
- hdarea 站点没有封面：列表行自带 `data-full` 竖版海报，不再依赖详情页
- 种子详情「其他版本（关联资源）」多余行：代码只过滤了「其它版本」，与站点的「其他」一字之差导致漏过滤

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
- [修改记录（2026-09）](./docs/changelog/monthly/pt_mate_修改记录_2026-09.md)
- [英文原版介绍（归档）](./docs/archive/readme/README-EN.md) · [旧中文介绍（归档）](./docs/archive/readme/README-zh-CN.md)

## 许可

上游项目为 MIT License；本自用版沿用 [LICENSE](./LICENSE)。
