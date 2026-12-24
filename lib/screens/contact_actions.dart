import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../connector/meshcore_connector.dart';
import '../connector/meshcore_protocol.dart';
import '../helpers/snack_bar_builder.dart';
import '../l10n/contact_localization.dart';
import '../l10n/l10n.dart';
import '../models/contact.dart';
import '../theme/mesh_theme.dart';
import '../utils/app_logger.dart';
import '../utils/radio_guard.dart';
import '../widgets/mesh_ui.dart';
import '../widgets/repeater_login_dialog.dart';
import '../widgets/room_login_dialog.dart';
import 'chat_screen.dart';
import 'contacts_screen.dart';
import 'path_trace_map.dart';
import 'repeater_hub_screen.dart';

enum RoomLoginDestination { chat, management }

enum ContactOperationType { export, zeroHopShare }

/// An export/import/share awaiting its generic OK/ERR ack. The timer drops
/// it if no ack arrives, so a stuck op can't consume a later unrelated ack.
class _PendingContactOperation {
  final ContactOperationType type;
  final Timer timeout;

  _PendingContactOperation(this.type, this.timeout);
}

const Duration _contactOperationTimeout = Duration(seconds: 5);

/// What a tap or long-press on a contact does, shared by the pages that list
/// contacts.
mixin ContactActions<T extends StatefulWidget> on State<T> {
  final List<_PendingContactOperation> _pendingOperations = [];
  StreamSubscription<Uint8List>? _frameSubscription;

  @override
  void dispose() {
    _frameSubscription?.cancel();
    for (final op in _pendingOperations) {
      op.timeout.cancel();
    }
    _pendingOperations.clear();
    super.dispose();
  }

  void _addPendingOperation(ContactOperationType type) {
    _listenForReplies();
    late final _PendingContactOperation op;
    op = _PendingContactOperation(
      type,
      Timer(_contactOperationTimeout, () {
        if (!_pendingOperations.remove(op)) return;
        _showOperationResult(type, success: false);
      }),
    );
    _pendingOperations.add(op);
  }

  /// Removes the oldest pending operation of [type] (or of any type when
  /// null) and returns its type, or null when nothing is pending.
  ContactOperationType? _takePendingOperation([ContactOperationType? type]) {
    final index = type == null
        ? (_pendingOperations.isEmpty ? -1 : 0)
        : _pendingOperations.indexWhere((op) => op.type == type);
    if (index < 0) return null;
    final op = _pendingOperations.removeAt(index);
    op.timeout.cancel();
    return op.type;
  }

  void _showOperationResult(
    ContactOperationType type, {
    required bool success,
  }) {
    if (!mounted) return;
    final l10n = context.l10n;
    final String message;
    switch (type) {
      case ContactOperationType.zeroHopShare:
        message = success
            ? l10n.contacts_zeroHopContactAdvertSent
            : l10n.contacts_zeroHopContactAdvertFailed;
      case ContactOperationType.export:
        message = success
            ? l10n.contacts_contactAdvertCopied
            : l10n.contacts_contactAdvertCopyFailed;
    }
    showDismissibleSnackBar(context, content: Text(message));
  }

  /// Listens from the first export or share, so a page that only opens chats
  /// adds no listener.
  void _listenForReplies() {
    if (_frameSubscription != null) return;
    final connector = Provider.of<MeshCoreConnector>(context, listen: false);
    // Listen for incoming text messages from the repeater
    _frameSubscription = connector.receivedFrames.listen((frame) {
      if (frame.isEmpty) return;
      final frameBuffer = BufferReader(frame);
      try {
        final code = frameBuffer.readUInt8();

        if (code == respCodeExportContact) {
          final advertPacket = frameBuffer.readRemainingBytes();
          // Validate packet has expected minimum size (98+ bytes per protocol)
          if (advertPacket.length < 98) {
            if (mounted) {
              showDismissibleSnackBar(
                context,
                content: Text(context.l10n.contacts_invalidAdvertFormat),
              );
            }
            _takePendingOperation(ContactOperationType.export);
            return;
          }
          final hexString = pubKeyToHex(advertPacket);
          Clipboard.setData(ClipboardData(text: "meshcore://$hexString"));
          _takePendingOperation(ContactOperationType.export);
          if (mounted) {
            showDismissibleSnackBar(
              context,
              content: Text(context.l10n.contacts_contactAdvertCopied),
            );
          }
          return;
        }

        // Generic OK/ERR acks carry no command correlation, so consume only
        // the oldest pending operation per ack instead of clearing all.
        if (code == respCodeOk || code == respCodeErr) {
          if (!mounted) return;
          final op = _takePendingOperation();
          if (op == null) return;
          _showOperationResult(op, success: code == respCodeOk);
        }
      } catch (e) {
        appLogger.error(
          'Error processing received frame: $e',
          tag: 'ContactActions',
        );
      }
    });
  }

  Future<void> exportContact(Uint8List pubKey) async {
    final connector = Provider.of<MeshCoreConnector>(context, listen: false);
    final exportContactFrame = buildExportContactFrame(pubKey);
    _addPendingOperation(ContactOperationType.export);
    try {
      await connector.sendFrame(exportContactFrame, expectsGenericAck: true);
    } catch (e) {
      _takePendingOperation(ContactOperationType.export);
      if (mounted) {
        showDismissibleSnackBar(
          context,
          content: Text(context.l10n.contacts_contactAdvertCopyFailed),
        );
      }
    }
  }

  Future<void> _contactZeroHop(Uint8List pubKey) async {
    final connector = Provider.of<MeshCoreConnector>(context, listen: false);
    final exportContactZeroHopFrame = buildZeroHopContact(pubKey);
    _addPendingOperation(ContactOperationType.zeroHopShare);
    try {
      await connector.sendFrame(
        exportContactZeroHopFrame,
        expectsGenericAck: true,
      );
    } catch (e) {
      _takePendingOperation(ContactOperationType.zeroHopShare);
      if (mounted) {
        showDismissibleSnackBar(
          context,
          content: Text(context.l10n.contacts_zeroHopContactAdvertFailed),
        );
      }
    }
  }

  void openContactChat(BuildContext context, Contact contact) {
    // Check if this is a repeater
    if (contact.type == advTypeRepeater) {
      _showRepeaterLogin(context, contact);
    } else if (contact.type == advTypeRoom &&
        !isRadioReadOnly(context.read<MeshCoreConnector>())) {
      _showRoomLogin(context, contact, RoomLoginDestination.chat);
    } else {
      // Offline a room opens straight onto its saved history, read-only:
      // logging in needs the radio.
      final connector = context.read<MeshCoreConnector>();
      final unread = connector.getUnreadCountForContactKey(
        contact.publicKeyHex,
      );
      connector.markContactRead(contact.publicKeyHex);
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) =>
              ChatScreen(contact: contact, initialUnreadCount: unread),
        ),
      );
    }
  }

  VoidCallback? manageContactAction(BuildContext context, Contact contact) {
    if (contact.type == advTypeRepeater) {
      return () => _showRepeaterLogin(context, contact);
    }
    if (contact.type == advTypeRoom) {
      return () =>
          _showRoomLogin(context, contact, RoomLoginDestination.management);
    }
    return null;
  }

  void _showRepeaterLogin(BuildContext context, Contact repeater) {
    if (!ensureRadioConnected(context)) return;
    showDialog(
      context: context,
      builder: (context) => RepeaterLoginDialog(
        repeater: repeater,
        onLogin: (password, isAdmin) {
          // Navigate to repeater hub screen after successful login
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => RepeaterHubScreen(
                repeater: repeater,
                password: password,
                isAdmin: isAdmin,
              ),
            ),
          );
        },
      ),
    );
  }

  void _showRoomLogin(
    BuildContext context,
    Contact room,
    RoomLoginDestination destination,
  ) {
    if (!ensureRadioConnected(context)) return;
    showDialog(
      context: context,
      builder: (context) => RoomLoginDialog(
        room: room,
        onLogin: (password, isAdmin) {
          final connector = context.read<MeshCoreConnector>();
          final unread = connector.getUnreadCountForContactKey(
            room.publicKeyHex,
          );
          connector.markContactRead(room.publicKeyHex);
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) =>
                  destination == RoomLoginDestination.management
                  ? RepeaterHubScreen(
                      repeater: room,
                      password: password,
                      isAdmin: isAdmin,
                    )
                  : ChatScreen(contact: room, initialUnreadCount: unread),
            ),
          );
        },
      ),
    );
  }

  void showContactOptions(
    BuildContext context,
    MeshCoreConnector connector,
    Contact contact,
  ) {
    final isRepeater = contact.type == advTypeRepeater;
    final isRoom = contact.type == advTypeRoom;
    final isFavorite = contact.isFavorite;
    // Everything here except the header talks to the radio.
    final readOnly = isRadioReadOnly(connector);
    Color? tint(Color color) => readOnly ? null : color;

    showMeshSheet(
      context,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BottomSheetHeader(
                title: contact.name,
                subtitle: contact.typeLabel(context.l10n),
              ),
              if (isRepeater) ...[
                ListTile(
                  enabled: !readOnly,
                  leading: Icon(Icons.radar, color: tint(MeshPalette.signal)),
                  title: Text(context.l10n.contacts_ping),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    final hw = context
                        .read<MeshCoreConnector>()
                        .pathHashByteWidth;
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => PathTraceMapScreen(
                          title: context.l10n.contacts_repeaterPing,
                          path: contact.pathBytesForDisplay.isNotEmpty
                              ? contact.pathBytesForDisplay
                              : _contactPathPrefix(contact, hw),
                          flipPathAround: true,
                          targetContact: contact,
                          pathHashByteWidth: hw,
                        ),
                      ),
                    );
                  },
                ),
                ListTile(
                  enabled: !readOnly,
                  leading: Icon(
                    Icons.cell_tower,
                    color: tint(MeshPalette.warn),
                  ),
                  title: Text(context.l10n.contacts_manageRepeater),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _showRepeaterLogin(context, contact);
                  },
                ),
              ] else if (isRoom) ...[
                ListTile(
                  enabled: !readOnly,
                  leading: Icon(Icons.radar, color: tint(MeshPalette.signal)),
                  title: Text(context.l10n.contacts_pathTrace),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    final hw = context
                        .read<MeshCoreConnector>()
                        .pathHashByteWidth;
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => PathTraceMapScreen(
                          title: contact.pathBytesForDisplay.isNotEmpty
                              ? context.l10n.contacts_roomPathTrace
                              : context.l10n.contacts_roomPing,
                          path: contact.pathBytesForDisplay.isNotEmpty
                              ? contact.pathBytesForDisplay
                              : _contactPathPrefix(contact, hw),
                          flipPathAround: true,
                          targetContact: contact,
                          pathHashByteWidth: hw,
                        ),
                      ),
                    );
                  },
                ),
                ListTile(
                  enabled: !readOnly,
                  leading: Icon(
                    Icons.meeting_room,
                    color: tint(MeshPalette.blue),
                  ),
                  title: Text(context.l10n.contacts_roomLogin),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _showRoomLogin(context, contact, RoomLoginDestination.chat);
                  },
                ),
                ListTile(
                  enabled: !readOnly,
                  leading: Icon(
                    Icons.room_preferences,
                    color: tint(MeshPalette.warn),
                  ),
                  title: Text(context.l10n.room_management),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _showRoomLogin(
                      context,
                      contact,
                      RoomLoginDestination.management,
                    );
                  },
                ),
              ] else ...[
                if (contact.pathLength > 0)
                  ListTile(
                    enabled: !readOnly,
                    leading: Icon(Icons.radar, color: tint(MeshPalette.signal)),
                    title: Text(context.l10n.contacts_chatTraceRoute),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      final hw = context
                          .read<MeshCoreConnector>()
                          .pathHashByteWidth;
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => PathTraceMapScreen(
                            title: context.l10n.contacts_pathTraceTo(
                              contact.name,
                            ),
                            path: contact.pathBytesForDisplay,
                            flipPathAround: true,
                            targetContact: contact,
                            pathHashByteWidth: hw,
                          ),
                        ),
                      );
                    },
                  ),
              ],
              ListTile(
                enabled: !readOnly,
                leading: Icon(
                  isFavorite ? Icons.star : Icons.star_border,
                  color: tint(MeshPalette.warn),
                ),
                title: Text(
                  isFavorite
                      ? context.l10n.listFilter_removeFromFavorites
                      : context.l10n.listFilter_addToFavorites,
                ),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await connector.setContactFlags(
                    contact,
                    isFavorite: !isFavorite,
                  );
                },
              ),
              ListTile(
                enabled: !readOnly,
                leading: const Icon(Icons.copy),
                title: Text(context.l10n.contacts_ShareContact),
                onTap: () {
                  Navigator.pop(sheetContext);
                  exportContact(contact.publicKey);
                },
              ),
              ListTile(
                enabled: !readOnly,
                leading: const Icon(Icons.connect_without_contact),
                title: Text(context.l10n.contacts_ShareContactZeroHop),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _contactZeroHop(contact.publicKey);
                },
              ),
              ListTile(
                enabled: !readOnly,
                leading: Icon(
                  Icons.delete,
                  color: tint(Theme.of(context).colorScheme.error),
                ),
                title: Text(
                  context.l10n.contacts_removeFromContacts,
                  style: TextStyle(
                    color: tint(Theme.of(context).colorScheme.error),
                  ),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  confirmRemoveContact(context, connector, contact);
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Uint8List _contactPathPrefix(Contact contact, int hashByteWidth) {
    if (contact.publicKey.isEmpty) return Uint8List(0);
    final width = hashByteWidth
        .clamp(1, pubKeySize)
        .toInt()
        .clamp(1, contact.publicKey.length)
        .toInt();
    return Uint8List.fromList(contact.publicKey.sublist(0, width));
  }
}
