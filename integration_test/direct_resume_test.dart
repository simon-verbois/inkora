import '../test/app/predictive_back_widget_test.dart' as predictive;
import '../test/features/library/presentation/ebook_titles_widget_test.dart'
    as ebooks;
import '../test/features/library/presentation/resume_carousel_test.dart'
    as resume;
import 'support/ui_fixture_binding.dart';

void main() {
  UiFixtureIntegrationBinding();
  resume.main();
  predictive.main();
  ebooks.main();
}
