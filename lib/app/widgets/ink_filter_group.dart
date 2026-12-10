import 'package:material_ui/material_ui.dart';

import '../icons/inkora_icons.dart';
import '../l10n/app_strings.dart';
import '../theme/inkora_theme.dart';

/// A block of related setting rows on one tonal surface, separated by hairlines
/// (the Filters panel's library, sort, saved searches and toggles).
class InkFilterGroup extends StatelessWidget {
  const InkFilterGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      shape: const RoundedRectangleBorder(borderRadius: InkRadius.large),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: InkSpace.lg + 20 + InkSpace.md,
                color: scheme.outlineVariant,
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// The look of one [InkFilterGroup] row: icon, [title] (a source message),
/// the current [value] (a verbatim string) and a trailing widget, a caret by
/// default. Tappable rows use [InkFilterRow]; a popup wraps the face itself.
class InkFilterRowFace extends StatelessWidget {
  const InkFilterRowFace({
    super.key,
    required this.icon,
    required this.title,
    this.value,
    this.trailing,
  });
  final IconData icon;
  final String title;
  final String? value;

  /// Replaces the caret (a Switch for toggles).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, box) => ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: InkoraLayout.touchTargetOf(context) + InkSpace.sm,
        ),
        child: Padding(
          padding: const EdgeInsetsDirectional.only(
            start: InkSpace.lg,
            end: InkSpace.md,
          ),
          child: Row(
            children: [
              Icon(icon, size: 20, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: InkSpace.md),
              Expanded(child: LText(title, style: theme.textTheme.bodyLarge)),
              if (value != null)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * .4),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: InkSpace.xs),
                    child: Text(
                      value!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              trailing ??
                  Icon(
                    InkIcons.caretRight,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A tappable [InkFilterGroup] row.
class InkFilterRow extends StatelessWidget {
  const InkFilterRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.value,
    this.trailing,
  });
  final IconData icon;
  final String title;
  final String? value;
  final Widget? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: InkFilterRowFace(
      icon: icon,
      title: title,
      value: value,
      trailing: trailing,
    ),
  );
}
