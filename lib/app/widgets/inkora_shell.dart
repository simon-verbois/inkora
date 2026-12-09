import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_strings.dart';
import '../../features/connection/application/session_controller.dart';
import '../../features/settings/application/ui_preferences_provider.dart';
import '../../features/updates/presentation/update_prompt.dart';
import '../icons/inkora_icons.dart';
import '../theme/inkora_theme.dart';
import 'ink_bottom_bar.dart';

/// Shared offline framing and bottom navigation around the Home-backed page
/// stack. The bar belongs to the shell, so it stays still while pages slide;
/// it shows on the four primary destinations only.
class InkoraShell extends ConsumerStatefulWidget {
  const InkoraShell({super.key, required this.child, this.currentPath = '/'});
  final Widget child;
  final String currentPath;

  @override
  ConsumerState<InkoraShell> createState() => _InkoraShellState();
}

class _InkoraShellState extends ConsumerState<InkoraShell> {
  final _bar = InkBottomBarController();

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
          // Pages already reserve the system inset: they also clear the bar.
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
            if (show && floating)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _FloatingLayer(
                  selected: destination,
                  onSelect: _select,
                  actions: actions,
                ),
              ),
            if (show && !floating && hasActions)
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
        (value) => value.asData?.value.floatingNavigation ?? true,
      ),
    );
    // Detail artwork extends behind the status bar at every window width.
    // Each pane/header keeps its own controls inside the relevant safe area.
    final fullBleedDetails =
        !offline &&
        (widget.currentPath.startsWith('/catalogue/series/') ||
            widget.currentPath.startsWith('/catalogue/book/'));
    // The Scaffold below consumes the view insets, so read them out here.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      body: Builder(
        builder: (context) => SafeArea(
          top: !fullBleedDetails,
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
}

/// The floating capsule with a soft fade confined behind it: content scrolls
/// beneath, and the layer never intercepts touches outside the controls.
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
  Widget build(BuildContext context) {
    final canvas = Theme.of(context).scaffoldBackgroundColor;
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, .6],
                  colors: [canvas.withValues(alpha: 0), canvas],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            InkBottomBarMetrics.margin,
            InkSpace.xl,
            InkBottomBarMetrics.margin,
            InkBottomBarMetrics.margin + MediaQuery.paddingOf(context).bottom,
          ),
          child: InkFloatingBar(
            selected: selected,
            onSelect: onSelect,
            actions: actions,
          ),
        ),
      ],
    );
  }
}
