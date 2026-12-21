import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/settings/display_settings_manager.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/services/torrent_cover_service.dart';
import 'package:pt_mate/widgets/cached_network_image.dart';
import 'package:pt_mate/widgets/torrent_list_item.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeStorageService implements StorageService {
  final List<SiteConfig> sites;

  _FakeStorageService({this.sites = const []});

  @override
  List<SiteConfig>? get siteConfigsCache => sites;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService.instance.resetForTest();
    TorrentCoverService.instance.resetForTest();
  });

  tearDown(() {
    TorrentCoverService.instance.resetForTest();
  });

  SiteConfig u2Site({bool showCover = false, bool lazyCover = true}) {
    return SiteConfig(
      id: 'u2share',
      name: 'U2Share',
      baseUrl: 'https://u2.dmhy.org/',
      siteType: SiteType.nexusphpweb,
      templateId: 'u2share',
      features: SiteFeatures(showCover: showCover, lazyCover: lazyCover),
    );
  }

  TorrentItem createTorrent({String id = 'u2-1', String cover = ''}) {
    return TorrentItem(
      id: id,
      name: 'U2 Torrent',
      smallDescr: '动画',
      sizeBytes: 1024,
      seeders: 1,
      leechers: 0,
      createdDate: DateTime.parse('2026-12-20T10:00:00Z'),
      discountEndTime: null,
      downloadUrl: '',
      imageList: const [],
      cover: cover,
      downloadStatus: DownloadStatus.none,
      discount: DiscountType.normal,
      collection: false,
      isTop: false,
      doubanRating: '0',
      imdbRating: '0',
      tags: const [],
    );
  }

  Widget createWidgetUnderTest({
    required TorrentItem torrent,
    required SiteConfig site,
    bool? showCoverSetting = true,
    TorrentListPresentation presentation = TorrentListPresentation.homeCard,
    double width = 800,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: MultiProvider(
              providers: [
                Provider<StorageService>.value(
                  value: _FakeStorageService(sites: [site]),
                ),
                ChangeNotifierProvider(
                  create: (_) =>
                      DisplaySettingsManager(StorageService.instance),
                ),
              ],
              child: TorrentListItem(
                torrent: torrent,
                isSelected: false,
                isSelectionMode: false,
                currentSite: site,
                showCoverSetting: showCoverSetting,
                presentation: presentation,
              ),
            ),
          ),
        ),
      ),
    );
  }

  test('U2 站点模板保持 showCover=false + lazyCover=true 的封面策略', () {
    final json =
        jsonDecode(File('assets/sites/u2share.json').readAsStringSync())
            as Map<String, dynamic>;
    final template = SiteConfigTemplate.fromJson(json);
    expect(template.features.showCover, isFalse);
    expect(template.features.lazyCover, isTrue);
  });

  testWidgets('U2 列表项在 showCover=false 时仍保留封面槽位并懒补封面', (tester) async {
    final site = u2Site();
    const posterUrl = 'https://img.example.com/u2-poster.jpg';
    var fetchCount = 0;
    TorrentCoverService.instance.debugFetchCover = (s, item) async {
      fetchCount++;
      return posterUrl;
    };

    await tester.pumpWidget(
      createWidgetUnderTest(torrent: createTorrent(), site: site),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byType(TorrentCover), findsOneWidget);
    expect(fetchCount, 1);
    final image = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage),
    );
    expect(image.imageUrl, posterUrl);
  });

  testWidgets('站点不显示封面且未开 lazyCover 时不保留封面槽位', (tester) async {
    final site = u2Site(lazyCover: false);
    await tester.pumpWidget(
      createWidgetUnderTest(torrent: createTorrent(), site: site),
    );
    await tester.pump();

    expect(find.byType(TorrentCover), findsNothing);
  });

  testWidgets('用户全局关闭封面显示时 lazyCover 站点也不显示封面', (tester) async {
    final site = u2Site();
    await tester.pumpWidget(
      createWidgetUnderTest(
        torrent: createTorrent(),
        site: site,
        showCoverSetting: false,
      ),
    );
    await tester.pump();

    expect(find.byType(TorrentCover), findsNothing);
  });

  testWidgets('标准列表样式下 lazyCover 站点同样显示封面', (tester) async {
    final site = u2Site();
    TorrentCoverService.instance.debugFetchCover = (s, item) async => null;

    await tester.pumpWidget(
      createWidgetUnderTest(
        torrent: createTorrent(),
        site: site,
        presentation: TorrentListPresentation.standard,
      ),
    );
    await tester.pump();

    expect(find.byType(TorrentCover), findsOneWidget);
  });
}
