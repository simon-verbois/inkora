import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_dropdown.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../library/domain/catalogue.dart';
import '../application/ui_preferences_provider.dart';
import '../domain/ui_preferences.dart';

/// The order library lists open in. A list keeps a sort picked from its
/// filters until it closes; the next one opens in this order again.
class LibrarySortSetting extends ConsumerWidget {
  const LibrarySortSetting({super.key});

  static String label(CatalogueSort sort) => switch (sort) {
    CatalogueSort.title => 'Title A–Z',
    CatalogueSort.titleDescending => 'Title Z–A',
    CatalogueSort.recentlyUpdated => 'Recently updated',
    CatalogueSort.sequence => 'Book number',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preferences = ref.watch(uiPreferencesProvider);
    final sort =
        preferences.asData?.value.defaultCatalogueSort ?? CatalogueSort.title;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkDropdown<CatalogueSort>(
          key: const Key('default-catalogue-sort'),
          value: sort,
          decoration: InputDecoration(labelText: context.tr('Default sort')),
          items: [
            for (final choice in UiPreferences.catalogueSortChoices)
              InkDropdownOption(value: choice, child: LText(label(choice))),
          ],
          onChanged: !preferences.hasValue
              ? null
              : (value) async {
                  try {
                    await (await ref.read(uiPreferencesStoreProvider)).update(
                      (current) =>
                          current.copyWith(defaultCatalogueSort: value),
                    );
                  } catch (_) {
                    if (context.mounted) {
                      notifyInk(
                        context,
                        'Unable to save appearance settings. Try again.',
                      );
                    }
                  }
                },
        ),
        const SizedBox(height: InkSpace.sm),
        const LText(
          'Libraries open in this order. You can still sort a list from its filters.',
        ),
      ],
    );
  }
}
