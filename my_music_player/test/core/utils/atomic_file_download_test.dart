import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_music_player/core/utils/atomic_file_download.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('voidz_atomic_test');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  File targetFile() =>
      File('${tempDir.path}${Platform.pathSeparator}thumb.jpg');

  test('replaces the target only after a valid download', () async {
    final target = targetFile();
    await target.writeAsBytes([1, 2, 3]);

    final ok = await downloadFileAtomically(
      url: 'https://thumb.example/a.jpg',
      targetPath: target.path,
      download: (url, path) async {
        await File(path).writeAsBytes(List<int>.filled(2000, 7));
      },
      verify: (partial) async => await partial.length() >= 1000,
    );

    expect(ok, isTrue);
    expect(await target.length(), 2000);
    expect(await File('${target.path}.part').exists(), isFalse);
  });

  test('an invalid download keeps the existing target', () async {
    final target = targetFile();
    await target.writeAsBytes([1, 2, 3]);

    final ok = await downloadFileAtomically(
      url: 'https://thumb.example/a.jpg',
      targetPath: target.path,
      download: (url, path) async {
        await File(path).writeAsBytes([9]);
      },
      verify: (partial) async => await partial.length() >= 1000,
    );

    expect(ok, isFalse);
    expect(await target.readAsBytes(), [1, 2, 3]);
    expect(await File('${target.path}.part').exists(), isFalse);
  });

  test('a failing download keeps the existing target', () async {
    final target = targetFile();
    await target.writeAsBytes([1, 2, 3]);

    final ok = await downloadFileAtomically(
      url: 'https://thumb.example/a.jpg',
      targetPath: target.path,
      download: (url, path) async {
        await File(path).writeAsBytes(List<int>.filled(2000, 7));
        throw const SocketException('connection reset');
      },
      verify: (partial) async => true,
    );

    expect(ok, isFalse);
    expect(await target.readAsBytes(), [1, 2, 3]);
    expect(await File('${target.path}.part').exists(), isFalse);
  });
}
