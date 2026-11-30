import 'dart:convert';

import 'package:flutter_readium/flutter_readium.dart'
    show Locations, Locator, LocatorText;

/// Resource name of the single-file PDF publication.
const ebookPdfHref = 'document.pdf';

/// Readium locator for a 1-based PDF [pageNumber].
Locator pdfPageLocator(int pageNumber, {String? highlight}) => Locator(
  href: ebookPdfHref,
  type: 'application/pdf',
  locations: Locations(position: pageNumber),
  text: highlight == null ? null : LocatorText(highlight: highlight),
);

/// Plain JSON copy of a Readium locator: nested maps and lists only, safe for
/// [EbookLocator] and worker isolates.
Map<String, dynamic> locatorJson(Locator locator) =>
    jsonDecode(jsonEncode(locator.toJson())) as Map<String, dynamic>;
