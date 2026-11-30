import '../test/app/predictive_back_widget_test.dart' as predictive;
import '../test/features/library/catalogue_detail_widget_test.dart' as details;
import '../test/features/library/presentation/ebook_titles_widget_test.dart'
    as ebooks;
import 'support/ui_fixture_binding.dart';

void main() {
  UiFixtureIntegrationBinding();
  details.main();
  predictive.main();
  ebooks.main();
}
