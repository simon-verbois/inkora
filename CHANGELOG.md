# Changelog

Changes are recorded in English. `## [Unreleased]` is the release placeholder:
add notes there as changes are made. The release script replaces it with the
new tag and date, then opens a new empty Unreleased section.

The entries under Development history describe implemented development
milestones, not published releases. Platform and reader performance acceptance
remain in progress.

## [Unreleased]

## [2026.53.6] - 2026-12-31

### Changed

- The project moved to a new GitHub address. Inkora 2026.53.5 and earlier cannot install this update by themselves: download it once from GitHub and install it.

## [2026.53.5] - 2026-12-30

### Changed

- The glass bars and floating buttons are easier to see: stronger blur, content
  behind them more dimmed, a brighter rim and soft inner sheen, bolder and
  larger labels in the bottom bar and bigger page titles.
- What scrolls under the bottom bar now fades out from just above it. The bar
  is the same clear glass on Settings as everywhere else.
- The README, website and store screenshots show the current app.

## [2026.53.4] - 2026-12-30

### Changed

- Settings have a new look matching the rest of the app: rows gathered in glass
  cards with icons, current choices shown at the end of each row, your account
  at the top and theme swatches. The bottom bar is frosted there so its labels
  stay readable.
- Glass is a bit more opaque, so labels and icons stay readable over busy
  covers.
- There are now just two themes, light and dark, plus following your device.
  If you used another theme, you get the light or dark one that matches it.

### Fixed

- On a series page, the artwork now scrolls all the way to the top of the screen
  instead of being cut by a solid band.
- The end of a long synopsis or volume list can now be scrolled above the
  reading button.

### Removed

- The series page no longer has Volumes and About tabs: the synopsis sits under
  the title (tap Show more to read it all), then the genres and the volumes.
- The configurable information tiles of series and book pages, and their
  settings. A book's details are still behind its Publication details button.

### Added

- A Glass effects switch in Appearance turns off blur, refraction and ambient
  light, to save battery and keep older devices smooth.

## [2026.53.3] - 2026-12-30

### Fixed

- The Home filters now glide up and fade out instead of disappearing at once,
  and a small wobble of your finger no longer brings them back and forth.
- The bottom bar now shows your covers through its glass, like the top buttons,
  instead of looking milky white.
- Content fades out more smoothly at the top and bottom edges, the same way at
  both ends.

## [2026.53.2] - 2026-12-30

### Changed

- New liquid glass look: the navigation bar, toolbars, floating buttons and
  panels float over your covers. High contrast keeps them solid, and reader
  controls are unchanged.
- A glass lens slides and stretches from one tab to the next, and you can drag
  it with your finger. Content fades out at the top and bottom of the screen, and the
  bar is smaller.
- Glass buttons swell and light up under your finger.
- On Android, the app asks for the screen's highest refresh rate.
- On phones, a series page opens on its cover filling the top of the screen,
  with Download volumes among the floating buttons.
- New app icon.

## [2026.53.1] - 2026-12-29

### Fixed

- Comic pages in AVIF are no longer refused as an invalid or unsupported page
  image; showing them relies on the decoder of Android 12 and later.

## [2026.52.16] - 2026-12-25

### Changed

- **Deepen blacks** is now on by default for pages without a saved choice.
  Anything you already switched on or off keeps its value.
- Creating a reading profile and confirming its deletion now use a dialog
  instead of a bottom sheet, so the name field is no longer hidden by the
  keyboard.

### Fixed

- The new upscaling "Method" labels and description showed in English in every
  other language. They are now translated, and the build checks that the
  generated translations are up to date.
- Several French settings descriptions were awkward or mistranslated (Deepen
  blacks, double-tap, image scaling, Webtoon memory, recommended preset).

## [2026.52.15] - 2026-12-25

### Added

- A new "Method" choice under Quality > Upscaling and sharpening, **Edge-adaptive
  (experimental)**. It steepens real edges toward their local extremes and leaves
  flat areas and low-contrast texture alone, for a crisper look on line art. It
  applies to pages and covers (not PDF or EPUB) and is off by default.
- Reading profiles are now templates. Manga, Comics, Webtoon and Ebooks ship
  with the app and cannot be changed or deleted; you can duplicate any profile
  or create your own, then use it for one or several libraries. A library picks
  its profile on its own page and follows every later change to that profile;
  its own settings, and those of its series and books, still come first.
  Deleting a profile returns its libraries to the app defaults. Your profiles
  are part of the settings export.

### Changed

- Upscaling and sharpening got a quality pass. "Image scaling: High quality" is
  no longer silently reduced to smooth whenever sharpening is on: the cubic
  (Catmull-Rom) interpolation is now done by the sharpening shader itself.
  Sharpening acts on luminance only, so colours and chroma noise are no longer
  amplified, its footprint follows the screen pixel grid instead of the source
  texel, and a soft threshold keeps JPEG block texture and noise from being
  boosted. Pages now keep their native resolution on tablets and dense screens:
  the decoded allowance per page is derived from the page slot (8 to 16 MiB)
  instead of a fixed 8 MiB.
- Settings is now one flat page, as in the Arche app: coloured section headings
  over plain rows. Keep screen on, orientation, brightness, tap edges, double-tap
  zoom, app language, text size, reduce motion, high contrast and larger touch
  targets are changed right there instead of on separate pages. Servers, reading
  profiles, image quality, gestures, appearance, library display, downloads,
  import / export and diagnostics keep their own page, and Gestures and
  Appearance show their current value. Search jumps to a setting on the page.
  The tablet sidebar is gone: tablets show the same centred page.

### Fixed

- Home now shows a series or book title edited on the server after a pull to
  refresh. The shelves only reacted when the list of entries changed, so a new
  title, book count or progress stayed hidden until the app restarted.

## [2026.52.14] - 2026-12-24

### Fixed

- A series page no longer lists or counts books that are gone from the server,
  such as chapters merged into volumes. Reading history keeps them.

## [2026.52.13] - 2026-12-24

### Changed

- On a series page, the series title fades into the top bar once the title in
  the page header has scrolled out of view.

## [2026.52.12] - 2026-12-24

### Fixed

- The reading progress bar on the Keep reading cards is clipped by the card's
  rounded corners instead of poking out below them.

## [2026.52.11] - 2026-12-24

### Changed

- The accent colour of the dark appearances is now the gold of the app icon
  (`#E9B774`), and the in-app wordmark uses the icon's gold foil gradient on
  dark appearances.
- The README follows the shared README template, and the website and its
  screenshots are refreshed with the wine-black and gold identity and the new
  cover badges.

## [2026.52.10] - 2026-12-24

### Changed

- The unread mark on covers is now a solid corner flag in the app colour (smaller on thumbnails) instead of a grey disc. A finished book is simply darkened, with no badge, wherever its cover is shown. The in-progress disc is removed: progress shows as the split bar on the cover.
- In a series' volume grid the in-progress bar is now the same two-segment bar as Continue reading, and phones show two columns of larger covers by default.

### Fixed

- Typing in the search card no longer filters the page behind it: Home or the library keeps its content and only the card lists the matches.

## [2026.52.9] - 2026-12-24

### Changed

- Search now matches titles only (title, name and alternate titles), ignoring case, accents and punctuation ("piece" finds "Pièce", "spiderman" finds "Spider-Man"). Summaries, tags, genres, authors and publishers are no longer searched, so short queries stop matching unrelated books. The catalogue refreshes its search index on the next sync.
- On series pages the scroll bar is thicker and its thumb can be dragged, so a series with hundreds of volumes is crossed in one gesture.
- On a series page, Download volumes moves from the top bar to the right of the reading-progress button, in the same round style.
- Series and ebook pages no longer repeat the title in the top bar; the page header already shows it.

### Fixed

- A keyboard height left over after returning to the app (for example from another app with the search open) no longer leaves the page cut off and hides the bottom bar.

## [2026.52.8] - 2026-12-24

### Removed

- The page-curl page-turn animation is removed from the manga/comic reader and the EPUB reader, together with the **Page turn animation** reading setting. Page turns now use the standard slide (immediate with Reduce motion).
- The library and series breadcrumb is removed from the book page.

### Changed

- New launcher icon: three gold-foiled book spines on a dark wine tile replace the book-and-quill artwork. The Android (adaptive and legacy), iOS, F-Droid and website icons are regenerated from the new master.
- The Inkora and Light appearances follow the new icon: wine-black surfaces with gold accents and buttons, and paper surfaces with bronze accents. The header wordmark is now tracked serif capitals instead of the script lettering, and the README wordmark images are redrawn to match.
- Full-screen reading now hides the Android status bar as well as the navigation bar; an edge swipe reveals them briefly. Show system navigation in the reader gestures keeps both visible.
- Home shows at most 10 entries in each server section (recently added, released, updated and read) instead of 20. Continue reading and Up next are not limited by this.
- The attached bottom bar is slimmer: about 58 dp instead of 73 dp, with a smaller selection pill and icons.
- The Home filters no longer scroll with the list: they hide when you scroll down, come back when you scroll up and always show at the top. Pull-to-refresh starts below them. They also sit slightly higher under the header.
- The guided setup no longer shows the "Make Inkora yours" title frame. The step counter and progress bar open the screen, which leaves room for the Back and Next buttons on the welcome step.
- Toolchain and dependencies updated to the latest stable: Flutter 3.50.4 / Dart 3.14.4, Android Gradle Plugin 9.3.1, Gradle 9.5.0, Kotlin 2.4.20, compile SDK 37, and every pub dependency including major releases (`flutter_readium` 0.10, `pdfrx` 3.8, Riverpod 3.5, Drift 2.36, `go_router` 18, `material_ui` 1.14). The PDF reader moves to pdfrx's `SequentialPagesLayout`.

### Fixed

- Fixed the page transition between Home, Offline and Settings: the top bar now slides together with its page, like the rest of the screen, instead of staying in place while the old page's bar slid out beneath it.
- Home's "Recently added books" now lists books by creation date, as Komga's web UI does, instead of by last modification, which put every book of a series whose metadata was refreshed ahead of newly added ones.
- Fix tapping the EPUB reader (Android) no longer showing or hiding the reading controls when tap-to-turn is off.

## [2026.52.7] - 2026-12-23

### Changed

- Rework Home around Komga's dashboard sections, with one chip per section
  under the toolbar (All, Keep reading, On deck, Recently released books,
  Recently added books, Recently added series, Recently updated series,
  Recently read books). The sections are cached for offline use. Home no longer
  lists the whole catalogue: a library page now shows its catalogue alone,
  without chips or a section title.
- Remove the Back button from Offline, now that it is a bottom bar destination.

## [2026.52.6] - 2026-12-23

### Fixed

- Slide between the bottom bar destinations in bar order, Settings included
  (it now slides in from the right and out to the left), and fade between two
  libraries instead of sliding.

## [2026.52.5] - 2026-12-23

### Changed

- Give the Settings pages, About and Servers the same toolbar as Home (Back at
  the top left, then the title). Toolbar titles shrink instead of being cut off
  with long translations or large text, and the bottom bar labels share one
  size. The Downloads page is titled like its bar entry (Offline).
- Give Downloads and History the same toolbar as Home, with Back at the top
  left. Filters and Search move to the top right of Downloads and Clear history
  to the top right of History, replacing the floating buttons.
- Show the Inkora wordmark logo in the Home toolbar, with a History button at
  the top right beside Search, and put Settings at the far right of the bottom
  bar.

### Fixed

- Translate the Reader description in the Settings index, which showed in
  English in every language.

### Removed

- Remove the floating search button on Settings. The index now has Home's
  toolbar with the title and the search at the top right.
- Remove the left navigation panel and the menu button at the top left of Home
  and of the detail pages. The bottom bar is the only navigation.

## [2026.52.4] - 2026-12-23

### Removed

- Remove local favorites, including the tab, detail stars and cover actions.

## [2026.52.3] - 2026-12-23

### Changed

- Place Libraries before Home in the bottom bar. Use the Libraries tab to
  choose a library and pull down on the catalogue to refresh it.
- Open comic volumes directly in the reader and keep detail pages for ebooks.
- Move the volume options into the series toolbar and simplify the series
  header and tab transitions. Hide the floating volume filter.

## [2026.52.2] - 2026-12-23

### Changed

- Use the Material bottom bar everywhere, with an expanding indicator and
  horizontal transitions between primary destinations.
- Use matching route and sheet timings, with horizontal transitions for
  image readers and reduced motion support.

### Fixed

- Keep Continue reading on one line and separate the two orange progress
  segments along the bottom of each cover.

## [2026.52.1] - 2026-12-23

### Changed

- Home shows Continue reading and the catalogue in vertical cover grids.
  Covers display titles and reading progress over the artwork.
- The bottom bar links to Home, Libraries, Offline and Favorites. The library
  drawer opens individual catalogues, and the side menu includes reading
  history and Settings.
- Series, volume, EPUB and PDF details use a fixed toolbar and keep the bottom
  navigation visible. On phones, series open on the volume list. Tablet
  layouts show the series information and volume list side by side.
- A volume row opens its details. The series' Resume action opens the reader
  directly, while View volume opens the selected volume's details.

### Added

- Save books and series to Favorites on this device for the current account.

## [2026.51.3] - 2026-12-18

### Fixed

- Resume an interrupted database upgrade without marking unchanged reading
  progress as newer than the Continue reading snapshot.
- Allow the GitHub updater to retry after local errors and keep download
  results and cancellation tied to the active transfer.

### Changed

- Run the host quality checks on Forgejo pull requests and pushes to main.

## [2026.51.2] - 2026-12-17

### Changed

- Settings subpages have a Back button, and the settings list uses less space
  between rows and above the bottom navigation.
- About pairs the app icon with the installed version and opens updates and
  release history in separate panels.

## [2026.51.1] - 2026-12-17

### Changed

- The reader no longer abbreviates pages as "p.". The page position above the slider reads "Page 169/184" ("Page 12–13/184" for a two-page spread), and the top bar now shows only the series title with the volume ("Volume 2") instead of repeating the page, which is shown just below. PDFs show the title alone at the top; EPUB keeps "Chapter · 42 %".
- The reader's wider page-pairing button illustrates both settings on four example pages: two spreads (1·2 and 3·4), or a middle spread (2·3) flanked by two muted single pages.

## [2026.50.12] - 2026-12-11

### Added

- The update download now runs in a foreground service with a progress notification (Cancel included), so it keeps going when you leave or swipe away the app. A notification says when the update is ready to install or could not be downloaded, and an interrupted download resumes where it stopped. Only the build published on GitHub declares the service and the notification permission; the permission is asked when the download starts and refusing it only hides the notifications.

## [2026.50.11] - 2026-12-11

### Fixed

- Back now closes the search overlay instead of leaving the app (Home) or Settings (Settings), for the button as well as the swipe gesture. Opening the keyboard hides the bottom bar, whose Back handler's removal made the app tell Android it no longer handled Back; and Settings' own route did not know its overlay wanted Back, so the gesture closed the page. Both now report what their pages handle.

## [2026.50.10] - 2026-12-10

### Changed

- The One UI bottom bar sits lower: its gap to the screen bottom is now the larger of the 16 dp margin and the system gesture area, instead of the two added together, so it rests just above the gesture handle. Pressing a destination no longer shows a grey halo around it; the selected pill is the only feedback.

## [2026.50.9] - 2026-12-10

### Changed

- Continue reading on Home now runs edge to edge: the cards keep the grid's size and line up with the page margins, but the neighbouring cards show through the margin on both the left and the right, so it is clear the row scrolls. The edge glow is removed.
- The page's main action always sits at the bottom right as a rounded square, with the secondary action round beside it. On Settings, where search is the only action, it now takes that place.

## [2026.50.8] - 2026-12-10

### Changed

- Continue reading on Home shows a soft glow on the right edge of the screen while more cards wait beyond it, so it is clear the row scrolls. The covers keep the grid's size, and the glow fades out at the end of the row.
- The navigation bar now stays on every Settings page (and About) instead of hiding there; Settings is highlighted in it.

## [2026.50.7] - 2026-12-10

### Changed

- The diagnostic log no longer records by default; turn it on in Settings > Diagnostics when you need to report a problem. An earlier choice to switch it off is kept.
- The top bar is gone from Home, Downloads, History and Settings, along with the fade behind it and the profile menu. Settings is back in the bottom bar, as its fourth destination, and About is the last row of Settings.
- Settings pages have no header, Back button or navigation bar any more: their title heads the page, and only the search button remains, at the bottom right.
- Search opens as a card at the top of the screen over a dimmed page (no blur, as in Arche), and the matches are listed inside the card with their count instead of on the page; the search button lives in the bottom bar.
- The Filters sheet is redesigned: Reset in the header, removable chips for the filters in force, reading status as a segmented control, Library, Sort, Saved searches and Downloaded grouped in one block, flat chips, and a searchable "See all (N)" list for long genre, tag and author lists instead of the "+N" chip.
- The One UI bar keeps the same width on every page and leaves room on the right for the search and filter buttons, even when a page has none. Its size and spacing now match the user's other projects. On History, clearing the history is a button in the bar.

## [2026.50.6] - 2026-12-09

### Added

- Automatic updates for the version installed from GitHub (Android only). At launch Inkora looks for a newer release on the project's GitHub page and, once per version, offers it. About has a new Updates section to check on demand, read the release notes, download the APK, verify its SHA-256 and open the system installer (Android first asks you to allow Inkora to install apps). The launch check can be turned off there. Other builds do not contain this feature. The first release that includes it has to be installed by hand.

## [2026.50.5] - 2026-12-09

### Added

- A new Inkora appearance, drawn from the app icon: wine surfaces, cream text, a gold accent and a copper action button. It is the default dark theme of Follow system; the former navy Dark is still available.
- A profile button at the end of the Home, Downloads and History headers. Its menu shows your account, the server and whether you are connected or offline, and opens Settings and About.
- A bottom navigation bar with Libraries, Downloads and History, plus a round Search button and an accent Filters button. Two styles in Settings > Appearance > Navigation bar: One UI floating capsules (default) and a Material attached bar.
- The library choice is a field at the top of the Filters sheet.
- Settings > Reader: keep the screen on while reading, lock the reader orientation (Automatic, Portrait or Landscape), a reader-only brightness, tapping the screen edges to turn the page (with reversible sides) and an optional double-tap to zoom on comic pages.
- Settings > Accessibility: High contrast and Larger touch targets.
- EPUB text size: a Text size slider (80–200 %) is back in the ebook Appearance settings, inherited like the other reading settings.
- Settings > Downloads: device-wide automatic rules (keep the next volumes, remove finished volumes after 1 hour, 24 hours or 7 days), the size of the caches with a Clear caches button, and Reading data on mobile networks (Limited or Normal).
- Settings > Library display: Default sort for libraries.
- Settings > Reading: a "Default for all libraries" row, and a clearer "Apply to all series and books in this library" action.

### Changed

- The Light theme uses the icon's wine red for its accent, buttons and logo. The Play Store icon and the site favicon now show the current app icon.
- About Inkora moved out of Settings into the profile menu, and Settings left the bottom bar.
- Settings, Downloads and reading history no longer sit in the Home header, and the library choice moved from a floating round button into the Filters sheet.
- The Settings index is regrouped (Account, Reading, Appearance and language, Storage and data, About) and the search also finds a setting by the words on its page, in every language.
- Appearance now only holds themes. The library grid or list, covers per row and the series and book information cards moved to a new Library display page. Information-card layouts say "tiles" instead of "cells".
- Servers: the active server has an Active badge, an API-key connection says "API key" instead of showing an e-mail, the e-mail is no longer cut mid-word, the actions have distinct icons, and the add and edit dialogs fit their content.
- Reading profiles and Image quality no longer leave a gap under the header, and their help texts sit under the field they explain. "Preloading" is now "Webtoon".
- Grid or list and covers per row use segmented controls; the cover counts are disabled with a note when the list layout is chosen.
- Settings pages, Language, Diagnostics and the Downloads empty state were polished (labels, a shorter privacy text, a destructive Clear log button, distinct icons, an opaque header).
- Settings > Appearance can now hide the genre chips of the series and book pages (a "Genres" switch per page) and the whole info card (the layout "No card").
- Website logos in the info card stay on one line that scrolls sideways, with the same edge fade as the genre chips, instead of wrapping onto several rows.

## [2026.50.4] - 2026-12-08

### Changed

- Series pages show their websites as logos at the bottom of the key-facts card, like book pages, and no longer show a "Type" fact (Manga, Comic or Webtoon).
- The key-facts card of series and book pages is now a template you configure in Settings > Appearance ("Series page" and "Book page"). Pick a layout (four cells, two cells above a wide one, a wide one above two cells, two cells, two wide cells or one wide cell; at most two rows), then tap a cell to choose what it shows: writer, penciller, publisher, year, release date, language, age rating, publication status, book count, pages, ISBN, reading direction, tags, websites or nothing. A cell without a value disappears and its neighbour takes the full width. Defaults: series show penciller, publisher and websites; books show publisher, year and websites.
- A book's "Publication details" sheet now lists every fact its card does not show.

## [2026.50.3] - 2026-12-08

### Changed

- Book pages now share the series page layout: genre chips on one sideways-scrolling line, a key-facts card (publisher, year, language), then the synopsis. The byline shows the writer.
- Book pages show their websites as bare 32 dp logos (no circle) at the bottom of the key-facts card instead of link rows. Known sites keep their bundled logo; any other https site's logo is fetched once from the site itself (its largest declared icon, else `/favicon.ico`; no favicon service) and cached on the device for 30 days (3 days when the site has none).
- The remaining publication details (other credits, tags, ISBN, full release date, direction, age rating, status) now open from a "Publication details" button instead of filling the page.

### Fixed

- A placeholder release date such as `0101-01-01` no longer appears as a year on book and series pages.

## [2026.50.2] - 2026-12-07

### Changed

- Remove the black title page between volumes; the next or previous volume now opens directly.
- Redesign the page overview sheet: a segmented Pages/Bookmarks switch, a compact bookmark button, three-or-more clean thumbnails per row with rounded corners, the current page highlighted, and the grid opening on the current page's row. Thumbnails load one screen ahead of the scroll so they are ready when a flick reaches them.

### Fixed

- A volume reached by handoff and left on its entry page now reaches Continue reading and the server; paged modes only reported page changes, so nothing was saved.

## [2026.50.1] - 2026-12-07

### Changed

- Show a series' genre chips on a single line that scrolls sideways (with a fade at the edge where more follow) and make them slightly lower, so a long list of genres no longer takes four rows of the About tab.

### Removed

- Remove the overall reading progress ("0 / 24 books read · 0 %" with its bar) from the series page header, and the "Jump to current volume" button above the volume list.

### Added

- Move between volumes in both directions without a confirmation sheet: pulling back past the first page opens the previous volume on its last page, and going on past the last page opens the next one from its first page. The new volume appears behind a black page naming it for about a second. Manga, Comics and Webtoon all do this; the Webtoon strip now hands off after a deliberate pull past its bottom or top edge, and the Previous button on the seek bar works on the first page. Nothing happens when there is no accessible neighbouring volume.

## [2026.49.8] - 2026-12-06

### Changed

- Standardize the browse controls: a page opened from a genre chip, and every library, collection, reading-list and Downloads page, now use Home's layout (library and filters buttons floating at bottom right, with reading status, sort and saved searches in the Filters panel) instead of a separate toolbar.
- Move the series volume filters, list/grid, order and selection controls to two floating buttons at the bottom right (Filters and Options, each opening a small menu), the same place and style as Home.
- Make the volume selection bar fully rounded like the round floating buttons, with the same 16 dp side margin so it ends exactly where they do.
- Round the corners of every small anchored menu (the new volume Filters/Options menus, the Home and reader More menus, sort and other dropdown menus) and give them the same outline, from one shared theme definition.
- Give catalogue pages, Downloads and Reading history the same top bar behaviour as Settings: content now scrolls beneath the bar with its fade instead of being cut off under it.
- Give the Settings sub-pages (Appearance, Servers, Reading, Library defaults…) the same scrolling-under-the-bar fade, and make the shared dropdown menu follow the theme's menu shape instead of its own copy.
- Restyle notifications as pills without a close button (they expire alone; ones with an action keep their card and close button). On browse pages, Downloads and series volumes they sit beside the floating buttons, level with the bottom one, instead of covering them; elsewhere they stay centred. A visible notification is hidden when the window is resized.
- Show the series publication status as "En cours" in French so the pill stays on one line.
- Make the reader's system Back leave only while its overlay is shown: with the overlay hidden, Back reveals it first, so a stray swipe no longer exits the book.
- Align the reader panels with the rest of the app: the top bar uses the header geometry and the bottom panel keeps the same 16 dp margin as the floating buttons.
- Move to the standalone `material_ui` and `cupertino_ui` packages (direct dependencies, already in the lockfile) instead of the deprecated `package:flutter/material.dart` and `cupertino.dart` libraries; no visible change.

## [2026.49.7] - 2026-12-06

### Changed

- Stop storing the release APK as a Forgejo artifact: it is published on GitHub only (the private debug symbols stay on Forgejo).
- Give the release job more memory and CPU (12 GiB, 6 CPUs, larger Gradle heaps) and a 45-minute timeout so that builds no longer stall or get cut off.

## [2026.49.6] - 2026-12-06

### Changed

- Run the quality checks locally before each release and build releases on a dedicated Android runner image; the app itself is unchanged.

## [2026.49.5] - 2026-12-05

### Changed

- Refresh the series page (phone and tablet): a larger cover, book count and publication status pills with icons, an overall reading progress line and bar ("12 / 102 books read · 12 %"), a blurred, magnified cover behind the header that fades into the page background, and a clearer rule and indicator under the About / Volumes tabs.
- Show only the writer under the series title (all credits when no writer is listed).
- Show the genres as tappable coloured chips with an icon, and the key facts (artist, publisher, year, type; the language or age rating replaces the artist when it is missing or the same person as the writer) in a two-column card, at the top of the series About tab, above the full synopsis.
- Always show the series publication status in the header when the server provides one.
- Remove the Publication details section (credits, tags, links) from the series page, and remove the Genres and Publication details switches from Settings: this view is now fixed, saved values are ignored, and the synopsis always shows in full (no Read more). Book and reader details keep their credits and publication details.

## [2026.49.4] - 2026-12-05

### Changed

- Apply the same fast fade to dialogs, menus, notifications, the Settings header and series tabs, so no screen keeps the old slow animations.
- Rework search everywhere: it no longer stretches along the top bar. Tapping the search icon opens a clean floating bar over the header, with the results updating beneath it; the X button or Back closes it.
- Make the reader controls harder to trigger by accident: they now appear only for a deliberate tap (one finger, hardly moving, lifted quickly). A slow slide in a webtoon, a long press, or the touch that stops a scrolling page no longer toggles them.
- Remove the system back gesture preview: the page no longer shrinks and slides toward the bottom right while you swipe back. It stays still, then fades out like any other page change.
- Settings has no dedicated search bar any more. It gets the same search icon at the top right as Home, in the phone list and in the wide sidebar.

### Fixed

- Align screen titles with the header icons: titles were about one pixel higher than the back and search icons.
- Stop re-downloading the whole catalogue when it has not changed: before the 15-minute refresh, the app compares a small fingerprint of the server (six one-item requests) with its local copy and skips the download, decoding and database rewrite when they match. Any difference or error still triggers the full refresh.
- Show the White reader background as true white in the comic, manga and webtoon readers (it had become a warm off-white that read as yellowed); ebooks keep their paper tone.

## [2026.49.3] - 2026-12-05

### Changed

- Make the two Home floating buttons (library and filters) round and slightly smaller.
- Show cover status as icons instead of text: an empty circle for unread, a half circle for in progress, a check for completed and an arrow for ready offline. Continue reading cards keep only the offline mark.
- Make page changes ultra fast on Android: pages now fade in 120 ms (out in 90 ms) instead of sliding in from the right over 450 ms, and the covered page no longer moves. The system back gesture keeps Android's predictive preview. Sheets and tabs are quicker too.

### Fixed

- Open series pages with fewer dropped frames: the cover backdrop is decoded at ten pixels and upscaled instead of running a full-size Gaussian blur over the header on every transition frame.
- Restore smooth scrolling and zooming in the webtoon, manga and comic readers when Deepen blacks (or a sepia/grayscale/inverted filter) is combined with image sharpening. The colour transform now runs inside the sharpening shader instead of a separate paint filter, which the rendering engine resolved through an offscreen pass on every repaint.

## [2026.49.2] - 2026-12-05

### Fixed

- Remove page-turn stalls in the comic reader by sizing the curl sheet to on-screen device pixels, caching it across turns and preparing it before the fold; cap the image-enhancement sampler at bilinear.
- Reuse the ebook reader's idle capture of the current sheet so a page turn no longer redraws the full page at turn start.

## [2026.49.1] - 2026-11-30

### Added

- Share the diagnostic report directly through the system share sheet from Settings → Diagnostics.
- Offer to delete a removed server's downloads, and show how much download storage other servers still use.

### Changed

- Open series in list view by default on phones and tablets; the grid remains available.
- Use the same white and sepia paper colours in the comic reader as in the ebook reader and the background preview.
- Stop retrying downloads the server permanently refuses, such as certificate errors and most client errors.
- Offer ebook downloads from cover tiles, as series lists and selections already did.
- Filter large catalogues by reading status much faster (about 1.4 s to 12 ms for 5,000 books on the host).
- Refresh Continue reading without rereading the whole reading history when nothing has changed.

### Fixed

- Allow webtoon scrolling from the side margins and screen edges without widening the artwork.
- Keep the system status bar visible during reading and position reader controls below it, while preserving the bottom system-navigation preference.
- Keep space below the series filters when jumping to the current volume, including the initial tablet position.
- Offer individual volume downloads from the long-press menu in series grids and lists.
- Limit cover-tile touch feedback to the artwork while keeping captions tappable.
- Stop page downloads from failing as incomplete when a server or proxy compresses the image response.
- Place downloaded badges at the top left of covers and reading-status badges at the top right.
- Keep cancelled or paused downloads from restarting while another volume of the queue downloads.
- Return immediately when pausing or cancelling the active download instead of waiting for the rest of the queue.
- Keep fullscreen reading when moving to the next volume.
- Keep in-progress books in offline Continue reading after many books have been opened.
- Upload reading progress promptly after the reader briefly takes over the network, without a retry delay.
- Clear the "Reading position could not be saved" message after the next successful save, and save the comic reading position when the app goes to the background.
- Keep a change made in reader settings when an earlier save fails.
- Open books even when reading history or bookmarks cannot be read.
- Add a Retry button when the catalogue cannot be loaded, and keep Home available when one cached book is unreadable.
- Avoid scrolling the series page on entry when the current volume is already visible.

## [2026.48.4] - 2026-11-29

### Added

- Add a private diagnostic log under Settings → Diagnostics. It records connection, download, synchronization and error events on the device, removes passwords, API keys, usernames, e-mail addresses and server addresses before saving, and can be exported to a file, copied or cleared. It never leaves the device unless you share it.
- Show the technical details recorded for a failed download, with HTTP status, page, stage and retry delay, and copy or export them from Download logs.

### Changed

- Use a compact reading-status menu beside the sort and advanced filters on narrow Downloads screens.
- Place filters above one Downloads list for unfinished transfers and books ready offline. Show progress for each book and a logs button beside failed downloads.
- Show a consistent title above each Settings form when the category menu is visible beside it.
- Offer two optional metadata sections, Genres and Publication details. Both start hidden and the synopsis is shown in full when both are off.
- Always show available covers, titles, creators, series book counts and synopses on detail pages.
- Use borderless, rounded book and series covers throughout Inkora.
- Open tablet comic series at the row containing the volume in progress, keeping the original volume order.
- Use a checkmark for series reading actions and place volume selection checkboxes on the right.
- Show a progress ring during volume downloads and a circled checkmark when the volume is ready offline.
- Give page turns momentum in manga, comics and Android EPUBs. A quick edge swipe can turn the page with less travel, and the corner carries the direction of a diagonal swipe briefly after release.

### Fixed

- Retry a download when the server connection drops while a page is streaming instead of marking the volume as failed.
- Keep bottom sheets still on a handle tap and remove the colored press highlight.
- Let Fit content trim white margins past small, isolated page numbers in manga and comics.

## [2026.48.3] - 2026-11-29

### Changed

- Center Add server below the saved connections and open the connection form in a dialog.
- Align Settings pages to the Image quality layout and show the category menu on tablets in portrait and landscape, with more space above the form.
- Round the artwork on Home and show readable corner labels for unread, in-progress, completed and downloaded covers in browsing views. Use “Téléchargé” for completed downloads in French.

### Fixed

- Fade the bottom of the tablet Settings menu at the safe screen edge and keep the last item fully reachable.
- Keep page turns crisp and smooth at the binding in manga, comics and Android EPUBs, shade both sides of the fold across the margins, and prevent center swipes from sliding pages in curl mode.

## [2026.48.2] - 2026-11-28

### Changed

- Use compact, side-by-side authentication choices in the server connection form.
- Open settings and reader dropdowns as compact, rounded menus with a brief fade and a checkmark on the current choice.

### Fixed

- Soften page-turn shadows in manga, comics and Android EPUBs, preserve raster image filters during the fold, and let a drag turn the page when it reaches 60% of the fold at release.
- Keep Home from showing through the tablet Settings sidebar during Android's back gesture.
- Align saved server actions and Add server on the right, and open connection settings and library visibility in centered dialogs.

## [2026.48.1] - 2026-11-28

### Added

- Add an optional Deepen blacks switch for manga, comics and webtoon images.

### Changed

- Use the new Inkora wordmark in the app and the book-and-pen launcher icon on Android and iOS.
- Animated page turns follow the finger in both axes and reveal the adjacent page beneath the fold in horizontally paged manga and comics and reflowable EPUBs on Android 10 or later.
- Android EPUB page turns lift the whole sheet, including the paper margins, and can start from the outer corners. Paged images and EPUBs use perspective and cast shadows on the underlying pages.
- Avoid filtering the full Downloads shelf inside a series and warm paged reader images as their bytes arrive.

### Fixed

- Keep Android system bars hidden while showing the reader controls in fullscreen.
- Keep keyboard focus on visible Settings controls, return focus after closing search, and let a focused reader control handle Space once.
- Apply catalogue sort and filter changes from links on an already open page, and build the Settings sidebar only in wide layouts.
- Show the active server when wide Settings opens and keep reading settings in place while preferences load.
- Close the compact Home menu before opening its destination with the platform's default page transition.
- Clear old ebook search results when a new search starts, suppress errors from cancelled searches, and preserve whole characters in PDF excerpts.

## [2026.45.5] - 2026-11-05

### Changed

- Pair website features with relevant phone/tablet screens in all twelve languages, share the app wordmark with the README and move support below the full introduction.
- Present the README with the app wordmark, reader-focused feature descriptions and contextual phone/tablet captures; place support after the introduction and fold build instructions into an expandable section.
- Remove the redundant Library badge above reading defaults and introduce the shared Reading mode category heading.
- Simplify library-wide preference application to an adaptive button and confirmation drawer; explain replacement only inside the drawer and preserve custom values on cancellation or dismissal.

## [2026.45.4] - 2026-11-04

### Added

- Add a dedicated Visible metadata section in Appearance, with individual controls for genres, credits, publisher, dates, identifiers, links and other publication facts. Tags and language are hidden by default; saved choices survive export/import without changing catalogue search data.

### Changed

- Refresh the twelve-language website and README with 24 current phone/tablet captures, a complete expandable gallery and updated Home, settings and metadata descriptions.
- Use fading separators throughout the interface, matching Home and EPUB spreads.
- Restore downward drawer dismissal from titles, lists and empty areas; scrollable content returns to its start before collapsing, and upward drags expand before scrolling.

### Fixed

- Keep Series/Author navigation from changing Android system bars during page transitions; skip redundant changes, stop hidden reader prefetch/decode warming and reject duplicate openings while retaining the same reader, position and zoom.
- Mask content above the Settings topbar, confine the fade behind its surface and bring floating search closer to the bar.
- Omit empty publication sections when all their metadata is hidden.

## [2026.45.3] - 2026-11-04

### Changed

- Home's permanent library/filter buttons now share the topbar background, outline and corners, with icons matching the Inkora wordmark color.
- Restore top and bottom overscroll stretching on Home while keeping the topbar/actions fixed, preserving refresh and respecting reduced motion.
- Unify preference categories with gold bold headings, consistent spacing and no leading divider; separate automatic-layout help from the next dropdown.
- Use the standard Back arrow and title placement for library setup, remove Close and bulk-apply controls there, and always open Home after setup completion.
- Let filter body swipes expand the drawer before scrolling; show all reading/download choices with responsive labels. Move catalogue grid/list selection to Appearance settings.
- Reveal Settings search when scrolling back up beneath the fixed topbar; remove index value summaries and give server identity/actions separate rows.
- Add a localized Links category to series details.
- Restore platform-default page transitions and remove forced horizontal/reveal animations, preserving reduced motion and visible-route Back ownership.

## [2026.45.2] - 2026-11-04

### Changed

- Home keeps larger accent-colored library and filter buttons at the bottom right in portrait and landscape, with no inline toolbar. Sorting, grid/list selection and saved searches are available in the filter panel.
- A subtle fading separator and breathing room distinguish Continue reading from the library catalogue.
- All reading and image-quality preferences use one scrolling form with ordered sections and dropdown choices. Rendering and preloading no longer require tabs.
- Custom gesture preferences use the shared full-width, resizable drawer with a local preview and explicit Save.
- Series and Author shortcuts use a short reveal transition without native reader route snapshots.

### Fixed

- Genre browsing from a reader's parent page and opening its results stay above the reader, with working Back navigation.
- MIME format names with parameters, including RAR version 4, display short labels such as CBR in filters.
- Synopsis expansion actions are centered.

### Removed

- Preference reset links and overflow reset menus, including filter reset chrome. Selected filter values can still be deselected.
- The preferred-hand setting and its stored/exported value; old imports safely ignore it.

## [2026.45.1] - 2026-11-04

### Added

- Choose a preferred hand in Accessibility to align secondary actions, with right-handed controls by default.
- Keep the next two or three unfinished volumes of selected series offline, refilling as reading advances while respecting download network and storage limits.
- Save named catalogue searches with combined metadata, reading and offline filters, library scope, search text and sorting; recall or remove them per account.

### Changed

- Start guided setup with a device-language welcome and feature presentation, keep language selection in Settings, and finish with a short completion message; use a mode dropdown, ordered library settings and a custom-gesture preview dialog.
- Replace attached Home tools with bottom-right library and filter shortcuts when the toolbar scrolls beneath the header, on phones and tablets.
- Use full-width popup panels with spring snapping, upward fullscreen expansion and retained drafts and scrolling.
- Keep EPUB template text at 100% with publisher alignment and spacing, while applying each template’s font and colors.
- Simplify in-reader preferences to edit only the open book, with tabs directly under the handle and no redundant title, scope selector or More menu.
- Default Manga reading to Fit content while preserving saved fitting preferences.
- Show readable website links with bundled site icons and simpler genre tags.
- Validate the F-Droid source recipe in the official buildserver container and all nine remote CI jobs; submit the packaging candidate with explained network findings for maintainer review.
- Prepare a complete F-Droid submission checklist and defer resubmission until active-development eligibility and fresh build verification are reviewed.

### Fixed

- Keep authentication labels readable on narrow screens and remove resets, scope controls and Hide tags from guided setup.
- Keep book details visible when selecting another book from the reader’s author page, preserving reader and Back history.
- Keep detail artwork visible behind Back while scrolling, adapt ebook controls to phone widths and allow outside taps to close reader panels.
- Exclude Readium's unused precompiled native PDF engine from F-Droid preparation while retaining EPUB reading and source-built PDF rendering.

## [2026.44.3] - 2026-10-30

### Added

- Add MIT licensing, English/French F-Droid store metadata, unsigned Android release mode and a pinned native source-build submission candidate.
- Show EPUB page and book-total numbers in lighter text for the current page layout, with a Page numbers option enabled by default.

### Fixed

- Prevent overlapping fallback network-policy requests and avoid starting inactive cover services under memory pressure.
- Isolate settings exports from malformed bookmarks belonging to another account.
- Invalidate decoded cover identities across repository lifetimes and release cover metadata on memory pressure and close.
- Apply targeted Android security updates to existing jsoup, Guava and JUnit dependencies.
- Isolate native app verification from normal development credentials/data and synchronize asynchronous reader-style assertions.
- Stop failed prebuilt Inkora Dev installations before Flutter can uninstall and retry.

### Removed

- Remove the unused discovery implementation and its startup subscription, obsolete catalogue queries and two orphan settings/download widgets.

## [2026.44.2] - 2026-10-27

### Changed

- Open tablet series pages with the cover grid by default, while keeping the list option.
- Open tablet Settings on Servers and account, and center the About support button below Open-source licenses.
- Place EPUB background and font list selectors side by side, with paper texture grouped among appearance switches.
- Make EPUB paper texture independent of background color and add custom backgrounds with automatic or manual text color.

### Fixed

- Replace queued notifications with the latest message, shorten confirmations and show compact floating feedback with horizontal swipe and a close button.
- Keep the series information backdrop continuous during scrolling and let completed book rows switch to Mark unread.
- Restrict reader sheet dismissal drags to the top handle; content gestures and outside taps keep the sheet open.
- Preserve visible paper fiber detail at higher resolution across the full EPUB background, including outer margins.

## [2026.44.1] - 2026-10-26

- Simplify ebook backgrounds to White, subtle textured Paper, Sepia, Gray, Night and Black; preserve older saved colors through compatible aliases.
- Fade the moving EPUB divider at its top and bottom.
- Align the EPUB layout divider switch with the form’s right edge and keep template font samples on one line at large text.

- Default ebooks to publisher fonts and styles, refine six reading templates and keep the font menu compact.
- Make the subtle EPUB divider adapt to the paper color and move with sliding pages; align native publication bounds to physical pixels.

- Fit reader preference panels to their contents and align document switches; remove the automatic-saving caption.
- Organize EPUB preferences into Appearance, Page layout, Navigation and Templates, with a compact scope selector beside More and separate tab resets.

- Bound each development Android emulator to 2 GiB guest RAM, 5 GiB host RAM and 1 GiB swap in a separate systemd scope.

- Expand EPUB fonts with five bundled families and a font-preview dropdown, rename reading styles to Templates and keep text size at 100% without a zoom slider.
- Draw the EPUB page divider only at the center of a two-page view, keeping the outer edges clear.

- Lower the wide Home toolbar's side controls toward the covers while detached, retaining their raised position when attached to the header.

- Fit the narrow Home quick-filter button to its content, aligned left with the tools menu at the right edge of the toolbar.

- Add the official Buy Me a Coffee support button to the website introduction, README opening and app About page.

- Add Mark read and Mark unread to Continue reading cover menus, targeting the exact saved book and synchronizing changes when connected.

- Support explicitly entered HTTP server addresses alongside HTTPS for authentication, reading and downloads.
- Recover saved connections when their secure account index is missing or malformed.
- Wake offline synchronization from pending work and retry deadlines, stopping periodic work when queues are idle.

- Stabilize manga page pairing across merged double-page scans; add automatic and forced alignment choices with remembered per-volume analysis and manual priority.

- Adapt Home quick filters to narrow windows with a current-status selector and a Downloaded option, keeping all choices accessible at large text sizes.

- Align Home toolbar backgrounds and outlines around their controls, remove the dark join seam and keep the extensions rigid when pulling beyond the list boundaries.

- Disable tap-to-turn by default in the Android EPUB reader; add an optional layout setting while retaining swipe navigation.

- Return directly to Home from tablet settings categories and keep sidebar selection backgrounds stable during back gestures.

- Continue directly into the next available series volume when turning beyond the final comic or manga page, including single pages, spreads and all reading directions.

## [2026.43.7] - 2026-10-23

- Strengthen public release checks to exclude private AI configuration, editor settings and agent instructions before GitHub publication, including checks of prepared files and public history.

## [2026.43.6] - 2026-10-23

- Refresh the twelve-language presentation website and README with thirteen current phone/tablet demonstration captures and expanded feature coverage.
- Match sort menus to the library selector, opening below the button with a checked choice and no full-row selected background.

- Fit the lateral Home toolbar backgrounds to 36 dp with no outer vertical padding and align them at the header edge, more clearly mute completed covers, hide the current-volume jump in ebook author pages and float selection controls over unchanged detail panes.
- Add spacing below the saved-server heading.

- Fade Home toolbar attachments into a continuous header outline, inset their side groups, add adaptive side margins and preserve scroll when quick filters change.
- Add Mint and Lavender light themes, page-specific confirmed resets and a full-width Settings search field that covers Back while active.
- Use one image scaling/filter choice for all formats and place upscaling controls directly in Rendering.
- Group saved-server editing, library selection and removal on each server row; show only enabled libraries in reading-profile overrides.

- Give pinned Home tools three rounded extensions joined to the header, keep their background hidden before attachment and let Home covers use the full available width.

- Arrange metadata website buttons in rows of three, remove the tablet detail overscroll indicator and align reader page/progress labels and action buttons.

- Open metadata websites from their names with confirmation before leaving the app.
- Replace the large selection panel with a compact action row, add reader sheet drag handles and position More menus above their buttons.
- Fade truncated synopsis text progressively across its last three lines, soften covers behind the Home header and attach its evenly padded tools directly below it.

- Remove the contrasting ebook metadata panel so synopsis and publication facts share the cover background.

- Keep the current reader beneath Series and Author details so Back resumes the same position.
- Enlarge ebook covers on wide detail pages, move titles and reading actions above the right-hand description, and slightly widen series information panes.
- Bottom-align and lower wide Home tools closer to covers, and remove the reader slider/action separator.

- Focus ebook information in the left series pane on the first tap; read the focused book on the next tap or through its orange action.

- Give ebook details the same softened cover background as series, remove format pills, and label ebook reader catalogue shortcuts Author.
- Reduce the gap above Home covers on landscape tablets and bring reader action labels closer to their icons.

- Keep mobile Home filters on one row with library, sort and view submenus; lower wide side controls and let covers scroll behind the header.
- Add individual ebook detail pages with explicit reading and download actions, and hide metadata tags by default with an Appearance switch.
- Apply shared translucency to reader controls; show current-book details in an overlay and provide a separate Series button.
- Align series quick filters to the left, remove the detail header scroll rule and tighten the reading-status dialog.

- Simplify the portrait Home library selector and move header actions into a menu when space is limited; align portrait series and mobile download quick filters to the left.
- Show more of series descriptions in portrait and label reading buttons with Start or Resume followed by the book title.
- Add whole-series or unread/in-progress download choices and an optional per-series rule to remove finished local copies after at least 24 hours, at a later launch or foreground return, while retaining reading progress and open books.
- Use centered choice dialogs outside the reader and add a direct Mark read action to volume rows, with confirmation for books already in progress.
- Keep Android pages stationary during predictive Back gestures while preserving cancellation and navigation ownership.

## [2026.43.5] - 2026-10-21

- Add optional Fit content for Manga and Comics: detect embedded white margins progressively, fit the drawing area in single/double-page layouts, and preserve original files and reading positions.

- Keep page-pairing offset effective after double-width scans instead of returning to identical pairs with either offset state.

- Make rapid page-pairing offset toggles reliable, expose the offset in library reading defaults, and let each book override the manga default of keeping the first page alone.

- Keep series quick filters and view/sort/selection controls on one row, using a checked filter menu when the available width or text size cannot fit the chips.

- Center search text vertically and widen header search in landscape, hiding the other header actions in both orientations until search is closed while preserving input and focus during rotation.

## [2026.43.4] - 2026-10-21

- Redesign the GitHub Pages website in all twelve application languages, with static locale pages, project-relative navigation, current phone/tablet screenshots and a link to Komga Meta Manager.

- Replace global catalogue density with independent Home cover counts: 2/3/4 in portrait and 5/6/7 in landscape, selected by window orientation, including Continue reading; keep other views independently sized and preserve saved choices and backups.
- Fix framed header and modal-sheet opacity at 96% and remove the opacity setting.

- Extend the phone series artwork backdrop from the screen top behind the Back button through the reading actions up to the tabs, keep the content below on a uniform background, show only the book title in reading buttons, and limit series hero pills to the localized book count and publication status on every screen size.

## [2026.43.3] - 2026-10-21

- Give Settings, Downloads and History the same short horizontal fade when opened from Home, including the complete tablet settings menu, and preserve Home geometry during navigation.

- Keep series filters and volume controls pinned at the top of the tablet right pane, with jump-to-current positioned beneath them.

- Slim rounded buttons and quick filters to a shared 40 dp minimum surface, align neighboring controls, and retain 48 dp touch regions and text scaling.

- Lightly mute completed-volume covers and titles in series lists and grids while keeping their actions available.

- Make Home the primary page, replace bottom navigation with Settings and Downloads actions beside history in the header, and return to the retained catalogue with Back.

- Remove the tablet volume-pane heading and its divider, bringing filters and books closer to the top.

- Keep visible descriptions in place when Show less collapses them, including the tablet series pane.

- Remove the series progress panel above reading actions on every screen size, and extend tablet series artwork and the pane divider to the top edge.

- Use one column and larger covers in series volume lists; show book titles throughout browsing, history and reader controls, with a simpler Continue button.
- Hide removed catalogue entries by default after refresh, while retaining the optional unavailable-items filter and historical/offline references.

- Replace the library selector bottom sheet with a compact anchored choice menu.

- Move reading history into an icon-only Home header action beside search.

- Move catalogue and Downloads search into the top header and align quick controls to a shared 48 dp height.

- Give tablets the same logo header and centered floating bottom navigation as phones, with a compact 420 dp bar at normal text size.

- Center quick reading filters across the toolbar and display the localized label of each active filter beside its icon.

- Refine Android system-bar integration, replace browsing search with an animated keyboard-focused button, and use accessible reading-filter icons.
- Remove the Home Up next shelf, open reading history through its own action and reveal, and keep storage totals in settings rather than the downloaded-book list.
- Show published book titles in series lists, compact tablet series headers, and separate confirmed whole-series download and reading-status actions. Simplify reference links and publication details, with book/volume counts appropriate to the content.
- Simplify server/account and file-transfer pages; remove QR transfer and camera permissions/dependencies.
- Prepare EPUB spread margins before native pagination to avoid moving text on chapter entry.

- Keep the series selection Download action visible on phones by placing it full width below Mark read / Mark unread.

- Unify reading progress text: covers, Continue reading, series details, downloads and reader labels share one format such as "Vol. 01 · 92 %", "8 %", "Up next", "In progress", "Read" or "Unread", without raw file names.
- Replace the per-cover menu button with standard cover badges (volume, read, progress, offline, unavailable) and a long-press menu for reading, details and downloads; screen readers hear one combined description.
- Use one sheet, confirmation dialog and notification style across the app, including reader and ebook sheets, with danger-colored destructive confirmations.
- Show consistent empty and error states and static loading placeholders instead of full-screen spinners in catalogue, downloads and history.
- Introduce shared spacing, corner-radius, type and semantic color tokens with a contrast check across all appearances; buttons and chips become pill shaped.
- Give every screen a single header: the Inkora wordmark now appears only on Home, in a header that slides away once you scroll; sub-pages, settings sections, add server and setup share one header with Back and title.
- Give library, collection and reading-list details the same floating Back button as series details; scrolled content no longer slides under it, and the page title appears in a bar once you scroll.
- Use a navigation rail with the Inkora wordmark on windows at least 840 pixels wide, with the settings menu beside it; the floating bottom bar setting now applies to narrow windows only.
- Redesign series details: a blurred cover header with volume count, publication status and publisher, a segmented series progress bar, a "Continue · Vol. 03 · p. 11" button and a download button; phones show About and Volumes tabs, wide windows show About and volumes side by side.
- Show volumes as a list with thumbnails, reading state, progress and download state (two columns on wide windows), with an optional cover grid, All/Unread/In progress/Downloaded filters, reverse order and a jump to the current volume.
- Mark volumes read or unread, alone or by selection, and mark all previous volumes as read; changes appear immediately, work offline and sync to Komga, with confirmation for several volumes. Several volumes can also be downloaded from the selection.
- Genre chips on a series open the catalogue filtered by that genre.
- Give library, collection and reading-list details the series page layout with a Browse button and a cover grid of their series or books.
- Show one filter bar in libraries, Home and Downloads: a visible search field, scrollable All/Unread/In progress/Completed chips with a separate Downloaded chip, a sort button that names the active order (such as "A–Z") with the current choice checked, and a filters button with an active-filter count. Series volume filters use the same chips.
- Rebuild the filters sheet with chips for format, publication status, genres, tags, authors, publisher, language and age rating; long lists can be searched and expanded, and the button shows the number of matching results before applying.
- Add an Up next shelf on Home for the next unread volume of series you are reading, and a View all link from Continue reading to the reading history.
- Show a storage summary at the top of Downloads (space used of the quota, downloads, temporary reservations and page cache) with a link to download settings.
- Show the download queue on Downloads only while downloads are queued, running, paused or failed, with one progress ring, "Downloading · 40 %" style statuses, counts, pause, resume, retry and cancel; queued downloads use an hourglass instead of the history clock.
- List downloads by series ("3 volumes · 412 MiB · 1/3 read") and individual books by format and size; the cover grid stays available. Long press offers removal with confirmation, and downloaded volumes use the series volume rows.
- Reading history now combines books opened on this device with reading progress from Komga, grouped into Today, Yesterday, This week and Earlier, with progress and time; older server entries load on demand and remain available offline. Clear history only removes this device's entries and is disabled when there are none.
- Reader controls show the series title with the volume and page ("Vol. 01 · p. 169/184") at the top, the page and what is left ("p. 169", "92 % · 15 pages left") above the slider, and one row of actions: Pages (Contents in ebooks), Bookmarks, Settings and More. More holds Finish volume, Reading progress and Refresh book (Search in book for ebooks); the details button uses an info icon. Comic and ebook readers share the same loading and error screens.
- Reading settings apply as soon as you choose them, with no Save or Cancel: This book, Series, Library or Global at the top, chips for mode, direction, fit and page layout, colour swatches for the background and a spacing slider. Reset to default and Apply to all series and books ask for confirmation.
- Two pages side by side are now the default only in landscape windows and on tablets, including for manga; phones in portrait show one page unless you choose Two pages.
- Settings are grouped into Account, Reading, Application and Data, each page with its own icon, current value where useful (server, theme, language, gestures) and a title matching the menu. One search field finds settings and shows where they are, such as "Reading › Gestures".
- Make touch targets at least 48 dp (including the catalogue search field) and give icon-only controls a spoken label; the compact library selector and the reader page surface ("Reading controls") are now announced by screen readers.
- Respect reduced motion when switching series tabs and reading-settings tabs.
- On wide windows, the Global defaults reading page now shows its title and a Back button beside the settings menu.
- The series page no longer re-reads its volume progress for every page saved while the reader covers it; it refreshes once when you return.
- Remove the unused placeholder sheet, the former series batch-download sheet and stray technical entries from the translation catalogues and the repeated Import / export heading; refresh the public screenshots.

## [2026.43.2] - 2026-10-19

- Move the presentation website into docs with self-contained assets for GitHub Pages branch publishing.

## [2026.43.1] - 2026-10-19

- Keep ebook text stationary when showing reader controls and retain a central gutter between EPUB pages with custom margins.
- Move Guided setup into the About settings page.

- Hide tablet settings scrollbars, separate the menu from its page and expand search from its icon over the Settings heading, opening the keyboard immediately.

- Keep the Inkora wordmark in the tablet settings header and remove its section-title Back button.

- Move enlargement and sharpening controls to a dedicated Upscaling tab in Quality, including guided setup.
- Remove enclosing panel backgrounds from settings and download configuration.

- Remove incomplete QR code export; retain file backups and import of existing settings QR codes.

- Label navigation benchmark reports with their actual debug/profile runtime mode.

- Align reading history with Continue reading and combine library selection, quick filters and catalogue tools in one sticky row. Center wide-screen chips and use a quick-filter popup in compact windows.
- Keep the catalogue scroll position while changing sort order, including already loaded result windows.
- Remove global header search and its modal route; retain search within each catalogue.

- Remove the shared background frame behind guided setup Back/Next buttons.

- Refresh the public README, current product documentation and six reproducible demonstration screenshots.
- Add an Inkora-style static presentation website with accessible screenshot previews and a manual GitHub Pages workflow.
- Preserve Material label typography when emphasizing filled-button text.

- Add batch volume downloads, quick reading/offline filters and comic archive format filtering.
- Add manga/comic/webtoon bookmarks, a page overview, scrub previews, end-of-volume handoff and local reading history.
- Add account-safe settings/bookmark file backup and native scanning of existing portable settings QR codes.

- Make tablet settings continuation visible with a persistent scrollbar, compact category rows and a guided-setup action below the list.

- Choose separate default light and dark themes when following system appearance.
- Add Pearl, Rose, Midnight and Plum palettes and regroup compact theme previews for phones and tablets.

- Use a persistent category pane and compact headings for tablet-landscape settings; show setup steps beside the active page, with paired controls and fixed navigation actions.
- Preserve reading-setting drafts across resizing and refresh adaptive layouts when the system text size changes.

- Add phone/tablet ebook margin presets and independent custom edges in a dialog, with camera-safe text placement.
- Default image enhancement to Balanced and panel opacity to 94%; include reading Quality after library defaults in guided setup.
- Keep a floating Back button on series details and place synopsis and metadata below the cover/title area.

- Install Android debug/profile and local development test builds as a separate Inkora Dev app, preserving the installed distribution app and its data.

## [2026.42.4] - 2026-10-18

- Document reusable mobile usability, adaptive-layout, accessibility and performance review practices.

- Extend the reader's rounded-panel style to application headers, settings and guided setup, with optional floating navigation and adjustable overlay opacity.
- Open live catalogue search in a keyboard-safe overlay, preserving the current screen when dismissed.
- Let reopened guided setup close directly to Settings while retaining saved choices.

- Replace the Home dashboard with the library cover grid and Continue reading carousel, with bottom navigation on phones and tablets.
- Unify quick tab fades, eased detail transitions and sheet motion while preserving reduced motion and Android predictive back.
- Add optional image sharpening for enlarged covers, comic pages and document images, with three strengths saved on the device.
- Keep the reader open when a Bluetooth keyboard connects, sleeps or disconnects on Android.
- Fix blocked navigation after leaving a direct-entry reader for its series page.
- Start catalogue loading earlier during setup and keep library defaults pending until the first refresh completes, with retry after failure.

## [2026.42.3] - 2026-10-17

- Refresh reader controls with compact floating panels, direct reading actions and ebook progress seeking.
- Add reader shortcuts to the current series or saved book details, optional page-turn animation and an EPUB center divider.

## [2026.42.2] - 2026-10-16

- Place the completed-series badge beside the book count and remove other header badges.
- Include the target volume title in the series Start/Continue reading button and remove the separate subtitle.
- Hide the catalogue search button on series detail pages.
- Keep the synopsis visible when collapsing a series description, without jumping down to the volumes.

- Center a single login wordmark and simplify its Komga-server introduction.

- Add precise local ebook bookmarks from long-pressed text, with excerpts and visible underlines.
- Default unconfigured ebooks to sepia and add manually selected reading styles, more paper colors and Libre Baskerville.

- Add customizable download-quota and interface-size sliders, and a clearer guided-setup completion screen.
- Add metadata-based catalogue and offline-shelf filters; keep grid/list switching in the shared toolbar and tighten library-selector spacing.
- Show download progress and pause/resume/cancel controls directly on Downloads, replacing the separate queue page.
- Add EPUB margin presets with space above and below the text, and remove the redundant ebook panel from About.

## [2026.42.1] - 2026-10-15

### Added

- Publish signed Android APKs, release notes and SHA-256 checksums as GitHub Release assets.
- Reuse the existing Forgejo GITHUBPAT_TOKEN convention for GitHub publication, with default repository and public author settings.
- Keep local Android distribution keys and prepared CI secrets outside version control.
- Connect to multiple Komga servers using API keys or username/password authentication, with secure account sessions.
- Browse and search libraries, series, books, collections and reading lists using a local-first catalogue.
- Read manga, comics and webtoons with fullscreen controls, reading profiles, page layouts and adaptive preloading.
- Read EPUB and PDF books with document navigation, text search, local bookmarks and adjustable EPUB typography.
- Download books for offline reading, manage storage and transfer queues, and synchronize reading progress with Komga.
- Configure appearance, accessibility, reading gestures and library defaults through guided setup and searchable settings in twelve languages.
- Choose which accessible libraries appear for each server account; all accessible libraries are shown by default.
- Prepare a tag-only Forgejo release pipeline and package version information and this changelog for offline access from About.
- Prepare a clean GitHub source mirror with independent public history, an English project overview and reproducible app screenshots using demonstration content.

### Changed

- Reuse one release workspace and cached SDKs/dependencies, with Android setup after a single host quality pass and mode-specific native preparation.
- Present ebooks as individual books alongside comic series throughout Home, browsing and downloads.
- Open every Continue reading card directly in its selected book and restore Home when leaving the reader.
- Separate reading preferences into responsive, format-aware controls and offer per-format image quality settings.
- Keep F-Droid publication disabled while release preparation continues.

### Fixed

- Admit ordinary background transfers when a borrowed stream starts first, preserving foreground priority and byte limits.
- Regenerate native plugin registration for release after host tests, avoiding integration_test Java compilation failures.
- Verify recovered downloads independently of concurrent page completion order.
- Read Android signing values from Forgejo variables or secrets and validate distribution configuration before SDK setup.
- Start decoding prepared webtoon strips during fast scrolling and use available memory for the requested preparation distance.
- Release the image handle used to observe reader decode readiness.
- Preserve the intended catalogue history when Android predictive back leaves the reader.
- Keep settings transitions and shared surfaces consistent across appearance palettes.
- Allow EPUB/PDF entry routes and available books with no raster page count to open the appropriate reader.

## [Development history]

### 2026-10-15

- Integrated Readium EPUB and PDFium-based PDF reading with the existing download, settings and progress boundaries.
- Added individual ebook presentation, direct Continue reading entry, responsive reader settings tabs and library visibility selection.
- Verified the available Android functional scenarios; iOS native validation and full physical performance acceptance remain open.

### 2026-10-14

- Added guided setup, searchable settings, twelve-language UI support and the maintained translation workflow.
- Refined reading gestures, appearance palettes, format-specific image controls and settings navigation.
- Fixed Android predictive-back history handling, including covered and inactive routes.

### 2026-10-13

- Added coordinated discovery shelves and responsive tablet navigation and volume layouts.
- Improved catalogue scrolling, cache/work scheduling and database watcher behavior.
- Removed the experimental favorites feature and preserved existing account data during migration.

### 2026-10-12

- Recorded the initial Komga reader and offline foundation in Git, including catalogue browsing, raster readers, resumable downloads and durable progress synchronization.
- Added Home reading shelves, descriptive catalogue metadata and account-owned reading defaults.
- Established repository setup, architecture documentation and repeatable quality checks.
