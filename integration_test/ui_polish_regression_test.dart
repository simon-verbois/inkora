import '../test/app/transition_surface_widget_test.dart' as transitions;
import '../test/app/ui_test.dart' as ui;
import 'support/ui_fixture_binding.dart';

void main() {
  UiFixtureIntegrationBinding();
  ui.registerCatalogueRetentionTest();
  transitions.main();
}
