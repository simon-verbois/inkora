import 'package:flutter/material.dart';

import '../icons/inkora_icons.dart';
import '../l10n/app_strings.dart';
import '../theme/inkora_theme.dart';

/// Local search starts as an icon and expands with keyboard focus. Its owner
/// keeps the debounced query; opening/closing affects only this control.
class InkSearchField extends StatefulWidget {
  const InkSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    required this.onClear,
    this.showPrefixIcon = true,
    this.expandedWidth = 280,
    this.leadingActions = const [],
    this.coverActions = false,
  });
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final bool showPrefixIcon;
  final double expandedWidth;
  final List<Widget> leadingActions;
  final bool coverActions;

  @override
  State<InkSearchField> createState() => _InkSearchFieldState();
}

class _InkSearchFieldState extends State<InkSearchField> {
  final _focus = FocusNode();
  final _triggerFocus = FocusNode();
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _open = widget.controller.text.isNotEmpty;
  }

  @override
  void dispose() {
    _focus.dispose();
    _triggerFocus.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_open) {
      _focus.unfocus();
      widget.onClear();
    }
    setState(() => _open = !_open);
    final opening = _open;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _open != opening) return;
      final target = opening ? _focus : _triggerFocus;
      if (target.context != null) target.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final child = !_open
        ? IconButton(
            key: const Key('open-search'),
            focusNode: _triggerFocus,
            tooltip: context.tr(widget.hint),
            onPressed: _toggle,
            icon: const Icon(InkIcons.magnifyingGlass),
          )
        : SizedBox(
            width: widget.expandedWidth,
            child: ListenableBuilder(
              listenable: _focus,
              builder: (context, child) => Stack(
                children: [
                  Positioned.fill(
                    top:
                        (InkoraLayout.touchTarget -
                            InkoraLayout.controlHeight) /
                        2,
                    bottom:
                        (InkoraLayout.touchTarget -
                            InkoraLayout.controlHeight) /
                        2,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Theme.of(context).inputDecorationTheme.fillColor,
                        borderRadius: InkRadius.large,
                        border: Border.all(
                          color: _focus.hasFocus
                              ? Theme.of(context).colorScheme.primary
                              : InkoraColors.of(context).border,
                          width: _focus.hasFocus ? 2 : 1,
                        ),
                      ),
                    ),
                  ),
                  child!,
                ],
              ),
              child: TextField(
                key: const Key('expanded-search'),
                controller: widget.controller,
                focusNode: _focus,
                textAlignVertical: TextAlignVertical.center,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  constraints: const BoxConstraints(
                    minHeight: InkoraLayout.touchTarget,
                  ),
                  hintText: context.tr(widget.hint),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: InkSpace.lg,
                  ),
                  prefixIcon: widget.showPrefixIcon
                      ? const Icon(InkIcons.magnifyingGlass, size: 18)
                      : null,
                  suffixIcon: IconButton(
                    tooltip: context.tr('Clear search'),
                    onPressed: _toggle,
                    icon: const Icon(InkIcons.x, size: 18),
                  ),
                ),
                onChanged: widget.onChanged,
              ),
            ),
          );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Keep the actions mounted across search/rotation, but remove covered
        // controls from painting, hit testing and accessibility traversal.
        for (final action in widget.leadingActions)
          Offstage(
            offstage: _open && widget.coverActions,
            child: ExcludeFocus(
              excluding: _open && widget.coverActions,
              child: action,
            ),
          ),
        Flexible(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            widthFactor: 1,
            child: MediaQuery.disableAnimationsOf(context)
                ? child
                : AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    alignment: AlignmentDirectional.centerEnd,
                    child: child,
                  ),
          ),
        ),
      ],
    );
  }
}

/// Search in a screen header, bounded to leave room for its title on phones.
/// The expanded field takes the place of [actions] in both orientations.
class InkHeaderSearch extends StatelessWidget {
  const InkHeaderSearch({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    required this.onClear,
    this.compact = false,
    this.actions = const [],
  });
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final bool compact;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    final landscape = window.width > window.height;
    final maxWidth = (window.width - 180).clamp(48.0, 640.0);
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: InkSpace.sm),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: landscape
              ? maxWidth.clamp(
                  (actions.length + 1) * InkoraLayout.touchTarget,
                  double.infinity,
                )
              : (window.width - 180).clamp(48.0, 280.0) +
                    actions.length * InkoraLayout.touchTarget,
        ),
        child: InkSearchField(
          controller: controller,
          hint: hint,
          onChanged: onChanged,
          onClear: onClear,
          showPrefixIcon: !compact,
          expandedWidth: landscape ? maxWidth : 280,
          leadingActions: actions,
          coverActions: true,
        ),
      ),
    );
  }
}
