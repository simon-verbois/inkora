import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_strings.dart';
import '../../app/widgets/inkora_widgets.dart';

/// Confirms replacing every series and book preference in a library.
Future<bool?> showLibraryApplyDialog(BuildContext context) =>
    showInkPopup<bool>(
      context: context,
      heightFactor: .45,
      child: Builder(
        builder: (sheetContext) => SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const InkSheetHeader(title: 'Apply to all series and books?'),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const LText(
                      'Apply these preferences to every series and book in this library, replacing their custom reading preferences.',
                    ),
                    const SizedBox(height: 24),
                    OverflowBar(
                      alignment: MainAxisAlignment.end,
                      spacing: 12,
                      overflowSpacing: 12,
                      children: [
                        OutlinedButton(
                          key: const Key('library-apply-cancel'),
                          onPressed: () => Navigator.pop(sheetContext, false),
                          child: const LText('Cancel'),
                        ),
                        FilledButton(
                          key: const Key('library-apply-confirm'),
                          onPressed: () => Navigator.pop(sheetContext, true),
                          child: const LText('Apply'),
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
    );
