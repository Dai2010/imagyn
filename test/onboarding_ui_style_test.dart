import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imagyn/core/models.dart';
import 'package:imagyn/core/studio.dart';
import 'package:imagyn/main.dart';
import 'support/memory_store.dart';

void main() {
  testWidgets('First-launch onboarding lets user pick Advanced UI and persists choice', (tester) async {
    final store = MemoryStore();
    store.settings.remove('onboardingVersion');
    final studio = Studio(store);
    await studio.initialize();
    expect(studio.onboarding, isTrue);

    await tester.pumpWidget(ImagynApp(studio: studio));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const ValueKey('pickUiMinimal')), findsOneWidget);
    expect(find.byKey(const ValueKey('pickUiAdvanced')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pickUiAdvanced')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(studio.uiStyleMode, UiStyleMode.advanced);

    await tester.tap(find.byKey(const ValueKey('confirmUiStyle')));
    await tester.pump(const Duration(milliseconds: 500));

    expect(studio.onboarding, isFalse);
    expect(store.settings['onboardingVersion'], '1');
    expect(store.settings['uiStyleMode'], 'advanced');
  });
}
