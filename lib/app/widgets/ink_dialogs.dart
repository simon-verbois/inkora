import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../theme/inkora_motion.dart';
import '../theme/inkora_theme.dart';
import 'ink_snap_sheet.dart';

/// Full-width, resizable presentation shared by reader and catalogue panels.
/// The handle resizes/snaps; bodies may opt into expansion-first scrolling
/// through InkSheetViewport while custom scrollers retain their owners. Outside taps and Back dismiss the same root route.
Future<T?> showInkSheet<T>({
  required BuildContext context,
  required Widget child,
  String? title,
  Widget? action,
  Widget? footer,
  bool scrollable = false,
  double? heightFactor,
}) => showModalBottomSheet<T>(
  context: context,
  sheetAnimationStyle: InkoraMotion.sheetStyle(context),
  isScrollControlled: true,
  useRootNavigator: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  showDragHandle: false,
  enableDrag: true,
  isDismissible: true,
  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width),
  builder: (_) {
    Widget body = scrollable ? SingleChildScrollView(child: child) : child;
    if (title != null || footer != null) {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) InkSheetHeader(title: title, action: action),
          Flexible(child: body),
          if (footer != null)
            Padding(padding: const EdgeInsets.all(InkSpace.lg), child: footer),
        ],
      );
    }
    return InkSnapSheet(initialFraction: heightFactor ?? .6, child: body);
  },
);

/// Catalogue and settings panels share the same full-width snap presentation.
Future<T?> showInkPopup<T>({
  required BuildContext context,
  required Widget child,
  String? title,
  Widget? action,
  Widget? footer,
  bool scrollable = false,
  double? heightFactor,
}) => showInkSheet<T>(
  context: context,
  child: child,
  title: title,
  action: action,
  footer: footer,
  scrollable: scrollable,
  heightFactor: heightFactor,
);

/// Title row shared by sheets: localized [title] and an optional trailing
/// secondary [action] (for example Reset or Add).
class InkSheetHeader extends StatelessWidget {
  const InkSheetHeader({super.key, required this.title, this.action});
  final String title;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      InkSpace.lg,
      InkSpace.md,
      InkSpace.sm,
      InkSpace.sm,
    ),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: InkoraLayout.touchTargetOf(context),
      ),
      // The action may take at most half the row (long localized labels at
      // large text wrap instead of overflowing).
      child: LayoutBuilder(
        builder: (context, bounds) => Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: LText(
                  title,
                  style: Theme.of(context).textTheme.sheetTitle,
                ),
              ),
            ),
            if (action != null)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: bounds.maxWidth / 2),
                child: action,
              ),
          ],
        ),
      ),
    ),
  );
}

/// The single dialog presentation. [title] is a source message; [content]
/// and [actions] are built by the caller (input dialogs) or by [confirmInk].
class InkDialog extends StatelessWidget {
  const InkDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
    this.scrollable = false,
    this.contentPadding,
  });
  final String title;
  final Widget content;
  final List<Widget> actions;

  /// Scroll title, message and actions together (long confirmations at
  /// large text sizes on small windows).
  final bool scrollable;
  final EdgeInsetsGeometry? contentPadding;
  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: scrollable,
    title: LText(title, style: Theme.of(context).textTheme.sheetTitle),
    content: content,
    contentPadding: contentPadding,
    actions: actions,
  );
}

/// Asks the user to confirm an action. Returns true only for an explicit
/// confirmation; dismissing or cancelling returns false. [destructive] paints
/// the confirm button with the danger color. [details] adds content below the
/// message (for example a summary of what is affected).
Future<bool> confirmInk(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  List<Object?> messageArguments = const [],
  String cancelLabel = 'Cancel',
  bool destructive = false,
  Widget? details,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    animationStyle: InkoraMotion.fastStyle(context),
    builder: (context) {
      final colors = InkoraColors.of(context);
      final text = LText(message, arguments: messageArguments);
      return InkDialog(
        scrollable: true,
        title: title,
        content: details == null
            ? text
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  text,
                  const SizedBox(height: InkSpace.md),
                  details,
                ],
              ),
        actions: [
          TextButton(
            key: const Key('ink-confirm-cancel'),
            onPressed: () => Navigator.pop(context, false),
            child: LText(cancelLabel),
          ),
          FilledButton(
            key: const Key('ink-confirm-accept'),
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: colors.danger,
                    foregroundColor: Theme.of(context).colorScheme.onError,
                  )
                : null,
            onPressed: () => Navigator.pop(context, true),
            child: LText(confirmLabel),
          ),
        ],
      );
    },
  );
  return confirmed == true;
}
