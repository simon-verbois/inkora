import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_strings.dart';
import '../../features/connection/application/session_controller.dart';
import '../../features/library/presentation/library_drawer.dart';
import '../../features/library/presentation/series_detail_screen.dart';
import '../../features/updates/presentation/update_prompt.dart';
import '../icons/inkora_icons.dart';
import '../theme/inkora_motion.dart';
import '../theme/inkora_theme.dart';
import 'ink_bottom_bar.dart';
import 'ink_nested_back_scope.dart';

/// Shared offline framing and bottom navigation around the Home-backed page
/// stack. The bar belongs to the shell, so it stays still while pages slide;
/// it shows on the three primary destinations and on every Settings page.
class InkoraShell extends ConsumerStatefulWidget {
  const InkoraShell({super.key, required this.child, this.currentPath = '/'});
  final Widget child;
  final String currentPath;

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
  final _viewportKey = GlobalKey();
  ui.Image? _outgoing;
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
    // Moving inside one destination (library to library) fades instead.
    if (MediaQuery.disableAnimationsOf(context) ||
        current == destination ||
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
    final tabs = InkNavDestination.tabs;
    _slideDirection = tabs.indexOf(destination) < tabs.indexOf(current!)
        ? -1
        : 1;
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
                          clipper: _ToolbarClip(top),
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
        // Pages scroll under the floating bar and keep their end clear of it.
        final barExtent = show ? InkNavigationBar.extentOf(context) : 0.0;
        final bottom =
            barExtent +
            (showActions ? InkBottomBarMetrics.actionsReserve(context) : 0.0);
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
                  bottom: barExtent + InkSpace.lg,
                  child: InkBottomBarActionsRow(actions: actions),
                ),
            ],
          ),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            AnimatedBuilder(
              animation: _slide,
              child: viewport,
              builder: (context, child) => InkoraViewportMotion(
                active: _slide.isAnimating,
                child: child!,
              ),
            ),
            // Fades what passes under the bar, as in Shokz Filler: gone from
            // just above it to the bottom edge. A plain gradient: no layer, no
            // blur.
            if (show)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: InkNavigationBar.extentOf(context),
                child: const _BottomFade(),
              ),
            if (show)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: InkNavigationBar(
                  selected: destination,
                  onSelect: _select,
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final offline = ref.watch(sessionProvider.select((s) => s.offline));
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    // Lists scroll under the status bar and fade out there, and a series page
    // draws its cover up to the top. The offline banner still needs the inset.
    final immersive =
        !offline &&
        (_scrollsUnderStatusBar(widget.currentPath) ||
            MediaQuery.sizeOf(context).width <
                    SeriesDetailScreen.paneBreakpoint &&
                _isSeriesPage(widget.currentPath));
    return InkNestedBackScope(
      child: Scaffold(
        body: SafeArea(
          top: !immersive,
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
}

/// The destinations under a floating toolbar, which handles the inset itself.
bool _scrollsUnderStatusBar(String path) =>
    path == InkNavDestination.home.path ||
    path == InkNavDestination.downloads.path ||
    path == InkNavDestination.settings.path ||
    path.startsWith('/library/');

/// Also true for the reader opened above a series, so the page underneath
/// does not move.
bool _isSeriesPage(String path) {
  final segments = Uri(path: path).pathSegments;
  final kind = segments.indexOf('series');
  return kind > 0 &&
      segments.length > kind + 1 &&
      (segments[kind - 1] == 'catalogue' || segments[kind - 1] == 'detail');
}

class _BottomFade extends StatelessWidget {
  const _BottomFade();

  @override
  Widget build(BuildContext context) {
    final page = Theme.of(context).scaffoldBackgroundColor;
    return IgnorePointer(
      child: DecoratedBox(
        key: const Key('navigation-fade'),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0, .4, 1],
            colors: [
              page.withValues(alpha: 0),
              page.withValues(alpha: .82),
              page.withValues(alpha: .94),
            ],
          ),
        ),
      ),
    );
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
