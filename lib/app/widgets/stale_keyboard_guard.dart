import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Ignores a keyboard inset that outlives its text field.
///
/// Returning to the app from another one can leave the platform's last
/// keyboard height in the view insets although the keyboard is gone, which
/// shrinks every page to the old keyboard's top edge and hides the bottom bar.
/// An inset that is still there after [grace] with no focused text field is
/// treated as stale and removed from the [MediaQuery] below.
class StaleKeyboardGuard extends StatefulWidget {
  const StaleKeyboardGuard({
    super.key,
    required this.child,
    this.grace = const Duration(milliseconds: 600),
  });

  final Widget child;

  /// How long the keyboard may stay without a focused text field (it takes
  /// a moment to slide away after a field is unfocused) before it is ignored.
  final Duration grace;

  @override
  State<StaleKeyboardGuard> createState() => _StaleKeyboardGuardState();
}

class _StaleKeyboardGuardState extends State<StaleKeyboardGuard> {
  Timer? _timer;
  bool _stale = false;
  bool _keyboard = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_evaluate);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_evaluate);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    _evaluate();
  }

  static bool get _typing =>
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<EditableText>() !=
      null;

  void _evaluate() {
    if (!_keyboard || _typing) {
      _timer?.cancel();
      _timer = null;
      if (_stale && mounted) setState(() => _stale = false);
      return;
    }
    if (_stale) return;
    _timer ??= Timer(widget.grace, () {
      _timer = null;
      if (mounted && _keyboard && !_typing) setState(() => _stale = true);
    });
  }

  @override
  Widget build(BuildContext context) => _stale && _keyboard
      ? MediaQuery.removeViewInsets(
          context: context,
          removeBottom: true,
          child: widget.child,
        )
      : widget.child;
}
