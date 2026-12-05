import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koni_jxl_flutter/koni_jxl_flutter.dart';
import 'package:meshcore_open/models/chat_background.dart';
import 'package:meshcore_open/models/custom_theme.dart';
import 'package:meshcore_open/services/app_settings_service.dart';
import 'package:meshcore_open/services/chat_background_image_store.dart';
import 'package:meshcore_open/services/chat_background_service.dart';
import 'package:meshcore_open/storage/prefs_manager.dart';
import 'package:meshcore_open/theme/theme_icons.dart';
import 'package:meshcore_open/widgets/chat_background.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _green = Color(0xFF166534);
const _navy = Color(0xFF1E3A8A);

CustomTheme _theme({ChatBackground? background, bool everywhere = false}) =>
    CustomTheme(
      id: 'custom:bg',
      name: 'Bg',
      background: const Color(0xFF000000),
      accent: const Color(0xFFFACC15),
      chatBackground: background,
      chatBackgroundEverywhere: everywhere,
    );

Future<ui.Image> _image(int width, int height) {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const Color(0xFF3366CC),
  );
  return recorder.endRecording().toImage(width, height);
}

Future<Uint8List> _pngBytes(int width, int height) async {
  final image = await _image(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

/// Pictures as older versions saved them.
Future<Uint8List> _jxlPhoto() async =>
    encodeJxlLossyFromUiImage(await _image(64, 48));
Future<Uint8List> _jxlIcon() async =>
    encodeJxlFromUiImage(await _image(32, 32));

/// Bytes that look like JPEG XL but do not decode.
final _brokenJxl = Uint8List.fromList([0xFF, 0x0A, 1, 2, 3, 4]);

bool _isWebP(Uint8List bytes) =>
    String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
    String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP';

Future<Size> _sizeOf(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final image = (await codec.getNextFrame()).image;
  final size = Size(image.width.toDouble(), image.height.toDouble());
  image.dispose();
  return size;
}

void main() {
  late AppSettingsService settings;
  late InMemoryChatBackgroundImageStore images;
  late ChatBackgroundService service;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await PrefsManager.initialize();
    // A date with no holiday nearby, so no automatic holiday theme (and its
    // chat background) gets in the way.
    settings = AppSettingsService(clock: () => DateTime(2026, 7, 1));
    images = InMemoryChatBackgroundImageStore();
    service = ChatBackgroundService(settings, imageStore: images);
  });

  group('ChatBackground', () {
    test('storage JSON round-trips and fade is clamped', () {
      const color = ChatBackground.color(_green, fade: 0.5);
      expect(ChatBackground.fromJson(color.toJson()), color);
      const image = ChatBackground.image('abc', fade: 0.3);
      expect(ChatBackground.fromJson(image.toJson()), image);
      expect(
        ChatBackground.fromJson({'color': '#000000', 'fade': 5})!.fade,
        ChatBackground.maxFade,
      );
      expect(ChatBackground.fromJson({'fade': 0.5}), isNull);
    });

    test('share JSON carries colors and attached pictures only', () {
      expect(const ChatBackground.image('abc').toShareJson(), isNull);
      final withBytes = const ChatBackground.image(
        'abc',
      ).withInlineImage(Uint8List.fromList([1, 2, 3]));
      final shared = ChatBackground.fromJson(withBytes.toShareJson())!;
      expect(shared.inlineImage, [1, 2, 3]);
      expect(shared.imageId, isNull);
    });
  });

  group('themes', () {
    test('chat background persists with the theme', () {
      final theme = _theme(
        background: const ChatBackground.image('pic'),
        everywhere: true,
      );
      expect(CustomTheme.fromJson(theme.toJson()), theme);
    });

    test('share codes keep colors but never a local image ID', () {
      final colored = _theme(
        background: const ChatBackground.color(_navy),
        everywhere: true,
      );
      final shared = CustomTheme.fromShareCode(
        colored.toShareCode(),
        newId: 'x',
      )!;
      expect(shared.chatBackground, colored.chatBackground);
      expect(shared.chatBackgroundEverywhere, isTrue);

      final pictured = _theme(background: const ChatBackground.image('pic'));
      final noBytes = CustomTheme.fromShareCode(
        pictured.toShareCode(),
        newId: 'x',
      )!;
      expect(noBytes.chatBackground, isNull);

      // A hand-written code pointing at a local ID is ignored too.
      final forged = CustomTheme.fromShareCode(
        '{"name":"F","background":"#000","accent":"#fff",'
        '"chatBackground":{"image":"pic"}}',
        newId: 'x',
      )!;
      expect(forged.chatBackground, isNull);
    });
  });

  group('resolve', () {
    const key = 'channel:abc';

    test('chat background beats the theme by default', () async {
      expect(service.resolve(key), isNull);

      await settings.saveCustomTheme(
        _theme(background: const ChatBackground.color(_navy)),
        apply: true,
      );
      expect(service.resolve(key)?.color, _navy);
      expect(service.overridingTheme, isNull);

      await service.setChatBackground(key, const ChatBackground.color(_green));
      expect(service.resolve(key)?.color, _green);
      expect(service.resolve('channel:other')?.color, _navy);
    });

    test('"use in every chat" lets the theme win', () async {
      await service.setChatBackground(key, const ChatBackground.color(_green));
      await settings.saveCustomTheme(
        _theme(background: const ChatBackground.color(_navy), everywhere: true),
        apply: true,
      );
      expect(service.resolve(key)?.color, _navy);
      expect(service.overridingTheme?.name, 'Bg');
      // The chat keeps its own choice for when the theme changes.
      expect(service.chatBackground(key)?.color, _green);

      await settings.setActiveTheme(null);
      expect(service.resolve(key)?.color, _green);
    });

    test('per-chat backgrounds survive a restart', () async {
      await service.setChatBackground(
        key,
        const ChatBackground.color(_green, fade: 0.7),
      );
      final reloaded = ChatBackgroundService(settings, imageStore: images);
      expect(reloaded.chatBackground(key), service.chatBackground(key));
      await service.setChatBackground(key, null);
      expect(
        ChatBackgroundService(settings, imageStore: images).chatBackground(key),
        isNull,
      );
    });
  });

  group('pictures', () {
    testWidgets('are shrunk and stored as WebP', (tester) async {
      final id = await tester.runAsync(() async {
        return service.addImage(await _pngBytes(1600, 800));
      });
      expect(id, isNotNull);
      final stored = images.images[id]!;
      expect(_isWebP(stored), isTrue);
      final size = await tester.runAsync(() => _sizeOf(stored));
      expect(size, const Size(1080, 540));

      expect(
        await tester.runAsync(
          () => service.addImage(Uint8List.fromList([1, 2, 3])),
        ),
        isNull,
      );
    });

    testWidgets('travel with themes and come back as stored pictures', (
      tester,
    ) async {
      final id = (await tester.runAsync(
        () async => service.addImage(await _pngBytes(40, 30)),
      ))!;
      final theme = _theme(background: ChatBackground.image(id, fade: 0.5));

      final embedded = (await tester.runAsync(
        () => service.embedThemeImages(theme),
      ))!;
      final code = embedded.toShareCode();
      final received = CustomTheme.fromShareCode(code, newId: 'new')!;
      expect(received.chatBackground!.inlineImage, isNotNull);

      final stored = (await tester.runAsync(
        () => service.storeThemeImages(received),
      ))!;
      final storedId = stored.chatBackground!.imageId!;
      expect(images.images[storedId], isNotNull);
      expect(stored.chatBackground!.inlineImage, isNull);
      expect(stored.chatBackground!.fade, 0.5);
    });

    testWidgets('unused pictures are cleaned up', (tester) async {
      await tester.runAsync(() async {
        final kept = (await service.addImage(await _pngBytes(20, 20)))!;
        final themed = (await service.addImage(await _pngBytes(21, 20)))!;
        final orphan = (await service.addImage(await _pngBytes(22, 20)))!;
        await service.setChatBackground(
          'contact:a',
          ChatBackground.image(kept),
        );
        await settings.saveCustomTheme(
          _theme(background: ChatBackground.image(themed)),
        );
        await service.collectGarbage();
        expect(images.images.keys, unorderedEquals([kept, themed]));
        expect(images.images.containsKey(orphan), isFalse);
      });
    });
  });

  group('JPEG XL pictures from older versions', () {
    testWidgets('stored backgrounds become WebP under the same ID', (
      tester,
    ) async {
      await tester.runAsync(() async {
        images.images['old'] = await _jxlPhoto();
      });
      await service.setChatBackground(
        'contact:a',
        const ChatBackground.image('old'),
      );
      await tester.runAsync(service.convertJpegXlPictures);
      final stored = images.images['old']!;
      expect(_isWebP(stored), isTrue);
      expect(await tester.runAsync(() => _sizeOf(stored)), const Size(64, 48));

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: service,
          child: const MaterialApp(
            home: ChatBackdrop(chatKey: 'contact:a', child: Text('hi')),
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      final image = tester.widget<Image>(find.byType(Image));
      expect(image.image, isA<MemoryImage>());
      expect((image.image as MemoryImage).bytes, stored);
    });

    testWidgets('theme icon pictures in saved themes become WebP', (
      tester,
    ) async {
      final jxl = (await tester.runAsync(_jxlIcon))!;
      await settings.saveCustomTheme(
        _theme().copyWith(
          icons: {
            'send': ThemeIconOverride.image(jxl),
            'map': const ThemeIconOverride.icon('park'),
          },
        ),
      );
      await tester.runAsync(service.convertJpegXlPictures);
      final icons = settings.settings.customThemes.single.icons;
      expect(_isWebP(icons['send']!.imageBytes!), isTrue);
      expect(icons['map']!.icon, 'park');
      expect(
        await tester.runAsync(() => _sizeOf(icons['send']!.imageBytes!)),
        const Size(32, 32),
      );
    });

    testWidgets('imported themes have their pictures converted', (
      tester,
    ) async {
      final (photo, icon) = (await tester.runAsync(
        () async => (await _jxlPhoto(), await _jxlIcon()),
      ))!;
      final code = _theme()
          .copyWith(
            icons: {'send': ThemeIconOverride.image(icon)},
            chatBackground: const ChatBackground.image(
              'x',
            ).withInlineImage(photo),
          )
          .toShareCode();
      final received = CustomTheme.fromShareCode(code, newId: 'new')!;
      final stored = (await tester.runAsync(
        () => service.storeThemeImages(received),
      ))!;
      expect(_isWebP(stored.icons['send']!.imageBytes!), isTrue);
      expect(_isWebP(images.images[stored.chatBackground!.imageId]!), isTrue);
    });

    testWidgets('a picture that fails to convert is kept', (tester) async {
      images.images['bad'] = _brokenJxl;
      final theme = _theme().copyWith(
        icons: {'send': ThemeIconOverride.image(_brokenJxl)},
      );
      await settings.saveCustomTheme(theme);
      await tester.runAsync(service.convertJpegXlPictures);
      expect(images.images['bad'], _brokenJxl);
      expect(settings.settings.customThemes.single, theme);
      final imported = (await tester.runAsync(
        () => service.storeThemeImages(theme),
      ))!;
      expect(imported.icons, theme.icons);
    });
  });

  group('file store', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('chat_bg_store_test');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => dir.path,
          );
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          );
      dir.deleteSync(recursive: true);
    });

    test('reads JPEG XL files of older versions until replaced', () async {
      final legacy = File('${dir.path}/chat_backgrounds/old.jxl')
        ..createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3]);
      final store = createChatBackgroundImageStore();
      expect(await store.listIds(), {'old'});
      expect(await store.read('old'), [1, 2, 3]);

      await store.write('old', Uint8List.fromList([4, 5]));
      expect(legacy.existsSync(), isFalse);
      expect(await store.read('old'), [4, 5]);
      expect(await store.listIds(), {'old'});

      await store.delete('old');
      expect(await store.listIds(), isEmpty);
    });
  });

  testWidgets('ChatBackdrop paints the resolved background', (tester) async {
    await service.setChatBackground(
      'contact:a',
      const ChatBackground.color(_green),
    );
    Widget host(String key) => ChangeNotifierProvider.value(
      value: service,
      child: MaterialApp(
        home: ChatBackdrop(chatKey: key, child: const Text('hi')),
      ),
    );
    await tester.pumpWidget(host('contact:a'));
    expect(find.byType(ChatBackgroundLayer), findsOneWidget);
    expect(find.text('hi'), findsOneWidget);

    await tester.pumpWidget(host('contact:b'));
    expect(find.byType(ChatBackgroundLayer), findsNothing);

    // Works (and draws nothing) without the service, e.g. in older tests.
    await tester.pumpWidget(
      const MaterialApp(
        home: ChatBackdrop(chatKey: 'x', child: Text('hi')),
      ),
    );
    expect(find.text('hi'), findsOneWidget);
  });
}
