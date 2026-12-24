import 'package:flutter/material.dart';

import '../../theme/mesh_theme.dart';
import 'chat_folder.dart';
import 'chat_list_entry.dart';

/// Compact: one line per chat, like an email list.
class CompactRow extends StatelessWidget {
  final ChatListEntry entry;

  const CompactRow({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: ChatListRowInk(
        entry: entry,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Large text or a narrow row leaves room for the name only.
            final nameOnly =
                constraints.maxWidth < 280 ||
                MediaQuery.textScalerOf(context).scale(10) > 13;
            final name = ChatListName(
              entry: entry,
              fontSize: 14.5,
              showFavorite: false,
            );
            return Row(
              children: [
                entry.avatar.sized(30, squareChannels: true),
                const SizedBox(width: 10),
                if (nameOnly)
                  Expanded(child: name)
                else ...[
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth:
                          constraints.maxWidth *
                          (entry.route == null ? 0.35 : 0.45),
                    ),
                    child: name,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ChatListPreview(
                      entry: entry,
                      text: entry.route,
                      fontSize: 13.5,
                    ),
                  ),
                ],
                const SizedBox(width: 8),
                ChatListBadges(entry: entry, iconSize: 15),
                const SizedBox(width: 8),
                ChatListTime(entry: entry, fontSize: 12),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Slim text tabs.
class CompactFolder extends StatelessWidget {
  final ChatFolder<Object?> folder;
  final bool selected;
  final VoidCallback onTap;

  const CompactFolder({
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
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              width: 2,
              color: selected ? scheme.primary : Colors.transparent,
            ),
          ),
        ),
        child: Row(
          children: [
            Text(
              folder.label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
              ),
            ),
            if (folder.unread > 0) ...[
              const SizedBox(width: 4),
              Text(
                '${folder.unread}',
                style: MeshTheme.mono(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: scheme.primary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
