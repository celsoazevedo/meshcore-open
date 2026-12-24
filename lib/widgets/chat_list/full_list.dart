import 'package:flutter/material.dart';

import '../../theme/mesh_theme.dart';
import 'chat_folder.dart';
import 'chat_list_entry.dart';

/// Full: two tight lines with every detail.
class FullRow extends StatelessWidget {
  final ChatListEntry entry;

  const FullRow({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: ChatListRowInk(
        entry: entry,
        minHeight: 54,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(
          children: [
            entry.avatar.sized(36, squareChannels: true, showNumber: true),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) => Row(
                      children: [
                        Expanded(
                          child: ChatListName(entry: entry, fontSize: 15),
                        ),
                        const SizedBox(width: 8),
                        // The name keeps at least half of the line.
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: constraints.maxWidth * 0.5,
                          ),
                          child: Text(
                            [
                              for (final (_, text) in entry.facts) text,
                            ].join('  '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: MeshTheme.mono(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 1),
                  Row(
                    children: [
                      Expanded(
                        child: ChatListPreview(
                          entry: entry,
                          text: entry.message == null ? entry.type : null,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(width: 6),
                      ChatListBadges(entry: entry, iconSize: 15),
                      const SizedBox(width: 6),
                      ChatListTime(entry: entry, fontSize: 12),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small icon-only folders; a tooltip names them.
class FullFolder extends StatelessWidget {
  final ChatFolder<Object?> folder;
  final bool selected;
  final VoidCallback onTap;

  const FullFolder({
    super.key,
    required this.folder,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(MeshRadii.md);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Tooltip(
        message: folder.label,
        excludeFromSemantics: true,
        child: ChatFolderTap(
          folder: folder,
          selected: selected,
          onTap: onTap,
          borderRadius: radius,
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: Badge(
                isLabelVisible:
                    folder.unread > 0 && folder.key != chatFolderAll,
                backgroundColor: scheme.primary,
                textColor: scheme.onPrimary,
                label: Text(folder.unread > 99 ? '99+' : '${folder.unread}'),
                child: Ink(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    color: selected
                        ? Color.lerp(scheme.surface, scheme.primary, 0.3)
                        : scheme.surfaceContainerLow,
                  ),
                  child: Icon(
                    folder.icon,
                    size: 21,
                    color: selected
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
