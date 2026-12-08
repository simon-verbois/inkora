import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../settings/application/ui_preferences_provider.dart';
import '../application/website_icon_providers.dart';
import '../data/website_icon_repository.dart';
import '../domain/catalogue.dart';
import '../domain/catalogue_metadata.dart';
import '../domain/info_card.dart';
import 'catalogue_detail_widgets.dart' show humanizeMetadata;
import 'catalogue_link_button.dart';
import 'info_card.dart';
import 'series_about.dart';

/// "About" content of a book, built like the series page: genre chips, the
/// information card the user configured (the websites among its possible
/// cells), then the synopsis and a button opening the publication details the
/// card does not show. Empty parts disappear.
class BookAbout extends ConsumerWidget {
  const BookAbout({super.key, required this.item});
  final CatalogueItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(
      uiPreferencesProvider.select(
        (value) => value.asData?.value.bookInfoCard ?? InfoCardConfig.book,
      ),
    );
    final metadata = item.metadata;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (metadata.genres.isNotEmpty) ...[
          GenreRow(
            key: const Key('book-genres'),
            genres: metadata.genres,
            onTap: (genre) =>
                openGenre(context, genre, kind: CatalogueKind.book),
          ),
          const SizedBox(height: InkSpace.sm),
        ],
        InfoCard(key: const Key('book-key-facts'), item: item, config: config),
        if (item.summary.isNotEmpty)
          SeriesSynopsis(key: ValueKey(item.id), summary: item.summary),
        BookDetailsButton(item: item, shown: config.facts.toSet()),
      ],
    );
  }
}

/// The book's websites as a row of logos; a tap asks before opening the
/// site, and long press or screen readers give its name.
class WebsiteIcons extends StatelessWidget {
  const WebsiteIcons({super.key, required this.links});
  final List<CatalogueLink> links;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: InkSpace.sm,
      vertical: InkSpace.xs,
    ),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Wrap(
        children: [for (final link in links) WebsiteIcon(link: link)],
      ),
    ),
  );
}

/// One website: its bare 32 dp logo (soft corners, no circle) in a 56 dp touch
/// target.
/// Known sites use their bundled logo; for any other https site the logo is
/// fetched once from the site itself and kept in the cache directory.
class WebsiteIcon extends ConsumerWidget {
  const WebsiteIcon({super.key, required this.link});
  final CatalogueLink link;

  /// Edge of the logo, drawn bare (no circle or frame) with soft corners.
  static const logoSize = 32.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bundled = bundledWebsiteIcon(link.url);
    final host = bundled == null
        ? WebsiteIconRepository.hostOf(link.url)
        : null;
    final fetched = host == null
        ? null
        : ref.watch(websiteIconProvider(host)).asData?.value;
    final globe = Icon(
      InkIcons.globe,
      size: logoSize - 2,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final Widget logo = bundled != null
        ? Image.asset(
            'assets/websites/$bundled.png',
            width: logoSize,
            height: logoSize,
            cacheWidth: 96,
            cacheHeight: 96,
            filterQuality: FilterQuality.high,
          )
        : fetched != null
        ? Image.memory(
            fetched,
            width: logoSize,
            height: logoSize,
            cacheWidth: 96,
            cacheHeight: 96,
            filterQuality: FilterQuality.high,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => globe,
          )
        : globe;
    final name = link.label.isEmpty ? context.tr('Reference') : link.label;
    return Tooltip(
      message: name,
      child: Semantics(
        button: true,
        label: name,
        excludeSemantics: true,
        child: InkResponse(
          key: ValueKey('catalogue-link-${link.url}'),
          onTap: () => openExternalLink(context, link.url),
          radius: 28,
          child: SizedBox.square(
            dimension: InkoraLayout.touchTarget + InkSpace.sm,
            child: Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(logoSize / 4),
                child: SizedBox.square(
                  dimension: logoSize,
                  child: Center(child: logo),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A detail line: the label, then either text or a widget.
typedef _Row = ({String label, String? value, bool translated, Widget? widget});

/// The publication details the card does not show: every other fact the book
/// has, the credits beyond writer and artist, and the websites. They open from
/// a button instead of taking room on the page.
class BookDetailsButton extends StatelessWidget {
  const BookDetailsButton({super.key, required this.item, required this.shown});
  final CatalogueItem item;

  /// The facts already in the card.
  final Set<InfoFact> shown;

  CatalogueMetadata get metadata => item.metadata;

  List<_Row> _rows(AppStrings strings) {
    final rows = <_Row>[];
    for (final fact in InfoFact.forKind(CatalogueKind.book)) {
      // The writer is the byline; the websites come last.
      if (fact == InfoFact.none ||
          fact == InfoFact.writer ||
          fact == InfoFact.websites ||
          shown.contains(fact)) {
        continue;
      }
      final value = infoValue(strings, item, fact);
      if (value != null) {
        rows.add((
          label: value.label,
          value: value.value,
          translated: value.translated,
          widget: null,
        ));
      }
    }
    // Credits that are neither the byline nor a fact of their own.
    final byline = bylineNames(metadata).toSet();
    final roles = <String, Set<String>>{};
    for (final author in metadata.authors) {
      final role = author.role.toLowerCase();
      if (role == 'writer' || role == 'penciller') continue;
      roles.putIfAbsent(author.role, () => {}).add(author.name);
    }
    final credits = [
      for (final role in roles.entries)
        if (!byline.containsAll(role.value))
          (
            label: role.key.isEmpty ? 'Authors' : humanizeMetadata(role.key),
            value: role.value.join(', '),
            translated: false,
            widget: null,
          ),
    ];
    rows.insertAll(
      rows.indexWhere((row) => row.label == 'Language').clamp(0, rows.length),
      credits,
    );
    if (metadata.links.isNotEmpty && !shown.contains(InfoFact.websites)) {
      rows.add((
        label: infoFactLabel(InfoFact.websites),
        value: null,
        translated: false,
        widget: WebsiteIcons(links: metadata.links),
      ));
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows(AppStrings.of(context));
    if (rows.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: InkSpace.lg),
      child: TextButton(
        key: const Key('book-details-button'),
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(
            horizontal: InkSpace.md,
            vertical: InkSpace.md,
          ),
          minimumSize: const Size(0, 48),
          alignment: AlignmentDirectional.centerStart,
          backgroundColor: theme.colorScheme.surfaceContainer,
          shape: const RoundedRectangleBorder(borderRadius: InkRadius.medium),
        ),
        onPressed: () => showInkSheet<void>(
          context: context,
          title: 'Publication details',
          scrollable: true,
          heightFactor: rows.length > 4 ? .6 : .4,
          child: Padding(
            key: const Key('book-details-sheet'),
            padding: EdgeInsets.fromLTRB(
              InkSpace.lg,
              0,
              InkSpace.lg,
              InkSpace.lg + MediaQuery.paddingOf(context).bottom,
            ),
            child: Column(
              children: [for (final row in rows) _DetailRow(row: row)],
            ),
          ),
        ),
        child: Row(
          children: [
            const ExcludeSemantics(child: Icon(InkIcons.info, size: 24)),
            const SizedBox(width: InkSpace.md),
            const Expanded(child: LText('Publication details')),
            const SizedBox(width: InkSpace.sm),
            const ExcludeSemantics(child: Icon(InkIcons.caretRight, size: 18)),
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.row});
  final _Row row;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final label = LText(
      row.label,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
    final value =
        row.widget ??
        (row.translated
            ? LText(row.value!, style: theme.textTheme.bodyMedium)
            : Text(row.value!, style: theme.textTheme.bodyMedium));
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: InkSpace.sm),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 320 || scale > 1.3) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [label, const SizedBox(height: 2), value],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 2, child: label),
                const SizedBox(width: InkSpace.md),
                Expanded(flex: 3, child: value),
              ],
            );
          },
        ),
      ),
    );
  }
}
