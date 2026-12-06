part of 'catalogue_screen.dart';

/// Library choice of the catalogue: a floating action opening a library panel.
extension _LibrarySelector on _CatalogueScreenState {
  Widget _libraryButton(AsyncValue<LocalCataloguePage> libraries) {
    return BrowseFloatingAction(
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
                    _libraryId == null ? InkIcons.checkCircle : InkIcons.books,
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
}
