import 'package:flutter/material.dart';

import '../../models/contact.dart';
import '../../models/contact_group.dart';

/// Key of the folder that holds everything.
const String chatFolderAll = 'all';

/// A folder above a list: a node or channel type, a community or a group.
class ChatFolder<T> {
  final String key;
  final String label;
  final IconData icon;
  final bool Function(T item) contains;
  final int unread;

  const ChatFolder({
    required this.key,
    required this.label,
    required this.icon,
    required this.contains,
    this.unread = 0,
  });

  ChatFolder<T> withUnread(int unread) => ChatFolder<T>(
    key: key,
    label: label,
    icon: icon,
    contains: contains,
    unread: unread,
  );
}

/// A folder for each contact group, by name.
List<ChatFolder<Object?>> contactGroupFolders(List<ContactGroup> groups) {
  final sorted = [...groups]
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return [
    for (final group in sorted)
      if (group.memberKeys.toSet() case final keys)
        ChatFolder(
          key: 'group:${group.name}',
          label: group.name,
          icon: Icons.folder_outlined,
          contains: (item) =>
              item is Contact && keys.contains(item.publicKeyHex),
        ),
  ];
}

/// Tap target of a folder in every style.
class ChatFolderTap extends StatelessWidget {
  final ChatFolder<Object?> folder;
  final bool selected;
  final VoidCallback onTap;
  final BorderRadius? borderRadius;
  final Widget child;

  const ChatFolderTap({
    super.key,
    required this.folder,
    required this.selected,
    required this.onTap,
    this.borderRadius,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: folder.label,
      value: folder.unread > 0 ? '${folder.unread}' : null,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('chat_folder_${folder.key}'),
        borderRadius: borderRadius,
        onTap: onTap,
        child: child,
      ),
    );
  }
}
