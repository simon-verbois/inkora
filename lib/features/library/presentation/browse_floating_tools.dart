import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_feedback.dart';
import '../../../app/widgets/ink_surface.dart';

/// Round floating control of Home and every browse page: generous target and
/// the shared overlay surface, no scroll listener or per-frame rebuild owner.
class BrowseFloatingAction extends StatelessWidget {
  const BrowseFloatingAction({
    super.key,
    required this.tooltip,
    required this.onPressed,
    required this.icon,
  });
  final String tooltip;
  final VoidCallback onPressed;
  final IconData icon;

  /// Round floating action diameter; stays above the 48 dp touch target.
  static const size = 52.0;

  /// Width from the screen edge to the actions' inner edge: the 16 dp margin,
  /// the action and a 12 dp gap. Notifications stop short of it.
  static const reservedEnd = InkSpace.lg + size + InkSpace.md;

  @override
  Widget build(BuildContext context) => InkOverlaySurface(
    backdrop: false,
    circular: true,
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(size),
        backgroundColor: Colors.transparent,
        foregroundColor: InkoraTheme.brandColorOf(context),
        shape: const CircleBorder(),
      ),
      icon: Icon(icon, size: 24),
    ),
  );
}

/// The one control layout of Home, catalogue pages (genre, library,
/// collection, reading list) and Downloads: bottom-right round actions, an
/// optional [library] choice above the Filters button with its badge. Sort,
/// reading status and saved searches live in the Filters panel, so pages
/// cannot drift apart.
class BrowseFloatingTools extends StatelessWidget {
  const BrowseFloatingTools({
    super.key,
    required this.onFilters,
    required this.filtersActive,
    this.filtersKey = const Key('catalogue-floating-filters'),
    this.library,
  });
  final VoidCallback onFilters;
  final bool filtersActive;
  final Key filtersKey;
  final Widget? library;

  @override
  Widget build(BuildContext context) => InkNotificationClearance(
    reservedEnd: BrowseFloatingAction.reservedEnd,
    child: Column(
      key: const Key('catalogue-floating-actions'),
      mainAxisSize: MainAxisSize.min,
      children: [
        if (library != null) ...[library!, const SizedBox(height: 12)],
        Badge(
          isLabelVisible: filtersActive,
          child: BrowseFloatingAction(
            key: filtersKey,
            tooltip: context.tr('Filters'),
            onPressed: onFilters,
            icon: InkIcons.slidersHorizontal,
          ),
        ),
      ],
    ),
  );
}

/// Bottom spacer that lets the last row scroll clear of the floating tools and
/// the system navigation area.
///
/// [hosted] pages hand their tools to the bottom bar: the shell already adds
/// the bar's height to the bottom padding, so only a small gap remains.
class BrowseToolsClearance extends StatelessWidget {
  const BrowseToolsClearance({super.key, this.hosted = false});
  final bool hosted;

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: hosted ? 8 : 152 + MediaQuery.paddingOf(context).bottom);
}
