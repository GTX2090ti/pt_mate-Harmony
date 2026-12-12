# 状态快照 · 2026-12-05 17:30

## ohos-v1.2.13（2.29.9+258）— 已发布完成

| 项 | 状态 | 证据 |
|---|---|---|
| 版本号同步 | 完成 | pubspec 2.29.9+258，ohos/local.properties versionCode=258 |
| README 更新 | 完成 | README.md 第 5 行：当前版本 ohos-v1.2.13（2.29.9+258） |
| master 合回 + 推送 | 完成 | origin/master = e685847（清理临时文件提交在其后） |
| tag | 完成 | ohos-v1.2.13 → c562ba6（merge: sync/upstream-2.29.9 合并回 master） |
| Release | 完成 | 2026-12-05 17:20:38 +08:00 发布，非 draft、非 prerelease |
| 资产 | 完成 | PTMate-258-unsigned.hap（38,076,174 B，sha256 3d664d3c…a315）+ .sha256 |
| 本地 HAP | 完成 | hap/PTMate-258-unsigned.hap + PTTMate-258-signed.hap（38,426,450 B） |

Release 页：https://github.com/GTX2090ti/pt_mate-Harmony/releases/tag/ohos-v1.2.13

## 真机已验证
- hdarea 列表封面（行内 data-full 竖版海报）
- hdarea 列表大小：11.66 / 2.42 / 1.38 / 3.14 GB（第 6 列修正后）
- 种子详情页 WebView 正常（flutter_inappwebview 6.1.5-ohos-1.0.2）

## 尚未验证
- App 内 hdarea 登录页
- U2（U2 站点）列表抽查
- hdfans / mteam 列表抽查
- inappwebview 1.0.2 的软键盘与返回键历史行为

## 遗留
- 工作区有约 90 个未跟踪临时文件（_*.txt、_*.jpeg、.tmp_* 等），尚未删除，不影响仓库
- ohos/hvigorw.bat 有本地修改未提交（工具链切 3.44.9 时留下的）