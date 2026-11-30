import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

  /// A page-colored veil for completed volumes; keeps the image identity.
  final bool muted;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
                decoration: muted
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
          return Stack(
            children: [
              artwork,
              PositionedDirectional(
                top: inset,
                start: inset,
                end: inset,
                child: _CoverStatus(
                  identity: item.identity,
                  available: available ?? item.canOpen,
                  status: readingStatus ?? item.readingStatus,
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

/// Paint status above the artwork and the completed-volume veil. Most callers
/// already know the download state. Other covers select just their own bit.
class _CoverStatus extends ConsumerWidget {
  const _CoverStatus({
    required this.identity,
    required this.available,
    required this.status,
    required this.downloaded,
    required this.compact,
  });

  final String identity;
  final bool available;
  final ReadingStatus status;
  final bool? downloaded;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    if (!available) {
      return Align(
        alignment: AlignmentDirectional.topEnd,
        child: _badge(
          context,
          'unavailable',
          InkIcons.prohibit,
          colors.errorContainer,
          colors.onErrorContainer,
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
            child: _badge(
              context,
              'offline',
              InkIcons.downloadSimple,
              colors.inverseSurface,
              colors.onInverseSurface,
              label: 'Ready offline',
            ),
          ),
        if (!offline) const Spacer(),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (status == ReadingStatus.unread)
                _badge(
                  context,
                  'unread',
                  InkIcons.bookOpen,
                  colors.primary,
                  colors.onPrimary,
                  label: 'Unread',
                ),
              if (status == ReadingStatus.inProgress)
                _badge(
                  context,
                  'in-progress',
                  InkIcons.circleHalf,
                  colors.tertiary,
                  colors.onTertiary,
                  label: 'In progress',
                ),
              if (status == ReadingStatus.completed)
                _badge(
                  context,
                  'completed',
                  InkIcons.check,
                  colors.secondaryContainer,
                  colors.onSecondaryContainer,
                  label: 'Completed',
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _badge(
    BuildContext context,
    String status,
    IconData icon,
    Color background,
    Color foreground, {
    required String label,
  }) {
    final text = context.tr(label);
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: DecoratedBox(
        key: ValueKey('cover-$status'),
        decoration: BoxDecoration(
          color: background,
          borderRadius: InkRadius.small,
          border: Border.all(color: foreground.withValues(alpha: .35)),
        ),
        child: compact
            ? SizedBox.square(
                dimension: 16,
                child: Icon(icon, size: 11, color: foreground),
              )
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                child: Text(
                  text,
                  textAlign: TextAlign.end,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 11,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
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
