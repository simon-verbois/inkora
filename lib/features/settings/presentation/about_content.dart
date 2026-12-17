import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/release_information.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_divider.dart';
import '../../../app/widgets/ink_snap_sheet.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../updates/application/update_controller.dart';
import '../../updates/presentation/update_panel.dart';
import 'changelog_blocks.dart';

class AboutContent extends ConsumerWidget {
  const AboutContent({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final information = ref.watch(releaseInformationProvider);
    final info = information.asData?.value;
    final showUpdates = ref.watch(githubUpdatesProvider);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            ExcludeSemantics(
              child: ClipRRect(
                borderRadius: InkRadius.large,
                child: SvgPicture.asset(
                  'assets/branding/inkora-app-icon.svg',
                  width: 76,
                  height: 76,
                ),
              ),
            ),
            const SizedBox(width: InkSpace.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const InkoraWordmark(size: 34),
                  const SizedBox(height: InkSpace.sm),
                  information.when(
                    data: (release) => LText(
                      'Version {0}',
                      arguments: [release.version],
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    loading: () => const LinearProgressIndicator(),
                    error: (_, _) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const LText('Release information unavailable.'),
                        TextButton(
                          onPressed: () =>
                              ref.invalidate(releaseInformationProvider),
                          child: const LText('Retry'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: InkSpace.lg),
        LText(
          'Read your Komga libraries, even offline.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: InkSpace.xl),
        const InkDivider(height: 1),
        ListTileTheme(
          data: ListTileTheme.of(context).copyWith(
            contentPadding: EdgeInsets.zero,
            minLeadingWidth: 24,
            minTileHeight: InkoraLayout.touchTargetOf(context) + InkSpace.sm,
            titleTextStyle: theme.textTheme.bodyLarge,
            iconColor: colors.onSurfaceVariant,
          ),
          child: Column(
            children: ListTile.divideTiles(
              color: colors.outlineVariant,
              tiles: [
                if (showUpdates)
                  const AboutUpdateEntry(key: Key('about-updates')),
                if (info != null && info.sections.isNotEmpty)
                  ListTile(
                    key: const Key('about-changelog'),
                    leading: const Icon(InkIcons.clockCounterClockwise),
                    title: const LText('Changelog'),
                    trailing: const Icon(InkIcons.caretRight, size: 18),
                    onTap: () => _showChangelog(context, info.sections),
                  ),
                ListTile(
                  key: const Key('about-guided-setup'),
                  leading: const Icon(InkIcons.slidersHorizontal),
                  title: const LText('Guided setup'),
                  trailing: const Icon(InkIcons.caretRight, size: 18),
                  onTap: () => context.push('/setup?edit=true'),
                ),
                ListTile(
                  key: const Key('about-licenses'),
                  leading: const Icon(InkIcons.bookOpen),
                  title: const LText('Open-source licenses'),
                  trailing: const Icon(InkIcons.caretRight, size: 18),
                  enabled: info != null,
                  onTap: info == null
                      ? null
                      : () => showLicensePage(
                          context: context,
                          applicationName: 'Inkora',
                          applicationVersion: info.version,
                        ),
                ),
              ],
            ).toList(),
          ),
        ),
        const InkDivider(height: 1),
        const SizedBox(height: InkSpace.lg),
        const Align(
          alignment: AlignmentDirectional.centerStart,
          child: _SupportButton(),
        ),
      ],
    );
  }

  Future<void> _showChangelog(
    BuildContext context,
    List<ChangelogSection> sections,
  ) => showInkSheet<void>(
    context: context,
    title: 'Changelog',
    action: const CloseButton(),
    heightFactor: .75,
    child: Builder(
      builder: (context) => ListView.builder(
        controller: InkSheetViewport.scrollControllerOf(context),
        padding: const EdgeInsets.only(bottom: InkSpace.lg),
        itemCount: sections.length,
        itemBuilder: (context, index) => InkContent(
          maxWidth: 560,
          child: _ChangelogSection(
            section: sections[index],
            initiallyExpanded: index == 0,
          ),
        ),
      ),
    ),
  );
}

/// The official image is bundled locally; only an explicit press opens the
/// creator's fixed support address in the external browser.
class _SupportButton extends StatefulWidget {
  const _SupportButton();

  @override
  State<_SupportButton> createState() => _SupportButtonState();
}

class _SupportButtonState extends State<_SupportButton> {
  static final _destination = Uri.https('buymeacoffee.com', '/simonverbois');
  static const double _imageWidth = 148;
  bool _opening = false;

  Future<void> _open() async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      if (!await launchUrl(
        _destination,
        mode: LaunchMode.externalApplication,
      )) {
        throw StateError('External browser unavailable');
      }
    } catch (_) {
      if (mounted) notifyInk(context, 'Unable to open this link.');
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      label: context.tr('Buy Me a Coffee'),
      link: true,
      enabled: !_opening,
      child: TextButton(
        key: const Key('about-support'),
        onPressed: _opening ? null : _open,
        style: TextButton.styleFrom(
          padding: EdgeInsets.zero,
          fixedSize: Size(178, InkoraLayout.touchTargetOf(context)),
        ),
        child: Image.asset(
          'assets/branding/buy-me-a-coffee.png',
          width: _imageWidth,
          fit: BoxFit.contain,
          cacheWidth: (_imageWidth * MediaQuery.devicePixelRatioOf(context))
              .ceil()
              .clamp(1, 545),
          excludeFromSemantics: true,
        ),
      ),
    ),
  );
}

class _ChangelogSection extends StatelessWidget {
  const _ChangelogSection({
    required this.section,
    required this.initiallyExpanded,
  });
  final ChangelogSection section;
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    key: PageStorageKey(section.title),
    title: Text(section.title),
    initiallyExpanded: initiallyExpanded,
    children: [
      SelectionArea(
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            InkSpace.lg,
            0,
            InkSpace.lg,
            InkSpace.lg,
          ),
          child: ChangelogBlockList(section.blocks),
        ),
      ),
    ],
  );
}
