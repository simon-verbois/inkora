import 'package:flutter/widgets.dart';

import '../../app/widgets/inkora_widgets.dart';
import '../../offline/presentation/progress_sheet.dart';
import '../data/reader_repository.dart';
import '../domain/reader_manifest.dart';

/// What a reader does when the progress sheet closes without applying a
/// change.
enum ReaderProgressRecovery {
  /// Release the hold and keep saving from the live surface. Used by the
  /// ebook reader, whose native surface keeps its position.
  resume,

  /// Keep the hold and reopen the book from storage if this sheet started
  /// holding. Used by the raster reader, whose viewport identity changed
  /// when the hold started, so only a reopened book saves again.
  reopen,
}

/// The reading-progress sheet flow shared by the raster and ebook readers.
///
/// Automatic position saves are held for one opened reader from the moment
/// the sheet writes an explicit position, so a stale viewport or debounced
/// location cannot overwrite it. A successful change reopens the book from
/// the stored position. Readers check [holds] or [active] before saving.
final class ReaderProgressHold {
  ReaderProgressHold({required this.recovery, this.onHold, this.settle});

  final ReaderProgressRecovery recovery;

  /// Called right after the hold starts, e.g. to drop a pending position.
  final VoidCallback? onHold;

  /// Awaited before the sheet opens, e.g. to write queued positions first.
  /// Without it the sheet opens synchronously.
  final Future<void> Function()? settle;

  /// The reader whose automatic saves are held, if any. Other flows that
  /// persist an explicit position (volume completion) set and restore it.
  OpenReader? held;

  /// Whether any reader is held.
  bool get active => held != null;

  /// Whether automatic saves from [reader] are held.
  bool holds(OpenReader reader) => identical(held, reader);

  /// Opens the progress sheet for [reader]. [current] is read once [settle]
  /// completes; [reopen] reloads the book from storage.
  Future<void> show(
    BuildContext context, {
    required OpenReader reader,
    required ReaderLocator Function() current,
    required VoidCallback reopen,
  }) => run(
    context,
    reader: reader,
    reopen: reopen,
    present: (onChanging) => showInkSheet<bool>(
      context: context,
      child: ProgressSheet(
        manifest: reader.manifest,
        currentLocator: current(),
        onChanging: onChanging,
      ),
    ),
  );

  /// [show] with an injectable sheet; [present] completes with `true` once
  /// the sheet applied a change and calls `onChanging` before writing.
  @visibleForTesting
  Future<void> run(
    BuildContext context, {
    required OpenReader reader,
    required VoidCallback reopen,
    required Future<bool?> Function(VoidCallback onChanging) present,
  }) async {
    final settle = this.settle;
    if (settle != null) {
      await settle();
      if (!context.mounted) return;
    }
    final before = held;
    final changed = await present(() {
      held = reader;
      onHold?.call();
    });
    if (!context.mounted) return;
    if (changed == true) {
      reopen();
      return;
    }
    switch (recovery) {
      case ReaderProgressRecovery.resume:
        held = null;
      case ReaderProgressRecovery.reopen:
        if (!identical(before, held)) reopen();
    }
  }
}
