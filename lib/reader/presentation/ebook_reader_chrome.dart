import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/icons/inkora_icons.dart';
import '../../app/l10n/app_strings.dart';
import '../../features/library/presentation/progress_format.dart';
import '../domain/ebook_locator.dart';
import '../domain/reader_manifest.dart';
import 'reader_chrome.dart';
import 'reader_details.dart';

/// EPUB: "Chapter · 42 %" (or the percent alone); PDF: none, the page position
/// is in the bottom panel.
String? ebookPositionSubtitle(
  AppStrings strings,
  ReaderManifest manifest, {
  required bool epub,
  required int index,
  String? chapter,
}) {
  if (!epub) return null;
  final positions = manifest.positions;
  if (positions.isEmpty) return strings.text('Reading progress');
  final percent = percentLabel(
    strings,
    EbookLocator(positions[index.clamp(0, positions.length - 1)]).total,
  );
  return chapter == null || chapter.isEmpty
      ? percent
      : strings.text('{0} · {1}', [chapter, percent]);
}

/// Ebook top bar; [position] is null until the publication surface exists.
class EbookTopBar extends StatelessWidget {
  const EbookTopBar({
    required this.manifest,
    required this.position,
    required this.subtitle,
    this.onSeries,
    super.key,
  });
  final ReaderManifest manifest;
  final ValueListenable<(int, double)>? position;
  final String? Function(AppStrings strings, int index) subtitle;
  final VoidCallback? onSeries;

  @override
  Widget build(BuildContext context) => ReaderTopBar(
    title: manifest.title,
    onBack: () => context.pop(),
    subtitle: position == null
        ? null
        : ValueListenableBuilder<(int, double)>(
            valueListenable: position!,
            builder: (context, value, _) {
              final label = subtitle(AppStrings.of(context), value.$1);
              return label == null
                  ? const SizedBox.shrink()
                  : Text(label, key: const Key('reader-subtitle'));
            },
          ),
    actions: [
      ReaderSeriesButton(manifest: manifest, onPressed: onSeries),
      ReaderDetailsButton(manifest: manifest),
    ],
  );
}

/// Ebook progress line, seek bar and action row.
class EbookControlsPanel extends StatelessWidget {
  const EbookControlsPanel({
    required this.manifest,
    required this.epub,
    required this.position,
    required this.chapter,
    required this.onTurn,
    required this.onSeek,
    required this.onContents,
    required this.onBookmarks,
    required this.onSettings,
    required this.onSearch,
    required this.onProgress,
    super.key,
  });
  final ReaderManifest manifest;
  final bool epub;
  final ValueListenable<(int, double)> position;

  /// Current chapter title, read when the position changes.
  final String? Function() chapter;
  final ValueChanged<int> onTurn;
  final ValueChanged<int> onSeek;
  final VoidCallback onContents, onBookmarks, onSettings, onSearch, onProgress;

  @override
  Widget build(BuildContext context) => ReaderPanel(
    child: ValueListenableBuilder<(int, double)>(
      valueListenable: position,
      builder: (context, position, _) {
        final count = epub ? manifest.positions.length : manifest.pages.length;
        final strings = AppStrings.of(context);
        String progressLabel(int index) => epub
            ? percentLabel(
                strings,
                EbookLocator(manifest.positions[index]).total,
              )
            : pagePositionLabel(strings, index, count);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ReaderProgressLine(
              position: count == 0
                  ? context.tr('Reading progress')
                  : epub
                  ? progressLabel(position.$1)
                  : pageShortLabel(strings, position.$1, count),
              detail: epub
                  ? chapter() ?? ''
                  : readerRemainingLabel(
                      strings,
                      last: position.$1,
                      count: count,
                    ),
            ),
            ReaderSeekBar(
              position: position.$1,
              count: count,
              previewLabel: count == 0 ? null : progressLabel,
              onPrevious: position.$1 > 0 || position.$2 > 0
                  ? () => onTurn(-1)
                  : null,
              onNext: epub || position.$1 < count - 1 ? () => onTurn(1) : null,
              onSeek: onSeek,
            ),
            ReaderActionRow(
              children: [
                ReaderQuickAction(
                  label: 'Contents',
                  icon: InkIcons.list,
                  onPressed: onContents,
                ),
                ReaderQuickAction(
                  label: 'Bookmarks',
                  icon: InkIcons.bookmarks,
                  onPressed: onBookmarks,
                ),
                ReaderQuickAction(
                  label: 'Settings',
                  icon: InkIcons.slidersHorizontal,
                  onPressed: onSettings,
                ),
                ReaderMoreAction(
                  entries: [
                    ReaderMenuEntry(
                      label: 'Search in book',
                      icon: InkIcons.magnifyingGlass,
                      onSelected: onSearch,
                    ),
                    ReaderMenuEntry(
                      label: 'Reading progress',
                      icon: InkIcons.clockCounterClockwise,
                      onSelected: onProgress,
                    ),
                  ],
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}
