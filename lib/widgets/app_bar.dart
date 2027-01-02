import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:meshcore_open/connector/meshcore_connector.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import 'connect_sheet.dart';
import 'status_pill.dart';

class AppBarTitle extends StatelessWidget {
  final String title;
  final Widget? leading;
  final Widget? trailing;
  final bool indicators;
  final bool subtitle;
  const AppBarTitle(
    this.title, {
    this.leading,
    this.trailing,
    this.indicators = true,
    this.subtitle = true,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final connector = context.watch<MeshCoreConnector>();
    final selfName = connector.selfName;

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final compact = availableWidth < 170;
        final connected = connector.isConnected;
        final offlineName = connector.lastRadioName;
        final showPill = connected && indicators && availableWidth >= 60;
        final subtitleText = !subtitle || compact
            ? null
            : connected
            ? selfName
            : offlineName != null && offlineName.isNotEmpty
            ? context.l10n.appBar_offlineSubtitle(offlineName)
            : context.l10n.appBar_offline;
        final showConnect = !connected && indicators;

        return Row(
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            leading ?? const SizedBox.shrink(),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  if (subtitleText != null)
                    Text(
                      subtitleText,
                      style: TextStyle(
                        fontSize: 14,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            if (showPill) const SizedBox(width: 6),
            if (showPill)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: compact
                      ? math.min(availableWidth - 6, 104)
                      : availableWidth * 0.62,
                ),
                // Room for the battery only.
                child: StatusPill(compact: availableWidth < 110),
              ),
            if (showConnect) const SizedBox(width: 6),
            if (showConnect) ConnectButton(iconOnly: availableWidth < 220),
            trailing ?? const SizedBox.shrink(),
          ],
        );
      },
    );
  }
}
