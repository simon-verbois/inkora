import 'dart:async';

import 'package:flutter_readium/flutter_readium.dart' show Locator, Publication;
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../app/icons/inkora_icons.dart';
import '../../app/widgets/inkora_widgets.dart';
import 'ebook_locators.dart';

/// Flattened contents: the EPUB table of contents, else the PDF outline.
Future<List<(String, Locator)>> ebookTocEntries(
  Publication? publication,
  PdfViewerController pdfController,
) async {
  final entries = <(String, Locator)>[];
  if (publication != null) {
    for (final link in publication.tocFlattened) {
      final locator = publication.locatorFromLink(link);
      if (locator != null) entries.add((link.title ?? link.href, locator));
    }
  } else if (pdfController.isReady) {
    void add(List<PdfOutlineNode> nodes) {
      for (final node in nodes) {
        if (node.dest != null) {
          entries.add((node.title, pdfPageLocator(node.dest!.pageNumber)));
        }
        add(node.children);
      }
    }

    add(await pdfController.document.loadOutline());
  }
  return entries;
}

/// Contents sheet; [onSelected] runs after the sheet starts closing.
Future<void> showEbookTocSheet(
  BuildContext context,
  List<(String, Locator)> entries,
  Future<void> Function(Locator locator) onSelected,
) {
  return showInkSheet<void>(
    context: context,
    title: 'Table of contents',
    heightFactor: .7,
    child: entries.isEmpty
        ? const SingleChildScrollView(
            child: InkEmptyState(
              icon: InkIcons.list,
              title: 'No table of contents available.',
            ),
          )
        : ListView.builder(
            itemCount: entries.length,
            itemBuilder: (context, i) => ListTile(
              title: Text(entries[i].$1),
              onTap: () {
                Navigator.pop(context);
                unawaited(onSelected(entries[i].$2));
              },
            ),
          ),
  );
}
