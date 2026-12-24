import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../../connector/meshcore_connector.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/contact_localization.dart';
import '../../models/channel.dart';
import '../../models/channel_message.dart';
import '../../models/contact.dart';
import '../../models/message.dart';
import '../../connector/meshcore_protocol.dart';
import '../../services/notification_service.dart';
import '../../theme/mesh_theme.dart';
import '../../utils/emoji_utils.dart';
import '../contact_visuals.dart';
import 'chat_list_entry.dart';

/// Icon and colour of a channel type.
(IconData, Color) channelTypeVisual(ChannelType type) => switch (type) {
  ChannelType.communityPublic ||
  ChannelType.communityHashtag => (Icons.groups, MeshPalette.magenta),
  ChannelType.public => (Icons.public, MeshPalette.signal),
  ChannelType.hashtag => (Icons.tag, MeshPalette.warn),
  ChannelType.private => (Icons.lock, MeshPalette.blue),
};

ChatListAvatar contactListAvatar(Contact contact) => ChatListAvatar(
  name: contact.name,
  color: contact.type == advTypeChat ? null : contactTypeColor(contact.type),
  iconSlot: contactTypeIconSlot(contact.type),
  emoji: firstEmoji(contact.name),
);

/// Clock time today, the weekday within a week, else the date.
String chatListTime(BuildContext context, DateTime time) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  if (!time.isBefore(today)) {
    return TimeOfDay.fromDateTime(time).format(context);
  }
  final locale = Localizations.localeOf(context).toString();
  return time.isAfter(today.subtract(const Duration(days: 6)))
      ? DateFormat.E(locale).format(time)
      : DateFormat.Md(locale).format(time);
}

/// Time since [time] in its largest unit; empty when never.
String chatListAge(AppLocalizations l10n, DateTime time) {
  if (time.millisecondsSinceEpoch == 0) return '';
  final diff = DateTime.now().difference(time);
  if (diff.inMinutes < 1) return l10n.channels_timeNow;
  if (diff.inMinutes < 60) return l10n.channels_timeMinutes(diff.inMinutes);
  if (diff.inHours < 24) return l10n.channels_timeHours(diff.inHours);
  return l10n.channels_timeDays(diff.inDays);
}

String? _distanceLabel(
  AppLocalizations l10n,
  MeshCoreConnector connector,
  Contact contact, {
  required bool imperial,
}) {
  final lat = connector.selfLatitude;
  final lon = connector.selfLongitude;
  if (!contact.hasLocation || lat == null || lon == null) return null;
  if (lat.abs() < 1e-6 && lon.abs() < 1e-6) return null;
  final meters = const Distance()(
    LatLng(lat, lon),
    LatLng(contact.latitude!, contact.longitude!),
  );
  final (value, unit) = imperial
      ? (meters / 1609.34, l10n.units_mi)
      : (meters / 1000, l10n.units_km);
  return '${value.toStringAsFixed(value < 10 ? 1 : 0)} $unit';
}

/// Last message of a direct chat or room, or null when there is none.
ChatListMessage? contactListMessage(
  AppLocalizations l10n,
  ColorScheme scheme,
  MeshCoreConnector connector,
  Contact contact,
) {
  final message = connector.getMessages(contact).lastOrNull;
  if (message == null) return null;
  String? sender;
  final author = message.fourByteRoomContactKey;
  if (contact.type == advTypeRoom && !message.isOutgoing && author.isNotEmpty) {
    for (final c in connector.allContacts) {
      if (c.publicKey.length >= author.length &&
          listEquals(c.publicKey.sublist(0, author.length), author)) {
        sender = c.name;
        break;
      }
    }
  }
  final (icon, color) = !message.isOutgoing
      ? (null, null)
      : switch (message.status) {
          MessageStatus.pending => (Icons.schedule, null),
          MessageStatus.sent => (Icons.done, null),
          MessageStatus.delivered => (Icons.done_all, scheme.primary),
          MessageStatus.failed => (Icons.error_outline, scheme.error),
        };
  return ChatListMessage(
    sender: sender,
    text: NotificationService.formatNotificationText(message.text, l10n),
    statusIcon: icon,
    statusColor: color,
  );
}

/// Preview of a channel message.
ChatListMessage channelListMessage(
  AppLocalizations l10n,
  ColorScheme scheme,
  ChannelMessage message,
) {
  final (icon, color) = !message.isOutgoing
      ? (null, null)
      : switch (message.status) {
          ChannelMessageStatus.pending => (Icons.schedule, null),
          ChannelMessageStatus.sent => (Icons.done, null),
          ChannelMessageStatus.failed => (Icons.error_outline, scheme.error),
        };
  return ChatListMessage(
    sender: message.isOutgoing ? null : message.senderName,
    text: NotificationService.formatNotificationText(message.text, l10n),
    statusIcon: icon,
    statusColor: color,
  );
}

/// Messages of [channel] received since midnight.
int channelMessagesToday(MeshCoreConnector connector, Channel channel) {
  final now = DateTime.now();
  final midnight = DateTime(now.year, now.month, now.day);
  final messages = connector.getChannelMessages(channel);
  var count = 0;
  for (var i = messages.length - 1; i >= 0; i--) {
    if (messages[i].receivedAt.isBefore(midnight)) break;
    if (!messages[i].isFiltered) count++;
  }
  return count;
}

/// Row of a contact. [asChat] shows the conversation, as in Chats; otherwise
/// the node comes first, as in Contacts.
ChatListEntry contactListEntry(
  BuildContext context,
  MeshCoreConnector connector,
  Contact contact, {
  required bool asChat,
  required bool imperial,
  required VoidCallback onTap,
  required VoidCallback onLongPress,
}) {
  final l10n = AppLocalizations.of(context);
  final messages = connector.getMessages(contact);
  final heardAt = resolveContactLastSeen(
    contact,
    addedAt: connector.contactAddedAt(contact.publicKeyHex),
  );
  final heard = chatListAge(l10n, heardAt);
  final path = contact.pathLabel(
    l10n,
    pathHashByteWidth: connector.pathHashByteWidth,
  );
  final distance = _distanceLabel(l10n, connector, contact, imperial: imperial);
  return ChatListEntry(
    key: 'contact_${contact.publicKeyHex}',
    name: contact.name,
    avatar: contactListAvatar(contact),
    favorite: contact.isFavorite,
    unread: connector.getUnreadCountForContact(contact),
    time: !asChat
        ? heard
        : messages.isEmpty
        ? ''
        : chatListTime(context, messages.last.timestamp),
    message: contactListMessage(
      l10n,
      Theme.of(context).colorScheme,
      connector,
      contact,
    ),
    heard: asChat
        ? null
        : heard.isEmpty
        ? l10n.contacts_lastSeenNever
        : l10n.chatList_heardAgo(heard),
    route: asChat ? null : [path, ?distance].join(' · '),
    type: asChat ? null : contact.typeLabel(l10n),
    facts: [
      (contact.pathLength < 0 ? Icons.podcasts : Icons.route, path),
      if (distance != null) (Icons.place_outlined, distance),
      (Icons.key, contact.publicKeyPrefixHex(connector.pathHashByteWidth)),
    ],
    onTap: onTap,
    onLongPress: onLongPress,
  );
}
