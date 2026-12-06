import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/api/nexusphp_web_adapter.dart';

/// 详情页「种子信息」面板的行过滤回归。
///
/// 背景：hdarea 把关联资源标签写成「其他版本（关联资源）」，与常见的
/// 「其它版本」不是同一个字，早期只做精确集合匹配，导致详情页把
/// 「共 N 个其它版本…」整段渲染进信息面板。这里用同构的详情页表格把
/// 「噪音行必须被丢弃、正常行必须保留」钉住。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final adapter = NexusPHPWebAdapter();

  group('normalizeInfoLabel', () {
    test('去首尾空白与中英文冒号', () {
      expect(NexusPHPWebAdapter.normalizeInfoLabel('  类型: '), '类型');
      expect(NexusPHPWebAdapter.normalizeInfoLabel('：大小：'), '大小');
    });

    test('去方括号内容并压空白', () {
      expect(
        NexusPHPWebAdapter.normalizeInfoLabel('其他版本[关联资源]'),
        '其他版本',
      );
    });

    test('中文全角空格视作空白', () {
      expect(NexusPHPWebAdapter.normalizeInfoLabel('\u3000发布者\u3000'), '发布者');
    });
  });

  group('isNoisyInfoLabel', () {
    test('两种「其他版本」写法都算噪音', () {
      expect(NexusPHPWebAdapter.isNoisyInfoLabel('其他版本'), isTrue);
      expect(NexusPHPWebAdapter.isNoisyInfoLabel('其它版本'), isTrue);
      expect(NexusPHPWebAdapter.isNoisyInfoLabel('其他版本（关联资源）'), isTrue);
    });

    test('下载/评论/感谢者算噪音', () {
      expect(NexusPHPWebAdapter.isNoisyInfoLabel('下载'), isTrue);
      expect(NexusPHPWebAdapter.isNoisyInfoLabel('评论'), isTrue);
      expect(NexusPHPWebAdapter.isNoisyInfoLabel('感谢者:'), isTrue);
    });

    test('正常属性行不误杀', () {
      expect(NexusPHPWebAdapter.isNoisyInfoLabel('基本信息'), isFalse);
      expect(NexusPHPWebAdapter.isNoisyInfoLabel('类型'), isFalse);
      expect(NexusPHPWebAdapter.isNoisyInfoLabel('副标题'), isFalse);
    });
  });

  group('详情页信息行解析', () {
    // 结构取自 NexusPHP 详情页：两列表格，左列 td.rowhead 为标签。
    const detailHtml = '''
<html><body>
<table id="details_table">
  <tr>
    <td class="rowhead">下载</td>
    <td><a href="download.php?id=1">种子下载</a></td>
  </tr>
  <tr>
    <td class="rowhead">基本信息</td>
    <td class="rowfollow">大小：2.15 GB<br/>类型：剧集</td>
  </tr>
  <tr>
    <td class="rowhead">其他版本（关联资源）</td>
    <td class="rowfollow">共 3 个其他版本</td>
  </tr>
  <tr>
    <td class="rowhead">感谢者</td>
    <td class="rowfollow">nobody</td>
  </tr>
  <tr>
    <td class="rowhead">副标题</td>
    <td class="rowfollow">Honey S01E05 HDR</td>
  </tr>
  <tr>
    <td class="rowhead">评论</td>
    <td class="rowfollow">0</td>
  </tr>
</table>
</body></html>
''';

    test('其他版本（关联资源）/ 下载 / 评论 / 感谢者 被丢弃', () {
      final rows = adapter.debugParseInfoRows(
        detailHtml,
      );
      final labels = rows.map((r) => r.label).toList();
      expect(labels, isNot(contains('下载')));
      expect(labels, isNot(contains('评论')));
      expect(labels, isNot(contains('感谢者')));
      expect(labels, isNot(contains('其他版本（关联资源）')));
      expect(labels, isNot(contains('其他版本')));
    });

    test('基本信息与副标题保留，且按 DOM 顺序输出', () {
      final rows = adapter.debugParseInfoRows(
        detailHtml,
      );
      final labels = rows.map((r) => r.label).toList();
      expect(labels, containsAll(<String>['基本信息', '副标题']));
      expect(labels.indexOf('基本信息'), lessThan(labels.indexOf('副标题')));
    });

    test('同一标签只在面板出现一次', () {
      final rows = adapter.debugParseInfoRows('''
<table>
  <tr><td class="rowhead">类型</td><td>剧集</td></tr>
  <tr><td class="rowhead">类型</td><td>电影</td></tr>
</table>
''');
      expect(rows.where((r) => r.label == '类型').length, 1);
    });
  });
}
