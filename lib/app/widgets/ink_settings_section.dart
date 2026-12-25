import 'package:material_ui/material_ui.dart';

import '../icons/inkora_icons.dart';
import '../l10n/app_strings.dart';
import '../theme/inkora_theme.dart';
import 'ink_divider.dart';

/// Shared category rhythm for preference pages, setup and reader forms.
class InkSettingsHeading extends StatelessWidget {
  const InkSettingsHeading({
    super.key,
    required this.title,
    this.first = false,
  });
  final String title;
  final bool first;
  static TextStyle? titleStyleOf(BuildContext context) =>
      Theme.of(context).textTheme.sectionTitle
          ?.copyWith(color: InkoraColors.of(context).heading);

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: first ? 0 : 24, bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!first) ...[
          const InkDivider(height: 1),
          const SizedBox(height: InkSpace.lg),
        ],
        Semantics(
          header: true,
          child: LText(title, style: titleStyleOf(context)),
        ),
      ],
    ),
  );
}

class InkSettingsSection extends StatelessWidget {
  const InkSettingsSection({
    super.key,
    required this.title,
    required this.child,
    this.first = false,
  });
  final String title;
  final Widget child;
  final bool first;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      InkSettingsHeading(title: title, first: first),
      child,
    ],
  );
}

class InkSettingsRow extends StatelessWidget {
  const InkSettingsRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.trailing,
    this.literalSubtitle = false,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;

  /// Shows [subtitle] as is: it holds user-owned text such as a profile name.
  final bool literalSubtitle;

  @override
  Widget build(BuildContext context) => ListTile(
    minTileHeight: InkoraLayout.touchTargetOf(context),
    contentPadding: const EdgeInsets.symmetric(horizontal: InkSpace.md),
    leading: Icon(icon),
    title: Text(title, style: Theme.of(context).textTheme.sectionTitle),
    subtitle: subtitle == null
        ? null
        : literalSubtitle
        ? Text(subtitle!)
        : LText(subtitle!),
    onTap: onTap,
    trailing: trailing ?? const Icon(InkIcons.caretRight),
  );
}

/// A flat settings row: no icon, the title with its current value or a
/// description beneath, and a caret when it opens another page. [title] and
/// [subtitle] are already localized.
class InkSettingTile extends StatelessWidget {
  const InkSettingTile({
    super.key,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
  });
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => ListTile(
    minTileHeight: InkoraLayout.touchTargetOf(context),
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle!),
    onTap: onTap,
    trailing:
        trailing ?? (onTap == null ? null : const Icon(InkIcons.caretRight)),
  );
}
