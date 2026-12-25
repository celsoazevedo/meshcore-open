import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:meshcore_open/connector/meshcore_connector.dart';
import 'package:meshcore_open/connector/meshcore_protocol.dart';
import 'package:meshcore_open/helpers/contact_advert.dart';
import 'package:meshcore_open/l10n/app_localizations.dart';
import 'package:meshcore_open/review_mode/review_radio.dart';
import 'package:meshcore_open/services/message_retry_service.dart';
import 'package:meshcore_open/services/path_history_service.dart';
import 'package:meshcore_open/services/storage_service.dart';
import 'package:meshcore_open/storage/prefs_manager.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));

/// Leaves the copy and share commands for the test to answer.
class _SilentRadio extends ReviewRadio {
  _SilentRadio() : super(scheduledMessageInterval: const Duration(hours: 1));

  final List<Uint8List> asked = [];

  @override
  void handle(Uint8List frame) {
    if (frame[0] == cmdExportContact || frame[0] == cmdShareContact) {
      asked.add(frame);
    } else {
      super.handle(frame);
    }
  }
}

List<int> _export(int byte, {int length = 98}) => [
  respCodeExportContact,
  ...List.filled(length, byte),
];

final _keyA = Uint8List(32);
final _keyB = Uint8List(32)..[0] = 1;

void main() {
  final copied = <String>[];
  final radio = _SilentRadio();
  MeshCoreConnector? shared;

  /// One connection for the whole file: the connector listens to a stream
  /// that allows a single listener.
  Future<MeshCoreConnector> connect(WidgetTester tester) async {
    if (shared case final connector?) return connector;
    SharedPreferences.setMockInitialValues({});
    PrefsManager.reset();
    final connector = MeshCoreConnector();
    await tester.runAsync(() async {
      await PrefsManager.initialize();
      connector.initialize(
        retryService: MessageRetryService(),
        pathHistoryService: PathHistoryService(StorageService()),
      );
      connector.reviewRadioFactoryForTest = () => radio;
      await connector.connectReview();
      // The first sync has commands of its own.
      for (var i = 0; i < 100 && !connector.hasLoadedContacts; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    return shared = connector;
  }

  /// Opens an empty page over a first one and returns its context.
  Future<BuildContext> openPage(
    WidgetTester tester,
    MeshCoreConnector connector,
  ) async {
    radio.asked.clear();
    copied.clear();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    late BuildContext pageContext;
    await tester.pumpWidget(
      ChangeNotifierProvider<MeshCoreConnector>.value(
        value: connector,
        child: MaterialApp(
          key: UniqueKey(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: Text('first page')),
        ),
      ),
    );
    unawaited(
      Navigator.push(
        tester.element(find.text('first page')),
        MaterialPageRoute<void>(
          builder: (context) {
            pageContext = context;
            return const Scaffold();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return pageContext;
  }

  Future<void> expectMessage(WidgetTester tester, String message) async {
    await tester.pump();
    expect(
      find.descendant(of: find.byType(SnackBar), matching: find.text(message)),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  /// Runs [action] and answers it with [replies].
  Future<void> answered(
    WidgetTester tester,
    MeshCoreConnector connector,
    List<List<int>> replies,
    Future<void> Function() action,
  ) => tester.runAsync(() async {
    final done = action();
    for (final reply in replies) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      connector.handleFrameForTest(reply);
    }
    await done;
  });

  testWidgets('copies the advert as a link', (tester) async {
    final connector = await connect(tester);
    final page = await openPage(tester, connector);
    await answered(tester, connector, [
      _export(0xAA),
    ], () => copyContactAdvert(page, _keyA));
    expect(radio.asked.single, buildExportContactFrame(_keyA));
    expect(copied, ['meshcore://${'aa' * 98}']);
    await expectMessage(tester, _l10n.contacts_contactAdvertCopied);
  });

  testWidgets('says when the radio refuses', (tester) async {
    final connector = await connect(tester);
    final page = await openPage(tester, connector);
    await answered(tester, connector, [
      [respCodeErr, 2],
    ], () => copyContactAdvert(page, _keyA));
    expect(copied, isEmpty);
    await expectMessage(tester, _l10n.contacts_contactAdvertCopyFailed);
  });

  testWidgets('does not copy an advert that is too short', (tester) async {
    final connector = await connect(tester);
    final page = await openPage(tester, connector);
    await answered(tester, connector, [
      _export(0xAA, length: 20),
    ], () => copyContactAdvert(page, _keyA));
    expect(copied, isEmpty);
    await expectMessage(tester, _l10n.contacts_invalidAdvertFormat);
  });

  testWidgets('two copies at once each get their own advert', (tester) async {
    final connector = await connect(tester);
    final page = await openPage(tester, connector);
    await answered(
      tester,
      connector,
      [_export(0xAA), _export(0xBB)],
      () => Future.wait([
        copyContactAdvert(page, _keyA),
        copyContactAdvert(page, _keyB),
      ]),
    );
    expect(copied, ['meshcore://${'aa' * 98}', 'meshcore://${'bb' * 98}']);
    await expectMessage(tester, _l10n.contacts_contactAdvertCopied);
  });

  testWidgets('share by advert says it was sent', (tester) async {
    final connector = await connect(tester);
    final page = await openPage(tester, connector);
    await answered(tester, connector, [
      [respCodeOk],
    ], () => shareContactByAdvert(page, _keyA));
    expect(radio.asked.single, buildZeroHopContact(_keyA));
    await expectMessage(tester, _l10n.contacts_zeroHopContactAdvertSent);
  });

  testWidgets('a failure shows after leaving the page too', (tester) async {
    final connector = await connect(tester);
    final page = await openPage(tester, connector);
    late Future<void> done;
    await tester.runAsync(() async {
      done = shareContactByAdvert(page, _keyA);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    Navigator.pop(page);
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    await answered(tester, connector, [
      [respCodeErr, 2],
    ], () => done);
    await expectMessage(tester, _l10n.contacts_zeroHopContactAdvertFailed);
  });
}
