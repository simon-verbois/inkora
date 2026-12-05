part of 'catalogue_screen.dart';

/// Library choice of the catalogue: a compact selector in the toolbar or a
/// floating Home action opening a library panel.
extension _LibrarySelector on _CatalogueScreenState {
  Widget _libraryButton(
    CatalogueItem? library,
    AsyncValue<LocalCataloguePage> libraries, {
    bool floating = false,
  }) {
    final label =
        library?.title ??
        context.tr(_libraryId == null ? 'All libraries' : 'Selected library');
    if (floating) {
      return _HomeAction(
        key: const Key('catalogue-floating-library'),
        tooltip: context.tr('Choose a library'),
        onPressed: () async {
          final choice = await showInkPopup<(String?,)>(
            context: context,
            title: 'Choose a library',
            child: Builder(
              builder: (panelContext) => ListView(
                children: [
                  ListTile(
                    key: const Key('library-choice-all'),
                    selected: _libraryId == null,
                    leading: Icon(
                      _libraryId == null
                          ? InkIcons.checkCircle
                          : InkIcons.books,
                    ),
                    title: const LText('All libraries'),
                    onTap: () => Navigator.pop(panelContext, (null,)),
                  ),
                  ...libraries.when(
                    loading: () => [const LinearProgressIndicator()],
                    error: (_, _) => [
                      const LText('Saved libraries unavailable.'),
                    ],
                    data: (page) => [
                      for (final item in page.items)
                        ListTile(
                          key: ValueKey('library-choice-${item.id}'),
                          selected: item.id == _libraryId,
                          leading: Icon(
                            item.id == _libraryId
                                ? InkIcons.checkCircle
                                : InkIcons.books,
                          ),
                          title: Text(item.title),
                          onTap: () => Navigator.pop(panelContext, (item.id,)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          );
          if (mounted && choice != null) _selectLibrary(choice);
        },
        icon: InkIcons.books,
      );
    }
    final compact =
        MediaQuery.sizeOf(context).width <= MediaQuery.sizeOf(context).height ||
        MediaQuery.sizeOf(context).width < 600 ||
        MediaQuery.textScalerOf(context).scale(1) > 1.5;
    return PopupMenuButton<(String?,)>(
      key: const Key('library-selector'),
      tooltip: label,
      position: PopupMenuPosition.under,
      offset: const Offset(0, 4),
      useRootNavigator: true,
      popUpAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : const AnimationStyle(duration: InkoraMotion.tab),
      constraints: BoxConstraints(
        minWidth: 240,
        maxWidth: (MediaQuery.sizeOf(context).width - 32).clamp(240, 320),
        maxHeight: (MediaQuery.sizeOf(context).height * .6).clamp(48, 360),
      ),
      onSelected: _selectLibrary,
      itemBuilder: (_) => [
        CheckedPopupMenuItem<(String?,)>(
          key: const Key('library-choice-all'),
          value: (null,),
          checked: _libraryId == null,
          child: const LText('All libraries'),
        ),
        ...libraries.when(
          loading: () => [
            const PopupMenuItem<(String?,)>(
              enabled: false,
              child: LinearProgressIndicator(),
            ),
          ],
          error: (_, _) => [
            const PopupMenuItem<(String?,)>(
              enabled: false,
              child: LText('Saved libraries unavailable.'),
            ),
          ],
          data: (page) => [
            for (final item in page.items)
              CheckedPopupMenuItem<(String?,)>(
                key: ValueKey('library-choice-${item.id}'),
                value: (item.id,),
                checked: item.id == _libraryId,
                child: Text(item.title),
              ),
          ],
        ),
      ],
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: 48,
          minWidth: 48,
          maxWidth: compact ? 48 : double.infinity,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Semantics(
            label: compact ? label : null,
            hint: context.tr('Choose a library'),
            button: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(InkIcons.books, size: 18),
                if (!compact) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                const SizedBox(width: 6),
                const Icon(InkIcons.caretDown, size: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Permanent Home controls: generous targets and the shared header surface,
/// no scroll listener or per-frame rebuild owner.
class _HomeAction extends StatelessWidget {
  const _HomeAction({
    super.key,
    required this.tooltip,
    required this.onPressed,
    required this.icon,
  });
  final String tooltip;
  final VoidCallback onPressed;
  final IconData icon;

  /// Round floating action diameter; stays above the 48 dp touch target.
  static const size = 52.0;

  @override
  Widget build(BuildContext context) => InkOverlaySurface(
    circular: true,
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(size),
        backgroundColor: Colors.transparent,
        foregroundColor: InkoraTheme.brandColorOf(context),
        shape: const CircleBorder(),
      ),
      icon: Icon(icon, size: 24),
    ),
  );
}
