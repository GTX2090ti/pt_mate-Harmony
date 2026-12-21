/// 把 picker 返回的位置转成可展示、可继续使用的路径。
///
/// - 普通本地文件（`file:///data/...`、`file://localhost/...`）转成本地路径；
/// - Android SAF 的 `content://` 与鸿蒙 Picker 的 `file://docs/...` 保留原始 URI：
///   它们的 authority 是文档提供方而不是主机名，转成路径会把 `docs` 段丢掉。
String filePickerLocation(Uri uri) {
  if (uri.scheme == 'file' && (uri.host.isEmpty || uri.host == 'localhost')) {
    // 以 '/' 开头且不是 '/C:/...' 的 POSIX 风格路径，在 Windows 上也按 POSIX
    // 规则还原（Uri.toFilePath 默认会改成 '\tmp\...' 形式）。
    final posix =
        uri.path.startsWith('/') && !RegExp(r'^/[A-Za-z]:').hasMatch(uri.path);
    if (posix) return uri.toFilePath(windows: false);
    return uri.toFilePath();
  }
  return uri.toString();
}
