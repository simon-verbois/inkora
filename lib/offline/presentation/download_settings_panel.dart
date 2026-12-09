import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/icons/inkora_icons.dart';
import '../../app/l10n/app_strings.dart';
import '../../app/theme/inkora_theme.dart';
import '../../app/widgets/ink_dropdown.dart';
import '../../app/widgets/ink_settings_section.dart';
import '../../app/widgets/ink_slider.dart';
import '../../app/widgets/inkora_widgets.dart';
import '../../features/connection/application/session_controller.dart';
import '../../reader/application/mobile_data_mode_providers.dart';
import '../../reader/domain/mobile_data_mode.dart';
import '../application/cache_storage.dart';
import '../application/offline_coordinator.dart';
import '../data/download_rules_store.dart';
import '../domain/download_quota_stops.dart';
import 'storage_size_label.dart';

/// Settings → Downloads: storage quota and network limits, the default
/// automatic rules, reading data on mobile networks and the evictable caches.
class DownloadSettingsPanel extends ConsumerStatefulWidget {
  const DownloadSettingsPanel({super.key});
  @override
  ConsumerState<DownloadSettingsPanel> createState() =>
      _DownloadSettingsPanelState();
}

class _DownloadSettingsPanelState extends ConsumerState<DownloadSettingsPanel> {
  bool _busy = false;

  /// A cache clear is running; further taps are ignored.
  bool _clearing = false;

  Future<void> _run(Future<void> Function(OfflineCoordinator) action) async {
    setState(() => _busy = true);
    try {
      final coordinator = await ref.read(offlineCoordinatorProvider.future);
      if (coordinator != null) await action(coordinator);
      // The Downloads storage card shows the quota too.
      ref.invalidate(downloadStorageProvider);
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

  /// Persists a device-wide choice; a failure keeps the previous value shown.
  Future<void> _save(Future<void> Function() write) async {
    try {
      await write();
    } catch (_) {
      if (mounted) notifyInk(context, 'Unable to update downloads.');
    }
  }

  Future<void> _saveRules(DownloadRules Function(DownloadRules) change) =>
      _save(() async {
        final store = await ref.read(downloadRulesStoreProvider);
        await store.save(change(await store.load()));
      });

  Future<void> _clearCaches(int bytes) async {
    if (_clearing) return;
    final confirmed = await confirmInk(
      context,
      title: 'Clear caches?',
      message: 'This frees {0} of cached pages, covers and site icons. Your downloads, reading progress and settings are not affected. Pages and covers load again from the server when needed.',
      messageArguments: [storageSizeLabel(context, bytes)],
      confirmLabel: 'Clear caches',
    );
    if (!confirmed || !mounted) return;
    // Not `_busy`: clearing caches has nothing to do with the quota controls.
    _clearing = true;
    try {
      final freed = await clearAppCaches(ProviderScope.containerOf(context));
      if (mounted) {
        notifyInk(
          context,
          'Caches cleared. {0} freed.',
          arguments: [storageSizeLabel(context, freed)],
        );
      }
    } catch (_) {
      if (mounted) notifyInk(context, 'Unable to clear caches.');
    } finally {
      _clearing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final coordinator = ref.watch(offlineCoordinatorProvider);
    final restoring = ref.watch(
      sessionProvider.select((state) => state.phase == SessionPhase.restoring),
    );
    return InkContent(
      child: coordinator.when(
        // The settings convention: a thin bar at the top, not a centred spinner.
        loading: () => const Align(
          alignment: Alignment.topCenter,
          child: LinearProgressIndicator(),
        ),
        error: (_, _) => InkEmptyState(
          icon: InkIcons.warningCircle,
          title: "Offline storage unavailable",
          message: "Unable to open offline storage.",
          label: "Retry",
          action: () => ref.invalidate(offlineCoordinatorProvider),
        ),
        data: (service) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (service == null)
              restoring
                  ? const Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        LinearProgressIndicator(),
                        InkEmptyState(
                          icon: InkIcons.hardDrives,
                          title: "Preparing your offline shelf",
                          message: "Offline storage becomes available with your active account.",
                        ),
                      ],
                    )
                  : InkEmptyState(
                      icon: InkIcons.hardDrives,
                      title: "No active server",
                      message: "Offline storage becomes available with your active account.",
                      label: "Servers and account",
                      action: () => context.go('/settings/servers'),
                    )
            else
              ..._storage(context, service),
            _CachesSection(first: service == null, onClear: _clearCaches),
          ],
        ),
      ),
    );
  }

  List<Widget> _storage(BuildContext context, OfflineCoordinator service) {
    // Shared memoized summary: recomputed on job state changes only.
    final storage = ref.watch(downloadStorageProvider).asData?.value;
    final occupied = storage == null
        ? 0
        : storage.downloaded + storage.reserved;
    final otherAccounts = (storage?.otherAccounts ?? 0) ~/ (1024 * 1024);
    final stops = downloadQuotaStops(service.store.quota);
    final rules = ref.watch(downloadRulesProvider).asData?.value;
    final mobileData =
        ref.watch(mobileDataModeProvider).asData?.value ??
        MobileDataMode.limited;
    return [
      InkSettingsSection(
        first: true,
        title: "Storage and network",
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LText(
              "{0} MiB downloaded or reserved",
              arguments: [occupied ~/ (1024 * 1024)],
            ),
            // The quota is device-wide: name what other saved or
            // removed servers occupy instead of hiding it.
            if (otherAccounts > 0)
              LText(
                'Including {0} MiB from other servers',
                key: const Key('download-other-accounts'),
                arguments: [otherAccounts],
              ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: (occupied / service.store.quota).clamp(0, 1),
            ),
            const SizedBox(height: 8),
            const LText(
              'Space includes downloads and temporary transfer reservations. Cover and page caches are separate.',
            ),
            const SizedBox(height: 12),
            // Preset sizes (plus a saved custom one) instead of a 256 MiB
            // grid; the slider moves over positions in that list.
            InkSlider(
              sliderKey: const Key('download-quota'),
              label: context.tr('Download storage quota'),
              value: stops
                  .indexOf(service.store.quota)
                  .clamp(0, stops.length - 1)
                  .toDouble(),
              min: 0,
              max: (stops.length - 1).toDouble(),
              divisions: stops.length - 1,
              enabled: !_busy,
              formatValue: (position) =>
                  storageSizeLabel(context, stops[position.round()]),
              onCommitted: (position) => _run(
                (s) => s.configure(
                  quota: stops[position.round()],
                  wifiOnly: s.store.wifiOnly,
                ),
              ),
            ),
            SwitchListTile(
              key: const Key('download-wifi-only'),
              contentPadding: EdgeInsets.zero,
              title: const LText('Download on Wi-Fi only'),
              value: service.store.wifiOnly,
              onChanged: _busy
                  ? null
                  : (value) => _run(
                      (s) => s.configure(quota: s.store.quota, wifiOnly: value),
                    ),
            ),
            const LText(
              'Background downloads follow your device’s scheduling and battery policies.',
            ),
            const SizedBox(height: InkSpace.lg),
            InkDropdown<MobileDataMode>(
              key: const Key('reading-mobile-data'),
              value: mobileData,
              decoration: InputDecoration(
                labelText: context.tr('Reading data on mobile networks'),
              ),
              items: const [
                InkDropdownOption(
                  value: MobileDataMode.limited,
                  child: LText('Limited'),
                ),
                InkDropdownOption(
                  value: MobileDataMode.normal,
                  child: LText('Normal'),
                ),
              ],
              onChanged: (mode) => _save(
                () async =>
                    (await ref.read(mobileDataModeStoreProvider)).save(mode),
              ),
            ),
            const SizedBox(height: InkSpace.sm),
            const LText(
              'Limited prepares only the next page while a connection is metered. Normal prepares pages as on Wi-Fi. The page you are reading always loads at once, and Android Data Saver still pauses preparation.',
            ),
          ],
        ),
      ),
      InkSettingsSection(
        title: 'Automatic rules',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const LText(
              'Defaults for every series without its own rule. A series can change them from its download menu.',
            ),
            const SizedBox(height: InkSpace.lg),
            InkDropdown<int>(
              key: const Key('download-default-ahead'),
              value: rules?.keepAhead ?? 0,
              decoration: InputDecoration(
                labelText: context.tr('Automatic downloads'),
              ),
              items: [
                for (final count in DownloadRules.keepAheadChoices)
                  InkDropdownOption(
                    value: count,
                    child: count == 0
                        ? const LText('Off')
                        : LText(
                            'Keep the next {0} volumes offline',
                            arguments: [count],
                          ),
                  ),
              ],
              onChanged: rules == null
                  ? null
                  : (count) => _saveRules(
                      (current) => current.copyWith(keepAhead: count),
                    ),
            ),
            const SizedBox(height: InkSpace.lg),
            InkDropdown<int>(
              key: const Key('download-default-removal'),
              value: rules == null || !rules.removeFinished
                  ? 0
                  : rules.removeAfter.inHours,
              decoration: InputDecoration(
                labelText: context.tr('Remove finished volumes'),
              ),
              items: const [
                InkDropdownOption(value: 0, child: LText('Off')),
                InkDropdownOption(value: 1, child: LText('After 1 hour')),
                InkDropdownOption(value: 24, child: LText('After 24 hours')),
                InkDropdownOption(value: 168, child: LText('After 7 days')),
              ],
              onChanged: rules == null
                  ? null
                  : (hours) => _saveRules(
                      (current) => hours == 0
                          ? current.copyWith(
                              removeFinished: false,
                              removeAfter: DownloadRules.defaultRemovalDelay,
                            )
                          : current.copyWith(
                              removeFinished: true,
                              removeAfter: Duration(hours: hours),
                            ),
                    ),
            ),
            const SizedBox(height: InkSpace.sm),
            const LText(
              'Automatic downloads continue the series you have started, while the app is open, within the Wi-Fi and storage limits above. Finished volumes are removed on the next app launch or resume. Reading progress is kept.',
            ),
          ],
        ),
      ),
    ];
  }
}

/// Sizes of the evictable caches and the button that empties them.
class _CachesSection extends ConsumerWidget {
  const _CachesSection({required this.first, required this.onClear});
  final bool first;
  final Future<void> Function(int bytes) onClear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usage = ref.watch(cacheUsageProvider);
    final value = usage.asData?.value;
    final total = value == null ? 0 : value.pages + value.covers;
    return InkSettingsSection(
      first: first,
      title: 'Caches',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The rows appear once the sizes are known (a directory walk off the
          // UI isolate); a refresh after clearing keeps the previous rows. No
          // indeterminate animation here: it would never settle behind a
          // slow disk and the walk is short.
          if (value != null) ...[
            LText(
              'Cached pages: {0}',
              key: const Key('cache-pages'),
              arguments: [storageSizeLabel(context, value.pages)],
            ),
            LText(
              'Covers and site icons: {0}',
              key: const Key('cache-covers'),
              arguments: [storageSizeLabel(context, value.covers)],
            ),
          ],
          const SizedBox(height: InkSpace.sm),
          const LText(
            'Caches speed up reading and browsing and refill by themselves. Clearing them never touches downloads or reading progress.',
          ),
          const SizedBox(height: InkSpace.md),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              key: const Key('clear-caches'),
              onPressed: total == 0 ? null : () => onClear(total),
              child: const LText('Clear caches'),
            ),
          ),
        ],
      ),
    );
  }
}
