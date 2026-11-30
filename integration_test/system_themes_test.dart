import '../test/features/settings/appearance_layout_widget_test.dart'
    as palettes;
import '../test/features/settings/system_themes_widget_test.dart' as system;
import 'support/ui_fixture_binding.dart';

void main() {
  UiFixtureIntegrationBinding();
  system.main();
  palettes.main();
}
