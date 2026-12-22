import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imagyn/core/models.dart';
import 'package:imagyn/core/studio.dart';
import 'package:imagyn/main.dart';
import 'support/memory_store.dart';

void main() {
  testWidgets('Settings consolidates Gallery/Agent/Video into Advanced Features and toggles Appearance', (tester) async {
    final store = MemoryStore();
    final studio = Studio(store);
    await studio.initialize();

    await tester.pumpWidget(ImagynApp(studio: studio));
    await tester.tap(find.byTooltip('设置'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const ValueKey('toggleUiStyleMode')), findsOneWidget);
    expect(find.byKey(const ValueKey('openAdvancedFeatures')), findsOneWidget);
    expect(find.text('画廊'), findsNothing);
    expect(find.text('视频接口'), findsNothing);

    // One-tap switch from Minimal to Advanced UI
    expect(studio.uiStyleMode, UiStyleMode.minimal);
    await tester.tap(find.byKey(const ValueKey('toggleUiStyleMode')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(studio.uiStyleMode, UiStyleMode.advanced);

    // Open Advanced Features subpage
    await tester.tap(find.byKey(const ValueKey('openAdvancedFeatures')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('画廊'), findsOneWidget);
    expect(find.text('Agent'), findsOneWidget);
    expect(find.text('视频接口'), findsOneWidget);
  });
}
