import '../../../reader/domain/gesture_zones.dart';
import '../domain/ui_preferences.dart';

String appearanceLabel(AppAppearance appearance) => switch (appearance) {
  AppAppearance.system => 'System',
  AppAppearance.light => 'Light',
  AppAppearance.inkora => 'Inkora',
  AppAppearance.dark => 'Dark',
  AppAppearance.amoled => 'AMOLED',
  AppAppearance.sepia => 'Sepia',
  AppAppearance.ocean => 'Ocean',
  AppAppearance.forest => 'Forest',
  AppAppearance.pearl => 'Pearl',
  AppAppearance.rose => 'Rose',
  AppAppearance.midnight => 'Midnight',
  AppAppearance.plum => 'Plum',
  AppAppearance.mint => 'Mint',
  AppAppearance.lavender => 'Lavender',
};
String gesturePresetLabel(GesturePreset preset) => switch (preset) {
  GesturePreset.systemNavigation => 'Easy system back',
  GesturePreset.fullPage => 'Full-page gestures',
  GesturePreset.custom => 'Custom',
  GesturePreset.balanced => 'Balanced',
};

/// One sentence on what a gesture mode does, shown under the Mode field.
String gesturePresetDescription(GesturePreset preset) => switch (preset) {
  GesturePreset.systemNavigation => 'Wide side bands keep system back easy to trigger, and system navigation stays visible while reading.',
  GesturePreset.balanced => 'Narrow side bands: a good compromise between system back and page gestures.',
  GesturePreset.fullPage => 'Gestures work across the whole page. System back can be harder to trigger from the edges.',
  GesturePreset.custom =>
    'Your own edge widths. Choose Custom again to adjust them.',
};
