import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/widgets/inkora_widgets.dart';
import '../application/ui_preferences_provider.dart';
import '../domain/ui_preferences.dart';

/// Coordinates the saving state and failure feedback of preference controls.
mixin SettingsPreferenceSaving<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  bool _savingPreferences = false;

  bool get savingPreferences => _savingPreferences;

  /// Source message shown when a write fails.
  String get saveFailureMessage =>
      'Unable to save appearance settings. Try again.';

  Future<void> savePreferences(
    UiPreferences Function(UiPreferences) change,
  ) async {
    if (_savingPreferences) return;
    setState(() => _savingPreferences = true);
    try {
      await (await ref.read(uiPreferencesStoreProvider)).update(change);
    } catch (_) {
      if (mounted) {
        notifyInk(context, saveFailureMessage);
      }
    } finally {
      if (mounted) setState(() => _savingPreferences = false);
    }
  }
}
