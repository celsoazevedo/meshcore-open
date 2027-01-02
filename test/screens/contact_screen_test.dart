import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:meshcore_open/connector/meshcore_connector.dart';
import 'package:meshcore_open/connector/meshcore_protocol.dart';
import 'package:meshcore_open/l10n/app_localizations.dart';
import 'package:meshcore_open/l10n/contact_localization.dart';
import 'package:meshcore_open/models/contact.dart';
import 'package:meshcore_open/models/contact_group.dart';
import 'package:meshcore_open/models/path_selection.dart';
import 'package:meshcore_open/screens/contact_screen.dart';
import 'package:meshcore_open/screens/contacts_screen.dart';
import 'package:meshcore_open/screens/repeater_hub_screen.dart';
import 'package:meshcore_open/screens/share_contact_screen.dart';
import 'package:meshcore_open/services/app_settings_service.dart';
import 'package:meshcore_open/services/path_history_service.dart';
import 'package:meshcore_open/services/storage_service.dart';
import 'package:meshcore_open/services/ui_view_state_service.dart';
import 'package:meshcore_open/storage/contact_group_store.dart';
import 'package:meshcore_open/storage/contact_nickname_store.dart';
import 'package:meshcore_open/storage/prefs_manager.dart';
import 'package:meshcore_open/widgets/detail_card.dart';
import 'package:meshcore_open/widgets/mesh_nav_tile.dart';
import 'package:meshcore_open/widgets/repeater_login_dialog.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));
const _radioKey = 'aabbccddeeff';

/// A radio that records what is sent and which contact flags are set.
class _FakeRadio extends MeshCoreConnector {
  _FakeRadio(this.nodes, {this.connected = true});

  final List<Contact> nodes;
  bool connected;
  final _frames = StreamController<Uint8List>.broadcast();
  final List<Uint8List> sent = [];
  final List<Map<String, bool?>> flags = [];
  final List<String> removed = [];

  /// Holds the next flags write until completed.
  Completer<void>? flagsGate;

  /// Holds a removal until completed.
  Completer<void>? removeGate;

  @override
  bool get isConnected => connected;

  @override
  bool get hasLoadedContacts => true;

  @override
  List<Contact> get contacts => List.of(nodes);

  @override
  String get storageKeyHex => _radioKey;

  @override
  Stream<Uint8List> get receivedFrames => _frames.stream;

  @override
  Future<PathSelection> preparePathForContactSend(Contact contact) async =>
      const PathSelection(pathBytes: [], hopCount: 0, useFlood: false);

  @override
  Future<void> sendFrame(
    Uint8List data, {
    String? channelSendQueueId,
    bool expectsGenericAck = false,
    bool waitForGenericAck = false,
  }) async {
    sent.add(data);
    if (data[0] == cmdExportContact) {
      _frames.add(
        Uint8List.fromList([respCodeExportContact, ...List.filled(98, 0xAB)]),
      );
    }
  }

  @override
  Future<void> setContactFlags(
    Contact contact, {
    bool? isFavorite,
    bool? teleBase,
    bool? teleLoc,
    bool? teleEnv,
  }) async {
    flags.add({
      'favorite': isFavorite,
      'base': teleBase,
      'location': teleLoc,
      'environment': teleEnv,
    });
    await flagsGate?.future;
  }

  @override
  Future<void> removeContact(
    Contact contact, {
    bool keepMessages = false,
  }) async {
    removed.add(contact.name);
    await removeGate?.future;
  }
}

Contact _node(
  String name,
  int type, {
  int seed = 1,
  int hops = 0,
  int flags = 0,
  Duration age = const Duration(hours: 2),
}) => Contact(
  publicKey: Uint8List.fromList(List<int>.generate(32, (i) => seed + i)),
  name: name,
  type: type,
  flags: flags,
  pathLength: hops,
  path: Uint8List.fromList(List<int>.generate(hops < 0 ? 0 : hops, (i) => i)),
  lastSeen: DateTime.now().subtract(age),
);

Future<AppSettingsService> _pump(
  WidgetTester tester,
  _FakeRadio radio,
  Widget home,
) async {
  // Tall enough for the whole page.
  await tester.binding.setSurfaceSize(const Size(400, 2200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final settings = AppSettingsService();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<MeshCoreConnector>.value(value: radio),
        ChangeNotifierProvider<AppSettingsService>.value(value: settings),
        ChangeNotifierProvider(create: (_) => UiViewStateService()),
        ChangeNotifierProvider(
          create: (_) => PathHistoryService(StorageService()),
        ),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    ),
  );
  await _settle(tester);
  return settings;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

MeshNavTile _row(WidgetTester tester, String title) => tester
    .widgetList<MeshNavTile>(find.byType(MeshNavTile))
    .singleWhere((row) => row.title == title);

Set<String> _rows(WidgetTester tester) => {
  for (final row in tester.widgetList<MeshNavTile>(find.byType(MeshNavTile)))
    row.title,
};

/// Labels of the buttons, in order, with whether each can be used.
Map<String, bool> _buttons(WidgetTester tester) {
  final buttons = <String, bool>{};
  for (final element
      in find
          .byWidgetPredicate((w) => w.runtimeType.toString() == '_ActionButton')
          .evaluate()) {
    final button = element.widget as dynamic;
    buttons[button.label as String] = button.onTap != null;
  }
  return buttons;
}

Future<void> _tapButton(WidgetTester tester, String label) async {
  await tester.tap(
    find.byWidgetPredicate(
      (w) =>
          w.runtimeType.toString() == '_ActionButton' &&
          (w as dynamic).label == label,
    ),
  );
  await _settle(tester);
}

Future<void> _saveGroups(List<ContactGroup> groups) =>
    (ContactGroupStore()..setPublicKeyHex = _radioKey).saveGroups(groups);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await PrefsManager.initialize();
  });

  testWidgets('Manage logs in, then opens the management page', (tester) async {
    final hill = _node('Hill', advTypeRepeater);
    final radio = _FakeRadio([hill]);
    await _pump(tester, radio, ContactScreen(contact: hill));
    // A repeater has no chat.
    expect(_rows(tester), isNot(contains(_l10n.contact_clearChat)));
    expect(find.byType(SwitchListTile), findsNothing);
    expect(radio.sent, isEmpty, reason: 'opening the page sends nothing');

    Future<void> logIn({required bool admin}) async {
      await _tapButton(tester, _l10n.contactPage_manage);
      final dialog = tester.widget<RepeaterLoginDialog>(
        find.byType(RepeaterLoginDialog),
      );
      Navigator.pop(tester.element(find.byType(RepeaterLoginDialog)));
      dialog.onLogin('secret', admin);
      await _settle(tester);
    }

    Future<void> back() async {
      await tester.tap(find.byType(BackButton));
      await _settle(tester);
    }

    RepeaterHubScreen hub() =>
        tester.widget<RepeaterHubScreen>(find.byType(RepeaterHubScreen));

    await logIn(admin: false);
    expect((hub().password, hub().isAdmin), ('secret', false));
    await back();
    expect(find.text(_l10n.repeater_roleGuest), findsOneWidget);
    // The tools stay on their own page.
    expect(_rows(tester), isNot(contains(_l10n.repeater_status)));

    // A guest can log in again as admin; an admin goes straight in.
    await logIn(admin: true);
    expect(hub().isAdmin, isTrue);
    await back();
    expect(find.text(_l10n.repeater_roleAdmin), findsOneWidget);
    await _tapButton(tester, _l10n.contactPage_manage);
    expect(find.byType(RepeaterLoginDialog), findsNothing);
    expect(hub().isAdmin, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 5));
  });

  testWidgets('each type has its four buttons and Path Trace where it works', (
    tester,
  ) async {
    final chat = _l10n.contactPage_chat;
    final telemetry = _l10n.contact_telemetry;
    final manage = _l10n.contactPage_manage;
    for (final (type, hops, buttons, trace) in [
      (advTypeChat, 2, [chat, telemetry], true),
      (advTypeChat, 0, [chat, telemetry], false),
      (advTypeSensor, 2, [telemetry, chat], true),
      (advTypeSensor, 0, [telemetry, chat], false),
      (advTypeRoom, 0, [_l10n.contactPage_join, manage], true),
      (advTypeRepeater, 2, [manage, _l10n.contacts_ping], false),
    ]) {
      final node = _node('Node', type, hops: hops);
      await _pump(
        tester,
        _FakeRadio([node]),
        ContactScreen(key: UniqueKey(), contact: node),
      );
      final reason = 'type $type, $hops hops';
      expect(_buttons(tester).keys, [
        ...buttons,
        _l10n.routing_title,
        _l10n.contactPage_favorite,
      ], reason: reason);
      expect(
        _rows(tester).contains(_l10n.contacts_pathTrace),
        trace,
        reason: reason,
      );
    }
  });

  testWidgets('the menu switches to folding sections and keeps the choice', (
    tester,
  ) async {
    final ana = _node('Ana', advTypeChat);
    await _pump(tester, _FakeRadio([ana]), ContactScreen(contact: ana));
    expect(find.byType(ExpansionTile), findsNothing);
    final all = {
      ..._rows(tester),
      for (final row in tester.widgetList<SwitchListTile>(
        find.byType(SwitchListTile),
      ))
        (row.title! as Text).data,
    };

    await tester.tap(find.byTooltip(_l10n.contacts_moreOptions));
    await _settle(tester);
    await tester.tap(find.text(_l10n.contactPage_viewFolding));
    await _settle(tester);
    // Only the first section starts open.
    expect(_rows(tester), contains(_l10n.contactPage_lastAdvert));
    expect(_rows(tester), isNot(contains(_l10n.shareContact_title)));
    expect(
      tester
          .widgetList<ExpansionTile>(find.byType(ExpansionTile))
          .map((tile) => (tile.title as Text).data),
      [
        _l10n.contactPage_signal,
        _l10n.contactPage_share,
        _l10n.contactPage_nameGroups,
        _l10n.contactPage_chat,
        _l10n.contactPage_mayRead,
        _l10n.contacts_remove,
      ],
    );
    for (final title in [
      _l10n.contactPage_share,
      _l10n.contactPage_nameGroups,
      _l10n.contactPage_chat,
      _l10n.contactPage_mayRead,
      _l10n.contacts_remove,
    ]) {
      await tester.tap(find.widgetWithText(ExpansionTile, title));
      await _settle(tester);
    }
    expect(
      {
        ..._rows(tester),
        for (final row in tester.widgetList<SwitchListTile>(
          find.byType(SwitchListTile),
        ))
          (row.title! as Text).data,
      },
      all,
      reason: 'both views hold the same rows',
    );

    final restored = UiViewStateService();
    await restored.initialize();
    expect(restored.contactPageView, ContactPageView.folding);
  });

  testWidgets('a nickname shows on the page and in the list, both searchable', (
    tester,
  ) async {
    final ana = _node('Ana', advTypeChat);
    final radio = _FakeRadio([ana, _node('Ben', advTypeChat, seed: 5)]);
    await _pump(tester, radio, ContactScreen(contact: ana));
    Future<void> rename(String name) async {
      await tester.tap(find.text(_l10n.contactPage_nickname));
      await _settle(tester);
      await tester.enterText(find.byType(TextField), name);
      await tester.tap(find.text(_l10n.common_save));
      await _settle(tester);
    }

    await rename(' Sister ');
    expect(_row(tester, _l10n.contactPage_nickname).value, 'Sister');
    expect(
      find.text('Ana · ${ana.typeLabel(_l10n)}'),
      findsOneWidget,
      reason: 'the own name stays visible',
    );
    // Others get the contact's own name.
    await tester.tap(find.text(_l10n.shareContact_title));
    await _settle(tester);
    expect(
      tester.widget<ShareContactScreen>(find.byType(ShareContactScreen)).name,
      'Ana',
    );
    Navigator.pop(tester.element(find.byType(ShareContactScreen)));
    await _settle(tester);

    for (final query in ['sis', 'ana']) {
      await tester.pumpWidget(const SizedBox());
      await _pump(tester, radio, const ContactsScreen());
      tester
          .element(find.byType(ContactsScreen))
          .read<UiViewStateService>()
          .setContactsSearchText(query);
      await _settle(tester);
      expect(
        find.textContaining('Sister', findRichText: true),
        findsOneWidget,
        reason: query,
      );
      expect(find.textContaining('Ben', findRichText: true), findsNothing);
    }

    await tester.pumpWidget(const SizedBox());
    await _pump(tester, radio, ContactScreen(contact: ana));
    await rename('');
    expect(
      _row(tester, _l10n.contactPage_nickname).value,
      _l10n.contactPage_groupsNone,
    );
    expect(ContactNicknameStore.load(_radioKey), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('Node Clock shows only when the clock surely runs ahead', (
    tester,
  ) async {
    for (final (age, shown) in [
      (const Duration(hours: 2), false),
      (const Duration(minutes: -2), false),
      (const Duration(hours: -29), true),
    ]) {
      final hill = _node('Hill', advTypeRepeater, age: age);
      await _pump(
        tester,
        _FakeRadio([hill]),
        ContactScreen(key: UniqueKey(), contact: hill),
      );
      expect(_rows(tester), contains(_l10n.contactPage_lastAdvert));
      expect(
        _rows(tester).contains(_l10n.contactPage_nodeClock),
        shown,
        reason: '$age',
      );
    }
  });

  testWidgets('Line of Sight opens with the contact as an end', (tester) async {
    final hill = _node(
      'Hill',
      advTypeRepeater,
    ).copyWith(latitude: 38.7223, longitude: -9.1393);
    await _pump(tester, _FakeRadio([hill]), ContactScreen(contact: hill));
    _row(tester, _l10n.map_lineOfSight).onTap!();
    final route = tester.element(find.byType(ContactScreen));
    expect(Navigator.canPop(route), isTrue);
    await tester.pumpWidget(const SizedBox());

    final unplaced = _node('Far', advTypeRepeater);
    await _pump(
      tester,
      _FakeRadio([unplaced]),
      ContactScreen(key: UniqueKey(), contact: unplaced),
    );
    expect(_rows(tester), isNot(contains(_l10n.map_lineOfSight)));
  });

  testWidgets('the header shows the type, key and location', (tester) async {
    Iterable<String> links() => tester
        .widgetList<DetailLinkRow>(find.byType(DetailLinkRow))
        .map((row) => row.text);
    final hill = _node('Hill', advTypeRepeater);
    await _pump(tester, _FakeRadio([hill]), ContactScreen(contact: hill));
    expect(find.text(_l10n.contactPage_contact), findsOneWidget);
    expect(find.text('Hill'), findsOneWidget);
    expect(find.text(hill.typeLabel(_l10n)), findsOneWidget);
    expect(find.text(_l10n.contacts_lastSeenHoursAgo(2)), findsOneWidget);
    expect(links(), [hill.publicKeyHex]);

    final placed = hill.copyWith(latitude: 38.7223, longitude: -9.1393);
    await _pump(
      tester,
      _FakeRadio([placed]),
      ContactScreen(key: UniqueKey(), contact: placed),
    );
    expect(links(), [hill.publicKeyHex, '38.72230, -9.13930']);

    await tester.tap(find.text(hill.publicKeyHex));
    await _settle(tester);
    expect(
      tester.widget<ShareContactScreen>(find.byType(ShareContactScreen)).type,
      advTypeRepeater,
    );
  });

  testWidgets('offline only what needs no radio stays enabled', (tester) async {
    final room = _node('Room', advTypeRoom);
    await _pump(
      tester,
      _FakeRadio([room], connected: false),
      ContactScreen(contact: room),
    );
    expect(find.text(_l10n.repeater_radioDisconnected), findsOneWidget);
    // The saved chat opens, so the button says Chat rather than Join.
    expect(_buttons(tester), {
      _l10n.contactPage_chat: true,
      _l10n.contactPage_manage: false,
      _l10n.routing_title: true,
      _l10n.contactPage_favorite: false,
    });
    expect(_row(tester, _l10n.contacts_ShareContact).onTap, isNull);
    expect(_row(tester, _l10n.contacts_removeFromContacts).onTap, isNull);
    expect(_row(tester, _l10n.bookmarks_title).onTap, isNotNull);
    final switches = tester
        .widgetList<SwitchListTile>(find.byType(SwitchListTile))
        .toList();
    // URL images are an app setting; the three telemetry switches are not.
    expect(switches.map((s) => s.onChanged != null), [
      true,
      false,
      false,
      false,
    ]);
  });

  testWidgets('a telemetry switch sends all three flags and shows the result', (
    tester,
  ) async {
    final ana = _node('Ana', advTypeChat, flags: contactFlagTeleBase);
    final radio = _FakeRadio([ana])..flagsGate = Completer<void>();
    await _pump(tester, radio, ContactScreen(contact: ana));

    bool isOn() => tester
        .widget<SwitchListTile>(
          find.widgetWithText(SwitchListTile, _l10n.contact_teleLoc),
        )
        .value;
    await tester.tap(find.text(_l10n.contact_teleLoc));
    await tester.pump();
    expect(radio.flags.single, {
      'favorite': null,
      'base': true,
      'location': true,
      'environment': false,
    });
    expect(isOn(), isTrue);

    // This radio never stored it, so the switch goes back.
    radio.flagsGate!.complete();
    await _settle(tester);
    expect(isOn(), isFalse);
  });

  testWidgets('groups can be changed from the page', (tester) async {
    await _saveGroups([
      ContactGroup(name: 'Family', memberKeys: const []),
      ContactGroup(name: 'Hiking', memberKeys: const ['other']),
    ]);
    final ana = _node('Ana', advTypeChat);
    await _pump(tester, _FakeRadio([ana]), ContactScreen(contact: ana));
    expect(
      _row(tester, _l10n.contactPage_groups).value,
      _l10n.contactPage_groupsNone,
    );

    await tester.tap(find.text(_l10n.contactPage_groups));
    await _settle(tester);
    await tester.tap(find.text('Hiking'));
    await _settle(tester);
    expect(_row(tester, _l10n.contactPage_groups).value, 'Hiking');
    final saved = await (ContactGroupStore()..setPublicKeyHex = _radioKey)
        .loadGroups();
    expect(saved.last.memberKeys, ['other', ana.publicKeyHex]);
    expect(saved.first.memberKeys, isEmpty);

    await tester.tap(find.text('Hiking').last);
    await _settle(tester);
    expect(
      _row(tester, _l10n.contactPage_groups).value,
      _l10n.contactPage_groupsNone,
    );
  });

  testWidgets('Copy Contact copies the advert the radio exports', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final ana = _node('Ana', advTypeChat);
    final radio = _FakeRadio([ana]);
    await _pump(tester, radio, ContactScreen(contact: ana));
    await tester.tap(find.text(_l10n.contacts_ShareContact));
    await _settle(tester);
    expect(radio.sent.single, buildExportContactFrame(ana.publicKey));
    expect(copied, 'meshcore://${'ab' * 98}');
    expect(find.text(_l10n.contacts_contactAdvertCopied), findsOneWidget);
  });

  testWidgets('removing the contact closes the page with true', (tester) async {
    final ana = _node('Ana', advTypeChat);
    final radio = _FakeRadio([ana]);
    bool? result;
    await _pump(
      tester,
      radio,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await Navigator.push<bool>(
            context,
            MaterialPageRoute(builder: (_) => ContactScreen(contact: ana)),
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await _settle(tester);
    await tester.tap(find.text(_l10n.contacts_removeFromContacts));
    await _settle(tester);
    await tester.tap(find.widgetWithText(TextButton, _l10n.contacts_remove));
    await _settle(tester);
    expect(radio.removed, ['Ana']);
    expect(find.byType(ContactScreen), findsNothing);
    expect(result, isTrue);
  });

  /// Opens the page over a first one, then confirms Remove from Contacts.
  Future<_FakeRadio> removeSlowly(WidgetTester tester) async {
    final ana = _node('Ana', advTypeChat);
    final radio = _FakeRadio([ana])..removeGate = Completer<void>();
    await _pump(
      tester,
      radio,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => ContactScreen(contact: ana),
            ),
          ),
          child: const Text('first page'),
        ),
      ),
    );
    await tester.tap(find.text('first page'));
    await _settle(tester);
    await tester.tap(find.text(_l10n.contacts_removeFromContacts));
    await _settle(tester);
    await tester.tap(find.widgetWithText(TextButton, _l10n.contacts_remove));
    await _settle(tester);
    expect(find.byType(ContactScreen), findsOneWidget);
    return radio;
  }

  testWidgets('a removal answered while leaving closes nothing else', (
    tester,
  ) async {
    final radio = await removeSlowly(tester);
    await tester.tap(find.byType(BackButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    radio.removeGate!.complete();
    await _settle(tester);
    expect(find.text('first page'), findsOneWidget);
  });

  testWidgets('a removal also closes what was opened on the page', (
    tester,
  ) async {
    final radio = await removeSlowly(tester);
    await tester.tap(find.text(_l10n.shareContact_title));
    await _settle(tester);
    expect(find.byType(ShareContactScreen), findsOneWidget);
    radio.removeGate!.complete();
    await _settle(tester);
    expect(find.byType(ShareContactScreen), findsNothing);
    expect(find.byType(ContactScreen), findsNothing);
    expect(find.text('first page'), findsOneWidget);
  });

  testWidgets('a switch tapped again keeps its last value until saved', (
    tester,
  ) async {
    final ana = _node('Ana', advTypeChat);
    final radio = _FakeRadio([ana]);
    await _pump(tester, radio, ContactScreen(contact: ana));
    final gates = <Completer<void>>[];
    for (var i = 0; i < 3; i++) {
      radio.flagsGate = Completer<void>();
      gates.add(radio.flagsGate!);
      await tester.tap(find.text(_l10n.contact_teleLoc));
      await tester.pump();
    }
    expect(radio.flags.map((f) => f['location']), [true, false, true]);
    gates.first.complete();
    await _settle(tester);
    final row = find.widgetWithText(SwitchListTile, _l10n.contact_teleLoc);
    expect(tester.widget<SwitchListTile>(row).value, isTrue);
    gates[1].complete();
    gates[2].complete();
    await _settle(tester);
  });

  testWidgets('groups changed elsewhere show on an open page', (tester) async {
    final ana = _node('Ana', advTypeChat);
    await _pump(tester, _FakeRadio([ana]), ContactScreen(contact: ana));
    await _saveGroups([
      ContactGroup(name: 'Hiking', memberKeys: [ana.publicKeyHex]),
    ]);
    await _settle(tester);
    expect(_row(tester, _l10n.contactPage_groups).value, 'Hiking');
  });

  testWidgets('the star adds and removes a favorite', (tester) async {
    final ana = _node('Ana', advTypeChat);
    final ben = _node('Ben', advTypeChat, seed: 5, flags: contactFlagFavorite);
    final radio = _FakeRadio([ana, ben]);
    await _pump(tester, radio, ContactScreen(contact: ana));
    await tester.tap(find.byIcon(Icons.star_border));
    await _pump(tester, radio, ContactScreen(key: UniqueKey(), contact: ben));
    await tester.tap(find.byIcon(Icons.star));
    await _settle(tester);
    expect(radio.flags.map((f) => f['favorite']), [true, false]);
  });

  testWidgets('a contact the radio has not saved can\'t be changed on it', (
    tester,
  ) async {
    final heard = _node('Heard', advTypeChat);
    await _pump(tester, _FakeRadio([]), ContactScreen(contact: heard));
    expect(_buttons(tester)[_l10n.contactPage_favorite], isFalse);
    for (final title in [
      _l10n.contact_teleBase,
      _l10n.contact_teleLoc,
      _l10n.contact_teleEnv,
    ]) {
      final row = find.widgetWithText(SwitchListTile, title);
      expect(tester.widget<SwitchListTile>(row).onChanged, isNull);
    }
    expect(_buttons(tester)[_l10n.contactPage_chat], isTrue);
  });

  testWidgets('from a chat, Chat goes back to it', (tester) async {
    final ana = _node('Ana', advTypeChat);
    await _pump(
      tester,
      _FakeRadio([ana]),
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => ContactScreen(contact: ana, fromChat: true),
            ),
          ),
          child: const Text('the chat'),
        ),
      ),
    );
    await tester.tap(find.text('the chat'));
    await _settle(tester);
    await _tapButton(tester, _l10n.contactPage_chat);
    expect(find.byType(ContactScreen), findsNothing);
    expect(find.text('the chat'), findsOneWidget);
  });

  testWidgets('Share opens the QR page with the node type', (tester) async {
    final hill = _node('Hill', advTypeRepeater);
    await _pump(tester, _FakeRadio([hill]), ContactScreen(contact: hill));
    await tester.tap(find.text(_l10n.shareContact_title));
    await _settle(tester);
    expect(
      tester.widget<ShareContactScreen>(find.byType(ShareContactScreen)).type,
      advTypeRepeater,
    );
  });

  group('the contact list', () {
    Finder row(String name) => find.ancestor(
      of: find.textContaining(name, findRichText: true),
      matching: find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_ContactTile',
      ),
    );

    testWidgets('opens the contact page for every type', (tester) async {
      for (final type in [
        advTypeChat,
        advTypeRepeater,
        advTypeRoom,
        advTypeSensor,
      ]) {
        final radio = _FakeRadio([_node('Node', type)]);
        await _pump(tester, radio, const ContactsScreen());
        for (final open in [tester.tap, tester.longPress]) {
          await open(row('Node'));
          await _settle(tester);
          expect(find.byType(ContactScreen), findsOneWidget);
          expect(find.byType(Dialog), findsNothing);
          expect(radio.sent, isEmpty);
          Navigator.pop(tester.element(find.byType(ContactScreen)));
          await _settle(tester);
        }
        await tester.pumpWidget(const SizedBox());
      }
      await tester.pump(const Duration(seconds: 2));
    });
  });
}
