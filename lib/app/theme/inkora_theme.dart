import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

import '../../features/settings/domain/ui_preferences.dart';
import '../icons/inkora_icons.dart';
import 'appearance_palette.dart';
import 'inkora_page_transitions.dart';

/// Spacing scale (multiples of 4). Odd historical values (6, 10, 20) round to
/// the nearest step; see docs/design/UI_STANDARDS.md.
abstract final class InkSpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// Four corner radii: covers/badges [s], tiles/menus [m], panels/sheets [l],
/// chips/buttons [pill].
abstract final class InkRadius {
  static const double s = 6;
  static const double m = 12;
  static const double l = 20;
  static const double pill = 999;
  static const small = BorderRadius.all(Radius.circular(s));
  static const medium = BorderRadius.all(Radius.circular(m));
  static const large = BorderRadius.all(Radius.circular(l));
  static const round = BorderRadius.all(Radius.circular(pill));
}

/// Type roles over the Material text theme. Widgets pick a role instead of an
/// inline font size or weight.
extension InkTextRoles on TextTheme {
  /// Screen and detail-page titles.
  TextStyle? get screenTitle => headlineSmall;

  /// Section and panel headings.
  TextStyle? get sectionTitle =>
      titleMedium?.copyWith(fontWeight: FontWeight.w700);

  /// Sheet and dialog titles.
  TextStyle? get sheetTitle => titleLarge;

  /// Running text.
  TextStyle? get body => bodyMedium;

  /// Metadata and progress lines.
  TextStyle? get meta => bodySmall;
}

/// Shared geometry. Screens use these tokens rather than independent constants.
abstract final class InkoraLayout {
  static const double radius = InkRadius.l;
  static const double touchTarget = 48;

  /// Minimum target with the "Larger touch targets" accessibility option.
  static const double largeTouchTarget = 56;

  /// The minimum touch target for the current theme: 48 dp, or 56 dp when the
  /// person turned on larger touch targets.
  static double touchTargetOf(BuildContext context) =>
      Theme.of(context).extension<InkoraAccessibility>()?.largeTouchTargets ==
          true
      ? largeTouchTarget
      : touchTarget;

  /// Painted button/chip height; Material keeps a separate 48 dp hit region.
  /// A minimum rather than a fixed height lets scaled labels grow.
  static const double controlHeight = 40;
  static const double maxContentWidth = 1200;
  static const double maxSettingsWidth = 760;
  static const double settingsPageInset = 20;
  static const settingsPagePadding = EdgeInsets.fromLTRB(
    settingsPageInset,
    settingsPageInset,
    settingsPageInset,
    24,
  );
  static const double coverRatio = 0.7;
}

/// Accessibility options that widgets with their own geometry read from the
/// theme (see [InkoraLayout.touchTargetOf]). Off by default.
@immutable
class InkoraAccessibility extends ThemeExtension<InkoraAccessibility> {
  const InkoraAccessibility({
    this.highContrast = false,
    this.largeTouchTargets = false,
  });
  final bool highContrast, largeTouchTargets;

  @override
  InkoraAccessibility copyWith({bool? highContrast, bool? largeTouchTargets}) =>
      InkoraAccessibility(
        highContrast: highContrast ?? this.highContrast,
        largeTouchTargets: largeTouchTargets ?? this.largeTouchTargets,
      );

  @override
  InkoraAccessibility lerp(InkoraAccessibility? other, double t) =>
      other == null || t < .5 ? this : other;
}

@immutable
class InkoraColors extends ThemeExtension<InkoraColors> {
  const InkoraColors({
    required this.panel,
    required this.raised,
    required this.border,
    required this.heading,
    required this.success,
    required this.danger,
    required this.scrim,
    required this.onScrim,
    this.brand,
    this.brandGradient,
  });
  final Color panel, raised, border, heading;

  /// Logo colour and optional metallic wordmark gradient of the appearance;
  /// null keeps the theme default (see [InkoraTheme.brandColorOf]).
  final Color? brand;
  final List<Color>? brandGradient;

  /// Completed/read state and positive confirmation.
  final Color success;

  /// Destructive actions and failures.
  final Color danger;

  /// Overlay fill for badges and controls drawn over cover artwork or reader
  /// pages; [onScrim] is its foreground. Artwork is theme independent, so the
  /// scrim stays dark in every appearance.
  final Color scrim, onScrim;

  static InkoraColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<InkoraColors>() ??
        InkoraColors(
          panel: theme.colorScheme.surface,
          raised: theme.colorScheme.surfaceContainerHighest,
          border: theme.colorScheme.outline,
          heading: theme.colorScheme.onSurface,
          success: theme.colorScheme.primary,
          danger: theme.colorScheme.error,
          scrim: AppearancePalette.scrim,
          onScrim: AppearancePalette.onScrim,
        );
  }

  @override
  InkoraColors copyWith({
    Color? panel,
    Color? raised,
    Color? border,
    Color? heading,
    Color? success,
    Color? danger,
    Color? scrim,
    Color? onScrim,
    Color? brand,
    List<Color>? brandGradient,
  }) => InkoraColors(
    panel: panel ?? this.panel,
    raised: raised ?? this.raised,
    border: border ?? this.border,
    heading: heading ?? this.heading,
    success: success ?? this.success,
    danger: danger ?? this.danger,
    scrim: scrim ?? this.scrim,
    onScrim: onScrim ?? this.onScrim,
    brand: brand ?? this.brand,
    brandGradient: brandGradient ?? this.brandGradient,
  );

  @override
  InkoraColors lerp(InkoraColors? other, double t) => other == null
      ? this
      : InkoraColors(
          panel: Color.lerp(panel, other.panel, t)!,
          raised: Color.lerp(raised, other.raised, t)!,
          border: Color.lerp(border, other.border, t)!,
          heading: Color.lerp(heading, other.heading, t)!,
          success: Color.lerp(success, other.success, t)!,
          danger: Color.lerp(danger, other.danger, t)!,
          scrim: Color.lerp(scrim, other.scrim, t)!,
          onScrim: Color.lerp(onScrim, other.onScrim, t)!,
          brand: Color.lerp(brand, other.brand, t),
          brandGradient: t < .5 ? brandGradient : other.brandGradient,
        );
}

abstract final class InkoraTheme {
  static const lightBrand = Color(0xFFD56A00);
  static Color brandColorOf(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<InkoraColors>()?.brand ??
        (theme.brightness == Brightness.light
            ? lightBrand
            : theme.colorScheme.primary);
  }

  static const action = Color(0xFFFF9A2F);
  static const onAction = Color(0xFF21180E);
  static ThemeData light() => forAppearance(AppAppearance.light);
  static ThemeData dark({bool amoled = false}) =>
      forAppearance(amoled ? AppAppearance.amoled : AppAppearance.dark);
  static ThemeData sepia() => forAppearance(AppAppearance.sepia);
  static ThemeData ocean() => forAppearance(AppAppearance.ocean);
  static ThemeData forest() => forAppearance(AppAppearance.forest);

  /// [highContrast] strengthens text, borders and dividers in every
  /// appearance; [largeTouchTargets] raises control minimums to 56 dp. Both
  /// default to off, which keeps the standard theme exactly as before.
  static ThemeData forAppearance(
    AppAppearance appearance, {
    bool highContrast = false,
    bool largeTouchTargets = false,
  }) {
    final palette = AppearancePalette.of(appearance);
    final dark = appearance.isDark;
    final brightness = dark ? Brightness.dark : Brightness.light;
    final background = palette.background;
    final panel = palette.panel;
    final raised = palette.raised;
    final text = highContrast
        ? (dark ? Colors.white : Colors.black)
        : dark
        ? (palette.text ?? const Color(0xFFF5EFE4))
        : const Color(0xFF242221);
    final secondary = highContrast
        ? (dark ? const Color(0xFFE6EBF0) : const Color(0xFF2B2824))
        : dark
        ? (palette.secondary ?? const Color(0xFFBBC3CC))
        : const Color(0xFF625C55);
    final amber = palette.accent;
    final border = highContrast
        ? (dark ? const Color(0xFF9AA6B2) : const Color(0xFF5E513B))
        : dark
        ? (palette.border ?? const Color(0xFF49535F))
        : (palette.border ?? const Color(0xFFBFAE95));
    // Larger touch targets raise every control minimum together.
    final target = largeTouchTargets
        ? InkoraLayout.largeTouchTarget
        : InkoraLayout.touchTarget;
    final controlHeight = largeTouchTargets
        ? InkoraLayout.largeTouchTarget
        : InkoraLayout.controlHeight;
    final danger = palette.danger(dark);
    final scheme =
        ColorScheme.fromSeed(seedColor: amber, brightness: brightness).copyWith(
          primary: amber,
          onPrimary: dark ? const Color(0xFF251600) : Colors.white,
          surface: panel,
          surfaceContainerLowest: background,
          surfaceContainerLow: panel,
          surfaceContainer: panel,
          surfaceContainerHigh: raised,
          onSurface: text,
          onSurfaceVariant: secondary,
          outline: border,
          outlineVariant: highContrast ? border : null,
          surfaceContainerHighest: raised,
          error: danger,
          onError: dark ? const Color(0xFF3B0907) : Colors.white,
        );
    const shape = RoundedRectangleBorder(borderRadius: InkRadius.large);
    final menuShape = RoundedRectangleBorder(
      borderRadius: InkRadius.medium,
      side: BorderSide(color: border),
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      canvasColor: panel,
      visualDensity: VisualDensity.standard,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: InkoraPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: ZoomPageTransitionsBuilder(),
          TargetPlatform.linux: ZoomPageTransitionsBuilder(),
        },
      ),
      listTileTheme: largeTouchTargets
          ? const ListTileThemeData(
              minTileHeight: InkoraLayout.largeTouchTarget,
            )
          : null,
      extensions: [
        InkoraAccessibility(
          highContrast: highContrast,
          largeTouchTargets: largeTouchTargets,
        ),
        InkoraColors(
          panel: panel,
          raised: raised,
          border: border,
          heading:
              palette.heading ??
              (dark ? const Color(0xFFFFD98E) : const Color(0xFF613B14)),
          success: palette.success(dark),
          danger: danger,
          scrim: AppearancePalette.scrim,
          onScrim: AppearancePalette.onScrim,
          brand: palette.brand,
          brandGradient: palette.brandGradient,
        ),
      ],
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(bodyColor: text, displayColor: text),
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (_) => const Icon(InkIcons.caretLeft),
        closeButtonIconBuilder: (_) => const Icon(InkIcons.x),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: text,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: panel,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: shape.copyWith(side: BorderSide(color: border)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: raised,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: const OutlineInputBorder(borderRadius: InkRadius.large),
        enabledBorder: OutlineInputBorder(
          borderRadius: InkRadius.large,
          borderSide: BorderSide(color: border),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: Size(target, controlHeight),
          backgroundColor: palette.button ?? action,
          foregroundColor: palette.onButton ?? onAction,
          shape: const StadiumBorder(),
          textStyle: base.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: Size(target, controlHeight),
          foregroundColor: text,
          side: BorderSide(color: border),
          shape: const StadiumBorder(),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(minimumSize: Size(target, controlHeight)),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: Size.square(controlHeight),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        modalBarrierColor: AppearancePalette.barrier,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(InkRadius.l),
          ),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: highContrast ? border : border.withValues(alpha: .6),
        space: 1,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: amber,
        linearTrackColor: raised,
        borderRadius: InkRadius.small,
      ),
      chipTheme: base.chipTheme.copyWith(
        padding: const EdgeInsets.all(InkSpace.xs),
        labelPadding: const EdgeInsets.symmetric(
          horizontal: InkSpace.sm,
          vertical: InkSpace.xs,
        ),
        backgroundColor: raised,
        side: BorderSide(color: border),
        shape: const StadiumBorder(),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        shape: shape,
      ),
      // One shape for every small anchored menu (PopupMenuButton, showMenu and
      // MenuAnchor/InkToolsMenu): rounded [InkRadius.medium] corners with the
      // outline of the other surfaces, so they all look alike.
      popupMenuTheme: PopupMenuThemeData(
        color: panel,
        surfaceTintColor: Colors.transparent,
        shape: menuShape,
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(panel),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(menuShape),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        dismissDirection: DismissDirection.horizontal,
        showCloseIcon: true,
        closeIconColor: text,
        elevation: 0,
        // Plain notifications are pills, like the round floating actions.
        shape: StadiumBorder(side: BorderSide(color: border)),
        backgroundColor: raised,
        contentTextStyle: TextStyle(color: text),
        actionTextColor: amber,
      ),
      tooltipTheme: const TooltipThemeData(preferBelow: false),
    );
  }
}
