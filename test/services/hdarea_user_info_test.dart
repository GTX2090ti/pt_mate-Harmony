import 'dart:convert';
import 'dart:io';

import 'package:beautiful_soup_dart/beautiful_soup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/services/api/html_extractor.dart';

/// hdarea 用户数据（上传/下载/分享率/魔力）解析回归。
///
/// 线上问题：hdarea.json 的 userInfo.fields 用了 `uploadedText` / `downloadedText`
/// / `ratioText` / `bonusText` 这套键名，而 NexusPHPWebAdapter 只读
/// `upload` / `download` / `ratio` / `bonus`，两边对不上 —— 结果站点数据面板里
/// hdarea 永远是 0/空。这里直接拿仓库里的真实配置去解析一份 NexusPHP 标准
/// usercp 信息块，把键名与正则一起钉住。
void main() {
  final Map<String, dynamic> siteJson =
      jsonDecode(File('assets/sites/hdarea.json').readAsStringSync())
          as Map<String, dynamic>;
  final Map<String, dynamic> userConfig =
      (siteJson['infoFinder']['userInfo'] as Map).cast<String, dynamic>();

  Map<String, String?> extract(String html) {
    final soup = BeautifulSoup(html);
    final extractor = HtmlExtractor();
    final rowSelector =
        (userConfig['rows'] as Map)['selector'] as String;
    final row = extractor.findFirst(soup, rowSelector);
    expect(row, isNotNull, reason: '行选择器应命中 info_block');
    final fieldConfigs = HtmlExtractor.parseFieldConfigs(
      (userConfig['fields'] as Map).cast<String, dynamic>(),
    );
    return {
      for (final entry in fieldConfigs.entries)
        entry.key: extractor.extractFieldSync(row, entry.value).string,
    };
  }

  const infoBlock = '''
<table id="info_block" width="100%">
<tr><td class="embedded">
  <span class="medium">
    <strong>分享率</strong>: 1.234&nbsp;&nbsp;
    <strong>上传量</strong>: 2.15 TB&nbsp;&nbsp;
    <strong>下载量</strong>: 1.02 TB&nbsp;&nbsp;
    <strong>魔力值</strong>: 1,234.5
  </span>
  <a href="userdetails.php?id=481759"><b>someone</b></a>
</td></tr>
</table>
''';

  group('hdarea 用户信息字段', () {
    test('键名与适配器读取的一致', () {
      final keys = (userConfig['fields'] as Map).keys.toSet();
      expect(keys.containsAll({'upload', 'download', 'ratio', 'bonus'}), isTrue);
      expect(keys.contains('uploadedText'), isFalse);
      expect(keys.contains('ratioText'), isFalse);
    });

    test('标准 NexusPHP 信息块能解析出上传/下载/分享率/魔力', () {
      final v = extract(infoBlock);
      expect(v['ratio'], '1.234');
      expect(v['upload'], '2.15 TB');
      expect(v['download'], '1.02 TB');
      expect(v['bonus'], '1,234.5');
      expect(v['userId'], '481759');
      expect(v['userName'], 'someone');
    });

    test('整型 GB 与繁体标签也能解析', () {
      final v = extract('''
<table id="info_block"><tr><td class="embedded"><span class="medium">
  <strong>分享率</strong>：3.5&nbsp;&nbsp;<strong>上傳量</strong>：812.4 GB&nbsp;&nbsp;
  <strong>下載量</strong>：231.9 GB&nbsp;&nbsp;<strong>魔力值</strong>：952.00
</span></td></tr></table>
''');
      expect(v['ratio'], '3.5');
      expect(v['upload'], '812.4 GB');
      expect(v['download'], '231.9 GB');
      expect(v['bonus'], '952.00');
    });
  });
}
