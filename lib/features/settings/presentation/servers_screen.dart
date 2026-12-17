import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_motion.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_settings_section.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../../offline/application/offline_providers.dart';
import '../../connection/application/session_controller.dart';
import '../../connection/domain/session.dart';
import '../../connection/presentation/connection_screen.dart';
import 'library_visibility_panel.dart';
import 'settings_adaptive_layout.dart';

class ServersScreen extends ConsumerStatefulWidget {
  const ServersScreen({super.key, this.showBack = true});
  final bool showBack;
  @override
  ConsumerState<ServersScreen> createState() => _ServersScreenState();
}

class _ServersScreenState extends ConsumerState<ServersScreen> {
  bool _busy = false;
  Future<void> _select(SavedSession saved) async {
    if (_busy) return;
    if (saved.accountId == ref.read(sessionProvider).session?.accountId) {
      // Staying here is less surprising than silently closing Settings.
      notifyInk(context, 'This connection is already active.');
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(sessionProvider.notifier).selectServer(saved.accountId);
    } catch (_) {
      if (mounted) {
        notifyInk(context, 'Unable to open this saved connection. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(SavedSession saved) async {
    final confirmed = await confirmInk(
      context,
      title: 'Remove this server?',
      message: 'The saved connection will be removed. Downloads and reading progress stay on this device.',
      confirmLabel: 'Remove server',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(sessionProvider.notifier).removeServer(saved.accountId);
    } catch (_) {
      if (mounted) {
        notifyInk(context, 'Unable to remove this connection. Try again.');
        setState(() => _busy = false);
      }
      return;
    }
    try {
      await _offerDownloadRemoval(saved.accountId);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A removed server's downloads stay on the device and keep counting
  /// against the storage quota, so offer to delete them right away.
  Future<void> _offerDownloadRemoval(String accountId) async {
    final int count;
    try {
      count = await ref.read(accountDownloadCountProvider(accountId).future);
    } catch (_) {
      return;
    }
    if (count < 1 || !mounted) return;
    final remove = await confirmInk(
      context,
      title: 'Remove these downloads?',
      message: 'Downloads from this server still use storage on this device. Your reading progress is kept.',
      confirmLabel: 'Remove downloads',
      destructive: true,
    );
    if (!remove || !mounted) return;
    try {
      await ref.read(accountDownloadsRemoverProvider)(accountId);
    } catch (_) {
      if (mounted) {
        notifyInk(context, 'Unable to remove this download. Try again.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = ref.watch(sessionProvider.select((state) => state.session));
    final saved = ref.watch(savedSessionsProvider);
    final sessions = saved.value;
    final current = sessions == null
        ? (saved.isLoading ? active : null)
        : sessions
              .where((session) => session.accountId == active?.accountId)
              .firstOrNull;
    // The restored connection is already available during the first local
    // read. Keep its card in the same slot when the rest of the list arrives.
    final visibleSessions = [
      ?current,
      for (final session in sessions ?? const <SavedSession>[])
        if (session.accountId != active?.accountId) session,
    ];
    return SettingsPage(
      title: const LText('Servers and account'),
      showBack: widget.showBack,
      child: Builder(
        builder: (context) => ListView(
          padding: InkoraLayout.settingsPagePadding,
          children: [
            const InkSettingsHeading(title: 'Saved servers', first: true),
            if (saved.hasError)
              TextButton(
                onPressed: () => ref.invalidate(savedSessionsProvider),
                child: const LText('Retry loading servers'),
              ),
            if (saved.isLoading && visibleSessions.isEmpty)
              const LinearProgressIndicator(),
            for (final session in visibleSessions)
              Padding(
                key: ValueKey(('saved-server', session.accountId)),
                padding: const EdgeInsets.only(bottom: InkSpace.lg),
                child: _serverCard(
                  context,
                  session,
                  selected: session.accountId == active?.accountId,
                ),
              ),
            const SizedBox(height: InkSpace.md),
            Center(
              child: OutlinedButton.icon(
                key: const Key('add-server'),
                icon: const Icon(InkIcons.plus),
                label: const LText('Add server'),
                onPressed: _busy ? null : () => _showConnectionDialog(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _serverCard(
    BuildContext context,
    SavedSession session, {
    required bool selected,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final identity = ListTile(
      key: ValueKey(session.accountId),
      leading: Icon(selected ? InkIcons.checkCircle : InkIcons.hardDrives),
      title: Row(
        children: [
          Flexible(
            child: Text(
              session.endpoint.uri.host,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (selected) ...[
            const SizedBox(width: InkSpace.sm),
            _ActiveBadge(key: ValueKey('active-server-${session.accountId}')),
          ],
        ],
      ),
      // An API-key connection names its method next to the account it opens.
      subtitle: Text(
        session.credentials.method == AuthenticationMethod.apiKey
            ? context.tr('{0} · {1}', [
                context.tr('API key'),
                session.user.email,
              ])
            : session.user.email,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      selectedColor: colors.onSurface,
      subtitleTextStyle: theme.textTheme.bodyMedium?.copyWith(
        color: colors.onSurfaceVariant,
      ),
      selected: selected,
      onTap: _busy ? null : () => _select(session),
    );
    final actions = Row(
      key: ValueKey('server-actions-${session.accountId}'),
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          key: ValueKey('edit-server-${session.accountId}'),
          tooltip: context.tr('Edit connection'),
          icon: const Icon(InkIcons.pencilLine),
          onPressed: _busy
              ? null
              : () => _showConnectionDialog(context, editing: session),
        ),
        IconButton(
          key: ValueKey('server-libraries-${session.accountId}'),
          tooltip: context.tr('Libraries to display'),
          icon: const Icon(InkIcons.books),
          onPressed: _busy ? null : () => _showLibraries(context, session),
        ),
        IconButton(
          tooltip: context.tr('Remove server {0}', [session.endpoint.uri.host]),
          icon: const Icon(InkIcons.trash),
          onPressed: _busy ? null : () => _remove(session),
        ),
      ],
    );
    // Reserve space for the three action targets and a readable identity: the
    // ListTile adds its leading icon and padding (about 88 dp) to the text.
    const actionsWidth = 3 * InkoraLayout.touchTarget + 12;
    final identityWidth = 88 + MediaQuery.textScalerOf(context).scale(16) * 10;
    return Material(
      color: selected
          ? Color.alphaBlend(
              colors.primaryContainer.withValues(alpha: .25),
              colors.surfaceContainer,
            )
          : colors.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: InkRadius.medium,
        side: BorderSide(
          color: selected ? colors.primary : colors.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= actionsWidth + identityWidth) {
            return Row(
              children: [
                Expanded(child: identity),
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: InkSpace.md),
                  child: actions,
                ),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              identity,
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  end: InkSpace.md,
                  bottom: InkSpace.sm,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: actions,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showConnectionDialog(
    BuildContext context, {
    SavedSession? editing,
  }) => showDialog<void>(
    context: context,
    animationStyle: InkoraMotion.fastStyle(context),
    builder: (context) => Dialog(
      clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints(maxWidth: 528),
      insetPadding: const EdgeInsets.symmetric(
        horizontal: InkSpace.lg,
        vertical: InkSpace.xl,
      ),
      // The form sizes to its content and scrolls only when the screen is
      // shorter than it.
      child: SizedBox(
        width: 528,
        child: ConnectionScreen(addServer: true, editing: editing),
      ),
    ),
  );

  Future<void> _showLibraries(BuildContext context, SavedSession session) =>
      showDialog<void>(
        context: context,
        animationStyle: InkoraMotion.fastStyle(context),
        builder: (context) => InkDialog(
          title: 'Libraries to display',
          scrollable: true,
          contentPadding: const EdgeInsets.only(top: InkSpace.md),
          content: SizedBox(
            width: 440,
            child: LibraryVisibilityPanel(
              accountId: session.accountId,
              expanded: true,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const LText('Close'),
            ),
          ],
        ),
      );
}

/// "Active" marker of the server currently in use.
class _ActiveBadge extends StatelessWidget {
  const _ActiveBadge({super.key});
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: InkRadius.small,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: LText(
          'Active',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: colors.onPrimaryContainer,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
