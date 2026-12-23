import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_motion.dart';
import '../domain/catalogue.dart';

String catalogueLabel(CatalogueKind kind) => switch (kind) {
  CatalogueKind.library => 'Libraries',
  CatalogueKind.series => 'Series',
  CatalogueKind.book => 'Books',
  CatalogueKind.collection => 'Collections',
  CatalogueKind.readlist => 'Reading lists',
};
IconData catalogueIcon(CatalogueKind kind) => switch (kind) {
  CatalogueKind.library => InkIcons.books,
  CatalogueKind.series => InkIcons.list,
  CatalogueKind.book => InkIcons.bookOpen,
  CatalogueKind.collection => InkIcons.bookmarks,
  CatalogueKind.readlist => InkIcons.listChecks,
};

/// Browse actions keep their direct-reader behavior for raster books.
void openCatalogueItem(BuildContext context, CatalogueItem item) {
  if (!item.canOpen) return;
  if (item.kind == CatalogueKind.book && !item.isEbook) {
    openBookReader(context, item);
  } else {
    openCatalogueDetails(context, item);
  }
}

/// Explicit details links always open a detail page, including for raster volumes.
/// Reader-parent links stay on the reader's navigation stack.
void openCatalogueDetails(BuildContext context, CatalogueItem item) {
  if (!item.canOpen) return;
  final route = GoRouterState.of(context);
  if (route.name?.startsWith('reader-parent') == true) {
    final parent = route.pathParameters['id']!;
    if (item.kind == CatalogueKind.book && route.name == 'reader-parent') {
      context.pushNamed(
        'reader-parent-book',
        pathParameters: {'id': parent, 'bookId': item.id},
        queryParameters: route.uri.queryParameters,
      );
    } else {
      context.pushNamed(
        'reader-parent-catalogue-detail',
        pathParameters: {
          'id': parent,
          'kind': item.kind.name,
          'itemId': item.id,
        },
        queryParameters: route.uri.queryParameters,
      );
    }
    return;
  }
  context.pushNamed(
    'catalogue-detail',
    pathParameters: {'kind': item.kind.name, 'id': item.id},
  );
}

/// Explicit reading actions bypass book details, including offline and resume.
void openBookReader(BuildContext context, CatalogueItem item) {
  if (!item.canOpen) return;
  final route = GoRouterState.of(context);
  if (route.name?.startsWith('reader-parent') == true) {
    final router = GoRouter.of(context);
    final currentBook = route.uri.queryParameters['book'];
    if (!router.canPop()) {
      router.goNamed(
        'reader',
        pathParameters: {'id': item.id},
        extra: item.isEbook ? null : InkoraRouteMotion.slide,
      );
      return;
    }
    var retainedReader = false;
    Navigator.of(context, rootNavigator: true).popUntil((entry) {
      retainedReader =
          entry.settings.name == 'reader' ||
          entry.settings.name == 'series-reader';
      return retainedReader || entry.isFirst;
    });
    if (!retainedReader) {
      router.pushNamed(
        'reader',
        pathParameters: {'id': item.id},
        extra: item.isEbook ? null : InkoraRouteMotion.slide,
      );
    } else if (currentBook != item.id) {
      // Readium owns one publication: unwind every parent/browse/detail page
      // before replacing the retained reader, including repeated genre browsing.
      router.pushReplacementNamed(
        'reader',
        pathParameters: {'id': item.id},
        extra: item.isEbook ? null : InkoraRouteMotion.slide,
      );
    }
    return;
  }
  if (!item.isEbook && item.seriesId != null && item.seriesId!.isNotEmpty) {
    context.pushNamed(
      'series-reader',
      pathParameters: {
        'kind': 'series',
        'id': item.seriesId!,
        'bookId': item.id,
      },
    );
  } else {
    context.pushNamed(
      'reader',
      pathParameters: {'id': item.id},
      extra: item.isEbook ? null : InkoraRouteMotion.slide,
    );
  }
}

String catalogueDescription(CatalogueItem item, {BuildContext? context}) =>
    !item.canOpen
    ? context?.tr('Unavailable or removed') ?? 'Unavailable or removed'
    : item.isEbook
    ? (item.metadata.authors.isNotEmpty
          ? item.metadata.authors
                .map((author) => author.name)
                .toSet()
                .join(', ')
          : item.metadata.mediaType == 'application/pdf'
          ? 'PDF'
          : 'EPUB')
    : switch (item.kind) {
        CatalogueKind.book =>
          context == null
              ? '${item.pageCount} ${item.pageCount == 1 ? 'page' : 'pages'}'
              : AppStrings.of(context).quantity(item.pageCount, 'page'),
        CatalogueKind.series =>
          context == null
              ? '${item.itemCount} ${item.itemCount == 1 ? 'book' : 'books'}'
              : AppStrings.of(context).quantity(item.itemCount, 'book'),
        CatalogueKind.collection =>
          context == null
              ? '${item.itemCount} series'
              : AppStrings.of(context).quantity(item.itemCount, 'series'),
        CatalogueKind.readlist =>
          context == null
              ? '${item.itemCount} ${item.itemCount == 1 ? 'book' : 'books'}'
              : AppStrings.of(context).quantity(item.itemCount, 'book'),
        CatalogueKind.library => context?.tr('Library') ?? 'Library',
      };
