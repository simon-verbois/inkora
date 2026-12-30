import 'package:material_ui/material_ui.dart';

import '../theme/inkora_theme.dart';
import 'ink_glass.dart';

/// Rows of settings gathered on one pane of tinted glass, with hairlines
/// between them. No backdrop is sampled: the panes are large and sit over text.
/// A card inside a card draws only its rows.
class InkSettingsCard extends StatelessWidget {
  const InkSettingsCard({super.key, required this.children, this.indent = 56});
  final List<Widget> children;

  /// Where the hairlines start: past the icon tiles by default.
  final double indent;

  static const double _inset = 14;

  @override
  Widget build(BuildContext context) {
    if (context.getInheritedWidgetOfExactType<_InCard>() != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    }
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final line = theme.colorScheme.onSurface.withValues(alpha: .08);
    // Large text needs the width more than the margin.
    final inset = MediaQuery.textScalerOf(context).scale(14) / 14 > 1.3
        ? 4.0
        : _inset;
    return InkGlass(
      backdrop: false,
      radius: const BorderRadius.all(Radius.circular(24)),
      color: theme.colorScheme.surfaceContainerHigh.withValues(
        alpha: dark ? .55 : .7,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: _InCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, child) in children.indexed) ...[
                if (index > 0)
                  Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: indent,
                      end: inset,
                    ),
                    child: SizedBox(height: 1, child: ColoredBox(color: line)),
                  ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: inset, vertical: 2),
                  child: child,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _InCard extends InheritedWidget {
  const _InCard({required super.child});
  @override
  bool updateShouldNotify(_InCard old) => false;
}

/// The small tinted square holding the icon of a settings row.
class InkSettingsIcon extends StatelessWidget {
  const InkSettingsIcon(this.icon, {super.key});
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final brand = InkoraTheme.brandColorOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: brand.withValues(alpha: .12),
        borderRadius: const BorderRadius.all(Radius.circular(10)),
      ),
      child: SizedBox.square(
        dimension: 30,
        child: Icon(icon, size: 18, color: brand),
      ),
    );
  }
}
