import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../../reader/data/reader_store.dart';
import '../../../reader/domain/reading_profiles.dart';
import '../../../reader/presentation/reader_settings_sheet.dart';
import '../../connection/application/session_controller.dart';
import '../application/ui_preferences_provider.dart';
import 'reading_profile_widgets.dart';
import 'settings_adaptive_layout.dart';

/// One reading profile: built-in profiles are shown read-only with a way to
/// copy them; custom profiles are renamed, edited and deleted here.
class ReadingProfileScreen extends ConsumerStatefulWidget {
  const ReadingProfileScreen({super.key, required this.profileId});
  final String profileId;

  @override
  ConsumerState<ReadingProfileScreen> createState() =>
      _ReadingProfileScreenState();
}

class _ReadingProfileScreenState extends ConsumerState<ReadingProfileScreen> {
  ReaderStore? _store;
  Stream<List<ReadingProfile>>? _profiles;
  var _editorKey = GlobalKey<ReaderSettingsSheetState>();

  static const _back = '/settings/reading';

  void _leave() {
    if (!mounted) return;
    if (Navigator.of(context).canPop()) {
      context.pop();
    } else {
      context.go(_back);
    }
  }

  void _message(String message) => notifyInk(context, message);

  Future<void> _duplicate(ReaderStore store, ReadingProfile profile) async {
    try {
      final copy = await store.createProfile(
        context.tr('Copy of {0}', [readingProfileName(context, profile)]),
        from: profile.overrides,
      );
      if (mounted) {
        context.pushReplacement(
          '/settings/reading-profile/${Uri.encodeComponent(copy.id)}',
        );
      }
    } catch (_) {
      if (mounted) _message('Unable to save the reading profile.');
    }
  }

  Future<void> _delete(ReaderStore store, ReadingProfile profile) async {
    final confirmed = await confirmReadingProfileAction(
      context,
      title: 'Delete this profile?',
      message: 'Libraries using “{0}” go back to the app defaults. Their own series and book settings stay.',
      arguments: [profile.name],
      action: 'Delete',
    );
    if (!confirmed || !mounted) return;
    try {
      await store.deleteProfile(profile.id);
      _leave();
    } catch (_) {
      if (mounted) _message('Unable to delete the reading profile.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(
      sessionProvider.select((state) => state.session?.accountId),
    );
    final database = ref.watch(settingsDatabaseProvider);
    final builtIn = ReadingProfile.builtInById(widget.profileId);
    return database.when(
      error: (_, _) => _page(
        const LText('Reading profile'),
        const InkEmptyState(
          icon: InkIcons.warningCircle,
          title: 'Unable to open reading preferences.',
        ),
      ),
      loading: () => _page(
        const LText('Reading profile'),
        const Align(
          alignment: Alignment.topCenter,
          child: LinearProgressIndicator(),
        ),
      ),
      data: (database) {
        if (account == null) {
          return _page(
            const LText('Reading profile'),
            const Align(
              alignment: Alignment.topCenter,
              child: LinearProgressIndicator(),
            ),
          );
        }
        if (_store?.database != database || _store?.accountId != account) {
          _store = ReaderStore(database, account);
          _profiles = _store!.customProfiles();
          _editorKey = GlobalKey<ReaderSettingsSheetState>();
        }
        final store = _store!;
        if (builtIn != null) return _builtIn(store, builtIn);
        return StreamBuilder<List<ReadingProfile>>(
          stream: _profiles,
          builder: (context, snapshot) {
            final profile = snapshot.data
                ?.where((profile) => profile.id == widget.profileId)
                .firstOrNull;
            if (profile == null) {
              return _page(
                const LText('Reading profile'),
                snapshot.hasData
                    ? const InkEmptyState(
                        icon: InkIcons.warningCircle,
                        title: 'This reading profile no longer exists.',
                      )
                    : const Align(
                        alignment: Alignment.topCenter,
                        child: LinearProgressIndicator(),
                      ),
              );
            }
            return _page(
              Text(profile.name),
              ReaderSettingsSheet(
                key: _editorKey,
                showScope: false,
                showLibraryApply: false,
                store: store,
                profileId: profile.id,
                header: _ProfileHeader(
                  key: ValueKey(profile.id),
                  profile: profile,
                  onRename: (name) async {
                    try {
                      await store.renameProfile(profile.id, name);
                      // The editor holds the stored name: reload it so a later
                      // edit does not write the old one back.
                      await _editorKey.currentState?.reload();
                    } catch (_) {
                      if (mounted) {
                        _message('Unable to save the reading profile.');
                      }
                    }
                  },
                  onDuplicate: () => unawaited(_duplicate(store, profile)),
                  onDelete: () => unawaited(_delete(store, profile)),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _builtIn(ReaderStore store, ReadingProfile profile) => _page(
    LText(profile.name),
    ListView(
      padding: InkoraLayout.settingsPagePadding,
      children: [
        const LText(
          'Built-in profiles cannot be changed. Duplicate one to make your own.',
        ),
        const SizedBox(height: InkSpace.md),
        Column(
          key: const Key('reading-profile-summary'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (label, value) in readingProfileDetails(
              context,
              profile,
            ))
              InkSettingTile(title: label, subtitle: value),
          ],
        ),
        const SizedBox(height: InkSpace.lg),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.icon(
            key: const Key('reading-profile-duplicate'),
            onPressed: () => unawaited(_duplicate(store, profile)),
            icon: const Icon(InkIcons.copy),
            label: const LText('Duplicate'),
          ),
        ),
      ],
    ),
  );

  Widget _page(Widget title, Widget child) =>
      SettingsPage(title: title, backLocation: _back, child: child);
}

class _ProfileHeader extends StatefulWidget {
  const _ProfileHeader({
    super.key,
    required this.profile,
    required this.onRename,
    required this.onDuplicate,
    required this.onDelete,
  });
  final ReadingProfile profile;
  final Future<void> Function(String name) onRename;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;

  @override
  State<_ProfileHeader> createState() => _ProfileHeaderState();
}

class _ProfileHeaderState extends State<_ProfileHeader> {
  late final _name = TextEditingController(text: widget.profile.name);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    final value = _name.text.trim();
    if (value.isEmpty) {
      _name.text = widget.profile.name;
    } else if (value != widget.profile.name) {
      unawaited(widget.onRename(value));
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: InkSpace.lg),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('reading-profile-rename'),
          controller: _name,
          focusNode: _focus,
          maxLength: ReadingProfile.maxNameLength,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(labelText: context.tr('Profile name')),
          onSubmitted: (_) => _commit(),
        ),
        const SizedBox(height: InkSpace.sm),
        Wrap(
          spacing: InkSpace.md,
          runSpacing: InkSpace.sm,
          children: [
            OutlinedButton.icon(
              key: const Key('reading-profile-duplicate'),
              onPressed: widget.onDuplicate,
              icon: const Icon(InkIcons.copy),
              label: const LText('Duplicate'),
            ),
            OutlinedButton.icon(
              key: const Key('reading-profile-delete'),
              onPressed: widget.onDelete,
              icon: const Icon(InkIcons.trash),
              label: const LText('Delete profile'),
            ),
          ],
        ),
      ],
    ),
  );
}
