import '../test/app/predictive_back_widget_test.dart' as predictive;
import '../test/reader/presentation/quality_scope_widget_test.dart' as reset;
import '../test/reader/presentation/reader_settings_sections_test.dart' as tabs;
import '../test/reader/presentation/webtoon_quality_sheet_test.dart' as webtoon;
import 'support/reader_settings_capture.dart';
import 'support/ui_fixture_binding.dart';

void main() {
  UiFixtureIntegrationBinding();
  tabs.main();
  webtoon.main();
  reset.main();
  predictive.main();
  registerSettingsCaptures();
}
