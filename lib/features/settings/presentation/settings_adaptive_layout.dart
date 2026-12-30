import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_ambient.dart';
import '../../../app/widgets/ink_screen_header.dart';
import '../../../app/widgets/inkora_widgets.dart';

/// Guided setup shows its step list beside the form when two panes fit: at
/// least 1000 px wide, in landscape, at a moderate text scale.
bool useWideSettings(BuildContext context, double width) {
  final size = MediaQuery.sizeOf(context);
  final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
  return width >= 1000 && size.width > size.height && textScale <= 1.3;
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
    final titleHeading = Semantics(
      key: const Key('settings-pane-title'),
      header: true,
      child: InkToolbarTitle(title),
    );
    final page = Scaffold(
      backgroundColor: embedded ? null : Colors.transparent,
      // The same toolbar as Home, Downloads and History: Back at the top left
      // beside the title. Setup embeds the form without it.
      appBar: embedded
          ? null
          : InkGlassToolbar(
              key: const Key('settings-page-header'),
              start: InkSpace.lg,
              actions: const [],
              leading: showBack
                  ? BackButton(
                      key: const Key('settings-page-back'),
                      onPressed: () {
                        if (Navigator.of(context).canPop()) {
                          context.pop();
                        } else {
                          context.go(backLocation);
                        }
                      },
                    )
                  : null,
              // A little air between Back and the title in their capsule.
              title: Padding(
                padding: EdgeInsetsDirectional.only(
                  start: showBack ? InkSpace.xs : 0,
                ),
                child: titleHeading,
              ),
            ),
      body: SafeArea(
        top: false,
        child: InkContent(
          key: const Key('settings-page-content'),
          maxWidth: maxWidth,
          child: child,
        ),
      ),
    );
    return embedded ? page : InkAmbient(child: page);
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

/// Related groups use two columns only when both retain a comfortable width
/// (a tablet page or the wide setup pane). The same child slots remain mounted
/// across width changes.
class SettingsColumns extends StatelessWidget {
  const SettingsColumns({super.key, required this.first, required this.second});
  final Widget first, second;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final split =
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
