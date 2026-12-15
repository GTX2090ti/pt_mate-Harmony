# 数据库迁移

本目录包含由 [Goose](https://github.com/pressly/goose) 管理的 PostgreSQL 迁移。SQL 文件和 `embed.go` 会被嵌入服务端二进制，因此部署 / 运行迁移时不依赖仓库中的松散 SQL 文件路径。

服务启动时会自动执行 `goose.Up`。需要手动检查、回滚或重演迁移时，可使用下面的 CLI。

## 配置

在 `server/.env` 或进程环境中配置：

- `DATABASE_URL`：完整 PostgreSQL DSN，设置后优先使用；
- 或 `DB_HOST`、`DB_PORT`、`DB_USER`、`DB_PASSWORD`、`DB_NAME`、`DB_SSLMODE`。

程序会相对当前工作目录依次尝试加载 `server/.env` 和 `.env`，文件不存在时跳过。按下文从 `server/` 目录运行时，把配置写入 `server/.env`（即当前目录的 `.env`）即可。

## 命令

由于 Go module 位于 `server/go.mod`，请先进入 `server/`：

```bash
cd server

go run ./cmd/migrate status   # 查看迁移状态
go run ./cmd/migrate up       # 应用全部未执行迁移
go run ./cmd/migrate down     # 回滚最近一个迁移
go run ./cmd/migrate redo     # 回滚并重新执行最近一个迁移
go run ./cmd/migrate reset    # 回滚全部迁移（危险）

go run ./cmd/migrate up-to 0003   # 升级到指定版本
go run ./cmd/migrate down-to 0002 # 回滚到指定版本
```

`reset`、`down`、`down-to` 会修改或删除数据库结构，执行前请备份并确认目标环境。

## 时间字段约定

- 时间戳字段使用 `TIMESTAMPTZ`，数据库连接与会话使用 UTC。
- 早期 `TIMESTAMP` 字段已通过 `AT TIME ZONE` 转换为 `TIMESTAMPTZ`。
- `app_activity.seen_date` 是按 UTC+8 统计的活跃自然日，使用 `DATE`；具体统计口径见 [server/README.md](../README.md#统计口径)。
