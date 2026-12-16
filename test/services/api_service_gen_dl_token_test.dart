import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/api/api_service.dart';

void main() {
  const site = SiteConfig(
    id: 'test-nexusphpweb',
    name: 'Test NexusPHP Web',
    baseUrl: 'https://pt.example.com/',
    siteType: SiteType.nexusphpweb,
  );

  group('ApiService.genDlToken', () {
    test('相对下载地址按站点 baseUrl 补全', () async {
      final url = await ApiService.instance.genDlToken(
        id: '68',
        url: 'download.php?id=68&amp;passkey=abc',
        siteConfig: site,
      );

      expect(url, 'https://pt.example.com/download.php?id=68&passkey=abc');
    });

    test('## 强制中转标记与磁力链接语义保留', () async {
      expect(
        await ApiService.instance.genDlToken(
          id: '1',
          url: ' ##https://pt.example.com/dl?id=1 ',
          siteConfig: site,
        ),
        '##https://pt.example.com/dl?id=1',
      );
      expect(
        await ApiService.instance.genDlToken(
          id: '1',
          url: 'MAGNET:?xt=urn:btih:abcdef&amp;dn=movie',
          siteConfig: site,
        ),
        'MAGNET:?xt=urn:btih:abcdef&dn=movie',
      );
    });
  });
}
