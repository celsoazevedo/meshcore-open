import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:meshcore_open/connector/meshcore_connector.dart';
import 'package:meshcore_open/l10n/app_localizations.dart';
import 'package:meshcore_open/widgets/app_bar.dart';
import 'package:meshcore_open/widgets/radio_stats_entry.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));

class _Connector extends MeshCoreConnector {
  @override
  bool get isConnected => true;

  @override
  MeshCoreConnectionState get state => MeshCoreConnectionState.connected;

  @override
  bool get supportsCompanionRadioStats => true;

  @override
  void setPollingInterval(int seconds) {}

  @override
  int? get batteryMillivolts => 4100;

  @override
  int? get batteryPercent => 100;

  @override
  int? get currentSf => 10;
}

Widget _app(_Connector connector) =>
    ChangeNotifierProvider<MeshCoreConnector>.value(
      value: connector,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          appBar: AppBar(
            title: const AppBarTitle('Channels'),
            actions: const [RadioStatsIconButton()],
          ),
        ),
      ),
    );

void main() {
  late _Connector connector;
  setUp(() => connector = _Connector());
  tearDown(() => connector.dispose());

  testWidgets('the stats dot has a full tap target and a tooltip', (
    tester,
  ) async {
    await tester.pumpWidget(_app(connector));
    final target = find.descendant(
      of: find.byType(RadioStatsIconButton),
      matching: find.byType(InkWell),
    );
    expect(tester.getSize(target), const Size(48, 48));
    expect(find.byTooltip(_l10n.radioStats_tooltip), findsOneWidget);
  });

  testWidgets('the stats page says what the dot means', (tester) async {
    await tester.pumpWidget(_app(connector));
    await tester.tap(find.byTooltip(_l10n.radioStats_tooltip));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining(_l10n.radioStats_dotHint), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
