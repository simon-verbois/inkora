import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_dropdown.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../library/domain/catalogue.dart';
import '../../library/domain/info_card.dart';
import '../../library/presentation/info_card.dart'
    show infoFactIcon, infoFactLabel;

/// Source message naming a card template.
String infoTemplateLabel(InfoTemplate template) => switch (template) {
  InfoTemplate.grid => 'Four cells',
  InfoTemplate.pairAndWide => 'Two cells above a wide cell',
  InfoTemplate.wideAndPair => 'A wide cell above two cells',
  InfoTemplate.pair => 'Two cells',
  InfoTemplate.stack => 'Two wide cells',
  InfoTemplate.wide => 'One wide cell',
};

/// Edits the information card of series or book pages: a template, then what
/// each of its cells shows. The preview has the card's shape; tapping a cell
/// lists the facts it can show.
class InfoCardEditor extends StatelessWidget {
  const InfoCardEditor({
    super.key,
    required this.kind,
    required this.config,
    required this.onChanged,
  });
  final CatalogueKind kind;
  final InfoCardConfig config;

  /// Null while a save is running.
  final ValueChanged<InfoCardConfig>? onChanged;

  Future<void> _choose(BuildContext context, int cell) async {
    final facts = InfoFact.forKind(kind);
    final chosen = await showInkSheet<InfoFact>(
      context: context,
      title: 'Choose what to show',
      scrollable: true,
      heightFactor: .7,
      child: Column(
        children: [
          for (final fact in facts)
            ListTile(
              key: ValueKey('info-fact-${fact.name}'),
              leading: Icon(infoFactIcon(fact)),
              title: LText(infoFactLabel(fact)),
              trailing: fact == config.facts[cell]
                  ? const Icon(InkIcons.check)
                  : null,
              selected: fact == config.facts[cell],
              onTap: () => Navigator.of(context, rootNavigator: true).pop(fact),
            ),
        ],
      ),
    );
    if (chosen != null && chosen != config.facts[cell]) {
      onChanged?.call(config.withFact(cell, chosen));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = InkoraColors.of(context);
    var next = 0;
    final rows = <Widget>[];
    for (final count in config.template.rows) {
      final cells = <Widget>[];
      for (var i = 0; i < count; i++) {
        final cell = next++;
        final fact = config.facts[cell];
        cells.add(
          Expanded(
            child: Semantics(
              button: true,
              label:
                  '${context.tr('Cell {0}', [cell + 1])}: '
                  '${context.tr(infoFactLabel(fact))}',
              excludeSemantics: true,
              child: Material(
                color: colors.raised.withValues(alpha: .55),
                borderRadius: InkRadius.medium,
                child: InkWell(
                  key: ValueKey('info-cell-${kind.name}-$cell'),
                  borderRadius: InkRadius.medium,
                  onTap: onChanged == null
                      ? null
                      : () => _choose(context, cell),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 64),
                    child: Padding(
                      padding: const EdgeInsets.all(InkSpace.md),
                      child: Row(
                        children: [
                          Icon(
                            infoFactIcon(fact),
                            size: 22,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: InkSpace.md),
                          Expanded(
                            child: LText(
                              infoFactLabel(fact),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: fact == InfoFact.none
                                  ? theme.textTheme.bodyMedium?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    )
                                  : theme.textTheme.titleSmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        if (i < count - 1) cells.add(const SizedBox(width: InkSpace.sm));
      }
      rows.add(Row(children: cells));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkDropdown<InfoTemplate>(
          key: ValueKey('info-template-${kind.name}'),
          value: config.template,
          decoration: InputDecoration(labelText: context.tr('Layout')),
          items: [
            for (final template in InfoTemplate.values)
              InkDropdownOption(
                value: template,
                child: LText(infoTemplateLabel(template)),
              ),
          ],
          onChanged: onChanged == null
              ? null
              : (template) => onChanged!(config.withTemplate(template)),
        ),
        const SizedBox(height: InkSpace.md),
        const LText('Tap a cell to choose what it shows.'),
        const SizedBox(height: InkSpace.md),
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const SizedBox(height: InkSpace.sm),
          rows[i],
        ],
      ],
    );
  }
}
