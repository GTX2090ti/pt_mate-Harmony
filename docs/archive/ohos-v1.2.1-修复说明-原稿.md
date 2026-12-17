# PT-Mate 鸿蒙版 ohos-v1.2.1（2.29.3+201）修复说明（原稿）

> **归档说明**：本文件是早期修复说明长文原稿，保留当时的验证与产物记录。整理后的现行版本见 [修复专题](../changelog/fixes/ohos-v1.2.1-备份导出修复.md)。

## 一句话

修复「导出备份失败、导入正常」：鸿蒙侧把形如 `[]` 的普通字符串偏好误判成列表回传给 Dart，导致备份链路在弹出保存文件对话框之前就崩溃。

## 用户可感知改动

- 🐛 修复：点击「导出备份」报 `导出备份失败: BackupException: 导出备份失败: type 'List<Object?>' is not a subtype of type 'String?'` 的问题。
- 🐛 修复：鸿蒙侧字符串列表偏好的存取方式，避免用 `getString()` 读取 JSON 配置时被误转成列表；同时兼容旧版本已降级存储的列表数据，读取行为对上层保持一致。

## 根因链

1. 导入备份时，WebDAV 配置历史 `webdav_config_history` 以 JSON **文本**（值可能是 `"[]"`）通过 `setString` 写入偏好。
2. 鸿蒙侧手写的 `shared_preferences` 实现（`ohos/entry/src/main/ets/plugins/SharedPreferencesOhos.ets`）在 `getAll` 里对**每一个**返回值跑了「内容形如 JSON 数组就还原成列表」的启发式。于是这条本来是字符串的配置被改写成原生 Array，经 StandardMethodCodec 回传成 Dart 的 `List<Object?>`。
   - `List<Object?>` 这个运行时类型就是平台通道解码的指纹，`jsonDecode` 产出的是 `List<dynamic>`，据此把嫌疑锁定在插件侧而不是 JSON 解析。
3. `shared_preferences` 2.5.6 的 `getString()` 是裸强转（`_preferenceCache[key] as String?`），拿到 `List<Object?>` 直接抛类型转换异常。
4. 备份链路 `BackupService._createBackupInCurrentEpoch()` 在组装备份内容时调用 `WebDAVService.loadConfigHistory()`，正好命中上述异常 → 导出在**打开保存对话框之前**就中止。
5. 「导入没问题」并非巧合：导入路径在选中文件之前完全不读这个键，所以不会触发强转。

## 修复方案（两层）

### 1. 权威层：ArkTS 插件不再靠内容形态猜

`SharedPreferencesOhos.ets`

- 列表降级存储时写入 `\u0001` 标记前缀，`restoreStringList` **只对有标记的值**做还原，普通字符串（哪怕内容就是 `[]`）原样回传。
- `setStringList` 写完数组后**回读校验**它真的是数组：部分系统版本的 `putSync` 不抛异常却静默把数组降级成字符串，那种情况下才走带标记的 JSON 文本降级路径。反过来，如果直接存 JSON 而不加标记，就会和业务自己 `setString` 的 JSON 集合混淆，后者被转成列表后 Dart 侧的 `getString` 必然崩溃。
- 保留对**无标记历史数据**的兼容还原（非空且元素全为字符串才认定为降级列表），旧设备上的存量数据不会被读坏。

### 2. 兜底层：Dart 侧读 JSON 配置不再强转

`lib/services/webdav_service.dart`

- 新增 `_readJsonPreference()`，走无强转的 `prefs.get()`，把 `String` 与 `List` 两种形态统一归一成 JSON 字符串。
- `loadConfig()` 与 `loadConfigHistory()` 改用它。即使平台侧将来再出现同类偏差，备份链路也只是形态归一，不会抛异常。

## 版本与产物

- `pubspec.yaml`：`2.29.3+201`
- 代码：`master` = `4db2f43`，标签 `ohos-v1.2.1`
- 未签名包：`PTMate-201-unsigned.hap`，35,251,038 字节
  - sha256 `e8ba1bd8faa01b89d2d82863a631f2bc384b453f75d91d3a258934aad4f96636`
- 签名包不上传 GitHub，由 HoKit 签名后装机使用。

## 验证

- 静态：`dart analyze lib/services/webdav_service.dart` → No issues found!
- 产物新鲜度（Dart 侧）：包内 `libapp.so` 的 head_sha 由 `ba44d53f5f10f08a` 变为 `c1fac81551ef1157`，与本次 AOT 输出一致；`module.json` 的 `versionCode=201`、`versionName=2.29.3`。
- 产物新鲜度（ArkTS 侧，与 Dart 独立校验）：包内 `ets/modules.abc` 含本轮新增的方法名 `parseStringArray`，且 `modules.abc` 的构建时间新于 `.ets` 源码修改时间 —— 只看 `libapp.so` 无法证明 ArkTS 改动进了包。
- 待真机复验：装上 201 后重跑一次「导出备份」，原报错点位于保存对话框弹出之前，成功即应直接出现保存路径选择。

## 影响面与风险

- 改动集中在鸿蒙专属的手写插件与 WebDAV 配置读取，不触碰其它平台的 `shared_preferences` 实现。
- 行为变化：以前「内容恰好是扁平字符串数组的 JSON 文本」会被转成列表（这就是 bug），现在保持字符串。真正用 `setStringList` 写入的值仍按列表回传，`getStringList()` 不受影响。
- 存量数据兼容：旧版无标记的降级列表值仍能被识别并还原，用户不需要清空数据或重导备份。
