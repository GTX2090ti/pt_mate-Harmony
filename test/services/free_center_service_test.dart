import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/free_center_service.dart';

TorrentItem _torrent(DiscountType discount, {DateTime? endTime}) {
  return TorrentItem(
    id: '1',
    name: '测试种子',
    smallDescr: '',
    discount: discount,
    discountEndTime: endTime,
    downloadUrl: null,
    seeders: 1,
    leechers: 0,
    sizeBytes: 1024,
    createdDate: DateTime(2026),
    imageList: const [],
    cover: '',
  );
}

void main() {
  group('DiscountType.isDownloadFree', () {
    test('FREE / 2xFREE / ZERO 属于下载免费', () {
      expect(DiscountType.free.isDownloadFree, isTrue);
      expect(DiscountType.twoXFree.isDownloadFree, isTrue);
      expect(DiscountType.zero.isDownloadFree, isTrue);
    });

    test('折扣类与普通种子不属于下载免费', () {
      expect(DiscountType.percent50.isDownloadFree, isFalse);
      expect(DiscountType.twoX50Percent.isDownloadFree, isFalse);
      expect(DiscountType.twoXUpload.isDownloadFree, isFalse);
      expect(DiscountType.normal.isDownloadFree, isFalse);
    });
  });

  group('FreePromotionFilter', () {
    test('onlyFree 时只保留下载免费类促销', () {
      expect(
        FreePromotionFilter.keep(_torrent(DiscountType.free), onlyFree: true),
        isTrue,
      );
      expect(
        FreePromotionFilter.keep(
          _torrent(DiscountType.twoXFree),
          onlyFree: true,
        ),
        isTrue,
      );
      expect(
        FreePromotionFilter.keep(_torrent(DiscountType.zero), onlyFree: true),
        isTrue,
      );
    });

    test('onlyFree 时过滤掉折扣类促销', () {
      expect(
        FreePromotionFilter.keep(
          _torrent(DiscountType.percent50),
          onlyFree: true,
        ),
        isFalse,
      );
      expect(
        FreePromotionFilter.keep(
          _torrent(DiscountType.twoXUpload),
          onlyFree: true,
        ),
        isFalse,
      );
    });

    test('含折扣模式保留所有非普通促销', () {
      expect(
        FreePromotionFilter.keep(
          _torrent(DiscountType.percent50),
          onlyFree: false,
        ),
        isTrue,
      );
      expect(
        FreePromotionFilter.keep(
          _torrent(DiscountType.twoX50Percent),
          onlyFree: false,
        ),
        isTrue,
      );
    });

    test('普通种子在任何模式下都被过滤', () {
      expect(
        FreePromotionFilter.keep(_torrent(DiscountType.normal), onlyFree: true),
        isFalse,
      );
      expect(
        FreePromotionFilter.keep(
          _torrent(DiscountType.normal),
          onlyFree: false,
        ),
        isFalse,
      );
    });
  });

  group('FreeCenterProgress', () {
    test('progress 按站点数归一化', () {
      const progress = FreeCenterProgress(totalSites: 4, completedSites: 1);
      expect(progress.progress, 0.25);
      expect(progress.isCompleted, isFalse);
    });

    test('totalSites 为 0 时 progress 为 0', () {
      const progress = FreeCenterProgress(totalSites: 0, completedSites: 0);
      expect(progress.progress, 0.0);
    });
  });

  group('FreePromotionItem', () {
    test('identity 由站点ID和种子ID组成', () {
      final torrent = _torrent(DiscountType.free);
      final item = FreePromotionItem(
        torrent: torrent,
        siteName: '站点A',
        siteId: 'site-a',
        siteConfig: const SiteConfig(
          id: 'site-a',
          name: '站点A',
          baseUrl: 'https://example.com/',
        ),
      );
      expect(item.identity, 'site-a:1');
    });
  });
}
