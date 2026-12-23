import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../application/catalogue_providers.dart';
import '../domain/catalogue.dart';

const _libraryDrawerQuery = CatalogueQuery(
  kind: CatalogueKind.library,
  showUnavailable: false,
);

Future<void> openLibraryDrawer(
  BuildContext context, {
  ValueChanged<String>? onSelect,
}) async {
  final router = GoRouter.of(context);
  final path = router.routeInformationProvider.value.uri.pathSegments;
  final selected = path.length == 2 && path.first == 'library'
      ? path.last
      : null;
  final choice = await showInkSheet<String>(
    context: context,
    title: 'Libraries',
    heightFactor: .46,
    child: _LibraryChoices(selected: selected),
  );
  if (context.mounted && choice != null && choice != selected) {
    if (onSelect == null) {
      router.goNamed('library', pathParameters: {'id': choice});
    } else {
      onSelect(choice);
    }
  }
}

class _LibraryChoices extends ConsumerWidget {
  const _LibraryChoices({required this.selected});

  final String? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(catalogueFeedStateProvider(_libraryDrawerQuery));
    final state = snapshot.asData?.value;
    final items = state?.page.items ?? const <CatalogueItem>[];
    final feed = ref
        .read(catalogueFeedProvider(_libraryDrawerQuery))
        .asData
        ?.value;
    if (items.isEmpty) {
      if (snapshot.hasError || state?.error == true) {
        return const Center(child: LText('Saved libraries unavailable.'));
      }
      if (snapshot.isLoading || state?.loading == true) {
        return const Align(
          alignment: Alignment.topCenter,
          child: LinearProgressIndicator(),
        );
      }
      return const Center(child: LText('Nothing here yet'));
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.extentAfter < 160 && state?.error == false) {
          feed?.loadMore();
        }
        return false;
      },
      child: ListView.builder(
        itemCount: items.length + (state?.hasMore == true ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == items.length) {
            return state?.error == true
                ? TextButton(
                    onPressed: feed?.retry,
                    child: const LText('Retry'),
                  )
                : const LinearProgressIndicator();
          }
          final item = items[index];
          return ListTile(
            key: ValueKey('library-choice-${item.id}'),
            selected: item.id == selected,
            leading: Icon(
              item.id == selected ? InkIcons.checkCircle : InkIcons.books,
            ),
            title: Text(item.title),
            onTap: () => Navigator.pop(context, item.id),
          );
        },
      ),
    );
  }
}
