import 'package:material_ui/material_ui.dart';

import '../../../app/release_information.dart';

/// Headings, paragraphs and bullets of one release's notes.
class ChangelogBlockList extends StatelessWidget {
  const ChangelogBlockList(this.blocks, {super.key});
  final List<ChangelogBlock> blocks;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final block in blocks)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: switch (block.kind) {
            ChangelogBlockKind.heading => Semantics(
              header: true,
              child: Text(
                block.text,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            ChangelogBlockKind.paragraph => Text(block.text),
            ChangelogBlockKind.bullet => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('•  '),
                Expanded(child: Text(block.text)),
              ],
            ),
          },
        ),
    ],
  );
}
