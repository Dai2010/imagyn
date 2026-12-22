import 'package:flutter/material.dart';
import 'liquid_glass.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/channels.dart';
import '../l10n/strings.dart';

/// Opens the beginner-friendly step-by-step API purchase & setup tutorial:
/// a rounded bottom sheet on phones, or a centered dialog on wide screens.
Future<void> showApiGuideSheet(
  BuildContext context, {
  String initialTab = 'official',
}) async {
  final narrow = MediaQuery.sizeOf(context).width < 600;
  if (narrow) {
    await showLiquidBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.88,
        child: ApiGuideSheet(initialTab: initialTab),
      ),
    );
  } else {
    await showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 680),
          child: ApiGuideSheet(initialTab: initialTab, isDialog: true),
        ),
      ),
    );
  }
}

class ApiGuideSheet extends StatefulWidget {
  const ApiGuideSheet({
    super.key,
    this.initialTab = 'official',
    this.isDialog = false,
  });

  final String initialTab;
  final bool isDialog;

  @override
  State<ApiGuideSheet> createState() => _ApiGuideSheetState();
}

class _ApiGuideSheetState extends State<ApiGuideSheet> {
  late String _tab = widget.initialTab;

  Future<void> _openExternal(String url) async {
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

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, widget.isDialog ? 20 : 4, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.school_outlined,
                  size: 20,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.t('guideSheetTitle'),
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      s.t('guideSheetSub'),
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _tabChip('official', s.t('guideTabOfficial'), scheme),
                const SizedBox(width: 8),
                _tabChip('relay', s.t('guideTabRelay'), scheme),
                const SizedBox(width: 8),
                _tabChip('errors', s.t('guideTabErrors'), scheme),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: ListView(
              children: switch (_tab) {
                'relay' => _buildRelaySteps(s, scheme, textTheme),
                'errors' => _buildErrorSteps(s, scheme, textTheme),
                _ => _buildOfficialSteps(s, scheme, textTheme),
              },
            ),
          ),
          const SizedBox(height: 10),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              shape: const StadiumBorder(),
            ),
            onPressed: () => Navigator.pop(context),
            child: Text(s.t('guideGotIt')),
          ),
        ],
      ),
    );
  }

  Widget _tabChip(String id, String label, ColorScheme scheme) {
    final active = _tab == id;
    return ChoiceChip(
      label: Text(label),
      selected: active,
      showCheckmark: false,
      onSelected: (_) => setState(() => _tab = id),
      selectedColor: scheme.primaryContainer,
      labelStyle: TextStyle(
        fontWeight: FontWeight.w600,
        color: active ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
      ),
      shape: const StadiumBorder(),
    );
  }

  List<Widget> _buildOfficialSteps(
    Strings s,
    ColorScheme scheme,
    TextTheme textTheme,
  ) => [
    _stepCard(
      number: '1',
      title: s.t('guideOffStep1Title'),
      description: s.t('guideOffStep1Desc'),
      scheme: scheme,
      textTheme: textTheme,
    ),
    _stepCard(
      number: '2',
      title: s.t('guideOffStep2Title'),
      description: s.t('guideOffStep2Desc'),
      scheme: scheme,
      textTheme: textTheme,
      extra: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final spec in officialChannelSpecs)
              ActionChip(
                avatar: const Icon(Icons.open_in_new_rounded, size: 15),
                label: Text(spec.defaultName),
                onPressed: () => _openExternal(spec.buyUrl),
              ),
          ],
        ),
      ),
    ),
    _stepCard(
      number: '3',
      title: s.t('guideOffStep3Title'),
      description: s.t('guideOffStep3Desc'),
      scheme: scheme,
      textTheme: textTheme,
    ),
  ];

  List<Widget> _buildRelaySteps(
    Strings s,
    ColorScheme scheme,
    TextTheme textTheme,
  ) => [
    _stepCard(
      number: '1',
      title: s.t('guideRelayStep1Title'),
      description: s.t('guideRelayStep1Desc'),
      scheme: scheme,
      textTheme: textTheme,
      extra: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          children: [
            _exampleRow(
              ok: true,
              code: 'https://api.example.com/v1',
              tag: s.t('guideExCorrect'),
              scheme: scheme,
            ),
            const SizedBox(height: 6),
            _exampleRow(
              ok: false,
              code: 'https://api.example.com',
              tag: s.t('guideExMissingV1'),
              scheme: scheme,
            ),
            const SizedBox(height: 6),
            _exampleRow(
              ok: false,
              code: 'https://…/v1/images/generations',
              tag: s.t('guideExNoSuffix'),
              scheme: scheme,
            ),
          ],
        ),
      ),
    ),
    _stepCard(
      number: '2',
      title: s.t('guideRelayStep2Title'),
      description: s.t('guideRelayStep2Desc'),
      scheme: scheme,
      textTheme: textTheme,
    ),
    _stepCard(
      number: '3',
      title: s.t('guideRelayStep3Title'),
      description: s.t('guideRelayStep3Desc'),
      scheme: scheme,
      textTheme: textTheme,
    ),
  ];

  List<Widget> _buildErrorSteps(
    Strings s,
    ColorScheme scheme,
    TextTheme textTheme,
  ) => [
    _stepCard(
      number: '!',
      title: s.t('guideErr401Title'),
      description: s.t('guideErr401Desc'),
      scheme: scheme,
      textTheme: textTheme,
    ),
    _stepCard(
      number: '!',
      title: s.t('guideErr404Title'),
      description: s.t('guideErr404Desc'),
      scheme: scheme,
      textTheme: textTheme,
    ),
    _stepCard(
      number: '!',
      title: s.t('guideErrFmtTitle'),
      description: s.t('guideErrFmtDesc'),
      scheme: scheme,
      textTheme: textTheme,
    ),
  ];

  Widget _stepCard({
    required String number,
    required String title,
    required String description,
    required ColorScheme scheme,
    required TextTheme textTheme,
    Widget? extra,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    number,
                    style: TextStyle(
                      color: scheme.onPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              description,
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.48,
              ),
            ),
            if (extra != null) extra,
          ],
        ),
      ),
    ),
  );

  Widget _exampleRow({
    required bool ok,
    required String code,
    required String tag,
    required ColorScheme scheme,
  }) {
    final bg = ok
        ? const Color(0xFF1E8E3E).withValues(alpha: 0.14)
        : scheme.errorContainer.withValues(alpha: 0.55);
    final fg = ok
        ? (scheme.brightness == Brightness.dark
              ? const Color(0xFF81C995)
              : const Color(0xFF137333))
        : scheme.onErrorContainer;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle_outline : Icons.cancel_outlined,
            size: 15,
            color: fg,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              code,
              textDirection: TextDirection.ltr,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            tag,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}
