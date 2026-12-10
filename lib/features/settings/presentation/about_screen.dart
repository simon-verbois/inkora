import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import 'about_content.dart';
import 'settings_adaptive_layout.dart';

/// About Inkora, opened from the profile menu: version, changelog, guided setup,
/// licenses and support. A secondary page above Home, with the usual Back.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: const LText('About Inkora'),
    child: Builder(
      builder: (context) => ListView(
        padding: InkoraLayout.settingsPagePadding,
        children: const [AboutContent()],
      ),
    ),
  );
}
