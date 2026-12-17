import 'package:beautiful_soup_dart/beautiful_soup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/api/torrent_extractor.dart';

const baseUrlDefault = 'https://pt.example.com/';

void main() {
  group('TorrentRowExtractor downloadUrl', () {

    TorrentItem? extract(
      String html,
      Map<String, dynamic> downloadUrlField, {
      String baseUrl = baseUrlDefault,
    }) {
      final soup = BeautifulSoup(
        '<html><body><table><tbody>$html</tbody></table></body></html>',
      );
      final row = soup.find('tr')!;
      final extractor = TorrentRowExtractor(
        fieldsConfig: {
          'torrentId': {
            'selector': 'a.dl',
            'attribute': 'href',
            'filter': {
              'name': 'regexp',
              'args': r'[?&](?:id|torrentid)=(\d+)',
              'value': r'$1',
            },
          },
          'torrentName': {'selector': 'a.dl', 'attribute': 'text'},
          'downloadUrl': downloadUrlField,
        },
        discountMapping: const {},
        tagMapping: const {},
      );
      return extractor.extract(row, baseUrl: baseUrl, passKey: 'pass');
    }

    test('selector 抓到的相对 href 按站点 baseUrl 补全', () {
      final item = extract(
        '<tr><td><a class="dl" href="download.php?id=68&amp;passkey=abc">Name</a></td></tr>',
        {'selector': 'a.dl', 'attribute': 'href'},
      );

      expect(
        item?.downloadUrl,
        'https://pt.example.com/download.php?id=68&passkey=abc',
      );
    });

    test('根路径 href 与协议相对 href 也能补全', () {
      final rootRelative = extract(
        '<tr><td><a class="dl" href="/download.php?id=7">Name</a></td></tr>',
        {'selector': 'a.dl', 'attribute': 'href'},
      );
      expect(
        rootRelative?.downloadUrl,
        'https://pt.example.com/download.php?id=7',
      );

      final protocolRelative = extract(
        '<tr><td><a class="dl" href="//cdn.example.net/a.torrent?id=8">Name</a></td></tr>',
        {'selector': 'a.dl', 'attribute': 'href'},
      );
      expect(
        protocolRelative?.downloadUrl,
        'https://cdn.example.net/a.torrent?id=8',
      );
    });

    test('value 模板缺少 {baseUrl} 时仍会补全相对地址', () {
      final item = extract(
        '<tr><td><a class="dl" href="download.php?id=9">Name</a></td></tr>',
        {'value': 'download.php?id={torrentId}&passkey={passKey}'},
      );

      expect(
        item?.downloadUrl,
        'https://pt.example.com/download.php?id=9&passkey=pass',
      );
    });

    test('模板里的 ## 强制中转标记会保留', () {
      final item = extract(
        '<tr><td><a class="dl" href="download.php?id=3">Name</a></td></tr>',
        {'value': '##{baseUrl}/download.php?id={torrentId}'},
      );

      expect(item?.downloadUrl, '##https://pt.example.com/download.php?id=3');
    });

    test('空 downloadUrl 配置直接取行内站点下载链接，不用整行文本', () {
      final item = extract(
        '<tr>'
        '<td><a class="dl" href="details.php?id=68">Name</a></td>'
        '<td>12.3 GB</td>'
        '<td><a href="download.php?id=68&amp;passkey=abc">'
        '下载</a></td>'
        '</tr>',
        <String, dynamic>{},
      );

      expect(
        item?.downloadUrl,
        'https://pt.example.com/download.php?id=68&passkey=abc',
      );
    });

    test('空 downloadUrl 配置且行内没有下载链接时留空，交给 genDlToken', () {
      final item = extract(
        '<tr><td><a class="dl" href="details.php?id=68">Name</a></td>'
        '<td>12.3 GB</td></tr>',
        <String, dynamic>{},
      );

      expect(item, isNotNull);
      expect(item!.downloadUrl, isNull);
    });

    test('站点地址带 index.php 时相对链接仍指向站点目录', () {
      final item = extract(
        '<tr><td><a class="dl" href="download.php?id=9">Name</a></td></tr>',
        {'selector': 'a.dl', 'attribute': 'href'},
        baseUrl: 'https://kamept.com/index.php',
      );

      expect(
        item?.downloadUrl,
        'https://kamept.com/download.php?id=9',
      );
    });
  });
}
