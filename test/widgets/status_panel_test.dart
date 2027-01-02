import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:meshcore_open/connector/meshcore_connector.dart';
import 'package:meshcore_open/connector/meshcore_protocol.dart';
import 'package:meshcore_open/l10n/app_localizations.dart';
import 'package:meshcore_open/models/companion_radio_stats.dart';
import 'package:meshcore_open/models/contact.dart';
import 'package:meshcore_open/screens/companion_radio_stats_screen.dart';
import 'package:meshcore_open/screens/packets_heard_screen.dart';
import 'package:meshcore_open/screens/repeaters_heard_screen.dart';
import 'package:meshcore_open/screens/telemetry_screen.dart';
import 'package:meshcore_open/services/app_settings_service.dart';
import 'package:meshcore_open/storage/prefs_manager.dart';
import 'package:meshcore_open/theme/mesh_theme.dart';
import 'package:meshcore_open/widgets/app_bar.dart';
import 'package:meshcore_open/widgets/mesh_ui.dart';
import 'package:meshcore_open/widgets/radio_stats_charts.dart';
import 'package:meshcore_open/widgets/status_pill.dart';

class _Connector extends MeshCoreConnector {
  int? percent = 84;
  List<double> snrs = [-6, 7.5];
  bool stats = true;
  bool connected = true;
  double lastSnr = 4.25;
  int lastRssi = -91;
  int noise = -112;
  int sf = 8;
  int asked = 0;
  Uint8List? key = Uint8List(32);
  List<Contact> known = [];

  void changed() => notifyListeners();

  @override
  bool get isConnected => connected;
  @override
  String? get selfName => connected ? 'Backpack Node' : null;
  @override
  int? get currentSf => sf;
  @override
  List<Contact> get allContacts => known;
  @override
  Uint8List? get selfPublicKey => key;
  @override
  int? get batteryPercent => percent;
  @override
  int? get batteryMillivolts => percent == null ? null : 3980;
  @override
  bool get supportsCompanionRadioStats => stats && connected;
  @override
  Future<void> requestRadioStats() async => asked++;
  @override
  CompanionRadioStats get latestRadioStats => CompanionRadioStats(
    noiseFloorDbm: noise,
    lastRssiDbm: lastRssi,
    lastSnrDb: lastSnr,
    txAirSecs: 0,
    rxAirSecs: 0,
    receivedAt: DateTime.now(),
  );
  @override
  List<DirectRepeater> get directRepeaters => [
    for (final (i, snr) in snrs.indexed)
      DirectRepeater(pubkeyPrefix: [0xA0 + i], snr: snr),
  ];
}

/// The page each card pushed, without building it.
class _Pushed extends NavigatorObserver {
  Route<dynamic>? last;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      last = route;
}

void main() {
  late _Connector connector;
  late AppSettingsService settings;
  late _Pushed pushed;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PrefsManager.reset();
    await PrefsManager.initialize();
    connector = _Connector();
    settings = AppSettingsService();
    pushed = _Pushed();
  });
  tearDown(() => connector.dispose());

  Future<void> pump(
    WidgetTester tester, {
    double width = 360,
    double height = 800,
    double scale = 1,
    ThemeData? theme,
    Locale locale = const Locale('en'),
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<MeshCoreConnector>.value(value: connector),
          ChangeNotifierProvider.value(value: settings),
        ],
        child: MaterialApp(
          key: UniqueKey(),
          theme: theme ?? MeshTheme.dark(),
          locale: locale,
          navigatorObservers: [pushed],
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(appBar: AppBar(title: const AppBarTitle('Chats'))),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(StatusPill));
    await tester.pumpAndSettle();
  }

  /// The colour of each lit bar under [of].
  List<Color?> litBars(WidgetTester tester, Finder of) {
    final off = Theme.of(tester.element(of)).colorScheme.outlineVariant;
    return [
      for (final bar in tester.widgetList<Container>(
        find.descendant(of: of, matching: find.byType(Container)),
      ))
        if ((bar.decoration! as BoxDecoration).color case final color
            when color != off)
          color,
    ];
  }

  Finder card(String title) =>
      find.ancestor(of: find.text(title), matching: find.byType(MeshCard));
  Finder inCard(String title, Finder matching) =>
      find.descendant(of: card(title), matching: matching);

  testWidgets('fits every width, text size and state', (tester) async {
    for (final (percent, snrs, stats, packets) in [
      (84, [7.5, 4.2, -1.5, -20.0], true, 3),
      (100, <double>[], false, 0),
      (null, <double>[], true, 0),
    ]) {
      connector
        ..percent = percent
        ..snrs = snrs
        ..stats = stats
        ..radioStatsHistory.useRadio('$percent');
      for (var i = 0; i < packets; i++) {
        connector.radioStatsHistory.recordPacket(rssi: -90);
      }
      for (final (width, height) in [
        (320.0, 560.0),
        (360.0, 700.0),
        (900.0, 420.0),
      ]) {
        for (final scale in [1.0, 2.0]) {
          await pump(
            tester,
            width: width,
            height: height,
            scale: scale,
            theme: scale == 1 ? MeshTheme.light() : null,
          );
          expect(
            find.byIcon(Icons.chevron_right),
            findsNWidgets(stats ? 4 : 3),
          );
          expect(
            tester.takeException(),
            isNull,
            reason: '$percent $width $scale',
          );
        }
      }
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('fits a narrow phone in every language', (tester) async {
    for (final locale in AppLocalizations.supportedLocales) {
      for (final scale in [1.0, 1.3]) {
        await pump(tester, width: 320, scale: scale, locale: locale);
        expect(tester.takeException(), isNull, reason: '$locale $scale');
      }
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('each card opens its page', (tester) async {
    for (final (title, page) in [
      ('RADIO', CompanionRadioStatsScreen),
      ('REPEATERS', RepeatersHeardScreen),
      ('PACKETS', PacketsHeardScreen),
      ('BATTERY', TelemetryScreen),
    ]) {
      await pump(tester);
      await tester.tap(find.text(title));
      await tester.pump();
      final opened = pushed.last! as MaterialPageRoute<dynamic>;
      expect(
        opened.builder(tester.element(find.byType(Navigator))).runtimeType,
        page,
      );
      await tester.pumpWidget(const SizedBox());
      tester.takeException();
    }
  });

  testWidgets('after a disconnect only Telemetry cannot be opened', (
    tester,
  ) async {
    await pump(tester);
    connector
      ..connected = false
      ..changed();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(StatusPill), findsNothing);
    expect(find.text('Backpack Node'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BottomSheetHeader),
        matching: find.text('Offline'),
      ),
      findsOneWidget,
    );
    expect(card('RADIO'), findsOneWidget);
    expect(inCard('BATTERY', find.text('—')), findsOneWidget);
    expect(inCard('BATTERY', find.byIcon(Icons.chevron_right)), findsNothing);
    await tester.tap(find.text('REPEATERS'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(pushed.last, isA<MaterialPageRoute<void>>());
    await tester.pumpWidget(const SizedBox());
    tester.takeException();
  });

  testWidgets('Telemetry waits for the key of the radio', (tester) async {
    connector.key = null;
    await pump(tester);
    expect(inCard('BATTERY', find.byIcon(Icons.chevron_right)), findsNothing);
    connector
      ..key = Uint8List(32)
      ..changed();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(inCard('BATTERY', find.byIcon(Icons.chevron_right)), findsOneWidget);
  });

  testWidgets('the signal goes under the repeater at large text', (
    tester,
  ) async {
    for (final scale in [1.0, 2.0]) {
      await pump(tester, scale: scale);
      final name = tester.getRect(
        inCard('REPEATERS', find.text('Unknown repeater')).first,
      );
      final bars = tester.getRect(
        inCard('REPEATERS', find.byType(SignalBars)).first,
      );
      expect(bars.top >= name.bottom, scale == 2, reason: '$scale');
      expect(bars.left > name.right, scale == 1, reason: '$scale');
    }
  });

  testWidgets('new values show while it is open', (tester) async {
    connector.radioStatsHistory.recordPacket(rssi: -90);
    await pump(tester);
    expect(connector.asked, 1);
    expect(find.text('84% 3.98V'), findsOneWidget);
    expect(find.text('1 in 1\u00a0min'), findsOneWidget);
    connector
      ..percent = 83
      ..radioStatsHistory.recordPacket(rssi: -90);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('83% 3.98V'), findsOneWidget);
    expect(find.text('2 in 1\u00a0min'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(connector.asked, 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('rests in the background and under another page', (tester) async {
    await pump(tester);
    void become(List<AppLifecycleState> states) =>
        states.forEach(tester.binding.handleAppLifecycleStateChanged);
    become([AppLifecycleState.inactive, AppLifecycleState.hidden]);
    await tester.pump(const Duration(seconds: 20));
    expect(connector.asked, 1);
    become([AppLifecycleState.inactive, AppLifecycleState.resumed]);
    await tester.pump(const Duration(seconds: 5));
    expect(connector.asked, 2);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold())),
    );
    await tester.pumpAndSettle();
    final asked = connector.asked;
    await tester.pump(const Duration(seconds: 20));
    expect(connector.asked, asked);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the three best repeaters, then how many more', (tester) async {
    connector.snrs = [-5, 7.5, -12.5, -8, -3];
    await pump(tester);
    expect(find.text('5 in 30\u00a0min'), findsOneWidget);
    double top(String text) =>
        tester.getTopLeft(inCard('REPEATERS', find.text(text))).dy;
    expect(top('A1'), lessThan(top('A4')));
    expect(top('A4'), lessThan(top('A0')));
    expect(find.textContaining('A3'), findsNothing);
    expect(find.text('+2 more'), findsOneWidget);
    expect(
      [
        for (var i = 0; i < 3; i++)
          litBars(
            tester,
            inCard('REPEATERS', find.byType(SignalBars)).at(i),
          ).length,
      ],
      [4, 3, 2],
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('SNR only shows for a packet heard in the last 30 minutes', (
    tester,
  ) async {
    Future<void> shows(String text) async {
      await pump(tester);
      expect(inCard('RADIO', find.text('Last SNR')), findsOneWidget);
      expect(inCard('RADIO', find.text(text)), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }

    final now = DateTime.now();
    await shows('—');
    connector.radioStatsHistory.recordPacket(
      rssi: -91,
      now: now.subtract(const Duration(minutes: 31)),
    );
    await shows('—');
    connector.radioStatsHistory.recordPacket(rssi: -91, now: now);
    await shows('4.3dB');
    connector.lastRssi = 99;
    await shows('—');
    connector
      ..lastRssi = -91
      ..noise = 0;
    await shows('—');
  });

  testWidgets('the battery is red at 15% in the pill and the panel', (
    tester,
  ) async {
    for (final (percent, low) in [(16, false), (15, true)]) {
      connector.percent = percent;
      await pump(tester);
      final pill = tester.widget<StatusPillFace>(find.byType(StatusPillFace));
      expect(pill.data.low, low);
      final icon = tester.widget<Icon>(
        inCard(
          'BATTERY',
          find.byIcon(low ? Icons.battery_alert : Icons.battery_full),
        ),
      );
      expect(
        icon.color,
        low ? MeshPalette.alert : MeshTheme.dark().colorScheme.primary,
      );
      final fill = find.byType(FractionallySizedBox);
      expect(
        tester
            .widget<FractionallySizedBox>(inCard('BATTERY', fill))
            .widthFactor,
        percent / 100,
      );
      expect(
        tester
            .widget<ColoredBox>(
              find.descendant(of: fill, matching: find.byType(ColoredBox)),
            )
            .color,
        icon.color,
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the pill and the panel rate a signal alike', (tester) async {
    for (final (sf, snr, lit, color) in [
      (8, 4.0, 4, MeshPalette.signal),
      (8, 3.9, 3, MeshPalette.signal),
      (8, -5.0, 2, MeshPalette.warn),
      (8, -7.0, 1, MeshPalette.warn),
      (8, -9.0, 1, MeshPalette.alert),
      (10, -9.0, 2, MeshPalette.warn),
      (11, -9.0, 3, MeshPalette.signal),
      (12, -18.1, 1, MeshPalette.alert),
      (6, -5.0, 1, MeshPalette.alert),
    ]) {
      connector
        ..sf = sf
        ..snrs = [snr]
        ..lastSnr = snr
        ..radioStatsHistory.recordPacket(rssi: -91);
      await pump(tester);
      final bars = litBars(
        tester,
        inCard('REPEATERS', find.byType(SignalBars)),
      );
      expect(bars, List.filled(lit, color), reason: 'SF$sf $snr');
      expect(
        litBars(tester, inCard('RADIO', find.byType(SignalBars))),
        bars,
        reason: 'SF$sf $snr',
      );
      // The pill's own bars, from the tallest down.
      final pill = [
        for (final bar in tester.widgetList<Container>(
          find.descendant(
            of: find.byType(StatusPillFace),
            matching: find.byType(Container),
          ),
        ))
          if (bar.constraints?.maxWidth == 3.5)
            (bar.decoration! as BoxDecoration).color,
      ];
      expect(pill, hasLength(4));
      expect(
        pill,
        List.generate(4, (i) => i < lit ? color : isNot(color)),
        reason: 'SF$sf $snr',
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a long name stays on one line with its ID', (tester) async {
    connector.known = [
      for (final (i, name) in [
        'North Ridge Repeater',
        'Old Lighthouse Cabin',
      ].indexed)
        Contact(
          publicKey: Uint8List(32)
            ..[0] = 0xA0
            ..[1] = i,
          name: name,
          type: advTypeRepeater,
          pathLength: 0,
          path: Uint8List(0),
          lastSeen: DateTime(2026, 12, 10),
        ),
    ];
    await pump(tester);
    final long = tester.getRect(
      inCard('REPEATERS', find.textContaining('North Ridge Repeater or')),
    );
    final short = tester.getRect(
      inCard('REPEATERS', find.text('Unknown repeater')),
    );
    final id = tester.getRect(inCard('REPEATERS', find.text('A0')));
    expect(long.height, short.height);
    expect(id.center.dy, closeTo(long.center.dy, 1));
    expect(id.left, greaterThan(long.right));

    await pump(tester, scale: 2);
    expect(
      tester
          .getSize(
            inCard('REPEATERS', find.textContaining('North Ridge Repeater or')),
          )
          .height,
      greaterThan(
        tester.getSize(inCard('REPEATERS', find.text('A0'))).height * 2,
      ),
    );
  });

  testWidgets('a known repeater shows its name and ID', (tester) async {
    connector
      ..snrs = [7.5]
      ..known = [
        Contact(
          publicKey: Uint8List(32)..[0] = 0xA0,
          name: 'Ridge',
          type: advTypeRepeater,
          pathLength: 0,
          path: Uint8List(0),
          lastSeen: DateTime(2026, 12, 10),
        ),
      ];
    await pump(tester);
    expect(inCard('REPEATERS', find.text('Ridge')), findsOneWidget);
    expect(inCard('REPEATERS', find.text('A0')), findsOneWidget);
    expect(find.text('Unknown repeater'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the packet period, with and without stats replies', (
    tester,
  ) async {
    final history = connector.radioStatsHistory;
    for (final (replies, minutes) in [(false, 11), (true, 6)]) {
      final now = DateTime.now();
      history.useRadio('$replies');
      for (var half = 20; half >= 0; half--) {
        final at = now.subtract(Duration(seconds: 30 * half));
        // Replies stop 5 minutes ago, as while disconnected.
        if (replies && half >= 10) {
          history.recordStats(connector.latestRadioStats, now: at);
        }
        if (half == 20 || half == 15 || half == (replies ? 10 : 0)) {
          history.recordPacket(rssi: -90, now: at);
        }
      }
      await pump(tester);
      expect(find.text('3 in $minutes\u00a0min'), findsOneWidget);
      final chart = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((p) => p.painter)
          .whereType<RadioStatsBarPainter>()
          .single;
      expect(chart.groups.nonNulls.fold(0, (sum, g) => sum + g.first), 3);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('each card names its page to screen readers', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    for (final (title, hint) in [
      ('RADIO', 'Radio Stats'),
      ('REPEATERS', 'Repeaters Heard'),
      ('PACKETS', 'Packets Heard'),
      ('BATTERY', 'Telemetry'),
    ]) {
      expect(
        tester.getSemantics(find.text(title)),
        isSemantics(isButton: true, hint: hint),
      );
    }
    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
  });
}
