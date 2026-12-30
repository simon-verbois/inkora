import 'package:material_ui/material_ui.dart';

import '../icons/inkora_icons.dart';
import '../l10n/app_strings.dart';
import '../theme/inkora_theme.dart';
import 'ink_settings_card.dart';

/// Shared category rhythm for preference pages, setup and reader forms.
class InkSettingsHeading extends StatelessWidget {
  const InkSettingsHeading({
    super.key,
    required this.title,
    this.first = false,
  });
  final String title;
  final bool first;
  static TextStyle? titleStyleOf(BuildContext context) => Theme.of(context)
      .textTheme
      .titleSmall
      ?.copyWith(
        color: InkoraColors.of(context).heading,
        fontWeight: FontWeight.w700,
      );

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
      child: LText(title, style: titleStyleOf(context)),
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
      InkSettingsCard(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: InkSpace.sm),
            child: child,
          ),
        ],
      ),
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
    this.icon,
    this.value,
  });
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final IconData? icon;

  /// The current choice, at the end of the row; under the title at large text.
  final String? value;

  @override
  Widget build(BuildContext context) {
    final beside = value != null && InkSettingsValue.fits(context);
    final below = subtitle ?? (beside ? null : value);
    return ListTile(
      minTileHeight: InkoraLayout.touchTargetOf(context),
      contentPadding: EdgeInsets.zero,
      leading: icon == null ? null : InkSettingsIcon(icon!),
      title: Text(title),
      subtitle: below == null ? null : Text(below),
      onTap: onTap,
      trailing:
          trailing ??
          (onTap == null
              ? null
              : beside
              ? InkSettingsValue(child: Text(value!))
              : const Icon(InkIcons.caretRight)),
    );
  }
}

/// The current choice of a row, muted, followed by the caret.
class InkSettingsValue extends StatelessWidget {
  const InkSettingsValue({super.key, required this.child});
  final Widget child;

  static bool fits(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(14) / 14 <= 1.3;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 132),
        child: DefaultTextStyle.merge(
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          textAlign: TextAlign.end,
          child: child,
        ),
      ),
      const SizedBox(width: InkSpace.xs),
      const Icon(InkIcons.caretRight),
    ],
  );
}
