import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:meshcore_open/connector/meshcore_connector.dart';
import 'package:meshcore_open/models/contact.dart';
import 'package:meshcore_open/review_mode/review_radio.dart';
import 'package:meshcore_open/services/app_settings_service.dart';
import 'package:meshcore_open/services/message_retry_service.dart';
import 'package:meshcore_open/services/path_history_service.dart';
import 'package:meshcore_open/services/storage_service.dart';
import 'package:meshcore_open/storage/prefs_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('overlapping flag writes keep each other', () async {
    SharedPreferences.setMockInitialValues({});
    await PrefsManager.initialize();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (_) async => null,
        );
    final settings = AppSettingsService();
    await settings.loadSettings();
    final connector = MeshCoreConnector();
    addTearDown(connector.dispose);
    final retryService = MessageRetryService();
    addTearDown(retryService.dispose);
    connector.initialize(
      retryService: retryService,
      pathHistoryService: PathHistoryService(StorageService()),
      appSettingsService: settings,
    );
    connector.reviewRadioFactoryForTest = () =>
        ReviewRadio(scheduledMessageInterval: const Duration(hours: 1));
    await connector.connectReview();
    for (var i = 0; i < 50 && connector.contacts.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }

    final contact = connector.contacts.firstWhere(
      (c) => !c.isFavorite && !c.teleLocEnabled,
    );
    await Future.wait([
      connector.setContactFlags(contact, teleLoc: true),
      connector.setContactFlags(contact, isFavorite: true),
    ]);
    final Contact saved = connector.contacts.firstWhere(
      (c) => c.publicKeyHex == contact.publicKeyHex,
    );
    expect(saved.teleLocEnabled, isTrue);
    expect(saved.isFavorite, isTrue);
    await connector.disconnect(manual: true);
  });
}
