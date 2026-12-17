import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../updates/application/update_controller.dart';
import '../../updates/presentation/update_panel.dart';
import 'about_content.dart';
import 'settings_adaptive_layout.dart';

/// About Inkora, opened from Settings or the update prompt.
class AboutScreen extends ConsumerStatefulWidget {
  const AboutScreen({super.key, this.openUpdates = false});

  final bool openUpdates;

  @override
  ConsumerState<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends ConsumerState<AboutScreen> {
  @override
  void initState() {
    super.initState();
    if (widget.openUpdates) _openUpdates();
  }

  @override
  void didUpdateWidget(AboutScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openUpdates && !oldWidget.openUpdates) _openUpdates();
  }

  void _openUpdates() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.openUpdates && ref.read(githubUpdatesProvider)) {
        unawaited(showAboutUpdates(context));
      }
    });
  }

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: const LText('About'),
    maxWidth: 560,
    child: ListView(
      padding: InkoraLayout.settingsPagePadding.copyWith(
        top: InkSpace.xl,
        bottom: InkSpace.lg,
      ),
      children: const [AboutContent()],
    ),
  );
}
