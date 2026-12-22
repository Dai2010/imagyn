import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/channels.dart';
import '../core/models.dart';
import '../core/studio.dart';
import '../l10n/strings.dart';
import 'api_guide_sheet.dart';
import 'visuals.dart';

/// Unified Models & Channels hub: default model slot assignment, built-in
/// official purchase/key channels (DeepSeek, Kling AI, Volcengine Seedance),
/// and custom OpenAI/Anthropic-compatible relay channels.
class ChannelHubPage extends StatelessWidget {
  const ChannelHubPage({super.key, required this.studio});

  final Studio studio;

  String _roleLabel(Strings s, ChannelModelRole role) => switch (role) {
    ChannelModelRole.chat => s.t('roleChat'),
    ChannelModelRole.image => s.t('roleImage'),
    ChannelModelRole.video => s.t('roleVideo'),
  };

  String _slotSummary(ChannelModelRole role) {
    final chan = studio.activeChannelFor(role);
    final modelId = switch (role) {
      ChannelModelRole.chat =>
        studio.channelRouting.chatModelId.isNotEmpty
            ? studio.channelRouting.chatModelId
            : studio.activeConfig.agentModel,
      ChannelModelRole.image =>
        studio.channelRouting.imageModelId.isNotEmpty
            ? studio.channelRouting.imageModelId
            : studio.activeConfig.imageModel,
      ChannelModelRole.video =>
        studio.channelRouting.videoModelId.isNotEmpty
            ? studio.channelRouting.videoModelId
            : studio.videoModel,
    };
    if (modelId.trim().isEmpty) return '—';
    if (chan == null) return modelId;
    return '${chan.name} · $modelId';
  }

  Future<void> _pickDefaultForRole(
    BuildContext context,
    ChannelModelRole role,
  ) async {
    final s = Strings.of(context);
    final options = <(ApiChannel, ChannelModelItem)>[];
    for (final channel in studio.channels) {
      if (!studio.isChannelConfigured(channel)) continue;
      for (final model in channel.enabledModelsFor(role)) {
        options.add((channel, model));
      }
    }
    if (options.isEmpty) {
      await showApiGuideSheet(context);
      return;
    }
    final chosen = await showModalBottomSheet<(ApiChannel, ChannelModelItem)>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
              child: Text(
                '${s.t('defaultModelSection')} · ${_roleLabel(s, role)}',
                style: Theme.of(
                  ctx,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            for (final pair in options)
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: _ChannelAvatar(letter: pair.$1.avatarLetter),
                title: Text(pair.$2.displayName),
                subtitle: Text('${pair.$1.name} · ${pair.$2.id}'),
                trailing:
                    (studio.channelRouting.channelIdOf(role) == pair.$1.id &&
                        studio.channelRouting.modelIdOf(role) == pair.$2.id)
                    ? Icon(
                        Icons.check_circle_rounded,
                        color: Theme.of(ctx).colorScheme.primary,
                      )
                    : null,
                onTap: () => Navigator.pop(ctx, pair),
              ),
          ],
        ),
      ),
    );
    if (chosen != null) {
      await studio.selectChannelModel(role, chosen.$1.id, chosen.$2.id);
    }
  }

  Future<void> _createCustomChannel(BuildContext context) async {
    final s = Strings.of(context);
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    final keyCtrl = TextEditingController();
    var protocol = ApiProtocol.openai;

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          final rawUrl = urlCtrl.text.trim().replaceFirst(RegExp(r'/+$'), '');
          final parsed = Uri.tryParse(rawUrl);
          final bareDomain =
              parsed != null &&
              ['http', 'https'].contains(parsed.scheme) &&
              parsed.host.isNotEmpty &&
              (parsed.path.isEmpty || parsed.path == '/');
          return AlertDialog(
            title: Text(s.t('addChannel')),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: InputDecoration(
                        labelText: s.t('channelName'),
                        hintText: 'wawa2ai.com',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<ApiProtocol>(
                      isExpanded: true,
                      initialValue: protocol,
                      decoration: InputDecoration(labelText: s.t('protocol')),
                      items: [
                        for (final p in ApiProtocol.values)
                          DropdownMenuItem(
                            value: p,
                            child: Text(
                              p.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) => setModal(() => protocol = v!),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: urlCtrl,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: s.t('endpoint'),
                        hintText: 'https://api.example.com/v1',
                      ),
                      onChanged: (_) => setModal(() {}),
                    ),
                    if (bareDomain) ...[
                      const SizedBox(height: 8),
                      _MissingV1Banner(
                        onFix: () => setModal(() {
                          urlCtrl.text = '$rawUrl/v1';
                        }),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: keyCtrl,
                      autocorrect: false,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: s.t('key'),
                        hintText: 'sk-...',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(s.t('cancel')),
              ),
              FilledButton(
                onPressed: () {
                  if (urlCtrl.text.trim().isEmpty) return;
                  Navigator.pop(ctx, true);
                },
                child: Text(s.t('save')),
              ),
            ],
          );
        },
      ),
    );

    if (created != true || !context.mounted) return;
    final cleanUrl = urlCtrl.text.trim().replaceFirst(RegExp(r'/+$'), '');
    final host = Uri.tryParse(cleanUrl)?.host ?? '';
    final cleanName = nameCtrl.text.trim().isNotEmpty
        ? nameCtrl.text.trim()
        : (host.isNotEmpty ? host : cleanUrl);
    final newChannel = ApiChannel(
      id: 'custom:${DateTime.now().microsecondsSinceEpoch}',
      name: cleanName,
      baseUrl: cleanUrl,
      protocol: protocol,
    );
    await studio.upsertChannel(newChannel, apiKey: keyCtrl.text.trim());
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            CustomChannelPage(studio: studio, channelId: newChannel.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ListenableBuilder(
      listenable: studio,
      builder: (context, _) {
        final officials = studio.channels.where((c) => c.official).toList();
        final customs = studio.channels.where((c) => !c.official).toList();
        final readyCount = studio.channels
            .where(studio.isChannelConfigured)
            .length;
        final summary = s
            .t('channelsCountSummary')
            .replaceAll('{total}', '${studio.channels.length}')
            .replaceAll('{ready}', '$readyCount');

        return StudioPageBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              leading: IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => Navigator.pop(context),
              ),
              actions: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 14),
                  child: FilledButton.tonalIcon(
                    onPressed: () => showApiGuideSheet(context),
                    icon: const Icon(Icons.help_outline_rounded, size: 17),
                    label: Text(s.t('beginnerGuideBtn')),
                  ),
                ),
              ],
            ),
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                  children: [
                    Text(
                      s.t('channelsTitle'),
                      style: textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      summary,
                      style: textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Default routing section
                    _GroupLabel(s.t('defaultModelSection')),
                    StudioSurface(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          children: [
                            _RoutingModeToggle(
                              fixed: studio.channelRouting.fixedDefault,
                              keepLastLabel: s.t('keepLastUsed'),
                              fixedLabel: s.t('fixedDefault'),
                              onChanged: studio.setRoutingMode,
                            ),
                            const SizedBox(height: 8),
                            for (final role in ChannelModelRole.values)
                              ListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                leading: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.primary.withValues(
                                      alpha: 0.14,
                                    ),
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: Text(
                                    _roleLabel(s, role),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: scheme.primary,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  _slotSummary(role),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: const Icon(
                                  Icons.chevron_right_rounded,
                                ),
                                onTap: () => _pickDefaultForRole(context, role),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 18),
                      child: Text(
                        s.t('defaultRoutingNote'),
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),

                    // Official section: DeepSeek, Kling AI, Volcengine Seedance
                    _GroupLabel(s.t('officialSection')),
                    StudioSurface(
                      child: Column(
                        children: [
                          for (var i = 0; i < officials.length; i++) ...[
                            if (i > 0)
                              Divider(
                                height: 1,
                                indent: 68,
                                color: scheme.outlineVariant.withValues(
                                  alpha: 0.4,
                                ),
                              ),
                            _OfficialChannelRow(
                              studio: studio,
                              channel: officials[i],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),

                    // Custom section
                    _GroupLabel(s.t('customSection')),
                    StudioSurface(
                      child: Column(
                        children: [
                          for (var i = 0; i < customs.length; i++) ...[
                            if (i > 0)
                              Divider(
                                height: 1,
                                indent: 68,
                                color: scheme.outlineVariant.withValues(
                                  alpha: 0.4,
                                ),
                              ),
                            _CustomChannelRow(
                              studio: studio,
                              channel: customs[i],
                            ),
                          ],
                          if (customs.isNotEmpty)
                            Divider(
                              height: 1,
                              indent: 68,
                              color: scheme.outlineVariant.withValues(
                                alpha: 0.4,
                              ),
                            ),
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            leading: Container(
                              width: 40,
                              height: 40,
                              alignment: Alignment.center,
                              child: const Icon(Icons.add_rounded, size: 24),
                            ),
                            title: Text(s.t('addChannel')),
                            subtitle: Text(
                              s.t('addChannelSub'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => _createCustomChannel(context),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _OfficialChannelRow extends StatelessWidget {
  const _OfficialChannelRow({required this.studio, required this.channel});

  final Studio studio;
  final ApiChannel channel;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final spec = officialSpecById(channel.officialId ?? channel.id);
    final rawKey = studio.keyOfChannel(channel.id);
    final ready = rawKey.trim().isNotEmpty;
    final sub = ready
        ? '${s.t('key')} · ${maskApiKey(rawKey)}'
        : (spec != null ? s.t(spec.subtitleKey) : channel.hostLabel);

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: _ChannelAvatar(
        letter: channel.avatarLetter,
        officialId: channel.officialId,
      ),
      title: Text(
        channel.name,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: ready
          ? const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ReadyDot(),
                SizedBox(width: 8),
                Icon(Icons.chevron_right_rounded),
              ],
            )
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                s.t('officialBuyBadge'),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              OfficialChannelPage(studio: studio, channelId: channel.id),
        ),
      ),
    );
  }
}

class _CustomChannelRow extends StatelessWidget {
  const _CustomChannelRow({required this.studio, required this.channel});

  final Studio studio;
  final ApiChannel channel;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final ready = studio.isChannelConfigured(channel);
    final protoLabel = switch (channel.protocol) {
        ApiProtocol.anthropic => 'Anthropic',
        ApiProtocol.responses => 'Responses',
        ApiProtocol.openai => 'OpenAI',
      };
    final countText = s
        .t('enabledModelsCount')
        .replaceAll('{count}', '${channel.enabledModelCount}');

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: _ChannelAvatar(letter: channel.avatarLetter),
      title: Text(
        channel.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        '$protoLabel · $countText',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (ready) const _ReadyDot(),
          const SizedBox(width: 8),
          const Icon(Icons.chevron_right_rounded),
        ],
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              CustomChannelPage(studio: studio, channelId: channel.id),
        ),
      ),
    );
  }
}

/// Official Channel purchase & API Key configuration detail page (mirrors Fig 2:
/// official platform overview, external browser purchase & console jump buttons,
/// local encrypted API key editor, and selectable official models / endpoints).
class OfficialChannelPage extends StatefulWidget {
  const OfficialChannelPage({
    super.key,
    required this.studio,
    required this.channelId,
  });

  final Studio studio;
  final String channelId;

  @override
  State<OfficialChannelPage> createState() => _OfficialChannelPageState();
}

class _OfficialChannelPageState extends State<OfficialChannelPage> {
  late final TextEditingController _keyCtrl;
  final _newModelCtrl = TextEditingController();
  bool _obscure = true;

  ApiChannel get _channel =>
      widget.studio.channelById(widget.channelId) ??
      ApiChannel.fromOfficial(officialChannelSpecs.first);

  @override
  void initState() {
    super.initState();
    _keyCtrl = TextEditingController(
      text: widget.studio.keyOfChannel(widget.channelId),
    );
  }

  @override
  void dispose() {
    _keyCtrl.dispose();
    _newModelCtrl.dispose();
    super.dispose();
  }

  Future<void> _openUrl(String url) async {
    bool opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: SelectableText(Strings.of(context).t('cannotOpenLink').replaceAll('{url}', url))));
    }
  }

  Future<void> _saveKey() async {
    final s = Strings.of(context);
    await widget.studio.upsertChannel(_channel, apiKey: _keyCtrl.text.trim());
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(s.t('saved'))));
  }

  Future<void> _addModel(OfficialChannelSpec spec) async {
    final id = _newModelCtrl.text.trim();
    if (id.isEmpty) return;
    final defaultRole = spec.officialId == 'deepseek'
        ? ChannelModelRole.chat
        : ChannelModelRole.video;
    final current = _channel;
    if (current.models.any((m) => m.id == id)) return;
    await widget.studio.upsertChannel(
      current.copyWith(
        models: [
          ChannelModelItem(id: id, role: defaultRole),
          ...current.models,
        ],
      ),
    );
    _newModelCtrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ListenableBuilder(
      listenable: widget.studio,
      builder: (context, _) {
        final channel = _channel;
        final spec =
            officialSpecById(channel.officialId ?? channel.id) ??
            officialChannelSpecs.first;
        final savedKey = widget.studio.keyOfChannel(channel.id);
        final benefitIcons = [
          Icons.account_balance_wallet_outlined,
          Icons.open_in_browser_rounded,
          Icons.lock_outline_rounded,
        ];

        return StudioPageBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              title: Text(channel.name),
              actions: [
                IconButton(
                  tooltip: s.t('beginnerGuideBtn'),
                  onPressed: () =>
                      showApiGuideSheet(context, initialTab: 'official'),
                  icon: const Icon(Icons.help_outline_rounded),
                ),
              ],
            ),
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  children: [
                    StudioSurface(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 52,
                                  height: 52,
                                  decoration: BoxDecoration(
                                    color: scheme.primary.withValues(
                                      alpha: 0.16,
                                    ),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.vpn_key_outlined,
                                    color: scheme.primary,
                                    size: 25,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        s.t(spec.titleKey),
                                        style: textTheme.titleMedium?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        s.t(spec.subtitleKey),
                                        style: textTheme.bodySmall?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 18),
                            for (var i = 0; i < spec.benefitKeys.length; i++)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Row(
                                  children: [
                                    Icon(
                                      benefitIcons[i % benefitIcons.length],
                                      size: 19,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        s.t(spec.benefitKeys[i]),
                                        style: textTheme.bodyMedium,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            const SizedBox(height: 6),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(48),
                                shape: const StadiumBorder(),
                                backgroundColor: scheme.onSurface,
                                foregroundColor: scheme.surface,
                              ),
                              onPressed: () => _openUrl(spec.buyUrl),
                              child: Text(
                                s.t(spec.buyButtonKey),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(44),
                                shape: const StadiumBorder(),
                              ),
                              onPressed: () => _openUrl(spec.consoleUrl),
                              child: Text(s.t(spec.consoleButtonKey)),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),

                    _GroupLabel(s.t('key')),
                    StudioSurface(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.key_rounded, size: 19),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    '${channel.name} ${s.t('key')}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text(
                                  savedKey.isEmpty
                                      ? s.t('keyNotSet')
                                      : maskApiKey(savedKey),
                                  style: textTheme.bodySmall?.copyWith(
                                    fontFamily: 'monospace',
                                    color: savedKey.isEmpty
                                        ? scheme.error
                                        : scheme.primary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _keyCtrl,
                                    obscureText: _obscure,
                                    autocorrect: false,
                                    enableSuggestions: false,
                                    textDirection: TextDirection.ltr,
                                    decoration: InputDecoration(
                                      hintText: s.t('pasteApiKeyHint'),
                                      isDense: true,
                                      suffixIcon: IconButton(
                                        icon: Icon(
                                          _obscure
                                              ? Icons.visibility_outlined
                                              : Icons.visibility_off_outlined,
                                        ),
                                        onPressed: () => setState(
                                          () => _obscure = !_obscure,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                FilledButton(
                                  onPressed: _saveKey,
                                  child: Text(s.t('saveAndVerify')),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),

                    _GroupLabel(s.t('modelsHintTapRole')),
                    StudioSurface(
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                            child: Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _newModelCtrl,
                                    autocorrect: false,
                                    textDirection: TextDirection.ltr,
                                    decoration: InputDecoration(
                                      hintText: s.t('addCustomModelHint'),
                                      isDense: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                FilledButton.tonal(
                                  onPressed: () => _addModel(spec),
                                  child: Text(s.t('addModel')),
                                ),
                              ],
                            ),
                          ),
                          for (var i = 0; i < channel.models.length; i++)
                            _ChannelModelTile(
                              studio: widget.studio,
                              channel: channel,
                              index: i,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Custom Relay Channel detail page (mirrors Fig 1: circular avatar header,
/// enabled model count & protocol switcher, Base URL with missing `/v1` guard,
/// API key editor, live model fetch, and per-model checkbox + role tagging).
class CustomChannelPage extends StatefulWidget {
  const CustomChannelPage({
    super.key,
    required this.studio,
    required this.channelId,
  });

  final Studio studio;
  final String channelId;

  @override
  State<CustomChannelPage> createState() => _CustomChannelPageState();
}

class _CustomChannelPageState extends State<CustomChannelPage> {
  final _newModelCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  bool _syncing = false;
  String? _syncStatus;

  ApiChannel? get _channel => widget.studio.channelById(widget.channelId);

  @override
  void dispose() {
    _newModelCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _editName(ApiChannel channel) async {
    final s = Strings.of(context);
    final ctrl = TextEditingController(text: channel.name);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('channelName')),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: Text(s.t('save')),
          ),
        ],
      ),
    );
    if (updated != null && updated.isNotEmpty) {
      await widget.studio.upsertChannel(channel.copyWith(name: updated));
    }
  }

  Future<void> _editBaseUrl(ApiChannel channel) async {
    final s = Strings.of(context);
    final ctrl = TextEditingController(text: channel.baseUrl);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('endpoint')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.url,
          autocorrect: false,
          textDirection: TextDirection.ltr,
          decoration: const InputDecoration(hintText: 'https://api.xxx.com/v1'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: Text(s.t('save')),
          ),
        ],
      ),
    );
    if (updated != null && updated.isNotEmpty) {
      await widget.studio.upsertChannel(
        channel.copyWith(baseUrl: updated.replaceFirst(RegExp(r'/+$'), '')),
      );
    }
  }

  Future<void> _editKey(ApiChannel channel) async {
    final s = Strings.of(context);
    final ctrl = TextEditingController(
      text: widget.studio.keyOfChannel(channel.id),
    );
    var obscure = true;
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => AlertDialog(
          title: Text(s.t('key')),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            obscureText: obscure,
            autocorrect: false,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              hintText: 'sk-...',
              suffixIcon: IconButton(
                icon: Icon(
                  obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
                onPressed: () => setModal(() => obscure = !obscure),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(s.t('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: Text(s.t('save')),
            ),
          ],
        ),
      ),
    );
    if (updated != null) {
      await widget.studio.upsertChannel(channel, apiKey: updated);
    }
  }

  Future<void> _testAndSyncModels(ApiChannel channel) async {
    setState(() {
      _syncing = true;
      _syncStatus = null;
    });
    final secret = widget.studio.keyOfChannel(channel.id);
    final tempConfig = widget.studio.config.copyWith(
      baseUrl: channel.baseUrl,
      protocol: channel.protocol,
    );
    final client = StudioApi(tempConfig, secret, secret, widget.studio.store);
    try {
      final ids = await client.listModels();
      final existingById = {for (final m in channel.models) m.id: m};
      final merged = <ChannelModelItem>[...channel.models];
      for (final id in ids) {
        if (!existingById.containsKey(id)) {
          merged.add(
            ChannelModelItem(
              id: id,
              role: guessModelRole(id),
              enabled: merged.length < 12,
            ),
          );
        }
      }
      await widget.studio.upsertChannel(channel.copyWith(models: merged));
      if (mounted) {
        setState(() => _syncStatus = '✓ ${ids.length}');
      }
    } catch (e) {
      if (mounted) {
        final s = Strings.of(context);
        setState(() => _syncStatus = s.t(errorCode(e)));
      }
    } finally {
      client.close();
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _addManualModel(ApiChannel channel) async {
    final id = _newModelCtrl.text.trim();
    if (id.isEmpty) return;
    if (channel.models.any((m) => m.id == id)) return;
    await widget.studio.upsertChannel(
      channel.copyWith(
        models: [
          ChannelModelItem(id: id, role: guessModelRole(id)),
          ...channel.models,
        ],
      ),
    );
    _newModelCtrl.clear();
  }

  Future<void> _confirmDelete(ApiChannel channel) async {
    final s = Strings.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('deleteChannel')),
        content: Text(s.t('deleteChannelConfirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(s.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(s.t('delete')),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await widget.studio.deleteChannel(channel.id);
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ListenableBuilder(
      listenable: widget.studio,
      builder: (context, _) {
        final channel = _channel;
        if (channel == null) return const SizedBox.shrink();
        final savedKey = widget.studio.keyOfChannel(channel.id);
        final ready = widget.studio.isChannelConfigured(channel);
        final filter = _searchCtrl.text.trim().toLowerCase();

        return StudioPageBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              actions: [
                IconButton(
                  tooltip: s.t('beginnerGuideBtn'),
                  onPressed: () =>
                      showApiGuideSheet(context, initialTab: 'relay'),
                  icon: const Icon(Icons.help_outline_rounded),
                ),
                IconButton(
                  onPressed: () => _editName(channel),
                  icon: const Icon(Icons.edit_outlined),
                ),
              ],
            ),
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                  children: [
                    // Hero avatar + channel identity
                    Row(
                      children: [
                        _ChannelAvatar(
                          letter: channel.avatarLetter,
                          size: 56,
                          fontSize: 22,
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                channel.name,
                                style: textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  if (ready) ...[
                                    const _ReadyDot(),
                                    const SizedBox(width: 6),
                                  ],
                                  Expanded(
                                    child: Text(
                                      '${ready ? s.t('channelReady') : s.t('channelMissingKey')} · ${channel.hostLabel}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.bodySmall?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // Stats row: Models count & Protocol
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${channel.enabledModelCount} / ${channel.models.length}',
                                style: textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                s.t('channelsTitle'),
                                style: textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              final next = switch (channel.protocol) {
                                ApiProtocol.openai => ApiProtocol.anthropic,
                                ApiProtocol.anthropic => ApiProtocol.responses,
                                ApiProtocol.responses => ApiProtocol.openai,
                              };
                              widget.studio.upsertChannel(
                                channel.copyWith(protocol: next),
                              );
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          channel.protocol ==
                                                  ApiProtocol.anthropic
                                              ? 'Anthropic'
                                              : (channel.protocol ==
                                                        ApiProtocol.responses
                                                    ? 'Responses'
                                                    : 'OpenAI'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: textTheme.titleLarge?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      const Icon(
                                        Icons.arrow_drop_down_rounded,
                                        size: 20,
                                      ),
                                    ],
                                  ),
                                  Text(
                                    s.t('protocol'),
                                    style: textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // Connection group
                    _GroupLabel(s.t('configure')),
                    StudioSurface(
                      child: Column(
                        children: [
                          ListTile(
                            leading: const Icon(Icons.link_rounded),
                            title: Text(s.t('endpoint')),
                            subtitle: Text(
                              channel.baseUrl.isEmpty ? '—' : channel.baseUrl,
                              textDirection: TextDirection.ltr,
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => _editBaseUrl(channel),
                          ),
                          if (channel.suspectsMissingV1)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                              child: _MissingV1Banner(
                                onFix: () => widget.studio.upsertChannel(
                                  channel.copyWith(
                                    baseUrl:
                                        '${channel.baseUrl.replaceFirst(RegExp(r'/+$'), '')}/v1',
                                  ),
                                ),
                              ),
                            ),
                          Divider(
                            height: 1,
                            indent: 56,
                            color: scheme.outlineVariant.withValues(alpha: 0.4),
                          ),
                          ListTile(
                            leading: const Icon(Icons.vpn_key_outlined),
                            title: Text(s.t('key')),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  savedKey.isEmpty
                                      ? s.t('keyNotSet')
                                      : '${s.t('keySaved')} · ${maskApiKey(savedKey)}',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(Icons.chevron_right_rounded),
                              ],
                            ),
                            onTap: () => _editKey(channel),
                          ),
                          Divider(
                            height: 1,
                            indent: 56,
                            color: scheme.outlineVariant.withValues(alpha: 0.4),
                          ),
                          ListTile(
                            leading: _syncing
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.sensors_rounded),
                            title: Text(s.t('testConnection')),
                            trailing: _syncStatus == null
                                ? null
                                : Text(
                                    _syncStatus!,
                                    style: textTheme.bodySmall?.copyWith(
                                      color: scheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                            onTap: _syncing
                                ? null
                                : () => _testAndSyncModels(channel),
                          ),
                          ExpansionTile(
                            leading: const Icon(Icons.tune_rounded),
                            title: Text(s.t('imageCompatibility')),
                            children: [
                              SwitchListTile(
                                title: Text(s.t('imageStream')),
                                subtitle: Text(s.t('imageStreamNote')),
                                value: channel.imageStream,
                                onChanged: (v) => widget.studio.upsertChannel(
                                  channel.copyWith(imageStream: v),
                                ),
                              ),
                              SwitchListTile(
                                title: Text(s.t('imageResponseB64')),
                                subtitle: Text(s.t('imageResponseB64Note')),
                                value: channel.imageResponseB64,
                                onChanged: (v) => widget.studio.upsertChannel(
                                  channel.copyWith(imageResponseB64: v),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Models group
                    _GroupLabel(
                      '${s.t('channelsTitle')} · ${channel.models.length} — ${s.t('modelsHintTapRole')}',
                    ),
                    StudioSurface(
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                            child: Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _newModelCtrl,
                                    autocorrect: false,
                                    textDirection: TextDirection.ltr,
                                    decoration: InputDecoration(
                                      hintText: s.t('addCustomModelHint'),
                                      isDense: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                FilledButton.tonal(
                                  onPressed: () => _addManualModel(channel),
                                  child: Text(s.t('addModel')),
                                ),
                              ],
                            ),
                          ),
                          if (channel.models.length > 6)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
                              child: TextField(
                                controller: _searchCtrl,
                                decoration: InputDecoration(
                                  hintText: s.t('searchModels'),
                                  prefixIcon: const Icon(Icons.search, size: 18),
                                  isDense: true,
                                ),
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                          for (var i = 0; i < channel.models.length; i++)
                            if (filter.isEmpty ||
                                channel.models[i].id.toLowerCase().contains(
                                  filter,
                                ) ||
                                channel.models[i].displayName
                                    .toLowerCase()
                                    .contains(filter))
                              _ChannelModelTile(
                                studio: widget.studio,
                                channel: channel,
                                index: i,
                              ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),

                    Center(
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: scheme.error,
                        ),
                        onPressed: () => _confirmDelete(channel),
                        icon: const Icon(Icons.delete_outline_rounded),
                        label: Text(s.t('deleteChannel')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ChannelModelTile extends StatelessWidget {
  const _ChannelModelTile({
    required this.studio,
    required this.channel,
    required this.index,
  });

  final Studio studio;
  final ApiChannel channel;
  final int index;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final scheme = Theme.of(context).colorScheme;
    final item = channel.models[index];

    final (roleLabel, roleColor) = switch (item.role) {
      ChannelModelRole.chat => (s.t('roleChat'), scheme.primary),
      ChannelModelRole.image => (s.t('roleImage'), const Color(0xFF4ECD84)),
      ChannelModelRole.video => (s.t('roleVideo'), const Color(0xFFF6BE4F)),
    };

    Future<void> toggleEnabled() async {
      final list = List<ChannelModelItem>.of(channel.models);
      list[index] = item.copyWith(enabled: !item.enabled);
      await studio.upsertChannel(channel.copyWith(models: list));
    }

    Future<void> cycleRole() async {
      final list = List<ChannelModelItem>.of(channel.models);
      list[index] = item.copyWith(role: item.nextRole);
      await studio.upsertChannel(channel.copyWith(models: list));
    }

    Future<void> setDefault() async {
      if (!item.enabled) {
        final list = List<ChannelModelItem>.of(channel.models);
        list[index] = item.copyWith(enabled: true);
        await studio.upsertChannel(channel.copyWith(models: list));
      }
      await studio.selectChannelModel(item.role, channel.id, item.id);
    }

    return ListTile(
      dense: true,
      leading: Checkbox(
        value: item.enabled,
        onChanged: (_) => toggleEnabled(),
      ),
      title: Text(item.id, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: cycleRole,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: roleColor.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$roleLabel ↻',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: roleColor,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed: setDefault,
            child: Text(
              s.t('setAsDefault'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
      onTap: toggleEnabled,
    );
  }
}

class _MissingV1Banner extends StatelessWidget {
  const _MissingV1Banner({required this.onFix});

  final VoidCallback onFix;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFFF6BE4F).withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: const Color(0xFFF6BE4F).withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              s.t('missingV1Warning'),
              style: TextStyle(
                fontSize: 12,
                color: scheme.brightness == Brightness.dark
                    ? const Color(0xFFFDD663)
                    : const Color(0xFFB06000),
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonal(
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              shape: const StadiumBorder(),
            ),
            onPressed: onFix,
            child: Text(s.t('appendV1')),
          ),
        ],
      ),
    );
  }
}

class _RoutingModeToggle extends StatelessWidget {
  const _RoutingModeToggle({
    required this.fixed,
    required this.keepLastLabel,
    required this.fixedLabel,
    required this.onChanged,
  });

  final bool fixed;
  final String keepLastLabel;
  final String fixedLabel;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget segment(String label, bool active, VoidCallback onTap) => Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 9),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? scheme.secondaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: active
                  ? scheme.onSecondaryContainer
                  : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        children: [
          segment(keepLastLabel, !fixed, () => onChanged(false)),
          segment(fixedLabel, fixed, () => onChanged(true)),
        ],
      ),
    );
  }
}

class _ChannelAvatar extends StatelessWidget {
  const _ChannelAvatar({
    required this.letter,
    this.officialId,
    this.size = 40,
    this.fontSize = 15.5,
  });

  final String letter;
  final String? officialId;
  final double size;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (bg, fg) = switch (officialId) {
      'deepseek' => (
        const Color(0xFF4D6BFE).withValues(alpha: 0.2),
        const Color(0xFF9BB0FF),
      ),
      'kling' => (
        const Color(0xFF4ECD84).withValues(alpha: 0.2),
        const Color(0xFF6DD58C),
      ),
      'seedance' => (
        const Color(0xFFFF9559).withValues(alpha: 0.2),
        const Color(0xFFFFB085),
      ),
      _ => (scheme.surfaceContainerHighest, scheme.onSurface),
    };
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      child: Text(
        letter,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _ReadyDot extends StatelessWidget {
  const _ReadyDot();

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    decoration: const BoxDecoration(
      color: Color(0xFF6DD58C),
      shape: BoxShape.circle,
    ),
  );
}
