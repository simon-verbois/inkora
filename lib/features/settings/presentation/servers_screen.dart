import '../../../app/widgets/ink_settings_section.dart';
import '../../../app/widgets/ink_screen_header.dart';
import 'settings_adaptive_layout.dart';
import '../../../app/l10n/app_strings.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../connection/application/session_controller.dart';
import '../../connection/domain/session.dart';
import 'library_visibility_panel.dart';
import '../../connection/presentation/connection_screen.dart';

class ServersScreen extends ConsumerStatefulWidget {
  const ServersScreen({super.key});
  @override
  ConsumerState<ServersScreen> createState() => _ServersScreenState();
}

class _ServersScreenState extends ConsumerState<ServersScreen> {
  bool _busy = false;
  Future<void> _select(SavedSession saved) async {
    if (_busy) return;
    if (saved.accountId == ref.read(sessionProvider).session?.accountId) {
      context.go('/');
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
      }
    } finally {
      if (mounted) setState(() => _busy = false);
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
    return Scaffold(
      appBar: SettingsPaneScope.wideOf(context)
          ? null
          : InkScreenHeader(title: const LText('Servers and account')),
      body: SafeArea(
        top: false,
        child: InkContent(
          maxWidth: InkoraLayout.maxSettingsWidth,
          child: ListView(
            padding: const EdgeInsets.all(20),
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
                  padding: const EdgeInsets.only(bottom: 16),
                  child: _serverCard(
                    context,
                    session,
                    selected: session.accountId == active?.accountId,
                  ),
                ),
              const SizedBox(height: 12),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: OutlinedButton.icon(
                  key: const Key('add-server'),
                  icon: const Icon(InkIcons.books),
                  label: const LText('Add server'),
                  onPressed: _busy
                      ? null
                      : () => context.push('/settings/servers/add'),
                ),
              ),
            ],
          ),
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
      leading: Icon(selected ? InkIcons.checkCircle : InkIcons.books),
      title: Text(session.endpoint.uri.host),
      subtitle: Text(session.user.email),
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
          icon: const Icon(InkIcons.gearSix),
          onPressed: _busy ? null : () => _editConnection(context, session),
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
    // Reserve space for the three action targets and a readable identity.
    const actionsWidth = 3 * InkoraLayout.touchTarget + 12;
    final identityWidth = MediaQuery.textScalerOf(context).scale(16) * 12;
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
                  padding: const EdgeInsetsDirectional.only(end: 12),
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
                padding: const EdgeInsetsDirectional.only(end: 12, bottom: 8),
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

  Future<void> _editConnection(
    BuildContext context,
    SavedSession session,
  ) => showDialog<void>(
    context: context,
    builder: (context) => Dialog(
      clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints(maxWidth: 528),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: SizedBox(
        width: 528,
        height: MediaQuery.sizeOf(context).height * .72,
        child: ConnectionScreen(addServer: true, editing: session, modal: true),
      ),
    ),
  );

  Future<void> _showLibraries(BuildContext context, SavedSession session) =>
      showDialog<void>(
        context: context,
        builder: (context) => InkDialog(
          title: 'Libraries to display',
          scrollable: true,
          contentPadding: const EdgeInsets.only(top: 12),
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
