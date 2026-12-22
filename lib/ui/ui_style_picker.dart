import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/studio.dart';
import '../l10n/strings.dart';
import 'api_guide_sheet.dart';
import 'liquid_glass.dart';

/// First-launch onboarding screen allowing new users to choose between
/// Minimal mode (`UiStyleMode.minimal`) and Advanced Liquid Glass × Bento UI
/// (`UiStyleMode.advanced`) before entering the app or configuring APIs.
class UiStyleOnboardingScreen extends StatefulWidget {
  const UiStyleOnboardingScreen({
    super.key,
    required this.studio,
    required this.onConfigure,
    required this.onConfirmEnter,
  });

  final Studio studio;
  final Future<void> Function(UiStyleMode mode) onConfigure;
  final Future<void> Function(UiStyleMode mode) onConfirmEnter;

  @override
  State<UiStyleOnboardingScreen> createState() =>
      _UiStyleOnboardingScreenState();
}

class _UiStyleOnboardingScreenState extends State<UiStyleOnboardingScreen> {
  late UiStyleMode _selected = widget.studio.uiStyleMode;

  void _pick(UiStyleMode mode) {
    setState(() => _selected = mode);
    widget.studio.setUiStyleMode(mode);
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            LiquidGlassTokens.orbViolet,
                            LiquidGlassTokens.orbCyan,
                          ],
                        ),
                      ),
                      child: const Icon(
                        Icons.auto_awesome_rounded,
                        size: 30,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    s.t('welcome'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    s.t('onboardingUiTitle'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    s.t('onboardingUiSubtitle'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 24),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final sideBySide = constraints.maxWidth >= 280;
                      final cards = [
                        _StyleOptionCard(
                          key: const ValueKey('pickUiMinimal'),
                          title: s.t('uiModeMinimal'),
                          description: s.t('uiModeMinimalDesc'),
                          selected: _selected == UiStyleMode.minimal,
                          advancedPreview: false,
                          dark: dark,
                          onTap: () => _pick(UiStyleMode.minimal),
                        ),
                        _StyleOptionCard(
                          key: const ValueKey('pickUiAdvanced'),
                          title: s.t('uiModeAdvanced'),
                          description: s.t('uiModeAdvancedDesc'),
                          selected: _selected == UiStyleMode.advanced,
                          advancedPreview: true,
                          dark: dark,
                          onTap: () => _pick(UiStyleMode.advanced),
                        ),
                      ];
                      if (sideBySide) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: cards[0]),
                            const SizedBox(width: 14),
                            Expanded(child: cards[1]),
                          ],
                        );
                      }
                      return Column(
                        children: [
                          cards[0],
                          const SizedBox(height: 12),
                          cards[1],
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    key: const ValueKey('confirmUiStyle'),
                    onPressed: () => widget.onConfirmEnter(_selected),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Text(s.t('onboardingUiConfirm')),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    key: const ValueKey('configureWithUiStyle'),
                    onPressed: () => widget.onConfigure(_selected),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Text(s.t('configure')),
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: () => showApiGuideSheet(context),
                    child: Text(s.t('apiGuide')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StyleOptionCard extends StatelessWidget {
  const _StyleOptionCard({
    super.key,
    required this.title,
    required this.description,
    required this.selected,
    required this.advancedPreview,
    required this.dark,
    required this.onTap,
  });

  final String title;
  final String description;
  final bool selected;
  final bool advancedPreview;
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final borderColor = selected
        ? (advancedPreview ? LiquidGlassTokens.orbViolet : scheme.primary)
        : scheme.outlineVariant.withValues(alpha: 0.6);

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: dark
              ? Colors.white.withValues(alpha: selected ? 0.10 : 0.04)
              : Colors.white.withValues(alpha: selected ? 0.94 : 0.72),
          border: Border.all(
            color: borderColor,
            width: selected ? 2.0 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _MiniPreview(advanced: advancedPreview),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 18,
                  color: selected ? borderColor : scheme.onSurfaceVariant,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              description,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniPreview extends StatelessWidget {
  const _MiniPreview({required this.advanced});
  final bool advanced;

  @override
  Widget build(BuildContext context) {
    if (!advanced) {
      return Container(
        height: 92,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFF161719),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Column(
          children: [
            Container(
              height: 22,
              decoration: BoxDecoration(
                color: const Color(0xFF282644),
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF222428),
                        borderRadius: BorderRadius.circular(7),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF222428),
                        borderRadius: BorderRadius.circular(7),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Container(
              height: 12,
              decoration: BoxDecoration(
                color: const Color(0xFF1F2125),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      height: 92,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF141226), Color(0xFF0A0D18), Color(0xFF101F2E)],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      ),
      child: Column(
        children: [
          Container(
            height: 22,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  LiquidGlassTokens.orbViolet.withValues(alpha: 0.45),
                  LiquidGlassTokens.orbPeach.withValues(alpha: 0.35),
                ],
              ),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  flex: 7,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.24),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 5,
                  child: Container(
                    decoration: BoxDecoration(
                      color: LiquidGlassTokens.orbCyan.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.24),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: Container(
              width: 78,
              height: 12,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.20),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
