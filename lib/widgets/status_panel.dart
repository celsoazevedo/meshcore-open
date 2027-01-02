import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:provider/provider.dart';

import '../connector/meshcore_connector.dart';
import '../l10n/l10n.dart';
import '../models/contact.dart';
import '../models/heard_repeaters.dart';
import '../models/radio_stats_history.dart';
import '../screens/companion_radio_stats_screen.dart';
import '../screens/packets_heard_screen.dart';
import '../screens/repeaters_heard_screen.dart';
import '../screens/telemetry_screen.dart';
import '../theme/mesh_theme.dart';
import '../utils/on_screen.dart';
import 'mesh_ui.dart';
import 'radio_stats_charts.dart';
import 'stat_tile_grid.dart';
import 'status_pill.dart';

/// What the status pill opens: the radio's last SNR and noise floor, the
/// repeaters and packets heard and its battery, each a link to its page.
Future<void> showStatusPanel(BuildContext context) async {
  // The pill goes away when the radio disconnects; the pages still open.
  final navigator = Navigator.of(context);
  final open = await showMeshSheet<void Function(BuildContext)>(
    context,
    builder: (_) => const _StatusPanel(),
  );
  if (open != null && navigator.mounted) open(navigator.context);
}

void _push(BuildContext context, Widget page) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

class _StatusPanel extends StatefulWidget {
  const _StatusPanel();

  @override
  State<_StatusPanel> createState() => _StatusPanelState();
}

class _StatusPanelState extends State<_StatusPanel> {
  late final Timer _ticker;

  // Kept when a disconnect clears them, so the sheet stays as it was.
  String? _name;
  bool _hasStats = false;

  @override
  void initState() {
    super.initState();
    _requestStats();
    // The packet history fills without notifying.
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!isOnScreen(context)) return;
      if (timer.tick % 5 == 0) _requestStats();
      setState(() {});
    });
  }

  /// Otherwise read every 30 s. Nothing goes over LoRa.
  void _requestStats() =>
      unawaited(context.read<MeshCoreConnector>().requestRadioStats());

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final connector = context.watch<MeshCoreConnector>();
    _name = connector.selfName ?? _name;
    _hasStats |= connector.supportsCompanionRadioStats;
    final cards = [
      if (_hasStats) _radio(context, connector),
      _repeaters(context, connector),
      _packets(context, connector),
      _battery(context, connector),
    ];
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BottomSheetHeader(
            title: _name ?? l10n.statusPanel_radio,
            subtitle: connector.isConnected ? null : l10n.appBar_offline,
          ),
          const SizedBox(height: 4),
          StatTileGrid(twoColumns: false, tiles: cards),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _radio(BuildContext context, MeshCoreConnector connector) {
    final l10n = context.l10n;
    final stats = connector.latestRadioStats;
    final noise = stats?.measuredNoiseFloorDbm;
    final lastPacketAt = connector.radioStatsHistory.lastPacketAt;
    // The radio keeps reporting the last SNR long after packets stop, and
    // has none (an RSSI of 0 or more) before the first.
    final snr =
        stats == null ||
            stats.lastRssiDbm >= 0 ||
            lastPacketAt == null ||
            DateTime.now().difference(lastPacketAt) > HeardRepeaters.window
        ? null
        : stats.lastSnrDb;
    final values = [
      _RadioValue(
        label: l10n.deviceInfo_lastSnr,
        value: snr == null
            ? l10n.common_notAvailable
            : l10n.packetsHeard_db(snr.toStringAsFixed(1)),
        leading: SignalBars(snr: snr, spreadingFactor: connector.currentSf),
      ),
      _RadioValue(
        label: l10n.deviceInfo_noiseFloor,
        value: noise == null
            ? l10n.common_notAvailable
            : l10n.packetsHeard_dbm(noise),
      ),
    ];
    return _PanelCard(
      icon: Icons.sensors_outlined,
      label: l10n.statusPanel_radio,
      hint: l10n.radioStats_screenTitle,
      open: (context) => _push(context, const CompanionRadioStatsScreen()),
      children: [
        const SizedBox(height: 10),
        if (StatTileGrid.twoColumnsFor(context))
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [for (final value in values) Expanded(child: value)],
          )
        else ...[
          values.first,
          const SizedBox(height: 8),
          values.last,
        ],
      ],
    );
  }

  /// The three with the best signal; the first is the one the pill shows.
  Widget _repeaters(BuildContext context, MeshCoreConnector connector) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final minutes = HeardRepeaters.window.inMinutes;
    final contacts = connector.allContacts;
    final list = connector.directRepeaters
      ..sort((a, b) => b.ranking.compareTo(a.ranking));
    final best = list.take(3).toList();
    return _PanelCard(
      icon: Icons.cell_tower,
      label: l10n.map_repeaters,
      value: '${list.length}',
      unit: l10n.packetsHeard_inMinutes(minutes),
      hint: l10n.repeatersHeard_title,
      open: (context) => _push(context, const RepeatersHeardScreen()),
      children: [
        if (list.isEmpty)
          _note(context, l10n.radioStats_noRepeatersIn(minutes)),
        for (final repeater in best)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _repeater(context, connector, contacts, repeater),
          ),
        if (list.length > best.length) ...[
          const SizedBox(height: 8),
          Text(
            l10n.radioStats_moreRepeaters(list.length - best.length),
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }

  Widget _repeater(
    BuildContext context,
    MeshCoreConnector connector,
    List<Contact> contacts,
    DirectRepeater repeater,
  ) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final sideBySide = StatTileGrid.twoColumnsFor(context);
    final name = Text(
      heardRepeaterName(
            l10n,
            heardRepeaterContacts(
              connector,
              contacts,
              repeater.pubkeyPrefixHex,
              repeater.contactKeyHex,
              shared: repeater.shared,
            ),
          ) ??
          l10n.snrIndicator_unknownRepeater,
      maxLines: sideBySide ? 1 : 3,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodyLarge,
    );
    // Links it to the pill.
    final id = Text(
      repeater.pubkeyPrefixHex,
      style: MeshTheme.mono(fontSize: 13, color: scheme.onSurfaceVariant),
    );
    final signal = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SignalBars(snr: repeater.snr, spreadingFactor: connector.currentSf),
        const SizedBox(width: 6),
        ConstrainedBox(
          constraints: BoxConstraints(minWidth: sideBySide ? 56 : 0),
          child: Text(
            l10n.packetsHeard_db(repeater.snr.toStringAsFixed(1)),
            textAlign: TextAlign.end,
            style: MeshTheme.mono(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: scheme.onSurface,
            ),
          ),
        ),
      ],
    );
    if (!sideBySide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [name, id],
          ),
          signal,
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Flexible(child: name),
              const SizedBox(width: 8),
              id,
            ],
          ),
        ),
        const SizedBox(width: 12),
        signal,
      ],
    );
  }

  Widget _note(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  /// The count and chart of Radio Stats, over the same minutes.
  Widget _packets(BuildContext context, MeshCoreConnector connector) {
    final l10n = context.l10n;
    final now = DateTime.now();
    final window = radioStatsChartWindow(
      connector.radioStatsHistory.window(now),
    );
    final byMinute = radioStatsMinutes(window, now);
    final slots = [for (final minute in byMinute) ...?minute];
    final groups = [
      for (final minute in byMinute)
        minute == null ? null : [minute.fold(0, (sum, s) => sum + s.packets)],
    ];
    final most = groups.fold(0, (a, g) => math.max(a, g?.first ?? 0));
    final waiting = slots.isEmpty;
    // Without stats replies only the slots with a packet exist, so count
    // from the first of them.
    final covered = slots.every((s) => s.airMs == 0) && !waiting
        ? RadioStatsHistory.slotIndex(now) - slots.first.index + 1
        : slots.length;
    return _PanelCard(
      icon: Icons.hearing,
      label: l10n.packetsHeard_packets,
      value: waiting
          ? l10n.common_notAvailable
          : NumberFormat.decimalPattern(
              Localizations.localeOf(context).toString(),
            ).format(slots.fold(0, (sum, s) => sum + s.packets)),
      unit: waiting
          ? null
          : l10n.packetsHeard_inMinutes(math.max(1, (covered / 2).ceil())),
      hint: l10n.packetsHeard_title,
      open: (context) => _push(context, const PacketsHeardScreen()),
      children: [
        const SizedBox(height: 10),
        Semantics(
          label: [
            l10n.radioStats_packetsChart(
              l10n.radioStats_lastMinutes(window.length ~/ 2),
            ),
            if (!waiting) l10n.radioStats_mostInMinute(most),
          ].join('. '),
          child: SizedBox(
            height: radioStatsChartHeight(context, 86),
            child: CustomPaint(
              painter: RadioStatsBarPainter(
                groups: groups,
                colors: [Theme.of(context).colorScheme.primary],
                minTop: 4,
                style: RadioStatsChartStyle.of(
                  context,
                  unit: '',
                  span: RadioStatsHistory.slotLength * window.length,
                ),
                waiting: waiting,
              ),
            ),
          ),
        ),
        if (waiting) _note(context, l10n.radioStats_waiting),
      ],
    );
  }

  Widget _battery(BuildContext context, MeshCoreConnector connector) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final connected = connector.isConnected;
    final percent = connected ? connector.batteryPercent?.clamp(0, 100) : null;
    final millivolts = connected ? connector.batteryMillivolts : null;
    final low = percent != null && percent <= lowBatteryPercent;
    final color = low
        ? readableAccent(
            MeshPalette.alert,
            scheme.surfaceContainerLow,
            minContrast: 3,
          )
        : scheme.primary;
    return _PanelCard(
      icon: percent == null
          ? Icons.battery_unknown
          : low
          ? Icons.battery_alert
          : Icons.battery_full,
      iconColor: color,
      label: l10n.settings_infoBattery,
      value: percent == null
          ? l10n.common_notAvailable
          : l10n.common_percentValue(percent),
      unit: percent == null || millivolts == null
          ? null
          : l10n.deviceInfo_volts((millivolts / 1000).toStringAsFixed(2)),
      hint: l10n.contact_telemetry,
      // It can't open before the radio has sent its key.
      open: connected && connector.selfPublicKey != null
          ? pushSelfTelemetryScreen
          : null,
      children: [
        if (percent != null) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(
              height: 6,
              child: ColoredBox(
                color: scheme.surfaceContainerHighest,
                child: FractionallySizedBox(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: percent / 100,
                  child: ColoredBox(color: color),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// A [StatTile] with its value on the label's row, and room under it. The
/// value moves under the label when they don't fit side by side.
class _PanelCard extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String label;
  final String? value;
  final String? unit;

  /// The name of the page [open] shows.
  final String hint;

  /// Runs once the panel is closed.
  final void Function(BuildContext context)? open;
  final List<Widget> children;

  const _PanelCard({
    required this.icon,
    this.iconColor,
    required this.label,
    this.value,
    this.unit,
    required this.hint,
    required this.open,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MergeSemantics(
      child: Semantics(
        button: open != null,
        hint: open == null ? null : hint,
        child: MeshCard(
          margin: EdgeInsets.zero,
          onTap: open == null ? null : () => Navigator.pop(context, open),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              icon,
                              size: 14,
                              color: iconColor ?? scheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                label.toUpperCase(),
                                style: MeshTheme.accentLabel(
                                  color: scheme.onSurfaceVariant,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (value != null)
                          Text.rich(
                            TextSpan(
                              text: value,
                              style: MeshTheme.mono(
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurface,
                              ),
                              children: [
                                if (unit != null)
                                  TextSpan(
                                    text: ' $unit',
                                    style: MeshTheme.mono(
                                      fontSize: 12,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (open != null) ...[
                    const SizedBox(width: 6),
                    Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ],
              ),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class _RadioValue extends StatelessWidget {
  final String label;
  final String value;
  final Widget? leading;

  const _RadioValue({required this.label, required this.value, this.leading});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 2),
        Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 6)],
            Flexible(
              child: Text(
                value,
                style: MeshTheme.mono(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
