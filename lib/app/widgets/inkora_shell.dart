import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_strings.dart';
import '../../features/connection/application/session_controller.dart';
import '../../features/connection/domain/session.dart';
import '../../features/library/presentation/library_drawer.dart';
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

  static Future<void> chooseLibrary(BuildContext context) {
    final shell = context.findAncestorStateOfType<_InkoraShellState>();
    return shell?._openLibraries() ?? openLibraryDrawer(context);
  }

  /// Move the content of a primary destination beneath its fixed toolbar.
  static Widget destinationBody(
    BuildContext context,
    Widget child, {
    double top = 0,
  }) {
    final shell = context.findAncestorStateOfType<_InkoraShellState>();
    return shell?._animatedViewport(child, top: top) ?? child;
  }

  @override
  ConsumerState<InkoraShell> createState() => _InkoraShellState();
}

class _InkoraShellState extends ConsumerState<InkoraShell>
    with SingleTickerProviderStateMixin {
  final _bar = InkBottomBarController();
  bool _drawerOpen = false;
  final _viewportKey = GlobalKey();
  ui.Image? _outgoing;
  double _outgoingTop = 0;
  int _slideDirection = 1;
  late final _slide =
      AnimationController(
        vsync: this,
        duration: InkoraMotion.navigationViewport,
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) _clearOutgoing();
      });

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
    _slide.dispose();
    _clearOutgoing();
    _bar.dispose();
    super.dispose();
  }

  void _clearOutgoing() {
    _outgoing?.dispose();
    _outgoing = null;
  }

  bool _startViewportSlide(InkNavDestination destination) {
    final current = InkNavDestination.of(widget.currentPath);
    _slide.stop();
    _clearOutgoing();
    if (MediaQuery.disableAnimationsOf(context) ||
        !InkNavDestination.tabs.contains(current) ||
        !InkNavDestination.tabs.contains(destination) ||
        widget.currentPath.startsWith('/catalogue/')) {
      return false;
    }
    final boundary = _viewportKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary ||
        !boundary.hasSize ||
        boundary.size.isEmpty ||
        boundary.debugNeedsPaint) {
      return false;
    }
    _outgoing = boundary.toImageSync(
      pixelRatio: math.min(MediaQuery.devicePixelRatioOf(context), 2),
    );
    _outgoingTop = current == InkNavDestination.downloads
        ? 0
        : Theme.of(context).appBarTheme.toolbarHeight ?? kToolbarHeight;
    _slideDirection = destination.index < current!.index ? -1 : 1;
    _slide.forward(from: 0);
    return true;
  }

  Future<void> _openLibraries() => openLibraryDrawer(
    context,
    onSelect: (id) {
      final slide = _startViewportSlide(InkNavDestination.libraries);
      context.goNamed(
        'library',
        pathParameters: {'id': id},
        extra: slide ? InkoraRouteMotion.viewport : null,
      );
    },
  );

  void _select(InkNavDestination destination) {
    if (destination == InkNavDestination.libraries) {
      unawaited(_openLibraries());
    } else if (destination.path != widget.currentPath) {
      final slide = _startViewportSlide(destination);
      context.go(
        destination.path,
        extra: slide ? InkoraRouteMotion.viewport : null,
      );
    }
  }

  int _direction(BuildContext context) =>
      Directionality.of(context) == TextDirection.rtl
      ? -_slideDirection
      : _slideDirection;

  double get _progress =>
      _slide.isAnimating ? Curves.easeInOut.transform(_slide.value) : 1;

  Offset _incomingOffset(BuildContext context) =>
      Offset(_direction(context) * (1 - _progress), 0);

  Widget _animatedViewport(Widget child, {required double top}) => Builder(
    builder: (context) {
      final current = ModalRoute.isCurrentOf(context) ?? false;
      return AnimatedBuilder(
        animation: _slide,
        child: child,
        builder: (context, child) {
          final outgoing = current ? _outgoing : null;
          return ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (outgoing != null)
                  Positioned.fill(
                    top: -top,
                    child: FractionalTranslation(
                      translation: Offset(-_direction(context) * _progress, 0),
                      child: IgnorePointer(
                        child: ClipRect(
                          clipper: _ToolbarClip(_outgoingTop),
                          child: RawImage(image: outgoing, fit: BoxFit.fill),
                        ),
                      ),
                    ),
                  ),
                FractionalTranslation(
                  key: const Key('navigation-incoming-viewport'),
                  translation: current ? _incomingOffset(context) : Offset.zero,
                  child: child,
                ),
              ],
            ),
          );
        },
      );
    },
  );

  Widget _pages(BuildContext context, Widget child, {required bool keyboard}) {
    final destination = InkNavDestination.of(widget.currentPath);
    final show = destination != null && !keyboard;
    return ListenableBuilder(
      listenable: _bar,
      child: child,
      builder: (context, child) {
        final actions = _bar.actions;
        final showActions = show && actions != null && !actions.isEmpty;
        final media = MediaQuery.of(context);
        final bottom = showActions
            ? InkBottomBarMetrics.attachedActionsReserve(context)
            : 0.0;
        final content = InkBottomBarScope(controller: _bar, child: child!);
        final viewport = RepaintBoundary(
          key: _viewportKey,
          child: Stack(
            fit: StackFit.expand,
            children: [
              show
                  ? MediaQuery(
                      data: media.copyWith(
                        padding: media.padding.copyWith(bottom: bottom),
                        viewPadding: media.viewPadding.copyWith(bottom: bottom),
                      ),
                      child: content,
                    )
                  : content,
              if (showActions)
                Positioned(
                  right: InkSpace.lg,
                  bottom: InkSpace.lg,
                  child: InkBottomBarActionsRow(actions: actions),
                ),
            ],
          ),
        );
        return Column(
          children: [
            Expanded(
              child: AnimatedBuilder(
                animation: _slide,
                child: viewport,
                builder: (context, child) => InkoraViewportMotion(
                  active: _slide.isAnimating,
                  child: child!,
                ),
              ),
            ),
            if (show) InkAttachedBar(selected: destination, onSelect: _select),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final offline = ref.watch(sessionProvider.select((s) => s.offline));
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return InkNestedBackScope(
      child: Scaffold(
        body: SafeArea(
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
                child: Builder(
                  builder: (context) =>
                      _pages(context, widget.child, keyboard: keyboard),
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
    final reduced = MediaQuery.disableAnimationsOf(context);
    final direction = Directionality.of(context);
    final route = _NavigationDrawerRoute(
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: const Color(0x99000000),
      transitionDuration: reduced
          ? Duration.zero
          : InkoraMotion.navigationDrawer,
      pageBuilder: (context, _, _) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: _navigationDrawer(context, destination, session),
      ),
      transitionBuilder: (context, animation, _, child) => SlideTransition(
        position: animation.drive(
          Tween(
            begin: Offset(direction == TextDirection.ltr ? -1 : 1, 0),
            end: Offset.zero,
          ),
        ),
        child: child,
      ),
    );
    final path = await Navigator.of(context, rootNavigator: true).push(route);
    await route.completed;
    _drawerOpen = false;
    if (!mounted || path == null) return;
    if (path == InkNavDestination.libraries.path) {
      await _openLibraries();
    } else {
      final item = InkNavDestination.of(path);
      if (item != null && item.path == path) {
        _select(item);
      } else {
        context.go(path);
      }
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

/// The native Drawer flings its controller on open and close. Keep the same
/// spring while the shell presents it as a dismissible root route.
class _NavigationDrawerRoute extends RawDialogRoute<String> {
  _NavigationDrawerRoute({
    required super.pageBuilder,
    required super.barrierLabel,
    required super.barrierColor,
    required super.transitionDuration,
    required super.transitionBuilder,
  });

  @override
  AnimationController createAnimationController() =>
      transitionDuration == Duration.zero
      ? super.createAnimationController()
      : _DrawerAnimationController(
          vsync: navigator!,
          duration: transitionDuration,
        );
}

class _DrawerAnimationController extends AnimationController {
  _DrawerAnimationController({required super.vsync, required super.duration});

  @override
  TickerFuture forward({double? from}) {
    if (from != null) value = from;
    return fling();
  }

  @override
  TickerFuture reverse({double? from}) {
    if (from != null) value = from;
    return fling(velocity: -1);
  }
}

class _ToolbarClip extends CustomClipper<Rect> {
  const _ToolbarClip(this.top);

  final double top;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, top.clamp(0, size.height), size.width, size.height);

  @override
  bool shouldReclip(_ToolbarClip oldClipper) => oldClipper.top != top;
}
