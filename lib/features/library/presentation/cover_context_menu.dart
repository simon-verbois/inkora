import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_motion.dart';
import '../../../app/theme/inkora_theme.dart';

/// One entry of a cover or volume context menu. [label] is a localization
/// key; the first entry repeats the tap action.
typedef CoverMenuAction = ({String label, IconData icon, VoidCallback run});

/// The menu entries after the tap action, as screen-reader custom actions.
Map<CustomSemanticsAction, VoidCallback> coverSemanticsActions(
  AppStrings strings,
  List<CoverMenuAction> actions,
) => {
  for (final action in actions.skip(1))
    CustomSemanticsAction(label: strings.text(action.label)): action.run,
};

/// Shows [actions] at the long-press [position] (or the center of the
/// calling widget). The chosen action runs only while [context] is mounted.
Future<void> showCoverMenu(
  BuildContext context,
  List<CoverMenuAction> actions,
  Offset? position,
) async {
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final box = context.findRenderObject() as RenderBox?;
  final anchor =
      position ??
      (box == null
          ? overlay.size.center(Offset.zero)
          : box.localToGlobal(box.size.center(Offset.zero)));
  final selected = await showMenu<CoverMenuAction>(
    context: context,
    popUpAnimationStyle: InkoraMotion.fastStyle(context),
    position: RelativeRect.fromRect(
      anchor & Size.zero,
      Offset.zero & overlay.size,
    ),
    items: [
      for (final action in actions)
        PopupMenuItem(
          value: action,
          child: Row(
            children: [
              Icon(action.icon, size: 20),
              const SizedBox(width: InkSpace.md),
              Flexible(child: LText(action.label)),
            ],
          ),
        ),
    ],
  );
  if (context.mounted) selected?.run();
}
