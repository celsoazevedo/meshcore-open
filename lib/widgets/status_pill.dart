import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../connector/meshcore_connector.dart';
import '../l10n/app_localizations.dart';
import '../l10n/l10n.dart';
import '../models/app_settings.dart';
import '../models/heard_repeaters.dart';
import '../services/app_settings_service.dart';
import '../theme/mesh_theme.dart';
import 'mesh_ui.dart';
import 'radio_stats_entry.dart';
import 'status_panel.dart';

/// The battery turns red at this percentage.
const int lowBatteryPercent = 15;

/// What a status pill shows.
class StatusPillData {
  /// Null while the radio has not reported its battery.
  final int? percent;

  /// Null while no repeater was heard.
  final double? snr;
  final int? spreadingFactor;

  /// Blinks the dot when it changes; null for sample values.
  final ValueListenable<int>? activity;

  /// How long ago each packet of the last minute was heard, in milliseconds.
  final List<int> packets;

  /// ID of the repeater [snr] belongs to.
  final String? repeaterId;
  final Duration? heardAgo;
  final int repeaters;

  const StatusPillData({
    required this.percent,
    required this.snr,
    required this.spreadingFactor,
    this.activity,
    this.packets = const [],
    this.repeaterId,
    this.heardAgo,
    this.repeaters = 0,
  });

  factory StatusPillData.of(MeshCoreConnector connector) {
    final repeaters = connector.directRepeaters
      ..sort((a, b) => b.ranking.compareTo(a.ranking));
    final best = repeaters.firstOrNull;
    final now = DateTime.now();
    return StatusPillData(
      percent: connector.batteryPercent?.clamp(0, 100),
      snr: best?.snr,
      spreadingFactor: connector.currentSf,
      activity: connector.radioActivity,
      packets: [
        for (final packet in connector.radioStatsHistory.recentRssi)
          if (now.difference(packet.at).inMilliseconds case final age
              when age >= 0 && age < 60000)
            age,
      ],
      repeaterId: best?.pubkeyPrefixHex,
      heardAgo: best == null ? null : now.difference(best.lastUpdated),
      repeaters: repeaters.length,
    );
  }

  int? get tier => MeshTheme.snrTier(snr, spreadingFactor);

  bool get low => percent != null && percent! <= lowBatteryPercent;

  /// Since the repeater was last heard, at most [HeardRepeaters.window].
  String? age(AppLocalizations l10n) => switch (heardAgo) {
    null => null,
    final ago when ago.inMinutes < 1 => l10n.deviceInfo_durationSeconds(
      ago.inSeconds,
    ),
    final ago => l10n.channels_timeMinutes(ago.inMinutes),
  };
}

/// Signal, battery and activity of the connected radio, in the design chosen
/// in the settings.
class StatusPill extends StatefulWidget {
  /// Battery only, for narrow bars.
  final bool compact;

  const StatusPill({super.key, this.compact = false});

  @override
  State<StatusPill> createState() => _StatusPillState();
}

class _StatusPillState extends State<StatusPill> {
  late StatusPillStyle _style;
  late StatusPillLayout _layout;
  Timer? _ticker;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings =
        context.watch<AppSettingsService?>()?.settings ?? AppSettings();
    _style = settings.statusPillStyle;
    _layout = settings.statusPillLayoutOf(_style);
    // Keeps the live chart and the last heard time moving, but not on a
    // hidden tab or a covered page.
    final ticks =
        _style == StatusPillStyle.graph ||
        _style == StatusPillStyle.classic &&
            _layout.shows(StatusPillItem.signal);
    if (ticks && TickerMode.valuesOf(context).enabled) {
      _ticker ??= Timer.periodic(
        const Duration(seconds: 3),
        (_) => setState(() {}),
      );
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connector = context.watch<MeshCoreConnector>();
    return ListenableBuilder(
      listenable: connector.heardRepeaters,
      builder: (context, _) {
        final l10n = context.l10n;
        final data = StatusPillData.of(connector);
        final classic = _style == StatusPillStyle.classic;
        void open() => showStatusPanel(context);
        return Semantics(
          // Keeps it apart from the page title.
          container: true,
          button: true,
          onTap: open,
          label: l10n.statusPill_label,
          value: [
            if (data.percent case final percent?)
              '${l10n.settings_infoBattery} '
                  '${l10n.common_percentValue(percent)}',
            if (data.snr case final snr?)
              '${l10n.deviceInfo_signal} '
                  '${l10n.deviceInfo_db(snr.toStringAsFixed(1))}'
            else
              '${l10n.map_repeaters}: '
                  '${l10n.radioStats_noRepeatersIn(HeardRepeaters.window.inMinutes)}',
            if (data.repeaterId case final id?
                when _layout.shows(StatusPillItem.repeaterId))
              _layout.shortId(id),
            // Not the seconds, or it would be read again and again.
            if (classic && (data.heardAgo?.inMinutes ?? 0) > 0) ?data.age(l10n),
            if (classic && data.repeaters > 1)
              l10n.radioStats_moreRepeaters(data.repeaters - 1),
          ].join(', '),
          child: ExcludeSemantics(
            child: Tooltip(
              message: l10n.statusPill_label,
              // The pill is lower than a full tap target; taps beside it
              // count.
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: open,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: 48,
                    minWidth: 48,
                  ),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: StatusPillFace(
                      style: _style,
                      layout: _layout,
                      data: data,
                      compact: widget.compact,
                      onTap: open,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Every design is drawn with these sizes, so they only differ in what goes
/// where. Icons and text are as high as what you see of them, so equal boxes
/// give equal gaps to the edge.
const double _height = 44;

/// Circles are smaller: with their bright edge they look bigger than a pill.
const double _circleSize = 40;
const double _padding = 14;
const double _icon = 18;

/// Between an icon and its value, and between two parts.
const double _gap = 6;
const double _partGap = 12;

/// Between two lines.
const double _lineGap = 4;

/// Classic: the dots between values, and the room beside its line.
const double _dot = 3;
const double _dotGap = 5;
const double _lineSpace = 10;

/// The pill itself, drawn from plain values so the settings can preview it.
/// Without the room, Classic leaves out details first; then it shrinks.
class StatusPillFace extends StatelessWidget {
  final StatusPillStyle style;
  final StatusPillLayout layout;
  final StatusPillData data;
  final bool compact;

  /// Null in a preview.
  final VoidCallback? onTap;

  /// What the pill is on, for the gap around the dot; an app bar when null.
  final Color? behind;

  const StatusPillFace({
    super.key,
    required this.style,
    required this.layout,
    required this.data,
    this.compact = false,
    this.onTap,
    this.behind,
  });

  /// A battery that was not read yet is only drawn when nothing else is.
  bool get _hasBattery =>
      layout.shows(StatusPillItem.battery) &&
      (data.percent != null || !layout.shows(StatusPillItem.signal));

  /// In a narrow bar the signal is only shown without a battery.
  bool get _hasSignal =>
      layout.shows(StatusPillItem.signal) && !(compact && _hasBattery);
  bool get _hasActivity => layout.shows(StatusPillItem.activity);
  bool get _hasBatteryNumber =>
      data.percent != null && layout.shows(StatusPillItem.batteryNumber);

  /// The repeater ID as it is shown; null without one.
  String? get _id {
    final id = data.repeaterId;
    return id == null || !layout.shows(StatusPillItem.repeaterId)
        ? null
        : layout.shortId(id);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = _Ink(context.l10n, scheme, data);
    return LayoutBuilder(
      builder: (context, constraints) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Stack(
          children: [
            switch (style) {
              StatusPillStyle.circle => _circleAndText(ink),
              StatusPillStyle.twoCircles => _twoCircles(ink),
              StatusPillStyle.classic => _pill(
                ink,
                _classic(context, ink, constraints.maxWidth),
              ),
              StatusPillStyle.graph when !compact => _pill(ink, _graph(ink)),
              _ => _pill(ink, _parts(ink)),
            },
            // Over the pill, as its fill would hide a highlight behind it.
            if (onTap != null)
              Positioned.fill(
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    customBorder: switch (style) {
                      StatusPillStyle.circle => _CirclesBorder(
                        start: !layout.textLeft,
                        end: layout.textLeft,
                      ),
                      StatusPillStyle.twoCircles => const _CirclesBorder(),
                      _ => const StadiumBorder(),
                    },
                    // As soft as the icon buttons beside it.
                    overlayColor: WidgetStatePropertyAll(
                      scheme.onSurface.withValues(alpha: 0.1),
                    ),
                    onTap: onTap,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _pill(_Ink ink, Widget child) {
    final pill = Container(
      height: _height,
      constraints: const BoxConstraints(minWidth: _height),
      padding: const EdgeInsets.symmetric(horizontal: _padding),
      decoration: BoxDecoration(
        color: ink.background,
        borderRadius: BorderRadius.circular(_height / 2),
      ),
      child: child,
    );
    if (compact || !_hasActivity) return pill;
    // The dot sits on the corner next to the signal.
    final atStart = _hasSignal && _hasBattery && !layout.batteryFirst;
    return _withDot(ink, pill, top: true, atStart: atStart);
  }

  /// [child] with the activity dot on its round edge.
  Widget _withDot(
    _Ink ink,
    Widget child, {
    bool top = false,
    bool atStart = false,
  }) => Stack(
    children: [
      child,
      PositionedDirectional(
        top: top ? 0.5 : null,
        bottom: top ? null : 0,
        start: atStart ? 0.5 : null,
        end: atStart ? null : (top ? 0.5 : 0),
        child: Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: behind ?? ink.scheme.surface,
            shape: BoxShape.circle,
          ),
          child: AirActivityDot(activity: data.activity, size: 8),
        ),
      ),
    ],
  );

  /// The two parts in the chosen order, with [between] when both are there.
  List<Widget?> _ordered(Widget? signal, Widget? battery, [Widget? between]) {
    if (signal == null || battery == null) between = null;
    return layout.batteryFirst
        ? [battery, between, signal]
        : [signal, between, battery];
  }

  Widget _percent(_Ink ink) => _Value(ink.percent, color: ink.battery);

  Widget _idText(_Ink ink) => _Value(_id!, color: ink.scheme.onSurface);

  Widget _row(List<Widget?> parts, {double gap = _partGap}) => Row(
    mainAxisSize: MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.center,
    spacing: gap,
    children: [...parts.nonNulls],
  );

  Widget _stack(
    List<Widget?> lines, {
    double gap = _lineGap,
    CrossAxisAlignment align = CrossAxisAlignment.center,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: align,
    spacing: gap,
    children: [...lines.nonNulls],
  );

  /// The signal and the battery, each an icon and its value.
  Widget _parts(_Ink ink) => _row(
    _ordered(
      _hasSignal
          ? _row([_Bars(ink), if (_id != null) _idText(ink)], gap: _gap)
          : null,
      _hasBattery
          ? _row([
              _Battery(ink),
              if (_hasBatteryNumber) _percent(ink),
            ], gap: _gap)
          : null,
    ),
  );

  Widget _graph(_Ink ink) => ConstrainedBox(
    constraints: const BoxConstraints(minWidth: 44),
    child: IntrinsicWidth(
      child: _stack([
        _parts(ink),
        SizedBox(height: 9, child: CustomPaint(painter: _LivePainter(ink))),
      ], align: CrossAxisAlignment.stretch),
    ),
  );

  Widget _circleAndText(_Ink ink) {
    final ring = _Ring(ink, child: _Bars(ink));
    final circle = _hasActivity ? _withDot(ink, ring) : ring;
    final text = _stack(
      _ordered(
        _id == null ? null : _idText(ink),
        _hasBatteryNumber ? _percent(ink) : null,
      ),
      gap: _gap,
      align: layout.textLeft
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
    );
    if (compact || _id == null && !_hasBatteryNumber) return circle;
    return _row(layout.textLeft ? [text, circle] : [circle, text], gap: _gap);
  }

  Widget _twoCircles(_Ink ink) => _row(
    _ordered(
      _hasSignal
          ? AirActivityDot(
              activity: _hasActivity ? data.activity : null,
              builder: (on) => _Ring(
                ink,
                edge: on ? ink.scheme.primary : ink.track,
                child: _Bars(ink),
              ),
            )
          : null,
      _hasBattery
          ? _Ring(
              ink,
              child: _hasBatteryNumber
                  ? _Value(
                      // "100 %" has to fit in the ring.
                      ink.percent.replaceAll(RegExp(r'\s'), ''),
                      color: ink.battery,
                      size: data.percent == 100 ? 11 : 13,
                      scaler: TextScaler.noScaling,
                    )
                  : _Battery(ink),
            )
          : null,
    ),
    gap: _gap,
  );

  /// What the app bar showed before the pill: the signal in dB, the repeater,
  /// when it was last heard and how many more there are.
  Widget _classic(BuildContext context, _Ink ink, double maxWidth) {
    double width(String text) => _Value.widthOf(context, text);
    final batteryWidth = math.max(
      _Battery.width,
      _hasBatteryNumber ? width(ink.percent) : 0,
    );
    final room =
        maxWidth -
        2 * _padding -
        (_hasBattery ? batteryWidth + 2 * _lineSpace + 1 : 0);

    final snr = data.snr == null
        ? ink.l10n.common_notAvailable
        : ink.l10n.packetsHeard_db(data.snr!.toStringAsFixed(1));
    final id = _id;
    final age = data.age(ink.l10n);
    final others = data.repeaters > 1 ? '+${data.repeaters - 1}' : null;
    var first = <String>[], second = <String>[];
    for (final (ago, more) in [(age, others), (age, null), (null, null)]) {
      // A 3-byte ID with a "+2" makes the second line long, so the time moves
      // up.
      final up = id != null && more != null && id.length > 4;
      first = [snr, if (up) ?ago];
      second = [?id, if (!up) ?ago, ?more];
      double line(List<String> texts) =>
          texts.fold(-_dot - 2 * _dotGap, (sum, text) {
            return sum + width(text) + _dot + 2 * _dotGap;
          });
      if (math.max(_Bars.width + _gap + line(first), line(second)) <= room) {
        break;
      }
    }

    final soft = ink.scheme.onSurfaceVariant;
    Widget dotted(List<String> texts) => _row([
      for (final (i, text) in texts.indexed) ...[
        if (i > 0)
          Container(
            width: _dot,
            height: _dot,
            decoration: BoxDecoration(color: soft, shape: BoxShape.circle),
          ),
        _Value(
          text,
          color: text == id || text == snr && data.snr != null
              ? ink.scheme.onSurface
              : soft,
        ),
      ],
    ], gap: _dotGap);
    return _row(
      _ordered(
        _hasSignal
            ? _stack([
                _row([_Bars(ink), dotted(first)], gap: _gap),
                if (second.isNotEmpty) dotted(second),
              ])
            : null,
        _hasBattery
            ? _stack([_Battery(ink), if (_hasBatteryNumber) _percent(ink)])
            : null,
        Container(width: 1, height: 24, color: ink.mix(soft, 0.45)),
      ),
      gap: _lineSpace,
    );
  }
}

/// A circle at the start, the end or both, as high as the box.
class _CirclesBorder extends ShapeBorder {
  final bool start;
  final bool end;

  const _CirclesBorder({this.start = true, this.end = true});

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final ltr = textDirection != TextDirection.rtl;
    final circle = Size.square(rect.height);
    final path = Path();
    if (ltr ? start : end) path.addOval(rect.topLeft & circle);
    if (ltr ? end : start) {
      path.addOval(rect.topRight - Offset(rect.height, 0) & circle);
    }
    return path;
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;
}

/// The colours and texts of one pill.
class _Ink {
  final AppLocalizations l10n;
  final ColorScheme scheme;
  final StatusPillData data;

  _Ink(this.l10n, this.scheme, this.data);

  String get percent => l10n.common_percentValue(data.percent!);

  Color get background => scheme.surfaceContainerHigh;

  Color mix(Color color, double t) => Color.lerp(background, color, t)!;

  late final Color track = mix(scheme.onSurface, 0.2);

  /// Battery level and number.
  late final Color battery = data.low
      ? readableAccent(MeshPalette.alert, background)
      : scheme.onSurface;
  late final Color outline = data.percent == null
      ? track
      : data.low
      ? battery
      : scheme.onSurfaceVariant;

  late final Color signal = data.tier == null
      ? track
      : MeshTheme.snrColor(data.snr, data.spreadingFactor);
  late final int bars = data.tier == null ? 0 : math.max(1, 4 - data.tier!);
}

class _Bars extends StatelessWidget {
  final _Ink ink;

  const _Bars(this.ink);

  static const width = 4 * 3.5 + 3 * 2;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _icon,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: 2,
      children: [
        for (final (i, height) in const [6.0, 10.0, 14.0, _icon].indexed)
          Container(
            width: 3.5,
            height: height,
            decoration: BoxDecoration(
              color: i < ink.bars ? ink.signal : ink.track,
              borderRadius: BorderRadius.circular(1.5),
            ),
          ),
      ],
    ),
  );
}

/// A standing battery outline that fills with the level.
class _Battery extends StatelessWidget {
  final _Ink ink;

  const _Battery(this.ink);

  static const width = 12.0;

  @override
  Widget build(BuildContext context) {
    final percent = ink.data.percent;
    return SizedBox(
      height: _icon,
      child: Column(
        children: [
          Container(
            width: 6,
            height: 2,
            decoration: BoxDecoration(
              color: ink.outline,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(1.5),
              ),
            ),
          ),
          Expanded(
            child: Container(
              width: width,
              padding: const EdgeInsets.all(1),
              alignment: Alignment.bottomCenter,
              decoration: BoxDecoration(
                border: Border.all(color: ink.outline, width: 1.5),
                borderRadius: BorderRadius.circular(3.5),
              ),
              child: percent == null
                  ? null
                  : FractionallySizedBox(
                      // A nearly empty battery keeps a line.
                      heightFactor: math.max(0.2, percent / 100),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: ink.battery,
                          borderRadius: BorderRadius.circular(1),
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Value extends StatelessWidget {
  final String text;
  final Color color;
  final double size;
  final TextScaler? scaler;

  const _Value(this.text, {required this.color, this.size = 13, this.scaler});

  // The pill has a fixed height, so its text only grows this much.
  static TextScaler _scaler(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);

  static TextStyle _style(double size) => TextStyle(
    fontSize: size,
    // Only as high as the digits and capitals, which fill it evenly.
    height: 0.75,
    leadingDistribution: TextLeadingDistribution.even,
    letterSpacing: -0.2,
    fontWeight: FontWeight.w600,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  static double widthOf(BuildContext context, String text) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(_style(13)),
      ),
      textScaler: _scaler(context),
      textDirection: Directionality.of(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) => Text(
    text,
    textScaler: scaler ?? _scaler(context),
    style: _style(size).copyWith(color: color),
  );
}

/// Packets heard in the last minute, newest at the end. A wider pill gets
/// more bars, not wider ones.
class _LivePainter extends CustomPainter {
  static const _bar = 3.0;
  static const _minSpace = 1.5;

  final _Ink ink;

  const _LivePainter(this.ink);

  @override
  void paint(Canvas canvas, Size size) {
    final slots = (size.width + _minSpace) ~/ (_bar + _minSpace);
    final step = (size.width - _bar) / (slots - 1);
    final counts = List.filled(slots, 0);
    for (final age in ink.data.packets) {
      counts[slots - 1 - age * slots ~/ 60000]++;
    }
    final color = readableAccent(
      ink.scheme.primary,
      ink.background,
      minContrast: 3,
    );
    for (final (i, count) in counts.indexed) {
      final height = count == 0 ? 2.0 : math.min(size.height, 3 + 1.5 * count);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * step, size.height - height, _bar, height),
          const Radius.circular(1),
        ),
        Paint()..color = count == 0 ? ink.track : color,
      );
    }
  }

  @override
  bool shouldRepaint(_LivePainter old) => old.ink != ink;
}

/// A circle around [child]. Its edge is [edge], or empties with the battery.
class _Ring extends StatelessWidget {
  final _Ink ink;
  final Color? edge;
  final Widget child;

  const _Ring(this.ink, {this.edge, required this.child});

  @override
  Widget build(BuildContext context) => Container(
    width: _circleSize,
    height: _circleSize,
    decoration: BoxDecoration(color: ink.background, shape: BoxShape.circle),
    child: Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          child: CircularProgressIndicator(
            value: edge == null ? (ink.data.percent ?? 0) / 100 : 0,
            strokeWidth: 2.5,
            strokeAlign: BorderSide.strokeAlignInside,
            color: ink.battery,
            backgroundColor: edge ?? ink.track,
          ),
        ),
        child,
      ],
    ),
  );
}
