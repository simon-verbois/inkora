import 'package:material_ui/material_ui.dart';

import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_screen_header.dart';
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
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.title,
    required this.child,
    this.embedded = false,
    this.detail = false,
  });

  final Widget title;
  final Widget child;
  final bool embedded;
  final bool detail;

  @override
  Widget build(BuildContext context) {
    final wide = SettingsPaneScope.wideOf(context);
    final showPaneTitle = wide && !embedded && !detail;
    final hasHeader = !(embedded || showPaneTitle);
    return Scaffold(
      // Like the settings index, the form scrolls behind the faded header.
      extendBodyBehindAppBar: hasHeader,
      appBar: !hasHeader
          ? null
          : PreferredSize(
              preferredSize: const Size.fromHeight(InkScreenHeader.extent),
              child: InkContent(
                maxWidth: InkoraLayout.maxSettingsWidth,
                child: InkScreenHeader(
                  title: title,
                  fadeBehind: true,
                  opaque: true,
                ),
              ),
            ),
      body: Builder(
        builder: (bodyContext) => SettingsContentInset(
          top: hasHeader ? InkScreenHeader.bodyInset(bodyContext) : 0,
          child: _body(bodyContext, wide, showPaneTitle),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, bool wide, bool showPaneTitle) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(top: wide && !embedded ? InkSpace.md : 0),
        child: InkContent(
          key: const Key('settings-page-content'),
          maxWidth: InkoraLayout.maxSettingsWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showPaneTitle)
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    InkoraLayout.settingsPageInset,
                    InkoraLayout.settingsPageInset,
                    InkoraLayout.settingsPageInset,
                    0,
                  ),
                  child: Semantics(
                    key: const Key('settings-pane-title'),
                    header: true,
                    child: DefaultTextStyle.merge(
                      style: InkSettingsHeading.titleStyleOf(context),
                      child: title,
                    ),
                  ),
                ),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// Height of the faded header a settings form is drawn behind (0 without one).
///
/// Scrollables use [padding] so their first row starts below the header and
/// scrolls beneath it; static content uses [pad].
class SettingsContentInset extends InheritedWidget {
  const SettingsContentInset({
    super.key,
    required this.top,
    required super.child,
  });
  final double top;

  static double topOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsContentInset>()?.top ??
      0;

  /// The standard settings padding, shifted below the header when there is one.
  static EdgeInsets padding(BuildContext context) {
    final top = topOf(context);
    return top == 0
        ? InkoraLayout.settingsPagePadding
        : InkoraLayout.settingsPagePadding.copyWith(top: top + InkSpace.xs);
  }

  /// Keeps a non-scrolling [child] clear of the header.
  static Widget pad(BuildContext context, Widget child) => Padding(
    padding: EdgeInsets.only(top: topOf(context)),
    child: child,
  );

  @override
  bool updateShouldNotify(SettingsContentInset oldWidget) =>
      top != oldWidget.top;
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
