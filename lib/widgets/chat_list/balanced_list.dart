import 'package:flutter/material.dart';

import 'chat_folder.dart';
import 'chat_list_entry.dart';

/// Balanced: two clean lines, with the channel number on the avatar.
class BalancedRow extends StatelessWidget {
  final ChatListEntry entry;

  const BalancedRow({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    return ChatListRowInk(
      entry: entry,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          entry.avatar.sized(46, squareChannels: true, showNumber: true),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ChatListName(entry: entry, fontSize: 16),
                const SizedBox(height: 2),
                ChatListPreview(
                  entry: entry,
                  text: entry.route,
                  fontSize: 14.5,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ChatListTime(entry: entry),
              const SizedBox(height: 4),
              ChatListBadges(entry: entry),
            ],
          ),
        ],
      ),
    );
  }
}

/// Text tabs with an unread badge.
class BalancedFolder extends StatelessWidget {
  final ChatFolder<Object?> folder;
  final bool selected;
  final VoidCallback onTap;

  const BalancedFolder({
    super.key,
    required this.folder,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ChatFolderTap(
      folder: folder,
      selected: selected,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 13),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              width: 3,
              color: selected ? scheme.primary : Colors.transparent,
            ),
          ),
        ),
        child: Row(
          children: [
            Text(
              folder.label,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
            if (folder.unread > 0) ...[
              const SizedBox(width: 6),
              ChatListCount(count: folder.unread),
            ],
          ],
        ),
      ),
    );
  }
}
