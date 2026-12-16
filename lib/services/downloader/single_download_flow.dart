import 'downloader_config.dart';

/// Resolve PigGo download links only after confirmation. Other sites retain
/// their existing pre-dialog checks (e.g. a purchase-required response).
Future<({String url, Map<String, dynamic> options})?> confirmSingleDownload({
  required bool deferUrl,
  required Future<String> Function() resolveUrl,
  required Future<Map<String, dynamic>?> Function(String? previewUrl) confirm,
}) async {
  final previewUrl = deferUrl ? null : await resolveUrl();
  final options = await confirm(previewUrl);
  if (options == null) return null;
  return (url: previewUrl ?? await resolveUrl(), options: options);
}

/// Local options deliberately omit remote credentials.
Future<void> dispatchSingleDownload({
  required ({String url, Map<String, dynamic> options})? confirmed,
  required Future<void> Function(String url) saveLocal,
  required Future<void> Function(String url, Map<String, dynamic> options)
  enqueueRemote,
}) async {
  if (confirmed == null) return;
  if (confirmed.options['downloadToLocal'] == true) {
    await saveLocal(confirmed.url);
  } else {
    await enqueueRemote(confirmed.url, confirmed.options);
  }
}

/// 远程下载器模式必须同时拿到下载器配置和密码。
///
/// 本地模式的 options 里这两项都是 null，调用方一旦漏判 `downloadToLocal`，
/// `as DownloaderConfig` 就会把「Null is not a subtype」抛给用户。统一在这里
/// 取值并校验，失败时给可读提示。
({DownloaderConfig clientConfig, String password}) requireRemoteDownloadTarget(
  Map<String, dynamic> options,
) {
  final client = options['clientConfig'];
  final password = options['password'];
  if (client is! DownloaderConfig) {
    throw Exception('未选择下载器，请重新选择下载器后重试');
  }
  if (password is! String) {
    throw Exception('下载器密码缺失，请重新输入密码后重试');
  }
  return (clientConfig: client, password: password);
}
