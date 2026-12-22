import 'package:imagyn/core/models.dart';
import 'package:imagyn/core/store.dart';

class MemoryStore implements LocalStore {
  final settings = <String, String>{'onboardingVersion': '1', 'language': 'zh'};
  final channelSecrets = <String, String>{};
  final records = <String, List<ChatEntry>>{};
  ServiceConfig savedConfig = const ServiceConfig(
    agentModel: 'agent-a',
    imageModel: 'image-a',
  );
  int sequence = 0;
  @override
  Future<String?> setting(String key) async => settings[key];
  @override
  Future<void> setSetting(String key, String value) async {
    settings[key] = value;
  }

  @override
  Future<UiStyleMode> uiStyleMode() async =>
      UiStyleModeCodec.parse(settings[LocalStore.uiStyleModeKey]);

  @override
  Future<void> saveUiStyleMode(UiStyleMode mode) async {
    settings[LocalStore.uiStyleModeKey] = mode.wire;
  }

  @override
  Future<ServiceConfig> config() async => savedConfig;
  @override
  Future<String> apiKey() async => 'test-key';
  @override
  Future<String> imageKey() async => '';
  @override
  Future<String> videoKey() async => '';
  @override
  Future<String> channelKey(String channelId) async =>
      channelSecrets[channelId] ?? '';
  @override
  Future<void> saveChannelKey(String channelId, String value) async {
    channelSecrets[channelId] = value;
  }
  @override
  String newId() => 'session-${sequence++}';
  @override
  Future<int> recoverJobs() async => 0;
  @override
  Future<List<Asset>> assets() async => [];
  @override
  Future<List<ImageJob>> jobs() async => [];
  @override
  Future<List<ChatEntry>> messages(String session) async =>
      List.of(records[session] ?? []);
  @override
  Future<void> addMessage(String session, ChatEntry entry) async {
    (records[session] ??= []).add(entry);
  }

  @override
  Future<void> saveConfig(
    ServiceConfig config,
    String key,
    String imageKey,
    String videoKey,
  ) async {
    savedConfig = config;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
