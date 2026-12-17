import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_settings_section.dart';
import '../../../app/widgets/inkora_widgets.dart';

/// Two useful panes need a 248px menu and at least 736px of form space.
/// Window geometry, rather than device identity, handles split-screen as well.
bool useWideSettings(BuildContext context, double width) {
  final size = MediaQuery.sizeOf(context);
  final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
  return width >= 1000 && size.width > size.height && textScale <= 1.3;
}

/// Settings can keep its menu beside the form in portrait and split screen.
bool useSettingsSidebar(BuildContext context, double width) {
  final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
  final hasRoomForTwoPanes = width >= 800 && width >= 264 + 536 * textScale;
  return textScale <= 1.3 &&
      hasRoomForTwoPanes &&
      (width >= 1000 || MediaQuery.sizeOf(context).height >= 600);
}

/// Shared chrome for routed settings and the controls embedded in guided setup.
/// Routed subpages keep their title and Back action above the scrollable form.
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.title,
    required this.child,
    this.embedded = false,
    this.showBack = true,
    this.backLocation = '/settings',
    this.maxWidth = InkoraLayout.maxSettingsWidth,
  });

  final Widget title;
  final Widget child;
  final bool embedded;
  final bool showBack;
  final String backLocation;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final wide = SettingsPaneScope.wideOf(context);
    final titleHeading = Semantics(
      key: const Key('settings-pane-title'),
      header: true,
      child: DefaultTextStyle.merge(
        style: InkSettingsHeading.titleStyleOf(context),
        child: title,
      ),
    );
    return Scaffold(
      body: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(top: wide && !embedded ? InkSpace.md : 0),
          child: InkContent(
            key: const Key('settings-page-content'),
            maxWidth: maxWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!embedded)
                  Padding(
                    padding: EdgeInsetsDirectional.fromSTEB(
                      showBack ? InkSpace.md : InkoraLayout.settingsPageInset,
                      showBack ? InkSpace.sm : InkoraLayout.settingsPageInset,
                      InkoraLayout.settingsPageInset,
                      0,
                    ),
                    child: showBack
                        ? Row(
                            children: [
                              BackButton(
                                key: const Key('settings-page-back'),
                                onPressed: () {
                                  if (Navigator.of(context).canPop()) {
                                    context.pop();
                                  } else {
                                    context.go(backLocation);
                                  }
                                },
                              ),
                              const SizedBox(width: InkSpace.xs),
                              Expanded(child: titleHeading),
                            ],
                          )
                        : titleHeading,
                  ),
                Expanded(child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The existing route/editor owns state; this scope adapts the page chrome.
class SettingsPaneScope extends InheritedWidget {
  const SettingsPaneScope({
    super.key,
    required this.wide,
    required super.child,
  });
  final bool wide;
  static bool wideOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsPaneScope>()?.wide ??
      false;
  @override
  bool updateShouldNotify(SettingsPaneScope oldWidget) =>
      wide != oldWidget.wide;
}

/// Related groups use two columns only when both retain a comfortable width.
/// The same child slots remain mounted across width changes.
class SettingsColumns extends StatelessWidget {
  const SettingsColumns({super.key, required this.first, required this.second});
  final Widget first, second;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final split =
          SettingsPaneScope.wideOf(context) &&
          bounds.maxWidth >= 720 * MediaQuery.textScalerOf(context).scale(1);
      final width = split ? (bounds.maxWidth - 24) / 2 : bounds.maxWidth;
      return Wrap(
        spacing: 24,
        runSpacing: 20,
        children: [
          SizedBox(width: width, child: first),
          SizedBox(width: width, child: second),
        ],
      );
    },
  );
}
