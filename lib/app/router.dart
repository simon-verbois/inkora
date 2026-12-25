import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app/l10n/app_strings.dart';
import '../features/connection/application/session_controller.dart';
import '../features/connection/presentation/connection_screen.dart';
import '../features/library/domain/catalogue.dart';
import '../features/library/domain/catalogue_filters.dart';
import '../features/library/presentation/catalogue_detail_screen.dart';
import '../features/library/presentation/catalogue_screen.dart';
import '../features/library/presentation/library_screen.dart';
import '../features/library/presentation/reading_history_screen.dart';
import '../features/settings/application/ui_preferences_provider.dart';
import '../features/settings/presentation/about_screen.dart';
import '../features/settings/presentation/library_defaults_screen.dart';
import '../features/settings/presentation/reading_profile_screen.dart';
import '../features/settings/presentation/servers_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/settings/presentation/settings_workspace.dart';
import '../features/settings/presentation/setup_screen.dart';
import '../offline/presentation/downloads_screen.dart';
import '../reader/presentation/configured_reader_screen.dart';
import 'icons/inkora_icons.dart';
import 'inkora_page.dart';
import 'theme/inkora_motion.dart';
import 'widgets/inkora_shell.dart';
import 'widgets/inkora_widgets.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final rootNavigator = GlobalKey<NavigatorState>();
  ref.watch(sessionProvider.select((state) => state.session?.accountId));
  final refresh = _RouterRefresh();
  ref.listen(
    sessionProvider.select((state) => state.phase),
    (_, _) => refresh.notify(),
  );
  ref.listen(
    uiPreferencesProvider.select((value) => value.asData?.value.setupCompleted),
    (_, _) => refresh.notify(),
  );
  Page<void> page(
    GoRouterState state,
    Widget child, {
    bool primary = false,
    bool canPop = true,
    bool allowSnapshotting = true,
    bool slide = false,
  }) =>
      (primary ||
          ref.read(uiPreferencesProvider).asData?.value.reduceMotion == true)
      ? NoTransitionPage(key: state.pageKey, name: state.name, child: child)
      : InkoraPage(
          key: state.pageKey,
          name: state.name,
          canPop: canPop,
          viewport: state.extra == InkoraRouteMotion.viewport,
          slide:
              slide ||
              state.name == 'series-reader' ||
              state.extra == InkoraRouteMotion.slide,
          allowSnapshotting: allowSnapshotting,
          child: child,
        );
  final router = GoRouter(
    navigatorKey: rootNavigator,
    refreshListenable: refresh,
    redirect: (context, route) {
      final phase = ref.read(sessionProvider).phase;
      final path = route.uri.path;
      if (phase == SessionPhase.restoring) {
        return path == '/loading' ? null : '/loading';
      }
      if (phase != SessionPhase.ready) {
        return path == '/connections' ? null : '/connections';
      }
      final preferences = ref.read(uiPreferencesProvider).asData?.value;
      if (preferences != null &&
          !preferences.setupCompleted &&
          path != '/setup' &&
          !path.startsWith('/settings/library-defaults')) {
        return '/setup';
      }
      if (path == '/loading' || path == '/connections') return '/';
      return null;
    },
    errorBuilder: (context, _) => Scaffold(
      body: Center(
        child: InkEmptyState(
          icon: InkIcons.compass,
          title: 'Page unavailable',
          message: 'This destination could not be found.',
          label: 'Go home',
          action: () => context.go('/'),
        ),
      ),
    ),
    routes: [
      GoRoute(
        name: 'reader-parent',
        path: '/reader-parent/:id',
        routes: [
          GoRoute(
            name: 'reader-parent-catalogue',
            path: 'browse',
            pageBuilder: (_, state) => page(
              state,
              InkoraShell(
                currentPath: state.uri.path,
                child: CatalogueScreen(
                  kind: CatalogueKind.series,
                  initialFilters: _genreFilters(state.uri.queryParameters),
                ),
              ),
            ),
            routes: [
              GoRoute(
                name: 'reader-parent-catalogue-detail',
                path: 'detail/:kind/:itemId',
                pageBuilder: (_, state) => page(
                  state,
                  _readerParentShell(
                    state.pathParameters['kind']!,
                    state.pathParameters['itemId']!,
                  ),
                ),
              ),
            ],
          ),
          GoRoute(
            name: 'reader-parent-book',
            path: 'book/:bookId',
            pageBuilder: (_, state) => page(
              state,
              _readerParentShell(
                CatalogueKind.book.name,
                state.pathParameters['bookId']!,
              ),
            ),
          ),
        ],
        pageBuilder: (_, state) => page(
          state,
          _readerParentShell(
            CatalogueKind.series.name,
            state.pathParameters['id']!,
          ),
          // Native reader surfaces stay live through the platform transition.
          allowSnapshotting: false,
        ),
      ),
      GoRoute(
        path: '/setup',
        pageBuilder: (_, state) => page(
          state,
          SetupScreen(editing: state.uri.queryParameters['edit'] == 'true'),
        ),
      ),
      GoRoute(
        name: 'reader',
        path: '/reader/:id',
        pageBuilder: (_, state) => page(
          state,
          ConfiguredReaderScreen(bookId: state.pathParameters['id']!),
        ),
      ),
      GoRoute(
        path: '/loading',
        pageBuilder: (context, state) => page(
          state,
          Scaffold(
            body: Center(
              child: CircularProgressIndicator(
                semanticsLabel: context.tr('Restoring session'),
              ),
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/connections',
        pageBuilder: (_, state) => page(state, const ConnectionScreen()),
      ),
      // Old links share the retained Home catalogue and its filters/scroll.
      GoRoute(
        path: '/libraries',
        redirect: (_, state) => Uri(
          path: '/',
          query: state.uri.hasQuery ? state.uri.query : null,
        ).toString(),
      ),
      ShellRoute(
        builder: (_, state, child) =>
            InkoraShell(currentPath: state.uri.path, child: child),
        routes: [
          GoRoute(
            path: '/',
            pageBuilder: (_, state) =>
                page(state, const LibraryScreen(), primary: true),
            routes: [
              GoRoute(
                name: 'library',
                path: 'library/:id',
                pageBuilder: (_, state) => page(
                  state,
                  LibraryScreen(
                    key: ValueKey(state.pathParameters['id']),
                    libraryId: state.pathParameters['id']!,
                  ),
                ),
              ),
              GoRoute(path: 'favorites', redirect: (_, _) => '/'),
              GoRoute(
                path: 'history',
                pageBuilder: (_, state) =>
                    page(state, const ReadingHistoryScreen()),
              ),
              GoRoute(
                path: 'about',
                pageBuilder: (_, state) => page(
                  state,
                  AboutScreen(
                    openUpdates: state.uri.queryParameters['updates'] == 'true',
                  ),
                ),
              ),
              GoRoute(
                name: 'catalogue',
                path: 'catalogue/:kind',
                redirect: (_, state) {
                  if (state.pathParameters['kind'] != 'book') return null;
                  final series = state.uri.queryParameters['series'];
                  if (series == null) return null;
                  return '/catalogue/series/${Uri.encodeComponent(series)}';
                },
                pageBuilder: (_, state) {
                  final kind = _catalogueKind(state.pathParameters['kind']);
                  if (kind == null) {
                    return page(
                      state,
                      const Center(
                        child: InkEmptyState(
                          icon: InkIcons.compass,
                          title: 'Unknown catalogue section.',
                        ),
                      ),
                    );
                  }
                  final query = state.uri.queryParameters;
                  final groupKind = CatalogueKind.values
                      .where(
                        (value) =>
                            value.name == query['groupKind'] &&
                            (value == CatalogueKind.collection ||
                                value == CatalogueKind.readlist),
                      )
                      .firstOrNull;
                  return page(
                    state,
                    CatalogueScreen(
                      kind: kind,
                      libraryId: query['library'],
                      seriesId: query['series'],
                      groupKind: groupKind,
                      groupId: groupKind == null ? null : query['group'],
                      ordered: query['ordered'] == 'true',
                      initialSort: CatalogueSort.values
                          .where((value) => value.name == query['sort'])
                          .firstOrNull,
                      initialFilters: _genreFilters(query),
                    ),
                  );
                },
              ),
              GoRoute(
                name: 'catalogue-detail',
                path: 'catalogue/:kind/:id',
                routes: [
                  GoRoute(
                    name: 'series-reader',
                    path: 'read/:bookId',
                    parentNavigatorKey: rootNavigator,
                    pageBuilder: (_, state) => page(
                      state,
                      ConfiguredReaderScreen(
                        bookId: state.pathParameters['bookId']!,
                      ),
                    ),
                  ),
                ],
                pageBuilder: (_, state) => page(
                  state,
                  _catalogueDetail(
                    state.pathParameters['kind'],
                    state.pathParameters['id']!,
                  ),
                ),
              ),
              GoRoute(
                name: 'downloads',
                path: 'downloads',
                pageBuilder: (_, state) => page(state, const DownloadsScreen()),
                routes: [
                  GoRoute(path: 'queue', redirect: (_, _) => '/downloads'),
                  GoRoute(
                    path: 'series/:id',
                    pageBuilder: (_, state) => page(
                      state,
                      DownloadsScreen(seriesId: state.pathParameters['id']),
                    ),
                  ),
                ],
              ),
              ShellRoute(
                // Settings and the pages it opens belong to one destination,
                // so the whole workspace slides in and out together.
                pageBuilder: (_, state, child) =>
                    page(state, SettingsWorkspace(child: child), slide: true),
                routes: [
                  // The page of settings is the index; each section is a
                  // sibling that the index pushes.
                  GoRoute(
                    path: 'settings',
                    pageBuilder: (_, state) =>
                        page(state, const SettingsScreen(), primary: true),
                  ),
                  GoRoute(
                    path: 'settings/servers',
                    pageBuilder: (_, state) =>
                        page(state, const ServersScreen()),
                  ),
                  GoRoute(
                    path: 'settings/library-defaults',
                    redirect: (_, state) =>
                        state.uri.path == '/settings/library-defaults'
                        ? '/settings/reading'
                        : null,
                    pageBuilder: (_, state) =>
                        page(state, const LibraryDefaultsScreen()),
                    routes: [
                      GoRoute(
                        path: ':id',
                        pageBuilder: (_, state) => page(
                          state,
                          LibraryDefaultsScreen(
                            libraryId: state.pathParameters['id'],
                          ),
                        ),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'settings/reading-profile/:id',
                    pageBuilder: (_, state) => page(
                      state,
                      ReadingProfileScreen(
                        profileId: state.pathParameters['id']!,
                      ),
                    ),
                  ),
                  GoRoute(
                    path: 'settings/:section',
                    redirect: (_, state) =>
                        state.pathParameters['section'] == 'sync'
                        ? '/settings'
                        : state.pathParameters['section'] == 'account'
                        ? '/settings/servers'
                        : null,
                    pageBuilder: (_, state) {
                      final section = state.pathParameters['section'];
                      return page(
                        state,
                        const {
                              'transfer',
                              'appearance',
                              'library-display',
                              'language',
                              'gestures',
                              'reading',
                              'reading-defaults',
                              'reader',
                              'quality',
                              'downloads',
                              'accessibility',
                              'diagnostics',
                            }.contains(section)
                            ? SettingsScreen(section: section)
                            : const Center(
                                child: InkEmptyState(
                                  icon: InkIcons.compass,
                                  title: 'Unknown settings section.',
                                ),
                              ),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

CatalogueKind? _catalogueKind(String? name) =>
    CatalogueKind.values.where((value) => value.name == name).firstOrNull;

MetadataFilters _genreFilters(Map<String, String> query) {
  final genre = query['genre'];
  return genre == null
      ? const MetadataFilters()
      : MetadataFilters.from({CatalogueFacet.genres: genre});
}

/// Shared detail body for the Home tree and the reader-parent tree. Unknown
/// kinds from stale or hand-written links render an empty state instead of
/// throwing.
Widget _catalogueDetail(String? kindName, String id) {
  final kind = _catalogueKind(kindName);
  return kind == null
      ? const Center(
          child: InkEmptyState(
            icon: InkIcons.compass,
            title: 'Unknown catalogue item.',
          ),
        )
      : CatalogueDetailScreen(kind: kind, id: id);
}

/// Reader-parent pages sit above the root reader, outside the Home shell, so
/// each carries its own shell highlighting the equivalent catalogue path.
Widget _readerParentShell(String kindName, String id) => InkoraShell(
  currentPath: '/catalogue/$kindName/$id',
  child: _catalogueDetail(kindName, id),
);

class _RouterRefresh extends ChangeNotifier {
  void notify() => notifyListeners();
}
