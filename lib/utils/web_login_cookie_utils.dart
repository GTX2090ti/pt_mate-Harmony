import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// 判断 Cookie 是否带有可用于精确定位删除的 domain/path 元数据。
///
/// 鸿蒙 CookieManager 目前只回传 name/value（domain/path 为 null），
/// 缺少元数据时不能可靠地定位到具体 Cookie。
bool _hasCookieLocation(Cookie cookie) =>
    cookie.domain != null &&
    cookie.domain!.isNotEmpty &&
    cookie.path != null &&
    cookie.path!.isNotEmpty;

/// 返回同名重复 Cookie 中可安全删除的旧项（每组保留最后一项）。
///
/// 若同名组内有任何一项缺少 domain/path（例如鸿蒙形态），整组跳过，
/// 避免拿 null domain / 默认 path 去删除，误删仍要保留的会话 Cookie。
List<Cookie> cookiesToDeleteForDuplicateNames(List<Cookie> cookies) {
  final groups = <String, List<Cookie>>{};
  for (final cookie in cookies) {
    groups.putIfAbsent(cookie.name, () => []).add(cookie);
  }

  final staleCookies = <Cookie>[];
  for (final group in groups.values) {
    if (group.length <= 1) continue;
    if (group.any((cookie) => !_hasCookieLocation(cookie))) continue;
    staleCookies.addAll(group.take(group.length - 1));
  }
  return staleCookies;
}

/// 统一 `c_lang_folder`：已有则改写值为 chs，没有则补充一条。
List<Cookie> prepareLoginCookiesForExport(
  List<Cookie> cookies, {
  required String host,
}) {
  var hasLangFolder = false;
  final updatedCookies = <Cookie>[];
  for (final cookie in cookies) {
    if (cookie.name == 'c_lang_folder') {
      hasLangFolder = true;
      updatedCookies.add(
        Cookie(
          name: 'c_lang_folder',
          value: 'chs',
          domain: cookie.domain,
          path: cookie.path,
        ),
      );
    } else {
      updatedCookies.add(cookie);
    }
  }
  if (!hasLangFolder) {
    updatedCookies.add(
      Cookie(name: 'c_lang_folder', value: 'chs', domain: host, path: '/'),
    );
  }
  return updatedCookies;
}

/// 同名 Cookie 去重：按传入顺序后者覆盖前者，稳定保留最后一项。
///
/// 与 [cookiesToDeleteForDuplicateNames]「保留最后一项」的策略保持一致，
/// 避免不同平台的 getCookies 顺序差异导致导出的 Cookie 值漂移。
Map<String, String> mergeCookiesByName(List<Cookie> cookies) {
  final cookieMap = <String, String>{};
  for (final cookie in cookies) {
    cookieMap[cookie.name] = cookie.value.toString();
  }
  return cookieMap;
}

/// 构建 `name=value; name2=value2` 形式的 Cookie 请求头。
@visibleForTesting
String buildLoginCookieHeader(List<Cookie> cookies) {
  return mergeCookiesByName(cookies).entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('; ');
}
