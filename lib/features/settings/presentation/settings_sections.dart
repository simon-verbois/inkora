import 'package:flutter/foundation.dart' show immutable;

import '../../../app/l10n/app_strings.dart';

/// The settings groups, in menu order.
enum SettingsGroup {
  account('Account'),
  reading('Reading'),
  appearance('Appearance and language'),
  data('Storage and data');

  const SettingsGroup(this.label);

  /// Source message of the group label.
  final String label;
}

/// One settings entry: its route [id], [title] (a page header uses the same
/// message), search [description] and [group].
///
/// A [page] entry opens its own page. Any other entry is a block of rows on
/// the main Settings page, which the search scrolls to; its route stays valid
/// for guided setup and old links.
///
/// [keywords] is one source message listing extra search words (comma
/// separated), so a query can find a setting by a word that is on its page but
/// not in its title. Localized like any other message.
@immutable
final class SettingsSection {
  const SettingsSection(
    this.id,
    this.title,
    this.description,
    this.group, {
    this.keywords = '',
    this.page = true,
  });
  final String id;
  final String title;
  final String description;
  final SettingsGroup group;
  final String keywords;
  final bool page;
}

/// Navigation catalogue of the settings page and its search, in
/// [SettingsGroup] order.
const settingsSections = [
  SettingsSection(
    'servers',
    'Servers and account',
    'Manage connections and choose your active server',
    SettingsGroup.account,
    keywords: 'server, sign in, login, API key, password, email, user, Komga, URL, connection, libraries to display',
  ),
  SettingsSection(
    'reading',
    'Reading profiles',
    'Profiles, direction and page layout',
    SettingsGroup.reading,
    keywords: 'profile, manga, comics, webtoon, ebook, direction, right to left, page layout, defaults, fit, zoom, library',
  ),
  SettingsSection(
    'reader',
    'Reader',
    'Screen, orientation and page turning',
    SettingsGroup.reading,
    keywords: 'orientation, rotation, keep screen on, brightness, volume keys, fullscreen',
    page: false,
  ),
  SettingsSection(
    'gestures',
    'Gestures',
    'Swipe areas and system back edges',
    SettingsGroup.reading,
    keywords: 'swipe, tap, tap zones, edges, back gesture, navigation, balanced, speed',
  ),
  SettingsSection(
    'quality',
    'Image quality',
    'Scaling, filters, sharpening, preloading',
    SettingsGroup.reading,
    keywords: 'scaling, upscaling, sharpening, filter, grayscale, sepia, invert, deepen blacks, preload, webtoon, cache, memory, resolution',
  ),
  SettingsSection(
    'appearance',
    'Appearance',
    'Theme and colours',
    SettingsGroup.appearance,
    keywords: 'theme, dark, light, sepia, AMOLED, black, colours, palette, night, system',
  ),
  SettingsSection(
    'library-display',
    'Library display',
    'Grid or list, covers per row and information cards',
    SettingsGroup.appearance,
    keywords: 'libraries, layout, grid, list, covers, columns, home, series page, book page, information card, genres, writer, penciller, publisher, tags, websites, metadata',
  ),
  SettingsSection(
    'language',
    'Language',
    'App language',
    SettingsGroup.appearance,
    keywords: 'language, locale, translation, system default',
    page: false,
  ),
  SettingsSection(
    'accessibility',
    'Accessibility',
    'Text size and reduced motion',
    SettingsGroup.appearance,
    keywords: 'text size, font, scale, reduce motion, animations, contrast, screen reader',
    page: false,
  ),
  SettingsSection(
    'downloads',
    'Downloads',
    'Storage and network',
    SettingsGroup.data,
    keywords: 'storage, quota, cache, space, Wi-Fi, WiFi, cellular, mobile data, network, offline, sort, order, delete downloads',
  ),
  SettingsSection(
    'transfer',
    'Import / export',
    'Transfer settings and bookmarks',
    SettingsGroup.data,
    keywords: 'import, export, backup, restore, file, bookmarks, JSON, migrate',
  ),
  SettingsSection(
    'diagnostics',
    'Diagnostics',
    'Private log for troubleshooting connections and downloads',
    SettingsGroup.data,
    keywords:
        'log, debug, troubleshooting, errors, support, share log, clear log',
  ),
];

/// Page title of a settings section id (falls back to Settings).
String settingsSectionTitle(String id) =>
    settingsSections.where((s) => s.id == id).firstOrNull?.title ?? 'Settings';

/// "Reading › Gestures": the location shown with a search result.
String settingsSectionPath(AppStrings strings, SettingsSection section) =>
    strings.text('{0} › {1}', [
      strings.text(section.group.label),
      strings.text(section.title),
    ]);

/// Sections whose localized title, group, description or keywords contain
/// [query] (already lower-cased and trimmed). An empty query matches
/// everything. Keywords also match in their English source, so universal
/// words such as "Wi-Fi" are found in any language.
List<SettingsSection> searchSettings(AppStrings strings, String query) => [
  for (final section in settingsSections)
    if (query.isEmpty ||
        [
          section.title,
          section.description,
          section.group.label,
          section.keywords,
        ].any((text) => strings.text(text).toLowerCase().contains(query)) ||
        section.keywords.toLowerCase().contains(query))
      section,
];
