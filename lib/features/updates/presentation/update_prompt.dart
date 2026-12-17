import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/widgets/ink_dialogs.dart';
import '../application/update_controller.dart';

/// Run once when the app opens: looks for a newer GitHub release and, the first
/// time a version is found, offers it. The install itself happens in About.
Future<void> offerUpdateAtLaunch(BuildContext context) async {
  final container = ProviderScope.containerOf(context);
  final release = await findReleaseToOffer(container);
  if (release == null || !context.mounted) return;
  final current = await container.read(installedVersionProvider.future);
  if (!context.mounted) return;
  final open = await confirmInk(
    context,
    title: 'Update available',
    message: 'Inkora {0} is available. You are using {1}. You can also find it later in About.',
    messageArguments: [release.version, current],
    confirmLabel: 'Update',
    cancelLabel: 'Later',
  );
  if (open && context.mounted) context.go('/about?updates=true');
}
