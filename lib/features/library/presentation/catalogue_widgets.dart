import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../application/catalogue_providers.dart';
import '../application/cover_providers.dart';
import '../domain/catalogue.dart';
import 'book_cover.dart';
import 'catalogue_presentation.dart';

export 'catalogue_presentation.dart';

/// Refresh metadata/progress and conditionally validate currently displayed art.
Future<void> refreshCatalogue(WidgetRef ref) async {
  await Future.wait<void>([
    ref.read(catalogueRepositoryProvider.future).then((repository) async {
      await repository?.refresh();
    }),
    ref.read(resumeRepositoryProvider.future).then((repository) async {
      await repository?.refresh(force: true);
    }),
    ref.read(homeShelfRepositoryProvider.future).then((repository) async {
      await repository?.refresh(force: true);
    }),
    ref
        .read(coverRepositoryProvider.future)
        .then((repository) async {
          await repository?.revalidateActive();
        })
        .catchError((Object _) {
          // Best-effort artwork initialization must not block metadata refresh.
        }),
  ]);
}

class CatalogueRefreshStatus extends ConsumerWidget {
  const CatalogueRefreshStatus({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(catalogueRefreshProvider);
    if (status.hasError) {
      return const LText('Local catalogue could not be opened.');
    }
    final value = status.asData?.value;
    // Subscribe to the count query only while a status message is shown.
    if (value?.message == null) return const SizedBox.shrink();
    final hasSavedItems =
        ref.watch(
          catalogueOverviewProvider.select(
            (overview) =>
                overview.asData?.value.values.any((count) => count > 0),
          ),
        ) ??
        false;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: LText(
                "{0}{1}",
                arguments: [
                  context.tr(value!.message!),
                  hasSavedItems
                      ? ' ${context.tr('Saved catalogue remains available.')}'
                      : '',
                ],
              ),
            ),
          ),
          TextButton(
            onPressed: () => refreshCatalogue(ref),
            child: const LText('Retry'),
          ),
        ],
      ),
    );
  }
}

class CatalogueItemTile extends StatelessWidget {
  const CatalogueItemTile({
    required this.item,
    this.onOpen,
    this.trailing,
    this.coverItem,
    super.key,
  });
  final CatalogueItem item;
  final CatalogueItem? coverItem;
  final ValueChanged<CatalogueItem>? onOpen;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        key: ValueKey('${item.kind.name}:${item.id}'),
        leading:
            item.kind == CatalogueKind.book || item.kind == CatalogueKind.series
            ? BookCover(item: coverItem ?? item, width: 32)
            : Icon(item.canOpen ? catalogueIcon(item.kind) : InkIcons.prohibit),
        title: Text(item.title),
        subtitle: Text(catalogueDescription(item, context: context)),
        trailing:
            trailing ?? (item.canOpen ? const Icon(InkIcons.caretRight) : null),
        enabled: item.canOpen,
        onTap: item.canOpen
            ? () => onOpen == null
                  ? openCatalogueItem(context, item)
                  : onOpen!(item)
            : null,
      ),
    );
  }
}

/// A flat match row of the search card: cover, title and description between
/// the card's hairlines, with no card of its own.
class CatalogueSearchRow extends StatelessWidget {
  const CatalogueSearchRow({required this.item, super.key});
  final CatalogueItem item;
  @override
  Widget build(BuildContext context) => ListTile(
    key: ValueKey('${item.kind.name}:${item.id}'),
    contentPadding: const EdgeInsetsDirectional.symmetric(
      horizontal: InkSpace.lg,
      vertical: InkSpace.xs,
    ),
    leading: BookCover(item: item, width: 40),
    title: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis),
    subtitle: Text(
      catalogueDescription(item, context: context),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    enabled: item.canOpen,
    onTap: item.canOpen ? () => openCatalogueItem(context, item) : null,
  );
}

/// Shared title and hairline above the vertical cover grids.
class CatalogueSectionHeading extends StatelessWidget {
  const CatalogueSectionHeading({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      InkSpace.lg,
      InkSpace.md,
      InkSpace.lg,
      0,
    ),
    child: LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: (constraints.maxWidth - 2 * InkSpace.md).clamp(
                0,
                constraints.maxWidth,
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: LText(
                title,
                maxLines: 1,
                softWrap: false,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ),
          const SizedBox(width: InkSpace.md),
          const Expanded(child: Divider()),
        ],
      ),
    ),
  );
}
