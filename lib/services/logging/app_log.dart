import 'log_file_service.dart';

/// 统一的「应用操作日志」入口。
///
/// 与站点解析 / 网络日志区分开（统一加 `[操作]` 前缀），写入
/// [LogFileService]，因此会同时出现在本地日志文件、内存缓冲和远程
/// Web 日志面板里，便于排查「用户做了什么 → 触发了什么」。
abstract final class AppLog {
  static void action(String message) {
    LogFileService.instance.append('[操作] $message');
  }

  /// 生命周期 / 非点击类事件，例如启动、前后台切换。
  static void event(String message) {
    LogFileService.instance.append('[事件] $message');
  }
}
