import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/shared/widgets/playlist_mosaic_cover.dart';

import '../../helpers/pump_app.dart';

const _url = 'https://yt3.googleusercontent.com/cover=w120-h120-l90-rj';

void main() {
  testWidgets('caps a single cover decode at the cover box', (tester) async {
    await pumpApp(
      tester,
      const Scaffold(
        body: Center(
          child: PlaylistMosaicCover(imageUrls: [_url], size: 120),
        ),
      ),
    );

    final image = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage),
    );
    expect(image.memCacheWidth, 120);
    expect(image.maxWidthDiskCache, 120);
  });

  testWidgets('caps each mosaic cell decode at the cell size', (tester) async {
    await pumpApp(
      tester,
      const Scaffold(
        body: Center(
          child: PlaylistMosaicCover(
            imageUrls: [_url, _url, _url, _url],
            size: 120,
          ),
        ),
      ),
    );

    final images = tester.widgetList<CachedNetworkImage>(
      find.byType(CachedNetworkImage),
    );
    expect(images, hasLength(4));
    for (final image in images) {
      expect(image.memCacheWidth, 60);
      expect(image.maxWidthDiskCache, 60);
    }
  });
}
