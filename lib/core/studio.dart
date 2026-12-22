import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../l10n/strings.dart';
import 'api.dart';
import 'background.dart';
import 'channels.dart';
import 'failure.dart';
import 'import.dart';
import 'models.dart';
import 'share.dart';
import 'store.dart';
import 'styles.dart';
import 'tokens.dart';
import 'video.dart';
import 'webfetch.dart';

class Studio extends ChangeNotifier {
  Studio(this.store, {this.shareFile = shareWithSystem});
  final LocalStore store;
  final ShareFile shareFile;
  ServiceConfig config = const ServiceConfig();
  String key = '', imageKey = '', videoKey = '', session = '', theme = 'system';

  /// `system` follows the device language; otherwise one of [Strings.names]'
  /// keys. Kept separate from the locale the app is actually rendering in.
  String languageSetting = 'system';
  bool ready = false, onboarding = true, busy = false, reduceMotion = false;
  String? error;

  /// The raw reason behind [error] — an HTTP status plus a body snippet — so a
  /// failure can be told apart instead of every 4xx looking identical. Shown as
  /// a secondary line under the localized message.
  String? errorDetail;
  String stage = 'working';

  /// The tool running right now, so a screen that watches the Agent build
  /// something can say what it is waiting for instead of a generic spinner.
  String? runningTool;

  /// Tokens the service reported for this turn so far. Null until a reply
  /// carries usage; reset when a new turn starts.
  TokenUsage? turnUsage;

  /// Messages typed while an Agent turn is running. They are not part of the
  /// request in flight; they join the history once every call of the current
  /// assistant message has a result, so tool pairing stays intact.
  final List<String> _queued = [];

  /// A queued message that could not be sent: the turn ended by asking a
  /// question, by failing, or by being stopped. The composer takes it back.
  String? _draft;

  bool _agentTurn = false;

  int get queuedCount => _queued.length;

  /// What the queued line previews: the first message, since the composer is
  /// too narrow to list them all.
  String? get queuedPreview => _queued.isEmpty ? null : _queued.first;

  /// Queues one message for the running Agent turn. Returns false when there
  /// is no turn to interject into, or when the text is a slash command — those
  /// need an idle app and stay in the composer instead.
  bool interject(String prompt) {
    if (!busy || !_agentTurn) return false;
    final text = prompt.trim();
    if (text.isEmpty || text.startsWith('/')) return false;
    _queued.add(text);
    notifyListeners();
    return true;
  }

  void clearQueued() {
    if (_queued.isEmpty) return;
    _queued.clear();
    notifyListeners();
  }

  /// Takes the message the composer should show after a turn that could not
  /// carry the queue. Clears it, so the same text is never restored twice.
  String? takeDraft() {
    final draft = _draft;
    _draft = null;
    return draft;
  }

  /// Joins everything queued into one user message. In order, so an
  /// interjection reads the way it was typed.
  String? _drainQueue() {
    if (_queued.isEmpty) return null;
    final text = _queued.join('\n\n');
    _queued.clear();
    notifyListeners();
    return text;
  }

  /// Ids this conversation has been shown. A model may reference or delete
  /// only pictures it has actually seen, so a mistyped or invented id cannot
  /// reach an asset the user never mentioned.
  final Set<String> _seenImages = {};

  /// Set when the model asked the user a question: the turn stops after that
  /// tool result, and the user's next message is the answer.
  bool _asked = false;
  List<Asset> gallery = [], galleryRefs = [], agentRefs = [];

  /// Files the user imported for the next message. Their text is folded into
  /// that message when it is sent, so the transcript keeps the source and the
  /// model sees it again on every later request.
  List<ImportedDocument> documents = [];
  List<ChatEntry> chat = [];
  List<ImageJob> jobs = [];
  Set<String> favorites = {};
  ImageOptions imageOptions = const ImageOptions();

  /// Video settings: the model id, the endpoint path it is asked at, and the
  /// parameters the next clip is submitted with. Kept next to the image
  /// options so both live in the same saved settings.
  VideoOptions videoOptions = const VideoOptions();
  String videoModel = videoModels.first.id;
  String videoPath = 'videos';
  List<Asset> videos = [];

  /// The models configured per service, keyed by [modelServices]. Kept apart
  /// from [config]: a library outlives the selection, so switching models must
  /// not delete the others, and picking one back must not need retyping it.
  Map<String, List<ModelEntry>> modelLibrary = const {};

  /// Style packs the user wrote, in the order they were added.
  List<ImageStyle> customStyles = const [];

  /// Configured official and custom API channels, plus per-role routing.
  List<ApiChannel> channels = [
    for (final spec in officialChannelSpecs) ApiChannel.fromOfficial(spec),
  ];
  Map<String, String> channelKeys = const {};
  ChannelRouting channelRouting = const ChannelRouting();
  CancelToken? _cancel;
  StudioApi? _api;
  Map<String, dynamic> _conversationSettings = {};
  Future<void> _favoriteUpdates = Future<void>.value();

  /// Job ids whose row was deleted while the request was still in flight. The
  /// completion handler has already read its own state by then, so the id is
  /// remembered to keep it from writing the deleted row back.
  final _deletedJobs = <String>{};

  /// The job whose request is in flight. A download retry keeps its row in the
  /// failed/unknown state, so the state alone cannot tell whether cancelling it
  /// is safe.
  String? _activeJob;

  /// The summary of the turns that no longer fit into the request window, and
  /// how many messages of [chat] it covers. Kept for this conversation only:
  /// it is a request optimisation, not something the transcript displays.
  String? _summary;
  int _summaryUpTo = 0;

  /// Roughly how many tokens the tool schemas cost on every request. Counted
  /// once because the list is constant.
  static final int _toolTokens = estimateTokens(jsonEncode(agentTools));

  /// The turn arriving right now, so a reply can be read while it is written
  /// instead of appearing all at once when it ends.
  String streamingText = '', streamingReasoning = '';
  DateTime _streamTick = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  void _stream(AgentDelta delta) {
    streamingText += delta.text;
    streamingReasoning += delta.reasoning;
    // Repainting for every fragment of a fast stream is what makes a phone
    // stutter, so the display refreshes at a fixed rate instead.
    final now = DateTime.now();
    if (now.difference(_streamTick).inMilliseconds < 80) return;
    _streamTick = now;
    notifyListeners();
  }

  void _clearStream() {
    streamingText = '';
    streamingReasoning = '';
    _streamTick = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  }

  ServiceConfig get activeConfig => config.copyWith(
    agentModel: _conversationSettings['agentModel'] as String?,
    imageModel: _conversationSettings['imageModel'] as String?,
  );
  AgentOptions get agentOptions {
    final profiles = _conversationSettings['agentProfiles'] as Map?;
    final value = profiles?[activeConfig.agentModel];
    return value is Map
        ? AgentOptions.fromJson(Map<String, dynamic>.from(value))
        : activeConfig.agentOptions;
  }

  /// Roughly what the next request would carry, counted the way the compaction
  /// budget counts it: system prompt, tool schemas and the whole history.
  int get contextTokensUsed =>
      estimateTokens(agentOptions.requestPrompt) +
      _toolTokens +
      estimateHistoryTokens(chat) +
      8;

  /// The ceiling the user set for this model; 0 means "no automatic cut".
  int get contextTokensLimit => agentOptions.contextTokens;

  Future<void> _loadConversationSettings() async {
    _conversationSettings = Map<String, dynamic>.from(
      jsonDecode(await store.setting('conversation:$session') ?? '{}') as Map,
    );
  }

  Future<void> _saveConversationSettings(Map<String, dynamic> value) async {
    await store.setSetting('conversation:$session', jsonEncode(value));
    _conversationSettings = value;
    notifyListeners();
  }

  Future<void> switchModel(String model, {required bool agent}) async {
    if (busy) return;
    if (model.trim().isEmpty) {
      throw FormatException(agent ? 'missingAgentModel' : 'missingImageModel');
    }
    await _saveConversationSettings({
      ..._conversationSettings,
      agent ? 'agentModel' : 'imageModel': model.trim(),
    });
  }

  Future<void> setAgentOptions(AgentOptions value) async {
    if (busy) return;
    value.validate(config.protocol);
    await _saveConversationSettings({
      ..._conversationSettings,
      'agentProfiles': {
        ...?_conversationSettings['agentProfiles'] as Map?,
        activeConfig.agentModel: value.toJson(),
      },
    });
  }

  Future<void> resetConversationOptions() async {
    if (busy) return;
    await _saveConversationSettings({});
  }

  Future<void> initialize() async {
    config = await store.config();
    key = await store.apiKey();
    imageKey = await store.imageKey();
    videoKey = await store.videoKey();
    final storedLanguage = await store.setting('language') ?? 'system';
    languageSetting =
        storedLanguage == 'system' || Strings.isSupported(storedLanguage)
        ? storedLanguage
        : 'system';
    theme = await store.setting('theme') ?? 'system';
    reduceMotion = await store.setting('reduceMotion') == 'true';
    uiStyleMode = await store.uiStyleMode();
    ambientTint = await store.setting('ambientTint') ?? 'violet';
    onboarding = await store.setting('onboardingVersion') == null;
    session = await store.setting('currentSession') ?? store.newId();
    await store.setSetting('currentSession', session);
    // A job that was mid-submission when the process died may still be running
    // on the service. Say so at startup, before another paid request is sent.
    await store.recoverJobs();
    favorites = Set<String>.from(
      jsonDecode(await store.setting('favorites') ?? '[]') as List,
    );
    imageOptions = ImageOptions.fromJson(
      jsonDecode(await store.setting('imageOptions') ?? '{}')
          as Map<String, dynamic>,
    );
    customStyles = _parseStyles(await store.setting('imageStyles'));
    // The style used to be an option here; `/style` now writes the words into
    // the prompt, so a value saved by an older build would append them twice.
    imageOptions = imageOptions.copyWith(style: '');
    videoOptions = VideoOptions.fromJson(
      jsonDecode(await store.setting('videoOptions') ?? '{}')
          as Map<String, dynamic>,
    );
    videoModel = await store.setting('videoModel') ?? videoModels.first.id;
    videoPath = await store.setting('videoPath') ?? 'videos';
    modelLibrary = {
      for (final service in modelServices) service: await _readModels(service),
    };
    await _seedModelLibrary();
    await _initializeChannels();
    await _loadConversationSettings();
    await refresh();
    await _restoreAgentReferences();
    ready = true;
    notifyListeners();
  }

  Future<void> refresh() async {
    final assets = await store.assets();
    gallery = assets
        .where((a) => a.prompt.isNotEmpty && a.mime.startsWith('image/'))
        .toList();
    videos = assets.where((a) => a.mime.startsWith('video/')).toList();
    chat = await store.messages(session);
    // Video rows keep their place in the database, but the unfinished-jobs
    // list belongs to the image path: retrying a clip with image options would
    // resubmit it to the wrong endpoint.
    jobs = (await store.jobs())
        .where((job) => job.record['kind'] != 'video')
        .toList();
    notifyListeners();
  }

  Future<void> setVideoOptions(VideoOptions value) async {
    value.validate();
    videoOptions = value;
    await store.setSetting('videoOptions', jsonEncode(value.toJson()));
    notifyListeners();
  }

  Future<void> setVideoModel(String value) async {
    videoModel = value.trim();
    await store.setSetting('videoModel', videoModel);
    notifyListeners();
  }

  Future<void> setVideoPath(String value) async {
    videoPath = value.trim().isEmpty ? 'videos' : value.trim();
    await store.setSetting('videoPath', videoPath);
    notifyListeners();
  }

  /// The models configured for one service, in the order they were added.
  List<ModelEntry> modelsOf(String service) => modelLibrary[service] ?? const [];

  /// Replaces one service's library. Normalising happens here rather than in
  /// the form: an empty id or a duplicate saved by whichever screen forgot to
  /// check would make the picker show two rows that answer the same.
  Future<void> saveModelLibrary(String service, List<ModelEntry> entries) async {
    if (busy) return;
    await _writeModels(service, ModelEntry.normalize(entries));
  }

  Future<List<ModelEntry>> _readModels(String service) async {
    final raw = await store.setting('models:$service');
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      return ModelEntry.normalize(ModelEntry.listFromJson(jsonDecode(raw)));
    } catch (_) {
      // One unreadable row must not keep the app from starting: the selected
      // model still lives in the config, which is what requests use.
      return const [];
    }
  }

  /// An install from before the library existed carries one model id per
  /// service and no list. Seed the list from that id, so the settings page
  /// does not greet an existing user with an empty library.
  Future<void> _seedModelLibrary() async {
    final selected = {
      'image': config.imageModel,
      'agent': config.agentModel,
      'video': videoModel,
    };
    for (final service in modelServices) {
      if (modelsOf(service).isNotEmpty) continue;
      final id = (selected[service] ?? '').trim();
      if (id.isEmpty) continue;
      await _writeModels(service, [ModelEntry(id: id)]);
    }
  }

  Future<void> _writeModels(String service, List<ModelEntry> entries) async {
    modelLibrary = {...modelLibrary, service: List.unmodifiable(entries)};
    await store.setSetting(
      'models:$service',
      jsonEncode([for (final entry in entries) entry.toJson()]),
    );
    notifyListeners();
  }

  /// Submits a clip, polls until the service finishes it, then stores the file
  /// beside the pictures. The record is written before the request leaves, so
  /// a process that dies mid-render leaves a row saying what was paid for.
  Future<void> submitVideo(String prompt, VideoOptions options) async {
    if (busy) return;
    options.validate();
    if (prompt.trim().isEmpty) throw const FormatException('emptyPrompt');
    if (videoModel.trim().isEmpty) {
      throw const FormatException('missingVideoModel');
    }
    final client = api;
    final model = videoModel.trim();
    final path = videoPath.trim().isEmpty ? 'videos' : videoPath.trim();
    final refs = galleryRefs.take(1).toList();
    final record = <String, dynamic>{
      'kind': 'video',
      'prompt': prompt,
      'model': model,
      'path': path,
      ...options.toJson(),
      'references': refs.map((asset) => asset.id).toList(),
    };
    busy = true;
    error = null;
    errorDetail = null;
    stage = 'working';
    _cancel = CancelToken();
    _api = client;
    final jobId = store.newId();
    notifyListeners();
    try {
      await store.job(jobId, 'submitting', record);
      final id = await client.startVideo(
        model,
        // The style words belong to this request only; the saved clip keeps
        // the prompt the user actually wrote.
        videoPrompt(prompt, options, customStyles),
        refs,
        options,
        path,
        _cancel!,
      );
      await store.job(jobId, 'rendering', {...record, 'task': id});
      var task = VideoTask(id: id, state: 'pending');
      final deadline = DateTime.now().add(const Duration(minutes: 30));
      while (!task.done && !task.failed) {
        if (DateTime.now().isAfter(deadline)) {
          throw const FormatException('videoTimeout');
        }
        await Future<void>.delayed(const Duration(seconds: 5));
        task = await client.pollVideo(id, path, _cancel!);
      }
      if (task.failed) {
        throw FormatException(
          task.message.isEmpty ? 'videoFailed' : task.message,
        );
      }
      final bytes = await client.downloadVideo(id, path, task.url, _cancel!);
      final asset = await store.saveVideo(
        bytes,
        prompt: prompt,
        parameters: {...record, 'task': id},
      );
      await store.job(jobId, 'complete', {...record, 'task': id, 'asset': asset.id});
      await refresh();
    } catch (e) {
      error = errorCode(e, submitted: true);
      errorDetail = errorDetailOf(e, secrets: [key, imageKey]);
      await store.job(jobId, 'failed', record);
    } finally {
      busy = false;
      stage = 'working';
      _cancel = null;
      client.close();
      if (_api == client) _api = null;
      notifyListeners();
    }
  }

  UiStyleMode uiStyleMode = UiStyleMode.minimal;

  bool get isAdvancedUi => uiStyleMode == UiStyleMode.advanced;

  String ambientTint = 'violet';

  Future<void> setUiStyleMode(UiStyleMode mode) async {
    if (uiStyleMode == mode) return;
    uiStyleMode = mode;
    await store.saveUiStyleMode(mode);
    notifyListeners();
  }

  Future<void> setAmbientTint(String tint) async {
    if (ambientTint == tint) return;
    ambientTint = tint;
    await store.setSetting('ambientTint', tint);
    notifyListeners();
  }

  Future<void> setLanguage(String language) async {
    final normalized =
        language == 'system' || Strings.isSupported(language) ? language : 'system';
    if (languageSetting == normalized) return;
    languageSetting = normalized;
    await store.setSetting('language', normalized);
    notifyListeners();
  }

  Future<void> replayOnboarding() async {
    onboarding = true;
    notifyListeners();
  }

  Future<void> completeOnboardingWithStyle(UiStyleMode mode) async {
    uiStyleMode = mode;
    await store.saveUiStyleMode(mode);
    await store.setSetting('onboardingVersion', '1');
    onboarding = false;
    notifyListeners();
  }

  Future<void> skipOnboarding() async {
    await store.setSetting('onboardingVersion', '1');
    onboarding = false;
    notifyListeners();
  }

  Future<void> saveSettings(
    ServiceConfig value,
    String apiKey,
    String pictureKey,
    String clipKey,
    String locale,
    String appearance,
    bool motion,
  ) async {
    if (busy) return;
    if (value.baseUrl.isNotEmpty) value.endpoint('models');
    if (value.imageBaseUrl.isNotEmpty) value.imageEndpoint('models');
    if (value.videoBaseUrl.isNotEmpty) value.videoEndpoint('models');
    for (final options in value.agentProfiles.values) {
      options.validate(value.protocol);
    }
    final probe = networkClient(value.proxy);
    probe.close();
    final language = locale == 'system' || Strings.isSupported(locale)
        ? locale
        : 'system';
    await store.saveConfig(
      value,
      apiKey.trim(),
      pictureKey.trim(),
      clipKey.trim(),
    );
    await store.setSetting('language', language);
    await store.setSetting('theme', appearance);
    await store.setSetting('reduceMotion', motion.toString());
    config = value;
    key = apiKey.trim();
    imageKey = pictureKey.trim();
    videoKey = clipKey.trim();
    languageSetting = language;
    theme = appearance;
    reduceMotion = motion;
    onboarding = false;
    notifyListeners();
  }

  StudioApi get api =>
      StudioApi(activeConfig, key, imageKey, store, videoKey: videoKey);

  String keyOfChannel(String channelId) => channelKeys[channelId] ?? '';

  ApiChannel? channelById(String id) {
    for (final channel in channels) {
      if (channel.id == id) return channel;
    }
    return null;
  }

  bool isChannelConfigured(ApiChannel channel) =>
      keyOfChannel(channel.id).trim().isNotEmpty &&
      channel.baseUrl.trim().isNotEmpty;

  ApiChannel? activeChannelFor(ChannelModelRole role) =>
      channelById(channelRouting.channelIdOf(role));

  Future<void> _initializeChannels() async {
    final rawChannels = await store.setting('channels:v1');
    final rawRouting = await store.setting('channelRouting:v1');
    List<ApiChannel> loaded = [];
    if (rawChannels != null && rawChannels.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawChannels);
        if (decoded is List) {
          loaded = [
            for (final item in decoded)
              if (item is Map)
                ApiChannel.fromJson(Map<String, dynamic>.from(item)),
          ];
        }
      } catch (_) {
        loaded = [];
      }
    }

    // Always ensure the three built-in official channels are present in order.
    final byId = {for (final c in loaded) c.id: c};
    final ordered = <ApiChannel>[
      for (final spec in officialChannelSpecs)
        byId.remove(spec.channelId) ?? ApiChannel.fromOfficial(spec),
      ...byId.values.where((c) => !c.official),
    ];

    final loadedKeys = <String, String>{};
    for (final channel in ordered) {
      try {
        final secret = await store.channelKey(channel.id);
        if (secret.isNotEmpty) loadedKeys[channel.id] = secret;
      } catch (_) {
        // Test doubles that do not implement channelKey fall back cleanly.
      }
    }

    ChannelRouting routing = rawRouting != null && rawRouting.trim().isNotEmpty
        ? ChannelRouting.fromJson(
            jsonDecode(rawRouting) as Map<String, dynamic>,
          )
        : const ChannelRouting();

    // First-run migration from single-endpoint v0.3.2 config if needed.
    if (rawChannels == null) {
      final migrated = _migrateLegacyChannels(ordered, loadedKeys, routing);
      channels = migrated.$1;
      channelKeys = migrated.$2;
      channelRouting = migrated.$3;
      await _persistChannels();
    } else {
      channels = ordered;
      channelKeys = Map.unmodifiable(loadedKeys);
      channelRouting = routing;
    }
  }

  (List<ApiChannel>, Map<String, String>, ChannelRouting)
  _migrateLegacyChannels(
    List<ApiChannel> base,
    Map<String, String> keys,
    ChannelRouting routing,
  ) {
    final list = List<ApiChannel>.of(base);
    final secretMap = Map<String, String>.of(keys);
    var route = routing;

    String? matchOrAdd(
      String url,
      String secret,
      ApiProtocol proto,
      ChannelModelRole role,
      String selectedModel,
      List<ModelEntry> library,
    ) {
      final cleanUrl = url.trim();
      final effectiveSecret = secret.trim().isNotEmpty
          ? secret.trim()
          : key.trim();
      if (cleanUrl.isEmpty && selectedModel.trim().isEmpty) return null;
      final host = (Uri.tryParse(cleanUrl)?.host ?? '').toLowerCase();

      if (host.contains('deepseek.com')) {
        if (effectiveSecret.isNotEmpty) {
          secretMap['official:deepseek'] = effectiveSecret;
        }
        return 'official:deepseek';
      }
      if (host.endsWith('klingai.com')) {
        if (effectiveSecret.isNotEmpty) {
          secretMap['official:kling'] = effectiveSecret;
        }
        return 'official:kling';
      }
      if (host.endsWith('volces.com') || host.endsWith('volcengine.com')) {
        if (effectiveSecret.isNotEmpty) {
          secretMap['official:seedance'] = effectiveSecret;
        }
        return 'official:seedance';
      }
      if (cleanUrl.isEmpty) return null;

      // Reuse an already-created custom channel when baseUrl + protocol match.
      for (var i = 0; i < list.length; i++) {
        final existing = list[i];
        if (!existing.official &&
            existing.baseUrl == cleanUrl &&
            existing.protocol == proto) {
          final mergedModels = <ChannelModelItem>[...existing.models];
          for (final entry in library) {
            if (!mergedModels.any((m) => m.id == entry.id)) {
              mergedModels.add(
                ChannelModelItem(
                  id: entry.id,
                  label: entry.alias,
                  role: role,
                ),
              );
            }
          }
          if (selectedModel.trim().isNotEmpty &&
              !mergedModels.any((m) => m.id == selectedModel.trim())) {
            mergedModels.add(
              ChannelModelItem(id: selectedModel.trim(), role: role),
            );
          }
          list[i] = existing.copyWith(models: mergedModels);
          if (effectiveSecret.isNotEmpty &&
              (secretMap[existing.id] ?? '').isEmpty) {
            secretMap[existing.id] = effectiveSecret;
          }
          return existing.id;
        }
      }

      final id = 'custom:${list.length}';
      final label = host.isNotEmpty ? host : cleanUrl;
      final items = <ChannelModelItem>[
        for (final entry in library)
          ChannelModelItem(id: entry.id, label: entry.alias, role: role),
      ];
      if (selectedModel.trim().isNotEmpty &&
          !items.any((m) => m.id == selectedModel.trim())) {
        items.add(ChannelModelItem(id: selectedModel.trim(), role: role));
      }
      list.add(
        ApiChannel(
          id: id,
          name: label,
          baseUrl: cleanUrl,
          protocol: proto,
          imageStream: config.imageStream,
          imageResponseB64: config.imageResponseB64,
          models: items,
        ),
      );
      if (effectiveSecret.isNotEmpty) secretMap[id] = effectiveSecret;
      return id;
    }

    final chatChan = matchOrAdd(
      config.baseUrl,
      key,
      config.protocol,
      ChannelModelRole.chat,
      config.agentModel,
      modelsOf('agent'),
    );
    if (chatChan != null) {
      route = route.copyWith(
        chatChannelId: chatChan,
        chatModelId: config.agentModel,
      );
    }

    final imgUrl = config.imageBaseUrl.trim().isNotEmpty
        ? config.imageBaseUrl
        : config.baseUrl;
    final imgChan = matchOrAdd(
      imgUrl,
      imageKey,
      ApiProtocol.openai,
      ChannelModelRole.image,
      config.imageModel,
      modelsOf('image'),
    );
    if (imgChan != null) {
      route = route.copyWith(
        imageChannelId: imgChan,
        imageModelId: config.imageModel,
      );
    }

    final vidUrl = config.videoBaseUrl.trim().isNotEmpty
        ? config.videoBaseUrl
        : imgUrl;
    final vidChan = matchOrAdd(
      vidUrl,
      videoKey,
      ApiProtocol.openai,
      ChannelModelRole.video,
      videoModel,
      modelsOf('video'),
    );
    if (vidChan != null) {
      route = route.copyWith(
        videoChannelId: vidChan,
        videoModelId: videoModel,
      );
    }

    return (list, Map.unmodifiable(secretMap), route);
  }

  Future<void> _persistChannels() async {
    await store.setSetting(
      'channels:v1',
      jsonEncode([for (final c in channels) c.toJson()]),
    );
    await store.setSetting(
      'channelRouting:v1',
      jsonEncode(channelRouting.toJson()),
    );
    for (final entry in channelKeys.entries) {
      try {
        await store.saveChannelKey(entry.key, entry.value);
      } catch (_) {}
    }
  }

  Future<void> upsertChannel(ApiChannel channel, {String? apiKey}) async {
    final idx = channels.indexWhere((c) => c.id == channel.id);
    final updated = List<ApiChannel>.of(channels);
    if (idx >= 0) {
      updated[idx] = channel;
    } else {
      updated.add(channel);
    }
    channels = updated;
    if (apiKey != null) {
      final nextKeys = Map<String, String>.of(channelKeys);
      nextKeys[channel.id] = apiKey.trim();
      channelKeys = Map.unmodifiable(nextKeys);
    }
    await _persistChannels();
    await _syncActiveChannelEndpoints();
    notifyListeners();
  }

  Future<void> deleteChannel(String channelId) async {
    final target = channelById(channelId);
    if (target == null || target.official) return;
    channels = [
      for (final c in channels)
        if (c.id != channelId) c,
    ];
    final nextKeys = Map<String, String>.of(channelKeys)..remove(channelId);
    channelKeys = Map.unmodifiable(nextKeys);
    try {
      await store.saveChannelKey(channelId, '');
    } catch (_) {}
    if (channelRouting.chatChannelId == channelId) {
      channelRouting = channelRouting.copyWith(
        chatChannelId: '',
        chatModelId: '',
      );
    }
    if (channelRouting.imageChannelId == channelId) {
      channelRouting = channelRouting.copyWith(
        imageChannelId: '',
        imageModelId: '',
      );
    }
    if (channelRouting.videoChannelId == channelId) {
      channelRouting = channelRouting.copyWith(
        videoChannelId: '',
        videoModelId: '',
      );
    }
    await _persistChannels();
    notifyListeners();
  }

  Future<void> setRoutingMode(bool fixedDefault) async {
    channelRouting = channelRouting.copyWith(fixedDefault: fixedDefault);
    await _persistChannels();
    notifyListeners();
  }

  /// Switches the active channel + model for [role] and immediately syncs the
  /// underlying [ServiceConfig] and credentials so requests use that channel.
  Future<void> selectChannelModel(
    ChannelModelRole role,
    String channelId,
    String modelId,
  ) async {
    if (busy) return;
    final channel = channelById(channelId);
    if (channel == null) return;
    final cleanModel = modelId.trim();
    if (cleanModel.isEmpty) return;

    channelRouting = channelRouting.withSelection(role, channelId, cleanModel);
    await _persistChannels();
    await _applyChannelToRuntime(role, channel, cleanModel);
    notifyListeners();
  }

  Future<void> _syncActiveChannelEndpoints() async {
    for (final role in ChannelModelRole.values) {
      final chan = activeChannelFor(role);
      final mod = channelRouting.modelIdOf(role);
      if (chan != null && mod.isNotEmpty) {
        await _applyChannelToRuntime(role, chan, mod);
      }
    }
  }

  Future<void> _applyChannelToRuntime(
    ChannelModelRole role,
    ApiChannel channel,
    String modelId,
  ) async {
    final secret = keyOfChannel(channel.id).trim();
    switch (role) {
      case ChannelModelRole.chat:
        config = config.copyWith(
          baseUrl: channel.baseUrl.trim(),
          protocol: channel.protocol,
          agentModel: modelId,
        );
        if (secret.isNotEmpty) key = secret;
        await store.saveConfig(config, key, imageKey, videoKey);
        await _saveConversationSettings({
          ..._conversationSettings,
          'agentModel': modelId,
        });
      case ChannelModelRole.image:
        config = config.copyWith(
          imageBaseUrl: channel.baseUrl.trim(),
          imageModel: modelId,
          imageStream: channel.imageStream,
          imageResponseB64: channel.imageResponseB64,
        );
        if (secret.isNotEmpty) imageKey = secret;
        await store.saveConfig(config, key, imageKey, videoKey);
        await _saveConversationSettings({
          ..._conversationSettings,
          'imageModel': modelId,
        });
      case ChannelModelRole.video:
        config = config.copyWith(videoBaseUrl: channel.baseUrl.trim());
        if (secret.isNotEmpty) videoKey = secret;
        await store.saveConfig(config, key, imageKey, videoKey);
        await setVideoModel(modelId);
    }
  }

  /// One-off model list for the video page, with its own short-lived client.
  Future<List<String>> fetchVideoModels() async {
    final client = api;
    try {
      return await client.listVideoModels();
    } finally {
      client.close();
    }
  }

  Future<void> pickReferences(bool agent) async {
    if (busy) return;
    final selected = await openFiles(
      acceptedTypeGroups: [
        const XTypeGroup(
          label: 'Images',
          extensions: ['png', 'jpg', 'jpeg', 'webp'],
          mimeTypes: ['image/png', 'image/jpeg', 'image/webp'],
        ),
      ],
    );
    final refs = agent ? agentRefs : galleryRefs;
    if (refs.length + selected.length > config.maxReferences) {
      throw const FormatException('referenceLimit');
    }
    // Read and check every file before writing any of them: a file that turns
    // out to be too large or not an image must not leave the earlier ones
    // behind as assets nothing in the UI can reach.
    final payloads = <Uint8List>[];
    for (final file in selected) {
      if (await file.length() > StudioApi.maxImageBytes) {
        throw const FormatException('imageTooLarge');
      }
      final bytes = await file.readAsBytes();
      sniffMime(bytes);
      payloads.add(bytes);
    }
    for (final bytes in payloads) {
      refs.add(await store.saveAsset(bytes));
    }
    notifyListeners();
  }

  /// Imports files for the Agent: pictures join the references, text and
  /// Office documents are read now so the next message carries their content.
  Future<void> importFiles() async {
    if (busy) return;
    final selected = await openFiles(
      acceptedTypeGroups: [
        const XTypeGroup(
          label: 'Images',
          extensions: ['png', 'jpg', 'jpeg', 'webp'],
          mimeTypes: ['image/png', 'image/jpeg', 'image/webp'],
        ),
        const XTypeGroup(
          label: 'Files',
          extensions: [
            'txt', 'md', 'markdown', 'rst', 'log', 'csv', 'tsv', 'json', //
            'jsonl', 'toml', 'yaml', 'yml', 'ini', 'conf', 'properties',
            'xml', 'html', 'htm', 'css', 'dart', 'js', 'jsx', 'ts', 'tsx',
            'py', 'java', 'kt', 'kts', 'swift', 'go', 'rs', 'c', 'h', 'cc',
            'cpp', 'hpp', 'cs', 'rb', 'php', 'sh', 'bash', 'zsh', 'bat',
            'ps1', 'sql', 'tex', 'srt', 'vtt', 'docx', 'pptx', 'xlsx',
          ],
          mimeTypes: [
            'text/*',
            'application/json',
            'application/xml',
            'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
            'application/vnd.openxmlformats-officedocument.presentationml.presentation',
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          ],
        ),
      ],
    );
    if (selected.isEmpty) return;
    final documentCount = selected
        .where((file) => !DocumentImport.isImage(file.name))
        .length;
    if (documents.length + documentCount > DocumentImport.maxFiles) {
      throw const FormatException('documentLimit');
    }
    // Everything is checked and decoded before anything is kept, so a bad file
    // in the middle does not leave half an import behind.
    final images = <Uint8List>[];
    final added = <ImportedDocument>[];
    for (final file in selected) {
      final size = await file.length();
      if (DocumentImport.isImage(file.name)) {
        if (size > StudioApi.maxImageBytes) {
          throw const FormatException('imageTooLarge');
        }
        final bytes = await file.readAsBytes();
        sniffMime(bytes);
        images.add(bytes);
        continue;
      }
      if (!DocumentImport.isDocument(file.name)) {
        throw const FormatException('unsupportedFile');
      }
      if (size > DocumentImport.maxBytes) {
        throw const FormatException('documentTooLarge');
      }
      added.add(
        DocumentImport.read(file.name, await file.readAsBytes()),
      );
    }
    if (agentRefs.length + images.length > config.maxReferences) {
      throw const FormatException('referenceLimit');
    }
    final total = documents.fold<int>(0, (sum, doc) => sum + doc.text.length);
    if (total + added.fold<int>(0, (sum, doc) => sum + doc.text.length) >
        DocumentImport.totalCharacters) {
      throw const FormatException('documentLimit');
    }
    for (final bytes in images) {
      agentRefs.add(await store.saveAsset(bytes));
    }
    documents.addAll(added);
    notifyListeners();
  }

  void removeDocument(int index) {
    if (busy) return;
    documents.removeAt(index);
    notifyListeners();
  }

  void removeReference(bool agent, int index) {
    if (busy) return;
    (agent ? agentRefs : galleryRefs).removeAt(index);
    notifyListeners();
  }

  /// Drops the reference images of one composer. The images themselves stay in
  /// the Gallery; only the draft loses them.
  void clearReferences(bool agent) {
    if (busy) return;
    final refs = agent ? agentRefs : galleryRefs;
    if (refs.isEmpty) return;
    refs.clear();
    notifyListeners();
  }

  void useReference(Asset asset, bool agent) {
    if (busy) return;
    if (agent) {
      agentRefs = [asset];
    } else {
      galleryRefs = [asset];
    }
    notifyListeners();
  }

  Future<void> newConversation() async {
    if (busy) return;
    session = store.newId();
    await store.setSetting('currentSession', session);
    _conversationSettings = {};
    chat = [];
    agentRefs = [];
    documents = [];
    _resetCompaction();
    notifyListeners();
  }

  Future<List<Map<String, Object?>>> conversations() => store.db.rawQuery(
    'SELECT session, MIN(id) AS first_id FROM messages GROUP BY session ORDER BY first_id DESC',
  );

  Future<void> switchConversation(String id) async {
    if (busy) return;
    session = id;
    await store.setSetting('currentSession', id);
    await _loadConversationSettings();
    chat = await store.messages(session);
    await _restoreAgentReferences();
    documents = [];
    _resetCompaction();
    notifyListeners();
  }

  void _resetCompaction() {
    _summary = null;
    _summaryUpTo = 0;
  }

  Future<void> _restoreAgentReferences() async {
    agentRefs = [];
    if (!activeConfig.vision) return;
    for (final entry in chat.reversed) {
      if (entry.role == 'assistant' && entry.assetIds.isNotEmpty) {
        final asset = await store.asset(entry.assetIds.first);
        if (asset != null) agentRefs = [asset];
        break;
      }
    }
  }

  Future<void> setImageOptions(ImageOptions value) async {
    value.validate();
    if (value.style.isNotEmpty && styleFor(value.style) == null) {
      // The pack was deleted while it was selected; fall back to no style
      // rather than sending a prompt nobody asked for.
      value = value.copyWith(style: '');
    }
    await store.setSetting('imageOptions', jsonEncode(value.toJson()));
    imageOptions = value;
    notifyListeners();
  }

  /// The style with [id], built-in or custom. Null means "no style".
  ImageStyle? styleFor(String id) => styleById(customStyles, id);

  Future<void> saveStyle(ImageStyle style) => _writeStyles([
    for (final item in customStyles)
      if (item.id != style.id) item,
    style,
  ]);

  Future<void> removeStyle(String id) async {
    await _writeStyles([
      for (final item in customStyles)
        if (item.id != id) item,
    ]);
    if (imageOptions.style == id) {
      await setImageOptions(imageOptions.copyWith(style: ''));
    }
  }

  Future<void> _writeStyles(List<ImageStyle> next) async {
    await store.setSetting(
      'imageStyles',
      jsonEncode([for (final item in next) item.toJson()]),
    );
    customStyles = next;
    notifyListeners();
  }

  /// Reads the saved packs, dropping any entry the current validation rejects
  /// so one bad row cannot stop the app from starting.
  static List<ImageStyle> _parseStyles(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    final styles = <ImageStyle>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      try {
        styles.add(ImageStyle.fromJson(Map<String, dynamic>.from(item)));
      } on FormatException {
        continue;
      }
    }
    return styles;
  }

  Future<void> toggleFavorite(Asset asset) {
    // Each toggle must read the result of the preceding write, including when
    // multiple taps arrive before SQLite has completed its first operation.
    final update = _favoriteUpdates.then((_) async {
      final next = {...favorites};
      if (!next.add(asset.id)) next.remove(asset.id);
      await store.setSetting('favorites', jsonEncode(next.toList()));
      favorites = next;
      notifyListeners();
    });
    // A failed write still reaches its caller, while the queue remains usable.
    _favoriteUpdates = update.catchError((Object _) {});
    return update;
  }

  /// Removes the image from the Gallery and from anything still naming it. The
  /// file goes with the row; a chat bubble that mentioned it shows the
  /// broken-image placeholder instead of bringing the asset back.
  Future<void> deleteAsset(Asset asset) async {
    if (busy) throw const FormatException('deleteWhileBusy');
    await store.deleteAsset(asset.id);
    gallery.removeWhere((item) => item.id == asset.id);
    galleryRefs.removeWhere((item) => item.id == asset.id);
    agentRefs.removeWhere((item) => item.id == asset.id);
    // Removal goes through the same queue as a favorite toggle; otherwise a
    // toggle that started earlier can write the deleted id back afterwards.
    final update = _favoriteUpdates.then((_) async {
      if (favorites.remove(asset.id)) {
        await store.setSetting('favorites', jsonEncode(favorites.toList()));
      }
    });
    _favoriteUpdates = update.catchError((Object _) {});
    notifyListeners();
    await update;
  }

  Future<void> deleteJob(ImageJob job) async {
    // A job with a request in flight names paid work; deleting it without
    // stopping that request would leave the work running with no record.
    if (busy && _activeJob == job.id) cancel();
    _deletedJobs.add(job.id);
    if (_activeJob == job.id) _activeJob = null;
    await store.deleteJob(job.id);
    jobs.removeWhere((item) => item.id == job.id);
    notifyListeners();
  }

  /// Writes a job state unless the record was deleted while its request was in
  /// flight. Without this the catch/finally path of a cancelled turn would
  /// restore the row the user just removed.
  Future<void> _recordJob(
    String id,
    String state,
    Map<String, dynamic> record,
  ) async {
    if (_deletedJobs.contains(id)) return;
    if (state == 'submitting') {
      _activeJob = id;
    } else if (_activeJob == id) {
      _activeJob = null;
    }
    await store.job(id, state, record);
  }

  static const _summaryPrompt =
      'You condense a long conversation so another assistant can continue it. '
      'Reply with the summary only and do not call any tool. Write in the '
      'language the conversation mostly uses. Keep facts, names, numbers, '
      'user constraints, decisions and unfinished work; drop pleasantries and '
      'repeated tool output. Use these headings: Objective, Requirements and '
      'constraints, Decisions, Done, In progress, Next steps, Relevant files '
      'or ids.';

  /// Prepares the history for one request. Below the user's token limit the
  /// conversation goes out untouched. Near it, older turns are replaced by a
  /// summary written by the same model, while the newest window stays verbatim,
  /// so tool pairing and recent wording survive.
  Future<({List<ChatEntry> history, AgentOptions options})> _prepareRequest(
    StudioApi client,
    AgentOptions options,
  ) async {
    final limit = options.contextTokens;
    final summary = _summary;
    if (limit <= 0) {
      // A manual /compact checkpoint has to survive the automatic limit being
      // off: fold it in and send everything after it.
      if (summary == null || summary.isEmpty) {
        return (history: chat, options: options);
      }
      return (
        history: chat.sublist(math.min(_summaryUpTo, chat.length)),
        options: _withSummary(options, summary),
      );
    }
    final reserve = math.max(2048, (limit * .15).round());
    final output =
        options.maxOutputTokens ??
        (client.config.protocol == ApiProtocol.anthropic ? 2048 : 1024);
    final budget = math.max(512, limit - reserve - output);
    final keep = math.min(15000, math.max(2000, limit ~/ 4));

    int cost(List<ChatEntry> history, AgentOptions settings) =>
        estimateTokens(settings.requestPrompt) +
        _toolTokens +
        estimateHistoryTokens(history) +
        8;

    if (_summary == null && cost(chat, options) <= budget) {
      return (history: chat, options: options);
    }

    var start = _splitForKeep(chat, keep);
    // The newest message is always sent verbatim: summarizing it would leave
    // the request without the instruction it exists to answer.
    if (chat.isNotEmpty) start = math.min(start, chat.length - 1);
    // A previous checkpoint may sit later than today's keep window; reusing it
    // avoids summarizing the same turns twice.
    if (_summaryUpTo > start && _summaryUpTo < chat.length) {
      start = _summaryUpTo;
    }
    while (start < chat.length - 1 && chat[start].role != 'user') {
      start++;
    }

    if (start > 0 && (_summary == null || start > _summaryUpTo)) {
      final from = _summaryUpTo <= chat.length ? _summaryUpTo : 0;
      final covered = chat.sublist(from, start);
      if (covered.isNotEmpty) {
        final previous = _summary == null
            ? ''
            : 'Previous summary:\n$_summary\n\n';
        stage = 'compacting';
        notifyListeners();
        try {
          final result = await client.converse(
            [ChatEntry('user', '$previous${_transcript(covered)}')],
            const [],
            _cancel!,
            options: const AgentOptions(
              systemPrompt: _summaryPrompt,
              maxOutputTokens: 3000,
            ),
          );
          final text = result.text.trim();
          if (text.isNotEmpty) {
            _summary = text;
            _summaryUpTo = start;
          }
        } catch (error) {
          // Stopping is the user's decision and must end the turn. Any other
          // summary failure falls back to trimming below, so a long
          // conversation still gets an answer.
          if (error is DioException && CancelToken.isCancel(error)) rethrow;
        } finally {
          stage = 'discussing';
          notifyListeners();
        }
      }
    }

    var send = chat.sublist(math.min(start, chat.length));
    var settings = options;
    // Read the checkpoint again: the block above may have just written one.
    final checkpoint = _summary;
    if (checkpoint != null && checkpoint.isNotEmpty) {
      settings = _withSummary(settings, checkpoint);
    }
    // Even a summary plus the newest window can exceed a very small limit; drop
    // whole turns from the front, never the newest message.
    while (send.length > 1 && cost(send, settings) > budget) {
      var drop = 1;
      while (drop < send.length && send[drop].role != 'user') {
        drop++;
      }
      if (drop >= send.length) drop = send.length - 1;
      send = send.sublist(drop);
      // A tool result whose assistant call was just dropped cannot be sent on
      // its own; the next request would be rejected for pairing.
      while (send.length > 1 && send.first.role == 'tool') {
        send = send.sublist(1);
      }
    }
    return (history: send, options: settings);
  }

  /// Folds the checkpoint into the system prompt, keeping the user's own
  /// standing instructions first.
  AgentOptions _withSummary(AgentOptions settings, String summary) {
    final user = settings.systemPrompt.trim();
    return settings.copyWith(
      systemPrompt: [
        if (user.isNotEmpty) user,
        '[Summary of the earlier conversation, condensed because the context '
            'window is nearly full]\n$summary',
      ].join('\n\n'),
    );
  }

  /// The manual `/compact` command: summarize everything before the newest
  /// turn and keep that turn verbatim. Unlike the automatic pass it does not
  /// depend on `contextTokens`, works on a short history, and reports how many
  /// messages it folded away.
  ///
  /// The local transcript is untouched — compaction is lossy for the model,
  /// not for the user — and the checkpoint applies to the next request.
  Future<({int compacted, int kept})> compactNow() async {
    if (busy) throw const FormatException('busy');
    if (chat.isEmpty) throw const FormatException('compactEmpty');
    var start = chat.length - 1;
    while (start > 0 && chat[start].role != 'user') {
      start--;
    }
    // Nothing older than the newest user turn means there is nothing to fold.
    if (start <= 0 || chat[start].role != 'user') {
      throw const FormatException('compactEmpty');
    }
    final client = api;
    final requestConfig = client.config;
    final options = agentOptions;
    busy = true;
    error = null;
    errorDetail = null;
    stage = 'compacting';
    _cancel = CancelToken();
    _api = client;
    notifyListeners();
    try {
      options.validate(requestConfig.protocol);
      if (key.isEmpty) throw const FormatException('missingKey');
      if (requestConfig.agentModel.trim().isEmpty) {
        throw const FormatException('missingAgentModel');
      }
      requestConfig.endpoint(requestConfig.protocol.chatPath);
      final from = math.min(_summaryUpTo, start);
      final covered = chat.sublist(from, start);
      final previous = _summary == null
          ? ''
          : 'Previous summary:\n$_summary\n\n';
      final result = await client.converse(
        [ChatEntry('user', '$previous${_transcript(covered)}')],
        const [],
        _cancel!,
        options: const AgentOptions(
          systemPrompt: _summaryPrompt,
          maxOutputTokens: 3000,
        ),
      );
      final text = result.text.trim();
      if (text.isEmpty) throw const FormatException('compactFailed');
      _summary = text;
      _summaryUpTo = start;
      return (compacted: covered.length, kept: chat.length - start);
    } finally {
      client.close();
      _api = null;
      _cancel = null;
      busy = false;
      stage = 'discussing';
      notifyListeners();
    }
  }

  /// Index where the verbatim window starts: as many newest messages as fit in
  /// [keepTokens], moved back to a user turn so no tool result is separated
  /// from the assistant call that produced it.
  int _splitForKeep(List<ChatEntry> history, int keepTokens) {
    var tokens = 0;
    var start = history.length;
    while (start > 0) {
      final next = estimateHistoryTokens([history[start - 1]]);
      if (tokens + next > keepTokens) break;
      tokens += next;
      start--;
    }
    while (start > 0 && start < history.length && history[start].role != 'user') {
      start--;
    }
    return start;
  }

  String _transcript(Iterable<ChatEntry> entries) => entries.map((entry) {
    final calls = entry.calls.isEmpty
        ? ''
        : '\nCalls: ${entry.calls.map((call) => '${call.name}(${jsonEncode(call.arguments)})').join('; ')}';
    final label = entry.role == 'tool'
        ? 'Tool result${entry.name == null ? '' : ' (${entry.name})'}'
        : entry.role;
    final thought = entry.reasoning.isEmpty
        ? ''
        : '\nThinking: ${entry.reasoning}';
    return '$label: ${entry.text}$calls$thought';
  }).join('\n\n');

  Future<void> submit(
    String prompt,
    bool agent,
    ImageOptions options, {
    VoidCallback? onAccepted,
  }) async {
    if (busy) {
      if (agent && _agentTurn) interject(prompt);
      return;
    }
    // Imported files become part of the message, so a later request replays the
    // source along with the question that referred to it.
    final message = agent
        ? DocumentImport.compose(prompt, documents)
        : prompt.trim();
    if (message.isEmpty) throw const FormatException('emptyPrompt');
    final refs = List<Asset>.of(agent ? agentRefs : galleryRefs);
    final client = api;
    final requestConfig = client.config;
    final requestAgentOptions = agentOptions;
    try {
      options.validate();
      if (!agent) {
        client.validateGeneration(prompt, refs, options);
      } else {
        requestAgentOptions.validate(requestConfig.protocol);
        if (key.isEmpty) throw const FormatException('missingKey');
        if (requestConfig.agentModel.trim().isEmpty) {
          throw const FormatException('missingAgentModel');
        }
        requestConfig.endpoint(requestConfig.protocol.chatPath);
        if (refs.isNotEmpty && !config.vision) {
          throw const FormatException('visionDisabled');
        }
      }
    } catch (_) {
      client.close();
      rethrow;
    }
    busy = true;
    _agentTurn = agent;
    error = null;
    errorDetail = null;
    _asked = false;
    if (agent) turnUsage = null;
    stage = agent ? 'discussing' : 'working';
    _cancel = CancelToken();
    _api = client;
    String? jobId;
    Map<String, dynamic>? record;
    final created = <Asset>[];
    var answerSaved = false;
    // Hold the process while the turn runs, so swiping the task away does not
    // stop the work; the service is stopped in the finally below.
    unawaited(
      Background.begin(
        title: _backgroundString('turnRunning'),
        body: _cut(message),
      ),
    );
    notifyListeners();
    try {
      String? imagePrompt = message;
      String reply = '';
      String reasoning = '';
      // What the gallery path asks the image service for. The Agent derives
      // its options per call, from the ratio that call carries.
      final jobOptions = options;
      if (agent) {
        await store.addMessage(
          session,
          ChatEntry(
            'user',
            message,
            assetIds: refs.map((a) => a.id).toList(),
          ),
        );
        documents = [];
        onAccepted?.call();
        chat = await store.messages(session);
        notifyListeners();
        // One turn is not one request: the model may call a tool, read the
        // result and decide to call another. The cap keeps a loop that never
        // settles from spending the whole session.
        const maxSteps = 32;
        for (var step = 0; step < maxSteps; step++) {
          // The last request is a wrap-up: tools are left out, so the model has
          // to say what it finished and what is left instead of starting a call
          // the loop would cut off without an answer.
          final wrapUp = step == maxSteps - 1;
          final stepOptions = wrapUp
              ? requestAgentOptions.copyWith(
                  systemPrompt:
                      '${requestAgentOptions.systemPrompt}\n\n'
                      '[Turn budget reached: you cannot call more tools. '
                      'Summarize what you completed and what remains, then stop.]',
                )
              : requestAgentOptions;
          final prepared = await _prepareRequest(client, stepOptions);
          final result = requestConfig.streamAgent
              ? await client.converseStream(
                  prepared.history,
                  refs,
                  _cancel!,
                  options: prepared.options,
                  allowTools: !wrapUp,
                  onDelta: _stream,
                )
              : await client.converse(
                  prepared.history,
                  refs,
                  _cancel!,
                  options: prepared.options,
                  allowTools: !wrapUp,
                );
          reply = result.text;
          reasoning = result.reasoning;
          final usage = result.usage;
          if (usage != null) {
            turnUsage = (turnUsage ?? const TokenUsage(0, 0)) + usage;
          }
          if (wrapUp || result.calls.isEmpty) break;
          await store.addMessage(
            session,
            ChatEntry(
              'assistant',
              result.text,
              model: requestConfig.agentModel,
              reasoning: result.reasoning,
              calls: result.calls,
            ),
          );
          chat = await store.messages(session);
          _clearStream();
          for (var index = 0; index < result.calls.length; index++) {
            final call = result.calls[index];
            final before = created.length;
            String output;
            try {
              output = await _runCall(
                client,
                call,
                refs,
                options,
                created,
                onJob: (id, row) {
                  jobId = id;
                  record = row;
                },
              );
            } catch (e) {
              // A tool failure is a result for the model, not the end of the
              // turn. Cancellation is the one exception: the user asked to
              // stop, so the turn ends.
              await store.addMessage(
                session,
                ChatEntry(
                  'tool',
                  'Tool failed: ${errorCode(e)}',
                  callId: call.id,
                  name: call.name,
                ),
              );
              chat = await store.messages(session);
              if (errorCode(e) == 'cancelled') rethrow;
              continue;
            }
            // The pictures this call made belong to the call, so the
            // transcript shows them where they were produced instead of
            // collecting every one of them under the final answer.
            await store.addMessage(
              session,
              ChatEntry(
                'tool',
                output,
                callId: call.id,
                name: call.name,
                assetIds: created
                    .sublist(before)
                    .map((asset) => asset.id)
                    .toList(),
              ),
            );
            chat = await store.messages(session);
            if (_asked) {
              // A question ends the turn. The calls behind it were named by
              // the assistant message too, so answer them before stopping.
              for (final rest in result.calls.skip(index + 1)) {
                await store.addMessage(
                  session,
                  ChatEntry(
                    'tool',
                    'Not run: the user was asked a question and the turn ended.',
                    callId: rest.id,
                    name: rest.name,
                  ),
                );
              }
              chat = await store.messages(session);
              break;
            }
          }
          if (_asked) break;
          // Every call of this assistant message now has a result, so a user
          // message can sit between it and the next request without breaking
          // the pairing either protocol requires.
          final interjection = _drainQueue();
          if (interjection != null) {
            await store.addMessage(session, ChatEntry('user', interjection));
            chat = await store.messages(session);
            notifyListeners();
          }
        }
        // Every image above was produced by a call; the single-shot path below
        // belongs to the gallery.
        imagePrompt = null;
      }
      final galleryPrompt = imagePrompt;
      if (galleryPrompt != null) {
        stage = 'working';
        notifyListeners();
        client.validateGeneration(galleryPrompt, refs, jobOptions);
        final candidateJobId = store.newId();
        // `jobId` and `record` are written from inside the loop's callback, so
        // Dart never promotes them to non-null. The row and its id stay local
        // here and are only copied out for the catch block.
        final row = <String, dynamic>{
          'prompt': galleryPrompt,
          'references': refs.map((a) => a.id).toList(),
          'model': requestConfig.imageModel,
          ...jobOptions.toJson(),
          'createdAt': DateTime.now().toIso8601String(),
          'session': agent ? session : null,
        };
        record = row;
        await _recordJob(candidateJobId, 'submitting', row);
        jobId = candidateJobId;
        if (!agent) onAccepted?.call();
        jobs = await store.jobs();
        notifyListeners();
        created.addAll(
          await _runJob(
            client,
            candidateJobId,
            row,
            galleryPrompt,
            refs,
            jobOptions,
          ),
        );
      }
      if (agent) {
        _clearStream();
        if (!_asked) {
          await store.addMessage(
            session,
            ChatEntry(
              'assistant',
              reply,
              model: requestConfig.agentModel,
              reasoning: reasoning,
            ),
          );
        }
        answerSaved = true;
        if (created.isNotEmpty && requestConfig.vision) {
          agentRefs = [created.first];
        }
      }
      await refresh();
    } catch (e) {
      error = errorCode(e, submitted: jobId != null);
      errorDetail = errorDetailOf(e, secrets: [key, imageKey]);
      // Stopping is usually a way to get a word in, so the part that was
      // already written stays in the transcript and in the next request's
      // context instead of vanishing with the spinner.
      if (agent && !answerSaved && streamingText.trim().isNotEmpty) {
        await store.addMessage(
          session,
          ChatEntry(
            'assistant',
            streamingText,
            model: requestConfig.agentModel,
            reasoning: streamingReasoning,
            // A stopped turn keeps its text, but it is not a finished answer.
            aborted: error == 'cancelled',
          ),
        );
        chat = await store.messages(session);
      }
      final failedJob = jobId;
      if (failedJob != null) {
        final uncertain =
            error == 'unknown' ||
            error == 'cancelled' ||
            error == 'incompleteImageStream';
        await _recordJob(failedJob, uncertain ? 'unknown' : 'failed', {
          ...record!,
          'error': error,
          'detail': errorDetail,
          if (e is ImageApiException && e.outputs.isNotEmpty)
            'outputs': e.outputs,
        });
        jobs = await store.jobs();
      }
    } finally {
      // A normal end carries the queue into a new turn. A question, a failure
      // or a stop hands it back to the composer instead: sending it
      // automatically would answer the question with the wrong text, or repeat
      // the same request into the endpoint that just failed.
      final asked = _asked;
      final failed = error != null;
      String? continuation;
      if (_queued.isNotEmpty) {
        final text = _queued.join('\n\n');
        _queued.clear();
        if (!asked && !failed) {
          continuation = text;
        } else {
          _draft = _draft == null ? text : '$_draft\n\n$text';
        }
      }
      client.close();
      _api = null;
      _cancel = null;
      busy = false;
      _agentTurn = false;
      _asked = false;
      _clearStream();
      unawaited(Background.end());
      // The platform only shows this when no activity is on screen, and it
      // never posts one for a turn the user stopped on purpose.
      if (error != 'cancelled') {
        unawaited(
          Background.notify(
            title: _backgroundString(error == null ? 'turnDone' : 'turnFailed'),
            body: error == null
                ? _cut(prompt.trim())
                : _backgroundString(error!),
          ),
        );
      }
      notifyListeners();
      final next = continuation;
      if (next != null) {
        unawaited(Future<void>(() => submit(next, true, imageOptions)));
      }
    }
  }

  Future<void> retryDownload(ImageJob job) async {
    if (busy) return;
    final outputs = List<String>.from(job.record['outputs'] as List? ?? []);
    if (outputs.isEmpty) return;
    final client = api;
    busy = true;
    error = null;
    errorDetail = null;
    stage = 'downloading';
    _cancel = CancelToken();
    _api = client;
    _activeJob = job.id;
    notifyListeners();
    try {
      final images = await client.downloadImages(outputs, _cancel!);
      final created = <Asset>[];
      // Recovery payloads can contain large Base64 images. Once downloaded,
      // keep the saved files as the source of truth and release those copies.
      final parameters = Map<String, dynamic>.of(job.record)..remove('outputs');
      final references = List<String>.from(
        job.record['references'] as List? ?? [],
      );
      for (final bytes in images) {
        // Recovery goes through the same measurement as a fresh generation, or
        // a retried image would keep showing only the requested size.
        final actual = imageSizeOf(bytes);
        created.add(
          await store.saveAsset(
            bytes,
            prompt: job.prompt,
            parentId: references.isEmpty ? null : references.first,
            parameters: actual == null
                ? parameters
                : {...parameters, 'actualSize': actual},
          ),
        );
      }
      await _recordJob(job.id, 'complete', {
        ...parameters,
        'assets': created.map((a) => a.id).toList(),
      });
      await _attachResults(job.record, created, client.config.vision);
      await refresh();
    } catch (e) {
      error = errorCode(e);
      errorDetail = errorDetailOf(e, secrets: [key, imageKey]);
      await _recordJob(job.id, 'failed', {
        ...job.record,
        'error': error,
        'detail': errorDetail,
      });
      jobs = await store.jobs();
    } finally {
      client.close();
      _api = null;
      _cancel = null;
      _activeJob = null;
      busy = false;
      notifyListeners();
    }
  }

  /// Notification text in the language the app is showing. A plain unit test
  /// has no binding, so an unresolvable platform locale falls back to English
  /// instead of failing the turn.
  String _backgroundString(String key) {
    final setting = languageSetting;
    final code = setting == 'system' ? _platformLanguage() : setting;
    return Strings(code).t(key);
  }

  String _platformLanguage() {
    try {
      return Strings.resolve([
        WidgetsBinding.instance.platformDispatcher.locale,
      ]);
    } on Object {
      return 'en';
    }
  }

  String _cut(String text) {
    final runes = text.runes.toList();
    return runes.length <= 100
        ? text
        : '${String.fromCharCodes(runes.take(100))}…';
  }

  /// Fetches one public page for the model. The executor owns the address
  /// rules; its codes become a readable result instead of ending the turn.
  ///
  /// The app fetches the page itself, because that is the only path that can
  /// report the status the page really returned, the number of bytes it really
  /// sent and the address the redirects really ended at. The service is asked
  /// only when the page refuses this client (403 or 429) and markdown was
  /// wanted: sites that filter unknown clients still open up for it, while
  /// every readable page keeps the app's own numbers.
  Future<String> _fetch(StudioApi client, AgentCall call) async {
    final String url;
    try {
      url = _argText(call, 'url');
    } on FormatException {
      return 'Invalid arguments for fetch_url: pass an absolute http(s) URL.';
    }
    final format =
        (call.arguments['format'] as String?)?.trim().toLowerCase() == 'text'
        ? FetchFormat.text
        : FetchFormat.markdown;
    // A refused port answers in single-digit milliseconds and a server that
    // never replies burns the whole deadline; the number is what tells the two
    // apart, so every failure carries it.
    final watch = Stopwatch()..start();
    try {
      final result = await fetchUrl(url, format: format);
      return result.asToolResult();
    } on FormatException catch (error) {
      final code = error.message;
      if (client.isDeepSeek &&
          format == FetchFormat.markdown &&
          fetchWantsService(code)) {
        try {
          final page = await client.fetchPage(url);
          return FetchResult(
            url: url,
            status: int.parse(code.substring(12)),
            bytes: utf8.encode(page.content).length,
            text: page.content,
            truncated: false,
            title: page.title,
            server: true,
          ).asToolResult();
        } on Object {
          // The service could not help either; the page's own answer stands.
        }
      }
      final ms = watch.elapsedMilliseconds;
      return switch (code) {
        'fetchScheme' => 'fetch_url needs an absolute http or https URL.',
        'fetchPrivate' =>
          'fetch_url refused: the address is loopback, private or '
              'link-local. Only public http(s) pages can be fetched.',
        'fetchContentType' =>
          'fetch_url refused: the response is not readable text.',
        'fetchTimeout' => 'fetch_url timed out after $ms ms.',
        'fetchRefused' =>
          'fetch_url failed: connection refused after $ms ms — nothing is '
              'listening on that host and port.',
        'fetchDns' =>
          'fetch_url failed: the host name did not resolve ($ms ms).',
        'fetchTls' =>
          'fetch_url failed: the TLS handshake failed ($ms ms) — wrong port '
              'for https, or an untrusted certificate.',
        'fetchReset' =>
          'fetch_url failed: the connection was reset by the server '
              '($ms ms).',
        'fetchUnreachable' =>
          'fetch_url failed: the host was unreachable ($ms ms).',
        'fetchHttp' =>
          'fetch_url failed: the server closed the connection without a '
              'complete reply ($ms ms).',
        'fetchProxy' => 'fetch_url cannot run through a proxy.',
        'fetchRedirect' || 'fetchRedirects' =>
          'fetch_url refused: an invalid or endless redirect.',
        _ when code.startsWith('fetchStatus ') =>
          'fetch_url failed: unexpected HTTP ${code.substring(12)} '
              '($ms ms).',
        _ => 'fetch_url failed: $code ($ms ms).',
      };
    } on Object catch (error) {
      return 'fetch_url failed: the page could not be reached '
          '(${watch.elapsedMilliseconds} ms, ${error.runtimeType}).';
    }
  }

  /// The gallery, as the model sees it: ids, dates and prompts, newest first,
  /// followed by the records that never produced a picture. Those records are
  /// rows in the same Gallery, so a model asked to tidy up has to see them.
  Future<String> _listImages(AgentCall call) async {
    final requested = call.arguments['limit'];
    final limit = requested is int ? requested.clamp(1, 50) : 20;
    final query = (call.arguments['query'] as String? ?? '').trim().toLowerCase();
    bool matches(String prompt) =>
        query.isEmpty || prompt.toLowerCase().contains(query);
    final matched = gallery
        .where((asset) => matches(asset.prompt))
        .take(limit)
        .toList();
    final records = jobs
        .where((job) => matches('${job.record['prompt'] ?? ''}'))
        .take(limit)
        .toList();
    if (matched.isEmpty && records.isEmpty) {
      return query.isEmpty
          ? 'The gallery is empty.'
          : 'No picture matches "$query".';
    }
    _seenImages.addAll(matched.map((asset) => asset.id));
    _seenImages.addAll(records.map((job) => job.id));
    return [
      if (matched.isNotEmpty) ...[
        'Pictures, newest first (id · date · prompt):',
        for (final asset in matched)
          '${asset.id} · ${asset.createdAt.toIso8601String().split('T').first} · '
              '${asset.prompt.isEmpty ? '(no prompt)' : asset.prompt}',
      ],
      if (records.isNotEmpty) ...[
        'Records that produced no picture, newest first '
            '(id · date · state · prompt):',
        for (final job in records)
          '${job.id} · ${_dayOf(job.record['createdAt'])} · '
              '${_recordState(job)} · ${_promptOf(job.record)}',
      ],
    ].join('\n');
  }

  String _dayOf(Object? stamp) => stamp is String ? stamp.split('T').first : '';

  String _promptOf(Map<String, dynamic> record) {
    final prompt = '${record['prompt'] ?? ''}';
    return prompt.isEmpty ? '(no prompt)' : prompt;
  }

  String _recordState(ImageJob job) => switch (job.state) {
    'submitting' => 'still submitting',
    'unknown' => 'result unknown, possibly billed',
    _ => 'failed${job.record['error'] == null ? '' : ' (${job.record['error']})'}',
  };

  /// Removes one picture, or one record that never produced a picture, after
  /// the user asked for it. The id has to come from an earlier result in this
  /// conversation; anything else is refused, because a wrong id here destroys
  /// artwork and there is no undo.
  Future<String> _deleteImage(AgentCall call) async {
    final id = (call.arguments['image_id'] as String? ?? '').trim();
    if (id.isEmpty) return 'delete_image needs an image_id.';
    if (!_seenImages.contains(id)) {
      return 'delete_image refused: $id was not listed in this conversation. '
          'Call list_images first and use an id it returned.';
    }
    final asset = await store.asset(id);
    if (asset == null) {
      for (final job in jobs) {
        if (job.id != id) continue;
        await deleteJob(job);
        return 'Deleted the record $id ("${_promptOf(job.record)}") that never '
            'produced a picture.';
      }
      return 'No picture or record has the id $id.';
    }
    await store.deleteAsset(id);
    galleryRefs.removeWhere((item) => item.id == id);
    agentRefs.removeWhere((item) => item.id == id);
    await refresh();
    return 'Deleted ${asset.id} ("${asset.prompt}"). It is gone from the gallery.';
  }

  String _askUser(AgentCall call) {
    try {
      final question = _argText(call, 'question').trim();
      if (question.isEmpty) throw const FormatException('invalidTool');
      final options = _argList(call, 'options');
      _asked = true;
      final choices = options.isEmpty
          ? ''
          : ' Options: ${options.join(' / ')}.';
      return 'Question for the user: $question$choices '
          'The turn ends here; the user\'s next message is the answer.';
    } on FormatException {
      return 'Invalid arguments for ask_user.';
    }
  }

  String _argText(AgentCall call, String key) {
    final value = call.arguments[key];
    if (value is! String) throw const FormatException('invalidTool');
    return value;
  }

  List<String> _argList(AgentCall call, String key) {
    final value = call.arguments[key];
    if (value is! List) throw const FormatException('invalidTool');
    return [for (final item in value) if (item is String) item];
  }

  /// Runs one tool call and returns the text the model sees as its result.
  ///
  /// An unknown name is answered as an error result instead of thrown: being
  /// told "no such tool" lets the model try something else, which is the whole
  /// point of a multi-step turn.
  Future<String> _runCall(
    StudioApi client,
    AgentCall call,
    List<Asset> refs,
    ImageOptions options,
    List<Asset> created, {
    required void Function(String id, Map<String, dynamic> record) onJob,
  }) async {
    runningTool = call.name;
    notifyListeners();
    try {
      return await _executeCall(
        client,
        call,
        refs,
        options,
        created,
        onJob: onJob,
      );
    } finally {
      runningTool = null;
      notifyListeners();
    }
  }

  /// The Agent's `generate_video`: the submit → poll → download path the video
  /// page uses, with the newest conversation image as the first frame unless
  /// the call names one. The clip is named in the tool result so the model can
  /// refer to it, and it lands on the video page rather than in the transcript.
  Future<String> _generateVideoCall(
    StudioApi client,
    AgentCall call,
    List<Asset> created,
  ) async {
    final parsed = validateVideoCall(call.arguments);
    final options = VideoOptions(
      ratio: parsed.ratio,
      resolution: parsed.resolution,
      seconds: parsed.seconds,
      watermark: parsed.watermark,
      cameraFixed: parsed.cameraFixed,
      seed: parsed.seed,
      style: parsed.style,
    );
    final model = parsed.model.isNotEmpty
        ? parsed.model
        : videoModel.trim().isEmpty
        ? videoModels.first.id
        : videoModel.trim();
    final path = videoPath.trim().isEmpty ? 'videos' : videoPath.trim();
    // The keyframe a shot starts from has to be nameable: with several shots in
    // one turn, "the picture in the composer" is whichever was checked, not the
    // one this call just made.
    final known = <Asset>[...created, ...gallery]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final fallback = agentRefs.isEmpty ? '' : agentRefs.first.id;
    final requested = _argText(call, 'image_id').trim();
    final wanted = firstFrameId(
      requested,
      known.map((asset) => asset.id).toList(),
      fallback,
    );
    if (requested.isNotEmpty && wanted.isEmpty) {
      return 'Unknown image_id "$requested". Use an id returned by '
          'generate_image, or "last" for the newest picture.';
    }
    final byId = <String, Asset>{
      for (final asset in [...known, ...agentRefs]) asset.id: asset,
    };
    final refs = <Asset>[if (byId[wanted] != null) byId[wanted]!];
    final record = <String, dynamic>{
      'kind': 'video',
      'prompt': parsed.prompt,
      'model': model,
      'path': path,
      ...options.toJson(),
      'references': refs.map((asset) => asset.id).toList(),
    };
    final jobId = store.newId();
    await store.job(jobId, 'submitting', record);
    stage = 'working';
    notifyListeners();
    final id = await client.startVideo(
      model,
      videoPrompt(parsed.prompt, options, customStyles),
      refs,
      options,
      path,
      _cancel!,
    );
    await store.job(jobId, 'rendering', {...record, 'task': id});
    var task = VideoTask(id: id, state: 'pending');
    final deadline = DateTime.now().add(const Duration(minutes: 30));
    while (!task.done && !task.failed) {
      if (DateTime.now().isAfter(deadline)) {
        throw const FormatException('videoTimeout');
      }
      await Future<void>.delayed(const Duration(seconds: 5));
      task = await client.pollVideo(id, path, _cancel!);
    }
    if (task.failed) {
      throw FormatException(
        task.message.isEmpty ? 'videoFailed' : task.message,
      );
    }
    final bytes = await client.downloadVideo(id, path, task.url, _cancel!);
    final asset = await store.saveVideo(
      bytes,
      prompt: parsed.prompt,
      parameters: {...record, 'task': id},
    );
    await store.job(jobId, 'complete', {
      ...record,
      'task': id,
      'asset': asset.id,
    });
    await refresh();
    return jsonEncode({
      'video_id': asset.id,
      'ratio': options.ratio,
      'resolution': options.resolution,
      'seconds': options.seconds,
      if (wanted.isNotEmpty) 'first_frame': wanted,
      'note': 'Saved to the video page; it cannot be shown in the conversation.',
    });
  }

  Future<String> _executeCall(
    StudioApi client,
    AgentCall call,
    List<Asset> refs,
    ImageOptions options,
    List<Asset> created, {
    required void Function(String id, Map<String, dynamic> record) onJob,
  }) async {
    switch (call.name) {
      case 'fetch_url':
        return _fetch(client, call);
      case 'list_images':
        return _listImages(call);
      case 'delete_image':
        return _deleteImage(call);
      case 'ask_user':
        return _askUser(call);
      case 'generate_video':
        return _generateVideoCall(client, call, created);
    }
    if (call.name != imageTool['name']) {
      return 'Unknown tool "${call.name}": this build has no such tool.';
    }
    final parsed = validateToolCall(call.arguments);
    final jobOptions = options.copyWith(
      size: parsed.aspectRatio == null ? null : sizePresets[parsed.aspectRatio]!,
      quality: parsed.quality,
      style: parsed.style,
    );
    // Pictures the model named itself win over the ones attached in the app,
    // so "use image 3 from the gallery as the reference" behaves as asked.
    var input = refs;
    if (parsed.referenceIds.isNotEmpty) {
      final picked = <Asset>[];
      for (final wanted in parsed.referenceIds) {
        if (!_seenImages.contains(wanted)) {
          return 'generate_image refused: $wanted was not listed in this '
              'conversation. Call list_images first and use an id it returned.';
        }
        final asset = await store.asset(wanted);
        if (asset != null) picked.add(asset);
      }
      if (picked.isEmpty) {
        return 'None of those reference_ids exist any more.';
      }
      if (picked.length > client.config.maxReferences) {
        return 'Too many reference pictures: this model takes at most '
            '${client.config.maxReferences}.';
      }
      input = picked;
    }
    stage = 'working';
    notifyListeners();
    final id = store.newId();
    final record = <String, dynamic>{
      'prompt': parsed.prompt,
      'references': input.map((asset) => asset.id).toList(),
      'model': client.config.imageModel,
      ...jobOptions.toJson(),
      'createdAt': DateTime.now().toIso8601String(),
      'session': session,
    };
    await _recordJob(id, 'submitting', record);
    onJob(id, record);
    jobs = await store.jobs();
    notifyListeners();
    final watch = Stopwatch()..start();
    try {
      final assets = await _runJob(
        client,
        id,
        record,
        parsed.prompt,
        input,
        jobOptions,
      );
      created.addAll(assets);
      _seenImages.addAll(assets.map((asset) => asset.id));
      if (assets.isEmpty) return 'The image service returned no image.';
      final ids = assets.map((asset) => asset.id).join(', ');
      return 'Generated ${assets.length} image(s). image_id: $ids.';
    } catch (e) {
      if (errorCode(e) == 'cancelled') rethrow;
      // A failed image is a tool result, not the end of the turn: the text
      // model gets the code and decides whether to retry, change the prompt,
      // or ask the user. Only a failing text-model request ends the turn.
      final code = errorCode(e);
      final detail = errorDetailOf(
        e,
        secrets: [key, imageKey],
        elapsed: watch.elapsed,
      );
      final uncertain =
          code == 'unknown' ||
          code == 'cancelled' ||
          code == 'incompleteImageStream';
      await _recordJob(id, uncertain ? 'unknown' : 'failed', {
        ...record,
        'error': code,
        'detail': detail,
        if (e is ImageApiException && e.outputs.isNotEmpty)
          'outputs': e.outputs,
      });
      jobs = await store.jobs();
      notifyListeners();
      return 'Image generation failed ($code)'
          '${detail == null ? '' : ': $detail'}. '
          'You may retry with a different prompt or aspect ratio, or ask the '
          'user what to do with ask_user.';
    }
  }

  /// Runs one recorded generation and files whatever it returns. A fresh
  /// submission and a retry both finish their job through here, so the two
  /// cannot drift apart in what they store.
  Future<List<Asset>> _runJob(
    StudioApi client,
    String jobId,
    Map<String, dynamic> record,
    String prompt,
    List<Asset> refs,
    ImageOptions options,
  ) async {
    final images = await client.generate(
      // The style words belong to this request only; the asset keeps the prompt
      // the user actually wrote.
      withStyle(prompt, styleFor(options.style)),
      refs,
      options,
      _cancel!,
    );
    final created = <Asset>[];
    for (final bytes in images) {
      // What gets recorded is the size measured from the bytes, not the one that
      // was asked for: a request for a wide size can come back square, and the
      // Gallery needs the measured one to show that at all.
      final actual = imageSizeOf(bytes);
      created.add(
        await store.saveAsset(
          bytes,
          prompt: prompt,
          parentId: refs.isEmpty ? null : refs.first.id,
          parameters: actual == null ? record : {...record, 'actualSize': actual},
        ),
      );
    }
    await _recordJob(jobId, 'complete', {
      ...record,
      'assets': created.map((a) => a.id).toList(),
    });
    return created;
  }

  /// Files the images a job produced into the conversation that asked for them.
  Future<void> _attachResults(
    Map<String, dynamic> record,
    List<Asset> created,
    bool vision,
  ) async {
    final targetSession = record['session'] as String?;
    if (targetSession == null || created.isEmpty) return;
    await store.addMessage(
      targetSession,
      ChatEntry('assistant', '', assetIds: created.map((a) => a.id).toList()),
    );
    if (targetSession == session && vision) agentRefs = [created.first];
  }

  /// Picks an unfinished job back up from the record it left behind.
  ///
  /// A job the service answered but whose images were never downloaded only
  /// needs the download repeated; one that never got an answer is submitted
  /// again from its own prompt and references. This is what lets a turn survive
  /// the phone killing the app in the background: the record is written before
  /// the request goes out, so the work can be resumed instead of vanishing with
  /// the process.
  Future<void> retryJob(ImageJob job) async {
    if (busy) return;
    final outputs = List<String>.from(job.record['outputs'] as List? ?? []);
    if (outputs.isNotEmpty) return retryDownload(job);
    final prompt = job.prompt;
    if (prompt.trim().isEmpty) return;
    final options = job.options;
    final refs = <Asset>[];
    for (final id in List<String>.from(
      job.record['references'] as List? ?? [],
    )) {
      final asset = await store.asset(id);
      if (asset != null) refs.add(asset);
    }
    // The record names the model this job was submitted to. The model may have
    // been switched since, and a retry that silently ran on the current one
    // would file the result under a model that never produced it.
    final recorded = job.record['model'] as String?;
    final client = StudioApi(
      recorded == null || recorded.isEmpty
          ? activeConfig
          : activeConfig.copyWith(imageModel: recorded),
      key,
      imageKey,
      store,
      videoKey: videoKey,
    );
    busy = true;
    error = null;
    errorDetail = null;
    stage = 'working';
    _cancel = CancelToken();
    _api = client;
    notifyListeners();
    try {
      client.validateGeneration(prompt, refs, options);
      await _recordJob(job.id, 'submitting', job.record);
      jobs = await store.jobs();
      notifyListeners();
      final created = await _runJob(
        client,
        job.id,
        job.record,
        prompt,
        refs,
        options,
      );
      await _attachResults(job.record, created, client.config.vision);
      await refresh();
    } catch (e) {
      error = errorCode(e, submitted: true);
      errorDetail = errorDetailOf(e, secrets: [key, imageKey]);
      await _recordJob(job.id, 'failed', {
        ...job.record,
        'error': error,
        'detail': errorDetail,
        if (e is ImageApiException && e.outputs.isNotEmpty)
          'outputs': e.outputs,
      });
      jobs = await store.jobs();
    } finally {
      client.close();
      _api = null;
      _cancel = null;
      busy = false;
      notifyListeners();
    }
  }

  /// Removes a conversation and the settings that belong to it. The images it
  /// produced stay in the Gallery: they are the user's work, not chat state.
  Future<void> deleteConversation(String id) async {
    if (busy) return;
    // Unfinished work outlives the conversation: the images a job may still
    // produce are the user's, but a job that kept naming the deleted session
    // would bring it back as a conversation holding one image.
    for (final job in await store.jobs()) {
      if (job.record['session'] != id) continue;
      await _recordJob(job.id, job.state, {...job.record, 'session': null});
    }
    await store.deleteSession(id);
    if (id == session) {
      session = store.newId();
      await store.setSetting('currentSession', session);
      _conversationSettings = {};
      chat = [];
      agentRefs = [];
      _resetCompaction();
    }
    await refresh();
  }

  void cancel() {
    _cancel?.cancel();
  }

  Future<void> export(Asset asset) async {
    final bytes = await store.file(asset).readAsBytes();
    if (Platform.isAndroid) {
      await const MethodChannel(
        'app.imagyn/media',
      ).invokeMethod<String>('saveImage', {
        'bytes': bytes,
        'name': 'Imagyn-${asset.id}${p.extension(asset.path)}',
        'mime': asset.mime,
      });
    } else {
      final target = await getSaveLocation(
        suggestedName: 'Imagyn-${asset.id}${p.extension(asset.path)}',
      );
      if (target != null) {
        await XFile.fromData(bytes, mimeType: asset.mime).saveTo(target.path);
      }
    }
  }

  /// Opens the system share sheet for one picture. The sheet is also the
  /// "open with" path: every app that can read the type is offered there.
  Future<void> shareAsset(Asset asset) async {
    final prompt = asset.prompt.trim();
    await shareFile(store.file(asset).path, prompt.isEmpty ? null : prompt);
  }

  @override
  void dispose() {
    _cancel?.cancel();
    _api?.close();
    super.dispose();
  }
}

String errorCode(Object error, {bool submitted = false}) {
  if (error is ImageApiException) return error.code;
  if (error is FormatException) return error.message;
  if (error is PlatformException) return error.code;
  if (error is DioException) {
    if (CancelToken.isCancel(error)) return 'cancelled';
    final status = error.response?.statusCode;
    if (status == 401 || status == 403) return 'authError';
    if (status == 429) return 'rateLimit';
    // Requests carrying the key never follow a redirect, so a 3xx reaching this
    // point means the endpoint tried to hand the request to another address.
    if (status != null && status >= 300 && status < 400) {
      return 'redirectBlocked';
    }
    if (status != null && status >= 400 && status < 500) return 'serviceError';
    if (submitted) return 'unknown';
  }
  return submitted ? 'unknown' : 'error';
}

/// The server's own words about a failure: the HTTP status and the start of the
/// response body. Kept separate from [errorCode] because it is diagnostic text,
/// not a localizable message — without it every 4xx reads the same and nobody
/// can tell a bad key from a wrong path from a proxy block.
///
/// [secrets] are the API keys in play. They are stripped before the text is
/// returned: a gateway or a compatible service may echo the request (including
/// its `Authorization` header) back inside an error body, and this text is
/// rendered in the UI.
String? errorDetailOf(
  Object failure, {
  List<String> secrets = const [],
  Duration? elapsed,
}) {
  final ms = elapsed == null ? null : '${elapsed.inMilliseconds} ms';
  if (failure is ImageApiException) {
    final detail = redact(failure.detail, secrets);
    final clipped = detail.length > 500 ? '${detail.substring(0, 500)}…' : detail;
    return [clipped, ?ms].where((part) => part.isNotEmpty).join(' · ');
  }
  if (failure is DioException) {
    final response = failure.response;
    final status = response?.statusCode;
    final body = _bodyText(response?.data);
    var text = redact(body, secrets);
    if (text.length > 300) text = '${text.substring(0, 300)}…';
    final code = connectionCodeOf(failure) ?? providerCodeOf(status, body);
    // A gateway may say whether trying again is worth it; its word wins over
    // the guess made from the code alone.
    final hint = response?.headers.value('x-should-retry')?.trim().toLowerCase();
    final retryable = switch (hint) {
      'true' => true,
      'false' => false,
      _ => code?.retryable ?? false,
    };
    final parts = <String>[
      if (code != null) code.id,
      if (retryable) 'retryable',
      ?ms,
      if (status != null) 'HTTP $status',
      if (text.isNotEmpty) text,
      ?requestIdOf(response),
    ];
    // A failure with no status and no body is the connection layer giving up.
    // Naming the exception type is the difference between an empty string and
    // something a reader can act on.
    if (parts.isEmpty) parts.add(failure.type.name);
    return redact(parts.join(' · '), secrets);
  }
  if (failure is FormatException) return failure.message;
  return redact(failure.toString(), secrets);
}

/// The transport failure, named the way the operating system names it. A
/// refusal and a timeout are the same "connection failed" to Dio, and they send
/// a reader to opposite places: a closed port versus a server that never
/// answered.
FailureCode? connectionCodeOf(DioException failure) {
  switch (failure.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
      return FailureCode.timeout;
    case DioExceptionType.badCertificate:
      return FailureCode.tlsFailure;
    default:
      break;
  }
  final error = failure.error;
  if (error is TimeoutException) return FailureCode.timeout;
  if (error is HandshakeException || error is TlsException) {
    return FailureCode.tlsFailure;
  }
  if (error is SocketException) {
    final code = error.osError?.errorCode;
    final text = '${error.message} ${error.osError?.message ?? ''}'.toLowerCase();
    if (text.contains('refused') || code == 111 || code == 61) {
      return FailureCode.connectionRefused;
    }
    if (text.contains('host lookup') ||
        text.contains('name or service not known') ||
        text.contains('nodename nor servname') ||
        code == 7 ||
        code == 8) {
      return FailureCode.dnsFailure;
    }
    if (text.contains('reset') || code == 104 || code == 54) {
      return FailureCode.connectionReset;
    }
    if (text.contains('timed out') || code == 110) return FailureCode.timeout;
    if (text.contains('unreachable') || code == 101 || code == 113) {
      return FailureCode.hostUnreachable;
    }
    return FailureCode.socketError;
  }
  if (failure.type == DioExceptionType.connectionError) {
    return FailureCode.socketError;
  }
  return null;
}

/// The gateway's own sentence, turned into a code of ours.
///
/// A relay that answers `503 No available compatible accounts` has said
/// something specific — there is no account behind it right now — and folding
/// that into "the upstream is broken" throws away the only part that tells the
/// user whether to wait, switch keys, or top up.
FailureCode? providerCodeOf(int? status, String body) {
  final text = body.toLowerCase();
  if (text.contains('no available compatible accounts')) {
    return FailureCode.providerNoAccount;
  }
  if (text.contains('insufficient_quota') ||
      text.contains('exceeded your current quota') ||
      text.contains('billing')) {
    return FailureCode.quota;
  }
  if (text.contains('invalid_api_key') || text.contains('incorrect api key')) {
    return FailureCode.auth;
  }
  if (status == 429) return FailureCode.rateLimit;
  if (status == 401 || status == 403) return FailureCode.auth;
  if (status != null && status >= 500) return FailureCode.providerUpstream;
  if (status != null && status >= 400) return FailureCode.httpStatus;
  return null;
}

/// The identifier a gateway puts on its side of the request, if it sent one.
/// Without it a report of a failure cannot be matched to anything on the
/// provider's logs.
String? requestIdOf(Response<dynamic>? response) {
  if (response == null) return null;
  for (final name in const [
    'x-request-id',
    'x-oneapi-request-id',
    'x-new-api-request-id',
    'cf-ray',
    'x-amzn-requestid',
  ]) {
    final value = response.headers.value(name)?.trim();
    if (value != null && value.isNotEmpty) return 'req $value';
  }
  final data = response.data;
  if (data is Map) {
    for (final key in const ['request_id', 'requestId', 'trace_id']) {
      final value = data[key];
      if (value is String && value.isNotEmpty && value.length <= 64) {
        return 'req $value';
      }
    }
  }
  return null;
}

/// A response body as text, whether the gateway sent JSON or plain words.
String _bodyText(Object? data) {
  if (data == null) return '';
  if (data is String) return data.trim();
  try {
    return jsonEncode(data);
  } on Object {
    return data.toString();
  }
}

/// Removes anything credential-shaped from diagnostic text: the configured keys
/// themselves, plus the usual auth fields a gateway may echo back.
String redact(String text, List<String> secrets) {
  var result = text;
  for (final secret in secrets) {
    final trimmed = secret.trim();
    if (trimmed.length >= 4) result = result.replaceAll(trimmed, '[REDACTED]');
  }
  // Dart's RegExp is ECMAScript syntax, which has no inline `(?i)` flag — an
  // invalid pattern throws at construction, so the case-insensitivity has to be
  // passed as an argument. (The analyzer's valid_regexps lint is what caught
  // this: a Python port of the same pattern proves nothing, because Python does
  // accept `(?i)`.)
  result = result.replaceAllMapped(
    RegExp(
      r'(authorization|api[_-]?key|x-api-key)("?\s*[:=]\s*"?)[^\s",}]+',
      caseSensitive: false,
    ),
    (match) => '${match[1]}${match[2]}[REDACTED]',
  );
  return result.replaceAll(
    RegExp(r'bearer\s+[A-Za-z0-9._\-]{8,}', caseSensitive: false),
    'Bearer [REDACTED]',
  );
}
