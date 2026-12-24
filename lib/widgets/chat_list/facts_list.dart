import 'package:flutter/material.dart';

import 'chat_folder.dart';
import 'chat_list_entry.dart';

/// Facts: a quiet third line with the radio details.
class FactsRow extends StatelessWidget {
  final ChatListEntry entry;

  const FactsRow({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ChatListRowInk(
      entry: entry,
      padding: const EdgeInsetsDirectional.only(start: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 11),
            child: entry.avatar.sized(46, squareChannels: true),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Container(
              padding: const EdgeInsetsDirectional.fromSTEB(0, 10, 16, 10),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: scheme.outlineVariant),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: ChatListName(entry: entry, fontSize: 16)),
                      const SizedBox(width: 8),
                      ChatListTime(entry: entry),
                    ],
                  ),
                  const SizedBox(height: 1),
                  Row(
                    children: [
                      Expanded(
                        child: ChatListPreview(
                          entry: entry,
                          text: entry.message == null ? entry.type : null,
                          fontSize: 14.5,
                        ),
                      ),
                      const SizedBox(width: 6),
                      ChatListBadges(entry: entry),
                    ],
                  ),
                  if (entry.facts.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 12,
                      runSpacing: 2,
                      children: [
                        for (final (icon, text) in entry.facts)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                icon,
                                size: 15,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  text,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Icon over label tabs.
class FactsFolder extends StatelessWidget {
  final ChatFolder<Object?> folder;
  final bool selected;
  final VoidCallback onTap;

  const FactsFolder({
    super.key,
    required this.folder,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;
    return ChatFolderTap(
      folder: folder,
      selected: selected,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minWidth: 72, minHeight: 58),
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 5),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              width: 3,
              color: selected ? scheme.primary : Colors.transparent,
            ),
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Badge(
              isLabelVisible: folder.unread > 0,
              backgroundColor: scheme.primary,
              textColor: scheme.onPrimary,
              label: Text(folder.unread > 99 ? '99+' : '${folder.unread}'),
              child: Icon(folder.icon, size: 22, color: color),
            ),
            const SizedBox(height: 3),
            Text(
              folder.label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
