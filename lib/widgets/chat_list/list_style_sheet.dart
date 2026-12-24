import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/l10n.dart';
import '../../models/app_settings.dart';
import '../../services/app_settings_service.dart';
import '../mesh_ui.dart';

String chatListStyleLabel(AppLocalizations l10n, ChatListStyle style) =>
    switch (style) {
      ChatListStyle.original => l10n.listStyle_original,
      ChatListStyle.airy => l10n.listStyle_airy,
      ChatListStyle.balanced => l10n.listStyle_balanced,
      ChatListStyle.facts => l10n.listStyle_facts,
      ChatListStyle.compact => l10n.listStyle_compact,
      ChatListStyle.full => l10n.listStyle_full,
    };

String _description(AppLocalizations l10n, ChatListStyle style) =>
    switch (style) {
      ChatListStyle.original => l10n.listStyle_originalSubtitle,
      ChatListStyle.airy => l10n.listStyle_airySubtitle,
      ChatListStyle.balanced => l10n.listStyle_balancedSubtitle,
      ChatListStyle.facts => l10n.listStyle_factsSubtitle,
      ChatListStyle.compact => l10n.listStyle_compactSubtitle,
      ChatListStyle.full => l10n.listStyle_fullSubtitle,
    };

/// Overflow-menu entry of Contacts and Channels that opens
/// [showListStyleSheet].
PopupMenuItem<T> listStyleMenuItem<T>(
  BuildContext screenContext,
  BuildContext menuContext,
) => PopupMenuItem<T>(
  child: MeshMenuItemRow(
    icon: Icons.view_agenda_outlined,
    label: menuContext.l10n.listStyle_title,
  ),
  onTap: () => showListStyleSheet(screenContext),
);

/// Chat mode and the list style. Stays open, and short, so the styles can be
/// compared on the page behind it.
void showListStyleSheet(BuildContext context) {
  showMeshSheet<void>(
    context,
    builder: (sheetContext) {
      final l10n = sheetContext.l10n;
      final service = sheetContext.watch<AppSettingsService>();
      final settings = service.settings;
      return SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BottomSheetHeader(title: l10n.listStyle_title),
            SwitchListTile(
              secondary: const Icon(Icons.forum_outlined, size: 24),
              title: Text(l10n.listStyle_chatMode),
              subtitle: Text(l10n.listStyle_chatModeSubtitle),
              value: settings.chatMode,
              onChanged: service.setChatMode,
            ),
            const Divider(height: 1, indent: 16),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Wrap(
                spacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final style in ChatListStyle.values)
                    // The original pages have no mixed list for Chat mode.
                    if (!settings.chatMode || style != ChatListStyle.original)
                      ChoiceChip(
                        label: Text(chatListStyleLabel(l10n, style)),
                        selected: settings.effectiveListStyle == style,
                        onSelected: (_) => service.setListStyle(style),
                      ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                _description(l10n, settings.effectiveListStyle),
                textAlign: TextAlign.center,
                style: Theme.of(sheetContext).textTheme.bodySmall,
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}
