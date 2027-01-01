# ohos-v2.6.01 (3.1.0+288)

## 287 → 288 更新说明

### 藏宝阁封面 / 详情接口兼容（上游 PR #171）

- 站点模板新增 `adapterOptions`：M-Team 默认详情请求保持 multipart，藏宝阁使用 JSON 详情请求与 `imageBaseUrl`
- M-Team 详情接口按站点配置选择 JSON / multipart 编码；`imageList` 中的相对封面按 `imageBaseUrl` 解析
- 普通 M-Team 站点默认行为不变，旧站点配置无需迁移

### 安全加固

- 管理后台启动校验拒绝 `.env.example` 占位值、纯空白密码 / 密钥及默认密码；缺失配置直接退出
- 登录限流按 TCP 连接来源 `RemoteAddr` 统计，忽略可伪造的 `X-Forwarded-For`；跟踪表达到上限时淘汰最旧条目
- 版本发布接口强制要求 `GITHUB_WEBHOOK_SECRET`，拒绝占位密钥并移除 `?token=` 查询参数鉴权
- Web 调试服务增加访问令牌鉴权：默认仅监听 `127.0.0.1`，局域网访问需在设置页单独确认；令牌通过 `#fragment` 引导并存入同源 Cookie / `X-Debug-Token` 请求头，API 不再接受查询参数令牌
- 设置页重进时同步 Web 调试实际监听状态，关闭服务后恢复仅本机；下载异常与落盘日志统一脱敏

### 日志性能优化

- `/api/logs`、`/api/logs/raw` 跳过已脱敏内存日志的二次脱敏；3000 行日志下接口耗时从 103–116ms 降至约 9ms
- `/api/logs` 支持 `since` 增量游标，日志页每 2 秒轮询响应体从 369KB 降至 148B
- 单行日志超过 4096 字符先截断再脱敏，20KB 超长行处理从 6.7ms 降至 1.7ms
- 脱敏前增加敏感关键字快速预检，普通日志行平均耗时从 19.6µs 降至 7.6µs

### 验证

- `flutter analyze lib test`：无 error / warning
- 日志脱敏、Web 调试鉴权与增量接口、设置页、下载器等 Flutter 测试通过
- `scripts/build_hap.sh` 构建成功，产物 `PTMate-288-unsigned.hap`

## 安装

- 未签名 HAP：`PTMate-288-unsigned.hap`（安装前请自行签名）
- 校验：`PTMate-288-unsigned.hap.sha256`

## 关联提交

- `746d7ff` merge: 合并上游 PR #171（藏宝阁封面/详情接口兼容）并完成鸿蒙适配
- `3ca13cb` fix(security): 加固管理后台与 Web 调试鉴权
- `e07ddd6` perf: 优化日志脱敏与 Web 日志接口增量返回
- `009aa4e` chore: 版本升至 3.1.0+288
