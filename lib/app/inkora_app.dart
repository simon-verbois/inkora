import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalCupertinoLocalizations, GlobalMaterialLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/l10n/app_strings.dart';
import '../features/settings/application/ui_preferences_provider.dart';
import '../features/settings/domain/ui_preferences.dart';
import '../offline/application/offline_coordinator.dart';
import 'memory_pressure.dart';
import 'router.dart';
import 'theme/inkora_motion.dart';
import 'theme/inkora_theme.dart';
import 'widgets/image_enhancement.dart';
import 'widgets/stale_keyboard_guard.dart';

class InkoraApp extends ConsumerWidget {
  const InkoraApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keep app-lifetime services alive without rebuilding MaterialApp (and
    // re-creating both themes) on each coordinator state change.
    ref.listen(offlineCoordinatorProvider, (_, _) {});
    ref.listen(memoryPressureProvider, (_, _) {});
    ref.listen(settingsDatabaseProvider, (_, _) {});
    final preferences = ref.watch(
      uiPreferencesProvider.select((data) {
        final value = data.asData?.value ?? const UiPreferences();
        return (
          appearance: value.appearance,
          lightTheme: value.lightTheme,
          darkTheme: value.darkTheme,
          locale: value.locale,
          reduceMotion: value.reduceMotion,
          textScale: value.textScale,
          highContrast: value.highContrast,
          largeTouchTargets: value.largeTouchTargets,
        );
      }),
    );
    // Sole owner of the decoded image budget shared by covers and reader
    // pages (the setter is a no-op when unchanged).
    PaintingBinding.instance.imageCache.maximumSizeBytes = 48 * 1024 * 1024;
    return MaterialApp.router(
      title: context.tr("Inkora"),
      locale: languageNames.containsKey(preferences.locale)
          ? AppStrings.localeFor(preferences.locale!)
          : null,
      supportedLocales: AppStrings.supportedLocales,
      localizationsDelegates: const [
        AppStrings.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      debugShowCheckedModeBanner: false,
      theme: InkoraTheme.forAppearance(
        preferences.appearance.isLight
            ? preferences.appearance
            : preferences.lightTheme,
        highContrast: preferences.highContrast,
        largeTouchTargets: preferences.largeTouchTargets,
      ),
      darkTheme: InkoraTheme.forAppearance(
        preferences.appearance.isDark
            ? preferences.appearance
            : preferences.darkTheme,
        highContrast: preferences.highContrast,
        largeTouchTargets: preferences.largeTouchTargets,
      ),
      themeMode: preferences.appearance == AppAppearance.system
          ? ThemeMode.system
          : preferences.appearance.isLight
          ? ThemeMode.light
          : ThemeMode.dark,
      themeAnimationDuration: preferences.reduceMotion
          ? Duration.zero
          : InkoraMotion.themeChange,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            disableAnimations:
                media.disableAnimations || preferences.reduceMotion,
            textScaler: _PreferenceTextScaler(
              media.textScaler,
              preferences.textScale,
            ),
          ),
          child: StaleKeyboardGuard(child: ImageEnhancementHost(child: child!)),
        );
      },
      routerConfig: ref.watch(routerProvider),
    );
  }
}

/// Keep nonlinear platform scaling, adding the user's optional multiplier.
class _PreferenceTextScaler extends TextScaler {
  _PreferenceTextScaler(this.system, this.factor)
    : _scaleSnapshot = system.scale(14) / 14 * factor;
  final TextScaler system;
  final double factor;
  // Flutter's MediaQueryData equality uses this legacy scalar. SystemTextScaler
  // reads live platform values, so a live getter would make old/new data equal
  // during a font-size change and leave adaptive frames on their old layout.
  final double _scaleSnapshot;
  @override
  double scale(double fontSize) => system.scale(fontSize) * factor;
  @override
  double get textScaleFactor => _scaleSnapshot;
}
