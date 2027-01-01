import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../utils/sensitive_data_redactor.dart';

class LogFileService {
  LogFileService._();
  static final LogFileService instance = LogFileService._();

  bool _enabled = false;
  IOSink? _sink;
  DateTime? _currentDate;
  String? _currentPath;
  Future<void>? _pendingSinkOperation;

  bool get enabled => _enabled;

  /// 内存里保留的最近日志行数，供 Web 日志面板 / AI 读取使用。
  static const int maxMemoryLines = 3000;

  /// 单行脱敏前的最大长度；超长行（如异常里整段 HTML）先截断，避免正则阻塞主 isolate。
  static const int maxLogLineLength = 4096;

  final List<String> _memory = <String>[];

  /// 累计写入行数，用于 Web 日志接口按 since 做增量返回。
  int _appendedCount = 0;

  /// 最近日志（按时间顺序）。即使未开启落盘也会累积，方便远程排查。
  List<String> get recentLines => List<String>.unmodifiable(_memory);

  int get recentLineCount => _memory.length;

  /// 累计写入行数；内存中第一行对应的序号为 appendedLineCount - recentLineCount。
  int get appendedLineCount => _appendedCount;

  Future<void> init({bool? enabled}) async {
    if (kIsWeb) {
      _enabled = false;
      return;
    }
    if (enabled == null) {
      _enabled = false;
    } else {
      _enabled = enabled;
    }
    if (_enabled) {
      await _ensureSinkForToday();
    }
  }

  Future<void> setEnabled(bool value) async {
    if (kIsWeb) {
      _enabled = false;
      await _closeSink();
      return;
    }
    _enabled = value;
    if (_enabled) {
      await _ensureSinkForToday();
    } else {
      await _closeSink();
    }
  }

  void append(String line) {
    if (kIsWeb) return;
    final now = DateTime.now();
    // 写入内存缓冲与本地文件前统一脱敏：release 下 print/logger 都会走到这里，
    // 原始异常里常带含 passkey 的下载地址、Cookie 与 Authorization 头。
    // 超长行先截断再脱敏，避免正则成本随行长增长阻塞主 isolate；丢弃尾部
    // 内容本身也不会泄露敏感信息。
    final boundedLine = line.length > maxLogLineLength
        ? '${line.substring(0, maxLogLineLength)}…(已截断 ${line.length - maxLogLineLength} 字符)'
        : line;
    final formatted = '[${_ts(now)}] ${_redactLine(boundedLine)}';

    // 先写内存环形缓冲：即使没开「记录日志到本地文件」，Web 日志面板也能看到近况。
    _appendedCount++;
    _memory.add(formatted);
    if (_memory.length > maxMemoryLines) {
      _memory.removeRange(0, _memory.length - maxMemoryLines);
    }

    if (!_enabled) return;

    // Check if rotation is needed
    if (_currentDate == null || !_isSameDay(_currentDate!, now)) {
      _rotateTo(now);
    }

    // If locked (initializing/rotating), we might lose this log or need to buffer.
    // For simplicity and safety, we just try to write if sink is available.
    // Ideally we should buffer, but let's first prevent the crash.
    final sink = _sink;
    if (sink != null) {
      try {
        sink.writeln(formatted);
      } catch (_) {
        // Ignore write errors to prevent app crash
      }
    }
  }

  Future<String?> currentLogFilePath() async {
    if (kIsWeb) return null;
    if (_currentPath != null) return _currentPath;
    await _ensureSinkForToday();
    return _currentPath;
  }

  Future<File?> createShareSnapshot() async {
    if (kIsWeb || !_enabled) return null;

    await _ensureSinkForToday();
    await _flushSink();

    final sourcePath = _currentPath;
    if (sourcePath == null) return null;

    final source = File(sourcePath);
    if (!await source.exists() || await source.length() == 0) {
      return null;
    }

    final cacheDir = await getTemporaryDirectory();
    final exportDir = Directory(
      '${cacheDir.path}${Platform.pathSeparator}log_exports',
    );
    if (await exportDir.exists()) {
      await for (final entity in exportDir.list()) {
        try {
          if (entity is File) await entity.delete();
        } catch (_) {}
      }
    } else {
      await exportDir.create(recursive: true);
    }

    final now = DateTime.now();
    final snapshot = File(
      '${exportDir.path}${Platform.pathSeparator}pt-mate-${_fileNameFor(now)}',
    );
    // 导出前逐行脱敏，避免日志中的 passkey / Cookie / token 随分享泄露。
    final sink = snapshot.openWrite();
    try {
      await for (final line
          in source
              .openRead()
              .transform(utf8.decoder)
              .transform(const LineSplitter())) {
        sink.writeln(SensitiveDataRedactor.redact(line, maxLength: 0));
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    await cleanupShareSnapshots();
    return snapshot;
  }

  /// 清理导出目录中的旧日志快照。
  Future<void> cleanupShareSnapshots({
    Duration maxAge = const Duration(hours: 1),
  }) async {
    if (kIsWeb) return;
    try {
      final cacheDir = await getTemporaryDirectory();
      final exportDir = Directory(
        '${cacheDir.path}${Platform.pathSeparator}log_exports',
      );
      if (!await exportDir.exists()) return;
      final now = DateTime.now();
      await for (final entity in exportDir.list()) {
        if (entity is! File) continue;
        try {
          final stale =
              maxAge == Duration.zero ||
              now.difference((await entity.lastModified())) > maxAge;
          if (stale) await entity.delete();
        } catch (_) {}
      }
    } catch (_) {
      // 清理失败不影响导出
    }
  }

  /// 纯文本脱敏（供快照导出与调试面板输出使用）。
  static String redactLogText(String content) => const LineSplitter()
      .convert(content)
      .map((line) => SensitiveDataRedactor.redact(line, maxLength: 0))
      .join('\n');

  /// 单行脱敏。脱敏本身失败时宁可丢弃内容，也不把原始行写进日志。
  static String _redactLine(String line) {
    try {
      return SensitiveDataRedactor.redact(line, maxLength: 0);
    } catch (_) {
      return '[日志行脱敏失败，已丢弃内容]';
    }
  }

  Future<String> logsDirectoryPath() async {
    final dir = await _resolveBaseDir();
    final logs = Directory('${dir.path}${Platform.pathSeparator}logs');
    if (!await logs.exists()) {
      await logs.create(recursive: true);
    }
    return logs.path;
  }

  Future<void> _rotateTo(DateTime date) async {
    _currentDate = date;
    unawaited(_ensureSinkForToday());
  }

  Future<void> _ensureSinkForToday() {
    final pending = _pendingSinkOperation;
    if (pending != null) return pending;

    final operation = _ensureSinkForTodayLocked();
    _pendingSinkOperation = operation.whenComplete(() {
      _pendingSinkOperation = null;
    });
    return _pendingSinkOperation!;
  }

  Future<void> _ensureSinkForTodayLocked() async {
    try {
      final base = await _resolveBaseDir();
      final logsDir = Directory('${base.path}${Platform.pathSeparator}logs');
      if (!await logsDir.exists()) {
        await logsDir.create(recursive: true);
      }
      final name = _fileNameFor(DateTime.now());
      final file = File('${logsDir.path}${Platform.pathSeparator}$name');
      _currentPath = file.path;
      await _closeSink();
      _sink = file.openWrite(mode: FileMode.append);
    } catch (_) {
      // Ignore initialization errors
    }
  }

  Future<void> _flushSink() async {
    try {
      await _sink?.flush();
    } catch (_) {}
  }

  Future<void> _closeSink() async {
    await _flushSink();
    try {
      await _sink?.close();
    } catch (_) {}
    _sink = null;
  }

  Future<int> clearLogs() async {
    if (kIsWeb) return 0;
    await _closeSink();
    final dirPath = await logsDirectoryPath();
    final dir = Directory(dirPath);
    if (!await dir.exists()) return 0;
    int count = 0;
    await for (final entity in dir.list()) {
      try {
        if (entity is File) {
          await entity.delete();
          count++;
        } else if (entity is Directory) {
          await entity.delete(recursive: true);
          count++;
        }
      } catch (_) {}
    }
    _memory.clear();
    _appendedCount = 0;
    _currentPath = null;
    _currentDate = null;
    if (_enabled) {
      await _ensureSinkForToday();
    }
    return count;
  }

  Future<Directory> _resolveBaseDir() async {
    if (Platform.isAndroid || Platform.isIOS) {
      return await getApplicationDocumentsDirectory();
    }
    return await getApplicationSupportDirectory();
  }

  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  String _fileNameFor(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return 'app-$y$m$d.log';
  }

  String _ts(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm:$ss';
  }
}
