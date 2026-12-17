import 'models.dart';

/// Which of the app's three capabilities a model in a channel serves.
enum ChannelModelRole { chat, image, video }

/// Infers an initial role from a model id returned by `/models`, so a freshly
/// fetched gateway list lands in sensible buckets before the user customises it.
ChannelModelRole guessModelRole(String rawId) {
  final id = rawId.trim().toLowerCase();
  if (id.contains('kling-image') ||
      id.contains('seedream') ||
      id.contains('kolors') ||
      id.contains('dall-e') ||
      id.contains('flux') ||
      id.contains('midjourney') ||
      id.contains('ideogram') ||
      id.contains('recraft') ||
      id.contains('sdxl') ||
      id.contains('stable-diffusion') ||
      id.contains('image') ||
      id.contains('t2i')) {
    return ChannelModelRole.image;
  }
  if (id.contains('kling') ||
      id.contains('seedance') ||
      id.contains('sora') ||
      id.contains('veo') ||
      id.contains('hailuo') ||
      id.contains('video') ||
      id.contains('t2v') ||
      id.contains('i2v') ||
      id.contains('wan2-5') ||
      id.contains('wan2.5')) {
    return ChannelModelRole.video;
  }
  return ChannelModelRole.chat;
}

/// Turns a raw model id like `gpt-image-2.5` or `deepseek-v4.1-flash` into a
/// clean card title when the user has not given it an explicit label.
String prettifyModelName(String rawId) {
  final trimmed = rawId.trim();
  if (trimmed.isEmpty) return '';
  final tail = trimmed.contains('/') ? trimmed.split('/').last : trimmed;
  final parts = tail
      .split(RegExp(r'[-_]+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return trimmed;
  return parts
      .map((part) {
        final lower = part.toLowerCase();
        if (lower == 'gpt') return 'GPT';
        if (lower == 'ai') return 'AI';
        if (lower == 't2v' || lower == 'i2v' || lower == 't2i') {
          return lower.toUpperCase();
        }
        if (RegExp(r'^v\d').hasMatch(lower)) {
          return 'V${part.substring(1)}';
        }
        return '${part[0].toUpperCase()}${part.substring(1)}';
      })
      .join(' ');
}

/// One model entry inside an [ApiChannel], carrying whether it is exposed in
/// the main screen's picker and which capability bucket it belongs to.
class ChannelModelItem {
  const ChannelModelItem({
    required this.id,
    this.label = '',
    this.role = ChannelModelRole.chat,
    this.enabled = true,
  });

  final String id;
  final String label;
  final ChannelModelRole role;
  final bool enabled;

  String get displayName =>
      label.trim().isEmpty ? prettifyModelName(id) : label.trim();

  ChannelModelItem copyWith({
    String? id,
    String? label,
    ChannelModelRole? role,
    bool? enabled,
  }) => ChannelModelItem(
    id: id ?? this.id,
    label: label ?? this.label,
    role: role ?? this.role,
    enabled: enabled ?? this.enabled,
  );

  ChannelModelRole get nextRole => switch (role) {
    ChannelModelRole.chat => ChannelModelRole.image,
    ChannelModelRole.image => ChannelModelRole.video,
    ChannelModelRole.video => ChannelModelRole.chat,
  };

  Map<String, dynamic> toJson() => {
    'id': id,
    if (label.trim().isNotEmpty) 'label': label.trim(),
    'role': role.name,
    'enabled': enabled,
  };

  factory ChannelModelItem.fromJson(Map<String, dynamic> json) {
    final rawId = (json['id'] as String? ?? '').trim();
    final roleName = json['role'] as String?;
    final role = switch (roleName) {
      'image' => ChannelModelRole.image,
      'video' => ChannelModelRole.video,
      'chat' => ChannelModelRole.chat,
      _ => guessModelRole(rawId),
    };
    return ChannelModelItem(
      id: rawId,
      label: json['label'] as String? ?? '',
      role: role,
      enabled: json['enabled'] != false,
    );
  }
}

/// Built-in metadata for the three official direct-purchase channels:
/// DeepSeek, Kling AI (可灵), and Seedance on Volcengine Ark (火山方舟).
class OfficialChannelSpec {
  const OfficialChannelSpec({
    required this.officialId,
    required this.channelId,
    required this.avatar,
    required this.defaultName,
    required this.baseUrl,
    required this.buyUrl,
    required this.consoleUrl,
    required this.titleKey,
    required this.subtitleKey,
    required this.buyButtonKey,
    required this.consoleButtonKey,
    required this.benefitKeys,
    required this.presetModels,
    this.protocol = ApiProtocol.openai,
  });

  final String officialId;
  final String channelId;
  final String avatar;
  final String defaultName;
  final String baseUrl;
  final String buyUrl;
  final String consoleUrl;
  final String titleKey;
  final String subtitleKey;
  final String buyButtonKey;
  final String consoleButtonKey;
  final List<String> benefitKeys;
  final List<ChannelModelItem> presetModels;
  final ApiProtocol protocol;
}

const officialChannelSpecs = <OfficialChannelSpec>[
  OfficialChannelSpec(
    officialId: 'deepseek',
    channelId: 'official:deepseek',
    avatar: 'D',
    defaultName: 'DeepSeek',
    baseUrl: 'https://api.deepseek.com/v1',
    buyUrl: 'https://platform.deepseek.com/api_keys',
    consoleUrl: 'https://api-docs.deepseek.com/zh-cn/',
    titleKey: 'officialDeepseekTitle',
    subtitleKey: 'officialDeepseekSub',
    buyButtonKey: 'officialDeepseekBuy',
    consoleButtonKey: 'officialDeepseekDocs',
    benefitKeys: [
      'officialDeepseekTip1',
      'officialDeepseekTip2',
      'officialDeepseekTip3',
    ],
    presetModels: [
      ChannelModelItem(
        id: 'deepseek-chat',
        label: 'DeepSeek Chat',
        role: ChannelModelRole.chat,
      ),
      ChannelModelItem(
        id: 'deepseek-reasoner',
        label: 'DeepSeek Reasoner',
        role: ChannelModelRole.chat,
      ),
      ChannelModelItem(
        id: 'deepseek-v4-pro',
        label: 'DeepSeek V4 Pro',
        role: ChannelModelRole.chat,
      ),
      ChannelModelItem(
        id: 'deepseek-flash',
        label: 'DeepSeek Flash',
        role: ChannelModelRole.chat,
      ),
    ],
  ),
  OfficialChannelSpec(
    officialId: 'kling',
    channelId: 'official:kling',
    avatar: 'K',
    defaultName: 'Kling AI (可灵)',
    baseUrl: 'https://api-beijing.klingai.com',
    buyUrl: 'https://klingai.com/dev/pricing?scrollTo=video',
    consoleUrl: 'https://klingai.com/dev/api-key',
    titleKey: 'officialKlingTitle',
    subtitleKey: 'officialKlingSub',
    buyButtonKey: 'officialKlingBuy',
    consoleButtonKey: 'officialKlingConsole',
    benefitKeys: [
      'officialKlingTip1',
      'officialKlingTip2',
      'officialKlingTip3',
    ],
    presetModels: [
      ChannelModelItem(
        id: 'kling-v4-0',
        label: 'Kling 4.0',
        role: ChannelModelRole.video,
      ),
      ChannelModelItem(
        id: 'kling-v4-0-flash',
        label: 'Kling 4.0 Flash',
        role: ChannelModelRole.video,
      ),
      ChannelModelItem(
        id: 'kling-v2-5',
        label: 'Kling 2.5',
        role: ChannelModelRole.video,
      ),
      ChannelModelItem(
        id: 'kling-v2-1-master',
        label: 'Kling 2.1 Master',
        role: ChannelModelRole.video,
        enabled: false,
      ),
    ],
  ),
  OfficialChannelSpec(
    officialId: 'seedance',
    channelId: 'official:seedance',
    avatar: 'S',
    defaultName: 'Seedance · 火山方舟',
    baseUrl: 'https://ark.cn-beijing.volces.com/api/v3',
    buyUrl:
        'https://ark.volcengine.com/region:cn-beijing/docs/seedance-model-activation-usage-and-refund',
    consoleUrl: 'https://console.volcengine.com/ark',
    titleKey: 'officialSeedanceTitle',
    subtitleKey: 'officialSeedanceSub',
    buyButtonKey: 'officialSeedanceBuy',
    consoleButtonKey: 'officialSeedanceConsole',
    benefitKeys: [
      'officialSeedanceTip1',
      'officialSeedanceTip2',
      'officialSeedanceTip3',
    ],
    presetModels: [
      ChannelModelItem(
        id: 'seedance-2-5-pro',
        label: 'Seedance 2.5 Pro',
        role: ChannelModelRole.video,
      ),
      ChannelModelItem(
        id: 'seedance-2-0-pro',
        label: 'Seedance 2.0 Pro',
        role: ChannelModelRole.video,
      ),
      ChannelModelItem(
        id: 'seedance-1-0-pro-250528',
        label: 'Seedance 1.0 Pro',
        role: ChannelModelRole.video,
      ),
      ChannelModelItem(
        id: 'seedance-1-0-lite-t2v-250428',
        label: 'Seedance 1.0 Lite',
        role: ChannelModelRole.video,
        enabled: false,
      ),
    ],
  ),
];

OfficialChannelSpec? officialSpecById(String? id) {
  if (id == null || id.isEmpty) return null;
  for (final spec in officialChannelSpecs) {
    if (spec.officialId == id || spec.channelId == id) return spec;
  }
  return null;
}

/// One API provider channel (either one of the three built-in official channels
/// or a user-added OpenAI/Anthropic-compatible custom relay).
class ApiChannel {
  const ApiChannel({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.protocol = ApiProtocol.openai,
    this.official = false,
    this.officialId,
    this.imageStream = false,
    this.imageResponseB64 = false,
    this.models = const [],
  });

  final String id;
  final String name;
  final String baseUrl;
  final ApiProtocol protocol;
  final bool official;
  final String? officialId;
  final bool imageStream;
  final bool imageResponseB64;
  final List<ChannelModelItem> models;

  factory ApiChannel.fromOfficial(OfficialChannelSpec spec) => ApiChannel(
    id: spec.channelId,
    name: spec.defaultName,
    baseUrl: spec.baseUrl,
    protocol: spec.protocol,
    official: true,
    officialId: spec.officialId,
    models: spec.presetModels,
  );

  String get avatarLetter {
    final spec = officialSpecById(officialId ?? id);
    if (spec != null) return spec.avatar;
    final clean = name
        .trim()
        .replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
    if (clean.isEmpty) return 'C';
    return clean[0].toUpperCase();
  }

  String get hostLabel {
    final uri = Uri.tryParse(baseUrl.trim());
    if (uri != null && uri.host.isNotEmpty) return uri.host;
    return baseUrl.trim();
  }

  /// True when a custom channel URL is a bare domain (`https://wawa2ai.com`)
  /// with no `/v1` (or `/v3`, `/v4`, `/api/...`) path segment — the #1 reason
  /// beginners hit HTTP 404 on OpenAI-compatible gateways.
  bool get suspectsMissingV1 {
    if (official) return false;
    final trimmed = baseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return false;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !['http', 'https'].contains(uri.scheme)) return false;
    if (uri.host.isEmpty) return false;
    return uri.path.isEmpty || uri.path == '/';
  }

  List<ChannelModelItem> enabledModelsFor(ChannelModelRole role) => [
    for (final m in models)
      if (m.enabled && m.role == role) m,
  ];

  int get enabledModelCount => models.where((m) => m.enabled).length;

  ApiChannel copyWith({
    String? name,
    String? baseUrl,
    ApiProtocol? protocol,
    bool? imageStream,
    bool? imageResponseB64,
    List<ChannelModelItem>? models,
  }) => ApiChannel(
    id: id,
    name: name ?? this.name,
    baseUrl: baseUrl ?? this.baseUrl,
    protocol: protocol ?? this.protocol,
    official: official,
    officialId: officialId,
    imageStream: imageStream ?? this.imageStream,
    imageResponseB64: imageResponseB64 ?? this.imageResponseB64,
    models: models ?? this.models,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'baseUrl': baseUrl,
    'protocol': protocol.name,
    'official': official,
    if (officialId != null) 'officialId': officialId,
    'imageStream': imageStream,
    'imageResponseB64': imageResponseB64,
    'models': [for (final m in models) m.toJson()],
  };

  factory ApiChannel.fromJson(Map<String, dynamic> json) {
    final id = (json['id'] as String? ?? '').trim();
    final spec = officialSpecById(json['officialId'] as String? ?? id);
    final rawModels = json['models'];
    final parsedModels = <ChannelModelItem>[
      if (rawModels is List)
        for (final item in rawModels)
          if (item is Map &&
              (item['id'] as String? ?? '').trim().isNotEmpty)
            ChannelModelItem.fromJson(Map<String, dynamic>.from(item)),
    ];
    return ApiChannel(
      id: spec?.channelId ?? id,
      name: (json['name'] as String? ?? spec?.defaultName ?? '').trim(),
      baseUrl: (json['baseUrl'] as String? ?? spec?.baseUrl ?? '').trim(),
      protocol: switch (json['protocol']) {
        'anthropic' => ApiProtocol.anthropic,
        'responses' => ApiProtocol.responses,
        _ => spec?.protocol ?? ApiProtocol.openai,
      },
      official: json['official'] == true || spec != null,
      officialId: spec?.officialId ?? (json['officialId'] as String?),
      imageStream: json['imageStream'] == true,
      imageResponseB64: json['imageResponseB64'] == true,
      models: parsedModels.isEmpty && spec != null
          ? spec.presetModels
          : parsedModels,
    );
  }
}

/// Remembers which channel + model serves Chat, Image, and Video by default,
/// and whether new sessions stick to fixed defaults or keep the last choice.
class ChannelRouting {
  const ChannelRouting({
    this.fixedDefault = true,
    this.chatChannelId = '',
    this.chatModelId = '',
    this.imageChannelId = '',
    this.imageModelId = '',
    this.videoChannelId = '',
    this.videoModelId = '',
  });

  final bool fixedDefault;
  final String chatChannelId;
  final String chatModelId;
  final String imageChannelId;
  final String imageModelId;
  final String videoChannelId;
  final String videoModelId;

  String channelIdOf(ChannelModelRole role) => switch (role) {
    ChannelModelRole.chat => chatChannelId,
    ChannelModelRole.image => imageChannelId,
    ChannelModelRole.video => videoChannelId,
  };

  String modelIdOf(ChannelModelRole role) => switch (role) {
    ChannelModelRole.chat => chatModelId,
    ChannelModelRole.image => imageModelId,
    ChannelModelRole.video => videoModelId,
  };

  ChannelRouting copyWith({
    bool? fixedDefault,
    String? chatChannelId,
    String? chatModelId,
    String? imageChannelId,
    String? imageModelId,
    String? videoChannelId,
    String? videoModelId,
  }) => ChannelRouting(
    fixedDefault: fixedDefault ?? this.fixedDefault,
    chatChannelId: chatChannelId ?? this.chatChannelId,
    chatModelId: chatModelId ?? this.chatModelId,
    imageChannelId: imageChannelId ?? this.imageChannelId,
    imageModelId: imageModelId ?? this.imageModelId,
    videoChannelId: videoChannelId ?? this.videoChannelId,
    videoModelId: videoModelId ?? this.videoModelId,
  );

  ChannelRouting withSelection(
    ChannelModelRole role,
    String channelId,
    String modelId,
  ) => switch (role) {
    ChannelModelRole.chat => copyWith(
      chatChannelId: channelId,
      chatModelId: modelId,
    ),
    ChannelModelRole.image => copyWith(
      imageChannelId: channelId,
      imageModelId: modelId,
    ),
    ChannelModelRole.video => copyWith(
      videoChannelId: channelId,
      videoModelId: modelId,
    ),
  };

  Map<String, dynamic> toJson() => {
    'fixedDefault': fixedDefault,
    'chatChannelId': chatChannelId,
    'chatModelId': chatModelId,
    'imageChannelId': imageChannelId,
    'imageModelId': imageModelId,
    'videoChannelId': videoChannelId,
    'videoModelId': videoModelId,
  };

  factory ChannelRouting.fromJson(Map<String, dynamic> json) => ChannelRouting(
    fixedDefault: json['fixedDefault'] != false,
    chatChannelId: json['chatChannelId'] as String? ?? '',
    chatModelId: json['chatModelId'] as String? ?? '',
    imageChannelId: json['imageChannelId'] as String? ?? '',
    imageModelId: json['imageModelId'] as String? ?? '',
    videoChannelId: json['videoChannelId'] as String? ?? '',
    videoModelId: json['videoModelId'] as String? ?? '',
  );
}

/// Masks a secret for UI display (`sk-···fc87`).
String maskApiKey(String raw) {
  final k = raw.trim();
  if (k.isEmpty) return '';
  if (k.length <= 7) return '···${k.substring(k.length > 3 ? k.length - 3 : 0)}';
  final prefix = k.startsWith('sk-') ? 'sk-' : k.substring(0, 3);
  return '$prefix···${k.substring(k.length - 4)}';
}
