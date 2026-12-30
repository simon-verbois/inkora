import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/icons/inkora_icons.dart';
import '../../app/l10n/app_strings.dart';
import '../../app/theme/inkora_motion.dart';
import '../../app/theme/inkora_theme.dart';
import '../../app/widgets/ink_dropdown.dart';
import '../../app/widgets/ink_settings_card.dart';
import '../../app/widgets/ink_settings_section.dart';
import '../../app/widgets/inkora_widgets.dart';
import '../data/reader_store.dart';
import '../domain/reader_manifest.dart';
import '../domain/reading_settings.dart';
import 'ebook_background_picker.dart';
import 'ebook_colors_dialog.dart';
import 'ebook_presentation.dart';
import 'ebook_settings_controls.dart';
import 'ebook_style_picker.dart';
import 'library_apply_dialog.dart';
import 'reader_settings_editor.dart';
import 'reader_settings_layout.dart';
import 'reader_settings_scope_selector.dart';
import 'webtoon_quality_controls.dart';

/// Scoped reading preferences. Every change applies immediately: it is
/// persisted to the selected scope (latest value wins, unchanged values are
/// skipped) and the open reader follows the account's settings stream. There
/// is no Save or Cancel; controls are grouped in one scrolling form.
class ReaderSettingsSheet extends StatefulWidget {
  const ReaderSettingsSheet({
    required this.store,
    this.manifest,
    this.libraryId,
    this.profileId,
    this.header,
    this.onSaved,
    this.showTitle = true,
    this.showScope = true,
    this.showLibraryApply = true,
    this.showMode = true,
    this.qualityOnly = false,
    this.upscalingControls,
    this.modal = false,
    super.key,
  });

  /// Called by [ReaderSettingsSheetState.savePreferences] and after the
  /// library-wide replacement; the editor pops its route when absent.
  final VoidCallback? onSaved;
  final bool showTitle;
  final bool showScope;
  final bool showLibraryApply;

  /// Whether the reading mode is chosen here. A library takes its mode from
  /// its profile instead, which the owner shows through [header].
  final bool showMode;

  final bool qualityOnly;
  final Widget? upscalingControls;
  final bool modal;
  final ReaderStore store;
  final ReaderManifest? manifest;
  final String? libraryId;

  /// Edits this custom profile's reading overrides instead of a library, series
  /// or book.
  final String? profileId;

  /// Interactive content above the controls, such as a profile picker.
  final Widget? header;
  @override
  ReaderSettingsSheetState createState() => ReaderSettingsSheetState();
}

class ReaderSettingsSheetState extends State<ReaderSettingsSheet> {
  late SettingsScope _scope;
  Map<SettingsScope, ReadingOverrides> _layers = {};
  ReadingOverrides _overrides = const ReadingOverrides();
  bool _loading = true;
  late final double _maximumStripRatio;
  int _generation = 0;
  String? _message;
  final _resolver = ReaderSettingsResolver();
  static const _saveFailure = 'Unable to save reading preferences.';

  // Live persistence: one writer, latest value per change, no duplicate rows.
  late final _writer = ReaderSettingsWriter(
    (scope, id, overrides) => widget.store.saveOverrides(scope, id, overrides),
    onFailure: () {
      if (mounted) setState(() => _message = _saveFailure);
    },
    onSaved: () {
      if (mounted && _message == _saveFailure) {
        setState(() => _message = null);
      }
    },
  );

  bool get _supportsTypography =>
      _effective.mode == ReadingMode.ebook &&
      (widget.manifest == null ||
          widget.manifest!.documentType == 'application/epub+zip');
  bool get _rasterControls =>
      widget.manifest?.isDocument == false ||
      _effective.mode != ReadingMode.ebook;
  String _id(SettingsScope scope) => switch (scope) {
    SettingsScope.global => '',
    SettingsScope.profile => widget.profileId!,
    SettingsScope.library => widget.libraryId ?? widget.manifest!.libraryId!,
    SettingsScope.series => widget.manifest!.seriesId!,
    SettingsScope.book => widget.manifest!.bookId,
  };
  @override
  void initState() {
    super.initState();
    // A library/global editor has no book geometry: show the conservative
    // long-strip bound. Book sheets scan their immutable manifest only once.
    _maximumStripRatio =
        widget.manifest?.pages.fold<double>(
          0,
          (maximum, page) => math.max(maximum, 1 / page.aspectRatio),
        ) ??
        double.infinity;
    _scope = widget.profileId != null
        ? SettingsScope.profile
        : widget.libraryId != null
        ? SettingsScope.library
        : widget.manifest == null
        ? SettingsScope.global
        : SettingsScope.book;
    _load(_scope);
  }

  Future<void> _load(SettingsScope scope) async {
    final generation = ++_generation;
    setState(() {
      _scope = scope;
      _loading = true;
      _message = null;
    });
    try {
      // Read layers only after earlier live writes reached the store.
      await _writer.flush();
      final loaded = await loadReaderSettings(
        widget.store,
        scope,
        libraryId: widget.libraryId,
        profileId: widget.profileId,
        manifest: widget.manifest,
      );
      if (mounted && generation == _generation) {
        final stored = loaded.stored;
        if (stored != null) _writer.remember((scope, _id(scope)), stored);
        setState(() {
          _layers = loaded.layers;
          _overrides = loaded.overrides;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() {
          _loading = false;
          _message = 'Unable to load reading preferences.';
        });
      }
    }
  }

  /// Rereads the stored layers after another control changed them, so the next
  /// edit does not write back a stale copy.
  Future<void> reload() => _load(_scope);

  /// Applies [next] to the selected scope at once and persists it.
  void _apply(ReadingOverrides next) {
    setState(() {
      _overrides = next;
      _message = null;
    });
    _writer.apply((_scope, _id(_scope)), next);
  }

  void _change(String key, Object? value) =>
      _apply(changeReaderOverride(_overrides, key, value));

  /// Resolved once per change of scope, layers or overrides.
  ReadingSettings get _effective => _resolver.resolve(
    scope: _scope,
    layers: _layers,
    overrides: _overrides,
    document: widget.manifest?.isDocument == true,
  );

  Widget _select(String label, String key, Map<String, String> choices) {
    final settings = _effective;
    final raw = switch (key) {
      'mode' => settings.mode.name,
      'direction' => settings.direction.name,
      'fit' => settings.fit.name,
      'layout' => settings.layout.name,
      'spreadPairing' => settings.spreadPairing.name,
      _ => throw ArgumentError('Unknown reading setting'),
    };
    return ReaderChoiceGroup(
      id: key,
      label: label,
      choices: choices,
      selected: raw,
      onSelected: _loading ? null : (value) => _change(key, value),
    );
  }

  Widget _imageQuality() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ReaderSettingsGrid(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _qualityChoice<ImageSampling>(
                'Image scaling',
                ImageSampling.values,
                _effective.imageQuality[RasterFormat.jpeg]?.sampling ??
                    ImageSampling.high,
                (value) => switch (value) {
                  ImageSampling.nearest => 'Nearest neighbour',
                  ImageSampling.smooth => 'Bilinear',
                  ImageSampling.high => 'High quality',
                },
                (value) => RasterQuality(
                  sampling: value,
                  filter:
                      _effective.imageQuality[RasterFormat.jpeg]?.filter ??
                      VisualFilter.original,
                ),
              ),
              const SizedBox(height: 8),
              LText(
                'High quality uses the rendering engine’s best image sampling. Scaling cannot restore details missing from the source.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          _qualityChoice<VisualFilter>(
            'Visual filter',
            VisualFilter.values,
            _effective.imageQuality[RasterFormat.jpeg]?.filter ??
                VisualFilter.original,
            (value) => switch (value) {
              VisualFilter.original => 'Original colours',
              VisualFilter.grayscale => 'Grayscale',
              VisualFilter.sepia => 'Sepia',
              VisualFilter.inverted => 'Invert colours',
            },
            (value) => RasterQuality(
              filter: value,
              sampling:
                  _effective.imageQuality[RasterFormat.jpeg]?.sampling ??
                  ImageSampling.high,
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        title: const LText('Deepen blacks'),
        subtitle: const LText('Makes dark areas of pages darker and richer.'),
        value: _effective.deepenBlacks,
        onChanged: _loading ? null : (value) => _change('deepenBlacks', value),
      ),
    ],
  );

  Widget _qualityChoice<T extends Enum>(
    String label,
    List<T> values,
    T current,
    String Function(T) text,
    RasterQuality Function(T) update,
  ) => ReaderChoiceGroup(
    id: 'quality-all-${label == 'Image scaling' ? 'sampling' : 'filter'}',
    label: label,
    choices: {for (final value in values) value.name: text(value)},
    selected: current.name,
    onSelected: _loading
        ? null
        : (name) {
            final value = values.firstWhere((v) => v.name == name);
            _change('imageQuality', {
              for (final format in RasterFormat.values)
                format.name: update(value).toJson(),
            });
          },
  );

  /// Waits until every live change reached the store, then notifies the
  /// owner (setup Next, library return) or closes the editor.
  Future<bool> savePreferences() async {
    if (_loading) return false;
    await _writer.flush();
    if (!mounted || _writer.failed) return false;
    if (widget.onSaved != null) {
      widget.onSaved!();
    } else {
      Navigator.of(context).pop();
    }
    return true;
  }

  bool _libraryConfirmationOpen = false;

  Future<void> _applyToLibrary() async {
    if (_loading || _libraryConfirmationOpen) return;
    setState(() => _libraryConfirmationOpen = true);
    final bool? confirmed;
    try {
      confirmed = await showLibraryApplyDialog(context);
    } finally {
      if (mounted) setState(() => _libraryConfirmationOpen = false);
    }
    if (confirmed != true || !mounted) return;
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      await _writer.flush();
      await widget.store.applyLibraryDefaults(
        _id(SettingsScope.library),
        _overrides,
      );
      _writer.remember((
        SettingsScope.library,
        _id(SettingsScope.library),
      ), _overrides);
      if (mounted) {
        setState(() => _loading = false);
        if (widget.onSaved != null) {
          widget.onSaved!();
        } else {
          Navigator.of(context).pop();
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _message = 'Unable to apply library preferences. Try again.';
        });
      }
    }
  }

  Map<SettingsScope, String> get _scopeChoices => {
    if (widget.manifest != null) SettingsScope.book: 'This book',
    if (widget.manifest?.seriesId != null) SettingsScope.series: 'Series',
    if (widget.libraryId != null || widget.manifest?.libraryId != null)
      SettingsScope.library: 'Library',
    SettingsScope.global: 'Global',
  };

  Widget _backgroundControls({required bool ebook}) => ReaderBackgroundSwatches(
    artwork: !ebook,
    choices: {
      ReadingBackground.white: 'White',
      ReadingBackground.sepia: 'Sepia',
      if (ebook) ...{
        ReadingBackground.gray: 'Gray',
        ReadingBackground.slate: 'Night',
      },
      ReadingBackground.black: 'Black',
    },
    selected: ebook && _effective.ebook.customColors
        ? null
        : _effective.background.current,
    onCustom: ebook && _supportsTypography && !_loading ? _customColors : null,
    customSelected: _effective.ebook.customColors,
    onSelected: _loading
        ? null
        : (value) {
            // Freeze the legacy Paper fallback before changing its base color.
            _apply(
              ReadingOverrides.fromJson({
                ..._overrides.toJson(),
                'background': value.name,
                if (ebook)
                  'ebook': {
                    ...?_overrides.ebook,
                    'paperTexture': _effective.paperTexture,
                    'customColors': false,
                  },
              }),
            );
          },
  );

  Future<void> _customColors() async {
    final scope = _scope;
    final result = await showDialog<({int background, int? text})>(
      context: context,
      animationStyle: InkoraMotion.fastStyle(context),
      builder: (_) => EbookColorsDialog(settings: _effective.ebook),
    );
    if (result == null || !mounted || _scope != scope) return;
    _change('ebook', {
      ...?_overrides.ebook,
      'customColors': true,
      'backgroundColor': result.background,
      'textColor': result.text,
    });
  }

  Widget _ebookControls(EbookControlsSection section) => EbookSettingsControls(
    section: section,
    settings: _effective.ebook,
    onChanged: (key, value) =>
        _change('ebook', {...?_overrides.ebook, key: value}),
  );

  Widget _appearanceControls() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      EbookSettingsControls(
        section: EbookControlsSection.typography,
        settings: _effective.ebook,
        backgroundPicker: EbookBackgroundPicker(
          settings: _effective,
          onSelected: _loading
              ? null
              : (background) => _apply(
                  ReadingOverrides.fromJson({
                    ..._overrides.toJson(),
                    'background': background.name,
                    'ebook': {
                      ...?_overrides.ebook,
                      'customColors': false,
                      'paperTexture': _effective.paperTexture,
                    },
                  }),
                ),
          onCustom: _loading ? null : _customColors,
        ),
        onChanged: (key, value) =>
            _change('ebook', {...?_overrides.ebook, key: value}),
      ),
      if (EbookPresentation.supported)
        SwitchListTile.adaptive(
          key: const Key('ebook-paper-texture'),
          contentPadding: EdgeInsets.zero,
          title: const LText('Paper texture'),
          value: _effective.paperTexture,
          onChanged: _loading
              ? null
              : (value) => _change('ebook', {
                  ...?_overrides.ebook,
                  'paperTexture': value,
                }),
        ),
    ],
  );

  Widget _navigationControls() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [_ebookControls(EbookControlsSection.navigation)],
  );

  Widget _layoutControls() {
    // A global ebook default must not expose typography for a raster volume.
    final mode = _effective.mode == ReadingMode.ebook && _rasterControls
        ? ReadingMode.comics
        : _effective.mode;
    final fit = _effective.fit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionHeading('Page layout'),
        _card([
          if (mode != ReadingMode.ebook && mode != ReadingMode.webtoon) ...[
            _select('Direction', 'direction', {
              'leftToRight': 'Left to right',
              'rightToLeft': 'Right to left',
              'vertical': 'Vertical pages',
            }),
            const SizedBox(height: 20),
          ],
          if (mode != ReadingMode.ebook ||
              widget.manifest?.documentType == 'application/pdf') ...[
            _select(
              'Fit',
              'fit',
              mode == ReadingMode.webtoon
                  ? {
                      'comfort': 'Comfortable width',
                      'width': 'Full width',
                      if (fit == ReadingFit.page)
                        'page': 'Comfortable width (legacy)',
                    }
                  : {
                      'page': 'Fit page',
                      'width': 'Fit width',
                      if (mode != ReadingMode.ebook) 'content': 'Fit content',
                    },
            ),
            const SizedBox(height: 20),
          ],
          if (mode != ReadingMode.ebook && mode != ReadingMode.webtoon) ...[
            _select('Page layout', 'layout', {
              'single': 'Single page',
              'doublePage': 'Two pages',
              'automatic': 'Automatic',
            }),
            if (_effective.layout == ReadingLayout.automatic) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: LText(
                  'Two pages in landscape windows and on tablets.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
            _select('Pages', 'spreadPairing', {
              SpreadPairing.automatic.name: 'Automatic',
              SpreadPairing.unshifted.name: 'Pair pages from the first page',
              SpreadPairing.shifted.name: 'Shift page pairing by one',
            }),
            const SizedBox(height: 20),
          ],
        ]),
        _sectionHeading('Appearance'),
        _card([
          _backgroundControls(ebook: mode == ReadingMode.ebook),
          const SizedBox(height: 20),
          if (mode != ReadingMode.ebook)
            InkSlider(
              sliderKey: const Key('reader-spacing'),
              label: context.tr('Page spacing'),
              value: _effective.spacing.clamp(0, 64),
              min: 0,
              max: 64,
              divisions: 16,
              enabled: !_loading,
              formatValue: (v) => context.tr('{0} px', [v.round()]),
              onCommitted: (v) => _change('spacing', v.roundToDouble()),
            ),
          if (mode == ReadingMode.ebook) ...[
            EbookSettingsControls(
              section: EbookControlsSection.all,
              settings: _effective.ebook,
              pdf: widget.manifest?.documentType == 'application/pdf',
              onChanged: (key, value) =>
                  _change('ebook', {...?_overrides.ebook, key: value}),
            ),
          ],
        ]),
      ],
    );
  }

  /// The controls under one heading, on a pane of their own.
  static Widget _card(List<Widget> children) => InkSettingsCard(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: InkSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ],
  );

  Widget _sectionHeading(String title, {bool first = false}) =>
      InkSettingsHeading(title: title, first: first);

  Widget _sectionedContent() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (!widget.qualityOnly) ...[
        if (widget.manifest?.isDocument != true && widget.showMode) ...[
          _sectionHeading('Reading mode', first: true),
          _card([
            InkDropdown<ReadingMode>(
              key: const Key('reader-mode-selector'),
              value: _effective.mode,
              decoration: InputDecoration(labelText: context.tr('Mode')),
              items: [
                for (final entry in {
                  ReadingMode.manga: 'Manga',
                  ReadingMode.comics: 'Comics',
                  ReadingMode.webtoon: 'Webtoon',
                  if (widget.manifest == null ||
                      _effective.mode == ReadingMode.ebook)
                    ReadingMode.ebook: 'Ebooks',
                }.entries)
                  InkDropdownOption(
                    key: ValueKey('reader-mode-option-${entry.key.name}'),
                    value: entry.key,
                    child: LText(entry.value),
                  ),
              ],
              onChanged: _loading
                  ? null
                  : (mode) {
                      if (mode != _effective.mode) {
                        _change('mode', mode.name);
                      }
                    },
            ),
          ]),
        ],
        if (_supportsTypography) ...[
          _sectionHeading(
            'Appearance',
            first: widget.manifest?.isDocument == true,
          ),
          _card([_appearanceControls()]),
          _sectionHeading('Page layout'),
          _card([_ebookControls(EbookControlsSection.layout)]),
          _sectionHeading('Navigation'),
          _card([_navigationControls()]),
          _sectionHeading('Templates'),
          _card([
            EbookStylePicker(
              settings: _effective,
              onSelected: (style) => _apply(style.apply(_overrides)),
            ),
          ]),
        ] else
          _layoutControls(),
      ],
      // A profile carries the image quality of its pages too (the Webtoon
      // memory controls below follow its mode); ebooks have no raster pages.
      if (widget.qualityOnly ||
          widget.manifest?.isDocument == false ||
          (widget.profileId != null && _rasterControls)) ...[
        _sectionHeading('Rendering', first: widget.qualityOnly),
        _card([
          if (widget.qualityOnly) ...[
            const LText(
              'Part of your reading defaults. A library, series or book can override these.',
            ),
            const SizedBox(height: 16),
          ],
          _imageQuality(),
        ]),
        if (widget.upscalingControls != null) ...[widget.upscalingControls!],
        if (widget.qualityOnly || _effective.mode == ReadingMode.webtoon) ...[
          _sectionHeading('Webtoon'),
          _card([
            WebtoonQualityControls(
              settings: _effective,
              maximumStripRatio: _maximumStripRatio,
              onChanged: _loading ? null : _change,
            ),
          ]),
        ],
      ],
    ],
  );

  bool get _showsScope => widget.showScope && !widget.qualityOnly;

  Widget _scopeSelector() => ReaderSettingsScopeSelector(
    scope: _scope,
    choices: widget.manifest != null && widget.libraryId == null
        ? _scopeChoices
        : {_scope: _scopeChoices[_scope]!},
    onSelected: widget.manifest != null && widget.libraryId == null && !_loading
        ? (value) => _load(value)
        : null,
  );

  @override
  Widget build(BuildContext context) => SafeArea(
    top: !widget.modal,
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: InkoraLayout.maxSettingsWidth,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.modal && widget.showTitle)
              InkSheetHeader(
                title: widget.qualityOnly
                    ? 'Image quality'
                    : 'Reading preferences',
              ),
            if (_showsScope)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: _scopeSelector(),
              ),
            Flexible(
              child: Stack(
                children: [
                  SingleChildScrollView(
                    key: PageStorageKey(('reader-settings', _scope)),
                    padding: InkoraLayout.settingsPagePadding,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (widget.header != null) widget.header!,
                        AbsorbPointer(
                          absorbing: _loading,
                          child: _sectionedContent(),
                        ),
                        if (_scope == SettingsScope.library &&
                            widget.showLibraryApply) ...[
                          const SizedBox(height: 24),
                          OutlinedButton.icon(
                            key: const Key('apply-library-defaults'),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 14,
                              ),
                            ),
                            onPressed: _loading || _libraryConfirmationOpen
                                ? null
                                : _applyToLibrary,
                            icon: const Icon(InkIcons.books),
                            label: const LText(
                              'Apply to all series and books in this library',
                            ),
                          ),
                          const SizedBox(height: 8),
                          LText(
                            'Replaces the custom reading preferences of every series and book in this library with these settings.',
                            key: const Key('apply-library-help'),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                          ),
                        ],
                        if (_message != null) ...[
                          const SizedBox(height: 12),
                          LText(
                            _message!,
                            key: const Key('reader-settings-message'),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (_loading)
                    const Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: IgnorePointer(child: LinearProgressIndicator()),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
