import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/mesh_theme.dart';
import '../../theme/theme_icons.dart';
import '../../utils/platform_info.dart';
import '../mesh_ui.dart';
import '../right_click_menu_area.dart';

/// The last message of a chat, as the list rows show it.
class ChatListMessage {
  final String? sender;
  final String text;

  /// Send state of an outgoing message; null for a received one.
  final IconData? statusIcon;
  final Color? statusColor;

  const ChatListMessage({
    this.sender,
    required this.text,
    this.statusIcon,
    this.statusColor,
  });
}

/// What a row can show about a channel, contact or room. Each list style
/// picks the parts it has room for.
class ChatListEntry {
  final String key;
  final String name;
  final ChatListAvatar avatar;
  final bool favorite;
  final int unread;
  final bool muted;

  /// Icon of a channel that does not notify for every message.
  final IconData? modeIcon;

  /// Time of the last message, or since the contact was heard.
  final String time;
  final ChatListMessage? message;

  /// Set on the Contacts page only, where rows describe the node first.
  final String? heard;
  final String? route;
  final String? type;

  final List<(IconData, String)> facts;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const ChatListEntry({
    required this.key,
    required this.name,
    required this.avatar,
    this.favorite = false,
    this.unread = 0,
    this.muted = false,
    this.modeIcon,
    required this.time,
    this.message,
    this.heard,
    this.route,
    this.type,
    this.facts = const [],
    required this.onTap,
    required this.onLongPress,
  });

  bool get highlighted => unread > 0 && !muted;
}

/// Round avatar of a contact, or a rounded square for a channel in the styles
/// that tell the two apart by shape.
class ChatListAvatar extends StatelessWidget {
  final String name;
  final double size;
  final Color? color;
  final IconData? icon;
  final ThemeIconSlot? iconSlot;
  final String? emoji;

  /// Radio slot of a channel.
  final int? number;
  final bool square;
  final bool showNumber;

  const ChatListAvatar({
    super.key,
    required this.name,
    this.size = 46,
    this.color,
    this.icon,
    this.iconSlot,
    this.emoji,
    this.number,
    this.square = false,
    this.showNumber = false,
  });

  ChatListAvatar sized(
    double size, {
    bool squareChannels = false,
    bool showNumber = false,
  }) => ChatListAvatar(
    name: name,
    size: size,
    color: color,
    icon: icon,
    iconSlot: iconSlot,
    emoji: emoji,
    number: number,
    square: squareChannels && number != null,
    showNumber: showNumber,
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = color ?? scheme.primary;
    final Widget avatar;
    if (emoji != null) {
      avatar = Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: scheme.surfaceContainerHigh,
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Text(
          emoji!,
          textScaler: TextScaler.noScaling,
          style: TextStyle(fontSize: size * 0.48),
        ),
      );
    } else if (square) {
      avatar = Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.3),
          color: accent.withValues(alpha: 0.14),
          border: Border.all(color: accent.withValues(alpha: 0.4)),
        ),
        child: Icon(
          icon,
          size: size * 0.5,
          color: readableAccent(accent, scheme.surface, minContrast: 3),
        ),
      );
    } else {
      avatar = AvatarCircle(
        name: name,
        size: size,
        color: color,
        icon: icon,
        iconSlot: iconSlot,
      );
    }
    if (!showNumber || number == null) return avatar;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        avatar,
        PositionedDirectional(
          end: -5,
          bottom: -4,
          child: Container(
            constraints: const BoxConstraints(minWidth: 18),
            height: 18,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: scheme.surface, width: 2),
            ),
            child: Text(
              '$number',
              textScaler: TextScaler.noScaling,
              style: MeshTheme.mono(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Tap, long-press and right-click of a row.
class ChatListRowInk extends StatelessWidget {
  final ChatListEntry entry;
  final EdgeInsetsGeometry padding;
  final double minHeight;
  final Widget child;

  const ChatListRowInk({
    super.key,
    required this.entry,
    required this.padding,
    this.minHeight = 48,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return RightClickMenuArea(
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: entry.onTap,
          onLongPress: entry.onLongPress,
          onSecondaryTap: PlatformInfo.usesDesktopInput
              ? entry.onLongPress
              : null,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

/// Text scale of the time and badge at the end of a row, capped so that very
/// large text still leaves room for the name.
TextScaler _endScaler(BuildContext context) =>
    MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);

/// Row title with the favorite star after it.
class ChatListName extends StatelessWidget {
  final ChatListEntry entry;
  final double fontSize;
  final bool showFavorite;

  const ChatListName({
    super.key,
    required this.entry,
    required this.fontSize,
    this.showFavorite = true,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            entry.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: fontSize,
              height: 1.25,
              fontWeight: entry.highlighted ? FontWeight.w700 : FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
        ),
        if (showFavorite && entry.favorite)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4),
            child: Icon(
              Icons.star,
              size: fontSize,
              color: readableAccent(
                MeshPalette.warn,
                scheme.surface,
                minContrast: 3,
              ),
            ),
          ),
      ],
    );
  }
}

/// One line under the title: [text] when given, else the last message.
class ChatListPreview extends StatelessWidget {
  final ChatListEntry entry;
  final String? text;
  final double fontSize;

  const ChatListPreview({
    super.key,
    required this.entry,
    this.text,
    required this.fontSize,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final message = text == null ? entry.message : null;
    final color = entry.highlighted
        ? scheme.onSurface
        : scheme.onSurfaceVariant;
    return Row(
      children: [
        if (message?.statusIcon != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 4),
            child: Icon(
              message!.statusIcon,
              size: fontSize + 2,
              color: message.statusColor ?? scheme.onSurfaceVariant,
            ),
          ),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                if (message?.sender != null)
                  TextSpan(
                    text: '${message!.sender}: ',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                TextSpan(
                  text:
                      text ??
                      message?.text.replaceAll('\n', ' ') ??
                      AppLocalizations.of(context).chat_noMessages,
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: fontSize, height: 1.35, color: color),
          ),
        ),
      ],
    );
  }
}

/// Notification mode icon and unread count at the end of a row.
class ChatListBadges extends StatelessWidget {
  final ChatListEntry entry;
  final double iconSize;

  const ChatListBadges({super.key, required this.entry, this.iconSize = 16});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (entry.modeIcon != null)
          Icon(entry.modeIcon, size: iconSize, color: scheme.onSurfaceVariant),
        if (entry.modeIcon != null && entry.unread > 0)
          const SizedBox(width: 5),
        if (entry.unread > 0)
          ChatListCount(count: entry.unread, quiet: entry.muted),
      ],
    );
  }
}

/// Unread count in the accent colour; [quiet] greys it for a muted chat.
class ChatListCount extends StatelessWidget {
  final int count;
  final bool quiet;

  const ChatListCount({super.key, required this.count, this.quiet = false});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minWidth: 20),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: quiet ? scheme.surfaceContainerHighest : scheme.primary,
        borderRadius: BorderRadius.circular(MeshRadii.pill),
      ),
      child: Text(
        count > 999 ? '999+' : '$count',
        textScaler: _endScaler(context),
        textAlign: TextAlign.center,
        style: MeshTheme.mono(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: quiet ? scheme.onSurface : scheme.onPrimary,
        ),
      ),
    );
  }
}

/// Time at the end of a row, in the accent colour while something is unread.
class ChatListTime extends StatelessWidget {
  final ChatListEntry entry;
  final double fontSize;

  const ChatListTime({super.key, required this.entry, this.fontSize = 12.5});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Text(
      entry.time,
      maxLines: 1,
      textScaler: _endScaler(context),
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: entry.highlighted ? FontWeight.w600 : FontWeight.w400,
        color: entry.highlighted ? scheme.primary : scheme.onSurfaceVariant,
      ),
    );
  }
}
