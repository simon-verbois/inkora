import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/icons/inkora_icons.dart';
import '../../app/l10n/app_strings.dart';
import '../../app/widgets/inkora_widgets.dart';
import '../../offline/presentation/download_status.dart';
import 'diagnostic_sharing.dart';

/// Settings → Diagnostics: switch the private log on or off, export or copy
/// it, and clear it. Everything stays on the device until the user shares the
/// file; sensitive values are removed before anything is stored.
class DiagnosticsPanel extends ConsumerStatefulWidget {
  const DiagnosticsPanel({super.key});
  @override
  ConsumerState<DiagnosticsPanel> createState() => _DiagnosticsPanelState();
}

class _DiagnosticsPanelState extends ConsumerState<DiagnosticsPanel> {
  bool _busy = false, _includeTitles = false;
  String? _message;
  ({int entries, int bytes, int? since})? _stats;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final stats = await ref.read(diagnosticLogProvider).stats();
    if (mounted) setState(() => _stats = stats);
  }

  Future<void> _run(Future<String?> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    String? message;
    try {
      message = await action();
    } catch (_) {
      message = 'Unable to export the log. Try again.';
    }
    await _refresh();
    if (mounted) {
      setState(() {
        _busy = false;
        _message = message;
      });
    }
  }

  Future<String> _report() => ref
      .read(diagnosticSharingProvider)
      .report(context, includeTitles: _includeTitles);

  Future<void> _clear() async {
    final confirmed = await confirmInk(
      context,
      title: 'Clear the diagnostic log?',
      message: 'All recorded events on this device will be deleted.',
      confirmLabel: 'Clear',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await _run(() async {
      await ref.read(diagnosticLogProvider).clear();
      return 'Diagnostic log cleared.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final log = ref.watch(diagnosticLogProvider);
    final stats = _stats;
    final strings = AppStrings.of(context);
    return InkPanel(
      framed: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const LText(
            'A private log of connection, download and error events, kept on this device. Credentials and server addresses are removed before saving, and nothing is sent unless you share it.',
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            key: const Key('diagnostics-record'),
            contentPadding: EdgeInsets.zero,
            title: const LText('Record diagnostic log'),
            subtitle: const LText(
              'Keep recent events on this device for troubleshooting.',
            ),
            value: log.enabled,
            onChanged: _busy
                ? null
                : (value) => _run(() async {
                    await log.setEnabled(value);
                    return null;
                  }),
          ),
          if (stats != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: stats.entries == 0
                  ? const LText('No events recorded yet.')
                  : LText(
                      'Events: {0} · Size: {1}',
                      arguments: [
                        stats.entries,
                        formatBytes(strings, stats.bytes),
                      ],
                    ),
            ),
          SwitchListTile(
            key: const Key('diagnostics-titles'),
            contentPadding: EdgeInsets.zero,
            title: const LText('Include book titles'),
            subtitle: const LText(
              'Titles are left out unless you include them.',
            ),
            value: _includeTitles,
            onChanged: _busy ? null : (v) => setState(() => _includeTitles = v),
          ),
          const SizedBox(height: 8),
          Builder(
            builder: (button) => FilledButton.icon(
              key: const Key('diagnostics-share'),
              icon: const Icon(InkIcons.share),
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      final box = button.findRenderObject() as RenderBox?;
                      final origin = box == null || !box.hasSize
                          ? null
                          : box.localToGlobal(Offset.zero) & box.size;
                      await ref
                          .read(diagnosticSharingProvider)
                          .share(await _report(), origin: origin);
                      return null;
                    }),
              label: const LText('Share log'),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('diagnostics-export'),
            icon: const Icon(InkIcons.floppyDisk),
            onPressed: _busy
                ? null
                : () => _run(() async {
                    final sharing = ref.read(diagnosticSharingProvider);
                    final saved = await sharing.save(await _report());
                    return saved ? 'Diagnostic log exported.' : null;
                  }),
            label: const LText('Export log to file'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('diagnostics-copy'),
            icon: const Icon(InkIcons.copy),
            onPressed: _busy
                ? null
                : () => _run(() async {
                    await ref
                        .read(diagnosticSharingProvider)
                        .copy(await _report());
                    return 'Diagnostic log copied.';
                  }),
            label: const LText('Copy log'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('diagnostics-clear'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
              iconColor: Theme.of(context).colorScheme.error,
              side: BorderSide(color: Theme.of(context).colorScheme.error),
            ),
            icon: const Icon(InkIcons.trash),
            onPressed: _busy || (stats?.entries ?? 0) == 0 ? null : _clear,
            label: const LText('Clear log'),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Semantics(liveRegion: true, child: LText(_message!)),
            ),
        ],
      ),
    );
  }
}
