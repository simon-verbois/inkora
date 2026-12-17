import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_bottom_bar.dart';
import '../../../app/widgets/ink_divider.dart';
import '../../../app/widgets/ink_nested_back_scope.dart';
import '../../../app/widgets/ink_search_field.dart';
import '../../../app/widgets/ink_settings_section.dart';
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
  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  final _searchHandle = InkSearchHandle();

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Widget _sidebar(BuildContext context) {
    final selected = settingsSectionForPath(widget.path);
    final heading = Padding(
      padding: const EdgeInsets.only(bottom: InkSpace.xl),
      child: SizedBox(
        height: MediaQuery.textScalerOf(context).scale(24) + 32,
        child: Row(
          key: const Key('settings-sidebar-heading'),
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: LText(
                'Settings',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            // Opened from the bottom bar; the field has no visible part.
            InkSearchField(
              controller: _searchController,
              hint: 'Search settings',
              fieldKey: const Key('settings-sidebar-search'),
              handle: _searchHandle,
              showTrigger: false,
              centered: true,
              resultsBuilder: (context) {
                final results = settingsMenu(
                  context,
                  query: _query,
                  groupInset: 0,
                  entry: (entry, path) => InkSettingsRow(
                    key: ValueKey('settings-result-${entry.id}'),
                    icon: entry.icon,
                    title: context.tr(entry.title),
                    subtitle: path ?? entry.description,
                    onTap: () => context.go('/settings/${entry.id}'),
                  ),
                );
                return InkSearchResults(
                  itemCount: results.length,
                  itemBuilder: (_, index) => results[index],
                );
              },
              onChanged: (value) {
                final query = value.toLowerCase().trim();
                if (query != _query) setState(() => _query = query);
              },
              onClear: () {
                _searchController.clear();
                if (_query.isNotEmpty) setState(() => _query = '');
              },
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
                  if (_query.isEmpty) ...[
                    const InkDivider(height: InkSpace.sm),
                    SettingsNavTile(
                      key: const Key('settings-category-about'),
                      selected: false,
                      leading: const Icon(InkIcons.info, size: 22),
                      title: const LText('About Inkora'),
                      onTap: () => context.push('/about'),
                    ),
                  ],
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
  Widget build(BuildContext context) => InkNestedBackScope(
    child: LayoutBuilder(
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
                child: SettingsPaneScope(wide: wide, child: widget.child),
              ),
            ],
          ),
        );
        // Paint both panes on one surface so Back reveals Home around Settings.
        return InkBottomBarSlot(
          // The sidebar's search belongs to the bottom bar in the wide layout;
          // the compact index registers its own.
          enabled: wide,
          actions: InkBottomBarActions(
            onSearch: _searchHandle.open,
            searchFocus: _searchHandle.focusNode,
            searchLabel: 'Search settings',
            searchKey: const Key('settings-search-toggle'),
          ),
          child: ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: layout,
          ),
        );
      },
    ),
  );
}
