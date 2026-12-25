# ohos-v2.5.01 (3.0.1+286)

## 285 → 286 更新说明

### 种子详情页支持文字自由选中复制

- 种子详情页主体（详情 / 种子信息两个标签页）用 `SelectionArea` 包裹：标题、副标题、标签与统计、
  HTML / BBCode 简介、AniDB 信息、种子信息元数据、评论内容等均可长按 / 拖选并系统复制
- 操作按钮区域使用 `SelectionContainer.disabled` 排除，原有「复制链接」入口保持不变

### 鸿蒙 App 内网页登录 Cookie 修复

- 修复鸿蒙网页登录后 Cookie 清洗与清理时序问题，统一定义 Cookie 清洗工具
- ArkTS 侧 `throw` 统一转为 `Error` 类型，通过鸿蒙编译

### 验证

- `flutter analyze --no-pub`：No issues found
- 详情页选择复制相关测试 11 项 + 详情相关 44 项全部通过；网页登录 / Cookie 同步相关测试通过
- `scripts/build_hap.sh --no-archive` 构建成功，产物 `PTMate-286-unsigned.hap`

## 安装

- 未签名 HAP：`PTMate-286-unsigned.hap`（安装前请自行签名）
- 校验：`PTMate-286-unsigned.hap.sha256`

## 关联提交

- `15e0ddc` fix: 修复鸿蒙网页登录 Cookie 清洗与清理时序
- `5feb833` chore: 版本升至 3.0.1+286
- `58368fd` fix: ArkTS throw 统一转为 Error 类型以通过鸿蒙编译
- `60a6272` feat: 种子详情页支持文字自由选中复制
