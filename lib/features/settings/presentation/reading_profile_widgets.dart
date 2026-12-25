import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_strings.dart';
import '../../../app/widgets/ink_dropdown.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../../reader/data/reader_store.dart';
import '../../../reader/domain/reading_profiles.dart';
import '../../../reader/domain/reading_settings.dart';

/// Name shown for [profile]: built-in names are localized, custom names are
/// the user's own text.
String readingProfileName(BuildContext context, ReadingProfile profile) =>
    profile.builtIn ? context.tr(profile.name) : profile.name;

/// One line saying what [profile] sets, from existing localized labels.
String readingProfileSummary(BuildContext context, ReadingProfile profile) {
  final settings = ReadingSettings.resolve([profile.overrides]);
  final parts = <String>[
    if (settings.mode == ReadingMode.ebook)
      switch (settings.background.current) {
        ReadingBackground.white => 'White',
        ReadingBackground.gray => 'Gray',
        ReadingBackground.slate => 'Night',
        ReadingBackground.black => 'Black',
        _ => 'Sepia',
      }
    else ...[
      switch (settings.direction) {
        ReadingDirection.leftToRight => 'Left to right',
        ReadingDirection.rightToLeft => 'Right to left',
        ReadingDirection.vertical => 'Vertical pages',
      },
      switch (settings.fit) {
        ReadingFit.page => 'Fit page',
        ReadingFit.width => 'Fit width',
        ReadingFit.comfort => 'Comfortable width',
        ReadingFit.content => 'Fit content',
      },
    ],
  ];
  return parts.map(context.tr).join(' · ');
}

/// Label and value of each setting a profile fixes, from existing messages.
List<(String, String)> readingProfileDetails(
  BuildContext context,
  ReadingProfile profile,
) {
  final settings = ReadingSettings.resolve([profile.overrides]);
  final ebook = settings.mode == ReadingMode.ebook;
  final webtoon = settings.mode == ReadingMode.webtoon;
  return [
    if (!ebook && !webtoon)
      (
        'Direction',
        switch (settings.direction) {
          ReadingDirection.leftToRight => 'Left to right',
          ReadingDirection.rightToLeft => 'Right to left',
          ReadingDirection.vertical => 'Vertical pages',
        },
      ),
    if (!ebook)
      (
        'Fit',
        switch (settings.fit) {
          ReadingFit.page => 'Fit page',
          ReadingFit.width => 'Fit width',
          ReadingFit.comfort => 'Comfortable width',
          ReadingFit.content => 'Fit content',
        },
      ),
    if (!ebook && !webtoon)
      (
        'Page layout',
        switch (settings.layout) {
          ReadingLayout.single => 'Single page',
          ReadingLayout.doublePage => 'Two pages',
          ReadingLayout.automatic => 'Automatic',
        },
      ),
    (
      'Background',
      switch (settings.background.current) {
        ReadingBackground.white => 'White',
        ReadingBackground.gray => 'Gray',
        ReadingBackground.slate => 'Night',
        ReadingBackground.black => 'Black',
        _ => 'Sepia',
      },
    ),
  ].map((entry) => (context.tr(entry.$1), context.tr(entry.$2))).toList();
}

/// Whether a library layer holds settings of its own on top of its profile.
bool hasLibraryCustomisation(ReadingOverrides overrides, {bool mode = true}) =>
    overrides.toJson().entries.any(
      (entry) =>
          entry.value != null &&
          entry.key != 'libraryDefaults' &&
          entry.key != 'profileId' &&
          (mode || entry.key != 'mode'),
    );

/// The profile a library uses: the one it names, or, for libraries saved
/// before profiles existed, the built-in profile of its reading mode.
ReadingProfile? libraryProfile(
  ReadingOverrides? library,
  List<ReadingProfile> custom,
) {
  final id = library?.profileId;
  if (id != null) {
    return ReadingProfile.builtInById(id) ??
        custom.where((profile) => profile.id == id).firstOrNull;
  }
  final mode = library?.mode;
  return mode == null ? null : ReadingProfile.forMode(mode);
}

/// Profile choices: every built-in profile, then the account's own.
List<ReadingProfile> readingProfileChoices(List<ReadingProfile> custom) => [
  ...ReadingProfile.builtInProfiles,
  ...custom,
];

/// What the user typed in the new-profile sheet.
typedef NewReadingProfile = ({String name, String baseId});

/// Asks for a profile name and the profile to start from.
Future<NewReadingProfile?> showNewReadingProfileSheet(
  BuildContext context, {
  required List<ReadingProfile> custom,
  String? suggestedBase,
}) => showInkPopup<NewReadingProfile>(
  context: context,
  title: 'New profile',
  child: _NewReadingProfileForm(custom: custom, base: suggestedBase),
);

class _NewReadingProfileForm extends StatefulWidget {
  const _NewReadingProfileForm({required this.custom, this.base});
  final List<ReadingProfile> custom;
  final String? base;
  @override
  State<_NewReadingProfileForm> createState() => _NewReadingProfileFormState();
}

class _NewReadingProfileFormState extends State<_NewReadingProfileForm> {
  final _name = TextEditingController();
  late String _base =
      widget.base ?? ReadingProfile.forMode(ReadingMode.comics).id;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final choices = readingProfileChoices(widget.custom);
    final valid = _name.text.trim().isNotEmpty;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('reading-profile-name'),
            controller: _name,
            autofocus: true,
            maxLength: ReadingProfile.maxNameLength,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(labelText: context.tr('Profile name')),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => valid ? _submit() : null,
          ),
          const SizedBox(height: 12),
          InkDropdown<String>(
            key: const Key('reading-profile-base'),
            value: _base,
            decoration: InputDecoration(labelText: context.tr('Start from')),
            items: [
              for (final profile in choices)
                InkDropdownOption(
                  key: ValueKey('reading-profile-base-${profile.id}'),
                  value: profile.id,
                  child: profile.builtIn
                      ? LText(profile.name)
                      : Text(profile.name),
                ),
            ],
            onChanged: (value) => setState(() => _base = value),
          ),
          const SizedBox(height: 24),
          OverflowBar(
            alignment: MainAxisAlignment.end,
            spacing: 12,
            overflowSpacing: 12,
            children: [
              OutlinedButton(
                key: const Key('reading-profile-cancel'),
                onPressed: () => Navigator.pop(context),
                child: const LText('Cancel'),
              ),
              FilledButton(
                key: const Key('reading-profile-create'),
                onPressed: valid ? _submit : null,
                child: const LText('Create'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _submit() => Navigator.pop<NewReadingProfile>(context, (
    name: _name.text.trim(),
    baseId: _base,
  ));
}

/// Asks before [title] is carried out; true when the user confirms.
Future<bool> confirmReadingProfileAction(
  BuildContext context, {
  required String title,
  required String message,
  List<Object?> arguments = const [],
  required String action,
}) async =>
    await showInkPopup<bool>(
      context: context,
      heightFactor: .45,
      child: Builder(
        builder: (sheetContext) => SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkSheetHeader(title: title),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LText(message, arguments: arguments),
                    const SizedBox(height: 24),
                    OverflowBar(
                      alignment: MainAxisAlignment.end,
                      spacing: 12,
                      overflowSpacing: 12,
                      children: [
                        OutlinedButton(
                          key: const Key('reading-profile-confirm-cancel'),
                          onPressed: () => Navigator.pop(sheetContext, false),
                          child: const LText('Cancel'),
                        ),
                        FilledButton(
                          key: const Key('reading-profile-confirm'),
                          onPressed: () => Navigator.pop(sheetContext, true),
                          child: LText(action),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ) ==
    true;

/// Chooses the reading profile of one library above its own settings.
class LibraryProfilePicker extends StatefulWidget {
  const LibraryProfilePicker({
    super.key,
    required this.store,
    required this.libraryId,
    required this.onChanged,
  });
  final ReaderStore store;
  final String libraryId;

  /// Called after the library's stored settings changed, so the editor below
  /// can reload them.
  final VoidCallback onChanged;

  @override
  State<LibraryProfilePicker> createState() => _LibraryProfilePickerState();
}

class _LibraryProfilePickerState extends State<LibraryProfilePicker> {
  static const _appDefaults = '';
  late Stream<List<ReadingProfile>> _profiles = widget.store.customProfiles();
  late Stream<Map<String, ReadingOverrides>> _libraries = widget.store
      .libraryDefaults();

  @override
  void didUpdateWidget(LibraryProfilePicker old) {
    super.didUpdateWidget(old);
    if (old.store != widget.store) {
      _profiles = widget.store.customProfiles();
      _libraries = widget.store.libraryDefaults();
    }
  }

  Future<void> _assign(String? profileId) async {
    try {
      await widget.store.assignProfile(widget.libraryId, profileId);
      widget.onChanged();
    } catch (_) {
      if (mounted) {
        notifyInk(context, 'Unable to save the reading profile.');
      }
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<ReadingProfile>>(
    stream: _profiles,
    builder: (context, profiles) =>
        StreamBuilder<Map<String, ReadingOverrides>>(
          stream: _libraries,
          builder: (context, libraries) {
            final custom = profiles.data ?? const <ReadingProfile>[];
            final stored = libraries.data?[widget.libraryId];
            final current = libraryProfile(stored, custom);
            final customised =
                stored != null &&
                hasLibraryCustomisation(stored, mode: stored.profileId != null);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkChoiceTile<String>(
                  key: const Key('library-profile'),
                  title: context.tr('Profile'),
                  value: current?.id ?? _appDefaults,
                  helper: current == null
                      ? null
                      : context.tr(
                          'The settings below adjust this profile for this library only.',
                        ),
                  items: [
                    const InkDropdownOption(
                      key: ValueKey('library-profile-option-defaults'),
                      value: _appDefaults,
                      child: LText('App defaults'),
                    ),
                    for (final profile in readingProfileChoices(custom))
                      InkDropdownOption(
                        key: ValueKey('library-profile-option-${profile.id}'),
                        value: profile.id,
                        child: profile.builtIn
                            ? LText(profile.name)
                            : Text(profile.name),
                      ),
                  ],
                  onChanged: libraries.hasData && profiles.hasData
                      ? (id) => unawaited(_assign(id.isEmpty ? null : id))
                      : null,
                ),
                if (current != null && customised)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      key: const Key('library-profile-reset'),
                      onPressed: () => unawaited(_assign(current.id)),
                      child: const LText('Reset to profile'),
                    ),
                  ),
              ],
            );
          },
        ),
  );
}
