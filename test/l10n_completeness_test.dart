import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:imagyn/l10n/strings.dart';
import 'package:imagyn/l10n/translations.dart';

void main() {
  test('All 6 locales have identical key sets and cover every static s.t() key in lib/', () {
    final locales = Strings.locales.map((l) => l.languageCode).toList();
    expect(locales, isNotEmpty);

    final enKeys = translations['en']!.keys.toSet();
    for (final loc in locales) {
      final locKeys = translations[loc]!.keys.toSet();
      expect(locKeys.difference(enKeys), isEmpty, reason: 'Extra keys in $loc');
      expect(enKeys.difference(locKeys), isEmpty, reason: 'Missing keys in $loc');
    }

    const criticalKeys = [
      'selectModelTitle',
      'noConfiguredChannels',
      'beginnerGuideBtn',
      'manageModels',
      'manualModelInput',
      'channelsAndModels',
      'channelsCountSummary',
      'apiGuide',
      'busy',
      'videoPrompt',
      'appearanceSwitch',
      'advancedFeatures',
      'ambientTint',
      'heroCreateTitle',
      'heroAgentTitle',
      'channelStatusChip',
    ];
    for (final k in criticalKeys) {
      for (final loc in locales) {
        expect(translations[loc]!.containsKey(k), isTrue, reason: 'Key "$k" missing in "$loc"');
      }
    }

    final libDir = Directory('lib');
    final pattern = RegExp(r'''\.t\(\s*['"]([A-Za-z0-9_]+)['"]\s*\)''');
    final missing = <String>[];
    for (final entity in libDir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final content = entity.readAsStringSync();
      for (final m in pattern.allMatches(content)) {
        final key = m.group(1)!;
        if (!enKeys.contains(key)) {
          missing.add('${entity.path}: $key');
        }
      }
    }
    expect(missing, isEmpty, reason: 'Unregistered translation keys found: $missing');
  });
}
