# PT-Mate 鸿蒙版 ohos-v1.2.1（2.29.3+201）

本版本仅修复一个问题。

## 🐛 修复

- 修复点击「导出备份」失败、提示 `type 'List<Object?>' is not a subtype of type 'String?'` 的问题（导入备份不受影响）。
- 修复鸿蒙侧字符串列表配置的存取方式，避免 JSON 配置被错误识别；旧数据无需清理或重导即可继续读取。

## 📦 安装

下载 `PTMate-201-unsigned.hap`（未签名，需用 HoKit 签名后安装）。

- 版本：`2.29.3+201`，对应提交 `4db2f43`
- sha256：`e8ba1bd8faa01b89d2d82863a631f2bc384b453f75d91d3a258934aad4f96636`

详细技术分析见 [ohos-v1.2.1 备份导出修复专题](../fixes/ohos-v1.2.1-备份导出修复.md)。
