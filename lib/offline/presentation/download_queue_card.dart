import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/icons/inkora_icons.dart';
import '../../app/l10n/app_strings.dart';
import '../../app/theme/inkora_motion.dart';
import '../../app/theme/inkora_theme.dart';
import '../../app/widgets/ink_divider.dart';
import '../../app/widgets/inkora_widgets.dart';
import '../../features/library/domain/catalogue.dart';
import '../../features/library/presentation/book_cover.dart';
import '../../features/library/presentation/volume_browser.dart'
    show volumeTitleStyle;
import '../application/offline_coordinator.dart';
import '../data/download_store.dart';
import 'download_log_dialog.dart';
import 'download_status.dart';

typedef TransferBook = ({String id, String bookId, String title});

/// Select only membership and titles for list filtering and sorting. A job's
/// changing progress, attempts and status belong to its row.
@immutable
final class QueueSummary {
  const QueueSummary(this.books);
  final List<TransferBook> books;

  static QueueSummary of(List<DownloadJob> jobs) => QueueSummary([
    for (final job in jobs)
      if (job.state != DownloadState.complete &&
          job.state != DownloadState.cancelled)
        (id: job.id, bookId: job.bookId, title: job.title),
  ]);

  @override
  bool operator ==(Object other) =>
      other is QueueSummary && listEquals(other.books, books);
  @override
  int get hashCode => Object.hashAll(books);
}

/// One job with a progress bar, status and transfer controls.
/// It selects only its own job, so another job's page writes never rebuild
/// it; live byte progress comes from the throttled telemetry stream.
class DownloadTransferRow extends ConsumerStatefulWidget {
  const DownloadTransferRow({required this.id, super.key});
  final String id;

  @override
  ConsumerState<DownloadTransferRow> createState() =>
      DownloadTransferRowState();
}

class DownloadTransferRowState extends ConsumerState<DownloadTransferRow> {
  bool _busy = false;
  Future<void> _run(Future<void> Function(OfflineCoordinator) action) async {
    setState(() => _busy = true);
    try {
      final service = await ref.read(offlineCoordinatorProvider.future);
      if (service != null && service.current) await action(service);
    } catch (_) {
      if (mounted) {
        notifyInk(
          context,
          'Unable to update downloads. Check free space and the selected quota.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final job = ref.watch(
      downloadsProvider.select(
        (state) =>
            state.asData?.value.where((job) => job.id == widget.id).firstOrNull,
      ),
    );
    if (job == null) return const SizedBox.shrink();
    final live = ref.watch(transferProgressProvider(widget.id)).asData?.value;
    final ratio = transferRatio(job, live);
    final strings = AppStrings.of(context);
    final danger = InkoraColors.of(context).danger;
    final failed = job.state == DownloadState.failed;
    final stopped = failed || job.state == DownloadState.paused;
    final status = downloadStatusLabel(strings, job.state, ratio: ratio);
    final toggle = IconButton(
      key: ValueKey('transfer-toggle-${job.id}'),
      tooltip: context.tr(
        failed
            ? 'Retry download'
            : stopped
            ? 'Resume download'
            : 'Pause',
      ),
      onPressed: _busy
          ? null
          : () => _run(
              (s) => stopped ? s.downloads.resume(job.id) : s.pause(job.id),
            ),
      icon: Icon(
        failed
            ? InkIcons.arrowClockwise
            : stopped
            ? InkIcons.play
            : InkIcons.pause,
      ),
    );
    final cancel = IconButton(
      key: ValueKey('transfer-cancel-${job.id}'),
      tooltip: context.tr('Cancel'),
      onPressed: _busy ? null : () => _run((s) => s.cancel(job.id)),
      icon: const Icon(InkIcons.x),
    );
    return DownloadListRow(
      item: CatalogueItem(
        kind: CatalogueKind.book,
        id: job.bookId,
        title: job.title,
      ),
      status: status,
      ratio: ratio,
      color: failed ? danger : null,
      actions: [
        toggle,
        cancel,
        if (failed)
          IconButton(
            key: ValueKey('transfer-logs-${job.id}'),
            tooltip: context.tr('Download logs'),
            onPressed: () => _showLogs(context, job),
            icon: const Icon(InkIcons.list),
          ),
      ],
    );
  }

  void _showLogs(BuildContext context, DownloadJob job) {
    showDialog<void>(
      context: context,
      animationStyle: InkoraMotion.fastStyle(context),
      builder: (context) => DownloadLogDialog(job: job),
    );
  }
}

/// Same visual layout for an unfinished transfer and a verified offline book.
class DownloadListRow extends StatelessWidget {
  const DownloadListRow({
    super.key,
    required this.item,
    required this.status,
    required this.ratio,
    required this.actions,
    this.color,
    this.onOpen,
    this.onRemove,
  });

  final CatalogueItem item;
  final String status;
  final double ratio;
  final List<Widget> actions;
  final Color? color;
  final VoidCallback? onOpen, onRemove;

  Future<void> _showActions(BuildContext context) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final row = context.findRenderObject()! as RenderBox;
    final anchor = row.localToGlobal(
      row.size.center(Offset.zero),
      ancestor: overlay,
    );
    final action = await showMenu<VoidCallback>(
      context: context,
      popUpAnimationStyle: InkoraMotion.fastStyle(context),
      position: RelativeRect.fromRect(
        anchor & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem(value: onOpen, child: const LText('Read offline')),
        PopupMenuItem(value: onRemove, child: const LText('Remove download')),
      ],
    );
    if (context.mounted) action?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: InkSpace.sm),
      child: Row(
        children: [
          BookCover(
            item: item,
            width: downloadRowCoverWidth,
            showStatus: onOpen != null,
            downloaded: onOpen == null ? null : true,
          ),
          const SizedBox(width: InkSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: volumeTitleStyle(theme),
                ),
                Text(
                  status,
                  style: theme.textTheme.meta?.copyWith(
                    color: color ?? theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                DownloadProgressBar(value: ratio, label: status, color: color),
              ],
            ),
          ),
        ],
      ),
    );
    return InkBottomDivider(
      child: Row(
        children: [
          Expanded(
            child: onOpen == null
                ? content
                : Semantics(
                    container: true,
                    button: true,
                    label: '${item.title}, $status',
                    excludeSemantics: true,
                    onTap: onOpen,
                    customSemanticsActions: {
                      CustomSemanticsAction(
                        label: context.tr('Remove download'),
                      ): ?onRemove,
                    },
                    child: InkWell(
                      onTap: onOpen,
                      onLongPress: onRemove == null
                          ? null
                          : () => _showActions(context),
                      child: content,
                    ),
                  ),
          ),
          ...actions,
        ],
      ),
    );
  }
}
