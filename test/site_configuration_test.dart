import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const Set<String> _knownTags = {
  '*',
  'a',
  'b',
  'body',
  'br',
  'button',
  'center',
  'code',
  'dd',
  'div',
  'dl',
  'dt',
  'em',
  'font',
  'form',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'hr',
  'i',
  'iframe',
  'img',
  'input',
  'label',
  'li',
  'meta',
  'nobr',
  'ol',
  'option',
  'p',
  'pre',
  'script',
  'section',
  'select',
  'small',
  'span',
  'strong',
  'style',
  'table',
  'tbody',
  'td',
  'textarea',
  'tfoot',
  'th',
  'thead',
  'time',
  'tr',
  'u',
  'ul',
};

const Set<String> _selectorKeywords = {
  'next',
  'prev',
  'nextParsed',
  'previousParsed',
  'nextNode',
  'previousNode',
  'parent',
};

final RegExp _nthChildWithArg = RegExp(r':nth-child\((\d+)\)');
final RegExp _nthChildWithoutArg = RegExp(r':nth-child');
final RegExp _nthNodeWithArg = RegExp(r':nth-node\((\d+)\)');
final RegExp _nthNodeWithoutArg = RegExp(r':nth-node');
final RegExp _leadingTag = RegExp(r'^([A-Za-z0-9_*-]*)');

void main() {
  final sitesDir = Directory('assets/sites');
  final manifestFile = File('assets/sites_manifest.json');

  List<File> siteFiles() =>
      sitesDir.listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  group('site assets consistency', () {
    test('manifest lists exactly the site JSON files', () {
      final manifest = jsonDecode(manifestFile.readAsStringSync())
          as Map<String, dynamic>;
      final listed = (manifest['sites'] as List).cast<String>().toSet();
      final actual = siteFiles()
          .map((f) => f.uri.pathSegments.last)
          .toSet();

      expect(listed, actual);
    });

    test('every site JSON parses and its logo asset exists', () {
      final missing = <String>[];
      final invalid = <String>[];
      for (final file in siteFiles()) {
        try {
          final json = jsonDecode(file.readAsStringSync());
          if (json is! Map<String, dynamic>) {
            invalid.add('${file.path}: not an object');
            continue;
          }
          final logo = json['logo'];
          if (logo is String && logo.isNotEmpty && !File(logo).existsSync()) {
            missing.add('${file.path}: $logo');
          }
        } catch (e) {
          invalid.add('${file.path}: $e');
        }
      }
      expect(invalid, isEmpty, reason: '站点 JSON 必须可解析');
      expect(missing, isEmpty, reason: 'logo 资源文件必须存在');
    });
  });

  group('site selector syntax', () {
    test('selectors use valid tags and nth-child syntax', () {
      final errors = <String>[];
      for (final file in siteFiles()) {
        final name = file.uri.pathSegments.last;
        final json = jsonDecode(file.readAsStringSync());
        _walkSelectors(json, (path, selector) {
          final problem = _validateSelector(selector);
          if (problem != null) {
            errors.add('$name $path: "$selector" -> $problem');
          }
        });
      }
      expect(errors, isEmpty);
    });

    test('ttg downloadStatus uses div.process instead of dev.process', () {
      final ttg = jsonDecode(File('assets/sites/ttg.json').readAsStringSync())
          as Map<String, dynamic>;
      final selector =
          ttg['infoFinder']['search']['fields']['downloadStatus']['selector']
              as String;
      expect(selector, contains('div.process'));
      expect(selector, isNot(contains('dev.process')));
    });
  });
}

void _walkSelectors(dynamic node, void Function(String path, String selector) onSelector) {
  if (node is Map) {
    node.forEach((key, value) {
      if (key == 'selector' && value is String) {
        onSelector('$key', value);
      } else {
        _walkSelectors(value, (path, selector) => onSelector('$key.$path', selector));
      }
    });
  } else if (node is List) {
    for (var i = 0; i < node.length; i++) {
      _walkSelectors(node[i], (path, selector) => onSelector('[$i].$path', selector));
    }
  }
}

String? _validateSelector(String raw) {
  final selector = raw.trim();
  if (selector.isEmpty) return null;
  if (selector.startsWith('@@')) return null;

  for (final rawPart in selector.split('>')) {
    final part = rawPart.trim();
    // 历史模板中存在空片段（按适配器语义等价于透传）与以 #/./@@ 开头的片段。
    if (part.isEmpty) continue;
    if (_selectorKeywords.contains(part)) continue;
    if (part.startsWith('#') ||
        part.startsWith('.') ||
        part.startsWith('@@')) {
      continue;
    }

    if (_nthChildWithoutArg.hasMatch(part)) {
      final args = _nthChildWithArg.allMatches(part).toList();
      if (args.isEmpty) {
        // 允许无参数 :nth-child（适配器按通配处理），但必须能匹配到末尾。
        if (!RegExp(r':nth-child$').hasMatch(part)) {
          return 'invalid :nth-child';
        }
      } else if (args.length != 1) {
        return 'multiple :nth-child arguments';
      }
    }
    if (_nthNodeWithoutArg.hasMatch(part)) {
      final args = _nthNodeWithArg.allMatches(part).toList();
      if (args.isEmpty && !RegExp(r':nth-node$').hasMatch(part)) {
        return 'invalid :nth-node';
      }
      if (args.length > 1) return 'multiple :nth-node arguments';
    }

    final tagMatch = _leadingTag.firstMatch(part);
    final tag = (tagMatch?.group(1) ?? '').toLowerCase();
    if (tag.isEmpty) return 'missing tag';
    if (!_knownTags.contains(tag)) {
      return 'unknown tag "$tag"';
    }
  }
  return null;
}
