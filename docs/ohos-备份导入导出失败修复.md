# 鸿蒙端备份导入/导出失败修复

## 现象

「备份与恢复」页的**导出备份**与**导入备份**在鸿蒙端都直接失败：

```
BackupException: 导出备份失败: UnimplementedError: saveFile() has not been implemented.
BackupException: 导入备份失败: UnimplementedError: pickFiles() has not been implemented.
```

同一批代码在 Android / iOS / 桌面端正常。

## 根因

`file_picker_ohos`（本仓库自带的鸿蒙端联邦式实现）只写在了 `pubspec.yaml` 的
`dependency_overrides` 里，**没有**出现在 `dependencies` 里。

flutter 的插件发现（`flutter_tools` 的 `findPlugins` → `computeTransitiveDependencies`）
只遍历应用 `dependencies` 声明出的依赖图；只存在于 `dependency_overrides` 的本地包
不在依赖图里，因此：

1. `file_picker_ohos` 不会被写进 `.dart_tool/flutter_build/dart_plugin_registrant.dart`，
   `FilePickerOhos.registerWith()` 永远不会被调用；
2. `FilePickerPlatform.instance` 停留在 `file_picker_platform_interface` 的默认实现
   `MethodChannelFilePicker`。在 4.3.0 里这个类只剩两个通道字段，**不再含任何方法体**，
   方法实现都下沉到了各平台包（`android_file_picker` / `file_picker_darwin` / …）；
3. 于是 `FilePicker.pickFile()` / `pickFiles()` / `saveFile()` 全部落到基类的
   `throw UnimplementedError(...)`。

ArkTS 侧的 `FilePickerOhos.ets`（`ManualPluginRegistrant` 里手工注册的原生插件）
其实是好的，只是 Dart 侧从来没被接上。

### 这是一次回归

- `2323514`（同步上游 v2.29.2）之前，`packages/file_picker_ohos/` 里放的是
  **file_picker 10.3.10 的完整本地副本**，包名就叫 `file_picker`，并且：

  ```yaml
  dependencies:
    file_picker: ^10.3.0
  dependency_overrides:
    file_picker:
      path: packages/file_picker_ohos
  ```

  它是 direct main 依赖，插件发现能看到它；而且它的 pubspec 里显式声明了
  `ohos: dartPluginClass: FilePickerIO`，注册器因此生成了 ohos 分支。
  （那份 pubspec 里当时就写着同一段结论：「该注册器只会为 pubspec 中显式声明了
  对应平台（且带 dartPluginClass）的插件生成注册分支」。）

- `2323514` 起改用上游联邦式 `file_picker` 13.4.1，本地实现被改写成
  `file_picker_ohos`（`implements: file_picker`），并**只**放进了
  `dependency_overrides`。插件发现再也看不到它 → 鸿蒙端文件选择整体失效。

受影响的除了备份，还包括 `lib/services/local_download_service.dart` 里
「保存种子文件」用的 `FilePicker.saveFile()`。

## 修复

### 1. `pubspec.yaml`：把 `file_picker_ohos` 写进 `dependencies`

```yaml
dependencies:
  file_picker: ^13.4.1
  file_picker_ohos:
    path: packages/file_picker_ohos
```

`dependency_overrides` 里的同名条目保留（指向同一个本地包），并补了注释说明
「光有 override 不够」。

效果（已用 `flutter pub get` + 生成的注册器核对）：

- `.flutter-plugins-dependencies` 的 `ohos` 列表由
  `[flutter_inappwebview_ohos]` 变为 `[file_picker_ohos, flutter_inappwebview_ohos]`；
- `dart_plugin_registrant.dart` 的 ohos 分支新增

  ```dart
  file_picker_ohos.FilePickerOhos.registerWith();
  ```

  `FilePickerPlatform.instance` 从此指向 `FilePickerOhos`。

### 2. `lib/services/backup_service.dart`：把上游被合并丢掉的那部分补回来

上游 `a46896e`（更新 Flutter 依赖并适配文件选择器 API）把导入改成了
`FilePicker.pickFile()` + `PlatformFile.readAsBytes()`，并用
`file_picker_utils.dart` 的 `filePickerLocation()` 处理保存位置（保住 Android 的
`content://` URI）。本仓库在几次同步上游的合并里只带了测试和工具文件，没带实现，
于是：

- `importBackup()` 退回 `FilePicker.pickFiles()` + `File(path).readAsString()`：
  Android SAF 返回的 `content://` 文档没有可读路径，导入拿不到内容；
- `exportBackup()` / `exportLegacyMigrationBackup()` / `exportBackupWithWebDAV()`
  退回 `uri.toFilePath()`，`filePickerLocation()` 变成了没人调用的孤儿。

本次按上游实现回填，并保留了本仓库的鸿蒙加固（分步日志、类型防御等）。

## 验证

- `flutter pub get` 后生成的 `dart_plugin_registrant.dart` 确认包含
  `file_picker_ohos.FilePickerOhos.registerWith()`（修复前没有）。
- `dart analyze lib/services/backup_service.dart` → No issues found!；
  全量 `flutter analyze` 除 vendored 的 `packages/flutter_inappwebview_ohos/dev_packages/`
  （其 dev 依赖未安装，与本次改动无关）外无 error。
- `flutter test test/services/backup_file_picker_test.dart`：
  修复前 3 个用例失败（`pickFiles()` has not been implemented 等），修复后只剩
  1 个失败——`saved file locations retain spaces and Unicode in local paths`。
  该用例在 Windows 上必然失败（`Uri.file('/tmp/...').toFilePath()` 会转成反斜杠），
  上游 `master` 的同一份代码与用例在 Windows 上同样失败，属既有的跨平台用例问题，
  与本次修复无关。
- 新增回归护栏：
  - `test/services/backup_file_picker_registration_test.dart`：断言
    `file_picker_ohos` 必须出现在 `dependencies` 里（防止再次被降级成
    仅 override），并校验它仍是本地 path 包；
  - `test/services/backup_ohos_file_picker_test.dart`：用 mock 的
    `miguelruivo.flutter.plugins.filepicker` 通道驱动 `FilePickerOhos`，
    覆盖「从沙箱文件导入备份」「取消导入」「导出并返回写入位置」。

## 已知遗留

- 鸿蒙端导出成功后，界面提示的路径是**应用沙箱路径**
  （`/data/storage/el2/base/haps/entry/files/backup_v1.4.0_....json`），
  而不是用户在系统「保存文件」对话框里选的位置——文件本身确实已经拷到用户选的位置，
  这只是提示路径不对。根因是 ArkTS 侧 `saveFile` 返回的是沙箱路径（为了让
  `dart:io` 能读到文件）。彻底修需要改通道协议（同时返回用户位置 URI 与沙箱路径），
  涉及原生改动，未在本次一并处理。
- `saved file locations retain spaces and Unicode in local paths` 用例在 Windows 上
  失败，见上。
