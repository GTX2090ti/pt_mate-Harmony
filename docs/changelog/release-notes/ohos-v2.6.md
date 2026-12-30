# ohos-v2.6 (3.1.0+287)

## 286 → 287 更新说明

### 同步上游 v3.1.0

- 种子详情页操作按钮改为右下角悬浮操作（评论 / 收藏 / 下载），随页面纵向滚动方向自动收起与恢复
- 封面画廊复用列表中已加载的封面原图，打开画廊不再重复加载小图
- 藏宝阁升级新接口：旧版 `cangbao.ge` 配置自动迁移为新版 M-Team 接口，清空旧协议凭据并保留站点 ID / 外观 / 偏好，标记为待重新授权；首页、站点选择、聚合搜索、健康检查与适配器访问均暂停，提示重新配置 API Token
- 服务端版本发布接口新增可选 Windows 字段（`windows_download_url` / `windows_sha256`，迁移 `0006`）
- 同步上游 `cbg.json` 新模板（新接口地址、M-Team 协议、综合 / 电影 / 电视分类）

### 鸿蒙适配与自用改动

- 详情页接入 `PigeonFloatingActions`，保留四标签、AniDB 卡片、全屏骨架屏、外挂字幕探测、复制详情链接与「不内联加载站点网页」策略
- 首页保留自用筛选胶囊等分布局、页头搜索 / 排序工具栏与既有搜索 / 切换站点悬浮按钮，不采用上游首页工具栏移除方案
- 不引入上游 Windows 应用内更新链路、`release.yml`、`altsource/AltSource.json` 与平台目录
- 新增文件中的 `material_ui` 导入改回 `package:flutter/material.dart`
- 等待重新授权的藏宝阁配置不再被本地站点模板能力同步覆盖，保留迁移后的用户设置

### 验证

- `flutter analyze lib test`：无 error / warning
- 详情页、首页、CBG 迁移、封面复用、文字自由选中复制相关 Flutter 测试通过
- `scripts/build_hap.sh` 构建成功，产物 `PTMate-287-unsigned.hap`

## 安装

- 未签名 HAP：`PTMate-287-unsigned.hap`（安装前请自行签名）
- 校验：`PTMate-287-unsigned.hap.sha256`

## 关联提交

- `68aa132` merge: 合并上游 v3.1.0（悬浮操作、CBG 新接口迁移、封面复用）并完成鸿蒙适配
