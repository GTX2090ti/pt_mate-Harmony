# ohos-v1.2.21 (2.29.10+273)

## 272 → 273 更新说明

### 下载链路修复

- 新增统一的下载地址规范化工具：处理首尾空白 / 零宽字符、HTML 转义、重复 `##` 前缀、
  大小写 magnet；相对地址、protocol-relative、www 地址按站点 `baseUrl` 补全
- 修复相对 / 非常规地址被本地中转误杀，报「下载地址不是 http(s) 直链（无法解析）」：
  qBittorrent / Deluge / ruTorrent / Transmission 及 Web / NexusPHP 适配器统一接入
- 修复 NexusPHP 自定义站（如 kamept、pandapt）下载 404：默认模板 `downloadUrl` 为空时
  不再把整行文本当下载地址，改为从行内提取站点自带 `download.php` 链接；
  修正带 `index.php` 入口的 `baseUrl` 拼接
- 本地中转补充 Referer / Accept，Cookie 判定容忍 www 前缀
- 下载失败诊断升级：错误信息带打码后的最终 URL、状态码、Cookie / Referer 状态和重定向次数

### 验证

- 新增 / 更新单测 51 项全部通过；下载器客户端 + Web / NexusPHP 适配器 + 免费中心 +
  解析器回归 268 项通过
- 真机（Mate 80 Pro）实测 kamept / pandapt 本地中转下载恢复正常

## 安装

- 未签名 HAP：`PTMate-273-unsigned.hap`（安装前请自行签名）
- 校验：`PTMate-273-unsigned.hap.sha256`

## 关联提交

- `43da638` fix: 修复相对/非常规下载地址被本地中转误杀
- `5e2f639` fix: 修复 NexusPHP 自定义站下载地址拼成 404 的问题
- `700c217` / `4649abf` chore(release): 版本 272 / 273
