import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_search_field.dart';
import '../../../app/widgets/ink_settings_section.dart';
import 'settings_sections.dart';

/// Group heading above a block of settings entries.
class SettingsGroupLabel extends StatelessWidget {
  const SettingsGroupLabel(this.group, {super.key, this.inset = InkSpace.md});
  final SettingsGroup group;

  /// Horizontal padding. The index passes 0 so group titles line up with the
  /// 20 dp content edge of the settings pages.
  final double inset;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(inset, InkSpace.lg, inset, InkSpace.sm),
    child: Semantics(
      header: true,
      child: LText(
        group.label,
        key: ValueKey('settings-group-${group.name}'),
        style: InkSettingsHeading.titleStyleOf(context),
      ),
    ),
  );
}

/// The settings menu: grouped entries, or a flat list of search results
/// whose [entry] receives the section's path ("Reading › Gestures").
List<Widget> settingsMenu(
  BuildContext context, {
  required String query,
  required Widget Function(SettingsSection section, String? path) entry,
  double groupInset = InkSpace.md,
}) {
  final strings = AppStrings.of(context);
  if (query.isNotEmpty) {
    final results = searchSettings(strings, query);
    if (results.isEmpty) {
      return [
        const Padding(
          padding: EdgeInsets.all(InkSpace.lg),
          child: LText('No matching settings', key: Key('settings-no-results')),
        ),
      ];
    }
    return [
      for (final section in results)
        entry(section, settingsSectionPath(strings, section)),
    ];
  }
  return [
    for (final group in SettingsGroup.values) ...[
      SettingsGroupLabel(group, inset: groupInset),
      for (final section in settingsSections)
        if (section.group == group) entry(section, null),
    ],
  ];
}

Widget settingsSearchResults(
  BuildContext context, {
  required String query,
  required ValueChanged<SettingsSection> onSelected,
}) {
  final results = settingsMenu(
    context,
    query: query,
    groupInset: 0,
    entry: (entry, path) => InkSettingsRow(
      key: ValueKey('settings-result-${entry.id}'),
      icon: entry.icon,
      title: context.tr(entry.title),
      subtitle: path ?? entry.description,
      onTap: () => onSelected(entry),
    ),
  );
  return InkSearchResults(
    itemCount: results.length,
    itemBuilder: (_, index) => results[index],
  );
}

/// One entry of the settings sidebar, also used by the setup step list so
/// both side panes share geometry and selection styling.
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
