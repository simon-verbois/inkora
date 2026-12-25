import 'package:material_ui/material_ui.dart';

import '../../../app/widgets/ink_nested_back_scope.dart';
import '../../../app/widgets/inkora_shell.dart';
import 'settings_adaptive_layout.dart';

/// The Settings route: its page and the pages it opens slide together as one
/// destination, so Back reveals Home around them.
class SettingsWorkspace extends StatelessWidget {
  const SettingsWorkspace({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => InkNestedBackScope(
    child: InkoraShell.destinationBody(
      context,
      ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: SettingsPaneScope(wide: false, child: child),
      ),
    ),
  );
}
