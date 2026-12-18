import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/release_information.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_snap_sheet.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../settings/presentation/changelog_blocks.dart';
import '../application/update_controller.dart';

Future<void> showAboutUpdates(BuildContext context) {
  final updates = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(updateControllerProvider);
  return showInkSheet<void>(
    context: context,
    title: 'Updates',
    action: const CloseButton(),
    heightFactor: updates.hasUpdate ? .6 : .39,
    child: Builder(
      builder: (context) => ListView(
        controller: InkSheetViewport.scrollControllerOf(context),
        padding: const EdgeInsets.all(InkSpace.lg),
        children: const [InkContent(maxWidth: 560, child: _UpdatePanel())],
      ),
    ),
  );
}

class AboutUpdateEntry extends ConsumerWidget {
  const AboutUpdateEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stage = ref.watch(
      updateControllerProvider.select((state) => state.stage),
    );
    final status = switch (stage) {
      UpdateStage.idle || UpdateStage.failed => null,
      UpdateStage.checking => 'Checking for updates…',
      UpdateStage.upToDate => 'Up to date',
      UpdateStage.downloading => 'Downloading…',
      UpdateStage.available ||
      UpdateStage.needsPermission => 'Update available',
    };
    return ListTile(
      leading: const Icon(InkIcons.arrowsClockwise),
      title: const LText('Updates'),
      subtitle: status == null ? null : LText(status),
      trailing: const Icon(InkIcons.caretRight, size: 18),
      onTap: () => showAboutUpdates(context),
    );
  }
}

/// Checks, release notes, installation and the check-at-launch preference.
class _UpdatePanel extends ConsumerWidget {
  const _UpdatePanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final updates = ref.watch(updateControllerProvider);
    final controller = ref.read(updateControllerProvider.notifier);
    final installed = ref.watch(installedVersionProvider).asData?.value ?? '';
    final colors = InkoraColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final release = updates.release;

    Widget message(IconData icon, LText text, {Color? color}) => Row(
      children: [
        Icon(icon, size: 20, color: color ?? scheme.primary),
        const SizedBox(width: InkSpace.sm),
        Expanded(child: text),
      ],
    );

    final status = switch (updates.stage) {
      UpdateStage.idle => null,
      UpdateStage.checking => message(
        InkIcons.arrowsClockwise,
        const LText('Checking for updates…'),
      ),
      UpdateStage.upToDate => message(
        InkIcons.checkCircle,
        const LText('Up to date'),
      ),
      UpdateStage.failed => message(
        InkIcons.warningCircle,
        LText(switch (updates.problem) {
          UpdateProblem.version => 'Release information unavailable.',
          UpdateProblem.download => 'The Inkora update could not be downloaded',
          UpdateProblem.verify =>
            'The downloaded file could not be verified and was deleted.',
          UpdateProblem.install => 'The installation could not be started.',
          _ => 'Could not reach GitHub. Check your connection.',
        }),
        color: colors.danger,
      ),
      UpdateStage.downloading => _Downloading(updates.progress),
      UpdateStage.available || UpdateStage.needsPermission => LText(
        'Version {0} is available, you are using {1}.',
        arguments: [release?.version ?? '', installed],
      ),
    };

    final waiting = updates.stage == UpdateStage.needsPermission;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (status != null) ...[
          Semantics(liveRegion: true, child: status),
          const SizedBox(height: InkSpace.sm),
        ],
        if (waiting) ...[
          LText(
            'Allow Inkora to install apps in the screen that opened, then come back here and try again.',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: InkSpace.sm),
        ],
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: switch (updates.stage) {
            UpdateStage.downloading => OutlinedButton(
              key: const Key('update-cancel'),
              onPressed: controller.cancel,
              child: const LText('Cancel'),
            ),
            _ when updates.hasUpdate => FilledButton(
              key: const Key('update-install'),
              onPressed: () => unawaited(
                controller.install(strings: AppStrings.of(context)),
              ),
              child: LText(
                waiting
                    ? 'Try installing again'
                    : updates.stage == UpdateStage.failed
                    ? 'Retry'
                    : 'Download and install',
              ),
            ),
            _ => OutlinedButton(
              key: const Key('update-check'),
              onPressed: updates.stage == UpdateStage.checking
                  ? null
                  : () => unawaited(controller.check()),
              child: LText(
                updates.stage == UpdateStage.failed
                    ? 'Retry'
                    : 'Check for updates',
              ),
            ),
          },
        ),
        const _CheckAtLaunch(),
        if (updates.hasUpdate && release!.notes.isNotEmpty)
          _ReleaseNotes(release.notes),
      ],
    );
  }
}

class _Downloading extends StatelessWidget {
  const _Downloading(this.progress);
  final double? progress;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          const Expanded(child: LText('Downloading…')),
          if (progress != null)
            Text(
              NumberFormat.percentPattern(AppStrings.of(context).language)
                  .format(progress),
            ),
        ],
      ),
      const SizedBox(height: InkSpace.sm),
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(value: progress, minHeight: 6),
      ),
    ],
  );
}

class _ReleaseNotes extends StatelessWidget {
  const _ReleaseNotes(this.notes);
  final String notes;

  @override
  Widget build(BuildContext context) {
    final colors = InkoraColors.of(context);
    return Container(
      key: const Key('update-notes'),
      padding: const EdgeInsets.all(InkSpace.md),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      child: SelectionArea(
        child: ChangelogBlockList(ReleaseInformation.parseNotes(notes)),
      ),
    );
  }
}

class _CheckAtLaunch extends ConsumerWidget {
  const _CheckAtLaunch();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value =
        ref.watch(updatePreferencesProvider).asData?.value.checkAtLaunch ??
        true;
    return SwitchListTile(
      key: const Key('update-check-at-launch'),
      contentPadding: EdgeInsets.zero,
      title: const LText('Check at launch'),
      value: value,
      onChanged: (next) async {
        final store = await ref.read(updatePreferencesStoreProvider);
        await store.update((p) => p.copyWith(checkAtLaunch: next));
      },
    );
  }
}
