import 'package:material_ui/material_ui.dart';

import '../../features/settings/domain/ui_preferences.dart';

/// Shared immutable tokens keep previews and application themes identical.
class AppearancePalette {
  const AppearancePalette(
    this.background,
    this.panel,
    this.raised,
    this.accent, {
    this.button,
    this.onButton,
    this.heading,
    this.text,
    this.secondary,
    this.border,
    this.brand,
    this.brandGradient,
  });
  final Color background, panel, raised, accent;
  final Color? button, onButton, heading;

  /// Optional overrides of the shared text, secondary text and outline colours
  /// and of the logo colour; appearances that do not set them use the shared
  /// neutral values chosen by the theme.
  final Color? text, secondary, border, brand;

  /// Optional metallic gradient for the wordmark (top to bottom).
  final List<Color>? brandGradient;

  /// Badge/control fill over cover artwork and reader pages, in every
  /// appearance (artwork colours do not follow the application theme).
  static const scrim = Color(0xB8000000);
  static const onScrim = Colors.white;

  /// Modal barrier behind sheets and dialogs.
  static const barrier = Color(0x8A000000);

  /// Bookmark highlight drawn on EPUB/PDF pages, independent of appearance.
  static const readerHighlight = Color(0xFFD39A32);
  static const readerHighlightLine = Color(0xFFB47D20);

  /// Read/completed state and positive confirmation.
  Color success(bool dark) =>
      dark ? const Color(0xFFBADA8A) : const Color(0xFF386324);

  /// Destructive actions and failures.
  Color danger(bool dark) =>
      dark ? const Color(0xFFFFB4AB) : const Color(0xFFA4221A);

  static AppearancePalette of(AppAppearance appearance) => switch (appearance) {
    // Paper surfaces and the launcher icon's gold foil darkened to bronze.
    AppAppearance.system || AppAppearance.light => const AppearancePalette(
      Color(0xFFFBF6ED),
      Color(0xFFFFFAF2),
      Color(0xFFF1EADF),
      Color(0xFF74481C),
      button: Color(0xFF74481C),
      onButton: Colors.white,
      heading: Color(0xFF3B1D14),
      brand: Color(0xFF74481C),
      brandGradient: [Color(0xFFA06F3A), Color(0xFF74481C), Color(0xFF5E3813)],
    ),
    // The launcher icon's dark wine-black tile with its gold-foiled spines.
    AppAppearance.dark => const AppearancePalette(
      Color(0xFF150A0E),
      Color(0xFF241218),
      Color(0xFF33191F),
      Color(0xFFE9B774),
      button: Color(0xFFE9B774),
      onButton: Color(0xFF2A1118),
      heading: Color(0xFFFBE3B0),
      text: Color(0xFFF7E6D4),
      secondary: Color(0xFFCDB8A8),
      border: Color(0xFF4A2B30),
      brand: Color(0xFFE9B774),
      brandGradient: [Color(0xFFFBE3B0), Color(0xFFE9B774), Color(0xFFC78D4A)],
    ),
  };
}
