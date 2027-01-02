import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:meshcore_open/connector/meshcore_connector.dart';
import 'package:meshcore_open/l10n/l10n.dart';
import 'package:meshcore_open/screens/companion_radio_stats_screen.dart';
import 'package:provider/provider.dart';

import '../utils/on_screen.dart';
import 'mesh_ui.dart';

void pushCompanionRadioStatsScreen(BuildContext context) {
  Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (context) => const CompanionRadioStatsScreen(),
    ),
  );
}

class RadioStatsIconButton extends StatelessWidget {
  const RadioStatsIconButton({super.key});

  @override
  Widget build(BuildContext context) {
    return Selector<MeshCoreConnector, ({bool connected, bool supported})>(
      selector: (_, c) =>
          (connected: c.isConnected, supported: c.supportsCompanionRadioStats),
      builder: (context, state, _) {
        if (!state.connected || !state.supported) {
          return const SizedBox.shrink();
        }
        final connector = context.read<MeshCoreConnector>();
        // The gap after the dot keeps it from crowding the next app bar
        // action; it is outside the tap target, which stays 48px.
        return Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: Tooltip(
            message: context.l10n.radioStats_tooltip,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => pushCompanionRadioStatsScreen(context),
              child: SizedBox(
                width: 48,
                height: 48,
                child: Center(
                  child: AirActivityDot(activity: connector.radioActivity),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Blinks for 2 seconds each time [activity] changes.
class AirActivityDot extends StatefulWidget {
  /// Null for a dot that never blinks, as in a preview.
  final ValueListenable<int>? activity;
  final double size;

  /// Draws something else than the dot; `on` during a flash.
  final Widget Function(bool on)? builder;

  const AirActivityDot({
    super.key,
    required this.activity,
    this.size = 11,
    this.builder,
  });

  @override
  State<AirActivityDot> createState() => AirActivityDotState();
}

class AirActivityDotState extends State<AirActivityDot> {
  static const _flips = 5;

  Timer? _timer;
  bool _on = false;
  int _flipsLeft = 0;

  @override
  void initState() {
    super.initState();
    widget.activity?.addListener(_blink);
  }

  @override
  void didUpdateWidget(covariant AirActivityDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activity == oldWidget.activity) return;
    oldWidget.activity?.removeListener(_blink);
    widget.activity?.addListener(_blink);
  }

  void _blink() {
    if (!isOnScreen(context)) return;
    _flipsLeft = _flips;
    if (_timer != null) return;
    setState(() => _on = true);
    _timer = Timer.periodic(const Duration(milliseconds: 400), (timer) {
      _flipsLeft--;
      if (_flipsLeft <= 0) {
        timer.cancel();
        _timer = null;
      }
      setState(() => _on = _timer != null && !_on);
    });
  }

  @override
  void dispose() {
    widget.activity?.removeListener(_blink);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.builder case final builder?) return builder(_on);
    final scheme = Theme.of(context).colorScheme;
    return PulseDot(
      color: _on ? scheme.primary : scheme.outline,
      size: widget.size,
      animate: false,
    );
  }
}
