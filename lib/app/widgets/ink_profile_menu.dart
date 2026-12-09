import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/connection/application/session_controller.dart';
import '../icons/inkora_icons.dart';
import '../l10n/app_strings.dart';
import '../theme/inkora_motion.dart';
import '../theme/inkora_theme.dart';

/// Destinations of the profile menu.
enum _ProfileAction { settings, about }

/// Profile button of the primary headers. It opens a small menu with the
/// active account and server, the connection state, and the entries that no
/// longer sit in the bottom bar: Settings and About.
class InkProfileButton extends ConsumerWidget {
  const InkProfileButton({super.key});

  static const buttonKey = Key('profile-menu');
  static const settingsKey = Key('profile-settings');
  static const aboutKey = Key('profile-about');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(sessionProvider);
    final email = state.session?.user.email;
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuButton<_ProfileAction>(
      key: buttonKey,
      tooltip: context.tr('Profile'),
      position: PopupMenuPosition.under,
      popUpAnimationStyle: InkoraMotion.fastStyle(context),
      constraints: const BoxConstraints(minWidth: 240, maxWidth: 320),
      onSelected: (action) => switch (action) {
        _ProfileAction.settings => context.go('/settings'),
        _ProfileAction.about => context.go('/about'),
      },
      icon: CircleAvatar(
        radius: 16,
        backgroundColor: scheme.primaryContainer,
        foregroundColor: scheme.onPrimaryContainer,
        child: email == null || email.isEmpty
            ? const Icon(InkIcons.user, size: 18)
            : Text(
                email.characters.first.toUpperCase(),
                style: Theme.of(context).textTheme.labelLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
      ),
      itemBuilder: (menuContext) => [
        PopupMenuItem<_ProfileAction>(
          key: const Key('profile-info'),
          enabled: false,
          child: _ProfileInfo(
            email: email,
            host: state.session?.endpoint.uri.host,
            offline: state.offline,
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem<_ProfileAction>(
          key: settingsKey,
          value: _ProfileAction.settings,
          child: _Entry(icon: InkIcons.gearSix, label: 'Settings'),
        ),
        PopupMenuItem<_ProfileAction>(
          key: aboutKey,
          value: _ProfileAction.about,
          child: _Entry(icon: InkIcons.info, label: 'About Inkora'),
        ),
      ],
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 20),
      const SizedBox(width: InkSpace.md),
      Expanded(child: LText(label)),
    ],
  );
}

/// Account, server and connection state, shown as the menu's header. Server
/// and account values are not application copy, so they use `Text`.
class _ProfileInfo extends StatelessWidget {
  const _ProfileInfo({
    required this.email,
    required this.host,
    required this.offline,
  });
  final String? email;
  final String? host;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (email != null)
          Text(
            email!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
        if (host != null)
          Text(
            host!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        const SizedBox(height: InkSpace.xs),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              offline ? InkIcons.cloudSlash : InkIcons.checkCircle,
              size: 16,
              color: offline ? colors.onSurfaceVariant : colors.primary,
            ),
            const SizedBox(width: InkSpace.xs),
            LText(
              offline ? 'Working offline' : 'Connected',
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
