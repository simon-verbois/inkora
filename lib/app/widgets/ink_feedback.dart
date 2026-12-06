import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import '../theme/inkora_motion.dart';
import '../theme/inkora_theme.dart';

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

/// Keeps floating notifications inside the current window, including resize.
class InkNotificationTheme extends StatelessWidget {
  const InkNotificationTheme({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => SnackBarTheme(
    data: SnackBarTheme.of(context).copyWith(
      width: (MediaQuery.sizeOf(context).width - 32).clamp(0.0, 480.0),
    ),
    child: child,
  );
}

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
  messenger.showSnackBar(
    snackBarAnimationStyle: InkoraMotion.fastStyle(context),
    SnackBar(
      duration: Duration(seconds: accessible ? 10 : (hasAction ? 6 : 2)),
      persist: accessible && hasAction,
      content: !hasAction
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
  );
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
