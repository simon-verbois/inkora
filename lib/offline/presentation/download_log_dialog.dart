import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_strings.dart';
import '../../app/theme/inkora_theme.dart';
import '../../app/widgets/inkora_widgets.dart';
import '../../core/diagnostics/diagnostic_entry.dart';
import '../../core/diagnostics/diagnostic_redactor.dart';
import '../../core/diagnostics/diagnostic_report.dart';
import '../../features/diagnostics/diagnostic_sharing.dart';
import '../data/download_store.dart';

const _shownEvents = 40;

/// The saved error of a failed download plus the technical events recorded
/// for that book, with copy and export of the complete per-book report.
class DownloadLogDialog extends ConsumerStatefulWidget {
  const DownloadLogDialog({super.key, required this.job});
  final DownloadJob job;

  @override
  ConsumerState<DownloadLogDialog> createState() => _DownloadLogDialogState();
}

class _DownloadLogDialogState extends ConsumerState<DownloadLogDialog> {
  late final Future<List<DiagnosticEntry>> _entries = ref
      .read(diagnosticLogProvider)
      .entries(book: widget.job.bookId, limit: _shownEvents);
  bool _busy = false;

  Future<void> _share({required bool save}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final sharing = ref.read(diagnosticSharingProvider);
    var message = 'Unable to export the log. Try again.';
    try {
      final text = await sharing.report(context, book: widget.job.bookId);
      if (save) {
        message = await sharing.save(text, book: widget.job.bookId)
            ? 'Diagnostic log exported.'
            : '';
      } else {
        await sharing.copy(text);
        message = 'Diagnostic log copied.';
      }
    } catch (_) {
      // The default message applies.
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (message.isNotEmpty) notifyInk(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    final theme = Theme.of(context);
    return InkDialog(
      title: 'Download logs',
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(job.title, style: theme.textTheme.titleSmall),
          const SizedBox(height: InkSpace.sm),
          LText(job.error ?? 'Details unavailable'),
          const SizedBox(height: InkSpace.md),
          LText('Technical details', style: theme.textTheme.labelLarge),
          const SizedBox(height: InkSpace.xs),
          FutureBuilder<List<DiagnosticEntry>>(
            future: _entries,
            builder: (context, snapshot) {
              final entries = snapshot.data;
              if (entries == null) {
                return snapshot.hasError
                    ? const LText('No technical details recorded yet.')
                    : const LinearProgressIndicator();
              }
              if (entries.isEmpty) {
                return const LText('No technical details recorded yet.');
              }
              final text = DiagnosticRedactor.shared.redact(
                entries.map(DiagnosticReport.formatEntry).join('\n'),
              );
              return Container(
                key: const Key('download-log-details'),
                constraints: const BoxConstraints(maxHeight: 240),
                child: SingleChildScrollView(
                  child: SelectableText(
                    text,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const Key('download-log-copy'),
          onPressed: _busy ? null : () => _share(save: false),
          child: const LText('Copy'),
        ),
        TextButton(
          key: const Key('download-log-export'),
          onPressed: _busy ? null : () => _share(save: true),
          child: const LText('Export to file'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const LText('Close'),
        ),
      ],
    );
  }
}
