import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:meshcore_open/connector/meshcore_connector.dart';
import 'package:meshcore_open/connector/meshcore_protocol.dart';
import 'package:meshcore_open/models/contact.dart';
import 'package:meshcore_open/review_mode/review_frames.dart';
import 'package:meshcore_open/review_mode/review_radio.dart';
import 'package:meshcore_open/services/app_settings_service.dart';
import 'package:meshcore_open/services/message_retry_service.dart';
import 'package:meshcore_open/services/path_history_service.dart';
import 'package:meshcore_open/services/storage_service.dart';
import 'package:meshcore_open/storage/prefs_manager.dart';

class _Radio extends ReviewRadio {
  _Radio() : super(scheduledMessageInterval: const Duration(hours: 1));

  /// Answers contact requests as if the contact had been dropped.
  bool contactMissing = false;
  int contactWrites = 0;

  @override
  void handle(Uint8List frame) {
    if (contactMissing && frame[0] == cmdGetContactByKey) {
      connector.handleFrameForTest(ReviewFrames.err(ReviewFrames.errNotFound));
      return;
    }
    if (frame[0] == cmdAddUpdateContact) contactWrites++;
    super.handle(frame);
  }
}

late MeshCoreConnector connector;

/// Asks the radio for [contact]; null when it has none.
Future<Contact?> _onRadio(Contact contact) async {
  Contact? found;
  final subscription = connector.receivedFrames.listen((frame) {
    if (frame.isEmpty || frame[0] != respCodeContact) return;
    final parsed = Contact.fromFrame(frame);
    if (parsed?.publicKeyHex == contact.publicKeyHex) found = parsed;
  });
  await connector.getContactByKey(contact.publicKey);
  await Future<void>.delayed(const Duration(milliseconds: 300));
  await subscription.cancel();
  return found;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final radio = _Radio();
  late List<Contact> unmarked;

  // One connection for the whole file: the connector listens to a stream that
  // allows a single listener.
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await PrefsManager.initialize();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (_) async => null,
        );
    final settings = AppSettingsService();
    await settings.loadSettings();
    connector = MeshCoreConnector();
    connector.initialize(
      retryService: MessageRetryService(),
      pathHistoryService: PathHistoryService(StorageService()),
      appSettingsService: settings,
    );
    connector.reviewRadioFactoryForTest = () => radio;
    await connector.connectReview();
    for (var i = 0; i < 100 && !connector.hasLoadedContacts; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await Future<void>.delayed(const Duration(seconds: 1));
  });
  tearDownAll(() => connector.disconnect(manual: true));

  setUp(() {
    unmarked = [
      for (final contact in connector.contacts)
        if (!contact.isFavorite && !contact.teleLocEnabled) contact,
    ];
  });

  test('overlapping flag writes keep each other', () async {
    final contact = unmarked.first;
    await Future.wait([
      connector.setContactFlags(contact, teleLoc: true),
      connector.setContactFlags(contact, isFavorite: true),
    ]);
    final saved = await _onRadio(contact);
    expect(saved?.teleLocEnabled, isTrue);
    expect(saved?.isFavorite, isTrue);
  });

  test('a path write behind a flag write keeps the flag', () async {
    final contact = unmarked.first;
    await Future.wait([
      connector.setContactFlags(contact, teleLoc: true),
      connector.setContactPath(contact, Uint8List.fromList([1, 2]), 2),
    ]);
    final saved = await _onRadio(contact);
    expect(saved?.teleLocEnabled, isTrue);
    expect(saved?.pathLength, 2);
  });

  test('a contact removed meanwhile is not added back', () async {
    final contact = unmarked.first;
    await Future.wait([
      connector.setContactFlags(contact, isFavorite: true),
      connector.removeContact(contact),
    ]);
    expect(await _onRadio(contact), isNull);
  });

  test(
    'a contact the radio dropped is neither written nor waited for',
    () async {
      final contact = unmarked.first;
      radio
        ..contactMissing = true
        ..contactWrites = 0;
      final watch = Stopwatch()..start();
      await connector.setContactFlags(contact, isFavorite: true);
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
      expect(radio.contactWrites, 0);
      radio.contactMissing = false;
    },
  );
}
