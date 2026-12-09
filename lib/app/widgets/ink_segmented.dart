import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../theme/inkora_theme.dart';

/// One choice of an [InkSegmented] control.
class InkSegmentedOption<T extends Object> {
  const InkSegmentedOption({required this.value, required this.label});
  final T value;

  /// Source message shown in the segment (a number may be passed as is).
  final String label;
}

/// A labelled single-choice control for two or three short options, shown
/// together at full width. Longer lists stay [InkDropdown] fields.
///
/// [onChanged] is null while the control is disabled or a save is running.
class InkSegmented<T extends Object> extends StatelessWidget {
  const InkSegmented({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  /// Source message naming the control.
  final String label;
  final T value;
  final List<InkSegmentedOption<T>> options;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LText(label, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: InkSpace.sm),
      SegmentedButton<T>(
        showSelectedIcon: false,
        segments: [
          for (final option in options)
            ButtonSegment<T>(
              value: option.value,
              label: LText(
                option.label,
                textAlign: TextAlign.center,
                softWrap: true,
              ),
            ),
        ],
        selected: {value},
        onSelectionChanged: onChanged == null
            ? null
            : (selection) {
                if (selection.first != value) onChanged!(selection.first);
              },
      ),
    ],
  );
}
