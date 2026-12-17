import 'package:flutter/material.dart';

import '../core/channels.dart';
import '../core/studio.dart';
import '../l10n/strings.dart';
import 'api_guide_sheet.dart';
import 'channel_hub.dart';

/// Main-screen cross-channel 2-column model picker sheet (mirrors Fig 2):
/// horizontal channel pills at the top, 2-column rounded model cards in the
/// middle, and a bottom "Manage models ›" link jumping straight to ChannelHubPage.
class ModelPicker extends StatefulWidget {
  const ModelPicker({
    super.key,
    required this.studio,
    this.agent = false,
    this.video = false,
  });

  final Studio studio;
  final bool agent;
  final bool video;

  @override
  State<ModelPicker> createState() => _ModelPickerState();
}

class _ModelPickerState extends State<ModelPicker> {
  late final TextEditingController _model;
  String _selectedChannelId = '';
  bool _showManualInput = false;

  ChannelModelRole get _role => widget.video
      ? ChannelModelRole.video
      : (widget.agent ? ChannelModelRole.chat : ChannelModelRole.image);

  String get _currentModelId => widget.video
      ? widget.studio.videoModel
      : (widget.agent
            ? widget.studio.activeConfig.agentModel
            : widget.studio.activeConfig.imageModel);

  List<ApiChannel> get _availableChannels {
    final matching = <ApiChannel>[];
    for (final channel in widget.studio.channels) {
      final hasModels = channel.enabledModelsFor(_role).isNotEmpty;
      final configured = widget.studio.isChannelConfigured(channel);
      if (configured && hasModels) matching.add(channel);
    }
    if (matching.isNotEmpty) return matching;
    // Fallback: any channel that already has enabled models for this role even
    // if its key is saved in global key or about to be filled.
    return [
      for (final channel in widget.studio.channels)
        if (!channel.official && channel.enabledModelsFor(_role).isNotEmpty)
          channel,
    ];
  }

  @override
  void initState() {
    super.initState();
    _model = TextEditingController(text: _currentModelId);
    final activeChanId = widget.studio.channelRouting.channelIdOf(_role);
    final avail = _availableChannels;
    if (avail.any((c) => c.id == activeChanId)) {
      _selectedChannelId = activeChanId;
    } else if (avail.isNotEmpty) {
      _selectedChannelId = avail.first.id;
    }
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  Future<void> _pickTile(ApiChannel channel, ChannelModelItem item) async {
    await widget.studio.selectChannelModel(_role, channel.id, item.id);
    if (!mounted) return;
    Navigator.pop(context, item.id);
  }

  Future<void> _openManageModels() async {
    final nav = Navigator.of(context);
    nav.pop();
    await nav.push(
      MaterialPageRoute<void>(
        builder: (_) => ChannelHubPage(studio: widget.studio),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final dark = scheme.brightness == Brightness.dark;
    final channels = _availableChannels;

    if (channels.isNotEmpty &&
        !channels.any((c) => c.id == _selectedChannelId)) {
      _selectedChannelId = channels.first.id;
    }
    final activeChannel = channels.isEmpty
        ? null
        : channels.firstWhere(
            (c) => c.id == _selectedChannelId,
            orElse: () => channels.first,
          );
    final models = activeChannel?.enabledModelsFor(_role) ?? const [];
    final activeRouteChan = widget.studio.channelRouting.channelIdOf(_role);
    final activeModel = _currentModelId;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        4,
        18,
        MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.76,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Title bar
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.t('selectModelTitle'),
                    style: textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: s.t('manualModelInput'),
                  onPressed: () =>
                      setState(() => _showManualInput = !_showManualInput),
                  icon: Icon(
                    Icons.keyboard_alt_outlined,
                    size: 20,
                    color: _showManualInput
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),

            // Manual custom model ID bar (always shown when no channel models
            // are configured yet, or when toggled via keyboard icon).
            if (_showManualInput || channels.isEmpty) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('modelId'),
                      controller: _model,
                      autocorrect: false,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: s.t('modelId'),
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: _model.text.trim().isEmpty
                        ? null
                        : () => Navigator.pop(context, _model.text.trim()),
                    child: Text(s.t('applyModel')),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],

            if (channels.isNotEmpty) ...[
              const SizedBox(height: 8),
              // Top horizontal channel pills bar (mirrors Fig 2)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var i = 0; i < channels.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      _ChannelPill(
                        label: channels[i].name,
                        selected: channels[i].id == activeChannel?.id,
                        dark: dark,
                        scheme: scheme,
                        onTap: () =>
                            setState(() => _selectedChannelId = channels[i].id),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 2-Column Rounded Model Cards Grid (mirrors Fig 2, odd last item full-width)
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    children: _buildTwoColumnRows(
                      models: models,
                      activeChannel: activeChannel!,
                      activeRouteChan: activeRouteChan,
                      activeModel: activeModel,
                      dark: dark,
                      scheme: scheme,
                    ),
                  ),
                ),
              ),
            ] else ...[
              // Empty onboarding state with direct tutorial & channel setup buttons
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      s.t('noConfiguredChannels'),
                      style: textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      onPressed: () => showApiGuideSheet(context),
                      icon: const Icon(Icons.school_outlined, size: 18),
                      label: Text(s.t('beginnerGuideBtn')),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 10),
            // Bottom centered "Manage models ›" link
            Center(
              child: TextButton(
                onPressed: _openManageModels,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      s.t('manageModels'),
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: scheme.onSurface,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildTwoColumnRows({
    required List<ChannelModelItem> models,
    required ApiChannel activeChannel,
    required String activeRouteChan,
    required String activeModel,
    required bool dark,
    required ColorScheme scheme,
  }) {
    final rows = <Widget>[];
    for (var i = 0; i < models.length; i += 2) {
      final first = models[i];
      final hasSecond = i + 1 < models.length;
      final firstSelected =
          first.id == activeModel &&
          (activeRouteChan.isEmpty || activeRouteChan == activeChannel.id);

      if (!hasSecond) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _ModelGridTile(
              title: first.displayName,
              selected: firstSelected,
              dark: dark,
              scheme: scheme,
              onTap: () => _pickTile(activeChannel, first),
            ),
          ),
        );
      } else {
        final second = models[i + 1];
        final secondSelected =
            second.id == activeModel &&
            (activeRouteChan.isEmpty || activeRouteChan == activeChannel.id);
        rows.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _ModelGridTile(
                      title: first.displayName,
                      selected: firstSelected,
                      dark: dark,
                      scheme: scheme,
                      onTap: () => _pickTile(activeChannel, first),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ModelGridTile(
                      title: second.displayName,
                      selected: secondSelected,
                      dark: dark,
                      scheme: scheme,
                      onTap: () => _pickTile(activeChannel, second),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
    }
    return rows;
  }
}

class _ChannelPill extends StatelessWidget {
  const _ChannelPill({
    required this.label,
    required this.selected,
    required this.dark,
    required this.scheme,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool dark;
  final ColorScheme scheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? (dark ? const Color(0xFF383B42) : scheme.primaryContainer)
        : (dark ? const Color(0xFF27292E) : scheme.surfaceContainerHighest);
    final fg = selected
        ? (dark ? Colors.white : scheme.onPrimaryContainer)
        : scheme.onSurfaceVariant;
    final border = selected
        ? (dark ? const Color(0xFF6B707B) : scheme.primary)
        : Colors.transparent;

    return Material(
      color: bg,
      shape: StadiumBorder(side: BorderSide(color: border)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: fg,
            ),
          ),
        ),
      ),
    );
  }
}

class _ModelGridTile extends StatelessWidget {
  const _ModelGridTile({
    required this.title,
    required this.selected,
    required this.dark,
    required this.scheme,
    required this.onTap,
  });

  final String title;
  final bool selected;
  final bool dark;
  final ColorScheme scheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? (dark ? const Color(0xFF3F4248) : scheme.primaryContainer)
        : (dark ? const Color(0xFF24262A) : scheme.surfaceContainerLow);
    final borderColor = selected
        ? (dark ? const Color(0xFFC4C7CE) : scheme.primary)
        : (dark ? const Color(0xFF303339) : scheme.outlineVariant);

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: borderColor, width: selected ? 1.5 : 1.0),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 68),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                      height: 1.25,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected
                        ? (dark ? const Color(0xFFEEF0F3) : scheme.primary)
                        : Colors.transparent,
                    border: Border.all(
                      color: selected
                          ? (dark ? const Color(0xFFEEF0F3) : scheme.primary)
                          : scheme.outline,
                      width: 1.7,
                    ),
                  ),
                  child: selected
                      ? Icon(
                          Icons.check_rounded,
                          size: 15,
                          color: dark
                              ? const Color(0xFF17181B)
                              : scheme.onPrimary,
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
