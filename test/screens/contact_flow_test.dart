import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:meshcore_open/connector/meshcore_connector.dart';
import 'package:meshcore_open/connector/meshcore_protocol.dart';
import 'package:meshcore_open/l10n/app_localizations.dart';
import 'package:meshcore_open/review_mode/review_radio.dart';
import 'package:meshcore_open/screens/chat_screen.dart';
import 'package:meshcore_open/screens/contact_screen.dart';
import 'package:meshcore_open/screens/contacts_screen.dart';
import 'package:meshcore_open/screens/repeater_status_screen.dart';
import 'package:meshcore_open/models/contact.dart';
import 'package:meshcore_open/widgets/room_login_dialog.dart';
import 'package:meshcore_open/widgets/repeater_login_dialog.dart';
import 'package:meshcore_open/services/app_debug_log_service.dart';
import 'package:meshcore_open/services/app_settings_service.dart';
import 'package:meshcore_open/services/ble_debug_log_service.dart';
import 'package:meshcore_open/services/chat_text_scale_service.dart';
import 'package:meshcore_open/services/image_codec_service.dart';
import 'package:meshcore_open/services/map_tile_cache_service.dart';
import 'package:meshcore_open/services/message_retry_service.dart';
import 'package:meshcore_open/services/path_history_service.dart';
import 'package:meshcore_open/services/received_image_store.dart';
import 'package:meshcore_open/services/storage_service.dart';
import 'package:meshcore_open/services/timeout_prediction_service.dart';
import 'package:meshcore_open/services/translation_service.dart';
import 'package:meshcore_open/services/ui_view_state_service.dart';
import 'package:meshcore_open/storage/prefs_manager.dart';
import 'package:meshcore_open/theme/mesh_theme.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));

/// The ways between the contact list, a login, a chat and the contact page.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final tempDir = Directory.systemTemp.createTempSync('contact_flow_test');
  tearDownAll(() => tempDir.deleteSync(recursive: true));
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    PrefsManager.reset();
    await PrefsManager.initialize();
  });

  Finder row(Contact contact) => find.ancestor(
    of: find.textContaining(contact.name, findRichText: true),
    matching: find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_ContactTile',
    ),
  );
  Finder button(String label) => find.byWidgetPredicate(
    (w) =>
        w.runtimeType.toString() == '_ActionButton' &&
        (w as dynamic).label == label,
  );
  Finder manageIcon(Contact contact) => find.descendant(
    of: row(contact),
    matching: find.byIcon(Icons.admin_panel_settings_outlined),
  );
  ContactScreen page(WidgetTester tester) =>
      tester.widget<ContactScreen>(find.byType(ContactScreen));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await _settle(tester);
  }

  /// Answers the open login dialog [T] as the radio would.
  Future<void> logIn<T extends Widget>(
    WidgetTester tester, {
    required bool admin,
  }) async {
    final dialog = tester.widget(find.byType(T)) as dynamic;
    Navigator.pop(tester.element(find.byType(T)));
    dialog.onLogin('pw', admin);
    await _settle(tester);
  }

  Future<Contact> open(
    WidgetTester tester,
    int type,
    Widget Function(Contact contact) screen,
  ) async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final (connector, providers) = _shared ??= await _connect(tester);
    final contact = connector.contacts.firstWhere((c) => c.type == type);
    await _pumpScreen(tester, providers, screen(contact));
    return contact;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 5));
  }

  testWidgets('a room logs in, then opens its chat', (tester) async {
    final room = await open(tester, advTypeRoom, (_) => const ContactsScreen());
    await tap(tester, row(room));
    expect(find.byType(ChatScreen), findsNothing);
    await logIn<RoomLoginDialog>(tester, admin: false);
    expect(find.byType(ChatScreen), findsOneWidget);
    await close(tester);
  });

  testWidgets('a repeater opens its page without a login', (tester) async {
    final repeater = await open(
      tester,
      advTypeRepeater,
      (_) => const ContactsScreen(),
    );
    await tap(tester, row(repeater));
    expect(find.byType(RepeaterLoginDialog), findsNothing);
    expect(page(tester).login, isNull);
    await close(tester);
  });

  testWidgets('the shield button logs in and opens the page', (tester) async {
    final room = await open(tester, advTypeRoom, (_) => const ContactsScreen());
    await tap(tester, manageIcon(room));
    await logIn<RoomLoginDialog>(tester, admin: true);
    expect(page(tester).login, (password: 'pw', isAdmin: true));
    // The password reaches the tools.
    await tap(tester, button(_l10n.repeater_status));
    final status = tester.widget<RepeaterStatusScreen>(
      find.byType(RepeaterStatusScreen),
    );
    expect(status.password, 'pw');
    await close(tester);

    final repeater = await open(
      tester,
      advTypeRepeater,
      (_) => const ContactsScreen(),
    );
    await tap(tester, manageIcon(repeater));
    await logIn<RepeaterLoginDialog>(tester, admin: false);
    expect(page(tester).login, (password: 'pw', isAdmin: false));
    await close(tester);
  });

  testWidgets('Join on the page logs in, then opens the chat', (tester) async {
    await open(tester, advTypeRoom, (room) => ContactScreen(contact: room));
    await tap(tester, button(_l10n.contactPage_join));
    await logIn<RoomLoginDialog>(tester, admin: false);
    expect(find.byType(ChatScreen), findsOneWidget);
    // Back on the page, the login is kept.
    await tap(tester, find.byType(BackButton));
    expect(button(_l10n.repeater_status), findsOneWidget);
    await close(tester);
  });

  testWidgets('Room Management in a chat opens the page logged in', (
    tester,
  ) async {
    await open(tester, advTypeRoom, (room) => ChatScreen(contact: room));
    await tap(tester, find.byIcon(Icons.more_vert));
    await tap(tester, find.text(_l10n.room_management));
    await logIn<RoomLoginDialog>(tester, admin: true);
    expect(page(tester).login, (password: 'pw', isAdmin: true));
    expect(page(tester).fromChat, isTrue);
    await close(tester);
  });

  testWidgets('removing a contact on its page closes its chat too', (
    tester,
  ) async {
    final ana = await open(tester, advTypeChat, (_) => const ContactsScreen());
    final connector = _shared!.$1;
    await tester.longPress(row(ana));
    await _settle(tester);
    await tap(tester, button(_l10n.contactPage_chat));
    await tap(
      tester,
      find.descendant(of: find.byType(AppBar), matching: find.text(ana.name)),
    );
    expect(page(tester).fromChat, isTrue);
    await tap(tester, find.text(_l10n.contacts_removeFromContacts));
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(TextButton, _l10n.contacts_remove));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await _settle(tester);
    await _settle(tester);
    expect(find.byType(ContactScreen), findsNothing);
    expect(find.byType(ChatScreen), findsNothing);
    expect(find.byType(ContactsScreen), findsOneWidget);
    expect(
      connector.contacts.map((c) => c.publicKeyHex),
      isNot(contains(ana.publicKeyHex)),
    );
    await close(tester);
  });
}

(MeshCoreConnector, List<SingleChildWidget>)? _shared;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pumpScreen(
  WidgetTester tester,
  List<SingleChildWidget> providers,
  Widget screen,
) async {
  await tester.pumpWidget(
    MultiProvider(
      providers: providers,
      child: MaterialApp(
        theme: MeshTheme.light(),
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: screen,
      ),
    ),
  );
  await _settle(tester);
}

Future<(MeshCoreConnector, List<SingleChildWidget>)> _connect(
  WidgetTester tester,
) async {
  final storage = StorageService();
  final connector = MeshCoreConnector();
  final retry = MessageRetryService();
  final settings = AppSettingsService();
  final translation = TranslationService(settings);
  await tester.runAsync(() async {
    await settings.loadSettings();
    connector.initialize(
      retryService: retry,
      pathHistoryService: PathHistoryService(storage),
      appSettingsService: settings,
      translationService: translation,
    );
    connector.reviewRadioFactoryForTest = () =>
        ReviewRadio(scheduledMessageInterval: const Duration(hours: 1));
    await connector.connectReview();
    final end = DateTime.now().add(const Duration(seconds: 8));
    while ((connector.channels.isEmpty ||
            !connector.contacts.any((c) => c.type == advTypeChat)) &&
        DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  });
  expect(connector.channels, isNotEmpty);

  return (
    connector,
    <SingleChildWidget>[
      ChangeNotifierProvider.value(value: connector),
      ChangeNotifierProvider.value(value: retry),
      ChangeNotifierProvider.value(value: PathHistoryService(storage)),
      ChangeNotifierProvider.value(value: settings),
      ChangeNotifierProvider.value(value: BleDebugLogService()),
      ChangeNotifierProvider.value(value: AppDebugLogService()),
      ChangeNotifierProvider.value(value: ChatTextScaleService()),
      ChangeNotifierProvider.value(value: translation),
      ChangeNotifierProvider.value(value: UiViewStateService()),
      Provider.value(value: storage),
      ChangeNotifierProvider.value(
        value: MapTileCacheService(appSettingsService: settings),
      ),
      ChangeNotifierProvider.value(value: TimeoutPredictionService(storage)),
      ChangeNotifierProvider.value(value: ImageCodecService(settings)),
      ChangeNotifierProvider.value(value: ReceivedImageStore()),
    ],
  );
}
