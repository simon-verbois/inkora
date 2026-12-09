import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../theme/inkora_motion.dart';
import '../theme/inkora_theme.dart';
import 'ink_bottom_bar.dart' show InkBottomBarScope;

/// Empty, error and unavailable states. [title], [message] and [label] are
/// source messages: this widget translates them, so callers must not pass
/// already translated text.
class InkEmptyState extends StatelessWidget {
  const InkEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
    this.label,
  });
  final IconData icon;
  final String title;
  final String? message;
  final VoidCallback? action;
  final String? label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      vertical: InkSpace.xl,
      horizontal: InkSpace.md,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 40, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: InkSpace.md),
        Semantics(
          header: true,
          child: LText(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.sectionTitle,
          ),
        ),
        if (message != null) ...[
          const SizedBox(height: InkSpace.sm),
          LText(
            message!,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.body?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (action != null && label != null) ...[
          const SizedBox(height: InkSpace.md),
          FilledButton(onPressed: action, child: LText(label!)),
        ],
      ],
    ),
  );
}

final _toolsReservedEnd = Expando<double>('notification tools width');

/// Declares that [child] is a column of floating round actions at the bottom
/// end of the current page. [reservedEnd] is the width from the screen edge
/// to the actions' inner edge (margin, diameter and gap). Notifications raised
/// from that page ([notifyInk]) sit on the bottom action's line, beside the
/// actions, instead of covering them. The page is identified by its route,
/// which keeps pages kept alive under others (shell branches, covered routes)
/// independent.
class InkNotificationClearance extends StatefulWidget {
  const InkNotificationClearance({
    super.key,
    required this.reservedEnd,
    required this.child,
  });
  final double reservedEnd;
  final Widget child;

  @override
  State<InkNotificationClearance> createState() =>
      _InkNotificationClearanceState();
}

class _InkNotificationClearanceState extends State<InkNotificationClearance> {
  Route<dynamic>? _route;

  void _register() {
    if (_route != null) _toolsReservedEnd[_route!] = widget.reservedEnd;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _route) {
      if (_route != null) _toolsReservedEnd[_route!] = null;
      _route = route;
    }
    _register();
  }

  @override
  void didUpdateWidget(InkNotificationClearance oldWidget) {
    super.didUpdateWidget(oldWidget);
    _register();
  }

  @override
  void dispose() {
    if (_route != null) _toolsReservedEnd[_route!] = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Widest notification pill, and the room kept at its bottom end for a page's
/// floating actions.
const _maxNotificationWidth = 480.0;

/// Shows only the latest localized notification, without an accumulating queue.
/// Action messages allow more reading time and remain available to screen readers.
/// Does nothing without a messenger.
void notifyInk(
  BuildContext context,
  String message, {
  List<Object?> arguments = const [],
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final hasAction = actionLabel != null && onAction != null;
  final accessible = MediaQuery.accessibleNavigationOf(context);
  var actionTriggered = false;
  messenger.clearSnackBars();
  final route = ModalRoute.of(context);
  final reservedEnd = route == null ? null : _toolsReservedEnd[route];
  final bottomBarReserve = InkBottomBarScope.maybeOf(context)?.reserve ?? 0;
  final screen = MediaQuery.sizeOf(context).width;
  // A page with floating actions gets the pill beside them, level with the
  // bottom one; otherwise it is centred. The themed width is not used because
  // it would centre the bar; physical margins are resolved for RTL here.
  final start = reservedEnd == null
      ? math.max(InkSpace.lg, (screen - _maxNotificationWidth) / 2)
      : math.max(InkSpace.lg, screen - reservedEnd - _maxNotificationWidth);
  final end = reservedEnd ?? start;
  final rtl = Directionality.of(context) == TextDirection.rtl;
  messenger.showSnackBar(
    snackBarAnimationStyle: InkoraMotion.fastStyle(context),
    SnackBar(
      behavior: SnackBarBehavior.floating,
      margin: EdgeInsets.fromLTRB(
        rtl ? end : start,
        0,
        rtl ? start : end,
        // Keep clear of the floating bottom bar when the shell draws one.
        InkSpace.lg + bottomBarReserve,
      ),
      // Plain messages are pills that expire alone; messages with an action
      // keep their close button and a rounded card that can hold the action.
      showCloseIcon: hasAction || accessible,
      shape: hasAction ? Theme.of(context).popupMenuTheme.shape : null,
      duration: Duration(seconds: accessible ? 10 : (hasAction ? 6 : 2)),
      persist: accessible && hasAction,
      content: _DismissOnResize(
        messenger: messenger,
        child: !hasAction
            ? LText(message, arguments: arguments)
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LText(message, arguments: arguments),
                  const SizedBox(height: InkSpace.xs),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    // Let long translated actions wrap at large text sizes.
                    child: TextButton(
                      onPressed: () {
                        if (actionTriggered) return;
                        actionTriggered = true;
                        messenger.hideCurrentSnackBar(
                          reason: SnackBarClosedReason.action,
                        );
                        onAction();
                      },
                      child: LText(actionLabel),
                    ),
                  ),
                ],
              ),
      ),
    ),
  );
}

/// Hides a notification when the window size changes: its margins were
/// computed for the size it was shown at.
class _DismissOnResize extends StatefulWidget {
  const _DismissOnResize({required this.messenger, required this.child});
  final ScaffoldMessengerState messenger;
  final Widget child;

  @override
  State<_DismissOnResize> createState() => _DismissOnResizeState();
}

class _DismissOnResizeState extends State<_DismissOnResize> {
  Size? _size;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    final previous = _size;
    _size = size;
    if (previous != null && previous != size) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.messenger.removeCurrentSnackBar();
      });
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Static loading placeholder. It never animates, so it costs nothing while
/// offscreen or idle (PERFORMANCE_GUIDELINES: no perpetual spinners).
class InkSkeleton extends StatelessWidget {
  const InkSkeleton({
    super.key,
    this.width,
    this.height,
    this.borderRadius = InkRadius.small,
  });
  final double? width, height;
  final BorderRadius borderRadius;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: InkoraColors.of(context).raised,
        borderRadius: borderRadius,
      ),
    ),
  );
}

/// List-shaped first-load placeholder: [rows] static rows with a leading
/// block and two text lines. Announced once as loading to screen readers.
class InkSkeletonList extends StatelessWidget {
  const InkSkeletonList({super.key, this.rows = 6, this.leading = true});
  final int rows;
  final bool leading;
  @override
  Widget build(BuildContext context) => Semantics(
    label: context.tr('Loading'),
    excludeSemantics: true,
    child: Padding(
      padding: const EdgeInsets.all(InkSpace.lg),
      child: Column(
        key: const Key('ink-skeleton-list'),
        children: [
          for (var i = 0; i < rows; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: InkSpace.lg),
              child: Row(
                children: [
                  if (leading) ...[
                    const InkSkeleton(width: 40, height: 56),
                    const SizedBox(width: InkSpace.md),
                  ],
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FractionallySizedBox(
                          widthFactor: .7,
                          child: InkSkeleton(height: 14),
                        ),
                        SizedBox(height: InkSpace.sm),
                        FractionallySizedBox(
                          widthFactor: .4,
                          child: InkSkeleton(height: 10),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}

/// The single determinate progress ring (download queue, transfer rows).
/// It never animates on its own: [value] (0–1) is drawn as is, so an idle or
/// offscreen ring costs nothing. An optional [icon] sits in the center
/// (queued, paused or failed state). [label] is the already localized
/// accessible name; the percent is announced as its value.
class InkProgressRing extends StatelessWidget {
  const InkProgressRing({
    super.key,
    required this.value,
    this.size = 40,
    this.icon,
    this.color,
    this.label,
  });
  final double value;
  final double size;
  final IconData? icon;
  final Color? color;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ratio = value.clamp(0.0, 1.0);
    return Semantics(
      label: label,
      value: label == null
          ? null
          : context.tr('{0} %', [(ratio * 100).round()]),
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.square(
              dimension: size,
              child: CircularProgressIndicator(
                value: ratio,
                strokeWidth: size >= 32 ? 3 : 2,
                color: color,
                backgroundColor: colors.outlineVariant,
              ),
            ),
            if (icon != null)
              Icon(icon, size: size * .45, color: color ?? colors.primary),
          ],
        ),
      ),
    );
  }
}
