import 'dart:convert';
import 'dart:io';

import 'package:beautiful_soup_dart/beautiful_soup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/api/html_extractor.dart';
import 'package:pt_mate/services/api/nexusphp_web_adapter.dart';
import 'package:pt_mate/services/torrent_cover_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 列表/详情封面解析的通用能力回归。
///
/// 之前「抓详情页首图补封面」只对 u2share 生效，其它网页型站点的列表没有封面
/// 时永远不补抓；详情页取图也只读 `src`，懒加载站点（data-src/data-original）
/// 一律解析不出封面。这里把两条判定固定住。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  SiteConfig site({
    required SiteType type,
    bool showCover = true,
    bool lazyCover = false,
    bool supportTorrentDetail = true,
    String id = 'site-x',
  }) {
    return SiteConfig(
      id: id,
      name: id,
      baseUrl: 'https://example.com/',
      siteType: type,
      features: SiteFeatures(
        showCover: showCover,
        lazyCover: lazyCover,
        supportTorrentDetail: supportTorrentDetail,
      ),
    );
  }

  group('TorrentCoverService.siteSupportsLazyCover', () {
    test('站点配置显式开启 lazyCover 才补抓', () {
      expect(
        TorrentCoverService.siteSupportsLazyCover(
          site(type: SiteType.nexusphpweb, lazyCover: true),
        ),
        isTrue,
      );
      expect(
        TorrentCoverService.siteSupportsLazyCover(
          site(type: SiteType.web, lazyCover: true),
        ),
        isTrue,
      );
    });

    test('没配 lazyCover 的网页型站点默认不补抓', () {
      expect(
        TorrentCoverService.siteSupportsLazyCover(
          site(type: SiteType.nexusphpweb),
        ),
        isFalse,
      );
      expect(
        TorrentCoverService.siteSupportsLazyCover(site(type: SiteType.web)),
        isFalse,
      );
    });

    test('API 型站点 → 不支持（详情页没有可解析的 HTML）', () {
      expect(
        TorrentCoverService.siteSupportsLazyCover(
          site(type: SiteType.nexusphp, lazyCover: true),
        ),
        isFalse,
      );
      expect(
        TorrentCoverService.siteSupportsLazyCover(
          site(type: SiteType.mteam, lazyCover: true),
        ),
        isFalse,
      );
    });

    test('站点不支持打开详情页 → 不支持', () {
      expect(
        TorrentCoverService.siteSupportsLazyCover(
          site(
            type: SiteType.nexusphpweb,
            lazyCover: true,
            supportTorrentDetail: false,
          ),
        ),
        isFalse,
      );
    });

    test('U2 原有行为不变（列表不显示封面，但懒补开着）', () {
      expect(
        TorrentCoverService.siteSupportsLazyCover(
          SiteConfig(
            id: 'u2share',
            name: 'U2',
            baseUrl: 'https://u2.dmhy.org/',
            siteType: SiteType.nexusphpweb,
            templateId: 'u2share',
            features: const SiteFeatures(showCover: false, lazyCover: true),
          ),
        ),
        isTrue,
      );
    });

    test('null 站点 → 不支持', () {
      expect(TorrentCoverService.siteSupportsLazyCover(null), isFalse);
    });
  });

  group('NexusPHPWebAdapter.imageSourceOf（src → data-src → data-original）', () {
    dynamic imgOf(String html) => BeautifulSoup(html).find('img');

    test('普通 src 直接取', () {
      expect(
        NexusPHPWebAdapter.imageSourceOf(imgOf('<img src="a.jpg">')),
        'a.jpg',
      );
    });

    test('只有 data-src 时回退取 data-src', () {
      expect(
        NexusPHPWebAdapter.imageSourceOf(imgOf('<img data-src="lazy.jpg">')),
        'lazy.jpg',
      );
    });

    test('src 是占位图时跳过，继续取 data-src', () {
      expect(
        NexusPHPWebAdapter.imageSourceOf(
          imgOf('<img src="pic/trans.gif" data-src="real.jpg">'),
        ),
        'real.jpg',
      );
    });

    test('只有 data-original 时回退取 data-original', () {
      expect(
        NexusPHPWebAdapter.imageSourceOf(
          imgOf('<img data-original="orig.jpg">'),
        ),
        'orig.jpg',
      );
    });

    test('站点配置的属性优先', () {
      expect(
        NexusPHPWebAdapter.imageSourceOf(
          imgOf('<img src="a.jpg" data-src="b.jpg">'),
          preferredAttribute: 'data-src',
        ),
        'b.jpg',
      );
    });

    test('内联 data: 占位被跳过', () {
      expect(
        NexusPHPWebAdapter.imageSourceOf(
          imgOf('<img src="data:image/gif;base64,R0lGOD" data-src="c.jpg">'),
        ),
        'c.jpg',
      );
    });

    test('没有任何可用地址返回 null', () {
      expect(NexusPHPWebAdapter.imageSourceOf(imgOf('<img>')), isNull);
    });
  });

  group('详情页海报兜底：豆瓣卡片海报 vs 头像小图', () {
    test('豆瓣竖版海报算封面候选', () {
      expect(
        NexusPHPWebAdapter.isAvatarLike(
          url:
              'https://img9.doubanio.com/view/photo/s_ratio_poster/public/p2912345678.jpg',
        ),
        isFalse,
      );
    });

    test('豆瓣演员头像被排除（celebrity + 小尺寸）', () {
      expect(
        NexusPHPWebAdapter.isAvatarLike(
          url: 'https://img1.doubanio.com/view/celebrity/s_ratio_celebrity/public/p123.jpg',
        ),
        isTrue,
      );
      expect(
        NexusPHPWebAdapter.isAvatarLike(
          url: 'https://img1.doubanio.com/view/photo/m/public/p123.jpg',
        ),
        isTrue,
      );
    });

    test('按宽高排除头像缩略图', () {
      expect(
        NexusPHPWebAdapter.isAvatarLike(
          url: 'https://img9.doubanio.com/view/photo/p1.jpg',
          width: '60',
          height: '90',
        ),
        isTrue,
      );
      expect(
        NexusPHPWebAdapter.isAvatarLike(
          url: 'https://img9.doubanio.com/view/photo/s_ratio_poster/public/p1.jpg',
          width: '250',
          height: '375',
        ),
        isFalse,
      );
    });
  });

  // hdarea 真实列表行结构（来自线上页面）：
  // 1 分类图标 / 2 海报缩略图(data-full) / 3 标题单元格(table.torrentname) /
  // 4 评论数 / 5 时间 / 6 大小(<br/> 分隔数字与单位) / 7 做种 / 8 下载 / 9 完成 / 10 发布者
  group('hdarea 真实列表行解析', () {
    const rowHtml = '''
<table class="torrents"><tbody>
<tr class="nonstick_outer_bg">
  <td><a href="?cat=402"><img src="pic/cattrans.gif"></a></td>
  <td><img class="torrent-poster-thumb" src="imdb/thumb/37065422.jpg?v=1"
       data-full="https://doubaninfo.com/dbposter/doubaninfo_com_37065422.jpg"
       data-bak="https://img9.doubanio.com/x.jpg"></td>
  <td width="100%"><table class="torrentname"><tbody><tr><td>
    <img class="pro_free" alt="Free" onmouseover="showtip(this, '&lt;span title=&quot;2026-12-06 14:25:38&quot;&gt;23时58分&lt;/span&gt;')">
    <a href="details.php?id=481759" title="Honey S01E05"><b>Honey S01E05 HDR 2160p iP WEB-DL H.265-RAWR</b></a>
    <div class="torrent-smalldescr">这里可是佛罗里达 [第三季 第01集] | 类型：喜剧 | 2026 6.2 /10 6.4 /10</div>
  </td></tr></tbody></table></td>
  <td><a href="comment.php?action=add&amp;pid=1">0</a></td>
  <td><span title="2026-12-05 14:25:38">1分</span></td>
  <td class="rowfollow">2.15<br />GB</td>
  <td><b><a href="x"><font>1</font></a></b></td>
  <td><b><a href="y"><font>4</font></a></b></td>
  <td>0</td>
  <td><i>匿名</i></td>
</tr>
</tbody></table>
''';

    late dynamic row;
    final extractor = HtmlExtractor();

    setUpAll(() {
      final soup = BeautifulSoup(rowHtml);
      row = soup.find('tr', class_: 'nonstick_outer_bg');
    });

    String? field(String selector, String attribute) {
      final value = extractor
          .extractFieldSync(row, FieldConfig(selector: selector, attribute: attribute))
          .raw;
      return value?.trim();
    }

    test('行选择器命中 tr.nonstick_outer_bg', () {
      expect(row, isNotNull);
    });

    test('封面取 data-full 的竖版海报', () {
      final cover = field('img.torrent-poster-thumb', 'data-full');
      expect(cover, contains('doubaninfo.com/dbposter/'));
      expect(cover, contains('37065422'));
    });

    test('大小取 td:6，<br/> 拼接的 2.15GB 能解析成字节', () {
      final sizeText = field('td:nth-child(6)', 'text');
      expect(sizeText, contains('2.15'));
      final bytes = TypedConverter.parseSizeToBytes(sizeText);
      expect(bytes, (2.15 * 1024 * 1024 * 1024).round());
    });

    test('时间取 td:5 span[title]，做种/下载取 td:7 / td:8', () {
      expect(field('td:nth-child(5) > span[title]', 'title'), '2026-12-05 14:25:38');
      expect(field('td:nth-child(7)', 'text'), '1');
      expect(field('td:nth-child(8)', 'text'), '4');
    });

    test('促销徽章与结束时间从同一 img 取', () {
      expect(field('img[class^="pro_"]', 'alt'), 'Free');
      final tip = field('img[class^="pro_"]', 'onmouseover');
      expect(tip, isNotNull);
      final match = RegExp(r'<span title="(.*?)">').firstMatch(tip!);
      expect(match?.group(1), '2026-12-06 14:25:38');
    });
  });

  // 2026-12-05 审查 #4/#5：hdarea 的「收藏」「置顶」与详情封面选择器
  // 要么层级少写了一层 td（img 恒为 null），要么用自定义引擎的 `.class`
  // 精确匹配把 `.movie-poster-col img` 截断成容器。这里直接读站点配置，
  // 用与线上同构的行/详情 HTML 把三条选择器钉住，避免以后再写回层级错误。
  group('hdarea 站点配置选择器（收藏/置顶/详情封面）', () {
    final Map<String, dynamic> siteJson =
        jsonDecode(File('assets/sites/hdarea.json').readAsStringSync())
            as Map<String, dynamic>;
    final Map<String, dynamic> searchFields =
        (siteJson['infoFinder']['search']['fields'] as Map).cast<String, dynamic>();

    String? fieldOf(dynamic row, String key) {
      final cfg = (searchFields[key] as Map).cast<String, dynamic>();
      return HtmlExtractor()
          .extractFieldSync(
            row,
            FieldConfig(
              selector: cfg['selector'] as String,
              attribute: cfg['attribute'] as String,
            ),
          )
          .raw
          ?.trim();
    }

    const rowHtml = '''
<table class="torrents"><tbody>
<tr class="nonstick_outer_bg">
  <td><a href="?cat=402"><img src="pic/cattrans.gif"></a></td>
  <td><img class="torrent-poster-thumb" src="imdb/thumb/1.jpg"
       data-full="https://doubaninfo.com/dbposter/1.jpg"></td>
  <td width="100%"><table class="torrentname"><tbody><tr><td>
    <img class="sticky" title="置顶" src="pic/sticky.gif">
    <img class="bookmark" alt="Bookmarked" src="pic/bookmark.gif">
    <a href="details.php?id=481759" title="Honey S01E05"><b>Honey S01E05 HDR</b></a>
  </td></tr></tbody></table></td>
  <td><a href="comment.php?action=add">0</a></td>
  <td><span title="2026-12-05 14:25:38">1分</span></td>
  <td class="rowfollow">2.15<br />GB</td>
</tr>
</tbody></table>
''';

    test('收藏标记命中 td 内的 img.bookmark', () {
      final row = BeautifulSoup(rowHtml)
          .find('tr', class_: 'nonstick_outer_bg');
      expect(fieldOf(row, 'collection'), 'pic/bookmark.gif');
    });

    test('置顶标记命中 td 内 title 含「置顶」的 img', () {
      final row = BeautifulSoup(rowHtml)
          .find('tr', class_: 'nonstick_outer_bg');
      expect(fieldOf(row, 'isTop'), 'pic/sticky.gif');
    });

    test('无置顶/无收藏的行两个字段都为 null', () {
      final row = BeautifulSoup(rowHtml.replaceAll(
        RegExp(r'<img class="(sticky|bookmark)"[^>]*>'),
        '',
      )).find('tr', class_: 'nonstick_outer_bg');
      expect(fieldOf(row, 'collection'), isNull);
      expect(fieldOf(row, 'isTop'), isNull);
    });

    test('详情封面选择器能穿透「容器 + 多个 class」找到 img', () {
      final cover =
          ((siteJson['infoFinder']['detail'] as Map)['cover'] as Map)
              .cast<String, dynamic>();
      // 线上该元素常带额外 class，自定义引擎的精确 class 匹配会漏；
      // 现在走 @@ 原生 CSS，作为后代选择器匹配。
      final soup = BeautifulSoup('''
<div class="movie-poster-col border-box">
  <img class="poster" src="pic/lazy.gif"
       data-src="https://img9.doubanio.com/poster/37065422.jpg">
</div>
''');
      final node = HtmlExtractor().findFirstElementBySelector(
        soup,
        cover['selector'] as String,
      );
      expect(node, isNotNull);
      expect(node!.name.toString().toLowerCase(), 'img');
      expect(
        node.attributes[cover['attribute'] as String],
        'https://img9.doubanio.com/poster/37065422.jpg',
      );
    });
  });

  group('TorrentCoverService 解析失败负缓存', () {
    TorrentItem item(String id) => TorrentItem(
      id: id,
      name: 't',
      smallDescr: '',
      discountEndTime: null,
      downloadUrl: null,
      seeders: 0,
      leechers: 0,
      sizeBytes: 0,
      createdDate: DateTime(2026, 1, 1),
      imageList: const [],
      cover: '',
    );

    test('全局并发上限与文档一致为 2', () {
      expect(TorrentCoverService.maxConcurrent, 2);
    });

    test('10 分钟内算冷却，超过后允许重试', () {
      final now = DateTime(2026, 12, 5, 12);
      expect(
        TorrentCoverService.isFailureCoolingDown(
          now.subtract(const Duration(minutes: 9)),
          now,
        ),
        isTrue,
      );
      expect(
        TorrentCoverService.isFailureCoolingDown(
          now.subtract(const Duration(minutes: 11)),
          now,
        ),
        isFalse,
      );
    });

    test('解析失败后同一目标不重复打详情页', () async {
      SharedPreferences.setMockInitialValues({});
      final service = TorrentCoverService.instance;
      var calls = 0;
      service.debugFetchCover = (_, _) async {
        calls++;
        throw StateError('network down');
      };
      addTearDown(() => service.debugFetchCover = null);

      final failedSite = site(
        type: SiteType.nexusphpweb,
        lazyCover: true,
        id: 'cover-fail-site',
      );
      final torrent = item('cover-fail-1');
      expect(await service.resolve(failedSite, torrent), isNull);
      expect(await service.resolve(failedSite, torrent), isNull);
      expect(calls, 1);
    });

    test('迁移旧版封面缓存并对持久化条目做数量与过期上限', () async {
      final service = TorrentCoverService.instance;
      service.resetForTest();
      addTearDown(service.resetForTest);

      final now = DateTime.now();
      final expiredTs = now
          .subtract(TorrentCoverService.cacheEntryTtl + const Duration(days: 1))
          .millisecondsSinceEpoch;
      final entries = <String, dynamic>{
        'v4:site-x:keep': {
          'url': 'https://img.example/keep.jpg',
          'ts': now.millisecondsSinceEpoch,
        },
        'v4:site-x:expired': {
          'url': 'https://img.example/expired.jpg',
          'ts': expiredTs,
        },
      };
      for (var i = 0; i < TorrentCoverService.maxCacheEntries + 20; i++) {
        entries['v4:site-bulk:$i'] = {
          'url': 'https://img.example/$i.jpg',
          'ts': now.millisecondsSinceEpoch - i,
        };
      }
      SharedPreferences.setMockInitialValues({
        'app.torrentCoverCache': jsonEncode({
          'v': 2,
          'entries': entries,
        }),
      });

      final lazySite = site(
        type: SiteType.nexusphpweb,
        lazyCover: true,
        id: 'site-new',
      );
      service.debugFetchCover = (_, _) async => 'https://img.example/new.jpg';
      expect(
        await service.resolve(lazySite, item('new-item')),
        'https://img.example/new.jpg',
      );
      await service.flushPersistForTest();

      final prefs = await SharedPreferences.getInstance();
      final persisted =
          jsonDecode(prefs.getString('app.torrentCoverCache')!)
              as Map<String, dynamic>;
      final persistedEntries = persisted['entries'] as Map<String, dynamic>;
      expect(persisted['v'], 2);
      expect(
        persistedEntries.length,
        lessThanOrEqualTo(TorrentCoverService.maxCacheEntries),
      );
      expect(persistedEntries.containsKey('v4:site-x:expired'), isFalse);
      expect(persistedEntries.containsKey('v4:site-x:keep'), isTrue);
      expect(persistedEntries.containsKey('v4:site-new:new-item'), isTrue);
    });

    test('兼容读取旧版 Map<String,String> 封面缓存并升级格式', () async {
      final service = TorrentCoverService.instance;
      service.resetForTest();
      addTearDown(service.resetForTest);

      SharedPreferences.setMockInitialValues({
        'app.torrentCoverCache': jsonEncode({
          'v4:site-old:legacy': 'https://img.example/legacy.jpg',
        }),
      });

      final lazySite = site(
        type: SiteType.nexusphpweb,
        lazyCover: true,
        id: 'site-legacy',
      );
      service.debugFetchCover = (_, _) async => 'https://img.example/new.jpg';
      expect(
        await service.resolve(lazySite, item('item-1')),
        'https://img.example/new.jpg',
      );
      await service.flushPersistForTest();

      final prefs = await SharedPreferences.getInstance();
      final persisted =
          jsonDecode(prefs.getString('app.torrentCoverCache')!)
              as Map<String, dynamic>;
      final persistedEntries = persisted['entries'] as Map<String, dynamic>;
      expect(persisted['v'], 2);
      expect(
        (persistedEntries['v4:site-old:legacy'] as Map)['url'],
        'https://img.example/legacy.jpg',
      );
      expect(
        (persistedEntries['v4:site-legacy:item-1'] as Map)['url'],
        'https://img.example/new.jpg',
      );
    });
  });
}