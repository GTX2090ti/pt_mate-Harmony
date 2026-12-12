import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Reads the entries of a top-level section (e.g. `dependencies`) out of
/// pubspec.yaml.
///
/// The project deliberately avoids depending on package:yaml just for this
/// assertion, so the section is located by indentation instead. Each entry is
/// returned as its inline value plus the nested `key: value` pairs below it.
Map<String, Map<String, String>> _topLevelEntries(
  String pubspec,
  String section,
) {
  final lines = pubspec.split('\n');
  final entries = <String, Map<String, String>>{};
  var inSection = false;
  String? currentKey;

  for (final line in lines) {
    if (line.trim().isEmpty || line.trimLeft().startsWith('#')) {
      continue;
    }
    final isTopLevel = !line.startsWith(' ') && !line.startsWith('\t');
    if (isTopLevel) {
      inSection = line.trimRight() == '$section:';
      currentKey = null;
      continue;
    }
    if (!inSection) {
      continue;
    }

    final trimmed = line.trim();
    final separator = trimmed.indexOf(':');
    if (separator <= 0) {
      continue;
    }
    final key = trimmed.substring(0, separator);
    final value = trimmed.substring(separator + 1).trim();

    if (line.startsWith('  ') && !line.startsWith('    ')) {
      currentKey = key;
      entries[key] = {'value': value};
    } else if (currentKey != null) {
      entries[currentKey]![key] = value;
    }
  }
  return entries;
}

void main() {
  test('file_picker_ohos is a direct dependency, not only an override', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();

    final dependencies = _topLevelEntries(pubspec, 'dependencies');

    // Flutter only discovers plugins that are reachable from the app's
    // `dependencies` graph. A path package that appears solely under
    // `dependency_overrides` is never written into dart_plugin_registrant, so
    // FilePickerOhos.registerWith() is never called on ohos and
    // FilePickerPlatform.instance stays the empty MethodChannelFilePicker
    // stub (file_picker_platform_interface 4.x keeps no method bodies there).
    // Every FilePicker.pickFile/pickFiles/saveFile call then throws
    // UnimplementedError, which is what broke backup import and export.
    expect(
      dependencies.containsKey('file_picker_ohos'),
      isTrue,
      reason:
          'file_picker_ohos must be listed under dependencies: so that the ohos '
          'plugin registrant picks it up.',
    );
    expect(
      dependencies['file_picker_ohos']?['path'],
      'packages/file_picker_ohos',
      reason: 'file_picker_ohos must stay a local path package.',
    );
  });
}
