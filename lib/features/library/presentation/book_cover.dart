import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/image_enhancement.dart';
import '../../../offline/application/offline_coordinator.dart';
import '../application/cover_providers.dart';
import '../data/cover_repository.dart';
import '../domain/catalogue.dart';
import '../domain/catalogue_filters.dart';

class BookCover extends ConsumerWidget {
  const BookCover({
    super.key,
    required this.item,
    this.width,
    this.muted = false,
    this.showStatus = true,
    this.showReadingStatus = true,
    this.readingStatus,
    this.downloaded,
    this.available,
  });
  final CatalogueItem item;
  final double? width;
  final ReadingStatus? readingStatus;
  final bool? downloaded;
  final bool? available;
  final bool showStatus;

  /// False keeps only the offline and unavailable marks (Continue reading
  /// cards already show their progress bar).
  final bool showReadingStatus;

  /// Forces the page-colored veil (completed covers get it by themselves);
  /// keeps the image identity.
  final bool muted;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A finished book is only darkened: no badge, the veil says it is done.
    final veiled =
        muted ||
        (showReadingStatus &&
            (available ?? item.canOpen) &&
            (readingStatus ?? item.readingStatus) == ReadingStatus.completed);
    final supported =
        item.kind == CatalogueKind.book || item.kind == CatalogueKind.series;
    final key = (kind: item.kind.name, id: item.id, modified: item.modified);
    final repository = supported && item.canOpen
        ? ref.watch(coverRepositoryProvider).asData?.value
        : null;
    final bytes = repository == null
        ? null
        : TickerMode.valuesOf(context).enabled
        ? ref.watch(coverProvider(key)).asData?.value ?? repository.peek(key)
        : repository.peek(key);
    final colors = InkoraColors.of(context);
    final placeholder = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.raised, colors.panel],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  item.canOpen ? InkIcons.bookOpen : InkIcons.prohibit,
                  color: Theme.of(context).colorScheme.primary,
                  size: 32,
                ),
                const SizedBox(height: 8),
                LText(
                  item.title.isEmpty
                      ? 'I'
                      : item.title.substring(0, 1).toUpperCase(),
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(fontFamily: 'LibreBaskerville'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return SizedBox(
      width: width,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final image = ClipRRect(
            borderRadius: InkRadius.small,
            child: bytes == null
                ? placeholder
                : Image(
                    key: ValueKey((key, repository!.accountId)),
                    image: coverImage(
                      repository,
                      key,
                      bytes,
                      constraints.maxWidth,
                      MediaQuery.devicePixelRatioOf(context),
                    ),
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.medium,
                    gaplessPlayback: true,
                    excludeFromSemantics: true,
                    frameBuilder: (_, child, _, _) => child is RawImage
                        ? EnhancedRawImage(raw: child)
                        : child,
                    errorBuilder: (_, _, _) => placeholder,
                  ),
          );
          final artwork = ExcludeSemantics(
            child: AspectRatio(
              aspectRatio: InkoraLayout.coverRatio,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: veiled
                    ? BoxDecoration(
                        color: Theme.of(context).scaffoldBackgroundColor
                            .withValues(alpha: .56),
                        borderRadius: InkRadius.small,
                      )
                    : const BoxDecoration(),
                child: image,
              ),
            ),
          );
          if (!supported || !showStatus) return artwork;
          final compact =
              constraints.maxWidth <
              72 * MediaQuery.textScalerOf(context).scale(11) / 11;
          final inset = compact ? 3.0 : InkSpace.xs;
          final unread =
              showReadingStatus &&
              (available ?? item.canOpen) &&
              (readingStatus ?? item.readingStatus) == ReadingStatus.unread;
          return Stack(
            children: [
              artwork,
              if (unread)
                Positioned(
                  top: 0,
                  right: 0,
                  child: _UnreadFlag(compact: compact),
                ),
              PositionedDirectional(
                top: inset,
                start: inset,
                end: inset,
                child: _CoverStatus(
                  identity: item.identity,
                  available: available ?? item.canOpen,
                  downloaded: downloaded,
                  compact: compact,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The unread mark: a solid corner flag in the app colour, flush with the
/// cover's top-right corner. Not text, so it needs no translation; its meaning
/// stays available to assistive technology.
class _UnreadFlag extends StatelessWidget {
  const _UnreadFlag({required this.compact});
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 20.0 : 32.0;
    return Semantics(
      label: context.tr('Unread'),
      excludeSemantics: true,
      child: ClipPath(
        key: const ValueKey('cover-unread'),
        clipper: _CornerClipper(InkRadius.small.topRight.x),
        child: SizedBox.square(
          dimension: size,
          child: const ColoredBox(color: InkoraTheme.action),
        ),
      ),
    );
  }
}

/// The triangle, with its right angle following the cover's rounded corner.
class _CornerClipper extends CustomClipper<Path> {
  const _CornerClipper(this.radius);
  final double radius;

  @override
  Path getClip(Size size) => Path()
    ..moveTo(0, 0)
    ..lineTo(size.width - radius, 0)
    ..arcToPoint(Offset(size.width, radius), radius: Radius.circular(radius))
    ..lineTo(size.width, size.height)
    ..close();

  @override
  bool shouldReclip(_CornerClipper oldClipper) => oldClipper.radius != radius;
}

/// Paint status above the artwork and the completed-volume veil. Most callers
/// already know the download state. Other covers select just their own bit.
///
/// Marks are icon-only translucent discs (one family: empty circle, half
/// circle, check circle, arrow circle). Their meaning stays available to
/// assistive technology through the semantics label.
class _CoverStatus extends ConsumerWidget {
  const _CoverStatus({
    required this.identity,
    required this.available,
    required this.downloaded,
    required this.compact,
  });

  final String identity;
  final bool available;
  final bool? downloaded;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!available) {
      return Align(
        alignment: AlignmentDirectional.topEnd,
        child: _mark(
          context,
          'unavailable',
          InkIcons.prohibit,
          label: 'Item unavailable',
        ),
      );
    }
    final bool offline =
        downloaded ??
        ref.watch<bool>(
          downloadedIdentitiesProvider.select<bool>(
            (value) => value.asData?.value.contains(identity) ?? false,
          ),
        );
    return Row(
      textDirection: TextDirection.ltr,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        if (offline)
          Flexible(
            child: _mark(
              context,
              'offline',
              InkIcons.arrowCircleDown,
              label: 'Ready offline',
            ),
          )
        else
          const Spacer(),
      ],
    );
  }

  Widget _mark(
    BuildContext context,
    String status,
    IconData icon, {
    required String label,
  }) {
    final colors = InkoraColors.of(context);
    final tint = switch (status) {
      'completed' => colors.success,
      'unavailable' => colors.danger,
      _ => colors.onScrim,
    };
    final dimension = compact ? 16.0 : 22.0;
    // Two marks never fit side by side on the narrowest covers: scale down.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Semantics(
        label: context.tr(label),
        excludeSemantics: true,
        child: DecoratedBox(
          key: ValueKey('cover-$status'),
          decoration: BoxDecoration(
            color: colors.scrim,
            shape: BoxShape.circle,
            border: Border.all(color: colors.onScrim.withValues(alpha: .18)),
          ),
          child: SizedBox.square(
            dimension: dimension,
            child: Center(
              child: Icon(icon, size: compact ? 11.0 : 14.0, color: tint),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared dimensions for visible and prefetched codecs; buckets keep cache
/// identity stable across small width changes without oversizing phone artwork.
ImageProvider coverImage(
  CoverRepository repository,
  CoverKey key,
  Uint8List bytes,
  double width,
  double pixelRatio,
) {
  final pixels = ((width * pixelRatio / 64).ceil() * 64).clamp(64, 480);
  return CoverImageProvider(
    CoverImageKey(
      repository.accountId,
      key,
      repository.version(key),
      pixels,
      (pixels / InkoraLayout.coverRatio).ceil().clamp(96, 720),
      generation: repository.generation,
    ),
    bytes,
  );
}

/// Decoded-cover identity without the encoded bytes: ImageCache entries no
/// longer retain encoded artwork outside the repository's memory budget, and
/// identical bytes reloaded from disk hit the existing decoded image.
@immutable
final class CoverImageKey {
  const CoverImageKey(
    this.accountId,
    this.cover,
    this.version,
    this.width,
    this.height, {
    this.generation = 0,
  });
  final String accountId;
  final CoverKey cover;
  final int version, width, height, generation;
  @override
  bool operator ==(Object other) =>
      other is CoverImageKey &&
      other.accountId == accountId &&
      other.cover == cover &&
      other.version == version &&
      other.generation == generation &&
      other.width == width &&
      other.height == height;
  @override
  int get hashCode =>
      Object.hash(accountId, cover, generation, version, width, height);
}

final class CoverImageProvider extends ImageProvider<CoverImageKey> {
  const CoverImageProvider(this.key, this.bytes);
  final CoverImageKey key;
  final Uint8List bytes;

  @override
  Future<CoverImageKey> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(key);

  @override
  ImageStreamCompleter loadImage(
    CoverImageKey key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(codec: _decode(key, decode), scale: 1);

  Future<ui.Codec> _decode(
    CoverImageKey key,
    ImageDecoderCallback decode,
  ) async => decode(
    await ui.ImmutableBuffer.fromUint8List(bytes),
    // Same contract as ResizeImagePolicy.fit without upscaling.
    getTargetSize: (width, height) {
      if (width <= key.width && height <= key.height) {
        return const ui.TargetImageSize();
      }
      final scale = math.min(key.width / width, key.height / height);
      return ui.TargetImageSize(
        width: math.max(1, (width * scale).round()),
        height: math.max(1, (height * scale).round()),
      );
    },
  );

  @override
  bool operator ==(Object other) =>
      other is CoverImageProvider && other.key == key;
  @override
  int get hashCode => key.hashCode;
}
