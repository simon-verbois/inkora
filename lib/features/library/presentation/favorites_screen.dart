import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_strings.dart';
import '../../../app/widgets/inkora_shell.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../settings/application/ui_preferences_provider.dart';
import '../../settings/domain/ui_preferences.dart';
import '../application/catalogue_providers.dart';
import 'catalogue_card.dart';
import 'catalogue_grid.dart';

class FavoritesScreen extends ConsumerWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final window = MediaQuery.sizeOf(context);
    final preferences = ref.watch(uiPreferencesProvider).asData?.value;
    final columns = (preferences ?? const UiPreferences()).homeColumnsFor(
      window.width,
      window.height,
    );
    final favorites = ref.watch(catalogueFavoritesProvider);
    return Scaffold(
      appBar: AppBar(
        title: const LText('Favorites'),
        automaticallyImplyLeading: false,
      ),
      body: InkoraShell.destinationBody(
        context,
        top: Theme.of(context).appBarTheme.toolbarHeight ?? kToolbarHeight,
        favorites.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => const InkEmptyState(
            icon: Icons.star_border_rounded,
            title: 'Catalogue unavailable',
          ),
          data: (items) => items.isEmpty
              ? const InkEmptyState(
                  icon: Icons.star_border_rounded,
                  title: 'No favorites yet',
                  message:
                      'Press and hold a cover to add it to your favorites.',
                )
              : CustomScrollView(
                  slivers: [
                    CatalogueGrid(
                      itemCount: items.length,
                      columns: columns,
                      artwork: items,
                      coverOnly: true,
                      itemBuilder: (_, index) =>
                          InkCoverTile(item: items[index], overlay: true),
                    ),
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: MediaQuery.paddingOf(context).bottom,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
