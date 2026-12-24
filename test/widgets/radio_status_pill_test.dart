import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:meshcore_open/connector/meshcore_connector.dart';
import 'package:meshcore_open/l10n/app_localizations.dart';
import 'package:meshcore_open/models/app_settings.dart';
import 'package:meshcore_open/services/app_settings_service.dart';
import 'package:meshcore_open/storage/prefs_manager.dart';
import 'package:meshcore_open/theme/mesh_theme.dart';
import 'package:meshcore_open/widgets/app_bar.dart';
import 'package:meshcore_open/widgets/mesh_ui.dart';
import 'package:meshcore_open/widgets/radio_stats_entry.dart';
import 'package:meshcore_open/widgets/radio_status_pill.dart';

class _Connector extends MeshCoreConnector {
  int? percent = 84;
  bool stats = true;

  @override
  bool get isConnected => true;
  @override
  String? get selfName => 'Backpack Node';
  @override
  int? get batteryPercent => percent;
  @override
  int? get batteryMillivolts => percent == null ? null : 3980;
  @override
  int? get currentSf => 8;
  @override
  bool get supportsCompanionRadioStats => stats;
  @override
  void acquireRadioStatsPolling() {}
  @override
  void releaseRadioStatsPolling() {}

  @override
  List<DirectRepeater> get directRepeaters => [
    DirectRepeater(pubkeyPrefix: [0x7F], pathHashWidth: 1, snr: -9),
    DirectRepeater(pubkeyPrefix: [0xF1], pathHashWidth: 1, snr: 7.5),
  ];
}

void main() {
  late _Connector connector;
  late AppSettingsService settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PrefsManager.reset();
    await PrefsManager.initialize();
    connector = _Connector();
    settings = AppSettingsService();
  });
  tearDown(() => connector.dispose());

  Future<void> pump(WidgetTester tester, {double width = 360}) async {
    tester.view.physicalSize = Size(width, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<MeshCoreConnector>.value(value: connector),
          ChangeNotifierProvider.value(value: settings),
        ],
        child: MaterialApp(
          theme: MeshTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(appBar: AppBar(title: const AppBarTitle('Channels'))),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('every style shows the device name and fits 320dp', (
    tester,
  ) async {
    final widths = <BatteryStyle, double>{};
    for (final style in BatteryStyle.values) {
      await settings.setBatteryStyle(style);
      await pump(tester, width: 320);
      expect(find.text('Backpack Node'), findsOneWidget, reason: style.name);
      expect(find.byType(RadioActivityDot), findsOneWidget, reason: style.name);
      expect(tester.takeException(), isNull, reason: style.name);
      widths[style] = tester.getSize(find.byType(StatusPillFace)).width;
    }
    for (final style in [
      BatteryStyle.upright,
      BatteryStyle.dotRing,
      BatteryStyle.filledPill,
    ]) {
      expect(widths[style], lessThan(widths[BatteryStyle.wide]! - 20));
    }
  });

  testWidgets('signal bars follow the best repeater', (tester) async {
    await pump(tester);
    expect(tester.widget<SignalBars>(find.byType(SignalBars)).bars, 4);
  });

  testWidgets('a radio without battery or stats still shows its signal', (
    tester,
  ) async {
    connector
      ..percent = null
      ..stats = false;
    for (final style in BatteryStyle.values) {
      await settings.setBatteryStyle(style);
      await pump(tester);
      expect(find.byType(SignalBars), findsOneWidget, reason: style.name);
      expect(find.byType(RadioActivityDot), findsNothing, reason: style.name);
    }
  });

  testWidgets('a tap opens the battery, voltage and repeaters', (tester) async {
    await pump(tester);
    await tester.tap(find.byType(RadioStatusPill));
    await tester.pumpAndSettle();
    expect(find.text('84%'), findsOneWidget);
    expect(find.text('3.98 V'), findsOneWidget);
    expect(find.text('Radio Stats'), findsOneWidget);
    final f1 = tester.getTopLeft(find.text('F1').last).dy;
    final f7 = tester.getTopLeft(find.text('7F').last).dy;
    expect(f1, lessThan(f7));
  });

  test('the style is saved', () {
    final saved = AppSettings(batteryStyle: BatteryStyle.dotRing).toJson();
    expect(AppSettings.fromJson(saved).batteryStyle, BatteryStyle.dotRing);
    expect(AppSettings.fromJson({}).batteryStyle, BatteryStyle.upright);
  });
}
