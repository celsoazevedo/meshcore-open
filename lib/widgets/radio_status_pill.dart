import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../connector/meshcore_connector.dart';
import '../l10n/app_localizations.dart';
import '../l10n/l10n.dart';
import '../models/app_settings.dart';
import '../services/app_settings_service.dart';
import '../theme/mesh_theme.dart';
import 'mesh_nav_tile.dart';
import 'mesh_ui.dart';
import 'radio_stats_entry.dart';
import 'signal_ui.dart';
import 'snr_indicator.dart';

/// Below this percentage the battery turns red.
const int _lowBatteryPercent = 20;

List<DirectRepeater> _rankedRepeaters(MeshCoreConnector connector) =>
    List.of(connector.directRepeaters)
      ..sort((a, b) => b.ranking.compareTo(a.ranking));

/// Signal, battery and activity of the connected radio in one pill. A tap
/// opens [showRadioStatusSheet].
class RadioStatusPill extends StatelessWidget {
  /// Leaves out the signal and the activity dot, for narrow bars.
  final bool batteryOnly;

  const RadioStatusPill({super.key, this.batteryOnly = false});

  @override
  Widget build(BuildContext context) {
    final connector = context.watch<MeshCoreConnector>();
    final style = context.select<AppSettingsService, BatteryStyle>(
      (s) => s.settings.batteryStyle,
    );
    final percent = connector.batteryPercent;
    final best = _rankedRepeaters(connector).firstOrNull;
    if (batteryOnly && percent == null) return const SizedBox.shrink();

    return Semantics(
      button: true,
      label: context.l10n.radioStatus_title,
      value: [
        if (percent != null) context.l10n.common_percentValue(percent),
        if (best != null) '${best.snr.toStringAsFixed(1)} dB',
      ].join(', '),
      excludeSemantics: true,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => showRadioStatusSheet(context),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            widthFactor: 1,
            child: StatusPillFace(
              style: style,
              percent: percent,
              signalTier: snrTier(best?.snr, connector.currentSf),
              showSignal: !batteryOnly,
              dotBuilder: batteryOnly || !connector.supportsCompanionRadioStats
                  ? null
                  : (size) => RadioActivityDot(size: size),
            ),
          ),
        ),
      ),
    );
  }
}

/// The pill itself, drawn from plain values so settings can preview it.
class StatusPillFace extends StatelessWidget {
  final BatteryStyle style;

  /// Null while the radio has not reported its battery.
  final int? percent;

  /// From [snrTier]; null lights no bars.
  final int? signalTier;
  final bool showSignal;

  /// Builds the activity dot at the given size; null for a radio without one.
  final Widget Function(double size)? dotBuilder;

  const StatusPillFace({
    super.key,
    required this.style,
    required this.percent,
    required this.signalTier,
    this.showSignal = true,
    this.dotBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background = scheme.surfaceContainerHigh;
    final percent = this.percent?.clamp(0, 100);
    final low = percent != null && percent < _lowBatteryPercent;
    final alert = readableAccent(MeshPalette.alert, background);
    final level = (percent ?? 0) / 100;
    final tier = signalTier;

    final battery = percent == null
        ? null
        : switch (style) {
            BatteryStyle.wide => _WideBattery(percent: percent, low: low),
            BatteryStyle.upright => _UprightBattery(
              level: level,
              color: low ? alert : scheme.onSurface,
              outline: low ? alert : scheme.onSurfaceVariant,
            ),
            BatteryStyle.number => _NumberBattery(
              percent: percent,
              color: low ? alert : scheme.onSurface,
            ),
            BatteryStyle.ring => _BatteryRing(
              size: 27,
              level: level,
              color: low ? alert : scheme.onSurface,
              child: Text(
                '$percent',
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: percent == 100 ? 9.5 : 11,
                  height: 1,
                  fontWeight: FontWeight.w700,
                  color: low ? alert : scheme.onSurface,
                ),
              ),
            ),
            BatteryStyle.dotRing => _BatteryRing(
              size: 21,
              level: level,
              color: low ? alert : scheme.onSurface,
              child: dotBuilder?.call(8),
            ),
            BatteryStyle.filledPill => null,
          };
    final filled = style == BatteryStyle.filledPill && percent != null;
    final fill = low ? MeshPalette.alert : scheme.onSurface;
    final dot = style == BatteryStyle.dotRing && percent != null
        ? null
        : dotBuilder?.call(9);

    final parts = [
      if (showSignal)
        // SignalBars pads each bar on the right; the last one is trimmed.
        Transform.translate(
          offset: const Offset(1, 0),
          child: SignalBars(
            snr: null,
            height: 15,
            bars: tier == null ? 0 : math.max(1, 4 - tier),
            color: tier == null
                ? null
                : readableAccent(
                    signalUiForStrengthTier(tier).color,
                    background,
                    minContrast: 3,
                  ),
          ),
        ),
      ?battery,
      ?dot,
    ];

    return Container(
      height: 36,
      constraints: const BoxConstraints(minWidth: 44),
      padding: const EdgeInsets.symmetric(horizontal: 13),
      decoration: ShapeDecoration(
        shape: StadiumBorder(
          side: filled
              ? BorderSide(
                  width: 1.5,
                  color: low ? alert : Color.lerp(background, fill, 0.55)!,
                )
              : BorderSide.none,
        ),
        color: filled ? null : background,
        gradient: filled
            ? LinearGradient(
                stops: [level, level],
                colors: [
                  Color.lerp(background, fill, low ? 0.6 : 0.25)!,
                  background,
                ],
              )
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final (i, part) in parts.indexed) ...[
            if (i > 0) const SizedBox(width: 11),
            part,
          ],
        ],
      ),
    );
  }
}

class _WideBattery extends StatelessWidget {
  final int percent;
  final bool low;

  const _WideBattery({required this.percent, required this.low});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background = scheme.surfaceContainerHigh;
    final fill = low
        ? Color.lerp(background, MeshPalette.alert, 0.6)!
        : Color.lerp(background, scheme.onSurface, 0.28)!;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 32,
          height: 17,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(5),
            gradient: LinearGradient(
              stops: [percent / 100, percent / 100],
              colors: [fill, Color.lerp(background, scheme.onSurface, 0.1)!],
            ),
          ),
          child: Text(
            '$percent',
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontSize: 12,
              height: 1,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
        ),
        Container(
          width: 2,
          height: 7,
          margin: const EdgeInsets.only(left: 1),
          decoration: BoxDecoration(
            color: scheme.outline,
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(2),
            ),
          ),
        ),
      ],
    );
  }
}

class _UprightBattery extends StatelessWidget {
  final double level;
  final Color color;
  final Color outline;

  const _UprightBattery({
    required this.level,
    required this.color,
    required this.outline,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 5,
          height: 2,
          decoration: BoxDecoration(
            color: outline,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(1.5),
            ),
          ),
        ),
        Container(
          width: 12,
          height: 18,
          padding: const EdgeInsets.all(1),
          decoration: BoxDecoration(
            border: Border.all(color: outline, width: 1.5),
            borderRadius: BorderRadius.circular(3.5),
          ),
          alignment: Alignment.bottomCenter,
          child: Container(
            // 13 high inside the outline; a nearly empty battery keeps a line.
            height: math.max(2, 13 * level),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
        ),
      ],
    );
  }
}

class _NumberBattery extends StatelessWidget {
  final int percent;
  final Color color;

  const _NumberBattery({required this.percent, required this.color});

  @override
  Widget build(BuildContext context) {
    return Text(
      context.l10n.common_percentValue(percent),
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
      style: TextStyle(
        fontSize: 14,
        height: 1,
        fontWeight: FontWeight.w600,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: color,
      ),
    );
  }
}

class _BatteryRing extends StatelessWidget {
  final double size;
  final double level;
  final Color color;
  final Widget? child;

  const _BatteryRing({
    required this.size,
    required this.level,
    required this.color,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _RingPainter(
          level: level,
          color: color,
          track: Theme.of(context).colorScheme.outlineVariant,
        ),
        child: Center(child: child),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double level;
  final Color color;
  final Color track;

  const _RingPainter({
    required this.level,
    required this.color,
    required this.track,
  });

  static const double _stroke = 2.5;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(_stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke;
    canvas.drawArc(rect, 0, 2 * math.pi, false, paint..color = track);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * level,
      false,
      paint..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.level != level || old.color != color || old.track != track;
}

/// Everything behind the pill: battery percentage and voltage, best signal,
/// the repeaters heard directly and the way to Radio Stats.
void showRadioStatusSheet(BuildContext context) {
  showMeshSheet<void>(
    context,
    builder: (sheetContext) {
      final l10n = sheetContext.l10n;
      final connector = sheetContext.watch<MeshCoreConnector>();
      final percent = connector.batteryPercent;
      final millivolts = connector.batteryMillivolts;
      final repeaters = _rankedRepeaters(connector);
      final best = repeaters.firstOrNull;
      final bestTier = snrTier(best?.snr, connector.currentSf);
      final bestName = best == null
          ? null
          : contactForDirectRepeater(connector, best)?.name ??
                best.pubkeyPrefixHex;

      return SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BottomSheetHeader(
              title: connector.selfName ?? l10n.radioStatus_title,
              subtitle: connector.isConnected
                  ? l10n.common_connected
                  : l10n.appBar_offline,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: StatTile(
                        icon: Icons.battery_full,
                        label: millivolts == null
                            ? l10n.radioStatus_battery
                            : '${(millivolts / 1000).toStringAsFixed(2)} V',
                        value: percent == null
                            ? l10n.common_notAvailable
                            : l10n.common_percentValue(percent),
                        color: percent != null && percent < _lowBatteryPercent
                            ? MeshPalette.alert
                            : null,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: StatTile(
                        icon: Icons.signal_cellular_alt,
                        label: best == null
                            ? l10n.radioStatus_bestSignal
                            : '$bestName, ${formatShortAge(best.lastUpdated)}',
                        value: best == null
                            ? l10n.common_notAvailable
                            : best.snr.toStringAsFixed(1),
                        unit: best == null ? null : 'dB',
                        color: bestTier == null
                            ? null
                            : signalUiForStrengthTier(bestTier).color,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SectionHeader(
              l10n.snrIndicator_nearByRepeaters,
              description: repeaters.isEmpty
                  ? l10n.radioStatus_noRepeaters
                  : null,
            ),
            for (final repeater in repeaters)
              Builder(
                builder: (tileContext) {
                  final contact = contactForDirectRepeater(connector, repeater);
                  return NearbyRepeaterTile(
                    repeater: repeater,
                    contact: contact,
                    onTap: () {
                      Navigator.pop(sheetContext);
                      showDirectRepeaterSheet(context, repeater, contact);
                    },
                  );
                },
              ),
            if (connector.isConnected &&
                connector.supportsCompanionRadioStats) ...[
              const SizedBox(height: 8),
              const Divider(height: 1),
              MeshNavTile(
                icon: Icons.insights,
                title: l10n.radioStats_settingsTile,
                onTap: () {
                  Navigator.pop(sheetContext);
                  pushCompanionRadioStatsScreen(context);
                },
              ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}

String batteryStyleLabel(AppLocalizations l10n, BatteryStyle style) =>
    switch (style) {
      BatteryStyle.wide => l10n.batteryStyle_wide,
      BatteryStyle.upright => l10n.batteryStyle_upright,
      BatteryStyle.number => l10n.batteryStyle_number,
      BatteryStyle.ring => l10n.batteryStyle_ring,
      BatteryStyle.dotRing => l10n.batteryStyle_dotRing,
      BatteryStyle.filledPill => l10n.batteryStyle_filledPill,
    };

/// Picks the [BatteryStyle], with each one drawn. Stays open so the styles
/// can be compared.
void showBatteryStyleSheet(BuildContext context) {
  showMeshSheet<void>(
    context,
    builder: (sheetContext) {
      final l10n = sheetContext.l10n;
      final settings = sheetContext.watch<AppSettingsService>();
      return SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BottomSheetHeader(
              title: l10n.appSettings_batteryStyle,
              subtitle: l10n.appSettings_batteryStyleSubtitle,
            ),
            for (final style in BatteryStyle.values)
              Stack(
                alignment: AlignmentDirectional.centerEnd,
                children: [
                  MeshSheetOption(
                    label: batteryStyleLabel(l10n, style),
                    selected: settings.settings.batteryStyle == style,
                    onTap: () => settings.setBatteryStyle(style),
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 20),
                    child: IgnorePointer(
                      child: ExcludeSemantics(
                        child: StatusPillFace(
                          style: style,
                          percent: 84,
                          signalTier: 0,
                          dotBuilder: (size) =>
                              AirActivityDot(active: false, size: size),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}
