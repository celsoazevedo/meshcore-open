import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:meshcore_open/connector/meshcore_connector.dart';
import 'package:meshcore_open/connector/meshcore_protocol.dart';
import 'package:meshcore_open/l10n/app_localizations.dart';
import 'package:meshcore_open/models/app_settings.dart';
import 'package:meshcore_open/models/channel.dart';
import 'package:meshcore_open/models/channel_message.dart';
import 'package:meshcore_open/models/contact.dart';
import 'package:meshcore_open/models/message.dart';
import 'package:meshcore_open/screens/channels_screen.dart';
import 'package:meshcore_open/screens/contacts_screen.dart';
import 'package:meshcore_open/services/app_settings_service.dart';
import 'package:meshcore_open/services/ui_view_state_service.dart';
import 'package:meshcore_open/storage/prefs_manager.dart';
import 'package:meshcore_open/theme/mesh_theme.dart';
import 'package:meshcore_open/widgets/chat_list/chat_list_entry.dart';

Uint8List _key(int seed) =>
    Uint8List.fromList(List<int>.generate(32, (i) => seed + i));

final _now = DateTime.now();
DateTime _ago(int minutes) => _now.subtract(Duration(minutes: minutes));

Contact _contact(int seed, String name, int type, {int flags = 0}) => Contact(
  publicKey: _key(seed),
  name: name,
  type: type,
  flags: flags,
  pathLength: 2,
  path: Uint8List.fromList([0x22, 0x33]),
  latitude: 38.7,
  longitude: -9.1,
  lastSeen: _ago(seed),
);

final _ana = _contact(
  1,
  'Ana Ribeiro with a very long node name',
  advTypeChat,
  flags: contactFlagFavorite,
);
final _quiet = _contact(2, 'Quiet Person', advTypeChat);
final _room = _contact(3, 'Lisbon Room', advTypeRoom);
final _repeater = _contact(4, 'Monsanto RPT', advTypeRepeater);
final _sensor = _contact(5, 'Weather Roof', advTypeSensor);

Channel _channel(int index, String name, {int unread = 0}) => Channel(
  index: index,
  name: name,
  psk: Uint8List.fromList(List<int>.filled(16, index + 1)),
  unreadCount: unread,
);

class _Connector extends MeshCoreConnector {
  List<int>? order;

  final _channels = [
    _channel(0, 'Regional Emergency Coordination Net', unread: 12),
    _channel(1, '#hiking'),
    _channel(2, 'Family'),
  ];

  @override
  bool get isConnected => true;
  @override
  bool get hasLoadedContacts => true;
  @override
  String? get selfName => 'Backpack Node';
  @override
  double? get selfLatitude => 38.5;
  @override
  double? get selfLongitude => -9.0;
  @override
  List<Contact> get contacts => [_ana, _quiet, _room, _repeater, _sensor];
  @override
  List<Contact> get allContacts => contacts;
  @override
  List<Channel> get channels => _channels;
  @override
  Future<void> getChannels({int? maxChannels, bool force = false}) async {}
  @override
  Future<void> setChannelOrder(List<int> order) async => this.order = order;
  @override
  int getUnreadCountForContact(Contact contact) => contact == _ana ? 2 : 0;
  @override
  int getUnreadCountForChannel(Channel channel) => channel.unreadCount;
  @override
  int getTotalContactsUnreadCount() => 2;
  @override
  int getTotalChannelsUnreadCount() => 12;

  @override
  List<Message> getMessages(Contact contact) => [
    if (contact == _ana)
      Message(
        senderKey: contact.publicKey,
        text: 'Bring the spare antenna?',
        timestamp: _ago(4),
        receivedAt: _ago(4),
        isOutgoing: false,
        status: MessageStatus.delivered,
      ),
    if (contact == _room)
      Message(
        senderKey: contact.publicKey,
        text: 'Meeting moved to Saturday',
        timestamp: _ago(48),
        receivedAt: _ago(48),
        isOutgoing: false,
        status: MessageStatus.delivered,
        fourByteRoomContactKey: _quiet.publicKey.sublist(0, 4),
      ),
  ];

  @override
  List<ChannelMessage> getChannelMessages(Channel channel) => [
    if (channel.index != 2)
      ChannelMessage(
        senderName: 'Dan K',
        text: 'Morning all, anyone on 868?',
        timestamp: _ago(channel.index == 0 ? 2 : 20),
        receivedAt: _ago(channel.index == 0 ? 2 : 20),
        isOutgoing: false,
        status: ChannelMessageStatus.sent,
        channelIndex: channel.index,
      ),
  ];
}

const _newStyles = [
  ChatListStyle.airy,
  ChatListStyle.balanced,
  ChatListStyle.facts,
  ChatListStyle.compact,
  ChatListStyle.full,
];

void main() {
  late _Connector connector;
  late AppSettingsService settings;
  late UiViewStateService viewState;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'network_map_prompt_shown': true});
    PrefsManager.reset();
    await PrefsManager.initialize();
    connector = _Connector();
    settings = AppSettingsService();
    await settings.setNetworkMapPromptShown(true);
    viewState = UiViewStateService();
  });
  tearDown(() => connector.dispose());

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(360, 780),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider<MeshCoreConnector>.value(value: connector),
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: viewState),
        ],
        child: MaterialApp(
          theme: MeshTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: page,
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  List<String> names(WidgetTester tester) => [
    for (final w in tester.widgetList<ChatListName>(find.byType(ChatListName)))
      w.entry.name,
  ];

  Future<void> openFolder(WidgetTester tester, String key) async {
    final folder = find.byKey(ValueKey('chat_folder_$key'));
    await tester.ensureVisible(folder);
    await tester.pumpAndSettle();
    await tester.tap(folder);
    await tester.pumpAndSettle();
  }

  for (final style in _newStyles) {
    for (final chatMode in [false, true]) {
      testWidgets('${style.name} fits every size, chat mode $chatMode', (
        tester,
      ) async {
        await settings.setListStyle(style);
        await settings.setChatMode(chatMode);
        for (final (size, scale) in [
          (const Size(320, 568), 1.0),
          (const Size(320, 568), 2.0),
          (const Size(1280, 800), 1.0),
        ]) {
          for (final page in const [ChannelsScreen(), ContactsScreen()]) {
            await pump(tester, page, size: size, textScale: scale);
            expect(
              tester.takeException(),
              isNull,
              reason: '$page at $size x$scale',
            );
            expect(find.byType(ChatListName), findsWidgets);
          }
        }
      });
    }
  }

  testWidgets('Chats mixes channels, people and rooms, newest first', (
    tester,
  ) async {
    await settings.setChatMode(true);
    await pump(tester, const ChannelsScreen());
    expect(names(tester), [
      'Regional Emergency Coordination Net',
      _ana.name,
      '#hiking',
      'Lisbon Room',
      'Family',
    ]);
    // The room message names its author, not the room.
    expect(
      find.textContaining('Quiet Person: Meeting', findRichText: true),
      findsOneWidget,
    );

    await openFolder(tester, 'direct');
    expect(names(tester), [_ana.name]);
    await openFolder(tester, 'rooms');
    expect(names(tester), ['Lisbon Room']);
  });

  testWidgets('Chat mode puts Chats first in the bar with every unread', (
    tester,
  ) async {
    await settings.setChatMode(true);
    await pump(tester, const ChannelsScreen());
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(
      [for (final d in bar.destinations.cast<NavigationDestination>()) d.label],
      ['Chats', 'Contacts', 'Map'],
    );
    expect(bar.selectedIndex, 0);
    expect(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('14'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Contacts').last);
    await tester.pumpAndSettle();
    expect(find.byType(ContactsScreen), findsOneWidget);
  });

  testWidgets('contact folders filter by type', (tester) async {
    await settings.setListStyle(ChatListStyle.balanced);
    await pump(tester, const ContactsScreen());
    expect(names(tester), hasLength(5));
    await openFolder(tester, 'repeaters');
    expect(names(tester), ['Monsanto RPT']);
    await openFolder(tester, 'sensors');
    expect(names(tester), ['Weather Roof']);
  });

  testWidgets('channels keep manual reordering in the new styles', (
    tester,
  ) async {
    await settings.setListStyle(ChatListStyle.compact);
    await pump(tester, const ChannelsScreen());
    final handle = find.byIcon(Icons.drag_indicator);
    expect(handle, findsNWidgets(3));
    final drag = await tester.startGesture(tester.getCenter(handle.first));
    await tester.pump(const Duration(milliseconds: 200));
    await drag.moveBy(const Offset(0, 60));
    await tester.pump(const Duration(milliseconds: 200));
    await drag.moveBy(const Offset(0, 60));
    await tester.pump(const Duration(milliseconds: 200));
    await drag.up();
    await tester.pumpAndSettle();
    expect(connector.order, isNotNull);
    expect(connector.order, isNot([0, 1, 2]));
  });

  testWidgets('long press opens the actions of each kind', (tester) async {
    await settings.setChatMode(true);
    await pump(tester, const ChannelsScreen());
    await tester.longPress(find.text('#hiking'));
    await tester.pumpAndSettle();
    expect(find.text('Mark as read'), findsOneWidget);
    await tester.tapAt(const Offset(10, 60));
    await tester.pumpAndSettle();
    await tester.longPress(find.text(_ana.name));
    await tester.pumpAndSettle();
    expect(find.text('Remove from favorites'), findsOneWidget);
  });

  testWidgets('the original pages stay the default', (tester) async {
    await pump(tester, const ChannelsScreen());
    expect(find.byType(ChatListName), findsNothing);
    expect(find.text('CH 0'), findsOneWidget);
    await pump(tester, const ContactsScreen());
    expect(find.byType(ChatListName), findsNothing);
  });

  test('the settings are saved', () {
    final saved = AppSettings.fromJson(
      AppSettings(chatMode: true, listStyle: ChatListStyle.full).toJson(),
    );
    expect(saved.chatMode, isTrue);
    expect(saved.listStyle, ChatListStyle.full);
    expect(
      AppSettings(chatMode: true).effectiveListStyle,
      ChatListStyle.balanced,
    );
  });
}
