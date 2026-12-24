import 'dart:async';

import 'package:flutter/material.dart';
import 'package:meshcore_open/connector/meshcore_connector.dart';
import 'package:meshcore_open/models/companion_radio_stats.dart';
import 'package:meshcore_open/l10n/l10n.dart';
import 'package:meshcore_open/screens/companion_radio_stats_screen.dart';
import 'package:provider/provider.dart';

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
    return Selector<MeshCoreConnector, bool>(
      selector: (_, c) => c.isConnected && c.supportsCompanionRadioStats,
      builder: (context, available, _) {
        if (!available) return const SizedBox.shrink();
        // The gap after the dot keeps it from crowding the next app bar
        // action; it is outside the tap target, which stays 48px.
        return Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: Tooltip(
            message: context.l10n.radioStats_tooltip,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => pushCompanionRadioStatsScreen(context),
              child: const SizedBox(
                width: 48,
                height: 48,
                child: Center(child: RadioActivityDot()),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The dot that blinks while the radio sends or receives. Keeps the radio's
/// stats polled while it shows.
class RadioActivityDot extends StatefulWidget {
  final double size;

  const RadioActivityDot({super.key, this.size = 11});

  @override
  State<RadioActivityDot> createState() => _RadioActivityDotState();
}

class _RadioActivityDotState extends State<RadioActivityDot> {
  late final MeshCoreConnector _connector;

  @override
  void initState() {
    super.initState();
    _connector = context.read<MeshCoreConnector>();
    _connector.acquireRadioStatsPolling();
  }

  @override
  void dispose() {
    _connector.releaseRadioStatsPolling();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<CompanionRadioStats?>(
      valueListenable: _connector.radioStatsNotifier,
      builder: (context, _, _) => AirActivityDot(
        active: _connector.radioStatsAirActivityPulse,
        size: widget.size,
      ),
    );
  }
}

class AirActivityDot extends StatefulWidget {
  final bool active;
  final double size;

  const AirActivityDot({super.key, required this.active, this.size = 11});

  @override
  State<AirActivityDot> createState() => AirActivityDotState();
}

class AirActivityDotState extends State<AirActivityDot> {
  Timer? _timer;
  bool _blink = true;

  @override
  void initState() {
    super.initState();
    if (widget.active) _startTimer();
  }

  @override
  void didUpdateWidget(covariant AirActivityDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      _startTimer();
    } else if (!widget.active && oldWidget.active) {
      _stopTimer();
      _blink = true;
    }
  }

  void _startTimer() {
    _timer ??= Timer.periodic(const Duration(milliseconds: 400), (_) {
      if (!mounted) return;
      setState(() => _blink = !_blink);
    });
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _stopTimer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.active && _blink;
    final scheme = Theme.of(context).colorScheme;
    return PulseDot(
      color: on ? scheme.primary : scheme.outline,
      size: widget.size,
      animate: false,
    );
  }
}
