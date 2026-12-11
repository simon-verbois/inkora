import 'package:material_ui/material_ui.dart';

/// Wraps a page that hosts a nested navigator and tells the page's own route
/// whether that navigator wants to handle Back (an open search overlay, a
/// pushed sub-page, a menu).
///
/// Without it the outer route knows nothing of the inner one:
///  * its predictive Back gesture stays enabled and closes the whole page
///    while an overlay inside it is open, and
///  * any [PopScope] of the outer route mounting or unmounting makes Flutter
///    tell Android that the app no longer handles Back, so Back leaves the app.
///
/// Mirroring the inner answer on the outer route fixes both; a system Back
/// still reaches the inner navigator first, so this scope is never asked to
/// pop in its place.
class InkNestedBackScope extends StatefulWidget {
  const InkNestedBackScope({super.key, required this.child});
  final Widget child;

  @override
  State<InkNestedBackScope> createState() => _InkNestedBackScopeState();
}

class _InkNestedBackScopeState extends State<InkNestedBackScope> {
  bool _innerHandlesBack = false;

  bool _onNavigation(NavigationNotification notification) {
    final handles = notification.canHandlePop;
    if (handles != _innerHandlesBack) {
      // Notifications arrive after the frame: rebuild for the next one.
      setState(() => _innerHandlesBack = handles);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<NavigationNotification>(
        onNotification: _onNavigation,
        child: PopScope(canPop: !_innerHandlesBack, child: widget.child),
      );
}
