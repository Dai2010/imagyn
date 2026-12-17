import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imagyn/core/channels.dart';
import 'package:imagyn/core/studio.dart';
import 'package:imagyn/core/video.dart';
import 'package:imagyn/main.dart';
import 'package:imagyn/ui/api_guide_sheet.dart';
import 'package:imagyn/ui/channel_hub.dart';
import 'package:imagyn/ui/model_picker.dart';

import 'support/memory_store.dart';

void main() {
  test('official channel presets expose verified DeepSeek, Kling, and Seedance links', () {
    expect(
      officialChannelSpecs.map((s) => s.officialId).toList(),
      ['deepseek', 'kling', 'seedance'],
    );
    final kling = officialSpecById('kling')!;
    expect(kling.buyUrl, contains('klingai.com/dev/pricing'));
    expect(kling.consoleUrl, contains('klingai.com/dev/api-key'));

    final seedance = officialSpecById('seedance')!;
    expect(seedance.baseUrl, 'https://ark.cn-beijing.volces.com/api/v3');
    expect(seedance.buyUrl, contains('volcengine.com'));

    final deepseek = officialSpecById('deepseek')!;
    expect(deepseek.buyUrl, contains('platform.deepseek.com'));
  });

  test('parseVideoTask unwraps official Kling data payloads and Volcengine Ark content', () {
    final klingDone = parseVideoTask(const {
      'code': 0,
      'message': 'SUCCEED',
      'data': {
        'task_id': 'kling-99',
        'task_status': 'succeed',
        'task_result': {
          'videos': [
            {'id': 'v1', 'url': 'https://cdn.klingai.com/out.mp4'},
          ],
        },
      },
    });
    expect(klingDone.id, 'kling-99');
    expect(klingDone.state, 'done');
    expect(klingDone.url, 'https://cdn.klingai.com/out.mp4');

    final arkDone = parseVideoTask(const {
      'id': 'cgt-20261217',
      'status': 'succeeded',
      'content': {'video_url': 'https://ark-content.tos.volces.com/clip.mp4'},
    });
    expect(arkDone.id, 'cgt-20261217');
    expect(arkDone.state, 'done');
    expect(arkDone.url, 'https://ark-content.tos.volces.com/clip.mp4');
  });

  test('suspectsMissingV1 flags bare custom domains and clears once /v1 is appended', () {
    const bare = ApiChannel(
      id: 'custom:wawa',
      name: 'wawa2ai.com',
      baseUrl: 'https://wawa2ai.com',
    );
    expect(bare.suspectsMissingV1, isTrue);

    final fixed = bare.copyWith(baseUrl: 'https://wawa2ai.com/v1');
    expect(fixed.suspectsMissingV1, isFalse);

    final official = ApiChannel.fromOfficial(officialSpecById('kling')!);
    expect(official.suspectsMissingV1, isFalse);
  });

  testWidgets('2-column ModelPicker switches channels and updates active image model', (
    tester,
  ) async {
    final store = MemoryStore();
    final studio = Studio(store);
    await studio.initialize();

    await studio.upsertChannel(
      const ApiChannel(
        id: 'custom:wawa',
        name: 'wawa2ai.com',
        baseUrl: 'https://wawa2ai.com/v1',
        models: [
          ChannelModelItem(
            id: 'gpt-image-2.5',
            label: 'GPT Image 2.5',
            role: ChannelModelRole.image,
          ),
          ChannelModelItem(
            id: 'flux-1.1-pro',
            label: 'Flux 1.1 Pro',
            role: ChannelModelRole.image,
          ),
        ],
      ),
      apiKey: 'sk-wawa-test-1234',
    );
    await studio.upsertChannel(
      const ApiChannel(
        id: 'custom:relay2',
        name: 'relay2.ai',
        baseUrl: 'https://relay2.ai/v1',
        models: [
          ChannelModelItem(
            id: 'kolors-pro',
            label: 'Kolors Pro',
            role: ChannelModelRole.image,
          ),
        ],
      ),
      apiKey: 'sk-relay2-5678',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => showModalBottomSheet<String>(
                context: ctx,
                isScrollControlled: true,
                builder: (_) => ModelPicker(studio: studio),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('wawa2ai.com'), findsOneWidget);
    expect(find.text('relay2.ai'), findsOneWidget);
    expect(find.text('GPT Image 2.5'), findsOneWidget);

    // Switch channel pill inside ModelPicker to relay2.ai and select Kolors Pro
    await tester.tap(find.text('relay2.ai'));
    await tester.pumpAndSettle();
    expect(find.text('Kolors Pro'), findsOneWidget);

    await tester.tap(find.text('Kolors Pro'));
    await tester.pumpAndSettle();

    expect(studio.activeConfig.imageModel, 'kolors-pro');
    expect(studio.config.imageBaseUrl, 'https://relay2.ai/v1');
    expect(studio.imageKey, 'sk-relay2-5678');
  });

  testWidgets('ChannelHubPage opens official purchase detail and beginner tutorial popup', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final studio = Studio(MemoryStore());
    await studio.initialize();
    await tester.pumpWidget(ImagynApp(studio: studio));

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('openChannelsHub')));
    await tester.pumpAndSettle();

    expect(find.byType(ChannelHubPage), findsOneWidget);
    expect(find.text('DeepSeek'), findsOneWidget);
    expect(find.textContaining('Kling'), findsOneWidget);
    expect(find.textContaining('Seedance'), findsOneWidget);

    // Open beginner guide sheet
    await tester.tap(find.text('新手教程'));
    await tester.pumpAndSettle();
    expect(find.byType(ApiGuideSheet), findsOneWidget);
    await tester.tap(find.text('第三方中转站'));
    await tester.pumpAndSettle();
    expect(find.textContaining('https://api.example.com/v1'), findsOneWidget);
    await tester.tap(find.text('看懂了，去配置'));
    await tester.pumpAndSettle();

    // Enter Kling official purchase page
    await tester.tap(find.textContaining('Kling'));
    await tester.pumpAndSettle();
    expect(find.byType(OfficialChannelPage), findsOneWidget);
    expect(find.textContaining('购买视频 API 资源包'), findsOneWidget);
  });
}
