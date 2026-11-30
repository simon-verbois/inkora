import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_motion.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_divider.dart';
import 'settings_adaptive_layout.dart';
import 'settings_navigation.dart';

String settingsSectionForPath(String path) {
  final section = path.split('/').elementAtOrNull(2);
  return switch (section) {
    null || '' => 'servers',
    'reading-defaults' || 'library-defaults' => 'reading',
    _ => section,
  };
}

/// The sidebar and its navigator share the Settings route. Keep the navigator
/// in one slot across category changes and window resizes.
class SettingsWorkspace extends StatefulWidget {
  const SettingsWorkspace({super.key, required this.path, required this.child});
  final String path;
  final Widget child;

  @override
  State<SettingsWorkspace> createState() => _SettingsWorkspaceState();
}

class _SettingsWorkspaceState extends State<SettingsWorkspace> {
  String _query = '';
  bool _searchOpen = false;
  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final _searchTriggerFocus = FocusNode();

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    _searchTriggerFocus.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    setState(() {
      _searchOpen = !_searchOpen;
      if (!_searchOpen) {
        _query = '';
        _searchController.clear();
      }
    });
    final opening = _searchOpen;
    if (!opening) _searchFocus.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _searchOpen != opening) return;
      final target = opening ? _searchFocus : _searchTriggerFocus;
      if (target.context != null) target.requestFocus();
    });
  }

  Widget _sidebar(BuildContext context) {
    final selected = settingsSectionForPath(widget.path);
    final heading = Padding(
      padding: const EdgeInsets.only(bottom: InkSpace.xl),
      child: SizedBox(
        height: MediaQuery.textScalerOf(context).scale(24) + 32,
        child: Stack(
          key: const Key('settings-sidebar-heading'),
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: _searchOpen,
              child: ExcludeFocus(
                excluding: _searchOpen,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    IconButton(
                      key: const Key('settings-sidebar-back'),
                      tooltip: MaterialLocalizations.of(context)
                          .backButtonTooltip,
                      onPressed: () => Navigator.of(context).canPop()
                          ? Navigator.of(context).pop()
                          : context.go('/'),
                      icon: const Icon(InkIcons.caretLeft),
                    ),
                    Expanded(
                      child: LText(
                        'Settings',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      key: const Key('settings-sidebar-search-toggle'),
                      focusNode: _searchTriggerFocus,
                      tooltip: context.tr('Search settings'),
                      icon: const Icon(InkIcons.magnifyingGlass),
                      onPressed: _toggleSearch,
                    ),
                  ],
                ),
              ),
            ),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: _searchOpen ? 1 : 0),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : InkoraMotion.tab,
              curve: Curves.easeOutCubic,
              builder: (context, value, child) => Offstage(
                offstage: value == 0,
                child: ClipRect(
                  key: const Key('settings-sidebar-search-reveal'),
                  clipper: _SearchRevealClipper(value),
                  child: child,
                ),
              ),
              child: ExcludeFocus(
                excluding: !_searchOpen,
                child: ExcludeSemantics(
                  excluding: !_searchOpen,
                  child: IgnorePointer(
                    ignoring: !_searchOpen,
                    child: SettingsSearchField(
                      fieldKey: const Key('settings-sidebar-search'),
                      controller: _searchController,
                      focusNode: _searchFocus,
                      onClose: _toggleSearch,
                      onChanged: (value) {
                        final query = value.toLowerCase().trim();
                        if (query != _query) setState(() => _query = query);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return SafeArea(
      child: SizedBox(
        width: 248,
        child: Padding(
          key: const Key('settings-sidebar'),
          padding: const EdgeInsetsDirectional.only(
            start: InkSpace.lg,
            top: InkSpace.lg,
          ),
          child: Stack(
            children: [
              ListView(
                controller: _scrollController,
                primary: false,
                key: const PageStorageKey('settings-sidebar-scroll'),
                padding: const EdgeInsets.only(bottom: InkSpace.xl),
                children: [
                  heading,
                  ...settingsMenu(
                    context,
                    query: _query,
                    entry: (entry, path) => SettingsNavTile(
                      key: ValueKey('settings-category-${entry.id}'),
                      selected: selected == entry.id,
                      leading: Icon(entry.icon, size: 22),
                      title: LText(entry.title),
                      subtitle: path == null ? null : Text(path),
                      onTap: () {
                        if (widget.path != '/settings/${entry.id}' &&
                            !(widget.path == '/settings' &&
                                entry.id == 'servers')) {
                          context.go('/settings/${entry.id}');
                        }
                      },
                    ),
                  ),
                ],
              ),
              PositionedDirectional(
                start: 0,
                end: 0,
                bottom: 0,
                height: 18,
                child: IgnorePointer(
                  child: DecoratedBox(
                    key: const Key('settings-sidebar-bottom-fade'),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Theme.of(context).scaffoldBackgroundColor
                              .withValues(alpha: 0),
                          Theme.of(context).scaffoldBackgroundColor,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final wide = useSettingsSidebar(context, bounds.maxWidth);
      final layout = ScrollConfiguration(
        behavior: wide
            ? ScrollConfiguration.of(context).copyWith(scrollbars: false)
            : ScrollConfiguration.of(context),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide) _sidebar(context),
            if (wide)
              InkVerticalDivider(
                key: const Key('settings-sidebar-divider'),
                width: 16,
                thickness: 1,
                indent: 16,
                endIndent: 16,
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            Expanded(
              key: const ValueKey('settings-category-pane'),
              // Wide categories have no app bar, so the pane applies the
              // status-bar inset; the SafeArea stays mounted in both states.
              child: SafeArea(
                top: wide,
                left: false,
                right: false,
                bottom: false,
                child: SettingsPaneScope(wide: wide, child: widget.child),
              ),
            ),
          ],
        ),
      );
      // Paint both panes on one surface so Back reveals Home around Settings.
      return ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: layout,
      );
    },
  );
}

/// Reveal the full-width field from its adjacent search icon without relayout.
class _SearchRevealClipper extends CustomClipper<Rect> {
  const _SearchRevealClipper(this.fraction);
  final double fraction;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(size.width * (1 - fraction), 0, size.width, size.height);

  @override
  bool shouldReclip(_SearchRevealClipper oldClipper) =>
      fraction != oldClipper.fraction;
}
