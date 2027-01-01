# PT-Mate Server

PT-Mate 应用的 Go 后端，提供版本更新检查、使用统计、设备活跃记录和管理看板。应用本身可以直接连接 PT 站点与下载器；该服务只负责更新与统计，不中转站点请求或种子数据。

## 功能

- `POST /api/v1/check-update`：检查更新，同时异步记录设备、平台、版本和活跃日期
- `POST /api/v1/github/version-update`：供发布流程写入 / 更新版本（必须配置共享密钥）
- 管理后台：版本管理、KPI、平台 / 版本分布、设备列表与 DAU 趋势
- PostgreSQL 持久化，Goose 迁移随服务启动自动执行，也可通过 CLI 手动执行
- 管理页面通过 `go:embed` 编译进二进制

## API

### 健康检查

`GET /health` → `{"status":"ok"}`

### 检查更新并上报统计

`POST /api/v1/check-update`

```json
{
  "device_id": "unknown_xxx",
  "platform": "unknown",
  "app_version": "2.29.8",
  "is_beta": false
}
```

- `device_id`、`platform`、`app_version` 必填；`is_beta` 可选，默认 `false`。`platform` 是客户端上报的平台字符串；当前鸿蒙端的设备识别可能上报 `unknown`。
- 非 beta 用户只会收到非 beta 的最新发布版本。
- 只有存在更新时才返回 `latest_version`、`release_notes`、`download_url`、`android_download_url`；无更新为 `{"has_update":false}`。
- Android 客户端在存在 `android_download_url` 时，响应中的 `download_url` 会使用直链 APK；其他平台使用通用 Release / 下载地址。

```json
{
  "has_update": true,
  "latest_version": "2.29.9",
  "release_notes": "修复与改进...",
  "download_url": "https://github.com/GTX2090ti/pt_mate-Harmony/releases/tag/ohos-v1.2.19"
}
```

空的可选 URL 字段在 JSON 中会省略（`omitempty`）。`windows_download_url` 和 `windows_sha256` 为可选字段，未配置时不会出现在响应中，供 Windows 客户端应用内更新使用。

### 发布版本更新

`POST /api/v1/github/version-update`

```json
{
  "version": "2.29.9",
  "release_notes": "发布说明...",
  "download_url": "https://github.com/.../releases/tag/...",
  "android_download_url": "https://github.com/.../releases/download/.../app.apk"
}
```

- **必须**配置 `GITHUB_WEBHOOK_SECRET`，并通过 `X-Webhook-Secret` 请求头或 `Authorization: Bearer <token>` 提供同一密钥；未配置时服务拒绝启动，运行时未带密钥返回 401。
- 不再接受 `?token=` 查询参数（会进入访问日志与 Referer），发布脚本请改用请求头。
- 版本号包含 `-`、`alpha`、`beta`、`rc`、`preview`、`pre` 时会自动标记为 beta。
- 该接口会把目标版本设为最新，并取消其他版本的 `is_latest` 标记。
- `windows_download_url` 和 `windows_sha256` 为可选字段；更新已存在的版本时，如果请求未携带这两个字段，将保留数据库中已有的 Windows 发布信息。

### 管理接口

- `POST /api/v1/admin/login`：以 `{"username":"...","password":"..."}` 换取 JWT。连续失败会触发限流（单 IP 15 分钟内 5 次、全局 20 次），返回 429 与 `Retry-After`。
- 其余 `/api/v1/admin/*` 接口使用 `Authorization: Bearer <token>`。
- 统计：`/stats/overview`、`/stats/platforms`、`/stats/versions`、`/stats/devices`、`/stats/trend/dau`。
- 版本：`GET /versions`、`POST /versions/:id`、`DELETE /versions/:id`（均位于 `/api/v1/admin` 下）。

## 环境变量

推荐在 `server/` 目录启动，并把配置写入 `server/.env`。程序会按当前工作目录依次尝试加载 `server/.env` 和 `.env`（`godotenv` 不覆盖已存在的环境变量）；从仓库根目录运行编译后的二进制时，还可以读取根目录 `.env`。可复制示例：

```bash
cp server/.env.example server/.env
```

| 变量 | 必填 / 默认 | 说明 |
| --- | --- | --- |
| `DB_HOST` | 服务运行时必填 | PostgreSQL 主机 |
| `DB_PORT` | 服务运行时必填，通常为 `5432` | PostgreSQL 端口 |
| `DB_USER` | 服务运行时必填 | 数据库用户 |
| `DB_PASSWORD` | 按数据库配置 | 数据库密码 |
| `DB_NAME` | 服务运行时必填 | 数据库名 |
| `DB_SSLMODE` | 默认 `disable` | PostgreSQL SSL 模式，生产环境按云数据库要求设置 |
| `DATABASE_URL` | 可选 | 完整 PostgreSQL DSN，**仅供 Goose 迁移使用**；设置后启动迁移和迁移 CLI 优先使用它。运行时 ORM 仍使用上面的 `DB_*`，因此只设置此项不足以启动服务 |
| `SERVER_ADDR` | 默认 `:8080` | HTTP 监听地址，例如 `:8080` 或 `127.0.0.1:8080` |
| `GITHUB_WEBHOOK_SECRET` | **必填** | 发布接口共享密钥；为空或仍是 `.env.example` 占位值时服务拒绝启动。运行时缺少、为占位值或错误的密钥返回 401 / 503 |
| `ADMIN_USERNAME` | **必填** | 管理员账号；不能是 `replace_with_*` 占位值，不能与示例默认值 `admin` / `change_me` 同时出现 |
| `ADMIN_PASSWORD` | **必填** | 管理员密码，至少 8 个字符，不能是示例默认值 `change_me` 或 `replace_with_*` 占位值 |
| `ADMIN_JWT_SECRET` | **必填** | JWT 签名密钥，至少 32 个字符，不能是示例默认值 `super_secret_key` 或 `replace_with_*` 占位值；建议 `openssl rand -hex 32` |
| `ADMIN_TOKEN_TTL_HOURS` | 默认 `168` | 登录有效期（小时）；非数字或小于等于 0 时回退到 168 |

启动时会先校验 `ADMIN_USERNAME`、`ADMIN_PASSWORD`、`ADMIN_JWT_SECRET`、`GITHUB_WEBHOOK_SECRET`：任一项缺失、仍是示例默认值/`.env.example` 占位值、只有空白字符或长度不足，服务都会直接退出并打印原因。`cp server/.env.example server/.env` 之后必须先替换这些占位值再启动。

监听端口使用 `SERVER_ADDR`，不要用 `PORT` 代替；`GIN_MODE` 由 Gin 自身识别，不属于业务代码读取的配置。当前路由未启用 CORS 中间件，`ALLOWED_ORIGINS` 不会生效。

## 初始化数据库

```sql
CREATE DATABASE ptmate_db;
CREATE USER ptmate WITH PASSWORD 'your_password';
GRANT ALL PRIVILEGES ON DATABASE ptmate_db TO ptmate;
```

运行时 ORM 使用 `DB_*`；如希望迁移使用独立的完整 DSN，可再设置 `DATABASE_URL`。首次启动服务会自动执行嵌入的 Goose 迁移；也可手动执行，详见 [migrations/README.md](./migrations/README.md)。

## 本地运行

```bash
cd server
go mod tidy
go test ./...
go run .
```

服务启动后：

- 健康检查：`http://localhost:8080/health`
- 管理登录：`http://localhost:8080/admin/login`
- 管理看板：`http://localhost:8080/admin`

## 部署

可部署到支持 Go 和 PostgreSQL 的云平台或自有服务器。生产环境至少应：

1. 设置强管理员密码与随机 JWT 密钥，设置 `GITHUB_WEBHOOK_SECRET`；
2. 使用 HTTPS 反向代理，并按实际域名 / 来源限制访问；
3. 为 PostgreSQL 配置最小权限、备份和合适的 `DB_SSLMODE`；
4. 通过 `SERVER_ADDR` 设置监听地址，由反向代理对外提供 HTTPS。

## 统计口径

- 设备与累计启动次数记录在 `app_statistics`；每日活跃记录在 `app_activity`，同一设备同一天只计一次。
- 趋势中的“今日 / 每日”按 UTC+8（Asia/Shanghai）自然日统计；时间戳字段使用 `TIMESTAMPTZ` 并以 UTC 存储，活跃日期 `seen_date` 使用 `DATE`。
- 管理看板支持 7 天 / 30 天 / 自定义范围；窗口设备数等指标以看板接口返回口径为准。
