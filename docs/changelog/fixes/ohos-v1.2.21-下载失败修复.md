# 鸿蒙端下载失败修复（相对地址 / NexusPHP 自定义站 404）

## 现象

开启「本地中转」后，部分站点下载种子的流程失败，前后出现两类报错：

```text
2.29.10+271：
下载失败: Exception: 下载地址不是 http(s) 直链（无法解析），无法本地中转；
磁力链接请关闭「本地中转」后重试

2.29.10+272/273 修复过程中：
下载失败: HttpException: HTTP 404 when downloading torrent file
```

涉及站点：kamept、pandapt 等 NexusPHP 自定义站（`index.php` 入口、默认 NexusPHPWeb 模板）。

## 根因

### 1. 相对 / 非常规地址被直接当作中转直链（272 修复）

下载地址有三个入口没有做规范化：

- 种子列表解析兜底直接用网页相对 `href`（`lib/services/api/torrent_extractor.dart`）；
- NexusPHP API 返回的 `download_url` 原样使用（`lib/services/api/nexusphp_adapter.dart`）；
- `ApiService.genDlToken` 对任意非空 URL 直接放行（`lib/services/api/api_service.dart`）。

相对地址经过 Transmission / ruTorrent（始终中转）或开启「本地中转」的 qBittorrent / Deluge
进入 `lib/services/downloader/torrent_file_downloader_mixin.dart` 后，`Uri.tryParse` 拿不到
http(s) scheme，于是报「下载地址不是 http(s) 直链（无法解析）」。

### 2. NexusPHP 自定义站空模板拼出伪地址（273 修复）

- kamept / pandapt 这类自定义 NexusPHP 站使用默认 NexusPHPWeb 模板，`downloadUrl` 为空；
  提取器把整行文本当成下载地址，补全后请求的是伪 URL，站点返回 404。
- 站点 `baseUrl` 带 `index.php` 入口时，相对链接会被拼成 `/index.php/download.php`，
  同样 404。

## 修复

- 新增 `lib/utils/download_url_utils.dart`：统一处理首尾空白与零宽字符、HTML 转义、重复 `##`
  前缀、大小写 `magnet`；相对地址、protocol-relative、`www` 地址按站点 `baseUrl` 补全；
  日志与错误信息中的敏感参数打码。
- 统一接入本地中转与各下载器：`torrent_file_downloader_mixin.dart`、qBittorrent、Deluge、
  ruTorrent、Transmission，以及 Web / NexusPHP 适配器。
- `downloadUrl` 为空时不再取整行文本，改为从行内提取站点自带的 `download.php` 链接，
  取不到就留空交给 `genDlToken` 流程。
- 修正带 `index.php` 入口的 `baseUrl` 拼接与绝对地址回写。
- 本地中转补充 `Referer` / `Accept`，Cookie 判定容忍 `www` 前缀。
- 下载失败诊断升级：错误信息附带打码后的最终 URL、状态码、Cookie / Referer 状态和重定向次数。

## 验证

- 新增 / 更新单测 51 项全部通过；下载器客户端 + Web / NexusPHP 适配器 + 免费中心 + 解析器
  回归 268 项通过（4 项无夹具跳过）。
- 改动文件 `dart analyze` 无 issue；全项目既有 183 个 error 均在
  `packages/flutter_inappwebview_ohos` 子模块 example，与本次改动无关。
- 真机 Mate 80 Pro：2.29.10+273 在 kamept / pandapt 上开启「本地中转」下载恢复正常，
  老板复测确认。

## 关联提交

- `43da638` fix: 修复相对/非常规下载地址被本地中转误杀
- `5e2f639` fix: 修复 NexusPHP 自定义站下载地址拼成 404 的问题
- `700c217` / `4649abf` chore(release): 版本 272 / 273
- 发布：`ohos-v1.2.21`（2.29.10+273）
