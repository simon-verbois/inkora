import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_search_field.dart';
import '../../../app/widgets/ink_settings_section.dart' show InkSettingsHeading;
import 'settings_sections.dart';

/// Heading of a block of rows on the Settings page. [title] is a source
/// message; the first heading sits closer to the toolbar.
class SettingsHeading extends StatelessWidget {
  const SettingsHeading(this.title, {super.key, this.first = false});
  final String title;
  final bool first;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      InkSpace.md,
      first ? InkSpace.xs : InkSpace.lg,
      InkSpace.md,
      InkSpace.sm,
    ),
    child: Semantics(
      header: true,
      child: LText(title, style: InkSettingsHeading.titleStyleOf(context)),
    ),
  );
}

/// The settings matching [query] with their location ("Reading › Gestures"),
/// listed in the search card.
Widget settingsSearchResults(
  BuildContext context, {
  required String query,
  required ValueChanged<SettingsSection> onSelected,
}) {
  final strings = AppStrings.of(context);
  final results = searchSettings(strings, query);
  if (results.isEmpty) {
    return const Padding(
      padding: EdgeInsets.all(InkSpace.lg),
      child: LText('No matching settings', key: Key('settings-no-results')),
    );
  }
  return InkSearchResults(
    itemCount: results.length,
    itemBuilder: (_, index) {
      final entry = results[index];
      return ListTile(
        key: ValueKey('settings-result-${entry.id}'),
        minTileHeight: InkoraLayout.touchTargetOf(context),
        contentPadding: const EdgeInsets.symmetric(horizontal: InkSpace.lg),
        title: LText(entry.title),
        subtitle: Text(settingsSectionPath(strings, entry)),
        onTap: () => onSelected(entry),
      );
    },
  );
}

/// One entry of the guided setup's step list.
class SettingsNavTile extends StatelessWidget {
  const SettingsNavTile({
    super.key,
    required this.leading,
    required this.title,
    required this.selected,
    this.subtitle,
    this.onTap,
  });
  final Widget leading;
  final Widget title;
  final Widget? subtitle;
  final bool selected;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 2),
    child: Semantics(
      selected: selected,
      // Ink belongs to this moving tile, rather than the shell's Material
      // behind the route transition (which can expose a stray selected fill).
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          minTileHeight: InkoraLayout.touchTargetOf(context),
          contentPadding: const EdgeInsets.symmetric(horizontal: InkSpace.md),
          shape: const RoundedRectangleBorder(borderRadius: InkRadius.medium),
          selected: selected,
          selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
          leading: leading,
          title: title,
          subtitle: subtitle,
          onTap: onTap,
        ),
      ),
    ),
  );
}
