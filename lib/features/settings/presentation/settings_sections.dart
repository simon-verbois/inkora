import 'package:flutter/widgets.dart';

import '../../../app/icons/inkora_icons.dart';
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

/// One settings page: its route [id], menu/page [title] (the page header uses
/// the same message), search [description], distinct [icon] and [group].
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
    this.icon,
    this.group, {
    this.keywords = '',
  });
  final String id;
  final String title;
  final String description;
  final IconData icon;
  final SettingsGroup group;
  final String keywords;
}

/// Shared navigation catalogue for the settings index, the wide sidebar and
/// search. Grouped in [SettingsGroup] order.
const settingsSections = [
  SettingsSection(
    'servers',
    'Servers and account',
    'Manage connections and choose your active server',
    InkIcons.hardDrives,
    SettingsGroup.account,
    keywords: 'server, sign in, login, API key, password, email, user, Komga, URL, connection, libraries to display',
  ),
  SettingsSection(
    'reading',
    'Reading profiles',
    'Profiles, direction and page layout',
    InkIcons.bookOpen,
    SettingsGroup.reading,
    keywords: 'profile, manga, comics, webtoon, ebook, direction, right to left, page layout, defaults, fit, zoom, library',
  ),
  SettingsSection(
    'reader',
    'Reader',
    'Screen, orientation and page turning',
    InkIcons.slidersHorizontal,
    SettingsGroup.reading,
    keywords: 'orientation, rotation, keep screen on, brightness, page turn animation, volume keys, fullscreen',
  ),
  SettingsSection(
    'gestures',
    'Gestures',
    'Swipe areas and system back edges',
    InkIcons.hand,
    SettingsGroup.reading,
    keywords: 'swipe, tap, tap zones, edges, back gesture, navigation, balanced, speed',
  ),
  SettingsSection(
    'quality',
    'Image quality',
    'Scaling, filters, sharpening, preloading',
    InkIcons.image,
    SettingsGroup.reading,
    keywords: 'scaling, upscaling, sharpening, filter, grayscale, sepia, invert, deepen blacks, preload, webtoon, cache, memory, resolution',
  ),
  SettingsSection(
    'appearance',
    'Appearance',
    'Theme and colours',
    InkIcons.palette,
    SettingsGroup.appearance,
    keywords: 'theme, dark, light, sepia, AMOLED, black, colours, palette, night, system',
  ),
  SettingsSection(
    'library-display',
    'Library display',
    'Grid or list, covers per row and information cards',
    InkIcons.squaresFour,
    SettingsGroup.appearance,
    keywords: 'libraries, layout, grid, list, covers, columns, home, series page, book page, information card, genres, writer, penciller, publisher, tags, websites, metadata',
  ),
  SettingsSection(
    'language',
    'Language',
    'App language',
    InkIcons.globe,
    SettingsGroup.appearance,
    keywords: 'language, locale, translation, system default',
  ),
  SettingsSection(
    'accessibility',
    'Accessibility',
    'Text size and reduced motion',
    InkIcons.personArmsSpread,
    SettingsGroup.appearance,
    keywords: 'text size, font, scale, reduce motion, animations, contrast, screen reader',
  ),
  SettingsSection(
    'downloads',
    'Downloads',
    'Storage and network',
    InkIcons.downloadSimple,
    SettingsGroup.data,
    keywords: 'storage, quota, cache, space, Wi-Fi, WiFi, cellular, mobile data, network, offline, sort, order, delete downloads',
  ),
  SettingsSection(
    'transfer',
    'Import / export',
    'Transfer settings and bookmarks',
    InkIcons.arrowsDownUp,
    SettingsGroup.data,
    keywords: 'import, export, backup, restore, file, bookmarks, JSON, migrate',
  ),
  SettingsSection(
    'diagnostics',
    'Diagnostics',
    'Private log for troubleshooting connections and downloads',
    InkIcons.list,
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
