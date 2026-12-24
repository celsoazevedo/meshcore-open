import 'package:flutter/material.dart';

import '../../theme/mesh_theme.dart';
import 'chat_folder.dart';
import 'chat_list_entry.dart';

/// Airy: big rows with only the name, the message and what is new.
class AiryRow extends StatelessWidget {
  final ChatListEntry entry;

  const AiryRow({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    return ChatListRowInk(
      entry: entry,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Row(
        children: [
          entry.avatar.sized(52),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ChatListName(entry: entry, fontSize: 17, showFavorite: false),
                const SizedBox(height: 2),
                ChatListPreview(entry: entry, text: entry.heard, fontSize: 15),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (entry.heard == null) ...[
                ChatListTime(entry: entry, fontSize: 13),
                const SizedBox(height: 6),
              ],
              ChatListBadges(entry: entry, iconSize: 18),
            ],
          ),
        ],
      ),
    );
  }
}

/// Round folder buttons.
class AiryFolder extends StatelessWidget {
  final ChatFolder<Object?> folder;
  final bool selected;
  final VoidCallback onTap;

  const AiryFolder({
    super.key,
    required this.folder,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = selected ? scheme.surface : scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: Material(
        color: selected ? scheme.onSurface : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(MeshRadii.pill),
        clipBehavior: Clip.antiAlias,
        child: ChatFolderTap(
          folder: folder,
          selected: selected,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Text(
                  folder.label,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
                if (folder.unread > 0) ...[
                  const SizedBox(width: 7),
                  Text(
                    '${folder.unread}',
                    style: MeshTheme.mono(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: selected ? foreground : scheme.primary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
