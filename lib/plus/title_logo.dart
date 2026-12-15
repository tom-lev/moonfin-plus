// Moonfin+: a title's logo in place of its name, where the official code writes the name as text (the Carousel
// panel under a Home row). An episode shows its series' logo. Without a logo, or if it fails to load, the text stays.

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';

import '../data/models/aggregated_item.dart';
import '../data/services/media_server_client_factory.dart';
import '../ui/widgets/image_source.dart';

/// The logo image's address for [item], or null when it has none.
String? plusLogoUrlFor(AggregatedItem item) {
  final outside = (item.rawData['LogoUrl'] ?? item.rawData['LogoPath']) as String?;
  final String? id;
  final String? tag;
  if (item.type == 'Episode' || item.type == 'Season') {
    id = item.rawData['ParentLogoItemId']?.toString() ?? item.rawData['SeriesId']?.toString();
    tag = item.rawData['ParentLogoImageTag'] as String?;
  } else {
    id = item.logoImageTag != null ? item.id : null;
    tag = item.logoImageTag;
  }
  if (id != null && tag != null && GetIt.instance.isRegistered<MediaServerClientFactory>()) {
    final factory = GetIt.instance<MediaServerClientFactory>();
    final api = factory.getClientIfExists(item.serverId)?.imageApi ?? factory.getActiveClient().imageApi;
    return api.getLogoImageUrl(id, maxWidth: 800, tag: tag);
  }
  return outside != null && outside.startsWith('http') ? outside : null;
}

class PlusTitleLogo extends StatelessWidget {
  const PlusTitleLogo({
    super.key,
    required this.item,
    required this.height,
    required this.maxWidth,
    required this.fallback,
  });

  final AggregatedItem item;
  final double height;
  final double maxWidth;

  /// The text title, shown when there is no logo and while it loads.
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    final url = plusLogoUrlFor(item);
    if (url == null) return fallback;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: height),
        child: Image(
          key: ValueKey(url),
          image: offlineAwareImageProvider(url),
          fit: BoxFit.contain,
          alignment: AlignmentDirectional.centerStart,
          gaplessPlayback: false,
          frameBuilder: (context, child, frame, sync) => frame == null && !sync ? fallback : child,
          errorBuilder: (_, _, _) => fallback,
        ),
      ),
    );
  }
}
