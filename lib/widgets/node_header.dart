import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../screens/node_location_screen.dart';
import '../screens/share_contact_screen.dart';
import '../theme/mesh_theme.dart';
import 'detail_card.dart';
import 'mesh_ui.dart';

/// A node's name, an optional [line] and its [chips]. [NodeHeader] centres
/// it; the Settings row for the same page keeps it at the start, smaller.
class NodeSummary extends StatelessWidget {
  final String name;
  final String? line;
  final List<Widget> chips;
  final bool centered;
  final bool selectableName;

  const NodeSummary({
    super.key,
    required this.name,
    this.line,
    required this.chips,
    this.centered = true,
    this.selectableName = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final align = centered ? TextAlign.center : null;
    final nameStyle = MeshTheme.mono(
      fontSize: centered ? 20 : 16,
      fontWeight: FontWeight.w700,
      color: scheme.onSurface,
    );
    return Column(
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        if (selectableName)
          // Read as plain text rather than as a text field.
          Semantics(
            label: name,
            excludeSemantics: true,
            child: SelectableText(name, textAlign: align, style: nameStyle),
          )
        else
          Text(name, textAlign: align, style: nameStyle),
        if (line != null) ...[
          const SizedBox(height: 2),
          Text(
            line!,
            textAlign: align,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 6),
        Wrap(
          alignment: centered ? WrapAlignment.center : WrapAlignment.start,
          spacing: 6,
          runSpacing: 6,
          children: chips,
        ),
      ],
    );
  }
}

/// The card at the top of a page about one node: its [summary], then the
/// public key (opens Share Contact) and the location (opens the map), each
/// left out while unknown.
class NodeHeader extends StatelessWidget {
  final NodeSummary summary;

  /// Opens the page [hint] names. No chevron shows it, which would push the
  /// centred text off centre.
  final VoidCallback? onTap;
  final String? hint;
  final String? publicKeyHex;

  /// The node's own name, when [summary] shows a nickname: it is the one
  /// shared.
  final String? nodeName;

  /// `advType*` of the node.
  final int type;
  final double? latitude;
  final double? longitude;

  const NodeHeader({
    super.key,
    required this.summary,
    this.onTap,
    this.hint,
    required this.publicKeyHex,
    this.nodeName,
    required this.type,
    this.latitude,
    this.longitude,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final key = publicKeyHex;
    final latitude = this.latitude;
    final longitude = this.longitude;
    void open(Widget page) =>
        Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
    final top = Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: summary,
    );
    return MeshCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (onTap == null)
            top
          else
            MergeSemantics(
              child: Semantics(
                button: true,
                hint: hint,
                child: InkWell(onTap: onTap, child: top),
              ),
            ),
          if (key != null) ...[
            const Divider(height: 1),
            DetailLinkRow(
              icon: Icons.key,
              text: key,
              hint: l10n.shareContact_title,
              onTap: () => open(
                ShareContactScreen(
                  name: nodeName ?? summary.name,
                  publicKeyHex: key,
                  type: type,
                ),
              ),
            ),
          ],
          if (latitude != null && longitude != null) ...[
            const Divider(height: 1),
            DetailLinkRow(
              icon: Icons.location_on_outlined,
              text:
                  '${latitude.toStringAsFixed(5)}, '
                  '${longitude.toStringAsFixed(5)}',
              hint: l10n.coordinateMap_title,
              onTap: () => open(
                NodeLocationScreen(
                  name: summary.name,
                  type: type,
                  latitude: latitude,
                  longitude: longitude,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
