import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:inkora/app/l10n/app_strings.dart';

/// A [MaterialApp] with Inkora's strings and the Material, Widgets and
/// Cupertino delegates, for widget tests that do not need the full app
/// (`UiHarness`).
///
/// Pass [routerConfig] instead of [home] for a [MaterialApp.router].
/// [textScale] and [media] adjust the ambient [MediaQuery]; [builder] runs
/// inside the adjusted query.
MaterialApp localizedApp({
  Widget? home,
  RouterConfig<Object>? routerConfig,
  Locale? locale,
  ThemeData? theme,
  double? textScale,
  MediaQueryData Function(MediaQueryData media)? media,
  TransitionBuilder? builder,
  GlobalKey<NavigatorState>? navigatorKey,
  bool debugShowCheckedModeBanner = true,
}) {
  assert(
    home == null || routerConfig == null,
    'A router app takes its pages from routerConfig',
  );
  const delegates = [
    AppStrings.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ];
  final TransitionBuilder? appBuilder =
      textScale == null && media == null && builder == null
      ? null
      : (context, child) {
          var data = MediaQuery.of(context);
          if (textScale != null) {
            data = data.copyWith(textScaler: TextScaler.linear(textScale));
          }
          if (media != null) data = media(data);
          return MediaQuery(
            data: data,
            child: builder == null
                ? child!
                : Builder(builder: (context) => builder(context, child)),
          );
        };
  if (routerConfig != null) {
    assert(navigatorKey == null, 'The router owns its navigator');
    return MaterialApp.router(
      routerConfig: routerConfig,
      debugShowCheckedModeBanner: debugShowCheckedModeBanner,
      theme: theme,
      locale: locale,
      supportedLocales: AppStrings.supportedLocales,
      localizationsDelegates: delegates,
      builder: appBuilder,
    );
  }
  return MaterialApp(
    navigatorKey: navigatorKey,
    debugShowCheckedModeBanner: debugShowCheckedModeBanner,
    theme: theme,
    locale: locale,
    supportedLocales: AppStrings.supportedLocales,
    localizationsDelegates: delegates,
    builder: appBuilder,
    home: home,
  );
}
