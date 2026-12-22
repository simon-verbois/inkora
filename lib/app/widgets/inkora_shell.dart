import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_strings.dart';
import '../../features/connection/application/session_controller.dart';
import '../../features/connection/domain/session.dart';
import '../../features/library/presentation/library_drawer.dart';
import '../../features/settings/application/ui_preferences_provider.dart';
import '../../features/updates/presentation/update_prompt.dart';
import '../icons/inkora_icons.dart';
import '../theme/inkora_motion.dart';
import '../theme/inkora_theme.dart';
import 'ink_bottom_bar.dart';
import 'ink_nested_back_scope.dart';

/// Shared offline framing and bottom navigation around the Home-backed page
/// stack. The bar belongs to the shell, so it stays still while pages slide;
/// it shows on the four primary destinations and on every Settings page.
class InkoraShell extends ConsumerStatefulWidget {
  const InkoraShell({super.key, required this.child, this.currentPath = '/'});
  final Widget child;
  final String currentPath;

  static void openNavigation(BuildContext context) {
    final shell = context.findAncestorStateOfType<_InkoraShellState>();
    if (shell != null) unawaited(shell._openNavigation());
  }

  @override
  ConsumerState<InkoraShell> createState() => _InkoraShellState();
}

class _InkoraShellState extends ConsumerState<InkoraShell> {
  final _bar = InkBottomBarController();
  bool _drawerOpen = false;

  @override
  void initState() {
    super.initState();
    // GitHub build only, once per launch; any other build returns at once.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(offerUpdateAtLaunch(context));
    });
  }

  @override
  void dispose() {
    _bar.dispose();
    super.dispose();
  }

  void _select(InkNavDestination destination) {
    if (destination == InkNavDestination.libraries) {
      unawaited(openLibraryDrawer(context));
      return;
    }
    if (destination.path != widget.currentPath) {
      GoRouter.of(context).go(destination.path);
    }
  }

  Widget _pages(
    BuildContext context,
    Widget child, {
    required bool floating,
    required bool keyboard,
  }) {
    final destination = InkNavDestination.of(widget.currentPath);
    // The bar hides with the keyboard rather than riding above it.
    final show = destination != null && !keyboard;
    return ListenableBuilder(
      listenable: _bar,
      child: child,
      builder: (context, child) {
        final actions = _bar.actions;
        final hasActions = actions != null && !actions.isEmpty;
        final media = MediaQuery.of(context);
        // Pages draw their own bottom inset; these reserves are added to it
        // (the attached bar consumes the inset itself).
        final reserve = !show
            ? 0.0
            : floating
            ? InkBottomBarMetrics.floatingReserve(context, actions: hasActions)
            : hasActions
            ? InkBottomBarMetrics.attachedActionsReserve(context)
            : 0.0;
        Widget content = InkBottomBarScope(
          controller: _bar,
          reserve: show && floating ? reserve : 0,
          floating: floating,
          child: child!,
        );
        if (show) {
          final bottom = floating ? media.padding.bottom + reserve : reserve;
          final viewBottom = floating
              ? media.viewPadding.bottom + reserve
              : reserve;
          content = MediaQuery(
            data: media.copyWith(
              padding: media.padding.copyWith(bottom: bottom),
              viewPadding: media.viewPadding.copyWith(bottom: viewBottom),
            ),
            child: content,
          );
        }
        if (!show) return content;
        final stack = Stack(
          children: [
            Positioned.fill(child: content),
            if (floating)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _FloatingLayer(
                  selected: destination,
                  onSelect: _select,
                  actions: actions,
                ),
              )
            else if (hasActions)
              Positioned(
                right: InkSpace.lg,
                bottom: InkSpace.lg,
                child: InkBottomBarActionsRow(actions: actions),
              ),
          ],
        );
        return floating
            ? stack
            : Column(
                children: [
                  Expanded(child: stack),
                  InkAttachedBar(selected: destination, onSelect: _select),
                ],
              );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final offline = ref.watch(sessionProvider.select((s) => s.offline));
    final floating = ref.watch(
      uiPreferencesProvider.select(
        (value) => value.asData?.value.floatingNavigation ?? false,
      ),
    );
    // The Scaffold below consumes the view insets, so read them out here.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return InkNestedBackScope(
      child: _scaffold(context, offline, floating, keyboard),
    );
  }

  Widget _scaffold(
    BuildContext context,
    bool offline,
    bool floating,
    bool keyboard,
  ) {
    return Scaffold(
      body: Builder(
        builder: (context) => SafeArea(
          bottom: false,
          child: Column(
            children: [
              if (offline)
                Material(
                  key: const ValueKey('offline-banner'),
                  color: InkoraColors.of(context).raised,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: InkSpace.lg,
                      vertical: InkSpace.sm,
                    ),
                    child: Row(
                      children: [
                        Icon(InkIcons.cloudSlash, size: 18),
                        SizedBox(width: InkSpace.sm),
                        Expanded(
                          child: LText(
                            'Offline · saved catalogue and downloaded books remain available.',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                key: const ValueKey('shell-pages'),
                child: _pages(
                  context,
                  widget.child,
                  floating: floating,
                  keyboard: keyboard,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openNavigation() async {
    if (_drawerOpen) return;
    _drawerOpen = true;
    final destination = InkNavDestination.of(widget.currentPath);
    final session = ref.read(sessionProvider).session;
    final motion = InkoraMotion.fastStyle(context);
    final direction = Directionality.of(context);
    final route = RawDialogRoute<String>(
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      transitionDuration: motion.duration ?? Duration.zero,
      pageBuilder: (context, _, _) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: _navigationDrawer(context, destination, session),
      ),
      transitionBuilder: (context, animation, _, child) => SlideTransition(
        position: animation.drive(
          Tween(
            begin: Offset(direction == TextDirection.ltr ? -1 : 1, 0),
            end: Offset.zero,
          ).chain(CurveTween(curve: Curves.easeOutCubic)),
        ),
        child: child,
      ),
    );
    final path = await Navigator.of(context, rootNavigator: true).push(route);
    await route.completed;
    _drawerOpen = false;
    if (!mounted || path == null) return;
    if (path == InkNavDestination.libraries.path) {
      await openLibraryDrawer(context);
    } else {
      context.go(path);
    }
  }

  Widget _navigationDrawer(
    BuildContext context,
    InkNavDestination? selected,
    SavedSession? session,
  ) {
    final colors = Theme.of(context).colorScheme;
    return Drawer(
      key: const Key('home-navigation-drawer'),
      width: (MediaQuery.sizeOf(context).width * .85).clamp(0, 330),
      shape: const RoundedRectangleBorder(),
      backgroundColor: colors.surface,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(InkSpace.sm),
          children: [
            Card(
              color: colors.surfaceContainerHigh,
              child: ListTile(
                leading: const CircleAvatar(child: Icon(InkIcons.user)),
                title: Text(session?.user.email ?? 'Inkora'),
                subtitle: session == null
                    ? null
                    : Text(session.endpoint.uri.host),
                onTap: () => Navigator.pop(context, '/settings/servers'),
              ),
            ),
            const SizedBox(height: InkSpace.sm),
            for (final destination in [
              ...InkNavDestination.tabs,
              InkNavDestination.history,
              InkNavDestination.settings,
            ]) ...[
              if (destination == InkNavDestination.settings) const Divider(),
              ListTile(
                key: ValueKey('home-menu-${destination.name}'),
                selected: destination == selected,
                leading: Icon(destination.icon),
                title: LText(destination.label),
                onTap: () => Navigator.pop(context, destination.path),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The floating capsule and its action slots: content scrolls beneath, and the
/// layer never intercepts touches outside the controls.
class _FloatingLayer extends StatelessWidget {
  const _FloatingLayer({
    required this.selected,
    required this.onSelect,
    required this.actions,
  });
  final InkNavDestination selected;
  final ValueChanged<InkNavDestination> onSelect;
  final InkBottomBarActions? actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      InkBottomBarMetrics.margin,
      0,
      InkBottomBarMetrics.margin,
      InkBottomBarMetrics.bottomGapOf(context),
    ),
    child: InkFloatingBar(
      selected: selected,
      onSelect: onSelect,
      actions: actions,
    ),
  );
}
