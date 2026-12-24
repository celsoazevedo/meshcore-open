import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/app_settings.dart';
import '../empty_state.dart';
import '../mesh_ui.dart';
import 'airy_list.dart';
import 'balanced_list.dart';
import 'chat_folder.dart';
import 'chat_list_entry.dart';
import 'compact_list.dart';
import 'facts_list.dart';
import 'full_list.dart';

/// Folders, search, sorting and rows of a main list in one of the
/// [ChatListStyle]s.
class StyledChatList extends StatelessWidget {
  final ChatListStyle style;
  final List<ChatFolder<Object?>> folders;
  final String folder;
  final ValueChanged<String> onFolder;
  final TextEditingController searchController;
  final String searchHint;
  final ValueChanged<String> onSearch;
  final Widget sortMenu;

  /// Shown between the folders and the rows, such as a warning.
  final Widget? banner;

  /// Scrolls with the rows, above the first one.
  final Widget? leading;
  final int itemCount;
  final ChatListEntry Function(int index) entryAt;
  final String emptyTitle;

  /// Adds drag handles when set.
  final void Function(int oldIndex, int newIndex)? onReorder;

  const StyledChatList({
    super.key,
    required this.style,
    required this.folders,
    required this.folder,
    required this.onFolder,
    required this.searchController,
    required this.searchHint,
    required this.onSearch,
    required this.sortMenu,
    this.banner,
    this.leading,
    required this.itemCount,
    required this.entryAt,
    required this.emptyTitle,
    this.onReorder,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _ChatListHeader(list: this),
        ?banner,
        Expanded(child: _rows(context)),
      ],
    );
  }

  Widget _rows(BuildContext context) {
    const padding = EdgeInsets.only(bottom: 88);
    if (itemCount == 0) {
      return LayoutBuilder(
        builder: (context, constraints) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            ?leading,
            ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - (leading == null ? 0 : 56))
                    .clamp(0, double.infinity),
              ),
              child: EmptyState(icon: Icons.search_off, title: emptyTitle),
            ),
          ],
        ),
      );
    }
    final onReorder = this.onReorder;
    if (onReorder != null) {
      return ReorderableListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: padding,
        buildDefaultDragHandles: false,
        header: leading,
        itemCount: itemCount,
        onReorderItem: onReorder,
        itemBuilder: (context, index) => _row(context, index, reorder: true),
      );
    }
    final offset = leading == null ? 0 : 1;
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding,
      itemCount: itemCount + offset,
      itemBuilder: (context, index) => index < offset
          ? leading
          : _row(context, index - offset, reorder: false),
    );
  }

  Widget _row(BuildContext context, int index, {required bool reorder}) {
    final entry = entryAt(index);
    final row = switch (style) {
      ChatListStyle.airy => AiryRow(entry: entry),
      ChatListStyle.balanced ||
      ChatListStyle.original => BalancedRow(entry: entry),
      ChatListStyle.facts => FactsRow(entry: entry),
      ChatListStyle.compact => CompactRow(entry: entry),
      ChatListStyle.full => FullRow(entry: entry),
    };
    return ListEntrance(
      key: ValueKey(entry.key),
      index: index,
      child: !reorder
          ? row
          : Row(
              children: [
                Expanded(child: row),
                ReorderableDragStartListener(
                  index: index,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: Tooltip(
                      message: context.l10n.channels_dragToReorder,
                      child: SizedBox(
                        width: 40,
                        height: 48,
                        child: Icon(
                          Icons.drag_indicator,
                          size: 22,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _ChatListHeader extends StatefulWidget {
  final StyledChatList list;

  const _ChatListHeader({required this.list});

  @override
  State<_ChatListHeader> createState() => _ChatListHeaderState();
}

class _ChatListHeaderState extends State<_ChatListHeader> {
  Timer? _debounce;

  /// Whether a style with only a search icon shows its field.
  late bool _searching = widget.list.searchController.text.isNotEmpty;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _search(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) widget.list.onSearch(value);
    });
    // The clear button follows the text.
    setState(() {});
  }

  void _clear() {
    _debounce?.cancel();
    widget.list.searchController.clear();
    widget.list.onSearch('');
    setState(() => _searching = false);
  }

  Widget _field({required bool closable}) {
    final list = widget.list;
    final hasText = list.searchController.text.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      child: TextField(
        controller: list.searchController,
        autofocus: closable && !hasText,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: list.searchHint,
          prefixIcon: const Icon(Icons.search),
          suffixIcon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasText || closable)
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: context.l10n.common_clearSearch,
                  onPressed: _clear,
                ),
              list.sortMenu,
            ],
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 12,
          ),
        ),
        onChanged: _search,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.list;
    final scheme = Theme.of(context).colorScheme;
    final fieldAlwaysShown =
        list.style == ChatListStyle.balanced ||
        list.style == ChatListStyle.original ||
        list.style == ChatListStyle.facts;

    final folders = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(
        horizontal: list.style == ChatListStyle.airy ? 12 : 4,
      ),
      child: Row(
        children: [
          for (final folder in list.folders)
            _folder(folder, folder.key == list.folder),
        ],
      ),
    );

    final Widget bar;
    if (fieldAlwaysShown) {
      bar = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [_field(closable: false), folders],
      );
    } else if (_searching) {
      bar = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [_field(closable: true), folders],
      );
    } else {
      bar = Row(
        children: [
          Expanded(child: folders),
          IconButton(
            icon: const Icon(Icons.search),
            tooltip: list.searchHint,
            onPressed: () => setState(() => _searching = true),
          ),
          list.sortMenu,
        ],
      );
    }
    return Container(
      padding: list.style == ChatListStyle.airy
          ? const EdgeInsets.symmetric(vertical: 6)
          : null,
      decoration: list.style == ChatListStyle.airy
          ? null
          : BoxDecoration(
              border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
            ),
      child: Material(type: MaterialType.transparency, child: bar),
    );
  }

  Widget _folder(ChatFolder<Object?> folder, bool selected) {
    void onTap() => widget.list.onFolder(folder.key);
    return switch (widget.list.style) {
      ChatListStyle.airy => AiryFolder(
        folder: folder,
        selected: selected,
        onTap: onTap,
      ),
      ChatListStyle.balanced || ChatListStyle.original => BalancedFolder(
        folder: folder,
        selected: selected,
        onTap: onTap,
      ),
      ChatListStyle.facts => FactsFolder(
        folder: folder,
        selected: selected,
        onTap: onTap,
      ),
      ChatListStyle.compact => CompactFolder(
        folder: folder,
        selected: selected,
        onTap: onTap,
      ),
      ChatListStyle.full => FullFolder(
        folder: folder,
        selected: selected,
        onTap: onTap,
      ),
    };
  }
}
