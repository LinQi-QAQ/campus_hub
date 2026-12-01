import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:campus_hub/core/wallpaper_store.dart';
import 'package:flutter_test/flutter_test.dart';

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGPIn74RAAMwAbgmJ2+qAAAAAElFTkSuQmCC';
const _jpeg =
    '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/'
    '2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/'
    'wAARCAABAAEDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/'
    '8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/'
    '8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/'
    '8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/'
    '9oADAMBAAIRAxEAPwC9RRRXpHln/9k=';
const _webp =
    'UklGRjIAAABXRUJQVlA4ICYAAACQAQCdASoBAAEAAUAmJYgCdLoAA5gA/t7WPigFI4c7+6Ni62icAA==';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory support;
  late DeviceWallpaperStore store;
  Uint8List? nextImage;

  setUp(() async {
    final workspace = await Directory('build').create();
    support = await workspace.absolute.createTemp('wallpaper-test-');
    nextImage = null;
    store = DeviceWallpaperStore(
      supportDirectory: () async => support,
      imagePicker: () async => nextImage,
    );
  });

  tearDown(() async {
    await store.clear();
    store.dispose();
    final appearance = Directory.fromUri(support.uri.resolve('appearance/'));
    if (await appearance.exists()) await appearance.delete();
    await support.delete();
  });

  test('valid PNG JPEG and WebP write in the private directory and replace old files', () async {
    String? previous;
    for (final (extension, fixture) in [
      ('png', _png),
      ('jpg', _jpeg),
      ('webp', _webp),
    ]) {
      nextImage = base64Decode(fixture);
      final path = (await store.pick())!;
      expect(
        path,
        File.fromUri(support.uri.resolve('appearance/wallpaper.$extension'))
            .path,
      );
      expect(await File(path).readAsBytes(), nextImage);
      expect(await store.load(path), isNotNull);
      if (previous != null) expect(await File(previous).exists(), isFalse);
      previous = path;
    }
    await store.clear();
    expect(await File(previous!).exists(), isFalse);
    expect(await store.load(previous), isNull);
  });

  test('bad magic, invalid image payloads, and sizes over fifteen MiB are rejected', () async {
    expect(await store.pick(), isNull);
    nextImage = Uint8List.fromList(utf8.encode('not an image'));
    await expectLater(store.pick(), throwsFormatException);
    nextImage = Uint8List.fromList([255, 216, 255, 0]);
    await expectLater(store.pick(), throwsFormatException);
    nextImage = Uint8List(DeviceWallpaperStore.maxImageBytes + 1);
    await expectLater(
      store.pick(),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('15 MiB'),
        ),
      ),
    );
    expect(
      await Directory.fromUri(support.uri.resolve('appearance/')).exists(),
      isFalse,
    );
  });

  test(
    'missing and externally referenced paths fall back without reading them',
    () async {
      final external = File.fromUri(support.uri.resolve('wallpaper.png'));
      await external.writeAsBytes(base64Decode(_png));
      try {
        expect(await store.load(external.path), isNull);
        expect(
          await store.load(
            File.fromUri(support.uri.resolve('appearance/wallpaper.png')).path,
          ),
          isNull,
        );
      } finally {
        await external.delete();
      }
    },
  );
}
