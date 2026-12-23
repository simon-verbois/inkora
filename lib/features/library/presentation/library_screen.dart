import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_motion.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../connection/application/session_controller.dart';
import '../../settings/application/ui_preferences_provider.dart';
import '../../settings/domain/ui_preferences.dart';
import '../application/catalogue_providers.dart';
import '../application/cover_providers.dart';
import '../domain/catalogue.dart';
import '../domain/home_shelf.dart';
import '../domain/resume_entry.dart';
import 'catalogue_card.dart';
import 'catalogue_grid.dart';
import 'catalogue_screen.dart';
import 'catalogue_widgets.dart';
import 'resume_carousel.dart';
import 'volume_actions.dart';

/// Home lists Komga's dashboard sections; a library shows its catalogue alone.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key, this.libraryId});

  final String? libraryId;

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen>
    with WidgetsBindingObserver {
  Timer? _poll;
  @visibleForTesting
  bool get pollingActive => _poll?.isActive ?? false;
  bool _visible = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _updatePolling() {
    final active =
        _visible &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (!active) {
      _poll?.cancel();
      _poll = null;
      return;
    }
    _poll ??= Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        unawaited(_refreshResume());
      }
    });
  }

  Future<void> _refreshResume({bool force = false}) async {
    try {
      final repository = await ref.read(resumeRepositoryProvider.future);
      if (!mounted) return;
      unawaited(
        ref
            .read(homeShelfRepositoryProvider.future)
            .then((shelves) => shelves?.refresh(force: force)),
      );
      await repository?.refresh(force: force);
      if (!mounted) return;
      final covers = await ref.read(coverRepositoryProvider.future);
      await covers?.revalidateActive(onlyIfStale: !force);
    } catch (_) {
      // A foreground/navigation refresh may outlive logout or widget disposal.
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_visible) unawaited(_refreshResume());
    _visible = visible;
    _updatePolling();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _updatePolling();
    if (state == AppLifecycleState.resumed && _visible) {
      unawaited(_refreshResume(force: true));
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Home is mounted after session restoration. Share the local read with
    // Settings so opening its wide Servers pane can reuse the result.
    ref.listen(savedSessionsProvider, (_, _) {});
    return CatalogueScreen(
      kind: CatalogueKind.series,
      libraryId: widget.libraryId,
      embedded: true,
      homeSliver: widget.libraryId == null
          ? (shelf) => _HomeSections(shelf: shelf)
          : null,
    );
  }
}

/// The sections of Home: all of them in order, or the one chosen with a chip.
class _HomeSections extends ConsumerWidget {
  const _HomeSections({required this.shelf});
  final HomeShelf? shelf;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final single = shelf != null;
    final reading = ref.watch(resumeEntriesProvider);
    final lists = ref.watch(homeShelvesProvider);
    final empty =
        !single &&
        reading.hasValue &&
        lists.hasValue &&
        reading.requireValue.every((entry) => resumeShelfItem(entry) == null) &&
        lists.requireValue.values.every((items) => items.isEmpty);
    return SliverMainAxisGroup(
      slivers: [
        for (final section in single ? [shelf!] : HomeShelf.values)
          switch (section) {
            HomeShelf.keepReading || HomeShelf.onDeck => _ResumeSection(
              libraryId: null,
              onDeck: section == HomeShelf.onDeck,
              showEmpty: single,
            ),
            _ => _ServerShelfSection(shelf: section, showEmpty: single),
          },
        if (empty)
          const SliverToBoxAdapter(
            child: InkEmptyState(
              icon: InkIcons.magnifyingGlassMinus,
              title: 'Nothing here yet',
              message: 'Connect and refresh to browse your catalogue offline.',
            ),
          ),
      ],
    );
  }
}

/// One of Komga's dashboard lists (recently added, released, updated or read).
class _ServerShelfSection extends ConsumerWidget {
  const _ServerShelfSection({required this.shelf, required this.showEmpty});
  final HomeShelf shelf;
  final bool showEmpty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(homeShelvesProvider).asData?.value[shelf];
    if (items == null || items.isEmpty) {
      return SliverToBoxAdapter(
        child: showEmpty && items != null
            ? const InkEmptyState(
                icon: InkIcons.bookOpen,
                title: 'Nothing here yet',
              )
            : null,
      );
    }
    final window = MediaQuery.sizeOf(context);
    final columns = ref.watch(
      uiPreferencesProvider.select(
        (p) => (p.asData?.value ?? const UiPreferences()).homeColumnsFor(
          window.width,
          window.height,
        ),
      ),
    );
    return SliverMainAxisGroup(
      key: Key('home-shelf-${shelf.name}'),
      slivers: [
        SliverToBoxAdapter(child: CatalogueSectionHeading(title: shelf.label)),
        CatalogueGrid(
          artwork: items,
          columns: columns,
          coverOnly: true,
          topPadding: InkSpace.sm,
          itemCount: items.length,
          itemBuilder: (_, index) =>
              InkCoverTile(item: items[index], overlay: true),
        ),
      ],
    );
  }
}

/// Independent from the catalogue feed: resume updates never rebuild its grid.
/// Continue reading shows in-progress positions from the existing account-scoped,
/// library-visibility-filtered snapshot; On Deck is reserved for series actions.
class _ResumeSection extends ConsumerWidget {
  const _ResumeSection({
    required this.libraryId,
    required this.onDeck,
    this.showEmpty = false,
  });
  final String? libraryId;
  final bool onDeck;

  /// Show the section and its empty state even without entries (its chip).
  final bool showEmpty;

  Future<void> _mark(
    BuildContext context,
    WidgetRef ref,
    ResumeEntry entry,
    String accountId, {
    required bool read,
  }) async {
    if (!context.mounted) return;
    if (read &&
        !await confirmInk(
          context,
          title: 'Mark as read?',
          message: '“{0}” is in progress. Marking it as read replaces its current reading position.',
          messageArguments: [entry.item.title],
          confirmLabel: 'Mark read',
        )) {
      return;
    }
    if (!context.mounted) return;
    try {
      await markResumeBook(ref, entry, accountId: accountId, read: read);
      if (context.mounted) {
        notifyInk(
          context,
          'Reading status updated: {0}',
          arguments: [AppStrings.of(context).quantity(1, 'volume')],
        );
      }
    } catch (_) {
      if (context.mounted) {
        notifyInk(context, 'Unable to save reading progress.');
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resume = ref.watch(resumeEntriesProvider);
    final accountId = ref.watch(
      sessionProvider.select((state) => state.session?.accountId),
    );
    return resume.when(
      loading: () => const SliverToBoxAdapter(),
      error: (_, _) => const SliverToBoxAdapter(
        child: InkEmptyState(
          icon: InkIcons.cloudSlash,
          title: 'Reading history unavailable',
        ),
      ),
      data: (entries) {
        final reading = <String, (ResumeEntry, CatalogueItem)>{};
        for (final entry in entries) {
          if (entry.onDeck != onDeck ||
              (libraryId != null && entry.item.libraryId != libraryId)) {
            continue;
          }
          final item = resumeShelfItem(entry);
          if (item != null) {
            reading.putIfAbsent(entry.readingIdentity, () => (entry, item));
          }
        }
        if (reading.isEmpty) {
          return SliverToBoxAdapter(
            child: showEmpty
                ? const InkEmptyState(
                    icon: InkIcons.bookOpen,
                    title: 'Nothing here yet',
                  )
                : null,
          );
        }
        final positions = reading.values.toList();
        final window = MediaQuery.sizeOf(context);
        final columns = ref.watch(
          uiPreferencesProvider.select(
            (p) => (p.asData?.value ?? const UiPreferences()).homeColumnsFor(
              window.width,
              window.height,
            ),
          ),
        );
        return SliverMainAxisGroup(
          key: Key(onDeck ? 'home-on-deck-grid' : 'home-reading-grid'),
          slivers: [
            SliverToBoxAdapter(
              child: CatalogueSectionHeading(
                title:
                    (onDeck ? HomeShelf.onDeck : HomeShelf.keepReading).label,
              ),
            ),
            CatalogueGrid(
              artwork: positions.map((position) => position.$1.item).toList(),
              columns: columns,
              coverOnly: true,
              topPadding: InkSpace.sm,
              itemCount: positions.length,
              itemBuilder: (_, index) {
                final (entry, item) = positions[index];
                return InkCoverTile(
                  item: item,
                  resume: entry,
                  coverItem: entry.item,
                  overlay: true,
                  onOpen: (_) => context.pushNamed(
                    'reader',
                    pathParameters: {'id': entry.item.id},
                    extra: entry.isEbook ? null : InkoraRouteMotion.slide,
                  ),
                  onMarkReading:
                      accountId == null || onDeck || !entry.item.canOpen
                      ? null
                      : (read) =>
                            _mark(context, ref, entry, accountId, read: read),
                );
              },
            ),
          ],
        );
      },
    );
  }
}
