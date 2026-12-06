import 'package:material_ui/material_ui.dart';

import '../../app/icons/inkora_icons.dart';
import '../../app/l10n/app_strings.dart';
import '../../app/theme/inkora_theme.dart';
import '../../app/widgets/inkora_widgets.dart';
import '../domain/ebook_locator.dart';

/// Bookmark list with add/remove. [bookmarks] is read on every rebuild so
/// the sheet follows mutations; [onOpen] runs after the sheet has closed.
Future<void> showEbookBookmarksSheet(
  BuildContext context, {
  required List<EbookLocator> Function() bookmarks,
  required bool Function() canAdd,
  required Future<void> Function() onAdd,
  required Future<void> Function(EbookLocator bookmark) onOpen,
  required Future<void> Function(EbookLocator bookmark) onRemove,
}) {
  return showInkSheet<void>(
    context: context,
    heightFactor: .7,
    child: StatefulBuilder(
      builder: (context, update) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkSheetHeader(
            title: 'Bookmarks',
            action: IconButton(
              tooltip: context.tr('Add bookmark'),
              icon: const Icon(Icons.add),
              onPressed: !canAdd()
                  ? null
                  : () async {
                      await onAdd();
                      if (context.mounted) update(() {});
                    },
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(
              horizontal: InkSpace.lg,
              vertical: InkSpace.sm,
            ),
            child: LText('Hold a word or line, then choose Add bookmark.'),
          ),
          Expanded(
            child: bookmarks().isEmpty
                ? const SingleChildScrollView(
                    child: InkEmptyState(
                      icon: InkIcons.bookmarks,
                      title: 'No bookmarks yet.',
                    ),
                  )
                : ListView.builder(
                    itemCount: bookmarks().length,
                    itemBuilder: (context, i) {
                      final bookmark = bookmarks()[i];
                      return ListTile(
                        title: Text(
                          bookmark.value['title'] as String? ??
                              context.tr('Bookmark {0}', [i + 1]),
                        ),
                        subtitle: bookmark.excerpt.isEmpty
                            ? null
                            : Text(
                                bookmark.excerpt,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                        onTap: () async {
                          final route = ModalRoute.of(context);
                          Navigator.pop(context);
                          // Native layout restoration during sheet dismissal
                          // can overwrite a jump within the same chapter.
                          await route?.completed;
                          await onOpen(bookmark);
                        },
                        trailing: IconButton(
                          tooltip: context.tr('Remove bookmark'),
                          icon: const Icon(Icons.close),
                          onPressed: () async {
                            await onRemove(bookmark);
                            if (context.mounted) update(() {});
                          },
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    ),
  );
}
