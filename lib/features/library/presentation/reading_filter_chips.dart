import 'package:flutter/material.dart';

import '../../../app/widgets/ink_filter_bar.dart';
import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../domain/catalogue_filters.dart';
import 'progress_format.dart';

IconData _readingIcon(ReadingStatus status) => switch (status) {
  ReadingStatus.any => InkIcons.books,
  ReadingStatus.unread => InkIcons.bookOpen,
  ReadingStatus.inProgress => InkIcons.circleHalf,
  ReadingStatus.completed => InkIcons.checkCircle,
};

/// Fitted alternative to the inline reading chips in narrow toolbars.
class ReadingStatusMenu extends StatelessWidget {
  const ReadingStatusMenu({
    super.key,
    required this.filters,
    required this.onChanged,
  });

  final MetadataFilters filters;
  final ValueChanged<MetadataFilters> onChanged;

  @override
  Widget build(BuildContext context) {
    final current = filters.readingStatus;
    final label = context.tr(readingStatusLabel(current));
    return InkToolsMenu(
      buttonBuilder: (context, controller) => Tooltip(
        message: label,
        child: FilledButton.tonal(
          key: const Key('reading-filter-menu'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(48, InkoraLayout.controlHeight),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          onPressed: () =>
              controller.isOpen ? controller.close() : controller.open(),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_readingIcon(current), size: 22),
              const SizedBox(width: InkSpace.sm),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: InkSpace.sm),
              const Icon(InkIcons.caretDown, size: 16),
            ],
          ),
        ),
      ),
      children: [
        for (final status in ReadingStatus.values)
          Semantics(
            selected: status == current,
            child: MenuItemButton(
              key: ValueKey('reading-menu-${status.name}'),
              leadingIcon: Icon(_readingIcon(status)),
              trailingIcon: status == current
                  ? const Icon(InkIcons.check)
                  : null,
              onPressed: () => onChanged(_withReadingStatus(filters, status)),
              child: LText(readingStatusLabel(status)),
            ),
          ),
      ],
    );
  }
}

MetadataFilters _withReadingStatus(
  MetadataFilters filters,
  ReadingStatus status,
) => MetadataFilters.from(
  filters.values,
  readingStatus: status,
  downloadedOnly: filters.downloadedOnly,
);

/// Reading-status chips (All, Unread, In progress, Completed), then a
/// separator and the independent Downloaded toggle, for [InkFilterBar].
/// Offline views ([offline]) omit the redundant Downloaded toggle. Changes
/// keep the advanced metadata selections.
List<Widget> readingFilterChips({
  required MetadataFilters filters,
  required ValueChanged<MetadataFilters> onChanged,
  bool offline = false,
  bool separated = true,
  bool showLabels = false,
}) => [
  for (final status in ReadingStatus.values)
    InkFilterChip(
      key: ValueKey('reading-filter-${status.name}'),
      label: readingStatusLabel(status),
      showLabel: showLabels,
      icon: _readingIcon(status),
      selected: filters.readingStatus == status,
      onSelected: () => onChanged(_withReadingStatus(filters, status)),
    ),
  if (!offline) ...[
    if (separated) const InkChipDivider(),
    InkFilterChip(
      key: const ValueKey('reading-filter-downloaded'),
      label: 'Downloaded',
      showLabel: showLabels,
      icon: InkIcons.downloadSimple,
      toggle: true,
      selected: filters.downloadedOnly,
      onSelected: () => onChanged(
        MetadataFilters.from(
          filters.values,
          readingStatus: filters.readingStatus,
          downloadedOnly: !filters.downloadedOnly,
        ),
      ),
    ),
  ],
];
