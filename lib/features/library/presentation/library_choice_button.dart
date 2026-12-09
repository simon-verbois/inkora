import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';

/// Full-width field of the Filters sheet showing the library a list is scoped
/// to; it opens the library choice.
class LibraryChoiceButton extends StatelessWidget {
  const LibraryChoiceButton({
    super.key,
    required this.title,
    required this.onPressed,
  });

  /// The chosen library's server title; null means every library.
  final String? title;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = title ?? context.tr('All libraries');
    final height = InkoraLayout.touchTargetOf(context);
    return Semantics(
      button: true,
      label: '${context.tr('Choose a library')}: $label',
      excludeSemantics: true,
      child: Material(
        color: InkoraColors.of(context).raised,
        shape: RoundedRectangleBorder(
          borderRadius: InkRadius.medium,
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: height),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(
                start: InkSpace.md,
                end: InkSpace.sm,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.max,
                children: [
                  Icon(
                    InkIcons.books,
                    size: 18,
                    color: InkoraTheme.brandColorOf(context),
                  ),
                  const SizedBox(width: InkSpace.sm),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  const SizedBox(width: InkSpace.xs),
                  const Icon(InkIcons.caretDown, size: 16),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
