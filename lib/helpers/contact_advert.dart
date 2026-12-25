import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../connector/meshcore_connector.dart';
import '../connector/meshcore_protocol.dart';
import '../l10n/l10n.dart';
import '../utils/app_logger.dart';
import 'snack_bar_builder.dart';

/// Smallest valid advert packet the radio exports.
const int _minAdvertLength = 98;

/// Asks the radio for the advert of [publicKey] (empty for your own node) and
/// copies it as a `meshcore://` link.
Future<void> copyContactAdvert(
  BuildContext context,
  Uint8List publicKey,
) async {
  final connector = context.read<MeshCoreConnector>();
  final l10n = context.l10n;
  // Outlives the page, so the result shows even after leaving it.
  final navigator = Navigator.of(context);
  Uint8List? advert;
  final subscription = connector.receivedFrames.listen((frame) {
    if (frame.isNotEmpty && frame[0] == respCodeExportContact) {
      // Replies come in order, so the last one before ours completes is ours.
      advert = frame.sublist(1);
    }
  });
  var message = l10n.contacts_contactAdvertCopyFailed;
  try {
    await connector.sendFrame(
      buildExportContactFrame(publicKey),
      waitForGenericAck: true,
    );
    // The stream may deliver the reply just after its acknowledgement.
    await Future<void>.delayed(Duration.zero);
    if (advert case final packet?) {
      if (packet.length < _minAdvertLength) {
        message = l10n.contacts_invalidAdvertFormat;
      } else {
        await Clipboard.setData(
          ClipboardData(text: 'meshcore://${pubKeyToHex(packet)}'),
        );
        message = l10n.contacts_contactAdvertCopied;
      }
    }
  } catch (e) {
    appLogger.warn('Copy contact failed: $e', tag: 'ContactAdvert');
  } finally {
    unawaited(subscription.cancel());
  }
  if (!navigator.mounted) return;
  showDismissibleSnackBar(navigator.context, content: Text(message));
}

/// Broadcasts the advert of [publicKey] to the nodes in direct range.
Future<void> shareContactByAdvert(
  BuildContext context,
  Uint8List publicKey,
) async {
  final connector = context.read<MeshCoreConnector>();
  final l10n = context.l10n;
  // Outlives the page, so the result shows even after leaving it.
  final navigator = Navigator.of(context);
  var message = l10n.contacts_zeroHopContactAdvertSent;
  try {
    await connector.sendFrame(
      buildZeroHopContact(publicKey),
      waitForGenericAck: true,
    );
  } catch (e) {
    appLogger.warn('Share contact failed: $e', tag: 'ContactAdvert');
    message = l10n.contacts_zeroHopContactAdvertFailed;
  }
  if (!navigator.mounted) return;
  showDismissibleSnackBar(navigator.context, content: Text(message));
}
