import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../connector/meshcore_connector.dart';
import '../connector/meshcore_protocol.dart';
import '../helpers/path_helper.dart';
import '../l10n/l10n.dart';
import '../models/contact.dart';
import '../theme/mesh_theme.dart';
import 'mesh_ui.dart';
import 'node_info_sheet.dart';
import 'signal_ui.dart';
import '../theme/theme_icons.dart';

Contact? _getRepeaterPrefixMatchNearLocation(
  List<Contact> contacts,
  List<int> pubkeyPrefix, {
  String? contactKeyHex,
  LatLng? searchPoint,
  bool preferFavorites = false,
}) {
  if (contactKeyHex != null) {
    for (final c in contacts) {
      if (c.publicKeyHex == contactKeyHex) {
        return c;
      }
    }
  }

  final candidates = contacts
      .where(
        (c) =>
            c.publicKey.length >= pubkeyPrefix.length &&
            listEquals(
              c.publicKey.sublist(0, pubkeyPrefix.length),
              pubkeyPrefix,
            ) &&
            (c.type == advTypeRepeater || c.type == advTypeRoom),
      )
      .toList();

  if (candidates.isEmpty) return null;

  candidates.sort((a, b) {
    if (preferFavorites) {
      final favA = a.isFavorite ? 1 : 0;
      final favB = b.isFavorite ? 1 : 0;
      final favCompare = favB.compareTo(favA);
      if (favCompare != 0) return favCompare;
    }

    final seenCompare = b.lastSeen.compareTo(a.lastSeen);
    if (seenCompare != 0) return seenCompare;

    return a.publicKeyHex.compareTo(b.publicKeyHex);
  });

  if (searchPoint == null) {
    return candidates.first;
  }

  final distance = Distance();
  Contact best = candidates.first;
  var bestDistance = double.infinity;

  for (final c in candidates) {
    if (c.hasLocation && c.latitude != null && c.longitude != null) {
      final d = distance(searchPoint, LatLng(c.latitude!, c.longitude!));
      if (d < bestDistance) {
        bestDistance = d;
        best = c;
      }
    }
  }

  return best;
}

class SNRUi {
  final IconData icon;
  final Color color;
  final String text;
  const SNRUi(this.icon, this.color, this.text);
}

List<double> getSNRfromSF(int spreadingFactor) {
  switch (spreadingFactor) {
    case 7:
      return [4.0, -2.0, -4.0, -6.0];
    case 8:
      return [4.0, -4.0, -6.0, -8.0];
    case 9:
      return [4.0, -6.0, -8.0, -10.0];
    case 10:
      return [4.0, -8.0, -10.0, -13.0];
    case 11:
      return [4.0, -10.0, -12.5, -15.0];
    case 12:
      return [4.0, -12.5, -15.0, -18.0];
    default:
      return []; // Or throw Exception('Invalid SF: $spreadingFactor');
  }
}

/// Signal tier of [snr] for [spreadingFactor], 0 (best) to 4, or null when
/// either is unknown.
int? snrTier(double? snr, int? spreadingFactor) {
  if (snr == null ||
      spreadingFactor == null ||
      spreadingFactor < 7 ||
      spreadingFactor > 12) {
    return null;
  }
  final tier = getSNRfromSF(
    spreadingFactor,
  ).indexWhere((level) => snr >= level);
  return tier < 0 ? 4 : tier;
}

SNRUi snrUiFromSNR(double? snr, int? spreadingFactor) {
  final tier = snrTier(snr, spreadingFactor);
  if (tier == null) {
    return const SNRUi(Icons.signal_cellular_off, Colors.grey, '—');
  }
  final signalUi = signalUiForStrengthTier(tier);
  return SNRUi(signalUi.icon, signalUi.color, '${snr!.toStringAsFixed(1)} dB');
}

/// Time since [lastSeen] in its largest unit, such as "2m".
String formatShortAge(DateTime lastSeen) {
  final now = DateTime.now();
  final diff = now.difference(lastSeen);
  if (diff.isNegative) {
    return "0s";
  }
  if (diff.inMinutes < 1) {
    return "${diff.inSeconds}s";
  }
  if (diff.inMinutes < 60) {
    return "${diff.inMinutes}m";
  }
  if (diff.inHours < 24) {
    final hours = diff.inHours;
    return "${hours}h";
  }
  final days = diff.inDays;
  return "${days}d";
}

bool _isValidSelfLocation(double lat, double lon) {
  const double epsilon = 1e-6;
  return (lat.abs() > epsilon || lon.abs() > epsilon) &&
      lat >= -90.0 &&
      lat <= 90.0 &&
      lon >= -180.0 &&
      lon <= 180.0;
}

/// The contact a directly heard repeater belongs to, if it is known.
Contact? contactForDirectRepeater(
  MeshCoreConnector connector,
  DirectRepeater repeater,
) {
  final selfLat = connector.selfLatitude;
  final selfLon = connector.selfLongitude;
  return _getRepeaterPrefixMatchNearLocation(
    connector.allContacts,
    repeater.pubkeyPrefix,
    contactKeyHex: repeater.contactKeyHex,
    searchPoint:
        selfLat != null &&
            selfLon != null &&
            _isValidSelfLocation(selfLat, selfLon)
        ? LatLng(selfLat, selfLon)
        : null,
    preferFavorites: true,
  );
}

/// Opens the details of a directly heard repeater.
void showDirectRepeaterSheet(
  BuildContext context,
  DirectRepeater repeater,
  Contact? contact,
) {
  if (contact != null) {
    showNodeInfoSheet(context, contact);
  } else {
    _showUnknownRepeaterSheet(
      context,
      repeater,
      PathHelper.formatHopHex(repeater.pubkeyPrefix),
    );
  }
}

/// A directly heard repeater: name, signal and how long ago it was heard.
class NearbyRepeaterTile extends StatelessWidget {
  final DirectRepeater repeater;
  final Contact? contact;
  final VoidCallback onTap;

  const NearbyRepeaterTile({
    super.key,
    required this.repeater,
    required this.contact,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final name =
        contact?.name ?? PathHelper.formatHopHex(repeater.pubkeyPrefix);
    return Semantics(
      button: true,
      hint: context.l10n.map_details,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                AvatarCircle(
                  name: name,
                  size: 36,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurface,
                        ),
                      ),
                      Row(
                        children: [
                          Icon(
                            Icons.circle,
                            size: 8,
                            color: MeshTheme.snrColor(
                              repeater.snr,
                              blocked: false,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${repeater.snr.toStringAsFixed(1)} dB • ${formatShortAge(repeater.lastUpdated)}',
                            style: MeshTheme.mono(
                              fontSize: 12,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right,
                  size: 24,
                  color: colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void _showUnknownRepeaterSheet(
  BuildContext context,
  DirectRepeater repeater,
  String prefixLabel,
) {
  showMeshSheet<void>(
    context,
    builder: (sheetContext) {
      final l10n = sheetContext.l10n;
      final scheme = Theme.of(sheetContext).colorScheme;
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BottomSheetHeader(
                title: prefixLabel,
                subtitle: l10n.snrIndicator_unknownRepeater,
                trailing: ThemedIcon(
                  ThemeIconSlot.mapRepeater,
                  color: mapNodeTypeColor(advTypeRepeater),
                  size: 20,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NodeInfoRow(
                      label: l10n.map_publicKeyPrefix,
                      value: repeater.pubkeyPrefixHex,
                    ),
                    NodeInfoRow(
                      label: l10n.repeater_lastSnr,
                      value: '${repeater.snr.toStringAsFixed(1)} dB',
                    ),
                    NodeInfoRow(
                      label: l10n.map_lastSeen,
                      value: formatNodeLastSeen(l10n, repeater.lastUpdated),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      l10n.snrIndicator_unknownRepeaterHint,
                      style: TextStyle(
                        fontSize: 15,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
