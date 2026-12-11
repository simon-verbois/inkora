import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/release_information.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../settings/presentation/changelog_blocks.dart';
import '../application/update_controller.dart';

/// Updates section of About: check on demand, read the notes, download, verify
/// and install a newer release, and choose whether to check at launch. Only
/// the build published on GitHub shows it.
class UpdatePanel extends ConsumerWidget {
  const UpdatePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(githubUpdatesProvider)) return const SizedBox.shrink();
    final updates = ref.watch(updateControllerProvider);
    final controller = ref.read(updateControllerProvider.notifier);
    final installed = ref.watch(installedVersionProvider).asData?.value ?? '';
    final colors = InkoraColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final release = updates.release;

    Widget message(IconData icon, LText text, {Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: InkSpace.sm),
      child: Row(
        children: [
          Icon(icon, size: 22, color: color ?? scheme.primary),
          const SizedBox(width: InkSpace.md),
          Expanded(child: text),
        ],
      ),
    );

    final status = switch (updates.stage) {
      UpdateStage.idle => LText(
        'Installed version: {0}',
        arguments: [installed],
      ),
      UpdateStage.checking => message(
        InkIcons.arrowsClockwise,
        const LText('Checking for updates…'),
      ),
      UpdateStage.upToDate => message(
        InkIcons.checkCircle,
        LText('Inkora is up to date (version {0}).', arguments: [installed]),
      ),
      UpdateStage.failed => message(
        InkIcons.warningCircle,
        LText(switch (updates.problem) {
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
    final busy =
        updates.stage == UpdateStage.checking ||
        updates.stage == UpdateStage.downloading;
    return Padding(
      padding: const EdgeInsets.only(bottom: InkSpace.md),
      child: InkPanel(
        key: const Key('about-updates'),
        framed: false,
        title: 'Updates',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            status,
            if (updates.hasUpdate && release!.notes.isNotEmpty) ...[
              const SizedBox(height: InkSpace.md),
              _ReleaseNotes(release.notes),
            ],
            if (waiting) ...[
              const SizedBox(height: InkSpace.md),
              LText(
                'Allow Inkora to install apps in the screen that opened, then come back here and try again.',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: InkSpace.md),
            if (updates.stage == UpdateStage.downloading)
              OutlinedButton(
                key: const Key('update-cancel'),
                onPressed: controller.cancel,
                child: const LText('Cancel'),
              )
            else if (updates.hasUpdate)
              FilledButton(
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
              )
            else
              OutlinedButton(
                key: const Key('update-check'),
                onPressed: busy ? null : () => unawaited(controller.check()),
                child: LText(
                  updates.stage == UpdateStage.failed
                      ? 'Retry'
                      : 'Check for updates',
                ),
              ),
            const _CheckAtLaunch(),
          ],
        ),
      ),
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
      constraints: const BoxConstraints(maxHeight: 260),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(InkSpace.md),
        child: SelectionArea(
          child: ChangelogBlockList(ReleaseInformation.parseNotes(notes)),
        ),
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
      subtitle: const LText(
        'Asks GitHub once per launch and offers each version only once.',
      ),
      value: value,
      onChanged: (next) async {
        final store = await ref.read(updatePreferencesStoreProvider);
        await store.update((p) => p.copyWith(checkAtLaunch: next));
      },
    );
  }
}
