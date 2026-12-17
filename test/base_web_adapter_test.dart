import 'package:beautiful_soup_dart/beautiful_soup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/services/api/base_web_adapter.dart';

class _Harness with BaseWebAdapterMixin {}

void main() {
  group('BaseWebAdapterMixin selector extensions', () {
    late _Harness harness;
    late BeautifulSoup soup;

    setUp(() {
      harness = _Harness();
      soup = BeautifulSoup('''
        <html>
          <body>
            <div id="root">
              <table class="items">
                <tbody>
                  <tr data-row="1">
                    <td class="name"><a href="details.php?id=10"><b>Alpha</b></a></td>
                    <td class="meta"><span title="Tag">Tag</span><em>Desc</em></td>
                  </tr>
                  <tr data-row="2">
                    <td class="name"><a href="/details.php?id=11"><b>Beta</b></a></td>
                    <td class="meta"><img class="pro_free" title="Free"><span>After</span></td>
                  </tr>
                </tbody>
              </table>
              <p class="copy">Passkey: abc</p>
              <p class="copy">Other text</p>
            </div>
          </body>
        </html>
      ''');
    });

    test('supports next, prev, and parent hops', () {
      final next = harness.findElementBySelector(
        soup,
        'img[class^="pro_"] > next',
      );
      expect(next.single.text.trim(), 'After');

      final prev = harness.findElementBySelector(
        soup,
        'span:contains("After") > prev',
      );
      expect(prev.single.attributes['title'], 'Free');

      final parent = harness.findElementBySelector(
        soup,
        'a[href^="details.php?id="] > parent',
      );
      expect(parent.single.attributes['class'], contains('name'));
    });

    test('supports nth-child and nth-node', () {
      final secondCell = harness.findElementBySelector(
        soup,
        'table.items > tbody > tr:nth-child(1) > td:nth-child(2)',
      );
      expect(secondCell.single.attributes['class'], contains('meta'));

      final firstNode = harness.findElementBySelector(
        soup,
        'table.items > tbody > tr:nth-child(1) > td:nth-child(2) > *:nth-node(1)',
      );
      expect(firstNode.single.text.trim(), 'Tag');
      expect(firstNode.single.attributes['title'], 'Tag');
    });

    test('supports attribute prefix, equals, and regexp operators', () {
      expect(
        harness.findElementBySelector(soup, 'a[href^="details.php?id="]'),
        hasLength(1),
      );
      expect(
        harness.findElementBySelector(soup, 'a[href*="details.php?id="]'),
        hasLength(2),
      );
      expect(
        harness.findElementBySelector(soup, 'img[title=="Free"]'),
        hasLength(1),
      );
      expect(
        harness.findElementBySelector(soup, 'a[href~="id=1[01]"]'),
        hasLength(2),
      );
    });

    test('absolute href without path does not crash selector matching', () {
      final page = BeautifulSoup('''
        <html>
          <body>
            <a href="https://example.com">External</a>
            <a href="https://site.example/details.php?id=7">Detail</a>
            <a href="https://site.example/">Home</a>
          </body>
        </html>
      ''');

      expect(
        harness.findElementBySelector(page, 'a[href^="details.php"]'),
        hasLength(1),
      );
      expect(
        harness.normalizeHrefForComparison('https://example.com'),
        '',
      );
      expect(
        harness.normalizeHrefForComparison('https://site.example/'),
        '',
      );
    });

    test('supports contains and css selector passthrough', () {
      final contains = harness.findElementBySelector(
        soup,
        'p:contains("Passkey")',
      );
      expect(contains.single.text.trim(), 'Passkey: abc');

      final css = harness.findElementBySelector(
        soup,
        '@@table.items tr[data-row="2"] td.name b',
      );
      expect(css.single.text.trim(), 'Beta');
    });

    test('treats bare :nth-child without index as wildcard', () {
      final rows = harness.findElementBySelector(
        soup,
        'table.items > tbody:nth-child > tr:nth-child',
      );
      expect(rows, hasLength(2));
      expect(rows.map((e) => e.attributes['data-row']), ['1', '2']);

      final cells = harness.findElementBySelector(
        soup,
        'table.items > tbody > tr:nth-child(1) > td:nth-child',
      );
      expect(cells, hasLength(2));
      expect(cells.map((e) => e.attributes['class']), ['name', 'meta']);

      final anyChild = harness.findElementBySelector(
        soup,
        'tr[data-row="1"] > :nth-child',
      );
      expect(anyChild, hasLength(2));
    });

    test('next/prev/nextNode skip whitespace text nodes', () {
      final spaced = BeautifulSoup('''
        <html><body>
          <div id="wrap">
            <img class="marker" title="Free">
            <span class="after">After</span>
            <em class="tail">Tail</em>
          </div>
        </body></html>
      ''');

      expect(
        harness.findElementBySelector(spaced, 'img.marker > next').single.text.trim(),
        'After',
      );
      expect(
        harness
            .findElementBySelector(spaced, 'img.marker > nextNode')
            .single
            .text
            .trim(),
        'After',
      );
      expect(
        harness.findElementBySelector(spaced, 'span.after > prev').single.attributes['title'],
        'Free',
      );
      expect(
        harness
            .findElementBySelector(spaced, 'span.after > previousNode')
            .single
            .attributes['title'],
        'Free',
      );
      expect(
        harness
            .findElementBySelector(spaced, 'img.marker > next > nextParsed')
            .single
            .text
            .trim(),
        'After',
      );
    });
  });
}
