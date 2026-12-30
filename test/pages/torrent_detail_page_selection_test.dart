import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/pages/torrent_detail_page.dart';
import 'package:pt_mate/services/api/api_service.dart';
import 'package:pt_mate/services/api/nexusphp_web_adapter.dart';
import 'package:pt_mate/services/api/web_adapter.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _metadataHtml = '''
<html><body>
<div id="kdescr"><p>完整简介文本，可自由选中复制。</p></div>
<table>
<tr><td class="rowhead">副标题</td><td>中文字幕组作品</td></tr>
<tr><td class="rowhead">基本信息</td><td>大小: 2.5 GB</td></tr>
<tr><td class="rowhead">种子文件</td><td>video.mkv</td></tr>
<tr><td class="rowhead">同伴</td><td>做种 3 / 下载 1</td></tr>
</table>
</body></html>
''';

const _descriptionHtml = '<p>这是一段可自由选中的影片简介，包含完整的发布说明。</p>';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final storage = StorageService.instance;
  String? clipboardText;

  setUp(() {
    SharedPreferences.setMockInitialValues({StorageKeys.autoLoadImages: false});
    storage.resetForTest();
    ApiService.instance.clearAdapters();
    clipboardText = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboardText = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    ApiService.instance.clearAdapters();
    storage.resetForTest();
  });

  SiteConfig nativeDetailSite() => const SiteConfig(
    id: 'selection-test',
    name: '测试站点',
    baseUrl: 'https://example.invalid',
    siteType: SiteType.nexusphpweb,
    features: SiteFeatures(nativeDetail: true),
  );

  Future<void> openDetail(
    WidgetTester tester, {
    String title = 'Alpha Beta Gamma',
    String subtitle = '中文字幕组作品',
    String? description = _descriptionHtml,
    String? fakeHtml,
    bool bbcode = false,
    Brightness brightness = Brightness.light,
  }) async {
    final siteConfig = nativeDetailSite();
    await tester.runAsync(() async {
      final adapter = await ApiService.instance.getAdapter(siteConfig);
      if (fakeHtml != null && adapter is NexusPHPWebAdapter) {
        if (bbcode) {
          adapter.setCustomTemplate(
            SiteConfigTemplate(
              id: siteConfig.id,
              name: siteConfig.name,
              baseUrls: [siteConfig.baseUrl],
              siteType: SiteType.nexusphpweb,
              infoFinder: const {
                'detail': {
                  'isBbcode': true,
                  'rows': {'selector': '#kdescr'},
                },
              },
            ),
          );
        }
        final dio = WebAdapterCore.createCookieDio(siteConfig)
          ..httpClientAdapter = _StaticHtmlHttpAdapter(fakeHtml);
        adapter.debugUseDio(dio);
      }
    });
    await tester.pumpWidget(
      Provider<StorageService>.value(
        value: storage,
        child: MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => TorrentDetailPage(
                      torrentItem: TorrentItem(
                        id: '42',
                        name: title,
                        smallDescr: subtitle,
                        discount: DiscountType.free,
                        tags: const [TagType.fourK],
                        discountEndTime: null,
                        downloadUrl: '',
                        description: description,
                        seeders: 12,
                        leechers: 3,
                        sizeBytes: 2 * 1024 * 1024 * 1024,
                        createdDate: DateTime(2026),
                        imageList: const [],
                        cover: '',
                      ),
                      siteFeatures: const SiteFeatures(),
                      downloaderConfigs: const [],
                      siteConfig: siteConfig,
                    ),
                  ),
                ),
                child: const Text('种子列表'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('种子列表'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
  }

  Offset textOffsetToPosition(RenderParagraph paragraph, int offset) {
    const caret = Rect.fromLTWH(0.0, 0.0, 2.0, 20.0);
    final localOffset =
        paragraph.getOffsetForCaret(TextPosition(offset: offset), caret) +
        Offset(0.0, paragraph.preferredLineHeight);
    return paragraph.localToGlobal(localOffset) + const Offset(1.0, -2.0);
  }

  Future<void> sendCopyShortcut(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyC);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  bool isTextSelectable(WidgetTester tester, Finder finder) =>
      SelectionContainer.maybeOf(tester.element(finder)) != null;

  testWidgets('详情页标题、简介、元数据及「种子信息」均处于可选择区域', (tester) async {
    await openDetail(tester, fakeHtml: _metadataHtml, description: null);

    expect(find.text('详情'), findsOneWidget);
    expect(find.text('种子信息'), findsOneWidget);
    expect(isTextSelectable(tester, find.text('Alpha Beta Gamma')), isTrue);
    expect(isTextSelectable(tester, find.text('中文字幕组作品')), isTrue);
    expect(isTextSelectable(tester, find.text('影片简介')), isTrue);
    expect(
      isTextSelectable(
        tester,
        find.text('完整简介文本，可自由选中复制。', findRichText: true),
      ),
      isTrue,
    );
    final htmlParagraph = tester.widget<RichText>(
      find.text('完整简介文本，可自由选中复制。', findRichText: true),
    );
    expect(htmlParagraph.selectionRegistrar, isNotNull);

    // 操作按钮不属于可复制正文。
    expect(isTextSelectable(tester, find.text('下载')), isFalse);
    expect(isTextSelectable(tester, find.text('收藏')), isFalse);

    await tester.tap(find.text('种子信息'));
    await tester.pumpAndSettle();
    for (final text in [
      '副标题',
      '基本信息',
      '大小: 2.5 GB',
      '种子文件',
      'video.mkv',
      '同伴',
      '做种 3 / 下载 1',
    ]) {
      expect(isTextSelectable(tester, find.text(text)), isTrue, reason: text);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('选择区域内复制可拿到标题、简介和元数据文本', (tester) async {
    await openDetail(tester, fakeHtml: _metadataHtml, description: null);

    final detailArea = find.ancestor(
      of: find.text('Alpha Beta Gamma'),
      matching: find.byType(SelectionArea),
    );
    final detailState = tester.state<SelectionAreaState>(detailArea);
    detailState.selectableRegion.selectAll();
    detailState.selectableRegion.copySelection(SelectionChangedCause.toolbar);
    await tester.pump();

    expect(clipboardText, isNotNull);
    expect(clipboardText, contains('Alpha Beta Gamma'));
    expect(clipboardText, contains('中文字幕组作品'));
    expect(clipboardText, contains('完整简介文本，可自由选中复制。'));

    await tester.tap(find.text('种子信息'));
    await tester.pumpAndSettle();
    final infoArea = find.ancestor(
      of: find.text('大小: 2.5 GB'),
      matching: find.byType(SelectionArea),
    );
    final infoState = tester.state<SelectionAreaState>(infoArea);
    infoState.selectableRegion.selectAll();
    infoState.selectableRegion.copySelection(SelectionChangedCause.toolbar);
    await tester.pump();

    expect(clipboardText, contains('大小: 2.5 GB'));
    expect(clipboardText, contains('video.mkv'));
    expect(clipboardText, contains('做种 3 / 下载 1'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('桌面端可拖动选择标题并通过快捷键复制', (tester) async {
    const title = 'Alpha Beta Gamma Selection';
    await openDetail(tester, title: title);

    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: find.text(title), matching: find.byType(RichText)),
    );
    final gesture = await tester.startGesture(
      textOffsetToPosition(paragraph, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(textOffsetToPosition(paragraph, title.length));
    await gesture.up();
    await tester.pump();

    await sendCopyShortcut(tester);
    expect(clipboardText, title);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('手机端长按标题选词后可通过工具栏复制', (tester) async {
    await openDetail(tester, title: 'Alpha Beta Gamma');

    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text('Alpha Beta Gamma'),
        matching: find.byType(RichText),
      ),
    );
    final gesture = await tester.startGesture(
      textOffsetToPosition(paragraph, 7),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('Copy'), findsOneWidget);
    await tester.tap(find.text('Copy'));
    await tester.pump();
    expect(clipboardText, 'Beta');
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('BBCode 简介仍可长按选词复制', (tester) async {
    await openDetail(
      tester,
      title: 'Alpha',
      fakeHtml: '<div id="kdescr">[b]AlphaBeta[/b]</div>',
      description: null,
      bbcode: true,
    );

    final bbcode = find.byType(SelectableText);
    expect(bbcode, findsOneWidget);
    await tester.ensureVisible(bbcode);
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(tester.getCenter(bbcode));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('Copy'), findsOneWidget);
    await tester.tap(find.text('Copy'));
    await tester.pump();
    expect(clipboardText, 'AlphaBeta');
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('保留复制链接入口，不再提供复制标题按钮', (tester) async {
    await openDetail(tester);

    expect(find.byTooltip('复制标题'), findsNothing);
    final copyLink = find.byTooltip('复制链接');
    expect(copyLink, findsOneWidget);

    await tester.tap(copyLink);
    await tester.pump();
    expect(clipboardText, 'https://example.invalid/details.php?id=42&hit=1');
    expect(find.text('链接已复制'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('滚动后仍可长按选择简介文字并复制', (tester) async {
    const marker = '底部唯一可选中文本标记';
    await openDetail(
      tester,
      title: '长简介种子',
      description: '<p>较长的简介内容，用于验证滚动之后仍可选择文字。</p>' * 16 + '<p>$marker</p>',
    );
    final markerFinder = find.text(marker, findRichText: true);
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(markerFinder, 200, scrollable: scrollable);
    // 悬浮操作按钮固定在右下角，把标记再上滚一段，避免长按被按钮截获。
    await tester.drag(scrollable, const Offset(0, -160));
    await tester.pumpAndSettle();

    final markerParagraph = tester.renderObject<RenderParagraph>(markerFinder);
    final gesture = await tester.startGesture(
      textOffsetToPosition(markerParagraph, 2),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('Copy'), findsOneWidget);
    await tester.tap(find.text('Copy'));
    await tester.pump();
    expect(clipboardText, isNotNull);
    expect(marker.contains(clipboardText!), isTrue);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final width in [320.0, 1280.0]) {
    for (final brightness in Brightness.values) {
      testWidgets('选择区域 ${width.toInt()}px ${brightness.name} 不溢出', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 760);
        addTearDown(tester.view.reset);
        await openDetail(
          tester,
          title: 'Blue Planet II S01 2017 2160p UHD BluRay HDR10 HEVC ' * 2,
          subtitle: '国英双语音轨 简繁中文字幕',
          fakeHtml: _metadataHtml,
          description: null,
          brightness: brightness,
        );

        expect(find.byType(SelectionArea), findsWidgets);
        expect(find.byTooltip('复制链接'), findsOneWidget);
        expect(
          isTextSelectable(
            tester,
            find.textContaining('Blue Planet II', findRichText: true).first,
          ),
          isTrue,
        );
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('种子信息'));
        await tester.pumpAndSettle();
        expect(find.text('大小: 2.5 GB'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}

class _StaticHtmlHttpAdapter implements HttpClientAdapter {
  _StaticHtmlHttpAdapter(this.html);

  final String html;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    html,
    200,
    headers: {
      Headers.contentTypeHeader: ['text/html; charset=utf-8'],
    },
  );

  @override
  void close({bool force = false}) {}
}
