import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../icons/inkora_icons.dart';
import '../theme/inkora_motion.dart';
import '../theme/inkora_theme.dart';
import 'ink_settings_card.dart';
import 'ink_settings_section.dart';

class InkDropdownOption<T> {
  const InkDropdownOption({this.key, required this.value, required this.child});

  final Key? key;
  final T value;
  final Widget child;
}

/// A settings field with a compact, scrollable menu anchored to its trigger.
class InkDropdown<T extends Object> extends StatefulWidget {
  const InkDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.decoration = const InputDecoration(),
  });

  final T? value;
  final List<InkDropdownOption<T>> items;
  final ValueChanged<T>? onChanged;
  final InputDecoration decoration;

  @override
  State<InkDropdown<T>> createState() => _InkDropdownState<T>();
}

class _InkDropdownState<T extends Object> extends State<InkDropdown<T>> {
  bool _focused = false;

  Future<void> _open() async {
    final result = await showInkMenu<T>(
      context,
      items: widget.items,
      selected: widget.value,
      label:
          widget.decoration.labelText ??
          MaterialLocalizations.of(context).popupMenuLabel,
    );
    if (mounted && result != null) widget.onChanged?.call(result);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null && widget.items.isNotEmpty;
    final selection = widget.items
        .where((item) => item.value == widget.value)
        .firstOrNull;
    final colors = Theme.of(context).colorScheme;

    return Semantics(
      button: true,
      enabled: enabled,
      child: InkWell(
        onTap: enabled ? _open : null,
        onFocusChange: (focused) => setState(() => _focused = focused),
        borderRadius: InkRadius.large,
        child: InputDecorator(
          isFocused: _focused && enabled,
          isEmpty: selection == null,
          decoration: widget.decoration.copyWith(enabled: enabled),
          child: Row(
            children: [
              Expanded(
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    color: enabled
                        ? colors.onSurface
                        : Theme.of(context).disabledColor,
                  ),
                  child: selection?.child ?? const SizedBox.shrink(),
                ),
              ),
              const SizedBox(width: InkSpace.sm),
              Icon(
                InkIcons.caretDown,
                size: 20,
                color: enabled
                    ? colors.onSurfaceVariant
                    : Theme.of(context).disabledColor,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the compact menu anchored to [context]'s render box (a dropdown
/// field or a settings row) and returns the chosen value, or null if dismissed.
Future<T?> showInkMenu<T extends Object>(
  BuildContext context, {
  required List<InkDropdownOption<T>> items,
  required T? selected,
  required String label,
}) {
  final trigger = context.findRenderObject()! as RenderBox;
  final navigator = Navigator.of(context, rootNavigator: true);
  final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
  Rect anchorRect() => MatrixUtils.transformRect(
    trigger.getTransformTo(overlay),
    Offset.zero & trigger.size,
  );

  final initialAnchor = anchorRect();
  return navigator.push(
    _InkDropdownRoute<T>(
      anchor: () =>
          trigger.attached && trigger.hasSize ? anchorRect() : initialAnchor,
      items: items,
      selected: selected,
      label: label,
      dismissLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      reduceMotion: MediaQuery.disableAnimationsOf(context),
    ),
  );
}

/// A flat settings row for a single choice: the title, the chosen option
/// beneath it, and the anchored menu of [items] on tap.
class InkChoiceTile<T extends Object> extends StatelessWidget {
  const InkChoiceTile({
    super.key,
    required this.title,
    required this.value,
    required this.items,
    required this.onChanged,
    this.helper,
    this.icon,
  });
  final IconData? icon;

  /// Localized row title; it also names the menu.
  final String title;
  final T? value;
  final List<InkDropdownOption<T>> items;
  final ValueChanged<T>? onChanged;

  /// Localized note under the chosen option, such as a scope reminder.
  final String? helper;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null && items.isNotEmpty;
    final selection = items.where((item) => item.value == value).firstOrNull;
    final colors = Theme.of(context).colorScheme;
    final beside = selection != null && InkSettingsValue.fits(context);
    return ListTile(
      enabled: enabled,
      minTileHeight: InkoraLayout.touchTargetOf(context),
      contentPadding: EdgeInsets.zero,
      leading: icon == null ? null : InkSettingsIcon(icon!),
      title: Text(title),
      trailing: beside ? InkSettingsValue(child: selection.child) : null,
      subtitle: beside && helper == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (selection != null && !beside) selection.child,
                if (helper != null)
                  Text(
                    helper!,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
              ],
            ),
      onTap: enabled
          ? () async {
              final result = await showInkMenu<T>(
                context,
                items: items,
                selected: value,
                label: title,
              );
              if (result != null) onChanged!(result);
            }
          : null,
    );
  }
}

class _InkDropdownRoute<T extends Object> extends PopupRoute<T> {
  _InkDropdownRoute({
    required this.anchor,
    required this.items,
    required this.selected,
    required this.label,
    required this.dismissLabel,
    required this.themes,
    required this.reduceMotion,
  }) : super(
         requestFocus: true,
         directionalTraversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
       );

  final Rect Function() anchor;
  final List<InkDropdownOption<T>> items;
  final T? selected;
  final String label;
  final String dismissLabel;
  final CapturedThemes themes;
  final bool reduceMotion;

  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => true;
  @override
  String get barrierLabel => dismissLabel;
  @override
  Duration get transitionDuration =>
      reduceMotion ? Duration.zero : InkoraMotion.tab;
  @override
  Duration get reverseTransitionDuration =>
      reduceMotion ? Duration.zero : const Duration(milliseconds: 100);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final padding = MediaQuery.paddingOf(context);
    final insets = MediaQuery.viewInsetsOf(context);
    return themes.wrap(
      CustomSingleChildLayout(
        delegate: _InkDropdownLayout(
          anchor: anchor(),
          direction: Directionality.of(context),
          margins: EdgeInsets.fromLTRB(
            math.max(padding.left, insets.left) + InkSpace.sm,
            math.max(padding.top, insets.top) + InkSpace.sm,
            math.max(padding.right, insets.right) + InkSpace.sm,
            math.max(padding.bottom, insets.bottom) + InkSpace.sm,
          ),
        ),
        child: _InkDropdownMenu<T>(
          items: items,
          selected: selected,
          label: label,
        ),
      ),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => reduceMotion
      ? child
      : FadeTransition(
          opacity: animation.drive(CurveTween(curve: Curves.easeOut)),
          child: child,
        );
}

class _InkDropdownLayout extends SingleChildLayoutDelegate {
  const _InkDropdownLayout({
    required this.anchor,
    required this.direction,
    required this.margins,
  });

  final Rect anchor;
  final TextDirection direction;
  final EdgeInsets margins;
  static const _gap = InkSpace.xs;

  double _above(Size size) =>
      anchor.top.clamp(
        margins.top,
        math.max(margins.top, size.height - margins.bottom),
      ) -
      margins.top -
      _gap;
  double _below(Size size) =>
      size.height -
      margins.bottom -
      math.max(anchor.bottom, margins.top) -
      _gap;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final size = constraints.biggest;
    final width = math.min(
      math.max(0.0, size.width - margins.horizontal),
      anchor.width.clamp(224.0, 360.0),
    );
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight: math.max(
        0.0,
        math.min(360.0, math.max(_above(size), _below(size))),
      ),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final below = _below(size);
    final placeBelow = below >= childSize.height || below >= _above(size);
    final left = direction == TextDirection.ltr
        ? anchor.left
        : anchor.right - childSize.width;
    return Offset(
      left.clamp(
        margins.left,
        math.max(margins.left, size.width - margins.right - childSize.width),
      ),
      (placeBelow ? anchor.bottom + _gap : anchor.top - _gap - childSize.height)
          .clamp(
            margins.top,
            math.max(
              margins.top,
              size.height - margins.bottom - childSize.height,
            ),
          ),
    );
  }

  @override
  bool shouldRelayout(_InkDropdownLayout oldDelegate) =>
      oldDelegate.anchor != anchor ||
      oldDelegate.direction != direction ||
      oldDelegate.margins != margins;
}

class _InkDropdownMenu<T extends Object> extends StatefulWidget {
  const _InkDropdownMenu({
    required this.items,
    required this.selected,
    required this.label,
  });

  final List<InkDropdownOption<T>> items;
  final T? selected;
  final String label;

  @override
  State<_InkDropdownMenu<T>> createState() => _InkDropdownMenuState<T>();
}

class _InkDropdownMenuState<T extends Object>
    extends State<_InkDropdownMenu<T>> {
  final _initialRow = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _initialRow.currentContext;
      if (row != null) Scrollable.ensureVisible(row, alignment: .5);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final menuTheme = PopupMenuTheme.of(context);
    final initial = widget.items.indexWhere(
      (item) => item.value == widget.selected,
    );

    return Semantics(
      role: SemanticsRole.menu,
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: widget.label,
      child: Material(
        color: menuTheme.color ?? colors.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        // The shared menu shape lives in the theme, like every other menu.
        shape:
            menuTheme.shape ??
            RoundedRectangleBorder(
              borderRadius: InkRadius.medium,
              side: BorderSide(color: colors.outlineVariant),
            ),
        clipBehavior: Clip.antiAlias,
        child: Shortcuts(
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.arrowDown):
                DirectionalFocusIntent(TraversalDirection.down),
            SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(
              TraversalDirection.up,
            ),
          },
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(InkSpace.xs),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, item) in widget.items.indexed)
                  Semantics(
                    key: item.key,
                    role: SemanticsRole.menuItem,
                    selected: index == initial,
                    child: Material(
                      color: index == initial
                          ? colors.secondaryContainer
                          : Colors.transparent,
                      borderRadius: InkRadius.small,
                      child: InkWell(
                        key: index == math.max(0, initial) ? _initialRow : null,
                        autofocus: index == math.max(0, initial),
                        borderRadius: InkRadius.small,
                        onTap: () => Navigator.pop(context, item.value),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight: kMinInteractiveDimension,
                          ),
                          child: Padding(
                            padding: const EdgeInsetsDirectional.fromSTEB(
                              InkSpace.md,
                              InkSpace.sm,
                              InkSpace.md,
                              InkSpace.sm,
                            ),
                            child: DefaultTextStyle(
                              style: theme.textTheme.bodyMedium!.copyWith(
                                color: index == initial
                                    ? colors.onSecondaryContainer
                                    : colors.onSurface,
                              ),
                              child: Row(
                                children: [
                                  Expanded(child: item.child),
                                  const SizedBox(width: InkSpace.sm),
                                  SizedBox(
                                    width: 20,
                                    child: index == initial
                                        ? Icon(
                                            InkIcons.check,
                                            size: 20,
                                            color: colors.onSecondaryContainer,
                                          )
                                        : null,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
