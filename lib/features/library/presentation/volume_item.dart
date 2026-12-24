import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_divider.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../../offline/application/offline_coordinator.dart';
import '../../../offline/presentation/download_book_action.dart';
import '../../../offline/presentation/download_status.dart';
import '../application/catalogue_providers.dart';
import '../application/series_actions.dart';
import '../domain/catalogue_filters.dart';
import '../domain/volume_progress.dart';
import 'book_cover.dart';
import 'cover_context_menu.dart';
import 'cover_reading_progress.dart';
import 'cover_tap_target.dart';
import 'progress_format.dart';
import 'series_header.dart';
import 'volume_browser_controller.dart';

TextStyle? volumeTitleStyle(ThemeData theme) =>
    theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600);

/// Reading state of a volume: Read, In progress (with its percentage) or
/// Unread.
String volumeReadingState(AppStrings strings, VolumeProgress progress) =>
    switch (progress.status) {
      ReadingStatus.completed => strings.text('Read'),
      ReadingStatus.inProgress =>
        progress.ratio == null
            ? strings.text('In progress')
            : strings.text('{0} · {1}', [
                strings.text('In progress'),
                percentLabel(strings, progress.ratio!),
              ]),
      _ => strings.text('Unread'),
    };

/// Status line of a volume: pages, reading state, offline and sync state.
String volumeStatusLine(
  AppStrings strings,
  SeriesVolume volume,
  VolumeProgress progress, {
  bool downloaded = false,
}) {
  if (!volume.available) return strings.text('Unavailable or removed');
  final parts = [
    if (!volume.isEbook && volume.pageCount > 0)
      strings.quantity(volume.pageCount, 'page'),
    volumeReadingState(strings, progress),
    if (downloaded) strings.text('Ready offline'),
    if (progress.conflict) strings.text('Sync conflict'),
  ];
  return parts.reduce((a, b) => strings.text('{0} · {1}', [a, b]));
}

List<CoverMenuAction> _menuActions(
  BuildContext context,
  WidgetRef ref,
  String seriesId,
  SeriesVolume volume,
  VolumeProgress progress,
  int index,
  VolumeActions actions,
) => [
  (
    label: 'Read book',
    icon: InkIcons.bookOpen,
    run: () => (actions.read ?? actions.open)(volume),
  ),
  if (!progress.read)
    (
      label: 'Mark read',
      icon: InkIcons.check,
      run: () => _markVolumeRead(context, ref, seriesId, volume, actions),
    ),
  if (progress.status != ReadingStatus.unread)
    (
      label: 'Mark unread',
      icon: InkIcons.arrowCounterClockwise,
      run: () => actions.mark(volume, read: false),
    ),
  if (index > 0 && actions.markPrevious != null)
    (
      label: 'Mark previous volumes as read',
      icon: InkIcons.listChecks,
      run: () => actions.markPrevious!(volume),
    ),
  if (volume.canDownload &&
      !(ref
              .read(downloadedIdentitiesProvider)
              .asData
              ?.value
              .contains('book:${volume.id}') ??
          false))
    (
      label: 'Download volume',
      icon: InkIcons.downloadSimple,
      run: () => queueDownloadAndNotify(context, ref, volume.id),
    ),
  if (actions.select != null)
    (
      label: 'Select volumes',
      icon: InkIcons.checkSquare,
      run: () => actions.select!(volume),
    ),
];

/// Completing an in-progress book discards its current position. The row,
/// context menu and accessibility action all use the same guarded operation.
/// The confirmed mark is dropped when another account signed in meanwhile.
Future<void> _markVolumeRead(
  BuildContext context,
  WidgetRef ref,
  String seriesId,
  SeriesVolume volume,
  VolumeActions actions,
) async {
  final progress =
      ref.read(seriesProgressProvider(seriesId)).asData?.value.of(volume.id) ??
      VolumeProgress(status: volume.serverStatus, pageIndex: volume.serverPage);
  if (progress.read) return;
  if (progress.reading) {
    final account = await libraryAccount(ref);
    if (!context.mounted ||
        !await confirmInk(
          context,
          title: 'Mark as read?',
          message: '“{0}” is in progress. Marking it as read replaces its current reading position.',
          messageArguments: [volume.title],
          confirmLabel: 'Mark read',
        ) ||
        !context.mounted) {
      return;
    }
    if (account != null && await libraryAccount(ref) != account) return;
  }
  if (context.mounted) await actions.mark(volume, read: true);
}

/// Gesture handlers a [_VolumeTarget] hands to its row or tile surface.
typedef _VolumeGestures = ({
  VoidCallback? onTap,
  GestureTapDownCallback onTapDown,
  VoidCallback? onLongPress,
});

/// Shared semantics and gestures of a volume row or tile: one combined
/// label with the button role, the menu entries as custom actions, the
/// selected state in selection mode. A tap opens the volume (toggles it in
/// selection mode); a long press opens the volume menu.
class _VolumeTarget extends StatelessWidget {
  const _VolumeTarget({
    required this.volume,
    required this.label,
    required this.selecting,
    required this.focused,
    required this.controller,
    required this.actions,
    required this.menu,
    required this.builder,
  });
  final SeriesVolume volume;
  final String label;
  final bool selecting, focused;
  final VolumeBrowserController controller;
  final VolumeActions actions;
  final List<CoverMenuAction> menu;
  final Widget Function(
    BuildContext context,
    bool selected,
    _VolumeGestures gestures,
  )
  builder;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    Offset? pressed;
    return ValueListenableBuilder<Set<String>>(
      valueListenable: controller.selection,
      builder: (context, selection, _) {
        final selected = selection.contains(volume.id);
        void toggle() => controller.toggle(volume.id);
        return Semantics(
          container: true,
          button: true,
          selected: selecting
              ? selected
              : focused
              ? true
              : null,
          enabled: volume.available,
          label: label,
          onTap: selecting && volume.available ? toggle : null,
          customSemanticsActions: selecting
              ? null
              : coverSemanticsActions(strings, menu),
          excludeSemantics: true,
          child: builder(context, selected, (
            onTap: !volume.available
                ? null
                : selecting
                ? toggle
                : () => actions.open(volume),
            onTapDown: (details) => pressed = details.globalPosition,
            onLongPress: !volume.available
                ? null
                : selecting
                ? toggle
                : () => showCoverMenu(context, menu, pressed),
          )),
        );
      },
    );
  }
}

/// Shared per-volume inputs: own progress and completed-download state are
/// selected individually, so other volumes' changes never rebuild it.
mixin _VolumeState on ConsumerWidget {
  String get seriesId;
  SeriesVolume get volume;

  VolumeProgress watchProgress(WidgetRef ref) => ref.watch(
    seriesProgressProvider(seriesId).select(
      (value) =>
          value.asData?.value.of(volume.id) ??
          VolumeProgress(
            status: volume.serverStatus,
            pageIndex: volume.serverPage,
          ),
    ),
  );

  bool watchDownloaded(WidgetRef ref) => ref.watch(
    downloadedIdentitiesProvider.select(
      (value) => value.asData?.value.contains('book:${volume.id}') ?? false,
    ),
  );

  Color? titleColor(ThemeData theme, VolumeProgress progress, bool current) =>
      current
      ? theme.colorScheme.primary
      : progress.read
      ? theme.colorScheme.onSurfaceVariant
      : null;
}

/// One list row: thumbnail, volume title, status line, a thin progress bar
/// while reading and the trailing download action. Tap opens (or toggles in
/// selection mode); long press opens the volume menu.
class VolumeRow extends ConsumerWidget with _VolumeState {
  static const coverWidth = 48.0;

  const VolumeRow({
    super.key,
    required this.seriesId,
    required this.volume,
    required this.index,
    required this.current,
    this.focused = false,
    required this.selecting,
    required this.controller,
    required this.actions,
    this.onRemoveDownload,
    this.showCompletedDownload = false,
  });
  @override
  final String seriesId;
  @override
  final SeriesVolume volume;
  final int index;
  final bool current, selecting, focused;
  final VolumeBrowserController controller;
  final VolumeActions actions;
  final bool showCompletedDownload;

  /// Replaces the coordinator's removal (Downloads tests and owners).
  final Future<void> Function(String jobId)? onRemoveDownload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = watchProgress(ref);
    final downloaded = watchDownloaded(ref);
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final title = volumeName(strings, volume);
    final status = volumeStatusLine(
      strings,
      volume,
      progress,
      downloaded: downloaded,
    );
    final ready = showCompletedDownload ? strings.text('Ready offline') : null;
    final menu = volume.available
        ? _menuActions(context, ref, seriesId, volume, progress, index, actions)
        : const <CoverMenuAction>[];
    return InkBottomDivider(
      backgroundColor: focused
          ? theme.colorScheme.primary.withValues(alpha: .08)
          : null,
      child: Row(
        children: [
          Expanded(
            child: _VolumeTarget(
              volume: volume,
              label: ready == null
                  ? '$title, $status'
                  : '$title, $status, $ready',
              selecting: selecting,
              focused: focused,
              controller: controller,
              actions: actions,
              menu: menu,
              builder: (context, selected, gestures) => InkWell(
                onTap: gestures.onTap,
                onTapDown: gestures.onTapDown,
                onLongPress: gestures.onLongPress,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: InkSpace.sm),
                  child: Row(
                    children: [
                      BookCover(
                        item: volume.item,
                        width: coverWidth,
                        muted: progress.read,
                        readingStatus: progress.status,
                        downloaded: downloaded,
                      ),
                      const SizedBox(width: InkSpace.md),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: volumeTitleStyle(theme)?.copyWith(
                                color: titleColor(
                                  theme,
                                  progress,
                                  current || focused,
                                ),
                              ),
                            ),
                            Text(
                              status,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.meta?.copyWith(
                                color: progress.conflict
                                    ? InkoraColors.of(context).danger
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            if (ready != null)
                              DownloadProgressBar(value: 1, label: ready)
                            else if (progress.reading &&
                                progress.ratio != null) ...[
                              const SizedBox(height: InkSpace.xs),
                              LinearProgressIndicator(
                                key: ValueKey('volume-progress-${volume.id}'),
                                value: progress.ratio,
                                minHeight: 3,
                                borderRadius: InkRadius.small,
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (selecting) ...[
                        const SizedBox(width: InkSpace.xs),
                        Checkbox(
                          key: ValueKey('volume-check-${volume.id}'),
                          value: selected,
                          onChanged: volume.available
                              ? (_) => controller.toggle(volume.id)
                              : null,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (!selecting)
            IconButton(
              key: ValueKey('volume-mark-read-${volume.id}'),
              tooltip: context.tr(progress.read ? 'Mark unread' : 'Mark read'),
              isSelected: progress.read,
              icon: Icon(
                progress.read ? InkIcons.arrowCounterClockwise : InkIcons.check,
              ),
              onPressed: !volume.available
                  ? null
                  : progress.read
                  ? () => actions.mark(volume, read: false)
                  : () => _markVolumeRead(
                      context,
                      ref,
                      seriesId,
                      volume,
                      actions,
                    ),
            ),
          if (!selecting)
            DownloadBookAction(
              bookId: volume.id,
              title: volume.title,
              enabled: volume.canDownload,
              onRemoveDownload: onRemoveDownload,
            ),
        ],
      ),
    );
  }
}

/// Grid tile: cover with reading/offline badges, progress and a selection
/// checkbox in selection mode.
class VolumeTile extends ConsumerWidget with _VolumeState {
  const VolumeTile({
    super.key,
    required this.seriesId,
    required this.volume,
    required this.index,
    required this.current,
    this.focused = false,
    required this.selecting,
    required this.controller,
    required this.actions,
  });
  @override
  final String seriesId;
  @override
  final SeriesVolume volume;
  final int index;
  final bool current, selecting, focused;
  final VolumeBrowserController controller;
  final VolumeActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = watchProgress(ref);
    final downloaded = watchDownloaded(ref);
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final label = volumeName(strings, volume);
    final status = volumeStatusLine(
      strings,
      volume,
      progress,
      downloaded: downloaded,
    );
    final menu = volume.available
        ? _menuActions(context, ref, seriesId, volume, progress, index, actions)
        : const <CoverMenuAction>[];
    return _VolumeTarget(
      volume: volume,
      label: '$label, $status',
      selecting: selecting,
      focused: focused,
      controller: controller,
      actions: actions,
      menu: menu,
      builder: (context, selected, gestures) => CoverTapTarget(
        borderRadius: InkRadius.small,
        onTap: gestures.onTap,
        onTapDown: gestures.onTapDown,
        onLongPress: gestures.onLongPress,
        foreground: [
          if (selecting)
            PositionedDirectional(
              end: InkSpace.xs,
              bottom: InkSpace.md,
              child: Material(
                color: theme.colorScheme.surface,
                borderRadius: InkRadius.small,
                child: Checkbox(
                  key: ValueKey('volume-mark-${volume.id}'),
                  value: selected,
                  onChanged: volume.available
                      ? (_) => controller.toggle(volume.id)
                      : null,
                ),
              ),
            ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                BookCover(
                  item: volume.item,
                  muted: progress.read,
                  readingStatus: progress.status,
                  downloaded: downloaded,
                ),
                if (progress.reading && progress.ratio != null)
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: InkRadius.small,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: CoverReadingProgress(
                          key: ValueKey('volume-grid-progress-${volume.id}'),
                          value: progress.ratio!,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: InkSpace.xs),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: volumeTitleStyle(theme)?.copyWith(
                color: titleColor(theme, progress, current || focused),
              ),
            ),
            Text(
              volumeReadingState(strings, progress),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.meta?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
