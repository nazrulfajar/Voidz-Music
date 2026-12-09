import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/shared/widgets/app_artwork.dart';

import '../../helpers/pump_app.dart';

const _youtubeUrl =
    'https://yt3.googleusercontent.com/cover=w120-h120-l90-rj?source=test';

Future<void> _pumpArtwork(
  WidgetTester tester, {
  String? imageUrl = _youtubeUrl,
  String? localPath,
  double size = 312,
  double pixelRatio = 3,
}) async {
  await pumpApp(
    tester,
    Scaffold(
      body: Center(
        child: MediaQuery(
          data: MediaQueryData(devicePixelRatio: pixelRatio),
          child: AppArtwork(
            imageUrl: imageUrl,
            localPath: localPath,
            size: size,
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('decodes YouTube artwork at the physical display size',
      (tester) async {
    await _pumpArtwork(tester);

    final image = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage),
    );
    expect(image.imageUrl, _youtubeUrl,
        reason: 'the cache key stays the original URL for offline reuse');
    expect(image.memCacheWidth, 936);
    expect(image.maxWidthDiskCache, 936);
  });

  testWidgets('caps large requests and decodes to the capped size',
      (tester) async {
    await _pumpArtwork(tester, size: 400, pixelRatio: 4);

    final image = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage),
    );
    expect(image.memCacheWidth, 1024);
    expect(image.maxWidthDiskCache, 1024);
  });

  testWidgets('renders one network image per artwork and falls back on error',
      (tester) async {
    await _pumpArtwork(tester);

    final finder = find.byType(CachedNetworkImage);
    expect(finder, findsOneWidget);
    final image = tester.widget<CachedNetworkImage>(finder);
    final context = tester.element(finder);
    expect(image.imageUrl, _youtubeUrl);
    expect(
      image.errorWidget!(context, image.imageUrl, Exception()),
      isA<DecoratedBox>(),
    );
    expect(
      image.placeholder!(context, image.imageUrl),
      isA<DecoratedBox>(),
    );
  });

  testWidgets('keeps an image that is already large enough', (tester) async {
    const url = 'https://yt3.googleusercontent.com/cover=w1000-h1000-l90-rj';
    await _pumpArtwork(tester, imageUrl: url);

    final image = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage),
    );
    expect(image.imageUrl, url);
  });

  testWidgets('leaves unsupported URLs and non-square sizes unchanged',
      (tester) async {
    const urls = [
      'https://example.com/cover=w120-h120-l90-rj',
      'https://yt3.googleusercontent.com.evil.example/cover=w120-h120-l90-rj',
      'http://yt3.googleusercontent.com/cover=w120-h120-l90-rj',
      'https://yt3.googleusercontent.com/cover=w120-h90-l90-rj',
      'https://yt3.googleusercontent.com/cover?size=w120-h120-l90-rj',
    ];
    for (final url in urls) {
      await _pumpArtwork(tester, imageUrl: url);
      final image = tester.widget<CachedNetworkImage>(
        find.byType(CachedNetworkImage),
      );
      expect(image.imageUrl, url);
    }
  });

  testWidgets('keeps a cached local artwork ahead of the network URL',
      (tester) async {
    const path = 'ios/Runner/Assets.xcassets/'
        'AppIcon.appiconset/Icon-App-60x60@2x.png';
    await pumpApp(tester, const Scaffold());
    await tester.runAsync(() async {
      await precacheImage(
        ResizeImage(FileImage(File(path)), width: 936),
        tester.element(find.byType(Scaffold)),
      );
    });
    await _pumpArtwork(tester, localPath: path);

    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(CachedNetworkImage), findsNothing);
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
  });

  testWidgets('keeps the original cache URL across different display sizes',
      (tester) async {
    await _pumpArtwork(tester, size: 48);
    var image = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage),
    );
    expect(image.imageUrl, _youtubeUrl);
    expect(image.memCacheWidth, 144);

    await _pumpArtwork(tester, size: 44);
    image = tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
    expect(image.imageUrl, _youtubeUrl);
    expect(image.memCacheWidth, 132);
  });

  testWidgets('does not resize a URL with conflicting size options',
      (tester) async {
    const url = 'https://yt3.googleusercontent.com/'
        'cover=w120-h120-w2048-h2048-l90-rj';
    await _pumpArtwork(tester, imageUrl: url);
    final image = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage),
    );
    expect(image.imageUrl, url);
  });

  testWidgets('preserves the original decode width for other hosts',
      (tester) async {
    const url = 'https://example.com/landscape.jpg';
    await _pumpArtwork(tester, imageUrl: url, pixelRatio: 2);
    final image = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage),
    );
    expect(image.memCacheWidth, 624);
  });
}
