import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../connector/meshcore_connector.dart';
import '../connector/meshcore_protocol.dart';
import '../helpers/contact_advert.dart';
import '../l10n/contact_localization.dart';
import '../l10n/l10n.dart';
import '../models/bookmarked_message.dart';
import '../models/contact.dart';
import '../models/contact_group.dart';
import '../services/app_settings_service.dart';
import '../services/chat_background_service.dart';
import '../services/ui_view_state_service.dart';
import '../storage/contact_group_store.dart';
import '../storage/contact_nickname_store.dart';
import '../theme/mesh_theme.dart';
import '../utils/radio_guard.dart';
import '../widgets/adaptive_app_bar_title.dart';
import '../widgets/chat_background.dart';
import '../widgets/chat_day_separator.dart';
import '../widgets/chat_send_pipeline.dart';
import '../widgets/contact_visuals.dart';
import '../widgets/mesh_nav_tile.dart';
import '../widgets/mesh_ui.dart';
import '../widgets/node_header.dart';
import '../widgets/node_info_sheet.dart';
import '../widgets/radio_disconnected_banner.dart';
import '../widgets/repeater_login_dialog.dart';
import '../widgets/room_login_dialog.dart';
import '../widgets/routing_sheet.dart';
import '../widgets/sync_progress_overlay.dart';
import '../widgets/unread_badge.dart';
import 'bookmarks_screen.dart';
import 'chat_compression_screen.dart';
import 'chat_screen.dart';
import 'contacts_screen.dart' show confirmRemoveContact;
import 'line_of_sight_map_screen.dart';
import 'path_trace_map.dart';
import 'repeater_hub_screen.dart';
import 'share_contact_screen.dart';
import 'telemetry_screen.dart';

/// Everything about one contact: its four main actions as buttons, then the
/// rest as a list. It links to other pages: the tools of a repeater or room
/// are on their own page, behind Manage.
///
/// Pops `true` once the contact was removed.
class ContactScreen extends StatefulWidget {
  final Contact contact;

  /// Opened from this contact's chat, so Chat goes back to it.
  final bool fromChat;

  const ContactScreen({
    super.key,
    required this.contact,
    this.fromChat = false,
  });

  @override
  State<ContactScreen> createState() => _ContactScreenState();
}

class _ContactScreenState extends State<ContactScreen> {
  final ContactGroupStore _groupStore = ContactGroupStore();
  List<ContactGroup> _groups = const [];

  /// The last login made from this page.
  ({String password, bool isAdmin})? _login;

  /// Radio actions under way, by the row that started them.
  final Set<_Wait> _waiting = {};

  /// Telemetry switches as just set, until the radio has saved them.
  _TelemetryAccess? _access;
  int _accessWrites = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadGroups());
    ContactGroupStore.saves.addListener(_loadGroups);
  }

  @override
  void dispose() {
    ContactGroupStore.saves.removeListener(_loadGroups);
    super.dispose();
  }

  Contact _liveContact(MeshCoreConnector connector) =>
      connector.contacts.firstWhere(
        (c) => c.publicKeyHex == _keyHex,
        orElse: () => widget.contact,
      );

  String get _keyHex => widget.contact.publicKeyHex;

  /// Whether the radio has this contact. A chat can also be with someone it
  /// only heard, whose flags it can't store.
  bool _isSaved(MeshCoreConnector connector) =>
      connector.contacts.any((c) => c.publicKeyHex == _keyHex);

  Future<void> _loadGroups() async {
    _groupStore.setPublicKeyHex = context
        .read<MeshCoreConnector>()
        .storageKeyHex;
    if (_groupStore.publicKeyHex.isEmpty) return;
    final groups = await _groupStore.loadGroups();
    if (mounted) setState(() => _groups = groups);
  }

  Future<T?> _open<T>(Widget page) =>
      Navigator.push<T>(context, MaterialPageRoute<T>(builder: (_) => page));

  /// Runs a radio action with its row's spinner and the top bar moving.
  Future<void> _wait(_Wait wait, Future<void> Function() action) async {
    if (!_waiting.add(wait)) return;
    setState(() {});
    try {
      await action();
    } finally {
      _waiting.remove(wait);
      if (mounted) setState(() {});
    }
  }

  Future<void> _openChat(Contact contact) async {
    if (widget.fromChat) {
      Navigator.pop(context);
      return;
    }
    final connector = context.read<MeshCoreConnector>();
    final unread = connector.getUnreadCountForContactKey(_keyHex);
    connector.markContactRead(_keyHex);
    final removed = await _open<bool>(
      ChatScreen(contact: contact, initialUnreadCount: unread),
    );
    if (removed == true && mounted) Navigator.pop(context, true);
  }

  void _logIn(Contact contact, {VoidCallback? then}) {
    if (!ensureRadioConnected(context)) return;
    void onLogin(String password, bool isAdmin) {
      if (!mounted) return;
      setState(() => _login = (password: password, isAdmin: isAdmin));
      then?.call();
    }

    showDialog<void>(
      context: context,
      builder: (_) => contact.type == advTypeRoom
          ? RoomLoginDialog(room: contact, onLogin: onLogin)
          : RepeaterLoginDialog(repeater: contact, onLogin: onLogin),
    );
  }

  void _trace(Contact contact) {
    final l10n = context.l10n;
    final width = context.read<MeshCoreConnector>().pathHashByteWidth;
    final path = contact.pathBytesForDisplay;
    _open<void>(
      PathTraceMapScreen(
        title: switch (contact.type) {
          advTypeRepeater => l10n.contacts_repeaterPing,
          advTypeRoom when path.isEmpty => l10n.contacts_roomPing,
          advTypeRoom => l10n.contacts_roomPathTrace,
          _ => l10n.contacts_pathTraceTo(contact.name),
        },
        // Without known hops, trace straight to the node.
        path: path.isNotEmpty
            ? path
            : Uint8List.fromList(contact.publicKey.take(width).toList()),
        flipPathAround: true,
        targetContact: contact,
        pathHashByteWidth: width,
      ),
    );
  }

  Future<void> _setAccess(Contact contact, _TelemetryAccess access) async {
    final write = ++_accessWrites;
    setState(() => _access = access);
    try {
      // All three are sent every time so overlapping writes can't undo each
      // other.
      await context.read<MeshCoreConnector>().setContactFlags(
        contact,
        teleBase: access.base,
        teleLoc: access.location,
        teleEnv: access.environment,
      );
    } finally {
      if (mounted && write == _accessWrites) setState(() => _access = null);
    }
  }

  Future<void> _clearChat(Contact contact) async {
    final confirmed = await confirmClearChat(
      context,
      message: context.l10n.chat_clearChatConfirm,
    );
    if (!confirmed || !mounted || !ensureRadioConnected(context)) return;
    context.read<MeshCoreConnector>().clearMessagesForContact(contact);
  }

  /// The radio's answer can come after leaving the page or opening another one
  /// on top.
  void _closeAfterRemoval() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    Navigator.of(context)
      ..popUntil((r) => r == route)
      ..pop(true);
  }

  Future<void> _setInGroup(String name, bool inGroup) async {
    // Read again first: the list may have changed them meanwhile.
    final groups = await _groupStore.loadGroups();
    final updated = [
      for (final group in groups)
        if (group.name == name)
          group.copyWith(
            memberKeys: [
              ...group.memberKeys.where((key) => key != _keyHex),
              if (inGroup) _keyHex,
            ],
          )
        else
          group,
    ];
    await _groupStore.saveGroups(updated);
    if (mounted) setState(() => _groups = updated);
  }

  void _showGroups(Contact contact) {
    showMeshSheet<void>(
      context,
      builder: (_) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BottomSheetHeader(
                title: sheetContext.l10n.contactPage_groups,
                subtitle: contact.name,
              ),
              if (_groups.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  child: Text(sheetContext.l10n.contactPage_groupsEmpty),
                ),
              for (final group in _groups)
                CheckboxListTile(
                  value: group.memberKeys.contains(_keyHex),
                  title: Text(group.name),
                  secondary: const Icon(Icons.group_outlined),
                  onChanged: (value) async {
                    await _setInGroup(group.name, value ?? false);
                    if (sheetContext.mounted) setSheetState(() {});
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editNickname(Contact contact) async {
    final l10n = context.l10n;
    final radioKey = context.read<MeshCoreConnector>().storageKeyHex;
    final nickname = await showDialog<String>(
      context: context,
      builder: (_) => _NicknameDialog(
        name: contact.name,
        nickname: ContactNicknameStore.load(radioKey)[_keyHex] ?? '',
        title: l10n.contactPage_nickname,
      ),
    );
    if (nickname == null) return;
    await ContactNicknameStore.set(radioKey, _keyHex, nickname.trim());
    if (mounted) setState(() {});
  }

  void _openLineOfSight(Contact contact) {
    final l10n = context.l10n;
    final connector = context.read<MeshCoreConnector>();
    final latitude = connector.selfLatitude;
    final longitude = connector.selfLongitude;
    _open<void>(
      LineOfSightMapScreen(
        title: l10n.map_losScreenTitle,
        candidates: [
          if (latitude != null && longitude != null)
            LineOfSightEndpoint(
              label: l10n.pathTrace_you,
              point: LatLng(latitude, longitude),
              color: MeshMapTheme.of(context).accent,
              icon: Icons.person_pin_circle,
            ),
          LineOfSightEndpoint(
            label: contact.name,
            point: LatLng(contact.latitude!, contact.longitude!),
            color: mapNodeTypeColor(contact.type),
            icon: mapNodeTypeIcon(contact.type),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final connector = context.watch<MeshCoreConnector>();
    final contact = _liveContact(connector);
    final offline = isRadioReadOnly(connector);
    final viewState = context.watch<UiViewStateService>();
    return Scaffold(
      appBar: AppBar(
        title: AdaptiveAppBarTitle(l10n.contactPage_contact),
        centerTitle: true,
        bottom: SyncProgressAppBarBottom(busy: _waiting.isNotEmpty),
        actions: [
          PopupMenuButton<ContactPageView>(
            tooltip: l10n.contacts_moreOptions,
            onSelected: viewState.setContactPageView,
            itemBuilder: (_) => [
              for (final (view, label) in [
                (ContactPageView.byTask, l10n.contactPage_viewByTask),
                (ContactPageView.folding, l10n.contactPage_viewFolding),
              ])
                PopupMenuItem(
                  value: view,
                  child: MeshMenuItemRow(
                    icon: view == viewState.contactPageView
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    label: label,
                    selected: view == viewState.contactPageView,
                  ),
                ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: MeshSettingsTileTheme(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              const RadioDisconnectedBanner(),
              const SizedBox(height: 8),
              _header(contact, connector),
              _buttons(contact, connector, offline),
              if (viewState.contactPageView == ContactPageView.folding)
                const SizedBox(height: 8),
              ..._sections(
                contact,
                connector,
                offline,
                folding: viewState.contactPageView == ContactPageView.folding,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _nickname(MeshCoreConnector connector) =>
      ContactNicknameStore.load(connector.storageKeyHex)[_keyHex];

  Widget _header(Contact contact, MeshCoreConnector connector) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final login = _login;
    final heard = resolveContactLastSeen(contact);
    final isFlood = (contact.pathOverride ?? contact.pathLength) < 0;
    final nickname = _nickname(connector);
    return NodeHeader(
      summary: NodeSummary(
        name: nickname ?? contact.name,
        selectableName: true,
        line: nickname == null
            ? contact.typeLabel(l10n)
            : '${contact.name} · ${contact.typeLabel(l10n)}',
        chips: [
          if (login != null)
            StatusChip(
              label: login.isAdmin
                  ? l10n.repeater_roleAdmin
                  : l10n.repeater_roleGuest,
              color: login.isAdmin ? scheme.primary : scheme.onSurfaceVariant,
            ),
          StatusChip(
            label: formatContactLastSeen(l10n, heard),
            color: DateTime.now().difference(heard).inHours < 1
                ? MeshPalette.signal
                : scheme.onSurfaceVariant,
          ),
          StatusChip(
            icon: isFlood ? Icons.waves : Icons.route,
            label: contact
                .pathLabel(l10n, pathHashByteWidth: connector.pathHashByteWidth)
                .toUpperCase(),
            color: scheme.onSurfaceVariant,
          ),
        ],
      ),
      publicKeyHex: contact.publicKeyHex,
      nodeName: contact.name,
      type: contact.type,
      latitude: contact.hasLocation ? contact.latitude : null,
      longitude: contact.hasLocation ? contact.longitude : null,
    );
  }

  Widget _buttons(Contact contact, MeshCoreConnector connector, bool offline) {
    final l10n = context.l10n;
    final login = _login;
    final favorite = contact.isFavorite;
    final unread = widget.fromChat
        ? 0
        : connector.getUnreadCountForContact(contact);
    VoidCallback? radio(VoidCallback action) => offline ? null : action;

    _ActionButton chat({bool primary = true}) => _ActionButton(
      icon: Icons.chat_bubble_outline,
      label: l10n.contactPage_chat,
      badge: unread,
      primary: primary,
      onTap: () => _openChat(contact),
    );
    _ActionButton telemetry({bool primary = false}) => _ActionButton(
      icon: Icons.bar_chart,
      label: l10n.contact_telemetry,
      primary: primary,
      onTap: radio(() => _openTelemetry(contact)),
    );
    _ActionButton manage({bool primary = false}) => _ActionButton(
      icon: Icons.admin_panel_settings_outlined,
      label: l10n.contactPage_manage,
      primary: primary,
      // A guest is asked again, to be able to log in as admin.
      onTap: radio(
        () => login != null && login.isAdmin
            ? _openManagement(contact)
            : _logIn(contact, then: () => _openManagement(contact)),
      ),
    );
    final routing = _ActionButton(
      icon: Icons.route,
      label: l10n.routing_title,
      onTap: () => ContactRoutingSheet.show(context, contact: contact),
    );
    final star = _ActionButton(
      icon: favorite ? Icons.star : Icons.star_border,
      iconColor: favorite ? MeshPalette.warn : null,
      label: l10n.contactPage_favorite,
      toggled: favorite,
      onTap: _isSaved(connector)
          ? radio(
              () => connector.setContactFlags(contact, isFavorite: !favorite),
            )
          : null,
    );

    final actions = switch (contact.type) {
      advTypeRepeater => [
        manage(primary: true),
        _ActionButton(
          icon: Icons.radar,
          label: l10n.contacts_ping,
          onTap: radio(() => _trace(contact)),
        ),
        routing,
        star,
      ],
      // Offline a room opens its saved history; logging in needs the radio.
      advTypeRoom => [
        login != null || offline || widget.fromChat
            ? chat()
            : _ActionButton(
                icon: Icons.meeting_room_outlined,
                label: l10n.contactPage_join,
                badge: unread,
                primary: true,
                onTap: () => _logIn(contact, then: () => _openChat(contact)),
              ),
        manage(),
        routing,
        star,
      ],
      advTypeSensor => [
        telemetry(primary: true),
        chat(primary: false),
        routing,
        star,
      ],
      _ => [chat(), telemetry(), routing, star],
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(1);
          final columns = constraints.maxWidth / 4 / scale >= 64 ? 4 : 2;
          final width = (constraints.maxWidth / columns).clamp(0.0, 160.0);
          return Wrap(
            alignment: WrapAlignment.center,
            runSpacing: 4,
            children: [
              for (final action in actions)
                SizedBox(
                  width: columns == 4 ? width.clamp(0.0, 92.0) : width,
                  child: action,
                ),
            ],
          );
        },
      ),
    );
  }

  void _openTelemetry(Contact contact) =>
      _open<void>(TelemetryScreen(contact: contact));

  void _openShare(Contact contact) => _open<void>(
    ShareContactScreen(
      name: contact.name,
      publicKeyHex: contact.publicKeyHex,
      type: contact.type,
    ),
  );

  void _openManagement(Contact contact) => _open<void>(
    RepeaterHubScreen(
      repeater: contact,
      password: _login!.password,
      isAdmin: _login!.isAdmin,
    ),
  );

  List<Widget> _sections(
    Contact contact,
    MeshCoreConnector connector,
    bool offline, {
    required bool folding,
  }) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final settings = context.watch<AppSettingsService>();
    final saved = _isSaved(connector);
    final isRepeater = contact.type == advTypeRepeater;
    final nickname = _nickname(connector);
    final groups = [
      for (final group in _groups)
        if (group.memberKeys.contains(_keyHex)) group.name,
    ];
    final access =
        _access ??
        (
          base: contact.teleBaseEnabled,
          location: contact.teleLocEnabled,
          environment: contact.teleEnvEnabled,
        );

    Widget row(
      IconData icon,
      String title,
      VoidCallback? onTap, {
      String? value,
      bool needsRadio = false,
      bool danger = false,
      _Wait? wait,
    }) {
      final enabled = onTap != null && !(needsRadio && offline);
      final color = danger && enabled ? scheme.error : null;
      return MeshNavTile(
        icon: icon,
        title: title,
        value: value,
        titleColor: color,
        iconColor: color,
        showChevron: false,
        busy: wait != null && _waiting.contains(wait),
        onTap: enabled ? onTap : null,
      );
    }

    Widget toggle(
      IconData icon,
      String title,
      String? subtitle,
      bool value,
      ValueChanged<bool>? onChanged,
    ) => SwitchListTile(
      secondary: Icon(icon),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      value: value,
      onChanged: onChanged,
    );

    Widget info(IconData icon, String title, String value) =>
        MeshNavTile(icon: icon, title: title, value: value, readOnly: true);

    final heard = formatContactLastSeen(l10n, resolveContactLastSeen(contact));
    final path = contact.pathLabel(
      l10n,
      pathHashByteWidth: connector.pathHashByteWidth,
    );
    final advertAt = contact.lastSeen;
    final none = l10n.contactPage_groupsNone;
    final names = [?nickname, ...groups];
    final readable = [
      if (access.base) l10n.contact_teleBase,
      if (access.location) l10n.contact_teleLoc,
      if (access.environment) l10n.contact_teleEnv,
    ];

    final sections = [
      _SectionData(
        icon: Icons.cell_tower,
        title: l10n.contactPage_signal,
        summary: '$path, $heard',
        rows: [
          // On a repeater it is the Ping button. Chat and sensor nodes answer
          // a trace only along a path with hops.
          if (contact.type == advTypeRoom ||
              (!isRepeater && contact.pathLength > 0))
            row(
              Icons.radar,
              l10n.contacts_pathTrace,
              () => _trace(contact),
              needsRadio: true,
            ),
          if (contact.hasLocation)
            row(
              Icons.visibility_outlined,
              l10n.map_lineOfSight,
              () => _openLineOfSight(contact),
            ),
          // Zero for a contact added without an advert.
          if (advertAt.millisecondsSinceEpoch > 0)
            info(
              Icons.podcasts,
              l10n.contactPage_lastAdvert,
              '${formatChatDayLabel(context, advertAt)} '
              '${formatChatTime(context, advertAt)}',
            ),
          // An advert carries the node's own time, so one from the future
          // means its clock runs ahead. A slow clock can't be told from an old
          // advert, so it isn't shown.
          if (advertAt.isAfter(DateTime.now().add(const Duration(minutes: 5))))
            info(
              Icons.schedule,
              l10n.contactPage_nodeClock,
              l10n.contactPage_clockAhead,
            ),
        ],
      ),
      _SectionData(
        icon: Icons.share_outlined,
        title: l10n.contactPage_share,
        summary: l10n.contactPage_shareSummary,
        rows: [
          row(
            Icons.qr_code_2,
            l10n.shareContact_title,
            () => _openShare(contact),
          ),
          row(
            Icons.content_copy,
            l10n.contacts_ShareContact,
            () => _wait(
              _Wait.copy,
              () => copyContactAdvert(context, contact.publicKey),
            ),
            needsRadio: true,
            wait: _Wait.copy,
          ),
          row(
            Icons.connect_without_contact,
            l10n.contacts_ShareContactZeroHop,
            () => _wait(
              _Wait.advert,
              () => shareContactByAdvert(context, contact.publicKey),
            ),
            needsRadio: true,
            wait: _Wait.advert,
          ),
        ],
      ),
      _SectionData(
        icon: Icons.label_outline,
        title: folding
            ? l10n.contactPage_nameGroups
            : l10n.contactPage_organize,
        summary: names.isEmpty ? none : names.join(', '),
        rows: [
          row(
            Icons.edit_outlined,
            l10n.contactPage_nickname,
            connector.storageKeyHex.isEmpty
                ? null
                : () => _editNickname(contact),
            value: nickname ?? none,
          ),
          row(
            Icons.group_outlined,
            l10n.contactPage_groups,
            _groupStore.publicKeyHex.isEmpty
                ? null
                : () => _showGroups(contact),
            value: groups.isEmpty ? none : groups.join(', '),
          ),
        ],
      ),
      if (!isRepeater) ...[
        _SectionData(
          icon: Icons.chat_bubble_outline,
          title: l10n.contactPage_chat,
          summary: l10n.contactPage_chatSummary,
          rows: [
            row(
              Icons.bookmark_border,
              l10n.bookmarks_title,
              () => _open<void>(
                BookmarksScreen(
                  initialSourceType: BookmarkSourceType.contact,
                  initialSourceId: _keyHex,
                  initialSourceName: contact.name,
                ),
              ),
            ),
            row(
              Icons.compress,
              l10n.chatCompression_title,
              () => openContactCompression(context, _keyHex),
              value: chatCompressionModeLabel(
                context,
                connector.contactCompressionMode(_keyHex),
              ),
            ),
            row(
              Icons.wallpaper,
              l10n.chatBackground_title,
              () => showChatBackgroundSheet(
                context,
                ChatBackgroundService.contactKey(contact),
              ),
            ),
            toggle(
              Icons.image_outlined,
              l10n.urlImage_enable,
              settings.settings.loadLinkImages
                  ? null
                  : l10n.urlImage_disabledInAppSettings,
              connector.isContactUrlImagesEnabled(_keyHex),
              settings.settings.loadLinkImages
                  ? (value) =>
                        connector.setContactUrlImagesEnabled(_keyHex, value)
                  : null,
            ),
          ],
        ),
        _SectionData(
          icon: Icons.shield_outlined,
          title: l10n.contactPage_mayRead,
          summary: readable.isEmpty ? none : readable.join(', '),
          rows: [
            toggle(
              Icons.battery_std,
              l10n.contact_teleBase,
              l10n.contact_teleBaseSubtitle,
              access.base,
              offline || !saved
                  ? null
                  : (value) => _setAccess(contact, (
                      base: value,
                      location: access.location,
                      environment: access.environment,
                    )),
            ),
            toggle(
              Icons.location_on_outlined,
              l10n.contact_teleLoc,
              l10n.contact_teleLocSubtitle,
              access.location,
              offline || !saved
                  ? null
                  : (value) => _setAccess(contact, (
                      base: access.base,
                      location: value,
                      environment: access.environment,
                    )),
            ),
            toggle(
              Icons.thermostat,
              l10n.contact_teleEnv,
              l10n.contact_teleEnvSubtitle,
              access.environment,
              offline || !saved
                  ? null
                  : (value) => _setAccess(contact, (
                      base: access.base,
                      location: access.location,
                      environment: value,
                    )),
            ),
          ],
        ),
      ],
      _SectionData(
        icon: Icons.delete_outline,
        title: l10n.contacts_remove,
        summary: isRepeater
            ? l10n.contactPage_removeContact
            : l10n.contactPage_removeChatOrContact,
        rows: [
          if (!isRepeater)
            row(
              Icons.delete_sweep_outlined,
              l10n.contact_clearChat,
              () => _clearChat(contact),
              needsRadio: true,
              danger: true,
            ),
          row(
            Icons.person_remove_outlined,
            l10n.contacts_removeFromContacts,
            () => confirmRemoveContact(
              context,
              connector,
              contact,
              onRemoved: _closeAfterRemoval,
            ),
            needsRadio: true,
            danger: true,
          ),
        ],
      ),
    ].where((section) => section.rows.isNotEmpty);

    return [
      for (final (i, section) in sections.indexed)
        folding
            ? _FoldingSection(section, initiallyOpen: i == 0)
            : _Section(section),
    ];
  }
}

enum _Wait { copy, advert }

typedef _TelemetryAccess = ({bool base, bool location, bool environment});

class _SectionData {
  final IconData icon;
  final String title;

  /// What a folded section says under its title.
  final String summary;
  final List<Widget> rows;

  const _SectionData({
    required this.icon,
    required this.title,
    required this.summary,
    required this.rows,
  });

  List<Widget> get dividedRows => [
    for (final (i, row) in rows.indexed) ...[
      if (i > 0) const Divider(height: 1, indent: 16),
      row,
    ],
  ];
}

/// A title over a card with the rows.
class _Section extends StatelessWidget {
  final _SectionData data;

  const _Section(this.data);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(data.title),
        MeshCard(
          padding: EdgeInsets.zero,
          child: Column(children: data.dividedRows),
        ),
      ],
    );
  }
}

/// A card whose first row opens the others in place.
class _FoldingSection extends StatelessWidget {
  final _SectionData data;
  final bool initiallyOpen;

  const _FoldingSection(this.data, {required this.initiallyOpen});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MeshCard(
      padding: EdgeInsets.zero,
      child: ExpansionTile(
        // Keeps it open while scrolled out of view.
        key: PageStorageKey(data.icon),
        initiallyExpanded: initiallyOpen,
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        shape: const Border(),
        collapsedShape: const Border(),
        iconColor: scheme.onSurfaceVariant,
        textColor: scheme.onSurface,
        leading: Icon(data.icon),
        title: Text(data.title),
        subtitle: Text(
          data.summary,
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
        children: [const Divider(height: 1), ...data.dividedRows],
      ),
    );
  }
}

/// Pops the nickname as typed, or null when cancelled.
class _NicknameDialog extends StatefulWidget {
  final String title;
  final String name;
  final String nickname;

  const _NicknameDialog({
    required this.title,
    required this.name,
    required this.nickname,
  });

  @override
  State<_NicknameDialog> createState() => _NicknameDialogState();
}

class _NicknameDialogState extends State<_NicknameDialog> {
  late final _controller = TextEditingController(text: widget.nickname);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() => Navigator.pop(context, _controller.text);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: TextField(
          controller: _controller,
          autofocus: true,
          maxLength: 31,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            hintText: widget.name,
            helperText: l10n.contactPage_nicknameHint,
            helperMaxLines: 4,
          ),
          onSubmitted: (_) => _save(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.common_cancel),
        ),
        FilledButton(onPressed: _save, child: Text(l10n.common_save)),
      ],
    );
  }
}

/// One of the four main actions: a rounded square over its label.
class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool primary;
  final Color? iconColor;

  /// On or off, for a button that switches something.
  final bool? toggled;
  final int badge;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.iconColor,
    this.toggled,
    this.badge = 0,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fill = primary
        ? scheme.primary
        : Color.alphaBlend(
            scheme.primary.withValues(alpha: 0.16),
            scheme.surface,
          );
    return MergeSemantics(
      child: Semantics(
        button: true,
        toggled: toggled,
        enabled: onTap != null,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(MeshRadii.md),
          child: Opacity(
            opacity: onTap == null ? 0.5 : 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
              child: Column(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(MeshRadii.md),
                          color: fill,
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          icon,
                          size: 24,
                          color:
                              iconColor ??
                              (primary
                                  ? scheme.onPrimary
                                  : readableAccent(
                                      scheme.primary,
                                      fill,
                                      minContrast: 3,
                                    )),
                        ),
                      ),
                      if (badge > 0)
                        PositionedDirectional(
                          top: -4,
                          end: -8,
                          child: UnreadBadge(count: badge),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  DefaultTextStyle.merge(
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                    child: MeshSegmentLabel(label),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
