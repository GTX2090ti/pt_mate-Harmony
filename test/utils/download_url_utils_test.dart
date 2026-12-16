import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/utils/download_url_utils.dart';

void main() {
  group('DownloadUrlUtils.normalize', () {
    test('补全相对下载路径（download.php?id=...）', () {
      final result = DownloadUrlUtils.normalize(
        'download.php?id=68&passkey=abc',
        baseUrl: 'https://pt.example.com/',
      );

      expect(
        result.url,
        'https://pt.example.com/download.php?id=68&passkey=abc',
      );
      expect(result.isMagnet, isFalse);
      expect(result.forceRelay, isFalse);
      expect(result.toDownloaderUrl(), result.url);
    });

    test('补全根路径与带目录的站点地址', () {
      expect(
        DownloadUrlUtils.normalize(
          '/dl/68/abc',
          baseUrl: 'https://pt.example.com/forum/',
        ).url,
        'https://pt.example.com/dl/68/abc',
      );
      expect(
        DownloadUrlUtils.normalize(
          'download.php?id=1',
          baseUrl: 'https://pt.example.com/forum',
        ).url,
        'https://pt.example.com/forum/download.php?id=1',
      );
    });

    test('协议相对地址沿用 baseUrl 的 scheme', () {
      expect(
        DownloadUrlUtils.normalize(
          '//cdn.example.net/a.torrent',
          baseUrl: 'http://pt.example.com/',
        ).url,
        'http://cdn.example.net/a.torrent',
      );
      expect(
        DownloadUrlUtils.normalize('//cdn.example.net/a.torrent').url,
        'https://cdn.example.net/a.torrent',
      );
    });

    test('漏写 scheme 的 www 地址补 https', () {
      expect(
        DownloadUrlUtils.normalize('www.example.com/download.php?id=1').url,
        'https://www.example.com/download.php?id=1',
      );
    });

    test('绝对地址与查询参数原样保留', () {
      const raw =
          'https://pt.example.com/download.php?id=68&passkey=abc&https=1';
      expect(DownloadUrlUtils.normalize(raw).url, raw);
    });

    test('去掉单个/重复的 ## 强制中转标记并保留标记状态', () {
      final single = DownloadUrlUtils.normalize(
        ' ##https://pt.example.com/download.php?id=1 ',
      );
      expect(single.url, 'https://pt.example.com/download.php?id=1');
      expect(single.forceRelay, isTrue);
      expect(
        single.toDownloaderUrl(),
        '##https://pt.example.com/download.php?id=1',
      );

      final repeated = DownloadUrlUtils.normalize(
        '#### https://pt.example.com/download.php?id=2',
      );
      expect(repeated.url, 'https://pt.example.com/download.php?id=2');
      expect(repeated.forceRelay, isTrue);
      expect(
        repeated.toDownloaderUrl(),
        '##https://pt.example.com/download.php?id=2',
      );
    });

    test('## 标记 + 相对路径：先补全再交回下载器', () {
      final result = DownloadUrlUtils.normalize(
        '##download.php?id=3',
        baseUrl: 'https://pt.example.com/',
      );

      expect(result.url, 'https://pt.example.com/download.php?id=3');
      expect(
        result.toDownloaderUrl(),
        '##https://pt.example.com/download.php?id=3',
      );
    });

    test('还原 HTML 转义残留（含二次转义）', () {
      final result = DownloadUrlUtils.normalize(
        '##https://pt.example.com/dl?id=1&amp;passkey=a&amp;amp;x=2',
      );

      expect(result.url, 'https://pt.example.com/dl?id=1&passkey=a&x=2');
      expect(result.toDownloaderUrl(), startsWith('##https://'));
    });

    test('首尾空白与零宽字符会被清掉', () {
      expect(
        DownloadUrlUtils.normalize(
          '\uFEFF  https://pt.example.com/a.torrent\u200B\n',
        ).url,
        'https://pt.example.com/a.torrent',
      );
    });

    test('各种合法 magnet 写法都识别为磁力链接', () {
      final samples = <String>[
        'magnet:?xt=urn:btih:abcdef0123456789',
        'MAGNET:?XT=URN:BTIH:abcdef0123456789',
        ' Magnet:?xt=urn:btih:abcdef&dn=Some.Name&tr=https://t.example/announce ',
        'magnet:?xt=urn:btih:abcdef&dn=a&dn=b&xl=123',
        '##magnet:?xt=urn:btih:abcdef&amp;dn=a',
        '\uFEFFmagnet:?xt=urn:btih:abcdef',
      ];

      for (final raw in samples) {
        final result = DownloadUrlUtils.normalize(raw);
        expect(result.isMagnet, isTrue, reason: raw);
        expect(result.url.toLowerCase(), startsWith('magnet:'), reason: raw);
        expect(result.url, isNot(contains('##')), reason: raw);
      }
    });

    test('##magnet 同时保留强制标记与磁力识别', () {
      final result = DownloadUrlUtils.normalize('##magnet:?xt=urn:btih:abcdef');
      expect(result.forceRelay, isTrue);
      expect(result.isMagnet, isTrue);
      expect(result.toDownloaderUrl(), '##magnet:?xt=urn:btih:abcdef');
    });

    test('没有 baseUrl 的相对地址保持原样，交给上层报错', () {
      final result = DownloadUrlUtils.normalize('/download.php?id=1');
      expect(result.url, '/download.php?id=1');
      expect(DownloadUrlUtils.isHttpUrl(result.url), isFalse);
    });

    test('空地址与纯标记地址', () {
      expect(DownloadUrlUtils.normalize('   ').isEmpty, isTrue);
      final markersOnly = DownloadUrlUtils.normalize('##');
      expect(markersOnly.isEmpty, isTrue);
      expect(markersOnly.forceRelay, isTrue);
    });
  });

  group('DownloadUrlUtils.isHttpUrl', () {
    test('接受 http/https 且主机非空的地址', () {
      expect(DownloadUrlUtils.isHttpUrl('https://pt.example.com/a'), isTrue);
      expect(DownloadUrlUtils.isHttpUrl('HTTP://pt.example.com/a'), isTrue);
    });

    test('拒绝相对地址、磁力、非法 scheme 与缺主机地址', () {
      expect(DownloadUrlUtils.isHttpUrl('/download.php?id=1'), isFalse);
      expect(DownloadUrlUtils.isHttpUrl('magnet:?xt=urn:btih:abc'), isFalse);
      expect(DownloadUrlUtils.isHttpUrl('javascript:alert(1)'), isFalse);
      expect(DownloadUrlUtils.isHttpUrl('https:///no-host'), isFalse);
    });
  });

  group('DownloadUrlUtils.truncateForError', () {
    test('超长地址截断且不带换行', () {
      final long = 'https://pt.example.com/download.php?id=1&x=${'a' * 300}';
      final text = DownloadUrlUtils.truncateForError(long, maxLength: 40);

      expect(text.length, lessThanOrEqualTo(41));
      expect(text.endsWith('…'), isTrue);
    });

    test('把换行压成空格', () {
      expect(
        DownloadUrlUtils.truncateForError('https://a\nb\rc\td'),
        'https://a b c d',
      );
    });
  });
}
