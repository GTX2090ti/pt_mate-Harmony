import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../models/app_models.dart';
import '../utils/backup_crypto.dart';
import '../utils/backup_migrators.dart';
import '../utils/file_picker_utils.dart';
import 'downloader/downloader_config.dart';
import 'storage/storage_service.dart';
import 'webdav_service.dart';

// 备份版本管理
class BackupVersion {
  static const String current = '1.4.0';

  static bool isCompatible(String version) {
    // 支持的版本列表
    const supportedVersions = ['1.0.0', '1.1.0', '1.2.0', '1.3.0', '1.4.0'];
    return supportedVersions.contains(version);
  }

  static int compare(String version1, String version2) {
    final v1Parts = version1.split('.').map(int.parse).toList();
    final v2Parts = version2.split('.').map(int.parse).toList();

    for (int i = 0; i < 3; i++) {
      final v1Part = i < v1Parts.length ? v1Parts[i] : 0;
      final v2Part = i < v2Parts.length ? v2Parts[i] : 0;

      if (v1Part < v2Part) return -1;
      if (v1Part > v2Part) return 1;
    }

    return 0;
  }
}

// 备份数据结构
class BackupData {
  final String version;
  final DateTime timestamp;
  final String appVersion;
  final Map<String, dynamic> data;

  const BackupData({
    required this.version,
    required this.timestamp,
    required this.appVersion,
    required this.data,
  });

  Map<String, dynamic> toJson() => {
    'version': version,
    'timestamp': timestamp.toIso8601String(),
    'appVersion': appVersion,
    'data': data,
  };

  factory BackupData.fromJson(Map<String, dynamic> json) {
    return BackupData(
      version: json['version'] as String? ?? '1.0.0',
      timestamp: DateTime.parse(json['timestamp'] as String),
      appVersion: json['appVersion'] as String? ?? 'unknown',
      data: json['data'] as Map<String, dynamic>,
    );
  }
}

// 数据迁移器接口
abstract class DataMigrator {
  String get fromVersion;
  String get toVersion;
  Map<String, dynamic> migrate(Map<String, dynamic> data);
}

// 备份服务
class BackupService {
  static const String _backupFilePrefix = 'backup_v';
  static const String _backupFileExtension = '.json';

  final StorageService _storageService;
  final WebDAVService _webdavService;

  BackupService(this._storageService) : _webdavService = WebDAVService.instance;

  Future<_PreparedBackupFile> _prepareBackupFile({
    String? encryptionPassword,
  }) => _storageService.runWithCurrentSecureStorageOperation((
    epoch,
  ) async {
    final backup = await _createBackupInCurrentEpoch();
    final timestamp = backup.timestamp.toIso8601String().replaceAll(':', '-');
    final fileName =
        '$_backupFilePrefix${backup.version}_$timestamp$_backupFileExtension';
    final plaintext = jsonEncode(backup.toJson());
    final backupContent =
        encryptionPassword != null && encryptionPassword.isNotEmpty
        ? BackupCipher.encrypt(plaintext, encryptionPassword)
        : plaintext;

    return _PreparedBackupFile(
      fileName: fileName,
      content: backupContent,
      secureStorageEpoch: epoch,
    );
  });

  // 创建备份
  Future<BackupData> createBackup() =>
      _storageService.runWithCurrentSecureStorageOperation(
        (_) => _createBackupInCurrentEpoch(),
      );

  Future<BackupData> _createBackupInCurrentEpoch() async {
    final data = <String, dynamic>{};

    // [移植适配-OHOS] 分步日志：导出曾出现「静默失败」——异常只在 UI 弹出，
    // 应用日志里查不到任何记录，无法定位。这里在每个收集阶段打点，
    // 失败时看最后一条「备份收集」日志即可锁定阶段。
    void step(String name) => debugPrint('📤 备份收集: $name 完成');

    // [移植适配-OHOS] 类型防御：SharedPreferences 里的列表项若被写成其它类型
    // （历史上 ohos 侧把列表 JSON.stringify 后以字符串存储），getStringList()
    // 会抛「type 'String' is not a subtype of type 'List<dynamic>?'」并中断
    // 整条导出链路。单个偏好项不可读不应让备份整体失败，这里降级为空列表。
    Future<List<String>> safeList(
      String label,
      Future<List<String>> Function() loader,
    ) async {
      try {
        return await loader();
      } catch (e) {
        debugPrint('⚠️ 备份收集: $label 读取失败，降级为空列表: $e');
        return <String>[];
      }
    }

    // 获取应用版本信息
    // [移植适配-OHOS] package_info_plus 无原生实现时，getAll() 会拿到空回包，
    // 在 `map!` 处抛 Null check 异常，直接把整个备份创建链路打断。
    // 版本号属于纯元数据，取不到不应影响备份可用性，故降级为 unknown。
    String appVersion = 'unknown';
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      appVersion = packageInfo.version;
    } catch (e) {
      debugPrint('⚠️ 读取应用版本信息失败，备份元数据降级为 unknown: $e');
    }
    step('appVersion($appVersion)');

    // 收集站点配置
    final siteConfigs = await _storageService.loadSiteConfigs(
      includeApiKeys: true,
    );
    data['siteConfigs'] = siteConfigs.map((config) => config.toJson()).toList();
    step('siteConfigs(${siteConfigs.length})');

    // 收集当前激活的站点ID
    final activeSiteId = await _storageService.getActiveSiteId();
    data['activeSiteId'] = activeSiteId;
    step('activeSiteId');

    // 收集下载器配置
    final downloaderConfigs = await _storageService.loadDownloaderConfigs();
    data['downloaderConfigs'] = downloaderConfigs;
    step('downloaderConfigs(${downloaderConfigs.length})');

    // 收集默认下载器ID
    final defaultDownloaderId = await _storageService.loadDefaultDownloaderId();
    data['defaultDownloaderId'] = defaultDownloaderId;

    // 收集下载器密码
    final downloaderPasswords = <String, String>{};
    for (final config in downloaderConfigs) {
      // [移植适配-OHOS] 防御：某些历史/导入数据中 config['id'] 可能是
      // 非 String 类型（曾报 type 'List<Object?>' is not a subtype of
      // type 'String?'）。单个条目不合法不应让整个备份失败。
      final rawId = config['id'];
      final configId = rawId is String ? rawId : null;
      // ignore: avoid_print
      print('📤 备份收集: downloaderConfig id 类型=${rawId.runtimeType}');
      if (configId != null) {
        final password = await _storageService.loadDownloaderPassword(configId);
        if (password != null && password.isNotEmpty) {
          downloaderPasswords[configId] = password;
        }
      }
    }
    data['downloaderPasswords'] = downloaderPasswords;
    step('downloaderPasswords(${downloaderPasswords.length})');

    // 收集用户偏好设置
    data['userPreferences'] = <String, dynamic>{
      'followSystemDark': await _storageService.loadFollowSystemDark(),
      'themeMode': await _storageService.loadThemeMode() ?? 'sunny',
      'autoLoadImages': await _storageService.loadAutoLoadImages(),
      'torrentSwipeMode': (await _storageService.loadTorrentSwipeMode()).name,
      'defaultDownloadSettings': {
        'category': await _storageService.loadDefaultDownloadCategory(),
        'tags': await safeList(
          'defaultDownloadTags',
          _storageService.loadDefaultDownloadTags,
        ),
        'autoAddSiteTag': await _storageService.loadAutoAddSiteTag(),
        'savePath': await _storageService.loadDefaultDownloadSavePath(),
      },
      'proxy': {
        'enabled': await _storageService.loadProxyEnabled(),
        'host': await _storageService.loadProxyHost(),
        'port': await _storageService.loadProxyPort(),
        'username': await _storageService.loadProxyUsername(),
        'password': await _storageService.loadProxyPassword(),
        'bypassLan': await _storageService.loadProxyBypassLan(),
        'bypassRules': await safeList(
          'proxyBypassRules',
          _storageService.loadProxyBypassRules,
        ),
      },
    };
    step('userPreferences');

    // 收集下载器的分类和标签缓存
    final downloaderCategoriesCache = <String, List<String>>{};
    final downloaderTagsCache = <String, List<String>>{};
    for (final config in downloaderConfigs) {
      final rawId = config['id'];
      final configId = rawId is String ? rawId : null;
      if (configId != null) {
        downloaderCategoriesCache[configId] = await safeList(
          'downloaderCategories($configId)',
          () => _storageService.loadDownloaderCategories(configId),
        );
        downloaderTagsCache[configId] = await safeList(
          'downloaderTags($configId)',
          () => _storageService.loadDownloaderTags(configId),
        );
      }
    }
    data['downloaderCategoriesCache'] = downloaderCategoriesCache;
    data['downloaderTagsCache'] = downloaderTagsCache;
    step('downloaderCaches');

    // 收集聚合搜索设置
    final aggregateSearchSettings = await _storageService
        .loadAggregateSearchSettings();
    data['aggregateSearchSettings'] = aggregateSearchSettings.toJson();
    step('aggregateSearchSettings');

    // 收集 Cookie Cloud 配置
    final cookieCloudConfig = await _storageService.loadCookieCloudConfig();
    data['cookieCloudConfig'] = cookieCloudConfig.toJson();
    step('cookieCloudConfig');

    // 序列化：这一步最容易暴露「某字段不是可编码类型」的问题
    final encoded = jsonEncode(backup0(data));
    step('jsonEncode(${encoded.length} bytes)');

    data['deviceId'] = await _storageService.loadDeviceId();
    final webdavConfig = await _webdavService.loadConfig();
    final webdavHistory = await _webdavService.loadConfigHistory();
    data['webdavConfig'] = webdavConfig?.toJson();
    data['webdavConfigHistory'] = webdavHistory
        .map((config) => config.toJson())
        .toList();
    final webdavPasswords = <String, String>{};
    for (final config in <WebDAVConfig>{?webdavConfig, ...webdavHistory}) {
      final password = await _storageService.loadWebDAVPassword(config.id);
      if (password != null && password.isNotEmpty) {
        webdavPasswords[config.id] = password;
      }
    }
    data['webdavPasswords'] = webdavPasswords;

    return BackupData(
      version: BackupVersion.current,
      timestamp: DateTime.now(),
      appVersion: appVersion,
      data: data,
    );
  }

  /// 辅助：在打点用 data 上做一次完整序列化探测。
  /// 与 BackupData.toJson 的差异只在 version/timestamp/appVersion 三个
  /// 纯文本字段，编码行为一致。
  static String backup0(Map<String, dynamic> data) =>
      jsonEncode({'data': data});

  // 导出备份到文件
  Future<String?> exportBackup({
    void Function(String message)? onProgress,
    String? encryptionPassword,
  }) async {
    try {
      onProgress?.call('正在创建备份...');
      final prepared = await _prepareBackupFile(
        encryptionPassword: encryptionPassword,
      );
      _storageService.requireSecureStorageOperationEpoch(
        prepared.secureStorageEpoch,
      );

      String? result;
      if (defaultTargetPlatform == TargetPlatform.linux) {
        onProgress?.call('请选择导出位置...');
        final initialDirectory =
            (await getDownloadsDirectory())?.path ??
            Platform.environment['HOME'] ??
            Directory.current.path;
        final savedUri = await FilePicker.saveFile(
          dialogTitle: '导出备份文件',
          fileName: prepared.fileName,
          initialDirectory: initialDirectory,
          bytes: Uint8List.fromList(utf8.encode(prepared.content)),
        );
        result = savedUri == null ? null : filePickerLocation(savedUri);

        if (result != null) {
          _storageService.requireSecureStorageOperationEpoch(
            prepared.secureStorageEpoch,
          );
          final file = File(result);
          await file.writeAsString(prepared.content);
        }
      } else {
        onProgress?.call('正在导出备份...');
        // [移植适配-OHOS] release 下 debugPrint 不输出，改用 print 保证 hilog 可见
        // ignore: avoid_print
        print('📤 备份导出: 调用 FilePicker.saveFile (fileName=${prepared.fileName})');
        final savedUri = await FilePicker.saveFile(
          dialogTitle: '导出备份文件',
          fileName: prepared.fileName,
          bytes: Uint8List.fromList(utf8.encode(prepared.content)),
        );
        result = savedUri == null ? null : filePickerLocation(savedUri);
        debugPrint('📤 备份导出: FilePicker.saveFile 返回=$result');
      }

      return result;
    } on SecureStorageUnavailableException catch (e) {
      // [移植适配-OHOS] 之前静默抛出，应用日志毫无痕迹，无法定位。
      debugPrint('⛔ 导出备份失败(secure storage): $e');
      debugPrint(StackTrace.current.toString());
      rethrow;
    } catch (e, st) {
      // [移植适配-OHOS] release 下 debugPrint 不输出，改用 print 保证 hilog 可见
      // ignore: avoid_print
      print('⛔ 导出备份失败: $e');
      // ignore: avoid_print
      print(st.toString());
      throw BackupException('导出备份失败: $e');
    }
  }

  Future<LegacyMigrationBackupExport?> exportLegacyMigrationBackup(
    Map<String, String> legacyValues, {
    void Function(String message)? onProgress,
  }) async {
    try {
      onProgress?.call('正在读取并校验旧安全数据...');
      final backup = await _storageService.runWithLegacySecureValues(
        legacyValues,
        _createBackupInCurrentEpoch,
      );
      final timestamp = backup.timestamp.toIso8601String().replaceAll(':', '-');
      final fileName =
          '$_backupFilePrefix${backup.version}_$timestamp$_backupFileExtension';
      final content = jsonEncode(backup.toJson());
      // Serialize and parse once before showing the destructive migration
      // action. This rejects incomplete or structurally invalid snapshots.
      BackupData.fromJson(jsonDecode(content) as Map<String, dynamic>);
      onProgress?.call('请选择本地备份保存位置...');
      final savedUri = await FilePicker.saveFile(
        dialogTitle: '迁移前导出安全备份',
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(content)),
      );
      if (savedUri == null) return null;
      return LegacyMigrationBackupExport(
        path: filePickerLocation(savedUri),
        backup: backup,
      );
    } on SecureStorageUnavailableException {
      rethrow;
    } catch (error) {
      throw BackupException('迁移备份导出失败: $error');
    }
  }

  // 从文件导入备份
  Future<BackupData?> importBackup({
    Future<String?> Function()? requestPassword,
  }) async {
    try {
      final result = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
        dialogTitle: '选择备份文件',
      );

      if (result != null) {
        // 用 PlatformFile 自身的读取通道，而不是拼本地路径：Android 的
        // SAF 文档返回的是 content:// URI，没有可读的文件路径；鸿蒙侧
        // 实现的 OhosPlatformFile 则落到沙箱真实路径，两边都能读。
        final content = utf8.decode(await result.readAsBytes());
        final json = await parseBackupContent(
          content,
          requestPassword: requestPassword,
        );

        // 检查是否需要数据迁移
        final backupVersion = json['version'] as String? ?? '1.0.0';
        final migrated = backupVersion != BackupVersion.current
            ? BackupMigrationManager.migrate(json, BackupVersion.current)
            : json;

        return BackupData.fromJson(migrated);
      }
      return null;
    } on BackupCryptoException catch (e) {
      throw BackupException('导入备份失败: ${e.message}');
    } catch (e) {
      throw BackupException('导入备份失败: $e');
    }
  }

  /// 解析备份文本；兼容旧版明文备份与新版 AES-GCM 加密信封。
  Future<Map<String, dynamic>> parseBackupContent(
    String content, {
    Future<String?> Function()? requestPassword,
  }) async {
    var text = content;
    if (BackupCipher.isEnvelope(text)) {
      final password = await requestPassword?.call();
      if (password == null || password.isEmpty) {
        throw const BackupCryptoException('备份已加密，需要输入密码才能导入');
      }
      text = BackupCipher.decryptEnvelope(text, password);
    }
    return jsonDecode(text) as Map<String, dynamic>;
  }

  Future<String> _decodeWebdavContent(String content) async {
    if (!BackupCipher.isEnvelope(content)) return content;
    final config = await _webdavService.loadConfig();
    final password = config == null
        ? null
        : await _storageService.loadWebDAVPassword(config.id);
    if (password == null || password.isEmpty) {
      throw const BackupCryptoException('无法解密 WebDAV 备份：缺少 WebDAV 密码');
    }
    return BackupCipher.decryptEnvelope(content, password);
  }

  // 恢复备份
  Future<BackupRestoreResult> restoreBackup(
    BackupData backup, {
    int? expectedSecureStorageEpoch,
    Future<void> Function()? onBeforeRestore,
    Future<void> Function()? onAfterRestore,
  }) async {
    try {
      final expected = expectedSecureStorageEpoch;
      if (expected != null) {
        _storageService.requireSecureStorageOperationEpoch(expected);
      }
      // 检查版本兼容性
      if (!BackupVersion.isCompatible(backup.version)) {
        throw BackupException('备份版本 ${backup.version} 不兼容当前应用版本');
      }

      // 执行数据迁移（如果需要）
      var migratedData = backup.data;
      if (backup.version != BackupVersion.current) {
        try {
          final backupDataJson = {'version': backup.version, ...backup.data};
          final migratedJson = BackupMigrationManager.migrate(
            backupDataJson,
            BackupVersion.current,
          );
          migratedData = Map<String, dynamic>.from(migratedJson)
            ..remove('version');
        } on SecureStorageUnavailableException {
          rethrow;
        } catch (e) {
          return BackupRestoreResult(success: false, message: '数据迁移失败: $e');
        }
      }

      final restoredSiteConfigs = migratedData['siteConfigs'] == null
          ? null
          : (migratedData['siteConfigs'] as List)
                .map(
                  (json) => SiteConfig.fromJson(json as Map<String, dynamic>),
                )
                .toList();
      final restoredCookieCloudConfig =
          migratedData['cookieCloudConfig'] == null
          ? null
          : CookieCloudConfig.fromJson(
              migratedData['cookieCloudConfig'] as Map<String, dynamic>,
            );
      final restoredDownloaderPasswords = <String, String>{
        if (migratedData['downloaderPasswords'] != null)
          ...(migratedData['downloaderPasswords'] as Map<String, dynamic>).map(
            (id, value) => MapEntry(id, value as String),
          ),
      };
      final restoredWebdavPasswords = <String, String>{
        if (migratedData['webdavPasswords'] != null)
          ...(migratedData['webdavPasswords'] as Map<String, dynamic>).map(
            (id, value) => MapEntry(id, value as String),
          ),
      };
      final restoredWebdavIds = <String>{};
      final restoredWebdavConfig = migratedData['webdavConfig'];
      if (restoredWebdavConfig is Map<String, dynamic>) {
        restoredWebdavIds.add(WebDAVConfig.fromJson(restoredWebdavConfig).id);
      }
      final restoredWebdavHistory = migratedData['webdavConfigHistory'];
      if (restoredWebdavHistory is List<dynamic>) {
        for (final value in restoredWebdavHistory) {
          restoredWebdavIds.add(
            WebDAVConfig.fromJson(value as Map<String, dynamic>).id,
          );
        }
      }
      List<Map<String, dynamic>>? sanitizedDownloaderConfigs;
      Set<String>? restoredDownloaderIds;
      if (migratedData['downloaderConfigs'] != null) {
        sanitizedDownloaderConfigs = <Map<String, dynamic>>[];
        restoredDownloaderIds = <String>{};
        for (final value
            in migratedData['downloaderConfigs'] as List<dynamic>) {
          final parsed = DownloaderConfig.fromJson(
            value as Map<String, dynamic>,
          );
          if (parsed.id.isNotEmpty) {
            restoredDownloaderIds.add(parsed.id);
            if (parsed.password.isNotEmpty) {
              final separatePassword = restoredDownloaderPasswords[parsed.id];
              if (separatePassword != null &&
                  separatePassword != parsed.password) {
                throw BackupException('下载器密码来源冲突，未执行任何恢复写入');
              }
              restoredDownloaderPasswords[parsed.id] = parsed.password;
            }
          }
          final sanitized = Map<String, dynamic>.from(
            parsed.copyWith(password: '').toJson(),
          );
          final config = Map<String, dynamic>.from(
            sanitized['config'] as Map<String, dynamic>,
          )..remove('password');
          sanitized['config'] = config;
          sanitizedDownloaderConfigs.add(sanitized);
        }
      }
      final restoredUserPreferences =
          migratedData['userPreferences'] as Map<String, dynamic>?;
      final restoredProxy =
          restoredUserPreferences?['proxy'] as Map<String, dynamic>?;
      final hasProxyPassword = restoredProxy?.containsKey('password') ?? false;
      final restoredProxyPassword = hasProxyPassword
          ? restoredProxy!['password'] as String? ?? ''
          : '';
      final backupPreferences = _buildRestorePreferenceSnapshot(
        migratedData,
        sanitizedDownloaderConfigs: sanitizedDownloaderConfigs,
      );
      _storageService.validateBackupRestorePayload(
        siteConfigs: restoredSiteConfigs,
        cookieCloudConfig: restoredCookieCloudConfig,
        backupPreferences: backupPreferences,
      );
      if (expected != null) {
        _storageService.requireSecureStorageOperationEpoch(expected);
      }

      // Validate every backup payload before allowing destructive legacy reset.
      await onBeforeRestore?.call();

      // 敏感字段与全部普通偏好共享一个 manifest/companion 提交边界。
      await _storageService.restoreSensitiveBackupData(
        siteConfigs: restoredSiteConfigs,
        cookieCloudConfig: restoredCookieCloudConfig,
        downloaderPasswords: restoredDownloaderPasswords.isEmpty
            ? null
            : restoredDownloaderPasswords,
        downloaderIds: restoredDownloaderIds,
        deviceId: migratedData['deviceId'] as String?,
        webdavPasswords: restoredWebdavPasswords.isEmpty
            ? null
            : restoredWebdavPasswords,
        webdavIds: restoredWebdavIds.isEmpty ? null : restoredWebdavIds,
        backupPreferences: backupPreferences.isEmpty ? null : backupPreferences,
        hasProxyPassword: hasProxyPassword,
        proxyPassword: restoredProxyPassword,
        expectedSecureStorageEpoch: expected,
      );

      await onAfterRestore?.call();

      return BackupRestoreResult(success: true, message: '数据恢复成功');
    } catch (e) {
      return BackupRestoreResult(success: false, message: '恢复失败: $e');
    }
  }

  Map<String, dynamic> _buildRestorePreferenceSnapshot(
    Map<String, dynamic> data, {
    required List<Map<String, dynamic>>? sanitizedDownloaderConfigs,
  }) {
    // 旧备份缺失新增偏好时恢复为默认值，避免保留当前设备的值。
    final snapshot = <String, dynamic>{
      'autoAddSiteTag': false,
      'torrentSwipeMode': TorrentSwipeMode.revealButtons.name,
    };
    final activeSiteId = data['activeSiteId'];
    if (activeSiteId != null) snapshot['activeSiteId'] = activeSiteId as String;

    if (sanitizedDownloaderConfigs != null) {
      snapshot['downloaderConfigs'] = sanitizedDownloaderConfigs;
      // Presence with null means the old default must be removed.
      snapshot['defaultDownloaderId'] = data['defaultDownloaderId'] as String?;
    }

    final preferences = data['userPreferences'] as Map<String, dynamic>?;
    if (preferences != null) {
      void copyIfPresent(String source, String destination) {
        final value = preferences[source];
        if (value != null) snapshot[destination] = value;
      }

      copyIfPresent('followSystemDark', 'followSystemDark');
      copyIfPresent('themeMode', 'themeMode');
      copyIfPresent('dynamicColor', 'dynamicColor');
      copyIfPresent('seedColor', 'seedColor');
      copyIfPresent('autoLoadImages', 'autoLoadImages');
      // 显式的 null 也必须进入校验，避免把非法新字段当作旧备份。
      if (preferences.containsKey('torrentSwipeMode')) {
        snapshot['torrentSwipeMode'] = preferences['torrentSwipeMode'];
      }

      final downloadSettings =
          preferences['defaultDownloadSettings'] as Map<String, dynamic>?;
      if (downloadSettings != null) {
        if (downloadSettings.containsKey('autoAddSiteTag')) {
          snapshot['autoAddSiteTag'] = downloadSettings['autoAddSiteTag'];
        }
        if (downloadSettings['category'] != null) {
          snapshot['defaultDownloadCategory'] =
              downloadSettings['category'] as String;
        }
        final tags = downloadSettings['tags'];
        if (tags is String) {
          snapshot['defaultDownloadTags'] = <String>[tags];
        } else if (tags is List<dynamic>) {
          snapshot['defaultDownloadTags'] = tags.cast<String>();
        }
        if (downloadSettings['savePath'] != null) {
          snapshot['defaultDownloadSavePath'] =
              downloadSettings['savePath'] as String;
        }
      }

      final proxy = preferences['proxy'] as Map<String, dynamic>?;
      if (proxy != null) {
        const proxyFields = <String, String>{
          'enabled': 'proxyEnabled',
          'host': 'proxyHost',
          'port': 'proxyPort',
          'username': 'proxyUsername',
          'bypassLan': 'proxyBypassLan',
          'bypassRules': 'proxyBypassRules',
        };
        for (final entry in proxyFields.entries) {
          final value = proxy[entry.key];
          if (value != null) snapshot[entry.value] = value;
        }
      }
    }

    Map<String, dynamic>? copyStringListMap(String key) {
      final source = data[key] as Map<String, dynamic>?;
      if (source == null) return null;
      return source.map(
        (id, value) => MapEntry(id, (value as List<dynamic>).cast<String>()),
      );
    }

    final categories = copyStringListMap('downloaderCategoriesCache');
    if (categories != null) snapshot['downloaderCategoriesCache'] = categories;
    final tags = copyStringListMap('downloaderTagsCache');
    if (tags != null) snapshot['downloaderTagsCache'] = tags;

    final aggregate = data['aggregateSearchSettings'];
    if (aggregate != null) {
      try {
        snapshot['aggregateSearchSettings'] = AggregateSearchSettings.fromJson(
          aggregate as Map<String, dynamic>,
        ).toJson();
      } catch (_) {
        // Preserve the historical behavior: an invalid optional search
        // preference does not invalidate the rest of a backup.
      }
    }
    if (data.containsKey('webdavConfig')) {
      snapshot['webdavConfig'] = data['webdavConfig'];
    }
    if (data.containsKey('webdavConfigHistory')) {
      snapshot['webdavConfigHistory'] = data['webdavConfigHistory'];
    }
    return snapshot;
  }

  // WebDAV集成方法

  /// 创建备份并自动上传到WebDAV（如果已配置且启用）
  Future<String?> exportBackupWithWebDAV({
    void Function(String message)? onProgress,
  }) async {
    try {
      onProgress?.call('正在创建备份...');
      final prepared = await _prepareBackupFile();
      _storageService.requireSecureStorageOperationEpoch(
        prepared.secureStorageEpoch,
      );

      // 检查WebDAV配置
      onProgress?.call('正在检查导出方式...');
      _webdavService.lastClientFailureReason = null;
      final webdavConfig = await _webdavService.loadConfig();
      if (webdavConfig != null && webdavConfig.isEnabled) {
        // 上传失败交由调用方提示，不能静默转为本地导出。
        // [移植适配-OHOS] 安全存储不可用属于环境问题，需原样抛出交由上层恢复流程。
        try {
          onProgress?.call('正在上传到 WebDAV...');
          await _storageService.runWithSecureStorageOperationEpoch(
            prepared.secureStorageEpoch,
            () => _webdavService.uploadBackup(
              prepared.content,
              filename: prepared.fileName,
            ),
          );
          return 'WebDAV云端备份';
        } on SecureStorageUnavailableException {
          rethrow;
        }
      } else {
        // 没有配置WebDAV或未启用，直接导出到本地
        if (defaultTargetPlatform == TargetPlatform.linux) {
          onProgress?.call('请选择导出位置...');
          final initialDirectory =
              (await getDownloadsDirectory())?.path ??
              Platform.environment['HOME'] ??
              Directory.current.path;
          final savedUri = await FilePicker.saveFile(
            dialogTitle: '导出备份文件',
            fileName: prepared.fileName,
            initialDirectory: initialDirectory,
            bytes: Uint8List.fromList(utf8.encode(prepared.content)),
          );
          final result = savedUri == null ? null : filePickerLocation(savedUri);

          if (result != null) {
            _storageService.requireSecureStorageOperationEpoch(
              prepared.secureStorageEpoch,
            );
            final file = File(result);
            await file.writeAsString(prepared.content);
          }
          return result;
        }

        onProgress?.call('正在导出备份...');
        final savedUri = await FilePicker.saveFile(
          dialogTitle: '导出备份文件',
          fileName: prepared.fileName,
          bytes: Uint8List.fromList(utf8.encode(prepared.content)),
        );
        return savedUri == null ? null : filePickerLocation(savedUri);
      }
    } on SecureStorageUnavailableException catch (e) {
      debugPrint('⛔ WebDAV 导出失败(secure storage): $e');
      debugPrint(StackTrace.current.toString());
      rethrow;
    } catch (e, st) {
      debugPrint('⛔ WebDAV 导出失败: $e');
      debugPrint(st.toString());
      throw BackupException('备份失败: $e');
    }
  }

  /// 从WebDAV导入最新备份
  Future<BackupData?> importBackupFromWebDAV() async {
    try {
      final webdavConfig = await _webdavService.loadConfig();
      if (webdavConfig == null || !webdavConfig.isEnabled) {
        throw BackupException('WebDAV未配置或未启用');
      }

      final backupContent = await _webdavService.downloadLatestBackup();
      if (backupContent == null) {
        return null; // 没有找到备份文件
      }

      final decodedContent = await _decodeWebdavContent(backupContent);
      var json = jsonDecode(decodedContent) as Map<String, dynamic>;

      // 检查是否需要数据迁移
      final backupVersion = json['version'] as String? ?? '1.0.0';
      if (backupVersion != BackupVersion.current) {
        json = BackupMigrationManager.migrate(json, BackupVersion.current);
      }

      return BackupData.fromJson(json);
    } on BackupCryptoException catch (e) {
      throw BackupException('从WebDAV导入备份失败: ${e.message}');
    } on SecureStorageUnavailableException {
      rethrow;
    } catch (e) {
      throw BackupException('从WebDAV导入备份失败: $e');
    }
  }

  /// 列出WebDAV中的所有备份文件
  Future<List<Map<String, dynamic>>> listWebDAVBackups() async {
    try {
      final webdavConfig = await _webdavService.loadConfig();
      if (webdavConfig == null || !webdavConfig.isEnabled) {
        throw BackupException('WebDAV未配置或未启用');
      }

      return await _webdavService.getRemoteBackups();
    } on SecureStorageUnavailableException {
      rethrow;
    } catch (e) {
      throw BackupException('获取WebDAV备份列表失败: $e');
    }
  }

  /// 从WebDAV下载指定的备份文件
  Future<BackupData?> downloadWebDAVBackup(String fileName) async {
    try {
      final webdavConfig = await _webdavService.loadConfig();
      if (webdavConfig == null || !webdavConfig.isEnabled) {
        throw BackupException('WebDAV未配置或未启用');
      }

      final backupContent = await _webdavService.downloadBackup(fileName);
      if (backupContent == null) {
        return null;
      }

      final decodedContent = await _decodeWebdavContent(backupContent);
      var json = jsonDecode(decodedContent) as Map<String, dynamic>;

      // 检查是否需要数据迁移
      final backupVersion = json['version'] as String? ?? '1.0.0';
      if (backupVersion != BackupVersion.current) {
        json = BackupMigrationManager.migrate(json, BackupVersion.current);
      }

      return BackupData.fromJson(json);
    } on BackupCryptoException catch (e) {
      throw BackupException('从WebDAV下载备份失败: ${e.message}');
    } on SecureStorageUnavailableException {
      rethrow;
    } catch (e) {
      throw BackupException('从WebDAV下载备份失败: $e');
    }
  }

  /// 删除WebDAV中的指定备份文件
  Future<void> deleteWebDAVBackup(String fileName) async {
    try {
      final webdavConfig = await _webdavService.loadConfig();
      if (webdavConfig == null || !webdavConfig.isEnabled) {
        throw BackupException('WebDAV未配置或未启用');
      }

      final deleted = await _webdavService.deleteRemoteBackup(fileName);
      if (!deleted) {
        // deleteRemoteBackup 失败时返回 false 而不抛异常，忽略它会让界面
        // 误报「已删除」并把该行从列表移除，实际远端文件仍在。
        throw BackupException('删除WebDAV备份失败: 远端未确认删除');
      }
    } on SecureStorageUnavailableException {
      rethrow;
    } on BackupException {
      rethrow;
    } catch (e) {
      throw BackupException('删除WebDAV备份失败: $e');
    }
  }
}

// 备份异常
class BackupException implements Exception {
  final String message;
  BackupException(this.message);

  @override
  String toString() => 'BackupException: $message';
}

// 备份恢复结果
class BackupRestoreResult {
  final bool success;
  final String message;

  BackupRestoreResult({required this.success, required this.message});
}

class LegacyMigrationBackupExport {
  const LegacyMigrationBackupExport({required this.path, required this.backup});

  final String path;
  final BackupData backup;
}

class _PreparedBackupFile {
  final String fileName;
  final String content;
  final int secureStorageEpoch;

  const _PreparedBackupFile({
    required this.fileName,
    required this.content,
    required this.secureStorageEpoch,
  });
}
