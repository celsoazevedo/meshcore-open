import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../connector/meshcore_connector.dart';
import '../l10n/app_localizations.dart';
import '../l10n/l10n.dart';
import '../models/app_settings.dart';
import '../services/app_settings_service.dart';
import '../theme/mesh_theme.dart';
import '../widgets/adaptive_app_bar_title.dart';
import '../widgets/mesh_nav_tile.dart';
import '../widgets/mesh_ui.dart';
import '../widgets/settings_reveal.dart';
import '../widgets/status_pill.dart';

/// Stands in for what the radio has not reported yet.
const _sample = StatusPillData(
  percent: 84,
  snr: 7.5,
  spreadingFactor: 8,
  packets: [
    1000, 2000, 5200, 9000, 9800, 14000, 15000, 15500, 16200, 29000, //
    29600, 33000, 34000, 34500, 35000, 35500, 42000, 47000, 48000, 58000,
  ],
  repeaterId: 'A3C4B2',
  heardAgo: Duration(minutes: 2),
  repeaters: 3,
);

/// App Settings → Status Pill: a preview, the design and its options.
class StatusPillSettingsScreen extends StatelessWidget {
  const StatusPillSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final service = context.watch<AppSettingsService>();
    final connector = context.watch<MeshCoreConnector>();
    final style = service.settings.statusPillStyle;
    final layout = service.settings.statusPillLayoutOf(style);
    // On a short screen, or with large text, the preview scrolls away with
    // the rest.
    final pinned =
        MediaQuery.sizeOf(context).height >=
        math.max(480, 240 * MediaQuery.textScalerOf(context).scale(1));

    return Scaffold(
      appBar: AppBar(
        title: AdaptiveAppBarTitle(l10n.statusPill_title),
        centerTitle: true,
      ),
      body: MeshSettingsTileTheme(
        child: SafeArea(
          top: false,
          child: ListenableBuilder(
            listenable: connector.heardRepeaters,
            builder: (context, _) {
              final connected = connector.isConnected;
              final live = connected ? StatusPillData.of(connector) : _sample;
              final heard = live.snr == null ? _sample : live;
              StatusPillData data({bool blinks = false}) => StatusPillData(
                percent: live.percent ?? _sample.percent,
                snr: heard.snr,
                spreadingFactor: heard.spreadingFactor,
                activity: blinks ? live.activity : null,
                packets: heard.packets,
                repeaterId: heard.repeaterId,
                heardAgo: heard.heardAgo,
                repeaters: heard.repeaters,
              );
              final preview = _Preview(
                style: style,
                layout: layout,
                data: data(blinks: true),
                name: connected ? connector.selfName : null,
                sample: !connected || live.snr == null || live.percent == null,
              );
              return Column(
                children: [
                  if (pinned) ...[preview, const Divider(height: 1)],
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: 24),
                      children: [
                        if (!pinned) preview,
                        SectionHeader(l10n.statusPill_design),
                        MeshCard(
                          padding: EdgeInsets.zero,
                          child: RadioGroup<StatusPillStyle>(
                            groupValue: style,
                            onChanged: (value) =>
                                service.setStatusPillStyle(value!),
                            child: Column(
                              children: [
                                for (final option
                                    in StatusPillStyle.values) ...[
                                  if (option.index > 0)
                                    const Divider(height: 1, indent: 16),
                                  _DesignTile(
                                    style: option,
                                    layout: service.settings.statusPillLayoutOf(
                                      option,
                                    ),
                                    data: data(),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        SectionHeader(
                          l10n.statusPill_options(
                            statusPillStyleName(l10n, style),
                          ),
                        ),
                        _Options(
                          key: ValueKey(style),
                          style: style,
                          layout: layout,
                          onChanged: service.setStatusPillLayout,
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

String statusPillStyleName(AppLocalizations l10n, StatusPillStyle style) =>
    switch (style) {
      StatusPillStyle.simple => l10n.statusPill_simple,
      StatusPillStyle.graph => l10n.statusPill_graph,
      StatusPillStyle.classic => l10n.statusPill_classic,
      StatusPillStyle.circle => l10n.statusPill_circle,
      StatusPillStyle.twoCircles => l10n.statusPill_twoCircles,
    };

String _itemName(AppLocalizations l10n, StatusPillItem item) => switch (item) {
  StatusPillItem.signal => l10n.deviceInfo_signal,
  StatusPillItem.repeaterId => l10n.statusPill_repeaterId,
  StatusPillItem.battery => l10n.settings_infoBattery,
  StatusPillItem.batteryNumber => l10n.statusPill_batteryPercentage,
  StatusPillItem.activity => l10n.statusPill_activity,
};

/// The pill in a main page's app bar.
class _Preview extends StatelessWidget {
  final StatusPillStyle style;
  final StatusPillLayout layout;
  final StatusPillData data;
  final String? name;
  final bool sample;

  const _Preview({
    required this.style,
    required this.layout,
    required this.data,
    required this.name,
    required this.sample,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final title = theme.appBarTheme.titleTextStyle;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Container(
              constraints: const BoxConstraints(minHeight: 64),
              padding: const EdgeInsetsDirectional.only(start: 14, end: 12),
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(MeshRadii.md),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: LayoutBuilder(
                  builder: (context, constraints) => Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.nav_chats,
                              style: title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (name != null && name!.isNotEmpty)
                              Text(
                                name!,
                                style: title?.copyWith(
                                  fontSize: 14,
                                  color: scheme.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.maxWidth * 0.62,
                        ),
                        child: StatusPillFace(
                          style: style,
                          layout: layout,
                          data: data,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Icon(Icons.more_vert, color: scheme.onSurfaceVariant),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (sample)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                l10n.statusPill_sample,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A design with its own pill beside the name, or under it without the room.
class _DesignTile extends StatelessWidget {
  final StatusPillStyle style;
  final StatusPillLayout layout;
  final StatusPillData data;

  const _DesignTile({
    required this.style,
    required this.layout,
    required this.data,
  });

  @override
  Widget build(BuildContext context) {
    return RadioListTile<StatusPillStyle>(
      value: style,
      // Lines up with the icons and titles of the options.
      contentPadding: const EdgeInsetsDirectional.only(start: 8, end: 16),
      horizontalTitleGap: 8,
      title: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 8,
        children: [
          Text(statusPillStyleName(context.l10n, style)),
          ExcludeSemantics(
            // As high as the highest pill, so the rows are alike.
            child: SizedBox(
              height: 44,
              child: Center(
                widthFactor: 1,
                child: StatusPillFace(
                  style: style,
                  layout: layout,
                  data: data,
                  behind: Theme.of(context).colorScheme.surfaceContainerLow,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows, hides and orders what the design lets people change.
class _Options extends StatelessWidget {
  final StatusPillStyle style;
  final StatusPillLayout layout;
  final ValueChanged<StatusPillLayout> onChanged;

  const _Options({
    super.key,
    required this.style,
    required this.layout,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final id = layout.shows(StatusPillItem.repeaterId);
    final number = layout.shows(StatusPillItem.batteryNumber);
    final signal = layout.shows(StatusPillItem.signal);
    final battery = layout.shows(StatusPillItem.battery);
    final circle = style == StatusPillStyle.circle;

    final idLength = _Choice<int>(
      icon: Icons.straighten,
      title: l10n.statusPill_idLength,
      options: {
        for (final bytes in const [1, 2, 3])
          bytes: l10n.packetsHeard_sizeBytes(bytes),
      },
      selected: layout.idBytes,
      onChanged: (value) => onChanged(layout.copyWith(idBytes: value)),
    );
    Widget part(StatusPillItem item, List<Widget> options) => Column(
      children: [
        _switch(l10n, item),
        SettingsReveal(visible: layout.shows(item), children: options),
      ],
    );
    final rows = [
      if (circle) ...[
        part(StatusPillItem.repeaterId, [idLength]),
        _switch(l10n, StatusPillItem.batteryNumber),
      ] else ...[
        part(StatusPillItem.signal, [
          if (style != StatusPillStyle.twoCircles) ...[
            _switch(l10n, StatusPillItem.repeaterId),
            RevealOnEnable(visible: id, child: idLength),
          ],
        ]),
        part(StatusPillItem.battery, [
          _switch(l10n, StatusPillItem.batteryNumber),
        ]),
      ],
      // Two Circles draws it on the signal.
      if (style != StatusPillStyle.twoCircles || signal)
        _switch(l10n, StatusPillItem.activity),
      if (circle && (id || number))
        SwitchListTile(
          contentPadding: _tilePadding,
          secondary: const Icon(Icons.align_horizontal_left, size: 24),
          title: Text(l10n.statusPill_textLeft),
          value: layout.textLeft,
          onChanged: (value) => onChanged(layout.copyWith(textLeft: value)),
        ),
      if (circle ? id && number : signal && battery)
        _Choice<bool>(
          icon: Icons.swap_horiz,
          title: l10n.statusPill_order,
          options: circle
              ? {
                  true: l10n.statusPill_percentageOnTop,
                  false: l10n.statusPill_idOnTop,
                }
              : {
                  true: l10n.statusPill_batteryFirst,
                  false: l10n.statusPill_signalFirst,
                },
          selected: layout.batteryFirst,
          onChanged: (value) => onChanged(layout.copyWith(batteryFirst: value)),
        ),
    ];
    return MeshCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) const Divider(height: 1, indent: 16),
            row,
          ],
        ],
      ),
    );
  }

  static const _tilePadding = EdgeInsets.symmetric(horizontal: 16, vertical: 4);

  Widget _switch(AppLocalizations l10n, StatusPillItem item) {
    final shown = layout.shows(item);
    // The signal or the battery always stays.
    final other = switch (item) {
      StatusPillItem.signal => StatusPillItem.battery,
      StatusPillItem.battery => StatusPillItem.signal,
      _ => null,
    };
    final locked = other != null && shown && !layout.shows(other);
    final subtitle = locked
        ? l10n.statusPill_lastOne(_itemName(l10n, other))
        : item == StatusPillItem.activity
        ? l10n.statusPill_activitySubtitle
        : null;
    return SwitchListTile(
      contentPadding: _tilePadding,
      secondary: Icon(switch (item) {
        StatusPillItem.signal => Icons.signal_cellular_alt,
        StatusPillItem.repeaterId => Icons.cell_tower,
        StatusPillItem.battery => Icons.battery_full,
        StatusPillItem.batteryNumber => Icons.percent,
        StatusPillItem.activity => Icons.sensors,
      }, size: 24),
      title: Text(_itemName(l10n, item)),
      subtitle: subtitle == null ? null : Text(subtitle),
      value: shown,
      onChanged: locked
          ? null
          : (value) => onChanged(layout.withShown(item, value)),
    );
  }
}

/// A titled segmented button.
class _Choice<T> extends StatelessWidget {
  final IconData icon;
  final String title;
  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onChanged;

  const _Choice({
    required this.icon,
    required this.title,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              icon,
              size: 24,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(title, style: meshTileTitleStyle(Theme.of(context))),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SegmentedButton<T>(
          showSelectedIcon: false,
          // Empty segments look disabled on the tint of SettingsReveal.
          style: ButtonStyle(
            backgroundColor: WidgetStateProperty.resolveWith((states) {
              final scheme = Theme.of(context).colorScheme;
              final selected = states.contains(WidgetState.selected);
              return Color.alphaBlend(
                scheme.primary.withValues(alpha: selected ? 0.16 : 0),
                scheme.surfaceContainerLow,
              );
            }),
          ),
          segments: [
            for (final MapEntry(:key, :value) in options.entries)
              ButtonSegment(value: key, label: MeshSegmentLabel(value)),
          ],
          selected: {selected},
          onSelectionChanged: (value) => onChanged(value.first),
        ),
      ],
    ),
  );
}
