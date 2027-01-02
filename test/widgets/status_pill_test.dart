import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:meshcore_open/connector/meshcore_connector.dart';
import 'package:meshcore_open/l10n/app_localizations.dart';
import 'package:meshcore_open/models/app_settings.dart';
import 'package:meshcore_open/screens/status_pill_settings_screen.dart';
import 'package:meshcore_open/services/app_settings_service.dart';
import 'package:meshcore_open/storage/prefs_manager.dart';
import 'package:meshcore_open/theme/mesh_theme.dart';
import 'package:meshcore_open/widgets/app_bar.dart';
import 'package:meshcore_open/widgets/radio_stats_entry.dart';
import 'package:meshcore_open/widgets/mesh_ui.dart';
import 'package:meshcore_open/widgets/status_pill.dart';

class _Connector extends MeshCoreConnector {
  int? percent = 84;
  double? snr = 7.5;
  bool stats = true;
  List<int> id = [0xF1];
  String name = 'Backpack Node';

  @override
  bool get isConnected => true;
  @override
  String? get selfName => name;
  @override
  int? get batteryPercent => percent;
  @override
  int? get batteryMillivolts => percent == null ? null : 3980;
  @override
  int? get currentSf => 8;
  @override
  bool get supportsCompanionRadioStats => stats;
  @override
  List<DirectRepeater> get directRepeaters => [
    if (snr != null) DirectRepeater(pubkeyPrefix: id, snr: snr!),
  ];
}

/// Only what a radio would report is made up.
class _LiveConnector extends MeshCoreConnector {
  @override
  bool get isConnected => true;
  @override
  int? get batteryPercent => 84;
  @override
  int? get currentSf => 8;
}

Finder _segment(String label) =>
    find.byWidgetPredicate((w) => w is MeshSegmentLabel && w.text == label);

void main() {
  late _Connector connector;
  late AppSettingsService settings;

  Finder byName(String type) =>
      find.byWidgetPredicate((w) => '${w.runtimeType}' == type);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PrefsManager.reset();
    await PrefsManager.initialize();
    connector = _Connector();
    settings = AppSettingsService();
  });
  tearDown(() => connector.dispose());

  Future<void> pump(
    WidgetTester tester, {
    double width = 360,
    double scale = 1,
    ThemeData? theme,
    MeshCoreConnector? live,
    double? titleWidth,
    Locale locale = const Locale('en'),
  }) async {
    tester.view.physicalSize = Size(width, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<MeshCoreConnector>.value(
            value: live ?? connector,
          ),
          ChangeNotifierProvider.value(value: settings),
        ],
        child: MaterialApp(
          theme: theme ?? MeshTheme.dark(),
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            appBar: AppBar(
              title: SizedBox(
                width: titleWidth,
                child: const AppBarTitle('Channels'),
              ),
              actions: [
                Builder(
                  builder: (context) => IconButton(
                    icon: const Icon(Icons.more_vert),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const StatusPillSettingsScreen(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  for (final style in StatusPillStyle.values) {
    testWidgets('${style.name} fits every width, text size and state', (
      tester,
    ) async {
      await settings.setStatusPillStyle(style);
      for (final (percent, snr, stats, name) in [
        (84, 7.5, true, 'Backpack Node'),
        (100, -6.0, true, 'Backpack Node Mountain Hut 02'),
        (12, -11.5, true, 'N'),
        (0, -20.0, false, ''),
        (null, null, true, 'Backpack Node'),
        (null, null, false, 'Backpack Node'),
      ]) {
        connector
          ..percent = percent
          ..snr = snr
          ..stats = stats
          ..name = name;
        for (final scale in [1.0, 2.0]) {
          for (final width in [
            120.0,
            150.0,
            200.0,
            240.0,
            320.0,
            360.0,
            900.0,
          ]) {
            await pump(tester, width: width, scale: scale);
            expect(
              tester.takeException(),
              isNull,
              reason: '$percent $snr $width $scale',
            );
          }
        }
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  bool showsId(StatusPillStyle style) => style != StatusPillStyle.twoCircles;
  final faces = find.descendant(
    of: find.byType(StatusPill),
    matching: find.byType(StatusPillFace),
  );
  StatusPillLayout layout() =>
      settings.settings.statusPillLayoutOf(settings.settings.statusPillStyle);

  testWidgets('every design fits with any mix of parts', (tester) async {
    final parts = StatusPillItem.values;
    for (final style in StatusPillStyle.values) {
      await settings.setStatusPillStyle(style);
      for (var mix = 0; mix < 1 << parts.length; mix++) {
        final hidden = {
          for (final (i, part) in parts.indexed)
            if (mix & (1 << i) != 0) part,
        };
        if (hidden.contains(StatusPillItem.signal) &&
            hidden.contains(StatusPillItem.battery)) {
          continue;
        }
        await settings.setStatusPillLayout(
          StatusPillLayout(batteryFirst: mix.isOdd, hidden: hidden),
        );
        for (final percent in [84, null]) {
          connector.percent = percent;
          for (final width in [200.0, 360.0]) {
            await pump(tester, width: width, scale: 1.3);
            expect(tester.takeException(), isNull, reason: '$style $hidden');
            expect(tester.getSize(faces).width, greaterThan(20));
          }
        }
      }
    }
    await tester.pumpWidget(const SizedBox());
  });

  Future<void> openSettings(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('the settings pick a design, hide parts and order them', (
    tester,
  ) async {
    await pump(tester);
    await openSettings(tester);
    await tap(tester, find.text('Two Circles'));
    expect(settings.settings.statusPillStyle, StatusPillStyle.twoCircles);
    expect(find.text('TWO CIRCLES OPTIONS'), findsOneWidget);
    expect(find.text('Repeater ID'), findsNothing);

    await tap(tester, _segment('Signal First'));
    expect(layout().batteryFirst, isFalse);
    await tap(tester, find.text('Battery Percentage'));
    expect(layout().shows(StatusPillItem.batteryNumber), isTrue);

    await tap(tester, find.text('Signal'));
    expect(layout().hidden, {StatusPillItem.repeaterId, StatusPillItem.signal});
    // Nothing to order, and the dot is on the signal.
    expect(_segment('Signal First'), findsNothing);
    expect(find.text('Radio Activity'), findsNothing);
    // The battery is the last one left.
    expect(find.text('Stays on while Signal is off'), findsOneWidget);
    await tap(tester, find.text('Battery'));
    expect(layout().shows(StatusPillItem.battery), isTrue);
    // The other designs keep their own parts.
    expect(
      settings.settings.statusPillLayoutOf(StatusPillStyle.simple),
      same(StatusPillStyle.simple.defaults),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Circle orders its lines and moves its text', (tester) async {
    await settings.setStatusPillStyle(StatusPillStyle.circle);
    await pump(tester);
    await openSettings(tester);
    await tap(tester, _segment('ID on Top'));
    expect(layout().batteryFirst, isFalse);
    await tap(tester, find.text('Text on the Left'));
    expect(layout().textLeft, isFalse);
    await tap(tester, find.text('Repeater ID'));
    expect(_segment('ID on Top'), findsNothing);
    await tap(tester, find.text('Battery Percentage'));
    expect(find.text('Text on the Left'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('the settings fit at text size $scale', (tester) async {
      for (final style in StatusPillStyle.values) {
        await settings.setStatusPillStyle(style);
        await pump(tester, width: 320, scale: scale);
        await openSettings(tester);
        expect(tester.takeException(), isNull, reason: '$style');
        await tester.drag(find.byType(ListView), const Offset(0, -3000));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$style');
        await tester.pumpWidget(const SizedBox());
      }
    });
  }

  testWidgets('the preview scrolls away when large text needs the room', (
    tester,
  ) async {
    for (final scale in [1.0, 2.0, 3.0]) {
      await pump(tester, scale: scale);
      await openSettings(tester);
      expect(
        find.descendant(
          of: find.byType(ListView),
          matching: find.byIcon(Icons.more_vert),
        ),
        scale == 3 ? findsOneWidget : findsNothing,
        reason: '$scale',
      );
      expect(tester.takeException(), isNull, reason: '$scale');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the settings fit a narrow phone in every language', (
    tester,
  ) async {
    for (final style in [StatusPillStyle.classic, StatusPillStyle.circle]) {
      await settings.setStatusPillStyle(style);
      for (final locale in AppLocalizations.supportedLocales) {
        await pump(tester, width: 320, scale: 1.3, locale: locale);
        await openSettings(tester);
        await tester.drag(find.byType(ListView), const Offset(0, -3000));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$style $locale');
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('the tap highlight has the shape of the design', (tester) async {
    for (final style in StatusPillStyle.values) {
      await settings.setStatusPillStyle(style);
      await pump(tester);
      final ink = find.descendant(
        of: find.byType(StatusPill),
        matching: find.byType(InkWell),
      );
      expect(tester.getRect(ink), tester.getRect(faces), reason: style.name);
      final box = Offset.zero & tester.getSize(ink);
      final shape = tester
          .widget<InkWell>(ink)
          .customBorder!
          .getOuterPath(box, textDirection: TextDirection.ltr);
      expect(
        [
          shape.contains(box.centerLeft + const Offset(4, 0)),
          shape.contains(box.center),
          shape.contains(box.centerRight - const Offset(4, 0)),
          shape.contains(box.topLeft + const Offset(2, 2)),
        ],
        switch (style) {
          // The text is on the left of the circle.
          StatusPillStyle.circle => [false, false, true, false],
          StatusPillStyle.twoCircles => [true, false, true, false],
          _ => [true, true, true, false],
        },
        reason: style.name,
      );
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a tap just beside the pill and a screen reader open it', (
    tester,
  ) async {
    await settings.setStatusPillStyle(StatusPillStyle.twoCircles);
    for (final tap in [
      () => tester.tapAt(tester.getTopLeft(faces) + const Offset(40, -3)),
      () async => tester
          .getSemantics(find.bySemanticsLabel('Radio status'))
          .owner!
          .performAction(
            tester.getSemantics(find.bySemanticsLabel('Radio status')).id,
            SemanticsAction.tap,
          ),
    ]) {
      await pump(tester);
      await tap();
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('Two Circles shows the battery with its %', (tester) async {
    await settings.setStatusPillStyle(StatusPillStyle.twoCircles);
    await settings.setStatusPillLayout(const StatusPillLayout());
    for (final percent in [95, 100]) {
      connector.percent = percent;
      await pump(tester);
      expect(find.text('$percent%'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
    // No room for the space of "100 %".
    await pump(tester, locale: const Locale('cs'));
    expect(find.text('100%'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('every design cuts the repeater ID to the chosen length', (
    tester,
  ) async {
    for (final style in StatusPillStyle.values) {
      if (!showsId(style)) continue;
      await settings.setStatusPillStyle(style);
      for (final (bytes, id, shown) in [
        (null, [0x7F, 0x02, 0xB1], '7F02'),
        (1, [0x7F, 0x02, 0xB1], '7F'),
        (3, [0x7F, 0x02, 0xB1], '7F02B1'),
        (3, [0xF1], 'F1'),
      ]) {
        connector.id = id;
        await settings.setStatusPillLayout(
          const StatusPillLayout().copyWith(idBytes: bytes),
        );
        await pump(tester);
        expect(find.text(shown), findsOneWidget, reason: '$style $bytes');
        await settings.setStatusPillLayout(
          layout().withShown(StatusPillItem.repeaterId, false),
        );
        await tester.pump();
        expect(find.text(shown), findsNothing, reason: '$style $bytes');
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('the settings change the ID length while the ID is shown', (
    tester,
  ) async {
    await settings.setStatusPillStyle(StatusPillStyle.classic);
    await pump(tester);
    await openSettings(tester);
    await tap(tester, _segment('1 byte'));
    expect(layout().idBytes, 1);
    await tap(tester, find.text('Repeater ID'));
    expect(_segment('1 byte'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the dot blinks for 2 seconds after radio activity', (
    tester,
  ) async {
    for (final style in [StatusPillStyle.simple, StatusPillStyle.circle]) {
      await settings.setStatusPillStyle(style);
      await pump(tester);
      bool on() =>
          tester
              .widget<PulseDot>(
                find.descendant(
                  of: find.byType(AirActivityDot),
                  matching: find.byType(PulseDot),
                ),
              )
              .color ==
          MeshTheme.dark().colorScheme.primary;
      Future<List<bool>> watch(int steps) async => [
        for (var i = 0; i < steps; i++)
          await tester
              .pump(const Duration(milliseconds: 400))
              .then((_) => on()),
      ];
      expect(on(), isFalse);
      connector.radioActivity.value++;
      await tester.pump();
      expect(on(), isTrue);
      expect(await watch(7), [false, true, false, true, false, false, false]);

      // More activity while it blinks keeps it going.
      connector.radioActivity.value++;
      await tester.pump();
      await watch(3);
      connector.radioActivity.value++;
      expect(await watch(4), contains(true));
      expect((await watch(4)).skip(1), everyElement(isFalse));
      await tester.pumpWidget(const SizedBox());
    }
  });

  test('Graph gets the packets of the last minute', () {
    final now = DateTime.now();
    connector.radioStatsHistory
      ..recordPacket(rssi: -90, now: now.subtract(const Duration(minutes: 2)))
      ..recordPacket(rssi: -90, now: now.subtract(const Duration(seconds: 50)))
      ..recordPacket(rssi: -90, now: now)
      ..recordPacket(rssi: -80, now: now)
      // Heard before the clock was set back.
      ..recordPacket(rssi: -80, now: now.add(const Duration(seconds: 30)));
    final packets = StatusPillData.of(connector).packets;
    expect(packets, hasLength(3));
    expect(packets.first, inInclusiveRange(50000, 51000));
    expect(packets.skip(1), everyElement(lessThan(1000)));
  });

  test('the design and its parts are saved', () {
    const layout = StatusPillLayout(
      batteryFirst: false,
      hidden: {StatusPillItem.activity},
      idBytes: 3,
      textLeft: true,
    );
    final saved = AppSettings.fromJson(
      AppSettings(
        statusPillStyle: StatusPillStyle.twoCircles,
        statusPillLayouts: {StatusPillStyle.twoCircles: layout},
      ).toJson(),
    );
    expect(saved.statusPillStyle, StatusPillStyle.twoCircles);
    final restored = saved.statusPillLayoutOf(StatusPillStyle.twoCircles);
    expect(restored.batteryFirst, isFalse);
    expect(restored.idBytes, 3);
    expect(restored.textLeft, isTrue);
    expect(restored.hidden, layout.hidden);
    expect(saved.statusPillLayouts, hasLength(1));

    expect(
      AppSettings.fromJson({}).statusPillLayoutOf(StatusPillStyle.circle),
      same(StatusPillStyle.circle.defaults),
    );

    // From a newer app or a damaged backup.
    final odd = AppSettings.fromJson({
      'status_pill_style': 'hexagon',
      'status_pill_layouts': {
        'hexagon': <String, dynamic>{},
        'simple': {'id_bytes': -1},
      },
    });
    expect(odd.statusPillStyle, StatusPillStyle.simple);
    expect(odd.statusPillLayouts.keys, [StatusPillStyle.simple]);
    expect(odd.statusPillLayoutOf(StatusPillStyle.simple).idBytes, 1);
  });

  Future<void> pumpFace(
    WidgetTester tester,
    StatusPillStyle style,
    StatusPillLayout layout, {
    String id = '7F02B1',
    int repeaters = 3,
    double scale = 1,
    double maxWidth = double.infinity,
    int percent = 84,
    List<int> packets = const [],
  }) => tester.pumpWidget(
    MaterialApp(
      theme: MeshTheme.dark(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        child: child!,
      ),
      home: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: StatusPillFace(
            style: style,
            layout: layout,
            data: StatusPillData(
              percent: percent,
              snr: 7.5,
              spreadingFactor: 8,
              packets: packets,
              repeaterId: id,
              heardAgo: const Duration(seconds: 12),
              repeaters: repeaters,
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('the designs share their height, corners and even gaps', (
    tester,
  ) async {
    final face = find.byType(StatusPillFace);
    final contents = find.descendant(
      of: face,
      matching: find.byWidgetPredicate(
        (w) => const {
          '_Bars',
          '_Battery',
          '_Value',
          'CustomPaint',
        }.contains('${w.runtimeType}'),
      ),
    );
    for (final style in StatusPillStyle.values) {
      for (final layout in [
        style.defaults,
        const StatusPillLayout(),
        const StatusPillLayout(batteryFirst: false, idBytes: 3),
        const StatusPillLayout(hidden: {StatusPillItem.batteryNumber}),
        const StatusPillLayout(hidden: {StatusPillItem.repeaterId}),
      ]) {
        for (final scale in [1.0, 1.3]) {
          final reason = '${style.name} ${layout.toJson()} $scale';
          await pumpFace(tester, style, layout, scale: scale);
          final pill = tester.getRect(face);
          final circles =
              style == StatusPillStyle.circle ||
              style == StatusPillStyle.twoCircles;
          expect(pill.height, circles ? 40 : 44, reason: reason);
          if (circles) continue;
          expect(
            find.byWidgetPredicate(
              (w) =>
                  w is Container &&
                  w.decoration is BoxDecoration &&
                  (w.decoration! as BoxDecoration).borderRadius ==
                      BorderRadius.circular(22),
            ),
            findsOneWidget,
            reason: reason,
          );
          final ink = [
            for (final e in contents.evaluate())
              tester.getRect(find.byWidget(e.widget)),
          ].reduce((a, b) => a.expandToInclude(b));
          expect(
            ink.top - pill.top,
            closeTo(pill.bottom - ink.bottom, 0.01),
            reason: reason,
          );
          expect(ink.top - pill.top, greaterThanOrEqualTo(4), reason: reason);
          expect(ink.left - pill.left, closeTo(14, 0.01), reason: reason);
          expect(pill.right - ink.right, closeTo(14, 0.01), reason: reason);
        }
      }
    }
  });

  testWidgets('the lines of Classic match across its parts', (tester) async {
    await pumpFace(tester, StatusPillStyle.classic, const StatusPillLayout());
    double y(String text) => tester.getCenter(find.text(text)).dy;
    expect(y('84%'), y('7F02'));
    expect(y('12s'), y('7F02'));
  });

  testWidgets('Classic leaves out details before it shrinks', (tester) async {
    Future<double> width(double max, {required bool time, more = false}) async {
      await pumpFace(
        tester,
        StatusPillStyle.classic,
        const StatusPillLayout(),
        maxWidth: max,
      );
      expect(find.text('12s'), time ? findsOneWidget : findsNothing);
      expect(find.text('+2'), more ? findsOneWidget : findsNothing);
      return tester.getSize(find.byType(StatusPillFace)).width;
    }

    final full = await width(double.infinity, time: true, more: true);
    expect(await width(full, time: true, more: true), full);
    final noMore = await width(full - 1, time: true);
    expect(noMore, lessThan(full));
    expect(await width(noMore - 1, time: false), lessThan(noMore));
  });

  testWidgets('the dot sits on the side of the signal', (tester) async {
    for (final style in [
      StatusPillStyle.simple,
      StatusPillStyle.graph,
      StatusPillStyle.classic,
    ]) {
      for (final batteryFirst in [true, false]) {
        await pumpFace(
          tester,
          style,
          style.defaults.copyWith(batteryFirst: batteryFirst),
        );
        final dot = tester.getCenter(find.byType(AirActivityDot)).dx;
        final middle = tester.getCenter(find.byType(StatusPillFace)).dx;
        expect(dot > middle, batteryFirst, reason: style.name);
      }
    }
  });

  testWidgets('Circle puts the first part on top', (tester) async {
    for (final batteryFirst in [true, false]) {
      await pumpFace(
        tester,
        StatusPillStyle.circle,
        StatusPillLayout(batteryFirst: batteryFirst),
      );
      final battery = tester.getCenter(find.text('84%')).dy;
      expect(battery < tester.getCenter(find.text('7F02')).dy, batteryFirst);
    }
  });

  testWidgets('Circle can have its text on the left', (tester) async {
    for (final textLeft in [false, true]) {
      await pumpFace(
        tester,
        StatusPillStyle.circle,
        StatusPillLayout(textLeft: textLeft),
      );
      final dot = tester.getCenter(find.byType(AirActivityDot)).dx;
      expect(tester.getCenter(find.text('84%')).dx < dot, textLeft);
      // The lines line up on the circle's side.
      final (battery, id) = (
        tester.getRect(find.text('84%')),
        tester.getRect(find.text('7F02')),
      );
      expect(
        textLeft ? battery.right - id.right : battery.left - id.left,
        closeTo(0, 0.5),
      );
    }
  });

  testWidgets('Graph keeps its bars without the dot', (tester) async {
    for (final shown in [true, false]) {
      await pumpFace(
        tester,
        StatusPillStyle.graph,
        StatusPillStyle.graph.defaults.withShown(
          StatusPillItem.activity,
          shown,
        ),
      );
      expect(
        find.byType(AirActivityDot),
        shown ? findsOneWidget : findsNothing,
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is CustomPaint && '${w.painter.runtimeType}' == '_LivePainter',
        ),
        findsOneWidget,
      );
    }
  });

  testWidgets('Classic moves the time up only for a long second line', (
    tester,
  ) async {
    for (final (bytes, id, repeaters, up) in [
      (3, '7F02B1', 3, true),
      (3, '7F02B1', 1, false),
      (3, 'F1', 3, false),
      (2, '7F02B1', 3, false),
    ]) {
      await pumpFace(
        tester,
        StatusPillStyle.classic,
        StatusPillLayout(idBytes: bytes),
        id: id,
        repeaters: repeaters,
      );
      final time = tester.getCenter(find.text('12s')).dy;
      final dB = tester.getCenter(find.text('7.5dB')).dy;
      expect((time - dB).abs() < 2, up, reason: '$bytes $id $repeaters');
    }
  });

  testWidgets('shows the best of the repeaters heard, as they are heard', (
    tester,
  ) async {
    final live = _LiveConnector();
    addTearDown(live.dispose);
    await settings.setStatusPillStyle(StatusPillStyle.classic);
    await pump(tester, width: 600, live: live);
    expect(find.text('—'), findsOneWidget);
    final now = DateTime.now();
    live.heardRepeaters.record(
      idHex: 'AA',
      snr: -5,
      now: now.subtract(const Duration(minutes: 3)),
    );
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('-5.0dB'), findsOneWidget);
    expect(find.text('3m'), findsOneWidget);
    expect(find.textContaining('+'), findsNothing);
    live.heardRepeaters.record(
      idHex: 'BB11',
      snr: 6,
      now: now.subtract(const Duration(minutes: 2)),
    );
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('6.0dB'), findsOneWidget);
    expect(find.text('BB11'), findsOneWidget);
    expect(find.text('2m'), findsOneWidget);
    expect(find.text('+1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Simple keeps to the best repeater as packets are heard', (
    tester,
  ) async {
    final live = _LiveConnector();
    addTearDown(live.dispose);
    await pump(tester, live: live);
    double? shown() => tester.widget<StatusPillFace>(faces).data.snr;
    expect(shown(), isNull);
    live.heardRepeaters.record(
      idHex: 'AA',
      snr: 6,
      now: DateTime.now().subtract(const Duration(minutes: 3)),
    );
    await tester.pump(const Duration(seconds: 6));
    expect(shown(), 6);
    live.heardRepeaters.record(idHex: 'BB', snr: -5);
    await tester.pump(const Duration(seconds: 6));
    expect(shown(), 6);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Graph redraws every 3 seconds, not under another page', (
    tester,
  ) async {
    await settings.setStatusPillStyle(StatusPillStyle.graph);
    await pump(tester);
    double? shown() => tester
        .widget<StatusPillFace>(
          find.descendant(
            of: find.byType(StatusPill, skipOffstage: false),
            matching: find.byType(StatusPillFace, skipOffstage: false),
          ),
        )
        .data
        .snr;
    connector.snr = 3;
    await tester.pump(const Duration(seconds: 3));
    expect(shown(), 3);
    await openSettings(tester);
    connector.snr = 2;
    await tester.pump(const Duration(seconds: 6));
    expect(shown(), 3);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('only a very narrow title leaves out the signal', (tester) async {
    for (final (width, signal) in [(109.0, false), (110.0, true)]) {
      await pump(tester, titleWidth: width);
      expect(byName('_Battery'), findsOneWidget);
      expect(byName('_Bars'), signal ? findsOneWidget : findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
    for (final (width, pill) in [(59.0, false), (60.0, true)]) {
      await pump(tester, titleWidth: width);
      expect(find.byType(StatusPill), pill ? findsOneWidget : findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a battery that was not read yet is left out', (tester) async {
    connector.percent = null;
    await pump(tester);
    expect(byName('_Battery'), findsNothing);
    expect(byName('_Bars'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the battery fills with its level and turns red at 15%', (
    tester,
  ) async {
    for (final (percent, low) in [(16, false), (15, true)]) {
      await pumpFace(
        tester,
        StatusPillStyle.classic,
        const StatusPillLayout(),
        percent: percent,
      );
      final fill = tester.widget<FractionallySizedBox>(
        find.byType(FractionallySizedBox),
      );
      expect(fill.heightFactor, 0.2);
      expect(
        tester.widget<Text>(find.text('$percent%')).style!.color ==
            MeshTheme.dark().colorScheme.onSurface,
        !low,
      );
    }
    await pumpFace(tester, StatusPillStyle.simple, const StatusPillLayout());
    expect(
      tester
          .widget<FractionallySizedBox>(find.byType(FractionallySizedBox))
          .heightFactor,
      0.84,
    );
  });

  testWidgets('the circles show the battery level and the activity', (
    tester,
  ) async {
    Iterable<CircularProgressIndicator> rings() =>
        tester.widgetList<CircularProgressIndicator>(
          find.byType(CircularProgressIndicator),
        );
    await settings.setStatusPillStyle(StatusPillStyle.circle);
    await pump(tester);
    expect(rings().single.value, 0.84);
    await settings.setStatusPillStyle(StatusPillStyle.twoCircles);
    await tester.pump();
    expect(rings().map((r) => r.value), [0.84, 0]);
    final primary = MeshTheme.dark().colorScheme.primary;
    expect(rings().last.backgroundColor, isNot(primary));
    // The switch for the activity works while the pill is showing.
    for (final shown in [false, true]) {
      await settings.setStatusPillLayout(
        StatusPillStyle.twoCircles.defaults.withShown(
          StatusPillItem.activity,
          shown,
        ),
      );
      await tester.pump();
      connector.radioActivity.value++;
      await tester.pump();
      expect(rings().last.backgroundColor == primary, shown);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the dot needs no radio stats and rests in the background', (
    tester,
  ) async {
    connector.stats = false;
    await pump(tester);
    Color color() => tester
        .widget<PulseDot>(
          find.descendant(
            of: find.byType(AirActivityDot),
            matching: find.byType(PulseDot),
          ),
        )
        .color;
    final primary = MeshTheme.dark().colorScheme.primary;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    connector.radioActivity.value++;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    expect(color(), isNot(primary));
    connector.radioActivity.value++;
    await tester.pump();
    expect(color(), primary);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Graph draws the newest packets at the end', (tester) async {
    await pumpFace(
      tester,
      StatusPillStyle.graph,
      StatusPillStyle.graph.defaults,
      packets: [100, 200],
    );
    final bars = <RRect>[];
    expect(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && '${w.painter.runtimeType}' == '_LivePainter',
      ),
      paints..everything((method, arguments) {
        if (method == #drawRRect) bars.add(arguments.first as RRect);
        return true;
      }),
    );
    expect(bars.last.left, greaterThan(bars.first.left));
    expect(bars.last.height, 6);
    expect(bars.take(bars.length - 1).map((b) => b.height), everyElement(2));
  });

  testWidgets('screen readers get what the pill shows', (tester) async {
    final semantics = tester.ensureSemantics();
    String value() =>
        tester.getSemantics(find.bySemanticsLabel('Radio status')).value;
    await pump(tester);
    expect(value(), 'Battery 84%, Signal 7.5 dB');
    expect(find.byTooltip('Radio status'), findsOneWidget);
    await settings.setStatusPillStyle(StatusPillStyle.classic);
    connector.snr = null;
    await tester.pump();
    expect(value(), 'Battery 84%, Repeaters: None in the last 30\u00a0min');
    connector.snr = 7.5;
    await tester.pump(const Duration(seconds: 3));
    expect(value(), 'Battery 84%, Signal 7.5 dB, F1');
    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the preview fills in what the radio has not reported', (
    tester,
  ) async {
    const note = 'Sample values until the radio reports its own';
    await settings.setStatusPillStyle(StatusPillStyle.classic);
    await pump(tester);
    await openSettings(tester);
    expect(find.text(note), findsNothing);
    expect(find.text('F1'), findsWidgets);
    // Only the preview blinks, not the rows.
    expect(
      tester
          .widgetList<AirActivityDot>(find.byType(AirActivityDot))
          .where((dot) => dot.activity != null),
      hasLength(1),
    );
    await tester.pumpWidget(const SizedBox());

    connector.snr = null;
    await pump(tester);
    await openSettings(tester);
    expect(find.text(note), findsOneWidget);
    expect(find.text('A3C4'), findsWidgets);
    expect(find.text('84%'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the choice is there after a restart', (tester) async {
    await settings.setStatusPillStyle(StatusPillStyle.graph);
    await settings.setStatusPillLayout(const StatusPillLayout(idBytes: 3));
    final restarted = AppSettingsService();
    await restarted.loadSettings();
    expect(restarted.settings.statusPillStyle, StatusPillStyle.graph);
    expect(
      restarted.settings.statusPillLayoutOf(StatusPillStyle.graph).idBytes,
      3,
    );
  });
}
