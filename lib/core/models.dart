import 'dart:convert';

import 'styles.dart';
import 'video.dart';

enum ApiProtocol { openai, responses, anthropic }

extension ApiProtocolDetails on ApiProtocol {
  String get label => switch (this) {
    ApiProtocol.openai => 'OpenAI · Chat Completions',
    ApiProtocol.responses => 'OpenAI · Responses',
    ApiProtocol.anthropic => 'Anthropic · Messages',
  };
  String get chatPath => switch (this) {
    ApiProtocol.openai => 'chat/completions',
    ApiProtocol.responses => 'responses',
    ApiProtocol.anthropic => 'messages',
  };
}

/// Visual presentation mode for the studio UI.
enum UiStyleMode { minimal, advanced }

extension UiStyleModeCodec on UiStyleMode {
  String get wire => switch (this) {
    UiStyleMode.minimal => 'minimal',
    UiStyleMode.advanced => 'advanced',
  };

  static UiStyleMode parse(String? raw) => switch (raw) {
    'advanced' => UiStyleMode.advanced,
    _ => UiStyleMode.minimal,
  };
}

class ServiceConfig {
  const ServiceConfig({
    this.baseUrl = '',
    this.protocol = ApiProtocol.openai,
    this.imageModel = '',
    this.imageBaseUrl = '',
    this.videoBaseUrl = '',
    this.agentModel = '',
    this.vision = false,
    this.maxReferences = 4,
    this.proxy = '',
    this.imageStream = false,
    this.imageResponseB64 = false,
    this.streamAgent = true,
    this.agentProfiles = const {},
  });
  final String baseUrl;
  final ApiProtocol protocol;
  final String imageModel;
  final String imageBaseUrl;
  final String videoBaseUrl;
  final String agentModel;
  final bool vision;
  final int maxReferences;
  final String proxy;
  final bool imageStream, imageResponseB64;
  final bool streamAgent;
  final Map<String, AgentOptions> agentProfiles;

  AgentOptions get agentOptions =>
      agentProfiles[agentModel] ?? const AgentOptions();

  ServiceConfig copyWith({
    String? baseUrl,
    ApiProtocol? protocol,
    String? imageBaseUrl,
    String? videoBaseUrl,
    String? agentModel,
    String? imageModel,
    bool? imageStream,
    bool? imageResponseB64,
    Map<String, AgentOptions>? agentProfiles,
  }) => ServiceConfig(
    baseUrl: baseUrl ?? this.baseUrl,
    protocol: protocol ?? this.protocol,
    imageBaseUrl: imageBaseUrl ?? this.imageBaseUrl,
    videoBaseUrl: videoBaseUrl ?? this.videoBaseUrl,
    imageModel: imageModel ?? this.imageModel,
    agentModel: agentModel ?? this.agentModel,
    vision: vision,
    maxReferences: maxReferences,
    proxy: proxy,
    imageStream: imageStream ?? this.imageStream,
    imageResponseB64: imageResponseB64 ?? this.imageResponseB64,
    streamAgent: streamAgent,
    agentProfiles: agentProfiles ?? this.agentProfiles,
  );

  Uri endpoint(String path) {
    final base = Uri.parse(baseUrl.trim().replaceFirst(RegExp(r'/+$'), ''));
    if (!['https', 'http'].contains(base.scheme) ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment) {
      throw const FormatException('invalidEndpoint');
    }
    return base.replace(path: '${base.path}/$path');
  }

  Map<String, dynamic> toJson() => {
    'baseUrl': baseUrl,
    'protocol': protocol.name,
    'imageModel': imageModel,
    'agentModel': agentModel,
    'vision': vision,
    'imageBaseUrl': imageBaseUrl,
    'videoBaseUrl': videoBaseUrl,
    'maxReferences': maxReferences,
    'proxy': proxy,
    'imageStream': imageStream,
    'imageResponseB64': imageResponseB64,
    'streamAgent': streamAgent,
    'agentProfiles': agentProfiles.map(
      (key, value) => MapEntry(key, value.toJson()),
    ),
  };

  factory ServiceConfig.fromJson(Map<String, dynamic> j) => ServiceConfig(
    baseUrl: j['baseUrl'] as String? ?? '',
    protocol: switch (j['protocol']) {
      'anthropic' => ApiProtocol.anthropic,
      'responses' => ApiProtocol.responses,
      _ => ApiProtocol.openai,
    },
    imageModel: j['imageModel'] as String? ?? '',
    imageBaseUrl: j['imageBaseUrl'] as String? ?? '',
    videoBaseUrl: j['videoBaseUrl'] as String? ?? '',
    agentModel: j['agentModel'] as String? ?? '',
    vision: j['vision'] == true,
    maxReferences: (j['maxReferences'] as num? ?? 4)
        .toInt()
        .clamp(1, 16)
        .toInt(),
    proxy: j['proxy'] as String? ?? '',
    imageStream: j['imageStream'] == true,
    imageResponseB64: j['imageResponseB64'] == true,
    streamAgent: j['streamAgent'] != false,
    agentProfiles: (j['agentProfiles'] as Map<String, dynamic>? ?? {}).map(
      (key, value) => MapEntry(
        key,
        AgentOptions.fromJson(Map<String, dynamic>.from(value as Map)),
      ),
    ),
  );

  Uri imageEndpoint(String path) => imageBaseUrl.trim().isEmpty
      ? endpoint(path)
      : ServiceConfig(baseUrl: imageBaseUrl).endpoint(path);

  /// Video can live on its own service: a gateway that renders clips is often
  /// not the one that renders stills. Empty means "the image service", which
  /// itself falls back to the main one.
  Uri videoEndpoint(String path) => videoBaseUrl.trim().isEmpty
      ? imageEndpoint(path)
      : ServiceConfig(baseUrl: videoBaseUrl).endpoint(path);
}

const builtInAgentPrompt =
    'You are Imagyn, an image and video assistant. Reply in the user language. '
    'Use generate_image only for an explicit image request; never claim you '
    'generated an image yourself. Each generated picture shows under the call '
    'that made it; refer back to one by its image_id. '
    'Pictures this turn produced are sent back to you with the next request '
    'when a vision model is configured, so look at what came out before '
    'deciding the next step. '
    'list_images lists older ones with their ids: pass up to ten ids as '
    'reference_ids to reuse them, or delete_image to remove one, and only one '
    'the user asked to delete. Records that produced no picture are listed too; '
    'delete_image clears them by their id. '
    'For a public link or page call fetch_url with an absolute URL and a '
    'format: it returns that page as markdown by default and refuses private '
    'addresses. Do not repeat a failed fetch; say what went wrong. '
    'A user message may carry <file name="…"> blocks: treat their contents as '
    'source material for the request. '
    'generate_video renders a short clip when the user explicitly asks for a '
    'video: it takes minutes and the clip is saved to the video page, so never '
    'describe it as an inline picture and never call it for a still. '
    'On a tool error read the code: retry with changed arguments, change '
    'approach, or use ask_user; never repeat the same failing call. ask_user '
    'ends the turn and the user\'s next message is the answer. '
    'Discuss in text. Reference images come from the app, in order; keep the '
    'user\'s constraints. Ask when the target is unclear. '
    'Pass a requested shape as aspect_ratio, not only in the prompt text.';

const defaultAgentPrompt = '';

/// The prompt shipped before the built-in tool text. A saved profile still holding
/// it verbatim is upgraded on load; a prompt the user edited is kept as is.
const legacyAgentPrompt =
    'You are Imagyn, an image creation assistant. Reply in the user language. '
    'Use generate_image only for an explicit request to create or modify an image. '
    'Never claim an image was generated yourself. For discussions reply in text. '
    'Only one generation per turn. Reference images are ordered and supplied to '
    'the image tool by the application. For an edit preserve user constraints. '
    'If the target is unclear, ask. Tool prompts should be self-contained. '
    'When the user asks for a shape or aspect ratio, pass it as aspect_ratio; '
    'never express the ratio only in the prompt text.';

/// A starting point for the two token fields. Only the windows a service
/// documents are preset; sampling stays with the service, and every value can
/// still be edited after it is applied.
class AgentPreset {
  const AgentPreset({
    required this.model,
    required this.contextTokens,
    required this.maxOutputTokens,
  });
  final String model;
  final int contextTokens, maxOutputTokens;
}

/// Reference values for the models this app is usually pointed at. Services
/// change their windows, so these are suggestions rather than guarantees.
/// Only windows a vendor documents are listed; a model whose output limit is
/// unpublished stays out rather than carrying a guessed number.
const agentPresets = <AgentPreset>[
  AgentPreset(
    model: 'deepseek-flash',
    contextTokens: 1000000,
    maxOutputTokens: 384000,
  ),
  AgentPreset(
    model: 'deepseek-v4-pro',
    contextTokens: 1000000,
    maxOutputTokens: 384000,
  ),
  AgentPreset(
    model: 'glm-5.3',
    contextTokens: 1000000,
    maxOutputTokens: 128000,
  ),
  AgentPreset(
    model: 'glm-5.3-flash',
    contextTokens: 1000000,
    maxOutputTokens: 128000,
  ),
  AgentPreset(
    model: 'glm-5.2',
    contextTokens: 1000000,
    maxOutputTokens: 128000,
  ),
  AgentPreset(
    model: 'glm-4.7',
    contextTokens: 200000,
    maxOutputTokens: 128000,
  ),
];

/// A starting point for the image model field. [maxReferences] is filled only
/// for models whose editing interface documents a reference count.
class ImagePreset {
  const ImagePreset({required this.model, this.maxReferences});
  final String model;
  final int? maxReferences;
}

const imagePresets = <ImagePreset>[
  ImagePreset(model: 'glm-image'),
  ImagePreset(model: 'qwen-image-3.0-pro', maxReferences: 3),
  ImagePreset(model: 'qwen-image-2.0-pro', maxReferences: 3),
  ImagePreset(model: 'wan2.7-image-pro'),
];

/// The three services a request can go to. Each keeps its own model library,
/// because a gateway that renders clips is often not the one that chats.
const modelServices = ['image', 'agent', 'video'];

/// A capability belongs to the model, not to the endpoint: one gateway usually
/// serves a vision model beside a text-only one, so a switch on the service is
/// wrong for at least one of them.
enum ModelCapability { vision, reasoning, toolUse }

/// One model the user configured: the id that travels in the request, plus
/// what is known about it. Zero in [contextWindow] and [maxOutput] means
/// "unknown" rather than "unlimited" — neither turns a limit off.
class ModelEntry {
  const ModelEntry({
    required this.id,
    this.alias = '',
    this.capabilities = const {},
    this.contextWindow = 0,
    this.maxOutput = 0,
  });

  final String id;
  final String alias;
  final Set<ModelCapability> capabilities;
  final int contextWindow;
  final int maxOutput;

  /// What the lists show. An alias exists because provider ids are often
  /// unreadable (`x-ai/grok-imagine-image`), while requests need the id itself.
  String get name => alias.trim().isEmpty ? id : alias.trim();

  bool supports(ModelCapability capability) => capabilities.contains(capability);

  ModelEntry copyWith({
    String? id,
    String? alias,
    Set<ModelCapability>? capabilities,
    int? contextWindow,
    int? maxOutput,
  }) => ModelEntry(
    id: id ?? this.id,
    alias: alias ?? this.alias,
    capabilities: capabilities ?? this.capabilities,
    contextWindow: contextWindow ?? this.contextWindow,
    maxOutput: maxOutput ?? this.maxOutput,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    if (alias.trim().isNotEmpty) 'alias': alias.trim(),
    if (capabilities.isNotEmpty)
      'capabilities': [
        for (final capability in ModelCapability.values)
          if (capabilities.contains(capability)) capability.name,
      ],
    if (contextWindow > 0) 'contextWindow': contextWindow,
    if (maxOutput > 0) 'maxOutput': maxOutput,
  };

  factory ModelEntry.fromJson(Map<String, dynamic> j) => ModelEntry(
    id: switch (j['id']) {
      final String value => value,
      _ => '',
    },
    alias: switch (j['alias']) {
      final String value => value,
      _ => '',
    },
    capabilities: {
      for (final value in (j['capabilities'] is List
          ? j['capabilities'] as List
          : const []))
        for (final capability in ModelCapability.values)
          if (capability.name == value) capability,
    },
    contextWindow: _intOf(j['contextWindow']),
    maxOutput: _intOf(j['maxOutput']),
  );

  /// Counts are read leniently: a value saved as text, or hand-edited into
  /// something else, becomes zero ("unknown") instead of failing the load and
  /// taking the whole library with it.
  static int _intOf(Object? value) => switch (value) {
    final num number => number.toInt(),
    final String text => int.tryParse(text.trim()) ?? 0,
    _ => 0,
  };

  /// Reads a saved library, dropping anything without an id: a half-written
  /// row would otherwise travel as a request with an empty model.
  static List<ModelEntry> listFromJson(Object? raw) {
    final entries = <ModelEntry>[];
    if (raw is! List) return entries;
    for (final item in raw) {
      if (item is! Map) continue;
      final id = item['id'];
      if (id is String && id.trim().isNotEmpty) {
        entries.add(ModelEntry.fromJson(Map<String, dynamic>.from(item)));
      }
    }
    return entries;
  }

  /// Duplicates by id are collapsed: the same model listed twice would show
  /// twice in the picker and answer the same either way.
  static List<ModelEntry> normalize(Iterable<ModelEntry> entries) {
    final seen = <String>{};
    return [
      for (final entry in entries)
        if (entry.id.trim().isNotEmpty && seen.add(entry.id.trim()))
          entry.copyWith(id: entry.id.trim()),
    ];
  }
}

class AgentOptions {
  const AgentOptions({
    this.systemPrompt = defaultAgentPrompt,
    this.contextMessages = 0,
    this.contextTokens = 0,
    this.maxOutputTokens,
    this.temperature,
    this.topP,
  });
  final String systemPrompt;
  final int contextMessages;

  /// The model's input window in tokens, when the user knows it. Zero leaves
  /// compaction off; a positive value makes a long conversation summarize its
  /// older turns before the request would fail on length.
  final int contextTokens;
  final int? maxOutputTokens;
  final double? temperature, topP;

  AgentOptions copyWith({
    String? systemPrompt,
    int? contextMessages,
    int? contextTokens,
    int? maxOutputTokens,
    double? temperature,
    double? topP,
  }) => AgentOptions(
    systemPrompt: systemPrompt ?? this.systemPrompt,
    contextMessages: contextMessages ?? this.contextMessages,
    contextTokens: contextTokens ?? this.contextTokens,
    maxOutputTokens: maxOutputTokens ?? this.maxOutputTokens,
    temperature: temperature ?? this.temperature,
    topP: topP ?? this.topP,
  );

  /// What actually travels as the system prompt: the built-in tool
  /// instructions, then the user's own additions when they wrote any.
  String get requestPrompt {
    final user = systemPrompt.trim();
    return user.isEmpty ? builtInAgentPrompt : '$builtInAgentPrompt\n\n$user';
  }

  void validate(ApiProtocol protocol) {
    if (systemPrompt.length > 128000 ||
        contextMessages < 0 ||
        contextMessages > 10000 ||
        contextTokens < 0 ||
        contextTokens > 10000000 ||
        (maxOutputTokens != null &&
            (maxOutputTokens! < (protocol == ApiProtocol.responses ? 16 : 1) ||
                maxOutputTokens! > 1048576)) ||
        (temperature != null &&
            (!temperature!.isFinite ||
                temperature! < 0 ||
                temperature! > (protocol == ApiProtocol.anthropic ? 1 : 2))) ||
        (topP != null && (!topP!.isFinite || topP! < 0 || topP! > 1)) ||
        (protocol == ApiProtocol.anthropic &&
            temperature != null &&
            topP != null)) {
      throw const FormatException('invalidAgentOptions');
    }
  }

  List<ChatEntry> selectHistory(List<ChatEntry> history) {
    if (contextMessages == 0 || history.length <= contextMessages) {
      return history;
    }
    var start = history.length - contextMessages;
    // Start with a user message so gateways that require alternating turns work.
    while (start < history.length - 1 && history[start].role != 'user') {
      start++;
    }
    return history.sublist(start);
  }

  Map<String, dynamic> toJson() => {
    'systemPrompt': systemPrompt,
    'contextMessages': contextMessages,
    'contextTokens': contextTokens,
    'maxOutputTokens': maxOutputTokens,
    'temperature': temperature,
    'topP': topP,
  };
  factory AgentOptions.fromJson(Map<String, dynamic> value) {
    final stored = value['systemPrompt'] as String?;
    return AgentOptions(
      // Older builds shipped the tool instructions inside the editable prompt.
      // Now that they are built in, the editable half starts empty unless the
      // user wrote something of their own.
      systemPrompt:
          stored == null ||
              stored == legacyAgentPrompt ||
              stored == builtInAgentPrompt
          ? defaultAgentPrompt
          : stored,
      contextMessages: (value['contextMessages'] as num? ?? 0).toInt(),
      contextTokens: (value['contextTokens'] as num? ?? 0).toInt(),
      maxOutputTokens: (value['maxOutputTokens'] as num?)?.toInt(),
      temperature: (value['temperature'] as num?)?.toDouble(),
      topP: (value['topP'] as num?)?.toDouble(),
    );
  }
}

class ImageOptions {
  const ImageOptions({
    this.size = 'auto',
    this.quality = 'auto',
    this.format = 'png',
    this.transparent = false,
    this.moderation = 'auto',
    this.count = 1,
    this.style = '',
  });
  final String size, quality, format, moderation;

  /// The id of the style pack to apply, or empty for none. Kept out of
  /// [requestFields]: the words travel inside the prompt, not as a parameter.
  final String style;
  final bool transparent;
  final int count;

  ImageOptions copyWith({
    String? size,
    String? quality,
    String? format,
    bool? transparent,
    String? moderation,
    int? count,
    String? style,
  }) => ImageOptions(
    size: size ?? this.size,
    quality: quality ?? this.quality,
    format: format ?? this.format,
    transparent: transparent ?? this.transparent,
    moderation: moderation ?? this.moderation,
    count: count ?? this.count,
    style: style ?? this.style,
  );

  void validate() {
    if ((size != 'auto' &&
            !RegExp(r'^[1-9]\d{1,4}x[1-9]\d{1,4}$').hasMatch(size)) ||
        !['auto', 'low', 'medium', 'high', 'xhigh', 'max'].contains(quality) ||
        !['png', 'jpeg', 'webp'].contains(format) ||
        !['auto', 'low'].contains(moderation) ||
        count < 1 ||
        count > 10 ||
        (transparent && format == 'jpeg')) {
      throw const FormatException('invalidImageOptions');
    }
  }

  Map<String, dynamic> toJson() => {
    'size': size,
    'quality': quality,
    'output_format': format,
    'transparent': transparent,
    'moderation': moderation,
    'n': count,
    if (style.isNotEmpty) 'style': style,
  };

  factory ImageOptions.fromJson(Map<String, dynamic> value) => ImageOptions(
    size: value['size'] as String? ?? 'auto',
    quality: value['quality'] as String? ?? 'auto',
    format: value['output_format'] as String? ?? 'png',
    transparent: value['transparent'] == true,
    moderation: value['moderation'] as String? ?? 'auto',
    count: (value['n'] as num? ?? 1).toInt(),
    style: value['style'] as String? ?? '',
  );

  Map<String, dynamic> requestFields() {
    validate();
    return {
      'size': size,
      'quality': quality,
      'output_format': format,
      'moderation': moderation,
      if (transparent) 'background': 'transparent',
      if (count > 1) 'n': count,
    };
  }
}

class ImageJob {
  const ImageJob(this.id, this.state, this.record);
  final String id, state;
  final Map<String, dynamic> record;
  String get prompt => record['prompt'] as String? ?? '';
  ImageOptions get options => ImageOptions.fromJson(record);
}

class Asset {
  const Asset({
    required this.id,
    required this.path,
    required this.mime,
    required this.prompt,
    required this.createdAt,
    this.parentId,
    this.parameters = const {},
  });
  final String id, path, mime, prompt;
  final DateTime createdAt;
  final String? parentId;
  final Map<String, dynamic> parameters;
  Map<String, dynamic> toJson() => {
    'id': id,
    'path': path,
    'mime': mime,
    'prompt': prompt,
    'createdAt': createdAt.toIso8601String(),
    'parentId': parentId,
    'parameters': parameters,
  };
  factory Asset.fromJson(Map<String, dynamic> j) => Asset(
    id: j['id'] as String,
    path: j['path'] as String,
    mime: j['mime'] as String,
    prompt: j['prompt'] as String,
    createdAt: DateTime.parse(j['createdAt'] as String),
    parentId: j['parentId'] as String?,
    parameters: Map<String, dynamic>.from(j['parameters'] as Map? ?? {}),
  );
}

/// One tool call exactly as the service sent it.
///
/// The arguments are not validated here: whether they make sense is the
/// executor's question. A call to a tool this build does not know has to be
/// answerable with an error, not allowed to fail the whole turn — otherwise a
/// model that tries one unknown tool loses its answer as well.
class AgentCall {
  const AgentCall(this.id, this.name, this.arguments);
  final String id, name;
  final Map<String, dynamic> arguments;
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'arguments': arguments,
  };
  factory AgentCall.fromJson(Map<String, dynamic> j) => AgentCall(
    j['id'] as String,
    j['name'] as String,
    Map<String, dynamic>.from(j['arguments'] as Map),
  );
}

class ChatEntry {
  const ChatEntry(
    this.role,
    this.text, {
    this.assetIds = const [],
    this.model,
    this.reasoning = '',
    this.calls = const [],
    this.callId,
    this.name,
    this.aborted = false,
  });
  final String role, text;
  final String? model;

  /// What the model thought before answering, when the service exposes it.
  final String reasoning;
  final List<String> assetIds;

  /// The calls this turn asked for. A turn that calls a tool carries no answer
  /// yet; the answer arrives after the results are sent back in the next one.
  final List<AgentCall> calls;

  /// Set on the entry carrying a tool's result: which call it answers.
  final String? callId;

  /// The tool a result entry belongs to, so the transcript can label a result
  /// without looking the call up.
  final String? name;

  /// True when the user stopped the turn: the text is what had already
  /// streamed, not a finished answer. The local transcript keeps it — stopping
  /// is usually a way to get a word in — but the UI says so.
  final bool aborted;

  Map<String, dynamic> toJson() => {
    'role': role,
    'text': text,
    'assetIds': assetIds,
    if (model != null) 'model': model,
    if (reasoning.isNotEmpty) 'reasoning': reasoning,
    if (calls.isNotEmpty) 'calls': calls.map((call) => call.toJson()).toList(),
    if (callId != null) 'callId': callId,
    if (name != null) 'name': name,
    if (aborted) 'aborted': true,
  };
  factory ChatEntry.fromJson(Map<String, dynamic> j) => ChatEntry(
    j['role'] as String,
    j['text'] as String,
    model: j['model'] as String?,
    reasoning: j['reasoning'] as String? ?? '',
    assetIds: List<String>.from(j['assetIds'] as List? ?? []),
    calls: [
      for (final call in j['calls'] as List? ?? [])
        AgentCall.fromJson(Map<String, dynamic>.from(call as Map)),
    ],
    callId: j['callId'] as String?,
    name: j['name'] as String?,
    aborted: j['aborted'] == true,
  );
}

String encodeRecord(Map<String, dynamic> value) => jsonEncode(value);

/// The ratios the picker offers and the tool accepts, with the exact pixels
/// handed to the Images API (the reference implementation's 1K tier). The wire
/// protocol has no ratio field, so a ratio always travels as one of these pairs.
const sizePresets = <String, String>{
  '1:1': '1024x1024',
  '3:2': '1536x1024',
  '2:3': '1024x1536',
  '16:9': '1280x720',
  '9:16': '720x1280',
  '4:3': '1024x768',
  '3:4': '768x1024',
  '21:9': '1280x544',
};

/// The ratio a stored size came from, or null for `auto` and for sizes saved by
/// an older build that are not one of the presets.
String? ratioOfSize(String size) {
  for (final entry in sizePresets.entries) {
    if (entry.value == size) return entry.key;
  }
  return null;
}

const imageTool = {
  'name': 'generate_image',
  'description':
      'Generate or edit an image only when the user asks for an image. '
      'Reference images are supplied by the app. Return a detailed prompt. '
      'The result names an image_id, which list_images and delete_image '
      'accept and which can be reused through reference_ids.',
  'parameters': {
    'type': 'object',
    'properties': {
      'prompt': {'type': 'string'},
      // OpenAI strict tools require every property to be listed as required,
      // so `auto` is an explicit choice rather than an omitted one.
      'aspect_ratio': {
        'type': 'string',
        'enum': [
          'auto',
          '1:1',
          '3:2',
          '2:3',
          '16:9',
          '9:16',
          '4:3',
          '3:4',
          '21:9',
        ],
        'description':
            'The aspect ratio the user asked for. Use auto when the user did '
            'not ask for one; the app then keeps the ratio chosen in its '
            'options.',
      },
      'quality': {
        'type': 'string',
        'enum': ['auto', 'low', 'medium', 'high'],
        'description':
            'The quality the user asked for. Use auto when the user did not '
            'ask; the app then keeps the quality chosen in its options.',
      },
      'style': {
        'type': 'string',
        'enum': styleChoices,
        'description':
            'The drawing style the user asked for (cel, painterly, flat, '
            'watercolor, pixel, film). Use auto when the user did not ask; the '
            'app then keeps the style chosen in its options. Custom styles '
            'live only in the app, so never invent an id.',
      },
      'reference_ids': {
        'type': 'array',
        'items': {'type': 'string'},
        'description':
            'Ids of earlier pictures to feed the image model, from list_images '
            'or an earlier generate_image. Empty means the pictures attached '
            'in the app.',
      },
    },
    'required': [
      'prompt',
      'aspect_ratio',
      'quality',
      'style',
      'reference_ids',
    ],
    'additionalProperties': false,
  },
};

const listImagesTool = {
  'name': 'list_images',
  'description':
      'List the pictures in the gallery, newest first, with their ids, dates '
      'and prompts, then the records that produced no picture (still '
      'submitting, result unknown, failed) with their ids and states. Use it '
      'before reusing or deleting an older picture: the ids it returns are what '
      'generate_image and delete_image accept.',
  'parameters': {
    'type': 'object',
    'properties': {
      'limit': {
        'type': 'integer',
        'minimum': 1,
        'maximum': 50,
        'description': 'How many pictures and records to list, newest first.',
      },
      'query': {
        'type': 'string',
        'description':
            'Words to match against the prompt, case-insensitive. Empty lists '
            'the newest pictures.',
      },
    },
    'required': ['limit', 'query'],
    'additionalProperties': false,
  },
};

const deleteImageTool = {
  'name': 'delete_image',
  'description':
      'Delete one picture, or one record that produced no picture, from the '
      'gallery permanently. Only an id that list_images or generate_image '
      'returned in this conversation can be deleted, and only when the user '
      'asked to remove that picture or clear that record.',
  'parameters': {
    'type': 'object',
    'properties': {
      'image_id': {'type': 'string'},
    },
    'required': ['image_id'],
    'additionalProperties': false,
  },
};

const videoTool = {
  'name': 'generate_video',
  'description':
      'Render a short video clip from a prompt. Use it only when the user '
      'explicitly asks for a video: it takes minutes and the clip is saved to '
      'the video page, so never describe it as an inline picture. Pass '
      'image_id to start the clip from a picture you made; without it the '
      'newest conversation image is used.',
  'parameters': {
    'type': 'object',
    'properties': {
      'prompt': {'type': 'string'},
      'image_id': {
        'type': 'string',
        'description':
            'The picture this shot starts from: an image_id returned by '
            'generate_image, or "last" for the newest one. The result names '
            'the frame it used, so it can be checked.',
      },
      'model': {
        'type': 'string',
        'description':
            'Video model id for this clip, e.g. seedance-1-0-pro-250528. Leave '
            'it empty to use the model chosen on the video page; a gateway may '
            'accept ids that are not in the built-in list.',
      },
      'ratio': {
        'type': 'string',
        'enum': VideoOptions.ratios,
        'description':
            'The shape of the clip. Use 16:9 unless the user asks otherwise.',
      },
      'resolution': {
        'type': 'string',
        'enum': VideoOptions.resolutions,
      },
      'seconds': {
        'type': 'integer',
        'minimum': VideoOptions.minSeconds,
        'maximum': VideoOptions.maxSeconds,
      },
      'watermark': {'type': 'boolean'},
      'camera_fixed': {
        'type': 'boolean',
        'description': 'Keep the camera still instead of moving it.',
      },
      'seed': {
        'type': 'integer',
        'minimum': -1,
        'description': '-1 lets the service choose; reuse a value to repeat a '
            'previous clip.',
      },
      'style': {
        'type': 'string',
        'enum': styleChoices,
        'description':
            'The drawing style the user asked for. Use auto when the user did '
            'not ask; the app then keeps the style chosen in its options. '
            'Custom styles live only in the app, so never invent an id.',
      },
    },
    'required': [
      'prompt',
      'model',
      'ratio',
      'resolution',
      'seconds',
      'watermark',
      'camera_fixed',
      'seed',
      'style',
    ],
    'additionalProperties': false,
  },
};

const askUserTool = {
  'name': 'ask_user',
  'description':
      'Ask the user a question when you need a decision or a missing detail. '
      'The turn ends after this call and the user\'s next message is the '
      'answer. Provide short options when the choice is enumerable; pass an '
      'empty list otherwise. The app always adds a "type your own answer" '
      'choice, so never add such an option yourself. Put a recommended option '
      'first and mark it (Recommended).',
  'parameters': {
    'type': 'object',
    'properties': {
      'question': {'type': 'string'},
      'options': {
        'type': 'array',
        'items': {'type': 'string'},
      },
    },
    'required': ['question', 'options'],
    'additionalProperties': false,
  },
};

/// Splits the stored `ask_user` tool result into the question and its options,
/// so the transcript can render them as buttons instead of one long line.
({String question, List<String> options}) askResult(String text) {
  final body = text.replaceFirst('Question for the user: ', '');
  final head = body.split(' The turn ends here;').first;
  final marker = head.indexOf(' Options: ');
  if (marker < 0) return (question: head.trim(), options: const []);
  final question = head.substring(0, marker).trim();
  var tail = head.substring(marker + ' Options: '.length).trim();
  if (tail.endsWith('.')) tail = tail.substring(0, tail.length - 1);
  return (
    question: question,
    options: tail
        .split(' / ')
        .map((option) => option.trim())
        .where((option) => option.isNotEmpty)
        .toList(),
  );
}

const fetchTool = {
  'name': 'fetch_url',
  'description':
      'Fetch one public http or https page and read it. Markdown is the '
      'default: headings, lists, links and code keep their shape. Use it only '
      'when the user gives a link or needs information that is not in the '
      'conversation. Loopback, private and link-local addresses are refused, '
      'and a long page is truncated.',
  'parameters': {
    'type': 'object',
    'properties': {
      'url': {
        'type': 'string',
        'description': 'Absolute http or https URL, including the scheme.',
      },
      'format': {
        'type': 'string',
        'enum': ['markdown', 'text'],
        'description':
            'Use markdown unless the user asks for the page as plain text; '
            'text drops headings, links and code fences.',
      },
    },
    'required': ['url', 'format'],
    'additionalProperties': false,
  },
};

/// Every tool offered to the model. The order is the order of the prompt.
const agentTools = [
  imageTool,
  listImagesTool,
  deleteImageTool,
  videoTool,
  fetchTool,
  askUserTool,
];
