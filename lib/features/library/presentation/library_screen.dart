import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/widgets/ink_divider.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../connection/application/session_controller.dart';
import '../../settings/application/ui_preferences_provider.dart';
import '../../settings/domain/ui_preferences.dart';
import '../application/catalogue_providers.dart';
import '../application/cover_providers.dart';
import '../domain/catalogue.dart';
import '../domain/resume_entry.dart';
import 'catalogue_screen.dart';
import 'resume_carousel.dart';
import 'volume_actions.dart';

/// The library catalogue is the home destination, with saved reading above it.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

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
      if (mounted &&
          GoRouter.of(context).routeInformationProvider.value.uri.path == '/') {
        unawaited(_refreshResume());
      }
    });
  }

  Future<void> _refreshResume({bool force = false}) async {
    try {
      final repository = await ref.read(resumeRepositoryProvider.future);
      if (!mounted) return;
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
    return const CatalogueScreen(
      kind: CatalogueKind.series,
      embedded: true,
      header: _ResumeSection(),
    );
  }
}

/// Independent from the catalogue feed: resume updates never rebuild its grid.
/// Continue reading shows in-progress positions from the existing account-scoped,
/// library-visibility-filtered snapshot; On Deck is reserved for series actions.
class _ResumeSection extends ConsumerWidget {
  const _ResumeSection();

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
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const InkEmptyState(
        icon: InkIcons.cloudSlash,
        title: 'Reading history unavailable',
      ),
      data: (entries) {
        final reading = [
          for (final entry in entries)
            if (!entry.onDeck) entry,
        ];
        if (reading.isEmpty) return const SizedBox.shrink();
        final window = MediaQuery.sizeOf(context);
        final columns = ref.watch(
          uiPreferencesProvider.select(
            (p) => (p.asData?.value ?? const UiPreferences()).homeColumnsFor(
              window.width,
              window.height,
            ),
          ),
        );
        return Column(
          children: [
            Padding(
              // No side margins: the carousel runs to both screen edges so the
              // neighbouring cards show there and the row visibly scrolls.
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 12),
              child: InkPanel(
                framed: false,
                title: 'Continue reading',
                titleInset: 16,
                child: ResumeCarousel(
                  entries: reading,
                  columns: columns,
                  bleed: 16,
                  onMarkReading: accountId == null
                      ? null
                      : (entry, read) =>
                            _mark(context, ref, entry, accountId, read: read),
                ),
              ),
            ),
            Padding(
              key: const Key('home-section-separator'),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: const InkDivider(height: 1),
            ),
          ],
        );
      },
    );
  }
}
