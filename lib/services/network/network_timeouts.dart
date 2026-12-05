/// 全局统一的网络超时常量。
///
/// 之前各适配器自报超时（站点 5s、gazelle/web 10s、下载器 20s），代理不可达时
/// 用户等待时长完全取决于碰巧走到哪个适配器，README 里「连接超时放宽至 20 秒」
/// 也因此只对下载器成立。这里收敛成一处，改一个值就是全局生效。
class NetworkTimeouts {
  NetworkTimeouts._();

  /// 建立连接的超时。所有适配器与客户端统一使用此值。
  ///
  /// 取值 10s：局域网下载器（qB/Transmission 等）通常 1s 内建连，10s 足够容忍
  /// 慢设备；同时对公网站点不至于让用户空等太久。
  static const Duration connect = Duration(seconds: 10);

  /// 站点页面/API 的响应超时。
  static const Duration siteReceive = Duration(seconds: 15);

  /// 站点请求的上传超时。
  static const Duration siteSend = Duration(seconds: 30);

  /// 下载器类客户端（qBittorrent/Deluge/Transmission）的响应超时：
  /// 遍历种子、读取偏好等操作本身较慢，需要比站点更长。
  static const Duration downloaderReceive = Duration(seconds: 30);

  /// ruTorrent 的响应超时：它需要在一次请求里查询多个种子状态。
  static const Duration rutorrentReceive = Duration(seconds: 60);

  /// 图片加载的响应超时。
  static const Duration imageReceive = Duration(seconds: 30);

  /// 应用更新安装包（OTA/APK）下载的响应超时：大文件，需要比站点长。
  static const Duration updateDownloadReceive = Duration(seconds: 60);
}
