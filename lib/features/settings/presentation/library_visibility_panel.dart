import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../connection/application/session_controller.dart';
import '../application/library_visibility_provider.dart';

class LibraryVisibilityPanel extends ConsumerStatefulWidget {
  const LibraryVisibilityPanel({
    super.key,
    this.accountId,
    this.expanded = false,
  });
  final String? accountId;
  final bool expanded;

  @override
  ConsumerState<LibraryVisibilityPanel> createState() =>
      _LibraryVisibilityPanelState();
}

class _LibraryVisibilityPanelState
    extends ConsumerState<LibraryVisibilityPanel> {
  bool _saving = false;

  Future<void> _save(Set<String>? included) async {
    if (_saving) return;
    // Capture the account-owned store before awaiting or switching accounts.
    final store = widget.accountId == null
        ? ref.read(libraryVisibilityStoreProvider).asData?.value
        : ref
              .read(accountVisibilityStoreProvider(widget.accountId!))
              .asData
              ?.value;
    if (store == null ||
        store.accountId !=
            (widget.accountId ??
                ref.read(sessionProvider).session?.accountId)) {
      return;
    }
    setState(() => _saving = true);
    try {
      await store.save(included);
    } catch (_) {
      if (mounted) {
        notifyInk(context, 'Unable to save library selection. Try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final libraries = widget.accountId == null
        ? ref.watch(accessibleLibrariesProvider)
        : ref.watch(accountLibrariesProvider(widget.accountId!));
    final visibility = widget.accountId == null
        ? ref.watch(libraryVisibilityProvider)
        : ref.watch(accountVisibilityProvider(widget.accountId!));
    final children = <Widget>[
      if (libraries.hasError || visibility.hasError)
        TextButton(
          onPressed: () {
            final account = widget.accountId;
            if (account == null) {
              ref.invalidate(accessibleLibrariesProvider);
              ref.invalidate(libraryVisibilityProvider);
            } else {
              ref.invalidate(accountLibrariesProvider(account));
              ref.invalidate(accountVisibilityProvider(account));
            }
          },
          child: const LText('Retry'),
        )
      else if (libraries.isLoading ||
          visibility.isLoading ||
          !libraries.hasValue ||
          !visibility.hasValue)
        const LinearProgressIndicator()
      else ...[
        const Padding(
          padding: EdgeInsets.symmetric(
            horizontal: InkSpace.lg,
            vertical: InkSpace.sm,
          ),
          child: LText(
            'Only libraries available to this account are listed. Your selection applies to this account on this device.',
          ),
        ),
        SwitchListTile(
          key: const Key('all-accessible-libraries'),
          title: const LText('Show all accessible libraries'),
          value: visibility.requireValue == null,
          onChanged: _saving
              ? null
              : (all) => _save(
                  all
                      ? null
                      : libraries.requireValue.map((item) => item.id).toSet(),
                ),
        ),
        if (libraries.requireValue.isEmpty)
          const InkEmptyState(
            icon: InkIcons.books,
            title: 'No saved libraries',
          ),
        for (final library in libraries.requireValue)
          CheckboxListTile(
            key: ValueKey('visible-library-${library.id}'),
            title: Text(library.title),
            value: visibility.requireValue?.contains(library.id) ?? true,
            onChanged: _saving
                ? null
                : (checked) {
                    final included = {
                      ...visibility.requireValue ??
                          libraries.requireValue.map((item) => item.id).toSet(),
                    };
                    if (checked == true) {
                      included.add(library.id);
                    } else {
                      included.remove(library.id);
                    }
                    _save(included);
                  },
          ),
      ],
    ];
    return widget.expanded
        ? Column(
            key: const Key('library-visibility'),
            mainAxisSize: MainAxisSize.min,
            children: children,
          )
        : ExpansionTile(
            key: const Key('library-visibility'),
            title: const LText('Libraries to display'),
            children: children,
          );
  }
}
