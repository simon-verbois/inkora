import 'package:inkora/app/widgets/ink_bottom_bar.dart';
import 'package:material_ui/material_ui.dart';

/// Hosts a page the way the shell does for the bottom bar: a controller the
/// page registers its actions with, and the round actions drawn below it.
/// For tests that mount a destination without the whole shell.
class InkBottomBarTestHost extends StatefulWidget {
  const InkBottomBarTestHost({super.key, required this.child});
  final Widget child;

  @override
  State<InkBottomBarTestHost> createState() => _InkBottomBarTestHostState();
}

class _InkBottomBarTestHostState extends State<InkBottomBarTestHost> {
  final _controller = InkBottomBarController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InkBottomBarScope(
    controller: _controller,
    reserve: 0,
    floating: true,
    child: Column(
      children: [
        Expanded(child: widget.child),
        ListenableBuilder(
          listenable: _controller,
          builder: (context, _) =>
              InkBottomBarActionsRow(actions: _controller.actions),
        ),
      ],
    ),
  );
}
