import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/studio.dart';
import '../l10n/strings.dart';
import 'liquid_glass.dart';

class GalleryView extends StatefulWidget {
  const GalleryView({
    super.key,
    required this.studio,
    required this.imageBuilder,
    required this.onPreview,
    required this.onAction,
    required this.onReuse,
  });
  final Studio studio;
  final Widget Function(Asset) imageBuilder;
  final ValueChanged<Asset> onPreview;
  final void Function(String, Asset) onAction;
  final void Function(String, ImageOptions) onReuse;
  @override
  State<GalleryView> createState() => _GalleryViewState();
}

class _GalleryViewState extends State<GalleryView> {
  final search = TextEditingController();
  bool favoritesOnly = false;
  String filter = 'all';
  Studio get studio => widget.studio;
  Strings get s => Strings.of(context);
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  List<Asset> _visibleAssets(String query) {
    if (filter != 'all' && filter != 'complete') return const [];
    if (query.isEmpty && !favoritesOnly) return studio.gallery;
    return studio.gallery.where((asset) {
      if (favoritesOnly && !studio.favorites.contains(asset.id)) return false;
      if (query.isEmpty) return true;
      final model = asset.parameters['model'] ?? '';
      return '${asset.id} ${asset.prompt} $model'.toLowerCase().contains(query);
    }).toList();
  }

  List<ImageJob> _visibleJobs(String query) {
    if (favoritesOnly) return const [];
    if (query.isEmpty && filter == 'all') return studio.jobs;
    return studio.jobs.where((job) {
      if (filter != 'all' && filter != job.state) return false;
      if (query.isEmpty) return true;
      final model = job.record['model'] ?? '';
      return '${job.id} ${job.prompt} $model'.toLowerCase().contains(query);
    }).toList();
  }

  Widget _toolbar(int count) {
    final scheme = Theme.of(context).colorScheme;
    final state = filter == 'unknown' ? 'interrupted' : filter;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: s.t('searchGallery'),
              prefixIcon: const Icon(Icons.search_rounded),
              isDense: true,
              suffixIcon: search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: s.t('close'),
                      onPressed: () => setState(search.clear),
                      icon: const Icon(Icons.close, size: 18),
                    ),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              PopupMenuButton<String>(
                tooltip: s.t('filter'),
                initialValue: filter,
                onSelected: (v) => setState(() => filter = v),
                itemBuilder: (_) => [
                  for (final v in [
                    'all',
                    'complete',
                    'submitting',
                    'failed',
                    'unknown',
                  ])
                    PopupMenuItem(
                      value: v,
                      child: Text(s.t(v == 'unknown' ? 'interrupted' : v)),
                    ),
                ],
                child: Chip(
                  avatar: const Icon(Icons.tune_rounded, size: 18),
                  label: Text('${s.t(state)} · $count'),
                  backgroundColor: scheme.secondaryContainer,
                ),
              ),
              FilterChip(
                selected: favoritesOnly,
                showCheckmark: false,
                avatar: Icon(
                  favoritesOnly ? Icons.star_rounded : Icons.star_outline,
                  size: 18,
                ),
                label: Text(s.t('favorites')),
                onSelected: (value) => setState(() => favoritesOnly = value),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = search.text.trim().toLowerCase();
    final assets = _visibleAssets(query);
    final jobs = _visibleJobs(query);
    return Column(
      children: [
        _toolbar(assets.length + jobs.length),
        Expanded(
          child: assets.isEmpty && jobs.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Theme.of(
                                context,
                              ).colorScheme.outlineVariant,
                            ),
                          ),
                          child: Icon(
                            Icons.photo_library_outlined,
                            size: 26,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          s.t(
                            studio.gallery.isEmpty && studio.jobs.isEmpty
                                ? 'emptyGallery'
                                : 'noMatches',
                          ),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 1050
                        ? 3
                        : constraints.maxWidth >= 700
                        ? 2
                        : 1;
                    return GridView.builder(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisExtent: 360,
                        mainAxisSpacing: 18,
                        crossAxisSpacing: 18,
                      ),
                      itemCount: jobs.length + assets.length,
                      itemBuilder: (_, index) => index < jobs.length
                          ? _job(jobs[index])
                          : _asset(assets[index - jobs.length]),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _frame(Widget image, Widget details, {VoidCallback? onTap}) {
    final content = InkWell(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: image),
          SizedBox(
            height: 176,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
              child: details,
            ),
          ),
        ],
      ),
    );
    if (LiquidUiScope.isAdvanced(context)) {
      return LiquidGlassCard(radius: 20, enableBlur: false, child: content);
    }
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
      child: content,
    );
  }

  /// What was asked for, and what actually came back when the two differ. That
  /// difference is the only way to see a service ignoring the requested size,
  /// so it is shown rather than hidden behind the requested value.
  String _assetSize(Asset asset) {
    final s = Strings.of(context);
    String label(String value) =>
        value == 'auto' ? s.t('auto') : ratioOfSize(value) ?? value;
    final requested = asset.parameters['size'] as String?;
    final actual = asset.parameters['actualSize'] as String?;
    if (requested == null) return actual == null ? '' : label(actual);
    if (actual == null || actual == requested) return label(requested);
    return '${label(requested)} → ${label(actual)}';
  }

  Widget _asset(Asset asset) => _frame(
    Stack(
      fit: StackFit.expand,
      children: [
        widget.imageBuilder(asset),
        if (asset.parameters['size'] != null ||
            asset.parameters['actualSize'] != null)
          PositionedDirectional(
            start: 10,
            top: 10,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 5,
                ),
                child: Text(
                  _assetSize(asset),
                  style: const TextStyle(color: Colors.white, fontSize: 11),
                ),
              ),
            ),
          ),
      ],
    ),
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            asset.prompt,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (asset.parameters['model'] != null)
          Text(
            '${asset.parameters['model']}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall,
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            IconButton(
              tooltip: s.t('favorites'),
              visualDensity: VisualDensity.compact,
              onPressed: () => studio.toggleFavorite(asset),
              icon: Icon(
                studio.favorites.contains(asset.id)
                    ? Icons.star_rounded
                    : Icons.star_outline_rounded,
                size: 20,
              ),
            ),
            IconButton(
              tooltip: s.t('share'),
              visualDensity: VisualDensity.compact,
              onPressed: () => studio.shareAsset(asset),
              icon: const Icon(Icons.ios_share_rounded, size: 20),
            ),
            PopupMenuButton<String>(
              tooltip: s.t('more'),
              onSelected: (v) => widget.onAction(v, asset),
              itemBuilder: (_) => [
                PopupMenuItem(value: 'reuse', child: Text(s.t('reusePrompt'))),
                PopupMenuItem(value: 'save', child: Text(s.t('saveImage'))),
                PopupMenuItem(value: 'edit', child: Text(s.t('edit'))),
                PopupMenuItem(
                  value: 'agent',
                  child: Text(s.t('continueAgent')),
                ),
                PopupMenuItem(value: 'delete', child: Text(s.t('delete'))),
              ],
            ),
          ],
        ),
      ],
    ),
    onTap: () => widget.onPreview(asset),
  );

  Widget _job(ImageJob job) {
    final running = job.state == 'submitting';
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground) = switch (job.state) {
      'submitting' => (scheme.primaryContainer, scheme.onPrimaryContainer),
      'unknown' => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
      _ => (scheme.errorContainer, scheme.onErrorContainer),
    };
    return _frame(
      ColoredBox(
        color: background,
        child: Center(
          child: running
              ? CircularProgressIndicator(color: foreground)
              : Icon(
                  job.state == 'unknown'
                      ? Icons.help_outline_rounded
                      : Icons.error_outline_rounded,
                  size: 40,
                  color: foreground,
                ),
        ),
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            s.t(
              running
                  ? 'working'
                  : job.state == 'unknown'
                  ? 'interrupted'
                  : 'failed',
            ),
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Text(
              job.prompt,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (!running)
                TextButton(
                  onPressed: () => _jobDetails(job),
                  child: Text(s.t('details')),
                ),
              if (running)
                TextButton(
                  onPressed: studio.cancel,
                  child: Text(s.t('cancel')),
                ),
              IconButton(
                tooltip: s.t('deleteRecord'),
                visualDensity: VisualDensity.compact,
                onPressed: () => _deleteJob(job),
                icon: const Icon(Icons.delete_outline, size: 20),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _deleteJob(ImageJob job) async {
    final running = job.state == 'submitting';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.t('deleteRecord')),
        content: Text(
          s.t(running ? 'deleteRecordRunning' : 'deleteRecordConfirm'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.t('delete')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await studio.deleteJob(job);
  }

  Future<void> _jobDetails(ImageJob job) => showLiquidBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .8,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              s.t(job.state == 'unknown' ? 'interrupted' : 'failed'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            SelectableText(job.prompt),
            const SizedBox(height: 12),
            Text(
              '${job.record['model'] ?? ''} · ${job.options.size == 'auto' ? s.t('auto') : job.options.size} · ${job.options.format.toUpperCase()}',
            ),
            if (job.record['createdAt'] != null)
              Text('${job.record['createdAt']}'),
            const SizedBox(height: 12),
            Text(
              s.t(
                job.state == 'unknown'
                    ? 'unknown'
                    : job.record['error'] as String? ?? 'error',
              ),
            ),
            if (job.record['detail'] != null)
              SelectableText('${job.record['detail']}'),
            const SizedBox(height: 20),
            if ((job.record['outputs'] as List?)?.isNotEmpty == true) ...[
              FilledButton.icon(
                onPressed: studio.busy
                    ? null
                    : () {
                        Navigator.pop(context);
                        studio.retryDownload(job);
                      },
                icon: const Icon(Icons.download_rounded),
                label: Text(s.t('retryDownload')),
              ),
              const SizedBox(height: 8),
            ] else if (job.prompt.trim().isNotEmpty) ...[
              // Nothing ever came back from the service, so the work itself is
              // what gets repeated, from the prompt and references it recorded.
              FilledButton.icon(
                onPressed: studio.busy
                    ? null
                    : () {
                        Navigator.pop(context);
                        studio.retryJob(job);
                      },
                icon: const Icon(Icons.refresh_rounded),
                label: Text(s.t('retryGenerate')),
              ),
              const SizedBox(height: 8),
            ],
            FilledButton(
              onPressed: studio.busy
                  ? null
                  : () {
                      widget.onReuse(job.prompt, job.options);
                      Navigator.pop(context);
                    },
              child: Text(s.t('reusePrompt')),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                _deleteJob(job);
              },
              child: Text(s.t('deleteRecord')),
            ),
          ],
        ),
      ),
    ),
  );
}
