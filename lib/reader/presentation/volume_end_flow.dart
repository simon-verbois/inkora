import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_strings.dart';
import '../../features/library/domain/catalogue.dart';
import '../../features/library/presentation/book_cover.dart';
import '../../offline/application/offline_coordinator.dart';

/// End-of-volume choice: read the next volume or return to the series.
class VolumeEndSheet extends ConsumerWidget {
  const VolumeEndSheet({required this.next, super.key});
  final CatalogueItem? next;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloaded = ref.watch(
      downloadedBooksProvider.select(
        (value) =>
            value.asData?.value.any((b) => b.item.id == next?.id) ?? false,
      ),
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: LText(
                    'Finish volume',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                const CloseButton(),
              ],
            ),
            if (next != null) ...[
              Center(
                child: SizedBox(
                  width: 120,
                  height: 180,
                  child: BookCover(item: next!),
                ),
              ),
              const SizedBox(height: 12),
              Text(next!.title, textAlign: TextAlign.center),
              LText(
                downloaded
                    ? 'Available offline'
                    : 'Download required for offline reading',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: next!.canOpen
                    ? () => Navigator.pop(context, 'next')
                    : null,
                child: const LText('Read next volume'),
              ),
            ] else
              const LText('No next chapter is available.'),
            TextButton(
              onPressed: () => Navigator.pop(context, 'series'),
              child: const LText('Return to series'),
            ),
          ],
        ),
      ),
    );
  }
}
