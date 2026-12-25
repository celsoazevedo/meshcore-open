import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../connector/meshcore_connector.dart';
import '../connector/meshcore_protocol.dart';
import '../helpers/contact_advert.dart';
import '../helpers/snack_bar_builder.dart';
import '../l10n/contact_localization.dart';
import '../l10n/l10n.dart';
import '../models/app_settings.dart';
import '../models/bookmarked_message.dart';
import '../models/contact.dart';
import '../models/contact_group.dart';
import '../services/app_settings_service.dart';
import '../services/chat_background_service.dart';
import '../services/repeater_version_probe.dart';
import '../services/telemetry_location_request.dart';
import '../storage/contact_group_store.dart';
import '../theme/mesh_theme.dart';
import '../utils/radio_guard.dart';
import '../widgets/chat_background.dart';
import '../widgets/chat_send_pipeline.dart';
import '../widgets/contact_visuals.dart';
import '../widgets/mesh_nav_tile.dart';
import '../widgets/mesh_ui.dart';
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
import 'neighbors_screen.dart';
import 'node_location_screen.dart';
import 'path_trace_map.dart';
import 'repeater_cli_screen.dart';
import 'repeater_device_info_screen.dart';
import 'repeater_settings_screen.dart';
import 'repeater_status_screen.dart';
import 'share_contact_screen.dart';
import 'telemetry_screen.dart';

/// A login to a repeater or room.
typedef ContactLogin = ({String password, bool isAdmin});

/// Everything about one contact: its main actions as round buttons, then the
/// rest as a list. Logging in to a repeater or room adds its tools.
///
/// Pops `true` once the contact was removed.
class ContactScreen extends StatefulWidget {
  final Contact contact;

  /// The login that led here, or null to open the page logged out.
  final ContactLogin? login;

  /// Opened from this contact's chat, so Chat goes back to it.
  final bool fromChat;

  const ContactScreen({
    super.key,
    required this.contact,
    this.login,
    this.fromChat = false,
  });

  @override
  State<ContactScreen> createState() => _ContactScreenState();
}

class _ContactScreenState extends State<ContactScreen> {
  final ContactGroupStore _groupStore = ContactGroupStore();
  List<ContactGroup> _groups = const [];
  late ContactLogin? _login = widget.login;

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

  void _logIn(Contact contact, {bool thenChat = false}) {
    if (!ensureRadioConnected(context)) return;
    void onLogin(String password, bool isAdmin) {
      if (!mounted) return;
      setState(() => _login = (password: password, isAdmin: isAdmin));
      if (thenChat) unawaited(_openChat(contact));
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

  Future<void> _updateLocation(Contact contact) async {
    final result = await requestTelemetryLocation(
      context.read<MeshCoreConnector>(),
      contact,
    );
    if (!mounted) return;
    final l10n = context.l10n;
    showDismissibleSnackBar(
      context,
      content: Text(switch (result) {
        TelemetryLocationResult.located => l10n.map_locationUpdated,
        TelemetryLocationResult.noLocation => l10n.map_locationNotShared(
          contact.name,
        ),
        TelemetryLocationResult.failed => l10n.map_locationRequestFailed(
          contact.name,
        ),
      }),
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

  Map<String, String> _chemistries(BuildContext context) => {
    'nmc': context.l10n.appSettings_batteryNmc,
    'lifepo4': context.l10n.appSettings_batteryLifepo4,
    'lipo': context.l10n.appSettings_batteryLipo,
    'lipo_hv': context.l10n.appSettings_batteryLipoHv,
  };

  void _pickChemistry(String current) {
    final settings = context.read<AppSettingsService>();
    showMeshSheet<void>(
      context,
      builder: (sheetContext) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BottomSheetHeader(
              title: sheetContext.l10n.appSettings_batteryChemistry,
              subtitle: widget.contact.name,
            ),
            for (final MapEntry(:key, :value) in _chemistries(
              sheetContext,
            ).entries)
              MeshSheetOption(
                label: value,
                selected: key == current,
                onTap: () {
                  settings.setBatteryChemistryForRepeater(_keyHex, key);
                  Navigator.pop(sheetContext);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// "3.4 km" from your radio, or the coordinates while it has no location.
  String _locationText(Contact contact, MeshCoreConnector connector) {
    final latitude = connector.selfLatitude ?? 0;
    final longitude = connector.selfLongitude ?? 0;
    final there = LatLng(contact.latitude!, contact.longitude!);
    if (latitude == 0 && longitude == 0) {
      return '${there.latitude.toStringAsFixed(5)}, '
          '${there.longitude.toStringAsFixed(5)}';
    }
    final km =
        const Distance().as(
          LengthUnit.Meter,
          LatLng(latitude, longitude),
          there,
        ) /
        1000;
    final l10n = context.l10n;
    final imperial =
        context.read<AppSettingsService>().settings.unitSystem ==
        UnitSystem.imperial;
    return imperial
        ? '${(km / 1.60934).toStringAsFixed(1)} ${l10n.units_mi}'
        : '${km.toStringAsFixed(1)} ${l10n.units_km}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final connector = context.watch<MeshCoreConnector>();
    final contact = _liveContact(connector);
    final offline = isRadioReadOnly(connector);
    final saved = _isSaved(connector);
    final favorite = contact.isFavorite;
    final login = _login;
    return Scaffold(
      appBar: AppBar(
        bottom: SyncProgressAppBarBottom(busy: _waiting.isNotEmpty),
        actions: [
          IconButton(
            tooltip: favorite
                ? l10n.listFilter_removeFromFavorites
                : l10n.listFilter_addToFavorites,
            icon: Icon(favorite ? Icons.star : Icons.star_border),
            color: favorite ? MeshPalette.warn : null,
            onPressed: offline || !saved
                ? null
                : () =>
                      connector.setContactFlags(contact, isFavorite: !favorite),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: MeshSettingsTileTheme(
          child: Column(
            children: [
              // Reads 'ver' once so telemetry label profiles can auto-apply.
              // Outside the list, which would build it again on scrolling.
              if (login != null &&
                  login.isAdmin &&
                  contact.type == advTypeRepeater)
                RepeaterVersionProbeOnOpen(repeater: contact),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    const RadioDisconnectedBanner(),
                    _header(contact, connector),
                    _buttons(contact, connector, offline),
                    ..._sections(contact, connector, offline),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(Contact contact, MeshCoreConnector connector) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Column(
        children: [
          ExcludeSemantics(child: ContactAvatar(contact: contact, size: 88)),
          const SizedBox(height: 10),
          Semantics(
            header: true,
            namesRoute: true,
            label: contact.name,
            excludeSemantics: true,
            child: SelectableText(
              contact.name,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            [
              contact.typeLabel(l10n),
              // The Routing row shows it when there is one.
              if (_routingIsButton(contact)) _routeLabel(contact, connector),
              formatContactLastSeen(l10n, resolveContactLastSeen(contact)),
            ].join(' · '),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buttons(Contact contact, MeshCoreConnector connector, bool offline) {
    final l10n = context.l10n;
    final loggedIn = _login != null;
    final unread = widget.fromChat
        ? 0
        : connector.getUnreadCountForContact(contact);
    VoidCallback? radio(VoidCallback action) => offline ? null : action;

    _RoundAction chat({bool primary = true}) => _RoundAction(
      icon: Icons.chat_bubble_outline,
      label: l10n.contactPage_chat,
      badge: unread,
      primary: primary,
      onTap: () => _openChat(contact),
    );
    _RoundAction telemetry({bool primary = false}) => _RoundAction(
      icon: Icons.bar_chart,
      label: l10n.contact_telemetry,
      primary: primary,
      onTap: radio(() => _open<void>(TelemetryScreen(contact: contact))),
    );
    // Before login: log in. After it: the first tool.
    _RoundAction manage({bool primary = false}) => loggedIn
        ? _RoundAction(
            icon: Icons.analytics_outlined,
            label: l10n.repeater_status,
            primary: primary,
            onTap: radio(() => _openStatus(contact)),
          )
        : _RoundAction(
            icon: Icons.admin_panel_settings_outlined,
            label: l10n.contactPage_manage,
            primary: primary,
            onTap: radio(() => _logIn(contact)),
          );
    final trace = _RoundAction(
      icon: Icons.radar,
      label: contact.type == advTypeRepeater
          ? l10n.contacts_ping
          : l10n.contactPage_trace,
      onTap: radio(() => _trace(contact)),
    );
    final routing = _RoundAction(
      icon: Icons.route,
      label: l10n.routing_title,
      onTap: () => ContactRoutingSheet.show(context, contact: contact),
    );
    final share = _RoundAction(
      icon: Icons.qr_code_2,
      label: l10n.common_share,
      onTap: () => _openShare(contact),
    );

    final actions = switch (contact.type) {
      advTypeRepeater => [manage(primary: true), trace, routing, share],
      // Offline a room opens its saved history; logging in needs the radio.
      advTypeRoom => [
        loggedIn || offline || widget.fromChat
            ? chat()
            : _RoundAction(
                icon: Icons.meeting_room_outlined,
                label: l10n.contactPage_join,
                badge: unread,
                primary: true,
                onTap: () => _logIn(contact, thenChat: true),
              ),
        manage(),
        trace,
        share,
      ],
      advTypeSensor => [
        telemetry(primary: true),
        chat(primary: false),
        _canTrace(contact) ? trace : routing,
        share,
      ],
      _ => [chat(), _canTrace(contact) ? trace : routing, telemetry(), share],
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

  /// Chat and sensor nodes answer a trace only along a path with hops.
  bool _canTrace(Contact contact) => contact.pathLength > 0;

  bool _routingIsButton(Contact contact) => switch (contact.type) {
    advTypeRepeater => true,
    advTypeRoom => false,
    _ => !_canTrace(contact),
  };

  String _routeLabel(Contact contact, MeshCoreConnector connector) => contact
      .pathLabel(context.l10n, pathHashByteWidth: connector.pathHashByteWidth);

  void _openShare(Contact contact) => _open<void>(
    ShareContactScreen(
      name: contact.name,
      publicKeyHex: contact.publicKeyHex,
      type: contact.type,
    ),
  );

  void _openStatus(Contact contact) => _open<void>(
    RepeaterStatusScreen(repeater: contact, password: _login!.password),
  );

  List<Widget> _sections(
    Contact contact,
    MeshCoreConnector connector,
    bool offline,
  ) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final settings = context.watch<AppSettingsService>();
    final saved = _isSaved(connector);
    final isRepeater = contact.type == advTypeRepeater;
    final isRoom = contact.type == advTypeRoom;
    final login = _login;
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
    final chemistry = settings.batteryChemistryForRepeater(_keyHex);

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

    // The tools of a repeater or room; disabled until [login].
    List<Widget> tools() {
      final password = login?.password ?? '';
      final admin = login == null || login.isAdmin;
      Widget tool(IconData icon, String title, Widget Function() page) => row(
        icon,
        title,
        login == null ? null : () => _open<void>(page()),
        needsRadio: true,
      );
      return [
        // Rooms share their firmware and operator info only with admins.
        if (isRepeater || admin)
          tool(
            Icons.info_outline,
            l10n.settings_deviceInfo,
            () => RepeaterDeviceInfoScreen(repeater: contact, isAdmin: admin),
          ),
        tool(
          Icons.analytics_outlined,
          l10n.repeater_status,
          () => RepeaterStatusScreen(repeater: contact, password: password),
        ),
        tool(
          Icons.bar_chart,
          l10n.repeater_telemetry,
          () => TelemetryScreen(contact: contact),
        ),
        if (isRepeater)
          tool(
            Icons.hub_outlined,
            l10n.repeater_neighbors,
            () => NeighborsScreen(repeater: contact, password: password),
          ),
        if (admin) ...[
          tool(
            Icons.terminal,
            l10n.repeater_cli,
            () => RepeaterCliScreen(repeater: contact, password: password),
          ),
          tool(
            Icons.settings_outlined,
            l10n.repeater_settings,
            () => RepeaterSettingsScreen(repeater: contact, password: password),
          ),
        ],
        if (login != null && login.isAdmin)
          row(
            Icons.battery_full,
            l10n.appSettings_batteryChemistry,
            () => _pickChemistry(chemistry),
            value: _chemistries(context)[chemistry],
          ),
      ];
    }

    return [
      if (login != null)
        _Section(
          login.isAdmin
              ? l10n.repeater_managementTools
              : l10n.repeater_guestTools,
          trailing: StatusChip(
            label: login.isAdmin
                ? l10n.repeater_roleAdmin
                : l10n.repeater_roleGuest,
            color: login.isAdmin ? scheme.primary : scheme.onSurfaceVariant,
          ),
          rows: tools(),
        ),
      _Section(
        l10n.contactPage_connection,
        rows: [
          if (!_routingIsButton(contact))
            row(
              Icons.route,
              l10n.routing_title,
              () => ContactRoutingSheet.show(context, contact: contact),
              value: _routeLabel(contact, connector),
            ),
          // Repeaters and rooms only send GPS to logged-in admins.
          if (saved && !isRepeater && !isRoom)
            row(
              Icons.my_location,
              l10n.map_requestLocation,
              () => _wait(_Wait.location, () => _updateLocation(contact)),
              needsRadio: true,
              wait: _Wait.location,
            ),
          if (contact.hasLocation)
            row(
              Icons.map_outlined,
              l10n.map_location,
              () => _open<void>(
                NodeLocationScreen(
                  name: contact.name,
                  type: contact.type,
                  latitude: contact.latitude!,
                  longitude: contact.longitude!,
                ),
              ),
              value: _locationText(contact, connector),
            ),
        ],
      ),
      _Section(
        l10n.contactPage_contact,
        rows: [
          row(
            Icons.tag,
            l10n.map_nodeId,
            () => _openShare(contact),
            value: contact.publicKeyPrefixHex(connector.pathHashByteWidth),
          ),
          row(
            Icons.group_outlined,
            l10n.contactPage_groups,
            _groupStore.publicKeyHex.isEmpty
                ? null
                : () => _showGroups(contact),
            value: groups.isEmpty
                ? l10n.contactPage_groupsNone
                : groups.join(', '),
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
      if (!isRepeater) ...[
        _Section(
          l10n.contactPage_chat,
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
        _Section(
          l10n.contactPage_mayRead,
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
      if (login == null && (isRepeater || isRoom))
        _Section(l10n.contactPage_afterLogin, rows: tools()),
      _Section(
        l10n.contacts_remove,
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
    ];
  }
}

enum _Wait { location, copy, advert }

typedef _TelemetryAccess = ({bool base, bool location, bool environment});

/// A titled card of [rows]; nothing when there are none.
class _Section extends StatelessWidget {
  final String label;
  final Widget? trailing;
  final List<Widget> rows;

  const _Section(this.label, {this.trailing, required this.rows});

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(label, trailing: trailing),
        MeshCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (i, row) in rows.indexed) ...[
                if (i > 0) const Divider(height: 1, indent: 16),
                row,
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// A 52px round button over its label. A null [onTap] dims it.
class _RoundAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool primary;
  final int badge;

  const _RoundAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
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
                          shape: BoxShape.circle,
                          color: fill,
                        ),
                        child: Icon(
                          icon,
                          size: 24,
                          color: primary
                              ? scheme.onPrimary
                              : readableAccent(
                                  scheme.primary,
                                  fill,
                                  minContrast: 3,
                                ),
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
